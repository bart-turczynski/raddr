# Shared by data-raw/build-registry.R, which vendors the IANA registries, and
# data-raw/check-registry-upstream.R, which reports when IANA has changed one.
# See docs/architecture.md section 7.
#
# The sources, the CSV parsers, the table builders, the download with its checks
# and the editorial-date lookups. Source it from the package root, before or
# after pkgload::load_all(): parse_blocks() and check_category_coverage() use
# raddr's internals when they are called, not when they are defined. Sourcing
# this file fetches nothing and writes nothing.

# --- configuration ----------------------------------------------------------

# Each source names THREE endpoints. The CSV is the data; the `xml` is the same
# registry as IANA's XML, fetched only for its editorial `<updated>` date and
# then discarded (see `xml_last_updated()` below); the `page` is the registry
# for a human reader, named in inst/COPYRIGHTS and never fetched.
#
# The URLs are written out per source rather than derived from the CSV URL,
# because there is no rule to derive them by: the special-purpose exports are
# `-1.csv` against an XML with no suffix, the IPv4 address-space export has no
# suffix at all, the IPv6 one is back to `-1.csv`, and the key named
# `iana-ipv4-address-space` lives under a path segment spelled
# `ipv4-address-space`. A `sub()` clever enough to cover all four would be
# wrong the first time IANA adds a fifth.
sources <- list(
  v4 = list(
    name = "iana-ipv4-special-registry",
    url = paste0(
      "https://www.iana.org/assignments/iana-ipv4-special-registry/",
      "iana-ipv4-special-registry-1.csv"
    ),
    xml = paste0(
      "https://www.iana.org/assignments/iana-ipv4-special-registry/",
      "iana-ipv4-special-registry.xml"
    ),
    page = paste0(
      "https://www.iana.org/assignments/iana-ipv4-special-registry/",
      "iana-ipv4-special-registry.xhtml"
    ),
    path = "inst/extdata/iana-ipv4-special-registry.csv"
  ),
  v6 = list(
    name = "iana-ipv6-special-registry",
    url = paste0(
      "https://www.iana.org/assignments/iana-ipv6-special-registry/",
      "iana-ipv6-special-registry-1.csv"
    ),
    xml = paste0(
      "https://www.iana.org/assignments/iana-ipv6-special-registry/",
      "iana-ipv6-special-registry.xml"
    ),
    page = paste0(
      "https://www.iana.org/assignments/iana-ipv6-special-registry/",
      "iana-ipv6-special-registry.xhtml"
    ),
    path = "inst/extdata/iana-ipv6-special-registry.csv"
  ),
  # The address-space pair. Note the v6 endpoint: `ipv6-address-space.csv`
  # 404s and serves a 4216-byte HTML error body with a 200-shaped filename, so
  # the real export is `-1.csv`. Fetching the wrong one yields a file that
  # read.csv parses without complaint into garbage columns.
  v4_space = list(
    name = "iana-ipv4-address-space",
    url = paste0(
      "https://www.iana.org/assignments/ipv4-address-space/",
      "ipv4-address-space.csv"
    ),
    xml = paste0(
      "https://www.iana.org/assignments/ipv4-address-space/",
      "ipv4-address-space.xml"
    ),
    page = paste0(
      "https://www.iana.org/assignments/ipv4-address-space/",
      "ipv4-address-space.xhtml"
    ),
    path = "inst/extdata/iana-ipv4-address-space.csv"
  ),
  v6_space = list(
    name = "iana-ipv6-address-space",
    url = paste0(
      "https://www.iana.org/assignments/ipv6-address-space/",
      "ipv6-address-space-1.csv"
    ),
    xml = paste0(
      "https://www.iana.org/assignments/ipv6-address-space/",
      "ipv6-address-space.xml"
    ),
    page = paste0(
      "https://www.iana.org/assignments/ipv6-address-space/",
      "ipv6-address-space.xhtml"
    ),
    path = "inst/extdata/iana-ipv6-address-space.csv"
  )
)

special_keys <- c("v4", "v6")
space_keys <- c("v4_space", "v6_space")
all_keys <- c(special_keys, space_keys)

sysdata_path <- "R/sysdata.rda"

# --- reading the upstream bytes ---------------------------------------------

# A row's Address Block may carry a footnote marker, and one v4 row names two
# prefixes in a single field. Both are upstream formatting, not data, so they
# are normalized here rather than in the package.
strip_footnotes <- function(x) {
  trimws(gsub("\\[[0-9]+\\]", "", x))
}

footnote_markers <- function(...) {
  found <- unlist(regmatches(c(...), gregexpr("\\[[0-9]+\\]", c(...))))
  paste(unique(found), collapse = " ")
}

# IANA writes True / False, "N/A" where the answer depends on something the
# table cannot express, and leaves the row blank when the block is deprecated.
# The last two are NOT False. Collapsing them would assert, of Teredo and 6to4,
# a reachability answer that IANA explicitly declined to give -- which is the
# very case the transition overlay exists to handle.
parse_flag <- function(x, column) {
  v <- strip_footnotes(x)
  out <- rep(NA, length(v))
  out[v == "True"] <- TRUE
  out[v == "False"] <- FALSE
  unknown <- !(v %in% c("True", "False", "N/A", ""))
  if (any(unknown)) {
    stop(
      "unexpected value in column ", column, ": ",
      toString(unique(v[unknown])),
      call. = FALSE
    )
  }
  out
}

# Upstream fields can wrap across lines. The RFC field did, for rows citing
# more than one document, until the 2026 editions put `; ` between citations.
squish <- function(x) {
  trimws(gsub("[[:space:]]+", " ", x))
}

blank_to_na <- function(x) {
  x[x == "" | x == "N/A"] <- NA_character_
  x
}

read_registry <- function(path, space) {
  raw <- utils::read.csv(
    path,
    colClasses = "character",
    check.names = FALSE,
    encoding = "UTF-8"
  )

  expected <- c(
    "Address Block", "Name", "RFC", "Allocation Date", "Termination Date",
    "Source", "Destination", "Forwardable", "Globally Reachable",
    "Reserved-by-Protocol"
  )
  if (!identical(names(raw), expected)) {
    stop(
      "unexpected columns in ", path, ": ",
      toString(names(raw)),
      call. = FALSE
    )
  }

  rows <- lapply(seq_len(nrow(raw)), function(i) {
    r <- raw[i, ]
    # One registry row, possibly several prefixes: "192.0.0.170/32,
    # 192.0.0.171/32". Split, or longest-prefix match never matches either.
    blocks <- strsplit(strip_footnotes(r[["Address Block"]]), ",", fixed = TRUE)
    blocks <- trimws(blocks[[1]])
    blocks <- blocks[nzchar(blocks)]

    data.frame(
      block = blocks,
      space = space,
      name = squish(r[["Name"]]),
      rfc = squish(r[["RFC"]]),
      allocation_date = blank_to_na(r[["Allocation Date"]]),
      termination_date = blank_to_na(r[["Termination Date"]]),
      source = parse_flag(r[["Source"]], "Source"),
      destination = parse_flag(r[["Destination"]], "Destination"),
      forwardable = parse_flag(r[["Forwardable"]], "Forwardable"),
      globally_reachable = parse_flag(
        r[["Globally Reachable"]], "Globally Reachable"
      ),
      reserved_by_protocol = parse_flag(
        r[["Reserved-by-Protocol"]], "Reserved-by-Protocol"
      ),
      # Which caveats the row carries. The footnote TEXT is not in the CSV --
      # it lives on the registry page -- so raddr records that a caveat exists
      # and does not invent its wording.
      footnotes = footnote_markers(
        r[["Address Block"]], r[["Source"]], r[["Destination"]],
        r[["Forwardable"]], r[["Globally Reachable"]],
        r[["Reserved-by-Protocol"]]
      ),
      stringsAsFactors = FALSE
    )
  })

  do.call(rbind, rows)
}

# --- the address-space pair -------------------------------------------------

# These two registries answer a different question from the special-purpose
# pair, and their columns say so: there are no policy logicals to read. They
# are carried in a SEPARATE table with a separate stamp rather than rbind-ed
# into the block table, because a single table would have to fill five columns
# IANA never wrote (section 5.3.4's rule, applied to data rather than to the
# level map).

# The IPv4 registry writes its prefixes as "000/8" ... "255/8". That is not
# CIDR and must not be handed to a parser as though it were: raddr's strict
# dialect rejects "000" as a leading-zero octet -- correctly, that being the
# ambiguity behind the whole `inet_aton` CVE class -- so the octet is read as a
# number and the block rebuilt in canonical form.
v4_space_blocks <- function(prefix) {
  if (!all(grepl("^[0-9]{3}/8$", prefix))) {
    stop(
      "unexpected IPv4 address-space prefix format: ",
      toString(unique(prefix[!grepl("^[0-9]{3}/8$", prefix)])),
      call. = FALSE
    )
  }
  octet <- as.integer(substr(prefix, 1L, 3L))
  if (any(octet > 255L)) {
    stop(
      "IPv4 address-space octet out of range: ",
      toString(unique(octet[octet > 255L])),
      call. = FALSE
    )
  }
  sprintf("%d.0.0.0/8", octet)
}

read_address_space_v4 <- function(path) {
  raw <- utils::read.csv(
    path,
    colClasses = "character",
    check.names = FALSE,
    encoding = "UTF-8"
  )

  # The header literally reads "Status [1]" -- the footnote marker is part of
  # the column name upstream, so matching on "Status" silently finds nothing.
  expected <- c(
    "Prefix", "Designation", "Date", "WHOIS", "RDAP", "Status [1]", "Note"
  )
  if (!identical(names(raw), expected)) {
    stop(
      "unexpected columns in ", path, ": ",
      toString(names(raw)),
      call. = FALSE
    )
  }

  # WHOIS and RDAP are dropped. Neither column answers a question raddr is
  # asked, and the vendored bytes keep both verbatim -- only the parsed table
  # omits them. RDAP was also corrupted by the CSV export itself until 2026: on
  # every ARIN and AFRINIC row it held two URLs run together with no separator.
  # They are now split by a newline. The lesson generalizes: do not assume
  # per-column fidelity from an IANA CSV export.
  out <- data.frame(
    block = v4_space_blocks(raw$Prefix),
    space = "v4",
    name = squish(raw$Designation),
    # This registry has no reference column at all. The RFCs behind its rows
    # live in the numeric footnotes ([14] sources multicast to RFC 5771, [17]
    # sources 240/4 to RFC 1112), and footnote TEXT is not in the CSV -- so
    # `rfc` is honestly unknown here rather than transcribed from memory.
    rfc = NA_character_,
    status = strip_footnotes(raw[["Status [1]"]]),
    date = blank_to_na(raw$Date),
    notes = NA_character_,
    footnotes = vapply(
      raw$Note, footnote_markers, character(1), USE.NAMES = FALSE
    ),
    stringsAsFactors = FALSE
  )

  if (nrow(out) != 256L) {
    stop("expected 256 IPv4 /8 rows, got ", nrow(out), call. = FALSE)
  }
  if (anyDuplicated(out$block)) {
    stop("duplicate IPv4 address-space prefix", call. = FALSE)
  }
  unexpected <- setdiff(out$status, c("ALLOCATED", "LEGACY", "RESERVED"))
  if (length(unexpected)) {
    stop(
      "unexpected IPv4 address-space status: ",
      toString(unexpected),
      call. = FALSE
    )
  }
  out
}

read_address_space_v6 <- function(path) {
  raw <- utils::read.csv(
    path,
    colClasses = "character",
    check.names = FALSE,
    encoding = "UTF-8"
  )

  expected <- c("IPv6 Prefix", "Allocation", "Reference", "Notes")
  if (!identical(names(raw), expected)) {
    stop(
      "unexpected columns in ", path, ": ",
      toString(names(raw)),
      call. = FALSE
    )
  }

  # Upstream spells these compressed -- "::/8", "100::/8", "200::/7",
  # "e000::/4", "fe00::/9" -- never zero-padded. They go to the parser as
  # written; raddr's own strict dialect is what validates them.
  data.frame(
    block = trimws(raw[["IPv6 Prefix"]]),
    space = "v6",
    name = squish(raw$Allocation),
    rfc = squish(raw$Reference),
    # No status column here: this registry states allocation, not lifecycle.
    status = NA_character_,
    date = NA_character_,
    # Free prose, and the only place the deprecations are recorded: 200::/7 is
    # "Deprecated as of December 2004 [RFC 4048]" and fec0::/10 is the retired
    # site-local prefix. Dropping it would lose facts nothing else carries.
    notes = squish(raw$Notes),
    footnotes = "",
    stringsAsFactors = FALSE
  )
}

# --- turning the block text into bits ---------------------------------------

# Parsed with raddr's own strict dialect, so the vendored data is validated by
# the engine that will later be asked about it. A registry block that raddr
# cannot parse is a build failure, not a silently dropped row.
parse_blocks <- function(tbl) {
  split_at <- regexpr("/", tbl$block, fixed = TRUE)
  if (any(split_at < 0L)) {
    stop(
      "block with no prefix length: ",
      toString(tbl$block[split_at < 0L]),
      call. = FALSE
    )
  }
  base_text <- substr(tbl$block, 1L, split_at - 1L)
  prefix_len <- as.integer(substring(tbl$block, split_at + 1L))

  addr <- addr_strict(base_text)
  if (anyNA(addr_family(addr))) {
    stop(
      "unparseable registry block: ",
      toString(tbl$block[is.na(addr_family(addr))]),
      call. = FALSE
    )
  }

  width <- ifelse(tbl$space == "v4", 32L, 128L)
  if (any(prefix_len < 0L | prefix_len > width)) {
    stop(
      "prefix length out of range: ",
      toString(tbl$block[prefix_len < 0L | prefix_len > width]),
      call. = FALSE
    )
  }

  words <- lapply(c("w1", "w2", "w3", "w4"), function(f) {
    vctrs::field(addr, f)
  })
  names(words) <- c("w1", "w2", "w3", "w4")

  # The v4 blocks live in w4 alone (section 5.1), so a v4 prefix length counts
  # from bit 0 of w4 while a v6 one counts from bit 0 of w1.
  offset <- ifelse(tbl$space == "v4", 96L, 0L)
  for (k in 1:4) {
    keep <- pmin(pmax(prefix_len + offset - 32L * (k - 1L), 0L), 32L)
    masked <- word_mask(words[[k]], keep)
    if (!identical(masked, words[[k]])) {
      bad <- which(masked != words[[k]] | xor(is.na(masked), is.na(words[[k]])))
      stop(
        "block has bits set below its prefix: ",
        toString(tbl$block[bad]),
        call. = FALSE
      )
    }
    tbl[[names(words)[k]]] <- words[[k]]
  }

  tbl$prefix_len <- prefix_len
  tbl
}

# A word is raw bits -- NA_integer_ is the pattern 0x80000000 (section 5.1.1),
# so it is widened to an unsigned proxy rather than propagated. Not hypothetical
# in the vendored data: `2620:4f:8000::/48` (AS112 direct delegation) and
# `8000::/3` (IPv6 address space) both have exactly this word.
as_unsigned_word <- function(w) {
  u <- as.numeric(w)
  u[is.na(w)] <- 2147483648
  u[!is.na(w) & w < 0] <- u[!is.na(w) & w < 0] + 4294967296
  u
}

# Keep the top `keep` bits of a 32-bit word, zero the rest. Arithmetic rather
# than bitwShiftL: R integers are signed and shifting past 2^31 returns NA.
word_mask <- function(w, keep) {
  u <- as_unsigned_word(w)

  drop <- 32L - keep
  masked <- (u %/% 2^drop) * 2^drop
  masked[drop >= 32L] <- 0

  # Fold back into raw signed bits. Indexed rather than ifelse()d: ifelse
  # evaluates both branches over the whole vector, and the unused branch
  # overflows to NA with a warning -- noise that would hide a real NA.
  high <- masked >= 2147483648
  masked[high] <- masked[high] - 4294967296

  # 0x80000000 is R's NA_integer_ bit pattern, and section 5.1.1's whole point
  # is that raddr stores it as that pattern rather than losing the address.
  # It is not hypothetical here: `2620:4f:8000::/48`, the AS112 direct
  # delegation prefix, has exactly this word. Assigned rather than coerced,
  # because as.integer(-2147483648) is an out-of-range NA plus a warning.
  out <- rep(NA_integer_, length(masked))
  representable <- masked != -2147483648
  out[representable] <- as.integer(masked[representable])
  out
}

build_blocks <- function(paths) {
  tbl <- rbind(
    parse_blocks(read_registry(paths$v4, "v4")),
    parse_blocks(read_registry(paths$v6, "v6"))
  )
  tbl <- tbl[c(
    "block", "space", "w1", "w2", "w3", "w4", "prefix_len",
    "name", "rfc", "allocation_date", "termination_date",
    "source", "destination", "forwardable", "globally_reachable",
    "reserved_by_protocol", "footnotes"
  )]
  rownames(tbl) <- NULL
  tbl
}

# The whole justification for vendoring these two is that each is an EXACT
# partition of its address space. If that fails, "no special-purpose block
# matched" stops meaning `global` and starts meaning "unknown", so the property
# is asserted at build time rather than believed.
check_v4_partition <- function(tbl) {
  octet <- as.integer(sub("[.].*$", "", tbl$block))
  if (!identical(sort(octet), 0:255) || !all(tbl$prefix_len == 8L)) {
    stop("IPv4 address space is not an exact partition into 256 /8s",
      call. = FALSE
    )
  }
  invisible(TRUE)
}

check_v6_partition <- function(tbl) {
  # Every row is /10 or shorter, so a block is fully determined by its first
  # hextet and the tiling can be checked exactly in 16-bit space -- no 128-bit
  # arithmetic, no floating point near 2^128.
  if (any(tbl$prefix_len > 16L)) {
    stop(
      "IPv6 address-space row longer than /16; generalize the partition check",
      call. = FALSE
    )
  }
  start <- as_unsigned_word(tbl$w1) %/% 65536
  size <- 2^(16L - tbl$prefix_len)

  ord <- order(start)
  start <- start[ord]
  size <- size[ord]

  if (start[1] != 0) {
    stop("IPv6 address space does not start at ::", call. = FALSE)
  }
  ends <- start + size
  if (!identical(ends[-length(ends)], start[-1])) {
    stop("IPv6 address space has a gap or an overlap", call. = FALSE)
  }
  if (ends[length(ends)] != 65536) {
    stop("IPv6 address space does not reach ffff::", call. = FALSE)
  }
  invisible(TRUE)
}

build_space_blocks <- function(paths) {
  v4 <- parse_blocks(read_address_space_v4(paths$v4_space))
  v6 <- parse_blocks(read_address_space_v6(paths$v6_space))
  check_v4_partition(v4)
  check_v6_partition(v6)

  tbl <- rbind(v4, v6)
  tbl <- tbl[c(
    "block", "space", "w1", "w2", "w3", "w4", "prefix_len",
    "name", "rfc", "status", "date", "notes", "footnotes"
  )]
  rownames(tbl) <- NULL
  tbl
}

# One source's table, parsed and validated.
parse_source <- function(key, path) {
  switch(key,
    v4 = parse_blocks(read_registry(path, "v4")),
    v6 = parse_blocks(read_registry(path, "v6")),
    v4_space = {
      tbl <- parse_blocks(read_address_space_v4(path))
      check_v4_partition(tbl)
      tbl
    },
    v6_space = {
      tbl <- parse_blocks(read_address_space_v6(path))
      check_v6_partition(tbl)
      tbl
    }
  )
}

# Section 5.3.4's fourth test, applied at the earliest possible moment. The
# test suite enforces it too, but a maintainer regenerating the registry should
# find out HERE -- at the point the new row arrives -- rather than later. The
# whole point is that an unclassified block fails loudly instead of landing in
# `global`.
check_category_coverage <- function(blocks, space) {
  unmapped <- setdiff(
    c(blocks$block, space$block), names(raddr_category_map)
  )
  if (length(unmapped)) {
    stop(
      "registry block(s) with no category entry: ",
      toString(unmapped),
      "\nadd them to R/category.R -- an unclassified block must not default ",
      "to `global`",
      call. = FALSE
    )
  }
  invisible(TRUE)
}

# --- fetching ---------------------------------------------------------------

# What the first lines of each kind of file must hold. Loose on purpose: a
# renamed column or root element has to get past this and be reported as what it
# is, and only a body that is not the file at all is stopped here.
file_shape <- c(csv = ",", xml = "<[?]xml|<registry")

# Returns NULL when the file arrived, else why it did not. Any warning counts
# as a failure: download.file() reports a short read with a warning alone.
#
# An error page in place of the file counts too, HTML or plain text. IANA has
# served one under a .csv name (see `sources`), and read as a registry it would
# be reported as a changed table.
fetch_once <- function(url, dest) {
  tryCatch(
    {
      status <- utils::download.file(url, dest, mode = "wb", quiet = TRUE)
      if (status != 0L) {
        paste("download.file() returned", status)
      } else {
        not_the_file(dest)
      }
    },
    warning = conditionMessage,
    error = conditionMessage
  )
}

not_the_file <- function(path) {
  if (!file.exists(path) || file.size(path) == 0) {
    return("the server sent an empty file")
  }
  start <- readLines(path, n = 5L, warn = FALSE)
  html <- "<!doctype html|<html"
  if (any(grepl(html, start, ignore.case = TRUE, useBytes = TRUE))) {
    return("the server sent a web page, not the file")
  }
  kind <- tools::file_ext(path)
  if (!any(grepl(file_shape[[kind]], start, useBytes = TRUE))) {
    return(paste(
      "the server sent something other than the file, starting",
      show_value(substr(iconv(start[1L], "UTF-8", "ASCII", "?"), 1L, 60L))
    ))
  }
  NULL
}

# `waits` is the pause before each retry, in seconds: one dropped connection
# should not turn a weekly job red, or stop a rebuild.
fetch <- function(url, dest, waits) {
  failure <- fetch_once(url, dest)
  for (wait in waits) {
    if (is.null(failure)) break
    Sys.sleep(wait)
    failure <- fetch_once(url, dest)
  }
  failure
}

show_value <- function(x) {
  if (is.na(x)) "NA" else encodeString(as.character(x), quote = "\"")
}

# --- checking a file before it is vendored ----------------------------------

# Stop unless `path` can replace `current`, the vendored file. Nothing is
# written here.
#
# The weekly check only reports, so it can leave a shorter table to its reader.
# The builder cannot: a file cut off between two rows is a valid table with
# fewer blocks. So a block that disappears stops the build unless the maintainer
# has named it in `accept_removed`.
check_incoming <- function(key, path, current, accept_removed = character()) {
  refuse <- function(...) {
    stop(
      sources[[key]]$name, ": ", ..., "\nnothing was replaced", call. = FALSE
    )
  }
  failure <- not_the_file(path)
  if (!is.null(failure)) {
    refuse(failure)
  }
  if (!ends_with_newline(path)) {
    refuse("the file stops in the middle of a line")
  }
  # A warning counts too: read.csv() gives one alone for a file that ends
  # inside a quoted field.
  incoming <- tryCatch(parse_source(key, path), condition = identity)
  if (inherits(incoming, "condition")) {
    refuse(conditionMessage(incoming))
  }
  repeated <- unique(incoming$block[duplicated(incoming$block)])
  if (length(repeated)) {
    refuse("block(s) repeated in the new file: ", toString(repeated))
  }
  gone <- setdiff(vendored_blocks(key, current), incoming$block)
  gone <- setdiff(gone, accept_removed)
  if (length(gone)) {
    refuse(
      "block(s) missing from the new file: ", toString(gone),
      "\nif IANA removed them, add --accept-removed ",
      paste(gone, collapse = ",")
    )
  }
  invisible(TRUE)
}

# Every export IANA serves ends its last row with a line break.
ends_with_newline <- function(path) {
  bytes <- readBin(path, "raw", file.size(path))
  bytes[length(bytes)] == as.raw(0x0a)
}

# A vendored file that is missing or damaged has no blocks to lose, and must
# not stop the build that would repair it.
vendored_blocks <- function(key, path) {
  if (!file.exists(path)) {
    return(character())
  }
  tryCatch(parse_source(key, path)$block, error = function(e) character())
}

# Put every file in place, or put back what was there. The copies are made
# beside their targets first, so a full disk is found before the first target is
# touched.
replace_files <- function(from, to) {
  beside <- paste0(to, ".new")
  kept <- tempfile(rep("kept-", length(to)))
  on.exit(unlink(c(beside, kept)))
  had <- file.exists(to)
  if (!all(file.copy(to[had], kept[had]))) {
    stop("cannot back up ", toString(to), "\nnothing was replaced",
      call. = FALSE
    )
  }
  if (!all(file.copy(from, beside, overwrite = TRUE))) {
    stop("cannot write beside ", toString(to), "\nnothing was replaced",
      call. = FALSE
    )
  }
  moved <- file.rename(beside, to)
  if (!all(moved)) {
    back <- file.copy(kept[moved & had], to[moved & had], overwrite = TRUE)
    unlink(to[moved & !had])
    stop(
      "cannot replace ", toString(to[!moved]),
      if (all(back)) {
        "\nnothing was replaced"
      } else {
        "\nand cannot restore the others: check them with git"
      },
      call. = FALSE
    )
  }
  invisible(to)
}

# "Thu, 09 Oct 2025 21:51:16 GMT" -> "2025-10-09". Done here, once, with an
# explicit month map rather than strptime's %b, so the stored stamp does not
# depend on the locale of the machine that built it -- and so the package needs
# no date parsing at all beyond as.Date() on an ISO string.
http_date_to_iso <- function(x) {
  if (is.na(x)) {
    return(NA_character_)
  }
  months <- c(
    Jan = "01", Feb = "02", Mar = "03", Apr = "04", May = "05", Jun = "06",
    Jul = "07", Aug = "08", Sep = "09", Oct = "10", Nov = "11", Dec = "12"
  )
  m <- regmatches(
    x, regexec("([0-9]{2}) ([A-Za-z]{3}) ([0-9]{4})", x)
  )[[1]]
  if (length(m) != 4L || is.na(months[m[3]])) {
    warning("unrecognized HTTP date, recording unknown: ", x, call. = FALSE)
    return(NA_character_)
  }
  paste(m[4], months[[m[3]]], m[2], sep = "-")
}

file_sha256 <- function(path) {
  paste0("sha256:", digest::digest(file = path, algo = "sha256"))
}

# Upstream's own idea of when a file was written to the server. Recorded when it
# is offered and left unknown when it is not -- never guessed, and never
# defaulted to today (subissue RADD-oknssqfy).
http_last_modified <- function(url) {
  tryCatch(
    {
      h <- curlGetHeaders(url)
      val <- grep("^[Ll]ast-[Mm]odified:", h, value = TRUE)
      if (length(val)) trimws(sub("^[^:]+:", "", val[1])) else NA_character_
    },
    error = function(e) NA_character_
  )
}

# A sidecar lets an offline build carry the same provenance a fetch would.
read_sidecar <- function(path) {
  if (!file.exists(path)) {
    return(NA_character_)
  }
  lines <- readLines(path, warn = FALSE)
  if (length(lines)) trimws(lines[1]) else NA_character_
}

# An editorial date is trusted only when it has the shape of one, and
# `as.Date()` alone is not that check: it accepts `2025-10-9` and it accepts a
# datetime with a time part, either of which would put a value in
# R/sysdata.rda that `addr_registry_version()`'s documented "YYYY-MM-DD"
# contract does not describe.
# So the shape is matched first and the calendar checked second -- `2025-13-45`
# has the right shape and is not a date.
iso_date_or_na <- function(x, label) {
  bad <- function(why) {
    warning(
      "editorial date for ", label, " ", why, ": ", x,
      "; recording it as unknown",
      call. = FALSE
    )
    NA_character_
  }
  # Deliberately NOT a silent early return. Every caller reaches this function
  # because something was supposed to hold a date -- an element that exists, or
  # a sidecar file that exists -- so blank is a failure to report, not an
  # absence to accept. Returning NA quietly here would collapse "the file has no
  # value" into "there was no file", which are different things to fix.
  if (is.na(x) || !nzchar(x)) {
    x <- if (is.na(x)) "NA" else "\"\""
    return(bad("is empty"))
  }
  if (!grepl("^[0-9]{4}-[0-9]{2}-[0-9]{2}$", x)) {
    return(bad("is not ISO YYYY-MM-DD"))
  }
  if (is.na(as.Date(x, format = "%Y-%m-%d"))) {
    return(bad("has ISO shape but is not a calendar date"))
  }
  x
}

# IANA's editorial date lives in the registry's XML -- not in the CSV export and
# not in any HTTP header. It is the `<updated>2025-10-09</updated>` child of the
# root `<registry>` element, and it is already ISO upstream, so unlike
# http_date_to_iso() this needs no month map.
#
# Only the ROOT registry's own date counts. Sub-registries, records and people
# may carry dates of their own, so the search stops where the first of them
# opens. All three kinds matter: ipv4-address-space.xml has no sub-registry, and
# its records sit directly under the root. `<created>` is a different element
# and cannot be mistaken for this one.
#
# Exactly one such element is required. Every failure -- not a registry file, no
# element, several elements, a value that is not a date -- returns NA with a
# warning, and NA propagates to an undated stamp and `addr_registry_outdated()
# == TRUE`. That is why reading upstream markup with a pattern is an acceptable
# thing to do here: the mode it fails in is the safe one.
xml_last_updated <- function(path, label = path) {
  xml <- paste(readLines(path, warn = FALSE, encoding = "UTF-8"),
    collapse = "\n"
  )
  # A commented-out element is not an element.
  xml <- gsub("(?s)<!--.*?-->", "", xml, perl = TRUE)

  root <- regexpr("<registry[[:space:]>]", xml)
  found <- character()
  if (root > 0L) {
    head <- substring(xml, root + nchar("<registry"))
    nested <- "(?s)<(registry|record|people)[\\s/>].*$"
    head <- sub(nested, "", head, perl = TRUE)
    found <- regmatches(
      head, gregexpr("<updated>[^<]*</updated>", head)
    )[[1]]
  }
  if (length(found) != 1L) {
    warning(
      "expected exactly one registry-level <updated> element in ", label,
      ", found ", length(found), "; the file shape has changed. Recording ",
      "the editorial date as unknown",
      call. = FALSE
    )
    return(NA_character_)
  }

  iso_date_or_na(trimws(gsub("</?updated>", "", found)), label)
}

# The same date as the registry PAGE carried it until IANA redesigned its pages
# in 2026: a definition-list pair, `<dt>Last Updated</dt>` followed by
# `<dd>2025-10-09</dd>`. Reached only through `--input`, for an archived page.
#
# The redesigned page is refused, not scraped. On 2026-12-13 IANA was serving it
# in two serializations at once, one with quoted attributes and one minified
# without them, and the XML states the same date as data.
#
# Keyed on the LABEL, never on position. The two special-purpose pages open with
# `<dt>Created</dt>` and carry Last Updated second; the two address-space pages
# have no Created at all and carry it first. An index-based read would quietly
# return a 2009 creation date for half the sources.
#
# The dt and the dd sit on separate lines, so the file is collapsed to one
# string before matching rather than scanned line by line. It fails the way
# xml_last_updated() does: NA and a warning, never a guess.
page_last_updated <- function(path, label = path) {
  html <- paste(readLines(path, warn = FALSE), collapse = "\n")

  label_pattern <- "<dt>[[:space:]]*Last Updated[[:space:]]*</dt>"
  found <- regmatches(html, gregexpr(label_pattern, html))[[1]]
  if (length(found) != 1L) {
    warning(
      "expected exactly one 'Last Updated' field in ", label, ", found ",
      length(found), "; only pages saved before IANA's 2026 redesign have ",
      "it, so save the registry's .xml instead. Recording the editorial date ",
      "as unknown",
      call. = FALSE
    )
    return(NA_character_)
  }

  m <- regmatches(
    html,
    regexec(paste0(label_pattern, "[[:space:]]*<dd>([^<]*)</dd>"), html)
  )[[1]]
  if (length(m) != 2L) {
    warning(
      "the 'Last Updated' field in ", label, " has no <dd> value; recording ",
      "the editorial date as unknown",
      call. = FALSE
    )
    return(NA_character_)
  }

  iso_date_or_na(trimws(m[2]), label)
}

# --- the snapshot identity --------------------------------------------------

# pslr pins a 40-char upstream commit SHA and derives its list_date from that
# commit, so the snapshot is content-addressed AND the date is deterministic
# given the pin. IANA publishes no commit and no version to pin, so those two
# halves are separate here: the date is read from the XML above, and
# identity comes from the bytes themselves.
#
# The id is a sha256 over a canonical manifest: one `<key> <sha256>` line per
# source, LF-terminated, in the fixed order `all_keys` declares, hashed as UTF-8
# bytes. `serialize = FALSE` is load-bearing -- without it digest() hashes R's
# serialization of the string rather than the string, and the id would depend on
# the serialization format instead of on the data.
#
# The order and the spelling are part of the definition, not formatting: the
# manifest is stored beside the id so both steps are reproducible, and `--check`
# verifies each separately.
#
# ONE id covers all FOUR files, and that is not the mistake the two separate
# DATE stamps avoid. A date across both pairs would make each half assert
# currency for a table it says nothing about. A content hash asserts only which
# bytes are installed, which is a property of the payload as a whole -- and it
# says nothing about which of two snapshots is newer, a hash having no order.
snapshot_manifest <- function(entries, keys) {
  lines <- vapply(
    keys,
    function(k) sprintf("%s %s\n", k, entries[[k]]$sha256),
    character(1)
  )
  paste(lines, collapse = "")
}

snapshot_id <- function(manifest) {
  paste0(
    "sha256:",
    digest::digest(manifest, algo = "sha256", serialize = FALSE)
  )
}
