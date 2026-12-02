#!/usr/bin/env python3
"""Soak test of the BBC game: every room of both houses, random keys, random glider placement,
random bytes in all memory the program does not load (what a real machine has at power-on - the
pickup crash of 2026-11-22 only showed with garbage).  Any BRK / illegal opcode / runaway is
reported with the instructions before it.  The game over path is trapped (the overlay is tested
by gover_test.py); lives are topped up.

usage: soak_test.py [seed] [updates per room (default 120)] [rooms e.g. 1-40 (house file 1) 41-63 (house file 2)]
HOUSE=c: the house (tools/make_data.py CHAINS: 0 The House .. 10 Combo House; rooms counted through its files)"""
import collections
import os
import random
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import sim_test as st  # noqa: E402
import render_room as rr  # noqa: E402
import make_data as md  # noqa: E402

B = st.B
KEYSETS = [set(), {0x61}, {0x42}, {0x49}, {0x62}, {0x61, 0x62}, {0x42, 0x49}, {0x42, 0x62}, {0x61, 0x49}]


def main():
    seed = int(sys.argv[1]) if len(sys.argv) > 1 else 1
    per = int(sys.argv[2]) if len(sys.argv) > 2 else 120
    import json
    chain = int(os.environ.get("HOUSE", "0"))
    info = json.load(open(os.path.join(B, "bbc", "houses", "houses.json")))[chain]
    counts = [open(os.path.join(B, "bbc", "houses", f[0]), "rb").read()[1120 if k == 0 else 0] for k, f in enumerate(info["files"])]
    rooms_all = [(k, r) for k, n in enumerate(counts) for r in range(1, n + 1)]
    rng_arg = sys.argv[3] if len(sys.argv) > 3 else f"1-{len(rooms_all)}"
    a, _, b = rng_arg.partition("-")
    todo = range(int(a), int(b or a) + 1)
    print(f"soak: {info['name']}, rooms {rng_arg} of {len(rooms_all)}")
    random.seed(seed)
    art = rr.load_art()
    st.FADEPAT = md.fade_patterns(art[129])
    sim = st.Master()
    L, c, m = sim.L, sim.c, sim.c.m
    prog = len(open(os.path.join(B, "bbc", "GLIDER"), "rb").read())
    spr6 = len(open(os.path.join(B, "bbc", "SPR6"), "rb").read())
    b5 = len(open(os.path.join(B, "bbc", "B5"), "rb").read())
    for a_ in range(0x0900, 0x0B00):
        m[a_] = random.randrange(256)
    for a_ in range(0x0E00 + prog, 0x3000):
        m[a_] = random.randrange(256)
    m[0x0AF4], m[0x0AF5] = chain, 0                    # PREF_HOUSE (the title sets it; the drive: any here)
    rnd = lambda n, lo, hi: [sim.banks[n].__setitem__(k, random.randrange(256)) for k in range(lo, hi)]
    rnd(4, 0, 0x4000)
    rnd(5, 0, 0x2400)
    rnd(5, 0x2400 + b5, 0x4000)
    snd6 = len(open(os.path.join(B, "bbc", "SND6"), "rb").read())
    far7 = len(open(os.path.join(B, "bbc", "FAR7"), "rb").read())
    rnd(6, spr6 + snd6, 0x4000)
    rnd(7, far7, 0x3ED0)
    hist = collections.deque(maxlen=50)
    orig = c.step

    def step():
        hist.append((c.pc, c.a, c.x, c.y, c.sp))
        orig()
    c.step = step
    syms = {}
    for line in open(os.path.join(B, "bbc", "glider.dbg")):
        mo = re.match(r'sym\s.*name="(\w+)".*val=0x([0-9A-F]+)', line)
        if mo:
            syms[int(mo.group(2), 16)] = mo.group(1)

    def near(addr):
        best = max((k for k in syms if k <= addr), default=None)
        return "%s+%d" % (syms[best], addr - best) if best is not None and addr - best < 800 else ""

    bad = 0
    try:
        c.pc = 0x0E00
        sim.run_until(L["LOOP"])
    except Exception as e:
        print("start-up failed:", e)
        return 1
    c.traps[L["GAMEEND"]] = lambda cpu: None          # (game over: tested elsewhere)
    house = None
    for n in todo:
        h, room = rooms_all[n - 1]
        if h != house:
            m[L["ROOM"]] = 1
            sim.call(L["NEWGAME"])
            c.a = h
            sim.call(L["HAL_LOADHOUSE"])
            house = h
        try:
            m[L["ROOM"]] = room
            sim.call(L["BUILDROOM"])
            m[L["MODE"]] = 0
            nobj = sim.b("NEV")
            for u in range(per):
                if u % 6 == 0:
                    sim.keys = random.choice(KEYSETS)
                if u % 40 == 20:                          # somewhere else in the room, every now and then
                    for name, v in (("GX", random.randrange(0, 460)), ("GY", random.randrange(30, 300))):
                        m[L[name]], m[L[name] + 1] = v & 0xFF, (v >> 8) & 0xFF
                    m[L["MODE"]] = 0
                if u % 30 == 0:
                    m[L["MORTALS"]] = 5
                    m[L["BANDS"]] = 9
                    m[L["ENERGY"]] = 30
                st.frame(sim)
                if sim.b("ROOM") != room or sim.b("HOUSE") != h:   # left through an exit: back in
                    if sim.b("HOUSE") != h:                # (out of the last room into the next house file)
                        c.a = h
                        sim.call(L["HAL_LOADHOUSE"])
                    m[L["ROOM"]] = room
                    sim.call(L["BUILDROOM"])
            print(f"house {h + 1} room {room:2d} ok ({nobj} events, anim {sim.b('AN_N')})", flush=True)
        except Exception as e:
            bad += 1
            print(f"house {h + 1} room {room:2d} FAIL: {e}  pc {c.pc:04X} {near(c.pc)}")
            for pc, a_, x, y, sp in list(hist)[-14:]:
                print("    %04x %-26s A=%02x X=%02x Y=%02x sp=%02x" % (pc, near(pc), a_, x, y, sp))
            # carry on with the next room on a fresh start
            c.sp = 0xFF
            house = None
    print("soak test:", "PASS" if not bad else f"FAIL ({bad} rooms)")
    return bad


if __name__ == "__main__":
    sys.exit(1 if main() else 0)
