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

# --- addr_multicast() --------------------------------------------------------

test_that("the scope field separates the addresses classification cannot", {
  got <- addr_multicast(addr_pton(scoped))

  expect_identical(got$scope, c(1L, 2L, 5L, 8L, 14L))
  expect_identical(
    as.character(got$scope_name),
    c(
      "interface_local", "link_local", "site_local", "organization_local",
      "global"
    )
  )
  expect_identical(got$flags, rep(0L, 5L))
  for (flag in c("x", "r", "p", "t")) {
    expect_identical(got[[flag]], rep(FALSE, 5L), info = flag)
  }
})

test_that("both fields are read right over every value of the second octet", {
  octet <- 0:255
  got <- addr_multicast(addr_pton(sprintf("ff%02x::1", octet)))

  expect_identical(got$scope, octet %% 16L)
  expect_identical(got$flags, octet %/% 16L)
  expect_false(anyNA(got))
  # The four columns are the bits of `flags`, so they rebuild it.
  expect_identical(8L * got$x + 4L * got$r + 2L * got$p + got$t, got$flags)
})

test_that("each flag is the bit its own RFC assigns", {
  # X|R|P|T, highest first. RFC 4291 section 2.7 for T, RFC 3306 section 4 for
  # P, RFC 3956 section 3 for R.
  got <- addr_multicast(addr_pton(c(
    "ff12::1", "ff22::1", "ff32::1", "ff42::1", "ff72::1", "ff82::1"
  )))

  expect_identical(got$t, c(TRUE, FALSE, TRUE, FALSE, TRUE, FALSE))
  expect_identical(got$p, c(FALSE, TRUE, TRUE, FALSE, TRUE, FALSE))
  expect_identical(got$r, c(FALSE, FALSE, FALSE, TRUE, TRUE, FALSE))
  expect_identical(got$x, c(FALSE, FALSE, FALSE, FALSE, FALSE, TRUE))
  # P without T and R without P and T break a MUST. They are reported as they
  # stand, with the scope still read.
  expect_identical(got$flags, c(1L, 2L, 3L, 4L, 7L, 8L))
  expect_identical(got$scope, rep(2L, 6L))
})

test_that("the sixteen scopes carry RFC 7346's names", {
  # RFC 4291's own table calls scope 3 reserved; RFC 7346 section 2 updates it.
  got <- addr_multicast(addr_pton(sprintf("ff0%x::1", 0:15)))

  expect_identical(as.character(got$scope_name), c(
    "reserved", "interface_local", "link_local", "realm_local",
    "admin_local", "site_local", "unassigned", "unassigned",
    "organization_local", "unassigned", "unassigned", "unassigned",
    "unassigned", "unassigned", "global", "reserved"
  ))
  expect_identical(levels(got$scope_name), c(
    "reserved", "interface_local", "link_local", "realm_local", "admin_local",
    "site_local", "organization_local", "global", "unassigned"
  ))
})

test_that("anything outside ff00::/8 is NA in every column", {
  # `feff::1` is the last /16 before the block. IPv4 multicast has no scope
  # field, bare or mapped.
  outside <- addr_pton(c(
    "fe80::1", "feff::1", "2001:db8::1", "224.0.0.1", "239.0.0.1",
    "::ffff:224.0.0.1", NA
  ))
  got <- addr_multicast(outside)

  expect_identical(nrow(got), 7L)
  for (column in names(got)) {
    expect_true(all(is.na(got[[column]])), info = column)
  }
})

test_that("a mixed vector keeps one row per address, in order", {
  got <- addr_multicast(addr_pton(c(
    "ff0e::1", "8.8.8.8", NA, "ff32::1", "fe80::1", "ff05::1"
  )))

  expect_identical(got$scope, c(14L, NA, NA, 2L, NA, 5L))
  expect_identical(got$flags, c(0L, NA, NA, 3L, NA, 0L))
  expect_identical(got$p, c(FALSE, NA, NA, TRUE, NA, FALSE))
})

test_that("the shape is the same whatever the input holds", {
  types <- c(
    scope = "integer", scope_name = "factor", flags = "integer",
    x = "logical", r = "logical", p = "logical", t = "logical"
  )
  inputs <- list(
    empty = addr_pton(character()),
    missing = addr_pton(NA_character_),
    multicast = addr_pton("ff02::1")
  )
  for (name in names(inputs)) {
    got <- addr_multicast(inputs[[name]])
    expect_identical(class(got), "data.frame", info = name)
    expect_identical(vapply(got, class, character(1L)), types, info = name)
    expect_identical(nrow(got), length(inputs[[name]]), info = name)
  }
})

test_that("neither the zone nor the group ID changes the answer", {
  # `ff02:0:8000::` puts 0x80000000, which R stores as NA, in the second word.
  got <- addr_multicast(addr_pton(c(
    "ff02::1", "ff02::1%1", "ff02:0:8000::",
    "ff02:ffff:ffff:ffff:ffff:ffff:ffff:ffff"
  )))

  expect_identical(got$scope, rep(2L, 4L))
  expect_identical(got$flags, rep(0L, 4L))
})

test_that("only a raddr_address is accepted", {
  inputs <- list(
    "ff02::1", addr_parse("ff02::1"), addr_classify(addr_pton("ff02::1")), NULL
  )
  for (input in inputs) {
    expect_error(addr_multicast(input), class = "raddr_error_type")
  }
})
