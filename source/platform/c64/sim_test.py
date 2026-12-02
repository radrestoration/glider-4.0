#!/usr/bin/env python3
"""Headless test of the C64 prototype: runs build/glider-c64.prg in the 6502 simulator
from the PETSCII Robots BBC port (imported in place, not copied - GPL) with a C64-ish
machine around it: VIC-II / CIA registers, the keyboard matrix, KERNAL SETNAM/SETLFS/
LOAD served from build/data, and the raster IRQ delivered every frame through the KERNAL
entry ($0314, exit $EA81).  No emulator, no display.

  1. room build: for each room, the clean room at $3002 must equal
     tools/render_room.compose (as in the BBC test), plus the 6502 time it took.
  2. play: fly right holding X; after the IRQ has applied a frame, the picture the VIC
     shows (bitmap of the bank in $DD00 + the hardware sprites) must equal the model:
     room window at the displayed view, strip on top (tools/font.py), shadow and glider
     from the Mac art.  Also: how far the displayed view lags the camera.
Frame length: 17,095 cycles (NTSC 263 x 65), less 1,000 for bad lines and ~300 for
sprite DMA while the display is on - an estimate, not cycle-exact VIC timing.
usage: sim_test.py [rooms, e.g. 1-40] [updates]
"""
import collections
import os
import re
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
B = os.path.join(ROOT, "build")
sys.path.insert(0, os.path.expanduser(os.environ.get("SIM6502_DIR", "~/retro/ports/petscii-robots-bbc/tools")))
sys.path.insert(0, os.path.join(ROOT, "tools"))
sys.path.insert(0, os.path.join(ROOT, "source", "platform", "bbc"))
from sim6502 import CPU  # noqa: E402
import house as housemod  # noqa: E402
import make_data as md  # noqa: E402
import render_room as rr  # noqa: E402
import sim_test as bbc  # noqa: E402  (reference_room, strip_model, NP)
import font  # noqa: E402
import marks_model  # noqa: E402
import bbc_assets as ba  # noqa: E402

FLOORY = 325
ROOMBASE = 0x3100
FRAME_OFF, FRAME_ON = 17095, 17095 - 1000 - 300


def labels():
    """the game's labels; those of a scope (the overlay, ovl.s) as "OVL::NAME" """
    d, scopes = {}, {}
    lines = open(os.path.join(B, "c64", "glider.dbg")).read().splitlines()
    for l in lines:
        if l.startswith("scope\t"):
            f = dict(kv.split("=", 1) for kv in l.split("\t", 1)[1].strip().split(","))
            scopes[f["id"]] = f["name"].strip('"')
    for l in lines:
        if l.startswith("sym\t") and "type=lab" in l:
            f = dict(kv.split("=", 1) for kv in l.split("\t", 1)[1].strip().split(","))
            if "val" in f:
                sc = scopes.get(f.get("scope", "0"), "")
                d[(sc + "::" if sc else "") + f["name"].strip('"')] = int(f["val"], 16)
    return d


class C64(CPU):
    def __init__(self):
        super().__init__()
        self.io = bytearray(0x1000)
        self.io[0xD00] = 0x97                       # $DD00: VIC bank 0
        self.m[1] = 0x37                            # KERNAL's $01
        self.keys = set()                           # (row, col)
        self.joy = 0                                # $DC00 bits pulled low
        self.tb_start = self.tb_stop = 0
        self.irq_pending = False
        self.frames = 0

    def io_in(self):
        """$01: I/O at $D000 when LORAM or HIRAM is set and CHAREN is set"""
        p = self.m[1]
        return bool(p & 3) and bool(p & 4)

    def rd(self, a):
        a &= 0xFFFF
        if 0xD000 <= a < 0xE000 and self.io_in():
            r = a - 0xD000
            if a == 0xDC01:
                rows = ~self.io[0xC00] & 0xFF
                v = 0xFF
                for row, col in self.keys:
                    if rows & (1 << row):
                        v &= ~(1 << col)
                return v & 0xFF
            if a in (0xD011, 0xD012) and getattr(self, "machine", None):     # the raster line
                line = self.machine.raster()
                return (self.io[0x011] & 0x7F) | ((line >> 1) & 0x80) if a == 0xD011 else line & 0xFF
            if a == 0xDC00:
                return self.io[r] & ~self.joy & 0xFF
            if a in (0xDD06, 0xDD07):
                end = self.tb_stop if self.tb_stop >= self.tb_start else self.cycles
                v = 0xFFFF - (end - self.tb_start) // 10227
                return v & 0xFF if a == 0xDD06 else v >> 8
            return self.io[r]
        return self.m[a]

    def wr(self, a, v):
        a &= 0xFFFF
        v &= 0xFF
        if 0xD000 <= a < 0xE000 and self.io_in():
            if a == 0xDD0F:
                if v & 1:
                    self.tb_start, self.tb_stop = self.cycles, -1
                else:
                    self.tb_stop = self.cycles
            self.io[a - 0xD000] = v
            return
        self.m[a] = v

    def step(self):
        if self.pc == 0xEA81:                       # KERNAL IRQ exit
            self.y, self.x, self.a = self.pull(), self.pull(), self.pull()
            self.setp(self.pull())
            lo, hi = self.pull(), self.pull()
            self.pc = (hi << 8) | lo
            self.cycles += 18
            return
        super().step()

    def irq(self):
        self.push(self.pc >> 8)
        self.push(self.pc & 0xFF)
        self.push(self.p() & 0xEF)
        self.i = 1
        if not self.m[1] & 2:                       # HIRAM clear: RAM at $FFFE (our own handler saves the registers)
            self.pc = self.rw(0xFFFE)
            self.cycles += 7
            return
        for v in (self.a, self.x, self.y):          # KERNAL $FF48: pha/txa/pha/tya/pha
            self.push(v)
        self.pc = self.rw(0x0314)
        self.cycles += 7 + 29


class Machine:
    def __init__(self):
        self.c = c = C64()
        self.L = labels()
        prg = open(os.path.join(B, "glider-c64.prg"), "rb").read()
        addr = prg[0] | (prg[1] << 8)
        c.m[addr:addr + len(prg) - 2] = prg[2:]
        c.m[0xBA] = 8
        t = c.traps
        t[0xFF90] = lambda c: None                  # SETMSG
        t[0xFFBD] = self.setnam
        t[0xFFBA] = self.setlfs
        t[0xFFD5] = self.load
        t[0xFFD2] = lambda c: None
        t[0xFFD8] = self.save                       # the overlay's high scores
        t[0xFFC0] = self.open                       # (OPEN 15: "S0:SCORES" scratches)
        t[0xFFC3] = lambda c: setattr(c, "c", 0)    # CLOSE
        t[0xFF9F] = lambda c: None                  # SCNKEY
        t[0xFFE4] = self.getin
        self.typed = []                             # PETSCII codes GETIN hands out
        self.disc = {}                              # files written (SCORES)
        self.scores_file = True                     # False: no SCORES on the disc
        self.loads = []
        self.next_frame = FRAME_OFF
        self.chain = int(os.environ.get("CHAIN", 0))     # the house chain on the disc (tools/make_data.py CHAINS)
        c.machine = self

    def raster(self):
        """the line the beam is on: the raster IRQ (IRQLINE 252) fires at next_frame"""
        flen = FRAME_ON if self.c.io[0x011] & 0x10 else FRAME_OFF
        t = self.c.cycles - (self.next_frame - flen)
        return (252 + t * 263 // flen) % 263

    def boot(self):
        """START, the title (RETURN: "Start game"), up to the first update"""
        L = self.L
        self.c.pc = L["START"]
        self.run_until(L["OVL::LOOP"])
        self.c.keys = {(0, 1)}
        self.run_until(L["STEP"])
        self.c.keys = set()

    def setlfs(self, c):
        self.sec = c.y                              # secondary address: 1 = the file's own address

    def setnam(self, c):
        p = c.x | (c.y << 8)
        self.name = bytes(c.m[p:p + c.a]).decode()

    def save(self, c):
        p = c.m[c.a] | (c.m[c.a + 1] << 8)
        end = c.x | (c.y << 8)
        self.disc[self.name] = bytes(c.m[p:end])
        c.c = 0

    def open(self, c):
        if self.name.startswith("S0:"):
            self.disc.pop(self.name[3:], None)
        c.c = 0

    def getin(self, c):
        c.a = self.typed.pop(0) if self.typed else 0
        c.z = int(c.a == 0)
        c.c = 0

    def load(self, c):
        ovl = os.path.join(B, "c64", "ovl")
        if self.name == "OVL" or os.path.exists(os.path.join(ovl, self.name)) or self.name == "SCORES":
            addr = c.x | (c.y << 8)
            if self.name == "OVL":
                d, addr = open(os.path.join(B, "c64", "OVL"), "rb").read(), 0x3200
                assert self.sec == 1
            elif self.name == "SCORES":
                assert self.sec == 0
                if self.name in self.disc:
                    d = self.disc[self.name]
                elif self.scores_file:
                    d = open(os.path.join(B, "data", "houses", str(self.chain), "SCORES"), "rb").read()
                else:
                    c.c, c.a = 1, 4                     # file not found
                    return
            else:
                d = open(os.path.join(ovl, self.name), "rb").read()
                if self.sec == 1:                       # packed: its end at $C800
                    addr = 0xC800 - len(d)
            c.m[addr:addr + len(d)] = d
            end = addr + len(d)
            c.x, c.y, c.c = end & 0xFF, end >> 8, 0
            self.loads.append(self.name)
            return
        cdir = os.path.join(B, "data", "houses", str(self.chain))
        d = open(os.path.join(B, "c64", "data", str(self.chain), self.name), "rb").read() if self.name[0] == "G" \
            else open(os.path.join(cdir if self.name[0] == "H" else B + "/data", self.name), "rb").read()
        addr = c.x | (c.y << 8)
        if self.name[0] == "G" or self.name.startswith("BG"):      # LZSA2 file: its end at $C800
            import lzsa2
            if self.name[0] == "G":
                import c64_assets
                d = c64_assets.add_code(d, self.name, self.chain)
            d = lzsa2.pack(d, 0x4000)
            assert self.sec == 1
            addr = 0xC800 - len(d)
        else:
            assert self.sec == 0 and self.name[0] == "H", self.name   # house headers load to HDR
        c.m[addr:addr + len(d)] = d
        end = addr + len(d)
        c.x, c.y, c.c = end & 0xFF, end >> 8, 0
        self.loads.append(self.name)

    def tick(self):
        c = self.c
        c.step()
        if c.cycles >= self.next_frame:
            on = c.io[0x011] & 0x10
            self.next_frame += FRAME_ON if on else FRAME_OFF
            if c.io[0x01A] & 1:
                c.irq_pending = True
        if c.irq_pending and not c.i:
            c.irq_pending = False
            c.irq()

    def run_until(self, addr, limit=400_000_000):
        c = self.c
        start = c.cycles
        while True:
            self.tick()
            if c.pc == addr:
                return c.cycles - start
            if c.cycles - start > limit:
                raise RuntimeError("runaway at $%04X" % c.pc)

    def call(self, addr):
        c = self.c
        s = 0xFFF0
        c.push((s - 1) >> 8)
        c.push((s - 1) & 0xFF)
        saved, saved_i = c.pc, c.i
        c.pc = addr
        if addr in (self.L["BUILDROOM"], self.L["NEWGAME"]):
            c.i = False                             # (a room change fades: it waits for frames)
        n = self.run_until(s)
        c.pc, c.i = saved, saved_i
        return n

    def b(self, name, i=0):
        return self.c.m[self.L[name] + i]

    def w(self, name):
        v = self.b(name) | (self.b(name, 1) << 8)
        return v - 0x10000 if v & 0x8000 else v

    def room_copy(self):
        m = self.c.m
        # cell rows (platform.inc ROOMBASE): cell (row, column) = its 8 lines at ROOMBASE + row * 512 + column * 8
        a = np.frombuffer(bytes(m[ROOMBASE:ROOMBASE + 43 * 512]), np.uint8).reshape(43, 64, 8)
        cols = a.transpose(1, 0, 2).reshape(64, 344)[:, :md.LINES]
        return np.unpackbits(cols.T.copy(), axis=1)

    def displayed(self, nspr=6):
        """what the VIC shows in the 320 x 200 display window, 1 = black (sprites 0 .. nspr - 1: the game's
        6 and 7 are the band and the score, checked on their own; the title's flyers use all 8)"""
        m, io = self.c.m, self.c.io
        bank = (3 - (io[0xD00] & 3)) * 0x4000
        d018 = io[0x018]
        screen = bank + (d018 >> 4) * 0x400
        bitmap = bank + (0x2000 if d018 & 8 else 0)
        assert io[0x011] & 0x30 == 0x30 and not io[0x016] & 0x10, "hires bitmap, display on"
        assert all(v == 0x01 for v in m[screen:screen + 1000]), "colours"
        bm = np.frombuffer(bytes(m[bitmap:bitmap + 8000]), np.uint8).reshape(25, 40, 8)
        img = np.unpackbits(bm.transpose(0, 2, 1).reshape(200, 40), axis=1)
        for i in range(nspr - 1, -1, -1):           # sprite 0 has the highest priority
            if not io[0x015] & (1 << i):
                continue
            x = io[2 * i] + (256 if io[0x010] & (1 << i) else 0) - 24
            y = io[2 * i + 1] - 50
            data = m[bank + m[screen + 0x3F8 + i] * 64:][:63]
            colour = 1 if io[0x027 + i] & 15 == 0 else 0
            bits = np.unpackbits(np.frombuffer(bytes(data), np.uint8)).reshape(21, 24)
            for yy, xx in zip(*np.nonzero(bits)):
                if 0 <= y + yy < 200 and 0 <= x + xx < 320:
                    img[y + yy, x + xx] = colour
        return img


def model(sim, art, h, room, vx, vy, objects=True):
    sheet, masks = art[128], art[129]
    if objects:                                     # the cycle objects, as the core has them now
        import objects_model
        room = room.copy()
        mirror_model(room, sim, sheet, masks)       # (DrawScene: the reflection first)
        objects_model.draw(room, sim, art)
    v = room[vy * 8:vy * 8 + 200, vx * 8:vx * 8 + 320].copy()
    v[0:8] = bbc.strip_model(sim, h)
    if not sim.b("MIRROR"):                         # the vent markers (a mirror room has none: no room for the code)
        marks_model.apply(v, marks_model.events(sim), vx, vy, 25)

    def put(rect, x, y, pat=None):
        l, t, r, b = rect
        for yy in range(b - t):
            for xx in range(r - l):
                if not masks[t + yy, l + xx]:
                    continue
                if pat is not None and not (pat[yy & 7] >> (7 - (xx & 7))) & 1:
                    continue
                if 0 <= y + yy < 200 and 0 <= x + xx < 320:
                    v[y + yy, x + xx] = sheet[t + yy, l + xx]

    gx, gy = sim.w("GX") - vx * 8, sim.w("GY") - vy * 8
    mode, ph, src = sim.b("MODE"), sim.b("PHASE"), sim.b("SRCNUM")
    if mode != 5:                                   # (the burning glider takes the shadow's sprites)
        put(md.SHADO[0 if sim.b("ISRIGHT") else 1], gx, min(FLOORY - vy * 8, 200 - 11))   # (the height cue)
    if mode == 5:
        put(ba.BURN_RECTS[src - 24], gx, gy)
    elif mode == 8:                                 # shredded: its bottom SHREDH lines, clipped at the glider's top
        sy = gy + sim.b("SHREDH") - 36
        l, t, r, b = ba.SHRED_RECT
        for yy in range(b - t):
            for xx in range(r - l):
                if masks[t + yy, l + xx] and gy <= sy + yy and 0 <= sy + yy < 200 and 0 <= gx + xx < 320:
                    v[sy + yy, gx + xx] = sheet[t + yy, l + xx]
    elif mode in (1, 2):
        lvl = bbc.NP[mode][ph] - 10
        put(md.GLIDE[src], gx, gy, FADEPAT[0 if sim.b("ISRIGHT") else 1][lvl])
    elif mode in (3, 4):
        put(md.GLIDE[bbc.NP[mode][ph]], gx, gy)
    else:
        put(md.GLIDE[src], gx, gy)
    return v


FADEPAT = None


def mirror_model(room, sim, sheet, masks):
    """G-PlayActive.p DrawScene: glideRct[srcNum] CopyMask'ed 16 px left / 32 px up of the glider, clipped to the
    mirror (MIRL .. MIRR - 1, MIRT .. MIRB - 1) pixel by pixel; nothing while burning (srcNum 24-27)"""
    src = sim.b("SRCNUM")
    if not sim.b("MIRROR") or src >= 10:
        return
    ml, mt, mr, mb = (sim.w(n) for n in ("MIRL", "MIRT", "MIRR", "MIRB"))
    gx, gy = sim.w("GX") - 16, sim.w("GY") - 32
    l, t, r, b = md.GLIDE[src]
    for yy in range(b - t):
        for xx in range(r - l):
            x, y = gx + xx, gy + yy
            if masks[t + yy, l + xx] and ml <= x < mr and mt <= y < mb:
                room[y, x] = sheet[t + yy, l + xx]


def mirror_test(sim, art, h):
    """room 4's mirror: the reflection (a software object built from SPRTMP each update) at several positions and
    pixel shifts, clipped at the mirror's sides / top / bottom, during a turn (the reflection stays glideRct[srcNum],
    the glider shows the turning picture), and put back when the glider leaves it"""
    L, m = sim.L, sim.c.m
    errs = []
    m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    m[L["ROOM"]] = 4
    sim.call(L["BUILDROOM"])
    sim.c.keys = set()
    if not sim.b("MIRROR"):
        errs.append("room 4 has no mirror flag")

    def put(gx, gy, mode=0, src=0, phase=0, isright=1):
        for name, v in (("GX", gx), ("GY", gy)):
            m[L[name]], m[L[name] + 1] = v & 255, (v >> 8) & 255
        m[L["MODE"]], m[L["SRCNUM"]], m[L["PHASE"]], m[L["ISRIGHT"]] = mode, src, phase, isright

    def check(what):
        m[L["PAUSED"]] = 1                                   # updates go on drawing, nothing moves
        for _ in range(3):
            sim.run_until(L["STEP"])
        for _ in range(40):                                  # until no flip / redraw / sprite copy is pending
            f0 = sim.b("FRAMES")
            while (sim.b("FRAMES") - f0) & 255 < 3:           # the IRQ copies the sprite registers
                sim.tick()
            sim.run_until(L["STEP"])                         # (between updates: not half way through a redraw)
            if not (sim.b("PENDFLIP") or sim.b("RD_ACT") or sim.b("NEWSPR") or sim.b("DISPOFF")):
                break
        m[L["PAUSED"]] = 0
        sh = sim.b("SHOWN")
        vx, vy = sim.b("VIEWX", sh), sim.b("VIEWY", sh)
        got = sim.displayed()
        want = model(sim, art, h, sim.room_copy(), vx, vy)
        d = got != want
        d[0:8] = False                                       # (the strip says "Paused")
        r0 = sim.room_copy()
        r1 = r0.copy()
        mirror_model(r1, sim, art[128], art[129])
        n = (r0 != r1)[vy * 8 + 8:vy * 8 + 200, vx * 8:vx * 8 + 320].sum()
        shown_px.append(n)
        if d.any():
            ys, xs = np.nonzero(d)
            errs.append(f"{what}: {d.sum()} px differ, first at ({xs[0]},{ys[0]}), view {vx},{vy}"
                        f" [pend {sim.b('PENDFLIP')} rd {sim.b('RD_ACT')} shown {sh}"
                        f" vic {0 if sim.c.io[0xD00] & 3 == 1 else 1} G {sim.w('GX')},{sim.w('GY')}]")
            from PIL import Image
            Image.fromarray(np.hstack([got, want, d.astype(np.uint8)]) * 255).save(
                os.path.join(B, "c64", f"mirror_fail_{len(errs)}.png"))

    shown_px = []                                            # reflection pixels in view, per check
    ml, mt, mr, mb = (sim.w(n) for n in ("MIRL", "MIRT", "MIRR", "MIRB"))
    spots =[(100, 150), (101, 150), (103, 151), (106, 149), (60, 230), (20, 110), (150, 150), (170, 98),
             (mr - 20, mt + 40), (ml + 3, mb + 25), (90, mt + 10)]
    for gx, gy in spots:                                     # (the camera settles first, then the check)
        ty = max(0, min(18, (gy - 32 - 24) // 8))            # the window's top 16 lines above the reflection
        for _ in range(25):
            put(gx, gy)
            m[L["CAMTY"]] = m[L["CAMY"]] = ty                # (the camera only moves on a trigger: none here)
            sim.run_until(L["STEP"])
        put(gx, gy)
        check(f"glider ({gx}, {gy})")
    for k in range(4):                                       # turning right to left: srcNum 0 is reflected
        put(105 + k, 150, mode=3, src=0, phase=3 * k)
        check(f"turn phase {3 * k}")
    for src in (1, 2, 3):
        put(110, 160, src=src, isright=1 if src < 2 else 0)
        check(f"srcNum {src}")
    put(400, 150)                                            # gone from the mirror: the clean room is back
    check("glider away")
    m[L["MODE"]] = 0
    m[L["SRCNUM"]] = 0
    if sum(1 for n in shown_px if n >= 20) < 12:
        errs.append(f"too few checks with the reflection in view: {shown_px}")
    print(f"  reflection pixels in view per check: {shown_px}")
    print("mirror:", "PASS" if not errs else "FAIL: " + "; ".join(errs))
    return 1 if errs else 0


def marks_test(sim, art, h):
    """the vent markers: the camera parked at the top / middle / bottom of rooms with lifts and blowers; the
    displayed picture (bitmap + sprites) must equal the model, which has the markers exactly where
    marks_model says: only for columns whose source is out of the window"""
    L, m = sim.L, sim.c.m
    errs, counts = [], []
    m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    sim.c.keys = set()
    # (room, glider x, glider y, camera row, markers wanted: None = whatever, else how many cells)
    cases = [(1, 90, 60, 0, True), (1, 90, 300, 18, False), (1, 90, 160, 9, True), (9, 215, 300, 18, True),
             (9, 215, 60, 0, True), (39, 130, 300, 18, True), (39, 130, 60, 0, True), (3, 365, 200, 9, True),
             (3, 365, 60, 0, False), (7, 410, 300, 18, False), (14, 420, 300, 18, False)]
    for n, gx, gy, ty, want_marks in cases:
        m[L["ROOM"]] = n
        sim.call(L["BUILDROOM"])
        sim.c.keys = set()
        for _ in range(25):
            for name, v in (("GX", gx), ("GY", gy)):
                m[L[name]], m[L[name] + 1] = v & 255, (v >> 8) & 255
            m[L["CAMTY"]] = m[L["CAMY"]] = ty
            m[L["MODE"]] = 0
            sim.run_until(L["STEP"])
        for name, v in (("GX", gx), ("GY", gy)):
            m[L[name]], m[L[name] + 1] = v & 255, (v >> 8) & 255
        m[L["PAUSED"]] = 1
        for _ in range(3):
            sim.run_until(L["STEP"])
        for _ in range(40):
            f0 = sim.b("FRAMES")
            while (sim.b("FRAMES") - f0) & 255 < 3:
                sim.tick()
            sim.run_until(L["STEP"])
            if not (sim.b("PENDFLIP") or sim.b("RD_ACT") or sim.b("NEWSPR") or sim.b("DISPOFF")):
                break
        m[L["PAUSED"]] = 0
        sh = sim.b("SHOWN")
        vx, vy = sim.b("VIEWX", sh), sim.b("VIEWY", sh)
        got = sim.displayed()
        want = model(sim, art, h, sim.room_copy(), vx, vy)
        d = got != want
        d[0:8] = False
        cells = [] if sim.b("MIRROR") else marks_model.cells(marks_model.events(sim), vx, vy, 25)
        k = sum(last - first + 1 for _, first, last, _ in cells)
        counts.append(k)
        what = f"room {n} glider ({gx}, {gy}) view ({vx}, {vy})"
        if d.any():
            ys, xs = np.nonzero(d)
            errs.append(f"{what}: {d.sum()} px differ, first at ({xs[0]},{ys[0]})")
        if want_marks != bool(k):
            errs.append(f"{what}: {k} marker cells, wanted {'some' if want_marks else 'none'}")
        # (and the model's cells are really on the screen: the bottom / top row has the arrows' black pixels)
        for row, first, last, kind in cells:
            y = (row - vy) * 8 + (3 if kind == 0 else 2)          # line 1 of the 6 (the arrow's tip)
            x0, x1 = (first - vx) * 8, (last - vx) * 8 + 8
            if not got[y, x0:x1].any():
                errs.append(f"{what}: no arrow at row {row}")
    print("  marker cells per case:", counts)
    print("vent markers:", "PASS" if not errs else "FAIL: " + "; ".join(errs[:5]))
    return 1 if errs else 0


def hline_test(sim):
    """core HLINE2 (the grease spill: two black lines into the clean room, now written through the cell rows): spans
    inside a cell, across a cell row's end (y 7, 15 ...), across cell columns, clipped at both sides, in the last cells"""
    L, m = sim.L, sim.c.m
    m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    m[L["ROOM"]] = 13
    sim.call(L["BUILDROOM"])
    errs = []
    room = sim.room_copy().copy()
    cases = [(0, 511, 100), (37, 200, 7), (30, 30, 15), (5, 6, 22), (500, 511, 340), (8, 8, 23), (63, 64, 0),
             (-20, 40, 200), (480, 600, 150), (100, 99, 50)]
    for x0, x1, y in cases:
        for name, v in (("LINE_X0", x0), ("LINE_X1", x1), ("LINE_Y", y)):
            m[L[name]], m[L[name] + 1] = v & 255, (v >> 8) & 255
        sim.call(L["HLINE2"])
        a, b = max(x0, 0), min(x1, 511)
        if a <= b:
            room[y:y + 2, a:b + 1] = 1
        if (sim.room_copy() != room).any():
            errs.append(f"line ({x0}, {x1}) at {y}: {(sim.room_copy() != room).sum()} px differ")
    print("grease line (HLINE2):", "PASS" if not errs else "FAIL: " + "; ".join(errs[:4]))
    return 1 if errs else 0


def fade_test(sim):
    """a room change fades the screen out (before the load), the new room's screen is white until its first view is
    shown, then fades in; the sprites are back after it"""
    L, m = sim.L, sim.c.m
    errs = []
    if not sim.b("ROOMON"):
        errs.append("ROOMON not set with a room on the screen")
    seen = set()
    c = sim.c
    sa = 0x8800
    t0 = c.cycles
    c.pc_saved = c.pc
    # fade out: sample the screens' colour after each step by stepping the call in pieces
    m[L["ROOM"]] = 7
    m[L["WVALID"]] = 0                                    # (a game's first room: the fade)
    saved, saved_i = c.pc, c.i
    c.push(0xFF); c.push(0xEF)
    c.pc, c.i = L["BUILDROOM"], False
    while c.pc != 0xFFF0:
        sim.tick()
        seen.add(m[sa + 500])
    c.pc, c.i = saved, saved_i
    fade_out = {0xB1, 0xC1, 0xF1, 0x11} <= seen
    if not fade_out:
        errs.append(f"fade-out colours seen {sorted(hex(x) for x in seen)}")
    if sim.b("ROOMON") or m[sa + 500] != 0x11 or m[0xC000 + 500] != 0x11:
        errs.append("after the build the screens are not white / ROOMON set")
    seen = set()
    for _ in range(400_000):
        sim.tick()
        seen.add(m[sa + 500])
        if sim.b("ROOMON") and c.pc == L["STEP"]:
            break
    if not {0xF1, 0xC1, 0xB1, 0x01} <= seen or m[sa + 500] != 0x01 or m[0xC000 + 500] != 0x01:
        errs.append(f"fade-in colours seen {sorted(hex(x) for x in seen)}, final {m[sa + 500]:02X}")
    # the wipes (wipe.s): a room entered by a side comes in band by band; Transport / the same room: a cut
    def change(room, side):
        m[L["ROOM"]] = room
        m[L["SIDENO"]] = side
        sim.call(L["BUILDROOM"])
        snaps, f = [], sim.b("FRAMES")
        for _ in range(4_000_000):                        # the colours as each frame starts, and at the end
            sim.tick()
            done = sim.b("ROOMON") and c.pc == L["STEP"]
            if sim.b("FRAMES") != f or done:
                f = sim.b("FRAMES")
                cur = bytes(m[sa:sa + 1000])
                if not snaps or snaps[-1] != cur:
                    snaps.append(cur)
            if done:
                break
        return snaps

    def bands(side):
        """the cells each step reveals: the strip, then the bands"""
        out = [set(range(40))]
        if side in (3, 4):
            for i in range(20):
                c0 = 38 - 2 * i if side == 3 else 2 * i
                out.append({r * 40 + c0 + k for r in range(1, 25) for k in (0, 1)})
        else:
            for i in range(12):
                r0 = 23 - 2 * i if side == 1 else 1 + 2 * i
                out.append({(r0 + k) * 40 + cc for k in (0, 1) for cc in range(40)})
        return out
    room = 7
    for side, name in ((3, "forward"), (4, "backward"), (2, "up the stairs"), (1, "down the stairs")):
        room = 8 if room == 7 else 7
        snaps = change(room, side)
        want, shown = [], set()
        for b in bands(side):
            shown |= b
            want.append(bytes(0x01 if i in shown else 0x11 for i in range(1000)))
        got = [x for x in snaps if any(v == 0x01 for v in x)]
        okw = got == want and all(v == 0x01 for v in m[0xC000:0xC000 + 1000])
        if not okw:
            errs.append(f"wipe {name}: {len(got)} steps (want {len(want)})")
        print(f"  wipe {name} (side {side}): {'ok' if okw else 'FAIL'}")
    snaps = change(room, 0)
    okc = [x for x in snaps if any(v == 0x01 for v in x)] == [bytes([0x01] * 1000)]
    print("  Transport: a cut", "ok" if okc else "FAIL")
    if not okc:
        errs.append("Transport cut")
    snaps = change(room, 3)
    okc = [x for x in snaps if any(v == 0x01 for v in x)] == [bytes([0x01] * 1000)]
    print("  the same room again (light switch): a cut", "ok" if okc else "FAIL")
    if not okc:
        errs.append("light switch cut")
    print("room change fade / wipes:", "PASS" if not errs else "FAIL: " + "; ".join(errs))
    return 1 if errs else 0


def pickup_test(sim, h, art, n=1, amount=500):
    """the clock (event 4) of room n: score, collected bit, gone from the clean room (the
    group file is gone after the build: REMOVEITEM reads KEEPITEMS' copy in ITEMBUF)"""
    L, m = sim.L, sim.c.m
    sim.c.m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    if n != 1:
        sim.c.m[L["ROOM"]] = n
        sim.call(L["BUILDROOM"])
    sim.c.keys = set()
    for _ in range(20):                                   # fade in
        sim.run_until(L["STEP"])
    x = 4 * 12
    rect = [m[L["RECORD"] + 64 + x + 2 + 2 * i] | (m[L["RECORD"] + 64 + x + 3 + 2 * i] << 8) for i in range(4)]
    assert m[L["RECORD"] + 64 + x] == 8, f"room {n} event 4 is a clock"
    l, t, r, b = rect
    for name, v in (("GX", (l + r) // 2 - 24), ("GY", (t + b) // 2 - 10)):
        m[L[name]], m[L[name] + 1] = v & 0xFF, (v >> 8) & 0xFF
    m[L["MODE"]] = 0
    for _ in range(3):
        sim.run_until(L["STEP"])
    supp = sum(sim.b("SUPP", i) << (8 * i) for i in range(3))
    room = dict(h["rooms"][n - 1])
    room["objects"] = [dict(o, amount=0) if i == 4 else o for i, o in enumerate(room["objects"])]
    want = bbc.reference_room({"rooms": [room]}, 1, art)
    errs = []
    if supp != amount:
        errs.append(f"suppScore {supp}, want {amount}")
    if not sim.b("COLLECTED", 2 * n - 2) & 0x10:
        errs.append("COLLECTED bit not set")
    if (sim.room_copy() != want).any():
        errs.append("clock still in the clean room")
    # on the screen: the glider stays (HAL_REFRESH once turned every sprite off until the redraw was shown -
    # on hardware it looked like dying, 2026-11-27), and the redrawn view has no clock
    m[L["PAUSED"]] = 1

    def shown_diff():                                     # the shown bitmap against the room without the clock
        sh = sim.b("SHOWN")
        vx, vy = sim.b("VIEWX", sh), sim.b("VIEWY", sh)
        v = want[vy * 8:vy * 8 + 200, vx * 8:vx * 8 + 320].copy()
        if not sim.b("MIRROR"):
            marks_model.apply(v, marks_model.events(sim), vx, vy, 25)
        return int((sim.displayed(0)[8:] != v[8:]).sum())    # (the bitmap only: no sprites)

    d = shown_diff()                                      # at once, not after a redraw (2026-11-28: it took a good while)
    if d:
        errs.append(f"the shown picture still differs from the room without the clock in {d} px right after the pickup")
    off = 0
    for _ in range(20):
        sim.run_until(L["STEP"])
        if not sim.b("SPEN") & 0x3F:
            off += 1
    if off:
        errs.append(f"glider sprites off in {off} of 20 updates after the pickup")
    d = shown_diff()
    if sim.b("RD_ACT"):
        errs.append("a redraw is still going")
    elif d:
        errs.append(f"the shown picture differs from the room without the clock in {d} px")
    m[L["PAUSED"]] = 0
    print(f"pickup room {n}:", "PASS" if not errs else "FAIL: " + "; ".join(errs))
    return 1 if errs else 0


ENEMY_ROOMS = [5, 6, 9, 10, 12, 14, 34, 36, 39]                 # darts, copters, balloons (house 1)
CYCLE_ROOMS = [6, 8, 13, 16, 23, 24, 28, 30, 35, 36]       # every kind of cycle object (BBC sim_test)


def objects_test(sim, art, h, rooms=CYCLE_ROOMS, updates=90, need_objects=True):
    """the software objects: in each room with candles / outlets / grease / drips / toast / ball / fish the
    displayed picture (VIC memory + hardware sprites) must equal the model, update after update"""
    L, m = sim.L, sim.c.m
    bad = 0
    for n in rooms:
        m[L["ROOM"]] = 1
        sim.call(L["NEWGAME"])
        m[L["ROOM"]] = n
        sim.call(L["BUILDROOM"])
        sim.c.keys = set()
        checks = fails = 0
        kinds = sorted({sim.b("CY_KIND", i) for i in range(sim.b("CY_N"))})
        gx, gy = 200, 100

        def target():
            """position of the first object / enemy that is on show: the glider hangs above it, so the camera shows it"""
            for i in range(sim.b("CY_N")):
                if sim.b("DR_FRAME", i) != 0xFF:
                    return (sim.b("DR_XL", i) | sim.b("DR_XH", i) << 8, sim.b("DR_YL", i) | sim.b("DR_YH", i) << 8)
            for i in range(sim.b("AN_N")):
                if sim.b("DA_FRAME", i) != 0xFF:
                    return (sim.b("AN_XL", i) | sim.b("AN_XH", i) << 8, sim.b("AN_YL", i) | sim.b("AN_YH", i) << 8)
            return None
        seen = 0
        frames = []
        lastf = None
        for k in range(updates):
            tg = target() if (k == 0 or not sim.b("CY_N")) else None     # (hazards: where they were at the start)
            if tg and tg[0] < 600 and tg[1] < 400:
                gx, gy = max(0, min(460, tg[0] - 8)), max(30, tg[1] - 90)
            for name, v in (("GX", gx), ("GY", gy)):
                m[L[name]], m[L[name] + 1] = v & 0xFF, (v >> 8) & 0xFF
            m[L["MODE"]] = 0
            sim.run_until(L["STEP"])
            f = sim.b("FRAMES")
            if lastf is not None and k > 12:
                frames.append((f - lastf) & 0xFF)
            lastf = f
            if sim.b("DISPOFF") or sim.b("PENDFLIP") or sim.b("NEWSPR") or sim.b("RD_ACT"):
                continue
            if sim.b("HASWIN") and sim.b("STPH"):                 # (a lightning flash: storm_test checks those)
                continue
            sh = sim.b("SHOWN")
            vx, vy = sim.b("VIEWX", sh), sim.b("VIEWY", sh)
            if vx == 0xFF:
                continue
            checks += 1
            objs_xy = [(sim.b("DR_XL", i) | sim.b("DR_XH", i) << 8, sim.b("DR_YL", i) | sim.b("DR_YH", i) << 8)
                       for i in range(sim.b("CY_N")) if sim.b("DR_FRAME", i) != 0xFF]
            objs_xy += [(sim.b("AN_XL", i) | sim.b("AN_XH", i) << 8, sim.b("AN_YL", i) | sim.b("AN_YH", i) << 8)
                        for i in range(sim.b("AN_N")) if sim.b("DA_FRAME", i) != 0xFF]
            for x, y in objs_xy:                                  # is any object / enemy inside the window?
                if vx * 8 - 40 < x < vx * 8 + 320 and vy * 8 + 8 - 40 < y < vy * 8 + 200:
                    seen += 1
                    break
            got = sim.displayed()
            want = model(sim, art, h, sim.room_copy(), vx, vy)
            d = got != want
            if d.any():
                fails += 1
                if fails <= 2:
                    ys, xs = np.nonzero(d)
                    print(f"    room {n} update {k}: {d.sum()} px at ({xs[0]},{ys[0]}), view {vx},{vy}")
                    from PIL import Image
                    Image.fromarray(np.hstack([got, want, d.astype(np.uint8)]) * 255).save(
                        os.path.join(B, "c64", f"objects_fail_{n}.png"))
        print(f"  room {n:2d}: kinds {kinds}: {checks} frames checked, {seen} with an object in view, {fails} differ, "
              f"{sum(frames) / max(1, len(frames)):.1f} frames per update (2 = 25 a second)")
        bad += fails > 0 or checks < 5 or (need_objects and seen < 5)
    print("objects:", "PASS" if not bad else f"FAIL ({bad} rooms)")
    return 1 if bad else 0


def houses_test(sim, art, root):
    """the house chain CHAIN (make_data.CHAINS) of the disc, one file chain: every room's build must equal the model
    (as the first test), and every room is flown for a few dozen updates against the model (objects, enemies, the
    mirror, markers, lightning flashes skipped); needs build/c64/data/<chain>/ complete (c64_assets.py)"""
    import json
    L = sim.L
    d = os.path.join(B, "data", "houses", str(sim.chain))
    names = json.load(open(os.path.join(d, "chain.json")))
    assert len(names) == 1, "houses_test: one house file chains only"
    h = housemod.parse(os.path.join(root, "Houses", names[0]))
    nr = open(os.path.join(d, "H0"), "rb").read()[0]
    bad = 0
    sim.c.m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    for n in range(1, nr + 1):
        sim.c.m[L["ROOM"]] = n
        sim.call(L["BUILDROOM"])
        got, want = sim.room_copy(), bbc.reference_room(h, n, art)
        diff = got != want
        if diff.any():
            bad += 1
            ys, xs = np.nonzero(diff)
            print(f"  room {n:2d} MISMATCH {diff.sum()} px, first at ({xs[0]},{ys[0]})")
        elif sim.c.m[L["SNDV"]] != 0x4C:
            bad += 1
            print(f"  room {n:2d}: no sound engine")
    print(f"{names[0]}: {nr} rooms build:", "PASS" if not bad else f"FAIL ({bad} rooms)")
    bad += objects_test(sim, art, h, list(range(1, nr + 1)), 60, need_objects=False)
    return 1 if bad else 0


def pause_test(sim):
    """P pauses (GTICK and the glider stand still, the strip says so), P again goes on, Q while paused
    ends the game (GAMEEND)"""
    L, m = sim.L, sim.c.m
    sim.c.m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])

    def upd(keys=()):
        sim.c.keys = set(keys)
        sim.run_until(L["STEP"])

    for _ in range(12):
        upd()
    errs = []
    P, Q = (5, 1), (7, 6)
    upd([P])
    upd()
    if not sim.b("PAUSED"):
        errs.append("P did not pause")
    t1, gx1 = sim.b("GTICK") | sim.b("GTICK", 1) << 8, sim.w("GX")
    for _ in range(8):
        upd()
    t2, gx2 = sim.b("GTICK") | sim.b("GTICK", 1) << 8, sim.w("GX")
    if (t1, gx1) != (t2, gx2):
        errs.append(f"the game moved while paused: GTICK {t1} -> {t2}, GX {gx1} -> {gx2}")
    upd([P])
    for _ in range(4):
        upd()
    if sim.b("PAUSED") or (sim.b("GTICK") | sim.b("GTICK", 1) << 8) == t2:
        errs.append("P again did not go on")
    upd([Q])                                            # not paused: nothing
    upd()
    upd([P])
    upd()
    hit = []
    sim.c.traps[L["GAMEEND"]] = lambda c: hit.append(1)
    upd([Q])
    upd()
    del sim.c.traps[L["GAMEEND"]]
    if not hit:
        errs.append("Q while paused did not reach GAMEEND")
    sim.c.keys = set()
    print("pause:", "PASS" if not errs else "FAIL: " + "; ".join(errs))
    return 1 if errs else 0


def enemy_test(sim):
    """the enemies' logic comes with the room file (ANWIN): in each kind's room the enemies appear and move, a rubber
    band on one crushes it and scores, the glider on one is hit"""
    L, m = sim.L, sim.c.m
    errs = []
    for room in (9, 6, 5):                                   # dart, copter, balloon
        m[L["ROOM"]] = 1
        sim.call(L["NEWGAME"])
        m[L["ROOM"]] = room
        sim.call(L["BUILDROOM"])
        sim.c.keys = set()
        if not sim.b("AN_N"):
            errs.append(f"room {room}: no enemies")
            continue
        pos = set()
        for k in range(200):
            m[L["GX"]], m[L["GX"] + 1] = 20, 0
            m[L["GY"]], m[L["GY"] + 1] = 300 & 255, 300 >> 8
            m[L["MODE"]] = 0
            sim.run_until(L["STEP"])
            if sim.b("DA_FRAME", 0) != 0xFF:
                pos.add((sim.b("AN_XL", 0) | sim.b("AN_XH", 0) << 8, sim.b("AN_YL", 0) | sim.b("AN_YH", 0) << 8))
            if len(pos) > 6:
                break
        if len(pos) < 4:
            errs.append(f"room {room}: the enemy did not move ({sorted(pos)})")
        # a band on it
        for k in range(100):
            sim.run_until(L["STEP"])
            if sim.b("DA_FRAME", 0) != 0xFF and sim.b("AN_PH", 0) != 0xFF and sim.b("AN_UNS", 0) == 0:
                break
        x = sim.b("AN_XL", 0) | sim.b("AN_XH", 0) << 8
        y = sim.b("AN_YL", 0) | sim.b("AN_YH", 0) << 8
        s0 = sim.b("SUPP") | sim.b("SUPP", 1) << 8
        for name, v in (("BANDX", x + 8), ("BANDY", y + 8), ("BANDWL", x + 8)):
            m[L[name]], m[L[name] + 1] = v & 255, (v >> 8) & 255
        m[L["BANDON"]] = 1
        m[L["BANDV"]] = 0
        sim.call(L["HANDLEBAND"])
        s1 = sim.b("SUPP") | sim.b("SUPP", 1) << 8
        if s1 <= s0:
            errs.append(f"room {room}: a band on the enemy at {x},{y} did not score ({s0} -> {s1})")
        m[L["BANDON"]] = 0
    print("enemies:", "PASS" if not errs else "FAIL: " + "; ".join(errs))
    return 1 if errs else 0


def shred_test(sim, art, h):
    """the shredded glider (room 21's shredder): its bottom SHREDH lines below the glider's top, clipped there, in the
    shown bitmap, with the glider's sprites hidden"""
    L, m = sim.L, sim.c.m
    errs = []
    m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    m[L["ROOM"]] = 21
    sim.call(L["BUILDROOM"])
    sim.c.keys = set()
    for k in range(30):                                      # the camera finds the glider
        for name, v in (("GX", 272), ("GY", 196)):
            m[L[name]], m[L[name] + 1] = v & 255, v >> 8
        m[L["MODE"]] = 0
        sim.run_until(L["STEP"])
    for shh in (4, 18, 36):
        for name, v in (("GX", 272), ("GY", 196)):
            m[L[name]], m[L[name] + 1] = v & 255, v >> 8
        m[L["MODE"]] = 8
        m[L["SHREDH"]] = shh
        sim.c.a = 0
        sim.call(L["SPRITES"])                               # hides the glider's sprites, the objects follow
        sim.c.a = 0
        sim.call(L["OBJCALL"])
        f0 = sim.b("FRAMES")
        while (sim.b("FRAMES") - f0) & 255 < 3:               # the IRQ copies the sprite registers
            sim.tick()
        sh = sim.b("SHOWN")
        vx, vy = sim.b("VIEWX", sh), sim.b("VIEWY", sh)
        got = sim.displayed()
        want = model(sim, art, h, sim.room_copy(), vx, vy)
        d = got != want
        if d.any():
            ys, xs = np.nonzero(d)
            errs.append(f"SHREDH {shh}: {d.sum()} px differ, first at ({xs[0]},{ys[0]}), view {vx},{vy}")
            from PIL import Image
            Image.fromarray(np.hstack([got, want, d.astype(np.uint8)]) * 255).save(os.path.join(B, "c64", f"shred_fail_{shh}.png"))
    m[L["MODE"]] = 0
    print("shredded glider:", "PASS" if not errs else "FAIL: " + "; ".join(errs))
    return 1 if errs else 0


def burn_test(sim):
    """the burning glider (sprites 0-7): picture in the slots of both banks (right-facing ones as drawn, left-facing
    mirrored: glideRct 27 differs from the mirrored 25 by 2 mask pixels), positions, colours; afterwards the glider's
    own pictures are rebuilt"""
    import c64_assets as ca
    from c64_assets import sprite_pair
    L, m = sim.L, sim.c.m
    errs = []
    m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    for _ in range(10):
        sim.c.keys = set()
        sim.run_until(L["STEP"])
    sh = sim.b("SHOWN")
    vx, vy = sim.b("VIEWX", sh), sim.b("VIEWY", sh)
    sheet, masks = art_cache()
    for idx in range(4):
        l, t, r, b = ba.BURN_RECTS[idx]
        mk = masks[t:b, l:r].astype(bool)
        sd = sheet[t:b, l:r].astype(bool)
        want = b""
        for lo, hi in ((0, 21), (21, 36)):
            for layer in ((mk & sd), (mk & ~sd)):
                part = np.zeros((21, 48), np.uint8)
                part[:hi - lo] = layer[lo:hi]
                want += b"".join(sprite_pair(part))
        gx, gy = vx * 8 + 60, vy * 8 + 70
        for name, v in (("GX", gx), ("GY", gy)):
            m[L[name]], m[L[name] + 1] = v & 255, v >> 8
        m[L["MODE"]] = 5
        m[L["SRCNUM"]] = 24 + idx
        sim.call(L["SPRITES"])
        for bank, (s0, s45, s67) in enumerate(((0x8C00, 0x8D00, 0x8740), (0xC400, 0xC500, 0xC580))):
            got = bytes(m[s0:s0 + 256]) + bytes(m[s45:s45 + 128]) + bytes(m[s67:s67 + 128])
            diff = sum(bin(a ^ c).count("1") for a, c in zip(got, want))
            if diff > (4 if idx == 3 else 0):
                errs.append(f"burn picture {idx}, bank {bank}: {diff} bits differ")
        for k in range(8):
            x = gx - vx * 8 + 24 + (24 if k & 1 else 0)
            y = gy - vy * 8 + 50 + (21 if k >= 4 else 0)
            gotx = sim.b("SPX", k) | (sim.b("SPXH") >> k & 1) << 8
            if gotx != x or sim.b("SPY", k) != y or not sim.b("SPEN") >> k & 1:
                errs.append(f"burn picture {idx}: sprite {k} at {gotx},{sim.b('SPY', k)}, wanted {x},{y}")
                break
        if sim.b("SPC6") != 1 or sim.b("SPC7") != 1:
            errs.append("sprites 6, 7 not white")
    m[L["MODE"]] = 0
    m[L["SRCNUM"]] = 0                                   # (what the fade-out sets)
    sim.call(L["SPRITES"])
    if sim.b("SPC6") or sim.b("SPC7"):
        errs.append("colours not back")
    for k in range(60):                                  # the glider's own pictures are back in the slots
        sim.c.keys = set()
        sim.run_until(L["STEP"])
    if sim.b("OB_BK") != 0xFF:
        errs.append("burn state not reset")
    print("burning glider:", "PASS" if not errs else "FAIL: " + "; ".join(errs))
    return 1 if errs else 0


_ART = {}


def art_cache():
    if not _ART:
        import render_room as rr_
        a = rr_.load_art()
        _ART["v"] = (a[128], rr_.sprite_masks(a))
    return _ART["v"]


def sprite_test(sim):
    """band (sprite 6) and floating score (sprite 7): shadow registers from the room position and the
    shown view, the sprite data in both banks (the band's phase, the digits of FLTD in the strip font)"""
    L, m = sim.L, sim.c.m
    errs = []
    m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    for _ in range(10):
        sim.c.keys = set()
        sim.run_until(L["STEP"])
    sh = sim.b("SHOWN")
    vx, vy = sim.b("VIEWX", sh), sim.b("VIEWY", sh)
    band = []
    for line in open(os.path.join(B, "c64", "band_data.inc")):
        if ".byte" in line:
            band.append([int(x.strip()[1:], 16) for x in line.split(".byte")[1].split(",")])
    font = open(os.path.join(B, "data", "FONT"), "rb").read()

    def put(name, v, n=2):
        for i in range(n):
            m[L[name] + i] = (v >> (8 * i)) & 255

    for ph, (bx, by) in enumerate([(vx * 8 + 100, vy * 8 + 60), (vx * 8 + 300, vy * 8 + 90), (vx * 8 - 30, vy * 8 + 70)]):
        put("BANDON", 1, 1)
        put("BANDPH", ph, 1)
        put("BANDX", bx & 0xFFFF)
        put("BANDY", by)
        put("FLTT", 0, 1)
        sim.call(L["SPRPOS"])
        x, y = bx - vx * 8 + 24, by - vy * 8 + 50
        on = 0 <= x < 512
        gotx = sim.b("SPX", 6) | (sim.b("SPXH") >> 6 & 1) << 8
        if on and (gotx != x or not sim.b("SPEN") & 64 or sim.b("SPY", 6) != y):
            errs.append(f"band {ph}: sprite at {gotx},{sim.b('SPY', 6)} on={bool(sim.b('SPEN') & 64)}, wanted {x},{y}")
        if not on and sim.b("SPEN") & 64:
            errs.append(f"band {ph} at x {x}: should be off")
        for base in (0x8740, 0xC580):
            want = sum(([band[ph][2 * r], band[ph][2 * r + 1], 0] for r in range(7)), [])
            if list(m[base:base + 21]) != want:
                errs.append(f"band {ph}: sprite data at ${base:04X} wrong")
        for ptr, want in ((0x8800 + 0x3F8 + 6, 0x1D), (0xC000 + 0x3F8 + 6, 0x16)):
            if m[ptr] != want:
                errs.append(f"sprite pointer ${ptr:04X} = {m[ptr]:02X}")
    put("BANDON", 0, 1)
    for digits, (fx, fy) in (([0, 0, 5], (vx * 8 + 40, vy * 8 + 90)), ([7, 2], (vx * 8 + 200, vy * 8 + 20)),
                             ([1, 2, 3, 4], (vx * 8 + 10, vy * 8 + 150))):
        put("FLTT", 40, 1)
        put("FLTN", len(digits), 1)
        for i, d in enumerate(digits):
            m[L["FLTD"] + i] = d
        put("FLTVER", (sim.b("FLTVER") + 1) & 255, 1)
        put("FLTX", fx)
        put("FLTY", fy)
        sim.call(L["SPRPOS"])
        img = np.zeros((9, 24), np.uint8)
        px = 1
        for d in reversed(digits):
            c = 16 + d
            for yy in range(8):
                row = font[c * 8 + yy]
                for b in range(8):
                    if row >> (7 - b) & 1 and px + b < 24:
                        img[yy + 1, px + b] = 1
            px += font[752 + c] + 1
            if px >= 24:
                break
        want = []
        for r in range(9):
            for k in range(3):
                want.append(int("".join(map(str, img[r, 8 * k:8 * k + 8])), 2))
        want += [0] * (27 - len(want))
        for base in (0x8780, 0xC5C0):
            if list(m[base:base + 27]) != want:
                errs.append(f"score {digits}: sprite data at ${base:04X} wrong")
        x, y = fx - vx * 8 + 24, fy - vy * 8 + 50
        gotx = sim.b("SPX", 7) | (sim.b("SPXH") >> 7 & 1) << 8
        if gotx != x or not sim.b("SPEN") & 128 or sim.b("SPY", 7) != y:
            errs.append(f"score {digits}: sprite at {gotx},{sim.b('SPY', 7)}, wanted {x},{y}")
    put("FLTT", 0, 1)
    sim.call(L["SPRPOS"])
    if sim.b("SPEN") & 0xC0:
        errs.append("sprites 6/7 on with no band and no score")
    print("band and score sprites:", "PASS" if not errs else "FAIL: " + "; ".join(errs))
    return 1 if errs else 0


def bonus_test(sim):
    """tbbox.s: TIMEBONUS (a quick room) draws the Mac's box into the bitmap shown, where the room's (190, 100) is
    (moved right / down when the view starts further on), the text in the strip font; the rest of the screen as it
    was; 30 frames; the strip message off.  Two view positions."""
    import title_assets as ta
    L, m, c = sim.L, sim.c.m, sim.c
    errs = []
    for _ in range(40):
        sim.run_until(L["STEP"])
    for vx, vy in ((0, 0), (24, 19)):
        while sim.b("PENDFLIP"):
            sim.tick()
        b = sim.b("SHOWN")
        m[L["VIEWX"] + b], m[L["VIEWY"] + b] = vx, vy
        before = sim.displayed(0)
        m[L["LOOPS"]], m[L["LOOPS"] + 1] = 20, 0
        m[L["ROOM"]] = 7
        f0 = sim.b("FRAMES")
        saved_i = c.i
        c.i = False
        sim.call(L["TIMEBONUS"])
        c.i = saved_i
        v = sim.b("BONUSV") | sim.b("BONUSV", 1) << 8
        box = np.ones((17, 122), np.uint8)
        box[1, 1:121] = box[15, 1:121] = 0
        box[1:16, 1] = box[1:16, 120] = 0
        t = ta.text_mask(f"Time Bonus = {v}")
        box[7:15, 3:3 + t.shape[1]][t.astype(bool)] = 0
        x0, y0 = max(190 - vx * 8, 0), max(100 - vy * 8, 8)
        want = before.copy()
        want[y0:y0 + 17, x0:x0 + 122] = box
        got = sim.displayed(0)
        d = got != want
        frames = (sim.b("FRAMES") - f0) & 255
        ok = not d.any() and v == 236 * 2 and sim.b("BONUST") == 0 and frames >= 30
        if not ok:
            from PIL import Image
            Image.fromarray(np.hstack([got, want, d.astype(np.uint8)]) * 255).save(
                os.path.join(B, "c64", f"bonus_fail_{vx}.png"))
            ys, xs = np.nonzero(d)
            errs.append(f"view ({vx},{vy}): {d.sum()} px differ" + (f", first ({xs[0]},{ys[0]})" if len(xs) else "")
                        + f", bonus {v}, BONUST {sim.b('BONUST')}, {frames} frames")
        print(f"  box at ({x0},{y0}), Time Bonus = {v}:", "ok" if ok else "FAIL")
    print("time bonus box:", "PASS" if not errs else "FAIL: " + "; ".join(errs))
    return 1 if errs else 0


def storm_test(sim):
    """storm.s: a room with a window (The House 27): the vector, the first flash 120-239 ticks on; each bolt's
    phases 1 and 3 set its pixels (tools/c64_storm.py, the room's seed) white in both bitmaps where each view shows
    them, 2 and 4 put the panes' cells back from the clean room; then phase 0, the next flash scheduled; a room
    without a window: rts"""
    import json
    import c64_assets
    import c64_storm
    L, m = sim.L, sim.c.m
    errs = []

    def bitmap(b):
        base = 0xA000 if b == 0 else 0xE000
        bm = np.frombuffer(bytes(m[base:base + 8000]), np.uint8).reshape(25, 40, 8)
        return np.unpackbits(bm.transpose(0, 2, 1).reshape(200, 40), axis=1)
    m[L["ROOM"]] = 1
    sim.call(L["BUILDROOM"])
    if m[L["STORMV"]] != 0x60:
        errs.append(f"room 1 (no window): STORMV {m[L['STORMV']]:02X}")
    m[L["ROOM"]] = 27
    sim.call(L["BUILDROOM"])
    wt = (sim.b("STWT") | sim.b("STWT", 1) << 8) - (sim.b("GTICK") | sim.b("GTICK", 1) << 8)
    if m[L["STORMV"]] != 0x4C or not sim.b("HASWIN") or sim.b("STPH") or not 120 <= wt < 240:
        errs.append(f"room 27: STORMV {m[L['STORMV']]:02X} HASWIN {sim.b('HASWIN')} STPH {sim.b('STPH')} wait {wt}")
    for _ in range(300):
        sim.run_until(L["STEP"])
        if sim.b("ROOMON") and not sim.b("PENDFLIP") and sim.b("VIEWX", 0) != 0xFF and sim.b("VIEWX", 1) != 0xFF:
            break
    win = json.load(open(os.path.join(ROOT, "build", "data", "windows.json")))["0"][26]
    _, info = c64_storm.storm_data(win, c64_assets.storm_seed(0, 0, 27))
    before = [bitmap(0), bitmap(1)]
    views = [(sim.b("VIEWX", b), sim.b("VIEWY", b)) for b in (0, 1)]
    clean = sim.room_copy()
    l, t, r, bt = info["union"]
    c0, c1, r0, r1 = l // 8, (r - 1) // 8, t // 8, (bt - 1) // 8

    def restored(b):
        """the panes' cells from the clean room (HAL_REFRESH), where the buffer's view shows them"""
        img = before[b].copy()
        vx, vy = views[b]
        for row in range(r0, r1 + 1):
            for col in range(c0, c1 + 1):
                sy, sx = (row - vy) * 8, (col - vx) * 8
                if 8 <= sy < 200 and 0 <= sx < 320:
                    img[sy:sy + 8, sx:sx + 8] = clean[row * 8:row * 8 + 8, col * 8:col * 8 + 8]
        return img

    def with_bolt(b, px, img=None):
        img = before[b].copy() if img is None else img.copy()
        vx, vy = views[b]
        for x, y in px:
            sx, sy = x - vx * 8, y - vy * 8
            if 0 <= sx < 320 and 8 <= sy < 200:
                img[sy, sx] = 0
        return img
    shown = 0
    for which in range(3):
        m[L["WHICH"]] = which
        g = sim.b("GTICK") | sim.b("GTICK", 1) << 8
        m[L["STWT"]], m[L["STWT"] + 1] = (g - 1) & 255, ((g - 1) >> 8) & 255
        for ph in (1, 2, 3, 4):
            sim.call(L["STORM"])
            if sim.b("STPH") != ph:
                errs.append(f"bolt {which}: phase {sim.b('STPH')}, want {ph}")
                break
            for b in (0, 1):
                want = {1: with_bolt(b, info["pixels"][which]), 3: with_bolt(b, info["pixels"][which], restored(b))}.get(
                    ph, restored(b))
                d = bitmap(b) != want
                if d.any():
                    ys, xs = np.nonzero(d)
                    errs.append(f"bolt {which} phase {ph} buffer {b}: {d.sum()} px, first ({xs[0]},{ys[0]})")
            if ph == 1:                                       # (a buffer not drawn yet: view $FF, nothing there)
                shown += sum(1 for b in (0, 1) if views[b][0] != 0xFF for x, y in info["pixels"][which]
                             if 0 <= x - views[b][0] * 8 < 320 and 8 <= y - views[b][1] * 8 < 200)
        sim.call(L["STORM"])
        before = [bitmap(0), bitmap(1)]                   # (the next bolt's phase 1 over the restored panes)
        wt = (sim.b("STWT") | sim.b("STWT", 1) << 8) - (sim.b("GTICK") | sim.b("GTICK", 1) << 8)
        if sim.b("STPH") or not 0 <= wt < 300:
            errs.append(f"after bolt {which}: STPH {sim.b('STPH')}, next in {wt}")
    if not shown:
        errs.append("no bolt pixel was in the view")
    print(f"  views {views}, {shown} bolt pixels in the views")
    for e in errs[:8]:
        print("  " + e)
    print("lightning:", "PASS" if not errs else f"FAIL ({len(errs)})")
    return 1 if errs else 0


def sound_test(sim):
    """sound.s / sndeng.s: per room the vectors (SNDV / SNDBV: the engine at SNDWIN); every sound the room's table has plays its frames
    on SID voice 1 as tools/c64_sound.py packed them, one it has not plays nothing; the music asked for when the
    room is ready; the bass every (256 - loops) / 8 + 14 updates; the request rules; NTSC pacing (5 frames in 6 IRQs)"""
    sys.path.insert(0, os.path.join(ROOT, "tools"))
    import c64_assets
    import c64_sound
    import sound_synth
    L, c = sim.L, sim.c
    m, io = c.m, c.io
    errs = []
    scripts, got = c64_sound.scripts()
    nzf, volt = c64_sound.noise_freqs(), c64_sound.volumes()
    saved_i, c.i = c.i, 1                                   # (no raster IRQ: it would run the engine too)

    def sid():
        return (io[0x400] | io[0x401] << 8, io[0x402] | io[0x403] << 8, io[0x404], io[0x418] & 15)

    def vec(a):
        return (m[a], m[a + 1] | m[a + 2] << 8)
    rooms = [(1, "A"), (27, "A"), (4, "A"), (30, "A")]
    for room, eng in rooms:
        m[L["ROOM"]] = room
        sim.call(L["BUILDROOM"])
        name = f"G0{room - 1:02d}"
        want_v = (0x4C, L["SNDA::SNDIRQ"])
        want_b = (0x4C, L["SNDA::BASS"])
        sv, bv = vec(L["SNDV"]), vec(L["SNDBV"])
        if sv != want_v or bv != want_b:
            errs.append(f"room {room}: SNDV {sv}, SNDBV {bv}, want {want_v} {want_b}")
            continue
        if m[0x8C] != c64_sound.IDS.index(29) + 1:
            errs.append(f"room {room}: the music was not asked for (SNDNEW {m[0x8C]})")
        run = L["SNDA::SNDIRQ"]
        scur = L["SNDA::SCUR"]
        m[0x8E] = 0                                         # (PAL: a frame every IRQ)
        miss_rel, miss_other = [], c64_assets.layout_of(0, name)["extra"]
        n_ok = 0
        for i, n in enumerate(c64_sound.IDS):
            nm, rate, pcm = got[1000 + n]
            frames = sound_synth.analyse(pcm, rate)
            while frames and frames[-1][1] == 15 and frames[-1][3] == 15:
                frames.pop()
            m[0x8C] = 0
            m[scur] = 0
            m[0x8C] = i + 1
            here = n not in miss_rel and n not in miss_other and (n != 17 or room == 27)
            if not here:
                frames = []
            for k, (p, ta, nr, na) in enumerate(frames + [(0, 15, 0, 15)]):
                sim.call(run)
                f, pw, ctl, vol = sid()
                if ta < 15:
                    want = (c64_sound.sidf(sound_synth.CLOCK / p), 0x800, 0x41, volt[ta])
                elif na < 15 and nr == 3:
                    want = (c64_sound.sidf(sound_synth.CLOCK / (15 * p)), 0x111, 0x41, volt[na])
                elif na < 15:
                    want = (nzf[nr], pw, 0x81, volt[na])
                else:
                    want = (f, pw, ctl, 0)
                if (f, pw, ctl, vol) != want:
                    errs.append(f"room {room} sound {n} ({nm}) frame {k}: SID {(f, pw, ctl, vol)}, want {want}")
                    break
            else:
                if m[scur]:
                    errs.append(f"room {room} sound {n}: still playing after its {len(frames)} frames")
                elif here:
                    n_ok += 1
        print(f"  room {room} (engine {eng}): {n_ok} sounds play; not in this room's file: "
              f"{sorted(miss_rel + miss_other + ([17] if room != 27 else []))} (none it can make: {not miss_rel})")
        if miss_rel:
            errs.append(f"room {room}: sounds it can make are missing: {miss_rel}")
    m[L["ROOM"]] = 1
    sim.call(L["BUILDROOM"])
    run, scur = L["SNDA::SNDIRQ"], L["SNDA::SCUR"]
    # the bass: SNDBV once an update; with LOOPS = 200 every (256 - 200) / 8 + 14 = 21 updates
    m[L["LOOPS"]], m[L["LOOPS"] + 1] = 200, 0
    m[L["SNDA::SNDBASSN"]] = 0
    m[0x8C] = 0
    hits = []
    for u in range(60):
        sim.call(L["SNDBV"])
        if m[0x8C] == c64_sound.IDS.index(30) + 1:
            hits.append(u)
            m[0x8C] = 0
    if hits[:2] != [20, 41]:
        errs.append(f"bass at updates {hits[:3]}, want [20, 41]")
    # requests: a low one does not cut a sound off, another sound does; the same one goes on
    low = len(c64_sound.LOW)
    big = max(c64_sound.IDS[low:], key=lambda n: len(scripts[n]) if n not in (17,) else 0)
    idb = c64_sound.IDS.index(big) + 1
    m[scur] = 0
    m[0x8C] = idb
    sim.call(run)
    sim.call(run)
    m[0x8C] = 1                                             # (id 1: a low one)
    sim.call(run)
    if m[scur] != idb:
        errs.append("a low-priority sound cut another one off")
    other = next(i + 1 for i in range(low, len(c64_sound.IDS)) if i + 1 != idb)
    m[0x8C] = other
    sim.call(run)
    if m[scur] != other:
        errs.append("a new sound did not cut the old one off")
    while m[scur]:
        sim.call(run)
    # NTSC: 5 frames in 6 IRQs - the longest sound takes 6/5 as many IRQs as on PAL
    ticks = []
    for ntsc in (0, 1):
        m[0x8E] = ntsc
        m[0x8C] = idb
        t = 0
        while True:
            sim.call(run)
            t += 1
            if not m[scur]:
                break
        ticks.append(t)
    if abs(ticks[1] - ticks[0] * 6 / 5) > 2:
        errs.append(f"NTSC: {ticks[1]} IRQs for a sound of {ticks[0]} frames, want about {ticks[0] * 6 // 5}")
    m[0x8E] = 0
    c.i = saved_i
    for e in errs[:8]:
        print("  " + e)
    print("sound:", "PASS" if not errs else f"FAIL ({len(errs)})")
    return len(errs) > 0


def c64_sound_low(order):
    import c64_sound
    return sum(1 for n in c64_sound.LOW if n in order)


def main():
    rng = sys.argv[1] if len(sys.argv) > 1 else "1-40"
    a, _, b = rng.partition("-")
    rooms = range(int(a), int(b or a) + 1)
    n_up = int(sys.argv[2]) if len(sys.argv) > 2 else 400
    art = rr.load_art()
    global FADEPAT
    FADEPAT = md.fade_patterns(art[129])
    h = housemod.parse(os.path.join(ROOT, "Houses", "The House"))
    sim = Machine()
    L = sim.L
    sim.boot()
    print("start-up ok; room", sim.b("ROOM"), "loaded", sim.loads)
    import camera_model
    cam_bad = camera_model.camera_test(sim, 25)
    if os.environ.get("ONLY") == "camera":
        sys.exit(cam_bad)
    if os.environ.get("ONLY") == "pickup":
        sys.exit(pickup_test(sim, h, art) + pickup_test(sim, h, art, 3, 700))
    if os.environ.get("ONLY") == "shred":
        sys.exit(shred_test(sim, art, h))
    if os.environ.get("ONLY") == "fade":
        sys.exit(fade_test(sim))
    if os.environ.get("ONLY") == "hline":
        sys.exit(hline_test(sim))
    if os.environ.get("ONLY") == "marks":
        sys.exit(marks_test(sim, art, h))
    if os.environ.get("ONLY") == "sound":
        sys.exit(sound_test(sim))
    if os.environ.get("ONLY") == "bonus":
        sys.exit(bonus_test(sim))
    if os.environ.get("ONLY") == "storm":
        sys.exit(storm_test(sim))
    if os.environ.get("ONLY") == "cue":                     # (a look at the height cue: build/c64/height_cue.png)
        L, m = sim.L, sim.c.m
        m[L["ROOM"]] = 1
        sim.call(L["NEWGAME"])
        for k in range(120):
            m[L["GX"]], m[L["GX"] + 1] = 200, 0
            m[L["GY"]], m[L["GY"] + 1] = 40, 0
            m[L["MODE"]] = 0
            sim.run_until(L["STEP"])
        sh = sim.b("SHOWN")
        img = sim.displayed(8)
        from PIL import Image
        Image.fromarray((1 - img) * 255).save(os.path.join(B, "c64", "height_cue.png"))
        print("view", sim.b("VIEWX", sh), sim.b("VIEWY", sh), "SPY shadow", sim.b("SPY", 4))
        sys.exit(0)
    if os.environ.get("ONLY") == "houses":
        sys.exit(houses_test(sim, art, ROOT))
    if os.environ.get("ONLY") == "enemies":
        sys.exit(objects_test(sim, art, h, ENEMY_ROOMS, 300))
    if os.environ.get("ONLY") == "mirror":                   # just the one test (ONLY=mirror make c64-test)
        sys.exit(mirror_test(sim, art, h))

    # 1. room build
    bad = cam_bad
    for n in rooms:
        sim.c.m[L["ROOM"]] = n
        cyc = sim.call(L["BUILDROOM"])
        got, want = sim.room_copy(), bbc.reference_room(h, n, art)
        diff = got != want
        if diff.any():
            bad += 1
            ys, xs = np.nonzero(diff)
            print(f"  room {n:2d} MISMATCH {diff.sum()} px, first at ({xs[0]},{ys[0]})")
        elif sim.c.m[L["SNDV"]] != 0x4C:                                # sound.s SNDROOM: every room has an engine
            bad += 1
            print(f"  room {n:2d}: SNDV {sim.c.m[L['SNDV']]:02X} with MIRROR {sim.b('MIRROR')}")
        elif n in (rooms[0], rooms[-1]) or n % 10 == 0:
            print(f"  room {n:2d} ok  ({cyc / 1022727:.2f} s of 6502 time at 1.02 MHz, display off)")
    print("room build:", "PASS" if not bad else f"FAIL ({bad} rooms)")

    bad += hline_test(sim)
    bad += pickup_test(sim, h, art)
    bad += pickup_test(sim, h, art, 3, 700)
    bad += pause_test(sim)
    bad += sprite_test(sim)
    bad += enemy_test(sim)
    bad += burn_test(sim)
    bad += shred_test(sim, art, h)
    bad += mirror_test(sim, art, h)
    bad += marks_test(sim, art, h)
    bad += fade_test(sim)
    bad += bonus_test(sim)                                # (pokes the shown view: before a test that builds a room)
    bad += storm_test(sim)
    bad += sound_test(sim)
    if os.environ.get("OBJECTS", "1") != "0":
        if os.environ.get("ENEMIES") != "only":
            bad += objects_test(sim, art, h)
        bad += objects_test(sim, art, h, ENEMY_ROOMS, 300)

    # 2. play from room 1, holding X (right)
    sim.c.m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    sim.c.keys = {(2, 7)}
    fails = checks = 0
    rooms_seen = [1]
    frames_per_up = collections.Counter()
    lag = collections.Counter()
    last_frames = None
    for k in range(n_up):
        sim.run_until(L["STEP"])
        f = sim.b("FRAMES")
        if last_frames is not None:
            frames_per_up[(f - last_frames) & 0xFF] += 1
        last_frames = f
        if sim.b("ROOM") != rooms_seen[-1]:
            rooms_seen.append(sim.b("ROOM"))
        if sim.b("DISPOFF") or sim.b("PENDFLIP") or sim.b("NEWSPR"):
            continue
        sh = sim.b("SHOWN")
        vx, vy = sim.b("VIEWX", sh), sim.b("VIEWY", sh)
        lag[max(abs(vx - sim.b("CAMX")), abs(vy - sim.b("CAMY")))] += 1
        if k % 3:
            continue
        checks += 1
        bank_buf = 0 if sim.c.io[0xD00] & 3 == 1 else 1
        assert bank_buf == sh, "displayed bank is not SHOWN"
        got = sim.displayed()
        want = model(sim, art, h, sim.room_copy(), vx, vy)
        diff = got != want
        if diff.any():
            fails += 1
            if fails <= 3:
                ys, xs = np.nonzero(diff)
                print(f"  MISMATCH update {k} room {sim.b('ROOM')} mode {sim.b('MODE')}: {diff.sum()} px "
                      f"at ({xs[0]},{ys[0]}), view {vx},{vy}")
                from PIL import Image
                Image.fromarray(np.hstack([got, want, diff.astype(np.uint8)]) * 255).save(
                    os.path.join(B, "c64", f"mismatch_u{k}.png"))
    print(f"play: {n_up} updates, rooms visited {rooms_seen}, lives left {sim.b('MORTALS')}")
    print("frames per update:", dict(sorted(frames_per_up.items())),
          "| view lag in cells (checked updates):", dict(sorted(lag.items())))
    print(f"pixel check ({checks} frames):", "PASS" if fails == 0 else f"FAIL ({fails} frames)")
    sys.exit(1 if (fails or bad) else 0)


if __name__ == "__main__":
    main()
