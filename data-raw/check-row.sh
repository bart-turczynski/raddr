#!/bin/bash
# One row of the release checks without Docker, as a Markdown section on stdout.
#
#     bash data-raw/check-row.sh floor|dep-floor|release|devel|host
#
# The rows are those of check-r-floor.sh, check-dep-floor.sh and check-matrix.sh,
# with the same check arguments and settings. Those scripts run them in amd64
# containers, which an arm64 Mac has to emulate. This one runs natively, where
# there is no Docker (#29). `host` is the macOS row and uses the installed R.
#
# THE OTHER ROWS NEED UBUNTU 24.04 ON X86-64. They unpack Posit's build of R into
# a temporary directory, so they need no root. The system libraries come from the
# machine, not from an image: that, and gcc 13 for gcc 9 at the floor, is how a
# row differs from its container. Two things the machine may lack are supplied:
# the locales the tests read literals under, and qpdf, without which R CMD check
# gives a WARNING.
#
# LEAVE_OUT=<package> removes one package before the check, to show that the skip
# check stops on it. Exits 1 when R CMD check fails or a test skips that
# data-raw/check-packages.R does not expect.

set -euo pipefail
unset NOT_CRAN

ROW=${1:?"usage: check-row.sh floor|dep-floor|release|devel|host"}
cd "$(dirname "$0")/.."
SRC=$PWD

RELEASE=${RELEASE:-4.6.2}
FLOOR=4.1.0             # with SNAPSHOT, as in check-r-floor.sh, which says why
SNAPSHOT=2026-03-15
VCTRS_FLOOR=0.7.0       # as in check-dep-floor.sh
P3M=https://packagemanager.posit.co/cran/__linux__/noble

case $ROW in
    floor | dep-floor) R_VERSION=$FLOOR REPO=$P3M/$SNAPSHOT ;;
    release) R_VERSION=$RELEASE REPO=$P3M/latest ;;
    # Source packages: there are no binaries built against R-devel.
    devel) R_VERSION=devel REPO=https://cloud.r-project.org ;;
    host) ;;
    *) echo "unknown row: $ROW" >&2; exit 2 ;;
esac

TMP_BASE=${TMPDIR:-/tmp}
WORK=$(mktemp -d "${TMP_BASE%/}/raddr-row.XXXXXX")
trap 'rm -rf "$WORK"' EXIT

make_locale() {
    # localedef exits 1 on a mere warning, which SHIFT_JIS always gives.
    localedef -c -i "$1" -f "$2" "$LOCPATH/$3" 2> /dev/null || [ $? -eq 1 ]
}

unpack_qpdf() {
    mkdir "$WORK/qpdf" && cd "$WORK/qpdf"
    LIB=$(apt-cache depends qpdf | sed -n 's/.*Depends: \(libqpdf[^ ]*\)/\1/p')
    apt-get download qpdf "$LIB"
    for DEB in *.deb; do dpkg-deb -x "$DEB" .; done
    cat > "$WORK/bin/qpdf" <<SH
#!/bin/sh
LD_LIBRARY_PATH=$PWD/usr/lib/x86_64-linux-gnu exec $PWD/usr/bin/qpdf "\$@"
SH
    chmod +x "$WORK/bin/qpdf"
    cd "$SRC"
}

unpack_r() {
    R_URL=https://cdn.posit.co/r/ubuntu-2404/pkgs/r-${R_VERSION}_1_amd64.deb
    curl -fsSL -o "$WORK/r.deb" "$R_URL"
    dpkg-deb -x "$WORK/r.deb" "$WORK/r"
    PREFIX=$WORK/r/opt/R/$R_VERSION
    # The build names its own directory in its scripts.
    grep -rlI "/opt/R/$R_VERSION" "$PREFIX/bin" "$PREFIX/lib/R/bin" "$PREFIX/lib/R/etc" \
        | xargs sed -i "s#/opt/R/$R_VERSION#$PREFIX#g"
    export RHOME=$PREFIX/lib/R PATH=$WORK/bin:$PREFIX/lib/R/bin:$PATH
    mkdir "$WORK/lib" "$WORK/bin" "$WORK/locale"
    export R_LIBS=$WORK/lib R_LIBS_SITE=/nonexistent R_LIBS_USER=/nonexistent
    # p3m picks its binaries by the user agent.
    cat >> "$RHOME/etc/Rprofile.site" <<R
options(repos = c(CRAN = "$REPO"), HTTPUserAgent = sprintf("R/%s R (%s)",
  getRversion(), paste(getRversion(), R.version\$platform, R.version\$arch, R.version\$os)))
R
}

install_packages() {
    Rscript data-raw/check-packages.R list > "$WORK/packages"
    Rscript -e '
      p <- readLines(commandArgs(TRUE))
      install.packages(p, lib = Sys.getenv("R_LIBS"), Ncpus = 4)
      ok <- vapply(p, requireNamespace, logical(1), quietly = TRUE)
      print(ok)
      if (!all(ok) || packageVersion("vctrs") < "0.7.0") quit(status = 1)' "$WORK/packages"
    if [ "$ROW" = dep-floor ]; then
        Rscript -e '
          v <- commandArgs(TRUE)
          u <- sprintf("https://cran.r-project.org/src/contrib/Archive/vctrs/vctrs_%s.tar.gz", v)
          install.packages(u, repos = NULL, type = "source", lib = Sys.getenv("R_LIBS"))
          if (as.character(packageVersion("vctrs")) != v) quit(status = 1)
          # Every Imports entry at exactly its declared floor, or no transcript.
          field <- strsplit(read.dcf("DESCRIPTION", "Imports")[[1]], ",")[[1]]
          name <- trimws(sub("[(].*", "", field))
          floor <- gsub("^[^(]*[(]>= *|[)].*$", "", field)
          got <- vapply(name, function(p) as.character(packageVersion(p)), "")
          if (!identical(unname(got), floor)) quit(status = 1)' "$VCTRS_FLOOR"
    fi
}

R_URL="the R installed on this machine"
if [ "$ROW" != host ]; then
    {
        unpack_r
        command -v qpdf > /dev/null || unpack_qpdf
        export LOCPATH=$WORK/locale LANG=en_US.UTF-8
        make_locale en_US UTF-8 en_US.utf8
        make_locale en_US ISO-8859-1 en_US.ISO8859-1
        make_locale ja_JP EUC-JP ja_JP.eucJP
        make_locale ja_JP SHIFT_JIS ja_JP.SJIS
        make_locale zh_CN GBK zh_CN.GBK
        install_packages
    } >&2
    if [ -n "${LEAVE_OUT:-}" ]; then
        Rscript -e 'remove.packages(commandArgs(TRUE), lib = Sys.getenv("R_LIBS"))' "$LEAVE_OUT" >&2
        # Without this R CMD check stops before the tests.
        export _R_CHECK_FORCE_SUGGESTS_=false
    fi
fi

# The settings of the scripts above; each says why at its own check.
case $ROW in
    floor | dep-floor) export _R_CHECK_CRAN_INCOMING_=false _R_CHECK_SYSTEM_CLOCK_=false ;;
    release | devel) export R_CRAN_SRC=https://cloud.r-project.org R_CRAN_WEB=https://cloud.r-project.org ;;
esac

mkdir "$WORK/src" "$WORK/out"
tar -cf - --exclude=./.git --exclude=./_scratch --exclude=./.fp . | tar -C "$WORK/src" -xf -
cd "$WORK/out"
BUILD_RC=0
R CMD build "$WORK/src" > build.txt 2>&1 || BUILD_RC=$?
CHECK_RC=0
R CMD check --as-cran --no-manual raddr_*.tar.gz > check.txt 2>&1 || CHECK_RC=$?
SKIP_RC=0
Rscript "$SRC/data-raw/check-packages.R" skips raddr.Rcheck > skips.txt 2>&1 || SKIP_RC=$?

{
    echo "## $ROW${LEAVE_OUT:+, without $LEAVE_OUT}"
    echo
    echo "$(grep '^Status:' check.txt || echo 'No Status line'). Build exit $BUILD_RC, check exit $CHECK_RC, skip check exit $SKIP_RC."
    echo
    echo '```'
    # shellcheck disable=SC2016
    Rscript -e 'cat(R.version.string, "\n", "platform: ", R.version$platform, "\n", "packages: ", getOption("repos")[["CRAN"]], "\n", sep = "")'
    echo "R from:   $R_URL"
    echo "system:   $(uname -srm)$(sed -n 's/^PRETTY_NAME=/, /p' /etc/os-release 2> /dev/null || true)"
    echo "date:     $(date -u +%Y-%m-%d)"
    echo
    Rscript -e '
      ip <- installed.packages()
      ip <- ip[is.na(ip[, "Priority"]) & !duplicated(ip[, "Package"]), "Version"]
      declared <- readLines(commandArgs(TRUE))
      if (Sys.getenv("LOCPATH") == "") ip <- ip[names(ip) %in% declared]
      cat(strwrap(toString(paste(names(ip), ip)[order(names(ip))]), 78), sep = "\n")' \
        <(cd "$SRC" && Rscript data-raw/check-packages.R list)
    echo '```'
    echo
    echo '```'
    cat build.txt check.txt
    echo '```'
    echo
    echo '```'
    cat skips.txt
    echo '```'
    echo
} | sed 's/[[:space:]]*$//'

[ "$BUILD_RC" -eq 0 ] && [ "$CHECK_RC" -eq 0 ] && [ "$SKIP_RC" -eq 0 ]
