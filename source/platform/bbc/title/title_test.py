#!/usr/bin/env python3
"""Headless test of the BBC title program (build/bbc/TITLE, title.s) in the NMOS 6502
simulator of the PETSCII Robots BBC port (imported in place - GPL, not copied), with the
Master's sideways banks (the banks !BOOT fills: SPR6, B5, DEC7) and the OS calls the
program makes (OSBYTE 19 / &81 / 229, OSFILE load, OSCLI, OSWRCH).  A key script is
played against the frame counter (OSBYTE 19 = one vsync).

Checks, pixel-exact against the pictures tools/title_assets.py draws:
  1. the menu comes up: backdrop + title + panel, the highlight bar on "Start game"
  2. Down moves the bar (then Up); the sprites cross the room and the picture under them
     is put back (it equals the menu again once both have gone)
  3. "How to play": page 1, SPACE, page 2, SPACE, back to the menu
  4. "High scores": the table (the disc's SCORES) is drawn, ESCAPE returns to the menu
  5. "Start game": the chain, LOAD BOOTI 5610 then RUN GAME
usage: title_test.py"""
import os
import re
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(HERE))))
B = os.path.join(ROOT, "build")
sys.path.insert(0, os.path.expanduser(os.environ.get("SIM6502_DIR", "~/retro/ports/petscii-robots-bbc/tools")))
sys.path.insert(0, os.path.join(ROOT, "tools"))
from sim6502 import CPU  # noqa: E402
import title_assets as ta  # noqa: E402
import render_room as rr  # noqa: E402

K_UP, K_DOWN, K_RET, K_SPACE, K_ESC = 0x39, 0x29, 0x49, 0x62, 0x70
md_glide = (0, 0, 48, 20)                               # glideRct 0


class Chain(Exception):
    pass


class Master:
    def __init__(self):
        self.c = CPU()
        code = open(os.path.join(B, "bbc", "TITLE"), "rb").read()
        self.c.m[0x0E00:0x0E00 + len(code)] = code
        self.banks = {n: bytearray(0x4000) for n in range(16)}
        for name, bank, off in (("SPR6", 6, 0), ("DEC7", 7, 0x3ED0), ("B5", 5, 0x2400)):   # !BOOT
            d = open(os.path.join(B, "bbc", name), "rb").read()
            self.banks[bank][off:off + len(d)] = d
        self.rom = 0
        self.c.write_hooks.append(self.hook)
        t = self.c.traps
        t[0xFFEE] = lambda c: None                      # OSWRCH (the VDU set-up)
        t[0xFFF4] = self.osbyte
        t[0xFFF7] = self.oscli
        t[0xFFDD] = self.osfile
        self.frame = 0
        self.script = []                                # [(from frame, {keys})]
        self.keys = set()
        self.cli = []
        self.loads = []
        self.L = {}
        for line in open(os.path.join(B, "bbc", "title.dbg")):
            m = re.match(r'sym\s.*name="(\w+)".*val=0x([0-9A-F]+)', line)
            if m:
                self.L[m.group(1)] = int(m.group(2), 16)

    def hook(self, a, v):
        if a == 0xFE30:
            m = self.c.m
            self.banks[self.rom][:] = m[0x8000:0xC000]
            self.rom = v & 15
            m[0x8000:0xC000] = self.banks[self.rom]

    def osbyte(self, c):
        if c.a == 19:
            self.frame += 1
            self.keys = set()
            for f, ks in self.script:
                if self.frame >= f:
                    self.keys = ks
        elif c.a == 0x81:
            k = c.x ^ 0xFF
            c.x = c.y = 0xFF if k in self.keys else 0

    def oscli(self, c):
        p = c.x | (c.y << 8)
        self.cli.append(bytes(c.m[p:p + 40]).split(b"\r")[0].decode())
        if self.cli[-1].startswith("RUN "):
            raise Chain(self.cli[-1])

    def osfile(self, c):
        m = c.m
        blk = c.x | (c.y << 8)
        assert c.a == 0xFF
        p = m[blk] | (m[blk + 1] << 8)
        name = bytes(m[p:p + 20]).split(b"\r")[0].decode().split(".")[-1]
        path = os.path.join(B, "bbc", name)
        if not os.path.exists(path):
            path = os.path.join(B, "data", name)
        d = open(path, "rb").read()
        addr = m[blk + 2] | (m[blk + 3] << 8)
        if m[blk + 6]:                                  # at the file's own (catalogue) address
            addr = 0x5800 - len(d)
        m[addr:addr + len(d)] = d
        self.loads.append(name)

    def run_to_frame(self, f, limit=400_000_000):
        c = self.c
        n = 0
        while self.frame < f:
            c.step()
            n += 1
            assert n < limit, "runaway"

    def screen(self):
        raw = np.frombuffer(bytes(self.c.m[0x5800:0x8000]), np.uint8).reshape(32, 40, 8)
        bits = np.unpackbits(raw[..., None], axis=3)
        return bits.transpose(0, 2, 1, 3).reshape(256, 320)


def with_bar(menu, bar, item):
    img = menu.copy()
    y0 = bar["tops"][item]
    img[y0:y0 + bar["h"], bar["bx0"] * 8:(bar["bx1"] + 1) * 8] ^= 1
    return img


def check(name, got, want):
    d = got != want
    if d.any():
        ys, xs = np.nonzero(d)
        print(f"  {name}: FAIL {d.sum()} px differ, first at ({xs[0]},{ys[0]})")
        from PIL import Image
        Image.fromarray(np.hstack([got, want, d.astype(np.uint8)]) * 255).save(
            os.path.join(B, "bbc", "title_fail.png"))
        return 1
    print(f"  {name}: ok")
    return 0


def main():
    art = rr.load_art()
    menu, bar = ta.menu_screen(art)
    p1, p2 = ta.help_pages(art)
    sim = Master()
    L = sim.L
    c = sim.c
    bad = 0
    c.pc = 0x0E00
    sim.script = []
    n = 0
    while c.pc != L["LOOP"]:
        c.step()
        n += 1
        assert n < 400_000_000, "no menu"
    print(f"menu up after {c.cycles / 2e6:.2f} s of 6502 time; loads {sim.loads}")
    bad += check("menu", sim.screen(), with_bar(menu, bar, 0))

    # the flyers: after N loop passes the glider is at x = -48 + 4 N, the plane at -200 + 4 N
    sheet, masks = art[128], art[129]

    def flyers(img, gx, px):
        out = img.copy()
        for rect, x, y in ((md_glide, gx, ta.FLY_Y[0]), ((0, 318, 35, 333), px, ta.FLY_Y[1])):
            l, t, r, b = rect
            for yy in range(b - t):
                for xx in range(r - l):
                    if masks[t + yy, l + xx] and 0 <= x + xx < 320:
                        out[y + yy, x + xx] = sheet[t + yy, l + xx]
        return out

    def passes(k):
        for _ in range(k):
            c.step()
            while c.pc != L["LOOP"]:
                c.step()
    passes(30)
    bad += check("flying (glider x 72, plane off screen)", sim.screen(), flyers(with_bar(menu, bar, 0), -48 + 120, -200 + 120))
    passes(45)
    bad += check("flying (glider x 252, plane x 100)", sim.screen(), flyers(with_bar(menu, bar, 0), -48 + 300, -200 + 300))

    # Down, Down, Up: the bar on "High scores"; the sprites cross and go round again
    base = sim.frame
    sim.script = [(base + 4, {K_DOWN}), (base + 8, set()), (base + 12, {K_DOWN}), (base + 16, set()),
                  (base + 20, {K_UP}), (base + 24, set())]
    sim.run_to_frame(base + 30)
    sim.script = []
    passes(1)
    bad += check("bar on item 1 (Down, Down, Up), rows below the flyers", sim.screen()[90:, :],
                 with_bar(menu, bar, 1)[90:, :])

    # How to play: item 2
    base = sim.frame
    sim.script = [(base + 3, {K_DOWN}), (base + 6, set()), (base + 9, {K_RET}), (base + 12, set())]
    n = 0
    start = sim.frame
    while sim.frame < base + 60:
        c.step()
    bad += check("help page 1", sim.screen(), p1)
    base = sim.frame
    sim.script = [(base + 3, {K_SPACE}), (base + 6, set())]
    sim.run_to_frame(base + 40)
    bad += check("help page 2", sim.screen(), p2)
    base = sim.frame
    sim.script = [(base + 3, {K_SPACE}), (base + 6, set())]
    sim.run_to_frame(base + 12)
    # back on the menu, bar still on item 2
    bad += check("menu again, bar on item 2", sim.screen()[90:, :], with_bar(menu, bar, 2)[90:, :])

    # High scores: Up (item 1), RETURN
    base = sim.frame
    sim.script = [(base + 3, {K_UP}), (base + 6, set()), (base + 9, {K_RET}), (base + 12, set())]
    sim.run_to_frame(base + 60)
    scr = sim.screen()
    ink = int(scr.sum())
    print(f"  high scores: screen has {ink} black pixels, SCORES loaded: {'SCORES' in sim.loads}")
    bad += 0 if ("SCORES" in sim.loads and 2000 < ink < 30000) else 1
    base = sim.frame
    sim.script = [(base + 3, {K_ESC}), (base + 6, set())]
    sim.run_to_frame(base + 14)
    bad += check("menu after the table", sim.screen()[90:, :], with_bar(menu, bar, 1)[90:, :])

    # Start game: Up (item 0), RETURN
    base = sim.frame
    sim.script = [(base + 3, {K_UP}), (base + 6, set()), (base + 9, {K_RET})]
    try:
        sim.run_to_frame(base + 60)
        print("  start: FAIL no chain")
        bad += 1
    except Chain as e:
        ok = sim.cli == ["LOAD BOOTI 5610", "RUN GAME"]
        print(f"  start: {sim.cli} {'ok' if ok else 'FAIL'}")
        bad += 0 if ok else 1
    print("title test:", "PASS" if not bad else f"FAIL ({bad})")
    return bad


if __name__ == "__main__":
    sys.exit(1 if main() else 0)
