test_that("records sort and compare by input across dialect outcomes", {
  x <- c("::1", "1.2.3.4", "x", "0177.0.0.1", "::1", "0:0:0:0:0:0:0:1")
  p <- addr_parse(x)
  at <- order(x, method = "radix")

  expect_identical(p == p, rep(TRUE, length(x)))
  expect_false(p[1] == p[6])
  expect_identical(unique(p), p[!duplicated(x)])
  expect_identical(order(p), at)
  expect_identical(sort(p), p[at])
  expect_identical(vctrs::vec_sort(p), p[at])
  expect_identical(
    vctrs::vec_compare(p[at[-6]], p[at[-1]]), c(-1L, -1L, -1L, 0L, -1L)
  )
})

test_that("sort keeps missing inputs unless asked to drop them", {
  p <- addr_parse(c(NA, "x", "1", NA))
  expect_identical(p == p, c(NA, TRUE, TRUE, NA))
  expect_identical(is.na(p), c(TRUE, FALSE, FALSE, TRUE))
  expect_identical(unique(p), p[1:3])
  at <- order(p)
  expect_identical(at, c(3L, 2L, 1L, 4L))
  expect_identical(sort(p), p[at])
  expect_identical(sort(p, decreasing = TRUE), p[c(2, 3, 1, 4)])
  expect_identical(sort(p, na.last = FALSE), p[c(1, 4, 3, 2)])
  expect_identical(sort(p, na.last = NA), p[c(3, 2)])
  expect_identical(sort(p[0]), p[0])
})

test_that("unreadable inputs sort separately from literal hex spellings", {
  bad <- rep(rawToChar(as.raw(255)), 2L)
  Encoding(bad) <- c("bytes", "UTF-8")
  p <- addr_parse(c(bad, "bytes:ff", "UTF-8:ff", bad[1], "x"))
  at <- c(4L, 3L, 6L, 2L, 1L, 5L)

  expect_identical(p == p, rep(TRUE, 6L))
  expect_identical(p == p[1], c(TRUE, FALSE, FALSE, FALSE, TRUE, FALSE))
  expect_identical(unique(p), p[-5])
  expect_identical(order(p), at)
  expect_identical(sort(p), p[at])
  expect_identical(vctrs::vec_order(p), at)
  expect_true(all(p[at[-6]] <= p[at[-1]]))
})
