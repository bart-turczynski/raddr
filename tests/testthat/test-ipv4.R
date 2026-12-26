# The IPv4 dialects. See docs/architecture.md sections 3.1 to 3.3.

# --- ends_in_a_number() ------------------------------------------------------

test_that("ends_in_a_number() fires on the labels the number parser accepts", {
  expect_true(all(ends_in_a_number(c("1.2.3.4", "foo.09", "foo.0x4", "0x1f"))))
  expect_true(all(ends_in_a_number(c("1.2.3.08.", "1.", "0x"))))
})

test_that("ends_in_a_number() is FALSE for names, NA and empty", {
  expect_false(any(ends_in_a_number(c("example.com", "1.2.3.4a", "0xg"))))
  expect_identical(ends_in_a_number(c(NA_character_, "")), c(FALSE, FALSE))
})

# --- parse_ipv4_number() -----------------------------------------------------

test_that("the radix is sniffed per part", {
  parsed <- parse_ipv4_number(c("10", "010", "0x10", "0X10"))
  expect_identical(parsed$value, c(10, 8, 16, 16))
  expect_true(all(parsed$status == "ok"))
})

test_that("the alphabet is validated before conversion, so 09 is not 9", {
  parsed <- parse_ipv4_number(c("09", "08", "0xg", "1e2", "-1"))
  expect_true(all(parsed$status == "not_a_number"))
})

test_that("a digitless 0x is a zero, and is flagged as empty", {
  parsed <- parse_ipv4_number("0x")
  expect_identical(parsed$value, 0)
  expect_identical(parsed$status, "ok")
  expect_true(parsed$empty)
})

test_that("radix prefixes are ignorable, for the decimal-only dialects", {
  parsed <- parse_ipv4_number(c("010", "0x10"), hex = FALSE, octal = FALSE)
  expect_identical(parsed$value[[1]], 10)
  expect_identical(parsed$status[[2]], "not_a_number")
})

test_that("overflow is reported but still carries the wrapped value", {
  parsed <- parse_ipv4_number(c("4294967295", "4294967296", "4294967297"))
  expect_identical(parsed$status, c("ok", "overflow", "overflow"))
  expect_identical(parsed$value, c(4294967295, 0, 1))
  expect_identical(parsed$high, c(0, 1, 1))
})

test_that("the wrapped value is exact for digit runs far past 2^32", {
  # Verified against Apple inet_aton: 1e26 wraps to 227.255.255.255
  # [verified 2026-07-26].
  parsed <- parse_ipv4_number("99999999999999999999999999")
  expect_identical(parsed$status, "overflow")
  expect_identical(parsed$value, 3825205247)
})

test_that("a long run is checked whole, at every length around the cut", {
  # Only the last 22 octal, 64 decimal or 16 hex digits are converted, so an
  # invalid digit in front of them has to be found before they are dropped.
  runs <- list(
    list(prefix = "0", digit = "7", bad = c("8", "9", "a", " "), cut = 22L),
    list(prefix = "", digit = "9", bad = c("a", "z", "-", " "), cut = 64L),
    list(prefix = "0x", digit = "f", bad = c("g", "x", "-", " "), cut = 16L)
  )
  for (run in runs) {
    for (len in run$cut + (-1:2)) {
      valid <- strrep(run$digit, len)
      parsed <- parse_ipv4_number(paste0(run$prefix, valid))
      expect_false(parsed$status == "not_a_number", info = paste(valid))
      # The bad digit first, just before the kept tail, and last. A leading "0"
      # with an "8" later is still octal; with an "a" it is a decimal run.
      for (bad in run$bad) {
        for (at in unique(c(1L, max(1L, len - run$cut), len))) {
          spoiled <- valid
          substr(spoiled, at, at) <- bad
          text <- paste0(run$prefix, spoiled)
          expect_identical(
            parse_ipv4_number(text)$status, "not_a_number", info = text
          )
        }
      }
    }
  }
})

test_that("no reader finds an address in a long run with a bad digit", {
  # Apple's inet_aton() rejects all four [verified 2026-12-24].
  x <- c(
    paste0("09", strrep("0", 11L)),
    paste0("example", strrep("0", 34L)),
    paste0("z", strrep("0", 24L), "2130706433"),
    paste0("1.2.3.0xg", strrep("0", 8L))
  )
  for (dialect in all_dialects) {
    expect_true(all(is.na(dialect_fn(dialect)(x))), info = dialect)
  }
  # Only the octal row ends in a number, so only it is an attempt at an
  # address, and its reason is the digit, not the size.
  p <- addr_parse(x[[1L]])
  for (dialect in c("whatwg", "aton", "aton_glibc", "aton_musl")) {
    expect_identical(
      addr_codes(p, dialect)[[1L]], "not_a_number", info = dialect
    )
  }
  # In a longer literal the other parts keep their own reasons.
  mixed <- addr_parse(paste0("0x1g", strrep("0", 8L), ".1.2.256"))
  for (dialect in c("whatwg", "aton", "aton_glibc", "aton_musl")) {
    expect_identical(
      addr_codes(mixed, dialect)[[1L]], c("not_a_number", "out_of_range"),
      info = dialect
    )
  }
})

test_that("inet_aton checks a dotted part on its value modulo 2^64", {
  # Apple's inet_aton(), recorded 2026-12-24 on Darwin 25.6.0 (#24). The whole
  # number is cut to 32 bits and never checked; a part of a dotted literal wraps
  # at 64 bits and is checked after that.
  apple <- rows_table(
    c("input", "aton"),
    "1.0x10000000000000001", "1.0.0.1",
    "1.18446744073709551617", "1.0.0.1",
    "18446744073709551617.1", "1.0.0.1",
    "1.1.0xAF00000000000008C9", "1.1.8.201",
    # Each base, one digit past what the loop keeps.
    "1.02000000000000000000001", "1.0.0.1",
    "1.01000000000000000000000001", "1.0.0.1",
    "1.0x1000000000000000000000001", "1.0.0.1",
    paste0("1.18446744073709551616", strrep("0", 43L), "5"), "1.0.0.5",
    # Every part wrapped, the last to its bound.
    paste(
      "36893488147419103235", "18446744073709551618", "18446744073709551619",
      "18446744073709551871", sep = "."
    ), "3.2.3.255",
    # Either side of the bound on what is left.
    "1.18446744073726328831", "1.255.255.255",
    "1.18446744073726328832", "",
    # Past 32 bits and short of 64, nothing has wrapped.
    "1.0x100000001", "", "0x100000001.1", "", "4294967297.1", "",
    "1.18446744073709551615", "",
    # The highest digit the loop keeps is the only one past 32 bits.
    "1.01000000000000000000001", "", "1.0x1000000000000001", "",
    "1.0x1000000000000000g", ""
  )
  accepted <- nzchar(apple$aton)
  want <- ifelse(accepted, apple$aton, NA_character_)
  for (dialect in c("aton", "getaddrinfo", "curl")) {
    expect_identical(
      addr_format(dialect_fn(dialect)(apple$input)), want, info = dialect
    )
  }
  # An overflow is final for everyone else, glibc and musl included.
  for (dialect in setdiff(all_dialects, c("aton", "getaddrinfo", "curl"))) {
    expect_true(all(is.na(dialect_fn(dialect)(apple$input))), info = dialect)
  }

  p <- addr_parse(apple$input)
  expect_true(all(lengths(addr_codes(p, "aton")[accepted]) == 0L))
  expect_identical(
    addr_codes(addr_parse("1.0x100000001"), "aton")[[1L]], "out_of_range"
  )
  expect_true(all(addr_is_divergent(p)[accepted]))
})

test_that("leading zeros do not change the value at any width", {
  parsed <- parse_ipv4_number(
    c("1", "0000000000000000001"),
    octal = FALSE
  )
  expect_identical(parsed$value, c(1, 1))
})

# --- the divergence table ----------------------------------------------------
#
# Section 3.3, the eight rows the whole package is built to explain. Spelled out
# here rather than read from the fixture, because if this table ever changes the
# diff should be impossible to miss.

test_that("the section 3.3 divergence table holds", {
  no <- NA_character_
  input <- c(
    "127.0.0.1", "0177.0.0.1", "192.0.010.1", "192.0.048.1",
    "4294967296", "1.2.3.", "2130706433", "10.048.1.1"
  )
  expected <- list(
    strict = c(
      "127.0.0.1", no, no, no,
      no, no, no, no
    ),
    whatwg = c(
      "127.0.0.1", "127.0.0.1", "192.0.8.1", no,
      no, "1.2.0.3", "127.0.0.1", no
    ),
    pton = c(
      "127.0.0.1", "177.0.0.1", "192.0.10.1", "192.0.48.1",
      no, no, no, "10.48.1.1"
    ),
    aton = c(
      "127.0.0.1", "127.0.0.1", "192.0.8.1", no,
      "0.0.0.0", no, "127.0.0.1", no
    ),
    getaddrinfo = c(
      "127.0.0.1", "177.0.0.1", "192.0.10.1", "192.0.48.1",
      "0.0.0.0", no, "127.0.0.1", "10.48.1.1"
    ),
    curl = c(
      "127.0.0.1", "127.0.0.1", "192.0.8.1", "192.0.48.1",
      "0.0.0.0", no, "127.0.0.1", "10.48.1.1"
    )
  )

  for (dialect in names(expected)) {
    expect_identical(
      format(dialect_fn(dialect)(input)),
      expected[[dialect]],
      label = dialect
    )
  }
})

# --- and the same table, read out of the design record (RADD-fdfcmbdi) -------
#
# The table above is spelled out so the diff is loud. That leaves one gap: the
# prose could still drift away from it, and section 3.3 is the package's
# headline claim. So the markdown table is parsed and run too -- every row and
# every column -- which makes the document itself the fixture, and a silent edit
# to it a test failure.
#
# Skipped in the built package, where docs/ is not shipped.

architecture_divergence <- function() {
  path <- testthat::test_path("..", "..", "docs", "architecture.md")
  skip_if_not(file.exists(path), "docs/architecture.md is not in the tarball")
  lines <- readLines(path, warn = FALSE)

  # Only the file's absence is a skip. A file that is present but has lost the
  # section is the drift this test exists to catch, so that fails instead --
  # a skip would report the fixture going missing as nothing at all.
  start <- grep("^### 3\\.3 Measured divergence", lines)
  if (length(start) != 1L) {
    stop("section 3.3 is not where it was in docs/architecture.md")
  }
  rows <- grep("^\\| `[0-9.]+` \\|", lines[seq.int(start, start + 20L)],
               value = TRUE)
  if (length(rows) == 0L) {
    stop("no divergence table under section 3.3 in docs/architecture.md")
  }

  cells <- strsplit(
    sub("^\\| ", "", sub(" \\|$", "", rows)),
    " | ",
    fixed = TRUE
  )
  table <- as.data.frame(do.call(rbind, cells), stringsAsFactors = FALSE)
  names(table) <- c("input", "strict", "whatwg", "pton", "aton",
                    "getaddrinfo", "curl")
  table$input <- gsub("`", "", table$input, fixed = TRUE)
  # "reject" is how the document spells what `format()` renders as NA.
  table[table == "reject"] <- NA_character_
  table
}

test_that("every row of the section 3.3 table is reproduced", {
  table <- architecture_divergence()

  # The document is the fixture, so its shape is asserted before its contents:
  # a table that lost a row would otherwise pass by testing less.
  expect_identical(nrow(table), 8L)
  expect_identical(
    table$input,
    c("127.0.0.1", "0177.0.0.1", "192.0.010.1", "192.0.048.1",
      "4294967296", "1.2.3.", "2130706433", "10.048.1.1")
  )
  # And it is a divergence table: no column is a copy of another.
  dialects <- c("strict", "whatwg", "pton", "aton", "getaddrinfo", "curl")
  pairs <- utils::combn(dialects, 2L)
  expect_true(all(apply(pairs, 2L, function(p) {
    !identical(table[[p[[1L]]]], table[[p[[2L]]]])
  })))

  for (dialect in dialects) {
    expect_identical(
      format(dialect_fn(dialect)(table$input)),
      table[[dialect]],
      label = dialect
    )
  }
})

# --- the measured dialects, against the recorded oracle ----------------------
#
# data-raw/oracle-ipv4.py and data-raw/oracle-ipv4.R regenerate this fixture
# from Apple libc, ada, Go net/netip and real curl. If a libc, libcurl or Go
# upgrade changes a row, this fails and the model gets revisited rather than
# silently drifting.

test_that("every measured dialect matches the recorded oracle", {
  oracle <- read.csv(
    test_path("fixtures", "ipv4-oracle.csv"),
    colClasses = "character",
    na.strings = NULL
  )
  input <- unescape_control(oracle$input)

  for (dialect in c("pton", "aton", "getaddrinfo", "whatwg", "curl")) {
    expected <- oracle[[dialect]]
    # "-" marks a row the oracle could not measure for that dialect, which
    # data-raw/oracle-ipv4.R explains.
    keep <- expected != "-"
    expected <- expected[keep]
    expected[!nzchar(expected)] <- NA_character_
    expect_identical(
      format(dialect_fn(dialect)(input[keep])),
      expected,
      label = dialect
    )
  }
})

test_that("Go net/netip reads IPv4 exactly as strict does", {
  # Section 3.1 files Python ipaddress, Go and Rust under one "strict" dialect.
  # Python is measured as the pyip column of the IPv6 fixture; Go is measured
  # here. The grouping is an assertion about three implementations, so it is
  # worth one that actually runs them: a row where Go and raddr's strict part
  # company falsifies the grouping rather than the parser.
  oracle <- read.csv(
    test_path("fixtures", "ipv4-oracle.csv"),
    colClasses = "character",
    na.strings = NULL
  )
  input <- unescape_control(oracle$input)
  expected <- oracle$netip
  expected[!nzchar(expected)] <- NA_character_
  expect_identical(format(addr_strict(input)), expected)
})

test_that("inet_aton stops at the first whitespace and ignores the rest", {
  # [verified 2026-07-26] against Apple libc.
  accepted <- c("1.2.3.4 ", "1.2.3.4\t", "1.2.3.4\r\n", "1.2.3.4  ",
                "1.2.3.4 x", "1.2.3.4\v", "1.2.3.4\f")
  expect_identical(
    format(addr_aton(accepted)),
    rep("1.2.3.4", length(accepted))
  )
  expect_identical(format(addr_aton("127.0.0.1 junk")), "127.0.0.1")
  expect_identical(format(addr_aton("1.2 .3.4")), "1.0.0.2")
  expect_identical(format(addr_aton("1 ")), "0.0.0.1")

  # Leading whitespace leaves nothing to parse, and glued-on garbage is not
  # whitespace at all.
  expect_true(is.na(addr_aton(" 1.2.3.4")))
  expect_true(is.na(addr_aton("\t1.2.3.4")))
  expect_true(is.na(addr_aton("1.2.3.4x")))
})

test_that("getaddrinfo rejects whitespace that bare aton would accept", {
  # The one place the pton-then-aton composition leaks [verified 2026-07-26].
  expect_identical(format(addr_aton("1.2.3.4 ")), "1.2.3.4")
  expect_true(is.na(addr_getaddrinfo("1.2.3.4 ")))
})

test_that("a digitless 0x is allowed everywhere but the final aton part", {
  # [verified 2026-07-26] against Apple libc.
  expect_identical(
    format(addr_aton(c("0x.1", "0x.0x.0"))),
    c("0.0.0.1", "0.0.0.0")
  )
  expect_true(all(is.na(addr_aton(c("0x", "0X", "0x.0x", "1.0x", "1.2.0x")))))

  # WHATWG has no such carve-out: a bare 0x is simply zero.
  expect_identical(format(addr_whatwg("0x")), "0.0.0.0")
})

# --- per-dialect behavior ----------------------------------------------------

test_that("strict is the RFC grammar, not inet_pton", {
  expect_identical(format(addr_strict("127.0.0.1")), "127.0.0.1")
  # The conflation corrected in section 9: these two disagree.
  expect_true(is.na(addr_strict("0177.0.0.1")))
  expect_identical(format(addr_pton("0177.0.0.1")), "177.0.0.1")

  expect_true(all(is.na(addr_strict(
    c("0x7f.0.0.1", "127.1", "2130706433", "1.2.3.", "010.0.0.1")
  ))))
})

test_that("whatwg drops one trailing dot and rejects overflow", {
  expect_identical(format(addr_whatwg("1.2.3.")), "1.2.0.3")
  expect_true(is.na(addr_whatwg("1.2.3..")))
  expect_true(is.na(addr_whatwg("4294967296")))
  expect_identical(format(addr_whatwg("4294967295")), "255.255.255.255")
})

test_that("aton range-checks every arity except the whole-host number", {
  # [verified 2026-07-26]: k = 1 truncates to 32 bits, k >= 2 rejects.
  expect_identical(format(addr_aton("4294967296")), "0.0.0.0")
  expect_true(is.na(addr_aton("1.4294967296")))
  expect_identical(format(addr_aton("127.16777215")), "127.255.255.255")
  expect_true(is.na(addr_aton("127.16777216")))
})

test_that("the compositions are the two precedence orderings", {
  # The value of the whole package, in one row: curl reaches a host a browser
  # refuses to dial, because aton runs first and pton catches what it drops.
  expect_true(is.na(addr_whatwg("192.0.048.1")))
  expect_true(is.na(addr_aton("192.0.048.1")))
  expect_identical(format(addr_curl("192.0.048.1")), "192.0.48.1")

  # And the orderings genuinely differ from each other.
  expect_identical(format(addr_getaddrinfo("0177.0.0.1")), "177.0.0.1")
  expect_identical(format(addr_curl("0177.0.0.1")), "127.0.0.1")
})

# --- the type contract -------------------------------------------------------

test_that("the parsers return v4 addresses and NA family on rejection", {
  parsed <- addr_strict(c("1.2.3.4", "nope"))
  expect_identical(as.character(addr_family(parsed)), c("v4", NA))
  expect_true(is.na(parsed[[2]]))
})

test_that("128.0.0.0 survives the parsers (the 0x80000000 address)", {
  # Where section 5.1.1 meets the parsers: this address lands on the reserved
  # bit pattern, and must still equal itself.
  for (parser in list(addr_strict, addr_whatwg, addr_pton, addr_aton)) {
    parsed <- parser("128.0.0.0")
    expect_identical(format(parsed), "128.0.0.0")
    expect_same_address(parsed, parsed)
  }
  expect_identical(format(addr_aton("2147483648")), "128.0.0.0")
})

test_that("the parsers are vectorized and length-stable", {
  x <- c("1.2.3.4", NA, "", "nope", "0177.0.0.1")
  for (parser in list(addr_strict, addr_whatwg, addr_pton, addr_aton,
                      addr_getaddrinfo, addr_curl)) {
    expect_equal(vctrs::vec_size(parser(x)), 5L)
  }
  expect_equal(vctrs::vec_size(addr_whatwg(character())), 0L)
})

test_that("a large vector parses in one pass", {
  x <- rep(c("0177.0.0.1", "192.0.048.1", "nope"), length.out = 1000)
  expect_identical(
    format(addr_curl(x)),
    rep(c("127.0.0.1", "192.0.48.1", NA), length.out = 1000)
  )
})

test_that("a host is read as it stands, neither percent-decoded nor mapped", {
  # What a URL parser does to a host first is not part of any dialect, and
  # `?dialects` says so (#37).
  encoded <- c(
    "127.0.0.%31", "%31%32%37.0.0.1", "\uff11\uff12\uff17.0.0.1",
    "127\u30020\u30020\u30021"
  )
  for (dialect in all_dialects) {
    expect_true(all(is.na(dialect_fn(dialect)(encoded))), info = dialect)
  }
  decoded <- c(utils::URLdecode(encoded[[1]]), utils::URLdecode(encoded[[2]]))
  expect_identical(addr_format(addr_whatwg(decoded)), rep("127.0.0.1", 2L))
  expect_identical(addr_format(addr_curl(decoded)), rep("127.0.0.1", 2L))
})
