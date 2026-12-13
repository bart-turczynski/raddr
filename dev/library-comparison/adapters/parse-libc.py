"""NUL-delimited parser adapter for native libc (inet_pton, inet_aton, getaddrinfo).

Portable across glibc, musl, and Apple libc.
Input:  literal NUL literal NUL ...
Output: pton_addr NUL aton_addr NUL gai_addr NUL gai_zone NUL ...
"""

import ctypes
import ctypes.util
import socket
import sys

libc = ctypes.CDLL(ctypes.util.find_library("c") or None, use_errno=True)


class in_addr(ctypes.Structure):
    _fields_ = [("s_addr", ctypes.c_uint32)]


libc.inet_pton.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_void_p]
libc.inet_pton.restype = ctypes.c_int
libc.inet_aton.argtypes = [ctypes.c_char_p, ctypes.POINTER(in_addr)]
libc.inet_aton.restype = ctypes.c_int


def expand4(raw_bytes):
    return ".".join(str(b) for b in raw_bytes)


def expand6(raw_bytes):
    return ":".join(
        f"{int.from_bytes(raw_bytes[i:i + 2], 'big'):04x}"
        for i in range(0, 16, 2)
    )


def pton(raw):
    if b"\0" in raw:
        return ""
    buf4 = (ctypes.c_ubyte * 4)()
    if libc.inet_pton(socket.AF_INET, raw, ctypes.byref(buf4)) == 1:
        return expand4(bytes(buf4))
    buf6 = (ctypes.c_ubyte * 16)()
    if libc.inet_pton(socket.AF_INET6, raw, ctypes.byref(buf6)) == 1:
        return expand6(bytes(buf6))
    return ""


def aton(raw):
    if b"\0" in raw:
        return ""
    buf = in_addr()
    if libc.inet_aton(raw, ctypes.byref(buf)) == 0:
        return ""
    return expand4(buf.s_addr.to_bytes(4, sys.byteorder))


def gai(raw):
    try:
        s = raw.decode("utf-8")
        info = socket.getaddrinfo(
            s, None, socket.AF_UNSPEC, 0, 0, socket.AI_NUMERICHOST
        )
    except (OSError, UnicodeError, ValueError):
        return "", ""
    fam, _type, _proto, _canon, sockaddr = info[0]
    if fam == socket.AF_INET:
        return sockaddr[0], ""
    if fam == socket.AF_INET6:
        host = sockaddr[0].split("%", 1)[0]
        scope = str(sockaddr[3]) if sockaddr[3] else ""
        return expand6(socket.inet_pton(socket.AF_INET6, host)), scope
    return "", ""


def main():
    payload = sys.stdin.buffer.read()
    literals = payload.split(b"\0")
    if literals and literals[-1] == b"":
        literals.pop()

    out = bytearray()
    for raw in literals:
        p = pton(raw)
        a = aton(raw)
        ga, gz = gai(raw)
        for field in (p, a, ga, gz):
            out.extend(field.encode("utf-8"))
            out.append(0)
    sys.stdout.buffer.write(out)


if __name__ == "__main__":
    main()
