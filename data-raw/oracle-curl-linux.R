# The Linux curl probe. data-raw/oracle-curl-linux.sh runs it inside each
# pinned build and is the way to regenerate the fixtures; run by hand, it
# needs DNS and is started from the project root:
#
#     Rscript data-raw/oracle-curl-linux.R [provenance.dcf] >curl-<build>.csv
#
# stdout is the fixture. Its `curl` column holds one of three things, and the
# first two must not be confused:
#
#   -        probe exclusion: the URL layer would consume the literal before
#            the resolver saw it (curl_measurable() in oracle-tools.R), so curl
#            was never asked. Not a rejection and not a result to match.
#   (empty)  rejection: curl was asked and printed no "Trying" line, so no
#            address was observed.
#   address  what curl's resolver read, dotted for IPv4, expanded for IPv6.
#
# With an argument, it also writes one provenance record (DCF) describing the
# build it ran on. Everything in it is read from the running system; anything
# that cannot be read is written as `unknown`, never guessed. The driver passes
# the image, its digest and the fixture name in through the environment,
# because only the host can see those.
source("data-raw/oracle-tools.R")
source("tests/testthat/helper-dialects.R")

unknown <- "unknown"

# A command's stdout lines, or character(0) when it is missing or fails to
# start. stderr is dropped unless asked for -- musl's ldd prints its version
# there -- so a loader or library warning cannot pose as a value.
command_lines <- function(cmd, args = character(), stderr = FALSE) {
  if (!nzchar(Sys.which(cmd))) {
    return(character())
  }
  tryCatch(
    suppressWarnings(system2(cmd, args, stdout = TRUE, stderr = stderr)),
    error = function(e) character()
  )
}

known <- function(x) {
  absent <- length(x) == 0L || is.na(x[[1L]]) || !nzchar(x[[1L]])
  if (absent) unknown else x[[1L]]
}

env_or_unknown <- function(name) known(Sys.getenv(name, ""))

# glibc answers getconf; musl has no such variable but its ldd (the dynamic
# loader) names itself and its version.
libc_identity <- function() {
  glibc <- command_lines("getconf", "GNU_LIBC_VERSION")
  if (length(glibc) && grepl("^glibc [0-9]", glibc[[1L]])) {
    return(c(name = "glibc", version = sub("^glibc ", "", glibc[[1L]])))
  }
  ldd <- command_lines("ldd", "--version", stderr = TRUE)
  if (any(startsWith(ldd, "musl libc"))) {
    version <- grep("^Version ", ldd, value = TRUE)
    return(c(name = "musl", version = known(sub("^Version ", "", version))))
  }
  c(name = unknown, version = unknown)
}

os_release <- function() {
  if (!file.exists("/etc/os-release")) {
    return(unknown)
  }
  lines <- readLines("/etc/os-release", warn = FALSE)
  value <- function(key) {
    hit <- grep(paste0("^", key, "="), lines, value = TRUE)
    known(gsub("^\"|\"$", "", sub(paste0("^", key, "="), "", hit)))
  }
  paste0(value("PRETTY_NAME"), " (VERSION_ID ", value("VERSION_ID"), ")")
}

# Installed versions of the packages that make up curl's resolver path, from
# whichever package manager the image has. Packages that are not installed are
# left out; no package manager at all is `unknown`.
package_versions <- function() {
  if (nzchar(Sys.which("dpkg-query"))) {
    pkgs <- c("curl", "libcurl4t64", "libcurl4", "libc-ares2", "libc6")
    versions <- vapply(pkgs, function(p) {
      fmt <- shQuote("${Version}")
      out <- command_lines("dpkg-query", c("-W", "-f", fmt, p))
      if (length(out) == 1L && grepl("^[0-9]", out)) out else ""
    }, character(1))
  } else if (nzchar(Sys.which("apk"))) {
    pkgs <- c("curl", "libcurl", "c-ares", "musl")
    versions <- vapply(pkgs, function(p) {
      out <- command_lines("apk", c("list", "-I", p))
      pattern <- paste0("^", p, "-([0-9][^ ]*) .*$")
      hit <- grep(pattern, out, value = TRUE)
      if (length(hit)) sub(pattern, "\\1", hit[[1L]]) else ""
    }, character(1))
  } else {
    return(unknown)
  }
  keep <- nzchar(versions)
  known(paste(pkgs[keep], versions[keep], collapse = ", "))
}

# Which resolver backend this curl was built with, from `curl -V` alone:
#
#   c-ares    the version line names c-ares/<v>, and no HTTPS-RR feature is
#             listed. Resolution, numeric literals included, goes through
#             c-ares, not the libc's getaddrinfo().
#   threaded  AsynchDNS without c-ares: the libc's getaddrinfo() on a thread.
#   system    neither: the libc's getaddrinfo(), synchronously.
#   unknown   no `curl -V`, no Features line, or c-ares listed beside
#             HTTPS-RR -- a build that may use c-ares for HTTPS records only
#             and the threaded resolver for addresses, which -V cannot tell.
resolver_backend <- function(version_line, features, libc) {
  libc_text <- if (identical(libc[["name"]], unknown)) {
    unknown
  } else {
    paste(libc[["name"]], libc[["version"]], "getaddrinfo")
  }
  if (identical(features, unknown)) {
    return(c(unknown, unknown))
  }
  ares <- regmatches(version_line, regexpr("c-ares/[^ ]+", version_line))
  feature_set <- strsplit(sub("^Features:\\s*", "", features), "\\s+")[[1L]]
  if (length(ares)) {
    if ("HTTPS-RR" %in% feature_set) {
      return(c(unknown, unknown))
    }
    return(c("c-ares", sub("/", " ", ares, fixed = TRUE)))
  }
  if ("AsynchDNS" %in% feature_set) {
    return(c("threaded", libc_text))
  }
  c("system", libc_text)
}

curl_provenance <- function(result) {
  version <- command_lines("curl", "-V")
  # Chosen by its prefix rather than its position, so anything printed ahead
  # of it cannot become the Curl field and hide a c-ares build.
  version_line <- known(grep("^curl ", version, value = TRUE))
  release <- known(grep("^Release-Date:", version, value = TRUE))
  features <- known(grep("^Features:", version, value = TRUE))
  libc <- libc_identity()
  resolver <- resolver_backend(version_line, features, libc)
  value <- result$curl
  data.frame(
    Fixture = env_or_unknown("RADDR_CURL_FIXTURE"),
    Build = env_or_unknown("RADDR_CURL_BUILD"),
    Models = env_or_unknown("RADDR_CURL_MODELS"),
    Date = format(Sys.time(), "%Y-%m-%d", tz = "UTC"),
    Image = env_or_unknown("RADDR_CURL_IMAGE"),
    ImageDigest = env_or_unknown("RADDR_CURL_DIGEST"),
    Machine = known(Sys.info()[["machine"]]),
    OS = os_release(),
    Libc = libc[["name"]],
    LibcVersion = libc[["version"]],
    Curl = version_line,
    CurlRelease = sub("^Release-Date:\\s*", "", release),
    CurlFeatures = sub("^Features:\\s*", "", features),
    Resolver = resolver[[1L]],
    ResolverLibrary = resolver[[2L]],
    Packages = package_versions(),
    R = R.version.string,
    Rows = nrow(result),
    Excluded = sum(value == "-"),
    Rejected = sum(value == ""),
    Read = sum(value != "-" & value != ""),
    check.names = FALSE
  )
}

message(system2("curl", "--version", stdout = TRUE)[1L])
rows <- lapply(c(4L, 6L), function(family) {
  path <- sprintf("tests/testthat/fixtures/ipv%d-oracle.csv", family)
  input <- read.csv(path, colClasses = "character", na.strings = NULL)$input
  curl <- curl_readings(unescape_control(input), family)
  data.frame(family, input, curl)
})
result <- do.call(rbind, rows)
write.csv(result, row.names = FALSE)

args <- commandArgs(trailingOnly = TRUE)
if (length(args) >= 1L) {
  write.dcf(curl_provenance(result), args[[1L]], width = 10000L)
}
