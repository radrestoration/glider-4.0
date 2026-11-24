#!/usr/bin/env python3
"""LZSA2 for the disc files (Emmanuel Marty's lzsa, built in ~/retro/tools/lzsa:
set LZSA in tools.cfg).  compress() runs `lzsa -r -f2` (raw block); decode() is a
model of our own 6502 decoder (source/core/lzsa2.s), written from lzsa's
BlockFormat_LZSA2.md and checked against src/expand_block_v2.c - it re-expands
every file and proves the in-place load is safe.

Packed file = LZSA2 raw block + its length (2 bytes, little-endian).  The game loads
it so that it ends at the top of the buffer (BBC &5800, C64 $C800) and unpacks it to
the bottom; the trailer says where the block starts."""
import os
import subprocess
import tempfile


def tool():
    return os.path.expanduser(os.environ.get("LZSA", "lzsa"))


def compress(data):
    with tempfile.TemporaryDirectory() as tmp:
        a, b = os.path.join(tmp, "in"), os.path.join(tmp, "out")
        open(a, "wb").write(data)
        subprocess.run([tool(), "-r", "-f2", a, b], check=True, stdout=subprocess.DEVNULL)
        return open(b, "rb").read()


def decode(comp, base=None):
    """comp -> output.  base: the block's position relative to the output start (the
    in-place load) - then every output write must land below the next unread byte."""
    out = bytearray()
    r, nib, offset = 0, None, 0
    worst = None

    def get():
        nonlocal r
        b = comp[r]
        r += 1
        return b

    def getnib():
        nonlocal nib
        if nib is None:
            b = get()
            nib = b & 15
            return b >> 4
        v, nib = nib, None
        return v

    def put(b):
        nonlocal worst
        if base is not None:
            gap = base + r - len(out)       # next unread byte - this write
            assert gap > 0, f"in-place overrun at output {len(out)}"
            worst = gap if worst is None else min(worst, gap)
        out.append(b)

    def length(n):
        v = getnib()
        n += v
        if v == 15:
            n += get()
            if n == 257:
                n = get() | (get() << 8)
            elif n == 256:
                n = 0
        return n

    while r < len(comp):
        tok = get()
        lits = (tok >> 3) & 3
        if lits == 3:
            lits = length(3)
        for _ in range(lits):
            put(get())
        if r >= len(comp):
            break
        z = (tok >> 5) & 1
        mode = tok & 0xC0
        if mode == 0x00:
            offset = (((getnib() << 1) | z) ^ 0x1E) + 1
        elif mode == 0x40:
            offset = ((get() | (z << 8)) ^ 0xFF) + 1
        elif mode == 0x80:
            n = getnib()
            offset = ((get() | (n << 9) | (z << 8)) ^ 0x1EFF) + 513
        elif not z:
            hi = get()
            offset = (((hi << 8) | get()) ^ 0xFFFF) + 1
        ml = (tok & 7) + 2
        if ml == 9:
            ml = length(9)
            if ml == 0:
                break
        for _ in range(ml):
            put(out[len(out) - offset])
    return bytes(out), worst


def pack(data, room=None):
    """data -> packed file (block + length).  room: the buffer size when it is unpacked
    in place (block loaded to end at room) - checked."""
    comp = compress(data)
    out, _ = decode(comp)
    assert out == data, "LZSA2 model does not re-expand the file"
    if room is not None:
        base = room - 2 - len(comp)
        assert base >= 0, f"{len(data)} bytes: packed file does not fit {room}"
        decode(comp, base)
    return comp + bytes([len(comp) & 0xFF, len(comp) >> 8])
