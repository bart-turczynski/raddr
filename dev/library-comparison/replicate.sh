#!/bin/sh
# One-command reproducible cross-language comparison for raddr.
#
# Usage:
#   sh dev/library-comparison/replicate.sh [--out DIR] [--freeze] [--no-musl] [--no-apple] [--rebuild]
#
# Runs:
#   1. Pinned Ubuntu 24.04 container (raddr-libcmp:latest) with R, raddr,
#      R ipaddress, R iptools, Python ipaddress, Go net/netip, Rust std::net
#      (stable + nightly), curl, and glibc.
#   2. Alpine 3.20 container for musl libc (unless --no-musl).
#   3. Local host Apple libc probe when running on macOS (unless --no-apple).
#
# Without --freeze, verifies that every live table matches the committed paper
# fixtures in tests/testthat/fixtures/library-comparison/ (exit 1 on drift).

set -eu

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"
IMAGE="raddr-libcmp:latest"

OUT_DIR="$REPO_ROOT/_scratch/libcmp-out"
FREEZE=0
USE_MUSL=1
USE_APPLE=1
REBUILD=0

while [ $# -gt 0 ]; do
    case "$1" in
        --out)      OUT_DIR="$2"; shift 2 ;;
        --freeze)   FREEZE=1; shift ;;
        --no-musl)  USE_MUSL=0; shift ;;
        --no-apple) USE_APPLE=0; shift ;;
        --rebuild)  REBUILD=1; shift ;;
        -h|--help)
            sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *)
            echo "replicate.sh: unknown option: $1" >&2
            exit 2
            ;;
    esac
done

mkdir -p "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"

if [ "$REBUILD" -eq 1 ] || ! docker image inspect "$IMAGE" >/dev/null 2>&1; then
    echo "==> Building pinned replication image $IMAGE ..." >&2
    docker build -f "$REPO_ROOT/dev/library-comparison/Dockerfile" -t "$IMAGE" "$REPO_ROOT"
fi

EXTRA_ARGS=""

if [ "$USE_MUSL" -eq 1 ]; then
    echo "==> Running musl libc probe (alpine:3.20) ..." >&2
    docker run --rm \
        -v "$REPO_ROOT/dev/library-comparison/adapters:/adapters:ro" \
        alpine:3.20 \
        sh -c 'apk add --no-cache python3 >/dev/null 2>&1 && python3 /adapters/libc-classes.py' \
        > "$OUT_DIR/musl-parse.csv"
    EXTRA_ARGS="$EXTRA_ARGS --musl-parse /out/musl-parse.csv"
fi

if [ "$USE_APPLE" -eq 1 ] && [ "$(uname -s)" = "Darwin" ]; then
    echo "==> Running host Apple libc probe (macOS) ..." >&2
    python3 "$REPO_ROOT/dev/library-comparison/adapters/libc-classes.py" \
        > "$OUT_DIR/apple-parse.csv"
    EXTRA_ARGS="$EXTRA_ARGS --apple-parse /out/apple-parse.csv"
fi

if [ "$FREEZE" -eq 1 ]; then
    EXTRA_ARGS="$EXTRA_ARGS --freeze"
fi

echo "==> Running cross-language comparison in $IMAGE ..." >&2
# shellcheck disable=SC2086
docker run --rm \
    -v "$REPO_ROOT:/work" \
    -v "$OUT_DIR:/out" \
    "$IMAGE" \
    --out /out $EXTRA_ARGS
