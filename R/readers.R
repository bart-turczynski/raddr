# The dialect module: what each dialect is, and how its readings combine. See
# docs/architecture.md sections 3.1 and 3.2.

# The grammars a dialect reads with. `v6` is NULL where there is no IPv6 grammar
# at all: `inet_aton` is AF_INET by signature. Measured rather than assumed, see
# the `aton` column of tests/testthat/fixtures/ipv6-oracle.csv.
grammars <- list(
  strict = list(v4 = rules_strict, v6 = rules_v6_paper),
  whatwg = list(v4 = rules_whatwg, v6 = rules_v6_paper),
  pton = list(v4 = rules_pton, v6 = rules_v6_libc),
  aton = list(v4 = rules_aton, v6 = NULL),

  # glibc and musl (RADD-lbuwbbqs). Each has its own rows even where the two
  # agree today, because the measurement is per libc.
  pton_glibc = list(v4 = rules_strict, v6 = rules_v6_paper),
  pton_musl = list(v4 = rules_strict, v6 = rules_v6_paper),
  aton_glibc = list(v4 = rules_aton_glibc, v6 = NULL),
  aton_musl = list(v4 = rules_aton_musl, v6 = NULL),
  # What their `getaddrinfo` tries first: `inet_pton` and a zone ID.
  zoned_pton_glibc = list(v4 = rules_strict, v6 = rules_v6_gai_glibc),
  zoned_pton_musl = list(v4 = rules_strict, v6 = rules_v6_gai_musl),
  # Alpine's curl reads its numbers through c-ares: as `inet_aton` does, plus
  # one trailing dot, and then as four decimal parts.
  cares_aton = list(v4 = rules_aton_cares, v6 = rules_v6_gai_musl),
  cares_decimal = list(v4 = rules_pton, v6 = NULL)
)

# One row of the table below.
#
# `order` names the grammars the dialect tries. The first one that finds an
# address answers, so a precedence that changes upstream is a change to this one
# value. `gate` says where the dialect refuses whitespace before any grammar
# sees the literal: in the "address" but not the zone ID, in the whole
# "literal", or in "none" of it. `lift` says that it moves the scope embedded in
# a fe80::/10 address into the zone.
dialect_row <- function(order, gate = "none", lift = FALSE) {
  list(order = order, gate = gate, lift = lift)
}

# Plain data only: whatever has to be computed belongs in the steps below.
#
# curl falls back to `getaddrinfo` and not to bare `pton` [measured 2026-07-28,
# curl 8.20.0]. Once `aton` has declined, that is `pton` and the lift, which is
# how the row spells it. Its gate is its own and wider than getaddrinfo's: the
# URL layer refuses whitespace anywhere in the host, zone ID included [measured
# 2026-12-24, curl 8.7.1, tests/testthat/fixtures/apple-curl-whitespace.csv].
dialect_table <- list(
  strict = dialect_row("strict"),
  whatwg = dialect_row("whatwg"),
  pton = dialect_row("pton"),
  aton = dialect_row("aton"),
  getaddrinfo = dialect_row(c("pton", "aton"), gate = "address", lift = TRUE),
  curl = dialect_row(c("aton", "pton"), gate = "literal", lift = TRUE),

  pton_glibc = dialect_row("pton_glibc"),
  aton_glibc = dialect_row("aton_glibc"),
  getaddrinfo_glibc = dialect_row(
    c("zoned_pton_glibc", "aton_glibc"), gate = "address"
  ),
  pton_musl = dialect_row("pton_musl"),
  aton_musl = dialect_row("aton_musl"),
  getaddrinfo_musl = dialect_row(
    c("zoned_pton_musl", "aton_musl"), gate = "address"
  ),
  # The curl builds behind these two are in the help of `addr_curl_glibc()`.
  # The narrower gate is enough for the address: no zone ID here takes
  # whitespace. Only the reason differs from `curl`: `bad_zone`, or none.
  curl_glibc = dialect_row(
    c("zoned_pton_glibc", "aton_glibc"), gate = "address"
  ),
  curl_musl = dialect_row(c("cares_aton", "cares_decimal"), gate = "address")
)

raddr_dialects <- names(dialect_table)

# Every name in an `order` is a grammar, checked rather than trusted.
stopifnot(
  all(unlist(lapply(dialect_table, `[[`, "order")) %in% names(grammars))
)

# --- One reading --------------------------------------------------------------
#
# A reading is a list of three, one element per literal in each: `address`;
# `attempt`, whether the literal looks like an attempt at an address; and
# `mask`, the packed reason codes, settled. The last two are there only when
# codes were asked for.

# One grammar over text.
read_grammar <- function(text, grammar, codes = FALSE) {
  rules <- grammars[[grammar]]
  parsed <- parse_dialect_full(text, rules$v4, rules$v6, codes = codes)
  if (!codes) {
    return(list(address = parsed$address))
  }
  colon <- grepl(":", text, fixed = TRUE) & !is.na(text)
  attempt <- ip_attempt(text, colon, !is.null(rules$v6))
  accepted <- !is.na(field(parsed$address, "family"))
  list(
    address = parsed$address,
    attempt = attempt,
    mask = settle_mask(parsed$mask, accepted, attempt)
  )
}

# The same grammar's reading as a `raddr_parse` stored it, for the rows `at` or
# for all of them. Only the fields that are needed are sliced.
stored_grammar <- function(x, grammar, at = NULL, codes = FALSE) {
  rows <- function(column) if (is.null(at)) column else vec_slice(column, at)
  address <- rows(field(x, grammar))
  if (!codes) {
    return(list(address = address))
  }
  outcome <- rows(field(x, "outcome")[[grammar]])
  list(
    address = address,
    attempt = !is.na(outcome) & outcome != "not_an_address",
    mask = mask_from_codes(rows(field(x, "codes")[[grammar]]))
  )
}

# --- Combining readings -------------------------------------------------------

# The one place a dialect's row is carried out. `read(grammar, at)` returns the
# reading of the literals `at`, or of all of them when `at` is NULL. Where that
# comes from, text or a record, is the caller's business, and so is which text
# can be read in this locale. `input` is only looked at for whitespace.
#
# A grammar after the first is asked only about the literals still without an
# answer. A refusal therefore carries the reasons of every grammar that
# declined, and an address carries none.
combine_readings <- function(dialect, input, read, codes = FALSE) {
  row <- dialect_table[[dialect]]
  out <- read(row$order[[1L]], NULL)
  if (length(row$order) == 1L) {
    return(out)
  }
  out <- refusals_only(out, codes)

  gated <- gate_whitespace(input, row$gate)
  out$address <- blank_address(out$address, gated)
  for (grammar in row$order[-1L]) {
    at <- which(is.na(field(out$address, "family")))
    if (length(at)) {
      later <- refusals_only(read(grammar, at), codes)
      out <- fill_reading(out, at, later, codes)
    }
  }
  out$address <- blank_address(out$address, gated)

  if (codes) {
    # The gate is a rejection, not a shrug.
    out$attempt <- out$attempt | gated
    out$mask[gated] <- bitwOr(out$mask[gated], code_bit("whitespace"))
    out <- refusals_only(out, codes)
  }
  if (row$lift) {
    out$address <- gai_extract_scope(out$address)
  }
  out
}

# Clear the codes of the literals a reading accepts. A combined dialect reports
# why grammars declined, and what qualifies one grammar's address need not hold
# for the address that comes out.
refusals_only <- function(reading, codes) {
  if (codes) {
    reading$mask[!is.na(field(reading$address, "family"))] <- 0L
  }
  reading
}

# Put a later grammar's answers on the rows `at` that had none.
fill_reading <- function(out, at, later, codes) {
  out$address <- vec_assign(out$address, at, later$address)
  if (codes) {
    out$attempt[at] <- out$attempt[at] | later$attempt
    out$mask[at] <- bitwOr(out$mask[at], later$mask)
  }
  out
}

# A dialect over text.
#
# One element marked UTF-8 or latin1 can make R's regex functions read the whole
# vector as UTF-8. That breaks on an unmarked high byte where the session cannot
# translate it, as in the C locale, so those elements are read by themselves
# and each literal answers as it would alone (#25).
read_dialect <- function(text, dialect, codes = FALSE) {
  apart <- unmarked_beside_marked(text)
  if (!length(apart)) {
    return(read_uniform(text, dialect, codes))
  }
  out <- read_uniform(replace(text, apart, NA_character_), dialect, codes)
  fill_reading(out, apart, read_uniform(text[apart], dialect, codes), codes)
}

read_uniform <- function(text, dialect, codes) {
  combine_readings(dialect, text, function(grammar, at) {
    read_grammar(if (is.null(at)) text else text[at], grammar, codes)
  }, codes)
}

# Which elements hold a non-ASCII byte and no encoding mark, when some other
# element carries a mark. None in the usual case of no mark at all.
unmarked_beside_marked <- function(text) {
  marked <- Encoding(text) != "unknown"
  if (!any(marked)) {
    return(integer())
  }
  which(!marked & grepl("[\\x80-\\xff]", text, perl = TRUE, useBytes = TRUE))
}

# A dialect over the readings a record already holds, so nothing is parsed.
resolve_dialect <- function(x, dialect, codes = FALSE) {
  combine_readings(dialect, readable_input(x), function(grammar, at) {
    stored_grammar(x, grammar, at, codes)
  }, codes)
}

# A dialect over the text a record holds, for one that needs a grammar the
# record has no reading of. An unreadable row is not parsed again: it gets the
# outcome and the code `addr_parse()` gave it under every stored dialect.
reread_dialect <- function(x, dialect, codes = FALSE) {
  # An unmarked string accepted in the C locale may now be invalid UTF-8.
  input <- readable_input(x)
  text <- mask_unreadable(input)
  out <- read_dialect(text, dialect, codes)
  if (codes) {
    accepted <- lapply(raddr_primitives, function(stored) {
      !is.na(field(field(x, stored), "family"))
    })
    out <- refuse_whitespace(out, dialect, text, Reduce(`|`, accepted))
    unreadable <- is.na(text) & !is.na(field(x, "input"))
    out$attempt[unreadable] <- TRUE
    out$mask[unreadable] <- code_bit("invalid_encoding")
  }
  out
}

# Any dialect from a record. The Apple ones are made of what it stores.
record_reading <- function(x, dialect, codes = FALSE) {
  if (all(dialect_table[[dialect]]$order %in% raddr_primitives)) {
    resolve_dialect(x, dialect, codes)
  } else {
    reread_dialect(x, dialect, codes)
  }
}

# Does the dialect stop at whitespace instead of refusing it? Then whitespace is
# never its reason: glibc's `inet_aton` refuses "4294967296 x" for the number.
stops_at_space <- function(dialect) {
  row <- dialect_table[[dialect]]
  row$gate == "none" && any(vapply(row$order, function(grammar) {
    grammars[[grammar]]$v4$stop_at_space
  }, NA))
}

# Does the dialect have a grammar for the family each literal is spelled in? An
# AF_INET-only one has none for a literal with a colon. By bytes, because the
# text may mix encodings.
dialect_applies <- function(dialect, text) {
  has_v6 <- vapply(dialect_table[[dialect]]$order, function(grammar) {
    !is.null(grammars[[grammar]]$v6)
  }, NA)
  any(has_v6) | is.na(text) |
    !grepl(":", text, fixed = TRUE, useBytes = TRUE)
}

# `inet_aton` stops at the first whitespace character, so it finds an address in
# "1.2.3.4 junk" where no other grammar sees an attempt at one. `accepted` says
# where some stored reading found an address: a dialect that applies there and
# refuses the whitespace in it has a reason, and gives it (section 5.2.1).
#
# Whitespace in a zone ID does not count. The dialects that refuse such a
# literal refuse the zone, and say so.
refuse_whitespace <- function(reading, dialect, text, accepted) {
  if (stops_at_space(dialect)) {
    return(reading)
  }
  # Few rows are left to look at once another dialect has to have accepted them.
  at <- which(accepted & is.na(field(reading$address, "family")))
  spelled <- text[at]
  at <- at[
    gate_whitespace(spelled, "address") & dialect_applies(dialect, spelled)
  ]
  reading$attempt[at] <- TRUE
  reading$mask[at] <- bitwOr(reading$mask[at], code_bit("whitespace"))
  reading
}

# What the exported single-dialect functions return.
read_address <- function(x, dialect, call = rlang::caller_env()) {
  read_dialect(read_text(x, call = call)$text, dialect)$address
}

# The outcome a reading amounts to. `input` is only looked at for missing rows.
reading_outcome <- function(reading, input) {
  outcome_factor(
    !is.na(field(reading$address, "family")), reading$attempt, input
  )
}

# --- What surrounds the grammars ----------------------------------------------

# Which literals a gate turns away.
#
# getaddrinfo() rejects an input whose *address* carries whitespace before any
# grammar sees it [verified 2026-07-26], which is where it stops being exactly
# "pton then aton". Its gate covers the address and not the zone ID:
# "fe80::1%lo0 " is accepted and "fe80::1 %lo0" is not. An IPv4 literal carries
# no "%", so there it covers everything.
#
# Only ASCII whitespace matters. Scan bytes so a change of locale cannot break
# the gate or let a stored aton acceptance through it. PCRE, because every
# literal is scanned and it is several times faster here than TRE; neither
# pattern can backtrack, however long the literal.
gate_whitespace <- function(input, gate) {
  if (gate == "none") {
    return(logical(length(input)))
  }
  pattern <- c(
    address = "^[^% \t\r\n\v\f]*[ \t\r\n\v\f]",
    literal = "[ \t\r\n\v\f]"
  )[[gate]]
  grepl(pattern, input, perl = TRUE, useBytes = TRUE) & !is.na(input)
}

# `a` can be one of the record's OWN stored fields, so this is only safe because
# `vec_assign()` returns a modified copy and leaves `a` alone. That is the
# documented contract, but vctrs < 0.7.0 broke it for `vctrs_rcrd` types
# specifically -- it assigned in place -- and `raddr_address` is a `vctrs_rcrd`.
# The effect was not a wrong return value but a corrupted record: blanking the
# `aton` field here left every LATER read of the same vector `NA`, so an
# accessor's answer depended on which accessor had been called before it.
# `DESCRIPTION` floors vctrs at 0.7.0 for this reason and no other; see
# `RADD-vppmbsia`, and the non-mutation test in
# tests/testthat/test-invariants.R that pins the property rather than the floor.
blank_address <- function(a, at) {
  if (!any(at)) {
    return(a)
  }
  vec_assign(a, at, vec_slice(a, NA_integer_))
}

# Apple's getaddrinfo runs the KAME embedding in reverse: for an address in
# fe80::/10 it lifts the second hextet out into `sin6_scope_id` and clears it
# from the bytes, whether or not a zone ID was written. So `fe80:abcd::1` is
# `fe80::1` with zone 43981 to getaddrinfo and `fe80:abcd::1` with no zone to
# `inet_pton` -- one string, one machine, two different hosts, which is the IPv6
# counterpart of what `0177.0.0.1` does for IPv4 [verified 2026-07-26].
#
# raddr models this and does *not* model inet_pton's forward fold, and the
# difference between the two is the point: this transform is a pure function of
# the input, where the forward fold reads the host's interface table (section
# 3.5). An explicit zone ID still wins; the hextet is cleared either way.
gai_extract_scope <- function(a) {
  family <- field(a, "family")
  w1 <- address_word(a, 1L)
  link_local <- !is.na(family) & family == "v6" & in_link_local_block(w1)
  scope <- w1 %% 65536
  at <- which(link_local & scope != 0)
  if (!length(at)) {
    return(a)
  }
  zone <- field(a, "zone")
  number <- sprintf("%d", as.integer(scope[at]))
  zone[at] <- ifelse(is.na(zone[at]), number, zone[at])
  w1[at] <- w1[at] - scope[at]

  field(a, "w1") <- narrow_word(w1)
  field(a, "zone") <- zone
  a
}
