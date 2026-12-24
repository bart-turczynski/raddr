#!/usr/bin/env Rscript
# Deterministic build of the vendored IANA address registries.
# See docs/architecture.md sections 7 and 5.3.
#
# Maintainer-run. Regenerates, from the four IANA CSVs:
#   * inst/extdata/iana-ipv4-special-registry.csv  - exact upstream bytes
#   * inst/extdata/iana-ipv6-special-registry.csv  - exact upstream bytes
#   * inst/extdata/iana-ipv4-address-space.csv     - exact upstream bytes
#   * inst/extdata/iana-ipv6-address-space.csv     - exact upstream bytes
#   * inst/COPYRIGHTS                              - bundled-material licenses
#   * R/sysdata.rda                                - the parsed block tables
#
# Two registry PAIRS, kept apart on purpose (subissue RADD-pekbpche):
#
#   special-purpose  answers POLICY  - the five IANA logicals, per block
#   address space    answers IDENTITY - what the space is for, and who holds it
#
# The address-space pair is an exact partition of both spaces, so with it in
# hand classification is TOTAL: every address matches some row, and `global`
# becomes a statement backed by a registry row instead of an absence. Deriving
# a table from the special-purpose registry alone is a known CVE-producing
# pattern -- multicast appears in NEITHER special-purpose registry, which is
# why PHP's registry-derived rewrite has no multicast handling and ssrfcheck
# shipped CVE-2025-8267 (architecture.md P9).
#
# IANA states the precedence itself: the address-space registries carry "For
# authoritative registration, see [Special-Purpose Address Space]", so
# special-purpose outranks address space by the source's own instruction. The
# five policy columns do not exist in the address-space registries, and this
# script does not invent them -- a match there yields identity with no policy.
#
# The IPv6 Global Unicast Assignments registry is deliberately NOT vendored: it
# is not a partition (sub-ranges of 2000::/3 appear in no row), so absence there
# would mean "unallocated", a different answer from "not found".
#
# Usage (from the package root):
#   Rscript data-raw/build-registry.R              # fetch from IANA
#   Rscript data-raw/build-registry.R --input DIR  # build from local bytes
#   Rscript data-raw/build-registry.R --check      # CI staleness guard
#   Rscript data-raw/build-registry.R --accept-removed BLOCK[,BLOCK...]
#                                                  # IANA dropped these blocks
#
# A new file is checked before it replaces a vendored one, wherever it came
# from: the four go to a temporary directory, all have to pass
# check_incoming(), and only a complete build is written. On any failure the
# generated files are as they were and the exit status is not zero.
#
# raddr itself never touches the network -- that is the point of vendoring
# (section 7). This script is not part of the package: it is maintainer tooling,
# and the URLs it fetches are in data-raw/registry-tools.R, beside it. `--input`
# exists so the build is reproducible from bytes already on disk, and so the
# vendored CSVs can be rebuilt on a machine with no route to IANA.
#
# What `--input DIR` looks for, per source:
#
#   <stem>.csv                    the data                      REQUIRED
#   <stem>.csv.last-modified      served date of the CSV         optional
#   <stem>.xml                    the registry XML               optional
#   <stem>.xml.last-modified      served date of the XML         optional
#   <stem>.xhtml                  an archived registry page      optional
#   <stem>.xhtml.last-modified    served date of the page        optional
#   <stem>.csv.last-updated       IANA's editorial date          optional
#
# `<stem>` is the VENDORED basename, e.g. `iana-ipv4-address-space`, not IANA's
# own -- so the directory reads as four CSV/XML pairs, which
# `iana-ipv4-address-space.csv` beside `ipv4-address-space.xml` would not.
#
# The three date sources are alternatives, and the first one present WINS: the
# XML, then the page, then the `.last-updated` sidecar. Markup without a
# readable date stops the build, as it turns the weekly check red. Saved markup
# is evidence: it re-derives the date, and its sha256 can be checked against
# the one the fetching build recorded. The sidecar is the weaker fallback for a
# maintainer who kept the date but not the bytes. With none of them, the
# snapshot is honestly undated and `addr_registry_outdated()` reports TRUE.
#
# The page is read for archives only. Network builds took the date from it
# until IANA redesigned its pages in 2026 (RADD-vrgkuyxk), so a page saved
# before then still yields its stamp, and one saved since is refused.
#
# So archiving a snapshot means saving the four CSVs AND the four XML files.
# That is the only way to rebuild an identical stamp after IANA edits a
# registry, since the XML is deliberately not vendored into the package.
#
# `--check` rebuilds the table in memory from the COMMITTED inst/extdata bytes
# and compares it to the committed R/sysdata.rda. It exits non-zero on drift,
# which is what stops a hand-edited generated file from shipping. It compares
# content only: provenance dates are not content, and a rebuild on another day
# must not fail the guard. It never contacts IANA: whether IANA has moved on is
# data-raw/check-registry-upstream.R's question, asked weekly in CI.
#
# A registry update changes classification results, so it lands as a new package
# version with a changelog entry, and the upstream diff is reviewed before the
# regenerated artifacts are committed.

# The sources, the parsers and the date lookups live in registry-tools.R, which
# data-raw/check-registry-upstream.R also reads: the weekly check compares what
# IANA serves now against the bundled tables, and a second copy of the parser
# would let the two disagree.
source("data-raw/registry-tools.R")

# inst/COPYRIGHTS, not inst/NOTICE, and the rename is load-bearing (O10, settled
# in architecture.md section 12.1). Two reasons, one legal and one mechanical.
#
# LEGAL: the IANA registries are CC0, which waives everything, so provenance was
# a courtesy. WPT's urltestdata.json is BSD-3, whose clause 1 binds SOURCE
# redistributions -- and an R source tarball is one -- so its terms must travel
# with the bytes. `License:` and `LICENSE` cannot carry them: measured against
# `tools:::.license_component_is_for_stub_and_ok`, every way of writing BSD-3
# into an `MIT + file LICENSE` stub fails the check. `inst/COPYRIGHTS` is the
# instrument that can, and the name CRAN reviewers look for -- 10 of the 266
# packages surveyed locally use it, against zero using `LICENSE.note`.
#
# MECHANICAL: this file is GENERATED, and the line at the bottom of this script
# overwrites it wholesale. A license notice appended to it by hand would survive
# until the next registry rebuild and then vanish, turning a routine maintainer
# action into a compliance failure with no error message. So the BSD-3 text is
# an INPUT to this script -- read from data-raw/, which nothing generates -- and
# not something the script is able to destroy.
copyrights_path <- "inst/COPYRIGHTS"
wpt_provenance_path <- "data-raw/wpt-provenance.dcf"
wpt_license_path <- "data-raw/wpt-LICENSE.txt"

cli_args <- commandArgs(trailingOnly = TRUE)
check_only <- "--check" %in% cli_args
accept_removed <- character()
if ("--accept-removed" %in% cli_args) {
  at <- which(cli_args == "--accept-removed")[1]
  if (at == length(cli_args) || startsWith(cli_args[at + 1L], "--")) {
    stop("--accept-removed needs the blocks, comma-separated", call. = FALSE)
  }
  accept_removed <- strsplit(cli_args[at + 1L], ",", fixed = TRUE)[[1L]]
}
input_dir <- NULL
if ("--input" %in% cli_args) {
  at <- which(cli_args == "--input")[1]
  if (at == length(cli_args)) {
    stop("--input needs a directory", call. = FALSE)
  }
  input_dir <- cli_args[at + 1L]
  if (!dir.exists(input_dir)) {
    stop("no such directory: ", input_dir, call. = FALSE)
  }
}
if (check_only && !is.null(input_dir)) {
  stop("--check and --input are mutually exclusive", call. = FALSE)
}

# --- the parser under test is the parser that validates the data ------------

pkgload::load_all(".", quiet = TRUE)

# --- --check: the committed artifacts must agree ----------------------------

if (check_only) {
  missing <- Filter(Negate(file.exists), c(
    vapply(sources, function(s) s$path, character(1)),
    sysdata_path, copyrights_path
  ))
  if (length(missing)) {
    stop(
      "missing generated artifact(s): ", toString(missing),
      "\nrun: Rscript data-raw/build-registry.R",
      call. = FALSE
    )
  }

  env <- new.env(parent = emptyenv())
  load(sysdata_path, envir = env)
  if (is.null(env$raddr_registry_data)) {
    stop(
      "'", sysdata_path, "' contains no `raddr_registry_data` object",
      call. = FALSE
    )
  }

  paths <- lapply(sources, function(s) s$path)
  committed <- env$raddr_registry_data$blocks
  check_category_coverage(committed, env$raddr_registry_data$space)

  problems <- character()
  if (!identical(build_blocks(paths), committed)) {
    problems <- c(problems, "R/sysdata.rda blocks disagree with inst/extdata")
  }
  if (!identical(build_space_blocks(paths), env$raddr_registry_data$space)) {
    problems <- c(
      problems, "R/sysdata.rda address space disagrees with inst/extdata"
    )
  }
  for (key in all_keys) {
    want <- file_sha256(sources[[key]]$path)
    got <- env$raddr_registry_data$meta[[key]]$sha256
    if (!identical(want, got)) {
      problems <- c(problems, sprintf(
        "%s: recorded %s, on disk %s", sources[[key]]$path, got, want
      ))
    }
  }

  # The snapshot id is checked in two independent steps, because the two ways it
  # can be wrong have different causes and different fixes. Step one catches
  # content drift the per-file loop above would also catch; step two catches an
  # id that no longer follows from its own recorded manifest, which is the shape
  # a hand-edited R/sysdata.rda takes and which nothing else here would see.
  # Both are content, not dates, so both belong in a dates-blind guard.
  on_disk <- lapply(sources, function(s) list(sha256 = file_sha256(s$path)))
  disk_manifest <- snapshot_manifest(on_disk, all_keys)
  recorded_manifest <- env$raddr_registry_data$meta$snapshot_manifest
  recorded_id <- env$raddr_registry_data$meta$snapshot
  if (!identical(disk_manifest, recorded_manifest)) {
    problems <- c(problems, "snapshot manifest disagrees with inst/extdata")
  } else if (!identical(snapshot_id(recorded_manifest), recorded_id)) {
    problems <- c(problems, "snapshot id does not follow from its own manifest")
  }

  if (length(problems)) {
    message("registry artifacts are STALE:")
    for (p in problems) message("  ", p)
    message("run: Rscript data-raw/build-registry.R")
    quit(status = 1L)
  }

  message(
    "registry artifacts are in sync (", nrow(committed), " special-purpose ",
    "blocks, ", nrow(env$raddr_registry_data$space), " address-space rows)."
  )
  quit(status = 0L)
}

# --- fetch or read ----------------------------------------------------------

dir.create("inst/extdata", recursive = TRUE, showWarnings = FALSE)

# Provenance is collected per source rather than in parallel vectors, because
# there are now five facts per file and four lists indexed by the same key are a
# way to get them out of step.
prov <- stats::setNames(vector("list", length(all_keys)), all_keys)

# Where the new files wait until all four have passed.
staging <- tempfile("registry-")
dir.create(staging)
staged <- lapply(sources, function(s) file.path(staging, basename(s$path)))

# Fetch, or stop with the reason.
fetch_or_stop <- function(url, dest) {
  failure <- fetch(url, dest, waits = c(5, 20))
  if (!is.null(failure)) {
    stop(url, ": ", failure, "\nnothing was replaced", call. = FALSE)
  }
}

for (key in all_keys) {
  src <- sources[[key]]
  p <- list(
    last_modified = NA_character_,
    last_updated = NA_character_,
    # Where the editorial date came from, because the routes are not equally
    # good evidence and the stamp alone cannot tell them apart. "xml" and "page"
    # were read out of markup whose sha256 is recorded beside them; "sidecar" is
    # a maintainer's assertion with nothing behind it. Recording only the date
    # would present them all as the same fact.
    last_updated_from = NA_character_,
    # The markup the date was read from, when there was any.
    date_last_modified = NA_character_,
    date_sha256 = NA_character_,
    date_bytes = NA_integer_
  )

  if (is.null(input_dir)) {
    fetch_or_stop(src$url, staged[[key]])
    p$last_modified <- http_last_modified(src$url)

    # The XML is fetched for one field and then DISCARDED: 110 KB of markup is
    # not vendored into the package to carry a date. Its sha256 and served date
    # ARE recorded, so a maintainer who archived the file can prove which bytes
    # the stamp was read from, and rebuild the same stamp with --input.
    xml_file <- tempfile(fileext = ".xml")
    fetch_or_stop(src$xml, xml_file)
    p$date_last_modified <- http_last_modified(src$xml)
    p$date_sha256 <- file_sha256(xml_file)
    p$date_bytes <- as.integer(file.size(xml_file))
    p$last_updated <- xml_last_updated(xml_file, src$xml)
    if (!is.na(p$last_updated)) {
      p$last_updated_from <- "xml"
    }
    unlink(xml_file)
  } else {
    from <- file.path(input_dir, basename(src$path))
    if (!file.exists(from)) {
      stop("no such file: ", from, call. = FALSE)
    }
    if (!file.copy(from, staged[[key]])) {
      stop("cannot copy ", from, "\nnothing was replaced", call. = FALSE)
    }
    p$last_modified <- read_sidecar(paste0(from, ".last-modified"))

    # Saved markup beats a date sidecar, and the preference is not arbitrary:
    # the markup re-derives the date and carries a checksum that can be compared
    # against the fetching build's. A sidecar is an assertion with nothing
    # behind it. The first markup file present is the one read: an unreadable
    # XML is a failure to report, not a reason to fall back to the page.
    xml_from <- sub("[.]csv$", ".xml", from)
    page_from <- sub("[.]csv$", ".xhtml", from)
    sidecar <- paste0(from, ".last-updated")
    if (file.exists(xml_from) || file.exists(page_from)) {
      use_xml <- file.exists(xml_from)
      markup <- if (use_xml) xml_from else page_from
      failure <- if (use_xml) not_the_file(markup)
      if (!is.null(failure)) {
        stop(markup, ": ", failure, "\nnothing was replaced", call. = FALSE)
      }
      p$date_last_modified <- read_sidecar(paste0(markup, ".last-modified"))
      p$date_sha256 <- file_sha256(markup)
      p$date_bytes <- as.integer(file.size(markup))
      p$last_updated <- if (use_xml) {
        xml_last_updated(markup)
      } else {
        page_last_updated(markup)
      }
      if (!is.na(p$last_updated)) {
        p$last_updated_from <- if (use_xml) "xml" else "page"
      }
    } else if (file.exists(sidecar)) {
      p$last_updated <- iso_date_or_na(read_sidecar(sidecar), sidecar)
      if (!is.na(p$last_updated)) {
        p$last_updated_from <- "sidecar"
      }
    } else {
      warning(
        "no ", basename(xml_from), ", no ", basename(page_from), " and no ",
        basename(sidecar), " in ", input_dir, "; this snapshot will be ",
        "undated and therefore reported outdated",
        call. = FALSE
      )
    }
  }

  # Markup without a readable date is damaged, or has changed shape.
  # Having no markup at all is allowed, and leaves the snapshot undated.
  if (!is.na(p$date_sha256) && is.na(p$last_updated)) {
    stop(
      src$name, ": no readable date in its markup\nnothing was replaced",
      call. = FALSE
    )
  }
  check_incoming(key, staged[[key]], src$path, accept_removed)
  prov[[key]] <- p
}

# --- build ------------------------------------------------------------------

blocks <- build_blocks(staged)
space <- build_space_blocks(staged)
check_category_coverage(blocks, space)

row_counts <- c(
  v4 = sum(blocks$space == "v4"),
  v6 = sum(blocks$space == "v6"),
  v4_space = sum(space$space == "v4"),
  v6_space = sum(space$space == "v6")
)

meta <- lapply(all_keys, function(key) {
  src <- sources[[key]]
  p <- prov[[key]]
  list(
    name = src$name,
    url = src$url,
    path = src$path,
    sha256 = file_sha256(staged[[key]]),
    bytes = as.integer(file.size(staged[[key]])),
    # The served dates are kept even though nothing is stamped from them any
    # more. They are facts about the fetch, and one of them is the evidence for
    # why the stamp moved: `last_updated` and `last_modified_date` disagreeing
    # on the address-space pair is the whole finding behind RADD-lfgkjvfv.
    # Dropping them would delete the record of a corrected mistake.
    last_modified = p$last_modified,
    last_modified_date = http_date_to_iso(p$last_modified),
    page_url = src$page,
    xml_url = src$xml,
    # IANA's own editorial date, and the one the stamp is built from, with the
    # markup it was read from.
    last_updated = p$last_updated,
    last_updated_from = p$last_updated_from,
    date_last_modified = p$date_last_modified,
    date_sha256 = p$date_sha256,
    date_bytes = p$date_bytes,
    blocks = as.integer(row_counts[[key]])
  )
})
names(meta) <- all_keys
meta$retrieved_at <- format(Sys.time(), tz = "UTC", usetz = TRUE)
meta$license <- "CC0 1.0 Universal"
meta$snapshot_manifest <- snapshot_manifest(meta, all_keys)
meta$snapshot <- snapshot_id(meta$snapshot_manifest)

# The stamp is IANA's EDITORIAL date -- the registry's `<updated>` element,
# which its page shows as `Last Updated` -- and no longer the served
# `Last-Modified` (RADD-lfgkjvfv).
#
# The header is a site DEPLOY timestamp. Seven CSV exports across four unrelated
# IANA registries are served with the identical second, and the IPv4 multicast
# page records an editorial date eight months newer than what several of its own
# exports still carry. Re-verified against the live pages 2026-07-30: the
# special-purpose pair reads `2025-10-09`, matching its header by coincidence,
# while the address-space pair reads `2025-10-10` and `2025-10-23` against
# headers of `2025-10-09` and `2025-10-11`. By 2026-12-13 a site redeploy had
# moved those two headers to `2026-10-13`, a year past the unchanged editorial
# dates.
#
# So while the address-space pair was unvendored this was a claim that happened
# to be true; once it was vendored the header approach misdated half the sources
# on day one. That is why this moved from a documentation narrowing to a fix.
#
# A snapshot is only as current as its STALEST half, and it is not dated at all
# unless both halves are. An unknown date must degrade to "unknown" and never to
# today (subissue RADD-oknssqfy): a stamp that quietly reads as fresh is worse
# than no stamp, because `addr_registry_outdated()` would believe it. The lookup
# yields NA on every failure for exactly this reason.
stamp <- function(keys) {
  dates <- vapply(keys, function(k) meta[[k]]$last_updated, character(1))
  if (anyNA(dates)) NA_character_ else min(dates)
}

# TWO stamps, not one. The pairs are vendored from different registries whose
# provenance behaves differently, and the editorial dates make the split sharper
# than the headers did: as of 2026-12-13 the special-purpose halves are fourteen
# months apart and the address-space halves two weeks. One date across both
# would make each half assert something about a table it says nothing about,
# which is the same reason the transition overlay is stamped separately (section
# 7.2).
#
# `meta$snapshot` is single for the opposite reason -- see the note on
# `snapshot_manifest()`: identity is a property of the payload, currency is not.
meta$version <- stamp(special_keys)
meta$space_version <- stamp(space_keys)

raddr_registry_data <- list(blocks = blocks, space = space, meta = meta)

# --- inst/COPYRIGHTS --------------------------------------------------------

dir.create("inst", recursive = TRUE, showWarnings = FALSE)

notice_entry <- function(key) {
  m <- meta[[key]]
  sprintf(
    paste0(
      "  %s\n    Source URL: %s\n    Registry:   %s\n",
      "    Updated:    %s\n    Checksum:   %s\n    Bytes:      %d"
    ),
    m$path, m$url, m$page_url,
    if (is.na(m$last_updated)) "unknown" else m$last_updated,
    m$sha256, m$bytes
  )
}

# The BSD-3 section is composed from two files this script only ever READS: the
# pin that data-raw/vendor-wpt.R writes, and the license text, which nothing
# generates. Both must be present. Emitting a COPYRIGHTS without the WPT section
# while the WPT bytes are in the tarball is the exact compliance failure section
# 12.1 is about, so it is an error and never a warning.
missing_wpt <- Filter(
  Negate(file.exists), c(wpt_provenance_path, wpt_license_path)
)
if (length(missing_wpt)) {
  stop(
    "cannot compose ", copyrights_path, " without the WPT inputs: ",
    toString(missing_wpt),
    "\nrun: Rscript data-raw/vendor-wpt.R",
    call. = FALSE
  )
}
wpt <- read.dcf(wpt_provenance_path)[1, ]
wpt_license <- readLines(wpt_license_path, warn = FALSE)

copyrights <- paste(
  c(
    "raddr bundled material: copyright and license notices",
    "=====================================================",
    "",
    "The raddr package SOURCE CODE is licensed under the MIT License (see the",
    "top-level LICENSE file and the DESCRIPTION License field).",
    "",
    "This package additionally bundles third-party material under two other",
    "sets of terms, recorded below in full.",
    "",
    "",
    "1. IANA address registries (CC0 1.0 Universal)",
    "----------------------------------------------",
    "",
    "Four registries, vendored as two pairs that answer two questions.",
    "",
    "The two special-purpose registries, which answer policy:",
    "",
    vapply(special_keys, notice_entry, character(1)),
    "",
    "The two address-space registries, which answer identity and are exact",
    "partitions of their spaces:",
    "",
    vapply(space_keys, notice_entry, character(1)),
    "",
    "`Updated` above is IANA's own `Last Updated` field, its editorial date,",
    "and not the HTTP `Last-Modified` the export is served with -- that header",
    "is a site deploy timestamp, which can be older or newer than the edit.",
    "",
    "The four together are identified by one content-addressed snapshot id,",
    "reported by addr_registry_snapshot():",
    "",
    sprintf("  %s", meta$snapshot),
    "",
    "It is a sha256 over a canonical manifest of the four source keys and",
    "their per-file checksums, in the order listed above. It says which bytes",
    "are installed; it does not say whether they are current, which is what",
    "the `Updated` dates are for.",
    "",
    "IANA registry data is dedicated to the public domain under CC0 1.0",
    "Universal <https://creativecommons.org/publicdomain/zero/1.0/>. The",
    "registries and every derived representation bundled here (the block and",
    "address-space tables in R/sysdata.rda) carry that dedication. CC0 waives",
    "the conditions a license would impose, so the entry above records",
    "provenance only.",
    "",
    "",
    "2. web-platform-tests URL test data (BSD-3-Clause)",
    "--------------------------------------------------",
    "",
    sprintf("  %s", wpt[["Path"]]),
    sprintf("    Upstream:   %s", wpt[["Repository"]]),
    sprintf("    Component:  %s", wpt[["Component"]]),
    sprintf("    Commit:     %s", wpt[["Commit"]]),
    sprintf("    Source URL: %s", wpt[["Source"]]),
    sprintf("    Checksum:   %s", wpt[["Checksum"]]),
    sprintf("    Bytes:      %s", wpt[["Bytes"]]),
    "",
    "Unlike CC0, BSD-3 clause 1 binds redistribution of source, and an R",
    "source tarball is a source redistribution, so the terms below travel with",
    "those bytes. They are reproduced verbatim from the upstream LICENSE.md at",
    "the commit named above.",
    "",
    "raddr's own additions to the corpus are NOT covered by these terms, and",
    "are kept outside that directory, in",
    "tests/testthat/fixtures/raddr_extra_urltestdata.json, under raddr's MIT",
    "license. The directory boundary is what makes this sentence checkable.",
    "",
    strrep("-", 74),
    "",
    wpt_license,
    strrep("-", 74),
    "",
    "",
    "Regeneration",
    "------------",
    "",
    "raddr performs no network access. Everything above is vendored, and is",
    "regenerated by a maintainer running data-raw/vendor-wpt.R and then",
    "data-raw/build-registry.R, which composes this file. The BSD-3 text is an",
    "input to that script, read from data-raw/wpt-LICENSE.txt, and not",
    "something the script can overwrite."
  ),
  collapse = "\n"
)

# --- write ------------------------------------------------------------------

# The first line of this script that touches a generated file.
built_sysdata <- file.path(staging, basename(sysdata_path))
built_copyrights <- file.path(staging, basename(copyrights_path))
save(
  raddr_registry_data,
  file = built_sysdata,
  version = 3,
  compress = "xz"
)
writeLines(copyrights, built_copyrights)
replace_files(
  from = c(unlist(staged), built_sysdata, built_copyrights),
  to = c(
    vapply(sources, function(s) s$path, ""), sysdata_path, copyrights_path
  )
)

# --- report -----------------------------------------------------------------

message("Registry data regenerated:")
for (key in all_keys) {
  m <- meta[[key]]
  message("  ", m$path)
  message("    checksum:      ", m$sha256)
  message("    bytes:         ", m$bytes)
  message("    blocks:        ", m$blocks)
  message(
    "    last-modified: ",
    if (is.na(m$last_modified)) "unknown" else m$last_modified
  )
  # Printed next to each other on purpose: these two disagreeing is the finding
  # that moved the stamp, and a maintainer should see it rather than read about
  # it. On the address-space pair they still disagree.
  message(
    "    last-updated:  ",
    if (is.na(m$last_updated)) "unknown" else m$last_updated,
    "   (IANA editorial, from ",
    if (is.na(m$last_updated_from)) {
      "nothing"
    } else if (identical(m$last_updated_from, "xml")) {
      basename(m$xml_url)
    } else if (identical(m$last_updated_from, "page")) {
      "an archived page"
    } else {
      "a maintainer sidecar, NOT the registry"
    },
    ")"
  )
}
message("  special-purpose blocks: ", nrow(blocks))
message("  address-space rows:     ", nrow(space))
message("  special-purpose stamp:  ", meta$version)
message("  address-space stamp:    ", meta$space_version)
message("  snapshot:               ", meta$snapshot)
message("Review the upstream diff before committing the regenerated artifacts.")
