# A generated property; test-property.R says what these files are for.

# --- totality (sections 5.2 and 6.1) ------------------------------------------

test_that("addr_parse() is total over a generated literal", {
  skip_if_not_installed("hedgehog")
  # P2, quantified over the generator. The corpus asserts this over 2144
  # literals at once; here a failure shrinks to the shortest literal that still
  # breaks it, which is the difference between a red suite and a bug report.
  set.seed(3986L)
  hedgehog::forall(gen_literal(), function(s) {
    expect_silent(p <- addr_parse(s))
    expect_length(p, 1L)
    # The input is handed back verbatim, control characters and all -- a parser
    # that rewrote its own input would make every divergence report unreadable.
    expect_identical(addr_input(p), s)
    expect_false(is.na(addr_status(p)))

    for (dialect in c("strict", "whatwg", "pton", "aton")) {
      outcome <- as.character(addr_outcome(p, dialect))
      expect_false(is.na(outcome))
      # Section 5.2.1's two silences, told apart on this row: `rejected` is a
      # dialect that has the grammar and declines, and it is the only outcome
      # carrying a reason for a refusal. The one code that is not such a reason
      # sits only on a reading `pton` accepted.
      codes <- addr_codes(p, dialect)[[1L]]
      folds <- "zone_fold_host_dependent" %in% codes
      expect_identical(
        length(setdiff(codes, "zone_fold_host_dependent")) > 0L,
        outcome == "rejected"
      )
      expect_true(!folds || (dialect == "pton" && outcome == "ok"))
    }
    for (dialect in linux_dialects) {
      outcome <- as.character(addr_outcome(p, dialect))
      expect_false(is.na(outcome))
      expect_identical(
        length(addr_codes(p, dialect)[[1L]]) > 0L, outcome == "rejected"
      )
    }
  }, tests = property_tests())
})
