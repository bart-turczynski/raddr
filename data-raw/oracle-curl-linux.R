# Run from the project root with DNS. Redirect stdout to curl-{libc}.csv.
# glibc: dev/library-comparison/Dockerfile through the apt install (curl 8.5.0).
# musl: python:3.14-alpine on Alpine 3.25 with apk add R curl (curl 8.24.0).
# A dash marks an unmeasurable host. Empty means no address was observed.
source("data-raw/oracle-tools.R")
source("tests/testthat/helper-dialects.R")
message(system2("curl", "--version", stdout = TRUE)[1L])
rows <- lapply(c(4L, 6L), function(family) {
  path <- sprintf("tests/testthat/fixtures/ipv%d-oracle.csv", family)
  input <- read.csv(path, colClasses = "character", na.strings = NULL)$input
  curl <- curl_readings(unescape_control(input), family)
  data.frame(family, input, curl)
})
write.csv(do.call(rbind, rows), row.names = FALSE)
