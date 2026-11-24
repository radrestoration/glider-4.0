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
import bbc_assets as ba  # noqa: E402

FLOORY = 325
ROOMBASE = 0x3102
FRAME_OFF, FRAME_ON = 17095, 17095 - 1000 - 300


def labels():
    d = {}
    for l in open(os.path.join(B, "c64", "glider.dbg")):
        if l.startswith("sym\t") and "type=lab" in l:
            f = dict(kv.split("=", 1) for kv in l.split("\t", 1)[1].strip().split(","))
            if "val" in f:
                d[f["name"].strip('"')] = int(f["val"], 16)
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
        self.loads = []
        self.next_frame = FRAME_OFF

    def setlfs(self, c):
        self.sec = c.y                              # secondary address: 1 = the file's own address

    def setnam(self, c):
        p = c.x | (c.y << 8)
        self.name = bytes(c.m[p:p + c.a]).decode()

    def load(self, c):
        d = open(os.path.join(B, "c64", "data" if self.name[0] == "G" else "../data", self.name), "rb").read() \
            if self.name[0] == "G" else open(os.path.join(B, "data", self.name), "rb").read()
        addr = c.x | (c.y << 8)
        if self.name[0] == "G" or self.name.startswith("BG"):      # LZSA2 file: its end at $C800
            import lzsa2
            if self.name[0] == "G":
                import c64_assets
                d = c64_assets.add_code(d)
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
        saved = c.pc
        c.pc = addr
        n = self.run_until(s)
        c.pc = saved
        return n

    def b(self, name, i=0):
        return self.c.m[self.L[name] + i]

    def w(self, name):
        v = self.b(name) | (self.b(name, 1) << 8)
        return v - 0x10000 if v & 0x8000 else v

    def room_copy(self):
        m = self.c.m
        assert m[ROOMBASE - 2] == m[ROOMBASE - 1] == 0, "zero guard"
        a = np.frombuffer(bytes(m[ROOMBASE:ROOMBASE + 64 * md.LINES]), np.uint8).reshape(64, md.LINES)
        return np.unpackbits(a.T.copy(), axis=1)

    def displayed(self):
        """what the VIC shows in the 320 x 200 display window, 1 = black"""
        m, io = self.c.m, self.c.io
        bank = (3 - (io[0xD00] & 3)) * 0x4000
        d018 = io[0x018]
        screen = bank + (d018 >> 4) * 0x400
        bitmap = bank + (0x2000 if d018 & 8 else 0)
        assert io[0x011] & 0x30 == 0x30 and not io[0x016] & 0x10, "hires bitmap, display on"
        assert all(v == 0x01 for v in m[screen:screen + 1000]), "colours"
        bm = np.frombuffer(bytes(m[bitmap:bitmap + 8000]), np.uint8).reshape(25, 40, 8)
        img = np.unpackbits(bm.transpose(0, 2, 1).reshape(200, 40), axis=1)
        for i in range(5, -1, -1):                  # sprite 0 has the highest priority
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
        objects_model.draw(room, sim, art)
    v = room[vy * 8:vy * 8 + 200, vx * 8:vx * 8 + 320].copy()
    v[0:8] = bbc.strip_model(sim, h, room_field=False)
    t = sim.b("LOADT") | (sim.b("LOADT", 1) << 8)  # SHOWTIME: build time in the room field
    ink = np.zeros((8, 320), np.uint8)
    font.draw(ink, 276, f"{min(t // 100, 99)}.{t // 10 % 10}s")
    v[0:8] &= 1 - ink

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
        put(md.SHADO[0 if sim.b("ISRIGHT") else 1], gx, FLOORY - vy * 8)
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
    print(f"pickup room {n}:", "PASS" if not errs else "FAIL: " + "; ".join(errs))
    return 1 if errs else 0


ENEMY_ROOMS = [5, 6, 9, 10, 12, 14, 34, 36, 39]                 # darts, copters, balloons (house 1)
CYCLE_ROOMS = [6, 8, 13, 16, 23, 24, 28, 30, 35, 36]       # every kind of cycle object (BBC sim_test)


def objects_test(sim, art, h, rooms=CYCLE_ROOMS, updates=90):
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
        bad += fails > 0 or checks < 5 or seen < 5
    print("objects:", "PASS" if not bad else f"FAIL ({bad} rooms)")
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
            px += font[800 + c] + 1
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
    sim.c.pc = L["START"]
    sim.run_until(L["STEP"])
    print("start-up ok; room", sim.b("ROOM"), "loaded", sim.loads)

    # 1. room build
    bad = 0
    for n in rooms:
        sim.c.m[L["ROOM"]] = n
        cyc = sim.call(L["BUILDROOM"])
        got, want = sim.room_copy(), bbc.reference_room(h, n, art)
        diff = got != want
        if diff.any():
            bad += 1
            ys, xs = np.nonzero(diff)
            print(f"  room {n:2d} MISMATCH {diff.sum()} px, first at ({xs[0]},{ys[0]})")
        elif n in (rooms[0], rooms[-1]) or n % 10 == 0:
            print(f"  room {n:2d} ok  ({cyc / 1022727:.2f} s of 6502 time at 1.02 MHz, display off)")
    print("room build:", "PASS" if not bad else f"FAIL ({bad} rooms)")

    bad += pickup_test(sim, h, art)
    bad += pickup_test(sim, h, art, 3, 700)
    bad += pause_test(sim)
    bad += sprite_test(sim)
    bad += enemy_test(sim)
    bad += burn_test(sim)
    bad += shred_test(sim, art, h)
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
