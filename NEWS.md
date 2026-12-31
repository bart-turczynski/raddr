# raddr 0.1.2.9000

* `%in%`, `match()`, `merge()`, `setdiff()` and `intersect()` now compare addresses as `==` does, without the zone. This needs R 4.2.0 or later; `vctrs::vec_in()` does it on every version (#32).
* Printing an `addr_parse()` result, and errors that quote an argument, now escape control characters; an `ESC` in a zone ID reached the terminal (#27).
* An address column in a `tibble`, or in `pillar::glimpse()`, now escapes control characters in a zone ID too; pillar is new in `Suggests` (#28).
* `addr_aton()`, `addr_getaddrinfo()` and `addr_curl()` now reject a long number with an invalid digit anywhere; `example` plus 34 zeros was read as `0.0.0.0` (#10).
* `addr_aton()`, `addr_getaddrinfo()` and `addr_curl()` now wrap a part of a dotted literal at 64 bits, as Apple does: `1.18446744073709551617` is `1.0.0.1`, not `NA` (#24).
* `addr_curl()` now rejects whitespace anywhere in an address, with code `whitespace`, as real curl does; `127.0.0.1 x` was read as `127.0.0.1` (#14).
* When `addr_parse()` finds an address before whitespace, as in `1.2.3.4 junk`, dialects that refuse it are now `rejected` with code `whitespace`, not `not_an_address` (#16).
* `addr_within()`, `addr_within_any()` and `addr_nat64_embeddings()` now refuse a block with a stray byte as a `raddr_error_block`, with its `row`; it was a plain R error (#31).
* One unmarked non-ASCII byte no longer stops a whole call. On macOS in a non-UTF-8 multibyte locale, text that cannot be converted to UTF-8 is now rejected with `invalid_encoding` (#25).
* `hex_to_addr()`, `binary_to_addr()` and `integer_to_addr()` return `NA` for an unreadable element, and no longer stop or warn; `binary_to_addr()` could read a 32-byte one as `128.0.0.0` (#26).
* `?addr_parse` and `vignette("introduction")` now say what counts as an attempt at an address; `?addr_codes_registry` lists every reason code (#21).
* `addr_parse()` and the Linux readers now accept any classed character vector, as the other readers did, and drop the class; `addr_parse(NULL)` is an empty record (#11).
* Input that is not text is now also a `raddr_error_type` error, and the message says what to do instead (#11).
* `addr_strict()`, `addr_whatwg()`, `addr_pton()`, `addr_aton()`, `addr_getaddrinfo()` and `addr_curl()` now reject a character matrix, as the other readers did (#11).
* All single-dialect functions now return `NA` for invalid text and bytes-marked strings. Parse accessors handle text that becomes unreadable after a locale change (#7).
* New `addr_curl_glibc()` and `addr_curl_musl()` model measured Linux curl builds. Parse accessors accept both dialect names (`RADD-urbcmpck`).
* `addr_parse()` records now compare by input spelling. `sort()` keeps every row by default, including missing inputs (#8).
* `addr_parse()` rejects invalid text and bytes-marked strings row by row, with code `invalid_encoding` in every dialect, and keeps the other rows' readings; `raddr_error_encoding` is gone (#4).
* `addr_pton()` now clears the second hextet of `fe80::/10` literals with an empty zone, matching Apple (`RADD-zwfkastt`).
* New parse code `zone_fold_host_dependent` marks accepted `pton` readings of zoned `fe80::/10` literals, so a non-empty `addr_codes()` no longer implies rejection; test `addr_outcome()` (`RADD-kpysgnpr`).
* New `addr_pton_glibc()`, `addr_aton_glibc()`, `addr_getaddrinfo_glibc()` and three `_musl` counterparts read literals as Linux does; the accessors take the same names as `dialect`. `addr_pton()` and its siblings stay Apple's (`RADD-lbuwbbqs`).
* New parse codes `bad_zone` and `zone_scope_not_permitted` explain zone IDs that the glibc and musl `getaddrinfo` dialects reject (`RADD-lbuwbbqs`).
* The bundled IANA registries are refreshed (retrieved 2026-12-13): their `rfc` values now read like `[RFC 791, Section 3.2]`, and no classification changes (`RADD-vrgkuyxk`).
* raddr now requires R >= 4.1.0, up from 4.0.0 (`SEOR-lavybtkr`).
* `addr_registry_outdated()`'s help says what `TRUE` means: the older of two IANA dates is over `max_age` days old, which need not mean your copy is behind (`RADD-poetjkbw`).
* `addr_global_reachability()` now returns `NA`, not `FALSE`, for every multicast address: IANA states no reachability for `224.0.0.0/4` or `ff00::/8` (`RADD-pjbkihtb`).
* `addr_global_reachability()`'s help lists all four special-purpose blocks that answer `NA`, 6to4 and Teredo included.
* The documentation site moved to <https://bart-turczynski.gitlab.io/raddr/> (`SEOR-hcmtspmv`).
* New `addr_multicast()` reads the scope (RFC 7346 §2) and the flags (RFC 4291 §2.7) of an IPv6 multicast address, one data frame row per address (`RADD-cqfksxyi`).
* New `vignette("why-raddr")` shows where IP address parsers disagree, with measured divergence tables.
* `?dialects` and the vignettes now say that raddr neither percent-decodes a host nor applies IDNA, and what a host from a URL must look like (#37).
* `addr_parse()` drops names from its input. A record made from a named vector could not be combined or compared with another (#34).
* `addr_registry_snapshot()` returns a new id for the refreshed registries. A very long part with a wrong digit has code `not_a_number`, no longer `out_of_range` (#43).
* `integer_to_addr()` reads a number with a class, such as `hexmode` or `I()`, by its value. It read the text, which could be another number or `NA` (#36).
* `addr_within()` with a block per address now takes time in proportion to the rows. The time grew with the square of the rows (#35).
* `addr_classify()` records now have one key for `==`, `<`, `sort()`, `order()`, `unique()`, `is.na()` and, from R 4.2.0, `%in%`. `sort()` dropped every row, and no missing address was `NA` (#33).
* `?raddr_address` and `vignette("introduction")` say how to group rows by address: base `split()`, `ave()`, `table()` and `tapply()` need `format(x)` (#38).
* `addr_embedded_kind()`, `addr_embeddings()` and `addr_classify()` no longer report ISATAP for a multicast address, which has no interface identifier (#40).
* An address with a port, such as `1.2.3.4:80`, now has code `bad_hextet`, not `bad_embedded_ipv4`. The help for `empty_part` and `trailing_dot` covers whitespace under `aton` (#41).
* `raddr_address()` reads a word left out as 0, stops when `family` is left out or an IPv4 address has other bits set, and tells `v6` from `v6_4in6` by the bits (#39).
* `hex_to_addr()` and `binary_to_addr()` give a `raddr_error_type` for the wrong type, and so do `bytes_to_addr()` and `integer_to_addr()` for an address or a data frame (#39).
* `hex_to_addr()` reads whitespace before `0x`, a missing embedding is `NA` as text, and the zone of Apple's scope lift no longer depends on `options(scipen)` (#39).
* `?addr_classify` shows how to write the codes and embeddings to a CSV file; `write.csv()` leaves out their text (#39).
* `?dialects` says where `addr_curl()` differs from curl on a zone ID: an empty one, one of more than 15 characters, and two in one address (#42).
* `addr_embeddings()` and `addr_classify()` now report both IPv4 addresses of a 6to4 address with an ISATAP interface identifier, 6to4 first; `addr_embedded_kind()` stays `6to4` (RFC 5214 §6.1) (#49).
* `addr_embedded_kind()` and `addr_embeddings()` report no ISATAP in `2001:10::/28`, `2001:20::/28`, `2001:30::/28` and `5f00::/16`, whose standards give those bits another meaning (#51).
* `vignette("edge-cases")` has a new section on IPv4 addresses inside IPv6 ones: where each form stores them, and what an empty answer means (#52).
* `?addr_registry_outdated` says that a copy with every IANA edit often gives `TRUE`, and what a larger `max_age` changes (#47).
* `integer_to_addr()` and functions that take blocks read a text in time proportional to its length. Errors and printed `addr_parse()` records show the first 200 bytes of a longer text.
* An address column in a `tibble`, a printed address, and errors that name a class, `output` or `dialect` also show the first 200 bytes of a longer text; `format()` keeps it whole (#58).
* The readers and `raddr_address()` now escape and shorten class names in conversion errors as they do in other errors (#59).
* `?addr_global_reachability` says that `TRUE` doesn't mean that somebody holds the address, and where IANA lists what is assigned (#65).

# raddr 0.1.2

First published release. 0.1.0 and 0.1.1 were tagged during development, on
2026-07-31 and 2026-08-02, and neither was submitted anywhere; 0.1.2 supersedes
both and is the version to install. Everything in the notes below is present
here.

* `URL:` and `BugReports:` name the GitLab repository. They previously named a GitHub account that no longer exists, so both fields resolved to 404.
* The reason-code table's `since` column reads `0.1.2`, the first obtainable release; exports, the six dialects and the reason codes are otherwise identical to 0.1.1.

# raddr 0.1.1

Tagged during development on 2026-08-02 and never submitted anywhere.
Everything in the 0.1.0 notes below is present here. The difference from 0.1.0
is two dependency floors that the 0.1.0 tag predates, one of which fixes a
silent correctness bug.

* raddr requires vctrs 0.7.0 or later. Earlier versions modify record vectors in place, so `addr_reading(p, "curl")` returned `NA` and corrupted `p` for later readings such as `"aton"`.
* raddr requires rlang 1.1.7 or later. This adds no constraint in practice, since vctrs 0.7.0 requires the same version.

# raddr 0.1.0

Tagged during development and never published. `addr_parse()` takes no mode
argument: it reports what an IP address literal means under every supported
dialect at once, with the reason codes that explain each reading, and never
collapses disagreeing sources into a single answer.

## Parsing

* `addr_parse()` returns a `raddr_parse` record carrying the input, the reading each dialect arrived at, the per-dialect outcome, and the reason codes.
* Six dialects. On paper: `addr_strict()` (RFC dotted-quad and RFC 4291 IPv6 text) and `addr_whatwg()` (WHATWG URL host parser). In reality: `addr_pton()`, `addr_aton()`, and the precedence orderings `addr_getaddrinfo()` and `addr_curl()`.
* The reality dialects model **Apple**'s `inet_pton()` and `inet_aton()`, not POSIX: glibc and musl reject Apple's decimal leading zeros and modulo-2^32 wrap.
* `addr_getaddrinfo()` and `addr_curl()` apply Apple's scope lift across all of `fe80::/10`; glibc and musl don't.
* Accessors read one field out of a parse without re-parsing: `addr_input()`, `addr_outcome()`, `addr_reading()`, `addr_codes()`, `addr_status()`, and `addr_is_divergent()` for the literals the dialects disagree about.
* `addr_codes_registry()` documents every reason code, each stating what it does and does not prove, and grades the classify codes by the force of the rule they report.

## The address type

* `raddr_address()` is a vctrs record vector holding IPv4 and IPv6 values, with `format()`, `as.character()`, comparison, equality, and combination methods.
* `addr_family()`, `addr_zone()`, `addr_expand()`, and `addr_format()` — the latter emitting RFC 5952 canonical text.

## Classification against the IANA registries

* `addr_classify()` returns a `raddr_class` record; `addr_category()`, `addr_address_space()`, and `addr_registry()` read its fields. Registry rows that say nothing are reported as such rather than guessed at, and two different `N/A`s stay distinguishable.
* `addr_global_reachability()` answers from IANA's `globally_reachable` column, else `category = "global"`, else `NA`, for an address, class or embedding: a fact, not a verdict (RFC 6052 §3.1, RFC 3056 §9, RFC 4380 §4).
* Bundled snapshots: the IANA special-purpose address registries (`2025-10-09`), the address-space pair (`2025-10-10`), the category map and the transition-mechanism table (`2026-07-27`).
* `addr_registry_version()`, `addr_address_space_version()`, `addr_category_version()`, `addr_transition_version()`, and `addr_registry_outdated()` for checking snapshot age.
* `addr_registry_snapshot()` returns one `sha256:` id for the whole vendored payload, to quote in a bug report; it pins the data independently of the package version.

## Containment, encoding, embeddings

* `addr_within()` and `addr_within_any()` test CIDR containment, comparing bits. For blocks inside other blocks, `addr_classify()` applies the longest matching prefix.
* Round-trip conversions: `addr_to_bytes()`, `addr_to_hex()`, `addr_to_binary()`, `addr_to_integer()` and their inverses.
* `addr_reverse_pointer()` builds `in-addr.arpa` and `ip6.arpa` names.
* `addr_embeddings()` and `addr_embedded_kind()` decode NAT64, Teredo, and 6to4 embeddings. Both Teredo addresses are reported: the server in the clear and the bitwise-complemented client.
* `addr_nat64_embeddings()` reads the IPv4 address embedded under a caller-supplied RFC 6052 Network-Specific Prefix, skipping the reserved u-byte at bits 64-71; every row comes back as `nat64_nsp`.

## Documentation

* Three vignettes: `introduction`, `reason-codes`, and `edge-cases`, the last with every table computed at build time rather than transcribed.

The API is not yet stable. Pure R, no network access at any point.
