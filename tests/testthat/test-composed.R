# The combined dialects, pinned (#12): `getaddrinfo` and `curl`, for Apple,
# glibc and musl. Each tries one grammar and falls back to another, so what is
# pinned is the whole answer to a literal: address, zone, outcome and codes.
#
# fixtures/composed-dialects.csv records what raddr answers, not what a libc
# does; test-libc.R and test-ipv6.R hold raddr against the measurements. A
# change that means to alter an answer edits the rows by hand, so the diff
# shows each answer that moved.
#
# Columns: `input`, escaped as unescape_control() reads it; `dialect`;
# `address`, fully expanded with its zone, empty where there is none; `family`;
# `outcome`; `codes`, separated by spaces; and `first`, whether the grammar the
# dialect tries first answers the literal. A row it answers never reaches the
# fallback, so the two kinds of row take different paths through a vector.

pinned_columns <- c("address", "family", "outcome", "codes")

composed_dialects <- c(
  "getaddrinfo", "curl",
  "getaddrinfo_glibc", "curl_glibc",
  "getaddrinfo_musl", "curl_musl"
)

composed_pins <- function(dialect) {
  d <- read.csv(
    test_path("fixtures", "composed-dialects.csv"),
    colClasses = "character", na.strings = NULL
  )
  d <- d[d$dialect == dialect, ]
  d$literal <- unescape_control(d$input)
  d
}

# What raddr says about a vector, in the columns of the fixture.
composed_answers <- function(x, dialect) {
  p <- addr_parse(x)
  reading <- addr_reading(p, dialect)
  # The dialect's own function and the accessor are one answer.
  expect_identical(dialect_fn(dialect)(x), reading, info = dialect)
  address <- addr_expand(reading)
  address[is.na(reading)] <- ""
  data.frame(
    address = address,
    family = ifelse(is.na(reading), "", as.character(addr_family(reading))),
    outcome = as.character(addr_outcome(p, dialect)),
    codes = vapply(addr_codes(p, dialect), paste, "", collapse = " ")
  )
}

expect_pinned <- function(d, at, dialect, label) {
  want <- d[at, pinned_columns]
  rownames(want) <- NULL
  got <- composed_answers(d$literal[at], dialect)
  # The pins hold no NA, so an NA answer is a difference and not a gap.
  differs <- rowSums(is.na(got) | got != want) > 0
  expect_identical(
    got[differs, ], want[differs, ],
    label = paste(c(dialect, label, d$input[at][differs]), collapse = " ")
  )
}

test_that("the pins cover the same literals for every combined dialect", {
  inputs <- lapply(composed_dialects, function(dialect) {
    composed_pins(dialect)$input
  })
  expect_true(all(vapply(inputs, identical, NA, inputs[[1L]])))
  expect_false(anyDuplicated(inputs[[1L]]) > 0L)
})

test_that("every combined dialect gives its pinned answers", {
  for (dialect in composed_dialects) {
    d <- composed_pins(dialect)
    expect_pinned(d, seq_len(nrow(d)), dialect, "in order")
    expect_pinned(d, rev(seq_len(nrow(d))), dialect, "reversed")
  }
})

test_that("an answer does not depend on the rows around it", {
  for (dialect in composed_dialects) {
    d <- composed_pins(dialect)
    first <- d$first == "yes"
    expect_setequal(first, c(TRUE, FALSE))

    expect_pinned(d, which(first), dialect, "only rows answered first")
    expect_pinned(d, which(!first), dialect, "only the other rows")
    # Alternating, each row beside one of the other kind.
    n <- nrow(d)
    mixed <- c(rbind(rep_len(which(first), n), rep_len(which(!first), n)))
    expect_pinned(d, mixed, dialect, "alternating")
    for (i in seq_len(n)) {
      expect_pinned(d, i, dialect, "alone")
    }
  }
})

test_that("a missing row stays missing between answered and refused ones", {
  x <- c("127.0.0.1", NA, "0177.1", NA, "1.2.3.4 ", NA, "::1", NA)
  gap <- is.na(x)
  for (dialect in composed_dialects) {
    p <- addr_parse(x)
    expect_true(all(is.na(addr_reading(p, dialect)[gap])), info = dialect)
    expect_true(all(is.na(addr_outcome(p, dialect)[gap])), info = dialect)
    expect_true(all(lengths(addr_codes(p, dialect)[gap]) == 0L), info = dialect)
    expect_identical(
      addr_reading(p, dialect)[!gap], dialect_fn(dialect)(x[!gap]),
      info = dialect
    )
  }
})
