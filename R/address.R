# The raddr_address type.
# See docs/architecture.md sections 5.1, 5.1.1 and 5.1.2.

#' The address families raddr distinguishes
#'
#' Three states, not two. `parse("::ffff:127.0.0.1")` must not equal
#' `parse("127.0.0.1")`, so the 4-in-6 form is its own family rather than an
#' IPv6 address that happens to sit in `::ffff:0:0/96`.
#'
#' @noRd
addr_families <- c("v4", "v6", "v6_4in6")

# Sort rank per family (O3). IPv4 sorts before IPv6, and the 4-in-6 form ranks
# with IPv6 because it is an IPv6 address.
addr_family_ranks <- c(v4 = 0L, v6 = 1L, v6_4in6 = 1L)

#' An IP address vector
#'
#' `raddr_address()` builds a vector of IP addresses from raw 32-bit words. It
#' is a low-level constructor: it does no parsing and accepts whatever bits it
#' is given. Parsing text into addresses is the job of [addr_parse()] and the
#' single-dialect shortcuts in [dialects].
#'
#' @section Storage:
#'
#' A [vctrs::new_rcrd()] with six fields:
#'
#' \describe{
#'   \item{`w1`-`w4`}{Four 32-bit words as `integer`, most significant first
#'     (big-endian). An IPv4 address occupies `w4` and leaves `w1`-`w3` zero.}
#'   \item{`family`}{A factor with levels `"v4"`, `"v6"` and `"v6_4in6"`.
#'     `NA` marks a **missing address** -- see below.}
#'   \item{`zone`}{The RFC 4007 zone ID, or `NA` when the address carries none.
#'     Never stored in the address bits.}
#' }
#'
#' @section Missingness lives in `family`:
#'
#' R reserves the bit pattern `0x80000000` as `NA_integer_`, so a word cannot
#' use `NA` to mean "absent" without also losing the one address that has that
#' pattern. raddr therefore reads a word as raw bits and nothing else:
#' `NA_integer_` in `w1`-`w4` means the pattern `0x80000000`, not missingness.
#'
#' A row is a missing address if and only if its `family` is `NA`, and `is.na()`
#' reports exactly that.
#'
#' The consequence a caller can see is that `128.0.0.0` compares equal to
#' itself, which is not true of every R package that stores addresses this way.
#'
#' @section Equality:
#'
#' Equality is over the 128 bits and the family, and nothing else. The **zone
#' does not participate**: `fe80::1%lo0` equals `fe80::1%en0`, because they are
#' the same address named on two interfaces. Query [addr_zone()] when the
#' interface matters.
#'
#' `unique()` and `duplicated()` of an address vector follow the same rule. So
#' do `match()`, `%in%`, `merge()`, `setdiff()` and `intersect()` from R 4.2.0
#' on.
#' **On R 4.1 their answer is wrong for every address**: base R compares the
#' stored fields there, not the addresses. Use [vctrs::vec_in()] and
#' [vctrs::vec_match()], which work everywhere.
#'
#' `factor()` compares the text, and the text has the zone in it.
#' `unique()` and `duplicated()` of a data frame with more than one column see
#' the zone too.
#'
#' Compare addresses with addresses. `x %in% "fe80::1%en0"` compares with text,
#' and an address is matched to text by its canonical spelling without a zone,
#' so text with a zone matches nothing. Read the text first, for example with
#' [addr_pton()].
#'
#' @section Grouping rows by address:
#'
#' In base R, group by the text: `split(df, format(df$ip))`. `split()`, `ave()`,
#' `table()` and `tapply()` read an address vector as a list of its fields, and
#' give wrong groups or an error. `format()` writes the zone, so addresses that
#' differ only by zone are two groups; [vctrs::vec_group_id()] numbers the
#' groups that `==` makes. The three other vectors of this package behave the
#' same: use [addr_input()] or one reading of a parse record, and one field of a
#' classification.
#'
#' `rbind()` doesn't work on a data frame with such a column. Use
#' [vctrs::vec_rbind()], or `bind_rows()` from dplyr.
#'
#' @section Ordering:
#'
#' Ordering is **total**, so [sort()] and [`order()`][base::order] work on a
#' vector mixing families: IPv4 sorts before IPv6, and the 4-in-6 form sorts
#' with IPv6 by its full 128 bits. Ordering agrees with equality -- `x == y`
#' implies `vctrs::vec_compare(x, y)` is `0`.
#'
#' @param w1,w2,w3,w4 Integer vectors of 32-bit words, most significant first.
#'   Interpreted as raw bit patterns: `NA_integer_` means `0x80000000`. A word
#'   that is left out is 0. An IPv4 address uses `w4` alone.
#' @param family A character or factor vector of `"v4"`, `"v6"` or `"v6_4in6"`.
#'   `NA` marks a missing address. Required with any word. `"v6"` and
#'   `"v6_4in6"` both mean 128 bits, and the bits say which of the two it is, as
#'   when a literal is parsed.
#' @param zone A character vector of RFC 4007 zone IDs, `NA` where absent.
#'
#' @return A `raddr_address` vector.
#'
#' @examples
#' # 127.0.0.1 lives in w4
#' raddr_address(0L, 0L, 0L, 2130706433L, "v4")
#'
#' # The zone travels alongside the bits, not inside them
#' addr_zone(raddr_address(-25165824L, 0L, 0L, 1L, "v6", zone = "lo0"))
#'
#' # Grouping in base R goes by the text
#' ip <- addr_strict(c("1.1.1.1", "2.2.2.2", "1.1.1.1"))
#' split(1:3, format(ip))
#'
#' @export
raddr_address <- function(w1 = integer(),
                          w2 = integer(),
                          w3 = integer(),
                          w4 = integer(),
                          family = character(),
                          zone = NA_character_) {
  # With nothing given this is the empty vector. Otherwise recycling against an
  # argument left at its empty default would drop every row, so a word left out
  # is zero and a family left out is an error (#39).
  left <- c(missing(w1), missing(w2), missing(w3), missing(w4))
  if (!all(left) || !missing(family)) {
    if (missing(family)) {
      abort(
        "`family` is missing: \"v4\", or \"v6\" for 128 bits.",
        class = "raddr_error_family"
      )
    }
    if (left[[1L]]) w1 <- 0L
    if (left[[2L]]) w2 <- 0L
    if (left[[3L]]) w3 <- 0L
    if (left[[4L]]) w4 <- 0L
  }
  w1 <- cast_argument(w1, integer(), "w1")
  w2 <- cast_argument(w2, integer(), "w2")
  w3 <- cast_argument(w3, integer(), "w3")
  w4 <- cast_argument(w4, integer(), "w4")
  zone <- cast_argument(zone, character(), "zone")

  if (is.factor(family)) {
    family <- as.character(family)
  }
  family <- cast_argument(family, character(), "family")
  unknown <- !is.na(family) & !family %in% addr_families
  if (any(unknown)) {
    abort(
      c(
        "`family` must be one of \"v4\", \"v6\" or \"v6_4in6\".",
        x = sprintf("Unknown value: %s.", quote_text(family[unknown][[1]]))
      ),
      class = "raddr_error_family"
    )
  }

  fields <- vec_recycle_common(w1, w2, w3, w4, family, zone)
  words <- lapply(fields[1:4], widen_word)
  family <- fields[[5L]]
  outside <- !is.na(family) & family == "v4" &
    (words[[1L]] != 0 | words[[2L]] != 0 | words[[3L]] != 0)
  if (any(outside)) {
    abort(
      c(
        "A \"v4\" address has its 32 bits in `w4`; `w1` to `w3` must be 0.",
        x = sprintf("Element %d has other bits set.", which(outside)[[1L]])
      ),
      class = "raddr_error_family"
    )
  }
  new_raddr_address(
    w1 = fields[[1L]],
    w2 = fields[[2L]],
    w3 = fields[[3L]],
    w4 = fields[[4L]],
    family = words_family(
      words, unname(c(v4 = 32L, v6 = 128L, v6_4in6 = 128L)[family])
    ),
    zone = fields[[6L]]
  )
}

new_raddr_address <- function(w1 = integer(),
                              w2 = integer(),
                              w3 = integer(),
                              w4 = integer(),
                              family = factor(levels = addr_families),
                              zone = character()) {
  new_rcrd(
    list(w1 = w1, w2 = w2, w3 = w3, w4 = w4, family = family, zone = zone),
    class = "raddr_address"
  )
}

#' Test whether an object is a `raddr_address`
#'
#' @param x An object.
#'
#' @return A single `TRUE` or `FALSE`.
#'
#' @examples
#' is_raddr_address(raddr_address(0L, 0L, 0L, 1L, "v4"))
#' is_raddr_address("127.0.0.1")
#'
#' @export
is_raddr_address <- function(x) {
  inherits(x, "raddr_address")
}

#' Read the family of an address
#'
#' @param x A `raddr_address` vector.
#'
#' @return A factor with levels `"v4"`, `"v6"` and `"v6_4in6"`, `NA` for missing
#'   addresses.
#'
#' @examples
#' addr_family(raddr_address(0L, 0L, 0L, 1L, "v4"))
#'
#' @export
addr_family <- function(x) {
  check_raddr_address(x)
  field(x, "family")
}

#' Read the zone ID of an address
#'
#' The RFC 4007 zone ID is stored alongside the address bits, never inside them,
#' and it does not participate in equality. Two addresses that differ only by
#' zone compare equal; this is how you tell them apart.
#'
#' @param x A `raddr_address` vector.
#'
#' @return A character vector, `NA` where the address carries no zone.
#'
#' @examples
#' a <- raddr_address(-25165824L, 0L, 0L, 1L, "v6", zone = "lo0")
#' b <- raddr_address(-25165824L, 0L, 0L, 1L, "v6", zone = "en0")
#' a == b
#' addr_zone(a) == addr_zone(b)
#'
#' @export
addr_zone <- function(x) {
  check_raddr_address(x)
  field(x, "zone")
}

check_raddr_address <- function(x, arg = "x") {
  if (!is_raddr_address(x)) {
    abort(
      sprintf(
        "`%s` must be a <raddr_address> vector, not %s.",
        arg,
        escape_text(class(x)[[1L]])
      ),
      class = "raddr_error_type"
    )
  }
  invisible(x)
}

# --- How an address is stored (section 5.1) -----------------------------------
#
# This is the only place that knows it. An address is four integer words, and a
# word is a raw bit pattern in which `NA_integer_` is 0x80000000. Every bitwise
# operator in R reads that pattern as missing, so the rest of the package works
# on unsigned doubles instead, which are exact to 2^53, and gets them here:
# unpack an address, build one, decide its family, read a range of its bits.

# A stored word as an unsigned double. The mapping is uniform: a negative word
# gains 2^32, and `NA_integer_`, the pattern 0x80000000, is 2^31.
widen_word <- function(w) {
  d <- as.double(w)
  if (anyNA(w)) {
    d[is.na(w)] <- 2147483648
  }
  d + (d < 0) * 4294967296
}

# And back. 2^31 lands on `NA_integer_`, which is how the pattern is stored and
# not missingness, so `addr_aton("2147483648")` is 128.0.0.0 and equals itself.
# It is written deliberately: `as.integer(-2147483648)` gives the same NA with a
# warning, and a check that promotes warnings to errors would fail on it. A
# missing value stays NA, which its row's missing family makes harmless.
narrow_word <- function(d) {
  signed <- d - (d >= 2147483648) * 4294967296
  pattern <- which(signed == -2147483648)
  if (length(pattern)) {
    signed[pattern] <- NA_real_
  }
  as.integer(signed)
}

# Unpack: one word of every address, or all four, most significant first. An
# IPv4 address is word 4, and its other three are zero.
address_word <- function(x, k) {
  widen_word(field(x, c("w1", "w2", "w3", "w4")[[k]]))
}

address_words <- function(x) {
  lapply(1:4, function(k) address_word(x, k))
}

# Build from four unsigned words and a width in bits. Rows whose `bits` is NA
# are missing addresses. Their words never escape, because missingness lives in
# `family` and every proxy blanks those rows (section 5.1.1).
words_to_addr <- function(w, bits, zone = rep(NA_character_, length(bits))) {
  new_raddr_address(
    w1 = narrow_word(w[[1L]]),
    w2 = narrow_word(w[[2L]]),
    w3 = narrow_word(w[[3L]]),
    w4 = narrow_word(w[[4L]]),
    family = words_family(w, bits),
    zone = zone
  )
}

# Build IPv4 from one number each, missing where `value` is NA. The same thing
# as `words_to_addr()` without narrowing three columns of zeros.
ipv4_to_addr <- function(value) {
  n <- length(value)
  new_raddr_address(
    w1 = integer(n),
    w2 = integer(n),
    w3 = integer(n),
    w4 = narrow_word(value),
    family = factor(
      ifelse(is.na(value), NA_character_, "v4"),
      levels = addr_families
    ),
    zone = rep(NA_character_, n)
  )
}

# The width gives IPv4 or IPv6, and the bits decide the 4-in-6 family, exactly
# as Go's net/netip decides it: an address in ::ffff:0:0/96, however it was
# spelled or decoded.
words_family <- function(w, bits) {
  family <- rep(NA_character_, length(bits))
  is_v4 <- !is.na(bits) & bits == 32L
  is_v6 <- !is.na(bits) & bits == 128L
  family[is_v4] <- "v4"
  family[is_v6] <- ifelse(
    w[[1L]][is_v6] == 0 & w[[2L]][is_v6] == 0 & w[[3L]][is_v6] == 65535,
    "v6_4in6",
    "v6"
  )
  factor(family, levels = addr_families)
}

# Which rows are 32 bits wide and which 128. The 4-in-6 form is 128. A missing
# address is in neither.
family_masks <- function(family) {
  known <- !is.na(family)
  is_v4 <- known & family == "v4"
  list(v4 = is_v4, v6 = known & !is_v4)
}

# Read a range: the value of bits [offset, offset + len) of each address
# selected by `at`, most significant bit of the 128-bit address being bit 0.
#
# A field may straddle a word boundary -- 6to4's V4ADDR is bits 16-47 and
# RFC 6052's /64 segment is bits 72-103 -- so this walks the words the field
# touches, most significant first, and accumulates.
read_bits <- function(words, offset, len, at) {
  first <- offset %/% 32L
  last <- (offset + len - 1L) %/% 32L

  value <- numeric(length(at))
  for (w in first:last) {
    lo <- max(offset, 32L * w)
    hi <- min(offset + len, 32L * (w + 1L))
    # Drop the bits below the field, then the bits above it. Never
    # bitwShiftR()/bitwAnd(): see above.
    part <- (words[[w + 1L]][at] %/% 2^(32L * (w + 1L) - hi)) %% 2^(hi - lo)
    value <- value * 2^(hi - lo) + part
  }
  value
}

# --- The comparison proxies (section 5.1.1) ----------------------------------
#
# A 32-bit word has 2^32 bit patterns; R's integer can distinguish 2^32 - 1 of
# them, because it spends `0x80000000` on NA_integer_. Comparing the words as
# integers therefore loses one address per word position, which is a live bug in
# at least one CRAN package. Both proxies below recover that address, by
# different routes, because equality and ordering want different things.
#
# The proxies are transient; storage stays four bytes per word either way.

# Equality does not need magnitudes, only distinctness, so it stays in integer
# and lifts the collision into a separate column: each word's `0x80000000` rows
# are flattened to 0 and recorded as a bit in `pattern`. Integers hash and
# compare faster than doubles, and the common case -- no word holding the
# pattern -- allocates `pattern` as a zero vector and copies no word at all.
addr_proxy_equal <- function(x) {
  w1 <- field(x, "w1")
  w2 <- field(x, "w2")
  w3 <- field(x, "w3")
  w4 <- field(x, "w4")
  code <- as.integer(field(x, "family"))
  n <- length(code)

  if (anyNA(w1) || anyNA(w2) || anyNA(w3) || anyNA(w4)) {
    pattern <- is.na(w1) + 2L * is.na(w2) + 4L * is.na(w3) + 8L * is.na(w4)
    w1[is.na(w1)] <- 0L
    w2[is.na(w2)] <- 0L
    w3[is.na(w3)] <- 0L
    w4[is.na(w4)] <- 0L
  } else {
    pattern <- integer(n)
  }

  # The family code leads, so that `0.0.0.0` and `::` -- identical bits,
  # different families -- are not equal.
  out <- vctrs::new_data_frame(
    list(code = code, w1 = w1, w2 = w2, w3 = w3, w4 = w4, pattern = pattern),
    n = n
  )
  blank_missing(out, code)
}

# Ordering needs the *unsigned* reading of each word, so this widens them. It
# leads with the family rank, so IPv4 sorts before IPv6 (O3), and
# breaks ties on the family code, so ordering stays consistent with equality
# rather than calling two unequal addresses equal.
addr_proxy_compare <- function(x) {
  code <- as.integer(field(x, "family"))
  out <- vctrs::new_data_frame(
    list(
      rank = unname(addr_family_ranks[code]),
      w1 = widen_word(field(x, "w1")),
      w2 = widen_word(field(x, "w2")),
      w3 = widen_word(field(x, "w3")),
      w4 = widen_word(field(x, "w4")),
      code = code
    ),
    n = length(code)
  )
  blank_missing(out, code)
}

# A missing address is one whose family is NA. Blanking every proxy column for
# those rows is what makes is.na(), == and sort() agree about them.
blank_missing <- function(proxy, code) {
  if (anyNA(code)) {
    proxy[is.na(code), ] <- NA
  }
  proxy
}

#' @export
vec_proxy_equal.raddr_address <- function(x, ...) {
  addr_proxy_equal(x)
}

#' @export
vec_proxy_compare.raddr_address <- function(x, ...) {
  addr_proxy_compare(x)
}

# What base match() compares, and with it %in%, merge(), setdiff() and
# intersect(): the canonical text without the zone, so that they give the answer
# of `==` (#32). Without a method, match() compares as.character(), which writes
# the zone. The generic is new in R 4.2.0, and registering a method for one that
# does not exist stops the package from loading, hence the condition.
#' @exportS3Method NULL
#' @rawNamespace if (getRversion() >= "4.2.0") S3method(mtfrm, raddr_address)
mtfrm.raddr_address <- function(x) {
  field(x, "zone") <- rep(NA_character_, vec_size(x))
  addr_format(x)
}

# --- Printing ----------------------------------------------------------------

# Text from outside, a zone included, is escaped as print() escapes a string
# before raddr writes it with cat() or puts it in a message. Written raw, its
# control characters would reach the terminal (#27). Only what is shown is
# escaped: format() and as.character() return the zone as written.
#
# A long text is cut before it is escaped, and "..." at the end, after a closing
# quotation mark, says so. No address or block comes near the limit.
quote_text <- function(x) {
  escape_text(x, quote = "\"")
}

escape_text <- function(x, quote = "", na.encode = TRUE) {
  long <- is_long_text(x)
  x[long] <- cut_text(x[long])
  out <- encodeString(x, quote = quote, na.encode = na.encode)
  out[long] <- paste0(out[long], "...")
  out
}

# For text that something else escapes, as print() and deparse() do.
shorten_text <- function(x) {
  long <- is_long_text(x)
  x[long] <- paste0(cut_text(x[long]), "...")
  x
}

shown_max_bytes <- 200L

is_long_text <- function(x) {
  is.character(x) & !is.na(x) & nchar(x, "bytes") > shown_max_bytes
}

cut_text <- function(x) {
  vapply(x, cut_one_text, character(1L), USE.NAMES = FALSE)
}

# The first `shown_max_bytes` bytes of a longer text. In what can be UTF-8, a
# character that starts in them and ends after them is left out whole.
cut_one_text <- function(s) {
  bytes <- charToRaw(s)
  end <- shown_max_bytes
  if (!Encoding(s) %in% c("latin1", "bytes")) {
    end <- if (Encoding(s) == "unknown" && is_other_multibyte()) {
      whole_native_end(bytes, end)
    } else {
      whole_characters_end(bytes, end)
    }
  }
  out <- rawToChar(bytes[seq_len(end)])
  Encoding(out) <- Encoding(s)
  out
}

# Where to cut UTF-8 so that no character is divided: at `end`, or before the
# character that goes on after it. Its first byte is one of the last three, and
# says how many it has: two from 0xc0, three from 0xe0, four from 0xf0. In text
# that is not valid, more bytes from 0x80 to 0xbf can follow than it says.
whole_characters_end <- function(bytes, end) {
  inner <- function(byte) byte >= as.raw(0x80) & byte < as.raw(0xc0)
  last <- end - 0:2
  start <- last[!inner(bytes[last])]
  if (!inner(bytes[end + 1L]) || !length(start)) {
    return(end)
  }
  start <- start[[1L]]
  size <- 1L + sum(bytes[start] >= as.raw(c(0xc0, 0xe0, 0xf0)))
  if (start + size - 1L > end) start - 1L else end
}

# A session in Shift-JIS, EUC-JP, GBK and the like. Only R can tell there where
# an unmarked character ends: the longest valid start is the one to show.
is_other_multibyte <- function() {
  l10n_info()[["MBCS"]] && !l10n_info()[["UTF-8"]]
}

whole_native_end <- function(bytes, end) {
  for (at in end - 0:3) {
    if (validEnc(rawToChar(bytes[seq_len(at)]))) {
      return(at)
    }
  }
  end
}

# The canonical rendering lives in R/format.R.
#' @export
format.raddr_address <- function(x, ...) {
  addr_format(x)
}

#' @export
obj_print_data.raddr_address <- function(x, ...) {
  if (vec_size(x) == 0L) {
    return(invisible(x))
  }
  print(shorten_text(format(x)), quote = FALSE)
  invisible(x)
}

# A tibble writes what format() returns as it is, so its two views of a column
# get the escaped text from here (#28), a long zone cut. Otherwise they match
# pillar's defaults: right-aligned, and never shortened to fit. pillar is only
# suggested; both methods are registered when it loads.
#' @exportS3Method pillar::pillar_shaft
pillar_shaft.raddr_address <- function(x, ...) {
  pillar::new_pillar_shaft_simple(escaped_format(x), align = "right")
}

#' @exportS3Method pillar::format_glimpse
format_glimpse.raddr_address <- function(x, ...) {
  escaped_format(x)
}

# A missing address stays NA, for pillar to style in a column.
escaped_format <- function(x) {
  escape_text(format(x), na.encode = FALSE)
}

#' @export
as.character.raddr_address <- function(x, ...) {
  format(x, ...)
}

#' @export
vec_ptype_abbr.raddr_address <- function(x, ...) {
  "addr"
}

#' @export
vec_ptype_full.raddr_address <- function(x, ...) {
  "raddr_address"
}

# --- Coercion ----------------------------------------------------------------

#' @export
vec_ptype2.raddr_address.raddr_address <- function(x, y, ...) {
  x
}

#' @export
vec_cast.raddr_address.raddr_address <- function(x, to, ...) {
  x
}
