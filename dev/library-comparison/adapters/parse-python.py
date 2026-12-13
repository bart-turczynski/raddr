"""NUL-delimited parser adapter for Python stdlib ipaddress.

Input:  literal NUL literal NUL ...
Output: expanded_addr NUL zone NUL ... (two empty fields on rejection)
"""

import ipaddress
import sys


def reading(literal):
    try:
        address = ipaddress.ip_address(literal)
    except ValueError:
        return "", ""

    if address.version == 4:
        return str(address), ""
    raw = address.packed
    expanded = ":".join(
        f"{int.from_bytes(raw[i:i + 2], 'big'):04x}"
        for i in range(0, 16, 2)
    )
    return expanded, address.scope_id or ""


def main():
    payload = sys.stdin.buffer.read()
    literals = payload.split(b"\0")
    if literals and literals[-1] == b"":
        literals.pop()

    out = bytearray()
    for raw in literals:
        try:
            addr, zone = reading(raw.decode("utf-8"))
        except UnicodeError:
            addr, zone = "", ""
        out.extend(addr.encode("utf-8"))
        out.append(0)
        out.extend(zone.encode("utf-8"))
        out.append(0)
    sys.stdout.buffer.write(out)


if __name__ == "__main__":
    main()
