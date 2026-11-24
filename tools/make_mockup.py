#!/usr/bin/env python3
"""Build the data for the BBC Master scrolling/rendering mock-up (mockup/).

Outputs to build/mockup/:
  R<n>A, R<n>B  clean room bitmap (512x344, 1 bpp, column-major: 64 byte columns
                x 344 lines; columns 0-46 -> R<n>A for bank 4, 47-63 -> R<n>B for bank 5)
  SPR6, SPR7    pre-shifted masked sprites for banks 6 and 7
  data.inc      ca65 tables (screen/room address tables, vents, image directory)
  rooms.txt     which house rooms were used

Bit = 1 means black (Mac convention); the mock-up sets logical colour 1 = black.
Sprite image layout: per byte column, H 'keep' bytes (AND mask: 1 = screen pixel
shows through) then H data bytes (already ANDed with the opaque mask).
Glider facts used (G-Initialize.p / G-PlayUtils.p): glideRct 0-3, shadoRct 0-1,
animateRct balloon / copter / dart phases 0-7, vent air columns from SetRoomState.
"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import house as housemod  # noqa: E402
import render_room as rr  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "build", "mockup")
HOUSE = os.path.join(ROOT, "Houses", "The House")
ROOMS = [8, 13, 22, 39]          # Timing is the key / bombshelter / Windtunnels / Windy Room
COLSTRIDE = 344                  # 43 character rows of 8 lines (342 real + 2 blank)
BANK4_COLS = 47                  # 47 * 344 = 16168 <= 16384
SCRBASE, SCRSIZE = 0x5800, 0x2800
K_CEILING, K_FLOOR = 24, 325


# SetRect(r, left, top, right, bottom) as in the Pascal source
GLIDER = [(0, 0, 48, 20), (0, 21, 48, 41), (0, 42, 48, 62), (0, 63, 48, 83)]
SHADOW = [(256, 0, 304, 11), (256, 12, 304, 23)]
BALLOON = [(112, 229, 144, 261), (112, 229, 144, 261), (112, 262, 144, 294), (112, 262, 144, 294),
           (112, 295, 144, 327), (112, 295, 144, 327), (112, 262, 144, 294), (112, 262, 144, 294)]
COPTER = [(160, 0, 192, 32), (160, 33, 192, 65), (160, 66, 192, 98), (160, 99, 192, 131),
          (160, 132, 192, 164), (160, 165, 192, 197), (160, 198, 192, 230), (160, 231, 192, 263)]
DART = [(48, 0, 112, 22)] * 8


def placeholders_1bpp(v, placeholders):
    """Code-drawn furniture (table/shelf/cabinet/window/mirror) is not ported yet:
    draw a black frame with a sparse diagonal hatch so it is visible and obviously
    a stand-in."""
    for _, (t, l, b, r) in placeholders:
        t, l = max(t, 0), max(l, 0)
        b, r = min(b, 342), min(r, 512)
        if b <= t or r <= l:
            continue
        v[t:b, l:r] = 0
        yy, xx = np.mgrid[t:b, l:r]
        v[t:b, l:r][((xx + yy) % 6) == 0] = 1
        v[t, l:r] = v[b - 1, l:r] = 1
        v[t:b, l] = v[t:b, r - 1] = 1


def room_bytes(v):
    """342x512 bitmap -> column-major bytes, 344 lines per column."""
    pad = np.zeros((COLSTRIDE, 512), np.uint8)
    pad[:342] = v
    packed = np.packbits(pad, axis=1)            # 344 x 64, MSB = leftmost pixel
    return packed.T.copy()                       # 64 x 344


def vents(room):
    out = []
    for o in room["objects"][:room["nobj"]]:
        t, l, b, r = o["rect"]
        cx = (l + r) // 2
        if o["kind"] == 8:                        # flrVnt: liftIt
            out.append((cx - 8, o["amount"], cx + 8, K_FLOOR, 0))
        elif o["kind"] == 9 or (o["kind"] == 10 and o["isOn"]):   # celVnt / celDct on: dropIt
            out.append((cx - 8, K_CEILING, cx + 8, o["amount"], 1))
    return out


def sprite_image(sheet, masks, rect, shift):
    """rect = (left, top, right, bottom) on the sheet -> one pre-shifted image.
    Each byte column keeps only its rows from the first to the last opaque one:
    returns (bytes, W, desc) with desc = [(top, count), ...] per column (count 0 =
    empty column, no bytes stored); the column's bytes are count keep bytes then
    count data bytes."""
    l, t, r, b = rect
    w, h = r - l, b - t
    wb = (w + 7) // 8 + 1
    img = np.zeros((h, wb * 8), np.uint8)
    msk = np.zeros((h, wb * 8), np.uint8)
    img[:, shift:shift + w] = sheet[t:b, l:r]
    msk[:, shift:shift + w] = masks[t:b, l:r]
    data = np.packbits(img & msk, axis=1)        # h x wb
    keep = np.packbits(1 - msk, axis=1)
    opaque = np.packbits(msk, axis=1)
    out, desc = bytearray(), []
    for j in range(wb):
        rows = np.nonzero(opaque[:, j])[0]
        if len(rows) == 0:
            desc.append((0, 0))
            continue
        y0, y1 = rows[0], rows[-1] + 1
        desc.append((int(y0), int(y1 - y0)))
        out += bytes(keep[y0:y1, j]) + bytes(data[y0:y1, j])
    return bytes(out), wb, desc


class Bank:
    def __init__(self, n):
        self.n, self.data = n, bytearray()

    def add(self, b):
        a = 0x8000 + len(self.data)
        self.data += b
        if len(self.data) > 0x4000:
            raise ValueError(f"bank {self.n} overflow: {len(self.data)} bytes")
        return a


def main():
    os.makedirs(OUT, exist_ok=True)
    art = rr.load_art()
    sheet, masks = art[128], rr.sprite_masks(art)
    h = housemod.parse(HOUSE)

    # --- rooms ------------------------------------------------------------
    room_vents = []
    names = []
    for i, n in enumerate(ROOMS):
        room = h["rooms"][n - 1]
        v, _ = rr.compose(room, art)
        ph = []
        cols = room_bytes(v)
        a = b"".join(bytes(cols[c]) for c in range(BANK4_COLS))
        bb = b"".join(bytes(cols[c]) for c in range(BANK4_COLS, 64))
        open(os.path.join(OUT, f"R{i}A"), "wb").write(a)
        open(os.path.join(OUT, f"R{i}B"), "wb").write(bb)
        room_vents.append(vents(room))
        names.append(f"R{i}: The House room {n} '{room['name']}' "
                     f"({len(room_vents[-1])} air columns, {len(ph)} placeholder objects)")
    open(os.path.join(OUT, "rooms.txt"), "w").write("\n".join(names) + "\n")

    # --- sprites ----------------------------------------------------------
    b6, b7 = Bank(6), Bank(7)
    images = []                                   # (bank, addr, W, descriptor number)
    descs = []
    cache = {}

    def add_group(bank, rects, shifts_used):
        """rects: one sheet rect per frame slot; shifts_used(s) -> which pre-shift
        actually stored for screen shift s (lets copters store only 0 and 4)."""
        base = len(images)
        for rect in rects:
            for s in range(8):
                key = (bank.n, rect, shifts_used(s))
                if key not in cache:
                    data, wb, desc = sprite_image(sheet, masks, rect, shifts_used(s))
                    descs.append(desc)
                    cache[key] = (bank.n, bank.add(data), wb, len(descs) - 1)
                images.append(cache[key])
        return base

    every = lambda s: s
    g_glider = add_group(b6, GLIDER, every)
    g_shadow = add_group(b6, SHADOW, every)
    g_balloon = add_group(b7, BALLOON, every)
    g_copter = add_group(b7, COPTER, lambda s: s & 4)   # copters move 4 px: x kept a multiple of 4
    g_dart = add_group(b7, DART, every)
    stats_img = len(images)                       # pseudo image: the 7 stats cells (erase only)
    descs.append([(0, 8)] * 7)
    images.append((0, 0, 7, len(descs) - 1))
    assert len(images) <= 256
    open(os.path.join(OUT, "SPR6"), "wb").write(b6.data)
    open(os.path.join(OUT, "SPR7"), "wb").write(b7.data)

    # --- tables -----------------------------------------------------------
    L = []
    def table(name, vals, fmt="${:02X}"):
        L.append(f"{name}:")
        for i in range(0, len(vals), 16):
            L.append("        .byte " + ",".join(fmt.format(v & 0xFF) for v in vals[i:i + 16]))

    L.append("; generated by tools/make_mockup.py - do not edit")
    L.append(f"NROOMS = {len(ROOMS)}")
    L.append(f"G_GLIDER = {g_glider}\nG_SHADOW = {g_shadow}\nG_BALLOON = {g_balloon}"
             f"\nG_COPTER = {g_copter}\nG_DART = {g_dart}\nG_STATS = {stats_img}")
    L.append(".segment \"RODATA\"")
    rows = [SCRBASE + (r * 320) % SCRSIZE for r in range(43)]
    table("ROWLO", [a & 0xFF for a in rows]); table("ROWHI", [a >> 8 for a in rows])
    table("COL8LO", [(c * 8) & 0xFF for c in range(64)]); table("COL8HI", [(c * 8) >> 8 for c in range(64)])
    table("R8LO", [(r * 8) & 0xFF for r in range(43)]); table("R8HI", [(r * 8) >> 8 for r in range(43)])
    vc = [0x8000 + c * COLSTRIDE if c < BANK4_COLS else 0x8000 + (c - BANK4_COLS) * COLSTRIDE for c in range(64)]
    table("VCOLLO", [a & 0xFF for a in vc]); table("VCOLHI", [a >> 8 for a in vc])
    table("VCOLBANK", [4 if c < BANK4_COLS else 5 for c in range(64)])
    st = [0xB00 + y * 40 for y in range(12)]
    table("ST40LO", [a & 0xFF for a in st]); table("ST40HI", [a >> 8 for a in st])
    table("IMG_BANK", [i[0] for i in images]); table("IMG_LO", [i[1] & 0xFF for i in images])
    table("IMG_HI", [i[1] >> 8 for i in images]); table("IMG_W", [i[2] for i in images])
    L.append("IMG_DLO:\n        .byte " + ",".join(f"<DESC{i[3]}" for i in images))
    L.append("IMG_DHI:\n        .byte " + ",".join(f">DESC{i[3]}" for i in images))
    for n, d in enumerate(descs):
        L.append(f"DESC{n}: .byte " + ",".join(f"{t},{c}" for t, c in d))
    flat, start = [], []
    for vs in room_vents:
        start.append(len(flat))
        flat += vs
    start.append(len(flat))
    assert len(flat) < 256
    table("VSTART", start)
    for k, nm in enumerate(("VL", "VT", "VR", "VB")):
        table(nm + "LO", [v[k] & 0xFF for v in flat]); table(nm + "HI", [v[k] >> 8 for v in flat])
    table("VKIND", [v[4] for v in flat])
    open(os.path.join(OUT, "data.inc"), "w").write("\n".join(L) + "\n")

    print("\n".join(names))
    print(f"bank 6 sprites {len(b6.data)} bytes, bank 7 sprites {len(b7.data)} bytes, "
          f"{len(images)} image slots")


if __name__ == "__main__":
    main()
