# addr_parse() and the raddr_parse record.
# See docs/architecture.md sections 4, 5.2, 5.2.1 and 6.1.

# --- The record ---------------------------------------------------------------

test_that("addr_parse() returns one element per input", {
  p <- addr_parse(c("127.0.0.1", "::1", "nonsense"))
  expect_true(is_raddr_parse(p))
  expect_identical(vctrs::vec_size(p), 3L)
  expect_false(is_raddr_parse("127.0.0.1"))
})

test_that("the record carries the fields section 5.2 lists", {
  p <- addr_parse("127.0.0.1")
  expect_setequal(
    vctrs::fields(p),
    c("input", raddr_primitives, "outcome", "codes", "status")
  )
  expect_identical(addr_input(p), "127.0.0.1")
})

test_that("outcome and codes are four columns, one per primitive", {
  p <- addr_parse(c("127.0.0.1", "nonsense"))
  outcome <- vctrs::field(p, "outcome")
  codes <- vctrs::field(p, "codes")
  expect_named(outcome, raddr_primitives)
  expect_named(codes, raddr_primitives)
  expect_identical(nrow(outcome), 2L)
  expect_true(all(vapply(outcome, is.factor, logical(1L))))
  expect_identical(levels(outcome$strict), raddr_outcomes)
})

test_that("the empty vector parses to an empty record", {
  p <- addr_parse(character())
  expect_identical(vctrs::vec_size(p), 0L)
  expect_identical(addr_status(p), factor(levels = raddr_statuses))
  expect_output(print(p), "raddr_parse")
})

test_that("a missing input is missing everywhere", {
  p <- addr_parse(c("127.0.0.1", NA))
  expect_true(is.na(addr_status(p)[[2L]]))
  expect_true(is.na(addr_outcome(p, "strict")[[2L]]))
  expect_true(is.na(addr_family(addr_reading(p, "whatwg"))[[2L]]))
  expect_identical(addr_codes(p)[[2L]], character())
})

test_that("addr_parse() casts rather than demanding character", {
  expect_error(addr_parse(list(1)), class = "vctrs_error_cast")
})

# --- Per-dialect outcomes: the case a scalar status cannot express ------------

test_that("4294967296 is three different rejections and one acceptance", {
  p <- addr_parse("4294967296")

  expect_identical(as.character(addr_outcome(p, "aton")), "ok")
  expect_identical(addr_format(addr_reading(p, "aton")), "0.0.0.0")

  expect_identical(as.character(addr_outcome(p, "whatwg")), "rejected")
  expect_identical(addr_codes(p, "whatwg")[[1L]], "out_of_range")

  expect_identical(as.character(addr_outcome(p, "strict")), "rejected")
  expect_true("wrong_part_count" %in% addr_codes(p, "strict")[[1L]])

  # And out_of_range is a code on the dialect that overflowed, never a status.
  expect_identical(as.character(addr_status(p)), "divergent")
  expect_false("out_of_range" %in% raddr_statuses)
})

test_that("0177.0.0.1 is one string and three hosts", {
  p <- addr_parse("0177.0.0.1")
  expect_identical(addr_codes(p, "strict")[[1L]], "leading_zero")
  expect_identical(addr_format(addr_reading(p, "whatwg")), "127.0.0.1")
  expect_identical(addr_format(addr_reading(p, "pton")), "177.0.0.1")
  expect_identical(addr_format(addr_reading(p, "aton")), "127.0.0.1")
  expect_true(addr_is_divergent(p))
})

test_that("the zone is a rejection on paper and a reading in reality", {
  p <- addr_parse("fe80::1%lo0")
  expect_identical(addr_codes(p, "strict")[[1L]], "zone_not_permitted")
  expect_identical(addr_codes(p, "whatwg")[[1L]], "zone_not_permitted")
  expect_identical(addr_zone(addr_reading(p, "pton")), "lo0")
  expect_identical(as.character(addr_status(p)), "divergent")
})

# --- The derived status -------------------------------------------------------

test_that("the derived status is what section 5.2 says it is", {
  rows <- rows_table(
    c("input", "status"),
    "127.0.0.1", "ok",
    "::1", "ok",
    "::ffff:127.0.0.1", "ok",
    "0177.0.0.1", "divergent",
    "4294967296", "divergent",
    "192.0.048.1", "divergent",
    "1.2.3.4 junk", "divergent",
    "fe80::1%lo0", "divergent",
    "example.com", "not_an_address",
    "", "not_an_address",
    "1.2.3.4.5", "malformed",
    "1:2:3:4:5:6:7", "malformed",
    "256.256.256.256", "malformed"
  )
  status <- as.character(addr_status(addr_parse(rows$input)))
  expect_identical(status, rows$status)
})

test_that("an IPv6 address is not divergent merely because aton is AF_INET", {
  # The whole point of section 5.2.1: a dialect with no grammar for the family
  # has no reading to withhold, so its silence is not dissent. Otherwise every
  # IPv6 address on earth is `divergent`.
  p <- addr_parse(c("::1", "::ffff:1.2.3.4", "2001:db8::1"))
  expect_true(all(addr_status(p) == "ok"))
  expect_true(all(addr_outcome(p, "aton") == "not_an_address"))
  expect_true(all(lengths(addr_codes(p, "aton")) == 0L))
})

test_that("aton's outcome does not depend on how the tail is spelled", {
  p <- addr_parse(c("::ffff:1.2.3.4", "::ffff:102:304"))
  expect_identical(
    as.character(addr_outcome(p, "aton")),
    c("not_an_address", "not_an_address")
  )
})

test_that("a lone acceptance still makes the row divergent", {
  # `aton` stops at the first space and finds an address the other three do not
  # see at all. That is a real disagreement, unlike the case above.
  p <- addr_parse("1.2.3.4 junk")
  expect_identical(as.character(addr_status(p)), "divergent")
  expect_identical(addr_format(addr_reading(p, "aton")), "1.2.3.4")
  expect_identical(as.character(addr_outcome(p, "strict")), "rejected")
})

test_that("unanimous acceptance of different values is still divergent", {
  # All four accept "1.1", and they do not agree about what it is.
  p <- addr_parse("1.1")
  expect_identical(as.character(addr_status(p)), "divergent")
})

test_that("agreement on the value must include the family", {
  p <- addr_parse("::ffff:127.0.0.1")
  expect_identical(
    addr_family(addr_reading(p, "whatwg")),
    factor("v6_4in6", levels = addr_families)
  )
  expect_false(addr_reading(p, "whatwg") == addr_strict("127.0.0.1"))
})

# --- Accessors ----------------------------------------------------------------

test_that("the accessors admit every dialect name", {
  expect_setequal(raddr_dialects, all_dialects)
  p <- addr_parse("0177.0.0.1")
  for (dialect in raddr_dialects) {
    expect_true(is_raddr_address(addr_reading(p, dialect)))
    expect_s3_class(addr_outcome(p, dialect), "factor")
    expect_type(addr_codes(p, dialect), "list")
  }
})

test_that("an unknown dialect is an error, not a silent default", {
  p <- addr_parse("127.0.0.1")
  expect_error(addr_reading(p, "browser"), class = "raddr_error_dialect")
  expect_error(addr_outcome(p, NA), class = "raddr_error_dialect")
  expect_error(
    addr_codes(p, c("strict", "whatwg")),
    class = "raddr_error_dialect"
  )
})

test_that("the accessors reject anything that is not a raddr_parse", {
  expect_error(addr_status("127.0.0.1"), class = "raddr_error_type")
  expect_error(addr_reading(addr_strict("127.0.0.1"), "strict"),
    class = "raddr_error_type"
  )
})

test_that("addr_codes() unions by default and narrows on request", {
  p <- addr_parse("0177.0.0.1")
  expect_identical(addr_codes(p)[[1L]], "leading_zero")
  expect_identical(addr_codes(p, "whatwg")[[1L]], character())
})

test_that("codes come back in registry order however they were collected", {
  p <- addr_parse("4294967296")
  codes <- addr_codes(p, "strict")[[1L]]
  expect_identical(codes, parse_code_levels[parse_code_levels %in% codes])
})

test_that("a shrugged-at row has no codes, an accepted one only the fold", {
  p <- addr_parse(c("127.0.0.1", "example.com"))
  expect_identical(addr_codes(p), list(character(), character()))

  # `zone_fold_host_dependent` is the whole exception, and it is pton's.
  p <- addr_parse(corpus_literals())
  for (dialect in raddr_dialects) {
    accepted <- which(addr_outcome(p, dialect) == "ok")
    expect_identical(
      unique(as.character(unlist(addr_codes(p, dialect)[accepted]))),
      if (dialect == "pton") "zone_fold_host_dependent" else character(),
      info = dialect
    )
  }
})

# --- Apple's zone fold (section 3.5.3, RADD-kpysgnpr) -------------------------
#
# Apple's `inet_pton()` rewrites the second hextet of a zoned fe80::/10 address
# from the host's interface table. raddr keeps the bits and the zone apart, and
# says so with the one code an accepted reading carries.

zone_fold_inputs <- c(
  "fe80::1%lo0", "FE80::1%lo0", "fe80:abcd::1%lo0", "fe80::%lo0",
  "fe80::1%1", "fe80:abcd::1%1", "fe80::1%bogus0", "fe80::1%lo0 ",
  "febf::1%lo0"
)

test_that("a zoned link-local literal reads the same, fold or no fold", {
  p <- addr_parse(zone_fold_inputs)
  expect_true(all(addr_outcome(p, "pton") == "ok"))
  expect_true(all(addr_status(p) == "divergent"))
  expect_identical(
    sub("%.*$", "", addr_format(addr_reading(p, "pton"))),
    c(
      "fe80::1", "fe80::1", "fe80:abcd::1", "fe80::", "fe80::1",
      "fe80:abcd::1", "fe80::1", "fe80::1", "febf::1"
    )
  )
  expect_identical(
    addr_zone(addr_reading(p, "pton")),
    c("lo0", "lo0", "lo0", "lo0", "1", "1", "bogus0", "lo0 ", "lo0")
  )
})

test_that("a zoned link-local literal carries the fold code on pton", {
  p <- addr_parse(zone_fold_inputs)
  expect_identical(
    addr_codes(p, "pton"),
    rep(list("zone_fold_host_dependent"), length(zone_fold_inputs))
  )
  # The default union shows it beside what the paper dialects objected to.
  expect_identical(
    addr_codes(p)[[1L]],
    c("zone_not_permitted", "zone_fold_host_dependent")
  )
})

test_that("the other dialects' codes on those rows are theirs alone", {
  p <- addr_parse(zone_fold_inputs)
  for (dialect in c("strict", "whatwg")) {
    expect_true(
      all(vapply(
        addr_codes(p, dialect), identical, logical(1L), "zone_not_permitted"
      )),
      info = dialect
    )
  }
  for (dialect in c("aton", "getaddrinfo")) {
    expect_true(all(lengths(addr_codes(p, dialect)) == 0L), info = dialect)
  }
  # curl refuses the zones with whitespace in them, for that reason alone.
  spaced <- grepl("[ \t\r\n\v\f]", zone_fold_inputs)
  expect_true(any(spaced))
  expect_identical(
    addr_codes(p, "curl"),
    ifelse(spaced, list("whitespace"), list(character()))
  )
})

test_that("an accepted pton row the fold cannot reach carries no code", {
  # No zone, an empty zone, and zones on addresses either side of fe80::/10.
  p <- addr_parse(c(
    "fe80::1", "fe80:abcd::1", "fe80::1%", "fe7f::1%lo0",
    "fe7f:ffff::1%lo0", "fec0::%lo0", "fec0::1%lo0", "ff02::1%lo0",
    "2001:db8::1%lo0", "::1%lo0", "::ffff:1.2.3.4%lo0"
  ))
  expect_true(all(addr_outcome(p, "pton") == "ok"))
  expect_true(all(lengths(addr_codes(p, "pton")) == 0L))
})

test_that("a rejected zoned link-local row carries only its rejection code", {
  p <- addr_parse(c("fe80::1%lo0%en0", "fe80::g%lo0", "fe80::1 %lo0"))
  expect_identical(
    addr_codes(p, "pton"),
    list("multiple_zones", "bad_hextet", "bad_hextet")
  )
})

# --- The compositions are resolved, not stored (section 3.2) ------------------

test_that("addr_reading() reproduces every single-dialect parser exactly", {
  x <- c(
    "127.0.0.1", "0177.0.0.1", "192.0.048.1", "4294967296", "1.2.3.",
    "1.2.3.4 junk", "0x7f.1", "example.com", "", NA,
    "::1", "::ffff:127.0.0.1", "fe80::1%lo0", "fe80:abcd::1",
    "00000::1", "1:2:3:4:5:6:7:8", "g::1", "fe80::1%lo0%en0"
  )
  p <- addr_parse(x)
  for (dialect in raddr_dialects) {
    expect_true(
      all(vctrs::vec_equal(
        addr_reading(p, dialect),
        dialect_fn(dialect)(x),
        na_equal = TRUE
      )),
      info = dialect
    )
    expect_identical(
      addr_zone(addr_reading(p, dialect)),
      addr_zone(dialect_fn(dialect)(x)),
      info = dialect
    )
  }
})

test_that("getaddrinfo's whitespace gate is a rejection with its own code", {
  p <- addr_parse(c("1.2.3.4 junk", "fe80::1%lo0 "))

  expect_true(is.na(addr_family(addr_reading(p, "getaddrinfo"))[[1L]]))
  gai <- as.character(addr_outcome(p, "getaddrinfo")[[1L]])
  expect_identical(gai, "rejected")
  expect_true("whitespace" %in% addr_codes(p, "getaddrinfo")[[1L]])

  # The gate covers the address, not the zone ID, so the second row survives it.
  expect_identical(addr_zone(addr_reading(p, "getaddrinfo"))[[2L]], "lo0 ")

  # curl's gate is its own and covers the zone ID too (#14).
  expect_true(all(is.na(addr_reading(p, "curl"))))
  expect_identical(
    as.character(addr_outcome(p, "curl")), c("rejected", "rejected")
  )
  # `pton` accepts the second row with a code of its own, which is no reason
  # for curl to refuse it.
  expect_identical(addr_codes(p, "pton")[[2L]], "zone_fold_host_dependent")
  expect_identical(addr_codes(p, "curl"), list("whitespace", "whitespace"))
})

curl_zone_rows <- c(
  "fe80::1%", "::1%abcdefghijklmno", "::1%abcdefghijklmnop", "::1%lo0%en0"
)

test_that("addr_curl() differs from curl on a zone ID as the help says (#42)", {
  d <- read.csv(
    test_path("fixtures", "apple-curl-whitespace.csv"),
    colClasses = "character", na.strings = NULL
  )
  d <- d[match(curl_zone_rows, d$input), ]
  # Empty, 15 characters, 16 characters and two zone IDs: 3 is a refusal.
  expect_identical(d$exit, c("3", "7", "3", "7"))
  expect_identical(is.na(addr_curl(d$input)), c(FALSE, FALSE, FALSE, TRUE))
  expect_identical(
    addr_format(addr_curl(d$input)), addr_format(addr_getaddrinfo(d$input))
  )
})

test_that("addr_curl() refuses whitespace wherever real curl does (#14)", {
  # Apple's curl 8.7.1, by data-raw/oracle-curl-whitespace.R.
  d <- read.csv(
    test_path("fixtures", "apple-curl-whitespace.csv"),
    colClasses = "character", na.strings = NULL
  )
  expect_identical(unique(d$version), "8.7.1")
  # The four rows about the zone ID alone are the next test's.
  d <- d[!d$input %in% curl_zone_rows, ]
  x <- unescape_control(d$input)
  spaced <- grepl("[[:space:]]", x)
  expect_setequal(spaced, c(TRUE, FALSE))
  # curl calls every one of them a malformed URL, and reads all the others.
  expect_identical(d$exit == "3", spaced)
  expect_identical(!nzchar(d$curl), spaced)

  p <- addr_parse(x)
  reading <- addr_reading(p, "curl")
  expect_identical(addr_curl(x), reading)
  address <- sub("%.*$", "", addr_expand(reading))
  address[is.na(address)] <- ""
  expect_identical(address, d$curl)
  expect_true(all(addr_outcome(p, "curl")[spaced] == "rejected"))
  codes <- addr_codes(p, "curl")
  expect_identical(
    vapply(codes, function(code) "whitespace" %in% code, NA), spaced
  )
})

test_that("no curl dialect reads a literal with whitespace in it", {
  # The recorded Linux results leave such literals out ("-"), so what holds the
  # Linux readings is the URL layer all three builds share.
  literals <- c(
    "1.2.3.4 junk", "127.1 ", "fe80::1%lo0 ", "fe80::1%1\t", "::1 ",
    grep("[ \t\r\n\v\f]", corpus_literals(), value = TRUE)
  )
  p <- addr_parse(literals)
  for (dialect in c("curl", "curl_glibc", "curl_musl")) {
    expect_true(all(is.na(dialect_fn(dialect)(literals))), info = dialect)
    expect_true(all(addr_outcome(p, dialect) == "rejected"), info = dialect)
  }

  # In a zone ID only Apple's gate gives whitespace as the reason. The Linux
  # readings refuse the zone, and an IPv4 literal has none to refuse.
  p <- addr_parse(c("fe80::1%lo0 ", "1.2.3.4%et h"))
  expect_true(all(addr_outcome(p, "curl") == "rejected"))
  expect_true(all(vapply(addr_codes(p, "curl"), function(code) {
    "whitespace" %in% code
  }, NA)))
  for (dialect in c("curl_glibc", "curl_musl")) {
    expect_true(all(is.na(addr_reading(p, dialect))), info = dialect)
    expect_identical(
      as.character(addr_outcome(p, dialect)), c("rejected", "not_an_address"),
      info = dialect
    )
    expect_identical(
      as.list(addr_codes(p, dialect)), list("bad_zone", character()),
      info = dialect
    )
  }
})

# --- Whitespace, and who has to explain it (#16) ------------------------------

test_that("a dialect that refuses whitespace says so where another reads on", {
  p <- addr_parse(c("1.2.3.4 junk", "0177.1\tx", "1.2.3.4 5", "1.2.3.4 :5"))
  expect_true(all(addr_status(p) == "divergent"))
  expect_true(all(addr_outcome(p, "aton") == "ok"))
  expect_true(all(lengths(addr_codes(p, "aton")) == 0L))
  # Whoever refuses for a reason of its own gives both.
  want <- list(
    "whitespace", "whitespace", "whitespace",
    c("bad_hextet", "whitespace")
  )
  refusing <- c(
    "strict", "whatwg", "pton", "getaddrinfo", "curl", "pton_glibc",
    "pton_musl", "getaddrinfo_glibc", "getaddrinfo_musl", "curl_glibc",
    "curl_musl"
  )
  for (dialect in refusing) {
    expect_true(all(addr_outcome(p, dialect) == "rejected"), info = dialect)
    expect_identical(addr_codes(p, dialect)[1:3], want[1:3], info = dialect)
    expect_true(
      all(vapply(addr_codes(p, dialect), function(code) {
        "whitespace" %in% code
      }, NA)),
      info = dialect
    )
  }
  expect_identical(addr_codes(p, "strict")[[4L]], want[[4L]])
  expect_identical(addr_codes(p)[[1L]], "whitespace")
  expect_output(print(p[1L]), "strict  <rejected: whitespace>", fixed = TRUE)

  # musl's `inet_aton` refuses it too, but has no say about a colon.
  musl <- as.character(addr_outcome(p, "aton_musl"))
  expect_identical(musl, c(rep("rejected", 3L), "not_an_address"))
  expect_identical(addr_codes(p, "aton_musl")[[4L]], character())
})

test_that("whitespace is no reason for a dialect that stops at it", {
  # glibc's `inet_aton` reads past the space as Apple's does. What it refuses
  # here is the number, which Apple wraps.
  p <- addr_parse(c("4294967296 x", "4294967296 x.5"))
  expect_true(all(addr_outcome(p, "aton") == "ok"))
  expect_identical(
    addr_codes(p, "aton_glibc"), list(character(), "out_of_range")
  )
  expect_identical(
    addr_codes(p, "aton_musl")[[1L]], "whitespace"
  )
})

test_that("whitespace needs an address in front of it to be a reason", {
  x <- c("hello world", "example.com ", " ", "x 1.2.3.4x", "1.2.3.256 x")
  p <- addr_parse(x)
  expect_true(all(addr_status(p) == "not_an_address"))
  for (dialect in raddr_primitives) {
    expect_true(
      all(addr_outcome(p, dialect) == "not_an_address"), info = dialect
    )
    expect_true(all(lengths(addr_codes(p, dialect)) == 0L), info = dialect)
  }
  # In a zone ID it is the zone that `strict` refuses.
  zoned <- addr_parse("fe80::1%lo0 ")
  expect_identical(addr_codes(zoned, "strict")[[1L]], "zone_not_permitted")
  expect_identical(as.character(addr_outcome(zoned, "aton")), "not_an_address")
})

test_that("strict has a code for every IPv4 spelling another dialect reads", {
  # The generator puts whitespace and junk behind spellings of every radix and
  # arity, because that is the only way past `strict` without a word.
  set.seed(16L)
  number <- function() {
    v <- sample(c(0:300, 65535, 65536, 16777216), 1L)
    sprintf(sample(c("%d", "0%o", "0x%x", "00%o"), 1L), as.integer(v))
  }
  tails <- c(
    "", " ", "\t", "\n", "\r", "\v", "\f", " junk", " 5", " 1.2.3.4", " :5",
    " ::1", " %lo0", " %a b", "\t.", " 0x", "."
  )
  generated <- vapply(seq_len(4000L), function(i) {
    parts <- replicate(sample.int(4L, 1L), number())
    paste0(paste(parts, collapse = "."), sample(tails, 1L))
  }, "")
  literals <- unique(c(generated, corpus_literals()))
  p <- addr_parse(literals[!is.na(literals)])
  reads_v4 <- Reduce(`|`, lapply(raddr_primitives, function(dialect) {
    family <- addr_family(addr_reading(p, dialect))
    !is.na(family) & family == "v4"
  }))
  refused <- is.na(addr_reading(p, "strict"))
  at <- which(reads_v4 & refused)
  spaced <- grepl("[ \t\r\n\v\f]", addr_input(p)[at])
  expect_gt(sum(spaced), 500L)
  expect_gt(sum(!spaced), 100L)

  codes <- addr_codes(p, "strict")[at]
  expect_true(all(lengths(codes) > 0L))
  expect_true(all(addr_outcome(p, "strict")[at] == "rejected"))
  expect_identical(
    vapply(codes, function(code) "whitespace" %in% code, NA), spaced
  )
})

test_that("moving curl's fallback left its acceptance set alone", {
  # RADD-puzhycev swapped curl's fallback from pton to the getaddrinfo entry
  # point, which changes bits on the lift rows but decides no acceptance:
  # getaddrinfo accepts what pton accepts plus what aton accepts, and aton has
  # already run. Whitespace is the exception, because curl refuses it itself.
  literals <- corpus_literals()
  p <- addr_parse(literals)

  ok <- function(dialect) !is.na(addr_family(addr_reading(p, dialect)))
  spaced <- grepl("[ \t\r\n\v\f]", literals)
  expect_identical(ok("curl"), (ok("aton") | ok("pton")) & !spaced)
})

test_that("curl and getaddrinfo differ by precedence alone", {
  p <- addr_parse("192.0.048.1")
  expect_true(is.na(addr_family(addr_reading(p, "whatwg"))))
  expect_identical(addr_format(addr_reading(p, "curl")), "192.0.48.1")
})

test_that("a composition shrugs only when both of its primitives do", {
  p <- addr_parse(c("example.com", "1.2.3.4.5"))
  expect_identical(
    as.character(addr_outcome(p, "curl")),
    c("not_an_address", "rejected")
  )
  expect_identical(addr_codes(p, "curl")[[1L]], character())
  expect_gt(length(addr_codes(p, "curl")[[2L]]), 0L)
})

test_that("a composition's codes are the union of its primitives'", {
  p <- addr_parse("01.2.3.4.5")
  expect_setequal(
    addr_codes(p, "curl")[[1L]],
    union(addr_codes(p, "aton")[[1L]], addr_codes(p, "pton")[[1L]])
  )
})

# --- The Linux dialects are resolved, not stored (RADD-lbuwbbqs) --------------

test_that("the Linux dialects are not part of the record", {
  p <- addr_parse(c("fe80::1%", "4294967296"))
  expect_false(any(linux_dialects %in% vctrs::fields(p)))
  expect_named(vctrs::field(p, "outcome"), raddr_primitives)
  # So the default union is over the stored four, and says nothing of them.
  expect_identical(addr_codes(p)[[1L]], "zone_not_permitted")
  out <- capture.output(print(p))
  expect_false(any(grepl("glibc|musl", out)))
})

test_that("no Linux reading could have changed the derived status", {
  # Each accepts a subset of what a dialect the record already reads accepts,
  # with the same value: that is why leaving them out of `status` hides nothing.
  literals <- corpus_literals()
  p <- addr_parse(literals)
  within <- function(linux, stored) {
    reading <- addr_reading(p, linux)
    at <- !is.na(addr_family(reading))
    expect_true(any(at), info = linux)
    expect_identical(
      addr_expand(reading)[at],
      addr_expand(addr_reading(p, stored))[at],
      info = linux
    )
  }
  for (libc in c("glibc", "musl")) {
    within(paste0("pton_", libc), "strict")
    within(paste0("aton_", libc), "aton")

    # getaddrinfo reads its IPv4 as aton does and its IPv6 as Apple's pton.
    gai <- addr_reading(p, paste0("getaddrinfo_", libc))
    family <- as.character(addr_family(gai))
    v4 <- which(family == "v4")
    v6 <- which(family != "v4")
    expect_identical(
      addr_expand(gai)[v4], addr_expand(addr_reading(p, "aton"))[v4]
    )
    expect_identical(
      addr_expand(gai)[v6], addr_expand(addr_reading(p, "pton"))[v6]
    )
  }
})

test_that("a Linux dialect has codes on exactly the rows it rejected", {
  literals <- corpus_literals()
  p <- addr_parse(literals)
  for (dialect in linux_dialects) {
    outcome <- addr_outcome(p, dialect)
    expect_identical(is.na(outcome), is.na(literals), info = dialect)
    expect_identical(
      lengths(addr_codes(p, dialect)) > 0L,
      !is.na(outcome) & outcome == "rejected",
      info = dialect
    )
    expect_identical(
      !is.na(outcome) & outcome == "ok",
      !is.na(addr_family(addr_reading(p, dialect))),
      info = dialect
    )
  }
})

test_that("each Linux rejection names its own reason", {
  x <- c(
    "0177.0.0.1", "4294967296", "0x", "1.2.3.4 ", "fe80::1%lo0", "::1%lo0",
    "fe80::1%", "fe80::1%4294967296", "fe80::1%lo0 ", "fe80::1%lo0%en0",
    "ff01::1%lo0", "00001::", "fe80::1 %1", "example.com"
  )
  p <- addr_parse(x)
  codes <- function(dialect) {
    vapply(addr_codes(p, dialect), paste, character(1L), collapse = "+")
  }
  zone <- "zone_not_permitted"
  expect_identical(codes("pton_glibc"), c(
    "leading_zero", "out_of_range+wrong_part_count",
    "not_a_number+wrong_part_count", "whitespace", rep(zone, 7L),
    "bad_hextet", zone, ""
  ))
  expect_identical(codes("pton_musl"), codes("pton_glibc"))
  expect_identical(
    codes("aton_glibc"), c("", "out_of_range", "empty_hex", rep("", 11L))
  )
  # musl's `inet_aton` refuses the trailing space that glibc's stops at.
  expect_identical(
    codes("aton_musl"), replace(codes("aton_glibc"), 4L, "whitespace")
  )
  # The fallback's reasons are in the union (`empty_hex`), but only the reasons
  # of a primitive that declined: `inet_aton` reads "1.2.3.4 " under glibc, and
  # the gate alone refuses it.
  glibc <- c(
    "", "out_of_range+wrong_part_count",
    "not_a_number+empty_hex+wrong_part_count", "whitespace",
    "", "zone_scope_not_permitted", "bad_zone", "bad_zone", "bad_zone",
    "multiple_zones", "", "bad_hextet", "bad_hextet+whitespace", ""
  )
  expect_identical(codes("getaddrinfo_glibc"), glibc)
  musl <- glibc
  musl[[11L]] <- "zone_scope_not_permitted"
  expect_identical(codes("getaddrinfo_musl"), musl)
})

test_that("the whitespace gate adds no reason a primitive did not have", {
  # Neither primitive takes "hello world" for an address, so neither has a
  # reason to refuse it. Apple's composition says the same.
  p <- addr_parse(c("1.2.3.4 ", "hello world"))
  for (dialect in c("getaddrinfo", "getaddrinfo_glibc", "getaddrinfo_musl")) {
    expect_identical(
      addr_codes(p, dialect), list("whitespace", "whitespace"), info = dialect
    )
    expect_identical(
      as.character(addr_outcome(p, dialect)), rep("rejected", 2L),
      info = dialect
    )
  }
})

# --- Printing: quiet on agreement, loud on divergence (section 4) -------------

test_that("agreement prints one line per address and says nothing else", {
  out <- capture.output(print(addr_parse(c("127.0.0.1", "::1"))))
  expect_true(any(grepl("127.0.0.1", out, fixed = TRUE)))
  expect_false(any(grepl("strict", out, fixed = TRUE)))
  expect_false(any(grepl("Status:", out, fixed = TRUE)))
})

test_that("divergence is expanded, one block per row, with the codes", {
  out <- capture.output(print(addr_parse("0177.0.0.1")))
  expect_true(any(grepl("Status: divergent 1", out, fixed = TRUE)))
  expect_true(any(grepl("strict +<rejected: leading_zero>", out)))
  expect_true(any(grepl("pton +177\\.0\\.0\\.1", out)))
})

test_that("a code on an accepted reading prints after the address", {
  out <- capture.output(print(addr_parse("fe80::1%lo0")))
  expect_true(any(grepl(
    "pton +fe80::1%lo0 <zone_fold_host_dependent>$", out
  )))
})

test_that("the report is capped however long the vector is", {
  out <- capture.output(print(addr_parse(rep("0177.0.0.1", 40L))))
  expect_length(grep("^\\[[0-9]+\\] \"", out), divergence_cap)
  expect_true(any(grepl("and 35 more divergent", out, fixed = TRUE)))
})

test_that("a non-divergent problem is tallied but not expanded", {
  out <- capture.output(print(addr_parse(c("127.0.0.1", "example.com"))))
  expect_true(any(grepl("not_an_address 1", out, fixed = TRUE)))
  expect_false(any(grepl("strict", out, fixed = TRUE)))
})

test_that("format() and as.character() default to whatwg (section 4)", {
  x <- c("0177.0.0.1", "192.0.048.1")
  p <- addr_parse(x)
  expect_identical(format(p), addr_format(addr_whatwg(x)))
  expect_identical(as.character(p), format(p))
})

# --- Vectorized diagnostics (RADD-wjbscyvu) -----------------------------------

test_that("ten thousand bad rows produce no conditions at all", {
  x <- rep(c("1.2.3.4.5", "0177.0.0.1", "example.com", "g::1"), 2500L)
  expect_silent(p <- addr_parse(x))
  expect_identical(vctrs::vec_size(p), 10000L)
})

test_that("ten thousand bad rows produce one bounded report", {
  x <- rep(c("1.2.3.4.5", "0177.0.0.1"), 5000L)
  out <- capture.output(print(addr_parse(x)))
  # One status line, and the divergence detail capped at five blocks.
  expect_length(grep("^Status:", out), 1L)
  expect_length(grep("^\\[[0-9]+\\] \"", out), divergence_cap)
})

# --- The standing property: one pass equals one at a time ---------------------

test_that("the vectorized parse equals the one-at-a-time parse", {
  x <- c(
    "127.0.0.1", "0177.0.0.1", "4294967296", "example.com", "1.2.3.4.5",
    "::1", "fe80::1%lo0", "::ffff:127.0.0.1", "g::1", "", NA, "1.2.3.4 junk"
  )
  batch <- addr_parse(x)
  one <- lapply(x, addr_parse)

  expect_identical(
    as.character(addr_status(batch)),
    vapply(one, function(p) as.character(addr_status(p)), character(1L))
  )
  for (dialect in raddr_dialects) {
    expect_identical(
      addr_codes(batch, dialect),
      lapply(one, function(p) addr_codes(p, dialect)[[1L]]),
      info = dialect
    )
    expect_true(
      all(vctrs::vec_equal(
        addr_reading(batch, dialect),
        vctrs::vec_c(!!!lapply(one, addr_reading, dialect)),
        na_equal = TRUE
      )),
      info = dialect
    )
  }
})

test_that("slicing a record slices every field with it", {
  p <- addr_parse(c("127.0.0.1", "0177.0.0.1", "example.com"))
  sliced <- vctrs::vec_slice(p, 2L)
  expect_identical(addr_input(sliced), "0177.0.0.1")
  expect_identical(as.character(addr_status(sliced)), "divergent")
  expect_identical(addr_codes(sliced, "strict")[[1L]], "leading_zero")
})

test_that("names on the input leave no trace in the record (#34)", {
  named <- addr_parse(c(a = "1.2.3.4", b = NA, c = "x"))
  plain <- addr_parse(c("1.2.3.4", NA, "x"))
  expect_identical(named, plain)
  expect_identical(addr_parse(factor(c(a = "::1"))), addr_parse("::1"))
  expect_identical(
    addr_parse(structure(c(a = "::1"), class = "glue")), addr_parse("::1")
  )

  other <- addr_parse("::1")
  expect_identical(addr_input(c(named, other)), c("1.2.3.4", NA, "x", "::1"))
  expect_identical(named[1] == other, FALSE)
  other[1] <- named[1]
  expect_identical(other, plain[1])
  for (dialect in c("strict", "getaddrinfo", "aton_musl", "curl_musl")) {
    expect_named(addr_outcome(named, dialect), NULL)
    expect_named(addr_codes(named, dialect), NULL)
    expect_named(addr_reading(named, dialect), NULL)
  }
  expect_named(addr_input(named), NULL)
  expect_named(addr_status(named), NULL)
})

test_that("a single-dialect reader drops names too", {
  x <- c(a = "1.2.3.4")
  for (read in list(
    addr_strict, addr_whatwg, addr_pton, addr_aton, addr_getaddrinfo,
    addr_curl, addr_pton_glibc, addr_aton_musl, addr_curl_glibc
  )) {
    expect_identical(read(x), addr_strict("1.2.3.4"))
  }
})
