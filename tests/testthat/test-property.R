# Generated properties. See docs/architecture.md section 11.9.
#
# test-invariants.R asserts the same *kind* of claim over a frozen corpus: 400
# byte draws behind `set.seed(60221L)` and 2144 hostile literals. This file
# quantifies over a generator instead, and the difference is not more inputs --
# it is the two things a frozen corpus structurally cannot give.
#
# The first is the **shrunk counterexample**. A corpus failure says "one of 2144
# literals broke totality" and leaves the reader to bisect it by hand; hedgehog
# hands back the smallest input that still fails, which is usually the bug
# stated in one line. That is the entire reason for the dependency.
#
# The second is **tuples**. Transitivity is a claim about three addresses at
# once, and a flat corpus cannot express it -- which is why, until this file, it
# was the one order axiom section 5.1.2 claims and nothing checked.
#
# The generators are built out of base R -- `paste`, `sprintf`, `as.hexmode` --
# and never out of the parser they feed. Same rule as section 11.4's wrapper
# round-trip: a generator that spelled its addresses with `addr_format()` would
# round-trip through the renderer's mistakes and report agreement.
#
# `hedgehog` is Suggests (section 12), so every block below skips when it is
# absent, and nothing at file scope touches the namespace.
#
# The generators are in helper-property.R. One test file always runs in one
# process, so the two long properties over literals have files of their own:
# test-property-parse.R and test-property-classify.R.

# --- rendering and reading are inverses (section 5.1.3) -----------------------

test_that("a generated address survives being rendered and read back", {
  skip_if_not_installed("hedgehog")
  # Section 5.1.3's claim, quantified over the value rather than over a fixed
  # draw. Both renderers, because `addr_expand()` and `addr_format()` are
  # separate code paths over the same words, and both must land back on the
  # address they started from -- family included, which `==` does not check.
  set.seed(5952L)
  hedgehog::forall(gen_address(), function(a) {
    for (render in list(addr_format, addr_expand)) {
      back <- addr_pton(render(a))
      expect_same_address(back, a)
      expect_identical(addr_family(back), addr_family(a))
      # And the fixed point, which is the half that catches a renderer that is
      # merely self-consistent rather than canonical.
      expect_identical(render(back), render(a))
    }
  }, tests = property_tests())
})

test_that("the four encodings decode to the generated address", {
  skip_if_not_installed("hedgehog")
  # The integer pair does base-10^6 arithmetic and the other three read octets
  # (section 6.5). Agreement between them is the strongest statement available
  # without an oracle, and a generated draw reaches the carry patterns a fixed
  # corpus only reaches by luck.
  set.seed(60221L)
  hedgehog::forall(gen_address(), function(a) {
    expect_same_address(integer_to_addr(addr_to_integer(a), addr_family(a)), a)
    expect_same_address(hex_to_addr(addr_to_hex(a)), a)
    expect_same_address(bytes_to_addr(addr_to_bytes(a)), a)
    expect_same_address(binary_to_addr(addr_to_binary(a)), a)
  }, tests = property_tests())
})

# --- ordering (section 5.1.2) -------------------------------------------------

# Three addresses, sometimes with repeats, because transitivity is only
# interesting where ties are reachable and 128 random bits never collide. The
# shapes are ordered so the degenerate one shrinks out first.
gen_triple <- function() {
  hedgehog::gen.map(
    function(x) {
      pick <- switch(
        x$shape,
        aaa = c(1L, 1L, 1L),
        aab = c(1L, 1L, 2L),
        aba = c(1L, 2L, 1L),
        abb = c(1L, 2L, 2L),
        c(1L, 2L, 3L)
      )
      lapply(pick, function(i) x$addrs[[i]])
    },
    list(
      shape = hedgehog::gen.element(c("aaa", "aab", "aba", "abb", "abc")),
      addrs = hedgehog::gen.c(of = 3, gen_address())
    )
  )
}

test_that("the order over addresses is transitive", {
  skip_if_not_installed("hedgehog")
  # Section 5.1.2 makes the order TOTAL so `sort()` works on a mixed vector, and
  # a total order has to be transitive -- but transitivity is a claim about
  # three addresses at once, so no corpus test states it. Both directions,
  # because `<=` transitive and `>=` transitive are separate facts once the
  # family rank is part of the comparison.
  set.seed(4291L)
  hedgehog::forall(gen_triple(), function(t) {
    ab <- vctrs::vec_compare(t[[1L]], t[[2L]])
    bc <- vctrs::vec_compare(t[[2L]], t[[3L]])
    ac <- vctrs::vec_compare(t[[1L]], t[[3L]])

    expect_false(is.na(ab))
    expect_false(is.na(bc))
    expect_false(is.na(ac))

    if (ab <= 0L && bc <= 0L) {
      expect_lte(ac, 0L)
    }
    if (ab >= 0L && bc >= 0L) {
      expect_gte(ac, 0L)
    }
    # Ties are an equivalence, not merely a zero: if a == b and b == c then
    # a == c, which is what lets `unique()` group by the proxy.
    if (ab == 0L && bc == 0L) {
      expect_identical(ac, 0L)
    }
  }, tests = property_tests())
})

# --- containment (section 6.3) ------------------------------------------------

# Masking done as byte arithmetic, sharing nothing with the divisor arithmetic
# in R/within.R that it is used to check.
property_mask <- function(o, len) {
  n <- length(o)
  keep <- len %/% 8L
  rem <- len %% 8L
  if (keep < n) {
    o[[keep + 1L]] <- if (rem == 0L) {
      0
    } else {
      o[[keep + 1L]] - o[[keep + 1L]] %% 2^(8L - rem)
    }
  }
  if (keep + 2L <= n) {
    o[seq.int(keep + 2L, n)] <- 0
  }
  o
}

# The fully expanded spelling, so the block text under test carries no elision
# and no shorthand the block reader might be lenient about.
property_block <- function(o, len) {
  host <- if (length(o) == 4L) {
    paste(o, collapse = ".")
  } else {
    paste(
      sprintf("%02x%02x", o[c(TRUE, FALSE)], o[c(FALSE, TRUE)]),
      collapse = ":"
    )
  }
  sprintf("%s/%s", host, len)
}

test_that("containment is downward closed in the prefix length", {
  skip_if_not_installed("hedgehog")
  # If `y` is inside `x/n` it agrees with `x` on the first n bits, so it agrees
  # on the first m for every m below n and is inside `x/m` too. Restated over
  # the whole length axis: the lengths at which `y` is inside are an unbroken
  # run starting at zero.
  #
  # That is a stronger statement than test-within.R's walk, which fixes one base
  # address and asks about each length separately -- a divisor that lost a bit
  # at one length only shows up here, as a gap in the run. The pair also has to
  # be non-vacuous, so both addresses are drawn at one width; a family mismatch
  # is FALSE everywhere including at /0, which would satisfy the claim by
  # holding nothing.
  set.seed(6052L)
  # Drawn as one double-width vector and cut in half, because `gen.c` over a
  # vector generator concatenates rather than nests.
  gen_pair <- hedgehog::gen.and_then(
    hedgehog::gen.element(c(4L, 16L)),
    function(w) {
      hedgehog::gen.map(
        function(o) list(x = o[seq_len(w)], y = o[seq.int(w + 1L, 2L * w)]),
        gen_octets(2L * w)
      )
    }
  )

  hedgehog::forall(gen_pair, function(p) {
    width <- length(p$x) * 8L
    y <- bytes_to_addr(list(as.raw(p$y)))
    lengths <- 0:width
    inside <- vapply(
      lengths,
      function(len) {
        addr_within(y, property_block(property_mask(p$x, len), len))
      },
      logical(1)
    )

    # A run of TRUE then nothing but FALSE, which `cumsum` states without
    # naming where the boundary is.
    expect_identical(inside, cumsum(!inside) == 0L)
    # Every space contains everything of its own family, so the run is never
    # empty -- this is what keeps the claim above from being vacuous.
    expect_true(inside[[1L]])
    # And the longest prefix is the address itself: a host route matches one
    # address, so `y` is inside `x/width` exactly when it IS `x`.
    expect_identical(inside[[width + 1L]], identical(p$x, p$y))
  }, tests = property_tests())
})
