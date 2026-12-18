test_that("raddr matches its recorded library-comparison parse classes", {
  cls <- utils::read.csv(
    test_path("fixtures", "library-comparison", "parse-classes.csv"),
    colClasses = "character",
    na.strings = character(),
    check.names = FALSE
  )
  expect_gt(nrow(cls), 0L)

  lits <- unescape_control(cls$input)

  normalize_addr <- function(address) {
    out <- addr_expand(address)
    out <- sub("%.*$", "", out)
    out[is.na(address)] <- ""
    out
  }

  # Linux curl has separate fixtures in test-literal-input.R.
  for (d in setdiff(all_dialects, c("curl_glibc", "curl_musl"))) {
    col <- paste0("raddr_", d)
    expect_equal(normalize_addr(dialect_fn(d)(lits)), cls[[col]], label = col)
  }
})

test_that("the Linux dialects match the live glibc and musl columns", {
  # A second glibc beside test-libc.R's: 2.39 in the pinned image, not 2.36.
  cls <- utils::read.csv(
    test_path("fixtures", "library-comparison", "parse-classes.csv"),
    colClasses = "character",
    na.strings = character(),
    check.names = FALSE
  )
  live <- c(pton = "pton", aton = "aton", getaddrinfo = "gai")
  for (primitive in names(live)) {
    for (libc in c("glibc", "musl")) {
      # The image's own libc is glibc, so its columns are named `libc_*`.
      prefix <- if (libc == "glibc") "libc_" else "musl_"
      ours <- cls[[paste("raddr", primitive, libc, sep = "_")]]
      theirs <- cls[[paste0(prefix, live[[primitive]])]]
      # The containers have no interface called `lo0`.
      expect_identical(
        cls$id[ours != theirs],
        if (primitive == "getaddrinfo") "v6_zone_named" else character(),
        label = paste(primitive, libc)
      )
    }
  }
})

test_that("raddr matches its recorded library-comparison IANA classification", {
  iana <- utils::read.csv(
    test_path("fixtures", "library-comparison", "classify-iana.csv"),
    colClasses = "character",
    na.strings = character(),
    check.names = FALSE
  )
  expect_gt(nrow(iana), 0L)

  fmt_lgl <- function(x) {
    out <- rep("NA", length(x))
    out[!is.na(x) & x] <- "TRUE"
    out[!is.na(x) & !x] <- "FALSE"
    out
  }

  ra <- addr_strict(iana$address)
  rc <- addr_classify(ra)
  df <- as.data.frame(rc)
  gr <- addr_global_reachability(rc)

  expect_equal(as.character(addr_family(ra)), iana$raddr_family)
  expect_equal(as.character(addr_category(rc)), iana$raddr_category)
  expect_equal(ifelse(is.na(df$block), "", df$block), iana$raddr_iana_block)
  expect_equal(
    fmt_lgl(df$globally_reachable),
    iana$raddr_iana_globally_reachable
  )
  expect_equal(fmt_lgl(gr), iana$raddr_global_reachability)

  fmt_na <- function(x) ifelse(is.na(x), "NA", as.character(x))
  mc <- addr_multicast(ra)
  expect_equal(fmt_na(mc$scope), iana$raddr_multicast_scope)
  expect_equal(fmt_na(mc$scope_name), iana$raddr_multicast_scope_name)
  expect_equal(fmt_na(mc$flags), iana$raddr_multicast_flags)
})

test_that("the library-comparison suite covers five multicast scopes", {
  iana <- utils::read.csv(
    test_path("fixtures", "library-comparison", "classify-iana.csv"),
    colClasses = "character",
    na.strings = character(),
    check.names = FALSE
  )
  scoped <- iana[iana$raddr_multicast_scope != "NA", ]

  # Written from RFC 7346 section 2, not read back from raddr.
  expect_equal(
    scoped$address, c("ff01::1", "ff02::1", "ff05::1", "ff08::1", "ff0e::1")
  )
  expect_equal(scoped$raddr_multicast_scope, c("1", "2", "5", "8", "14"))
  expect_equal(scoped$raddr_multicast_flags, rep("0", 5L))
})

test_that("library-comparison version manifest records current registry hash", {
  ver <- utils::read.csv(
    test_path("fixtures", "library-comparison", "versions.csv"),
    colClasses = "character",
    na.strings = character(),
    check.names = FALSE
  )
  snap <- ver$version[ver$component == "raddr_registry_snapshot"]
  expect_equal(snap, addr_registry_snapshot())
})
