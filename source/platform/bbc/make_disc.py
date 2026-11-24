#!/usr/bin/env python3
"""Package the BBC Master build as a double-sided DFS .dsd (SHIFT+BREAK boots).
Side 0: !BOOT (EXEC, boot option 3), TITLE (menu; chains the game), GAME (the main
program), TMENU / THELP1 / THELP2 / TSPR (the title's screens and sprites), BOOTI (start-up code), SPR6, B5 (font + far code), BURN, G00-G19 (rooms,
two per file, with their cycle pictures: tools/bbc_assets.py).
Side 2: BG0-BG9 (backgrounds; the game *SRLOADs :2.BG<n>).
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


def main():
    prog = rd("bbc", "GLIDER")
    assert 0x0E00 + len(prog) <= 0x3000, "GLIDER must stay below &3000"
    # B5 (link.cfg): font at FONTD then the FARCODE, bank 5 from &A400 (platform.inc)
    # the sideways banks, then the title program (it chains LOAD BOOTI 5610 / RUN GAME)
    boot = b"*SRLOAD SPR6 8000 6\r*SRLOAD B5 A400 5\r*SRLOAD DEC7 BED0 7\r*RUN TITLE\r"
    title = rd("bbc", "TITLE")
    assert 0x0E00 + len(title) <= 0x5600, "TITLE must stay below &5600"
    side0 = [("!BOOT", 0, 0, boot), ("TITLE", 0x0E00, 0x0E00, title), ("GAME", 0x0E00, 0x0E00, prog),
             ("TMENU", ba.PACKEND - len(rd("bbc", "TMENU")), 0, rd("bbc", "TMENU")),
             ("THELP1", ba.PACKEND - len(rd("bbc", "THELP1")), 0, rd("bbc", "THELP1")),
             ("THELP2", ba.PACKEND - len(rd("bbc", "THELP2")), 0, rd("bbc", "THELP2")),
             ("TSPR", 0, 0, rd("bbc", "TSPR")),
             ("SPR6", 0, 0, rd("bbc", "SPR6")),
             ("B5", 0, 0, rd("bbc", "B5")), ("DEC7", 0, 0, rd("bbc", "DEC7")),
             ("BURN", 0x3000, 0x3000, rd("bbc", "BURN")), ("BOOTI", 0x5610, 0x5610, rd("bbc", "BOOTI"))]
    side0.append(("SCORES", 0, 0, rd("data", "SCORES")))
    for nm, packed in (("TCLOSE", True), ("TCSPR", False)):      # the closing animation (in GOVER)
        d = rd("bbc", nm)
        side0.append((nm, ba.PACKEND - len(d) if packed else 0, 0, d))
    if os.path.exists(os.path.join(ROOT, "build", "bbc", "GOVER")):
        side0.append(("GOVER", 0x3000, 0x3000, rd("bbc", "GOVER")))
    # house files and backgrounds where tools/bbc_assets.py layout() put them (the
    # program's GDRV / BGDRV tables were made from the same layout)
    where, _ = ba.layout()
    sides = {0: side0, 2: []}
    def packed(name):           # loaded at its own address: it ends at PACKEND
        d = rd("bbc", "disc", name)
        return (name, ba.PACKEND - len(d), 0, d)
    for k, nr in ba.houses():
        d = sides[where[f"G{k}"]]
        d.append((f"H{k}", 0, 0, rd("data", f"H{k}")))
        for g in range((nr + 1) // 2):
            d.append(packed(f"G{k}{g:02d}"))
    for n in range(10):
        sides[where[f"BG{n}"]].append(packed(f"B{n}"))
    side2 = sides[2]
    for side in (side0, side2):
        used = sum((len(f[3]) + 255) // 256 for f in side) + 2
        assert used <= 800, f"side full: {used} sectors"
        assert len(side) <= 31, f"side full: {len(side)} files"
    a = build_ssd(side0, title="GLIDER", boot_option=3)
    b = build_ssd(side2, title="GLIDER 2")
    out = bytearray()
    for t in range(80):
        out += a[t * TRACK:(t + 1) * TRACK] + b[t * TRACK:(t + 1) * TRACK]
    open(sys.argv[1], "wb").write(out)
    print("wrote %s: side 0 %d files %d KB, side 2 %d files %d KB" % (
        sys.argv[1], len(side0), sum(len(f[3]) for f in side0) // 1024,
        len(side2), sum(len(f[3]) for f in side2) // 1024))


if __name__ == "__main__":
    main()
