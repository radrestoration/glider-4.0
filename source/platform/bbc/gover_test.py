#!/usr/bin/env python3
"""Headless test of the game-over overlay (gover.s) and the hand-over to the title program:
runs the game's GAMEEND with a score that makes the high-score table, types a name,
and checks that
  - GOVER is loaded and run (letters, name entry, the table),
  - the new entry is written to the house's scores (its first file, HA0: score, rooms passed, name, room name) at the right rank,
  - the vsync event is switched off and the old event vector restored (the title program
    loads over the game, which holds the handler),
  - it ends in OSCLI "RUN TITLE".
The Master of sim_test.py is used with a 50 Hz tick driver (TICKS += 1 every 40,000 cycles:
the real one is the vsync event) and scripted keys / OSRDCH.
usage: gover_test.py"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import sim_test as st  # noqa: E402

B = st.B
K_RET = 0x49


class Done(Exception):
    pass


class GMaster(st.Master):
    def __init__(self):
        super().__init__()
        self.typed = list(b"Zed") + [13]
        self.saved = None
        self.cli = []
        self.osbytes = []
        self.t = 0
        t = self.c.traps
        t[0xFFE0] = self.osrdch

    def osrdch(self, c):
        c.a = self.typed.pop(0)
        c.c = 0

    def osbyte(self, c):
        self.osbytes.append((c.a, c.x))
        super().osbyte(c)

    def oscli(self, c):
        p = c.x | (c.y << 8)
        cmd = bytes(c.m[p:p + 40]).split(b"\r")[0].decode()
        if cmd.startswith("SRLOAD"):                    # a background into bank 7 (the room build)
            return super().oscli(c)
        self.cli.append(cmd)
        raise Done

    def osfile(self, c):
        blk = c.x | (c.y << 8)
        m = c.m
        p = m[blk] | (m[blk + 1] << 8)
        name = bytes(m[p:p + 20]).split(b"\r")[0].decode()
        if c.a == 0x00:                                  # save: start, end = blk+10 / blk+14
            s = m[blk + 10] | m[blk + 11] << 8
            e = m[blk + 14] | m[blk + 15] << 8
            self.saved = (name, bytes(m[s:e]))
            self.loads.append("save " + name)
            return
        short = name.split(".")[-1]
        if short in ("TCLOSE", "TCSPR"):                 # the closing animation's files
            d = open(os.path.join(B, "bbc", short), "rb").read()
            addr = 0x5800 - len(d) if m[blk + 6] else m[blk + 2] | m[blk + 3] << 8
            m[addr:addr + len(d)] = d
            self.loads.append(short)
            return
        super().osfile(c)


def closing_test():
    """ClosingAnimation (ROOM = 0): the picture, then frame by frame the twister and the tiny
    glider against a model (the Mac's moves), bolts skipped; ends with the game-over screen"""
    sys.path.insert(0, os.path.join(st.ROOT, "tools"))
    import numpy as np
    import title_assets as ta
    import render_room as rr
    art = rr.load_art()
    sheet, masks = art[128], art[129]
    clean = ta.close_screen(art)
    sim = GMaster()
    L, c, m = sim.L, sim.c, sim.c.m
    c.pc = 0x0E00
    sim.run_until(L["LOOP"])
    m[L["ROOM"]] = 0
    ticks = L["TICKS"]
    orig = c.step
    last = [c.cycles]
    seen = {}

    def screen():
        raw = np.frombuffer(bytes(m[0x5800:0x8000]), np.uint8).reshape(32, 40, 8)
        return np.unpackbits(raw[..., None], axis=3).transpose(0, 2, 1, 3).reshape(256, 320)

    def model(i):
        img = clean.copy()
        tw = (i & 3) or 1
        twx = 60 - i // 4
        for rect, x, y in ((ta.TWISTERS[tw], twx, 76), (ta.TINY, 250 - 2 * i, 28 - (i + 1) // 2)):
            l, t, r, b = rect
            for yy in range(b - t):
                for xx in range(r - l):
                    if masks[t + yy, l + xx] and 0 <= x + xx < 320 and 0 <= y + yy < 256:
                        img[y + yy, x + xx] = sheet[t + yy, l + xx]
        return img

    def step():
        if c.pc == L["CLDRAWN"]:
            i = m[L["CL_I"]]
            seen.setdefault("max", 0)
            seen["max"] = max(seen["max"], i)
            if i in (1, 2, 3, 4, 5, 9, 30, 31, 60, 100, 140, 199) and i not in seen:
                seen[i] = (bool(m[L["BOLTON"]]), screen() if not m[L["BOLTON"]] else None, model(i))
        orig()
        if c.cycles - last[0] >= 40000:
            last[0] = c.cycles
            m[ticks] = (m[ticks] + 1) & 0xFF
            sim.t += 1
            # RETURN is first pressed after the animation has run its course (letting go first)
            sim.keys = {K_RET} if sim.t > 1500 and (sim.t // 8) % 3 == 0 else set()
        if sim.t > 4000:
            raise RuntimeError("runaway in the closing animation")
    c.step = step
    c.pc = L["GAMEEND"]
    c.sp = 0xFF
    bad = 0
    try:
        while True:
            c.step()
    except Done:
        pass
    print(f"closing + game over ran {sim.t / 50:.1f} s; loaded {sim.loads}")
    ok = "TCLOSE" in sim.loads and "TCSPR" in sim.loads and sim.cli == ["RUN TITLE"]
    print("  files and chain:", "ok" if ok else f"FAIL {sim.cli}")
    bad += not ok
    print(f"  frames run: {seen.pop('max', 0)}")
    for i in sorted(seen):
        bolt, got, want = seen[i]
        if bolt:
            print(f"  frame {i}: a bolt (skipped)")
            continue
        d = got != want
        if d.any():
            ys, xs = np.nonzero(d)
            print(f"  frame {i}: FAIL {d.sum()} px, first at ({xs[0]},{ys[0]})")
            from PIL import Image
            Image.fromarray(np.hstack([got, want, d.astype(np.uint8)]) * 255).save(
                os.path.join(B, "bbc", "closing_fail.png"))
            bad += 1
        else:
            print(f"  frame {i}: ok")
    print("closing test:", "PASS" if not bad else f"FAIL ({bad})")
    return bad


def main():
    sim = GMaster()
    L, c, m = sim.L, sim.c, sim.c.m
    c.pc = 0x0E00
    sim.run_until(L["LOOP"])
    m[L["ROOM"]] = 3
    m[L["SUPP"]], m[L["SUPP"] + 1], m[L["SUPP"] + 2] = 5000 & 255, 5000 >> 8, 0     # makes the table
    m[L["PASSED"]], m[L["PASSED"] + 1] = 3, 0
    sim.call(L["BUILDROOM"])                               # (the room's name is in RECORD)
    before = (m[0x220], m[0x221])
    m[0x220], m[0x221] = 0x34, 0x12                        # "the game's EVT"
    m[L["OLDEVNT"]], m[L["OLDEVNT"] + 1] = before          # what START saved
    m[0x220], m[0x221] = 0x00, 0x0E                        # the handler START installed
    ticks = L["TICKS"]
    orig = c.step
    last = [c.cycles]

    def step():
        orig()
        if c.cycles - last[0] >= 40000:                    # one vsync
            last[0] = c.cycles
            m[ticks] = (m[ticks] + 1) & 0xFF
            sim.t += 1
            sim.keys = {K_RET} if (sim.t // 8) % 3 == 0 else set()
        if sim.t > 4000:
            raise RuntimeError("runaway in the game-over overlay")
    c.step = step
    c.pc = L["GAMEEND"]
    c.sp = 0xFF
    bad = 0
    try:
        while True:
            c.step()
    except Done:
        pass
    print(f"game over ran {sim.t / 50:.1f} s; OS calls: {sim.cli}")
    ok = sim.cli == ["RUN TITLE"]
    print("  chain to the title:", "ok" if ok else "FAIL")
    bad += not ok
    ev = [x for a, x in sim.osbytes if a == 13]
    ok = ev == [4]
    print("  vsync event disabled (OSBYTE 13, 4):", "ok" if ok else f"FAIL {ev}")
    bad += not ok
    ok = (m[0x220], m[0x221]) == before
    print("  event vector restored:", "ok" if ok else "FAIL")
    bad += not ok
    # the fault catcher (far7.s CHAIN7): BRKV -> gover.s CATCHS while the title runs; a BRK shows its error
    brkv = m[0x202] | m[0x203] << 8
    ok = brkv == L["CATCHS"]
    print("  BRKV on the fault catcher:", "ok" if ok else f"FAIL ${brkv:04X}")
    bad += not ok
    out = []
    c.traps[0xFFEE] = lambda c: out.append(c.a)
    m[0x100:0x10C] = b"\x00\xD6Not found\x00"
    m[0xFD], m[0xFE] = 0x01, 0x01
    c.step = orig
    c.pc = brkv
    for _ in range(100000):
        c.step()
        if c.pc == L["CHALT"]:
            break
    text = bytes(b for b in out if b >= 32).decode()
    ok = c.pc == L["CHALT"] and text == "Glider: error &D6 at &0100Not foundPlease note this down for the port."
    print("  a BRK on the catcher:", "ok" if ok else f"FAIL {text!r} at ${c.pc:04X}")
    bad += not ok
    orig_tab = open(os.path.join(B, "bbc", "houses", "HA0"), "rb").read()[:1120]
    ok = sim.opened.count("HA0") >= 2 and "HA0" in sim.files and bytes(sim.files["HA0"][:1120]) != orig_tab
    print("  the scores written back to The House's file (HA0, its first 1120 bytes):", "ok" if ok else
          f"FAIL {sim.opened}")
    bad += not ok
    if "HA0" in sim.files:
        tab = bytes(sim.files["HA0"][:1120])
        rows = []
        for i in range(20):
            e = tab[i * 56:(i + 1) * 56]
            score = int.from_bytes(e[0:4], "little")
            level = e[4] | e[5] << 8
            name = e[7:7 + e[6]].decode()
            room = e[32:32 + e[31]].decode()
            rows.append((score, level, name, room))
        mine = [(i, r) for i, r in enumerate(rows) if r[2] == "Zed"]
        ok = len(mine) == 1 and mine[0][1] == (5000, 3, "Zed", "Under Me!")
        print("  new entry:", mine, "ok" if ok else "FAIL")
        bad += not ok
        scores = [r[0] for r in rows]
        ok = scores == sorted(scores, reverse=True)
        print("  table still sorted:", "ok" if ok else "FAIL")
        bad += not ok
    print("game-over test:", "PASS" if not bad else f"FAIL ({bad})")
    return bad + closing_test()


if __name__ == "__main__":
    sys.exit(1 if main() else 0)
