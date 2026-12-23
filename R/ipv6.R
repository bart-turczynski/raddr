# IPv6 parsing. See docs/architecture.md sections 3.5 and 5.1.
#
# One vectorized engine, two rule sets, and the same discipline as R/ipv4.R: a
# pass at a time over the whole character vector, never an element at a time.
#
# The engine works by rewriting each literal into its fully expanded
# eight-hextet form as *text*, then parsing eight hextets per row in one flat
# pass. That keeps
# the ragged part of the problem -- how many groups the "::" stands for, and
# whether the tail is a dotted quad -- in vectorized string operations, and
# leaves the arithmetic uniform.

#' Rule sets for the IPv6 grammar
#'
#' @param leading_zeros Whether a hextet may carry leading zeros. The RFC 4291
#'   grammar caps a hextet at four hex digits outright; Apple `inet_pton` caps
#'   the four at *significant* digits and lets the zeros run as wide as they
#'   like, so `0000000000001::` is `1::` **(verified 2026-07-26)**.
#' @param zone `"reject"` if the dialect has no zone ID at all, `"any"` if it
#'   accepts one whatever it says, `"scoped"` if it reads one the way glibc and
#'   musl `getaddrinfo` do: a 32-bit decimal number on any address, or a name on
#'   an address whose scope is a single link. See section 3.5 for why the paper
#'   dialects reject.
#' @param tail The IPv4 rule set the dotted-quad tail is read under. Both
#'   choices are rule sets that already exist, which is the finding: the tail is
#'   not a new grammar, it is the dialect's own four-part decimal grammar.
#' @param zone_fold Whether the modeled parser rewrites the second hextet of a
#'   zoned `fe80::/10` address from the host's interface table. raddr never
#'   does; the flag only says the row gets a code. Apple alone folds
#'   (section 3.5.3), so it is off unless a rule set asks for it.
#' @param name_scopes Under `zone = "scoped"`, the multicast scopes that may
#'   carry a zone name. `fe80::/10` always may.
#'
#' @noRd
ipv6_rules <- function(leading_zeros, zone, tail, zone_fold = FALSE,
                       name_scopes = integer()) {
  list(
    leading_zeros = leading_zeros, zone = zone, tail = tail,
    zone_fold = zone_fold, name_scopes = name_scopes
  )
}

# The two paper dialects agree completely about IPv6, so they share a rule set.
# All of the paper-versus-reality divergence in IPv6 is on the reality side
# (section 3.5), which is the opposite of the IPv4 picture.
rules_v6_paper <- ipv6_rules(
  leading_zeros = FALSE, zone = "reject", tail = rules_strict
)

rules_v6_libc <- ipv6_rules(
  leading_zeros = TRUE, zone = "any", tail = rules_pton, zone_fold = TRUE
)

# What glibc and musl `getaddrinfo` read. Their `inet_pton` takes no zone and is
# `rules_v6_paper`; the zone is `getaddrinfo`'s own. The two differ in one
# place: glibc takes a name on interface-local multicast (scope 1) as well as on
# link-local multicast (scope 2), and musl only on the second. See
# tests/testthat/fixtures/zone-native-{glibc,musl}.csv.
rules_v6_gai_glibc <- ipv6_rules(
  leading_zeros = FALSE, zone = "scoped", tail = rules_strict,
  name_scopes = c(1L, 2L)
)

rules_v6_gai_musl <- ipv6_rules(
  leading_zeros = FALSE, zone = "scoped", tail = rules_strict,
  name_scopes = 2L
)

# fe80::/10, RFC 4291 section 2.5.6, as the first 32 bits: 0xFE800000 through
# 0xFEBFFFFF inclusive. The /10 is what Apple's libc tests, so the /10 is what
# this models -- RFC 4291 section 2.5.6 also fixes the conformant format at
# fe80::/64 with 54 zero bits between, but a stricter gate here would stop
# reproducing the behavior its callers exist to report. The citation sources the
# BOUNDS; it is not a claim that the gate is conformance-checking.
in_link_local_block <- function(w1) {
  w1 >= 4269801472 & w1 <= 4273995775
}

# ff00::/8 with one of `scopes` in the scope nibble (RFC 4291 section 2.7). The
# flags nibble is not looked at, which is what both Linux libcs do: ff12:: and
# fff2:: take a zone name as ff02:: does.
in_multicast_scope <- function(w1, scopes) {
  w1 >= 4278190080 & (w1 %/% 65536) %% 16 %in% scopes
}

zone_is_number <- function(zone) {
  grepl("^[0-9]+\\z", zone, perl = TRUE)
}

# The zones the glibc and musl `getaddrinfo` dialects reject whatever the
# address: an empty one, a number over 32 bits, and one containing whitespace.
#
# The first two are measured. Of whitespace, the recorded rows hold only a
# space, and they show a rejection, not its cause. Tab, CR, LF, VT and FF are
# modeled from Linux's rule that an interface name contains no whitespace, not
# measured.
# raddr does not check names beyond that: other text no Linux interface can be
# named (a "/" or ":", or an over-long name) is still accepted as a name.
#
# A double compares any digit run against 2^32 - 1 correctly, since it is only
# inexact far above it.
zone_is_bad <- function(zone) {
  over <- zone_is_number(zone)
  over[over] <- as.numeric(zone[over]) > 4294967295
  over | !nzchar(zone) | grepl("[ \t\r\n\v\f]", zone)
}

# Count the ":"-separated pieces of a string, where the empty string has none.
ipv6_pieces <- function(s) {
  ifelse(
    nzchar(s),
    nchar(s) - nchar(gsub(":", "", s, fixed = TRUE)) + 1L,
    0L
  )
}

# Write `code` on the rows in `hit` that have no code yet. The engine narrows
# `live` one gate at a time, so the first gate a row fails is the reason it was
# rejected, and never overwriting turns the gates' order into the precedence
# order at no extra cost.
mark_first <- function(mask, hit, code, codes) {
  if (!codes) {
    return(mask)
  }
  hit <- hit & mask == 0L
  if (any(hit)) {
    mask[hit] <- code_bit(code)
  }
  mask
}

# --- The zone ID, which never enters the bits (section 5.1) -----------------
#
# The zone is split off first, because everything downstream is about the
# address and the zone's own grammar is "whatever is left". Apple inet_pton
# accepts a zone on any address and accepts an empty one; what it rejects is a
# second "%" [verified 2026-07-26].
split_ipv6_zone <- function(body, live, mask, rules, codes) {
  zone <- rep(NA_character_, length(body))
  marker <- regexpr("%", body, fixed = TRUE)
  zoned <- live & marker > 0L
  if (any(zoned)) {
    if (identical(rules$zone, "reject")) {
      live <- live & !zoned
      mask <- mark_first(mask, zoned, "zone_not_permitted", codes)
    } else {
      at <- marker[zoned]
      zone[zoned] <- substring(body[zoned], at + 1L)
      body[zoned] <- substr(body[zoned], 1L, at - 1L)
      doubled <- zoned
      doubled[zoned] <- grepl("%", zone[zoned], fixed = TRUE)
      live <- live & !doubled
      mask <- mark_first(mask, doubled, "multiple_zones", codes)
      if (identical(rules$zone, "scoped")) {
        bad <- zoned
        bad[zoned] <- zone_is_bad(zone[zoned])
        live <- live & !bad
        mask <- mark_first(mask, bad, "bad_zone", codes)
      }
    }
  }
  list(body = body, zone = zone, live = live, mask = mask)
}

# --- The dotted-quad tail ---------------------------------------------------
#
# Stood down to a placeholder rather than parsed in place, so that everything
# after this point sees a uniform hextet grammar. The tail is read under the
# dialect's own four-part decimal IPv4 rules, which is why no new number
# parser appears here.
#
# The placeholder is the constant "0:0" and the parsed value is carried
# alongside, rather than rendered back into hex text. A tail is always the
# final piece, so it always lands in the last two groups, and writing it there
# afterwards costs nothing -- where rendering it would mean an `sprintf()`
# over every dotted row, which measured as more than the rest of the parse.
take_ipv6_tail <- function(body, live, mask, rules, codes) {
  n <- length(body)
  tail_value <- rep(NA_real_, n)
  dotted <- live & grepl(".", body, fixed = TRUE)
  if (any(dotted)) {
    # `(?s)` because PCRE's `.` excludes newline where TRE's does not, and this
    # run has to reach the *last* colon. Without it a body carrying an embedded
    # newline before its final colon would keep everything from that newline on,
    # and the dot counts below would then be compared against the wrong piece.
    last <- sub("(?s)^.*:", "", body[dotted], perl = TRUE)
    # Every dot must be inside the final piece; "::1.2.3.4:5" is not a tail.
    dots_total <- nchar(body[dotted]) -
      nchar(gsub(".", "", body[dotted], fixed = TRUE))
    dots_last <- nchar(last) - nchar(gsub(".", "", last, fixed = TRUE))
    quad <- parse_ipv4_addr(last, rules$tail)
    usable <- quad$ok & dots_total == dots_last
    where <- which(dotted)
    live[where] <- usable
    unusable <- logical(n)
    unusable[where] <- !usable
    mask <- mark_first(mask, unusable, "bad_embedded_ipv4", codes)
    if (any(usable)) {
      keep <- where[usable]
      tail_value[keep] <- quad$value[usable]
      body[keep] <- paste0(sub("[^:]*$", "", body[keep]), "0:0")
    }
  }
  list(body = body, tail_value = tail_value, live = live, mask = mask)
}

# --- The "::" elision -------------------------------------------------------
#
# At most one, and it must stand for at least one group: "1:2:3:4:5:6:7:8::"
# is a rejection rather than a no-op, because the eight groups are already
# spoken for. That second half is `expand_ipv6_groups()`'s to check.
find_ipv6_elision <- function(body, live, mask, codes) {
  run <- live & grepl(":::", body, fixed = TRUE)
  live <- live & !run
  mask <- mark_first(mask, run, "bad_elision", codes)
  elision <- regexpr("::", body, fixed = TRUE)
  elided <- live & elision > 0L
  if (any(elided)) {
    rest <- substring(body[elided], elision[elided] + 2L)
    second <- elided
    second[elided] <- regexpr("::", rest, fixed = TRUE) > 0L
    live <- live & !second
    mask <- mark_first(mask, second, "bad_elision", codes)
    elided <- live & elision > 0L
  }
  list(at = elision, elided = elided, live = live, mask = mask)
}

# Count the groups on each side of the elision, reject the rows that cannot make
# eight, and write the rest out in full.
expand_ipv6_groups <- function(body, elision, mask, codes) {
  elided <- elision$elided
  live <- elision$live

  head_part <- body
  tail_part <- rep("", length(body))
  if (any(elided)) {
    head_part[elided] <- substr(body[elided], 1L, elision$at[elided] - 1L)
    tail_part[elided] <- substring(body[elided], elision$at[elided] + 2L)
  }
  gap <- 8L - ipv6_pieces(head_part) - ipv6_pieces(tail_part)
  counted <- live & !is.na(gap) & ifelse(elided, gap >= 1L, gap == 0L)
  miscounted <- live & !counted
  # ":1" fails the count and the stray-colon gate below both, and the count is
  # simply the one it reaches first. Reporting it as a group count would send a
  # reader off to add groups, so an edge colon on an unelided literal is named
  # for what it is. A leading "::" is not one -- that row is elided.
  #
  # `\z` rather than `$` because this runs under PCRE, where `$` also matches
  # before a trailing newline. The note in `ends_in_a_number()` has the whole
  # story; the short version is that a TRE pattern cannot be moved to
  # `perl = TRUE` without its anchor changing in the same edit.
  edge <- miscounted & !elided & grepl("(^:|:\\z)", body, perl = TRUE)
  mask <- mark_first(mask, edge, "empty_group", codes)
  mask <- mark_first(mask, miscounted, "wrong_group_count", codes)
  live <- counted

  # Expand to exactly eight pieces, so `read_ipv6_hextets()` is a single flat
  # pass over 8n hextets rather than a ragged one.
  full <- body
  if (any(elided & live)) {
    at <- which(elided & live)
    # The filler always ends in a colon, so it is trimmed only when there is no
    # tail to join it to. Trimming unconditionally would swallow the stray
    # trailing colon of "::1:" and turn a rejection into a seven-group address.
    tails <- tail_part[at]
    full[at] <- paste0(
      ifelse(nzchar(head_part[at]), paste0(head_part[at], ":"), ""),
      ifelse(nzchar(tails), strrep("0:", gap[at]), strrep("0:", gap[at] - 1L)),
      ifelse(nzchar(tails), tails, "0")
    )
  }

  # An empty piece anywhere is a stray colon: ":1", "1:", "1:::2" all land here.
  stray <- live & grepl("(^:|::|:\\z)", full, perl = TRUE)
  live <- live & !stray
  mask <- mark_first(mask, stray, "empty_group", codes)
  list(full = full, live = live, mask = mask)
}

# --- The hextets ------------------------------------------------------------
#
# `full` holds only rows of exactly eight pieces. `spoiled` marks the rows with
# a piece that is not a hextet.
read_ipv6_hextets <- function(full, leading_zeros) {
  # Apple inet_pton caps the four hex digits at the *significant* ones, so the
  # leading-zero form of the pattern lets the zeros run first.
  #
  # This was one anchored regex over 8n pieces and is now a negated scan plus a
  # width, which is the same grammar said differently and measures a third
  # faster. An anchored alternation makes the engine carry a position and a
  # count; asking only whether a piece contains a character it may not contain
  # lets it stop at the first offender and never backtrack, and `nchar()` is
  # cheaper than the counting the `{1,4}` was there to do.
  #
  # `[^0-9a-fA-F]` is unanchored on purpose, so the two engines cannot disagree
  # about it -- there is no `$` to argue over and no `.` to exclude a newline
  # from. A newline is simply not a hex digit. That is the shape every other
  # `perl = TRUE` scan in the package already had, and the reason IPv4 was never
  # exposed to the defect the anchored form shipped.
  flat <- unlist(strsplit(full, ":", fixed = TRUE), use.names = FALSE)
  width <- nchar(flat, type = "bytes")
  bad <- grepl("[^0-9a-fA-F]", flat, perl = TRUE)

  if (leading_zeros) {
    # Apple inet_pton caps the four digits at the *significant* ones, so what is
    # bounded here is the count after the zeros rather than the raw width. Only
    # a piece already wider than a hextet can carry more than four, and the
    # strip that answers the question is the same one `strtoi()` needs below --
    # so it happens once, and only on the pieces that need it. The common case,
    # where every piece is four characters or fewer, pays no regex at all.
    #
    # The lookahead is what keeps a digit behind: an all-zero piece must not
    # reduce to the empty string, because `strtoi("", 16L)` is NA and the guard
    # below would then reject a hextet that is a legal zero. It has to be a bare
    # dot and not a digit class -- the form used in `integer.R` -- because a
    # significant hex letter must satisfy it too, or a piece like five zeros and
    # an "a" would keep a zero and be measured a digit too wide.
    #
    # `(?s)` is unreachable defense rather than a live fix, and worth keeping as
    # such. PCRE's `.` excludes a newline, but no piece containing one can get
    # here: the scan above rejects it, because a newline is not a hex digit. The
    # flag makes this strip correct on its own terms instead of correct only
    # because of the line above it.
    wide <- which(!bad & width > 4L)
    if (length(wide)) {
      flat[wide] <- sub("(?s)^0+(?=.)", "", flat[wide], perl = TRUE)
      bad[wide] <- nchar(flat[wide], type = "bytes") > 4L
    }
  } else {
    # No zeros to discount, so the raw width is the whole width rule. The zero
    # term is unreachable for the same reason as the flag above -- the
    # stray-colon gate has already rejected every empty piece -- and is kept
    # because the rule this branch states is "one to four characters", not "at
    # most four".
    bad <- bad | width == 0L | width > 4L
  }
  value <- as.numeric(strtoi(flat, 16L))

  # The validator above decides which pieces are readable and the conversion
  # here reads them, and everything downstream trusts that the two agree --
  # a value is only ever used where `bad` is FALSE. Nothing enforced that
  # agreement, and when it broke the failure was silent and maximally bad: a
  # piece the regex accepted converted to NA, the zeroing branch below never
  # ran, and the NA_integer_ bit pattern was read back as the unsigned word
  # 0x80000000, so `1:2:3:4:5:6:7:8\n` parsed to `1:2:3:4:5:6:8000:0` with no
  # reason code attached. The anchor that let it through is fixed above; this
  # is the guard that makes the next such miss a rejection instead of a
  # different address. `anyNA()` stops at the first hit, so the common case
  # pays one scan and no allocation.
  if (anyNA(value)) {
    bad <- bad | is.na(value)
  }

  # Likewise: in the common case nothing is malformed, so neither the blanking
  # nor the group-wise reduction has to touch a single piece.
  if (any(bad)) {
    value[bad] <- 0
    spoiled <- .colSums(as.numeric(bad), 8L, length(full)) > 0
  } else {
    spoiled <- logical(length(full))
  }

  m <- matrix(value, nrow = 8L)

  w1 <- m[1L, ] * 65536 + m[2L, ]
  w2 <- m[3L, ] * 65536 + m[4L, ]
  w3 <- m[5L, ] * 65536 + m[6L, ]
  w4 <- m[7L, ] * 65536 + m[8L, ]
  list(
    w1 = w1, w2 = w2, w3 = w3, w4 = w4,
    spoiled = spoiled
  )
}

# What the zone means once the bits are known: whether the address may carry it,
# and what Apple does to the second hextet of a zoned link-local address. `w1`,
# `zone` and `spoiled` run over `rows`; `mask` runs over the whole input.
judge_ipv6_zones <- function(w1, zone, spoiled, mask, rows, rules, codes) {
  # A zone name needs an address of link scope or narrower; a number does not.
  # This waits for the bits, so it can only run once the hextets are read.
  if (identical(rules$zone, "scoped")) {
    unscoped <- !spoiled & !is.na(zone) & !zone_is_number(zone) &
      !in_link_local_block(w1) & !in_multicast_scope(w1, rules$name_scopes)
    if (any(unscoped)) {
      spoiled <- spoiled | unscoped
      denied <- logical(length(mask))
      denied[rows] <- unscoped
      mask <- mark_first(mask, denied, "zone_scope_not_permitted", codes)
    }
  }

  # Apple clears the index for an empty zone. Only nonempty zones need
  # the host's interface table (section 3.5.3).
  if (rules$zone_fold) {
    clear <- which(zone == "" & in_link_local_block(w1))
    w1[clear] <- w1[clear] - w1[clear] %% 65536
  }
  if (codes && rules$zone_fold) {
    named <- !is.na(zone) & nzchar(zone)
    folds <- logical(length(mask))
    folds[rows] <- !spoiled & named & in_link_local_block(w1)
    mask <- mark_first(mask, folds, "zone_fold_host_dependent", codes)
  }
  list(w1 = w1, spoiled = spoiled, mask = mask)
}

#' Parse an IPv6 literal
#'
#' @param x A character vector.
#' @param rules A list from `ipv6_rules()`.
#' @param codes Whether to collect reason codes. See `parse_ipv4_addr()`.
#'
#' @return A list with `w1`-`w4` (doubles in `[0, 2^32)`), `zone` (character,
#'   `NA` where the literal carried none), `four_in_six` (logical), `ok`, and
#'   `mask` (integer, the packed reason codes).
#'
#' @noRd
parse_ipv6_addr <- function(x, rules, codes = FALSE) {
  n <- length(x)
  out <- list(
    w1 = numeric(n), w2 = numeric(n), w3 = numeric(n), w4 = numeric(n),
    zone = rep(NA_character_, n),
    four_in_six = logical(n),
    ok = logical(n),
    mask = integer(n)
  )
  if (n == 0L) {
    return(out)
  }

  zoned <- split_ipv6_zone(x, !is.na(x), integer(n), rules, codes)
  zone <- zoned$zone
  live <- zoned$live

  # A literal that is nothing but a zone, or a single colon, is not an address.
  short <- live & nchar(zoned$body) < 2L
  live <- live & !short
  mask <- mark_first(zoned$mask, short, "wrong_group_count", codes)

  dotted <- take_ipv6_tail(zoned$body, live, mask, rules, codes)
  elision <- find_ipv6_elision(dotted$body, dotted$live, dotted$mask, codes)
  groups <- expand_ipv6_groups(dotted$body, elision, elision$mask, codes)
  mask <- groups$mask
  if (!any(groups$live)) {
    out$mask <- mask
    return(out)
  }

  rows <- which(groups$live)
  words <- read_ipv6_hextets(groups$full[rows], rules$leading_zeros)
  w1 <- words$w1
  w2 <- words$w2
  w3 <- words$w3
  w4 <- words$w4
  spoiled <- words$spoiled

  # The dotted-quad tail, written into the last two groups it always occupies.
  tails <- dotted$tail_value[rows]
  at <- which(!is.na(tails))
  if (length(at)) {
    w4[at] <- tails[at]
  }

  if (any(spoiled)) {
    hextet <- logical(n)
    hextet[rows] <- spoiled
    mask <- mark_first(mask, hextet, "bad_hextet", codes)
  }

  judged <- judge_ipv6_zones(
    w1, zone[rows], spoiled, mask, rows, rules, codes
  )
  w1 <- judged$w1
  spoiled <- judged$spoiled
  out$mask <- judged$mask

  good <- rows[!spoiled]
  keep <- !spoiled
  out$w1[good] <- w1[keep]
  out$w2[good] <- w2[keep]
  out$w3[good] <- w3[keep]
  out$w4[good] <- w4[keep]
  out$zone[good] <- zone[good]
  # The 4-in-6 family is decided by the bits, exactly as Go's net/netip decides
  # it: an IPv6 literal in ::ffff:0:0/96, however it was spelled (section 5.1).
  out$four_in_six[good] <- w1[keep] == 0 & w2[keep] == 0 & w3[keep] == 65535
  out$ok[good] <- TRUE
  out
}

ipv6_address <- function(parsed) {
  family <- rep(NA_character_, length(parsed$ok))
  ok <- which(parsed$ok)
  family[ok] <- ifelse(parsed$four_in_six[ok], "v6_4in6", "v6")
  new_raddr_address(
    w1 = ipv4_word(parsed$w1),
    w2 = ipv4_word(parsed$w2),
    w3 = ipv4_word(parsed$w3),
    w4 = ipv4_word(parsed$w4),
    family = factor(family, levels = addr_families),
    zone = ifelse(parsed$ok, parsed$zone, NA_character_)
  )
}
