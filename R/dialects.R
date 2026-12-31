# The dialects. See docs/architecture.md sections 3.1 and 3.2.

#' Read an address literal under one dialect
#'
#' Fourteen functions, one per dialect. They exist because standards and
#' implementations disagree about what an IP address literal means, and raddr's
#' answer is to show you all of the readings rather than pick one.
#'
#' The dialect is chosen by calling a named function. There is deliberately no
#' `strict = FALSE` argument and no dialect knob buried in `...`: a named
#' function is harder to helpfully default away than an argument is.
#'
#' @section On paper:
#'
#' \describe{
#'   \item{`addr_strict()`}{The RFC dotted-quad grammar: exactly four decimal
#'     octets, no leading zeros, no hex, no octal, no short form. This is what
#'     Python's `ipaddress`, Go and Rust accept. It is **not** what
#'     Apple's `inet_pton()` accepts, although the two are often conflated.
#'     glibc's and musl's accept exactly this.}
#'   \item{`addr_whatwg()`}{The address part of the WHATWG URL host parser --
#'     what browsers do once a host is decoded. Hex and octal parts, one to
#'     four parts with the last filling the remainder, and one trailing dot
#'     dropped, so `1.2.3.` is `1.2.0.3`. Values above 2^32 - 1 are rejected
#'     rather than wrapped. See the next section for what comes before it.}
#' }
#'
#' @section Decode the host of a URL first:
#'
#' raddr reads address literals, not URLs. The WHATWG host parser first
#' percent-decodes the host, then applies domain-to-ASCII (IDNA, which also
#' turns full-width digits and dots into ASCII ones), and only then looks for an
#' address. `addr_whatwg()` does the last step alone: it
#' answers `NA` for `127.0.0.%31`, and `127.0.0.1` for the decoded host. curl
#' percent-decodes a host as well, and builds with IDN support also map it;
#' `addr_curl()` does neither.
#'
#' So take the host out of the URL, percent-decode it once, apply IDNA, and
#' remove the port and the brackets around an IPv6 address. Many URL parsers do
#' only some of this: curl's returns `[::1]` with its brackets. An `NA`, or the
#' status `malformed` or `not_an_address`, for a host that was not prepared this
#' way says nothing about what it names.
#'
#' @section In reality:
#'
#' \describe{
#'   \item{`addr_pton()`}{Apple `inet_pton()`. Four decimal parts, leading zeros
#'     allowed and ignored, so `0177.0.0.1` is **177.0.0.1** and not
#'     `127.0.0.1`.}
#'   \item{`addr_aton()`}{Apple `inet_aton()`. Hex, octal and short forms, and
#'     four quirks worth knowing: a whole-host number is truncated to 32 bits
#'     rather than rejected, so `4294967296` is `0.0.0.0`; a part of a dotted
#'     literal wraps at 64 bits before its range is checked, so
#'     `1.18446744073709551617` is `1.0.0.1`; parsing stops at the first
#'     whitespace character and ignores the rest, so `1.2.3.4 junk` is an
#'     address; and a digitless `0x` is tolerated in any part but the last.
#'     `inet_aton()` is `AF_INET` by signature, so it rejects **every** IPv6
#'     literal.}
#' }
#'
#' Both say *Apple* rather than POSIX or BSD, and that is load-bearing. Measured
#' across Apple, glibc and musl on 2026-07-29, there is no reality-side reading
#' the three libcs agree on: glibc and musl `inet_pton()` **reject** every
#' leading zero above, and their `inet_aton()` rejects every overflow rather
#' than wrapping it. A function whose answer varied with the host would not be
#' one, so these two, `addr_getaddrinfo()` and `addr_curl()` always mean Apple,
#' on every machine. The next section has the Linux readings.
#'
#' @section In reality, on Linux:
#'
#' Eight more functions read a literal as glibc and musl do. They too answer the
#' same on every machine: the name says which libc is meant.
#'
#' \describe{
#'   \item{`addr_pton_glibc()`, `addr_pton_musl()`}{Accept exactly what
#'     `addr_strict()` accepts. A leading zero is a rejection, and so is any
#'     zone ID.}
#'   \item{`addr_aton_glibc()`, `addr_aton_musl()`}{Hex, octal and short forms,
#'     as Apple reads them, but `4294967296` and a digitless `0x` are rejected.
#'     glibc stops at the first whitespace character, as Apple does, so
#'     `1.2.3.4 junk` is an address to it. musl rejects that literal.}
#'   \item{`addr_getaddrinfo_glibc()`, `addr_getaddrinfo_musl()`}{`pton`,
#'     falling back to `aton`, behind the same whitespace rule as Apple's. So
#'     `0177.0.0.1` is `127.0.0.1` here and `177.0.0.1` under Apple. They lift
#'     no scope: `fe80:abcd::1` stays as written. They do read zones, by the
#'     rules below.}
#'   \item{`addr_curl_glibc()`, `addr_curl_musl()`}{Model curl 8.5.0 on Ubuntu
#'     24.04 and curl 8.24.0 with c-ares on Alpine 3.25 respectively. The
#'     latter reads `192.0.048.1` as `192.0.48.1` and accepts `1.2.3.4.`.
#'     Results can vary with the curl build: its version and resolver backend
#'     (threaded `getaddrinfo()` or c-ares) matter, not only the libc, and
#'     Alpine 3.20's curl 8.14.1 rejects `1.2.3.4.`. For zones and whitespace,
#'     which the URL probe cannot measure, these use the corresponding
#'     Linux `getaddrinfo` rules.}
#' }
#'
#' A Linux `getaddrinfo()` takes a **numeric** zone, up to 4294967295, on any
#' address. It takes a zone **name** only on an address in `fe80::/10` or a
#' multicast address of link-local scope such as `ff02::1`; glibc takes one on
#' interface-local multicast such as `ff01::1` as well, and musl does not. An
#' empty zone, a larger number and a zone containing whitespace are rejected (of
#' whitespace, only a space was measured).
#'
#' **A name must also exist on the host.** A real `getaddrinfo()` rejects
#' `fe80::1%eth0` on a machine that has no `eth0`. raddr cannot look, so it
#' accepts the name and keeps it in [addr_zone()]: read that answer as "accepted
#' where the interface exists".
#'
#' @section IPv6:
#'
#' The shape of the disagreement inverts. The two paper dialects agree about
#' IPv6 on every measured input, and all of the divergence is on the reality
#' side:
#'
#' \describe{
#'   \item{Leading zeros}{A hextet is four hex digits on paper. Apple
#'     `inet_pton()` counts only the *significant* four and lets the zeros run
#'     as wide as they like, so `0000000000001::` is `1::` where `strict` and
#'     `whatwg` reject. The dotted-quad tail splits the same way.}
#'   \item{The zone ID}{The paper dialects have none: RFC 4291's grammar does
#'     not admit one and the WHATWG parser rejects `%`. The Apple dialects
#'     accept a zone on any address and resolve nothing, so `%bogus0` parses.
#'     The zone is stored beside the bits and read with [addr_zone()]; it never
#'     enters the address and never affects equality.}
#'   \item{`fe80::/10`}{`addr_getaddrinfo()` lifts the second hextet of a
#'     link-local address out into the zone and clears it, zone ID or not, so
#'     `fe80:abcd::1` is `fe80::1` with zone `43981` -- while `addr_pton()`
#'     leaves it alone. One string, one machine, two different hosts.
#'     `addr_curl()` goes with `getaddrinfo`, because that is the entry point
#'     curl reaches.}
#' }
#'
#' Apple `inet_pton()` also does the reverse, writing a resolved interface index
#' *into* the second hextet. raddr deliberately does not reproduce that: the
#' index comes from the host's interface table, so it is not a function of the
#' input, and raddr is pure and offline. [addr_parse()] marks the `pton` reading
#' of such a literal with the reason code `zone_fold_host_dependent` instead.
#'
#' With an empty zone, `addr_pton()` clears the second hextet of a link-local
#' address just as Apple does. No interface lookup is needed.
#'
#' The lift is Apple's own, measured 2026-07-29. glibc and musl do not
#' perform it -- `fe80:abcd::1` stays `fe80:abcd::1` there -- and their
#' `inet_pton()` takes no zone ID at all, so the fold cannot arise either. That
#' makes `addr_getaddrinfo()` and `addr_curl()` Apple readings across the whole
#' of `fe80::/10` rather than at its edges. Outside that block there is nothing
#' to lift.
#'
#' @section Compositions:
#'
#' `addr_getaddrinfo()` and `addr_curl()` are precedence orderings over the
#' reality primitives, not parsers in their own right:
#'
#' \describe{
#'   \item{`addr_getaddrinfo()`}{`pton`, falling back to `aton`. Whitespace is
#'     the one place the composition leaks: `getaddrinfo()` rejects an input
#'     containing whitespace outright, where bare `aton` would accept it.}
#'   \item{`addr_curl()`}{`aton`, falling back to **`addr_getaddrinfo()`** --
#'     the opposite precedence, which is why `0177.0.0.1` is `127.0.0.1` here
#'     and `177.0.0.1` under `addr_getaddrinfo()`. It is an Apple
#'     reading. Real curl refuses a URL with whitespace anywhere in the host,
#'     so this rejects any literal that contains some, in a zone ID too. Any
#'     other zone ID follows `addr_getaddrinfo()`, and there curl's URL layer
#'     differs: curl 8.7.1 refuses an empty zone ID and one of more than 15
#'     characters, and reads `::1%lo0%en0`.}
#' }
#'
#' The asymmetry in that second fallback is not a slip. curl's URL layer
#' normalizes a numeric host itself, `aton`-style, and hands the resolver
#' whatever is left, so the fallback is the resolver entry point rather than the
#' bare parser under it. For IPv4 the distinction is invisible, because
#' `getaddrinfo()` reduces to `pton` once `aton` has rejected. For IPv6 it is
#' the whole composition: `aton` rejects every IPv6 literal, so `fe80:abcd::1`
#' is `fe80::1` with zone `43981` under `addr_curl()`, exactly as under
#' `addr_getaddrinfo()`.
#'
#' @section What these do not give you:
#'
#' These are shortcuts for a caller who has already chosen a dialect. They
#' return a bare address, and that leaves two things out:
#'
#' * **Why there is no address.** `999.1.1.1` is an address that failed, and
#'   `example.com` never looked like one. Both come back as `NA`.
#' * **That the spelling was unusual.** `addr_whatwg("2024")` returns
#'   `0.0.7.232` with no note that other systems read no address there.
#'
#' [addr_parse()] says both. It holds the four stored readings at once with
#' their outcomes and reason codes, and [addr_reading()] and [addr_outcome()]
#' answer for any dialect on this page. Its help also says what counts as an
#' attempt at an address.
#'
#' @section Provenance:
#'
#' The reality dialects and `addr_getaddrinfo()` were measured against Apple
#' libc on macOS Darwin 25.4.0 arm64 on 2026-07-26. `addr_curl()`'s precedence
#' was measured against real curl 8.20.0 on 2026-07-28 -- until then it was
#' derived from the other two rather than run, and the IPv6 half of it was
#' wrong. `data-raw/oracle-ipv4.py` and `data-raw/oracle-tools.R` regenerate the
#' measurements; `tests/testthat/test-ipv4.R` holds them as the divergence
#' table.
#'
#' The same corpus was run under glibc 2.36 and musl 1.2.5 on 2026-07-29 by
#' `data-raw/oracle-libc-linux.sh`, and its zone questions were extended on
#' 2026-12-13. The six Linux libc functions model those recordings, and
#' `tests/testthat/test-libc.R` checks them against every recorded row.
#' The Linux curl readings use separate probes from
#' `data-raw/oracle-curl-linux.R` run on 2026-12-18 and reproduced on
#' 2026-12-21 by `data-raw/oracle-curl-linux.sh`, which records each build's
#' image, libc, curl version and resolver backend in
#' `tests/testthat/fixtures/curl-provenance.dcf`.
#'
#' @param x A character vector of address literals. A class on it is ignored, a
#'   factor is read by its labels, and `NULL` is an empty vector. Anything else,
#'   a number or a list included, is an error of class `raddr_error_type`.
#'
#' @return A `raddr_address` vector, `NA` where the dialect rejects the input.
#'   As in [addr_parse()], every dialect rejects strings marked `"bytes"` or
#'   invalid in their declared encoding, leaving other elements unchanged.
#'
#' @examples
#' # One string, one machine, three different answers
#' addr_strict("0177.0.0.1")
#' addr_whatwg("0177.0.0.1")
#' addr_pton("0177.0.0.1")
#'
#' # curl reaches a host a browser refuses to dial
#' addr_whatwg("192.0.048.1")
#' addr_curl("192.0.048.1")
#'
#' # inet_aton truncates a whole-host number instead of rejecting it
#' addr_aton("4294967296")
#'
#' # Two libc entry points, one machine, two different IPv6 hosts -- and curl
#' # reaches the one that lifts the scope
#' addr_pton("fe80:abcd::1")
#' addr_getaddrinfo("fe80:abcd::1")
#' addr_curl("fe80:abcd::1")
#'
#' # The same C function, three libcs
#' addr_aton("4294967296")
#' addr_aton_glibc("4294967296")
#' addr_aton_glibc("127.0.0.1 ")
#' addr_aton_musl("127.0.0.1 ")
#' addr_getaddrinfo("0177.0.0.1")
#' addr_getaddrinfo_glibc("0177.0.0.1")
#'
#' # NA for a failed address and for a name alike; addr_parse() tells them apart
#' addr_strict(c("999.1.1.1", "example.com"))
#' addr_outcome(addr_parse(c("999.1.1.1", "example.com")), "strict")
#'
#' # The zone travels beside the bits, so it does not affect equality
#' addr_pton("fe80::1%lo0") == addr_pton("fe80::1%en0")
#' addr_zone(addr_pton("fe80::1%lo0"))
#'
#' @name dialects
NULL

# The one entrance for text: every reader and `addr_parse()` starts here, so
# they cannot disagree about what counts as text. `input` is the text as given,
# `unreadable` marks the elements R cannot read as characters, and `text` is
# what the grammars see. An error names `call`, the function the caller used.
read_text <- function(x, arg = "x", call = rlang::caller_env()) {
  input <- as_text(x, arg, call)
  unreadable <- unreadable_text(input)
  list(
    input = input,
    text = mask_unreadable(input, unreadable),
    unreadable = unreadable
  )
}

# Whatever R stores as character is text, whichever class it carries, and the
# class goes. Attributes are read with attr() rather than names() or dim(),
# which a class may define for itself. Everything else is vctrs' decision: a
# factor and an untyped `NA` convert, and a number or a list does not.
as_text <- function(x, arg, call, hint = not_text_hint(x, arg)) {
  if (is.null(x)) {
    return(character())
  }
  if (is.character(x) && is.object(x) && !has_shape(x) && !is_bignum(x)) {
    attributes(x) <- NULL
  }
  text <- tryCatch(
    vec_cast(x, character(), x_arg = arg),
    vctrs_error = function(cnd) {
      abort_not_text(escape_cast_error(cnd, x, arg, "character"), hint, call)
    }
  )
  # Names kept here would be stored inside the parse record, whose fields then
  # have two types: one with names and one without (#34).
  unname(text)
}

has_shape <- function(x) {
  length(attr(x, "dim", exact = TRUE)) > 1L
}

# bignum keeps its digits as character, and they are still a number: read as
# text, 2^32 + 1 would be the 0.0.0.1 that `inet_aton` makes of it.
is_bignum <- function(x) {
  inherits(x, "bignum_vctr")
}

# vctrs' own condition, so whoever catches its classes still does, with
# raddr's class and what to do instead.
abort_not_text <- function(cnd, hint, call) {
  cnd$message <- paste0(
    conditionMessage(cnd), "\n",
    rlang::format_error_bullets(c(i = hint))
  )
  # Set here and not in vec_cast(), because a class's own cast can drop it.
  cnd$call <- rlang::error_call(call)
  class(cnd) <- c("raddr_error_type", class(cnd))
  rlang::cnd_signal(cnd)
}

# Only the type named by the condition counts. A method can cast a part of
# the argument or give its own message, with its own line breaks and colors.
escape_cast_error <- function(cnd, x, arg, to) {
  if (inherits(cnd, "vctrs_error_scalar_type")) {
    # Here vctrs can show every class, separated by slashes.
    label <- paste(class(cnd$actual), collapse = "/")
    change <- cast_label_needs_escape(c(class(cnd$actual), label), cnd$message)
  } else if (inherits(cnd, "vctrs_error_incompatible_type")) {
    change <- cast_type_needs_escape(cnd$x, cnd$message) ||
      cast_type_needs_escape(cnd$y, cnd$message)
  } else {
    return(cnd)
  }
  if (!change) {
    return(cnd)
  }
  cnd$message <- sprintf(
    "Can't convert `%s` <%s> to <%s>.", arg, escape_text(class(x)[[1L]]), to
  )
  # A lossy cast builds its header and body from the original values. Keep
  # those values for the restart and use the new message for display only.
  if (inherits(cnd, "vctrs_error_cast_lossy")) {
    cnd$header <- cast_error_header
    cnd$body <- character()
  }
  cnd
}

cast_error_header <- function(cnd, ...) {
  cnd$message
}

# Look at the parts of the type, without calling any of its methods again.
# A list_of indents its prototype, so a line break in a name need not appear
# verbatim. Check the prototype itself, including any data frame columns.
cast_type_needs_escape <- function(x, message = NULL) {
  if (inherits(x, "vctrs_list_of") &&
      (is.null(message) || grepl("list_of<", message, fixed = TRUE))) {
    return(cast_type_needs_escape(attr(x, "ptype", exact = TRUE)))
  }
  # I() adds AsIs before the class that vctrs shows inside it.
  label <- if (inherits(x, "AsIs")) class(x) else class(x)[[1L]]
  if (is.null(message) && is.data.frame(x)) {
    columns <- unclass(x)
    if (any(vapply(columns, cast_type_needs_escape, logical(1L)))) {
      return(TRUE)
    }
    label <- c(label, names(columns))
  } else if (inherits(x, "POSIXt")) {
    label <- c(label, attr(x, "tzone", exact = TRUE))
  } else if (inherits(x, "difftime")) {
    label <- c(label, attr(x, "units", exact = TRUE))
  }
  cast_label_needs_escape(label, message)
}

# The condition can carry a method's own message, with no type in it.
# Match bytes so a name that isn't valid text can still be found.
cast_label_needs_escape <- function(label, message) {
  for (part in label) {
    if (!is.character(part) || length(part) != 1L || is.na(part) ||
        identical(escape_text(part), part)) {
      next
    }
    if (is.null(message) ||
        grepl(part, message, fixed = TRUE, useBytes = TRUE) ||
        grepl(enc2utf8(part), message, fixed = TRUE, useBytes = TRUE)) {
      return(TRUE)
    }
  }
  FALSE
}

# vec_cast() for a function that shows vctrs' error as its own. The handler runs
# before the stack is unwound, so that vctrs::allow_lossy_cast() around the
# caller still finds the restart it needs. An error in the argument itself comes
# first, and is not the cast's.
cast_argument <- function(x, to, arg, call = rlang::caller_env()) {
  force(x)
  withCallingHandlers(
    vec_cast(x, to, x_arg = arg, call = call),
    vctrs_error = function(cnd) {
      shown <- escape_cast_error(cnd, x, arg, typeof(to))
      if (!identical(shown, cnd)) {
        rlang::cnd_signal(shown)
      }
    }
  )
}

not_text_hint <- function(x, arg) {
  if (is_raddr_address(x)) {
    return(sprintf("`%s` is an address; `addr_format()` gives its text.", arg))
  }
  if (is_raddr_parse(x)) {
    return(sprintf("`%s` is already read; `addr_input()` gives its text.", arg))
  }
  if (is.data.frame(x)) {
    return("Pass one of its columns.")
  }
  if (has_shape(x)) {
    return("Pass a vector, without dimensions.")
  }
  if (is.numeric(x) || is_bignum(x)) {
    return("Use `integer_to_addr()` to read a number as an address.")
  }
  "Pass a character vector of address literals."
}

# Text R itself cannot read as characters: invalid in its declared encoding, or
# marked "bytes". A genuine NA is not unreadable; it is missing.
unreadable_text <- function(x) {
  mark <- Encoding(x)
  bad <- !validEnc(x) | mark == "bytes"
  # In a multibyte locale other than UTF-8, `validEnc()` asks the C library,
  # and macOS calls a stray byte valid in Shift-JIS, EUC-JP and GBK, among
  # others, where R's own regex functions then stop at it. Converting the text
  # finds it, and also refuses the few vendor characters `iconv()` lacks (#25).
  session <- l10n_info()
  if (session$MBCS && !session$`UTF-8`) {
    bad <- bad | (mark == "unknown" & is.na(iconv(x, "", "UTF-8")))
  }
  !is.na(x) & bad
}

# Keep unreadable bytes out of both address engines, even when a dialect
# would otherwise ignore them after whitespace or inside a zone.
mask_unreadable <- function(x, unreadable = unreadable_text(x)) {
  x[unreadable] <- NA_character_
  x
}

# Does R drop the top bit of an unmarked byte above 0x7f in this session? In
# the C locale, and in code page 20127, Windows does, in `iconv()` and
# `enc2utf8()`, so that b1 becomes the digit 1 (#30). Every other session gives
# `NA` or a character that is not ASCII. The same test is in pslr (pslr#27).
drops_top_bit <- function() {
  identical(iconv(rawToChar(as.raw(0xb1)), from = "", to = "UTF-8"), "1")
}

# The elements such a session must not convert: unmarked, with a byte that
# stands for no character there. Ask before the conversion, never after it.
untranslatable <- function(x) {
  if (!drops_top_bit()) {
    return(logical(length(x)))
  }
  Encoding(x) == "unknown" &
    grepl("[\\x80-\\xff]", x, perl = TRUE, useBytes = TRUE)
}

# Text for the decoders in R/encoding.R and R/integer.R: NA where it cannot be
# read, and the rest all in UTF-8, so that no element changes how R's regex
# functions read another (#26). In the C locale on Linux and macOS an unmarked
# high byte becomes its escape, "<ff>", which no decoder accepts. The readers
# above cannot use this, because a zone ID keeps its own bytes.
decoder_text <- function(x) {
  # ASCII is almost all real input and needs none of this.
  at <- grep("[\\x80-\\xff]", x, perl = TRUE, useBytes = TRUE)
  if (length(at)) {
    text <- x[at]
    unreadable <- unreadable_text(text) | untranslatable(text)
    x[at] <- enc2utf8(mask_unreadable(text, unreadable))
  }
  x
}

# trimws(x), in time in line with the length of the text. The lookbehind lets
# the second pattern start only at the first character of a run, which is where
# the leftmost match of trimws()'s own pattern starts, so the results are equal.
trim_space <- function(x) {
  x <- sub("^[ \t\r\n]+", "", x, perl = TRUE)
  sub("(?<![ \t\r\n])[ \t\r\n]+\\z", "", x, perl = TRUE)
}

# What each dialect is, and how two readings combine, is in R/readers.R.
#' @rdname dialects
#' @export
addr_strict <- function(x) {
  read_address(x, "strict")
}

#' @rdname dialects
#' @export
addr_whatwg <- function(x) {
  read_address(x, "whatwg")
}

#' @rdname dialects
#' @export
addr_pton <- function(x) {
  read_address(x, "pton")
}

#' @rdname dialects
#' @export
addr_aton <- function(x) {
  read_address(x, "aton")
}

#' @rdname dialects
#' @export
addr_getaddrinfo <- function(x) {
  read_address(x, "getaddrinfo")
}

#' @rdname dialects
#' @export
addr_curl <- function(x) {
  read_address(x, "curl")
}

#' @rdname dialects
#' @export
addr_pton_glibc <- function(x) {
  read_address(x, "pton_glibc")
}

#' @rdname dialects
#' @export
addr_aton_glibc <- function(x) {
  read_address(x, "aton_glibc")
}

#' @rdname dialects
#' @export
addr_getaddrinfo_glibc <- function(x) {
  read_address(x, "getaddrinfo_glibc")
}

#' @rdname dialects
#' @export
addr_pton_musl <- function(x) {
  read_address(x, "pton_musl")
}

#' @rdname dialects
#' @export
addr_aton_musl <- function(x) {
  read_address(x, "aton_musl")
}

#' @rdname dialects
#' @export
addr_getaddrinfo_musl <- function(x) {
  read_address(x, "getaddrinfo_musl")
}

#' @rdname dialects
#' @export
addr_curl_glibc <- function(x) {
  read_address(x, "curl_glibc")
}

#' @rdname dialects
#' @export
addr_curl_musl <- function(x) {
  read_address(x, "curl_musl")
}
