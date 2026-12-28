# The draw count and the generators of the test-property*.R files.
# See docs/architecture.md section 11.9.

# The draw count is passed explicitly at every call rather than left to
# `getOption("hedgehog.tests", 100)`. Pinning the option would set it for the
# whole testthat run -- every later file in the same process inherits it -- and
# a property whose sample size depends on which files ran first is exactly the
# silent drift this file exists to catch. Low everywhere by default so the CRAN
# machines pay for 25 draws, high under NOT_CRAN where a real sweep is free.
property_tests <- function(cran = 25L, local = 400L) {
  if (identical(Sys.getenv("NOT_CRAN"), "true")) local else cran
}

# --- generators ---------------------------------------------------------------

# `gen.element` shrinks toward its FIRST element, so every pool below is ordered
# simplest-first: the counterexample hedgehog reports is the one carrying the
# fewest incidental features.

# Addresses are drawn a WORD at a time, because the hazards this package is
# built around are word-level facts and an octet-level draw reaches them only by
# a four-way coincidence. `0x80000000` is the one that matters -- section 5.1.1
# stores it as `NA_integer_` -- and four independently drawn octets land on it
# about once in 10^5, so a uniform generator is blind to it in any sample a test
# suite can afford.
#
# Mutation grading is what forced this, twice. With uniform octets, a renderer
# that dropped a trailing zero octet survived the round-trip property, and
# removing `widen_word()`'s NA guard -- the ipaddress bug of O11(b) -- survived
# the order property outright. Both are caught now.
property_hazard_words <- list(
  c(0L, 0L, 0L, 0L),
  c(128L, 0L, 0L, 0L), # 0x80000000, the word stored as NA
  c(128L, 0L, 0L, 1L),
  c(127L, 255L, 255L, 255L),
  c(255L, 255L, 255L, 255L),
  c(0L, 0L, 0L, 1L)
)

# Half hazard, half uniform, so the draw still reaches the rest of the space.
gen_word <- function() {
  hedgehog::gen.choice(
    hedgehog::gen.element(property_hazard_words),
    hedgehog::gen.c(of = 4, hedgehog::gen.element(0:255))
  )
}

gen_octets <- function(width) {
  hedgehog::gen.c(of = width %/% 4L, gen_word())
}

# An address from its bytes, which is the one entry point that cannot beg the
# question: the octets ARE the address, so nothing about the text grammar is
# assumed to build one.
gen_address <- function(widths = c(4L, 16L)) {
  hedgehog::gen.and_then(hedgehog::gen.element(widths), function(w) {
    hedgehog::gen.map(
      function(o) bytes_to_addr(list(as.raw(o))),
      gen_octets(w)
    )
  })
}

# Every radix the IPv4 grammars disagree about, both sides of each arity bound,
# and the digitless `0x` that decides `empty_hex_final` (section 3.1).
property_v4_parts <- c(
  "0", "1", "10", "127", "255", "256",
  "01", "010", "0377", "09", "00000001",
  "0x", "0xff", "0Xff", "0x100",
  "65535", "65536", "16777216", "4294967295", "4294967296",
  "", "x", "-1"
)

# Junk at the ends, where `stop_at_space` truncates to a shorter arity and the
# authority delimiters decide whether there was an address here at all.
property_v4_junk <- c("", ".", "..", " ", "\t", " junk", ":80", "%eth0", "/24")

property_v6_parts <- c(
  "0", "1", "ffff", "abcd", "0000", "00ff", "FFFF",
  "12345", "000000001", "0x1", "g", ""
)

property_v6_junk <- c("", ":", "::", ":::", " ", "g", "%", "%eth0", "%lo0%x")

# One to five parts joined by dots, with junk on the end. The arity is drawn
# separately from the parts so shrinking can cut the literal down to one part
# without also rewriting which parts survived.
gen_literal_v4 <- function() {
  hedgehog::gen.map(
    function(x) {
      paste0(
        paste(x$parts[seq_len(x$k)], collapse = "."),
        x$tail
      )
    },
    list(
      k = hedgehog::gen.element(1:5),
      parts = hedgehog::gen.c(of = 5, hedgehog::gen.element(property_v4_parts)),
      tail = hedgehog::gen.element(property_v4_junk)
    )
  )
}

# Eight hextets, an elision of a drawn run, an optional dotted tail and an
# optional zone. `run = 0` means no elision, and it is first in the pool so the
# shrunk literal is the one without one.
gen_literal_v6 <- function() {
  hedgehog::gen.map(
    function(x) {
      pieces <- x$parts
      if (x$run > 0L) {
        to <- min(8L, x$from + x$run - 1L)
        pieces <- c(
          if (x$from > 1L) pieces[seq_len(x$from - 1L)],
          "",
          if (to < 8L) pieces[seq.int(to + 1L, 8L)]
        )
      }
      out <- paste(pieces, collapse = ":")
      if (x$quad > 0L) {
        # Replace the last two groups with a dotted tail, which is the only
        # place RFC 4291 section 2.2 allows one.
        tail <- paste(x$octets[seq_len(4L)], collapse = ".")
        out <- sub(":[^:]*:[^:]*$", paste0(":", tail), out)
      }
      paste0(x$head, out, x$tail)
    },
    list(
      parts = hedgehog::gen.c(of = 8, hedgehog::gen.element(property_v6_parts)),
      from = hedgehog::gen.element(1:8),
      run = hedgehog::gen.element(0:4),
      quad = hedgehog::gen.element(0:1),
      octets = hedgehog::gen.c(
        of = 4,
        hedgehog::gen.element(c(0, 1, 255, 256))
      ),
      head = hedgehog::gen.element(c("", ":", "::", " ")),
      tail = hedgehog::gen.element(property_v6_junk)
    )
  )
}

gen_literal <- function() {
  hedgehog::gen.choice(gen_literal_v4(), gen_literal_v6())
}
