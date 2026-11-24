#!/usr/bin/env python3
"""Replacement pictures for the Mac's compact Macintosh object (macTsh, kind 43: srcRect (256, 209,
301, 267), 45 x 58 on the object sheet): a BBC Micro with a Cub monitor on top, and a C64 with a
1702 monitor on top.  Same footprint and base line as the Mac, drawn in 1 bit.

drawn(machine) -> (ink, mask): 58 x 45 arrays (ink 1 = black; mask 1 = part of the picture)
patch(art, machine) -> art with the sheet region replaced
usage: computer_art.py [outdir]   previews of both, alone and in room 1"""
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

W, H = 45, 58
FONT = {  # 3 x 5
    "R": ["##.", "#.#", "##.", "#.#", "#.#"], "E": ["###", "#..", "##.", "#..", "###"],
    "A": [".#.", "#.#", "###", "#.#", "#.#"], "D": ["##.", "#.#", "#.#", "#.#", "##."],
    "Y": ["#.#", "#.#", ".#.", ".#.", ".#."], ".": ["...", "...", "...", "...", ".#."],
    ">": ["#..", ".#.", "..#", ".#.", "#.."], "_": ["...", "...", "...", "...", "###"],
}


class Canvas:
    def __init__(self):
        self.c = np.full((H, W), -1, np.int8)      # -1 transparent, 0 white, 1 black

    def rect(self, x0, y0, x1, y1, v):             # inclusive
        self.c[y0:y1 + 1, x0:x1 + 1] = v

    def box(self, x0, y0, x1, y1, r=2, fill=0):
        """rounded box: fill inside, black outline (corners cut by r)"""
        for y in range(y0, y1 + 1):
            for x in range(x0, x1 + 1):
                dx = min(x - x0, x1 - x)
                dy = min(y - y0, y1 - y)
                if dx + dy < r:
                    continue                       # corner cut
                edge = x in (x0, x1) or y in (y0, y1) or dx + dy == r
                self.c[y, x] = 1 if edge else fill

    def text(self, s, x, y, v):
        for ch in s:
            for r, row in enumerate(FONT[ch]):
                for i, p in enumerate(row):
                    if p == "#":
                        self.c[y + r, x + i] = v
            x += 4

    def dot(self, x, y, v=1, size=1):
        self.c[y:y + size, x:x + size] = v


def monitor(c, text, cub):
    """the monitor on top, y 0-42: a rounded case, the tube behind a bezel, the controls below,
    and the flat plinth it stands on (no neck: it sits straight on the computer)"""
    c.box(3, 0, 41, 38, r=3 if cub else 4)
    c.box(6, 3, 38, 31, r=2 if cub else 4)
    c.rect(8, 5, 36, 29, 1)
    for x, y in ((8, 5), (36, 5), (8, 29), (36, 29)):
        c.c[y, x] = 0
    text(c)
    c.dot(8, 34, 1, 2)                              # power light
    for x in range(14 if cub else 12, 27, 2 if cub else 3):    # vents / speaker grille
        c.rect(x, 34, x, 36, 1)
    c.box(31, 33, 35, 36, r=1)                      # two knobs
    c.box(36, 33, 40, 36, r=1)
    c.rect(1, 39, 43, 42, 1)                        # the plinth: a flat slab a little wider than the case
    c.rect(2, 40, 42, 41, 0)


def wedge(c, y0, y1, keys):
    """the micro seen from a little above the front: the sloped keyboard foreshortened as a
    trapezoid (y0 .. y1-1, wider at the bottom), then the shallow front face (y1 .. 57)"""
    for y in range(y0, y1):
        inset = max(0, (y1 - 1 - y) // 3 + 1)
        c.rect(inset, y, 44 - inset, y, 0)
        c.c[y, inset] = 1
        c.c[y, 44 - inset] = 1
    c.rect(2, y0, 42, y0, 1)                       # the back edge, under the plinth
    c.rect(0, y1, 44, 57, 1)                       # the front face
    c.rect(1, y1 + 1, 43, 56, 0)
    keys(c)


def bbc():
    c = Canvas()

    def screen(c):
        c.text(">", 11, 10, 0)
        c.text("_", 15, 10, 0)
        c.text(">", 11, 18, 0)
        c.text("_", 15, 18, 0)
        for x in (20, 22, 24):
            c.dot(x, 11, 0)
        c.rect(20, 19, 27, 19, 0)
    monitor(c, screen, cub=True)

    def keys(c):
        c.rect(3, 42, 41, 43, 1)                   # the black strip with the ten function keys
        for x in range(5, 40, 4):
            c.c[43, x] = 0
        for y, off in ((45, 0), (47, 2), (49, 1)):    # the keys, fine: dots in rows
            for x in range(3 + off, 42, 3):
                c.c[y, x] = 1
                c.c[y, x + 1] = 1
        c.rect(14, 51, 30, 51, 1)                  # the space bar
        c.dot(40, 54, 1, 2)                        # a light on the front
        c.rect(4, 54, 9, 55, 1)                    # the badge plate
        c.rect(5, 55, 8, 55, 0)
    wedge(c, 41, 53, keys)
    return c.c


def c64():
    c = Canvas()

    def screen(c):
        c.text("READY.", 11, 10, 0)
        c.rect(11, 19, 13, 23, 0)
    monitor(c, screen, cub=False)

    def keys(c):
        for y, off in ((43, 0), (45, 2), (47, 1), (49, 0)):    # the keys
            for x in range(3 + off, 33, 3):
                c.c[y, x] = 1
                c.c[y, x + 1] = 1
        c.rect(9, 51, 24, 51, 1)                   # the space bar
        for y in (43, 45, 47, 49):                 # the four function keys, right
            c.rect(36, y, 41, y, 1)
        for y in range(54, 56, 1):                 # the rainbow stripes on the front
            pass
        for y in (54, 56):
            c.rect(3, y, 14, y, 1)
        c.dot(40, 54, 1, 2)                        # the power light
    wedge(c, 41, 53, keys)
    return c.c


def ellipse(cx, cy, rx, ry):
    yy, xx = np.mgrid[0:H, 0:W]
    return ((xx - cx) / rx) ** 2 + ((yy - cy) / ry) ** 2 <= 1.0


def outline(c, shape, ink=1, fill=0):
    """shape (bool): white inside, ink on its edge"""
    p = np.pad(shape, 1)
    inner = p[1:-1, 1:-1] & p[:-2, 1:-1] & p[2:, 1:-1] & p[1:-1, :-2] & p[1:-1, 2:]
    c.c[shape] = fill
    c.c[shape & ~inner] = ink


# the BBC Computer Literacy Project owl: a dot-matrix on a checkerboard lattice (a dot where
# column + row is even), 17 columns x 21 rows; the dots are about 1.55 lattice steps across, so
# diagonal neighbours overlap.  Columns of each row, read off the logo.
OWL_ROWS = [
    [0, 2, 4, 6, 8, 10, 12, 14, 16], [1, 7, 9, 15], [0, 4, 8, 12, 16], [3, 5, 11, 13],
    [0, 4, 12, 16], [1, 7, 9, 15], [0, 2, 8, 14, 16], [1, 3, 13],
    [0, 2, 4, 6, 8, 10, 12, 16], [1, 3, 5, 7], [0, 2, 4, 6, 8, 16], [1, 3, 5, 7],
    [2, 4, 6, 8, 16], [3, 5, 7, 9], [4, 6, 8, 10, 16], [5, 7, 9, 11],
    [6, 8, 10, 12, 16], [7, 11, 13], [6, 10, 14, 16], [1, 3, 5, 7, 9, 11, 15], [16],
]


def owl():
    """the owl logo on a white plaque (the logo wants a plain ground: bare dots are lost against the
    dithered wall), standing on the table like the Mac"""
    rad = 1.9
    pitch = (W - 8 - 2 * rad) / 16
    yy, xx = np.mgrid[0:H, 0:W]
    ink = np.zeros((H, W), bool)
    x0 = (W - (16 * pitch + 2 * rad)) / 2 + rad
    y0 = (H - (20 * pitch + 2 * rad)) / 2 + rad
    for r, cols in enumerate(OWL_ROWS):
        for col in cols:
            cx, cy = x0 + col * pitch, y0 + r * pitch
            ink |= (xx + 0.5 - cx) ** 2 + (yy + 0.5 - cy) ** 2 <= rad * rad
    c = Canvas()
    c.box(0, 0, W - 1, H - 1, r=2)
    c.c[ink] = 1
    return c.c


def outline_mask(shape):
    """shape dilated by one pixel (8 neighbours)"""
    p = np.pad(shape, 1)
    out = shape.copy()
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            out |= p[1 + dy:1 + dy + H, 1 + dx:1 + dx + W]
    return out


def pet():
    """a Commodore PET 2001: the screen above, the calculator keyboard and the built-in cassette
    deck below"""
    c = Canvas()
    c.box(1, 0, 43, 33, r=3)                             # the screen housing
    c.box(5, 4, 39, 29, r=3)
    c.rect(7, 6, 37, 27, 1)
    for x, y in ((7, 6), (37, 6), (7, 27), (37, 27)):
        c.c[y, x] = 0
    c.text("READY.", 10, 10, 0)
    c.rect(10, 19, 12, 23, 0)
    c.box(0, 34, 44, 57, r=2)                            # the lower body
    c.rect(1, 36, 43, 36, 1)
    for r_, y in enumerate((39, 43, 47, 51)):            # the keys: little squares in rows
        for x in range(3 + (r_ % 2) * 2, 29, 3):
            c.rect(x, y, x + 1, y + 1, 1)
    c.box(32, 38, 42, 54, r=1)                           # the cassette deck
    c.rect(34, 40, 40, 45, 1)                            # its window
    c.rect(35, 41, 39, 44, 0)
    c.dot(36, 42, 1, 2)
    c.dot(38, 42, 1, 2)
    c.rect(34, 49, 40, 49, 1)
    c.rect(34, 51, 40, 51, 1)
    return c.c


def acorn():
    """a literal acorn: the scaly cap with its stalk, the smooth nut tapering to a point"""
    c = Canvas()
    yy, xx = np.mgrid[0:H, 0:W]
    cx = 22
    cap = (((xx + 0.5 - cx) / 18.0) ** 2 + ((yy + 0.5 - 24.0) / 15.0) ** 2 <= 1.0) & (yy <= 24)
    t = np.clip((yy - 24.0) / 33.0, 0, 1)
    half = 16.0 * np.sqrt(np.clip(1.0 - t ** 1.8, 0, 1))
    nut = (yy >= 24) & (yy <= 56) & (np.abs(xx + 0.5 - cx) <= half)
    stalk = (xx >= cx - 1) & (xx <= cx + 1) & (yy >= 2) & (yy <= 10)
    stalk |= (xx >= cx) & (xx <= cx + 3) & (yy >= 1) & (yy <= 3)           # the little bend at the top
    outline(c, cap | nut | stalk)
    c.rect(cx - 19, 24, cx + 18, 25, 1)                                      # the rim of the cap
    for row, y in enumerate(range(11, 24, 3)):                               # the scales: rows of little vees
        for x in range(cx - 16 + (row % 2) * 2, cx + 17, 4):
            if cap[y, x] and cap[y + 1, x + 1]:
                c.c[y, x] = 1
                c.c[y + 1, x + 1] = 1
                c.c[y, x + 2] = 1
    for y in range(27, 55):                                                  # shading on the right of the nut
        for x in range(cx + 3, cx + 17):
            if nut[y, x] and c.c[y, x] == 0 and (x + y) % 2 == 0 and x > cx + 4 + (y - 27) // 6 - 2:
                c.c[y, x] = 1
    for y in range(29, 41):                                                  # the highlight: a clear stripe
        c.c[y, cx - 9 - (y - 29) // 4] = 0
        c.c[y, cx - 8 - (y - 29) // 4] = 0
    return c.c


def logo(name):
    """a logo plaque from art/<name>.png (tools/logo_plaque.py)"""
    import logo_plaque
    return logo_plaque.plaque(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "art", name + ".png"))


MACHINES = {"bbc": acorn, "acorn_logo": lambda: logo("acorn"), "c64": lambda: logo("commodore"), "owl": lambda: logo("owl"),
            "bbc_micro": bbc, "c64_micro": c64, "pet": pet, "owl_lattice": owl}


def drawn(machine):
    c = MACHINES[machine]()
    return (c == 1).astype(np.uint8), (c >= 0).astype(np.uint8)


def patch(art, machine):
    """art (render_room.load_art) with the compact Mac's place on the sheets replaced"""
    import render_room as rr
    l, t, r, b = rr.SRC[43]
    ink, mask = drawn(machine)
    out = dict(art)
    out[128] = art[128].copy()
    out[129] = art[129].copy()
    out[128][t:b, l:r] = ink
    out[129][t:b, l:r] = mask
    return out


def main():
    import render_room as rr
    import house
    from PIL import Image
    outdir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "build", "art")
    os.makedirs(outdir, exist_ok=True)
    art = rr.load_art()
    h = house.parse(os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "Houses", "The House"))
    room = h["rooms"][0]                                  # room 1: the Mac on the table
    panels, sprites = [], []
    for name in ("mac", "bbc", "c64"):
        a = art if name == "mac" else patch(art, name)
        img = rr.compose(room, a, lights_out=False)[0]
        crop = img[130:250, 150:270]
        panels.append(1 - np.kron(crop, np.ones((4, 4), np.uint8)))
        l, t, r, b = rr.SRC[43]
        s = np.where(a[129][t:b, l:r] == 1, 1 - a[128][t:b, l:r], 0.5)
        sprites.append(np.kron(s, np.ones((8, 8))))
    pad = np.ones((480, 8))
    Image.fromarray((np.hstack([panels[0], pad, panels[1], pad, panels[2]]) * 255).astype(np.uint8)).save(
        os.path.join(outdir, "computers_in_room.png"))
    row = np.hstack([sprites[0], np.full((464, 16), 0.5), sprites[1], np.full((464, 16), 0.5), sprites[2]])
    Image.fromarray((row * 255).astype(np.uint8)).save(os.path.join(outdir, "computers.png"))
    print("written to", outdir)


if __name__ == "__main__":
    main()
