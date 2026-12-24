# IPv4 dialect primitives. See docs/architecture.md sections 3.1 to 3.3.
#
# One vectorized engine, four rule sets. Every function here works a pass at a
# time over the whole character vector rather than an element at a time, because
# at 1e6 rows the cost is allocation and copying (section 11.1).

# Digit alphabet, uppercase and lowercase folded onto the same values.
ipv4_digit_chars <- c(as.character(0:9), letters[1:6], LETTERS[1:6])
ipv4_digit_values <- c(0:9, 10:15, 10:15)

# How many trailing digits preserve a value modulo 2^64 in each base. Keeping
# only those bounds the accumulation loop without changing the wrapped result:
# 2^64 divides 16^16, 8^22 and 10^64.
ipv4_mod_digits <- c("8" = 22L, "10" = 64L, "16" = 16L)

# How many digits a value below 2^32 can have in each base. More than this is an
# overflow, whatever the digits are.
ipv4_max_digits <- c("8" = 11L, "10" = 10L, "16" = 8L)

# Anything that is not a digit of the base.
ipv4_non_digits <- c("8" = "[^0-7]", "10" = "[^0-9]", "16" = "[^0-9a-fA-F]")

# Positional weights, and the bound on the final part at each arity. Looked up
# rather than computed, because `256^(4 - pos)` over millions of parts is not
# free.
ipv4_weights <- c(16777216, 65536, 256, 1)
ipv4_final_bounds <- c(4294967295, 16777215, 65535, 255)

#' Does a host end in something the IPv4 number parser would accept?
#'
#' Drops one trailing dot, then asks whether the final label is a run of ASCII
#' digits or a `0x` hex literal. Those are exactly the labels the number parser
#' accepts, so a `TRUE` here means the host must parse as IPv4 or fail outright:
#' there is no reg-name fallback to fall into.
#'
#' Broader than "every label is numeric" -- it also fires on `foo.09`, `foo.0x4`
#' and `1.2.3.08.`, which is the point.
#'
#' @param x A character vector.
#'
#' @return A logical vector. `NA` and `""` are `FALSE`.
#'
#' @noRd
ends_in_a_number <- function(x) {
  out <- !is.na(x) & nzchar(x)
  if (!any(out)) {
    return(out)
  }
  # PCRE, and the two rewrites the engine forces are both load-bearing.
  #
  # `\z` rather than `$`, because PCRE's `$` also matches *before* a trailing
  # newline where TRE's anchors at the end of the string, and the end of the
  # string is what these grammars mean. That divergence is what produced the
  # wrong-address defect fixed in the hextet validator; see the note in
  # `read_ipv6_hextets()`.
  #
  # `(?s)` rather than a bare `.`, because PCRE's `.` excludes newline and TRE's
  # does not. Without it a greedy run to the last separator stops at the first
  # embedded newline instead of crossing it, so `1.2` newline `.3` would keep
  # its middle part rather than reduce to the final one.
  last <- sub("(?s)^.*\\.", "", sub("\\.\\z", "", x, perl = TRUE), perl = TRUE)
  decimal <- grepl("^[0-9]+\\z", last, perl = TRUE)
  out & (decimal | grepl("^0[xX][0-9a-fA-F]*\\z", last, perl = TRUE))
}

#' Parse one IPv4 part
#'
#' Vectorized over a character vector of parts, with the radix sniffed per part:
#' a `0x`/`0X` prefix means hex, a leading `0` on a longer run means octal,
#' anything else is decimal. The alphabet is validated **before** conversion, so
#' `09` is not a number rather than nine.
#'
#' @param parts A character vector of single parts.
#' @param hex,octal Whether those radix prefixes are recognized. Both are
#'   `FALSE` for the decimal-only dialects.
#'
#' @return A list with `value` (double, the value modulo 2^32), `high` (double,
#'   bits 32 to 63 of the value), `status`, one of `"ok"`, `"not_a_number"` or
#'   `"overflow"`, and `empty`. `"overflow"` means 2^32 or more, and still
#'   carries the two words, because one dialect wants them: see [addr_aton()].
#'
#' @noRd
parse_ipv4_number <- function(parts, hex = TRUE, octal = TRUE) {
  n <- length(parts)
  value <- numeric(n)
  high <- numeric(n)
  status <- rep("ok", n)
  empty <- logical(n)
  if (n == 0L) {
    return(list(value = value, high = high, status = status, empty = empty))
  }

  # A decimal run with no leading zero means the same thing in every dialect and
  # is almost all real input, so it skips the digit-at-a-time path entirely.
  # Ten digits is the widest a value below 2^32 can be, and as.numeric() is
  # exact well past that.
  width <- nchar(parts, type = "bytes")
  plain <- !grepl("[^0-9]", parts, perl = TRUE) &
    width >= 1L & width <= 10L &
    (width == 1L | !startsWith(parts, "0"))
  if (any(plain)) {
    fast <- as.numeric(parts[plain])
    over <- fast > 4294967295
    high[plain] <- fast %/% 4294967296
    fast[over] <- fast[over] %% 4294967296
    value[plain] <- fast
    marks <- rep("ok", length(fast))
    marks[over] <- "overflow"
    status[plain] <- marks
  }
  if (all(plain)) {
    return(list(value = value, high = high, status = status, empty = empty))
  }

  slow <- which(!plain)
  parsed <- parse_ipv4_number_slow(parts[slow], hex = hex, octal = octal)
  value[slow] <- parsed$value
  high[slow] <- parsed$high
  status[slow] <- parsed$status
  empty[slow] <- parsed$empty
  list(value = value, high = high, status = status, empty = empty)
}

# Does a digit run hold a character its base has no digit for? `key` is the base
# as text, one per run.
has_non_digit <- function(digits, key) {
  out <- logical(length(digits))
  for (base in unique(key)) {
    at <- key == base
    out[at] <- grepl(ipv4_non_digits[[base]], digits[at], perl = TRUE)
  }
  out
}

# Take the radix prefix off each part. Leading zeros carry no value in any base,
# so they go too, which bounds the digit loop.
split_ipv4_radix <- function(parts, hex, octal) {
  n <- length(parts)
  base <- rep(10L, n)
  digits <- parts

  is_hex <- if (hex) grepl("^0[xX]", parts, perl = TRUE) else rep(FALSE, n)
  if (any(is_hex)) {
    base[is_hex] <- 16L
    digits[is_hex] <- substring(parts[is_hex], 3L)
  }
  if (octal) {
    is_octal <- !is_hex & grepl("^0[0-9]+\\z", parts, perl = TRUE)
    if (any(is_octal)) {
      base[is_octal] <- 8L
      digits[is_octal] <- substring(parts[is_octal], 2L)
    }
  }
  list(base = base, digits = sub("^0+(.)", "\\1", digits))
}

# Read digit runs of any width, one digit position at a time, modulo 2^64.
#
# A double cannot hold 64 bits, so the value is carried as two 32-bit words.
# Each stays below 2^32 and `base` is at most 16, so every product stays under
# 2^36 and is exact. `overflow` marks the runs that ever reached 2^32, whatever
# they wrapped to; at those widths it is a test the arithmetic cannot miss.
read_ipv4_digits <- function(digits, base, width) {
  n <- length(digits)
  low <- numeric(n)
  high <- numeric(n)
  invalid <- logical(n)
  overflow <- logical(n)
  maxwidth <- max(width)
  padded <- paste0(strrep("0", maxwidth - width), digits)
  for (i in seq_len(maxwidth)) {
    digit <- ipv4_digit_values[match(substr(padded, i, i), ipv4_digit_chars)]
    bad <- is.na(digit) | digit >= base
    invalid <- invalid | bad
    digit[bad] <- 0
    accumulated <- low * base + digit
    overflow <- overflow | accumulated >= 4294967296
    high <- (high * base + accumulated %/% 4294967296) %% 4294967296
    low <- accumulated %% 4294967296
  }
  list(low = low, high = high, invalid = invalid, overflow = overflow)
}

# The general case: radix prefixes, alphabet validation, and digit runs of any
# width. Correct for everything, and only reached by parts the fast path above
# declined, so there is always at least one.
parse_ipv4_number_slow <- function(parts, hex = TRUE, octal = TRUE) {
  radix <- split_ipv4_radix(parts, hex, octal)
  base <- radix$base
  digits <- radix$digits
  width <- nchar(digits)
  key <- as.character(base)

  # A digit run too long to fit below 2^32 has overflowed whatever its digits
  # are. Truncating a long run to its last few digits bounds the loop without
  # changing the wrapped result, and it only ever happens to runs this check has
  # already flagged. The loop never sees the dropped digits, so a long run is
  # checked against its alphabet here, whole, before any of it goes.
  overflow <- width > ipv4_max_digits[key]
  keep <- pmin(width, ipv4_mod_digits[key])
  long <- width > keep
  invalid <- logical(length(parts))
  if (any(long)) {
    invalid[long] <- has_non_digit(digits[long], key[long])
    digits[long] <- substring(digits[long], width[long] - keep[long] + 1L)
    width[long] <- keep[long]
  }

  read <- read_ipv4_digits(digits, base, width)
  # An empty digit run is a bare "0x". It is a zero, not a failure; the dialects
  # that dislike it say so themselves.
  status <- rep("ok", length(parts))
  status[overflow | read$overflow] <- "overflow"
  status[invalid | read$invalid] <- "not_a_number"
  list(value = read$low, high = read$high, status = status, empty = width == 0L)
}

# The text-level rules, applied before anything is split: where the literal
# ends, whether one trailing dot is dropped, and which rows that leaves with no
# parts to read. `live` marks the rows still worth splitting.
prepare_ipv4_input <- function(x, rules, codes) {
  input <- x
  live <- !is.na(input)

  # inet_aton stops at the first whitespace character and ignores the rest, so
  # "1.2.3.4 junk" is an address to it. Leading whitespace still fails, because
  # the truncation leaves nothing to parse.
  if (rules$stop_at_space) {
    input <- sub("[ \t\r\n\v\f].*$", "", input)
  }

  # WHATWG drops one trailing dot, so "1.2.3." is 1.2.0.3. A second one is still
  # an empty final part, and strsplit() would swallow it in silence, so the
  # check happens here rather than on the split parts.
  if (rules$trailing_dot) {
    dotted <- which(endsWith(input, "."))
    if (length(dotted)) {
      input[dotted] <- substr(input[dotted], 1L, nchar(input[dotted]) - 1L)
    }
  }
  present <- live & !is.na(input)
  empty <- present & !nzchar(input)
  trailing <- present & !empty & endsWith(input, ".")
  live <- present & !empty & !trailing
  mask <- integer(length(x))
  if (codes) {
    mask[empty] <- code_bit("empty_part")
    mask[trailing] <- code_bit("trailing_dot")
  }
  list(input = input, live = live, mask = mask)
}

# Judge every part of every row in one flat pass. `pos` is a part's position in
# its row, `count` how many parts that row has, and `last` marks the final one.
check_ipv4_parts <- function(flat, pos, count, last, rules, codes) {
  parsed <- parse_ipv4_number(flat, hex = rules$hex, octal = rules$octal)
  blank <- !nzchar(flat)
  nan <- parsed$status == "not_a_number"
  zeroed <- if (rules$leading_zeros) {
    FALSE
  } else {
    grepl("^0[0-9]", flat, perl = TRUE)
  }
  hexless <- if (!rules$empty_hex) {
    parsed$empty
  } else if (!is.null(rules$empty_hex_final) && !rules$empty_hex_final) {
    # inet_aton tolerates a digitless "0x" anywhere but in the final part.
    parsed$empty & last
  } else {
    FALSE
  }

  # Every part but the last is one octet; the last fills whatever is left.
  # A row with more than four parts is already rejected on arity, and its parts
  # past the fourth never reach the group sum, so pinning the lookup at four
  # only keeps an NA out of `over` -- it changes no verdict.
  bound <- rep(255, length(pos))
  bound[last] <- ipv4_final_bounds[pmin(count[last], 4L)]
  over <- parsed$value > bound
  over <- if (rules$wrap) {
    # inet_aton keeps a part in 64 bits that wrap, and range-checks what is
    # left. The whole-host number is not checked: it is cut to 32 bits.
    (over | parsed$high > 0) & !(last & count == 1L)
  } else {
    over | parsed$status == "overflow"
  }

  # One code per part, first match wins, so a part that is not a number does not
  # also report the range its garbage value happened to land outside of. A row
  # still collects every code its parts raised, which is the honest answer when
  # two parts fail for two different reasons.
  mask <- if (codes) {
    first_code(
      list(
        empty_part = blank,
        not_a_number = nan,
        leading_zero = zeroed,
        empty_hex = hexless,
        out_of_range = over
      ),
      length(flat)
    )
  }

  weight <- ipv4_weights[pos]
  weight[last] <- 1
  list(
    contribution = parsed$value * weight,
    bad = blank | nan | zeroed | hexless | over,
    mask = mask
  )
}

# Fold the parts back into their rows. Group-sum by scatter-add over the four
# possible part positions. A general grouped sum (rowsum(), tapply()) costs
# several times this, and the group sizes here are bounded by four.
sum_ipv4_parts <- function(parts, id, pos, n, codes) {
  total <- numeric(n)
  spoiled <- logical(n)
  mask <- integer(n)
  for (i in seq_len(4L)) {
    at <- which(pos == i)
    if (!length(at)) {
      next
    }
    group <- id[at]
    total[group] <- total[group] + parts$contribution[at]
    spoiled[group] <- spoiled[group] | parts$bad[at]
    if (codes) {
      # `group` is unique within one position, so this is a scatter and not a
      # reduction -- bitwOr() is what makes it accumulate across the four.
      mask[group] <- bitwOr(mask[group], parts$mask[at])
    }
  }
  list(total = total, spoiled = spoiled, mask = mask)
}

#' Parse a dotted IPv4 address
#'
#' The shared engine. Splits on `.`, parses each part, applies the per-part
#' bounds, and accumulates. The accumulation uses arithmetic (`256^(4 - i)`),
#' never `bitwShiftL()`, because R integers are signed 32-bit and shifting past
#' 2^31 returns `NA` in silence (section 11).
#'
#' @param x A character vector.
#' @param rules A list from `ipv4_rules()`.
#' @param codes Whether to collect reason codes. Off by default: the
#'   single-dialect parsers return a bare address and have nowhere to put them,
#'   so they should not pay for them. [addr_parse()] turns them on.
#'
#' @return A list with `value` (double in `[0, 2^32)`, `NA` where the dialect
#'   rejects), `ok` (logical) and, when `codes` is `TRUE`, `mask` (integer, the
#'   packed reason codes -- see R/codes.R).
#'
#' @noRd
parse_ipv4_addr <- function(x, rules, codes = FALSE) {
  n <- length(x)
  value <- rep(NA_real_, n)
  ok <- rep(FALSE, n)
  if (n == 0L) {
    return(list(value = value, ok = ok, mask = integer(n)))
  }

  prepared <- prepare_ipv4_input(x, rules, codes)
  live <- prepared$live
  mask <- prepared$mask
  if (!any(live)) {
    return(list(value = value, ok = ok, mask = mask))
  }

  # Ragged split, flattened so the parts can be parsed in one pass.
  pieces <- strsplit(prepared$input[live], ".", fixed = TRUE)
  k <- lengths(pieces)
  flat <- unlist(pieces, use.names = FALSE)
  id <- rep.int(seq_along(k), k)
  pos <- sequence(k)
  last <- pos == k[id]

  arity_ok <- k >= 1L & k <= 4L
  if (!is.null(rules$parts)) {
    arity_ok <- arity_ok & k == rules$parts
  }

  parts <- check_ipv4_parts(flat, pos, k[id], last, rules, codes)
  rows <- sum_ipv4_parts(parts, id, pos, length(k), codes)
  good <- arity_ok & !rows$spoiled
  good[is.na(good)] <- FALSE

  if (codes) {
    # Parts past the fourth never reach the group sum, so their codes are lost
    # -- which is the right answer, because the arity is the whole objection.
    row_mask <- rows$mask
    row_mask[!arity_ok] <- bitwOr(
      row_mask[!arity_ok],
      code_bit("wrong_part_count")
    )
    mask[live] <- row_mask
  }

  value[live][good] <- rows$total[good] %% 4294967296
  ok[live] <- good
  list(value = value, ok = ok, mask = mask)
}

# The rule sets. Each one is a claim about a standard or an implementation, and
# each claim is exercised by the divergence table in test-ipv4.R.
ipv4_rules <- function(hex, octal, leading_zeros, parts, trailing_dot, wrap,
                       stop_at_space, empty_hex, empty_hex_final = TRUE) {
  list(
    hex = hex, octal = octal, leading_zeros = leading_zeros, parts = parts,
    trailing_dot = trailing_dot, wrap = wrap, stop_at_space = stop_at_space,
    empty_hex = empty_hex, empty_hex_final = empty_hex_final
  )
}

rules_strict <- ipv4_rules(
  hex = FALSE, octal = FALSE, leading_zeros = FALSE, parts = 4L,
  trailing_dot = FALSE, wrap = FALSE, stop_at_space = FALSE, empty_hex = FALSE
)

rules_whatwg <- ipv4_rules(
  hex = TRUE, octal = TRUE, leading_zeros = TRUE, parts = NULL,
  trailing_dot = TRUE, wrap = FALSE, stop_at_space = FALSE, empty_hex = TRUE
)

rules_pton <- ipv4_rules(
  hex = FALSE, octal = FALSE, leading_zeros = TRUE, parts = 4L,
  trailing_dot = FALSE, wrap = FALSE, stop_at_space = FALSE, empty_hex = FALSE
)

rules_aton <- ipv4_rules(
  hex = TRUE, octal = TRUE, leading_zeros = TRUE, parts = NULL,
  trailing_dot = FALSE, wrap = TRUE, stop_at_space = TRUE, empty_hex = TRUE,
  empty_hex_final = FALSE
)

# glibc 2.36 and musl 1.2.5, measured by data-raw/oracle-libc-linux.sh. Both
# reject the overflow and the digitless "0x" that Apple accepts, and they differ
# from each other by one flag: glibc stops at whitespace as Apple does, and musl
# rejects it. Their `inet_pton` accepts exactly what `rules_strict` does, so it
# gets no rule set of its own.
rules_aton_glibc <- ipv4_rules(
  hex = TRUE, octal = TRUE, leading_zeros = TRUE, parts = NULL,
  trailing_dot = FALSE, wrap = FALSE, stop_at_space = TRUE, empty_hex = FALSE
)

rules_aton_musl <- ipv4_rules(
  hex = TRUE, octal = TRUE, leading_zeros = TRUE, parts = NULL,
  trailing_dot = FALSE, wrap = FALSE, stop_at_space = FALSE, empty_hex = FALSE
)

# A 32-bit value as the signed word the record stores. 2^31 lands on
# NA_integer_, which is the 0x80000000 bit pattern and not missingness
# (section 5.1.1) -- so `addr_aton("2147483648")` is 128.0.0.0 and equals
# itself.
ipv4_word <- function(value) {
  signed <- value - (value >= 2147483648) * 4294967296
  suppressWarnings(as.integer(signed))
}

# Run the IPv4 engine over everything except `skip`, unless the rule set is one
# that could still accept a skipped row. Rows not parsed come back rejected,
# which is what they would have been anyway.
parse_ipv4_skipping <- function(x, rules, skip, codes = FALSE) {
  if (rules$stop_at_space || !any(skip)) {
    return(parse_ipv4_addr(x, rules, codes = codes))
  }
  n <- length(x)
  at <- which(!skip)
  parsed <- parse_ipv4_addr(x[at], rules, codes = codes)
  value <- rep(NA_real_, n)
  ok <- logical(n)
  mask <- integer(n)
  value[at] <- parsed$value
  ok[at] <- parsed$ok
  mask[at] <- parsed$mask
  list(value = value, ok = ok, mask = mask)
}

ipv4_address <- function(parsed) {
  n <- length(parsed$ok)
  new_raddr_address(
    w1 = integer(n),
    w2 = integer(n),
    w3 = integer(n),
    w4 = ipv4_word(parsed$value),
    family = factor(
      ifelse(parsed$ok, "v4", NA_character_),
      levels = addr_families
    ),
    zone = rep(NA_character_, n)
  )
}

# The IPv4 and IPv6 grammars are disjoint, so a dialect is the two engines side
# by side rather than one engine that branches. IPv6 is asked only about rows
# the IPv4 rules declined *and* that contain a colon, which is both an exact
# filter -- no IPv6 literal is colon-free -- and a cheap one.
#
# The colon test alone would not be exact: `inet_aton` stops at the first
# whitespace character, so "1.2.3.4 :5" is an IPv4 address carrying a colon.
# Asking IPv4 first and IPv6 only about its leftovers keeps that row IPv4.
#
# That whitespace quirk is also the *only* way an IPv4 rule set can accept a
# colon, so every other one is spared looking at the IPv6 rows at all. On a
# vector of IPv6 literals that is most of the IPv4 engine's work removed.
parse_dialect <- function(x, rules, rules6 = NULL,
                          call = rlang::caller_env()) {
  text <- read_text(x, call = call)$text
  parse_dialect_full(text, rules, rules6, codes = FALSE)$address
}

# The same engine, returning the reason codes alongside. The single-dialect
# parsers return a bare `raddr_address` (section 6.1) and have nowhere to put a
# mask, so they ask for none and pay for nothing; `addr_parse()` and the
# accessors that resolve a Linux dialect ask for both.
parse_dialect_full <- function(x, rules, rules6 = NULL, codes = FALSE) {
  colon <- grepl(":", x, fixed = TRUE) & !is.na(x)
  parsed <- parse_ipv4_skipping(x, rules, skip = colon, codes = codes)
  out <- ipv4_address(parsed)
  mask <- parsed$mask

  if (is.null(rules6)) {
    # An AF_INET-only dialect has no reading of a colon literal to object to, so
    # its codes for one are noise. `settle_mask()` clears them.
    return(list(address = out, mask = mask))
  }

  candidate <- is.na(field(out, "family")) & colon
  if (!any(candidate)) {
    return(list(address = out, mask = mask))
  }
  parsed6 <- parse_ipv6_addr(x[candidate], rules6, codes = codes)
  out <- vec_assign(out, candidate, ipv6_address(parsed6))
  mask[candidate] <- parsed6$mask
  list(address = out, mask = mask)
}
