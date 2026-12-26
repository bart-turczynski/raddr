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

# Every printed byte is ASCII, which holds in any locale; validEnc() would pass
# anything in the C locale.
expect_ascii <- function(out) {
  ascii <- vapply(
    out, function(line) all(charToRaw(line) < as.raw(128L)), logical(1L)
  )
  expect_true(all(ascii))
}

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

expect_shortcuts <- function(x, p, bad) {
  for (dialect in all_dialects) {
    read <- dialect_fn(dialect)
    expect_silent(a <- read(x))
    expect_true(all(is.na(a[bad])), info = dialect)
    expect_identical(a[-bad], read(x[-bad]), info = dialect)
    expect_identical(a, addr_reading(p, dialect), info = dialect)
  }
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
  expect_shortcuts(x, p, at_bad)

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
  expect_ascii(out)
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
  expect_shortcuts(bad, p, 1:3)
  out <- capture.output(print(p))
  expect_ascii(out)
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
  p <- addr_parse(c("::1", bad[[2L]], "10.0.0.1", bad[[3L]]))
  q <- vctrs::vec_c(
    vctrs::vec_slice(p, c(2L, 4L)), addr_parse("1.2.3.4"),
    vctrs::vec_slice(p, 4L)
  )
  expect_unreadable_rows(q, c(1L, 2L, 4L))
  expect_identical(Encoding(addr_input(q)[c(2L, 4L)]), c("bytes", "bytes"))
  expect_identical(addr_outcome(q, "aton_musl")[[3L]], factor(
    "ok", levels = raddr_outcomes
  ))
})

test_that("unique(), duplicated() and == take a record with bytes in it", {
  bad <- unreadable_corpus()
  # bytes, invalid UTF-8, a valid row, NA, the bytes row again, the valid row
  # again, and invalid UTF-8 with the same bytes as the bytes row.
  x <- c(bad[[3L]], bad[[2L]], "::1", NA, bad[[3L]], "::1")
  p <- addr_parse(x)

  expect_identical(duplicated(p), c(FALSE, FALSE, FALSE, FALSE, TRUE, TRUE))
  u <- unique(p)
  expect_identical(vctrs::vec_size(u), 4L)
  expect_identical(addr_input(u), x[1:4])
  expect_identical(Encoding(addr_input(u)[1:2]), c("bytes", "UTF-8"))

  expect_no_error(eq <- p == p)
  expect_length(eq, 6L)
  same <- vctrs::vec_equal(p, p, na_equal = TRUE)
  expect_true(all(same))
  # Same bytes, different marks: two different inputs.
  expect_false(vctrs::vec_equal(
    vctrs::vec_slice(p, 1L), vctrs::vec_slice(p, 2L), na_equal = TRUE
  ))
  expect_identical(vctrs::vec_match(vctrs::vec_slice(p, 5L), p), 1L)

  # A readable row compares the same in a clean record and a mixed one.
  expect_identical(
    p == addr_parse("::1"), c(FALSE, FALSE, TRUE, NA, FALSE, TRUE)
  )
})

test_that("a high byte and its printable escape stay distinct", {
  x <- c(rawToChar(as.raw(255)), "<ff>")
  p <- with_ctype("C", addr_parse(x))
  with_ctype("C", {
    expect_false(p[1] == p[2])
    expect_identical(unique(p), p)
  })
  with_ctype(utf8_locales, {
    flagged <- addr_parse(x[1])
    expect_false(p[1] == flagged)
    expect_identical(order(vctrs::vec_c(p, flagged)), c(2L, 1L, 3L))
  })
})

test_that("an unmarked high byte is unreadable only in a UTF-8 locale", {
  x <- c("10.0.0.1", paste0("1.2.3.4 ", rawToChar(as.raw(255))))
  with_ctype(utf8_locales, {
    p <- addr_parse(x)
    expect_unreadable_rows(p, 2L)
    expect_shortcuts(x, p, 2L)
    expect_identical(vctrs::vec_slice(p, 1L), addr_parse(x[[1L]]))
  })
  with_ctype("C", {
    # A character in this locale: read like any other text, so `aton` stops at
    # the space and the row diverges. Its expansion escapes the byte.
    p <- addr_parse(x)
    expect_identical(as.character(addr_status(p)), c("ok", "divergent"))
    out <- capture.output(print(p))
    expect_true(any(grepl("[2] \"1.2.3.4 \\", out, fixed = TRUE)))
    expect_ascii(out)
  })
})

test_that("a change of locale keeps stored readings and guards reparsing", {
  x <- c("::1", paste0("1.2.3.4 ", rawToChar(as.raw(255))), NA, "127.1")
  p <- with_ctype("C", {
    parsed <- addr_parse(x)
    for (dialect in all_dialects) {
      expect_identical(addr_reading(parsed, dialect), dialect_fn(dialect)(x))
    }
    parsed
  })
  with_ctype(utf8_locales, {
    # Apple composes the stored answers, and the space still gates both, so the
    # address aton read before it does not come through.
    for (dialect in c("getaddrinfo", "curl")) {
      expect_true(is.na(addr_reading(p, dialect)[2L]))
      expect_identical(as.character(addr_outcome(p, dialect)[2L]), "rejected")
      expect_true("whitespace" %in% addr_codes(p, dialect)[[2L]])
    }
    expect_identical(format(addr_reading(p, "aton")[2L]), "1.2.3.4")
    expect_identical(as.character(addr_status(p)[2L]), "divergent")
    fresh <- addr_parse(x)
    for (dialect in linux_dialects) {
      expect_identical(addr_reading(p, dialect), dialect_fn(dialect)(x))
      expect_identical(addr_outcome(p, dialect), addr_outcome(fresh, dialect))
      expect_identical(addr_codes(p, dialect), addr_codes(fresh, dialect))
    }
    expect_identical(addr_input(p), x)
  })
  with_ctype("C", expect_unreadable_rows(fresh, 2L))
})

# --- Mixed encodings (#25) ---------------------------------------------------
#
# One element marked UTF-8 used to make R read the whole vector as UTF-8, where
# the C locale's unmarked high byte is an error.

# An address with its zone's bytes and mark, which `==` does not compare.
spelled_reading <- function(a) {
  zone <- addr_zone(a)
  data.frame(
    family = as.character(addr_family(a)),
    hex = addr_to_hex(a),
    zone = vapply(zone, function(z) {
      paste(charToRaw(z), collapse = "")
    }, character(1L), USE.NAMES = FALSE),
    mark = Encoding(zone)
  )
}

mixed_encodings <- function() {
  high <- rawToChar(as.raw(255))
  latin1 <- rawToChar(as.raw(233))
  suffixes <- c(high, rawToChar(as.raw(c(195, 169))), "\u00e9", latin1, "x")
  marks <- c("unknown", "unknown", "UTF-8", "latin1", "unknown")
  prefixes <- c("1.2.3.4 ", "fe80::1%", "::1", "1.2.3.", "")
  x <- unlist(lapply(prefixes, function(prefix) {
    vapply(seq_along(suffixes), function(i) {
      text <- rawToChar(c(charToRaw(prefix), charToRaw(suffixes[[i]])))
      Encoding(text) <- marks[[i]]
      text
    }, character(1L))
  }))
  c(x, unreadable_corpus(), "127.0.0.1", "::1", NA)
}

expect_neighbors_ignored <- function() {
  x <- mixed_encodings()
  # Both orders, since the first element could be what sets the encoding.
  for (at in list(seq_along(x), rev(seq_along(x)))) {
    y <- x[at]
    expect_silent(p <- addr_parse(y))
    alone <- lapply(y, addr_parse)
    expect_identical(p, do.call(vctrs::vec_c, alone))
    expect_identical(format(p), vapply(alone, format, character(1L)))
    for (dialect in all_dialects) {
      read <- dialect_fn(dialect)
      expect_silent(a <- read(y))
      one <- do.call(rbind, lapply(y, function(e) spelled_reading(read(e))))
      expect_identical(spelled_reading(a), one, info = dialect)
      expect_identical(
        spelled_reading(addr_reading(p, dialect)), one, info = dialect
      )
      expect_identical(
        addr_codes(p, dialect),
        unlist(lapply(alone, addr_codes, dialect), recursive = FALSE),
        info = dialect
      )
      expect_identical(
        addr_outcome(p, dialect),
        do.call(c, lapply(alone, addr_outcome, dialect)),
        info = dialect
      )
    }
  }
}

test_that("each literal answers as it does alone, in the C locale", {
  with_ctype("C", {
    x <- c(paste0("1.2.3.4 ", rawToChar(as.raw(255))), "1.2.3.4 \u00e9")
    expect_identical(format(addr_aton(x)), c("1.2.3.4", "1.2.3.4"))
    expect_identical(format(addr_curl(x)), c(NA_character_, NA_character_))
    expect_neighbors_ignored()
  })
})

test_that("each literal answers as it does alone, in a UTF-8 locale", {
  with_ctype(utf8_locales, expect_neighbors_ignored())
})

test_that("each literal answers as it does alone, in a Latin-1 locale", {
  with_ctype(
    c("en_US.ISO8859-1", "en_US.ISO-8859-1", "en_US.iso88591"),
    expect_neighbors_ignored()
  )
})

# One test per locale, because a missing locale skips the test it is in.
for (locale in c("ja_JP.SJIS", "ja_JP.eucJP", "zh_CN.GBK")) {
  test_that(sprintf("each literal answers as it does alone, in %s", locale), {
    with_ctype(locale, {
      expect_neighbors_ignored()
      p <- addr_parse(c("::1", paste0("1.2.3.4 ", rawToChar(as.raw(255)))))
      expect_unreadable_rows(p, 2L)
    })
  })
}

# --- The decoders (#26) -------------------------------------------------------

expect_decoders_ignore_neighbors <- function() {
  decoders <- list(
    list(read = hex_to_addr, good = c("7f000001", "0xC000 0201", "7f0")),
    list(read = binary_to_addr, good = c(strrep("01", 16L), strrep("0", 31L))),
    list(
      read = function(x) integer_to_addr(x, "v6"), good = c("1", " 12 ", "-1")
    )
  )
  for (decoder in decoders) {
    # The corpus' prefixes are no digits, so take its bare suffixes and put
    # them after a readable value as well.
    x <- c(mixed_encodings(), decoder$good, paste0(decoder$good, "\u2003"))
    expect_silent(alone <- lapply(x, decoder$read))
    for (at in list(seq_along(x), rev(seq_along(x)))) {
      expect_silent(a <- decoder$read(x[at]))
      expect_identical(a, do.call(c, alone[at]))
    }
    expect_true(is.na(decoder$read(rawToChar(as.raw(255)))))
    expect_false(is.na(decoder$read(decoder$good[[1L]])))
  }
}

for (locale in list("C", utf8_locales, "ja_JP.SJIS")) {
  test_that(sprintf("a decoder answers each element alone, %s", locale[[1L]]), {
    with_ctype(locale, expect_decoders_ignore_neighbors())
  })
}

test_that("an unreadable element as wide as an address is not one", {
  # The scan failed on this element and so found nothing wrong with it, and its
  # 32 bytes read as 128.0.0.0.
  wide <- paste0(rawToChar(as.raw(255)), strrep("0", 31L))
  for (locale in c("C", "ja_JP.SJIS")) {
    with_ctype(locale, {
      expect_silent(a <- binary_to_addr(c(wide, "\u00e9", strrep("0", 32L))))
      expect_identical(format(a), c(NA, NA, "0.0.0.0"))
      expect_true(is.na(binary_to_addr(wide)))
    })
  }
})

# In these sessions Windows drops the top bit of an unmarked byte when it
# converts it, so that b1 is the digit 1 and a0 a space (#30). Linux and macOS
# cannot show the fault, and have no locale of the second name.
for_each_ascii_session <- function(check) {
  old <- Sys.getlocale("LC_CTYPE")
  on.exit(Sys.setlocale("LC_CTYPE", old), add = TRUE)
  for (locale in c("C", "English_United States.20127")) {
    if (nzchar(suppressWarnings(Sys.setlocale("LC_CTYPE", locale)))) {
      check()
    }
  }
}

test_that("no byte above 7f is a digit or a space in an ASCII session", {
  bits <- strrep("0", 31L)
  for_each_ascii_session(function() {
    for (code in 128:255) {
      byte <- rawToChar(as.raw(code))
      expect_silent(read <- list(
        integer_to_addr(paste0("1", byte), "v4"),
        hex_to_addr(paste0("7f00000", byte)),
        hex_to_addr(paste0("7f000001", byte)),
        binary_to_addr(paste0(bits, byte))
      ))
      expect_true(all(vapply(read, is.na, NA)), info = as.character(code))
    }
  })
})

test_that("a stray byte beside marked text refuses only its own element", {
  for_each_ascii_session(function() {
    x <- c(paste0("1.2.3.", rawToChar(as.raw(0xb1))), "\u00e9", "1.2.3.1")
    for (dialect in all_dialects) {
      expect_identical(is.na(dialect_fn(dialect)(x)), c(TRUE, TRUE, FALSE))
    }
  })
})

test_that("inputs that differ in one stray byte stay distinct", {
  x <- c("1.2.3.4 1", paste0("1.2.3.4 ", rawToChar(as.raw(0xb1))))
  for_each_ascii_session(function() {
    p <- addr_parse(x)
    expect_false(p[1] == p[2])
    expect_identical(unique(p), p)
    expect_identical(duplicated(vctrs::vec_c(p, p[2])), c(FALSE, FALSE, TRUE))
  })
})

# The same fault on any platform: conversions that drop the top bit of unmarked
# text, as Windows does in these sessions, and leave marked text alone.
as_on_windows <- function(code) {
  real <- iconv
  convert <- function(x) {
    unmarked <- which(!is.na(x) & Encoding(x) == "unknown")
    x[unmarked] <- vapply(x[unmarked], function(text) {
      rawToChar(charToRaw(text) & as.raw(0x7f))
    }, "", USE.NAMES = FALSE)
    real(x, "UTF-8", "UTF-8")
  }
  old <- Sys.getlocale("LC_CTYPE")
  on.exit(Sys.setlocale("LC_CTYPE", old), add = TRUE)
  Sys.setlocale("LC_CTYPE", "C")
  testthat::with_mocked_bindings(
    code,
    iconv = function(x, from = "", to = "", ...) {
      if (identical(to, "UTF-8")) convert(x) else real(x, from, to, ...)
    },
    enc2utf8 = convert,
    .package = "base"
  )
}

test_that("a session that drops the top bit is found and worked around", {
  stray <- rawToChar(as.raw(0xb1))
  x <- c(NA, "1", stray, "\u00e9")
  got <- as_on_windows({
    list(
      drops = drops_top_bit(),
      converted = iconv(stray, "", "UTF-8"),
      text = decoder_text(x),
      number = is.na(integer_to_addr(paste0("1", stray), "v4")),
      kind = parse_key(addr_parse(x))$kind
    )
  })
  expect_true(got$drops)
  expect_identical(got$converted, "1")
  expect_identical(got$text, c(NA, "1", NA, "\u00e9"))
  expect_true(got$number)
  expect_identical(got$kind, c(NA, 0L, 1L, 0L))
})

test_that("a Unicode space still groups digits in a UTF-8 locale", {
  # Which characters are spaces is the platform's business, so ask it. Ubuntu
  # 20.04's C.UTF-8 knows only the ASCII ones, its en_US.UTF-8 all of them.
  with_ctype(c("en_US.UTF-8", utf8_locales), {
    skip_if_not(grepl("[[:space:]]", "\u3000"))
    x <- c("7f00\u30000001", "c0000201", rawToChar(as.raw(255)))
    expect_identical(format(hex_to_addr(x)), c("127.0.0.1", "192.0.2.1", NA))
  })
})

test_that("unmarked text in a charset without an e acute is still read", {
  # Shift-JIS is no ASCII session, though it lacks many letters (#30). 81 40 is
  # its wide space, between the halves of 127.0.0.1.
  with_ctype("ja_JP.SJIS", {
    skip_if_not(grepl("[[:space:]]", "\u3000"))
    x <- paste0("7f00", rawToChar(as.raw(c(0x81, 0x40))), "0001")
    expect_identical(format(hex_to_addr(x)), "127.0.0.1")
  })
})

# --- One entrance (#11) -------------------------------------------------------
#
# What each kind of input is to all 14 readers and to `addr_parse()`: text to
# read (`want` is that text), or an error whose message holds `hint`.

entrance_text <- function() {
  literal <- c(a = "::1", b = "0177.0.0.1", c = NA)
  plain <- unname(literal)
  classed <- function(class) structure(plain, class = class)
  s4 <- asS4(classed("a_class"))
  array1 <- array(plain, 3L)
  list(
    character = list(x = plain, want = plain),
    names = list(x = literal, want = literal),
    noquote = list(x = noquote(plain), want = plain),
    AsIs = list(x = I(plain), want = plain),
    fs_path = list(x = classed(c("fs_path", "character")), want = plain),
    `unknown class` = list(x = classed("no_such_class"), want = plain),
    `unknown class, names` = list(
      x = structure(literal, class = "no_such_class"), want = literal
    ),
    `unknown class, other attributes` = list(
      x = structure(plain, class = "no_such_class", unit = "host"), want = plain
    ),
    `S4 object` = list(x = s4, want = plain),
    # Not dimensions, though a partial match on "dim" would find it.
    `a "dims" attribute` = list(
      x = structure(plain, class = "no_such_class", dims = 1:2), want = plain
    ),
    `one dimension` = list(x = array1, want = array1),
    factor = list(x = factor(plain), want = plain),
    `ordered factor` = list(x = factor(plain, ordered = TRUE), want = plain),
    `NULL` = list(x = NULL, want = character()),
    empty = list(x = character(), want = character()),
    `empty classed` = list(x = noquote(character()), want = character()),
    `NA` = list(x = NA, want = NA_character_),
    `character NA` = list(x = NA_character_, want = NA_character_)
  )
}

entrance_errors <- function() {
  number <- "integer_to_addr()"
  shape <- "without dimensions"
  other <- "Pass a character vector"
  list(
    double = list(x = 2130706433, hint = number),
    integer = list(x = 1L, hint = number),
    `integer NA` = list(x = NA_integer_, hint = number),
    `empty integer` = list(x = integer(), hint = number),
    logical = list(x = TRUE, hint = other),
    raw = list(x = as.raw(1L), hint = other),
    list = list(x = list("::1"), hint = other),
    `empty list` = list(x = list(), hint = other),
    `data frame` = list(x = data.frame(x = "::1"), hint = "columns"),
    # A bignum integer, which is stored as character. Built by hand, because
    # bignum is optional.
    bignum = list(
      x = structure(
        "4294967297",
        class = c("bignum_biginteger", "bignum_vctr", "vctrs_vctr")
      ),
      hint = number
    ),
    matrix = list(x = matrix("::1"), hint = shape),
    `IPv4 matrix` = list(x = matrix(c("1.2.3.4", "::1"), 1L), hint = shape),
    array = list(x = array("::1", c(1L, 1L, 1L)), hint = shape),
    `classed matrix` = list(x = noquote(matrix("::1")), hint = shape),
    `factor matrix` = list(
      x = structure(factor("::1"), dim = c(1L, 1L)), hint = shape
    ),
    raddr_address = list(x = addr_strict("::1"), hint = "addr_format()"),
    raddr_parse = list(x = addr_parse("::1"), hint = "addr_input()"),
    Date = list(x = as.Date("2026-12-24"), hint = other),
    `function` = list(x = mean, hint = other)
  )
}

test_that("text is text to all 14 readers and addr_parse(), class or not", {
  for (kind in names(entrance_text())) {
    case <- entrance_text()[[kind]]
    expect_silent(p <- addr_parse(case$x))
    expect_identical(addr_input(p), unname(case$want), info = kind)
    expect_identical(p, addr_parse(case$want), info = kind)
    for (dialect in all_dialects) {
      read <- dialect_fn(dialect)
      info <- paste(kind, dialect)
      expect_silent(a <- read(case$x))
      expect_identical(a, read(unname(as.vector(case$want))), info = info)
      expect_identical(a, addr_reading(p, dialect), info = info)
    }
  }
})

test_that("anything else is the same error from all 15 functions", {
  readers <- c(lapply(all_dialects, dialect_fn), addr_parse)
  names(readers) <- c(all_dialects, "addr_parse")
  for (kind in names(entrance_errors())) {
    case <- entrance_errors()[[kind]]
    caught <- lapply(readers, function(read) {
      tryCatch(read(case$x), error = identity)
    })
    for (reader in names(caught)) {
      info <- paste(kind, reader)
      # The vctrs classes are the ones callers could already catch.
      expect_s3_class(caught[[reader]], "raddr_error_type")
      expect_s3_class(caught[[reader]], "vctrs_error")
      # The error names the function that was called, not an internal one.
      expect_identical(
        conditionCall(caught[[reader]])[[1L]], quote(read), info = info
      )
      expect_identical(
        class(caught[[reader]]), class(caught[[1L]]), info = info
      )
      expect_identical(
        conditionMessage(caught[[reader]]), conditionMessage(caught[[1L]]),
        info = info
      )
    }
    expect_match(conditionMessage(caught[[1L]]), case$hint, fixed = TRUE)
  }
  expect_error(addr_parse(1), class = "vctrs_error_cast")
  expect_error(addr_parse(mean), class = "vctrs_error_scalar_type")
})

test_that("a classed character vector reaches the curl fallback", {
  tail <- paste0("1.2.3.4 ", rawToChar(as.raw(255)))
  Encoding(tail) <- "bytes"
  x <- c("127.0.0.1", tail)
  for (dialect in core_dialects) {
    read <- dialect_fn(dialect)
    expect_identical(read(noquote(x)), read(x), info = dialect)
  }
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
