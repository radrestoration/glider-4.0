#!/usr/bin/env python3
"""Minimal Mac resource-fork reader (MacBinary I/II input or raw fork).

Format per Inside Macintosh: More Macintosh Toolbox, "Resource Manager
Reference" (resource fork header, map, type list, reference list).
"""
import struct
import sys


def load_fork(path):
    """Return the raw resource-fork bytes from a MacBinary file."""
    blob = open(path, "rb").read()
    # MacBinary header: byte 0 = 0, byte 1 = name length (1..63),
    # data fork length at 0x53, resource fork length at 0x57 (big-endian).
    if blob[0] == 0 and 1 <= blob[1] <= 63 and len(blob) >= 128:
        dlen, rlen = struct.unpack(">II", blob[0x53:0x5B])
        dstart = 128
        rstart = dstart + ((dlen + 127) // 128) * 128
        return blob[rstart:rstart + rlen]
    return blob


def parse(fork):
    """Return {type: {id: (name, data)}}."""
    doff, moff, dlen, mlen = struct.unpack(">IIII", fork[:16])
    m = fork[moff:moff + mlen]
    tl_off, nl_off = struct.unpack(">HH", m[24:28])
    ntypes = struct.unpack(">H", m[tl_off:tl_off + 2])[0] + 1
    out = {}
    for i in range(ntypes):
        e = tl_off + 2 + i * 8
        rtype = m[e:e + 4].decode("mac_roman")
        count, ref_off = struct.unpack(">HH", m[e + 4:e + 8])
        for j in range(count + 1):
            r = tl_off + ref_off + j * 12
            rid, name_off = struct.unpack(">hH", m[r:r + 4])
            attr_off = struct.unpack(">I", m[r + 4:r + 8])[0]
            off = attr_off & 0xFFFFFF
            p = doff + off
            ln = struct.unpack(">I", fork[p:p + 4])[0]
            data = fork[p + 4:p + 4 + ln]
            name = None
            if name_off != 0xFFFF:
                n = nl_off + name_off
                name = m[n + 1:n + 1 + m[n]].decode("mac_roman")
            out.setdefault(rtype, {})[rid] = (name, data)
    return out


if __name__ == "__main__":
    res = parse(load_fork(sys.argv[1]))
    for t in sorted(res):
        for rid in sorted(res[t]):
            name, data = res[t][rid]
            print(f"{t} {rid:6d} {len(data):7d}  {name or ''}")
