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


def menu_screen(art):
    img = art[200][MENU_Y0:MENU_Y0 + H, ta.X0:ta.X0 + W].astype(np.uint8).copy()
    centred(img, "GLIDER", 4, 4, ink=1, outline=2)
    centred(img, "Commodore 64 port by Rad Restoration (contact@radrestoration.com)", 40, 1, ink=1, outline=1)
    items = [ta.text_mask(t, ta.SCALE_MENU) for t in ta.MENU]
    pitch = 24
    tw = max(m.shape[1] for m in items)
    inner_w = ((tw + 24 + 7) // 8) * 8
    px0 = max(((W - inner_w) // 16) * 8, 8)
    pw = inner_w + 16
    ph = 12 + pitch * len(ta.MENU)
    ta.frame(img, px0 - 8 + 4, PANEL_Y, px0 - 8 + 4 + pw, PANEL_Y + ph)
    tops = []
    for i, m in enumerate(items):
        y = PANEL_Y + 8 + i * pitch
        ta.put(img, m, px0 + 8, y + 3, 1)
        tops.append(y)
    img[169:, :] = 1                                  # a black band for the hints (the floor's pattern
    centred(img, "CRSR / joystick, then RETURN", 174, 1, ink=0)   # makes text unreadable)
    centred(img, "or SPACE", 186, 1, ink=0)
    return img, dict(bx0=px0 // 8, bx1=(px0 + inner_w) // 8 - 1, tops=tops, h=pitch - 2)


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
        (62, "SPACE", "fire a rubber band"),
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
         f"MENU_N = {len(ta.MENU)}",
         f"MENU_BX0 = {bar['bx0']}",
         f"MENU_BX1 = {bar['bx1']}",
         f"MENU_H = {bar['h']}",
         f"HELP_N = {len(pages)}",
         ".macro MENUTOPS",
         "MENU_TOPS:      .byte " + ",".join(str(t) for t in bar["tops"]),
         ".endmacro"]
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
