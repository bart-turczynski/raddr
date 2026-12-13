test_that("raddr matches its recorded library-comparison parse classes", {
  cls <- utils::read.csv(
    test_path("fixtures", "library-comparison", "parse-classes.csv"),
    colClasses = "character",
    na.strings = character(),
    check.names = FALSE
  )
  expect_gt(nrow(cls), 0L)

  unescape_lit <- function(x) {
    x <- gsub("\\s", " ", x, fixed = TRUE)
    x <- gsub("\\t", "\t", x, fixed = TRUE)
    x <- gsub("\\r", "\r", x, fixed = TRUE)
    gsub("\\n", "\n", x, fixed = TRUE)
  }
  lits <- unescape_lit(cls$input)

  normalize_addr <- function(address) {
    out <- addr_expand(address)
    out <- sub("%.*$", "", out)
    out[is.na(address)] <- ""
    out
  }

  for (d in all_dialects) {
    col <- paste0("raddr_", d)
    expect_equal(normalize_addr(dialect_fn(d)(lits)), cls[[col]], label = col)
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
