# The reason-code vocabulary. See docs/architecture.md sections 5.2 and 6.4.

# --- The registry ------------------------------------------------------------

test_that("the registry has the documented columns", {
  registry <- addr_codes_registry()
  expect_s3_class(registry, "data.frame")
  expect_named(
    registry,
    c("code", "layer", "rfc", "summary", "strength", "since")
  )
  expect_gt(nrow(registry), 0L)
})

test_that("every code is unique, non-empty and snake_case", {
  codes <- addr_codes_registry()$code
  expect_identical(anyDuplicated(codes), 0L)
  expect_true(all(nzchar(codes)))
  expect_true(all(grepl("^[a-z][a-z0-9_]*$", codes)))
})

test_that("every entry carries a layer, a provenance and a version", {
  registry <- addr_codes_registry()
  expect_true(all(registry$layer %in% c("parse", "classify")))
  expect_true(all(nzchar(registry$rfc)))
  expect_true(all(nzchar(registry$summary)))
  expect_true(all(grepl("^[0-9]+\\.[0-9]+\\.[0-9]+$", registry$since)))
})

test_that("the valid-value set is derived from the registry, not restated", {
  registry <- addr_codes_registry()
  expect_identical(
    parse_code_levels,
    registry$code[registry$layer == "parse"]
  )
  expect_identical(
    classify_code_levels,
    registry$code[registry$layer == "classify"]
  )
})

# --- The strength scale (RADD-wglsdrmu) --------------------------------------

test_that("every strength is from the scale", {
  strength <- addr_codes_registry()$strength
  expect_true(all(is.na(strength) | strength %in% raddr_code_strengths))
  expect_identical(raddr_code_strengths, c("must", "should", "may",
                                           "unspecified"))
})

test_that("a parse code is never graded and a classify code always is", {
  registry <- addr_codes_registry()
  expect_true(all(is.na(registry$strength[registry$layer == "parse"])))
  expect_false(anyNA(registry$strength[registry$layer == "classify"]))
})

# The grading is a claim about the RFCs, so it is pinned rather than left to
# drift. RFC 4291 and RFC 8215 invoke RFC 2119 nowhere -- verified 2026-07-27
# against the RFC texts -- so their two `must`-substance rules are graded on the
# format definition, not on a keyword, and `nat64_local_layout_unspecified` is
# `unspecified` twice over.
test_that("each classify code carries the strength its RFC actually states", {
  registry <- addr_codes_registry()
  strength <- stats::setNames(registry$strength, registry$code)
  expect_identical(
    strength[classify_code_levels],
    c(
      nat64_wk_embedded_not_global = "must",
      sixtofour_embedded_not_global = "must",
      teredo_client_not_global = "must",
      nat64_u_byte_nonzero = "must",
      link_local_outside_fe80_64 = "must",
      link_local_reserved_range = "must",
      ipv4_compatible_low_tail = "may",
      nat64_local_layout_unspecified = "unspecified",
      ula_l_bit_unset = "unspecified"
    )
  )
})

test_that("the classify layer reports strongest first", {
  registry <- addr_codes_registry()
  strength <- registry$strength[registry$layer == "classify"]
  expect_false(is.unsorted(match(strength, raddr_code_strengths)))
})

# --- The mask that carries codes through the engines -------------------------

test_that("every code has a distinct bit and round-trips through a mask", {
  expect_identical(anyDuplicated(parse_code_bits), 0L)
  expect_identical(
    codes_from_mask(sum(parse_code_bits))[[1L]],
    parse_code_levels
  )
  expect_identical(codes_from_mask(0L)[[1L]], character())
})

test_that("codes_from_mask() is vectorized and order-preserving", {
  mask <- c(0L, code_bit("out_of_range"), 0L, code_bit("empty_part"))
  expect_identical(
    codes_from_mask(mask),
    list(character(), "out_of_range", character(), "empty_part")
  )
})

test_that("the classify vocabulary has its own distinct bits", {
  expect_identical(anyDuplicated(classify_code_bits), 0L)
  expect_identical(
    codes_from_mask(
      sum(classify_code_bits), classify_code_levels, classify_code_bits
    )[[1L]],
    classify_code_levels
  )
})

test_that("add_classify_code() accumulates rather than replacing", {
  mask <- integer(3L)
  mask <- add_classify_code(mask, "ula_l_bit_unset", c(TRUE, TRUE, FALSE))
  mask <- add_classify_code(
    mask, "link_local_reserved_range", c(TRUE, FALSE, NA)
  )
  expect_identical(
    codes_from_mask(mask, classify_code_levels, classify_code_bits),
    list(
      c("link_local_reserved_range", "ula_l_bit_unset"),
      "ula_l_bit_unset",
      character()
    )
  )
})

test_that("first_code() takes the first match and tolerates NA", {
  conditions <- list(
    empty_part = c(TRUE, FALSE, NA),
    not_a_number = c(TRUE, TRUE, FALSE)
  )
  expect_identical(
    first_code(conditions, 3L),
    c(code_bit("empty_part"), code_bit("not_a_number"), 0L)
  )
})

# --- Coverage: no code that nothing can emit (RADD-cwmcjnzy) -----------------
#
# The expected set is derived from the registry rather than written out, so a
# code added without a corpus row that produces it fails the build.

code_corpus <- c(
  "1.2.a.4",           # not_a_number
  "01.2.3.4",          # leading_zero
  ".1.2.3",            # empty_part
  "0x",                # empty_hex        (aton, in the final part)
  "256.1.1.1",         # out_of_range
  "1.2.3",             # wrong_part_count
  "1.2.3.4.",          # trailing_dot
  "fe80::1%lo0",       # zone_not_permitted
  "fe80::1%lo0%en0",   # multiple_zones
  "fe80::1%",          # bad_zone                 (Linux getaddrinfo)
  "::1%lo0",           # zone_scope_not_permitted (Linux getaddrinfo)
  "fe80:abcd::1%lo0",  # zone_fold_host_dependent (pton, and accepted)
  "g::1",              # bad_hextet
  ":1",                # empty_group
  "::1::2",            # bad_elision
  "1:2:3:4:5:6:7",     # wrong_group_count
  "::ffff:1.2.3.999",  # bad_embedded_ipv4
  "1.2.3.4 junk"       # whitespace        (every dialect but aton)
)
# invalid_encoding: bytes that are not text, marked so in every locale.
code_corpus <- c(code_corpus, local({
  bytes <- rawToChar(as.raw(c(255, 254)))
  Encoding(bytes) <- "bytes"
  bytes
}))

observed_codes <- function(x) {
  p <- addr_parse(x)
  seen <- unlist(
    lapply(raddr_dialects, function(d) unlist(addr_codes(p, d))),
    use.names = FALSE
  )
  sort(unique(seen))
}

test_that("every registered parse code is produced by at least one input", {
  expect_setequal(observed_codes(code_corpus), parse_code_levels)
})

test_that("no code outside the registry ever escapes", {
  expect_true(all(observed_codes(code_corpus) %in% parse_code_levels))
})

# --- Coverage: the classify layer, and the gap that has now closed -----------
#
# Same discipline, and it is now unconditional. Three of the codes were
# registered ahead of the extractor and could not be emitted at all, which this
# file carried as a written-out pending list so the gap stayed a recorded fact
# rather than a silently thinner corpus. Epic J closed it: every classify code
# has an input below, and the pending list is gone rather than emptied.

classify_corpus <- c(
  "64:ff9b::a9fe:a9fe",                   # nat64_wk_embedded_not_global
  "2002:a00:1::",                         # sixtofour_embedded_not_global
  "2001:0:4136:e378:8000:63bf:f5ff:fffe", # teredo_client_not_global
  "64:ff9b:1:c000:ff02:2100::",           # nat64_u_byte_nonzero
  "febf::1",                              # link_local_outside_fe80_64
  "169.254.255.5",                        # link_local_reserved_range
  "::2",                                  # ipv4_compatible_low_tail
  "64:ff9b:1::c000:201",                  # nat64_local_layout_unspecified
  "fc00::1"                               # ula_l_bit_unset
)

observed_classify_codes <- function(x) {
  codes <- field(addr_classify(addr_pton(x)), "codes")
  sort(unique(unlist(codes, use.names = FALSE)))
}

test_that("every classify code is produced by at least one input", {
  expect_setequal(
    observed_classify_codes(classify_corpus), classify_code_levels
  )
})

test_that("the corpus names one input per code, and they are distinct", {
  # One literal per code, in the registry's order, so a code added without a
  # corpus entry fails here rather than thinning the coverage check above.
  expect_length(classify_corpus, length(classify_code_levels))
  for (i in seq_along(classify_corpus)) {
    expect_true(
      classify_code_levels[[i]] %in%
        observed_classify_codes(classify_corpus[[i]]),
      info = classify_corpus[[i]]
    )
  }
})

# --- Bidirectional docs validation (RADD-srqvttwe) ---------------------------
#
# The design record and the registry must agree in both directions: no
# undocumented code, and no orphan entry left behind by a rename. Skipped in the
# built package, where docs/ is not shipped.

architecture_codes <- function() {
  path <- testthat::test_path("..", "..", "docs", "architecture.md")
  skip_if_not(file.exists(path), "docs/architecture.md is not in the tarball")
  lines <- readLines(path, warn = FALSE)
  pattern <- "^\\| `[a-z0-9_]+` \\| `(parse|classify)` \\|"
  rows <- grep(pattern, lines, value = TRUE)
  skip_if(length(rows) == 0L, "no reason-code table in docs/architecture.md")
  sub("^\\| `([a-z0-9_]+)` .*$", "\\1", rows)
}

test_that("no code is undocumented", {
  expect_true(all(addr_codes_registry()$code %in% architecture_codes()))
})

test_that("no documented code is an orphan", {
  expect_true(all(architecture_codes() %in% addr_codes_registry()$code))
})

# The pages a user reads, held to the registry the same way (#21). The source
# tree is read when it is there, so a help page that was not regenerated fails;
# otherwise the installed help and vignette are.

help_page <- function(topic) {
  file <- paste0(topic, ".Rd")
  path <- testthat::test_path("..", "..", "man", file)
  if (file.exists(path)) {
    return(paste(readLines(path, encoding = "UTF-8"), collapse = "\n"))
  }
  page <- tools::Rd_db("raddr")[[file]]
  skip_if(is.null(page), "raddr is installed without its help")
  paste(as.character(page), collapse = "")
}

# The codes a page gives an entry of its own; one named in passing is not
# explained there.
help_codes <- function(topic) {
  page <- help_page(topic)
  found <- gregexpr("\\\\item *\\{?\\\\code\\{[a-z0-9_]+\\} \\(", page)
  sub(".*\\{([a-z0-9_]+)\\}.*", "\\1", regmatches(page, found)[[1L]])
}

vignette_codes <- function() {
  path <- testthat::test_path("..", "..", "vignettes", "reason-codes.Rmd")
  if (!file.exists(path)) {
    path <- system.file("doc", "reason-codes.Rmd", package = "raddr")
  }
  skip_if_not(file.exists(path), "raddr is installed without its vignettes")
  lines <- readLines(path, encoding = "UTF-8")
  sub("^### `([^`]+)`.*$", "\\1", grep("^### `", lines, value = TRUE))
}

test_that("the registry's help has an entry for every code", {
  expect_setequal(help_codes("addr_codes_registry"), addr_codes_registry()$code)
})

test_that("addr_classify()'s help has an entry for every classify code", {
  expect_setequal(help_codes("addr_classify"), classify_code_levels)
})

test_that("the reason-codes vignette has a section for every code", {
  expect_setequal(vignette_codes(), addr_codes_registry()$code)
})

# --- The 31-code ceiling on the bit mask (RADD-ggzaedxe) ---------------------
#
# Codes travel through the engines as a per-row integer mask, one bit per code,
# so the vocabulary is capped by the width of R's signed 32-bit integer.
# `code_bits_for()` asserts that cap, and both of its call sites run at
# namespace load with 19 and 9 levels -- so nothing else in the suite comes
# within twice the ceiling, and the assertion was guarded by nothing until this
# section existed.
#
# The cap is 31 and not 32 because a 32nd bit would not fail loudly. It is a
# claim about how R coerces, so it is measured here rather than asserted in a
# comment.

test_that("the 31st bit is the last one an integer mask can hold", {
  bits <- code_bits_for(paste0("code", seq_len(31L)))
  expect_length(bits, 31L)
  expect_false(anyNA(bits))
  expect_true(all(bits > 0L))
  expect_identical(anyDuplicated(bits), 0L)
  expect_identical(bits[[31L]], 1073741824L)
  # A 32nd would be 2^31, which does not overflow to a negative number: it
  # coerces to NA, and a mask bit of NA matches nothing rather than matching
  # wrongly. That silence is what the ceiling exists to prevent.
  expect_warning(
    expect_true(is.na(as.integer(2^31))),
    "NAs introduced"
  )
})

test_that("one parse code, and no other, may sit on an accepted row", {
  expect_identical(
    codes_from_mask(accepted_parse_mask)[[1L]], "zone_fold_host_dependent"
  )
})

test_that("only a rule set that models Apple's fold emits its code", {
  # The flag is off unless asked for, so a rule set for another libc that
  # accepts zones does not inherit Apple's behavior.
  other <- ipv6_rules(leading_zeros = TRUE, zone = "any", tail = rules_pton)
  mask <- function(rules) {
    parse_ipv6_addr("fe80::1%lo0", rules, codes = TRUE)$mask
  }
  expect_identical(mask(other), 0L)
  expect_identical(mask(rules_v6_libc), code_bit("zone_fold_host_dependent"))
  # And the Linux rule sets that ship do not, nor do their dialects.
  for (dialect in linux_dialects) {
    for (grammar in dialect_table[[dialect]]$order) {
      expect_false(isTRUE(grammars[[grammar]]$v6$zone_fold), info = dialect)
    }
    codes <- addr_codes(addr_parse("fe80:abcd::1%lo0"), dialect)[[1L]]
    expect_false("zone_fold_host_dependent" %in% codes, info = dialect)
  }
})

test_that("a 32nd code trips the ceiling", {
  expect_error(code_bits_for(paste0("code", seq_len(32L))), "31")
})

test_that("an address with a port has a group that is not a hextet (#41)", {
  p <- addr_parse(c(
    "1.2.3.4:80", "::1.2.3.4:5", "1.2:1.2.3.4", "1.2.3.4:"
  ))
  no_ipv6 <- c("aton", "aton_glibc", "aton_musl")
  for (dialect in setdiff(raddr_dialects, no_ipv6)) {
    codes <- unname(addr_codes(p, dialect))
    expect_identical(codes, rep(list("bad_hextet"), 4L), info = dialect)
  }
  # A tail is what stands after the last colon, and is judged as before.
  for (literal in c("::ffff:1.2.3.999", "::1.2.3", "::.", "::1.2.3.4.")) {
    expect_identical(
      addr_codes(addr_parse(literal), "strict"), list("bad_embedded_ipv4"),
      info = literal
    )
  }
})

test_that("aton judges what stands before the first whitespace (#41)", {
  codes <- addr_codes(addr_parse(c(" 1.2.3.4", "1. 2.3.4")), "aton")
  expect_identical(codes, list("empty_part", "trailing_dot"))
  registry <- addr_codes_registry()
  for (code in c("empty_part", "trailing_dot")) {
    expect_match(
      registry$summary[registry$code == code], "whitespace", fixed = TRUE
    )
  }
})
