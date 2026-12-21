# Three Linux curl builds, compared

Measured 2026-12-21 on Docker Desktop, linux/arm64 (aarch64). Issue #5 (moved
from fp `RADD-sqtgoecc`).

`addr_curl_glibc()` and `addr_curl_musl()` are named after a libc. What they
model is two particular curl builds. A third build, an older Alpine one,
disagreed with the musl fixture on `0X7F000001` and the trailing-dot rows. This
note records the three builds and where they diverge, and it sets out what the
three can and cannot tell apart.

## The builds

Each build is a pinned image plus whatever its distribution mirror installed on
the day. `data-raw/oracle-curl-linux.sh` reruns all three, and each run writes
its own record to `tests/testthat/fixtures/curl-provenance.dcf`. Every value in
that file was read inside the container, and anything that could not be read
is written as `unknown`. The table copies it:

| | Ubuntu baseline | Alpine 3.20 | Alpine 3.25 |
|---|---|---|---|
| fixture | `curl-glibc.csv` | `curl-musl-alpine3.20.csv` | `curl-musl.csv` |
| modeled by | `addr_curl_glibc()` | nothing | `addr_curl_musl()` |
| image | `ubuntu:24.04@sha256:541f4bc6…` | `alpine:3.20@sha256:d9e853e8…` | `alpine:3.25@sha256:deacde40…` |
| OS | Ubuntu 24.04.5 LTS | Alpine 3.20.10 | Alpine 3.25.1 |
| libc | glibc 2.39 (libc6 2.39-0ubuntu8.13) | musl 1.2.5-r3 | musl 1.2.6-r7 |
| curl | 8.5.0 (8.5.0-2ubuntu10.17) | 8.14.1-r2 | 8.24.0-r0 |
| resolver backend | threaded: glibc `getaddrinfo()` on a thread | c-ares 1.33.1 | c-ares 1.34.9 |
| rows: excluded / rejected / read | 47 / 99 / 71 | 47 / 98 / 72 | 47 / 94 / 76 |

The resolver backend is inferred from `curl -V`: a build is c-ares if the
version line names `c-ares/<v>` (and no `HTTPS-RR` feature makes that
ambiguous), threaded if `AsynchDNS` is listed without c-ares, and the
synchronous system resolver otherwise. `ldd` agreed for all three: both Alpine
curls link `libcares.so.2`, and the Ubuntu one does not.

### The first runs, 2026-12-18

Run by the maintainer, and less fully recorded:

- **glibc**: built from `dev/library-comparison/Dockerfile` on
  `rocker/r-ver:4.5.2@sha256:fd4ccdd3…` (Ubuntu 24.04), with apt's curl. The
  version line matches the one above. The libc and package versions went
  unrecorded.
- **musl** (the current fixture): `python:3.14-alpine` on Alpine 3.25, with
  `apk add R curl`. No image digest was recorded. Its install log has curl
  8.24.0-r0 and c-ares 1.34.9-r0.
- **Alpine 3.20**: `alpine:3.20@sha256:d9e853e8…`, the same digest pinned now.
  Its install log has curl 8.14.1-r2 and c-ares 1.33.1-r0.

All three reruns are byte-identical to the first runs' output, and the glibc
and musl reruns to the committed fixtures as well. The committed fixtures
therefore stand. The rerun moved the glibc build off the library-comparison
image and the musl build off `python:3.14-alpine`, and neither move changed a
reading.

## Exclusion and rejection

A fixture's `curl` column holds one of three values:

- **`-`, a probe exclusion.** The literal holds whitespace, a control
  character, `[ ] / ? # @ %`, or (for IPv4) a `:`, so the URL layer would
  consume it before the resolver saw it. curl was never asked.
  `curl_measurable()` in `data-raw/oracle-tools.R` decides this from the text
  alone, which is why the same 47 rows are excluded in every build.
- **Empty, a rejection.** curl was asked and printed no `Trying` line, so it
  observed no address.
- **An address**, which is what curl read.

`tests/testthat/test-curl-provenance.R` checks that the `-` rows are identical
across the three builds and that the recorded counts match each fixture.

## Where they diverge

Of the 170 measurable rows (78 IPv4, 92 IPv6), six differ, all IPv4. No IPv6
row differs. The `url layer` columns come from a second probe, described below.
It shows the host as curl's URL parser (CURLU) left it, before any resolver ran.
A host that comes out unchanged was passed on as a name.

| literal | Ubuntu: url layer | Ubuntu: read | 3.20: url layer | 3.20: read | 3.25: url layer | 3.25: read |
|---|---|---|---|---|---|---|
| `192.0.048.1` | kept | rejected | kept | `192.0.48.1` | kept | `192.0.48.1` |
| `10.048.1.1` | kept | rejected | kept | `10.48.1.1` | kept | `10.48.1.1` |
| `1.2.3.` | kept | rejected | kept | rejected | `1.2.0.3` | `1.2.0.3` |
| `1.2.3.4.` | kept | rejected | kept | rejected | `1.2.3.4` | `1.2.3.4` |
| `0.` | kept | rejected | kept | rejected | `0.0.0.0` | `0.0.0.0` |
| `0X7F000001` | `127.0.0.1` | `127.0.0.1` | kept | rejected | `127.0.0.1` | `127.0.0.1` |

Controls that agree everywhere, in both layers: `0x7f000001`, `0177.0.0.1` and
`192.0.010.1` are normalized by the URL layer in all three builds.

For comparison, here is the libc alone. `getaddrinfo()` with `AI_NUMERICHOST`,
in `ipv4-libc-glibc.csv` (glibc 2.36, `debian:bookworm-slim`) and
`ipv4-libc-musl.csv` (musl 1.2.5, `alpine:3.20`), rejects the first five
literals and reads `0X7F000001` as `127.0.0.1`. That holds for both libcs.

### The URL-layer probe

With `--proxy`, curl hands the host string to the proxy and resolves nothing,
so `%{url.host}` is CURLU's output alone. `docs/architecture.md` §11.6 records
the trap this sets when it is used as the oracle; here it is used on purpose,
beside the real probe. Run once per image with `curl` installed, the loop was:

```sh
for lit in 192.0.048.1 10.048.1.1 1.2.3. 1.2.3.4. 0. 0X7F000001 \
           0x7f000001 0177.0.0.1 192.0.010.1; do
  curl -s -o /dev/null --proxy http://127.0.0.1:9 --connect-timeout 1 \
       -w '%{url.host}' "http://$lit:9/"
done
```

Its `read` column reproduced the fixtures on every row.

## What the three builds can and cannot isolate

**Alpine 3.20 against Alpine 3.25, on four rows (`1.2.3.`, `1.2.3.4.`, `0.`,
`0X7F000001`).** curl 8.24.0's URL layer normalizes all four before any
resolver sees them. curl 8.14.1's keeps them as names, and c-ares 1.33.1 then
rejects them. As far as these builds show, the change is in curl's URL parser
between the two packaged versions. The c-ares versions are not compared on
these rows, because c-ares 1.34.9 never receives them. Whether it would read
them is unmeasured. The musl versions (1.2.5 and 1.2.6) are not compared
either: in a c-ares build, curl's address resolution does not go through the
libc's `getaddrinfo()`. All other packages differ between the two images too.

**Ubuntu against both Alpine builds, on `192.0.048.1` and `10.048.1.1`.** Every
URL layer keeps both as names, so the resolver decides. Both c-ares builds read
them, and Ubuntu's threaded glibc `getaddrinfo()` rejects them. musl's own
`getaddrinfo()` rejects them as well, so musl against glibc cannot explain the
split. The candidate is the backend, c-ares against the threaded system
resolver. The three builds cannot confirm it, though. Each Alpine build differs
from Ubuntu in libc, curl version, distribution patches and build options at
the same time as in its backend. Isolating the backend would need a single curl
version built both ways, for example Alpine 3.25's curl rebuilt without c-ares,
or a c-ares curl on Ubuntu 24.04. No such build was run.

**Ubuntu against Alpine 3.25, on the trailing dots.** Ubuntu's curl 8.5.0 URL
layer keeps them, and glibc rejects them. Alpine 3.25's curl 8.24.0 URL layer
normalizes them. The difference is in the curl version, not the resolver.
The three readings `1.2.0.3`, `1.2.3.4` and `0.0.0.0` are what the WHATWG IPv4
parser gives too (`addr_whatwg()`). That is an observation, not an established
cause.

**`0X7F000001` does not track version order.** curl 8.5.0 (Ubuntu) and 8.24.0
(Alpine 3.25) normalize the upper-case `0X` in the URL layer, and 8.14.1
(Alpine 3.20) does not. §11.6 measured macOS curl 8.20.0 keeping `0Xff` as a
name on 2026-09-05. Whether that comes from distribution patches, build options
or the upstream history is unknown. The measurements give only what each
packaged build does.

**Not attributable to libc alone, in any row.** musl and glibc
`getaddrinfo()` agree with each other on all six rows, and the curl builds
still disagree on every one. Both libcs reject the first five, which some curl
builds read. Both read `0X7F000001`, which one curl build (Alpine 3.20)
rejects.

## What this changes

No reading, no dialect and no policy. The two modeled fixtures were already
right. The dialect names stay as they are. The roxygen for `addr_curl_glibc()`
and `addr_curl_musl()` now points at the provenance file and says that the
differences come from the build, not from the libc alone.
