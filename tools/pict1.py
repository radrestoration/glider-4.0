#!/usr/bin/env python3
"""Decode 1-bit PICT version 1 resources (as used in Glider's B&W Art).

Only the opcodes actually present in Glider's art are handled; anything
else raises, so we notice instead of silently mis-decoding.
Reference: Inside Macintosh: Imaging With QuickDraw, Appendix A
(PICT v1 opcodes are 1 byte; PackBitsRect = $98, BitsRect = $90).
"""
import struct
import numpy as np


def unpackbits(src, pos, nbytes):
    out = bytearray()
    while len(out) < nbytes:
        n = src[pos]; pos += 1
        if n < 128:
            out += src[pos:pos + n + 1]; pos += n + 1
        elif n > 128:
            out += bytes([src[pos]]) * (257 - n); pos += 1
        # n == 128: no-op
    return bytes(out), pos


def rect(d, p):
    return struct.unpack(">hhhh", d[p:p + 8])  # top, left, bottom, right


def decode(d):
    """Return (frame_rect, bitmap) where bitmap[y, x] = 1 for black."""
    frame = rect(d, 2)
    ft, fl, fb, fr = frame
    img = np.zeros((fb - ft, fr - fl), dtype=np.uint8)
    p = 10
    if d[p:p + 2] != b"\x11\x01":
        raise ValueError("not PICT v1")
    p += 2
    while True:
        op = d[p]; p += 1
        if op == 0x00:
            continue
        if op == 0xFF:
            break
        if op == 0x01:                       # clipRgn
            p += struct.unpack(">H", d[p:p + 2])[0]
        elif op == 0xA0:                     # ShortComment
            p += 2
        elif op == 0xA1:                     # LongComment
            p += 2
            p += 2 + struct.unpack(">H", d[p:p + 2])[0]
        elif op in (0x90, 0x98):             # BitsRect / PackBitsRect
            rowbytes = struct.unpack(">H", d[p:p + 2])[0] & 0x3FFF
            bt, bl, bb, br = rect(d, p + 2)
            st, sl, sb, sr = rect(d, p + 10)
            dt, dl, db, dr = rect(d, p + 18)
            mode = struct.unpack(">H", d[p + 26:p + 28])[0]
            p += 28
            rows = []
            for _ in range(bb - bt):
                if op == 0x90:
                    row = d[p:p + rowbytes]; p += rowbytes
                elif rowbytes < 8:
                    row = d[p:p + rowbytes]; p += rowbytes
                else:
                    cnt = d[p] if rowbytes <= 250 else struct.unpack(">H", d[p:p + 2])[0]
                    p += 1 if rowbytes <= 250 else 2
                    row, _ = unpackbits(d, p, rowbytes)
                    p += cnt
                rows.append(np.unpackbits(np.frombuffer(row, np.uint8)))
            bits = np.array(rows)[:, :br - bl]
            if (sb - st, sr - sl) != (db - dt, dr - dl) or mode != 0:
                raise ValueError(f"scaled/non-srcCopy blit not handled: mode {mode}")
            src = bits[st - bt:sb - bt, sl - bl:sr - bl]
            img[dt - ft:db - ft, dl - fl:dr - fl] = src
        else:
            raise ValueError(f"unhandled PICT v1 opcode ${op:02X} at {p - 1}")
    return frame, img
