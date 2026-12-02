#!/usr/bin/env python3
"""Title program assets (source/platform/bbc/title/title.s) -> build/bbc/:
  TMENU, THELP1, THELP2   the three static screens, 320 x 256, in Mode 4 screen layout
                          (10,240 bytes: cell row * 320 + cell column * 8 + line), LZSA2
                          packed (lzsa2.py; the title unpacks them with the game's decoder)
  THELP                   the disc's file: THELP2 then THELP1 (one catalogue entry: the title
                          unpacks page 1, the last part, then page 2 from just below it)
  TABOUT                  the About page (the Mac's About box, DLOG 228): the icon slideshow's
                          4 x 9 icons (ABOUT_ICONS in title_data.inc), LZSA2 packed, then the
                          page, LZSA2 packed - one file, as the disc has no catalogue entry left
  TSPR                    the two flying sprites (the Mac's idle screen: the glider and a
                          little paper plane), pre-shifted by 0 and 4 pixels, rows of
                          keep / data bytes (see SPR_* in title_data.inc); then the idle tips'
                          pictures (IDLE_* : the enemies' frames, the objects of tips 9-11)
  title_data.inc          layout constants for the 6502 code
  preview_*.png           what the screens look like (1 = black)
The menu backdrop is the Mac's idle picture (PICT 200, 512 x 342), cropped to 320 x 256;
the title, the menu panel and the help pages are drawn here with the game's own font
(tools/font.py), so the 6502 only draws the highlight bar, the sprites and the high
score table."""
import json
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import font  # noqa: E402
import lzsa2  # noqa: E402
import make_data as md  # noqa: E402
import pict2  # noqa: E402
import render_room as rr  # noqa: E402
import rez  # noqa: E402

OUT = os.path.join(md.ROOT, "build", "bbc")
X0, Y0 = 192, 86                      # the crop of PICT 200: wall, brick patch, door, floor
W, H = 320, 256

MENU = ["Start game", "High scores", "How to play"]          # (the C64 overlay: tools/c64_ovl_assets.py)
MENU_BBC = MENU + ["Sound", "Controls", "About Glider", "Choose house"]   # + the Mac's sound settings / customize
                                                                         #   keys / About box / Load House
SCALE_MENU = 2
PACKEND = 0x5800                      # (title.s) packed files are loaded to end here
ABOUT_ICONS = 0xA800                  # (title.s) bank 4, after the menu's clean copy (TMENU, &8000-&A7FF)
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
    if len(names) > 6:                                  # (the BBC: the house chosen goes at line 236, title.s)
        centred(img, "Up / Down, then RETURN or SPACE", 246, 1, ink=0, outline=1)
    else:
        centred(img, "Up / Down, then RETURN", 224, 1, ink=0, outline=1)
        centred(img, "or SPACE", 237, 1, ink=0, outline=1)
    sound_w = text_mask("Sound", SCALE_MENU).shape[1]
    pl = px0 - 8 + 4                                    # the panel's frame: whole bytes, lines
    bar = dict(panel=(pl // 8, py0, (pl + pw + 7) // 8 - pl // 8, ph), bx0=px0 // 8, bx1=(px0 + inner_w) // 8 - 1, tops=tops, h=pitch - 2 if pitch >= 24 else pitch, toff=toff,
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


# ------------------------------------------------------------------ About page
# The Mac's About box (G-IdleUtils.p DoAbout; DLOG / DITL 228, 400 x 200): PICT 229 (373 x 63:
# the logo, "Glider 4.0", "by john calhoun", the copyright) across the top, a 3 x 3 grid of
# 32 x 32 icons (items 2-10) and PICT 228 (167 x 97: the credits and the publisher's address)
# beside it, an Okay button.  Too wide for 320: the same pixels, unscaled, rearranged - PICT
# 229 split at its column 186 (the gap between the logo and the text) and stacked; the icon
# grid and PICT 228 keep their 15 px gap and the 13 px below PICT 229.  The pictures are
# colour (4 bit): each colour to the nearer of black / white (pict2.to_1bit).  The icons are
# the 1-bit ICONs a Mac in black and white plots.
AB_TOP = 5                            # PICT 229's top line
AB_ICROW = 18                         # the icon grid: cell row (line 144), byte column
AB_ICCOL = 3
AB_GAP = 15                           # DITL 228: icons end at 110, PICT 228 starts at 125
AB_SET0 = 2                           # the box opens with icons 1246-1254 (DITL 228)


def about_icons(res):
    """the idle filter's 4 sets (screenNum 0-3): icon k (0-8, row by row) of set s is ICON
    1228 + 9 s + k -> per set a 96 x 96 0/1 array"""
    sets = []
    for s in range(4):
        g = np.zeros((96, 96), np.uint8)
        for k in range(9):
            g[(k // 3) * 32:(k // 3 + 1) * 32, (k % 3) * 32:(k % 3 + 1) * 32] = rez.icon(res, 1228 + 9 * s + k)
        sets.append(g)
    return sets


def about_page(res, sets):
    p229 = pict2.to_1bit(pict2.decode(res["PICT"][229]))
    p228 = pict2.to_1bit(pict2.decode(res["PICT"][228]))
    assert p229.shape == (63, 373) and p228.shape == (97, 167)
    assert not (1 - p229[:, 186]).any(), "PICT 229 no longer splits at column 186"
    img = np.zeros((H, W), np.uint8)
    frame(img, 0, 0, W, H, 2)
    for n, part in enumerate((p229[:, :186], p229[:, 186:])):
        x = (W - part.shape[1]) // 2
        img[AB_TOP + 63 * n:AB_TOP + 63 * (n + 1), x:x + part.shape[1]] = part
    y, x = AB_ICROW * 8, AB_ICCOL * 8
    assert y - (AB_TOP + 126) >= 13 - 3, "the icon grid is too close to PICT 229"
    img[y:y + 96, x:x + 96] = sets[AB_SET0]
    img[y:y + 97, x + 96 + AB_GAP:x + 96 + AB_GAP + 167] = p228
    centred(img, "RETURN or SPACE: back to the menu", 244, 1)
    assert y + 97 <= 243
    return img


def icons_blob(sets):
    """per icon (set by set, k = 0-8): its 4 cell rows, each 4 byte columns x 8 lines in screen
    order (32 bytes: one cell row of the screen, so the 6502 copies 32 bytes, then 320 on)"""
    out = bytearray()
    for g in sets:
        for k in range(9):
            ic = g[(k // 3) * 32:(k // 3 + 1) * 32, (k % 3) * 32:(k % 3 + 1) * 32]
            cells = ic.reshape(4, 8, 4, 8).transpose(0, 2, 1, 3)
            out += np.packbits(cells, axis=3).reshape(-1).tobytes()
    assert len(out) == 4 * 9 * 128
    return bytes(out)


# ------------------------------------------------------------------ idle tips
# The Mac's idle mode (G-IdleUtils.p NewMode / DoIdle / DoAnimate; G-Globals.p demo modes 1-11;
# STR# 131): a black box (298, 20)-(508, 100) on the idle picture, 4 lines of text (TextMode srcXor:
# white on the black) with baselines at x 300, y 57 70 83 96, for modes 1-3 an enemy bobbing at
# (460 / 460 / 435, 45), for 9-11 two objects (CopyMask) - a new mode (Randomize(11) + 1) every 159
# DoIdles (2 ticks each: 5.3 s).  DoAnimate: phase + 1 (> 7: 0 and vertOff negated), destRect down by
# vertOff, the union of the old and new rectangles filled black, the frame (animateRct[kind, phase])
# drawn masked.  On the BBC the box replaces the menu panel after IDLE_WAIT of no key (user 2026-12-01:
# "attract mode"), any key brings the menu back.  Tips 4, 5 and 8 are about the Mac (the Options menu,
# TAB and the menus, colour / Balloon Help / multichannel sound): rewritten for the BBC (user 2026-12-01).
# One change: everything is clipped to the box.  The Mac's balloon reaches 5 lines below it (DoAnimate's
# black fill too: a smear on the picture until the box is redrawn) and the battery 1 line.
# Per platform (dict): box position (bx byte aligned, by), passes without a key before the tips (wait), passes per
# tip (new), the rewritten tips, the data's base symbol (frames / objects; and the strings, unless inline).
IDLE_BBC = dict(bx=56, by=116, wait=250, new=132,      # 2 vsyncs a pass: 10 s; the Mac's 159 x 2 ticks = 5.3 s
                tips={4: ["Change the keys with Controls", "on the menu.  Glider will",
                          "remember them, and Sound, on", "the disc with the high scores."],
                      5: ["P will PAUSE the game when", "you're playing.  Press Q while",
                          "paused to end the game, or", "P again to Continue."],
                      8: ["SOUND on the menu: effects", "and room music, effects only,",
                          "or off.  The Mac's own sounds", "on the BBC's sound chip."]},
                base="SPRBASE", inline=True)
IDLE_BX, IDLE_BY = IDLE_BBC["bx"], IDLE_BBC["by"]      # (the BBC's, for title.s / title_test.py)
IDLE_WAIT, IDLE_NEW = IDLE_BBC["wait"], IDLE_BBC["new"]
# (kind, x, vertOff): balloonMode = 1 -> kind 2, copterMode 2 -> 1, dartMode 3 -> 0; y 45
IDLE_ENEMY = {1: (2, 460, 4), 2: (1, 460, 3), 3: (0, 435, 4)}
ANIMATE_RCT = {0: [(48, 0, 112, 22)] * 8,
               1: [(160, 33 * k, 192, 33 * k + 32) for k in range(8)],
               2: [(112, 229, 144, 261)] * 2 + [(112, 262, 144, 294)] * 2 + [(112, 295, 144, 327)] * 2
                  + [(112, 262, 144, 294)] * 2}
# modes 9-11: (SrcRect index, x, y) - flrVnt 8, candle 11, rbrBnd 21, battry 20, paper 17, clock 16
IDLE_OBJECTS = {9: [(8, 456, 51), (11, 466, 75)], 10: [(21, 470, 45), (20, 476, 75)],
                11: [(17, 460, 45), (16, 468, 69)]}


def tips_text(res, P=IDLE_BBC):
    d = res["STR#"][131]
    n, p, out = int.from_bytes(d[:2], "big"), 2, []
    for _ in range(n):
        ln = d[p]
        out.append(d[p + 1:p + 1 + ln].decode("mac_roman"))
        p += 1 + ln
    assert n == 44
    fix = lambda t: t.replace("\u2026", "...").replace("\u2122", "").replace("\u00a9", "(c)")
    tips = {m: [fix(t) for t in out[4 * (m - 1):4 * m]] for m in range(1, 12)}
    tips.update(P["tips"])
    for m, lines in tips.items():
        for t in lines:
            assert all(32 <= ord(c) < 32 + 94 for c in t), (m, t)
    return tips


def _masked(art, masks, rect):
    """CopyMask onto black: 1 = black"""
    l, t, r, b = rect
    m = masks[t:b, l:r].astype(bool)
    return np.where(m, art[128][t:b, l:r], 1).astype(np.uint8)


def backdrop(art):
    """the BBC menu screen's picture without anything drawn on it"""
    return art[200][Y0:Y0 + H, X0:X0 + W].astype(np.uint8)


def panel_back(back, bar):
    """the picture under the menu panel (bar["panel"]: byte column, line, bytes, lines), rows of bytes"""
    c0, y0, wb, h = bar["panel"]
    return np.packbits(back[y0:y0 + h, c0 * 8:(c0 + wb) * 8], axis=1).tobytes()


class IdleModel:
    """the Mac's NewMode / DoAnimate on a 0/1 screen (1 = black), in our coordinates; on entry the menu
    panel goes (the picture under it, from back, the menu's backdrop), as the Mac's idle screen has none"""
    def __init__(self, art, res, img, bar, P=IDLE_BBC, back=None):
        back = backdrop(art) if back is None else back
        c0, y0, wb, h = bar["panel"]
        img[y0:y0 + h, c0 * 8:(c0 + wb) * 8] = back[y0:y0 + h, c0 * 8:(c0 + wb) * 8]
        self.P, self.bx, self.by = P, P["bx"], P["by"]
        self.dx, self.dy = self.bx - 298, self.by - 20
        self.art, self.tips, self.img = art, tips_text(res, P), img
        self.under = img[self.by + 80:].copy()           # (clipped to the box)
        self.smask = rr.sprite_masks(art)

    def new_mode(self, mode):
        self.mode = mode
        img, dx, dy = self.img, self.dx, self.dy
        img[self.by:self.by + 80, self.bx:self.bx + 210] = 1
        for i, t in enumerate(self.tips[mode]):
            put(img, text_mask(t), 300 + dx, 57 + 13 * i - 7 + dy, ink=0)
        for k, x, y in IDLE_OBJECTS.get(mode, []):
            l, t, r, b = rr.SRC[k]
            pic = _masked(self.art, self.art[129], rr.SRC[k])
            img[y + dy:y + dy + b - t, x + dx:x + dx + r - l] = pic
        img[self.by + 80:] = self.under
        if mode in IDLE_ENEMY:
            self.kind, x, self.voff = IDLE_ENEMY[mode]
            self.phase, self.x, self.y = 0, x + dx, 45 + dy

    def animate(self):
        self.phase += 1
        if self.phase > 7:
            self.phase, self.voff = 0, -self.voff
        old = self.y
        self.y += self.voff
        l, t, r, b = ANIMATE_RCT[self.kind][self.phase]
        h, w = b - t, r - l
        self.img[min(old, self.y):max(old, self.y) + h, self.x:self.x + w] = 1
        self.img[self.y:self.y + h, self.x:self.x + w] = _masked(self.art, self.smask, (l, t, r, b))
        self.img[self.by + 80:] = self.under


def idle_data(art, res, base, P=IDLE_BBC):
    """-> (data at offset base from P["base"], constants).  Frames: whole bytes from the frame's byte column,
    opaque (the black box around the sprite); per row W bytes.  Not inline: the tips' strings follow."""
    BX, BY = P["bx"], P["by"]
    DX, DY = BX - 298, BY - 20
    sym = P["base"]
    tips = tips_text(res, P)
    smask = rr.sprite_masks(art)
    blob, L = bytearray(), []
    # text must stay clear of the pictures (the 6502 writes them as whole bytes, black around them)
    for m, lines in tips.items():
        right = max(300 + font.width(t) for t in lines)
        pics = [x for _, x, _ in IDLE_OBJECTS.get(m, [])] + ([IDLE_ENEMY[m][1]] if m in IDLE_ENEMY else [])
        if pics:
            assert right + DX <= (min(pics) + DX) // 8 * 8, (m, right)
        assert right <= 508, (m, right)
    kinds = []
    for mode in (1, 2, 3):
        kind, x, voff = IDLE_ENEMY[mode]
        x += DX
        c0 = x // 8
        rects = ANIMATE_RCT[kind]
        w, h = rects[0][2] - rects[0][0], rects[0][3] - rects[0][1]
        wb = (x + w + 7) // 8 - c0
        assert (c0 + wb) * 8 <= BX + 210 + 6
        offs = {}
        ptr = []
        for rect in rects:
            if rect not in offs:
                row = np.ones((h, wb * 8), np.uint8)
                row[:, x - c0 * 8:x - c0 * 8 + w] = _masked(art, smask, rect)
                offs[rect] = base + len(blob)
                blob += np.packbits(row, axis=1).tobytes()
            ptr.append(offs[rect])
        kinds.append((mode, c0, wb, h, voff, ptr))
    objs = []
    for mode in (9, 10, 11):
        for k, x, y in IDLE_OBJECTS[mode]:
            l, t, r, b = rr.SRC[k]
            x, y = x + DX, y + DY
            c0 = x // 8
            wb = (x + r - l + 7) // 8 - c0
            row = np.ones((b - t, wb * 8), np.uint8)
            row[:, x - c0 * 8:x - c0 * 8 + r - l] = _masked(art, art[129], (l, t, r, b))
            row = row[:BY + 80 - y]                      # (clipped to the box)
            assert c0 + wb <= (BX + 210) // 8 + 1
            objs.append((mode, c0, y, wb, len(row), base + len(blob)))
            blob += np.packbits(row, axis=1).tobytes()
    L.append(f"IDLE_BX = {BX}")
    L.append(f"IDLE_BY = {BY}")
    L.append(f"IDLE_WAIT = {P['wait']}")
    L.append(f"IDLE_NEW = {P['new']}")
    L.append(f"IDLE_ENY = {45 + DY}               ; the enemies' first top line")
    L.append("; per enemy mode 1-3: byte column, bytes, lines, vertOff; frame pointers (phase 0-7)")
    for nm, i in (("IDLE_EC", 1), ("IDLE_EW", 2), ("IDLE_EH", 3)):
        L.append(f"{nm}:  .byte " + ", ".join(str(k[i]) for k in kinds))
    L.append("IDLE_EV:  .byte " + ", ".join(str(k[4] & 0xFF) for k in kinds))
    L.append("IDLE_FLO: .byte " + ", ".join(f"<({sym}+{p})" for k in kinds for p in k[5]))
    L.append("IDLE_FHI: .byte " + ", ".join(f">({sym}+{p})" for k in kinds for p in k[5]))
    L.append("; objects of modes 9-11 (two each): byte column, top line, bytes, lines, data")
    for nm, i in (("IDLE_OC", 1), ("IDLE_OY", 2), ("IDLE_OW", 3), ("IDLE_OH", 4)):
        L.append(f"{nm}:  .byte " + ", ".join(str(o[i]) for o in objs))
    L.append("IDLE_OLO: .byte " + ", ".join(f"<({sym}+{o[5]})" for o in objs))
    L.append("IDLE_OHI: .byte " + ", ".join(f">({sym}+{o[5]})" for o in objs))
    L.append("; the tips: 4 lines per mode 1-11 (length, then the text)")
    if P["inline"]:
        for m in range(1, 12):
            for i, t in enumerate(tips[m]):
                L.append(f"TIP{m}_{i}: .byte " + ", ".join(str(v) for v in [len(t)] + [ord(c) for c in t]))
        names = [f"TIP{m}_{i}" for m in range(1, 12) for i in range(4)]
    else:
        names = []
        for m in range(1, 12):
            for t in tips[m]:
                names.append(f"{sym}+{base + len(blob)}")
                blob += bytes([len(t)]) + t.encode("ascii")
    L.append("IDLE_TLO: .byte " + ", ".join(f"<({n})" for n in names))
    L.append("IDLE_THI: .byte " + ", ".join(f">({n})" for n in names))
    return bytes(blob), L


# ------------------------------------------------------------------ the houses (title.s: Choose house)
def house_list():
    """per house (tools/bbc_assets.py disc_layout): its name, disc, the drive bits of its files"""
    import bbc_assets as ba
    info = json.load(open(os.path.join(ba.HOUSES_OUT, "houses.json")))
    discs, where = ba.disc_layout(info)
    json.dump({"discs": discs}, open(os.path.join(ba.HOUSES_OUT, "layout.json"), "w"))   # (make_disc.py: the same)
    L = [f"HOUSE_N = {len(info)}"]
    for c, h in enumerate(info):
        n = h["name"]
        L.append(f"HN{c}: .byte " + ", ".join(str(v) for v in [len(n)] + [ord(ch) for ch in n]))
    L.append("HNLO: .byte " + ", ".join(f"<HN{c}" for c in range(len(info))))
    L.append("HNHI: .byte " + ", ".join(f">HN{c}" for c in range(len(info))))
    L.append("HDISC: .byte " + ", ".join(str(where[c][0]) for c in range(len(info))))
    L.append("HDRVB: .byte " + ", ".join(str(where[c][1]) for c in range(len(info))))
    return L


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
    res = rez.load()
    sets = about_icons(res)
    about = about_page(res, sets)
    raw = to_screen(about)
    assert len(raw) == 10240
    blob = lzsa2.pack(icons_blob(sets)) + lzsa2.pack(raw)   # (each ends with its length: the 6502 unpacks the
    open(os.path.join(OUT, "TABOUT"), "wb").write(blob)     #  page, then the icons from just below it)
    assert ABOUT_ICONS + 4 * 9 * 128 <= 0xC000
    save_png(about, "preview_TABOUT.png")
    for name, img in (("TMENU", menu), ("THELP1", p1), ("THELP2", p2)):
        raw = to_screen(img)
        assert len(raw) == 10240
        # TMENU: the picture under the panel (idle tips: unpacked to IDLE_PANEL, bank 4), then the screen
        pre = lzsa2.pack(panel_back(backdrop(art), bar)) if name == "TMENU" else b""
        open(os.path.join(OUT, name), "wb").write(pre + lzsa2.pack(raw))
        save_png(img, f"preview_{name}.png")
    with open(os.path.join(OUT, "THELP"), "wb") as f:
        for name in ("THELP2", "THELP1"):
            f.write(open(os.path.join(OUT, name), "rb").read())
    # sprites: glider (glideRct 0) and the paper plane (Mac DoIdle srcR)
    sprites = [md.GLIDE[0], (0, 318, 35, 333)]
    blob, consts = bytearray(), []
    for n, rect in enumerate(sprites):
        fr = sprite_frames(art, rect)
        wb, h = fr[0][0], fr[0][1]
        consts.append((wb, h, len(blob)))
        for _, _, keep, data in fr:
            blob += keep + data
    idle, idle_L = idle_data(art, res, len(blob))
    c0, y0, wb, h = bar["panel"]
    assert c0 + wb <= (IDLE_BX + 210) // 8 and 0xA800 + wb * h <= 0xC000
    idle_L += ["IDLE_PANEL = $A800            ; (bank 4) the picture under the menu panel, rows of bytes",
               f"IDLE_PC = {c0}                 ; the panel: byte column, line, bytes, lines",
               f"IDLE_PY = {y0}", f"IDLE_PW = {wb}", f"IDLE_PH = {h}"]
    sheet = []                                              # previews: each tip on the menu (enemies: 1st frame)
    for mode in range(1, 12):
        model = IdleModel(art, res, menu.copy(), bar)
        model.new_mode(mode)
        if mode < 4:
            model.animate()
        sheet.append(model.img)
    rows = [np.hstack(sheet[i:i + 4] + [np.zeros_like(menu)] * (4 - len(sheet[i:i + 4]))) for i in (0, 4, 8)]
    save_png(np.vstack(rows), "preview_TIDLE.png")
    blob += idle
    open(os.path.join(OUT, "TSPR"), "wb").write(bytes(blob))
    L = ["; generated by tools/title_assets.py - do not edit",
         f"MENU_N = {len(MENU_BBC)}",
         f"MENU_SX0 = {bar['sx0']}                ; the sound item's state: byte column",
         f"MENU_TOFF = {bar['toff']}                ; its text's line below the item's top",
         f"MENU_BX0 = {bar['bx0']}                ; highlight bar: byte columns",
         f"MENU_BX1 = {bar['bx1']}",
         f"MENU_H = {bar['h']}                  ; lines",
         f"ABOUT_ICONS = ${ABOUT_ICONS:04X}            ; the About page's icons (4 sets x 9 x 128 bytes) unpack here, bank 4",
         f"ABOUT_ICROW = {AB_ICROW}               ; the icon grid: cell row, byte column",
         f"ABOUT_ICCOL = {AB_ICCOL}",
         f"ABOUT_SET0 = {AB_SET0}                 ; the set the page shows at first",
         "MENU_TOPS:      .byte " + ",".join(str(t) for t in bar["tops"])]
    for n, (wb, h, off) in enumerate(consts):
        L.append(f"SPR{n}_WB = {wb}")
        L.append(f"SPR{n}_H = {h}")
        L.append(f"SPR{n}_OFF = {off}                ; shift 0: keep then data (rows of WB bytes); shift 4 follows")
        L.append(f"SPR{n}_Y = {FLY_Y[n]}")
    L += idle_L
    L += house_list()
    L.append(f"TSPR_LEN = {len(blob)}")
    L.append(f"THELP_LEN = {os.path.getsize(os.path.join(OUT, 'THELP'))}")
    L.append(f"TMENU_LEN = {os.path.getsize(os.path.join(OUT, 'TMENU'))}")
    L.append(f"TABOUT_LEN = {len(open(os.path.join(OUT, 'TABOUT'), 'rb').read())}")
    L.append("; the keys' names: 6 bytes (length, up to 5 characters) per internal key number 0-$79 (INKEY numbers)")
    L.append("KEYNAMES:")
    for n in range(0x7A):
        L.append(f"        .byte {len(KEYNAMES.get(n, '?'))}, " + ", ".join(
            str(ord(c)) for c in KEYNAMES.get(n, "?")) + ", 0" * (5 - len(KEYNAMES.get(n, "?"))))
    open(os.path.join(OUT, "title_data.inc"), "w").write("\n".join(L) + "\n")
    print(f"title: TSPR {len(blob)} bytes; packed " + ", ".join(
        f"{n} {os.path.getsize(os.path.join(OUT, n))}" for n in ("TMENU", "THELP", "TABOUT")))


if __name__ == "__main__":
    main()
