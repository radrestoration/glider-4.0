#!/usr/bin/env python3
"""Headless test of the C64 overlay (ovl.s: title, closing animation, game over) in sim_test.py's machine:
  title      the menu screen (TMENU + the highlight bar) and the flying glider / paper plane, pixel-exact;
             CRSR DOWN, SHIFT+CRSR, joystick up / down move the bar; the four help pages (THELP1-4) and
             RUN/STOP; the high-score table (model of DrawHiScores at the C64's 9-line pitch); About: page 1,
             page 2 and the slideshow's sets 1 2 3 0; the idle tips: up after the timer, every pass against
             title_assets.IdleModel for 3 tips, all 11 tips and 3 x 20 DoAnimates called directly, a key wakes
  game over  GAMEEND with a score that makes the table: OVL loaded, the name typed through GETIN
             (SHIFT+Z, e, d, RETURN), SCORES scratched and saved with the new entry at the right rank,
             the table drawn with that row inverted, then back to the title and into a new game
  closing    ROOM = 0: TCLOSE / TCSPR loaded, frames of the twister and the tiny glider against a model
usage: ovl_test.py"""
import importlib.util
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("c64sim", os.path.join(HERE, "sim_test.py"))
st = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(st)
sys.path.insert(0, os.path.join(st.ROOT, "tools"))
import c64_ovl_assets as oa  # noqa: E402
import font  # noqa: E402
import title_assets as ta  # noqa: E402

B = st.B
RET, SPACE, CRSR, LSHIFT, STOP = (0, 1), (7, 4), (0, 7), (1, 7), (7, 7)
ART = st.rr.load_art()
SHEET, MASKS = ART[128], ART[129]
BAD = []


def check(name, got, want):
    d = got != want
    if d.any():
        ys, xs = np.nonzero(d)
        print(f"  {name}: FAIL {d.sum()} px, first at ({xs[0]},{ys[0]})")
        from PIL import Image
        Image.fromarray(np.hstack([got, want, d.astype(np.uint8)]) * 255).save(
            os.path.join(B, "c64", f"ovl_fail_{name.replace(' ', '_')}.png"))
        BAD.append(name)
    else:
        print(f"  {name}: ok")


def ok(name, cond, info=""):
    print(f"  {name}:", "ok" if cond else f"FAIL {info}")
    if not cond:
        BAD.append(name)


def sw(sim, name):
    v = sim.b(name) | (sim.b(name, 1) << 8)
    return v - 0x10000 if v & 0x8000 else v


# ------------------------------------------------------------------ models
MENU, BAR = oa.menu_screen(ART)
HELP = oa.help_pages(ART)
RES = ta.rez.load()
SETS = ta.about_icons(RES)
ABOUT1, ABOUT2 = oa.about_pages(RES, SETS)


def about2(s):
    img = ABOUT2.copy()
    y, x = oa.AB_ICROW * 8, oa.AB_ICCOL * 8
    img[y:y + 96, x:x + 96] = SETS[s]
    return img
FLY = [(st.md.GLIDE[0], oa.FLY_Y[0]), ((0, 318, 35, 333), oa.FLY_Y[1])]


def menu_model(sim, item):
    img = MENU.copy()
    t = BAR["tops"][item]
    img[t:t + BAR["h"], BAR["bx0"] * 8:(BAR["bx1"] + 1) * 8] ^= 1
    for n, (rect, y) in enumerate(FLY):
        x = sim.b("OVL::XL", n) | (sim.b("OVL::XH", n) << 8)
        x = x - 0x10000 if x & 0x8000 else x
        l, t_, r, b = rect
        for yy in range(b - t_):
            for xx in range(r - l):
                if MASKS[t_ + yy, l + xx] and 0 <= x + xx < 320:
                    img[y + yy, x + xx] = SHEET[t_ + yy, l + xx]
    return img


def text(img, x, y, s, xmax=320):
    """OPSTRA: characters while they fit before xmax"""
    for ch in s:
        w = font.width(ch)
        if x + w > xmax:
            return
        strip = np.zeros((8, 320), np.uint8)
        font.draw(strip, x, ch)
        img[y:y + 8][strip == 1] = 1
        x += w


def table_model(tab, rank):
    img = np.zeros((200, 320), np.uint8)
    for x, h in zip((2, 22, 120, 168, 212), ("Rank", "Name", "Room #", "Score", "Room Name")):
        text(img, x, 2, h)
    img[12, :] = 1
    for i in range(20):
        e = tab[i * 56:(i + 1) * 56]
        y = 16 + i * 9
        r = str(i + 1)
        text(img, 16 - font.width(r), y, r)
        text(img, 22, y, e[7:7 + e[6]].decode("latin-1"), 116)
        lv = e[4] | e[5] << 8
        s = "+" if lv == 0 else str(lv)
        text(img, 150 - font.width(s), y, s)
        s = str(int.from_bytes(e[0:3], "little"))
        text(img, 204 - font.width(s), y, s)
        text(img, 212, y, e[32:32 + e[31]].decode("latin-1"))
    if rank < 20:
        y0 = 15 + rank * 9
        img[y0:y0 + 9] ^= 1
    return img


# ------------------------------------------------------------------ driving
def frames(sim, n, keys=(), joy=0):
    """n raster IRQs with these keys down"""
    sim.c.keys, sim.c.joy = set(keys), joy
    for _ in range(n):
        f = sim.b("FRAMES")
        while sim.b("FRAMES") == f:
            sim.tick()
    sim.c.keys, sim.c.joy = set(), 0


def to(sim, label, keys=(), joy=0, limit=200_000_000):
    sim.c.keys, sim.c.joy = set(keys), joy
    sim.run_until(sim.L[label], limit)
    sim.c.keys, sim.c.joy = set(), 0


def run_keys(sim, label, keyfn, limit_frames=6000):
    """run to the label, keys from keyfn(frame number) each frame"""
    target, n, f = sim.L[label], 0, sim.b("FRAMES")
    sim.c.keys = set(keyfn(0))
    while sim.c.pc != target:
        sim.tick()
        if sim.b("FRAMES") != f:
            f = sim.b("FRAMES")
            n += 1
            sim.c.keys = set(keyfn(n))
            if n > limit_frames:
                raise RuntimeError(f"runaway at ${sim.c.pc:04X} going to {label}")
    sim.c.keys = set()
    return n


def enter_gameend(sim):
    """GAMEEND as the game calls it: its rts goes back into the main loop"""
    L = sim.L
    sim.c.sp = 0xFF
    sim.c.push((L["LOOP"] - 1) >> 8)
    sim.c.push((L["LOOP"] - 1) & 0xFF)
    sim.c.pc = L["GAMEEND"]


def press(sim, keys=(), joy=0):
    """one menu iteration with the keys down, one without (an edge)"""
    to(sim, "OVL::LOOP", keys, joy)
    to(sim, "OVL::LOOP")
    to(sim, "OVL::LOOP")


def title_test(sim):
    print("title:")
    sim.c.pc = sim.L["START"]
    to(sim, "OVL::LOOP")
    ok("files", sim.loads[:3] == ["OVL", "TSPR", "TMENU"], sim.loads)
    for _ in range(40):                                   # the flyers come in
        to(sim, "OVL::LOOP")
    check("menu, item 1", sim.displayed(8), menu_model(sim, 0))
    bad = 0
    sim.c.m[sim.L["OVL::IDLEW"]:sim.L["OVL::IDLEW"] + 2] = b"\xff\xff"   # (no idle tips in this check)
    for k in range(900):                                  # every pass for a while: the two cross and overlap
        to(sim, "OVL::LOOP")
        bad += (sim.displayed(8) != menu_model(sim, 0)).any()
    ok("flyers over 900 passes (overlaps too)", bad == 0, f"{bad} passes differ")
    press(sim, [CRSR])
    ok("CRSR DOWN", sim.b("OVL::MSEL") == 1, sim.b("OVL::MSEL"))
    check("menu, item 2", sim.displayed(8), menu_model(sim, 1))
    press(sim, [CRSR, LSHIFT])
    ok("SHIFT + CRSR", sim.b("OVL::MSEL") == 0, sim.b("OVL::MSEL"))
    press(sim, joy=2)
    press(sim, joy=2)
    ok("joystick down x 2", sim.b("OVL::MSEL") == 2, sim.b("OVL::MSEL"))
    press(sim, joy=1)
    ok("joystick up", sim.b("OVL::MSEL") == 1, sim.b("OVL::MSEL"))
    press(sim, joy=2)
    check("menu, item 3", sim.displayed(8), menu_model(sim, 2))
    # how to play: four pages, SPACE on each, back to the menu
    to(sim, "OVL::ANYKEY", [RET])
    for k in range(4):
        if k:
            to(sim, "OVL::ANYKEY")
        frames(sim, 2)
        check(f"help page {k + 1}", sim.displayed(8), HELP[k])
        frames(sim, 3, [SPACE])
    to(sim, "OVL::LOOP")
    ok("back to the menu", sim.b("OVL::MSEL") == 2)
    check("menu after the help", sim.displayed(8), menu_model(sim, 2))
    to(sim, "OVL::LOOP")                                  # (keys up: the menu acts on a key going down)
    to(sim, "OVL::LOOP")
    to(sim, "OVL::ANYKEY", [RET])                         # again: RUN/STOP leaves at page 1
    frames(sim, 3, [STOP])
    to(sim, "OVL::LOOP")
    ok("RUN/STOP", sim.loads.count("THELP2") == 1, sim.loads)
    # high scores
    press(sim, joy=1)
    to(sim, "OVL::ANYKEY", [RET])
    frames(sim, 2)
    tab = open(os.path.join(B, "data", "SCORES"), "rb").read()
    check("high scores", sim.displayed(8), table_model(tab, 99))
    frames(sim, 3, [SPACE])
    to(sim, "OVL::LOOP")
    # About: page 1, SPACE, page 2 with the slideshow, SPACE: the menu
    press(sim, joy=2)
    press(sim, joy=2)
    ok("joystick down x 2: About", sim.b("OVL::MSEL") == 3, sim.b("OVL::MSEL"))
    check("menu, item 4", sim.displayed(8), menu_model(sim, 3))
    to(sim, "OVL::ANYKEY", [RET])
    frames(sim, 2)
    check("About page 1", sim.displayed(8), ABOUT1)
    sim.c.keys = {SPACE}
    for _ in range(3):
        f = sim.b("FRAMES")
        while sim.b("FRAMES") == f:
            sim.tick()
    to(sim, "OVL::ABSHOW", [SPACE])
    check("About page 2", sim.displayed(8), about2(ta.AB_SET0))
    for k, st_ in ((1, 1), (2, 2), (3, 3), (4, 0)):
        frames(sim, 108 if k > 1 else 108 + 3)
        check(f"About: set {st_}", sim.displayed(8), about2(st_))
    frames(sim, 3, [SPACE])
    to(sim, "OVL::LOOP")
    ok("About files", all(n in sim.loads for n in ("TABOUT1", "TABICN", "TABOUT2")), sim.loads)
    ok("back from About", sim.b("OVL::MSEL") == 3)
    check("menu after About", sim.displayed(8), menu_model(sim, 3))
    idle_test(sim)


def idle_test(sim):
    """the Mac's idle tips (title_idle.s) against title_assets.IdleModel"""
    L, m = sim.L, sim.c.m
    region = slice(76, 169)                               # the panel / the box (the flyers end at line 73)
    to(sim, "OVL::LOOP")
    want = m[L["OVL::IDLEW"]] | m[L["OVL::IDLEW"] + 1] << 8
    at = None
    for k in range(want + 5):
        to(sim, "OVL::LOOP")
        if sim.b("OVL::IDLEON"):
            at = k + 1
            break
    ok(f"tips up after {at} passes without a key", at == want, want)
    ok("tips' files", sim.loads[-2:] == ["TIDLE", "TPANEL"], sim.loads[-3:])
    model = ta.IdleModel(ART, RES, menu_model(sim, 3), BAR, oa.IDLE_C64, oa.backdrop(ART))
    model.new_mode(sim.b("OVL::DEMOM"))
    wrong, count, modes = 0, 0, [sim.b("OVL::DEMOM")]
    wrong += (sim.displayed(8)[region] != model.img[region]).any()
    for k in range(3 * oa.IDLE_C64["new"]):
        to(sim, "OVL::LOOP")
        count += 1
        if count >= oa.IDLE_C64["new"]:
            count = 0
            model.new_mode(sim.b("OVL::DEMOM"))
            modes.append(sim.b("OVL::DEMOM"))
        if model.mode < 4:
            model.animate()
        if (sim.displayed(8)[region] != model.img[region]).any():
            wrong += 1
            if wrong == 1:
                d = np.argwhere(sim.displayed(8)[region] != model.img[region])
                print(f"    pass {k + 1}, mode {model.mode}: {len(d)} px, first {d[0]}")
    ok(f"tips {modes}, every pass", wrong == 0 and len(modes) == 4 and all(1 <= x <= 11 for x in modes),
       f"{wrong} wrong")
    for mode in range(1, 12):
        sim.c.a = mode
        sim.call(L["OVL::NEWMODE"])
        model.new_mode(mode)
        check(f"tip {mode}", sim.displayed(8)[region], model.img[region])
        if mode < 4:
            wrong = 0
            for _ in range(20):
                sim.call(L["OVL::DOANIM"])
                model.animate()
                wrong += int((sim.displayed(8)[region] != model.img[region]).any())
            ok("  20 DoAnimates", wrong == 0, f"{wrong} wrong")
    press(sim, [CRSR])                                    # a key: the menu, the bar not moved
    ok("woken, bar not moved", sim.b("OVL::MSEL") == 3 and not sim.b("OVL::IDLEON"), sim.b("OVL::MSEL"))
    to(sim, "OVL::LOOP")
    check("menu after the tips", sim.displayed(8), menu_model(sim, 3))


def gameover_test(sim):
    print("game over:")
    L, m = sim.L, sim.c.m
    press(sim, joy=2)                                     # "Start game" (from About: down wraps round)
    ok("Start game", sim.b("OVL::MSEL") == 0, sim.b("OVL::MSEL"))
    to(sim, "STEP", [RET])
    m[L["ROOM"]] = 3
    m[L["SUPP"]], m[L["SUPP"] + 1], m[L["SUPP"] + 2] = 5000 & 255, 5000 >> 8, 0
    m[L["PASSED"]], m[L["PASSED"] + 1] = 3, 0
    sim.call(L["BUILDROOM"])
    sim.loads.clear()
    sim.typed = [0xDA, 0x45, 0x44, 0x0D]                  # SHIFT+Z, E, D, RETURN (PETSCII)
    enter_gameend(sim)
    run_keys(sim, "OVL::WAITKEY", lambda n: [RET] if (n // 8) % 3 == 0 else [])   # (skips GameOver's waits)
    ok("files", sim.loads == ["OVL", "SCORES"], sim.loads)
    tab = sim.disc.get("SCORES")
    ok("SCORES saved", tab is not None and len(tab) == 1120, tab and len(tab))
    if tab:
        rows = [(int.from_bytes(tab[i * 56:i * 56 + 4], "little"), tab[i * 56 + 4],
                 tab[i * 56 + 7:i * 56 + 7 + tab[i * 56 + 6]].decode(),
                 tab[i * 56 + 32:i * 56 + 32 + tab[i * 56 + 31]].decode()) for i in range(20)]
        mine = [(i, r) for i, r in enumerate(rows) if r[2] == "Zed"]
        ok("new entry", len(mine) == 1 and mine[0][1] == (5000, 3, "Zed", "Under Me!"), mine)
        sc = [r[0] for r in rows]
        ok("still sorted", sc == sorted(sc, reverse=True))
        frames(sim, 2)
        check("table", sim.displayed(8), table_model(tab, mine[0][0] if mine else 99))
        ok("player name kept", bytes(m[0x2A7:0x2A7 + 4]) == b"\x03Zed")
    to(sim, "OVL::LOOP", [RET])
    ok("back to the title", True)
    to(sim, "STEP", [RET])
    ok("a new game", sim.b("ROOM") == 1, sim.b("ROOM"))


def closing_test(sim):
    print("closing animation:")
    L, m = sim.L, sim.c.m
    clean = oa.close_screen(ART)
    m[L["ROOM"]] = 0
    m[L["SUPP"]] = m[L["SUPP"] + 1] = m[L["SUPP"] + 2] = 0
    m[L["ROOMSC"]] = m[L["ROOMSC"] + 1] = m[L["ROOMSC"] + 2] = 0
    sim.loads.clear()
    enter_gameend(sim)
    tw_y, gl_y = 138 - oa.CY0, 90 - oa.CY0

    def model(i):
        img = clean.copy()
        tw = (i & 3) or 1
        for rect, x, y in ((ta.TWISTERS[tw], 60 - i // 4, tw_y), (ta.TINY, 250 - 2 * i, gl_y - (i + 1) // 2)):
            l, t, r, b = rect
            for yy in range(b - t):
                for xx in range(r - l):
                    if MASKS[t + yy, l + xx] and 0 <= x + xx < 320 and 0 <= y + yy < 200:
                        img[y + yy, x + xx] = SHEET[t + yy, l + xx]
        return img
    want_frames = {1, 2, 3, 4, 5, 9, 30, 31, 60, 100, 140, 199}
    seen, top = set(), 0
    while True:
        to(sim, "OVL::CLDRAWN")
        i = sim.b("OVL::CL_I")
        top = max(top, i)
        if i in want_frames and not sim.b("OVL::BOLTON"):
            check(f"frame {i}", sim.displayed(8), model(i))
            seen.add(i)
        if i >= 200:
            break
    ok("files", sim.loads[:3] == ["OVL", "TCSPR", "TCLOSE"], sim.loads)
    ok("frames run", top == 200, top)
    print(f"  frames checked: {sorted(seen)} (others had a bolt)")
    to(sim, "OVL::LOOP", [RET])                           # (score 0: no table) -> the title
    ok("back to the title", True)


def main():
    sim = st.Machine()
    st.FADEPAT = st.md.fade_patterns(ART[129])
    title_test(sim)
    gameover_test(sim)
    closing_test(sim)
    print("overlay test:", "PASS" if not BAD else f"FAIL {BAD}")
    return 1 if BAD else 0


if __name__ == "__main__":
    sys.exit(main())
