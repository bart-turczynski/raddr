# What Apple's curl makes of whitespace in an address (#14), and of a zone ID
# that is empty, long or double (#42). Run on macOS, from
# the project root, after a curl upgrade:
#
#     Rscript data-raw/oracle-curl-whitespace.R \
#       >tests/testthat/fixtures/apple-curl-whitespace.csv
#
# data-raw/oracle-tools.R leaves these literals out, because the URL layer acts
# on them before the resolver does. Here that is the question: curl refuses
# whitespace anywhere in a host, a zone ID included, so a reading of such a
# literal is one that curl never reaches. Each literal stands beside the same
# one without the whitespace, which curl does read.
#
# Columns: `input`, escaped as unescape_control() reads it; `curl`, the address
# curl tried, expanded for IPv6 and empty where there was none; `exit`, curl's
# exit code, where 3 is a malformed URL and 7 a refused connection; `version`,
# the curl that answered.
source("data-raw/oracle-tools.R")

curl <- "/usr/bin/curl"
version <- sub(
  "^curl ([^ ]+) .*$", "\\1", system2(curl, "--version", stdout = TRUE)[[1L]]
)

space <- c(" ", "\t", "\r", "\n", "\v", "\f")
literals <- c(
  "127.0.0.1", paste0("127.0.0.1", space), paste0(space, "127.0.0.1"),
  "127.0.0.1 x", "127.0.0.1\tx", "127.0.0.1 127.0.0.2", "127.0.0.1 5",
  "127.0 .0.1", "127. 0.0.1", "0177.0.0.1", "0177.0.0.1 x", "2130706433",
  "2130706433 x", "0x7f.1", "0x7f.1 ", "4294967296", "4294967296 ",
  "::1", "::1 ", " ::1", "::1 x", ":: 1",
  "fe80::1%lo0", "fe80::1%lo0 ", "fe80::1%lo0\t", "fe80::1% lo0",
  "fe80::1%l o0", "fe80::1 %lo0",
  "fe80::1%", "::1%abcdefghijklmno", "::1%abcdefghijklmnop", "::1%lo0%en0"
)

ask <- function(literal) {
  v6 <- grepl(":", literal, fixed = TRUE)
  # curl also takes a bare "%" here, and "%25" with nothing after it is the zone
  # ID "25" to it, so an empty zone ID can only be written bare.
  host <- if (endsWith(literal, "%")) {
    literal
  } else {
    gsub("%", "%25", literal, fixed = TRUE)
  }
  if (v6) {
    host <- paste0("[", host, "]")
  }
  # Bound to loopback, so a literal that does parse sends no packet anywhere.
  # -g keeps the brackets and whatever is in them away from curl's globbing.
  out <- suppressWarnings(system2(
    curl,
    c(
      "-q", "-g", "-s", "-v", "-o", "/dev/null", "--noproxy", shQuote("*"),
      "--interface", if (v6) "::1" else "127.0.0.1",
      "--connect-timeout", "0.3", "--max-time", "5",
      shQuote(paste0("http://", host, ":9/"))
    ),
    stdout = NULL, stderr = TRUE
  ))
  status <- attr(out, "status")
  tried <- grep("^\\*\\s+Trying ", out, value = TRUE)
  address <- if (length(tried)) {
    host <- sub("^\\*\\s+Trying (.*):9\\.\\.\\..*$", "\\1", tried[[1L]])
    gsub("[][]", "", host)
  } else {
    ""
  }
  data.frame(
    input = escape_control(literal),
    curl = if (v6 && nzchar(address)) expand_v6(address) else address,
    exit = if (is.null(status)) 0L else status,
    version = version
  )
}

write.csv(
  do.call(rbind, lapply(literals, ask)),
  stdout(), row.names = FALSE, quote = FALSE
)
