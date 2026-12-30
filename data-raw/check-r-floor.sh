#!/bin/sh
# Check the package against the R version DESCRIPTION declares as its floor,
# which is what open item RADD-dcquzofl asked for.
#
#     sh data-raw/check-r-floor.sh > docs/r-floor-check.md
#
# Exits 1 when R CMD check fails or a test skips that
# data-raw/check-packages.R does not expect; the transcript lists every skip.
#
# THE R VERSION IS THE DECLARED FLOOR ITSELF, 4.1.0. CI's weekly floor leg
# (`x-floor` in .gitlab-ci.yml) runs 4.1.3, on arm64. This image is amd64, so on
# Apple silicon it runs under emulation: read a failure here as "something in
# this environment", not as "R 4.1.0", until a second run separates the two.
# The script ran R 4.0.0 until #29, for months after the floor had moved to
# 4.1.0 and raddr could no longer be installed there.
#
# WHAT IT INSTALLS is every package DESCRIPTION declares, read from there by
# data-raw/check-packages.R, because a package that is missing here turns its
# tests into skips. Only the system libraries are listed by hand.
#
# THE SNAPSHOT is one date on which every declared package, with everything it
# needs, installs on R 4.1 with this image's gcc 9 and libcurl 7.68. On later
# dates fs 2.0.1 (2026-03-25) and bit64 4.8.0 (from 2026-04-22) do not. A
# snapshot freezes all package versions and not just R. RADD-vppmbsia is why that
# matters: an earlier date gave vctrs 0.6.5, which corrupts an address on every R
# version, and its six failures were nearly blamed on R. So vctrs is asserted,
# and the transcript lists every version. On this date rlang is at its declared
# floor, 1.1.7, which data-raw/check-dep-floor.sh relies on.
#
# Requires Docker, and R on the host for the package list. The image stays on
# the machine, because check-dep-floor.sh builds on it.

set -eu

cd "$(dirname "$0")/.."

SNAPSHOT=2026-03-15
IMAGE=raddr-rfloor:4.1.0
# Two steps, so that `set -e` sees Rscript fail; the second joins the lines.
PACKAGES=$(Rscript data-raw/check-packages.R list)
PACKAGES=$(echo "$PACKAGES" | tr '\n' ' ')

# Stage one: an image with the closure already installed, so re-running the
# check does not re-compile seventy packages under emulation.
docker build --platform linux/amd64 -t "$IMAGE" - >&2 <<DOCKERFILE
FROM rocker/r-ver:4.1.0

# pandoc so the vignettes are re-built and not skipped; libhunspell-dev and
# libxml2-dev for spelling; the curl and OpenSSL headers for curl and openssl,
# should a dependency need them, and the curl program, with which the curl package fetches
# the newer libcurl it wants.
RUN apt-get update \\
 && apt-get install -y --no-install-recommends \\
      pandoc libhunspell-dev libxml2-dev qpdf \\
      libcurl4-openssl-dev libssl-dev curl locales \\
 && rm -rf /var/lib/apt/lists/*

# The locales tests/testthat/test-literal-input.R reads literals under. It skips
# one that is missing, and old R is where encodings differ most.
RUN localedef -i en_US -f ISO-8859-1 en_US.ISO8859-1 \\
 && localedef -i ja_JP -f EUC-JP ja_JP.eucJP \\
 && localedef -i zh_CN -f GBK zh_CN.GBK \\
 && { localedef -c -i ja_JP -f SHIFT_JIS ja_JP.SJIS || [ \$? -eq 1 ]; } \\
 && locale -a

# Appended, so it overrides the binary snapshot the image ships.
RUN echo 'options(repos = c(CRAN = "https://packagemanager.posit.co/cran/$SNAPSHOT"))' \\
    >> /usr/local/lib/R/etc/Rprofile.site

ENV RADDR_PACKAGES="$PACKAGES"
RUN Rscript -e 'p <- scan(text = Sys.getenv("RADDR_PACKAGES"), what = ""); install.packages(p, Ncpus = 4); ok <- vapply(p, requireNamespace, logical(1), quietly = TRUE); print(ok); v <- packageVersion("vctrs"); message("vctrs: ", v); if (!all(ok) || v < "0.7.0") quit(status = 1)'
DOCKERFILE

# Stage two: build and check the tarball inside the container, so the vignette
# code runs on the floor too and is not carried in from the host. The heredoc is
# quoted: nothing below is expanded by the host shell.
docker run --rm -i --platform linux/amd64 \
    -v "$PWD:/src:ro" -e SNAPSHOT="$SNAPSHOT" "$IMAGE" bash -s <<'INNER'
set -eu
mkdir -p /work && cd /work
tar -C /src -cf - --exclude=.git --exclude=_scratch --exclude=.fp . | tar -xf -
# A tarball or check directory left in the clone must not pass for this run's.
rm -rf raddr_*.tar.gz ./*.Rcheck

echo '## Environment'
echo
echo '```'
Rscript -e 'cat(R.version.string, "\n"); cat("platform:", R.version$platform, "\n")'
echo "snapshot: https://packagemanager.posit.co/cran/$SNAPSHOT"
echo
echo "vctrs must be >= 0.7.0 for this transcript to mean anything; see"
echo "RADD-vppmbsia. The installed versions below are the record of that."
echo
Rscript -e 'ip <- installed.packages(); ip <- ip[is.na(ip[, "Priority"]), c("Package", "Version"), drop = FALSE]; write.table(ip[order(rownames(ip)), ], quote = FALSE, row.names = FALSE, col.names = FALSE)'
echo '```'
echo
echo '## R CMD build'
echo
echo '```'
R CMD build . 2>&1
echo '```'
echo
echo '## R CMD check --as-cran'
echo
echo '```'
# --no-manual because the image carries no LaTeX, and _R_CHECK_CRAN_INCOMING_
# off because the incoming checks test DESCRIPTION metadata and URLs rather
# than R semantics -- they draw a syntactic NOTE on BugReports: because R
# expects a gitlab.com path ending in /issues, which the work-items migration
# ended; the host chain already records it. Neither omission is R-version-
# sensitive; this transcript is evidence about the R floor, not a CRAN gate.
# _R_CHECK_SYSTEM_CLOCK_ is off because it asks a web service for the time, and
# adds a NOTE when that does not answer.
CHECK_RC=0
_R_CHECK_CRAN_INCOMING_=false _R_CHECK_SYSTEM_CLOCK_=false \
    R CMD check --as-cran --no-manual raddr_*.tar.gz 2>&1 || CHECK_RC=$?
echo '```'
echo
echo '## Skipped tests'
echo
echo '```'
SKIP_RC=0
Rscript data-raw/check-packages.R skips raddr.Rcheck 2>&1 || SKIP_RC=$?
echo '```'
if [ "$CHECK_RC" -ne 0 ] || [ "$SKIP_RC" -ne 0 ]; then
    echo "R CMD check or the skip check failed: see the transcript" >&2
    exit 1
fi
INNER
