#!/usr/bin/env python3
"""Compose Glider 4.0 rooms at 1:1 from the B&W art + a house file, and
show what a 320x256 BBC Mode 4 camera window would see.

Follows LoadABackground / tile copy / DrawAllObjects in G-PlayUtils.p:
  - virgin[i*64 .. i*64+63] = background PICT column tileOrder[i]
  - sprite objects: CopyMask(objects PICT 128, masks PICT 129, srcRect[kind])
  - stairs: DrawPicture(PICT 198 / 199, boundRect)
  - table, shelf, cabnet, window, mirror: QuickDraw code ported in furniture.py
Invisible zones (extRct, obsRct, bnsRct) are not drawn, as in the game.

Usage: render_room.py <house file> <outdir> [room numbers...]
"""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import house as housemod  # noqa: E402
import macres  # noqa: E402
import pict1  # noqa: E402
import quickdraw as qd  # noqa: E402
import furniture as fu  # noqa: E402

ART = os.path.join(os.path.dirname(__file__), "..", "Glider_405", "B&W Art.bin")

# srcRect[] from InitAllOtherGlobalVars, G-Initialize.p:1394-1437
# (Pascal SetRect order: left, top, right, bottom)
SRC = {
    9: (0, 84, 48, 96), 10: (0, 97, 48, 110), 8: (0, 111, 48, 124),
    17: (0, 125, 48, 146), 33: (0, 147, 38, 174), 36: (0, 175, 41, 205),
    12: (0, 206, 35, 261), 13: (0, 262, 35, 316), 27: (48, 46, 112, 70),
    3: (48, 71, 112, 126), 16: (112, 0, 144, 29), 11: (112, 30, 144, 51),
    21: (112, 52, 144, 75), 34: (112, 76, 144, 108), 35: (112, 109, 144, 138),
    18: (112, 139, 144, 168), 24: (142, 0, 160, 26), 26: (144, 27, 162, 54),
    25: (160, 264, 192, 289), 28: (144, 82, 162, 108), 29: (48, 127, 112, 297),
    32: (192, 42, 208, 55), 42: (448, 270, 511, 341), 40: (408, 53, 510, 146),
    20: (144, 55, 160, 81), 43: (256, 209, 301, 267),
}
INVISIBLE = {0, 5, 6, 19}           # nulObj, extRct, obsRct, bnsRct
COLLECT = {16, 17, 20, 21}          # clock, paper, battry, rbrBnd: background saved in reserve
SRC.update({1: (48, 23, 112, 45),   # table base
            2: (192, 71, 208, 100), # shelf bracket
            59: (112, 199, 144, 228)})  # spilled grease

VIEW_W, VIEW_H = 320, 256           # BBC Mode 4
ROOM_W, ROOM_H = 512, 342


def load_art():
    res = macres.parse(macres.load_fork(ART))["PICT"]
    return {i: pict1.decode(d)[1] for i, (n, d) in res.items()}


COPTER_RECTS = [(160, 33 * k, 192, 33 * k + 32) for k in range(8)]   # animateRct[1, 0-7]


def sprite_masks(art):
    """the B&W mask sheet (PICT 129) for moving sprites, with one fix to the original
    art: the thermostat and power switch (144-162 wide, G-Initialize.p) and another
    object at y 227-264 run into columns 160-161 of the copter strip, so copter frames
    1, 2, 3, 6 and 7 carried a sliver of them on their left edge (the Mac draws it too:
    CopyMask with animateRct for both art and mask) - it flickered as the copter
    animated.  Columns 0-1 of a copter frame are cleared in every line where columns 2-3 are
    empty (cut off from the copter): frames 0 and 4, whose rotor reaches column 0, keep the rotor
    but not the same sliver in their last four lines (it showed at the bottom left, 2026-11-29).
    Static objects keep using art[129] as it is."""
    m = art[129].copy()
    for l, t, r, b in COPTER_RECTS:
        gone = ~m[t:b, l + 2:l + 4].any(axis=1)
        m[t:b, l:l + 2][gone] = 0
    return m


def fit(img, h, w):
    """Nearest-neighbour resize (DrawPicture / CopyMask scale to dest)."""
    if img.shape == (h, w):
        return img
    ys = (np.arange(h) * img.shape[0]) // h
    xs = (np.arange(w) * img.shape[1]) // w
    return img[ys][:, xs]


def background(room, art):
    """LoadABackground + ArrangeTiles: 8 x 64 px columns in tileOrder"""
    back = art[room["backPictID"]]
    v = np.zeros((ROOM_H, ROOM_W), np.uint8)
    for i, panel in enumerate(room["tileOrder"]):
        v[:, i * 64:(i + 1) * 64] = back[:, panel * 64:(panel + 1) * 64]
    return v


def compose(room, art, lights_out=None):
    """DrawAllObjects (G-PlayUtils.p 845), B&W branch.
    Returns (bitmap 342x512, reserves) where reserves = [(object index 1.., rect,
    saved bits)] for clocks / paper / batteries / bands, as the Mac saves them in
    offReserveMap before drawing the object.  lights_out defaults to the room's
    conditionCode = 2."""
    if lights_out is None:
        lights_out = room["conditionCode"] == 2
    sheet, masks = art[128], art[129]
    objs = room["objects"][:room["nobj"]]
    reserves = []

    if lights_out:
        v = np.ones((ROOM_H, ROOM_W), np.uint8)       # PaintRect(wholeArea) in black
    else:
        v = background(room, art)
    p = qd.Port(v)

    def copy_mask(src, dst, use_mask=True):
        sl, st, sr, sb = src
        l, t, r, b = dst
        h, w = b - t, r - l
        if h <= 0 or w <= 0:
            return
        s = fit(sheet[st:sb, sl:sr], h, w)
        m = fit(masks[st:sb, sl:sr], h, w) if use_mask else np.ones_like(s)
        y0, x0 = max(t, 0), max(l, 0)
        y1, x1 = min(b, ROOM_H), min(r, ROOM_W)
        if y1 <= y0 or x1 <= x0:
            return
        s = s[y0 - t:y1 - t, x0 - l:x1 - l]
        m = m[y0 - t:y1 - t, x0 - l:x1 - l]
        v[y0:y1, x0:x1] = np.where(m == 1, s, v[y0:y1, x0:x1])

    for idx, o in enumerate(objs, 1):
        k = o["kind"]
        t, l, b, r = o["rect"]
        rect = (l, t, r, b)
        if lights_out:
            if k == 24:                                # litSwt only
                copy_mask(SRC[k], rect)
            continue
        if k == 1:
            fu.draw_table(p, rect, SRC[1], copy_mask)
        elif k == 2:
            fu.draw_shelf(p, rect, SRC[2], copy_mask)
        elif k == 4:
            fu.draw_cabinet(p, rect)
        elif k in (3, 8, 9, 10, 11, 12, 13, 24, 25, 26, 27, 28, 29, 32, 33, 35, 36, 42, 43):
            copy_mask(SRC[k], rect)                    # books, blowers, wall objs, drip, toaster...
        elif k == 18:                                  # grease: only drawn here once spilled
            if not o["isOn"]:
                p.pen_normal()
                p.pw = p.ph = 2
                p.move_to(r, b - 2)
                p.line_to(o["amount"], b - 2)
                p.pen_normal()
                copy_mask(SRC[59], rect)
        elif k in COLLECT:
            if o["amount"] > 0:
                y0, x0, y1, x1 = max(t, 0), max(l, 0), min(b, ROOM_H), min(r, ROOM_W)
                reserves.append((idx, (x0, y0, x1, y1), v[y0:y1, x0:x1].copy()))
                copy_mask(SRC[k], rect)
        elif k == 37:
            fu.draw_window(p, rect, o["isOn"])
        elif k == 41:
            fu.draw_mirror(p, rect)
        elif k == 40:                                  # paintg: CopyBits srcCopy
            copy_mask(SRC[k], rect, use_mask=False)
        elif k in (44, 45):                            # stairs: DrawPicture(198/199, boundRect)
            h, w = b - t, r - l
            src = fit(art[198 if k == 44 else 199], h, w)
            y0, x0, y1, x1 = max(t, 0), max(l, 0), min(b, ROOM_H), min(r, ROOM_W)
            if y1 > y0 and x1 > x0:
                v[y0:y1, x0:x1] = src[y0 - t:y1 - t, x0 - l:x1 - l]
        # everything else (ball, invisible rects, ...) is not drawn into the room
    return v, reserves


def to_rgb(v):
    g = ((1 - v) * 255).astype(np.uint8)
    return Image.fromarray(np.stack([g, g, g], -1), "RGB")


def draw_placeholders(img, placeholders):
    d = ImageDraw.Draw(img)
    for k, (t, l, b, r) in placeholders:
        d.rectangle([l, t, r - 1, b - 1], outline=(0, 90, 255), width=2)
        for x in range(l - (b - t), r, 8):
            d.line([max(x, l), t + max(0, l - x), min(x + (b - t), r - 1),
                    t + min(b - t, r - 1 - x)], fill=(0, 90, 255))
        d.text((l + 3, t + 2), housemod.OBJ_NAMES.get(k, str(k)), fill=(0, 0, 160))


def overview(room, art, n):
    """Full room with the region that is never on screen at the same time
    shaded: the central always-visible band is x 192..319, y 86..255."""
    v, _ = compose(room, art)
    img = to_rgb(v)
    ov = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(ov)
    # camera window at left/bottom and right/bottom extremes
    by = ROOM_H - VIEW_H
    d.rectangle([0, by, VIEW_W - 1, ROOM_H - 1], outline=(220, 0, 0, 255), width=2)
    d.rectangle([ROOM_W - VIEW_W, by, ROOM_W - 1, ROOM_H - 1], outline=(0, 160, 0, 255), width=2)
    d.rectangle([0, 0, ROOM_W - 1, by - 1], fill=(255, 160, 0, 70))
    img = Image.alpha_composite(img.convert("RGBA"), ov).convert("RGB")
    d = ImageDraw.Draw(img)
    d.text((4, 2), f"{n}: {room['name']}", fill=(200, 0, 0))
    return img, v


def main():
    hfile, outdir = sys.argv[1], sys.argv[2]
    want = [int(x) for x in sys.argv[3:]]
    os.makedirs(outdir, exist_ok=True)
    art = load_art()
    h = housemod.parse(hfile)
    tag = os.path.basename(hfile).replace(" ", "_").replace("'", "")
    thumbs = []
    for n, room in enumerate(h["rooms"], 1):
        if want and n not in want:
            continue
        img, v = overview(room, art, n)
        img.save(os.path.join(outdir, f"{tag}_room{n:02d}.png"))
        # what Mode 4 shows with the camera at the left / right, floor-anchored
        by = ROOM_H - VIEW_H
        for side, x0 in (("L", 0), ("R", ROOM_W - VIEW_W)):
            crop = v[by:by + VIEW_H, x0:x0 + VIEW_W]
            Image.fromarray((1 - crop) * 255).convert("1").save(
                os.path.join(outdir, f"{tag}_room{n:02d}_view{side}.png"))
        thumbs.append(img)
    if len(thumbs) > 1:
        cols = 4
        rows = (len(thumbs) + cols - 1) // cols
        sheet = Image.new("RGB", (cols * ROOM_W, rows * ROOM_H), "white")
        for i, t in enumerate(thumbs):
            sheet.paste(t, ((i % cols) * ROOM_W, (i // cols) * ROOM_H))
        sheet.save(os.path.join(outdir, f"{tag}_sheet.png"))


if __name__ == "__main__":
    main()
