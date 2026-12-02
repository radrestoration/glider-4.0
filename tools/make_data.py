#!/usr/bin/env python3
"""Build the platform-independent game data for a house and the files it chains to
(houseRec.nextFile: The House -> The House 2; AdvanceAFile, G-PlaySetUp.p 552) (the
per-platform sprites and address tables: bbc_assets.py, c64_assets.py).

Outputs to build/data/ (k = house file in the chain, 0 = the one named):
  BG0..BG9   backgrounds PICT 200-209: 342 rows x 64 bytes, PackBits per row
  Gk00..     two rooms per file (DFS allows 31 files a side): room record of room
             2n+1 at 0, of room 2n+2 at 256, then their overlays / item blocks;
             offsets in the records are from the start of the group file.
             Loaded whole with OSFILE into main RAM (&3000) while the shadow
             screen is displayed, and kept there (cached) while its rooms are played.
  Hk         house header (HDR_SIZE bytes, loaded at source/core/vars.s HDR): rooms,
             next file follows (0/1), per room (40) ROOMBG, ROOMCOND, ROOMTILES (the
             8 tileOrder panels, 3 bits each, in 3 bytes)
  windows.json  per house file, per room: the window object (l, t, r, b, isOn) for the lightning, or null
  SCORES     the first file's high scores (houseRec hiScores / hiLevel / hiName /
             hiRoom), 20 x 56 bytes: score (4), rooms passed (2), name, room name
             (each a length byte + 24 characters)
  FONT       status strip font (tools/font.py)
  core_data.inc  FADEPAT (glider fade patterns), MAXROOMS for source/core

Room build at run time = arranged background (or all black when the lights are
out) + overlay.  The overlay is everything DrawAllObjects draws (G-PlayUtils.p
845), rendered here by render_room.compose, as runs of changed bytes per byte
column, coded like the backgrounds: byte = PackBits value XOR the final byte two
lines up (0 for lines 0-1: the 6502 reads the previous column's padding lines
342-343, which must be 0, or the platform's zero guard).
Overlay column stream: { skip (0-254 lines), len (0-255), PackBits for len bytes }
repeated, 255 ends the column; 64 columns.  Rooms whose background art is missing
(other houses' picture files) get $FF as background and no overlay.

ROOM RECORD (256 bytes, little-endian words)
  0 background 0-9 (PICT 200-209), $FF = missing art     1-8 tileOrder
  9 leftOpen  10 rightOpen  11 animateKind  12 animateNumber  13-14 animateDelay
  15 conditionCode (0 normal, 1 air off, 2 lights out)
  16-18 lit overlay offset in the group file, 19-20 length
  21-23 dark overlay offset, 24-25 length (0 = none)
  26-28 collectible item block offset, 29-30 length
  31 number of events (numberOObjects, minus one per painting: ExtractEventRects
     does nObjects := nObjects - 1 for a painting, so the room's last object takes
     no part in collisions - kept as in the original)
  32-33 Transport landing x (last celDct that is on: left, else 232)
  34-35 x when arriving by going up   (ScrollUp: last dnStar left + 64, else 232)
  36-37 x when arriving by going down (ScrollDown: last upStar left + 64, else 232)
  38 name length, 39-63 name (ASCII)
  64 + 12*i  event i: effect, object kind, left, top, right, bottom (signed words),
             param (word)
Item block: count, then per item: object index (1-16), byte column, top line (word),
  width (byte columns), height, then width*height bytes as drawn and width*height
  bytes with this item removed (both column-major).
"""
import json
import os
import struct
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import house as housemod  # noqa: E402
import render_room as rr  # noqa: E402
import font  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "build", "data")
LINES = 344
K_CEILING, K_FLOOR = 24, 325

# effect codes, G-Globals.p
IGNORE, CRASH, LIFT, DROP, MOVE, BURN, TURNL, TURNR, AWARD, EXTRA, SLIDE, TRICK, \
    ENERGIZE, BAND, PLAY, LIGHT, ZAP, AIRON, SHRED, TOGGLE, WEIGHT, SPILL, ASCEND, \
    DESCEND, STEAM = range(25)


# ------------------------------------------------------------------ coding
def packbits(data):
    out = bytearray()
    i, n = 0, len(data)
    while i < n:
        j = i
        while j + 1 < n and data[j + 1] == data[i] and j + 1 - i < 128:
            j += 1
        if j - i >= 2:                                   # run of 3..128
            out += bytes([257 - (j - i + 1), data[i]])
            i = j + 1
            continue
        k = i                                            # literals up to the next run of 3
        while k < n and k - i < 128 and not (k + 2 < n and data[k] == data[k + 1] == data[k + 2]):
            k += 1
        out += bytes([k - i - 1]) + bytes(data[i:k])
        i = k
    return bytes(out)


def unpackbits(data, n):
    out = bytearray()
    i = 0
    while len(out) < n:
        h = data[i]
        i += 1
        if h < 128:
            out += data[i:i + h + 1]
            i += h + 1
        elif h > 128:
            out += bytes([data[i]]) * (257 - h)
            i += 1
    assert len(out) == n
    return bytes(out), i


def pred2(b):
    b = np.frombuffer(bytes(b), np.uint8)
    e = b.copy()
    e[2:] ^= b[:-2]
    return bytes(e)


def colbytes(v):
    """342 x 512 bitmap (1 = black) -> 64 x 344 column-major bytes"""
    pad = np.zeros((LINES, 512), np.uint8)
    pad[:v.shape[0]] = v
    return np.packbits(pad, axis=1).T.copy()


def background_file(pict):
    """342 rows of 64 bytes, each row PackBits on its own (as in the Mac PICT, minus
    the PICT framing); the 6502 scatters each row into the room's byte columns"""
    rows = np.packbits(pict, axis=1)                 # 342 x 64
    data = b"".join(packbits(bytes(r)) for r in rows)
    raw, used = unpackbits(data, 342 * 64)
    assert raw == rows.tobytes() and used == len(data)
    assert len(data) <= 0x4000, "background must fit the bank 7 cache"
    return data


def overlay(final, base):
    """final, base: 64 x 344 bytes -> column run stream"""
    out = bytearray()
    assert not final[:, LINES - 2:].any(), "padding lines must stay white (OVERLAY reads them)"
    for c in range(64):
        f, b = final[c], base[c]
        d = np.nonzero(f != b)[0]
        runs = []
        if len(d):
            s = e = int(d[0])
            for y in d[1:]:
                y = int(y)
                if y - e <= 4:
                    e = y
                else:
                    runs.append((s, e + 1))
                    s = e = y
            runs.append((s, e + 1))
        y = 0
        for s, e in runs:
            while s - y > 254:
                out += bytes([254, 0])
                y += 254
            while e - s > 0:
                n = min(255, e - s)
                vals = bytes((int(f[yy]) ^ (int(f[yy - 2]) if yy >= 2 else 0)) for yy in range(s, s + n))
                out += bytes([s - y, n]) + packbits(vals)
                y = s = s + n
        out.append(255)
    out = bytes(out)
    assert apply_overlay(base, out) == final.tobytes()
    return out


def apply_overlay(base, ovl):
    """reference decoder (what the 6502 does); returns 64*344 bytes"""
    room = bytearray(base.tobytes())
    i = 0
    for c in range(64):
        y = 0
        col = c * LINES
        while True:
            skip = ovl[i]
            i += 1
            if skip == 255:
                break
            n = ovl[i]
            i += 1
            y += skip
            if n:
                vals, used = unpackbits(ovl[i:], n)
                i += used
                for k, v in enumerate(vals):
                    yy = y + k
                    room[col + yy] = v ^ (room[col + yy - 2] if yy >= 2 else 0)
                y += n
    return bytes(room)


# ------------------------------------------------------------------ rooms
def to_ascii(s):
    return s.replace("…", "...").replace("’", "'").replace("‘", "'") \
            .replace("“", '"').replace("”", '"').encode("ascii", "replace")


def events(room):
    """ExtractEventRects (G-PlayUtils.p 1532) for the static cases; returns a list of
    (effect, kind, (l, t, r, b), param) and the event count."""
    ev = []
    nev = room["nobj"]
    for o in room["objects"][:room["nobj"]]:
        k = o["kind"]
        t, l, b, r = o["rect"]
        a, on = o["amount"], o["isOn"]
        cx = (r + l) // 2
        rect, eff, par = (0, 0, 0, 0), IGNORE, 0
        if 1 <= k <= 6:
            rect = (l, t, r, b)
            if k in (1, 2, 3, 4, 6):
                eff = CRASH
            elif k == 5:
                eff, par = MOVE, a
        elif k == 8:
            rect, eff = (cx - 8, a, cx + 8, K_FLOOR), LIFT
        elif k == 9:
            rect, eff = (cx - 8, K_CEILING, cx + 8, a), DROP
        elif k == 10:
            if on:
                rect, eff = (cx - 8, K_CEILING, cx + 8, a), DROP
            else:
                rect, eff, par = (l, t, r, t + 8), MOVE, o["extra"]
        elif k == 12:
            rect, eff = (a, t + 10, l, t + 30), (TURNL if on else IGNORE)
        elif k == 13:
            rect, eff = (r, t + 10, a, t + 30), (TURNR if on else IGNORE)
        elif k in (16, 17, 19, 20, 21):                  # clock paper bnsRct battry rbrBnd
            eff = {16: AWARD, 17: EXTRA, 19: TRICK, 20: ENERGIZE, 21: BAND}[k]
            par = a
            rect = (l, t, r, b) if a >= 1 else (0, 0, 0, 0)
        elif k in (24, 26, 28):
            rect = (l, t, r, b)
            eff = {24: LIGHT, 26: AIRON, 28: TOGGLE}[k]
            par = a if k == 28 else 0
        elif k == 27:
            rect, eff = (l, t - 4, r, b - 12), (SHRED if on else IGNORE)
        elif k == 29:
            rect, eff = (l + 36, t + 24, l + 38, b - 56), PLAY
        elif k in (42, 43):
            rect, eff = (l, t, r, b), CRASH
        elif k == 44:
            rect, eff, par = (l + 32, t, r - 32, t + 8), ASCEND, a
        elif k == 45:
            rect, eff, par = (l + 32, b - 8, r - 32, b), DESCEND, a
        elif k in (40, 37, 41):                         # painting; FrameWindow / FrameMirror
            nev -= 1                                    # (nObjects - 1: the Mac's quirk, kept)
        elif k == 11:                                   # FrameCandle
            rect, eff, par = (cx - 12, a, cx + 4, t), BURN, b - 48
        elif k == 25:                                   # FrameOutlet: zaps when param = 1
            rect, eff = (l, t, r, b), ZAP
        elif k == 18:                                   # SetUpGrease
            if on:
                rect, eff = (l, t, r, b), SPILL
            else:
                rect, eff = (r, b - 5, a, b), SLIDE
        elif k in (32, 34):                             # FrameDrip, FrameBall
            rect, eff = (l, t, r, b), CRASH
        elif k == 33:                                   # ReadyToast
            rect, eff = (l + 3, b - 3, l + 35, b + 28), CRASH
        elif k == 35:                                   # ReadyFish
            rect, eff = (l + 8, t + 24, l + 24, t + 40), CRASH
        elif k == 36:                                   # ReadyTea: steamIt when it steams
            rect = (max(l - 128, 0), max(t - 128, K_CEILING), l, t)
        ev.append((eff, k, rect, par))
    return ev, nev


CYCLE_KINDS = (11, 18, 25, 32, 33, 34, 35, 36)    # candle grease outlet drip toastr ball fshBwl teaKtl
CYCLE_MAX = 14


def bounce_velocity(amount, reset):
    """FrameBall / ReadyToast / ReadyFish: the launch velocity (x32 units)"""
    t, v = (amount + 32) * 32, 0
    while True:
        v += 8
        t += v
        if t > reset:
            return -v


def cycles(room):
    """cycle objects (ExtractEventRects' Frame* / Ready* procedures) in object order:
    count, a 2-byte platform offset (0 here: bbc_assets.py points it at the room's
    pre-shifted pictures it appends to the BBC copy of the group file), then 18 bytes
    each: kind, event index, isOn, 0, x, y (where the picture is drawn first), p1..p5
    (int16, per kind - see source/core/cycles.s)"""
    out = bytearray()
    n = 0
    for i, o in enumerate(room["objects"][:room["nobj"]]):
        k = o["kind"]
        if k not in CYCLE_KINDS:
            continue
        t, l, b, r = o["rect"]
        a, on, ex = o["amount"], o["isOn"], o["extra"]
        x, y, p = l, t, [0] * 5
        if k == 11:
            x, y = l + 5, t - 12
        elif k == 25:
            p[0] = a
        elif k == 18:
            p[0], p[1], p[2] = a, b, r
        elif k == 32:
            p[0], p[1], p[2] = a * 32, b, b - t
        elif k == 33:
            x, y = l + 3, b - 3
            p[0] = (b - 3) * 32
            p[1], p[2], p[3], p[4] = bounce_velocity(a, p[0]), ex, a, t
        elif k == 34:
            p[0] = b * 32
            p[1], p[2] = bounce_velocity(a, p[0]), b - t
        elif k == 35:
            x, y = l + 8, t + 24
            p[0] = (t + 24) * 32
            p[1], p[2] = bounce_velocity(a, p[0]), ex
        elif k == 36:
            p[0] = a
        out += bytes([k, i, int(bool(on)), 0]) + struct.pack("<hh5h", x, y, *p)
        n += 1
    assert n <= CYCLE_MAX, f"{n} cycle objects in room '{room['name']}'"
    # header: count, platform offset (2), flags (bit 0: a window is open - the glider is blown
    # about; bit 1: a mirror; bit 2: a window), the mirror's rectangle l t r b (the object inset 5)
    flags, mir = 0, (0, 0, 0, 0)
    for o in room["objects"][:room["nobj"]]:
        t, l, b, r = o["rect"]
        if o["kind"] == 37:
            flags |= 4                      # a window (open or not): the lightning
            if o["isOn"]:
                flags |= 1
        if o["kind"] == 41:
            flags |= 2
            mir = (l + 5, t + 5, r - 5, b - 5)
    return bytes([n, 0, 0, flags]) + struct.pack("<4h", *mir) + bytes(out)


def item_bytes(v, rect):
    l, t, r, b = rect
    bx0, bx1 = l // 8, (r + 7) // 8
    cols = colbytes(v)
    return bx0, t, bx1 - bx0, b - t, cols[bx0:bx1, t:b].tobytes()


def build_room(room, art, ovl):
    rec = bytearray(256)
    pid = room["backPictID"]
    has_art = pid in art and 200 <= pid <= 209
    rec[0] = pid - 200 if has_art else 0xFF
    rec[1:9] = bytes(t & 0xFF for t in room["tileOrder"])
    rec[9], rec[10] = int(room["leftOpen"]), int(room["rightOpen"])
    rec[11] = room["animateKind"] & 0xFF
    rec[12] = room["animateNumber"] & 0xFF
    struct.pack_into("<H", rec, 13, min(room["animateDelay"], 0xFFFF))
    rec[15] = room["conditionCode"] & 0xFF
    info = {}
    if has_art:
        objs = room["objects"][:room["nobj"]]
        coll = [i for i, o in enumerate(objs) if o["kind"] in rr.COLLECT and o["amount"] > 0]

        def compose_without(skip):
            r2 = dict(room)
            r2["objects"] = [dict(o, amount=0) if i in skip else o for i, o in enumerate(objs)]
            return rr.compose(r2, art, lights_out=False)[0]

        base = colbytes(rr.background(room, art))
        final_all = compose_without(set())
        final_none = compose_without(set(coll))
        lit = overlay(colbytes(final_none), base)
        struct.pack_into("<I", rec, 16, len(ovl))    # 4 bytes: 19 is rewritten next
        struct.pack_into("<H", rec, 19, len(lit))
        ovl += lit
        if room["conditionCode"] == 2:
            dark_final = rr.compose(room, art, lights_out=True)[0]
            dark = overlay(colbytes(dark_final), colbytes(np.ones((342, 512), np.uint8)))
            struct.pack_into("<I", rec, 21, len(ovl))
            struct.pack_into("<H", rec, 24, len(dark))
            ovl += dark
            info["dark"] = len(dark)
        items = bytearray([len(coll)])
        for i in coll:
            t, l, b, r = objs[i]["rect"]
            rect = (max(l, 0), max(t, 0), min(r, 512), min(b, 342))
            bx, y, w, h, with_b = item_bytes(final_all, rect)
            _, _, _, _, without_b = item_bytes(compose_without({i}), rect)
            items += bytes([i + 1, bx]) + struct.pack("<H", y) + bytes([w, h]) + with_b + without_b
        struct.pack_into("<I", rec, 26, len(ovl))
        struct.pack_into("<H", rec, 29, len(items))
        ovl += items
        ovl += cycles(room)             # right after the items (cycles.s finds it there)
        info["lit"], info["items"] = len(lit), len(items)
    ev, nev = events(room)
    rec[31] = max(nev, 0)
    duct, up, down = 232, 232, 232
    for o in room["objects"][:16]:                       # Transport / ScrollUp / ScrollDown scan all 16
        t, l, b, r = o["rect"]
        if o["kind"] == 10 and o["isOn"]:
            duct = l
        if o["kind"] == 45:
            up = l + 64
        if o["kind"] == 44:
            down = l + 64
    struct.pack_into("<hhh", rec, 32, duct, up, down)
    name = to_ascii(room["name"])[:25]
    rec[38] = len(name)
    rec[39:39 + len(name)] = name
    for i, (eff, k, (l, t, r, b), par) in enumerate(ev[:16]):
        struct.pack_into("<BBhhhhH", rec, 64 + 12 * i, eff, k & 0xFF, l, t, r, b, par & 0xFFFF)
    return bytes(rec), info


# ------------------------------------------------------------------ sprites
GLIDE = [(0, 0, 48, 20), (0, 21, 48, 41), (0, 42, 48, 62), (0, 63, 48, 83),
         (208, 0, 256, 20), (208, 21, 256, 41), (208, 42, 256, 62), (208, 63, 256, 83),
         (208, 84, 256, 104), (208, 105, 256, 125)]          # glideRct 0-9
SHADO = [(256, 0, 304, 11), (256, 12, 304, 23)]              # shadoRct 0-1


def fade_patterns(masks):
    """glideRct 10-16 (right) / 17-23 (left) = glider mask AND an 8x8 pattern anchored
    at the sprite's top left (checked: one stray pixel in level 11 is the only
    exception).  Returns [side][level][row] bytes, MSB = sprite x 0 mod 8."""
    out = []
    for x0, g in ((414, masks[0:20, 0:48]), (463, masks[42:62, 0:48])):
        side = []
        for y0 in (53, 74, 95, 116, 137, 158, 179):
            m = masks[y0:y0 + 20, x0:x0 + 48]
            rows = []
            for r in range(8):
                bits = [0] * 8
                for x in range(48):
                    for yy in (r, r + 8, r + 16):
                        if yy < 20 and g[yy, x] and m[yy, x]:
                            bits[x % 8] = 1
                rows.append(sum(b << (7 - i) for i, b in enumerate(bits)))
            side.append(rows)
        out.append(side)
    return out


MAXROOMS = 40
HDR_SIZE = 2 + 5 * MAXROOMS
MAXCHAIN = 9                    # house files in one chain (one digit in the file names)


def chain(first):
    """the house files from `first`, following nextFile ('' / 'nil' ends it)"""
    out, name = [], first
    while name and name != "nil" and name not in [n for n, _ in out]:
        out.append((name, housemod.parse(os.path.join(ROOT, "Houses", name))))
        name = out[-1][1]["nextFile"]
    assert len(out) <= MAXCHAIN, f"{len(out)} house files in the chain"
    return out


def window_of(room):
    """the room's window for the lightning (FrameWindow; the last window object wins, as windowRgn): its
    boundRect l t r b and isOn, or None (platform data: build/data/windows.json, the BBC's bbc_assets.py)"""
    w = None
    for o in room["objects"][:room["nobj"]]:
        if o["kind"] == 37:
            t, l, b, r = o["rect"]
            w = [l, t, r, b, int(bool(o["isOn"]))]
    return w


def tiles(order):
    """tileOrder (8 panels 0-7) -> 3 bytes, panel 0 in the low bits"""
    assert all(0 <= t <= 7 for t in order), order
    v = sum(t << (3 * i) for i, t in enumerate(order))
    return bytes([v & 0xFF, (v >> 8) & 0xFF, v >> 16])


def header(h, has_next, art):
    """house header: per-room tables known before the group file is loaded (the
    room build loads the background first; the C64 has one load buffer for both)"""
    rooms = h["rooms"][:h["nrooms"]]
    rbg = [(r["backPictID"] - 200) if (r["backPictID"] in art and 200 <= r["backPictID"] <= 209) else 0xFF
           for r in rooms]
    pad = MAXROOMS - len(rooms)
    out = bytes([len(rooms), int(has_next)]) + bytes(rbg + [0xFF] * pad) \
        + bytes([r["conditionCode"] & 0xFF for r in rooms] + [0] * pad) \
        + b"".join(tiles(r["tileOrder"]) for r in rooms) + bytes(3 * pad)
    assert len(out) == HDR_SIZE
    return out


def scores(path):
    """houseRec hiScores (8), hiLevel (88), hiName (128), hiRoom (648): string[24] = 26
    bytes each in the file (house.py)"""
    d = open(path, "rb").read()
    out = bytearray()
    for i in range(20):
        sc = struct.unpack(">i", d[8 + 4 * i:12 + 4 * i])[0]
        lv = struct.unpack(">h", d[88 + 2 * i:90 + 2 * i])[0]
        out += struct.pack("<iH", sc, lv & 0xFFFF)
        for base in (128, 648):
            s = d[base + 26 * i:base + 26 * i + 26]
            t = to_ascii(s[1:1 + s[0]].decode("mac_roman"))[:24]
            out += bytes([len(t)]) + t + bytes(24 - len(t))
    assert len(out) == 20 * 56
    return bytes(out)


# Every house (the BBC's house discs, 2026-12-01; user: all the houses, a menu, BBC first): the first file of each
# chain, in the title menu's order.  Duplicates left out: House of the Rising Sun 1 (= House of the Rising Sun).
CHAINS = ["The House", "Mad House", "Glass House", "Hands-off House", "House Full of Stuff",
          "House Full of Stuff Next Door", "House of Doom", "House of the Rising Sun", "Lumpy's Home", "Usher House",
          "Combo House"]
ALL_OUT = os.path.join(OUT, "houses")


def build_all(art):
    """build/data/houses/<c>/ per chain c: R<k><rr> one room per file (the record at 0, its data after it), H<k>,
    SCORES (the chain's first file's high scores), windows.json, kinds.json, chain.json (the files' names)"""
    sizes = {}
    for c, hname in enumerate(CHAINS):
        d = os.path.join(ALL_OUT, str(c))
        os.makedirs(d, exist_ok=True)
        for f in os.listdir(d):
            os.remove(os.path.join(d, f))
        houses = chain(hname)
        wins, kinds, biggest = {}, {}, 0
        for k, (name, h) in enumerate(houses):
            for r, room in enumerate(h["rooms"][:h["nrooms"]]):
                ovl = bytearray(256)
                rec, info = build_room(room, art, ovl)
                ovl[0:256] = rec
                assert len(ovl) <= 0x2800, f"{name} room {r + 1}: {len(ovl)} bytes"
                biggest = max(biggest, len(ovl))
                open(os.path.join(d, f"R{k}{r:02d}"), "wb").write(bytes(ovl))
            open(os.path.join(d, f"H{k}"), "wb").write(header(h, k + 1 < len(houses), art))
            wins[k] = [window_of(r) for r in h["rooms"][:h["nrooms"]]]
            kinds[k] = [sorted({o["kind"] for o in r["objects"][:r["nobj"]]}) for r in h["rooms"][:h["nrooms"]]]
        open(os.path.join(d, "SCORES"), "wb").write(scores(os.path.join(ROOT, "Houses", hname)))
        for fn, obj in (("windows.json", wins), ("kinds.json", kinds), ("chain.json", [n for n, _ in houses])):
            with open(os.path.join(d, fn), "w") as f:
                json.dump(obj, f)
        sizes[hname] = (len(houses), sum(h["nrooms"] for _, h in houses), biggest)
    for hname, (nf, nr, big) in sizes.items():
        print(f"  {hname}: {nf} files, {nr} rooms, biggest room file {big} bytes")


def main():
    if sys.argv[1:2] == ["--all"]:
        build_all(rr.load_art())
        return
    hname = sys.argv[1] if len(sys.argv) > 1 else "The House"
    os.makedirs(OUT, exist_ok=True)
    art = rr.load_art()
    houses = chain(hname)

    for p in range(200, 210):
        open(os.path.join(OUT, f"BG{p - 200}"), "wb").write(background_file(art[p]))

    for f in os.listdir(OUT):
        if f[:1] in "GH" and f[1:].isdigit():
            os.remove(os.path.join(OUT, f))
    biggest = 0
    wins, kinds = {}, {}
    for k, (name, h) in enumerate(houses):
        for g in range(0, h["nrooms"], 2):
            ovl = bytearray(512)
            recs = []
            for room in h["rooms"][g:g + 2]:
                rec, info = build_room(room, art, ovl)
                recs.append(rec)
            for i, rec in enumerate(recs):
                ovl[i * 256:(i + 1) * 256] = rec
            assert len(ovl) <= 0x2800, "group file must fit the load buffer (BBC: &3000-&57FF)"
            biggest = max(biggest, len(ovl))
            open(os.path.join(OUT, f"G{k}{g // 2:02d}"), "wb").write(bytes(ovl))
        open(os.path.join(OUT, f"H{k}"), "wb").write(header(h, k + 1 < len(houses), art))
        wins[k] = [window_of(r) for r in h["rooms"][:h["nrooms"]]]
        kinds[k] = [sorted({o["kind"] for o in r["objects"][:r["nobj"]]}) for r in h["rooms"][:h["nrooms"]]]
    open(os.path.join(OUT, "SCORES"), "wb").write(scores(os.path.join(ROOT, "Houses", hname)))
    with open(os.path.join(OUT, "windows.json"), "w") as f:
        json.dump(wins, f)
    with open(os.path.join(OUT, "kinds.json"), "w") as f:      # (the C64's room files: which sounds a room needs)
        json.dump(kinds, f)
    print(f"chain: {', '.join(n for n, _ in houses)}; biggest group file {biggest} bytes")

    L = ["; generated by tools/make_data.py - do not edit (shared by all platforms)",
         f"MAXROOMS = {MAXROOMS}", f"HDR_SIZE = {HDR_SIZE}", ".segment \"RODATA\""]
    fp = fade_patterns(art[129])
    L.append("FADEPAT:              ; side*56 + level*8 + row, MSB = leftmost pixel")
    flat = [b for side in fp for lvl in side for b in lvl]
    for k in range(0, len(flat), 16):
        L.append("        .byte " + ",".join(f"${v:02X}" for v in flat[k:k + 16]))
    open(os.path.join(OUT, "core_data.inc"), "w").write("\n".join(L) + "\n")
    open(os.path.join(OUT, "FONT"), "wb").write(font.font_bytes())

    sizes = {f: os.path.getsize(os.path.join(OUT, f)) for f in sorted(os.listdir(OUT)) if not f.endswith(".inc")}
    print(f"house '{hname}': " + ", ".join(f"{k} {v}" for k, v in sizes.items()))


if __name__ == "__main__":
    main()
