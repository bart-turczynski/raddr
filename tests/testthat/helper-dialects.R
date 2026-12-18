# The exported parsers, in the order section 3.2 introduces them. Shared,
# because more than one suite quantifies over "every dialect" and a second copy
# would let one file gain a dialect the other never hears about.
#
# Split in two because the Linux eight are not all distinct from the rest: both
# `pton_*` accept what `strict` accepts. A claim that the dialects differ, or a
# label naming the dialect a peer agrees with, is about the first six.
core_dialects <- c("strict", "whatwg", "pton", "aton", "getaddrinfo", "curl")
linux_dialects <- c(
  "pton_glibc", "aton_glibc", "getaddrinfo_glibc",
  "pton_musl", "aton_musl", "getaddrinfo_musl",
  "curl_glibc", "curl_musl"
)
all_dialects <- c(core_dialects, linux_dialects)

dialect_fn <- function(name) {
  switch(
    name,
    strict = addr_strict,
    whatwg = addr_whatwg,
    pton = addr_pton,
    aton = addr_aton,
    getaddrinfo = addr_getaddrinfo,
    curl = addr_curl,
    curl_glibc = addr_curl_glibc,
    curl_musl = addr_curl_musl,
    pton_glibc = addr_pton_glibc,
    aton_glibc = addr_aton_glibc,
    getaddrinfo_glibc = addr_getaddrinfo_glibc,
    pton_musl = addr_pton_musl,
    aton_musl = addr_aton_musl,
    getaddrinfo_musl = addr_getaddrinfo_musl,
    stop("unknown dialect: ", name)
  ) # nolint: unreachable_code_linter.
}

# A row-major literal table, so a divergence table in a test reads the way it
# reads in the docs.
rows_table <- function(names, ...) {
  values <- c(...)
  out <- as.data.frame(
    matrix(values, ncol = length(names), byrow = TRUE),
    stringsAsFactors = FALSE
  )
  names(out) <- names
  out
}

# The fixture escapes control characters so it stays plain ASCII and git cannot
# rewrite a test input while normalizing line endings. The IPv6 fixture escapes
# the space as well, because a zone ID can carry a trailing one and the
# trailing-whitespace hook would eat it; the IPv4 fixture has no such column and
# leaves its spaces literal, which this handles either way.
unescape_control <- function(x) {
  x <- gsub("\\s", " ", x, fixed = TRUE)
  x <- gsub("\\t", "\t", x, fixed = TRUE)
  x <- gsub("\\r", "\r", x, fixed = TRUE)
  x <- gsub("\\n", "\n", x, fixed = TRUE)
  x <- gsub("\\v", "\v", x, fixed = TRUE)
  x <- gsub("\\f", "\f", x, fixed = TRUE)
  gsub("\\\\", "\\", x, fixed = TRUE)
}
