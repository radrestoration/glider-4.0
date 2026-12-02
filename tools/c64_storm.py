#!/usr/bin/env python3
"""The windows' lightning for the C64 (source/platform/c64/storm.s): the Mac's three bolts per window, made here.

The Mac (G-PlayUtils.p FrameWindow) makes three bolts when a room with a window is set up: the panes (windowRgn, two
rectangles: bbc_assets.panes), their union tempRect, tempInt = its height div 7; bolt i: joint 0 at (left +
Randomize(width), top), joint j = 1..7 at (joint[j-1].x + Randomize(4 tempInt) - 2 tempInt, top + tempInt * j),
drawn again until left < x < right.  DrawFlipScene draws a bolt with PenSize(2, 2): LineTo each joint, Move(0, 2)
after each, clipped to the panes - the pixels as the BBC's far7.s draws them (sim_test.py bolt_model): every pen
position of a Bresenham walk (x by sx, y down), 2 x 2 pixels, inside a pane.

The C64 has no room for the BBC's line drawing in the window rooms' files, so the three bolts are made here, once,
with a random generator seeded per room (a room's bolts are the same on every visit; the Mac makes new ones each
time), and stored as one run of pixels per line of the union: (x - union left (9 bits: the second byte's bit 7 is bit 8), pixels), 0 pixels = none.  Each
line of a bolt is one run (checked): the pen's two lines come from neighbouring steps of one segment, and the next
segment starts two lines lower (Move(0, 2))."""
import random


def joints(top_bot, rng):
    (l1, t1, r1, b1), (l2, t2, r2, b2) = top_bot
    l, t, r, b = min(l1, l2), min(t1, t2), max(r1, r2), max(b1, b2)
    ti = (b - t) // 7
    out = []
    for _ in range(3):
        j = [(l + rng.randrange(r - l), t)]
        for k in range(1, 8):
            while True:
                x = j[-1][0] + rng.randrange(ti * 4) - ti * 2
                if l < x < r:
                    break
            j.append((x, ti * k + t))
        out.append(j)
    return out, (l, t, r, b)


def pixels(top_bot, j):
    """the bolt's pixels (room x, y): PenSize(2, 2) along each segment, Move(0, 2), clipped to the panes"""
    out = set()

    def pen(x, y):
        for yy in (y, y + 1):
            for l, t, r, b in top_bot:
                if t <= yy < b:
                    for xx in (x, x + 1):
                        if l <= xx <= r - 1:
                            out.add((xx, yy))
                    break
    bx, by = j[0]
    for k in range(1, 8):
        x1, y1 = j[k]
        dx, sx = abs(x1 - bx), (1 if x1 >= bx else -1)
        dy = max(y1 - by, 0)
        n = max(dx, dy)
        err = n // 2
        x, y = bx, by
        while True:
            pen(x, y)
            if n == 0:
                break
            n -= 1
            if dx >= dy:
                x += sx
                err -= dy
                if err < 0:
                    y += 1
                    err += dx
            else:
                y += 1
                err -= dx
                if err < 0:
                    x += sx
                    err += dy
        bx, by = x1, y1 + 2
    return out


def runs(px, union):
    """per line of the union (top .. bottom - 1): (x - left: 9 bits, pixels), one run a line"""
    l, t, r, b = union
    out = []
    for y in range(t, b):
        xs = sorted(x for x, yy in px if yy == y)
        if not xs:
            out.append((0, 0))
            continue
        assert xs[-1] - xs[0] + 1 == len(xs), f"line {y}: two runs"
        assert 0 <= xs[0] - l < 512 and len(xs) < 128
        out.append((xs[0] - l, len(xs)))
    return out


def storm_data(win, seed):
    """-> (bytes, info): the header (union left, top: words; lines; the panes' cells for HAL_REFRESH: column, cells,
    line (word), lines), then the three bolts' runs, 2 bytes a line"""
    import bbc_assets as ba
    tb = ba.panes(win)
    rng = random.Random(seed)
    js, union = joints(tb, rng)
    l, t, r, b = union
    n = b - t
    assert 0 < n < 256
    c0, c1 = l // 8, (r - 1) // 8
    out = bytearray([l & 255, l >> 8, t & 255, t >> 8, n, c0, c1 - c0 + 1, t & 255, t >> 8, n])
    bolts = []
    for j in js:
        px = pixels(tb, j)
        bolts.append(px)
        for x0, k in runs(px, union):
            out += bytes([x0 & 255, k | (x0 >> 8) << 7])      # (storm.s: bit 7 of the second byte = bit 8 of x)
    return bytes(out), dict(panes=tb, union=union, joints=js, pixels=bolts)


if __name__ == "__main__":
    import json
    import os
    import sys
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    import make_data as md
    w = json.load(open(os.path.join(md.ROOT, "build", "data", "windows.json")))
    for k, rooms in w.items():
        for i, win in enumerate(rooms):
            if win:
                d, info = storm_data(win, 1000 * int(k) + i + 1)
                print(f"house {k} room {i + 1}: {len(d)} bytes, union {info['union']}")
