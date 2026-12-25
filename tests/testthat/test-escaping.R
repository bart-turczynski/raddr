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
      function() bytes_to_addr(structure(1, class = text))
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
