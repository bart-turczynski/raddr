# What the reality dialects look like on a libc that is not Apple's.
# Open items O6 and O6b, settled 2026-07-29; docs/architecture.md sections 3.1,
# 3.3 and 3.5.3.
#
# `addr_pton()` and its three siblings model Apple libc and always will, because
# raddr is pure and offline: a dialect that varied with the host would be a
# different function on a different machine. glibc and musl have functions of
# their own instead (RADD-lbuwbbqs).
#
# So there are two kinds of test here. The first asserts the *divergence set* --
# which rows Apple and Linux disagree about, and why -- because those rows are
# the evidence behind the "platform-varying" label in section 3.1, and a label
# is worth no more than the measurement under it. The second, at the end,
# asserts the `_glibc` and `_musl` functions against the recorded answers.
#
# Regenerate the fixtures with `sh data-raw/oracle-libc-linux.sh`, which needs
# Docker. The tests need only the committed files.

libc_fixture <- function(file) {
  d <- read.csv(
    test_path("fixtures", file),
    colClasses = "character", na.strings = NULL
  )
  d$literal <- unescape_control(d$input)
  d
}

apple_v4 <- function() libc_fixture("ipv4-libc.csv")
apple_v6 <- function() libc_fixture("ipv6-libc.csv")

# --- IPv4: the pton primitive ------------------------------------------------

test_that("glibc and musl inet_pton reject the zeros Apple reads as decimal", {
  # This is the O6 question, and the answer is the wider of the two it could
  # have been. Apple does not merely read `0177.0.0.1` as decimal 177 where the
  # standards reject it -- it *accepts* text glibc and musl refuse outright.
  # So the pton column of section 3.3 is not one dialect with a
  # platform-varying value; on Linux several rows are not a value at all.
  apple <- apple_v4()
  for (libc in c("glibc", "musl")) {
    linux <- libc_fixture(sprintf("ipv4-libc-%s.csv", libc))
    expect_identical(linux$input, apple$input, label = libc)
    diverged <- apple$input[apple$pton != linux$pton]
    expect_identical(
      diverged,
      c(
        "0177.0.0.1", "192.0.010.1", "192.0.048.1", "10.048.1.1",
        "00000000177.0.0.1", "0000000000000000001.0.0.1",
        "010.010.010.010", "0.0.0.010", "0177.0.0.01"
      ),
      label = libc
    )
    # Every one of them is a rejection there, not a different reading.
    gap <- apple$pton != linux$pton
    expect_false(any(nzchar(linux$pton[gap])), label = libc)
  }
})

# --- IPv4: the aton primitive ------------------------------------------------

test_that("glibc and musl inet_aton refuse the overflow Apple wraps", {
  # Section 3.3 headlines `4294967296` as one of the two rows carrying most of
  # the package's value: aton wraps it to 0.0.0.0 where the standards reject it.
  # That wrap is Apple's. Linux rejects, which makes the row a three-way split
  # rather than a two-way one.
  apple <- apple_v4()
  wrapped <- c(
    "4294967296", "0x100000000", "0x.1", "0x.0x.0", "040000000000",
    "4294967297", "18446744073709551615", "18446744073709551616",
    "99999999999999999999999999", "0xffffffffffffffffff"
  )
  for (libc in c("glibc", "musl")) {
    linux <- libc_fixture(sprintf("ipv4-libc-%s.csv", libc))
    keep <- apple$input %in% wrapped
    expect_true(all(nzchar(apple$aton[keep])), label = libc)
    expect_false(any(nzchar(linux$aton[keep])), label = libc)
  }
})

test_that("glibc inet_aton matches Apple on garbage; musl is the outlier", {
  # This test exists because the architecture document asserted the opposite,
  # unmeasured: that glibc "ignores trailing garbage outright" so `1.2.3.4x`
  # succeeds there, and that "Apple and musl reject it". Measured 2026-07-29,
  # both halves are wrong. glibc rejects glued garbage exactly as Apple does,
  # accepts whitespace-then-garbage exactly as Apple does, and it is *musl* that
  # is strict -- it rejects even a bare trailing space.
  apple <- apple_v4()
  glibc <- libc_fixture("ipv4-libc-glibc.csv")
  musl <- libc_fixture("ipv4-libc-musl.csv")

  # Whitespace truncates and the remainder is ignored -- on Apple and glibc.
  lenient <- c("1.2.3.4 ", "1.2.3.4  ", "1.2.3.4 x", "127.0.0.1 junk")
  keep <- apple$literal %in% lenient
  expect_identical(sum(keep), length(lenient))
  expect_identical(glibc$aton[keep], apple$aton[keep])
  expect_true(all(nzchar(apple$aton[keep])))
  expect_false(any(nzchar(musl$aton[keep])))

  # Glued garbage is a rejection everywhere. No libc ignores it.
  glued <- apple$literal == "1.2.3.4x"
  expect_identical(sum(glued), 1L)
  expect_false(any(nzchar(
    c(apple$aton[glued], glibc$aton[glued], musl$aton[glued])
  )))
})

test_that("the whitespace rows are the whole of the glibc-musl difference", {
  glibc <- libc_fixture("ipv4-libc-glibc.csv")
  musl <- libc_fixture("ipv4-libc-musl.csv")
  differs <- glibc$input[
    glibc$pton != musl$pton |
      glibc$aton != musl$aton |
      glibc$getaddrinfo != musl$getaddrinfo
  ]
  expect_true(all(grepl("[[:space:]]", unescape_control(differs))))
})

# --- IPv4: the composition, which is the part that does NOT vary -------------

test_that("getaddrinfo is pton-then-aton behind the gate on every libc", {
  # The positive result, and the one worth the most. Section 3.2 models
  # getaddrinfo as a precedence ordering over the two primitives, with the
  # whitespace refusal as a pre-step in front of it. Every primitive under that
  # algebra turned out to vary by platform -- and the algebra did not. The same
  # ten rows are the pre-step's on Apple and on glibc, and they are invisible on
  # musl only because musl's own aton has already rejected them.
  gated <- c(
    "1.2.3.4 ", "1.2.3.4\t", "1.2.3.4\r\n", "1.2.3.4  ", "1.2.3.4 x",
    "1.2 .3.4", "1 ", "127.0.0.1 junk", "1.2.3.4\v", "1.2.3.4\f"
  )
  fixtures <- c(
    apple = "ipv4-libc.csv",
    glibc = "ipv4-libc-glibc.csv",
    musl = "ipv4-libc-musl.csv"
  )
  for (libc in names(fixtures)) {
    d <- libc_fixture(fixtures[[libc]])
    derived <- ifelse(nzchar(d$pton), d$pton, d$aton)
    expect_identical(
      sort(d$literal[derived != d$getaddrinfo]),
      if (libc == "musl") character() else sort(gated),
      label = libc
    )
    # And the gate is a refusal, never a different answer.
    expect_false(any(nzchar(d$getaddrinfo[d$literal %in% gated])), label = libc)
  }
})

# --- IPv6 --------------------------------------------------------------------

test_that("glibc and musl agree on every IPv6 row", {
  # Recorded because it is not obvious and it halves the surface: the two Linux
  # libcs split on IPv4 trailing whitespace and nowhere in IPv6.
  expect_identical(
    libc_fixture("ipv6-libc-glibc.csv"),
    libc_fixture("ipv6-libc-musl.csv")
  )
})

test_that("glibc and musl inet_pton reject leading zeros in IPv6 too", {
  # Section 3.5's "Apple inet_pton puts no width limit on leading zeros in a
  # hextet" is Apple's rule, in the hextets and in the dotted-quad tail alike.
  apple <- apple_v6()
  linux <- libc_fixture("ipv6-libc-glibc.csv")
  zeros <- c(
    "00001::", "1::00001", "1:2:3:4:5:6:7:00008", "01234::", "0abcd::",
    "0000000000001::", "::1.2.3.04", "::1.2.3.004", "::01.2.3.4",
    "::1.2.3.0000004", "::00000000001.2.3.4", "::1.02.3.4"
  )
  keep <- apple$input %in% zeros
  expect_identical(sum(keep), length(zeros))
  expect_true(all(nzchar(apple$pton[keep])))
  expect_false(any(nzchar(linux$pton[keep])))
})

# --- The zone, the fold and the lift -----------------------------------------
#
# These four use zone-native-*.csv rather than the IPv6 corpus, and the reason
# is the whole point of that fixture: the corpus spells its zones `%lo0` and
# `%en0`, which are Apple interface names, so on Linux those rows measure the
# container's interface table and not glibc. The native probe substitutes each
# host's own loopback name, so both sides are asked about a name they have.

zone_native <- function(libc) {
  d <- read.csv(
    test_path("fixtures", sprintf("zone-native-%s.csv", libc)),
    colClasses = "character", na.strings = NULL
  )
  rownames(d) <- d$template
  d
}

test_that("glibc and musl inet_pton take no zone ID at all", {
  # Apple's accepts one and folds a resolvable interface index into the second
  # hextet (section 5.1). On Linux the fold cannot arise, because the syntax is
  # refused first. raddr reproduces neither, and section 3.5.3's reason for that
  # -- the fold reads the host's interface table, so it is not a function of the
  # input -- now has a second argument under it: it is not portable either.
  apple <- zone_native("apple")
  for (libc in c("glibc", "musl")) {
    d <- zone_native(libc)
    zoned <- grepl("%", d$input, fixed = TRUE)
    expect_false(any(nzchar(d$pton[zoned])), label = libc)
    # Apple refuses three of them, and for the literal rather than the zone:
    # whitespace in the address, and a second "%".
    malformed <- c("fe80::1 %1", "fe80::1%1%1", "fe80::1%{lo}%{lo}")
    expect_identical(
      d$template[zoned & !nzchar(apple$pton)], malformed, label = libc
    )
  }
})

test_that("glibc and musl getaddrinfo do not lift an embedded scope", {
  # O6b's question, and its stated worst case. Apple's getaddrinfo takes the
  # second hextet of an fe80::/10 address as the scope ID and clears it from the
  # bytes, zone ID or no zone ID; raddr models that as a post-step, and
  # addr_curl() inherits it through the section 3.2 composition. Linux does no
  # such thing: fe80:abcd::1 stays fe80:abcd::1, at scope 0.
  #
  # So the lift is not a detail of the fe80::/10 boundary. It is the whole of
  # fe80::/10, and addr_getaddrinfo() and addr_curl() are Apple readings there.
  for (libc in c("glibc", "musl")) {
    d <- zone_native(libc)
    expect_identical(
      d["fe80:abcd::1", c("getaddrinfo", "gai_scope")],
      data.frame(
        getaddrinfo = "fe80:abcd:0000:0000:0000:0000:0000:0001",
        gai_scope = "0",
        row.names = "fe80:abcd::1"
      ),
      label = libc
    )
    # An explicit zone sets the scope and still leaves the hextet standing.
    expect_identical(d["fe80:abcd::1%{lo}", "gai_scope"], "1", label = libc)
    expect_identical(
      d["fe80:abcd::1%{lo}", "getaddrinfo"],
      "fe80:abcd:0000:0000:0000:0000:0000:0001",
      label = libc
    )
  }

  # Apple, for contrast: the hextet is consumed either way.
  apple <- zone_native("apple")
  expect_identical(apple["fe80:abcd::1", "gai_scope"], "43981") # 0xabcd
  expect_identical(
    apple["fe80:abcd::1", "getaddrinfo"],
    "fe80:0000:0000:0000:0000:0000:0000:0001"
  )
})

test_that("raddr's getaddrinfo is Apple's, diverging from Linux by the lift", {
  # Pins the consequence rather than restating the cause: this is the set of
  # readings a Linux user gets a different answer for from their own resolver.
  # It is named here so that widening or narrowing it is a visible diff.
  # The lifted hextet comes back as the zone rather than being dropped, so the
  # reading is lossless: 0xabcd is 43981, which is the scope Apple reports.
  lifted <- "fe80:0000:0000:0000:0000:0000:0000:0001%43981"
  expect_identical(addr_expand(addr_getaddrinfo("fe80:abcd::1")), lifted)
  expect_identical(addr_expand(addr_curl("fe80:abcd::1")), lifted)
  # Outside fe80::/10 the two platforms agree, so the divergence really is
  # bounded by the block and not by the dialect.
  outside_block <- c(
    "fe7f:abcd::1", "fec0:abcd::1", "ff02:abcd::1", "2001:abcd::1"
  )
  for (outside in outside_block) {
    expect_identical(
      addr_expand(addr_getaddrinfo(outside)),
      addr_expand(addr_strict(outside)),
      label = outside
    )
  }
})

test_that("Linux getaddrinfo zones only a scoped address, and a real name", {
  # Two more restrictions Apple does not have, recorded because they bound how
  # far the Linux reading of a zoned literal can be read across.
  for (libc in c("glibc", "musl")) {
    d <- zone_native(libc)
    # Link-local and multicast carry a name; global, loopback and a full-arity
    # unicast address do not.
    expect_identical(d["fe80::1%{lo}", "gai_scope"], "1", label = libc)
    expect_identical(d["ff02::1%{lo}", "gai_scope"], "1", label = libc)
    unscoped_all <- c("2001:db8::1%{lo}", "::1%{lo}", "1:2:3:4:5:6:7:8%{lo}")
    for (unscoped in unscoped_all) {
      expect_false(
        nzchar(d[unscoped, "getaddrinfo"]),
        label = paste(libc, unscoped)
      )
    }
    # A name resolving nowhere is a rejection, wrong-case or outright.
    expect_false(nzchar(d["fe80::1%{LO}", "getaddrinfo"]), label = libc)
    expect_false(nzchar(d["fe80::1%bogus0", "getaddrinfo"]), label = libc)
  }

  # Apple accepts all five, which is what makes them a divergence rather than a
  # shared rule: an unresolvable name simply reports scope 0 there.
  apple <- zone_native("apple")
  for (accepted in c("2001:db8::1%{lo}", "::1%{lo}", "1:2:3:4:5:6:7:8%{lo}",
                     "fe80::1%{LO}", "fe80::1%bogus0")) {
    expect_true(nzchar(apple[accepted, "getaddrinfo"]), label = accepted)
  }
})

test_that("the name rule is the address's; a number is taken anywhere", {
  # Recorded 2026-12-13. The rows above are all names, and read alone they say
  # that a global address carries no zone on Linux. It carries a numeric one.
  anywhere <- c(
    "2001:db8::1%1", "::1%1", "::%1", "::ffff:1.2.3.4%1",
    "1:2:3:4:5:6:7:8%1", "ff01::1%1", "ff02::1%1", "ff05::1%1", "fec0::1%1",
    "febf::1%1"
  )
  nowhere <- paste0(
    c("2001:db8::1", "::1", "1:2:3:4:5:6:7:8", "::ffff:1.2.3.4", "ff00::1",
      "ff03::1", "ff05::1", "ff0e::1", "fec0::1", "fe7f::1"),
    "%{lo}"
  )
  for (libc in c("glibc", "musl")) {
    d <- zone_native(libc)
    expect_identical(d[anywhere, "gai_scope"], rep("1", 10L), label = libc)
    expect_false(any(nzchar(d[nowhere, "getaddrinfo"])), label = libc)
    link <- paste0(c("fe80::1", "febf::1", "ff02::1", "ff12::1", "ff32::1",
                     "fff2::1"), "%{lo}")
    expect_identical(d[link, "gai_scope"], rep("1", 6L), label = libc)
  }
})

test_that("glibc takes a name on interface-local multicast, musl does not", {
  # The one IPv6 input the two Linux libcs are known to disagree about.
  glibc <- zone_native("glibc")
  musl <- zone_native("musl")
  differs <- glibc$template[glibc$getaddrinfo != musl$getaddrinfo]
  expect_identical(
    differs, paste0(c("ff01::1", "ff11::1", "ff31::1", "fff1::1"), "%{lo}")
  )
  expect_false(any(nzchar(musl[differs, "getaddrinfo"])))
  expect_identical(glibc$pton, musl$pton)
})

test_that("a Linux numeric zone is 32-bit decimal, leading zeros and all", {
  for (libc in c("glibc", "musl")) {
    d <- zone_native(libc)
    scopes <- c(
      "fe80::1%0" = "0", "fe80::1%01" = "1",
      "fe80::1%00000000000000000000000001" = "1",
      "fe80::1%4294967295" = "4294967295",
      "2001:db8::1%4294967295" = "4294967295"
    )
    expect_identical(d[names(scopes), "gai_scope"], unname(scopes),
                     label = libc)
    refused <- c(
      "fe80::1%4294967296", "fe80::1%18446744073709551617",
      "2001:db8::1%4294967296", "fe80::1%", "2001:db8::1%", "fe80::1% 1",
      "fe80::1%1 ", "fe80::1%{lo} ", "fe80::1 %1", "fe80::1%1%1",
      "fe80::1%{lo}%{lo}"
    )
    expect_false(any(nzchar(d[refused, "getaddrinfo"])), label = libc)
  }
})

# --- raddr's Linux dialects against the recordings (RADD-lbuwbbqs) ------------

linux_fn <- function(primitive, libc) {
  dialect_fn(paste0(primitive, "_", libc))
}

# The address without its zone, "" for a rejection, as the fixtures spell it.
bare <- function(address) {
  out <- sub("%.*$", "", addr_expand(address))
  out[is.na(address)] <- ""
  out
}

test_that("the Linux dialects read every recorded IPv4 row as Linux does", {
  for (libc in c("glibc", "musl")) {
    d <- libc_fixture(sprintf("ipv4-libc-%s.csv", libc))
    for (primitive in c("pton", "aton", "getaddrinfo")) {
      # A fixture cell is a dotted quad, so a literal read as IPv6 would show.
      expect_identical(
        bare(linux_fn(primitive, libc)(d$literal)), d[[primitive]],
        label = paste(primitive, libc)
      )
    }
  }
})

# Zone names the recordings refuse only because no interface of that name
# existed where they were made. raddr cannot know that, so it accepts the name
# and says so in `?dialects`. Listed one by one, so that a row joining or
# leaving the list is a visible change.
unresolved_v6 <- c(
  "fe80::1%lo0", "fe80::1%en0", "fe80::1%bogus0", "fe80::1%LO0",
  "fe80:1::1%lo0", "fe80:abcd::1%lo0", "fe80::1:2:3:4%lo0", "ff02::1%lo0",
  "fe80::%lo0"
)

test_that("the Linux dialects read every recorded IPv6 row as Linux does", {
  for (libc in c("glibc", "musl")) {
    d <- libc_fixture(sprintf("ipv6-libc-%s.csv", libc))
    # These were asked under AF_INET6, so a literal without a colon is refused
    # there whatever it is. The IPv4 fixture covers those.
    d <- d[grepl(":", d$literal, fixed = TRUE), ]
    expect_gt(nrow(d), 80L)
    for (primitive in c("pton", "aton")) {
      expect_identical(
        bare(linux_fn(primitive, libc)(d$literal)), d[[primitive]],
        label = paste(primitive, libc)
      )
    }

    gai <- linux_fn("getaddrinfo", libc)(d$literal)
    differs <- bare(gai) != d$getaddrinfo
    expect_setequal(
      d$literal[differs],
      c(unresolved_v6, if (libc == "glibc") "ff01::1%lo0")
    )
    expect_false(any(nzchar(d$getaddrinfo[differs])), label = libc)
  }
})

test_that("the Linux getaddrinfo reads the host's own zones as Linux does", {
  unresolved <- c(
    "fe80::1%{LO}", "fe80::1%bogus0", "fe80::1%0x1", "fe80::1%+1",
    "fe80::1%-1", "fe80::1%1x"
  )
  for (libc in c("glibc", "musl")) {
    d <- zone_native(libc)
    expect_identical(bare(linux_fn("pton", libc)(d$input)), d$pton)

    gai <- linux_fn("getaddrinfo", libc)(d$input)
    expect_identical(
      d$template[bare(gai) != d$getaddrinfo], unresolved, label = libc
    )
    # The recorded scope is an index, so it compares to the zone only where the
    # zone was written as a number.
    zone <- addr_zone(gai)
    numeric <- grep("^[0-9]+$", zone)
    expect_gt(length(numeric), 10L)
    expect_identical(as.numeric(zone[numeric]), as.numeric(
      d$gai_scope[numeric]
    ))
    # A name is kept as written, and no zone means none.
    expect_identical(addr_zone(linux_fn("getaddrinfo", libc)("fe80::1%lo")),
                     "lo")
    expect_true(is.na(addr_zone(
      linux_fn("getaddrinfo", libc)("fe80:abcd::1")
    )))
  }
})

test_that("the ticket's five classes read as glibc and musl read them", {
  read <- function(x) {
    vapply(all_dialects, function(d) bare(dialect_fn(d)(x)), character(1L))
  }
  linux <- function(pton, aton, gai, libc) {
    stats::setNames(
      c(pton, aton, gai), paste0(c("pton_", "aton_", "getaddrinfo_"), libc)
    )
  }
  both <- function(x, pton, aton, gai) {
    for (libc in c("glibc", "musl")) {
      want <- linux(pton, aton, gai, libc)
      expect_identical(read(x)[names(want)], want, label = paste(x, libc))
    }
  }
  both("0177.0.0.1", "", "127.0.0.1", "127.0.0.1")
  both("192.0.048.1", "", "", "")
  both("4294967296", "", "", "")
  lifted <- "fe80:abcd:0000:0000:0000:0000:0000:0001"
  both("fe80:abcd::1", lifted, "", lifted)

  # Trailing whitespace is not a glibc divergence: glibc agrees with Apple, and
  # musl is the one that differs.
  space <- read("127.0.0.1 ")
  expect_identical(
    space[c("aton", "aton_glibc", "aton_musl")],
    c(aton = "127.0.0.1", aton_glibc = "127.0.0.1", aton_musl = "")
  )
  expect_false(any(nzchar(space[c(
    "pton", "pton_glibc", "pton_musl",
    "getaddrinfo", "getaddrinfo_glibc", "getaddrinfo_musl"
  )])))
})

test_that("the Linux dialects keep the shape of the other parsers", {
  for (dialect in linux_dialects) {
    read <- dialect_fn(dialect)
    expect_length(read(character()), 0L)
    expect_true(is_raddr_address(read(character())), info = dialect)
    expect_true(all(is.na(read(c(NA, "", "example.com")))), info = dialect)
    expect_error(read(1), class = "vctrs_error_cast")
  }
  # A colon after whitespace is still IPv4 to an `inet_aton` that stops there.
  # Not a measured literal: both answers are derived from the recorded
  # `1.2.3.4 x` row of ipv4-libc-{glibc,musl}.csv, which glibc's `inet_aton`
  # reads as 1.2.3.4 and musl's rejects.
  expect_identical(bare(addr_aton_glibc("1.2.3.4 :5")), "1.2.3.4")
  expect_identical(bare(addr_aton_musl("1.2.3.4 :5")), "")
})
