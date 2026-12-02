#!/usr/bin/env python3
"""Headless test of the BBC Master build: runs build/bbc/GLIDER in the NMOS 6502
simulator from the PETSCII Robots BBC port (imported in place, not copied - GPL), with
the Master's sideways banks, shadow RAM (ACCCON X/D), CRTC start address and the OS
calls the game makes (OSFILE load, *SRLOAD, OSBYTE &81) emulated from the
files in build/.  No emulator, no display.

  1. room build: for each room (all 40 by default), BUILDROOM's clean room copy in
     banks 4/5 must equal tools/render_room.compose (what DrawAllObjects draws).
  2. play: fly right through the house holding X; every 5th update the frame the
     CRTC would show must equal the model (clean room + shadow + glider, composited
     from the Mac art and masks); the status strip on top must equal tools/font.py's
     reference rendering of the room name, room number and gliders left.
usage: sim_test.py [rooms to check in step 1, e.g. 1-40] [updates in step 2]
"""
import os
import re
import struct
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
B = os.path.join(ROOT, "build")
sys.path.insert(0, os.path.expanduser(os.environ.get("SIM6502_DIR", "~/retro/ports/petscii-robots-bbc/tools")))
sys.path.insert(0, os.path.join(ROOT, "tools"))
from sim6502 import CPU  # noqa: E402
import house as housemod  # noqa: E402
import make_data as md  # noqa: E402
import render_room as rr  # noqa: E402
import font  # noqa: E402
import cycle_ref  # noqa: E402
import marks_model  # noqa: E402

FLOORY = 325


def labels():
    d = {}
    for l in open(os.path.join(B, "bbc", "glider.dbg")):
        if l.startswith("sym\t"):
            f = dict(kv.split("=", 1) for kv in l.split("\t", 1)[1].strip().split(","))
            if "val" in f:
                d[f["name"].strip('"')] = int(f["val"], 16)
    return d


class Master:
    def __init__(self):
        self.c = CPU()
        self.L = labels()
        code = open(os.path.join(B, "bbc", "GLIDER"), "rb").read()
        self.c.m[0x0E00:0x0E00 + len(code)] = code
        d = open(os.path.join(B, "bbc", "BOOTI"), "rb").read()   # !BOOT: *LOAD BOOTI 5610
        self.c.m[0x5610:0x5610 + len(d)] = d
        self.banks = {n: bytearray(0x4000) for n in range(16)}
        d = open(os.path.join(B, "bbc", "SPR6"), "rb").read()
        self.banks[6][:len(d)] = d
        d = open(os.path.join(B, "bbc", "SND6"), "rb").read()  # !BOOT: *SRLOAD SND6 BF50 6
        self.banks[6][0x3F50:0x3F50 + len(d)] = d
        d = open(os.path.join(B, "bbc", "FAR7"), "rb").read()  # !BOOT: *SRLOAD FAR7 8000 7
        self.banks[7][:len(d)] = d
        d = open(os.path.join(B, "bbc", "DEC7"), "rb").read()  # !BOOT: *SRLOAD DEC7 BED0 7
        self.banks[7][0x3ED0:0x3ED0 + len(d)] = d
        d = open(os.path.join(B, "bbc", "B5"), "rb").read()  # !BOOT: *SRLOAD B5 A400 5
        self.banks[5][0x2400:0x2400 + len(d)] = d
        self.rom = 0
        self.shadow = bytearray(0x5000)
        self.x = self.d = 0
        self.crtc = {12: 0x0B, 13: 0x00}
        self.sel = 0
        self.c.write_hooks.append(self.hook)
        t = self.c.traps
        t[0xFFEE] = lambda c: None                     # OSWRCH
        t[0xFFF4] = self.osbyte
        t[0xFFF1] = self.osword
        t[0xFFF7] = self.oscli
        t[0xFFDD] = self.osfile
        t[0xFFCE] = self.osfind                         # the house files (far7.s HOPEN / HROOM, gover.s scores)
        t[0xFFDA] = self.osargs
        t[0xFFD7] = self.osbget
        t[0xFFD4] = self.osbput
        self.files, self.chans, self.opened = {}, {}, []
        self.keys = set()
        self.loads = []
        self.sn = []
        self.ula = []
        self.sn_data = 0
        self.watch = {}

    def page(self, n):
        m = self.c.m
        self.banks[self.rom][:] = m[0x8000:0xC000]
        self.rom = n
        m[0x8000:0xC000] = self.banks[n]

    def bank(self, n):
        """current contents of sideways bank n"""
        return bytes(self.c.m[0x8000:0xC000]) if n == self.rom else bytes(self.banks[n])

    def hook(self, a, v):
        if a == 0xFE30:
            self.page(v & 15)
        elif a == 0xFE00:
            self.sel = v
        elif a == 0xFE01:
            self.crtc[self.sel] = v
        elif a == 0xFE4F:                               # the sound chip's data lines (system VIA port A) ...
            self.sn_data = v
        elif a == 0xFE40 and v == 0:                    # ... taken when the latch bit /WE goes low
            self.sn.append(self.sn_data)
        elif a == 0xFE21:
            self.ula.append(v)
        elif a == 0xFE34:
            x = (v >> 2) & 1
            self.d = v & 1
            if x != self.x:
                m = self.c.m
                main = bytes(m[0x3000:0x8000])
                m[0x3000:0x8000] = self.shadow
                self.shadow[:] = main
                self.x = x

    def osbyte(self, c):
        if c.a == 0x81:
            k = c.x ^ 0xFF
            c.x = c.y = 0xFF if k in self.keys else 0

    def osword(self, c):
        if c.a == 10:                                  # character shape: any 8 bytes will do
            blk = c.x | (c.y << 8)
            ch = c.m[blk]
            for i in range(8):
                c.m[blk + 1 + i] = (ch * 37 + i * 11) & 0xFF

    def oscli(self, c):
        p = c.x | (c.y << 8)
        s = bytes(c.m[p:p + 40]).split(b"\r")[0].decode()
        mo = re.match(r"SRLOAD :\d\.(\S+) ([0-9A-F]{4}) (\d)$", s)
        assert mo, s
        name = mo.group(1)
        packed = os.path.join(B, "bbc", "disc", name)
        d = open(packed if os.path.exists(packed) else os.path.join(B, "data", name), "rb").read()
        off = int(mo.group(2), 16) - 0x8000
        bank = int(mo.group(3))
        if self.rom == bank:
            self.c.m[0x8000 + off:0x8000 + off + len(d)] = d
        self.banks[bank][off:off + len(d)] = d
        self.loads.append(name)

    def osfile(self, c):
        blk = c.x | (c.y << 8)
        assert c.a == 0xFF
        m = c.m
        p = m[blk] | (m[blk + 1] << 8)
        name = bytes(m[p:p + 10]).split(b"\r")[0].decode()
        addr = m[blk + 2] | (m[blk + 3] << 8)
        name = name.split(".")[-1]                       # ":d.Gknn" / ":d.Hk" / ":d.Bn" / "GOVER"
        packed = os.path.join(B, "bbc", "disc", name)
        if os.path.exists(packed):                       # LZSA2 file: loaded at its own address,
            d = open(packed, "rb").read()                #   ending at &5800 (platform: PACKEND)
            assert m[blk + 6] != 0, name
            addr = 0x5800 - len(d)
        else:
            assert m[blk + 6] == 0, name
            d = open(os.path.join(B, "bbc" if os.path.exists(os.path.join(B, "bbc", name)) else "data",
                                  name), "rb").read()
        assert addr + len(d) <= 0x5C00, (name, hex(addr), len(d))
        assert self.x == 0, "OSFILE with shadow paged in"
        m[addr:addr + len(d)] = d
        self.loads.append(name)

    def osfind(self, c):
        """A = $40 / $80 / $C0: open the CR-ended name at X/Y (build/bbc/houses/<name>: a copy, writes stay here)
        -> A = handle; A = 0: close channel Y"""
        m = c.m
        if c.a == 0:
            self.chans.pop(c.y, None)
            return
        p = c.x | (c.y << 8)
        name = bytes(m[p:p + 12]).split(b"\r")[0].decode().split(".")[-1]
        if name not in self.files:
            path = os.path.join(B, "bbc", "houses", name)
            if not os.path.exists(path):
                c.a = 0
                return
            self.files[name] = bytearray(open(path, "rb").read())
        h = next(i for i in range(17, 22) if i not in self.chans)
        self.chans[h] = [name, 0]
        self.opened.append(name)
        c.a = h

    def osargs(self, c):
        ch = self.chans[c.y]
        if c.a == 1:
            ch[1] = int.from_bytes(bytes(c.m[c.x:c.x + 4]), "little")
        elif c.a == 0:
            c.m[c.x:c.x + 4] = ch[1].to_bytes(4, "little")

    def osbget(self, c):
        name, ptr = self.chans[c.y]
        f = self.files[name]
        if ptr >= len(f):
            c.c = 1
            c.a = 0xFE
            return
        c.a = f[ptr]
        c.c = 0
        self.chans[c.y][1] = ptr + 1

    def osbput(self, c):
        name, ptr = self.chans[c.y]
        f = self.files[name]
        if ptr >= len(f):
            f.extend(bytes(ptr + 1 - len(f)))
        f[ptr] = c.a
        self.chans[c.y][1] = ptr + 1

    def flip(self):
        """what FLIPNOW does at a vsync"""
        m, L = self.c.m, self.L
        self.crtc[12], self.crtc[13] = m[L["PEND_HI"]], m[L["PEND_LO"]]
        self.d = m[L["PEND_D"]]
        m[0xFE34] = (m[0xFE34] & 0xFE) | self.d          # (FLIPNOW: ACCCON's D bit, read back by later read-modify-writes)
        m[L["LASTFLIP"]] = m[L["TICKS"]]
        m[L["PENDING"]] = 0

    def run_until(self, addr, limit=200_000_000):
        c = self.c
        start = c.cycles
        wait = self.L["LOADWAIT"]
        fadewait = self.L["FADEWAIT"]
        quiet = self.L["QUIET"]
        while True:
            c.step()
            if c.pc == addr:
                return c.cycles - start
            if c.pc == wait and c.m[self.L["PENDING"]]:
                self.flip()
            if c.pc == quiet:                       # (no vsyncs here: the sound has ended)
                c.m[self.L["SNDNEW"]] = c.m[self.L["SNDCUR"]] = 0
            if c.pc == fadewait:                    # (the fades wait for vsyncs)
                c.m[self.L["TICKS"]] = (c.m[self.L["TICKS"]] + 1) & 0xFF
            if self.watch and c.pc in self.watch:   # (tests: a callback at an address)
                self.watch[c.pc]()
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

    def far(self, addr):
        """call far code (bank 7 below &A400, else bank 5) with its bank paged, as FARJSR would"""
        m, rom = self.c.m, self.rom
        bank = 7 if addr < 0xA400 else 5
        self.page(bank)
        m[self.L["CURBANK"]] = bank
        n = self.call(addr)
        self.page(rom)
        m[self.L["CURBANK"]] = rom
        return n

    def b(self, name, i=0):
        return self.c.m[self.L[name] + i]

    def w(self, name):
        v = self.b(name) | (self.b(name, 1) << 8)
        return v - 0x10000 if v & 0x8000 else v

    def room_copy(self):
        """clean room from banks 4/5 -> 344 x 512 bitmap"""
        b4, b5 = self.bank(4), self.bank(5)
        assert b4[:2] == b5[:2] == b"\0\0", "zero guards"
        cols = [b4[2 + c * md.LINES:2 + (c + 1) * md.LINES] for c in range(40)] + \
               [b5[2 + c * md.LINES:2 + (c + 1) * md.LINES] for c in range(24)]
        a = np.frombuffer(b"".join(cols), np.uint8).reshape(64, md.LINES)
        return np.unpackbits(a.T.copy(), axis=1)

    def displayed(self):
        m = self.c.m
        mem = bytes(m[0x3000:0x8000]) if self.d == self.x else bytes(self.shadow)
        start = ((self.crtc[12] << 8) | self.crtc[13]) * 8
        img = np.zeros((256, 320), np.uint8)
        for wy in range(256):
            for cx in range(40):
                a = start + (wy >> 3) * 320 + cx * 8 + (wy & 7)
                if a >= 0x8000:
                    a -= 0x2800
                img[wy, cx * 8:cx * 8 + 8] = np.unpackbits(np.frombuffer(mem[a - 0x3000:a - 0x2FFF], np.uint8))
        return img


GLIDE = md.GLIDE
SHADO = md.SHADO
NP = {1: [10, 11, 10, 11, 12, 11, 12, 13, 12, 13, 14, 13, 14, 15, 14, 15, 16],
      2: [16, 15, 16, 15, 14, 15, 14, 13, 14, 13, 12, 13, 12, 11, 12, 11, 10],
      3: [4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9], 4: [9, 9, 8, 8, 7, 7, 6, 6, 5, 5, 4, 4]}
FADEPAT = None                                         # set in main (art needed)


def model(sim, art, room):
    v = room.copy()
    sheet, masks = art[128], art[129]

    def put(rect, x, y, mrect=None):
        l, t, r, b = rect
        ml, mt = (l, t) if mrect is None else mrect
        for yy in range(b - t):
            ry = y + yy
            if not 0 <= ry < 344:
                continue
            for xx in range(r - l):
                rx = x + xx
                if 0 <= rx < 512 and masks[mt + yy, ml + xx]:
                    v[ry, rx] = sheet[t + yy, l + xx]

    gx, gy = sim.w("GX"), sim.w("GY")
    mode, ph, src = sim.b("MODE"), sim.b("PHASE"), sim.b("SRCNUM")
    marks_model.apply(v, marks_model.events(sim), sim.b("CAMX"), sim.b("CAMY"), 32, room=True)   # (under the rest)
    if sim.b("MIRROR") and src < 10:
        # the reflection: glideRct[srcNum] 16 left / 32 up, inside the mirror rectangle (whole
        # byte columns only: the port draws byte columns)
        ml, mt, mr, mb = (sim.w(n) for n in ("MIRL", "MIRT", "MIRR", "MIRB"))
        x0, x1 = (ml + 7) // 8 * 8, mr // 8 * 8
        l, t, r, b = GLIDE[src]
        for yy in range(b - t):
            ry = gy - 32 + yy
            if not (mt <= ry < mb):
                continue
            for xx in range(r - l):
                rx = gx - 16 + xx
                if x0 <= rx < x1 and masks[t + yy, l + xx]:
                    v[ry, rx] = sheet[t + yy, l + xx]
    put(SHADO[0 if sim.b("ISRIGHT") else 1], gx, min(FLOORY, sim.b("CAMY") * 8 + 245))   # (the height cue)
    if mode in (1, 2):
        # the port draws the fade as glider mask AND the 8x8 pattern (make_data.py
        # fade_patterns); that equals the Mac's fade masks except one stray pixel in
        # mask 11, so the model uses the pattern too
        lvl = NP[mode][ph] - 10
        pat = FADEPAT[(0 if sim.b("ISRIGHT") else 1)][lvl]
        l, t, r, b = GLIDE[src]
        for yy in range(b - t):
            ry = gy + yy
            for xx in range(r - l):
                rx = gx + xx
                if (0 <= ry < 344 and 0 <= rx < 512 and masks[t + yy, l + xx]
                        and (pat[yy & 7] >> (7 - (xx & 7))) & 1):
                    v[ry, rx] = sheet[t + yy, l + xx]
    elif mode in (3, 4):
        put(GLIDE[NP[mode][ph]], gx, gy)
    else:
        put(GLIDE[src], gx, gy)
    cx, cy = sim.b("CAMX"), sim.b("CAMY")
    return v[cy * 8:cy * 8 + 256, cx * 8:cx * 8 + 320]


def strip_model(sim, h, room_field=True):
    """rooms.s MAKESTRIP drawn with the reference font: 8 x 320, 1 = black"""
    ink = np.zeros((8, 320), np.uint8)
    num = lambda name, n: sum(sim.b(name, i) << (8 * i) for i in range(n))
    if sim.b("BONUST"):
        font.draw(ink, 4, f"Time Bonus {num('BONUSV', 3)}")
    else:
        x = 4
        for ch in md.to_ascii(h["rooms"][sim.b("ROOM") - 1]["name"])[:25].decode():
            if x >= 128:
                break
            x = font.draw(ink, x, ch)
    font.draw(ink, 136, str(num("ROLL", 3)))
    font.draw(ink, 184, chr(font.ICON_GLIDER) + str(max(sim.b("MORTALS") - 1, 0)))
    bands, energy = sim.b("BANDS"), num("ENERGY", 2)
    font.draw(ink, 214, chr(font.ICON_BAND) + ("++" if bands >= 100 else str(bands)))
    font.draw(ink, 242, chr(font.ICON_BATTERY) + ("+++" if energy >= 1000 else str(energy)))
    if room_field:
        passed = num("PASSED", 2)
        passed = 0 if passed & 0x8000 else passed
        font.draw(ink, 276, f"Room {passed}")
    return 1 - ink


def reference_room(h, n, art):
    room = h["rooms"][n - 1]
    if room["backPictID"] not in art:
        v = np.ones((342, 512), np.uint8)
    else:
        v = rr.compose(room, art)[0]
    out = np.zeros((md.LINES, 512), np.uint8)
    out[:342] = v
    return out


def frame(sim):
    """one update as the main loop runs it, then the vsync flip"""
    sim.run_until(sim.L["LOOP"])
    sim.c.m[sim.L["TICKS"]] = (sim.b("TICKS") + 2) & 0xFF
    sim.flip()


def pickup_test(sim, h, art, n=1, amount=500):
    """the clock (event 4) of room n: collected, removed from the clean room.  Room 1's
    clock is in room columns 40+ (bank 5, where the far code is), room 3's in bank 4: the
    return from REMOVEITEM must be in bank 5 either way (crashed on hardware, 2026-11-22)"""
    L, m = sim.L, sim.c.m
    sim.c.m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    if n != 1:
        sim.c.m[L["ROOM"]] = n
        sim.call(L["BUILDROOM"])
    sim.keys = set()
    for _ in range(20):                                # fade in, both buffers drawn
        frame(sim)
    x = 4 * 12                                         # event 4's rect in RECORD
    rect = [m[L["RECORD"] + 64 + x + 2 + 2 * i] | (m[L["RECORD"] + 64 + x + 3 + 2 * i] << 8) for i in range(4)]
    assert m[L["RECORD"] + 64 + x] == 8, f"room {n} event 4 is a clock"
    l, t, r, b = rect
    gx, gy = (l + r) // 2 - 24, (t + b) // 2 - 10
    for name, v in (("GX", gx), ("GY", gy)):
        m[L[name]], m[L[name] + 1] = v & 0xFF, (v >> 8) & 0xFF
    m[L["MODE"]] = 0
    m[L["SNDNEW"]] = 0
    frame(sim)
    sound = sim.b("SNDNEW")
    supp = sum(sim.b("SUPP", i) << (8 * i) for i in range(3))
    room = dict(h["rooms"][n - 1])
    room["objects"] = [dict(o, amount=0) if i == 4 else o for i, o in enumerate(room["objects"])]
    want = reference_room({"rooms": [room]}, 1, art)
    errs = []
    if supp != amount:
        errs.append(f"suppScore {supp}, want {amount}")
    if sound != snd_ids()[5]:
        errs.append(f"sound {sound}, want the alarm clock's")
    if not sim.b("COLLECTED", 2 * n - 2) & 0x10:
        errs.append("COLLECTED bit not set")
    if (sim.room_copy() != want).any():
        errs.append("clock still in the clean room")
    for _ in range(80):                                # the floating score is not in the model
        frame(sim)
        if not sim.b("FLTT"):
            break
    for k in range(4):                                 # both buffers show it gone
        frame(sim)
        got = sim.displayed()
        mod = model(sim, art, sim.room_copy())
        mod[0:8] = strip_model(sim, h)
        if (got != mod).any():
            errs.append(f"screen after update {k}: {(got != mod).sum()} px differ")
            break
    sim.call(L["BUILDROOM"])                           # come back: still gone, no 2nd award
    if (sim.room_copy() != want).any():
        errs.append("clock drawn again after re-entering")
    for name, v in (("GX", gx), ("GY", gy)):
        m[L[name]], m[L[name] + 1] = v & 0xFF, (v >> 8) & 0xFF
    m[L["MODE"]] = 0
    frame(sim)
    if sum(sim.b("SUPP", i) << (8 * i) for i in range(3)) != amount:
        errs.append("clock awarded twice")
    print(f"pickup room {n}:", "PASS" if not errs else "FAIL: " + "; ".join(errs))
    return 1 if errs else 0


class SN76489:
    """what the chip makes of the bytes written to it: tone 0 and the noise channel"""
    def __init__(self):
        self.period, self.att, self.nctl, self.natt = 0, 15, 0, 15
        self.p2, self.a2 = 0, 15
        self.reg = None

    def write(self, b):
        if b & 0x80:
            self.reg, lo = (b >> 4) & 7, b & 15
            if self.reg == 0:
                self.period = (self.period & 0x3F0) | lo
            elif self.reg == 1:
                self.att = lo
            elif self.reg == 4:
                self.p2 = (self.p2 & 0x3F0) | lo
            elif self.reg == 5:
                self.a2 = lo
            elif self.reg == 6:
                self.nctl = lo & 7
            elif self.reg == 7:
                self.natt = lo
        elif self.reg == 0:
            self.period = (self.period & 15) | ((b & 63) << 4)
        elif self.reg == 1:
            self.att = b & 15
        elif self.reg == 4:
            self.p2 = (self.p2 & 15) | ((b & 63) << 4)
        elif self.reg == 7:
            self.natt = b & 15


def snd_ids():
    ids = {}
    for line in open(os.path.join(B, "bbc", "sound_ids.inc")):
        if line.startswith("SNDID_"):
            k, _, v = line.partition("=")
            ids[int(k[6:])] = int(v)
    return ids


def evt(sim, a=4):
    """one vsync event: the OS calls EVNTV with A = 4 (EVT may change nothing but A / flags)"""
    c = sim.c
    c.a, c.x, c.y = a, 0x55, 0x66
    rom = sim.rom
    sim.call(sim.L["EVT"])
    assert (c.x, c.y) == (0x55, 0x66), "EVT changed X / Y"
    assert sim.rom == rom, "EVT left another bank paged"


def sound_test(sim):
    """every sound's frames (tools/sound_synth.analyse) as the chip gets them from SNDTICK, one a vsync, plus the
    start-up copy in the shadow RAM tail, the request rules and the pickup / event hooks"""
    sys.path.insert(0, os.path.join(ROOT, "tools"))
    import sound_extract
    import sound_pack
    import sound_synth
    L, m = sim.L, sim.c.m
    errs = []
    snd = open(os.path.join(B, "bbc", "SND"), "rb").read()
    if bytes(sim.shadow[0x2608:0x2608 + len(snd)]) != snd:
        errs.append("SND is not in the shadow RAM tail")
    ids = snd_ids()
    got = sound_extract.load()
    for n in sound_pack.ORDER[:-1]:
        name, rate, pcm = got[1000 + n]
        frames = sound_synth.analyse(pcm, rate)
        while frames and frames[-1][1] == 15 and frames[-1][3] == 15:
            frames.pop()
        while m[L["SNDCUR"]]:                           # the last one has finished
            evt(sim)
        sim.sn.clear()
        chip = SN76489()
        m[L["SNDNEW"]] = ids[n]
        prevbass = False
        for k, (p, ta, nr, na) in enumerate(frames + [(0, 15, 0, 15)]):
            evt(sim)
            nreset = any(b & 0xF0 == 0xE0 for b in sim.sn)
            for b in sim.sn:
                chip.write(b)
            sim.sn.clear()
            if ta < 15:
                ok = chip.period == p and chip.att == ta and chip.natt == 15
            elif na < 15 and nr == 3:                   # bass: periodic noise from tone 2, the register not reset
                ok = (chip.natt == na and chip.nctl == 3 and chip.p2 == p and chip.a2 == 15 and chip.att == 15
                      and not (prevbass and nreset))
            elif na < 15:
                ok = (chip.natt == na and chip.nctl == 7 and chip.p2 == sound_synth.NZPER[nr] and chip.a2 == 15
                      and chip.att == 15)
            else:
                ok = chip.att == 15 and chip.natt == 15
            if not ok:
                errs.append(f"sound {n} ({name}) frame {k}: chip {chip.period} {chip.att} {chip.nctl} {chip.natt}, "
                            f"want {p} {ta} {nr} {na}")
                break
            prevbass = na < 15 and nr == 3
        else:
            if m[L["SNDCUR"]]:
                errs.append(f"sound {n}: still playing after its {len(frames)} frames")
    # requests: the same sound goes on, a click does not cut a sound off, another sound does
    while m[L["SNDCUR"]]:
        evt(sim)
    m[L["SNDNEW"]] = ids[1]
    evt(sim)
    evt(sim)
    pos = (m[L["SNDPTR"]], m[L["SNDPTR"] + 1])
    for want_cur, req in ((ids[1], ids[1]), (ids[1], ids[18]), (ids[1], ids[26]), (ids[5], ids[5])):
        m[L["SNDNEW"]] = req
        evt(sim)
        if m[L["SNDCUR"]] != want_cur and not (want_cur == ids[5] and m[L["SNDCUR"]] == ids[5]):
            errs.append(f"request {req} while {want_cur} plays: now {m[L['SNDCUR']]}")
    if m[L["SNDCUR"]] != ids[5]:
        errs.append("a request for another sound does not start it")
    sim.sn.clear()
    m[L["SNDNEW"]] = ids[sound_pack.STOP]                # the room load: silence
    evt(sim)
    evt(sim)
    chip = SN76489()
    for b in sim.sn:
        chip.write(b)
    if m[L["SNDCUR"]] or chip.att != 15 or chip.natt != 15:
        errs.append("the stop request does not silence the chip")
    # the duh-dum: every (256 - loops) div 8 + 14 updates, 14 at the quickest
    rom = sim.rom
    sim.page(5)
    for loops, want in ((0, 46), (8, 45), (128, 30), (250, 14 + 0), (256, 14), (1000, 14)):
        m[L["LOOPS"]], m[L["LOOPS"] + 1] = loops & 255, loops >> 8
        m[L["SNDBASSN"]] = 0
        n = 0
        while True:
            m[L["SNDNEW"]] = 0
            sim.call(L["SNDBASS"])
            n += 1
            if m[L["SNDNEW"]] or n > 100:
                break
        if n != want:
            errs.append(f"duh-dum at loops {loops}: every {n}, want {want}")
    sim.page(rom)
    print("sound:", "PASS" if not errs else "FAIL: " + "; ".join(errs[:6]))
    return 1 if errs else 0


def keys_test(sim):
    """the four control keys come from PREF_KEYS (the title's Controls screen): left, right, energy, band"""
    L, m = sim.L, sim.c.m
    errs = []
    for keys in ((0x61, 0x42, 0x49, 0x62), (0x41, 0x51, 0x32, 0x43)):
        m[0x0AF8:0x0AFC] = bytes(keys)
        for i, bit in enumerate((1, 2, 4, 8)):
            sim.keys = {keys[i]}
            m[L["KEYS_NOW"]] = 0xFF
            sim.far(L["KEYS"])
            if m[L["KEYS_NOW"]] != bit:
                errs.append(f"keys {[hex(k) for k in keys]}: key {i} gave {m[L['KEYS_NOW']]}, want {bit}")
    sim.keys = set()
    m[0x0AF8:0x0AFC] = bytes((0x61, 0x42, 0x49, 0x62))
    print("keys:", "PASS" if not errs else "FAIL: " + "; ".join(errs[:4]))
    return 1 if errs else 0


def b7get(sim, name, i=0):
    return sim.bank(7)[sim.L[name] - 0x8000 + i]


def b7set(sim, name, v, i=0):
    a = sim.L[name] + i
    if sim.rom == 7:
        sim.c.m[a] = v
    else:
        sim.banks[7][a - 0x8000] = v


WININFO = 0xA3F0


def bolt_model(sim):
    """far7.s BOLTDRAW in Python: the bolt WHICH (BOLTS), PenSize(2, 2) along each segment (Bresenham), Move(0, 2)
    after each, pixels clipped to the panes (WININFO) and the window -> set of window (x, y)"""
    bk = sim.bank(7)
    w16 = lambda a: struct.unpack_from("<h", bk, a - 0x8000)[0]
    panes = [tuple(w16(WININFO + 8 * p + 2 * i) for i in range(4)) for p in range(2)]
    which = b7get(sim, "WHICH")
    j = [(w16(sim.L["BOLTS"] + 32 * which + 4 * k), w16(sim.L["BOLTS"] + 32 * which + 4 * k + 2)) for k in range(8)]
    cx, cy = sim.b("CAMX") * 8, sim.b("CAMY") * 8
    out = set()

    def pen(x, y):
        for yy in (y, y + 1):
            if not cy + 8 <= yy <= cy + 255:
                continue
            for l, t, r, b in panes:
                if t <= yy < b:
                    for xx in (x, x + 1):
                        if max(l, cx) <= xx <= min(r - 1, cx + 319):
                            out.add((xx - cx, yy - cy))
                    break
    bx, by = j[0]
    for k in range(1, 8):
        x1, y1 = j[k]
        dx, sx = abs(x1 - bx), (1 if x1 >= bx else -1)
        dy = max(y1 - by, 0)
        n = max(dx, dy)
        err = n // 2
        x, y = bx, by
        while True:
            pen(x, y)
            if n == 0:
                break
            n -= 1
            if dx >= dy:
                x += sx
                err -= dy
                if err < 0:
                    y += 1
                    err += dx
            else:
                y += 1
                err -= dx
                if err < 0:
                    x += sx
                    err += dy
        bx, by = x1, y1 + 2
    return out, panes, j


def storm_test(sim):
    """the windows' lightning (far7.s): a room with a window (The House room 5): HASWIN, the first flash 120-240 ticks
    on; at the flash three bolts are made inside the panes' union (joints 1-7 strictly inside, y = top + tempInt * j);
    the frames of phases 1 and 3 show the bolt (pixel-exact against bolt_model: white in the panes), 2 and 4 the room
    as it was, and after phase 4 the panes are put back in both buffers; the thunder after phase 4; no palette
    change; a room without a window: nothing"""
    L, m = sim.L, sim.c.m
    errs = []
    ids = snd_ids()
    m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    sim.keys = set()
    for room, win in ((1, 0), (5, 1)):
        m[L["ROOM"]] = room
        m[L["GTICK"]] = m[L["GTICK"] + 1] = 0
        sim.call(L["BUILDROOM"])
        if m[L["HASWIN"]] != win:
            errs.append(f"room {room}: HASWIN {m[L['HASWIN']]}")
        for name, v in (("GX", 300), ("GY", 250)):              # the glider away from the window
            m[L[name]], m[L[name] + 1] = v & 0xFF, v >> 8
        m[L["PAUSED"]] = 0
        for _ in range(6):
            frame(sim)
        m[L["PAUSED"]] = 1                                     # (frames without logic: STORM by hand)
        m[L["ROOMON"]] = 1
        for _ in range(2):
            frame(sim)
        ref = [None, None]
        for _ in range(2):
            frame(sim)
            ref[sim.d] = sim.displayed()
        if not win:
            m[L["GTICK"]] = m[L["GTICK"] + 1] = 255
            sim.far(L["STORM"])
            if b7get(sim, "STPH"):
                errs.append("a flash in a room without a window")
            continue
        stwt = b7get(sim, "STWT") | b7get(sim, "STWT", 1) << 8
        if not 120 <= stwt <= 240:
            errs.append(f"first flash at tick {stwt}")
        m[L["GTICK"]] = m[L["GTICK"] + 1] = 0                  # the bolt's table is made while waiting (8 updates)
        for _ in range(10):
            sim.far(L["STORM"])
        if b7get(sim, "STPH") or b7get(sim, "BSTATE") != 8:
            errs.append(f"waiting: phase {b7get(sim, 'STPH')}, table state {b7get(sim, 'BSTATE')}")
        m[L["GTICK"]], m[L["GTICK"] + 1] = stwt & 255, stwt >> 8         # not yet (> only)
        sim.far(L["STORM"])
        if b7get(sim, "STPH"):
            errs.append("a flash at the time itself")
        m[L["GTICK"]] = (stwt + 1) & 255
        m[L["GTICK"] + 1] = (stwt + 1) >> 8
        sim.ula.clear()
        m[L["SNDNEW"]] = 0
        bolt, panes, joints = None, None, None
        for ph in range(1, 7):
            sim.far(L["STORM"])
            stph = b7get(sim, "STPH")
            if stph != (ph if ph <= 4 else 0):
                errs.append(f"update {ph}: phase {stph}")
            if ph == 1:
                bolt, panes, joints = bolt_model(sim)
                ul, ur = min(p[0] for p in panes), max(p[2] for p in panes)
                ut, ub = min(p[1] for p in panes), max(p[3] for p in panes)
                ti = (ub - ut) // 7
                bk = sim.bank(7)
                for bn in range(3):
                    js = [struct.unpack_from("<hh", bk, L["BOLTS"] - 0x8000 + 32 * bn + 4 * k) for k in range(8)]
                    if not ul <= js[0][0] < ur or js[0][1] != ut:
                        errs.append(f"bolt {bn} joint 0 {js[0]}")
                    for k in range(1, 8):
                        if not ul < js[k][0] < ur or js[k][1] != ut + ti * k:
                            errs.append(f"bolt {bn} joint {k} {js[k]} (union {ul}-{ur}, tempInt {ti})")
                        if abs(js[k][0] - js[k - 1][0]) > 2 * ti:
                            errs.append(f"bolt {bn} joint {k}: step over 2 tempInt")
                if len(bolt) < 50:
                    errs.append(f"the bolt has {len(bolt)} visible pixels")
            frame(sim)
            got = sim.displayed()
            want = ref[sim.d].copy()
            if ph in (1, 3):
                for x, y in bolt:
                    want[y, x] = 0
            d = got[8:] != want[8:]
            if d.any():
                ys, xs = np.nonzero(d)
                errs.append(f"phase {ph}: {d.sum()} px differ at x {xs.min()}-{xs.max()}, y {ys.min() + 8}-{ys.max() + 8}")
            if ph == 5 and m[L["SNDNEW"]] != ids[17]:
                errs.append("no thunder after phase 4")
        # a second flash (another bolt: its table is made again while waiting)
        stwt = b7get(sim, "STWT") | b7get(sim, "STWT", 1) << 8
        m[L["GTICK"]], m[L["GTICK"] + 1] = (stwt + 1) & 255, (stwt + 1) >> 8
        for k in range(12):
            sim.far(L["STORM"])
            if b7get(sim, "STPH"):
                break
        if b7get(sim, "STPH") != 1:
            errs.append("no second flash")
        else:
            bolt2, _, _ = bolt_model(sim)
            frame(sim)
            want = ref[sim.d].copy()
            for x, y in bolt2:
                want[y, x] = 0
            if (sim.displayed()[8:] != want[8:]).any():
                errs.append(f"second flash (bolt {b7get(sim, 'WHICH')}): {(sim.displayed()[8:] != want[8:]).sum()} px differ")
            for _ in range(4):
                sim.far(L["STORM"])
                frame(sim)
        if sim.ula:
            errs.append("the palette changed")
        m[L["PAUSED"]] = 0
    m[L["ROOM"]] = 1
    sim.call(L["BUILDROOM"])
    print("storm:", "PASS" if not errs else "FAIL: " + "; ".join(errs[:5]))
    return 1 if errs else 0


def wipe_test(sim):
    """room changes (far7.s FADEOUT / WIPEIN): AdvanceARoom / RetreatARoom / UpAFlight / DownAFlight keep the old room on
    the screen and wipe the new one in, a band a vsync (columns right to left / left to right, rows top down / bottom
    up) with the black line at the band's edge - every step pixel-exact against old / new / line; the light switch
    (the same room built again) and Transport cut straight to the new room; no palette change in any of them"""
    L, m = sim.L, sim.c.m
    errs = []
    m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    sim.keys = set()
    # (name, room before, call, target, steps)
    cases = [("forward", 1, "ADVANCE", None, 20), ("backward", 2, "RETREAT", None, 20),
             ("up", 3, "UPFLIGHT", 12, 16), ("down", 12, "DOWNFLIGHT", 3, 16),
             ("light", 5, "BUILDROOM", None, 0), ("transport", 5, "TRANSPORT", 9, 0)]
    for name, before, call, target, steps in cases:
        m[L["ROOM"]] = before
        sim.call(L["BUILDROOM"])
        for nm, v in (("GX", 200), ("GY", 200)):
            m[L[nm]], m[L[nm] + 1] = v & 0xFF, v >> 8
        for _ in range(8):
            frame(sim)
        m[L["LOOPS"]] = m[L["LOOPS"] + 1] = 255                # (no time bonus box)
        sim.ula.clear()
        if target is not None:
            sim.c.a, sim.c.x = target, 0
        sim.call(L[call])
        old = sim.displayed()
        shots = []
        sim.watch = {L["WAITV"]: lambda: shots.append(sim.displayed())}
        sim.run_until(L["LOOP"])
        sim.watch = {}
        last = sim.displayed()
        sim.c.m[L["TICKS"]] = (sim.b("TICKS") + 2) & 0xFF
        sim.flip()
        new = sim.displayed()
        if sim.ula:
            errs.append(f"{name}: the palette changed")
        if len(shots) != steps:
            errs.append(f"{name}: {len(shots)} wipe steps, want {steps}")
            continue
        # shot k is taken before band k is copied: bands 0 .. k-1 are new, the line of band k-1 is drawn
        for k in range(steps + 1):
            got = shots[k] if k < steps else last
            want = old.copy()
            if name == "forward":
                c0 = 40 - 2 * k
                want[:, c0 * 8:] = new[:, c0 * 8:]
                if 0 < k < steps + 1 and c0 > 0:
                    want[8:, c0 * 8 - 1] = 1
            elif name == "backward":
                c1 = 2 * k
                want[:, :c1 * 8] = new[:, :c1 * 8]
                if k > 0 and c1 < 40:
                    want[8:, c1 * 8] = 1
            elif name == "up":
                r1 = 2 * k
                want[:r1 * 8] = new[:r1 * 8]
                if k > 0 and r1 < 32:
                    want[r1 * 8] = 1
            else:
                r0 = 32 - 2 * k
                want[r0 * 8:] = new[r0 * 8:]
                if k > 0 and r0 > 1:
                    want[r0 * 8 - 1] = 1
            d = got != want
            if d.any():
                ys, xs = np.nonzero(d)
                errs.append(f"{name} step {k}: {d.sum()} px differ at x {xs.min()}-{xs.max()}, y {ys.min()}-{ys.max()}")
                break
        if steps and (last != new).any():
            errs.append(f"{name}: the wiped picture is not the new frame")
        if (old == new).all():
            errs.append(f"{name}: old and new pictures are the same")
    print("wipe:", "PASS" if not errs else "FAIL: " + "; ".join(errs[:6]))
    return 1 if errs else 0


def bonus_test(sim):
    """the Mac's "Time Bonus = n" box (core TIMEBONUS -> far7.s TBBOX): loopsThruRoom 56 in room 7 -> 200 x 2 = 400;
    the shadow buffer is shown with the box at (190, 100) (or the window's left) pixel-exact: black, the inset
    rectangle and the text in white (the strip font, baseline 113, pen at left + 3); 25 vsyncs; no strip message"""
    L, m = sim.L, sim.c.m
    errs = []
    fnt = font.font_bytes()
    m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    sim.keys = set()
    for room, gx in ((7, 100), (7, 500)):                     # (the camera at the left / fully right)
        m[L["ROOM"]] = room
        sim.call(L["BUILDROOM"])
        for nm, v in (("GX", gx), ("GY", 200)):
            m[L[nm]], m[L[nm] + 1] = v & 0xFF, v >> 8
        for _ in range(30):
            frame(sim)
        sim.call(L["SHOWSHADOW"])
        before = sim.displayed()
        cx, cy = m[L["BCX"] + 1], m[L["BCY"] + 1]
        m[L["LOOPS"]], m[L["LOOPS"] + 1] = 56, 0
        t0 = sim.b("TICKS")
        sim.far(L["TIMEBONUS"])
        waited = (sim.b("TICKS") - t0) & 0xFF
        got = sim.displayed()
        val = m[L["BONUSV"]] | m[L["BONUSV"] + 1] << 8
        want = before.copy()
        bl = max(190, cx * 8)
        x0, y0 = bl - cx * 8, 100 - cy * 8
        want[y0:y0 + 17, x0:x0 + 122] = 1
        want[y0 + 1, x0 + 1:x0 + 121] = 0
        want[y0 + 15, x0 + 1:x0 + 121] = 0
        want[y0 + 1:y0 + 16, x0 + 1] = 0
        want[y0 + 1:y0 + 16, x0 + 120] = 0
        px = bl + 3
        for ch in "Time Bonus = %d" % val:
            g = ord(ch) - 32
            for row in range(8):
                bits = fnt[g * 8 + row]
                for b in range(8):
                    if bits & (0x80 >> b):
                        want[107 + row - cy * 8, px + b - cx * 8] = 0
            px += fnt[752 + g] + 1
        if val != 400:
            errs.append(f"bonus {val}, want 400")
        d = got != want
        if d.any():
            ys, xs = np.nonzero(d)
            errs.append(f"camera {cx}: {d.sum()} px differ at x {xs.min()}-{xs.max()}, y {ys.min()}-{ys.max()}")
        if waited < 25:
            errs.append(f"waited {waited} vsyncs")
        if m[L["BONUST"]]:
            errs.append("the strip's bonus message is on")
        if not sim.d:
            errs.append("the main buffer is shown")
    print("time bonus box:", "PASS" if not errs else "FAIL: " + "; ".join(errs[:6]))
    return 1 if errs else 0


def pause_test(sim):
    """P pauses (the logic stops: GTICK and the glider stand still, the strip says so), P again
    goes on, Q while paused ends the game (GAMEEND)"""
    L, m = sim.L, sim.c.m
    m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    sim.keys = set()
    for _ in range(12):
        frame(sim)
    errs = []
    tick0 = sim.b("GTICK") | sim.b("GTICK", 1) << 8
    sim.keys = {0x37}                                   # P
    frame(sim)
    sim.keys = set()
    frame(sim)
    if not sim.b("PAUSED"):
        errs.append("P did not pause")
    t1, gx1 = sim.b("GTICK") | sim.b("GTICK", 1) << 8, sim.w("GX")
    for _ in range(8):
        frame(sim)
    t2, gx2 = sim.b("GTICK") | sim.b("GTICK", 1) << 8, sim.w("GX")
    if (t1, gx1) != (t2, gx2):
        errs.append(f"the game moved while paused: GTICK {t1} -> {t2}, GX {gx1} -> {gx2}")
    sim.keys = {0x37}
    frame(sim)
    sim.keys = set()
    for _ in range(4):
        frame(sim)
    if sim.b("PAUSED") or (sim.b("GTICK") | sim.b("GTICK", 1) << 8) == t2:
        errs.append("P again did not go on")
    # Q only counts while paused
    sim.keys = {0x10}
    frame(sim)
    sim.keys = set()
    frame(sim)
    sim.keys = {0x37}
    frame(sim)
    sim.keys = set()
    frame(sim)
    hit = []
    sim.c.traps[L["GAMEEND"]] = lambda c: hit.append(1)     # (the overlay is not run here)
    sim.keys = {0x10}
    frame(sim)
    del sim.c.traps[L["GAMEEND"]]
    if not hit:
        errs.append("Q while paused did not reach GAMEEND")
    print("pause:", "PASS" if not errs else "FAIL: " + "; ".join(errs))
    sim.keys = set()
    return 1 if errs else 0


def mirror_test(sim, art, h):
    """room 4 has a mirror: the glider's reflection is drawn clipped to it (pixel-exact against
    the model, and the picture under it is put back when the glider moves on)"""
    L, m = sim.L, sim.c.m
    m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    m[L["ROOM"]] = 4
    sim.call(L["BUILDROOM"])
    sim.keys = set()
    errs = []
    if not sim.b("MIRROR"):
        errs.append("room 4 has no mirror flag")
    for gx, gy in ((100, 150), (60, 230), (20, 110), (150, 150)):     # the last two clip at the sides
        for name, v in (("GX", gx), ("GY", gy)):
            m[L[name]], m[L[name] + 1] = v & 0xFF, (v >> 8) & 0xFF
        m[L["MODE"]] = 0
        m[L["SRCNUM"]] = 0
        for _ in range(4):
            frame(sim)
            m[L["MODE"]] = 0
        got = sim.displayed()
        mod = model(sim, art, sim.room_copy())
        mod[0:8] = strip_model(sim, h)
        if (got != mod).any():
            errs.append(f"glider ({gx}, {gy}): {(got != mod).sum()} px differ")
    print("mirror:", "PASS" if not errs else "FAIL: " + "; ".join(errs))
    return 1 if errs else 0


def marks_test(sim, art, h):
    """the vent markers (core marks.s, bbcmark.s): the camera parked at the top / middle / bottom of rooms with lifts and
    blowers, then moved on a few rows so that the old markers have to be erased: the displayed picture must equal
    the model (markers only for columns whose source is out of the window, under the glider)"""
    L, m = sim.L, sim.c.m
    errs, counts = [], []
    m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    sim.keys = set()
    # (room, glider x, glider y, camera rows to visit)
    cases = [(1, 90, 60, (0, 1, 2, 0)), (1, 90, 300, (11, 10, 9, 11)), (1, 90, 160, (5, 6, 7, 5)),
             (19, 100, 300, (11, 10, 11)), (19, 100, 60, (0, 1, 0)), (27, 300, 300, (11, 9, 11)),
             (27, 300, 60, (0, 2, 0)), (40, 60, 300, (11, 8, 11)), (3, 365, 200, (5, 6, 5)),
             (3, 365, 60, (0, 3, 0)), (4, 100, 150, (3, 4, 3))]     # (no enemies or cycle objects: the model has none)
    if os.environ.get("CASES"):                               # (debugging: CASES=5,7 runs just those)
        cases = [cases[int(i)] for i in os.environ["CASES"].split(",")]
    for n, gx, gy, tys in cases:
        m[L["ROOM"]] = n
        sim.call(L["BUILDROOM"])
        sim.keys = set()
        for ty in tys:
            for _ in range(30 if ty == tys[0] else 6):          # (the first: the camera settles sideways)
                for name, v in (("GX", gx), ("GY", gy)):
                    m[L[name]], m[L[name] + 1] = v & 0xFF, (v >> 8) & 0xFF
                m[L["CAMTY"]] = m[L["CAMY"]] = ty
                m[L["MODE"]] = 0
                m[L["SRCNUM"]] = 0
                frame(sim)
            vx, vy = sim.b("CAMX"), sim.b("CAMY")
            got = sim.displayed()
            want = model(sim, art, sim.room_copy())
            want[0:8] = strip_model(sim, h)
            k = sum(last - first + 1 for _, first, last, _ in marks_model.cells(marks_model.events(sim), vx, vy, 32))
            counts.append(k)
            d = got != want
            if d.any():
                ys, xs = np.nonzero(d)
                errs.append(f"room {n} glider ({gx}, {gy}) camera ({vx}, {vy}): {d.sum()} px differ, x {xs.min()}-{xs.max()}, y {ys.min()}-{ys.max()}")
    print("  marker cells per check:", counts)
    if sum(1 for k in counts if k) < 12 or sum(1 for k in counts if not k) < 3:
        errs.append(f"too few checks with / without markers: {counts}")
    print("vent markers:", "PASS" if not errs else "FAIL: " + "; ".join(errs[:5]))
    return 1 if errs else 0


def window_test(sim):
    """The House 2 room 22 has an open window (the glider is blown about: Randomize(11) - 5 added
    to liftAmount and shiftAmount every update), room 21's windows are shut"""
    L, m = sim.L, sim.c.m
    m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    sim.c.a = 1                                           # the second house file
    sim.call(L["HAL_LOADHOUSE"])
    errs = []
    flags = {}
    for room in (21, 22):
        m[L["ROOM"]] = room
        sim.call(L["BUILDROOM"])
        flags[room] = sim.b("WINOPEN")
    if flags != {21: 0, 22: 1}:
        errs.append(f"WINOPEN {flags}, want {{21: 0, 22: 1}}")
    # in room 22 (window open) the glider is pushed about: SHIFT / LIFT vary from update to update
    sim.keys = set()
    seen = set()
    for _ in range(40):
        frame(sim)
        m[L["MODE"]] = 0
        seen.add((sim.b("SHIFT"), sim.b("LIFT")))
    if len(seen) < 8:
        errs.append(f"the open window barely moves the glider ({len(seen)} different SHIFT / LIFT pairs in 40 updates)")
    sim.c.a = 0                                           # back to the first house
    sim.call(L["HAL_LOADHOUSE"])
    print("window:", "PASS" if not errs else "FAIL: " + "; ".join(errs))
    return 1 if errs else 0


PICS = {11: [48, 49, 50], 25: [25, 51, 52], 18: [18, 58, 59], 32: [53, 54, 55, 56, 57],
        33: [60, 61, 62, 63, 64, 65], 34: [34], 35: [66, 67, 68, 69]}
CYCLE_ROOMS = [6, 8, 13, 16, 23, 24, 28, 30, 35, 36]       # every kind of cycle object


def houses_test(sim, art):
    """every house (tools/make_data.py CHAINS, build/bbc/houses): each file opened as the game opens it (PREF_HOUSE,
    HAL_LOADHOUSE: far7.s HOPEN), each room built (HROOM: its block, its pictures into the cache) and compared with
    the reference picture; the rooms with cycle objects: the logic against cycle_ref.py for 60 updates"""
    import json
    L, m = sim.L, sim.c.m
    info = json.load(open(os.path.join(B, "bbc", "houses", "houses.json")))
    bad, n_rooms, n_cyc = 0, 0, 0
    for c, hinfo in enumerate(info):
        m[0x0AF4] = c                                   # PREF_HOUSE (the drive does not matter here)
        for k, (fname, hname, _) in enumerate(hinfo["files"]):
            h = housemod.parse(os.path.join(ROOT, "Houses", hname))
            sim.c.a = k
            sim.call(L["HAL_LOADHOUSE"])
            for i in range(h["nrooms"]):                # (conditionCode, as NEWGAME / the next file set them)
                m[L["CONDNOW"] + i] = h["rooms"][i]["conditionCode"] & 0xFF
            cyc_rooms = []
            for n in range(1, h["nrooms"] + 1):
                m[L["ROOM"]] = n
                sim.call(L["BUILDROOM"])
                n_rooms += 1
                got, want = sim.room_copy(), reference_room(h, n, art)
                d = got != want
                if d.any():
                    bad += 1
                    ys, xs = np.nonzero(d)
                    print(f"  {hname} room {n}: MISMATCH {d.sum()} px, first at ({xs[0]},{ys[0]})")
                if sim.b("CY_N"):
                    cyc_rooms.append(n)
            if cyc_rooms:
                n_cyc += len(cyc_rooms)
                bad += cycle_test(sim, h, 60, cyc_rooms, quiet=True)
            print(f"  {hname} ({fname}): {h['nrooms']} rooms built, {len(cyc_rooms)} with cycle objects checked")
    print(f"houses: {n_rooms} rooms, {n_cyc} with cycle objects:", "PASS" if not bad else f"FAIL ({bad})")
    return 1 if bad else 0


def cycle_test(sim, h, updates=300, rooms=None, quiet=False):
    """cycles.s against cycle_ref.py, update by update, glider kept out of it (fading in)"""
    L, m = sim.L, sim.c.m
    fb = lambda name, i=0: sim.bank(5)[L[name] + i - 0x8000]          # FARBSS: bank 5
    w = lambda a: (m[a] | (m[a + 1] << 8)) - (0x10000 if m[a + 1] & 0x80 else 0)
    errs = []
    for n in (rooms or CYCLE_ROOMS):
        m[L["ROOM"]] = n
        tick = sim.b("GTICK") | (sim.b("GTICK", 1) << 8)
        rng = cycle_ref.Rng(sim.b("RNDL") | (sim.b("RNDH") << 8))
        sim.call(L["BUILDROOM"])
        ref = cycle_ref.Cycles(h["rooms"][n - 1], tick, rng, lambda i: False)
        ref.flip = sim.b("BINFLIP")
        bad = None
        for k in range(updates + 1):
            if k:
                m[L["MODE"]], m[L["PHASE"]] = 1, 0
                sim.call(L["LOGIC"])
                ref.step()
            if sim.b("CY_N") != len(ref.obj):
                bad = f"{sim.b('CY_N')} cycle objects, want {len(ref.obj)}"
                break
            for j, c in enumerate(ref.obj):
                e = ref.ev[c["tied"]]
                a = L["RECORD"] + 64 + 12 * c["tied"]
                got_ev = [m[a]] + [w(a + 2 + 2 * q) for q in range(5)]
                if got_ev != e:
                    bad = f"object {j} (kind {c['kind']}) event {got_ev}, want {e}"
                pic = ref.picture(c)
                fr = sim.b("DR_FRAME", j)
                if pic is None:
                    if fr != 0xFF:
                        bad = f"object {j} (kind {c['kind']}) drawn as {fr}, want nothing"
                else:
                    want = (PICS[c["kind"]].index(pic[0]), pic[1], pic[2])
                    got = (fr, w(L["DR_XL"] + j) if False else
                           s16(sim.b("DR_XL", j) | (sim.b("DR_XH", j) << 8)),
                           s16(sim.b("DR_YL", j) | (sim.b("DR_YH", j) << 8)))
                    if got != want:
                        bad = f"object {j} (kind {c['kind']}) picture {got}, want {want}"
                if bad:
                    break
            if bad:
                bad = f"room {n} update {k}: {bad}"
                break
        if bad:
            errs.append(bad)
    if not quiet or errs:
        print(f"cycle objects ({len(rooms or CYCLE_ROOMS)} rooms x {updates} updates):",
              "PASS" if not errs else "FAIL\n  " + "\n  ".join(errs))
    return 1 if errs else 0


def s16(v):
    return v - 0x10000 if v & 0x8000 else v


def main():
    rng = sys.argv[1] if len(sys.argv) > 1 else "1-40"
    a, _, b = rng.partition("-")
    rooms = range(int(a), int(b or a) + 1)
    n_up = int(sys.argv[2]) if len(sys.argv) > 2 else 400
    art = rr.load_art()
    global FADEPAT
    FADEPAT = md.fade_patterns(art[129])
    h = housemod.parse(os.path.join(ROOT, "Houses", "The House"))
    sim = Master()
    L = sim.L
    sim.c.pc = 0x0E00
    sim.run_until(L["LOOP"])
    print("start-up ok; room", sim.b("ROOM"), "loaded", sim.loads)

    import camera_model
    cam_bad = camera_model.camera_test(sim, 32)
    if os.environ.get("ONLY") == "houses":                  # every room of every house file (the house files)
        sys.exit(houses_test(sim, art))
    if os.environ.get("ONLY") == "camera":
        sys.exit(cam_bad)
    if os.environ.get("ONLY") == "fx":                      # (the wipes, the bonus box, the lightning)
        sys.exit(cam_bad + storm_test(sim) + wipe_test(sim) + bonus_test(sim))
    if os.environ.get("ONLY") == "marks":
        sys.exit(cam_bad + marks_test(sim, art, h))
    # 1. room build
    bad = cam_bad
    for n in rooms:
        sim.c.m[L["ROOM"]] = n
        cyc = sim.call(L["BUILDROOM"])
        got, want = sim.room_copy(), reference_room(h, n, art)
        diff = got != want
        ok = not diff.any()
        if not ok:
            bad += 1
            ys, xs = np.nonzero(diff)
            print(f"  room {n:2d} MISMATCH {diff.sum()} px, first at ({xs[0]},{ys[0]})")
        elif n in (rooms[0], rooms[-1]) or n % 10 == 0:
            print(f"  room {n:2d} ok  ({cyc / 2e6:.2f} s of 6502 time, loads so far {len(sim.loads)})")
    print("room build:", "PASS" if not bad else f"FAIL ({bad} rooms)")

    # 2. cycle objects (logic) against the reference
    bad += cycle_test(sim, h)

    # 2b. pickup: room 1's clock (object 4, 500 points) with the glider put on it
    bad += pickup_test(sim, h, art)
    bad += pickup_test(sim, h, art, 3, 700)
    bad += sound_test(sim)
    bad += keys_test(sim)
    bad += storm_test(sim)
    bad += wipe_test(sim)
    bad += bonus_test(sim)
    bad += pause_test(sim)
    bad += mirror_test(sim, art, h)
    bad += marks_test(sim, art, h)
    bad += window_test(sim)

    # 3. play from room 1, holding X (right)
    sim.c.m[L["ROOM"]] = 1
    sim.call(L["NEWGAME"])
    sim.keys = {0x42}
    fails = 0
    rooms_seen = [1]
    crashes = 0
    lastmode = 0
    for k in range(n_up):
        sim.run_until(L["LOOP"])
        sim.c.m[L["TICKS"]] = (sim.b("TICKS") + 2) & 0xFF
        sim.flip()
        if sim.b("ROOM") != rooms_seen[-1]:
            rooms_seen.append(sim.b("ROOM"))
        if sim.b("MODE") == 2 and lastmode != 2:
            crashes += 1
        lastmode = sim.b("MODE")
        if k % 5 == 0:
            got = sim.displayed()
            want = model(sim, art, sim.room_copy())
            want[0:8] = strip_model(sim, h)
            diff = got != want
            if diff.any():
                fails += 1
                if fails <= 3:
                    ys, xs = np.nonzero(diff)
                    print(f"  MISMATCH update {k} room {sim.b('ROOM')} mode {sim.b('MODE')}: {diff.sum()} px "
                          f"at ({xs[0]},{ys[0]}), cam {sim.b('CAMX')},{sim.b('CAMY')}")
                    from PIL import Image
                    Image.fromarray(np.hstack([got, want, diff.astype(np.uint8)]) * 255).save(
                        os.path.join(B, "bbc", f"mismatch_u{k}.png"))
    print(f"play: {n_up} updates, rooms visited {rooms_seen}, crashes {crashes}, "
          f"lives left {sim.b('MORTALS')}")
    print("pixel check:", "PASS" if fails == 0 else f"FAIL ({fails} frames)")
    sys.exit(1 if (fails or bad) else 0)


if __name__ == "__main__":
    main()
