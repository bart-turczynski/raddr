# Cross-language library comparison: raddr against R, Python, Go, Rust, and libc (`RADD-yrhzyotz`)

- **Status:** comparison record, 2026-12-13
- **Replication command:** `sh dev/library-comparison/replicate.sh` (verify mode; `--freeze` refreshes committed fixtures)
- **Runner:** `dev/library-comparison/run.R` inside pinned image `dev/library-comparison/Dockerfile` + `alpine:3.20` (musl) + optional macOS host (Apple libc)
- **Frozen fixtures:** `tests/testthat/fixtures/library-comparison/` (`parse-classes.csv`, `parse-corpus-summary.csv`, `classify-iana.csv`, `versions.csv`)
- **Offline pin:** `tests/testthat/test-library-comparison.R`
- **Related:** `docs/research/06-library-divergence.md` (source-read classification inventory), `docs/research/09-peer-parser-conformance.md` (macOS parser conformance run), `docs/upstream-reports/README.md`

This is a **conformance and completeness comparison**, not a speed benchmark. Every claim below was executed live against pinned runtimes inside a reproducible container and verified against the committed CSVs.

## Reproduce

From the repository root (requires Docker; macOS hosts also run the native Apple libc pass automatically):

```sh
sh dev/library-comparison/replicate.sh
```

The script builds `raddr-libcmp:latest` from `dev/library-comparison/Dockerfile` (cached after the first run), executes the full parsing and IANA classification suites across all peer libraries, runs `alpine:3.20` for musl libc, and verifies that every live table matches the committed snapshot in `tests/testthat/fixtures/library-comparison/`. Any drift exits with status 1.

## Version and provenance manifest

Recorded in `tests/testthat/fixtures/library-comparison/versions.csv`:

| Component | Version / Digest |
|---|---|
| Container OS / Arch | `Linux 7.0.14-linuxkit` (`aarch64`, Ubuntu 24.04 Noble / `rocker/r-ver:4.5.2`) |
| R | `4.5.2` |
| `raddr` | `0.1.2.9000` |
| `raddr` IANA snapshot | `sha256:bfefdbaa18c809997bae7bf4dced822d7b800db05faca39d2a59335aefeaa0f8` |
| R `ipaddress` | `1.0.4` (CRAN) |
| R `iptools` | `0.7.2` (CRAN Archive; archived on CRAN) |
| Python `ipaddress` | `Python 3.12.3` |
| Go `net` / `net/netip` | `go1.24.4 linux/arm64` |
| Rust `std::net` (stable) | `rustc 1.100.1 (20ddd0171 2026-11-25)` |
| Rust `std::net` (nightly `feature(ip)`) | `rustc 1.102.0-nightly (fb83c26bd 2026-12-12)` |
| `curl` | `curl 8.5.0` (`libcurl/8.5.0`) |
| Linux glibc | `Ubuntu GLIBC 2.39-0ubuntu8.7` |
| Linux musl | `alpine:3.20` |
| Parser corpus | 2,063 unique non-missing literals (`sha256:ead4b1299bb9...`) |
| Classification corpus | 57 canonical addresses (`sha256:a5ed663fb14a...`) |

## Method and held axes

Following the measurement discipline established in `rurl` (`measurement-traps.md`) and `robotstxtr` (`library-comparison.md`):

1. **Contract-relative scoring.** No parser is scored against a majority vote. RFC dotted-quad / RFC 4291 text is compared against `raddr`'s `strict` dialect, Python `ipaddress`, Go `net/netip`, and Rust `std::net`. Non-strict readings are matched against `raddr`'s named dialects (`whatwg`, `pton`, `aton`, `getaddrinfo`, `curl`). The glibc and musl dialects are left out of that matching: both `pton` readings accept exactly what `strict` does.
2. **Zones kept separate.** Accept-and-keep, reject, and accept-and-discard are three materially different answers; every adapter reports address bits and zone ID in separate NUL-delimited fields.
3. **Classification scored against two references.** Each library's predicates are compared against IANA's authoritative `Globally Reachable` column (`TRUE` / `FALSE` / `NA`) *and* against the library's own documented scope (e.g., Go's `IsPrivate` documents RFC 1918 + RFC 4193 only).
4. **NUL-delimited wire format and per-row error isolation.** All parser adapters communicate over raw NUL-delimited byte streams so whitespace, CR/LF, and control characters pass unaltered; R peer adapters isolate errors per row rather than wrapping a vectorized call in a single `tryCatch()`.

## Hypotheses and live outcomes

| # | Hypothesis | Outcome |
|---|---|---|
| H1 | `raddr` `strict` agrees with Python `ipaddress`, Go `net/netip`, and Rust `std::net` on every zone-free literal in the 2,063-row corpus | **Confirmed:** 0 zone-free divergences across all 2,063 literals (`strict` and Rust accept 659; Python adds 26 zoned rows; Go adds 29 zoned rows). |
| H2 | R `ipaddress` and `iptools` inherit host `inet_pton` leniency through AsioHeaders, making their parsing **OS-dependent** | **Confirmed (major finding):** On macOS (Apple libc, `09-peer-parser-conformance.md`), both accept 396 extra non-strict rows (`0177.0.0.1` -> `177.0.0.1`, `192.0.048.1` -> `192.0.48.1`, `00001::` -> `1::`). On Linux (glibc 2.39), both reject all 289 non-zone lenient rows and diverge from `strict` only on the 30 zoned rows (27 `zone_discarded`, 3 `zone_truncated_at_first_percent`). The same R code (`ipaddress::ip_address("0177.0.0.1")`) returns `177.0.0.1` on macOS and `NA` on Linux. |
| H3 | Three libc implementations (`glibc`, `musl`, `Apple`) disagree on octal, decimal leading zeros, `2^32` wrap, trailing whitespace, and IPv6 scope lifting | **Confirmed, as Apple against Linux:** On octal, decimal leading zeros, `2^32` wrap and scope lifting, glibc and musl give one answer and Apple another. Trailing whitespace is the only axis that separates glibc from musl, and there glibc agrees with Apple (see Matrix 1). |
| H4 | `raddr` matches IANA's 6-column special-purpose registries on all 57 test addresses, preserving `NA` on 6to4 (`2002::/16`) and Teredo (`2001::/32`) | **Confirmed:** 57/57 exact match on the registry columns. `addr_global_reachability()`, which is derived from them, returned `FALSE` on the multicast rows (five then, seven now), where IANA states nothing; it now returns `NA` there. |
| H5 | R `ipaddress` 1.0.4 lags recent IANA additions and misses longest-prefix-match carve-outs | **Confirmed:** Returns `is_global = TRUE` on `192.0.0.8` (dummy), `64:ff9b:1::1` (NAT64 local-use), `3fff::1` (RFC 9637 doc), and `5f00::1` (RFC 9602 SRv6 SID); returns `is_global = FALSE` on all six globally-reachable `2001::/23` carve-outs (`2001:1::1`, `2001:1::2`, `2001:3::1`, `2001:4:112::1`, `2001:20::1`, `2001:30::1`); coerces IANA `NA` on `2002::/16` to `TRUE` and on `2001::/32` to `FALSE`. |
| H6 | Python `ipaddress` exhibits runtime-version lag and IPv4-mapped inconsistency | **Confirmed:** Python 3.12.3 returns `is_global = TRUE` on `3fff::1` and `5f00::1`, coerces `2002::/16` and `2001::/32` `NA` to `is_global = FALSE`, and returns `is_private = FALSE, is_global = FALSE` for `100.64.0.1` (CGNAT) while returning `is_private = FALSE, is_global = TRUE` for `::ffff:100.64.0.1` (IPv4-mapped CGNAT). |
| H7 | Go's `net.IP` and `netip.Addr` disagree with IANA `Globally Reachable` and with each other on IPv4-mapped unspecified | **Confirmed:** `IsGlobalUnicast` returns `TRUE` on RFC 1918, CGNAT, documentation, benchmarking, ULA, and `5f00::/16`; on `::ffff:0.0.0.0`, `netip.Addr.IsUnspecified()` returns `FALSE` while `net.IP.IsUnspecified()` returns `TRUE`. |
| H8 | Rust stable `std::net` omits global/shared/reserved/benchmarking predicates, and even nightly `feature(ip)` has internal predicate disagreement | **Confirmed:** Stable `rustc 1.100.1` still lacks `is_global`, `is_shared`, `is_reserved`, `is_benchmarking`, IPv6 `is_documentation`, and `is_ipv4_mapped`. Nightly `1.102.0` `is_global()` and `is_unicast_global()` disagree on 16 of 57 rows: 11 unicast rows where `is_global()` is `FALSE` and `is_unicast_global()` is `TRUE` (`::ffff:*`, `64:ff9b:1::1`, `100::1`, `2001::1`, Teredo, 6to4, `5f00::1`), plus 5 IPv6 multicast rows (`ff01::1`, `ff02::1`, `ff05::1`, `ff08::1`, `ff0e::1`) in the opposite direction. `is_global()` also returns `TRUE` for IPv4 multicast (`224.0.0.1`, `239.0.0.1`) and deprecated `fec0::1`. |

## Matrix 1: Named parser divergence classes

Excerpt from `tests/testthat/fixtures/library-comparison/parse-classes.csv` (20 rows; `—` = reject; `[z]` = zone preserved; `[!z]` = zone silently discarded or folded into address bytes):

| Class | Input | `raddr` `strict` | `whatwg` | `pton` (Apple) | `aton` (Apple) | Python | Go | Rust | R `ipaddress` / `iptools` (Linux glibc) | glibc `pton`/`aton`/`gai` | musl `pton`/`aton`/`gai` | Apple `pton`/`aton`/`gai` |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| `canonical_v4` | `127.0.0.1` | `127.0.0.1` | `127.0.0.1` | `127.0.0.1` | `127.0.0.1` | `127.0.0.1` | `127.0.0.1` | `127.0.0.1` | `127.0.0.1` | `127.0.0.1` / `127.0.0.1` / `127.0.0.1` | `127.0.0.1` / `127.0.0.1` / `127.0.0.1` | `127.0.0.1` / `127.0.0.1` / `127.0.0.1` |
| `octal_leading_zero` | `0177.0.0.1` | — | `127.0.0.1` | `177.0.0.1` | `127.0.0.1` | — | — | — | — *(macOS: `177.0.0.1`)* | — / `127.0.0.1` / `127.0.0.1` | — / `127.0.0.1` / `127.0.0.1` | `177.0.0.1` / `127.0.0.1` / `177.0.0.1` |
| `octal_mid_octet` | `192.0.010.1` | — | `192.0.8.1` | `192.0.10.1` | `192.0.8.1` | — | — | — | — *(macOS: `192.0.10.1`)* | — / `192.0.8.1` / `192.0.8.1` | — / `192.0.8.1` / `192.0.8.1` | `192.0.10.1` / `192.0.8.1` / `192.0.10.1` |
| `non_octal_leading_zero` | `192.0.048.1` | — | — | `192.0.48.1` | — | — | — | — | — *(macOS: `192.0.48.1`)* | — / — / — | — / — / — | `192.0.48.1` / — / `192.0.48.1` |
| `hex_octet` | `0x7f.0.0.1` | — | `127.0.0.1` | — | `127.0.0.1` | — | — | — | — | — / `127.0.0.1` / `127.0.0.1` | — / `127.0.0.1` / `127.0.0.1` | — / `127.0.0.1` / `127.0.0.1` |
| `single_integer_v4` | `2130706433` | — | `127.0.0.1` | — | `127.0.0.1` | — | — | — | — | — / `127.0.0.1` / `127.0.0.1` | — / `127.0.0.1` / `127.0.0.1` | — / `127.0.0.1` / `127.0.0.1` |
| `short_two_part_v4` | `127.1` | — | `127.0.0.1` | — | `127.0.0.1` | — | — | — | — | — / `127.0.0.1` / `127.0.0.1` | — / `127.0.0.1` / `127.0.0.1` | — / `127.0.0.1` / `127.0.0.1` |
| `trailing_dot_v4` | `1.2.3.` | — | `1.2.0.3` | — | — | — | — | — | — | — / — / — | — / — / — | — / — / — |
| `u32_overflow_wrap` | `4294967296` | — | — | — | `0.0.0.0` | — | — | — | — | — / — / — | — / — / — | — / `0.0.0.0` / `0.0.0.0` |
| `trailing_space_v4` | `127.0.0.1 ` | — | — | — | `127.0.0.1` | — | — | — | — | — / `127.0.0.1` / — | — / — / — | — / `127.0.0.1` / — |
| `overwide_zero_hextet` | `00001::` | — | — | `1::` | — | — | — | — | — *(macOS: `1::`)* | — / — / — | — / — / — | `1::` / — / `1::` |
| `v6_dotted_tail_zero` | `::ffff:1.2.3.04` | — | — | `::ffff:102:304` | — | — | — | — | — *(macOS: `::ffff:102:304`)* | — / — / — | — / — / — | `::ffff:102:304` / — / `::ffff:102:304` |
| `v6_link_local_scope_lift` | `fe80:abcd::1` | `fe80:abcd::1` | `fe80:abcd::1` | `fe80:abcd::1` | — | `fe80:abcd::1` | `fe80:abcd::1` | `fe80:abcd::1` | `fe80:abcd::1` | `fe80:abcd::1` / — / `fe80:abcd::1` | `fe80:abcd::1` / — / `fe80:abcd::1` | `fe80:abcd::1` / — / **`fe80::1 %43981`** |
| `v6_zone_named` | `fe80::1%lo0` | — | — | `fe80::1` `[z]` | — | `fe80::1` `[z=lo0]` | `fe80::1` `[z=lo0]` | — | `fe80::1` `[!z]` | — / — / — | — / — / — | **`fe80:1::1`** `[!z]` / — / `fe80::1 %1` |
| `v6_zone_numeric` | `fe80::1%1` | — | — | `fe80::1` `[z]` | — | `fe80::1` `[z=1]` | `fe80::1` `[z=1]` | — | `fe80::1` `[!z]` | — / — / `fe80::1 %1` | — / — / `fe80::1 %1` | `fe80::1` `[!z]` / — / `fe80::1 %1` |
| `v6_zone_multi_percent` | `fe80::1%lo0%en0` | — | — | — | — | — | `fe80::1` `[z=lo0%en0]` | — | `fe80::1` `[!z]` | — / — / — | — / — / — | — / — / — |
| `v6_zone_empty` | `fe80::1%` | — | — | `fe80::1` | — | — | — | — | `fe80::1` `[!z]` | — / — / — | — / — / — | `fe80::1` / — / `fe80::1` |

On `v6_zone_named`, raddr's `pton` column and live Apple `inet_pton` differ on purpose. Apple writes the interface index of `lo0` into the second hextet; raddr keeps the address bits and the zone apart, because that index comes from the host's interface table. `addr_codes(p, "pton")` reports it as `zone_fold_host_dependent`, with the outcome still `ok`. The code is conditional, so `v6_zone_numeric` carries it too, although the bits agree on that row. See `docs/architecture.md` §3.5.3.

raddr also reads each class as glibc and musl do (`addr_pton_glibc()`, `addr_aton_musl()` and their siblings; the `raddr_*_glibc` and `raddr_*_musl` columns of the fixture). Those readings equal the live glibc and musl columns on all 20 rows but one. On `v6_zone_named` both containers reject `fe80::1%lo0` because their loopback is called `lo`; raddr cannot know which names a host has, so `getaddrinfo_glibc` and `getaddrinfo_musl` accept the name and keep it.

## Matrix 2: Full 2,063-literal parser corpus summary

From `tests/testthat/fixtures/library-comparison/parse-corpus-summary.csv` (Linux glibc 2.39 container):

| Peer | Accepted | Accepted (zoned) | Zone-free divergence vs `raddr strict` | Triage notes |
|---|---:|---:|---:|---|
| `raddr strict` | 659 | 0 | — | RFC dotted-quad + RFC 4291 |
| Python `ipaddress` 3.12.3 | 685 | 26 | **0** | 26 RFC 4007 single-`%` zones preserved |
| Go `net/netip` 1.24.4 | 688 | 29 | **0** | 29 zones preserved (includes 3 multi-`%` strings) |
| Rust `std::net` 1.100.1 | 659 | 0 | **0** | Exact 1:1 match with `raddr strict` |
| R `ipaddress` 1.0.4 (Linux glibc) | 689 | 0 (30 dropped) | **0** *(289 zone-free / 396 total on macOS)* | 27 `zone_discarded`, 3 `zone_truncated_at_first_percent` |
| R `iptools` 0.7.2 (Linux glibc) | 689 | 0 (30 dropped) | **0** *(289 zone-free / 396 total on macOS)* | Identical to `ipaddress` on every row |

## Matrix 3: Key IANA classification divergences (57-address live suite)

Selected rows from `tests/testthat/fixtures/library-comparison/classify-iana.csv` where libraries disagree with IANA's `Globally Reachable` column (`GR`) or with each other:

| Address | IANA Block | IANA `GR` | `raddr` `global_reachability` | R `ipaddress` `is_global` | Python 3.12 `is_global` | Go `netip` `IsGlobalUnicast` | Rust nightly `is_global` / `is_unicast_global` |
|---|---|---|---|---|---|---|---|
| `10.0.0.1` | `10.0.0.0/8` | `FALSE` | `FALSE` | `FALSE` | `FALSE` | `TRUE` *(by design)* | `FALSE` / `NA` |
| `100.64.0.1` | `100.64.0.0/10` | `FALSE` | `FALSE` | `FALSE` | `FALSE` *(also `is_private=F`)* | `TRUE` | `FALSE` / `NA` |
| `192.0.0.8` | `192.0.0.8/32` | `FALSE` | `FALSE` | **`TRUE`** | `FALSE` | `TRUE` | `FALSE` / `NA` |
| `192.0.0.9` | `192.0.0.9/32` | `TRUE` | `TRUE` | `TRUE` | `TRUE` | `TRUE` | `TRUE` / `NA` |
| `224.0.0.1` | `224.0.0.0/8` | `NA` | **`NA`** | `TRUE` | `TRUE` | `FALSE` | **`TRUE`** / `NA` |
| `::ffff:100.64.0.1` | `::ffff:0:0/96` | `FALSE` | `FALSE` | `FALSE` | **`TRUE`** | `TRUE` | `FALSE` / **`TRUE`** |
| `::ffff:0.0.0.0` | `::ffff:0:0/96` | `FALSE` | `FALSE` | `FALSE` | `FALSE` | `FALSE` *(`netip` `IsUnspec=F`, `net.IP` `=T`)* | `FALSE` / **`TRUE`** |
| `64:ff9b:1::1` | `64:ff9b:1::/48` | `FALSE` | `FALSE` | **`TRUE`** | `FALSE` | `TRUE` | `FALSE` / **`TRUE`** |
| `2001:0:4136:...` (Teredo) | `2001::/32` | `NA` | **`NA`** | `FALSE` | `FALSE` | `TRUE` | `FALSE` / **`TRUE`** |
| `2001:1::1` (PCP anycast) | `2001:1::1/128` | `TRUE` | `TRUE` | **`FALSE`** | `TRUE` | `TRUE` | `TRUE` / `TRUE` |
| `2001:3::1` (AMT) | `2001:3::/32` | `TRUE` | `TRUE` | **`FALSE`** | `TRUE` | `TRUE` | `TRUE` / `TRUE` |
| `2001:20::1` (ORCHIDv2) | `2001:20::/28` | `TRUE` | `TRUE` | **`FALSE`** | `TRUE` | `TRUE` | `TRUE` / `TRUE` |
| `2002:0808:0808::1` (6to4) | `2002::/16` | `NA` | **`NA`** | `TRUE` | `FALSE` | `TRUE` | `FALSE` / **`TRUE`** |
| `3fff::1` (RFC 9637 doc) | `3fff::/20` | `FALSE` | `FALSE` | **`TRUE`** | **`TRUE`** | `TRUE` | `FALSE` / `FALSE` |
| `5f00::1` (RFC 9602 SRv6) | `5f00::/16` | `FALSE` | `FALSE` | **`TRUE`** | **`TRUE`** | `TRUE` | `FALSE` / **`TRUE`** |
| `fec0::1` (deprecated site-local) | `fec0::/10` | `NA` | `FALSE` | `TRUE` | `TRUE` | `TRUE` | **`TRUE`** / `TRUE` |

## Matrix 4: Feature completeness

The peer cells of the "IPv6 multicast scope and flags" row come from a one-off run in the pinned image on 2026-12-13. No committed fixture holds them, so `replicate.sh` does not check them.

| Capability | `raddr` | R `ipaddress` | R `iptools` | Python `ipaddress` | Go `net/netip` | Rust `std::net` |
|---|---|---|---|---|---|---|
| Multi-dialect parsing (`strict` + `whatwg` + libc + `curl`) | Yes (12: 2 on paper, 4 Apple, 3 glibc, 3 musl) | No (1, OS-varying) | No (1, OS-varying) | No (1) | No (1) | No (1) |
| Structured parse/classify reason codes | Yes (`addr_codes_registry()`) | No | No | No | No | No |
| OS-independent parsing (no host `inet_pton` drift) | Yes (pure R) | No (AsioHeaders) | No (AsioHeaders) | Yes | Yes | Yes |
| IPv6 zone preservation | Yes (separate field) | No (silently dropped) | No (silently dropped) | Yes (`.scope_id`) | Yes (`.Zone()`) | No (rejected) |
| Full 6-column IANA special-purpose metadata | Yes | No | No | No | No | No |
| Preserves IANA `NA` on `globally_reachable` | Yes | No | No | No | No | No |
| Content-addressed registry provenance hash | Yes (`addr_registry_snapshot()`) | No | No | No | No | No |
| NAT64 (well-known + NSP), Teredo (server + client), 6to4 decoding | Yes | Partial (6to4, Teredo; no NAT64) | No | Partial (6to4, Teredo; no NAT64) | No | No |
| IPv6 multicast scope and flags (RFC 4291 §2.7, RFC 7346) | Yes (`addr_multicast()`) | No | No | No | Partial (`IsInterfaceLocalMulticast()`, `IsLinkLocalMulticast()`; no flags) | Partial (nightly `multicast_scope()`; no flags) |
| RFC 5952 canonical formatting | Yes | Yes | No | Yes | Yes | Yes |
| CIDR set algebra (collapse, exclude, subnets) | No *(delegated to `ipaddress`)* | Yes | Partial | Yes | Partial (`netip.Prefix`) | No |
