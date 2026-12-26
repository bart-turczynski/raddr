#!/usr/bin/env Rscript
# What the release check scripts (check-matrix.sh, check-r-floor.sh,
# check-dep-floor.sh and check-row.sh) install, and which test skips they accept
# (#29).
#
#   Rscript data-raw/check-packages.R list          one declared package a line
#   Rscript data-raw/check-packages.R skips DIR     the skips of one R CMD check
#   Rscript data-raw/check-packages.R --self-test
#
# `list` reads Depends, Imports, LinkingTo and Suggests from DESCRIPTION. The
# scripts once carried a list each, and all three fell four packages behind.
#
# `skips` reads the test output in DIR, a `raddr.Rcheck` directory, prints
# every skip and exits 1 on one that `expected_skips` does not name, or when it
# cannot account for all of them. A test that skips checked nothing, and R CMD
# check reports it as OK.
#
# Base R only, since it also runs on the oldest supported R.

# A skip is expected by its reason AND its file, so that a new skip_on_cran()
# elsewhere is not waved through. The scripts leave NOT_CRAN unset, as CRAN
# does. `.fleet-ci.yml`'s `allowed_skips` is the gate's own list.
expected_skips <- list(
  # Neither docs/ nor R/ is in the installed package the tests run against.
  "docs/architecture.md is not in the tarball" =
    c("test-codes.R", "test-ipv4.R"),
  "package sources not available" = "test-registry.R",
  # The two network audits, which CI's osv-audit and security-audit jobs run,
  # two tests that pin another package's output, and two that measure time. The
  # gate runs the last four.
  "On CRAN" = c(
    "test-class-order.R", "test-escaping.R", "test-integer.R", "test-osv.R",
    "test-security.R", "test-within.R"
  ),
  # Only on R 4.1, where mtfrm() doesn't exist.
  "base match() has no method to ask" =
    c("test-class-order.R", "test-matching.R")
)

declared_packages <- function(path) {
  fields <- c("Depends", "Imports", "LinkingTo", "Suggests")
  value <- read.dcf(path, fields = fields)[1L, ]
  entries <- unlist(strsplit(value[!is.na(value)], ",", fixed = TRUE))
  names <- trimws(sub("[(].*$", "", entries))
  base <- rownames(utils::installed.packages(priority = "base")) # nolint
  sort(setdiff(names[nzchar(names)], c("R", base)))
}

# The entries of testthat's "Skipped tests" section, each on one line. testthat
# wraps a long one, and writes `*` for the bullet outside UTF-8.
skip_entries <- function(lines) {
  start <- grep("Skipped tests \\([0-9]+\\)", lines)
  if (!length(start)) {
    return(character())
  }
  lines <- lines[-seq_len(start[[1L]])]
  end <- which(!nzchar(trimws(lines)))
  if (length(end)) {
    lines <- lines[seq_len(end[[1L]] - 1L)]
  }
  first <- !startsWith(lines, "  ")
  entries <- vapply(
    split(trimws(lines), cumsum(first)), paste, "", collapse = " "
  )
  unname(sub("^[^ ]+ ", "", entries))
}

# One skip: its reason, how many tests gave it, and the files they are in.
parse_skip <- function(entry) {
  parts <- regmatches(entry, regexec("^(.*) \\(([0-9]+)\\): (.*)$", entry))[[1]]
  if (length(parts) != 4L) {
    return(list(reason = entry, count = NA_integer_, files = character()))
  }
  files <- strsplit(parts[[4L]], ", ", fixed = TRUE)[[1L]]
  list(
    reason = parts[[2L]],
    count = as.integer(parts[[3L]]),
    files = unique(sub("^'?([^:']+).*$", "\\1", files))
  )
}

is_expected <- function(skip) {
  files <- expected_skips[[skip$reason]]
  length(skip$files) > 0L && all(skip$files %in% files)
}

# The tally testthat prints is the check on the parser: a section it cannot
# read must not pass for a run without skips.
skip_problems <- function(lines) {
  pattern <- "\\[ FAIL [0-9]+ \\| WARN [0-9]+ \\| SKIP ([0-9]+) \\| PASS "
  tally <- regmatches(lines, regexec(pattern, lines))
  tally <- unlist(lapply(tally[lengths(tally) == 2L], `[[`, 2L))
  if (!length(tally)) {
    return("the test output has no [ FAIL | WARN | SKIP | PASS ] line")
  }
  skips <- lapply(skip_entries(lines), parse_skip)
  ok <- vapply(skips, is_expected, NA)
  problems <- vapply(skips[!ok], function(skip) {
    sprintf("unexpected skip: %s [%s]", skip$reason, toString(skip$files))
  }, "")
  read <- sum(vapply(skips, `[[`, 1L, "count"))
  total <- as.integer(tally[[length(tally)]])
  if (!identical(read, total)) {
    problems <- c(problems, sprintf("%d skips, but %d read", total, read))
  }
  problems
}

# `testthat.Rout.fail` is what R CMD check leaves when a test failed.
test_output <- function(dir) {
  files <- file.path(dir, "tests", c("testthat.Rout", "testthat.Rout.fail"))
  files <- files[file.exists(files)]
  if (length(files)) {
    readLines(files[[1L]], warn = FALSE, encoding = "UTF-8")
  }
}

report_skips <- function(dir) {
  lines <- test_output(dir)
  problems <- "no test output: R CMD check did not reach the tests"
  if (!is.null(lines)) {
    cat("Skipped tests:\n")
    entries <- skip_entries(lines)
    cat(paste0("  ", if (length(entries)) entries else "none", "\n"), sep = "")
    problems <- skip_problems(lines)
  }
  if (!length(problems)) {
    cat("Every skip is expected.\n")
    return(TRUE)
  }
  cat(paste0("SKIP CHECK FAILED: ", problems, "\n"), sep = "")
  FALSE
}

# --- Proving the check can say no ---------------------------------------------

self_test <- function() {
  output <- function(skips, tally) {
    counts <- sprintf("[ FAIL 0 | WARN 0 | SKIP %d | PASS 9 ]", tally)
    c("> test_check(\"raddr\")", counts, "",
      if (length(skips)) c("== Skipped tests (1) ===", skips, ""), counts)
  }
  cran <- c("* On CRAN (2): 'test-osv.R:23:3',", "  'test-security.R:77:5'")
  gone <- "* {hedgehog} is not installed (1): 'test-property.R:171:3'"
  cases <- list(
    "no skip" = list(TRUE, output(NULL, 0L)),
    "an expected skip, wrapped" = list(TRUE, output(cran, 2L)),
    "a missing package" = list(FALSE, output(c(cran, gone), 3L)),
    "an expected reason in another file" = list(
      FALSE, output("* On CRAN (1): 'test-parse.R:1:1'", 1L)
    ),
    "a skip the section does not show" = list(FALSE, output(cran, 3L)),
    "skips and no section" = list(FALSE, output(NULL, 1L)),
    "an entry that does not parse" = list(FALSE, output("* On CRAN", 1L)),
    "no tally" = list(FALSE, "Error: could not load raddr")
  )
  hit <- vapply(cases, function(case) {
    identical(length(skip_problems(case[[2L]])) == 0L, case[[1L]])
  }, NA)
  cat(sprintf("%-4s self-test: %s\n", ifelse(hit, "ok", "FAIL"), names(cases)),
    sep = ""
  )
  all(hit)
}

main <- function(args) {
  if (identical(args, "list")) {
    self <- sub("^--file=", "", grep("^--file=", commandArgs(), value = TRUE))
    writeLines(declared_packages(file.path(dirname(self), "../DESCRIPTION")))
    return(TRUE)
  }
  if (identical(args, "--self-test")) {
    return(self_test())
  }
  if (length(args) != 2L || args[[1L]] != "skips") {
    stop("usage: check-packages.R list | skips DIR | --self-test")
  }
  report_skips(args[[2L]])
}

if (!main(commandArgs(trailingOnly = TRUE))) {
  quit(status = 1L)
}
