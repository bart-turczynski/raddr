# Containment: is this address inside that block? See docs/architecture.md
# section 6.3.
#
# `addr_within_any()` asks R/classify.R's matcher which block holds an address
# and keeps only whether there is one, so there is a single search over blocks,
# measured in sections 11.1.5 and 11.1.6. `addr_within()` compares each address
# with its own block and searches nothing. That comparison is kept apart on
# purpose, to hold the search against. The two share the arithmetic on a prefix,
# which the tests check against bit strings instead (`slow_prefix_match()`).
#
# Same constraint as R/classify.R and for the same reason: no `bitwAnd`
# anywhere. See R/address.R.

# No CIDR block has a character outside ASCII. This looks at the bytes, before
# anything reads them as text: a stray byte stops R's own regex functions with
# an error that is not raddr's, and names no row (#31).
check_ascii_blocks <- function(blocks, arg) {
  at <- grep("[\\x80-\\xff]", blocks, perl = TRUE, useBytes = TRUE)
  if (length(at)) {
    i <- at[[1L]]
    abort(
      c(
        sprintf("`%s` contains a block with a character outside ASCII.", arg),
        x = sprintf("%s.", quote_text(blocks[[i]])),
        i = "Look for a space or a digit that is not the plain one."
      ),
      class = "raddr_error_block",
      row = i
    )
  }
}

# The one reader of block text, for a caller's blocks and for raddr's own tables
# alike (#17). It returns a prefix table as the matcher knows one: the space
# each block lives in, its prefix length, and the four words of its base
# address. `blocks` is text, because raddr has no prefix type -- section 6.6 is
# about the function-name prefix, and a `raddr_prefix` is not in v0.1.
#
# Everything here errors rather than returning NA, which is the opposite of what
# the decoders in R/encoding.R do, and deliberately. A block is not data being
# read, it is the *question being asked*: a denylist entry that silently matches
# nothing is a hole in the denylist, and the caller has no way to notice. A
# missing address is still a missing answer -- that part is unchanged. The
# condition carries the number of the first bad row as `row`.
parse_within_blocks <- function(blocks, arg = "blocks") {
  if (is.factor(blocks)) {
    blocks <- as.character(blocks)
  }
  if (!is.character(blocks)) {
    abort(
      sprintf(
        "`%s` must be a character vector of CIDR blocks, not %s.",
        arg, encodeString(class(blocks)[[1L]])
      ),
      class = "raddr_error_type"
    )
  }

  check_ascii_blocks(blocks, arg)
  blocks <- trimws(blocks)
  if (anyNA(blocks)) {
    abort(
      c(
        sprintf("`%s` must not contain missing values.", arg),
        i = "A block is the question being asked, so it cannot be unknown."
      ),
      class = "raddr_error_block",
      row = which(is.na(blocks))[[1L]]
    )
  }

  at <- regexpr("/", blocks, fixed = TRUE)
  if (any(at == -1L)) {
    i <- which(at == -1L)[[1L]]
    abort(
      c(
        sprintf("`%s` needs a prefix length on every block.", arg),
        x = sprintf("%s has none.", quote_text(blocks[[i]])),
        i = "A single address is a host route: write `/32` or `/128`."
      ),
      class = "raddr_error_block",
      row = i
    )
  }

  text <- substr(blocks, 1L, at - 1L)
  # `addr_strict()`, not `addr_pton()`, and the difference matters exactly here.
  # A block is a *specification*, so it has to mean one thing everywhere:
  # `addr_pton()` models Apple libc, which strips leading zeros, so it reads
  # "010.0.0.0/8" as 10.0.0.0/8 while glibc's `inet_pton()` rejects the same
  # text (section 3.2). A denylist entry that means different blocks on
  # different machines is worse than one that is refused. `addr_strict()` is the
  # RFC grammar -- what Python, Go and Rust accept -- and it is where CIDR text
  # is written in the first place.
  base <- addr_strict(text)
  if (anyNA(base)) {
    i <- which(is.na(base))[[1L]]
    abort(
      c(
        sprintf("`%s` contains a block whose address does not parse.", arg),
        x = sprintf("%s.", quote_text(blocks[[i]])),
        i = paste(
          "Blocks are read by the RFC grammar, as `addr_strict()` reads an",
          "address: no leading zeros, no octal, no short form."
        )
      ),
      class = "raddr_error_block",
      row = i
    )
  }

  family <- field(base, "family")
  space <- ifelse(family == "v4", "v4", "v6")
  width <- ifelse(space == "v4", 32L, 128L)

  len_text <- substring(blocks, at + 1L)
  len <- suppressWarnings(as.integer(len_text))
  bad_len <- is.na(len) | len < 0L | len > width |
    !grepl("^[0-9]+$", len_text)
  if (any(bad_len)) {
    i <- which(bad_len)[[1L]]
    abort(
      c(
        sprintf("`%s` contains a prefix length that is not one.", arg),
        x = sprintf("%s.", quote_text(blocks[[i]])),
        i = sprintf(
          "An %s prefix length is 0 to %d.",
          if (space[[i]] == "v4") "IPv4" else "IPv6", width[[i]]
        )
      ),
      class = "raddr_error_block",
      row = i
    )
  }

  words <- address_words(base)

  # Host bits set is refused rather than masked away. `192.168.1.1/24` is either
  # a typo for the network or a host someone meant to write `/32`, and guessing
  # which is the kind of silent reinterpretation section 6.5.2 refuses for a
  # double above 2^53. Python's `ip_network()` refuses it too; the error names
  # the masked form so the fix is a copy and paste.
  masked <- mask_words(words, len, space)
  set <- rep(FALSE, length(len))
  for (k in seq_len(4L)) {
    set <- set | masked[[k]] != words[[k]]
  }
  if (any(set)) {
    i <- which(set)[[1L]]
    suggestion <- words_to_addr(
      lapply(masked, function(w) w[[i]]),
      if (space[[i]] == "v4") 32L else 128L
    )
    abort(
      c(
        sprintf("`%s` contains a block with host bits set.", arg),
        x = sprintf("%s.", quote_text(blocks[[i]])),
        i = sprintf(
          'Did you mean "%s/%d"?', addr_format(suggestion), len[[i]]
        )
      ),
      class = "raddr_error_block",
      row = i
    )
  }

  list(
    space = space,
    prefix_len = len,
    w1 = field(base, "w1"),
    w2 = field(base, "w2"),
    w3 = field(base, "w3"),
    w4 = field(base, "w4")
  )
}

# The base address with everything below the prefix cleared, as unsigned
# doubles. Division and multiplication, never bitwShiftL: see the header.
#
# Vectorized over rows whose spaces differ, because a denylist holds both
# families at once. IPv4 lives in `w4` alone (section 5.1), so an IPv4 row's
# first three words are outside its prefix arithmetic entirely and are left
# alone -- the reader has already made them zero.
mask_words <- function(words, len, space) {
  is_v4 <- space == "v4"
  out <- vector("list", 4L)
  for (k in seq_len(4L)) {
    bits <- pmin(pmax(len - 32L * (k - 1L), 0L), 32L)
    bits[is_v4] <- if (k == 4L) pmin(pmax(len[is_v4], 0L), 32L) else 32L
    divisor <- 2^(32 - bits)
    out[[k]] <- (words[[k]] %/% divisor) * divisor
  }
  out
}

#' Is an address inside a block?
#'
#' `addr_within()` tests each address against the block in the same position;
#' `addr_within_any()` tests each address against **every** block and answers
#' whether any of them contains it. The second is the denylist question.
#'
#' @section The family decides the space, and 4-in-6 is IPv6:
#'
#' An IPv4 address is never inside an IPv6 block and an IPv6 address is never
#' inside an IPv4 one, so those pairs are `FALSE` rather than an error -- a
#' mixed denylist is an ordinary thing to hold. A `v6_4in6` address such as
#' `::ffff:192.0.2.1` searches the **IPv6** space: it is inside
#' `::ffff:0:0/96` and it is *not* inside `192.0.2.0/24`, because it is a
#' 128-bit address that happens to embed an IPv4 one. That embedding is a
#' separate fact, reported by [addr_embeddings()]; testing the address it
#' contains means naming that address. This is the width rule of
#' [addr_to_bytes()] in its containment form.
#'
#' @section A block is the question, so a bad block is an error:
#'
#' The decoders elsewhere in raddr return a missing value for input they cannot
#' read. Blocks are the exception, because a block is not data being read -- it
#' is the question being asked. A denylist entry that silently matched nothing
#' would be a hole in the denylist that the caller has no way to see. So a
#' malformed block, a missing one, a prefix length outside `0:32` or `0:128`,
#' and a block with **host bits set** all error, and the message names the fix.
#'
#' `192.168.1.1/24` is refused rather than masked to `192.168.1.0/24`, because
#' it is equally likely to be a host someone meant to write `/32`. A missing
#' *address* is still a missing answer: `NA`, never `FALSE`.
#'
#' @param x A `raddr_address` vector.
#' @param blocks A character vector of CIDR blocks, `"10.0.0.0/8"` or
#'   `"2001:db8::/32"`. The address part is read by the RFC grammar, as
#'   [addr_strict()] reads one, so that a block means the same thing on every
#'   platform. For `addr_within()` it is recycled against `x`.
#'
#' @return A logical vector, `NA` where the address is missing. For
#'   `addr_within_any()` it has the length of `x`. For `addr_within()` it has the
#'   common length of `x` and `blocks`, so one address and two blocks give two
#'   values.
#'
#' @seealso [addr_classify()] for what the IANA registry says about an address,
#'   which is the question to ask when the blocks would have come from there.
#'
#' @examples
#' a <- addr_pton(c("10.1.2.3", "192.0.2.1", "2001:db8::1", "::ffff:10.0.0.1"))
#'
#' addr_within_any(a, c("10.0.0.0/8", "2001:db8::/32"))
#'
#' # Recycled, one block per address
#' addr_within(a, "10.0.0.0/8")
#'
#' # A 4-in-6 address is an IPv6 address: it is in the mapped block and not in
#' # the IPv4 block whose address it embeds
#' addr_within_any(addr_pton("::ffff:10.0.0.1"), "10.0.0.0/8")
#' addr_within_any(addr_pton("::ffff:10.0.0.1"), "::ffff:0:0/96")
#'
#' # A /0 covers its own space and nothing else
#' addr_within_any(a, "0.0.0.0/0")
#'
#' @export
addr_within_any <- function(x, blocks) {
  check_raddr_address(x)
  parsed <- parse_within_blocks(blocks)
  out <- !is.na(prefix_match_index(x, build_prefix_index(parsed)))
  out[is.na(field(x, "family"))] <- NA
  out
}

#' @rdname addr_within_any
#' @export
addr_within <- function(x, blocks) {
  check_raddr_address(x)
  parsed <- parse_within_blocks(blocks)

  # The address and its block are two vectors of the same thing, so they
  # recycle against each other the way any pair of vctrs arguments does. The
  # indices are recycled rather than the values, so neither side is copied.
  recycled <- vec_recycle_common(
    x = seq_along(x),
    blocks = seq_along(parsed$prefix_len)
  )
  xi <- recycled$x
  bi <- recycled$blocks

  family <- field(x, "family")[xi]
  out <- rep(NA, length(xi))
  if (!length(xi)) {
    return(out)
  }
  out[!is.na(family)] <- FALSE
  # An address of the other family is FALSE, not an error: see @section.
  in_space <- family_masks(family)
  words <- address_words(x)
  block_words <- table_words(parsed)

  # One pass per distinct block, which is one pass in total for the common call
  # of many addresses against a single block.
  for (row in unique(bi)) {
    space <- parsed$space[[row]]
    at <- which(bi == row & in_space[[space]])
    inside <- rep(TRUE, length(at))
    for (step in prefix_word_plan(parsed$prefix_len[[row]], space)) {
      base <- block_words[[step$word]][[row]] %/% step$divisor
      inside <- inside &
        words[[step$word]][xi[at]] %/% step$divisor == base
    }
    out[at] <- inside
  }

  out
}
