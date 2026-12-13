"""Run parse-libc.py on the 20 named class inputs and write CSV (pton,aton,gai,gai_zone).

Used by replicate.sh to collect musl (alpine:3.20) and Apple (host macOS) libc
columns for parse-classes.csv without needing R installed in those environments.
"""

import csv
import os
import subprocess
import sys

CLASS_INPUTS = [
    "127.0.0.1",
    "0177.0.0.1",
    "192.0.010.1",
    "192.0.048.1",
    "0x7f.0.0.1",
    "2130706433",
    "127.1",
    "1.2.3.",
    "4294967296",
    "127.0.0.1 ",
    "::1",
    "00001::",
    "::ffff:1.2.3.04",
    "fe80:abcd::1",
    "fe80::1%lo0",
    "fe80::1%1",
    "fe80::1%lo0%en0",
    "fe80::1%",
    "::ffff:127.0.0.1",
    "127.0.0.1%lo0",
]


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    probe = os.path.join(here, "parse-libc.py")
    payload = b"".join(s.encode("utf-8") + b"\0" for s in CLASS_INPUTS)
    res = subprocess.run(
        [sys.executable, probe],
        input=payload,
        stdout=subprocess.PIPE,
        check=True,
    )
    parts = res.stdout.split(b"\0")
    if parts and parts[-1] == b"":
        parts.pop()
    assert len(parts) == 4 * len(CLASS_INPUTS), len(parts)

    w = csv.writer(sys.stdout, lineterminator="\n")
    w.writerow(["pton", "aton", "gai", "gai_zone"])
    for i in range(len(CLASS_INPUTS)):
        row = [parts[4 * i + j].decode("utf-8", errors="replace") for j in range(4)]
        w.writerow(row)


if __name__ == "__main__":
    main()
