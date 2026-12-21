#!/bin/sh
# Run the Linux curl probe, data-raw/oracle-curl-linux.R, in three pinned
# builds and record what each build was.
#
#     sh data-raw/oracle-curl-linux.sh [output-dir]
#
# output-dir defaults to tests/testthat/fixtures. Point it somewhere else to
# rerun without touching the committed files, then diff.
#
#   build             image          fixture                    modeled by
#   glibc             ubuntu:24.04   curl-glibc.csv             addr_curl_glibc()
#   musl              alpine:3.25    curl-musl.csv              addr_curl_musl()
#   musl-alpine3.20   alpine:3.20    curl-musl-alpine3.20.csv   nothing
#
# The third is kept as a measurement, not a dialect: it is the older c-ares
# build whose disagreement with the second is what issue #5 was about.
# docs/research/10-linux-curl-builds.md compares the three.
#
# Each image is pinned by digest, and a pull by digest is verified by Docker,
# so the base image is exactly the one named. The packages are not pinned:
# `apt-get` and `apk` install whatever the distribution's mirror serves on the
# day, which is why the probe records what it got. Every run writes one record
# to curl-provenance.dcf -- image, digest, libc, `curl -V`, resolver backend,
# package versions and row counts -- and tests/testthat/test-curl-provenance.R
# holds the fixtures to it. A mirror update that changes a version shows up as
# a diff in that file even where no reading moved.
#
# The probe needs DNS: curl_resolver_is_honest() asks for a name under
# .invalid and refuses to run against a resolver that answers. Requires
# Docker. Nothing in the package or its tests does.

set -eu

cd "$(dirname "$0")/.."
OUT=${1:-tests/testthat/fixtures}
mkdir -p "$OUT"
work=$(mktemp -d "${TMPDIR:-/tmp}/raddr-curl.XXXXXX")
trap 'rm -rf "$work"' EXIT
prov=$work/curl-provenance.dcf
: >"$prov"

run() {
    build=$1
    tag=$2
    digest=$3
    models=$4
    install=$5
    fixture=curl-$build.csv
    printf '%s <- oracle-curl-linux.R (%s@%s)\n' "$OUT/$fixture" "$tag" "$digest" >&2
    # The install chain is braced before it is redirected, as in
    # oracle-libc-linux.sh, so package-manager chatter cannot reach the CSV.
    docker run --rm \
        -e RADDR_CURL_BUILD="$build" \
        -e RADDR_CURL_FIXTURE="$fixture" \
        -e RADDR_CURL_MODELS="$models" \
        -e RADDR_CURL_IMAGE="$tag" \
        -e RADDR_CURL_DIGEST="$digest" \
        -v "$PWD:/src:ro" -v "$work:/out" -w /src \
        "$tag@$digest" \
        sh -c "{ $install ; } >/dev/null 2>&1; Rscript data-raw/oracle-curl-linux.R /out/$build.dcf" \
        >"$work/$fixture"
    if [ -s "$prov" ]; then
        echo >>"$prov"
    fi
    cat "$work/$build.dcf" >>"$prov"
    fixtures="$fixtures $fixture"
}

# Every CSV stays in $work until all three runs have succeeded, and only then
# moves into $OUT together with the provenance, so a failed run cannot leave
# the fixtures and curl-provenance.dcf out of step.
fixtures=

run glibc ubuntu:24.04 \
    sha256:541f4bc68ba6724c7bbf055e3f8e9fd1be134f690a5521a22e7904249ed82f09 \
    'addr_curl_glibc()' \
    'export DEBIAN_FRONTEND=noninteractive && apt-get update && apt-get install -y --no-install-recommends r-base-core curl'
run musl alpine:3.25 \
    sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e \
    'addr_curl_musl()' \
    'apk add --no-cache R curl'
run musl-alpine3.20 alpine:3.20 \
    sha256:d9e853e87e55526f6b2917df91a2115c36dd7c696a35be12163d44e6e2a4b6bc \
    none \
    'apk add --no-cache R curl'

for fixture in $fixtures; do
    mv "$work/$fixture" "$OUT/$fixture"
done
mv "$prov" "$OUT/curl-provenance.dcf"
printf '%s <- provenance of the three runs\n' "$OUT/curl-provenance.dcf" >&2
