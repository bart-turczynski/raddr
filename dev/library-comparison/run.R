# Reproducible cross-language conformance and classification comparison for raddr.
#
# Dev-only runner (excluded from CRAN tarball via .Rbuildignore).
# Normally invoked through:
#   sh dev/library-comparison/replicate.sh [--out DIR] [--freeze]
#
# Direct usage (inside the pinned container or a local toolchain):
#   Rscript dev/library-comparison/run.R --out <dir> [--freeze]
#       [--musl-parse <csv>] [--apple-parse <csv>]

options(width = 160L)

parse_args <- function(argv) {
  out <- list(
    out_dir = tempfile("raddr-libcmp-"),
    freeze = FALSE,
    musl_parse = NULL,
    apple_parse = NULL
  )
  i <- 1L
  while (i <= length(argv)) {
    arg <- argv[[i]]
    if (arg == "--out" && i < length(argv)) {
      out$out_dir <- argv[[i + 1L]]
      i <- i + 2L
    } else if (arg == "--freeze") {
      out$freeze <- TRUE
      i <- i + 1L
    } else if (arg == "--musl-parse" && i < length(argv)) {
      out$musl_parse <- argv[[i + 1L]]
      i <- i + 2L
    } else if (arg == "--apple-parse" && i < length(argv)) {
      out$apple_parse <- argv[[i + 1L]]
      i <- i + 2L
    } else {
      stop("unknown argument: ", arg, call. = FALSE)
    }
  }
  out
}

cfg <- parse_args(commandArgs(trailingOnly = TRUE))
dir.create(cfg$out_dir, recursive = TRUE, showWarnings = FALSE)

for (pkg in c("pkgload", "digest", "ipaddress", "iptools")) {
  if (!requireNamespace(pkg, quietly = TRUE)) {
    stop("run.R requires R package: ", pkg, call. = FALSE)
  }
}

pkgload::load_all(".", quiet = TRUE, export_all = FALSE)
test_path <- function(...) file.path("tests", "testthat", ...)
source("tests/testthat/helper-dialects.R")
source("tests/testthat/helper-corpus.R")
source("data-raw/oracle-tools.R")

# --- Locate adapters ----------------------------------------------------------

bin_dir <- if (dir.exists("/opt/libcmp/bin")) "/opt/libcmp/bin" else NULL
adapter_dir <- if (dir.exists("/opt/libcmp/adapters")) {
  "/opt/libcmp/adapters"
} else {
  "dev/library-comparison/adapters"
}

resolve_bin <- function(name, build_fn) {
  if (!is.null(bin_dir)) {
    path <- file.path(bin_dir, name)
    if (file.exists(path)) return(path)
  }
  build_fn()
}

run_nul_pairs <- function(command, args, literals, n_fields, label) {
  payload <- unlist(lapply(literals, function(x) c(charToRaw(x), as.raw(0L))))
  infile <- tempfile(paste0(label, "-in-"))
  outfile <- tempfile(paste0(label, "-out-"))
  on.exit(unlink(c(infile, outfile)), add = TRUE)
  writeBin(payload, infile)

  status <- system2(command, args, stdin = infile, stdout = outfile, stderr = "")
  if (!identical(status, 0L)) {
    stop(label, " exited with status ", status, call. = FALSE)
  }
  raw_out <- readBin(outfile, "raw", n = file.size(outfile))
  fields <- split_nul(raw_out)
  expected <- n_fields * length(literals)
  if (length(fields) != expected) {
    stop(
      label, " returned ", length(fields), " fields for ",
      length(literals), " literals (expected ", expected, ")",
      call. = FALSE
    )
  }
  lapply(seq_len(n_fields), function(k) {
    fields[seq(k, length(fields), by = n_fields)]
  })
}

run_csv_probe <- function(command, args, inputs, label) {
  infile <- tempfile(paste0(label, "-in-"))
  outfile <- tempfile(paste0(label, "-out-"))
  on.exit(unlink(c(infile, outfile)), add = TRUE)
  writeLines(inputs, infile, useBytes = TRUE)

  status <- system2(command, args, stdin = infile, stdout = outfile, stderr = "")
  if (!identical(status, 0L)) {
    stop(label, " exited with status ", status, call. = FALSE)
  }
  utils::read.csv(
    outfile,
    colClasses = "character",
    na.strings = character(),
    check.names = FALSE
  )
}

normalize_raddr <- function(address) {
  out <- addr_expand(address)
  out <- sub("%.*$", "", out)
  out[is.na(address)] <- ""
  out
}

parse_r_peers <- function(literals) {
  # Isolate per-row errors per rurl measurement-traps rule 4.2.
  r_ip <- vapply(literals, function(x) {
    tryCatch({
      obj <- suppressWarnings(ipaddress::ip_address(x))
      val <- format(obj, exploded = TRUE)
      if (is.na(val)) "" else val
    }, error = function(e) "ERR")
  }, character(1L), USE.NAMES = FALSE)

  r_ipt <- vapply(literals, function(x) {
    tryCatch({
      cls <- suppressWarnings(iptools::ip_classify(x))
      if (is.na(cls)) return("")
      if (cls == "IPv4") {
        iptools::numeric_to_ip(iptools::ip_to_numeric(x))
      } else if (cls == "IPv6") {
        val <- suppressWarnings(iptools::expand_ipv6(x))
        if (is.na(val)) "" else val
      } else {
        ""
      }
    }, error = function(e) "ERR")
  }, character(1L), USE.NAMES = FALSE)

  list(r_ipaddress = r_ip, r_iptools = r_ipt)
}

parse_go_bin <- resolve_bin("parse-go", function() {
  b <- tempfile("parse-go-")
  st <- system2("go", c("build", "-o", b, file.path(adapter_dir, "parse-go.go")))
  if (!identical(st, 0L)) stop("go build parse-go failed", call. = FALSE)
  b
})

parse_rust_bin <- resolve_bin("parse-rust", function() {
  b <- tempfile("parse-rust-")
  st <- system2("rustc", c("-O", file.path(adapter_dir, "parse-rust.rs"), "-o", b))
  if (!identical(st, 0L)) stop("rustc parse-rust failed", call. = FALSE)
  b
})

classify_go_bin <- resolve_bin("classify-go", function() {
  b <- tempfile("classify-go-")
  st <- system2(
    "go", c("build", "-o", b, file.path(adapter_dir, "classify-go.go"))
  )
  if (!identical(st, 0L)) stop("go build classify-go failed", call. = FALSE)
  b
})

classify_rust_stable_bin <- resolve_bin("classify-rust-stable", function() {
  b <- tempfile("classify-rust-stable-")
  st <- system2(
    "rustc", c("-O", file.path(adapter_dir, "classify-rust.rs"), "-o", b)
  )
  if (!identical(st, 0L)) stop("rustc stable failed", call. = FALSE)
  b
})

classify_rust_nightly_bin <- resolve_bin("classify-rust-nightly", function() {
  b <- tempfile("classify-rust-nightly-")
  st <- system2(
    "rustc",
    c("+nightly", "-O", "--cfg", "nightly_ip",
      file.path(adapter_dir, "classify-rust.rs"), "-o", b)
  )
  if (!identical(st, 0L)) return(NULL)
  b
})

# ==============================================================================
# TRACK A1: Named parser divergence classes (minimal synthesized fixtures)
# ==============================================================================

parse_classes_spec <- data.frame(
  id = c(
    "canonical_v4",
    "octal_leading_zero",
    "octal_mid_octet",
    "non_octal_leading_zero",
    "hex_octet",
    "single_integer_v4",
    "short_two_part_v4",
    "trailing_dot_v4",
    "u32_overflow_wrap",
    "trailing_space_v4",
    "canonical_v6",
    "overwide_zero_hextet",
    "v6_dotted_tail_zero",
    "v6_link_local_scope_lift",
    "v6_zone_named",
    "v6_zone_numeric",
    "v6_zone_multi_percent",
    "v6_zone_empty",
    "v4_mapped_v6",
    "v4_with_zone"
  ),
  input = c(
    "127.0.0.1",
    "0177.0.0.1",
    "192.0.010.1",
    "192.0.048.1",
    "0x7f.0.0.1",
    "2130706433",
    "127.1",
    "1.2.3.",
    "4294967296",
    "127.0.0.1 ",
    "::1",
    "00001::",
    "::ffff:1.2.3.04",
    "fe80:abcd::1",
    "fe80::1%lo0",
    "fe80::1%1",
    "fe80::1%lo0%en0",
    "fe80::1%",
    "::ffff:127.0.0.1",
    "127.0.0.1%lo0"
  ),
  stringsAsFactors = FALSE
)

cls_lits <- parse_classes_spec$input

cls_raddr <- lapply(all_dialects, function(d) normalize_raddr(dialect_fn(d)(cls_lits)))
names(cls_raddr) <- paste0("raddr_", all_dialects)

cls_py <- run_nul_pairs(
  "python3", file.path(adapter_dir, "parse-python.py"), cls_lits, 2L, "cls-py"
)
cls_go <- run_nul_pairs(parse_go_bin, character(), cls_lits, 2L, "cls-go")
cls_rs <- run_nul_pairs(parse_rust_bin, character(), cls_lits, 2L, "cls-rs")
cls_r <- parse_r_peers(cls_lits)
cls_libc <- run_nul_pairs(
  "python3", file.path(adapter_dir, "parse-libc.py"), cls_lits, 4L, "cls-libc"
)

parse_classes <- data.frame(
  id = parse_classes_spec$id,
  input = escape_control(cls_lits),
  raddr_strict = cls_raddr$raddr_strict,
  raddr_whatwg = cls_raddr$raddr_whatwg,
  raddr_pton = cls_raddr$raddr_pton,
  raddr_aton = cls_raddr$raddr_aton,
  raddr_getaddrinfo = cls_raddr$raddr_getaddrinfo,
  raddr_curl = cls_raddr$raddr_curl,
  raddr_pton_glibc = cls_raddr$raddr_pton_glibc,
  raddr_aton_glibc = cls_raddr$raddr_aton_glibc,
  raddr_getaddrinfo_glibc = cls_raddr$raddr_getaddrinfo_glibc,
  raddr_pton_musl = cls_raddr$raddr_pton_musl,
  raddr_aton_musl = cls_raddr$raddr_aton_musl,
  raddr_getaddrinfo_musl = cls_raddr$raddr_getaddrinfo_musl,
  python = cls_py[[1L]],
  python_zone = escape_control(cls_py[[2L]]),
  go = cls_go[[1L]],
  go_zone = escape_control(cls_go[[2L]]),
  rust = cls_rs[[1L]],
  r_ipaddress = cls_r$r_ipaddress,
  r_iptools = cls_r$r_iptools,
  libc_pton = cls_libc[[1L]],
  libc_aton = cls_libc[[2L]],
  libc_gai = cls_libc[[3L]],
  libc_gai_zone = escape_control(cls_libc[[4L]]),
  stringsAsFactors = FALSE
)

if (!is.null(cfg$musl_parse) && file.exists(cfg$musl_parse)) {
  musl_df <- utils::read.csv(
    cfg$musl_parse, colClasses = "character", na.strings = character(),
    check.names = FALSE
  )
  parse_classes$musl_pton <- musl_df$pton
  parse_classes$musl_aton <- musl_df$aton
  parse_classes$musl_gai <- musl_df$gai
  parse_classes$musl_gai_zone <- musl_df$gai_zone
}

if (!is.null(cfg$apple_parse) && file.exists(cfg$apple_parse)) {
  apple_df <- utils::read.csv(
    cfg$apple_parse, colClasses = "character", na.strings = character(),
    check.names = FALSE
  )
  parse_classes$apple_pton <- apple_df$pton
  parse_classes$apple_aton <- apple_df$aton
  parse_classes$apple_gai <- apple_df$gai
  parse_classes$apple_gai_zone <- apple_df$gai_zone
}

utils::write.csv(
  parse_classes,
  file.path(cfg$out_dir, "parse-classes.csv"),
  row.names = FALSE,
  na = ""
)

# ==============================================================================
# TRACK A2: Full 2,063-literal parser corpus
# ==============================================================================

literal_all <- corpus_literals()
literals <- unique(literal_all[!is.na(literal_all)])
parse_corpus_sha <- digest::digest(
  unlist(lapply(literals, function(x) c(charToRaw(x), as.raw(0L)))),
  algo = "sha256",
  serialize = FALSE
)

# The Linux dialects are left out of the corpus triage: `pton_*` would add
# itself to every "other_dialect" label without saying anything new.
raddr_corpus <- lapply(
  core_dialects,
  function(d) normalize_raddr(dialect_fn(d)(literals))
)
names(raddr_corpus) <- core_dialects

py_c <- run_nul_pairs(
  "python3", file.path(adapter_dir, "parse-python.py"), literals, 2L, "c-py"
)
go_c <- run_nul_pairs(parse_go_bin, character(), literals, 2L, "c-go")
rs_c <- run_nul_pairs(parse_rust_bin, character(), literals, 2L, "c-rs")
r_c <- parse_r_peers(literals)

zone_free <- !grepl("%", literals, fixed = TRUE)
canonical_ok <- (raddr_corpus$strict == rs_c[[1L]]) &
  (!zone_free | raddr_corpus$strict == py_c[[1L]]) &
  (!zone_free | raddr_corpus$strict == go_c[[1L]])

if (!all(canonical_ok)) {
  bad <- literals[!canonical_ok]
  stop(
    "untriaged canonical divergence on ", length(bad), " rows: ",
    toString(utils::head(escape_control(bad), 10L)),
    call. = FALSE
  )
}

triage_peer <- function(peer) {
  strict <- raddr_corpus$strict
  acc_p <- nzchar(peer)
  acc_s <- nzchar(strict)
  out <- rep("strict_agreement", length(peer))
  out[acc_s & !acc_p] <- "rejects_paper_address"
  out[!acc_s & acc_p] <- "non_paper_reading"
  out[acc_s & acc_p & peer != strict] <- "different_address"

  non_paper <- which(out == "non_paper_reading")
  if (length(non_paper)) {
    out[non_paper] <- vapply(non_paper, function(i) {
      hits <- core_dialects[
        vapply(raddr_corpus, function(x) peer[[i]] == x[[i]], logical(1L))
      ]
      hits <- setdiff(hits, "strict")
      if (length(hits)) {
        paste0("other_dialect:", paste(hits, collapse = "+"))
      } else {
        "peer_only_reading"
      }
    }, character(1L))
  }
  has_zone <- grepl("%", literals, fixed = TRUE)
  out[has_zone & acc_p & peer == raddr_corpus$pton] <- "zone_discarded"
  out[grepl("%.*%", literals) & acc_p] <- "zone_truncated_at_first_percent"
  out
}

ipaddr_triage <- triage_peer(r_c$r_ipaddress)
iptools_triage <- triage_peer(r_c$r_iptools)

summarise_triage <- function(peer_name, tr) {
  tbl <- sort(table(tr), decreasing = TRUE)
  data.frame(
    peer = peer_name,
    category = names(tbl),
    count = as.integer(tbl),
    example = vapply(names(tbl), function(cat_name) {
      escape_control(literals[which(tr == cat_name)[[1L]]])
    }, character(1L)),
    stringsAsFactors = FALSE
  )
}

parse_corpus_summary <- rbind(
  data.frame(
    peer = c("raddr_strict", "python", "go", "rust"),
    category = c("accepted", "accepted", "accepted", "accepted"),
    count = c(
      sum(nzchar(raddr_corpus$strict)),
      sum(nzchar(py_c[[1L]])),
      sum(nzchar(go_c[[1L]])),
      sum(nzchar(rs_c[[1L]]))
    ),
    example = c("127.0.0.1", "fe80::1%lo0", "fe80::1%lo0%en0", "127.0.0.1"),
    stringsAsFactors = FALSE
  ),
  data.frame(
    peer = c("raddr_strict", "python", "go", "rust"),
    category = c("accepted_zoned", "accepted_zoned", "accepted_zoned", "accepted_zoned"),
    count = c(
      0L,
      sum(nzchar(py_c[[2L]])),
      sum(nzchar(go_c[[2L]])),
      0L
    ),
    example = c("", "fe80::1%lo0", "fe80::1%lo0%en0", ""),
    stringsAsFactors = FALSE
  ),
  summarise_triage("r_ipaddress", ipaddr_triage),
  summarise_triage("r_iptools", iptools_triage)
)

utils::write.csv(
  parse_corpus_summary,
  file.path(cfg$out_dir, "parse-corpus-summary.csv"),
  row.names = FALSE,
  na = ""
)

# ==============================================================================
# TRACK B: Live IANA classification fidelity across all peers
# ==============================================================================

# Representative canonical addresses covering every IANA IPv4 & IPv6
# special-purpose row, every longest-prefix-match carve-out, every IANA N/A
# row, IPv4-mapped IPv6 variants, deprecated site-local, multicast scopes,
# and global unicast controls.
classify_spec <- data.frame(
  id = c(
    # IPv4 special-purpose + carve-outs + controls
    "v4_this_host",
    "v4_this_network",
    "v4_private_10",
    "v4_cgnat_shared",
    "v4_loopback",
    "v4_link_local",
    "v4_private_172",
    "v4_ietf_protocol",
    "v4_ipv4_service_continuity",
    "v4_pcp_anycast",
    "v4_nat_traversal_anycast",
    "v4_dummy_v4_170",
    "v4_direct_delegation_as112",
    "v4_amt",
    "v4_as112_v4",
    "v4_test_net_1",
    "v4_private_192_168",
    "v4_benchmarking",
    "v4_test_net_2",
    "v4_test_net_3",
    "v4_multicast_link_local",
    "v4_multicast_admin",
    "v4_reserved_future",
    "v4_limited_broadcast",
    "v4_global_control",
    # IPv6 special-purpose + carve-outs + controls
    "v6_unspecified",
    "v6_loopback",
    "v6_v4_mapped_loopback",
    "v6_v4_mapped_private",
    "v6_v4_mapped_cgnat",
    "v6_v4_mapped_unspec",
    "v6_v4_mapped_global",
    "v6_nat64_well_known",
    "v6_nat64_local_use",
    "v6_discard_only",
    "v6_ietf_protocol",
    "v6_teredo",
    "v6_pcp_anycast",
    "v6_nat_traversal_anycast",
    "v6_benchmarking",
    "v6_amt",
    "v6_as112_v6",
    "v6_orchid_v2",
    "v6_drone_remote_id",
    "v6_documentation_db8",
    "v6_6to4",
    "v6_documentation_3fff",
    "v6_srv6_sid",
    "v6_unique_local",
    "v6_link_local",
    "v6_site_local_deprecated",
    "v6_multicast_interface",
    "v6_multicast_link",
    "v6_multicast_site",
    "v6_multicast_organization",
    "v6_multicast_global",
    "v6_global_control"
  ),
  address = c(
    "0.0.0.0",
    "0.0.0.1",
    "10.0.0.1",
    "100.64.0.1",
    "127.0.0.1",
    "169.254.1.1",
    "172.16.0.1",
    "192.0.0.1",
    "192.0.0.8",
    "192.0.0.9",
    "192.0.0.10",
    "192.0.0.170",
    "192.31.196.1",
    "192.52.193.1",
    "192.175.48.1",
    "192.0.2.1",
    "192.168.1.1",
    "198.18.0.1",
    "198.51.100.1",
    "203.0.113.1",
    "224.0.0.1",
    "239.0.0.1",
    "240.0.0.1",
    "255.255.255.255",
    "8.8.8.8",
    "::",
    "::1",
    "::ffff:127.0.0.1",
    "::ffff:10.0.0.1",
    "::ffff:100.64.0.1",
    "::ffff:0.0.0.0",
    "::ffff:8.8.8.8",
    "64:ff9b::192.0.2.33",
    "64:ff9b:1::1",
    "100::1",
    "2001::1",
    "2001:0:4136:e378:8000:63bf:3fff:fdd2",
    "2001:1::1",
    "2001:1::2",
    "2001:2::1",
    "2001:3::1",
    "2001:4:112::1",
    "2001:20::1",
    "2001:30::1",
    "2001:db8::1",
    "2002:0808:0808::1",
    "3fff::1",
    "5f00::1",
    "fc00::1",
    "fe80::1",
    "fec0::1",
    "ff01::1",
    "ff02::1",
    "ff05::1",
    "ff08::1",
    "ff0e::1",
    "2606:4700:4700::1111"
  ),
  stringsAsFactors = FALSE
)

cls_addrs <- classify_spec$address
classify_corpus_sha <- digest::digest(
  paste(cls_addrs, collapse = "\n"),
  algo = "sha256",
  serialize = FALSE
)

# raddr classification
ra_addr <- addr_strict(cls_addrs)
ra_cls <- addr_classify(ra_addr)
ra_df <- as.data.frame(ra_cls)
ra_gr <- addr_global_reachability(ra_cls)
ra_mc <- addr_multicast(ra_addr)
fmt_lgl <- function(x) ifelse(is.na(x), "NA", ifelse(x, "TRUE", "FALSE"))
fmt_na <- function(x) ifelse(is.na(x), "NA", as.character(x))

# R ipaddress classification
rip <- ipaddress::ip_address(cls_addrs)
rip_df <- data.frame(
  rip_is_private = fmt_lgl(ipaddress::is_private(rip)),
  rip_is_global = fmt_lgl(ipaddress::is_global(rip)),
  rip_is_loopback = fmt_lgl(ipaddress::is_loopback(rip)),
  rip_is_link_local = fmt_lgl(ipaddress::is_link_local(rip)),
  rip_is_multicast = fmt_lgl(ipaddress::is_multicast(rip)),
  rip_is_reserved = fmt_lgl(ipaddress::is_reserved(rip)),
  rip_is_unspecified = fmt_lgl(ipaddress::is_unspecified(rip)),
  rip_is_site_local = fmt_lgl(ipaddress::is_site_local(rip)),
  rip_is_ipv4_mapped = fmt_lgl(ipaddress::is_ipv4_mapped(rip)),
  rip_is_6to4 = fmt_lgl(ipaddress::is_6to4(rip)),
  rip_is_teredo = fmt_lgl(ipaddress::is_teredo(rip)),
  stringsAsFactors = FALSE
)

py_cls <- run_csv_probe(
  "python3", file.path(adapter_dir, "classify-python.py"), cls_addrs, "cls-py"
)
go_cls <- run_csv_probe(classify_go_bin, character(), cls_addrs, "cls-go")
rs_stable_cls <- run_csv_probe(
  classify_rust_stable_bin, character(), cls_addrs, "cls-rs-stable"
)

classify_iana <- cbind(
  classify_spec,
  data.frame(
    raddr_family = addr_family(ra_addr),
    raddr_category = addr_category(ra_cls),
    raddr_iana_block = ifelse(is.na(ra_df$block), "", ra_df$block),
    raddr_iana_globally_reachable = fmt_lgl(ra_df$globally_reachable),
    raddr_global_reachability = fmt_lgl(ra_gr),
    raddr_multicast_scope = fmt_na(ra_mc$scope),
    raddr_multicast_scope_name = fmt_na(ra_mc$scope_name),
    raddr_multicast_flags = fmt_na(ra_mc$flags),
    stringsAsFactors = FALSE
  ),
  rip_df,
  py_cls[, setdiff(names(py_cls), "address"), drop = FALSE],
  go_cls[, setdiff(names(go_cls), "address"), drop = FALSE],
  rs_stable_cls[, setdiff(names(rs_stable_cls), "address"), drop = FALSE]
)

if (!is.null(classify_rust_nightly_bin)) {
  rs_nightly_cls <- run_csv_probe(
    classify_rust_nightly_bin, character(), cls_addrs, "cls-rs-nightly"
  )
  classify_iana <- cbind(
    classify_iana,
    rs_nightly_cls[, setdiff(names(rs_nightly_cls), "address"), drop = FALSE]
  )
}

utils::write.csv(
  classify_iana,
  file.path(cfg$out_dir, "classify-iana.csv"),
  row.names = FALSE,
  na = ""
)

# ==============================================================================
# Version & provenance manifest
# ==============================================================================

cmd_line <- function(cmd, args) {
  out <- tryCatch(
    suppressWarnings(system2(cmd, args, stdout = TRUE, stderr = TRUE)),
    error = function(e) character()
  )
  if (length(out)) trimws(out[[1L]]) else "unavailable"
}

versions <- data.frame(
  component = c(
    "os",
    "arch",
    "R",
    "raddr",
    "raddr_registry_snapshot",
    "r_ipaddress",
    "r_iptools",
    "python",
    "go",
    "rust_stable",
    "rust_nightly",
    "curl",
    "glibc",
    "parse_corpus_rows",
    "parse_corpus_sha256",
    "classify_corpus_rows",
    "classify_corpus_sha256"
  ),
  version = c(
    paste(Sys.info()[["sysname"]], Sys.info()[["release"]]),
    Sys.info()[["machine"]],
    as.character(getRversion()),
    as.character(utils::packageVersion("raddr")),
    addr_registry_snapshot(),
    as.character(utils::packageVersion("ipaddress")),
    as.character(utils::packageVersion("iptools")),
    cmd_line("python3", "--version"),
    cmd_line("go", "version"),
    cmd_line("rustc", "--version"),
    cmd_line("rustc", c("+nightly", "--version")),
    cmd_line("curl", "--version"),
    cmd_line("ldd", "--version"),
    as.character(length(literals)),
    parse_corpus_sha,
    as.character(length(cls_addrs)),
    classify_corpus_sha
  ),
  stringsAsFactors = FALSE
)

utils::write.csv(
  versions,
  file.path(cfg$out_dir, "versions.csv"),
  row.names = FALSE,
  na = ""
)

# ==============================================================================
# Freeze or verify against committed fixtures
# ==============================================================================

fix_dir <- "tests/testthat/fixtures/library-comparison"
frozen_files <- c(
  "parse-classes.csv",
  "parse-corpus-summary.csv",
  "classify-iana.csv",
  "versions.csv"
)

if (cfg$freeze) {
  dir.create(fix_dir, recursive = TRUE, showWarnings = FALSE)
  for (f in frozen_files) {
    file.copy(file.path(cfg$out_dir, f), file.path(fix_dir, f), overwrite = TRUE)
  }
  cat("FROZEN: wrote", length(frozen_files), "files to", fix_dir, "\n")
} else if (dir.exists(fix_dir)) {
  drift <- character()
  for (f in c("parse-classes.csv", "parse-corpus-summary.csv", "classify-iana.csv")) {
    ref_path <- file.path(fix_dir, f)
    new_path <- file.path(cfg$out_dir, f)
    if (!file.exists(ref_path)) {
      drift <- c(drift, paste0(f, ": missing committed fixture"))
      next
    }
    ref_df <- utils::read.csv(
      ref_path, colClasses = "character", na.strings = character(),
      check.names = FALSE
    )
    new_df <- utils::read.csv(
      new_path, colClasses = "character", na.strings = character(),
      check.names = FALSE
    )
    opt_cols <- c(
      "musl_pton", "musl_aton", "musl_gai", "musl_gai_zone",
      "apple_pton", "apple_aton", "apple_gai", "apple_gai_zone"
    )
    req_cols <- setdiff(names(ref_df), opt_cols)
    missing_req <- setdiff(req_cols, names(new_df))
    if (length(missing_req)) {
      drift <- c(
        drift,
        paste0(f, ": missing required columns: ", paste(missing_req, collapse = ", "))
      )
      next
    }
    skipped_opt <- setdiff(intersect(names(ref_df), opt_cols), names(new_df))
    if (length(skipped_opt)) {
      cat("NOTE:", f, "skipped optional columns:", paste(skipped_opt, collapse = ", "), "\n")
    }
    shared_cols <- intersect(names(ref_df), names(new_df))
    if (!identical(ref_df[, shared_cols, drop = FALSE],
                   new_df[, shared_cols, drop = FALSE])) {
      drift <- c(drift, paste0(f, ": live answers differ from committed fixture"))
    }
  }
  if (length(drift)) {
    cat("DRIFT DETECTED:\n")
    for (d in drift) cat("  -", d, "\n")
    quit(status = 1L)
  }
  cat("VERIFIED: all live tables match committed fixtures in", fix_dir, "\n")
}

cat("\n--- Summary ---\n")
cat("Parse classes:", nrow(parse_classes), "rows\n")
cat("Parse corpus :", length(literals), "unique literals (sha256:",
    substr(parse_corpus_sha, 1L, 12L), "...)\n")
cat("Canonical zone-free divergences (raddr strict vs Python/Go/Rust): 0\n")
cat("Classify IANA:", nrow(classify_iana), "addresses (sha256:",
    substr(classify_corpus_sha, 1L, 12L), "...)\n")
cat("Output dir   :", cfg$out_dir, "\n")
