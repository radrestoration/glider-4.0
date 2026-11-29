#!/usr/bin/env python3
"""Title program assets (source/platform/bbc/title/title.s) -> build/bbc/:
  TMENU, THELP1, THELP2   the three static screens, 320 x 256, in Mode 4 screen layout
                          (10,240 bytes: cell row * 320 + cell column * 8 + line), LZSA2
                          packed (lzsa2.py; the title unpacks them with the game's decoder)
  TSPR                    the two flying sprites (the Mac's idle screen: the glider and a
                          little paper plane), pre-shifted by 0 and 4 pixels, rows of
                          keep / data bytes (see SPR_* in title_data.inc)
  title_data.inc          layout constants for the 6502 code
  preview_*.png           what the screens look like (1 = black)
The menu backdrop is the Mac's idle picture (PICT 200, 512 x 342), cropped to 320 x 256;
the title, the menu panel and the help pages are drawn here with the game's own font
(tools/font.py), so the 6502 only draws the highlight bar, the sprites and the high
score table."""
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import font  # noqa: E402
import lzsa2  # noqa: E402
import make_data as md  # noqa: E402
import render_room as rr  # noqa: E402

OUT = os.path.join(md.ROOT, "build", "bbc")
X0, Y0 = 192, 86                      # the crop of PICT 200: wall, brick patch, door, floor
W, H = 320, 256

MENU = ["Start game", "High scores", "How to play"]          # (the C64 overlay: tools/c64_ovl_assets.py)
MENU_BBC = MENU + ["Sound", "Controls"]                      # + the Mac's sound settings / customize keys
SCALE_MENU = 2
FLY_Y = (58, 66)                      # glider / paper plane tracks (above the menu panel)


def text_mask(text, scale=1):
    """text -> 0/1 array (ink = 1), proportional font, integer scale"""
    w = max(font.width(text) - 1, 1)
    strip = np.zeros((8, w), np.uint8)
    font.draw(strip, 0, text)
    return np.kron(strip, np.ones((scale, scale), np.uint8))


def dilate(m, r):
    out = m.copy()
    p = np.pad(m, r)
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            out |= p[r + dy:r + dy + m.shape[0], r + dx:r + dx + m.shape[1]]
    return out


def put(img, m, x, y, ink=1, outline=0):
    """m (0/1) at x, y: ink = 1 black / 0 white; outline = radius of an opposite-colour halo"""
    h, w = m.shape
    if outline:
        halo = dilate(m, outline)
        ys, xs = np.nonzero(halo)
        for yy, xx in zip(ys, xs):
            if 0 <= y - outline + yy < img.shape[0] and 0 <= x - outline + xx < img.shape[1]:
                img[y - outline + yy, x - outline + xx] = 1 - ink
    ys, xs = np.nonzero(m)
    for yy, xx in zip(ys, xs):
        if 0 <= y + yy < img.shape[0] and 0 <= x + xx < img.shape[1]:
            img[y + yy, x + xx] = ink


def centred(img, text, y, scale=1, ink=1, outline=0):
    m = text_mask(text, scale)
    put(img, m, (W - m.shape[1]) // 2, y, ink, outline)
    return m.shape[1]


def frame(img, x0, y0, x1, y1, t=2):
    """white box with a black frame (x1, y1 exclusive)"""
    img[y0:y1, x0:x1] = 0
    img[y0:y0 + t, x0:x1] = 1
    img[y1 - t:y1, x0:x1] = 1
    img[y0:y1, x0:x0 + t] = 1
    img[y0:y1, x1 - t:x1] = 1


def to_screen(img):
    """256 x 320 0/1 -> Mode 4 screen layout bytes"""
    cells = img.reshape(32, 8, 40, 8).transpose(0, 2, 1, 3)
    return np.packbits(cells, axis=3).reshape(-1).tobytes()


def save_png(img, name):
    Image.fromarray(((1 - img) * 255).astype(np.uint8)).save(os.path.join(OUT, name))


# ------------------------------------------------------------------ menu screen
def menu_screen(art, items=None, pitch=24):
    img = art[200][Y0:Y0 + H, X0:X0 + W].astype(np.uint8).copy()
    # the floor strip at the bottom is black: white text there
    centred(img, "GLIDER", 8, 4, ink=1, outline=2)
    centred(img, "BBC Master port by Rad Restoration (contact@radrestoration.com)", 46, 1, ink=1, outline=1)
    names = items or MENU
    toff = 3 if pitch >= 24 else 1                      # the 16-line text inside its bar (pitch 18: bar = the pitch)
    items = [text_mask(t, SCALE_MENU) for t in names]
    tw = max(m.shape[1] for m in items)
    inner_w = ((tw + 24 + 7) // 8) * 8                  # highlight bar: whole byte columns
    px0 = ((W - inner_w) // 2 // 8) * 8 - 8 if False else ((W - inner_w) // 16) * 8
    px0 = max(px0, 8)
    pw = inner_w + 16                                     # + 8 px of frame / margin each side
    py0 = 96
    ph = 12 + pitch * len(names)
    frame(img, px0 - 8 + 4, py0, px0 - 8 + 4 + pw, py0 + ph)
    tops = []
    for i, m in enumerate(items):
        y = py0 + 8 + i * pitch
        put(img, m, px0 + 8, y + toff, 1)
        tops.append(y)
    centred(img, "Up / Down, then RETURN", 224, 1, ink=0, outline=1)
    centred(img, "or SPACE", 237, 1, ink=0, outline=1)
    sound_w = text_mask("Sound", SCALE_MENU).shape[1]
    bar = dict(bx0=px0 // 8, bx1=(px0 + inner_w) // 8 - 1, tops=tops, h=pitch - 2 if pitch >= 24 else pitch, toff=toff,
               sx0=(px0 + 8 + sound_w + 12 + 7) // 8)           # where the sound item's "on" / "off" goes
    return img, bar


# ------------------------------------------------------------------ help pages
def icon(img, art, rect, x, y, maxh=None):
    l, t, r, b = rect
    sheet, masks = art[128], art[129]
    m = masks[t:b, l:r].astype(bool)
    s = sheet[t:b, l:r]
    sub = img[y:y + (b - t), x:x + (r - l)]
    sub[m] = s[m]


def help_page(art, title, lines, rows, foot):
    """lines: [(y, key text or None, text)] ; rows: [(y, rect, text lines...)]"""
    img = np.zeros((H, W), np.uint8)
    frame(img, 0, 0, W, H, 2)
    centred(img, title, 8, 2)
    img[27:29, 12:W - 12] = 1
    for y, k, t in lines:
        if k:
            put(img, text_mask(k), 14, y)
        put(img, text_mask(t), 14 if not k else 86, y)
    for y, rect, texts in rows:
        l, t, r, b = rect
        icon(img, art, rect, 14 + (56 - (r - l)) // 2 if r - l <= 56 else 14, y + max(0, (22 - (b - t)) // 2))
        for i, tx in enumerate(texts):
            put(img, text_mask(tx), 76, y + 3 + i * 11)
    centred(img, foot, 241, 1)
    return img


def help_pages(art):
    SRC = rr.SRC
    p1 = help_page(art, "How to play", [
        (36, "Z  /  X", "steer left / right"),
        (47, "RETURN", "battery boost (uses energy)"),
        (58, "SPACE", "fire a rubber band"),
        (76, None, "Fly out of each room by its open left or right"),
        (87, None, "side, or take the stairs and ducts."),
        (106, None, "Collect:"),
    ], [
        (122, SRC[16], ["Clock - bonus points"]),
        (152, SRC[17], ["Folded paper - an extra glider"]),
        (182, SRC[20], ["Battery - energy for RETURN boosts"]),
        (212, SRC[21], ["Rubber bands - ammunition for SPACE"]),
    ], "SPACE: next page      ESC: back")
    p2 = help_page(art, "Hazards and helps", [], [
        (32, SRC[8], ["Floor vents and steam lift you"]),
        (52, SRC[9], ["Ceiling blowers push you down"]),
        (72, SRC[11], ["Candles burn you if you go too close"]),
        (98, SRC[25], ["Outlets zap you"]),
        (126, SRC[18], ["Grease makes you slide"]),
        (158, (192, 0, 208, 13), ["Drips, toast, balls and fish crash you"]),
        (180, (112, 229, 144, 261), ["Balloons, copters and darts crash you:", "shoot them with rubber bands!"]),
    ], "SPACE: back to the menu      ESC: back")
    put(p2, text_mask("Fans turn you round.  Furniture and floor crash you."), 14, 222)
    return p1, p2


# ------------------------------------------------------------------ sprites
def sprite_frames(art, rect, shifts=(0, 4)):
    """rect -> [(wb, h, keep rows, data rows) per shift]"""
    l, t, r, b = rect
    sheet, masks = art[128], art[129]
    h, w = b - t, r - l
    wb = (w + 7) // 8 + 1
    out = []
    for s in shifts:
        img = np.zeros((h, wb * 8), np.uint8)
        msk = np.zeros((h, wb * 8), np.uint8)
        img[:, s:s + w] = sheet[t:b, l:r]
        msk[:, s:s + w] = masks[t:b, l:r]
        data = np.packbits(img & msk, axis=1)
        keep = np.packbits(1 - msk, axis=1)
        out.append((wb, h, keep.tobytes(), data.tobytes()))
    return out


# ------------------------------------------------------------------ closing animation
# G-PlaySetUp.p ClosingAnimation: the farm picture (PICT 130, 512 x 342) with a twister
# (4 pictures, 48 x 62, drifting left 1 px every 4th frame), a tiny glider (21 x 10, 2 px
# left and 1 px up every other frame) and lightning bolts.  The 320 x 256 crop:
CX0, CY0 = 170, 62
TWISTERS = [(208, 126, 256, 188), (208, 189, 256, 251), (208, 252, 256, 314), (256, 268, 304, 330)]
TINY = (235, 315, 256, 325)
CAPTION = ["Congratulations, you", "have made it through", "the entire house!"]    # the picture's own words
CAP_Y = 186


def close_screen(art):
    img = art[130][CY0:CY0 + H, CX0:CX0 + W].astype(np.uint8).copy()
    img[CAP_Y - 6:, :] = 1                              # the 512 px wide caption: cleared, redrawn
    for i, line in enumerate(CAPTION):
        centred(img, line, CAP_Y + 4 + i * 20, 2, ink=0)
    return img


def unshifted(art, rect):
    """rect -> (w bytes, h, mask rows, data rows): the picture at byte 0, one byte spare for the shift"""
    l, t, r, b = rect
    sheet, masks = art[128], art[129]
    h, w = b - t, r - l
    wb = (w + 7) // 8
    img = np.zeros((h, wb * 8), np.uint8)
    msk = np.zeros((h, wb * 8), np.uint8)
    img[:, :w] = sheet[t:b, l:r]
    msk[:, :w] = masks[t:b, l:r]
    return wb, h, np.packbits(msk, axis=1).tobytes(), np.packbits(img & msk, axis=1).tobytes()


def main_close(art):
    img = close_screen(art)
    open(os.path.join(OUT, "TCLOSE"), "wb").write(lzsa2.pack(to_screen(img)))
    save_png(img, "preview_TCLOSE.png")
    blob = bytearray()
    for r in TWISTERS:
        wb, h, m, d = unshifted(art, r)
        blob += m + d
    tw = (wb, h)
    wb, h, m, d = unshifted(art, TINY)
    off = len(blob)
    blob += m + d
    open(os.path.join(OUT, "TCSPR"), "wb").write(bytes(blob))
    L = ["; generated by tools/title_assets.py - do not edit",
         f"CL_TW_W = {tw[0]}                 ; twister: 4 pictures of mask + data rows (W bytes wide)",
         f"CL_TW_H = {tw[1]}",
         f"CL_GL_W = {wb}",
         f"CL_GL_H = {h}",
         f"CL_GL_OFF = {off}",
         f"CL_TW_X = {230 - CX0}                ; the Mac's start positions (twisterDst, tinyGliderDst),",
         f"CL_TW_Y = {138 - CY0}                ;   cropped",
         f"CL_GL_X = {420 - CX0}",
         f"CL_GL_Y = {90 - CY0}",
         f"CL_BOLT_Y = {140 - CY0}              ; cloudBottom; the bolt starts at x 200-299",
         f"CL_BOLT_X = {200 - CX0}"]
    open(os.path.join(OUT, "close_data.inc"), "w").write("\n".join(L) + "\n")
    print(f"closing: TCLOSE {os.path.getsize(os.path.join(OUT, 'TCLOSE'))} bytes packed, TCSPR {len(blob)} bytes")


# the BBC's internal key numbers (OSBYTE &79 / &7A / &81): the keyboard matrix, row by row
KEYNAMES = {}
for base, names in ((0x10, "Q 3 4 5 f4 8 f7 - ^ Left"), (0x20, "f0 W E T 7 I 9 0 _ Down"),
                    (0x30, "1 2 D R 6 U O P [ Up"), (0x40, "Caps A X F Y J K @ : Return"),
                    (0x50, "ShLck S C G H N L ; ] Del"), (0x60, "Tab Z Space V B M , . / Copy"),
                    (0x70, "Esc f1 f2 f3 f5 f6 f8 f9 \\ Right")):
    for i, nm in enumerate(names.split()):
        KEYNAMES[base + i] = nm


def main():
    os.makedirs(OUT, exist_ok=True)
    art = rr.load_art()
    main_close(art)
    menu, bar = menu_screen(art, MENU_BBC, 18)
    p1, p2 = help_pages(art)
    for name, img in (("TMENU", menu), ("THELP1", p1), ("THELP2", p2)):
        raw = to_screen(img)
        assert len(raw) == 10240
        open(os.path.join(OUT, name), "wb").write(lzsa2.pack(raw))
        save_png(img, f"preview_{name}.png")
    # sprites: glider (glideRct 0) and the paper plane (Mac DoIdle srcR)
    sprites = [md.GLIDE[0], (0, 318, 35, 333)]
    blob, consts = bytearray(), []
    for n, rect in enumerate(sprites):
        fr = sprite_frames(art, rect)
        wb, h = fr[0][0], fr[0][1]
        consts.append((wb, h, len(blob)))
        for _, _, keep, data in fr:
            blob += keep + data
    open(os.path.join(OUT, "TSPR"), "wb").write(bytes(blob))
    L = ["; generated by tools/title_assets.py - do not edit",
         f"MENU_N = {len(MENU_BBC)}",
         f"MENU_SX0 = {bar['sx0']}                ; the sound item's state: byte column",
         f"MENU_TOFF = {bar['toff']}                ; its text's line below the item's top",
         f"MENU_BX0 = {bar['bx0']}                ; highlight bar: byte columns",
         f"MENU_BX1 = {bar['bx1']}",
         f"MENU_H = {bar['h']}                  ; lines",
         "MENU_TOPS:      .byte " + ",".join(str(t) for t in bar["tops"])]
    for n, (wb, h, off) in enumerate(consts):
        L.append(f"SPR{n}_WB = {wb}")
        L.append(f"SPR{n}_H = {h}")
        L.append(f"SPR{n}_OFF = {off}                ; shift 0: keep then data (rows of WB bytes); shift 4 follows")
        L.append(f"SPR{n}_Y = {FLY_Y[n]}")
    L.append("; the keys' names: 6 bytes (length, up to 5 characters) per internal key number 0-$79 (INKEY numbers)")
    L.append("KEYNAMES:")
    for n in range(0x7A):
        L.append(f"        .byte {len(KEYNAMES.get(n, '?'))}, " + ", ".join(
            str(ord(c)) for c in KEYNAMES.get(n, "?")) + ", 0" * (5 - len(KEYNAMES.get(n, "?"))))
    open(os.path.join(OUT, "title_data.inc"), "w").write("\n".join(L) + "\n")
    print(f"title: TSPR {len(blob)} bytes; packed " + ", ".join(
        f"{n} {os.path.getsize(os.path.join(OUT, n))}" for n in ("TMENU", "THELP1", "THELP2")))


if __name__ == "__main__":
    main()
