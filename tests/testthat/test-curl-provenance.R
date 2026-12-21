# The Linux curl fixtures are measurements of particular builds, not of "glibc"
# and "musl" in the abstract, and tests/testthat/fixtures/curl-provenance.dcf
# says which builds: one record per fixture, written at run time by
# data-raw/oracle-curl-linux.sh from what the container itself reported.
# docs/research/10-linux-curl-builds.md compares the three.
#
# A fixture's `curl` column holds `-` for a probe exclusion (the URL layer
# would consume the literal first, so curl was never asked), empty for a
# rejection (asked, no address observed), and otherwise the address read.
#
# Offline: these read committed files only.

curl_provenance <- function() {
  m <- read.dcf(test_path("fixtures", "curl-provenance.dcf"))
  as.data.frame(m, stringsAsFactors = FALSE)
}

curl_fixture <- function(file) {
  read.csv(
    test_path("fixtures", file),
    colClasses = "character", na.strings = NULL
  )
}

curl_provenance_fields <- c(
  "Fixture", "Build", "Models", "Date", "Image", "ImageDigest", "Machine",
  "OS", "Libc", "LibcVersion", "Curl", "CurlRelease", "CurlFeatures",
  "Resolver", "ResolverLibrary", "Packages", "R",
  "Rows", "Excluded", "Rejected", "Read"
)

test_that("every Linux curl fixture has exactly one provenance record", {
  prov <- curl_provenance()
  files <- list.files(test_path("fixtures"), "^curl-.*\\.csv$")
  expect_setequal(prov$Fixture, files)
  expect_false(anyDuplicated(prov$Fixture) > 0L)
})

test_that("provenance records carry every field and spell unknowns out", {
  prov <- curl_provenance()
  expect_setequal(names(prov), curl_provenance_fields)
  values <- unlist(prov[curl_provenance_fields], use.names = FALSE)
  expect_false(anyNA(values))
  expect_true(all(nzchar(trimws(values))))
  # `unknown` is the one token for "could not be read". Anything that looks
  # like a stand-in for it is a value someone guessed at or forgot.
  folded <- chartr(
    paste(LETTERS, collapse = ""), paste(letters, collapse = ""), values
  )
  stand_ins <- c("na", "n/a", "null", "none?", "?", "-", "tbd")
  expect_false(any(folded %in% stand_ins))
  expect_false(any(folded == "unknown" & values != "unknown"))

  expect_true(all(prov$Libc %in% c("glibc", "musl", "unknown")))
  backends <- c("c-ares", "threaded", "system", "unknown")
  expect_true(all(prov$Resolver %in% backends))
  expect_true(all(
    prov$ImageDigest == "unknown" |
      grepl("^sha256:[0-9a-f]{64}$", prov$ImageDigest)
  ))
  expect_true(all(grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", prov$Date)))
})

test_that("the resolver backend follows from the recorded curl -V", {
  # The rule data-raw/oracle-curl-linux.R applies, restated: c-ares when the
  # version line names it (and no HTTPS-RR feature makes that ambiguous),
  # otherwise the libc's getaddrinfo, threaded under AsynchDNS.
  prov <- curl_provenance()
  for (i in seq_len(nrow(prov))) {
    r <- prov[i, ]
    features <- strsplit(r$CurlFeatures, " ", fixed = TRUE)[[1L]]
    ares <- regmatches(r$Curl, regexpr("c-ares/[^ ]+", r$Curl))
    if (length(ares) && !"HTTPS-RR" %in% features) {
      expect_identical(r$Resolver, "c-ares", info = r$Fixture)
      expect_identical(
        r$ResolverLibrary, sub("/", " ", ares, fixed = TRUE),
        info = r$Fixture
      )
    } else if (!length(ares)) {
      want <- if ("AsynchDNS" %in% features) "threaded" else "system"
      expect_identical(r$Resolver, want, info = r$Fixture)
      expect_identical(
        r$ResolverLibrary,
        paste(r$Libc, r$LibcVersion, "getaddrinfo"),
        info = r$Fixture
      )
    }
  }
})

test_that("provenance row counts match the fixtures they describe", {
  prov <- curl_provenance()
  for (i in seq_len(nrow(prov))) {
    d <- curl_fixture(prov$Fixture[[i]])
    counts <- c("Rows", "Excluded", "Rejected", "Read")
    got <- as.integer(unlist(prov[i, counts]))
    want <- c(
      nrow(d), sum(d$curl == "-"), sum(d$curl == ""),
      sum(!d$curl %in% c("-", ""))
    )
    expect_identical(got, want, info = prov$Fixture[[i]])
  }
})

test_that("the modeled fixtures are the builds R/dialects.R documents", {
  # addr_curl_glibc() and addr_curl_musl() say which curl they model; this is
  # what keeps that sentence and the measurement in step.
  prov <- curl_provenance()
  rownames(prov) <- prov$Fixture
  glibc <- prov["curl-glibc.csv", ]
  expect_identical(glibc$Models, "addr_curl_glibc()")
  expect_match(glibc$Curl, "^curl 8\\.5\\.0 ")
  expect_match(glibc$OS, "^Ubuntu 24\\.04")
  expect_identical(glibc$Libc, "glibc")
  expect_identical(glibc$Resolver, "threaded")

  musl <- prov["curl-musl.csv", ]
  expect_identical(musl$Models, "addr_curl_musl()")
  expect_match(musl$Curl, "^curl 8\\.24\\.0 ")
  expect_match(musl$OS, "^Alpine Linux v3\\.25 ")
  expect_identical(musl$Libc, "musl")
  expect_identical(musl$Resolver, "c-ares")

  others <- setdiff(prov$Fixture, c("curl-glibc.csv", "curl-musl.csv"))
  expect_true(all(prov[others, "Models"] == "none"))
})

test_that("exclusions are a property of the literal, rejections of the build", {
  # The same literal is excluded in every build, because exclusion is decided
  # before curl runs. A rejection is curl's answer and may differ.
  prov <- curl_provenance()
  runs <- lapply(prov$Fixture, curl_fixture)
  names(runs) <- prov$Fixture
  for (f in names(runs)) {
    expect_identical(runs[[f]]$input, runs[[1L]]$input, info = f)
    expect_identical(runs[[f]]$family, runs[[1L]]$family, info = f)
    expect_identical(runs[[f]]$curl == "-", runs[[1L]]$curl == "-", info = f)
  }
})

test_that("the three Linux curl builds diverge on exactly six IPv4 rows", {
  # The divergence set. docs/research/10-linux-curl-builds.md works through
  # which part of each build the measurements implicate; none of it is
  # attributable to the libc alone. A rerun that moves any row fails here.
  ubuntu <- curl_fixture("curl-glibc.csv")
  alpine320 <- curl_fixture("curl-musl-alpine3.20.csv")
  alpine325 <- curl_fixture("curl-musl.csv")
  differs <- ubuntu$curl != alpine320$curl | ubuntu$curl != alpine325$curl |
    alpine320$curl != alpine325$curl
  got <- data.frame(
    input = ubuntu$input[differs],
    ubuntu = ubuntu$curl[differs],
    alpine320 = alpine320$curl[differs],
    alpine325 = alpine325$curl[differs]
  )
  want <- rows_table(
    c("input", "ubuntu", "alpine320", "alpine325"),
    "192.0.048.1", "", "192.0.48.1", "192.0.48.1",
    "1.2.3.", "", "", "1.2.0.3",
    "10.048.1.1", "", "10.48.1.1", "10.48.1.1",
    "1.2.3.4.", "", "", "1.2.3.4",
    "0.", "", "", "0.0.0.0",
    "0X7F000001", "127.0.0.1", "", "127.0.0.1"
  )
  expect_identical(got, want)
  expect_true(all(ubuntu$family[differs] == "4"))
})
