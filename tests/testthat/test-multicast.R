# IPv6 multicast structure: RFC 4291 section 2.7, with the scope names of
# RFC 7346 section 2. Expected values below are written from the RFC text.

# One address per scope the registry question cannot tell apart: interface-local,
# link-local, site-local, organization-local and global.
scoped <- c("ff01::1", "ff02::1", "ff05::1", "ff08::1", "ff0e::1")

test_that("classification gives every multicast scope the same record", {
  # `category` is not scope (architecture section 5.3.1): the five addresses
  # share one registry row, so nothing in a `raddr_class` separates them.
  cl <- addr_classify(addr_pton(scoped))

  expect_identical(field(cl, "block"), rep("ff00::/8", 5L))
  expect_identical(as.character(field(cl, "category")), rep("multicast", 5L))
  expect_identical(nrow(unique(as.data.frame(cl)[c(
    "block", "name", "category", "globally_reachable", "registry"
  )])), 1L)
  expect_false("scope" %in% names(as.data.frame(cl)))
})
