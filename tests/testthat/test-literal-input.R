# --- Text that is not text (#4) ----------------------------------------------
#
# Each spelling below is unreadable in every locale: marked "UTF-8" and invalid
# as UTF-8, or marked "bytes". An unmarked string of the same bytes is
# unreadable only where the session's own encoding is UTF-8, which is pinned
# separately at the end.

unreadable_corpus <- function() {
  raw <- rawToChar(as.raw(c(255, 254)))
  zone <- paste0("fe80::1%", raw)
  Encoding(zone) <- "UTF-8"
  utf8 <- raw
  Encoding(utf8) <- "UTF-8"
  bytes <- raw
  Encoding(bytes) <- "bytes"
  c(zone, utf8, bytes)
}

# Run `code` with LC_CTYPE set to the first of `locales` this machine has.
with_ctype <- function(locales, code) {
  old <- Sys.getlocale("LC_CTYPE")
  on.exit(Sys.setlocale("LC_CTYPE", old), add = TRUE)
  for (locale in locales) {
    if (nzchar(suppressWarnings(Sys.setlocale("LC_CTYPE", locale)))) {
      return(force(code))
    }
  }
  skip(sprintf("none of %s is available", toString(locales)))
}

utf8_locales <- c("C.UTF-8", "en_US.UTF-8", "C.utf8", "en_US.utf8")

expect_unreadable_rows <- function(p, at) {
  for (dialect in raddr_dialects) {
    expect_true(
      all(is.na(field(addr_reading(p, dialect), "family")[at])),
      info = dialect
    )
    expect_identical(
      as.character(addr_outcome(p, dialect)[at]),
      rep("rejected", length(at)),
      info = dialect
    )
    expect_identical(
      addr_codes(p, dialect)[at],
      rep(list("invalid_encoding"), length(at)),
      info = dialect
    )
  }
  expect_identical(addr_codes(p)[at], rep(list("invalid_encoding"), length(at)))
  expect_identical(
    as.character(addr_status(p)[at]), rep("malformed", length(at))
  )
}

expect_mixed_parse <- function() {
  bad <- unreadable_corpus()
  good <- c("127.0.0.1", NA_character_, "::1", "0177.0.0.1", "1.2.3.4 junk")
  x <- c(good[1], bad[1], good[2], bad[2], good[3:4], bad[3], good[5])
  at_bad <- c(2L, 4L, 7L)
  at_good <- setdiff(seq_along(x), at_bad)

  expect_silent(p <- addr_parse(x))
  clean <- addr_parse(good)

  # The readable rows are the clean parse, record for record, in order.
  expect_identical(vctrs::vec_slice(p, at_good), clean)
  for (dialect in raddr_dialects) {
    expect_identical(
      addr_reading(p, dialect)[at_good], addr_reading(clean, dialect),
      info = dialect
    )
    expect_identical(
      addr_outcome(p, dialect)[at_good], addr_outcome(clean, dialect),
      info = dialect
    )
    expect_identical(
      addr_codes(p, dialect)[at_good], addr_codes(clean, dialect),
      info = dialect
    )
  }

  expect_unreadable_rows(p, at_bad)

  # The input is kept as given, bytes and marks included.
  expect_identical(addr_input(p), x)
  expect_identical(Encoding(addr_input(p)[at_bad]), Encoding(bad))

  # A genuine NA stays missing, not rejected.
  for (dialect in raddr_dialects) {
    expect_true(is.na(addr_outcome(p, dialect)[[3L]]), info = dialect)
    expect_identical(addr_codes(p, dialect)[[3L]], character(), info = dialect)
  }
  expect_true(is.na(addr_status(p)[[3L]]))

  # Printing writes no invalid text, and never expands an unreadable row.
  out <- capture.output(print(p))
  expect_true(all(validEnc(out)))
  expect_true(any(grepl("malformed 3", out, fixed = TRUE)))
  expect_false(any(grepl("^\\[(2|4|7)\\]", out)))
  expect_identical(format(p)[at_bad], rep(NA_character_, 3L))
}

test_that("unreadable rows are rejected in place, in a UTF-8 locale", {
  with_ctype(utf8_locales, expect_mixed_parse())
})

test_that("unreadable rows are rejected in place, in the C locale", {
  with_ctype("C", expect_mixed_parse())
})

expect_all_unreadable <- function() {
  bad <- unreadable_corpus()
  expect_silent(p <- addr_parse(bad))
  expect_identical(vctrs::vec_size(p), 3L)
  expect_unreadable_rows(p, 1:3)
  out <- capture.output(print(p))
  expect_true(all(validEnc(out)))
  expect_true(any(grepl("Status: malformed 3", out, fixed = TRUE)))
}

test_that("an all-unreadable vector is a record, in a UTF-8 locale", {
  with_ctype(utf8_locales, expect_all_unreadable())
})

test_that("an all-unreadable vector is a record, in the C locale", {
  with_ctype("C", expect_all_unreadable())
})

test_that("a slice or a combination keeps the rejection", {
  bad <- unreadable_corpus()
  p <- addr_parse(c("::1", bad[[2L]], "10.0.0.1"))
  q <- vctrs::vec_c(vctrs::vec_slice(p, 2L), addr_parse("1.2.3.4"))
  expect_unreadable_rows(q, 1L)
  expect_identical(addr_outcome(q, "aton_musl")[[2L]], factor(
    "ok", levels = raddr_outcomes
  ))
})

test_that("an unmarked high byte is unreadable only in a UTF-8 locale", {
  x <- c("10.0.0.1", paste0("1.2.3.4 ", rawToChar(as.raw(255))))
  with_ctype(utf8_locales, {
    p <- addr_parse(x)
    expect_unreadable_rows(p, 2L)
    expect_identical(vctrs::vec_slice(p, 1L), addr_parse(x[[1L]]))
  })
  with_ctype("C", {
    # A character in this locale: read like any other text, so `aton` stops at
    # the space and the row diverges. Its expansion escapes the byte.
    p <- addr_parse(x)
    expect_identical(as.character(addr_status(p)), c("ok", "divergent"))
    out <- capture.output(print(p))
    expect_true(any(grepl("[2] \"1.2.3.4 \\", out, fixed = TRUE)))
    ascii <- vapply(
      out, function(line) all(charToRaw(line) < as.raw(128L)), logical(1L)
    )
    expect_true(all(ascii))
  })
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
