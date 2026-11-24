#!/usr/bin/env python3
"""Run source/core/lzsa2.s (the 6502 decoder) in the headless simulator on the packed
disc files and compare with the originals.  Group files are unpacked in place, as the
game does (block ends at the top of the 10 KB load buffer); backgrounds go to another
address.  Prints the decoder's size and the time per file (2 MHz).

usage: lzsa2_test.py            (needs build/bbc/disc: make bbc-disk; LZSA in tools.cfg)"""
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, os.path.expanduser(os.environ.get("SIM6502_DIR", "~/retro/ports/petscii-robots-bbc/tools")))
sys.path.insert(0, HERE)
from sim6502 import CPU  # noqa: E402
import lzsa2  # noqa: E402

CA65 = os.path.expanduser(os.environ.get("CA65", "~/retro/emulators/cc65/bin/ca65"))
LD65 = os.path.expanduser(os.environ.get("LD65", "~/retro/emulators/cc65/bin/ld65"))
STUB = """
.setcpu "6502"
.zeropage
SRC: .res 2
DP: .res 2
P2: .res 2
PTR: .res 2
T0: .res 1
T1: .res 1
T2: .res 1
T5: .res 1
T6: .res 1
.code
.include "lzsa2.s"
"""
CFG = """
MEMORY { ZP: start = $10, size = $20, type = rw;
         DEC: start = $0E00, size = $0200, file = %O; }
SEGMENTS { ZEROPAGE: load = ZP, type = zp; DEC: load = DEC, type = ro; CODE: load = DEC, type = ro; }
"""


def build(tmp):
    s, c, o, b = (os.path.join(tmp, n) for n in ("t.s", "t.cfg", "t.o", "t.bin"))
    open(s, "w").write(STUB)
    open(c, "w").write(CFG)
    subprocess.run([CA65, "-I", os.path.join(ROOT, "source", "core"), "-o", o, s], check=True)
    subprocess.run([LD65, "-C", c, "-o", b, o], check=True)
    return open(b, "rb").read()


def main():
    with tempfile.TemporaryDirectory() as tmp:
        code = build(tmp)
    print(f"decoder: {len(code)} bytes")
    disc = os.path.join(ROOT, "build", "bbc", "disc")
    bad = 0
    worst = 0
    for name in sorted(os.listdir(disc)):
        packed = open(os.path.join(disc, name), "rb").read()
        src = (os.path.join(ROOT, "build", "bbc", name) if name[0] == "G"
               else os.path.join(ROOT, "build", "data", "BG" + name[1:]))
        want = open(src, "rb").read()
        blk = packed[:-2]
        assert len(blk) == packed[-2] | packed[-1] << 8
        c = CPU()
        c.m[0x0E00:0x0E00 + len(code)] = code
        if name[0] == "G":              # in place: block ends at the top of &3000-&57FF
            dst, end = 0x3000, 0x5800
        else:                           # background: packed file at the top, output at &8000
            dst, end = 0x8000, 0x5800
        start = end - 2 - len(blk)
        c.m[start:start + len(blk)] = blk
        c.m[end - 2:end] = packed[-2:]
        c.m[0x10], c.m[0x11] = start & 0xFF, start >> 8             # SRC
        c.m[0x12], c.m[0x13] = dst & 0xFF, dst >> 8                 # DP
        c.sp = 0xFD
        c.m[0x1FF], c.m[0x1FE] = 0x0F, 0xFF                         # return to $1000 (pc after rts)
        c.pc = 0x0E00
        c.m[0x1000] = 0x02                                          # (never run)
        t0 = c.cycles
        while c.pc != 0x1000:
            c.step()
            assert c.cycles - t0 < 50_000_000, name
        got = bytes(c.m[dst:dst + len(want)])
        end_dp = c.m[0x12] | c.m[0x13] << 8
        ok = got == want and end_dp == dst + len(want)
        bad += not ok
        t = (c.cycles - t0) / 2e6
        worst = max(worst, t)
        print(f"{name:5s} {len(want):6d} <- {len(packed):6d}  {t:5.2f} s  {'ok' if ok else 'FAIL'}")
    print("all ok" if not bad else f"{bad} FAILED", f"(slowest {worst:.2f} s)")
    return bad


if __name__ == "__main__":
    sys.exit(1 if main() else 0)
