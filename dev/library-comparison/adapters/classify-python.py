"""Classification probe for Python stdlib ipaddress.

Input:  one canonical IP literal per line on stdin.
Output: CSV with exact predicate results (TRUE / FALSE / NA).
"""

import csv
import ipaddress
import sys

FIELDS = [
    "address",
    "py_is_private",
    "py_is_global",
    "py_is_loopback",
    "py_is_link_local",
    "py_is_multicast",
    "py_is_reserved",
    "py_is_unspecified",
    "py_is_site_local",
    "py_has_ipv4_mapped",
]


def fmt(val):
    if val is None:
        return "NA"
    return "TRUE" if val else "FALSE"


def main():
    writer = csv.DictWriter(sys.stdout, fieldnames=FIELDS, lineterminator="\n")
    writer.writeheader()
    for line in sys.stdin:
        lit = line.strip()
        if not lit:
            continue
        addr = ipaddress.ip_address(lit)
        is_v6 = addr.version == 6
        writer.writerow({
            "address": lit,
            "py_is_private": fmt(addr.is_private),
            "py_is_global": fmt(addr.is_global),
            "py_is_loopback": fmt(addr.is_loopback),
            "py_is_link_local": fmt(addr.is_link_local),
            "py_is_multicast": fmt(addr.is_multicast),
            "py_is_reserved": fmt(addr.is_reserved),
            "py_is_unspecified": fmt(addr.is_unspecified),
            "py_is_site_local": fmt(addr.is_site_local) if is_v6 else "NA",
            "py_has_ipv4_mapped": fmt(addr.ipv4_mapped is not None) if is_v6 else "NA",
        })


if __name__ == "__main__":
    main()
