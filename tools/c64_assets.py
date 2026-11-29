#!/usr/bin/env python3
"""C64 assets for source/platform/c64 -> build/c64/:
  c64_data.inc  ROW3 (the clean room is no longer a column table: cell rows, platform.inc ROOMBASE)
  SPRITES       hardware sprite data, 64 bytes per sprite (63 used, 24 x 21 hires):
                glideRct 0-9, four sprites each: black left, black right, white left,
                white right (the Mac draws the glider through its mask: black and
                white pixels inside the mask, so two one-colour layers); then
                shadoRct 0-1, two sprites each (all black).
ROOMBASE must match source/platform/c64/platform.inc."""
import os
import sys

import struct

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_data as md  # noqa: E402
import render_room as rr  # noqa: E402

OUT = os.path.join(md.ROOT, "build", "c64")
ROOMBASE = 0x3100                # the clean room in cell rows (platform.inc CLEAN_ROWS): 43 x 64 x 8 = 22,016 bytes -> $3100-$86FF


def sprite_pair(bits):
    """bits: h x 48 (h <= 21) 0/1 -> two 64-byte hires sprites (left, right)"""
    out = []
    for half in (0, 1):
        s = bytearray(64)
        for y in range(bits.shape[0]):
            row = np.packbits(bits[y, half * 24:half * 24 + 24])
            s[y * 3:y * 3 + 3] = bytes(row)
        out.append(bytes(s))
    return out


WIN0, WIN1 = 0x0580, 0x1800      # the stretch of the load buffer ($8D80-$9FFF) that nothing touches after a build
LOADBUF = 0x8800
R_LIT, R_DARK, R_ITEMS = 16, 21, 26      # core.inc: offset (3 bytes), then length (2)
DATA = os.path.join(OUT, "data")


def room_file(pair, slot, sheet, masks):
    """One room's file for the C64 from a pair file of make_data.py.  Layout (offsets from the file start,
    which is loaded at $8800): the record; the play-time data in the window WIN0 .. WIN1 (items block, then
    the cycle block, then the picture tables and pictures: all of it is still there while the room is played);
    the overlays (needed only during the build) from WIN1.  The record's offsets are patched."""
    import bbc_assets as ba
    rec = bytearray(pair[slot * 256:(slot + 1) * 256])
    if rec[0] == 0xFF:                                   # no art: nothing else
        return bytes(rec)
    rd = lambda o, n: int.from_bytes(rec[o:o + n], "little")
    lit = pair[rd(R_LIT, 3):rd(R_LIT, 3) + rd(R_LIT + 3, 2)]
    dark = pair[rd(R_DARK, 3):rd(R_DARK, 3) + rd(R_DARK + 3, 2)]
    ioff, ilen = rd(R_ITEMS, 3), rd(R_ITEMS + 3, 2)
    items = pair[ioff:ioff + ilen]
    cyc_n = pair[ioff + ilen]
    cyc = bytearray(pair[ioff + ilen:ioff + ilen + 12 + 18 * cyc_n])
    got = ba.room_images(pair, slot, sheet, masks, 0)
    images = got[1] if got else []
    mirror = mirror_rect(cyc)
    win = bytearray()
    pos = WIN0
    items_at = pos
    win += items
    cyc_at = WIN0 + len(win)
    win += cyc
    tab_at = WIN0 + len(win)
    if images:
        _, _, cbase, shredi = got
        addr = LOADBUF + tab_at + 24 + 4 * len(images)
        chdr, pics = bytearray(), bytearray()
        for wb, b in images:
            chdr += bytes([wb, 0, addr & 0xFF, addr >> 8])
            pics += b
            addr += len(b)
        win += bytes(cbase) + bytes(shredi) + bytes(chdr) + bytes(pics)
        struct.pack_into("<H", win, cyc_at - WIN0 + 1, LOADBUF + tab_at)       # the cycle block's picture tables
    assert WIN0 + len(win) <= WIN1, f"play-time data {len(win)} bytes, the window holds {WIN1 - WIN0}"
    assert mirror or WIN0 + len(win) <= MARKWIN_OFF, f"play-time data {len(win)} bytes run into the vent markers' code"
    assert not has_enemies(rec) or WIN0 + len(win) <= ANWIN_OFF, f"room with enemies: {len(win)} bytes of data run into the code"
    out = bytearray(WIN1)
    out[:256] = rec
    out[WIN0:WIN0 + len(win)] = win
    if mirror:
        assert not has_enemies(rec), "a room with a mirror and enemies: mirror.s and the enemies' code share the window"
        assert WIN0 + len(win) <= MIRCACHE_OFF, f"room with a mirror: {len(win)} bytes of data run into its cache"
        ml, mt, mr, mb = mirror
        for i in range(80):                              # MIRCOLM: byte column i - 8, pixel bits inside MIRL .. MIRR - 1
            x0 = (i - 8) * 8
            out[MIRCOLM_OFF + i] = sum(0x80 >> b for b in range(8) if ml <= x0 + b < mr)
    rec[R_ITEMS:R_ITEMS + 3] = items_at.to_bytes(3, "little")
    p = WIN1
    rec[R_LIT:R_LIT + 3] = p.to_bytes(3, "little")
    out += lit
    p += len(lit)
    rec[R_DARK:R_DARK + 3] = p.to_bytes(3, "little")
    out += dark
    out[:256] = rec
    return bytes(out), len(win)


ANWIN_OFF = 0x1000                                       # the enemies' code in a room file: $9800 (platform.inc ANWIN)
# a room with a mirror uses that part of the window for the reflection (platform.inc MIRCACHE, MIRCOLM, MIRWIN)
MIRCACHE_OFF, MIRCOLM_OFF, MIRWIN_OFF = 0x0960, 0x1220, 0x1270
SNDWIN_OFF = 0x1580                                      # the sound engine and scripts (platform.inc SNDWIN $9D80)
MARKWIN_OFF = 0x1400                                     # the vent markers' code (platform.inc MARKWIN), not in a mirror room


def has_enemies(rec):
    return rec[0] != 0xFF and 0 < rec[12] < 0x80          # R_ANNUM


def mirror_rect(cyc):
    """the cycle block's mirror (core cycles.s CYINIT: flags byte 3 bit 1, then l t r b, 16 bits each) or None"""
    if len(cyc) < 12 or not cyc[3] & 2:
        return None
    return struct.unpack_from("<4h", cyc, 4)


def has_mirror(data):
    """a finished room file (record offsets patched): its cycle block follows the items block"""
    if data[0] == 0xFF:
        return False
    ioff = int.from_bytes(data[R_ITEMS:R_ITEMS + 3], "little")
    ilen = int.from_bytes(data[R_ITEMS + 3:R_ITEMS + 5], "little")
    return mirror_rect(data[ioff + ilen:ioff + ilen + 12]) is not None


BUILD_OFF = 0x3000                                       # the room build's code: $B800 (platform.inc BUILDWIN)


def add_code(data):
    """a room file with its code: the room build's (build/c64/BUILDWIN.bin, linked from core rooms.s / cycles.s) in
    every file, the enemies' (ANWIN.bin, core anim.s) in the play-time window when the room has enemies"""
    out = bytearray(data)
    if has_enemies(data):
        code = open(os.path.join(OUT, "ANWIN.bin"), "rb").read()
        assert ANWIN_OFF + len(code) <= MARKWIN_OFF, f"enemy code {len(code)} bytes run into the marker code"
        out[ANWIN_OFF:ANWIN_OFF + len(code)] = code
    if has_mirror(data):
        code = open(os.path.join(OUT, "MIRWIN.bin"), "rb").read()
        assert MIRWIN_OFF + len(code) <= WIN1, f"mirror code {len(code)} bytes"
        out[MIRWIN_OFF:MIRWIN_OFF + len(code)] = code
        sig = code[SNDWIN_OFF - MIRWIN_OFF]                  # (sound.s SNDROOM: this byte must not be its signature)
        assert sig != open(os.path.join(OUT, "SNDWIN.bin"), "rb").read()[0], "mirror code byte = the sound signature"
    else:
        if data[0] != 0xFF:
            code = open(os.path.join(OUT, "MARKWIN.bin"), "rb").read()
            assert MARKWIN_OFF + len(code) <= SNDWIN_OFF, f"marker code {len(code)} bytes run into the sound window"
            out[MARKWIN_OFF:MARKWIN_OFF + len(code)] = code
        code = open(os.path.join(OUT, "SNDWIN.bin"), "rb").read()     # the sound engine + scripts (sound.s)
        assert SNDWIN_OFF + len(code) <= WIN1, "sound window"
        assert not any(out[SNDWIN_OFF:SNDWIN_OFF + len(code)]), "the sound window is not free in this room file"
        out += bytes(max(0, SNDWIN_OFF - len(out)))
        out[SNDWIN_OFF:SNDWIN_OFF + len(code)] = code
    code = open(os.path.join(OUT, "BUILDWIN.bin"), "rb").read()
    assert len(data) <= BUILD_OFF, f"room file {len(data)} bytes runs into the build code"
    assert BUILD_OFF + len(code) <= 0x4000 - 0x0800 + 0x0800 and BUILD_OFF + len(code) <= 0x3800, "build code"
    out += bytes(BUILD_OFF - len(out)) + code
    return bytes(out)


def room_files():
    """build/c64/data/G<house><room - 1>: one file per room (the BBC's are pairs)"""
    import bbc_assets as ba
    art = rr.load_art()
    sheet, masks = art[128], rr.sprite_masks(art)
    os.makedirs(DATA, exist_ok=True)
    for f in os.listdir(DATA):
        os.remove(os.path.join(DATA, f))
    worst = 0
    for k, nr in ba.houses():
        for g in range((nr + 1) // 2):
            pair = open(os.path.join(md.ROOT, "build", "data", f"G{k}{g:02d}"), "rb").read()
            for slot in range(min(2, nr - 2 * g)):
                got = room_file(pair, slot, sheet, masks)
                data, w = got if isinstance(got, tuple) else (got, 0)
                worst = max(worst, w)
                open(os.path.join(DATA, f"G{k}{2 * g + slot:02d}"), "wb").write(data)
    return worst


def main():
    os.makedirs(OUT, exist_ok=True)
    worst = room_files()
    art = rr.load_art()
    sheet, masks = art[128], art[129]
    spr = bytearray()
    for l, t, r, b in md.GLIDE:
        m = masks[t:b, l:r].astype(bool)
        s = sheet[t:b, l:r].astype(bool)
        assert r - l == 48 and b - t <= 21
        black = (m & s).astype(np.uint8)
        white = (m & ~s).astype(np.uint8)
        for d in sprite_pair(black) + sprite_pair(white):
            spr += d
    for l, t, r, b in md.SHADO:
        m = masks[t:b, l:r].astype(bool)
        s = sheet[t:b, l:r].astype(bool)
        for d in sprite_pair((m & s).astype(np.uint8)):
            spr += d
    # per 256-byte image an LZSA2 block (source/core/lzsa2.s), after a table of the blocks' offsets; padded
    # to $0800: the object code follows it at $D800 (link.cfg)
    import lzsa2
    blocks = [lzsa2.compress(bytes(spr[i:i + 256])) for i in range(0, len(spr), 256)]
    table, off = bytearray(), 2 * len(blocks)
    for b in blocks:
        table += struct.pack("<H", off)
        off += len(b)
    packed = bytes(table) + b"".join(blocks)
    assert len(packed) <= 0x800, len(packed)
    print(f"c64: sprite data {len(spr)} -> {len(packed)} bytes packed")
    open(os.path.join(OUT, "SPRITES"), "wb").write(packed.ljust(0x800, b"\0"))

    # the burning glider (glideRct 24-27, 48 x 36): as sprites, black layer / white layer, 21 lines in sprites 0-3
    # and the other 15 in 4-7 (8 x 64 bytes: black top L, R, white top L, R, black bottom L, R, white bottom L, R).
    # Only the right-facing pictures are kept: the left-facing ones are their mirror images (glideRct 26 is
    # exactly glideRct 24 mirrored, 27 differs from 25 mirrored by 2 mask pixels of 1,776).  BURN_RECTS[0], [1].
    import bbc_assets as ba
    import lzsa2 as lz
    bl = []
    for l, t, r, b in ba.BURN_RECTS[:2]:
        m = masks[t:b, l:r].astype(bool)
        sh = sheet[t:b, l:r].astype(bool)
        blob = b""
        for lo, hi in ((0, 21), (21, 36)):
            for layer in ((m & sh), (m & ~sh)):
                part = np.zeros((21, 48), np.uint8)
                part[:hi - lo] = layer[lo:hi]
                blob += b"".join(sprite_pair(part))
        assert len(blob) == 512
        bl.append(lz.compress(blob))
    # (the order above is black top, white top, black bottom, white bottom: the slots are in this order)
    tab = struct.pack("<2H", 4, 4 + len(bl[0]))
    open(os.path.join(OUT, "BURNSPR"), "wb").write(tab + bl[0] + bl[1])
    print(f"c64: BURNSPR {4 + len(bl[0]) + len(bl[1])} bytes")

    # the rubber band (sprite 6): per phase 7 rows of 2 bytes, black pixels only (16 bytes a phase)
    band = ["; generated by tools/c64_assets.py - do not edit", "BANDIMG:"]
    import bbc_assets as ba
    for l, t, r, b in ba.BAND_RECTS:
        px = (masks[t:b, l:r].astype(bool) & sheet[t:b, l:r].astype(bool)).astype(np.uint8)
        assert px.shape == (7, 16)
        rows = []
        for y in range(7):
            rows += [int("".join(map(str, px[y, 0:8])), 2), int("".join(map(str, px[y, 8:16])), 2)]
        rows += [0, 0]
        band.append("        .byte " + ",".join(f"${v:02X}" for v in rows))
    open(os.path.join(OUT, "band_data.inc"), "w").write("\n".join(band) + "\n")

    L = ["; generated by tools/c64_assets.py - do not edit", ".segment \"RODATA\""]

    def table(name, vals):
        L.append(f"{name}:")
        for i in range(0, len(vals), 16):
            L.append("        .byte " + ",".join(f"${v & 0xFF:02X}" for v in vals[i:i + 16]))

    table("ROW3", [(j // 3) & 7 for j in range(64)])     # sprite byte -> fade pattern row
    L.append(f"SPR_SHADOW = {len(md.GLIDE)}         ; block of the shadow sprites")
    L.append(".code")
    open(os.path.join(OUT, "c64_data.inc"), "w").write("\n".join(L) + "\n")
    print(f"c64: SPRITES {len(spr)} bytes, c64_data.inc written; biggest play-time data {worst} of {WIN1 - WIN0}")


if __name__ == "__main__":
    main()
