#!/usr/bin/env python3
"""C64 overlay assets (source/platform/c64/ovl.s: title, closing animation, game over) -> build/c64/:
  ovl/TMENU, ovl/THELP1-4, ovl/TCLOSE   320 x 200 screens in hires bitmap layout (8,000 bytes: cell row
                                        * 320 + cell column * 8 + line, as the BBC's Mode 4), LZSA2-packed
  ovl/TSPR                              the title's flyers as 8 hardware sprites (plane 0-3, glider 4-7)
  ovl/TCSPR                             the closing animation's twister and tiny glider (the BBC's format)
  title_data.inc, close_data.inc        layout constants (the BBC has its own in build/bbc)
  ovl_data.inc                          ROWLO / ROWHI (the screen at $A000), the GameOver LETTERS
  preview_*.png                         (1 = black)
The pictures and the drawing helpers are title_assets.py's; only the layouts differ: 200 lines instead
of 256, so the help is four pages instead of two, and the C64's keys."""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import lzsa2  # noqa: E402
import make_data as md  # noqa: E402
import render_room as rr  # noqa: E402
import title_assets as ta  # noqa: E402

OUT = os.path.join(md.ROOT, "build", "c64")
OVL = os.path.join(OUT, "ovl")
W, H = 320, 200
SCREEN = 0xA000                      # bitmap A: the overlay's screen (platform/c64/ovl.s)


def to_screen(img):
    assert img.shape == (H, W)
    cells = img.reshape(25, 8, 40, 8).transpose(0, 2, 1, 3)
    raw = np.packbits(cells, axis=3).reshape(-1).tobytes()
    assert len(raw) == 8000
    return raw


def save(name, img):
    open(os.path.join(OVL, name), "wb").write(lzsa2.pack(to_screen(img)))
    from PIL import Image
    Image.fromarray(((1 - img) * 255).astype(np.uint8)).save(os.path.join(OUT, f"preview_{name}.png"))


def centred(img, text, y, scale=1, ink=1, outline=0):
    m = ta.text_mask(text, scale)
    ta.put(img, m, (W - m.shape[1]) // 2, y, ink, outline)


# ------------------------------------------------------------------ menu
MENU_Y0 = 121                         # crop of PICT 200 (the BBC: 86): the floor stays at the bottom
FLY_Y = (52, 58)
PANEL_Y = 78


MENU_C64 = ta.MENU + ["About Glider"]


def backdrop(art):
    return art[200][MENU_Y0:MENU_Y0 + H, ta.X0:ta.X0 + W].astype(np.uint8).copy()


def menu_screen(art):
    img = backdrop(art)
    centred(img, "GLIDER", 4, 4, ink=1, outline=2)
    centred(img, "Commodore 64 port by Rad Restoration (contact@radrestoration.com)", 40, 1, ink=1, outline=1)
    items = [ta.text_mask(t, ta.SCALE_MENU) for t in MENU_C64]
    pitch = 18                                        # (4 items; the BBC's 6 have 18 too)
    tw = max(m.shape[1] for m in items)
    inner_w = ((tw + 24 + 7) // 8) * 8
    px0 = max(((W - inner_w) // 16) * 8, 8)
    pw = inner_w + 16
    ph = 12 + pitch * len(MENU_C64)
    pl = px0 - 8 + 4
    ta.frame(img, pl, PANEL_Y, pl + pw, PANEL_Y + ph)
    tops = []
    for i, m in enumerate(items):
        y = PANEL_Y + 8 + i * pitch
        ta.put(img, m, px0 + 8, y + 1, 1)
        tops.append(y)
    img[169:, :] = 1                                  # a black band for the hints (the floor's pattern
    centred(img, "CRSR / joystick, then RETURN", 174, 1, ink=0)   # makes text unreadable)
    centred(img, "or SPACE", 186, 1, ink=0)
    assert PANEL_Y + ph <= 169
    return img, dict(bx0=px0 // 8, bx1=(px0 + inner_w) // 8 - 1, tops=tops, h=pitch,
                     panel=(pl // 8, PANEL_Y, (pl + pw + 7) // 8 - pl // 8, ph))


# ------------------------------------------------------------------ About (two pages: 200 lines; user 2026-12-01)
# Page 1: PICT 229 split and stacked as on the BBC (tools/title_assets.py about_page); page 2: the icon grid with
# its slideshow (ovl.s, title_idle.s ABSHOW) and PICT 228, the Mac's 15 px apart.
AB_ICROW, AB_ICCOL = 6, 3             # the icon grid: cell row (line 48), byte column
ABOUT_ICONS = 0x8E00                  # the icons unpack here ($8E00-$9FFF: free in the overlay, below bitmap A)


def about_pages(res, sets):
    p229 = ta.pict2.to_1bit(ta.pict2.decode(res["PICT"][229]))
    p228 = ta.pict2.to_1bit(ta.pict2.decode(res["PICT"][228]))
    assert not (1 - p229[:, 186]).any()
    p1 = np.zeros((H, W), np.uint8)
    ta.frame(p1, 0, 0, W, H, 2)
    top = (188 - 126) // 2
    for n, part in enumerate((p229[:, :186], p229[:, 186:])):
        x = (W - part.shape[1]) // 2
        p1[top + 63 * n:top + 63 * (n + 1), x:x + part.shape[1]] = part
    centred(p1, "SPACE: next page     RUN/STOP: menu", 188, 1)
    p2 = np.zeros((H, W), np.uint8)
    ta.frame(p2, 0, 0, W, H, 2)
    y, x = AB_ICROW * 8, AB_ICCOL * 8
    p2[y:y + 96, x:x + 96] = sets[ta.AB_SET0]
    p2[y:y + 97, x + 96 + ta.AB_GAP:x + 96 + ta.AB_GAP + 167] = p228
    centred(p2, "SPACE: back to the menu", 188, 1)
    return p1, p2


# ------------------------------------------------------------------ idle tips (as the BBC's: title_assets.py)
IDLEDATA = ABOUT_ICONS                # the pictures and tips (TIDLE) unpack here too: About reloads them
PANELBUF = 0x5800                     # the picture under the menu panel (TPANEL), after TSPR at CSBUF
IDLE_C64 = dict(bx=56, by=PANEL_Y + 2, wait=300, new=159,     # 30 passes a second: 10 s; the Mac's 159 DoIdles
                tips={4: ["Steer with Z / X or a joystick", "in port 2.  RETURN: battery",
                          "boost.  SPACE or fire: band.", "V: how the camera follows."],
                      5: ["P will PAUSE the game when", "you're playing.  Press Q while",
                          "paused to end the game, or", "P again to Continue."],
                      8: ["Sound effects: the Mac's own", "sounds, played on the", "SID chip.", ""]},
                base="IDLEDATA", inline=False)


# ------------------------------------------------------------------ help
def page(art, title, lines, rows, foot, pitch=None):
    """lines: [(y, key text or None, text)]; rows: [(y, rect, [text, ...])]"""
    img = np.zeros((H, W), np.uint8)
    ta.frame(img, 0, 0, W, H, 2)
    centred(img, title, 6, 2)
    img[24:26, 12:W - 12] = 1
    for y, k, t in lines:
        if k:
            ta.put(img, ta.text_mask(k), 14, y)
        ta.put(img, ta.text_mask(t), 14 if not k else 100, y)
    for y, rect, texts in rows:
        l, t, r, b = rect
        assert y + (b - t) <= 186, (title, y, rect)
        ta.icon(img, art, rect, 14 + (56 - (r - l)) // 2 if r - l <= 56 else 14, y + max(0, (22 - (b - t)) // 2))
        for i, tx in enumerate(texts):
            ta.put(img, ta.text_mask(tx), 76, y + 3 + i * 11)
    centred(img, foot, 188, 1)
    return img


def help_pages(art):
    S = rr.SRC
    nxt, last = "SPACE: next page     RUN/STOP: menu", "SPACE: back to the menu"
    p1 = page(art, "How to play", [
        (32, "Z / X", "steer left / right"),
        (42, "or joystick 2", "left / right"),
        (52, "RETURN", "battery boost (uses energy)"),
        (62, "SPACE or fire", "fire a rubber band"),
        (72, "P", "pause;  Q while paused: quit"),
        (92, None, "Fly out of each room by its open left or"),
        (102, None, "right side, or take the stairs and ducts."),
        (122, None, "Fans turn you round.  Furniture and the"),
        (132, None, "floor crash you."),
    ], [], nxt)
    p2 = page(art, "Collect", [], [
        (32, S[16], ["Clock - bonus points"]),
        (70, S[17], ["Folded paper - an extra glider"]),
        (106, S[20], ["Battery - energy for RETURN boosts"]),
        (146, S[21], ["Rubber bands - ammunition for SPACE"]),
    ], nxt)
    p3 = page(art, "Hazards and helps", [], [
        (34, S[8], ["Floor vents and steam lift you"]),
        (64, S[9], ["Ceiling blowers push you down"]),
        (94, S[11], ["Candles burn you if you go too close"]),
        (130, S[25], ["Outlets zap you"]),
    ], nxt)
    p4 = page(art, "More hazards", [], [
        (34, S[18], ["Grease makes you slide"]),
        (76, (192, 0, 208, 13), ["Drips, toast, balls and fish crash you"]),
        (114, (112, 229, 144, 261), ["Balloons, copters and darts crash you:", "shoot them with rubber bands!"]),
    ], last)
    return [p1, p2, p3, p4]


# ------------------------------------------------------------------ closing animation
CY0 = 70                              # the crop of PICT 130 (the BBC: 62)
CAP_Y = 142


def close_screen(art):
    img = art[130][CY0:CY0 + H, ta.CX0:ta.CX0 + W].astype(np.uint8).copy()
    img[CAP_Y - 6:, :] = 1
    for i, line in enumerate(ta.CAPTION):
        centred(img, line, CAP_Y + 4 + i * 17, 2, ink=0)
    return img


def main():
    os.makedirs(OVL, exist_ok=True)
    art = rr.load_art()
    menu, bar = menu_screen(art)
    save("TMENU", menu)
    res = ta.rez.load()
    sets = ta.about_icons(res)
    a1, a2 = about_pages(res, sets)
    save("TABOUT1", a1)
    save("TABOUT2", a2)
    open(os.path.join(OVL, "TABICN"), "wb").write(lzsa2.pack(ta.icons_blob(sets)))
    idle, idle_L = ta.idle_data(art, res, 0, IDLE_C64)
    assert IDLEDATA + len(idle) <= 0xA000
    open(os.path.join(OVL, "TIDLE"), "wb").write(lzsa2.pack(idle))
    pb = ta.panel_back(backdrop(art), bar)
    assert PANELBUF + len(pb) <= 0x6200
    open(os.path.join(OVL, "TPANEL"), "wb").write(lzsa2.pack(pb))
    sheet = []                                        # previews: each tip on the menu (enemies: 1st frame)
    for mode in range(1, 12):
        model = ta.IdleModel(art, res, menu.copy(), bar, IDLE_C64, backdrop(art))
        model.new_mode(mode)
        if mode < 4:
            model.animate()
        sheet.append(model.img)
    rows = [np.hstack(sheet[i:i + 4] + [np.zeros_like(menu)] * (4 - len(sheet[i:i + 4]))) for i in (0, 4, 8)]
    from PIL import Image
    Image.fromarray(((1 - np.vstack(rows)) * 255).astype(np.uint8)).save(os.path.join(OUT, "preview_TIDLE.png"))
    c0, y0, wb, h = bar["panel"]
    pages = help_pages(art)
    for i, p in enumerate(pages, 1):
        save(f"THELP{i}", p)
    save("TCLOSE", close_screen(art))

    # flying sprites: on the C64 hardware sprites (ovl.s SPRINIT), 8 x 64 bytes: 0-3 the paper plane (on top:
    # lower numbers win), 4-7 the glider; each black left / right, white left / right (the pixels inside the
    # mask: black where the sheet is, white elsewhere - as the game's glider)
    import c64_assets as ca
    sheet, masks = art[128], art[129]
    blob, consts = bytearray(), []
    for rect in ((0, 318, 35, 333), md.GLIDE[0]):
        l, t, r, b = rect
        m, d = masks[t:b, l:r].astype(bool), sheet[t:b, l:r].astype(bool)
        for layer in (m & d, m & ~d):
            bits = np.zeros((b - t, 48), np.uint8)
            bits[:, :r - l] = layer
            blob += b"".join(ca.sprite_pair(bits))
    consts = [(0, b - t, 0) for (l, t, r, b) in (md.GLIDE[0], (0, 318, 35, 333))]
    assert len(blob) == 512
    open(os.path.join(OVL, "TSPR"), "wb").write(bytes(blob))
    L = ["; generated by tools/c64_ovl_assets.py - do not edit",
         f"MENU_N = {len(MENU_C64)}",
         f"MENU_BX0 = {bar['bx0']}",
         f"MENU_BX1 = {bar['bx1']}",
         f"MENU_H = {bar['h']}",
         f"HELP_N = {len(pages)}",
         ".macro MENUTOPS",
         "MENU_TOPS:      .byte " + ",".join(str(t) for t in bar["tops"]),
         ".endmacro",
         f"ABOUT_ICONS = ${ABOUT_ICONS:04X}            ; the About page's icons (4 sets x 9 x 128 bytes) unpack here",
         f"ABOUT_ICROW = {AB_ICROW}",
         f"ABOUT_ICCOL = {AB_ICCOL}",
         f"ABOUT_SET0 = {ta.AB_SET0}",
         f"IDLEDATA = ${IDLEDATA:04X}               ; TIDLE unpacks here",
         f"IDLE_PANEL = ${PANELBUF:04X}             ; TPANEL: the picture under the menu panel, rows of bytes",
         f"IDLE_PC = {c0}", f"IDLE_PY = {y0}", f"IDLE_PW = {wb}", f"IDLE_PH = {h}"]
    L += [l for l in idle_L if not l.startswith(("IDLE_EC", "IDLE_EW", "IDLE_EH", "IDLE_EV", "IDLE_F", "IDLE_O",
                                                 "IDLE_T", ";"))]
    L += [".macro IDLETABLES"] + [l for l in idle_L if l.startswith(("IDLE_EC", "IDLE_EW", "IDLE_EH", "IDLE_EV",
                                                                     "IDLE_F", "IDLE_O", "IDLE_T"))] + [".endmacro"]
    for n, (wb, h, off) in enumerate(consts):
        L += [f"SPR{n}_H = {h}", f"SPR{n}_Y = {FLY_Y[n]}"]
    open(os.path.join(OUT, "title_data.inc"), "w").write("\n".join(L) + "\n")

    # closing sprites (as the BBC's TCSPR), constants for gover.s at this crop
    cblob = bytearray()
    for r in ta.TWISTERS:
        wb, h, m, d = ta.unshifted(art, r)
        cblob += m + d
    tw = (wb, h)
    wb, h, m, d = ta.unshifted(art, ta.TINY)
    off = len(cblob)
    cblob += m + d
    open(os.path.join(OVL, "TCSPR"), "wb").write(bytes(cblob))
    L = ["; generated by tools/c64_ovl_assets.py - do not edit",
         f"CL_TW_W = {tw[0]}", f"CL_TW_H = {tw[1]}", f"CL_GL_W = {wb}", f"CL_GL_H = {h}", f"CL_GL_OFF = {off}",
         f"CL_TW_X = {230 - ta.CX0}", f"CL_TW_Y = {138 - CY0}", f"CL_GL_X = {420 - ta.CX0}", f"CL_GL_Y = {90 - CY0}",
         f"CL_BOLT_Y = {140 - CY0}", f"CL_BOLT_X = {200 - ta.CX0}",
         f"TCSPR_LEN = {len(cblob)}", f"TSPR_LEN = {len(blob)}"]
    open(os.path.join(OUT, "close_data.inc"), "w").write("\n".join(L) + "\n")

    # screen rows, the GameOver letters (G-PlaySetUp.p 279: G a m e O v r, 34 x 45 from the player sheet)
    sheet = art[128]
    let = []
    for t in (33, 77, 121, 165, 209, 253, 297):
        for y in range(t, t + 45):
            row = list(sheet[y, 375:409].astype(int)) + [0] * 6
            let += [int("".join(map(str, row[i * 8:i * 8 + 8])), 2) for i in range(5)]

    def table(name, vals):
        out = [f"{name}:"]
        for i in range(0, len(vals), 16):
            out.append("        .byte " + ",".join(f"${v:02X}" for v in vals[i:i + 16]))
        return out
    L = ["; generated by tools/c64_ovl_assets.py - do not edit"]
    L += table("ROWLO", [(SCREEN + r * 320) & 0xFF for r in range(25)])
    L += table("ROWHI", [(SCREEN + r * 320) >> 8 for r in range(25)])
    L += table("LETTERS", let)
    open(os.path.join(OUT, "ovl_data.inc"), "w").write("\n".join(L) + "\n")
    sizes = {n: os.path.getsize(os.path.join(OVL, n)) for n in sorted(os.listdir(OVL))}
    print("c64 overlay assets:", sizes)


if __name__ == "__main__":
    main()
