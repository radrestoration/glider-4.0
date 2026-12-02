#!/usr/bin/env python3
"""Decode the version 2 PICTs of Glider's About box (Glider.r PICT 228 / 229).

Only the opcodes those pictures contain are handled; anything else raises, so we notice
instead of silently mis-decoding.  Reference: Inside Macintosh: Imaging With QuickDraw,
Appendix A (version 2: 2-byte opcodes, word aligned) and chapter 4 (PixMap, ColorTable).

    $0011 $02FF  version 2           $0C00  header (24 bytes)
    $001E        DefHilite           $0001  clip region (size word + data)
    $00A0 / $00A1  short / long comment
    $0098        PackBitsRect        $0099  PackBitsRgn (+ a mask region, which we skip:
                                             both pictures' masks are their whole frame)
    $00FF        end
"""
import struct

import numpy as np


def _unpackbits(src, pos, nbytes):
    out = bytearray()
    while len(out) < nbytes:
        n = src[pos]
        pos += 1
        if n < 128:
            out += src[pos:pos + n + 1]
            pos += n + 1
        elif n > 128:
            out += bytes([src[pos]]) * (257 - n)
            pos += 1
    return bytes(out[:nbytes])


def _w(d, p):
    return struct.unpack(">H", d[p:p + 2])[0]


def decode(d):
    """-> (H, W, 3) uint8 RGB (8 bits from the colour table's 16)"""
    t, l, b, r = struct.unpack(">4h", d[2:10])
    img = np.full((b - t, r - l, 3), 255, np.uint8)
    p = 10
    if d[p:p + 4] != b"\x00\x11\x02\xff":
        raise ValueError("not a version 2 PICT")
    p += 4
    while True:
        p += p & 1
        op = _w(d, p)
        p += 2
        if op == 0x0C00:
            p += 24
        elif op == 0x001E:
            pass
        elif op == 0x0001:
            p += _w(d, p)
        elif op == 0x00A0:
            p += 2
        elif op == 0x00A1:
            p += 2 + _w(d, p + 2) + 2
        elif op == 0x00FF:
            return img
        elif op in (0x0098, 0x0099):
            rb = _w(d, p)
            p += 2
            if not rb & 0x8000:
                raise ValueError("1-bit BitMap in a v2 PICT: not handled")
            rb &= 0x3FFF
            bt, bl, bb, br = struct.unpack(">4h", d[p:p + 8])
            p += 8
            psize = _w(d, p + 18)                          # pmVersion packType packSize hRes vRes pixelType
            if _w(d, p + 2) not in (0, 1) or psize not in (1, 2, 4, 8):
                raise ValueError("pixmap packing / depth not handled")
            p += 36
            flags, n = _w(d, p + 4), _w(d, p + 6) + 1      # ctSeed ctFlags ctSize
            p += 8
            ct = {}
            for i in range(n):
                v, cr, cg, cb = struct.unpack(">4H", d[p:p + 8])
                p += 8
                ct[i if flags & 0x8000 else v] = (cr >> 8, cg >> 8, cb >> 8)
            st, sl, sb, sr = struct.unpack(">4h", d[p:p + 8])
            dt, dl, db, dr = struct.unpack(">4h", d[p + 8:p + 16])
            p += 18                                        # + the transfer mode
            if (sb - st, sr - sl) != (db - dt, dr - dl):
                raise ValueError("scaled CopyBits: not handled")
            if op == 0x0099:
                p += _w(d, p)
            for y in range(bb - bt):
                if rb < 8:
                    row = d[p:p + rb]
                    p += rb
                else:
                    if rb > 250:
                        c = _w(d, p)
                        p += 2
                    else:
                        c = d[p]
                        p += 1
                    row = _unpackbits(d, p, rb)
                    p += c
                if not st <= y + bt < sb:
                    continue
                bits = np.unpackbits(np.frombuffer(row, np.uint8))
                vals = bits[:(len(bits) // psize) * psize].reshape(-1, psize) @ (1 << np.arange(psize - 1, -1, -1))
                for x in range(sl - bl, sr - bl):
                    img[y + bt - st + dt - t, x + bl - sl + dl - l] = ct[int(vals[x])]
        else:
            raise ValueError(f"unhandled PICT v2 opcode ${op:04X} at {p - 2}")


def to_1bit(img):
    """RGB -> 1 = black: each colour to the nearer of black and white.  Our reading of
    what a Mac in black and white shows (CopyBits to a 1-bit port maps colours through
    the destination's inverse table, i.e. to the closest of its two colours) - not
    checked on a Mac."""
    c = img.astype(int)
    return ((c ** 2).sum(2) <= ((255 - c) ** 2).sum(2)).astype(np.uint8)
