# Self-contained, reproducible cross-language comparison environment for raddr.
#
# Built and invoked via:
#   sh dev/library-comparison/replicate.sh
#
# Includes pinned R (with rlang, vctrs, pkgload, digest, ipaddress, iptools),
# Python 3 (stdlib ipaddress + glibc ctypes), Go (net + net/netip), Rust
# (stable + nightly for #[feature(ip)]), and curl on Debian Bookworm (glibc).
# Musl libc is measured separately in alpine:3.20 by replicate.sh.

FROM rocker/r-ver:4.5.2

ARG TARGETARCH
ARG GO_VERSION=1.24.4

ENV DEBIAN_FRONTEND=noninteractive \
    PATH="/root/.cargo/bin:/usr/local/go/bin:${PATH}"

RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates \
      curl \
      g++ \
      libcurl4-openssl-dev \
      libssl-dev \
      libuv1-dev \
      make \
      python3 \
      xz-utils \
    && rm -rf /var/lib/apt/lists/*

# Go toolchain (Debian Bookworm's apt golang is 1.19, predating Go 1.22.4's
# CVE-2024-24790 net/netip Is4In6 unmapping fix).
RUN curl -fsSL "https://go.dev/dl/go${GO_VERSION}.linux-${TARGETARCH}.tar.gz" \
      | tar -C /usr/local -xz

# Rust stable + nightly (nightly exposes #[feature(ip)] predicates such as
# is_global, is_shared, is_reserved, is_benchmarking, is_ipv4_mapped).
RUN curl -fsSL https://sh.rustup.rs \
      | sh -s -- -y --profile minimal --default-toolchain stable \
    && rustup toolchain install nightly --profile minimal

# R peer packages + runner dependencies (iptools 0.7.2 is installed from CRAN
# Archive because it was archived on CRAN). Fail the build if any package fails.
RUN Rscript -e ' \
      pkgs <- c("rlang", "vctrs", "pkgload", "digest", "ipaddress", "AsioHeaders", "BH", "Rcpp", "triebeard", "stringi"); \
      install.packages(pkgs, repos = "https://cloud.r-project.org", Ncpus = 4); \
      ok <- vapply(pkgs, requireNamespace, logical(1), quietly = TRUE); \
      if (!all(ok)) stop("missing CRAN packages: ", paste(names(ok)[!ok], collapse = ", ")) \
    '
RUN Rscript -e ' \
      install.packages("https://cran.r-project.org/src/contrib/Archive/iptools/iptools_0.7.2.tar.gz", repos = NULL, type = "source"); \
      if (!requireNamespace("iptools", quietly = TRUE)) stop("missing package: iptools") \
    '

# Pre-compile Go and Rust adapters so replicate.sh runs in seconds.
COPY dev/library-comparison/adapters /opt/libcmp/adapters
RUN mkdir -p /opt/libcmp/bin \
    && go build -o /opt/libcmp/bin/parse-go /opt/libcmp/adapters/parse-go.go \
    && go build -o /opt/libcmp/bin/classify-go /opt/libcmp/adapters/classify-go.go \
    && rustc -O /opt/libcmp/adapters/parse-rust.rs -o /opt/libcmp/bin/parse-rust \
    && rustc -O /opt/libcmp/adapters/classify-rust.rs -o /opt/libcmp/bin/classify-rust-stable \
    && rustc +nightly -O --cfg nightly_ip /opt/libcmp/adapters/classify-rust.rs -o /opt/libcmp/bin/classify-rust-nightly

WORKDIR /work
ENTRYPOINT ["Rscript", "dev/library-comparison/run.R"]
