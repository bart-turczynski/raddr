# Text from outside is escaped wherever raddr shows it, and returned as written
# everywhere else (#27).

# ESC, newline, carriage return, DEL and a C1 control. The C1 control shows as
# `\u0085` or `<U+0085>`, depending on the locale.
hostile <- c("a\033[31mb", "a\nb", "a\rb", "a\177b", "a\u0085b")
escaped <- c(
  "a\\\\033\\[31mb", "a\\\\nb", "a\\\\rb", "a\\\\177b",
  "a(\\\\u0085|<U\\+0085>)b"
)

has_control <- function(x) {
  code <- utf8ToInt(enc2utf8(x))
  any(code < 32L | (code >= 127L & code < 160L))
}

# `lines` holds no control character, and `pattern` shows what stood for it.
expect_escaped <- function(lines, pattern) {
  for (line in lines) {
    expect_false(has_control(line))
  }
  expect_match(lines, pattern, all = FALSE)
}

expect_prints_escaped <- function() {
  for (i in seq_along(hostile)) {
    literal <- paste0("fe80::1%", hostile[[i]])
    parsed <- addr_parse(literal)
    address <- addr_reading(parsed, "pton")
    shown <- paste0("fe80::1%", escaped[[i]])

    lines <- capture.output(print(parsed))
    expect_escaped(lines, paste0("^  pton    ", shown, " <"))
    expect_escaped(lines, paste0("^\\[1\\] \"", shown, "\"$"))
    expect_escaped(capture.output(print(address)), shown)
    expect_escaped(capture.output(utils::str(address)), shown)

    # What comes back is the text as written.
    expect_identical(addr_zone(address), hostile[[i]])
    expect_identical(addr_format(address), literal)
    expect_identical(as.character(address), literal)
    expect_identical(addr_input(parsed), literal)
  }
}

expect_messages_escaped <- function() {
  one <- addr_strict("::1")
  for (i in seq_along(hostile)) {
    text <- hostile[[i]]
    calls <- list(
      function() addr_within(one, text),
      function() addr_within(one, sprintf("%s/8", text)),
      function() addr_within(one, sprintf("::/%s", text)),
      function() addr_nat64_embeddings(one, sprintf("%s/96", text)),
      function() raddr_address(0L, 0L, 0L, 1L, text),
      function() integer_to_addr("1", text),
      function() addr_reading(addr_parse("::1"), text),
      function() addr_to_integer(one, output = text),
      # A class name can come from a file someone else wrote.
      function() addr_zone(structure(1, class = text)),
      function() addr_status(structure(1, class = text)),
      function() addr_within(one, structure(1, class = text)),
      function() integer_to_addr("1", structure(1, class = text)),
      function() bytes_to_addr(structure(1, class = text)),
      function() {
        integer_to_addr(structure(list(), class = c(text, "data.frame")))
      }
    )
    for (call in calls) {
      message <- conditionMessage(expect_error(call()))
      # The message's own bullets start new lines.
      expect_escaped(strsplit(message, "\n", fixed = TRUE)[[1L]], escaped[[i]])
    }
  }

  # A prefix that parses can still carry the whitespace around it.
  prefixes <- c("\r10.0.0.0/8", "\r2001:db8::/33", "\r64:ff9b:0:0:100::/96")
  for (prefix in prefixes) {
    message <- conditionMessage(expect_error(
      addr_nat64_embeddings(one, prefix),
      class = "raddr_error_block"
    ))
    expect_escaped(strsplit(message, "\n", fixed = TRUE)[[1L]], "\"\\\\r")
  }
}

for (locale in list(utf8_locales, "C")) {
  test_that(sprintf("printing escapes a zone, %s", locale[[1L]]), {
    with_ctype(locale, expect_prints_escaped())
  })

  test_that(sprintf("messages escape quoted text, %s", locale[[1L]]), {
    with_ctype(locale, expect_messages_escaped())
  })
}

# --- An address column in a tibble (#28) -------------------------------------
#
# pillar prints a tibble. Without it, raddr has nothing to show there.

skip_without_pillar <- function() {
  skip_if_not_installed("pillar", "1.5.1")
}

# pillar prints this class itself, so the tests do not need tibble.
address_tibble <- function(address) {
  structure(
    list(a = address, last = rep("end", length(address))),
    row.names = seq_along(address),
    class = c("tbl_df", "tbl", "data.frame")
  )
}

expect_tibble_escaped <- function() {
  for (i in seq_along(hostile)) {
    column <- address_tibble(addr_pton(paste0("fe80::1%", hostile[[i]])))
    shown <- paste0("fe80::1%", escaped[[i]])
    expect_escaped(format(column, width = 80), paste0("^1 ", shown, " end"))
    expect_escaped(
      capture.output(pillar::glimpse(column, width = 80)),
      paste0("> ", shown, "$")
    )
  }
}

for (locale in list(utf8_locales, "C")) {
  test_that(sprintf("a tibble escapes a zone, %s", locale[[1L]]), {
    skip_without_pillar()
    with_ctype(locale, expect_tibble_escaped())
  })
}

test_that("a tibble column is as wide as the text it shows", {
  # It pins how pillar lays out a table, which a new version of it may change.
  skip_on_cran()
  skip_without_pillar()
  address <- addr_pton(c("::1", "fe80::1%a\nb", NA))
  shown <- format(address_tibble(address), width = 80)
  # Right-aligned, a missing address included.
  expect_identical(
    utils::tail(shown, 3L),
    c("1          ::1 end  ", "2 fe80::1%a\\nb end  ", "3           NA end  ")
  )

  # 38 characters as written and 128 as shown: at 100 the column has no room,
  # and pillar names it below instead of cutting an address short.
  local_reproducible_output(width = 160L)
  address <- addr_pton(paste0("fe80::1%", strrep("\033", 30L)))
  narrow <- format(address_tibble(address), width = 100)
  expect_true(all(nchar(narrow) <= 100L))
  expect_false(any(grepl("fe80", narrow, fixed = TRUE)))
  expect_match(narrow, "a <addr>", fixed = TRUE, all = FALSE)
  wide <- format(address_tibble(address), width = 160)
  expect_match(wide, strrep("\\033", 30L), fixed = TRUE, all = FALSE)

  # glimpse() does cut a line, after escaping.
  cut <- capture.output(pillar::glimpse(address_tibble(address), width = 40))
  expect_false(any(vapply(cut, has_control, logical(1L))))
  expect_true(all(nchar(cut) <= 40L))
})

test_that("a tibble shows harmless addresses as pillar would by itself", {
  skip_without_pillar()
  address <- addr_pton(c("192.0.2.1", "2001:db8::1", NA, "fe80::1%eth0"))
  bare <- pillar::new_pillar_shaft_simple(format(address), align = "right")
  expect_identical(pillar::pillar_shaft(address), bare)
  expect_identical(pillar::format_glimpse(address), format(address))
})

expect_cut <- function() {
  a <- function(n) strrep("a", n)
  shown <- function(text) paste0("\"", text, "\"...")
  expect_identical(quote_text(a(200)), paste0("\"", a(200), "\""))
  expect_identical(quote_text(a(201)), shown(a(200)))

  # A character of two, three or four bytes across the limit, or right up to it.
  for (char in c("\u00fc", "\u3002", "\U0001f600")) {
    size <- nchar(char, "bytes")
    for (over in seq_len(size)) {
      text <- paste0(a(200 - size + over), char)
      expect_identical(
        quote_text(paste0(text, "z")), shown(a(200 - size + over))
      )
    }
    whole <- paste0(a(200 - size), char)
    expect_identical(quote_text(paste0(whole, "z")), shown(whole))
  }

  # A stray byte after a whole character does not divide it.
  for (char in c("\u00fc", "\u3002", "\U0001f600")) {
    whole <- paste0(a(200 - nchar(char, "bytes")), char)
    for (stray in c("\x80", "\x80\x80\x80\x80")) {
      expect_identical(cut_text(paste0(whole, stray)), whole)
    }
  }
  expect_identical(cut_text(strrep("\x80", 300)), strrep("\x80", 200))

  # Every byte is a character of its own here.
  latin1 <- paste0(a(199), "\xfc\xbf")
  Encoding(latin1) <- "latin1"
  expect_identical(quote_text(latin1), shown(paste0(a(199), "\u00fc")))
  bytes <- paste0(a(199), c("\xc3\xa9", "\xc3"))
  Encoding(bytes) <- "bytes"
  cut <- encodeString(bytes[[2L]], quote = "\"")
  expect_identical(quote_text(bytes[[1L]]), paste0(cut, "..."))

  # Text that is no UTF-8 is cut too.
  expect_identical(quote_text(paste0("\xff", a(200))), shown(
    paste0("\\xff", a(199))
  ))
  expect_identical(quote_text(c(n = NA, m = "b")), c(n = "NA", m = "\"b\""))
}

test_that("a long text is cut where it is shown, and whole characters stay", {
  with_ctype(utf8_locales, expect_cut())
})

test_that("a printed record or address cuts a long zone", {
  zone <- strrep("z", 300)
  address <- addr_pton(paste0("fe80::1%", zone))
  cut <- paste0("fe80::1%", strrep("z", 192), "...")
  local_reproducible_output(width = 300L)
  expect_identical(capture.output(print(address))[[2L]], paste("[1]", cut))
  expect_identical(format(address), paste0("fe80::1%", zone))
  expect_identical(as.character(address), paste0("fe80::1%", zone))
  expect_identical(addr_zone(address), zone)

  lines <- capture.output(print(addr_parse(paste0("fe80::1%", zone))))
  expect_false(any(grepl(strrep("z", 200), lines)))
  expect_match(lines, "^  pton    fe80::1%z+[.]{3}", all = FALSE)
})

test_that("a tibble cuts a long zone, and an ordinary one stays", {
  skip_without_pillar()
  zones <- c(strrep("z", 192), strrep("z", 193), NA)
  address <- addr_pton(ifelse(is.na(zones), NA, paste0("fe80::1%", zones)))
  full <- paste0("fe80::1%", strrep("z", 192))
  shown <- c(full, paste0(full, "..."), NA)
  expect_identical(pillar::format_glimpse(address), shown)
  expect_identical(
    pillar::pillar_shaft(address),
    pillar::new_pillar_shaft_simple(shown, align = "right")
  )
})

test_that("a cut leaves native characters whole outside UTF-8 too", {
  # Two bytes, of which the second also reads as the inside of a UTF-8 one.
  with_ctype("ja_JP.SJIS", {
    char <- rawToChar(as.raw(c(0x82, 0xa0)))
    whole <- paste0(strrep("a", 198), char)
    expect_identical(cut_text(paste0(whole, "z")), whole)
    crossing <- paste0(strrep("a", 199), char)
    expect_identical(cut_text(crossing), strrep("a", 199))
    invalid <- paste0(rawToChar(as.raw(c(0x82, 0x20))), strrep("a", 200))
    expect_identical(nchar(cut_text(invalid), "bytes"), 200L)
  })
})

test_that("errors cut a long class name, output and dialect", {
  one <- addr_strict("::1")
  text <- strrep("a", 300)
  classed <- structure(1, class = text)
  calls <- list(
    function() addr_zone(classed),
    function() addr_status(classed),
    function() addr_within(one, classed),
    function() integer_to_addr("1", classed),
    function() bytes_to_addr(classed),
    function() addr_to_integer(one, output = text),
    function() addr_reading(addr_parse("::1"), text)
  )
  for (call in calls) {
    message <- conditionMessage(expect_error(call()))
    expect_match(message, "[^a]a{200}[.]{3}")
  }

  # Not a plain text, so only its class is shown.
  others <- list(factor(text), c(x = text), stats::setNames("a", text),
                 list(text), list(text, mean),
                 structure(text, foo = mean))
  shown <- c("factor", "character", "character", "list", "list", "character")
  for (i in seq_along(others)) {
    expect_error(
      addr_reading(addr_parse("::1"), others[[i]]),
      sprintf("Got: a <%s>.", shown[[i]]),
      fixed = TRUE, class = "raddr_error_dialect"
    )
  }
})

test_that("a long text is shown in time in line with its length", {
  skip_on_cran()
  # Milliseconds of CPU time each. The limit is far above that, so that a slow
  # machine passes too.
  cpu <- function(expr) system.time(expr)[["user.self"]]
  one <- addr_strict("::1")
  long <- strrep("\u00fc", 1e6)
  classed <- structure(1, class = long)
  address <- addr_pton(paste0("fe80::1%", long))
  parsed <- addr_parse("::1")

  expect_lt(cpu(capture.output(print(address))), 5)
  expect_lt(cpu(expect_error(addr_zone(classed))), 5)
  expect_lt(cpu(expect_error(addr_to_integer(one, output = long))), 5)
  expect_lt(cpu(expect_error(addr_reading(parsed, long))), 5)
  expect_lt(cpu(expect_error(addr_reading(parsed, factor(long)))), 5)
  skip_without_pillar()
  expect_lt(cpu(pillar::format_glimpse(address)), 5)
  expect_lt(cpu(pillar::pillar_shaft(address)), 5)
})
