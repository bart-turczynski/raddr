# A generated property; test-property.R says what these files are for.

# --- classification is total (section 5.3) ------------------------------------

test_that("every reading of a generated literal classifies without erroring", {
  skip_if_not_installed("hedgehog")
  # Section 5.3: classification is total over whatever the parser produced,
  # including the rejections, which are missing addresses. A missing address
  # classifies to a missing row rather than to a wrong one.
  set.seed(6890L)
  hedgehog::forall(gen_literal(), function(s) {
    p <- addr_parse(s)
    for (dialect in all_dialects) {
      a <- addr_reading(p, dialect)
      known <- !is.na(addr_family(a))

      expect_silent(cl <- addr_classify(a))
      for (name in c("block", "category", "registry")) {
        expect_identical(is.na(field(cl, name)), !known, info = dialect)
      }
      # The three accessors take an address as readily as a record, and none of
      # them is allowed to be the one that errors (section 6.3).
      expect_silent(addr_category(a))
      expect_silent(addr_embedded_kind(a))
      expect_length(addr_embeddings(a), 1L)

      # Whatever a dialect accepted, `addr_pton()` reads back (section 5.1.3),
      # and this reaches it through the dialects rather than through a
      # draw -- the accepted set is different for each of them.
      if (known) {
        expect_same_address(addr_pton(addr_format(a)), a)
      }
    }
  }, tests = property_tests(cran = 15L, local = 200L))
})
