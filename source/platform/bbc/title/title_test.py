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
  3. "How to play": page 1, SPACE, page 2, SPACE, back to the menu (one load of THELP)
  4. "High scores": the table (the disc's SCORES) is drawn, ESCAPE returns to the menu
  5. "Sound", "Controls": the preferences
  6. "About Glider": the page, then the Mac's icon slideshow: set 1 after 75 vsyncs, its 9 icons
     2 vsyncs apart (checked half way), then 2, 3, 0; ESCAPE returns to the menu
  7. idle tips (the Mac's idle mode, tools/title_assets.py IdleModel): after IDLE_WAIT passes without a
     key the box comes up; every pass checked against the model for 3 tips; then each of the 11 tips
     called directly (NEWMODE) and 20 DoAnimates of each enemy; Down brings the menu back, bar unmoved
  8. "Start game": the chain, LOAD BOOTI 5610 then RUN GAME
usage: title_test.py"""
import json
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
import bbc_assets as ba  # noqa: E402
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
        t[0xFFCE] = self.osfind                         # the house files (scores.s: the high scores)
        t[0xFFDA] = self.osargs
        t[0xFFD7] = self.osbget
        t[0xFFD4] = self.osbput
        self.files, self.chans, self.opened = {}, {}, []
        self.disc = 1                                   # the disc in the drive (layout.json: its house files)
        self.layout = json.load(open(os.path.join(B, "bbc", "houses", "layout.json")))["discs"]
        self.prefs = bytes(8)                           # the PREFS file
        self.frame = 0
        self.script = []                                # [(from frame, {keys})]
        self.keys = set()
        self.cli = []
        self.loads = []
        self.saved = None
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
        elif c.a == 0x7A:                               # scan from key number X: the first one down
            c.x = min([k for k in self.keys if k >= c.x], default=0xFF)

    def oscli(self, c):
        p = c.x | (c.y << 8)
        self.cli.append(bytes(c.m[p:p + 40]).split(b"\r")[0].decode())
        if self.cli[-1].startswith("RUN "):
            raise Chain(self.cli[-1])

    def here(self, name):
        """is the file on the disc in the drive (house files: the layout; the rest: every disc)"""
        if len(name) == 3 and name[0] == "H" and name[1].isalpha() and name[2].isdigit():
            d = self.layout[self.disc - 1]["side"]
            return name in d["0"] + d["2"]
        return True

    def osfind(self, c):
        m = c.m
        if c.a == 0:
            self.chans.pop(c.y, None)
            return
        p = c.x | (c.y << 8)
        name = bytes(m[p:p + 12]).split(b"\r")[0].decode().split(".")[-1]
        if not self.here(name):
            c.a = 0
            return
        if name not in self.files:
            self.files[name] = bytearray(open(os.path.join(B, "bbc", "houses", name), "rb").read())
        h = next(i for i in range(17, 22) if i not in self.chans)
        self.chans[h] = [name, 0]
        self.opened.append(name)
        c.a = h

    def osargs(self, c):
        if c.a == 1:
            self.chans[c.y][1] = int.from_bytes(bytes(c.m[c.x:c.x + 4]), "little")

    def osbget(self, c):
        name, ptr = self.chans[c.y]
        c.a, c.c = self.files[name][ptr], 0
        self.chans[c.y][1] = ptr + 1

    def osbput(self, c):
        name, ptr = self.chans[c.y]
        self.files[name][ptr] = c.a
        self.chans[c.y][1] = ptr + 1

    def osfile(self, c):
        m = c.m
        blk = c.x | (c.y << 8)
        p = m[blk] | (m[blk + 1] << 8)
        name = bytes(m[p:p + 20]).split(b"\r")[0].decode().split(".")[-1]
        if c.a == 0:                                    # save (the preferences: PREFS)
            st = m[blk + 10] | m[blk + 11] << 8
            en = m[blk + 14] | m[blk + 15] << 8
            assert name == "PREFS", name
            self.saved = self.prefs = bytes(m[st:en])
            return
        if c.a == 5:                                    # catalogue entry: 1 = a file, 0 = none
            c.a = 1 if self.here(name) else 0
            return
        assert c.a == 0xFF
        if name == "PREFS":
            addr = m[blk + 2] | (m[blk + 3] << 8)
            m[addr:addr + 8] = self.prefs
            self.loads.append(name)
            return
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
    menu, bar = ta.menu_screen(art, ta.MENU_BBC, 18)
    p1, p2 = ta.help_pages(art)
    res = ta.rez.load()
    sets = ta.about_icons(res)
    about = ta.about_page(res, sets)
    iy, ix = ta.AB_ICROW * 8, ta.AB_ICCOL * 8

    def about_with(s, upto=9, under=None):
        img = about.copy()
        for k in range(9):
            g = sets[s] if k < upto else sets[under]
            y, x = iy + (k // 3) * 32, ix + (k % 3) * 32
            img[y:y + 32, x:x + 32] = g[(k // 3) * 32:(k // 3) * 32 + 32, (k % 3) * 32:(k % 3) * 32 + 32]
        return img

    def with_state(img, on):
        out = img.copy()
        m = ta.text_mask({0: "on", 1: "off", 2: "fx"}[on], ta.SCALE_MENU)
        y, x = bar["tops"][3] + bar["toff"], bar["sx0"] * 8
        out[y:y + m.shape[0], x:x + m.shape[1]] |= m
        return out
    def with_house(img, h=0):
        """title.s DRAWHOUSE: lines 236-244 black, "House: <name>  (disc n)" in white from x 24"""
        out = img.copy()
        out[236:245, :] = 1
        info = json.load(open(os.path.join(B, "bbc", "houses", "houses.json")))
        _, where = ba.disc_layout(info)
        t = ta.text_mask(f"House: {info[h]['name']}  (disc {where[h][0]})")
        out[236:236 + t.shape[0], 24:24 + t.shape[1]][t.astype(bool)] = 0
        return out
    menu = with_house(menu)
    menu_on = menu
    menu = with_state(menu_on, 0)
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
    if sim.loads.count("THELP") != 1:
        print("  help: THELP loads", sim.loads.count("THELP"), "FAIL")
        bad += 1

    # High scores: Up (item 1), RETURN
    base = sim.frame
    sim.script = [(base + 3, {K_UP}), (base + 6, set()), (base + 9, {K_RET}), (base + 12, set())]
    sim.run_to_frame(base + 60)
    scr = sim.screen()
    ink = int(scr.sum())
    print(f"  high scores: screen has {ink} black pixels, read from The House's file: {'HA0' in sim.opened}")
    bad += 0 if ("HA0" in sim.opened and 2000 < ink < 30000) else 1
    base = sim.frame
    sim.script = [(base + 3, {K_ESC}), (base + 6, set())]
    sim.run_to_frame(base + 14)
    bad += check("menu after the table", sim.screen()[90:, :], with_bar(menu, bar, 1)[90:, :])

    # Sound: Down x2 (item 3), RETURN: off; again: on.  PREF_SOUND is where the game reads it
    m = sim.c.m
    assert m[0x0AFC] == 0 and m[0x0AFF] == 0xA5 and list(m[0x0AF8:0x0AFC]) == [0x61, 0x42, 0x49, 0x62], "defaults"
    for n, want in enumerate((2, 1, 0)):
        base = sim.frame
        sim.script = [(base + 3, {K_DOWN}), (base + 6, set()), (base + 9, {K_DOWN}), (base + 12, set()),
                      (base + 15, {K_RET}), (base + 18, set())]
        if n:
            sim.script = [(base + 3, {K_RET}), (base + 6, set())]
        sim.run_to_frame(base + 40)
        bad += check(f"sound item: state {want}", sim.screen()[90:, :],
                     with_bar(with_state(menu_on, want), bar, 3)[90:, :])
        if m[0x0AFC] != want:
            print("  PREF_SOUND", m[0x0AFC], "want", want)
            bad += 1

    # Controls: Down (item 4), RETURN, then A S D F: the keys the game reads
    base = sim.frame
    sim.script = [(base + 3, {K_DOWN}), (base + 6, set()), (base + 9, {K_RET}), (base + 12, set())]
    sim.run_to_frame(base + 30)
    scr = sim.screen()
    print(f"  controls screen: {int(scr.sum())} black pixels")
    bad += 0 if 500 < int(scr.sum()) < 20000 else 1
    base = sim.frame
    sim.script = []
    for i, k in enumerate((0x41, 0x51, 0x32, 0x43)):
        sim.script += [(base + 6 + 12 * i, {k}), (base + 10 + 12 * i, set())]
    sim.run_to_frame(base + 80)
    if list(m[0x0AF8:0x0AFC]) != [0x41, 0x51, 0x32, 0x43] or m[0x0AFF] != 0xA5:
        print("  keys", [hex(x) for x in m[0x0AF8:0x0AFC]], "FAIL")
        bad += 1
    else:
        print("  keys A S D F stored: ok")
    sim.run_to_frame(sim.frame + 20)
    bad += check("menu after Controls, bar on item 4", sim.screen()[90:, :], with_bar(menu, bar, 4)[90:, :])

    sv = sim.saved
    ok = sv is not None and len(sv) == 8 and list(sv[:6]) == [0x41, 0x51, 0x32, 0x43, 0, 0] and sv[7] == 0xA5
    print("  preferences saved (PREFS):", "ok" if ok else f"FAIL {None if sv is None else list(sv)}")
    bad += 0 if ok else 1

    # About Glider: Down (item 5), RETURN
    base = sim.frame
    sim.script = [(base + 3, {K_DOWN}), (base + 6, set()), (base + 9, {K_RET}), (base + 12, set())]
    n = 0
    while c.pc != L["ABOUT"]:
        c.step()
        n += 1
        assert n < 50_000_000, "About not reached"
    f0 = sim.frame                                      # (loading and unpacking: no vsyncs)
    sim.run_to_frame(f0 + 1)
    bad += check("About page (icon set 2)", sim.screen(), about_with(2))
    sim.run_to_frame(f0 + 75 + 2 * 4 + 1)
    bad += check("About: set 1, icons 0-3 drawn", sim.screen(), about_with(1, 4, 2))
    for k, s in ((1, 1), (2, 2), (3, 3), (4, 0)):
        sim.run_to_frame(f0 + 93 * k + 1)
        bad += check(f"About: set {s}", sim.screen(), about_with(s))
    base = sim.frame
    sim.script = [(base + 3, {K_ESC}), (base + 6, set())]
    sim.run_to_frame(base + 14)
    bad += check("menu after About, bar on item 5", sim.screen()[90:, :], with_bar(menu, bar, 5)[90:, :])

    # idle tips
    m = sim.c.m
    ia = lambda n: m[L[n]]
    region = slice(90, 224)                             # (the panel and the box; not the flyers)
    sim.script = []
    passes(1)
    want_at = m[L["IDLEW"]] | m[L["IDLEW"] + 1] << 8      # (the last key-down pass reset it to IDLE_WAIT)
    idle_at = None
    for k in range(ta.IDLE_WAIT + 5):
        passes(1)
        if ia("IDLEON"):
            idle_at = k + 1
            break
    print(f"  idle: tips up after {idle_at} more passes without a key (want {want_at})")
    bad += 0 if idle_at == want_at else 1
    model = ta.IdleModel(art, res, with_bar(menu, bar, 5), bar)
    model.new_mode(ia("DEMOM"))
    count, modes, wrong = 0, [ia("DEMOM")], 0
    if (sim.screen()[region] != model.img[region]).any():
        wrong += 1
    for k in range(3 * ta.IDLE_NEW):
        passes(1)
        count += 1
        if count >= ta.IDLE_NEW:
            count = 0
            model.new_mode(ia("DEMOM"))
            modes.append(ia("DEMOM"))
        if model.mode < 4:
            model.animate()
        if (sim.screen()[region] != model.img[region]).any():
            wrong += 1
            if wrong == 1:
                d = np.argwhere(sim.screen()[region] != model.img[region])
                print(f"    pass {k + 1}, mode {model.mode}, phase {getattr(model, 'phase', '-')}: {len(d)} px, first {d[0]}")
    print(f"  idle: modes {modes}, {3 * ta.IDLE_NEW + 1} passes compared, {wrong} wrong")
    bad += 1 if wrong or not all(1 <= x <= 11 for x in modes) or len(modes) != 4 else 0

    loop_pc = c.pc

    def call(name, a=0):                                # JSR name from a stub at &0900
        m[0x0900:0x0906] = bytes([0x20, L[name] & 0xFF, L[name] >> 8, 0x4C, 0x03, 0x09])
        c.a, c.pc = a, 0x0900
        n = 0
        while c.pc != 0x0903:
            c.step()
            n += 1
            assert n < 5_000_000, name
    for mode in range(1, 12):
        call("NEWMODE", mode)
        model.new_mode(mode)
        bad += check(f"idle tip {mode}", sim.screen()[region], model.img[region])
        if mode < 4:
            wrong = 0
            for _ in range(20):
                call("DOANIM")
                model.animate()
                wrong += int((sim.screen()[region] != model.img[region]).any())
            print(f"    20 DoAnimates: {wrong} wrong")
            bad += 1 if wrong else 0
    c.pc = loop_pc
    # wake: Down - the menu again, the bar still on item 5
    base = sim.frame
    sim.script = [(base + 3, {K_DOWN}), (base + 8, set())]
    sim.run_to_frame(base + 20)
    passes(1)
    bad += check("menu after the tips (Down only woke it), bar on item 5", sim.screen()[90:, :],
                 with_bar(menu, bar, 5)[90:, :])

    # Choose house: Down (item 6), RETURN: the list, the bar on The House; Down x 2, RETURN: Glass House
    info = json.load(open(os.path.join(B, "bbc", "houses", "houses.json")))
    _, where = ba.disc_layout(info)
    base = sim.frame
    sim.script = [(base + 3, {K_DOWN}), (base + 6, set()), (base + 9, {K_RET}), (base + 12, set())]
    sim.run_to_frame(base + 40)
    ch = np.zeros((256, 320), np.uint8)
    t = ta.text_mask("Choose a house", 2)
    ch[8:8 + t.shape[0], 92:92 + t.shape[1]] |= t
    t = ta.text_mask("Up / Down, then RETURN or SPACE.   ESC: back")
    ch[244:244 + t.shape[0], 44:44 + t.shape[1]] |= t
    for i, h in enumerate(info):
        for x, txt in ((32, h["name"]), (232, f"disc {where[i][0]}")):
            t = ta.text_mask(txt)
            ch[43 + 16 * i:43 + 16 * i + t.shape[0], x:x + t.shape[1]] |= t
    bar_ch = ch.copy()
    bar_ch[40:54, :] ^= 1
    bad += check("Choose house: the list, the bar on The House", sim.screen(), bar_ch)
    base = sim.frame
    sim.script = [(base + 3, {K_DOWN}), (base + 6, set()), (base + 9, {K_DOWN}), (base + 12, set()),
                  (base + 15, {K_RET}), (base + 18, set())]
    sim.run_to_frame(base + 50)
    ok = m[0x0AF4] == 2 and m[0x0AF5] == where[2][1] and list(sim.prefs[5:7]) == [2, 0]
    print(f"  Glass House chosen (PREF_HOUSE {m[0x0AF4]}, drives {m[0x0AF5]}, PREFS {list(sim.prefs)}):",
          "ok" if ok else "FAIL")
    bad += 0 if ok else 1
    bad += check("menu: House: Glass House (disc 6)", sim.screen()[90:, :],
                 with_bar(with_house(menu, 2), bar, 6)[90:, :])
    # Start game: Down (item 0 again), RETURN - disc 1 is in: "Please put in disc 6"; disc 6, SPACE: the game
    base = sim.frame
    sim.script = [(base + 3, {K_DOWN}), (base + 6, set()), (base + 9, {K_RET}), (base + 12, set())]
    sim.run_to_frame(base + 40)
    put = ta.text_mask(f"Please put in disc {where[2][0]}")
    ok = int(sim.screen()[100:108, 80:80 + put.shape[1]].sum()) == int(put.sum()) and not sim.cli
    print("  the house is on another disc: 'Please put in disc 6':", "ok" if ok else "FAIL")
    bad += 0 if ok else 1
    sim.disc = where[2][0]
    base = sim.frame
    sim.script = [(base + 3, {K_SPACE})]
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
