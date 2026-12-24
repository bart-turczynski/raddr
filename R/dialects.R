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
#'     `inet_pton()` accepts, although the two are often conflated.}
#'   \item{`addr_whatwg()`}{The WHATWG URL host parser -- what browsers do. Hex
#'     and octal parts, one to four parts with the last filling the remainder,
#'     and one trailing dot dropped, so `1.2.3.` is `1.2.0.3`. Values above
#'     2^32 - 1 are rejected rather than wrapped.}
#' }
#'
#' @section In reality:
#'
#' \describe{
#'   \item{`addr_pton()`}{Apple `inet_pton()`. Four decimal parts, leading zeros
#'     allowed and ignored, so `0177.0.0.1` is **177.0.0.1** and not
#'     `127.0.0.1`.}
#'   \item{`addr_aton()`}{Apple `inet_aton()`. Hex, octal and short forms, and
#'     three quirks worth knowing: a whole-host number is truncated to 32 bits
#'     rather than rejected, so `4294967296` is `0.0.0.0`; parsing stops at the
#'     first whitespace character and ignores the rest, so `1.2.3.4 junk` is an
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
#'     the opposite precedence, which is the whole reason `192.0.048.1` reaches
#'     a host under curl that a browser refuses to dial. It is an Apple
#'     reading.}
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
#' return a bare address, so a rejected input comes back as `NA` with no reason
#' attached. The total, outcome-bearing form -- every reading at once, with the
#' reason codes -- is [addr_parse()], and its result is what [addr_reading()]
#' reads a single dialect back out of.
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
#' # One string, one machine, three different hosts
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
as_text <- function(x, arg, call) {
  if (is.null(x)) {
    return(character())
  }
  if (is.character(x) && is.object(x) && !has_shape(x) && !is_bignum(x)) {
    labels <- attr(x, "names", exact = TRUE)
    attributes(x) <- NULL
    names(x) <- labels
  }
  tryCatch(
    vec_cast(x, character(), x_arg = arg),
    vctrs_error = function(cnd) abort_not_text(cnd, x, arg, call)
  )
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
abort_not_text <- function(cnd, x, arg, call) {
  cnd$message <- paste0(
    conditionMessage(cnd), "\n",
    rlang::format_error_bullets(c(i = not_text_hint(x, arg)))
  )
  # Set here and not in vec_cast(), because a class's own cast can drop it.
  cnd$call <- rlang::error_call(call)
  class(cnd) <- c("raddr_error_type", class(cnd))
  rlang::cnd_signal(cnd)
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
  !is.na(x) & (!validEnc(x) | Encoding(x) == "bytes")
}

# Keep unreadable bytes out of both address engines, even when a dialect
# would otherwise ignore them after whitespace or inside a zone.
mask_unreadable <- function(x, unreadable = unreadable_text(x)) {
  x[unreadable] <- NA_character_
  x
}

#' @rdname dialects
#' @export
addr_strict <- function(x) {
  parse_dialect(x, rules_strict, rules_v6_paper)
}

#' @rdname dialects
#' @export
addr_whatwg <- function(x) {
  parse_dialect(x, rules_whatwg, rules_v6_paper)
}

#' @rdname dialects
#' @export
addr_pton <- function(x) {
  parse_dialect(x, rules_pton, rules_v6_libc)
}

# `inet_aton` is AF_INET by signature and has no IPv6 reading at all, so its
# IPv6 rule set is deliberately absent rather than empty. Measured rather than
# assumed, because both compositions below depend on it: see the `aton` column
# of tests/testthat/fixtures/ipv6-oracle.csv.
#' @rdname dialects
#' @export
addr_aton <- function(x) {
  parse_dialect(x, rules_aton, NULL)
}

# The compositions are written as compositions on purpose (section 3.2): if the
# precedence changes upstream, the fix here is swapping two arguments rather
# than editing a parser.
compose_dialects <- function(first, second) {
  missing <- is.na(addr_family(first))
  if (!any(missing)) {
    return(first)
  }
  vctrs::vec_assign(first, missing, vctrs::vec_slice(second, missing))
}

#' @rdname dialects
#' @export
addr_getaddrinfo <- function(x) {
  x <- read_text(x)$text
  compose_gai(addr_pton(x), addr_aton(x), x)
}

compose_gai <- function(pton, aton, input) {
  # getaddrinfo() rejects an input containing whitespace before either
  # primitive sees it, which is where the composition stops being exactly
  # "pton then aton" [verified 2026-07-26].
  #
  # The gate covers the address, not the zone ID: "fe80::1%lo0 " is accepted and
  # "fe80::1 %lo0" is not [verified 2026-07-26]. An IPv4 literal carries no "%",
  # so this is the same gate it always was for IPv4.
  gated <- gai_whitespace(input)
  gai_extract_scope(compose_dialects(
    blank_address(pton, gated), blank_address(aton, gated)
  ))
}

# The second place the composition leaks, and it is IPv6-only.
#
# Apple's getaddrinfo runs the KAME embedding in reverse: for an address in
# fe80::/10 it lifts the second hextet out into `sin6_scope_id` and clears it
# from the bytes, whether or not a zone ID was written. So `fe80:abcd::1` is
# `fe80::1` with zone 43981 to getaddrinfo and `fe80:abcd::1` with no zone to
# `inet_pton` -- one string, one machine, two different hosts, which is the IPv6
# counterpart of what `0177.0.0.1` does for IPv4 [verified 2026-07-26].
#
# raddr models this and does *not* model inet_pton's forward fold, and the
# difference between the two is the point: this transform is a pure function of
# the input, where the forward fold reads the host's interface table (section
# 3.5). An explicit zone ID still wins; the hextet is cleared either way.
gai_extract_scope <- function(a) {
  family <- field(a, "family")
  w1 <- widen_word(field(a, "w1"))
  link_local <- !is.na(family) & family == "v6" & in_link_local_block(w1)
  scope <- w1 %% 65536
  at <- which(link_local & scope != 0)
  if (!length(at)) {
    return(a)
  }
  zone <- field(a, "zone")
  zone[at] <- ifelse(is.na(zone[at]), as.character(scope[at]), zone[at])
  w1[at] <- w1[at] - scope[at]

  new_raddr_address(
    w1 = ipv4_word(w1),
    w2 = field(a, "w2"),
    w3 = field(a, "w3"),
    w4 = field(a, "w4"),
    family = family,
    zone = zone
  )
}

#' @rdname dialects
#' @export
addr_curl <- function(x) {
  # The fallback is `getaddrinfo` and not `pton`, because that is what real curl
  # reaches [measured 2026-07-28, curl 8.20.0]. For IPv4 the two are
  # indistinguishable -- once `aton` has rejected, `getaddrinfo` reduces to
  # `pton` -- so this only shows for IPv6, where `aton` rejects everything and
  # the composition IS its fallback (section 3.2).
  #
  # `addr_getaddrinfo()`'s whitespace gate rides along but can never be seen
  # through here: whitespace before the "%" is whitespace in the address text,
  # which `pton` refuses anyway, so the gate never decides a curl reading. That
  # is pinned as unobservable in test-ipv6.R rather than argued away.
  x <- read_text(x)$text
  compose_dialects(addr_aton(x), addr_getaddrinfo(x))
}

# The Linux readings (RADD-lbuwbbqs). Each libc has its own functions even where
# the two agree today, because the measurement is per libc. `linux_rules` in
# R/parse.R says what each one is.
linux_address <- function(x, dialect, call = rlang::caller_env()) {
  linux_reading(read_text(x, call = call)$text, dialect)$address
}

#' @rdname dialects
#' @export
addr_pton_glibc <- function(x) {
  linux_address(x, "pton_glibc")
}

#' @rdname dialects
#' @export
addr_aton_glibc <- function(x) {
  linux_address(x, "aton_glibc")
}

#' @rdname dialects
#' @export
addr_getaddrinfo_glibc <- function(x) {
  linux_address(x, "getaddrinfo_glibc")
}

#' @rdname dialects
#' @export
addr_pton_musl <- function(x) {
  linux_address(x, "pton_musl")
}

#' @rdname dialects
#' @export
addr_aton_musl <- function(x) {
  linux_address(x, "aton_musl")
}

#' @rdname dialects
#' @export
addr_getaddrinfo_musl <- function(x) {
  linux_address(x, "getaddrinfo_musl")
}

#' @rdname dialects
#' @export
addr_curl_glibc <- function(x) {
  linux_address(x, "curl_glibc")
}

#' @rdname dialects
#' @export
addr_curl_musl <- function(x) {
  linux_address(x, "curl_musl")
}
