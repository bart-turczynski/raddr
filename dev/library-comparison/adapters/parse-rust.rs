// NUL-delimited parser adapter for Rust std::net::IpAddr::from_str.
//
// Input:  literal NUL literal NUL ...
// Output: expanded_addr NUL zone NUL ... (Rust std::net has no zone slot)

use std::io::{self, Read, Write};
use std::net::{IpAddr, Ipv6Addr};
use std::str::FromStr;

fn expand_v6(address: Ipv6Addr) -> String {
    address
        .segments()
        .iter()
        .map(|s| format!("{s:04x}"))
        .collect::<Vec<_>>()
        .join(":")
}

fn reading(literal: &str) -> String {
    match IpAddr::from_str(literal) {
        Ok(IpAddr::V4(a)) => a.to_string(),
        Ok(IpAddr::V6(a)) => expand_v6(a),
        Err(_) => String::new(),
    }
}

fn main() -> io::Result<()> {
    let mut payload = Vec::new();
    io::stdin().read_to_end(&mut payload)?;
    if payload.last() == Some(&0) {
        payload.pop();
    }

    let mut out = Vec::new();
    if !payload.is_empty() {
        for raw in payload.split(|b| *b == 0) {
            let addr = std::str::from_utf8(raw).map(reading).unwrap_or_default();
            out.extend_from_slice(addr.as_bytes());
            out.push(0);
            out.push(0);
        }
    }
    io::stdout().write_all(&out)
}
