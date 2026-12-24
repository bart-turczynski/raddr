#!/usr/bin/env Rscript
# Report when IANA has changed a registry raddr bundles, or has changed the
# files the builder reads (RADD-bihdbisc).
#
# Usage (from the package root):
#   Rscript data-raw/check-registry-upstream.R              # contact IANA
#   Rscript data-raw/check-registry-upstream.R --self-test  # offline
#
# The check is the `x-registry` job on the weekly schedule (.gitlab-ci.yml),
# never a pre-push gate: a push must not depend on iana.org. The self-test is
# offline and IS a gate (.fleet-ci.yml).
#
# It exits 1 for any of three reasons, and labels each one, because each has a
# different fix:
#
#   CHANGED          the registry IANA serves is not the one bundled. Review the
#                    differences, then run data-raw/build-registry.R.
#   DATE UNREADABLE  the XML arrived but xml_last_updated() found no date in it.
#                    IANA changed the file's shape; fix the lookup.
#   FETCH FAILED     a file did not arrive. This says nothing about the
#                    registry. Rerun; if it persists, check the URL.
#
# Every source is checked whatever the others report, and one source can give
# more than one reason.
#
# Parsed tables and editorial dates are compared, never served headers: IANA
# redeploys its site without editing anything, and `Last-Modified` moves when it
# does (docs/architecture.md section 7.1.1). A date that moved while the parsed
# table did not is still CHANGED: the edit was somewhere raddr does not parse,
# but addr_registry_version() now reports an old date.

source("data-raw/registry-tools.R")

changed <- "CHANGED"
undated <- "DATE UNREADABLE"
unfetched <- "FETCH FAILED"

# The columns that hold citations and prose. A difference in any other column,
# or a block added or removed, can change a classification or a policy value. A
# difference in these alone cannot, which is what happened on 2026-12-13: all 51
# `rfc` values changed form and no classification moved. It is still worth
# reading: addr_classify() returns `rfc` and `footnotes`, and a new footnote
# marker is a new caveat.
text_columns <- c("rfc", "notes", "footnotes")

# Derived from `block`, so a difference there would be reported twice.
derived_columns <- c("w1", "w2", "w3", "w4", "prefix_len")

problem <- function(reason, source, detail) {
  list(reason = reason, source = source, detail = detail)
}

# --- comparing --------------------------------------------------------------

# The same source's rows out of the bundled data.
bundled_table <- function(key, data) {
  tbl <- if (key %in% special_keys) data$blocks else data$space
  tbl[tbl$space == substr(key, 1L, 2L), ]
}

# One line per difference, each naming its block and column. character() when
# the tables agree.
table_diff <- function(bundled, upstream) {
  columns <- setdiff(names(bundled), derived_columns)
  bundled <- bundled[columns]
  upstream <- upstream[columns]
  rownames(bundled) <- NULL
  rownames(upstream) <- NULL
  if (identical(bundled, upstream)) {
    return(character())
  }

  # Compared by block, so a repeated block has no single row to compare with.
  repeated <- unique(upstream$block[duplicated(upstream$block)])
  out <- c(
    sprintf("[registry] block added: %s", setdiff(
      upstream$block, bundled$block
    )),
    sprintf("[registry] block removed: %s", setdiff(
      bundled$block, upstream$block
    )),
    sprintf("[registry] block repeated: %s", repeated)
  )

  shared <- intersect(bundled$block, upstream$block)
  old <- bundled[match(shared, bundled$block), ]
  new <- upstream[match(shared, upstream$block), ]
  for (column in setdiff(columns, "block")) {
    kind <- if (column %in% text_columns) "text" else "registry"
    for (i in seq_along(shared)) {
      if (!identical(old[[column]][i], new[[column]][i])) {
        out <- c(out, sprintf(
          "[%s] %s `%s`: %s -> %s", kind, shared[i], column,
          show_value(old[[column]][i]), show_value(new[[column]][i])
        ))
      }
    }
  }
  if (length(out)) out else "[text] same rows, in a different order"
}

check_table <- function(key, src, bundled, waits) {
  path <- tempfile(fileext = ".csv")
  on.exit(unlink(path))
  failure <- fetch(src$url, path, waits)
  if (!is.null(failure)) {
    return(list(problem(unfetched, src$name, paste0(src$url, ": ", failure))))
  }
  # The parser stops on a column, a value or a partition it does not expect.
  # The file arrived, so that is IANA's change and not a failed fetch.
  upstream <- tryCatch(parse_source(key, path), error = identity)
  if (inherits(upstream, "error")) {
    return(list(problem(changed, src$name, paste(
      "[registry] the builder cannot read the new table:",
      gsub(path, basename(src$url), conditionMessage(upstream), fixed = TRUE)
    ))))
  }
  lapply(table_diff(bundled, upstream), function(line) {
    problem(changed, src$name, line)
  })
}

# xml_last_updated() gives its reason as a warning. This returns the date with
# that reason beside it, for the report. Bytes it cannot read at all, such as
# invalid UTF-8, are an error there and one more unreadable date here: one bad
# file must not stop the other sources from being checked.
read_date <- function(path, label = path) {
  seen <- new.env(parent = emptyenv())
  seen$why <- character()
  date <- tryCatch(
    withCallingHandlers(
      xml_last_updated(path, label),
      warning = function(w) {
        seen$why <- c(seen$why, conditionMessage(w))
        invokeRestart("muffleWarning")
      }
    ),
    error = function(e) {
      seen$why <- paste0("cannot read ", label, ": ", conditionMessage(e))
      NA_character_
    }
  )
  list(date = date, why = seen$why)
}

check_date <- function(src, bundled_date, waits) {
  path <- tempfile(fileext = ".xml")
  on.exit(unlink(path))
  failure <- fetch(src$xml, path, waits)
  if (!is.null(failure)) {
    return(list(problem(unfetched, src$name, paste0(src$xml, ": ", failure))))
  }
  read <- read_date(path, src$xml)
  if (is.na(read$date)) {
    return(list(problem(undated, src$name, paste(read$why, collapse = "; "))))
  }
  if (!identical(read$date, bundled_date)) {
    return(list(problem(changed, src$name, sprintf(
      "[date] IANA's editorial date: %s -> %s",
      show_value(bundled_date), show_value(read$date)
    ))))
  }
  list()
}

check_upstream <- function(sources, data, waits = c(5, 20)) {
  found <- lapply(all_keys, function(key) {
    src <- sources[[key]]
    c(
      check_table(key, src, bundled_table(key, data), waits),
      check_date(src, data$meta[[key]]$last_updated, waits)
    )
  })
  do.call(c, found)
}

# --- reporting --------------------------------------------------------------

reasons_in <- function(problems) {
  found <- vapply(problems, `[[`, "", "reason")
  intersect(c(changed, undated, unfetched), found)
}

advice <- c(
  "review the differences, then run: Rscript data-raw/build-registry.R",
  "the XML changed shape: fix xml_last_updated() in data-raw/registry-tools.R",
  "nothing is known about these files: rerun, and check the URL if it persists"
)
names(advice) <- c(changed, undated, unfetched)

report <- function(problems) {
  if (!length(problems)) {
    cat("The bundled registries match IANA's, tables and editorial dates.\n")
    return(invisible())
  }
  for (reason in reasons_in(problems)) {
    cat(reason, ": ", advice[[reason]], "\n", sep = "")
    for (p in problems) {
      if (p$reason == reason) cat(sprintf("  %s: %s\n", p$source, p$detail))
    }
    cat("\n")
  }
  # Stated even when it is good news: a reader of a red job should not have to
  # work out from fifty lines of citations that no answer moved.
  details <- vapply(problems, `[[`, "", "detail")
  if (changed %in% reasons_in(problems)) {
    cat(
      if (any(startsWith(details, "[registry]"))) {
        "A [registry] difference can change a classification or policy value.\n"
      } else {
        "Only citations, notes or dates differ in what could be compared.\n"
      }
    )
  }
  cat("Failed: ", toString(reasons_in(problems)), "\n", sep = "")
}

# --- self-test --------------------------------------------------------------

# Offline. The files are served from a temporary directory through file:// URLs
# and the unreachable host is a closed port on this machine, so every case goes
# through the same download.file() call the real check makes.

registry_xml <- function(head, body = "") {
  c(
    "<?xml version='1.0' encoding='UTF-8'?>",
    "<registry xmlns=\"http://www.iana.org/assignments\" id=\"a-registry\">",
    "<title>A Registry</title>", head, body, "</registry>"
  )
}

# `want` is the date, or NA with a pattern the warning must match: an NA for the
# wrong reason is a lookup that failed by luck.
date_cases <- function() {
  ok <- "<updated>2025-10-09</updated>"
  sub_registry <- c(
    "<registry id=\"a-registry-1\">", "<updated>2001-01-01</updated>",
    "</registry>"
  )
  record <- "<record updated=\"x\"><updated>2001-01-01</updated></record>"
  people <- c(
    "<people><person id=\"A\">", "<updated>2001-01-01</updated>",
    "</person></people>"
  )
  none <- "found 0"
  list(
    list("a root date", registry_xml(ok), "2025-10-09"),
    list("blanks around the date",
      registry_xml("<updated> 2025-10-09\n</updated>"), "2025-10-09"
    ),
    list("a <created> beside it",
      registry_xml(c("<created>2009-08-19</created>", ok)), "2025-10-09"
    ),
    list("a dated sub-registry too", registry_xml(ok, sub_registry),
      "2025-10-09"
    ),
    list("a dated record too", registry_xml(ok, record), "2025-10-09"),
    list("a dated person too", registry_xml(ok, people), "2025-10-09"),
    list("a commented-out date too",
      registry_xml(c("<!-- <updated>2001-01-01</updated> -->", ok)),
      "2025-10-09"
    ),
    list("only a sub-registry date", registry_xml("", sub_registry), NA, none),
    list("only a record date", registry_xml("", record), NA, none),
    list("only a person date", registry_xml("", people), NA, none),
    list("only a commented-out date",
      registry_xml("<!--\n<updated>2001-01-01</updated>\n-->"), NA, none
    ),
    list("only a <created> date",
      registry_xml("<created>2009-08-19</created>"), NA, none
    ),
    list("two root dates", registry_xml(c(ok, ok)), NA, "found 2"),
    list("no registry element", c("<html>", ok, "</html>"), NA, none),
    list("an empty file", character(), NA, none),
    list("an empty date", registry_xml("<updated></updated>"), NA, "is empty"),
    list("a date in words",
      registry_xml("<updated>9 October 2025</updated>"), NA, "not ISO"
    ),
    list("a date with a time",
      registry_xml("<updated>2025-10-09T12:00:00Z</updated>"), NA, "not ISO"
    ),
    list("an unpadded date",
      registry_xml("<updated>2025-10-9</updated>"), NA, "not ISO"
    ),
    list("an impossible date",
      registry_xml("<updated>2025-13-45</updated>"), NA, "not a calendar date"
    )
  )
}

run_date_case <- function(case) {
  path <- tempfile(fileext = ".xml")
  on.exit(unlink(path))
  writeLines(case[[2L]], path)
  got <- read_date(path)
  if (is.na(case[[3L]])) {
    is.na(got$date) && length(got$why) == 1L &&
      grepl(case[[4L]], got$why, fixed = TRUE)
  } else {
    identical(got$date, case[[3L]]) && !length(got$why)
  }
}

# The four registries as bundled, served from a directory. The XML carries the
# bundled editorial date and nothing else the lookup reads.
serve_bundled <- function(data) {
  dir <- tempfile("registry-upstream-")
  dir.create(dir)
  dir <- normalizePath(dir, winslash = "/")
  lapply(stats::setNames(all_keys, all_keys), function(key) {
    src <- sources[[key]]
    csv <- file.path(dir, paste0(key, ".csv"))
    xml <- file.path(dir, paste0(key, ".xml"))
    file.copy(src$path, csv)
    date <- data$meta[[key]]$last_updated
    writeLines(registry_xml(sprintf("<updated>%s</updated>", date)), xml)
    list(
      name = src$name,
      url = paste0("file://", csv), xml = paste0("file://", xml)
    )
  })
}

served_path <- function(url) sub("^file://", "", url)

# Edit a served file. The pattern must be there, or the case would pass by
# testing an unchanged file.
edit <- function(url, from, to) {
  path <- served_path(url)
  text <- readChar(path, file.size(path), useBytes = TRUE)
  if (!grepl(from, text, fixed = TRUE, useBytes = TRUE)) {
    stop("self-test cannot find `", from, "` in ", path, call. = FALSE)
  }
  writeChar(sub(from, to, text, fixed = TRUE, useBytes = TRUE), path,
    eos = NULL, useBytes = TRUE
  )
}

# Drop the one row that starts with `start`.
drop_row <- function(url, start) {
  path <- served_path(url)
  rows <- readLines(path, warn = FALSE)
  hit <- startsWith(rows, start)
  stopifnot(sum(hit) == 1L)
  writeLines(rows[!hit], path)
}

# Each case changes the served copy and names the reasons the check must give,
# exactly, and the text one of its lines must hold.
upstream_cases <- function() {
  closed <- "http://127.0.0.1:1/registry"
  list(
    list("an unchanged upstream", function(s) s, character(), ""),
    list("a policy value changed", function(s) {
      edit(s$v4$url, "True,True,True,False,False", "True,True,True,True,False")
      s
    }, changed, "`globally_reachable`: \"FALSE\" -> \"TRUE\""),
    list("a citation changed", function(s) {
      edit(s$v4$url, "[RFC 1918]", "[RFC 9999]")
      s
    }, changed, "[text] 10.0.0.0/8 `rfc`"),
    list("a block removed", function(s) {
      drop_row(s$v6$url, "2002::/16")
      s
    }, changed, "block removed: 2002::/16"),
    list("a block added", function(s) {
      path <- served_path(s$v6$url)
      cat("4000::/16,Test,[RFC 1],2026-01,N/A,True,True,True,True,False\r\n",
        file = path, append = TRUE
      )
      s
    }, changed, "block added: 4000::/16"),
    list("an address-space status changed", function(s) {
      edit(s$v4_space$url, "LEGACY", "ALLOCATED")
      s
    }, changed, "`status`: \"LEGACY\" -> \"ALLOCATED\""),
    list("a column renamed", function(s) {
      edit(s$v4$url, "Globally Reachable", "Global")
      s
    }, changed, "cannot read the new table"),
    list("an editorial date moved", function(s) {
      moved <- registry_xml("<updated>2099-01-01</updated>")
      writeLines(moved, served_path(s$v6_space$xml))
      s
    }, changed, "-> \"2099-01-01\""),
    list("an unreadable date", function(s) {
      edit(s$v4_space$xml, "<updated>", "<revised>")
      s
    }, undated, "found 0"),
    list("an unreachable host", function(s) {
      lapply(s, function(src) {
        src$url <- src$xml <- closed
        src
      })
    }, unfetched, closed),
    list("a missing file", function(s) {
      unlink(served_path(s$v6$url))
      s
    }, unfetched, "v6.csv"),
    list("a web page in place of a CSV", function(s) {
      writeLines(c("<!DOCTYPE html>", "<html>"), served_path(s$v4$url))
      s
    }, unfetched, "a web page"),
    list("a text error in place of a CSV", function(s) {
      writeLines("Access denied", served_path(s$v4$url))
      s
    }, unfetched, "\"Access denied\""),
    list("a text error in place of an XML", function(s) {
      writeLines("Access denied", served_path(s$v4$xml))
      s
    }, unfetched, "\"Access denied\""),
    list("a damaged compressed CSV", function(s) {
      damaged <- as.raw(c(0x1f, 0x8b, 0x08, rep(0x00, 7), 0xff, 0xff, 0xff))
      writeBin(damaged, served_path(s$v4$url))
      s
    }, unfetched, "v4.csv"),
    list("invalid UTF-8 in an XML, a change elsewhere", function(s) {
      cat("\xff", file = served_path(s$v4$xml), append = TRUE)
      edit(s$v6$url, "[RFC 3056]", "[RFC 9999]")
      s
    }, c(changed, undated), "[text] 2002::/16 `rfc`"),
    list("all three at once", function(s) {
      edit(s$v4$url, "[RFC 1918]", "[RFC 9999]")
      edit(s$v4$xml, "<updated>", "<revised>")
      s$v6$url <- closed
      s
    }, c(changed, undated, unfetched), "10.0.0.0/8")
  )
}

run_upstream_case <- function(case, data) {
  served <- case[[2L]](serve_bundled(data))
  problems <- check_upstream(served, data, waits = numeric())
  details <- vapply(problems, `[[`, "", "detail")
  identical(as.character(reasons_in(problems)), case[[3L]]) &&
    (!length(case[[3L]]) || any(grepl(case[[4L]], details, fixed = TRUE)))
}

# The builder's own check, which lives here because this self-test is the gate:
# each case spoils a copy of one bundled file. The third item is the text the
# refusal must hold, or NULL for a file that has to be let through.
incoming_cases <- function() {
  cut_at <- function(path, bytes) {
    writeBin(readBin(path, "raw", bytes), path)
  }
  cut_mid_row <- function(path) cut_at(path, file.size(path) - 8)
  cut_rows <- function(path) {
    bytes <- readBin(path, "raw", file.size(path))
    rows <- which(bytes == as.raw(0x0a))
    cut_at(path, rows[length(rows) - 1L])
  }
  list(
    list("the bundled files", identity, NULL),
    list("a web page", function(path) {
      writeLines(c("<!DOCTYPE html>", "<html>"), path)
    }, "a web page"),
    list("a text error", function(path) {
      writeLines("Access denied", path)
    }, "Access denied"),
    list("an empty file", function(path) cut_at(path, 0L), "an empty file"),
    list("a file cut in a row", cut_mid_row, "in the middle of a line"),
    list("a file cut between rows", cut_rows, c(
      v4 = "missing from the new file", v6 = "missing from the new file",
      v4_space = "expected 256", v6_space = "does not reach ffff::"
    )),
    list("a file that ends inside quotes", function(path) {
      cat("\"300.0.0.0/8\r\n", file = path, append = TRUE)
    }, "quoted string"),
    list("a repeated block", function(path) {
      rows <- readLines(path, warn = FALSE)
      writeLines(c(rows, rows[length(rows)]), path)
    }, c(
      v4 = "repeated in the new file", v6 = "repeated in the new file",
      v4_space = "expected 256", v6_space = "a gap or an overlap"
    )),
    list("a renamed column", function(path) {
      edit(path, ",", " code,")
    }, "unexpected columns")
  )
}

run_incoming_case <- function(case) {
  all(vapply(all_keys, function(key) {
    path <- tempfile(fileext = ".csv")
    on.exit(unlink(path))
    file.copy(sources[[key]]$path, path)
    case[[2L]](path)
    said <- tryCatch(
      {
        check_incoming(key, path, sources[[key]]$path)
        NULL
      },
      error = conditionMessage
    )
    want <- case[[3L]]
    if (length(want) > 1L) {
      want <- want[[key]]
    }
    if (is.null(want)) is.null(said) else any(grepl(want, said, fixed = TRUE))
  }, NA))
}

# A block IANA really removed passes once the maintainer says so, and a damaged
# vendored file does not block the build that repairs it.
run_removal_case <- function(case) {
  path <- tempfile(fileext = ".csv")
  damaged <- tempfile(fileext = ".csv")
  on.exit(unlink(c(path, damaged)))
  file.copy(sources$v6$path, path)
  drop_row(path, "2002::/16")
  writeLines("damaged", damaged)
  isTRUE(case[[2L]](path, damaged))
}

removal_cases <- function() {
  list(
    list("a removed block, accepted by name", function(path, damaged) {
      check_incoming("v6", path, sources$v6$path, accept_removed = "2002::/16")
    }),
    list("a removed block, another one accepted", function(path, damaged) {
      said <- tryCatch(
        check_incoming("v6", path, sources$v6$path, accept_removed = "::/128"),
        error = conditionMessage
      )
      grepl("new file: 2002::/16\n", said, fixed = TRUE)
    }),
    list("over a damaged file", function(path, damaged) {
      check_incoming("v6", path, damaged)
    }),
    list("replace_files() writes both or neither", function(path, damaged) {
      before <- file_sha256(damaged)
      attempt <- function(second) {
        said <- suppressWarnings(tryCatch(
          replace_files(c(path, path), c(damaged, second)),
          error = conditionMessage
        ))
        grepl("nothing was replaced", said[1L], fixed = TRUE) &&
          identical(file_sha256(damaged), before)
      }
      # No directory to copy into; then a target a file cannot be renamed over.
      nowhere <- file.path(tempfile(), "x.csv")
      folder <- tempfile()
      dir.create(folder)
      file.create(file.path(folder, "x"))
      on.exit(unlink(folder, recursive = TRUE))
      refused <- attempt(nowhere) && attempt(folder)
      replace_files(path, damaged)
      refused &&
        identical(file_sha256(damaged), file_sha256(path)) &&
        !file.exists(paste0(damaged, ".new"))
    })
  )
}

run_cases <- function(group, cases, runner) {
  vapply(cases, function(case) {
    hit <- isTRUE(runner(case))
    cat(sprintf(
      "%-4s self-test: %s: %s\n", if (hit) "ok" else "FAIL", group, case[[1L]]
    ))
    hit
  }, NA)
}

self_test <- function(data) {
  dates <- run_cases("xml_last_updated()", date_cases(), run_date_case)
  checks <- run_cases("check", upstream_cases(), function(case) {
    run_upstream_case(case, data)
  })
  incoming <- run_cases("before replacing", incoming_cases(), run_incoming_case)
  removals <- run_cases("before replacing", removal_cases(), run_removal_case)
  all(dates, checks, incoming, removals)
}

# --- main -------------------------------------------------------------------

main <- function(args) {
  unknown <- setdiff(args, "--self-test")
  if (length(unknown)) {
    stop("unknown argument: ", toString(unknown), call. = FALSE)
  }
  pkgload::load_all(".", quiet = TRUE)
  data <- raddr_registry_data
  if ("--self-test" %in% args) {
    quit(status = if (self_test(data)) 0L else 1L)
  }
  problems <- check_upstream(sources, data)
  report(problems)
  quit(status = if (length(problems)) 1L else 0L)
}

main(commandArgs(trailingOnly = TRUE))
