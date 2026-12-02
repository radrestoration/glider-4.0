#!/usr/bin/env python3
"""Package the BBC Master build as double-sided DFS .dsd discs (SHIFT+BREAK boots any of them).
Every disc (user 2026-12-01: "Program on every disc"): side 0 !BOOT (EXEC, boot option 3), TITLE (menu, Choose
house; chains the game), GAME, TMENU / THELP / TABOUT / TSPR (the title's), BOOTI, SPR6 (+ SND6), B5, DEC7, FAR7,
BURN, SND, TCLOSE / TCSPR / GOVER (game over), PREFS (the title's preferences), B0-B9 (backgrounds), then house
files on both sides as tools/bbc_assets.py disc_layout puts them (the title's house list was made from the same):
H<chain letter><file>, one per house file (the chain's high scores in its file 0).
Writes <out>.dsd (disc 1: The House) and <out>-2.dsd .. -<n>.dsd.
A .dsd interleaves the sides track by track: side 0 track t at (2t) * 2560, side 2
track t at (2t+1) * 2560 (b-em src/sdf-acc.c, SDF_SIDES_INTERLEAVED).
Uses the .ssd writer from the PETSCII Robots BBC port in place (GPL, not copied)."""
import os
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
sys.path.insert(0, os.path.expanduser(os.environ.get("SIM6502_DIR", "~/retro/ports/petscii-robots-bbc/tools")))
from make_bbc_ssd import build_ssd  # noqa: E402
sys.path.insert(0, os.path.join(ROOT, "tools"))
import bbc_assets as ba  # noqa: E402

TRACK = 10 * 256


def rd(*p):
    return open(os.path.join(ROOT, "build", *p), "rb").read()


def dfs_order(img):
    """Acorn DFS keeps the catalogue in DESCENDING start-sector order and relies on it to find free space for a
    new file; build_ssd writes it ascending.  On the user's Master (2026-11-29) the game's save of SCORES then went
    to sector 2, over !BOOT and TITLE (the disc no longer booted).  Re-sort the entries (names in sector 0,
    addresses in sector 1, 8 bytes each from offset 8)."""
    img = bytearray(img)
    n = img[0x105] // 8
    ents = [(bytes(img[8 + i * 8:16 + i * 8]), bytes(img[0x108 + i * 8:0x110 + i * 8])) for i in range(n)]
    start = lambda e: e[1][7] | (e[1][6] & 3) << 8
    ents.sort(key=start, reverse=True)
    for i, (name, info) in enumerate(ents):
        img[8 + i * 8:16 + i * 8] = name
        img[0x108 + i * 8:0x110 + i * 8] = info
    starts = [start(e) for e in ents]
    assert starts == sorted(starts, reverse=True) and len(set(starts)) == n
    return bytes(img)


def main():
    prog = rd("bbc", "GLIDER")
    assert 0x0E00 + len(prog) <= 0x3000, "GLIDER must stay below &3000"
    # the sideways banks, then the title program (it chains LOAD BOOTI 5610 / RUN GAME)
    boot = b"*SRLOAD SPR6 8000 6\r*SRLOAD B5 A400 5\r*SRLOAD DEC7 BED0 7\r*SRLOAD FAR7 8000 7\r*RUN TITLE\r"
    title = rd("bbc", "TITLE")
    assert 0x0E00 + len(title) <= 0x5600, "TITLE must stay below &5600"
    tcspr = rd("bbc", "TCSPR")
    assert 0x4C10 + len(tcspr) <= 0x5800, "TCSPR: gover.s CSBUF + its length must end by &5800"
    fixed = [("!BOOT", 0, 0, boot), ("TITLE", 0x0E00, 0x0E00, title), ("GAME", 0x0E00, 0x0E00, prog),
             ("TMENU", ba.PACKEND - len(rd("bbc", "TMENU")), 0, rd("bbc", "TMENU")),
             ("THELP", ba.PACKEND - len(rd("bbc", "THELP")), 0, rd("bbc", "THELP")),       # (both pages)
             ("TABOUT", ba.PACKEND - len(rd("bbc", "TABOUT")), 0, rd("bbc", "TABOUT")),
             ("TSPR", 0, 0, rd("bbc", "TSPR")),
             ("SPR6", 0, 0, rd("bbc", "SPR6") + rd("bbc", "SND6")),     # (SND6 follows it: bank 6 &BF50)
             ("B5", 0, 0, rd("bbc", "B5")), ("DEC7", 0, 0, rd("bbc", "DEC7")),
             ("BURN", 0x3000, 0x3000, rd("bbc", "BURN")), ("SND", 0x3000, 0x3000, rd("bbc", "SND")),
             ("FAR7", 0, 0, rd("bbc", "FAR7")), ("BOOTI", 0x5610, 0x5610, rd("bbc", "BOOTI")),
             ("PREFS", 0, 0, bytes(8)),                                 # (no magic: the defaults)
             ("TCLOSE", ba.PACKEND - len(rd("bbc", "TCLOSE")), 0, rd("bbc", "TCLOSE")),
             ("TCSPR", 0, 0, tcspr), ("GOVER", 0x3000, 0x3000, rd("bbc", "GOVER"))]
    for name, _, _, d in fixed:                                         # (the layout reserved this much)
        res = ba.FIXED["GAME" if name == "GAME" else name]
        assert ba.secs(len(d)) <= ba.secs(res), f"{name}: {len(d)} bytes, bbc_assets.FIXED reserves {res}"
    for n in range(10):
        d = rd("bbc", "disc", f"B{n}")
        fixed.append((f"B{n}", ba.BGEND - len(d), 0, d))
    import json                                                         # (the layout the title's house list has)
    discs = json.load(open(os.path.join(ROOT, "build", "bbc", "houses", "layout.json")))["discs"]
    base = sys.argv[1][:-4] if sys.argv[1].endswith(".dsd") else sys.argv[1]
    for i, disc in enumerate(discs):
        sides = {0: list(fixed), 2: []}
        for sd in (0, 2):
            for name in disc["side"][str(sd)]:
                sides[sd].append((name, 0, 0, rd("bbc", "houses", name)))
        for side in sides.values():
            used = sum((len(f[3]) + 255) // 256 for f in side) + 2
            assert used <= 800, f"disc {i + 1}: side full: {used} sectors"
            assert len(side) <= 31, f"disc {i + 1}: side full: {len(side)} files"
        a = dfs_order(build_ssd(sides[0], title=f"GLIDER {i + 1}", boot_option=3))
        b = dfs_order(build_ssd(sides[2], title=f"GLIDER {i + 1}B"))
        out = bytearray()
        for t in range(80):
            out += a[t * TRACK:(t + 1) * TRACK] + b[t * TRACK:(t + 1) * TRACK]
        path = sys.argv[1] if i == 0 else f"{base}-{i + 1}.dsd"
        open(path, "wb").write(out)
        print("wrote %s: side 0 %d files %d KB, side 2 %d files %d KB; houses %s" % (
            path, len(sides[0]), sum(len(f[3]) for f in sides[0]) // 1024,
            len(sides[2]), sum(len(f[3]) for f in sides[2]) // 1024, disc["side"]["0"] + disc["side"]["2"]))


if __name__ == "__main__":
    main()
