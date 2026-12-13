// Classification probe for Rust std::net::IpAddr.
//
// Compile twice:
//   stable:  rustc -O classify-rust.rs -o classify-rust-stable
//   nightly: rustc +nightly -O --cfg nightly_ip classify-rust.rs -o classify-rust-nightly
//
// Input:  one canonical IP literal per line on stdin.
// Output: CSV with exact predicate results (TRUE / FALSE / NA).

#![cfg_attr(nightly_ip, feature(ip))]

use std::io::{self, BufRead, Write};
use std::net::IpAddr;
use std::str::FromStr;

fn fmt_opt(v: Option<bool>) -> &'static str {
    match v {
        Some(true) => "TRUE",
        Some(false) => "FALSE",
        None => "NA",
    }
}

fn main() -> io::Result<()> {
    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut out = io::BufWriter::new(stdout.lock());

    #[cfg(not(nightly_ip))]
    writeln!(
        out,
        "address,rs_is_private_or_ula,rs_is_loopback,rs_is_link_local,rs_is_multicast,rs_is_unspecified,rs_is_documentation_stable,rs_is_broadcast"
    )?;

    #[cfg(nightly_ip)]
    writeln!(
        out,
        "address,rs_nightly_is_global,rs_nightly_is_unicast_global,rs_nightly_is_shared,rs_nightly_is_reserved,rs_nightly_is_benchmarking,rs_nightly_is_documentation,rs_nightly_is_ipv4_mapped"
    )?;

    for line in stdin.lock().lines() {
        let line = line?;
        let lit = line.trim();
        if lit.is_empty() {
            continue;
        }
        let addr = IpAddr::from_str(lit).unwrap_or_else(|e| {
            panic!("classify-rust: failed to parse {lit:?}: {e}");
        });

        #[cfg(not(nightly_ip))]
        {
            let priv_or_ula = match addr {
                IpAddr::V4(a) => Some(a.is_private()),
                IpAddr::V6(a) => Some(a.is_unique_local()),
            };
            let ll = match addr {
                IpAddr::V4(a) => Some(a.is_link_local()),
                IpAddr::V6(a) => Some(a.is_unicast_link_local()),
            };
            let doc = match addr {
                IpAddr::V4(a) => Some(a.is_documentation()),
                IpAddr::V6(_) => None, // v6 is_documentation is unstable
            };
            let bcast = match addr {
                IpAddr::V4(a) => Some(a.is_broadcast()),
                IpAddr::V6(_) => None,
            };
            writeln!(
                out,
                "{},{},{},{},{},{},{},{}",
                lit,
                fmt_opt(priv_or_ula),
                fmt_opt(Some(addr.is_loopback())),
                fmt_opt(ll),
                fmt_opt(Some(addr.is_multicast())),
                fmt_opt(Some(addr.is_unspecified())),
                fmt_opt(doc),
                fmt_opt(bcast),
            )?;
        }

        #[cfg(nightly_ip)]
        {
            let is_global = match addr {
                IpAddr::V4(a) => Some(a.is_global()),
                IpAddr::V6(a) => Some(a.is_global()),
            };
            let is_unicast_global = match addr {
                IpAddr::V4(_) => None,
                IpAddr::V6(a) => Some(a.is_unicast_global()),
            };
            let is_shared = match addr {
                IpAddr::V4(a) => Some(a.is_shared()),
                IpAddr::V6(_) => None,
            };
            let is_reserved = match addr {
                IpAddr::V4(a) => Some(a.is_reserved()),
                IpAddr::V6(_) => None,
            };
            let is_bench = match addr {
                IpAddr::V4(a) => Some(a.is_benchmarking()),
                IpAddr::V6(a) => Some(a.is_benchmarking()),
            };
            let is_doc = match addr {
                IpAddr::V4(a) => Some(a.is_documentation()),
                IpAddr::V6(a) => Some(a.is_documentation()),
            };
            let is_v4m = match addr {
                IpAddr::V4(_) => None,
                IpAddr::V6(a) => Some(a.is_ipv4_mapped()),
            };
            writeln!(
                out,
                "{},{},{},{},{},{},{},{}",
                lit,
                fmt_opt(is_global),
                fmt_opt(is_unicast_global),
                fmt_opt(is_shared),
                fmt_opt(is_reserved),
                fmt_opt(is_bench),
                fmt_opt(is_doc),
                fmt_opt(is_v4m),
            )?;
        }
    }
    out.flush()
}
