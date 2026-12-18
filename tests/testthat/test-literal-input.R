test_that("encoding errors identify every bad row before parsing", {
  bad <- rawToChar(as.raw(c(255, 254)))
  zone <- paste0("fe80::1%", bad)
  Encoding(zone) <- "UTF-8"
  bytes <- bad
  Encoding(bytes) <- "bytes"
  if (!validEnc(bad)) {
    expect_error(addr_parse(c("::1", bad)), class = "raddr_error_encoding")
  }
  Encoding(bad) <- "UTF-8"
  good <- c("127.0.0.1", NA_character_, "::1")
  x <- c(good[1], zone, good[2], bytes, bad, good[3])
  err <- expect_error(
    addr_parse(x), "element 2", class = "raddr_error_encoding"
  )
  expect_identical(err$locations, c(2L, 4L, 5L))
  expect_identical(addr_parse(x[-err$locations]), addr_parse(good))
})

test_that("an empty zone clears only the Apple link-local index", {
  d <- read.csv(test_path("fixtures", "apple-empty-zone.csv"))
  p <- addr_parse(d$input)
  expect_identical(sub("%$", "", addr_expand(addr_pton(d$input))), d$pton)
  expect_identical(addr_reading(p, "pton"), addr_pton(d$input))
  expect_true(all(lengths(addr_codes(p, "pton")) == 0L))
})

test_that("Linux curl readings reproduce measurable address hosts", {
  for (dialect in c("curl_glibc", "curl_musl")) {
    file <- paste0(sub("_", "-", dialect, fixed = TRUE), ".csv")
    d <- read.csv(test_path("fixtures", file), na.strings = NULL)
    x <- unescape_control(d$input)
    # IPv6 URL brackets invalidate IPv4 controls like '1'.
    keep <- d$curl != "-" & (d$family == 4L | grepl(":", x, fixed = TRUE))
    a <- dialect_fn(dialect)(x)
    expect_identical(addr_reading(addr_parse(x), dialect), a)
    value <- ifelse(d$family == 4L, format(a), addr_expand(a))
    value[is.na(a)] <- ""
    expect_identical(value[keep], d$curl[keep], info = dialect)
  }
})
