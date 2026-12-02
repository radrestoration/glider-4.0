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

import json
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
ROOT_DATA = os.path.join(OUT, "data")    # build/c64/data/<chain>/G<house file><room - 1>
BUILD_OFF = 0x3000                       # the room build's code: $B800 (platform.inc BUILDWIN)


def inc_consts():
    """the window's addresses (platform.inc): name -> value"""
    import re
    out = {}
    for line in open(os.path.join(md.ROOT, "source", "platform", "c64", "platform.inc")):
        m = re.match(r"(\w+)\s*=\s*\$([0-9A-Fa-f]+)", line)
        if m:
            out[m.group(1)] = int(m.group(2), 16)
    return out


C = inc_consts()
# the code modules' slots in the window, as file offsets (start, end): the room's data goes round them
def _slots():
    o = lambda n: C[n] - LOADBUF
    return {"snd": (o("SNDWIN"), WIN1), "mir": (o("MIRCACHE"), o("SNDWIN")), "mark": (o("MARKWIN"), o("SNDWIN")),
            "an": (o("ANWIN"), o("MIRCACHE")), "light": (o("LIGHTWIN"), o("ANWIN"))}


SLOTS = _slots()
MIRCOLM_OFF, MIRCACHE_OFF, SNDTAB_OFF = C["MIRCOLM"] - LOADBUF, C["MIRCACHE"] - LOADBUF, C["SNDTAB"] - LOADBUF


class DoesNotFit(Exception):
    pass


def has_enemies(rec):
    return rec[0] != 0xFF and 0 < rec[12] < 0x80          # R_ANNUM


def mirror_rect(cyc):
    """the cycle block's mirror (core cycles.s CYINIT: flags byte 3 bit 1, then l t r b, 16 bits each) or None"""
    if len(cyc) < 12 or not cyc[3] & 2:
        return None
    return struct.unpack_from("<4h", cyc, 4)


def storm_seed(chain, house, room):
    """the bolts' random seed (tools/c64_storm.py): a room's bolts are the same on every build"""
    return 1000 * house + room + (chain * 100000)


# the sounds a room's objects can make (the core's SOUND calls: object kinds as G-Globals.p): clock 5, paper Guitar 1,
# bonus rectangle Whistle, battery Energize, bands Guitar 2 (pickups.s PICKSND), candle Yeow (burning), guitar Strum,
# teakettle, shredder, thermostat / power switch Blower On, switches Click, grease, outlet Zap, drip, toaster Launch /
# Land, ball Bounce, window Thunder
SOUND_BY_KIND = {16: [5], 17: [10], 19: [13], 20: [9], 21: [12], 11: [8], 29: [15], 36: [25], 27: [20], 26: [3],
                 28: [3, 18], 24: [18], 18: [14], 25: [24], 32: [7], 33: [22, 23], 34: [4], 37: [17]}
SOUND_GLOBAL = [1, 2, 11, 21, 26, 29, 30]           # Awww, Beam In, Fire Band, Score Tick, Little Tick, music, bass


class Gaps:
    """the window's free stretches (file offsets): best fit"""

    def __init__(self, used):
        self.g, p = [], WIN0
        for a, b in sorted(used):
            if a > p:
                self.g.append([p, a])
            p = max(p, b)
        if p < WIN1:
            self.g.append([p, WIN1])

    def put(self, size, what=""):
        fit = [g for g in self.g if g[1] - g[0] >= size]
        if not fit:
            raise DoesNotFit(f"{what} ({size} bytes)")
        g = min(fit, key=lambda g: g[1] - g[0])
        g[0] += size
        return g[0] - size

    def free(self):
        return sum(b - a for a, b in self.g)


def room_window(pair, sheet, masks, ctx):
    """One room's file for the C64 from a room file of make_data.py (record, then its data).  Layout (offsets from
    the file start, which is loaded at $8800): the record; the play-time window WIN0 .. WIN1 (all of it is still
    there while the room is played): the code modules' slots (the room's own: tools/c64_assets.py add_code fills
    them), the mirror's clip masks, and the room's data round them - the items block with the cycle block after
    it, the picture tables, each picture, the lightning's bolts, the sound scripts, best fit; the overlays
    (needed only during the build) from WIN1.  The record's offsets are patched.
    ctx: kinds (the objects' kinds), transport (Transport takes the glider here), window (the panes' rectangle
    or None), seed.  -> (file, layout: {"bolts": address, "scripts": {id: address}, "extra": ids not made here})"""
    import bbc_assets as ba
    import c64_sound
    import c64_storm
    rec = bytearray(pair[:256])
    if rec[0] == 0xFF:                                   # no art: nothing else
        return bytes(rec), {}
    rd = lambda o, n: int.from_bytes(rec[o:o + n], "little")
    lit = pair[rd(R_LIT, 3):rd(R_LIT, 3) + rd(R_LIT + 3, 2)]
    dark = pair[rd(R_DARK, 3):rd(R_DARK, 3) + rd(R_DARK + 3, 2)]
    ioff, ilen = rd(R_ITEMS, 3), rd(R_ITEMS + 3, 2)
    items = pair[ioff:ioff + ilen]
    play_items, build_items = split_items(items)
    cyc_n = pair[ioff + ilen]
    cyc = bytearray(pair[ioff + ilen:ioff + ilen + 12 + 18 * cyc_n])
    got = ba.room_images(pair, 0, sheet, masks, 0)
    images = got[1] if got else []
    mirror, enemies, window = mirror_rect(cyc), has_enemies(rec), bool(cyc[3] & 4)
    used = [SLOTS["snd"]]
    used.append(SLOTS["mir"] if mirror else SLOTS["mark"])
    if enemies:
        used.append(SLOTS["an"])
    if window:
        used.append(SLOTS["light"])
    gaps = Gaps(used)
    out = bytearray(BUILD_OFF)
    out[:256] = rec
    # the pieces, the biggest first (they need the room; the sound scripts take what is left)
    pieces = [("items", len(play_items) + len(cyc))]
    if images:
        pieces.append(("tables", len(got[2]) + len(got[3]) + 4 * len(images)))
        pieces += [(("pic", i), len(b)) for i, (wb, b) in enumerate(images)]
    bolts = None
    if window:
        assert ctx["window"], "the flags say a window, windows.json has none"
        bolts, _ = c64_storm.storm_data(ctx["window"], ctx["seed"])
        pieces.append(("bolts", len(bolts)))
    at = {}
    for what, size in sorted(pieces, key=lambda p: -p[1]):
        at[what] = gaps.put(size, f"{what}")
    out[at["items"]:at["items"] + len(play_items)] = play_items
    cyc_at = at["items"] + len(play_items)
    if images:
        tab = bytearray(got[2]) + bytes(got[3])
        chdr = bytearray()
        for i, (wb, b) in enumerate(images):
            a = LOADBUF + at[("pic", i)]
            chdr += bytes([wb, 0, a & 0xFF, a >> 8])
            out[at[("pic", i)]:at[("pic", i)] + len(b)] = b
        tab += chdr
        out[at["tables"]:at["tables"] + len(tab)] = tab
        struct.pack_into("<H", cyc, 1, LOADBUF + at["tables"])           # the cycle block's picture tables
    out[cyc_at:cyc_at + len(cyc)] = cyc
    if mirror:
        ml, mt, mr, mb = mirror
        for i in range(80):                              # MIRCOLM: byte column i - 8, pixel bits inside MIRL .. MIRR - 1
            x0 = (i - 8) * 8
            out[MIRCOLM_OFF + i] = sum(0x80 >> b for b in range(8) if ml <= x0 + b < mr)
    if window:
        out[at["bolts"]:at["bolts"] + len(bolts)] = bolts
    # the sound scripts: the ones the room can make must fit, then as many others as do, in c64_sound.PRIORITY order
    scripts, _ = SCRIPTS()
    rel = set(SOUND_GLOBAL) | {n for kd in ctx["kinds"] for n in SOUND_BY_KIND.get(kd, [])}
    if enemies:
        rel |= {6, 19}
    if ctx["transport"]:
        rel.add(16)
    addr = {}
    for n in [n for n in c64_sound.PRIORITY if n in rel] + [n for n in c64_sound.PRIORITY if n not in rel]:
        if n in c64_sound.COMMON or (n == 17 and not window):
            continue
        sc = scripts[n]
        try:
            a = gaps.put(len(sc), f"sound {n}")
        except DoesNotFit:
            if n in rel:
                raise
            continue
        out[a:a + len(sc)] = sc
        addr[n] = LOADBUF + a
    rec[R_ITEMS:R_ITEMS + 3] = at["items"].to_bytes(3, "little")
    rec[R_ITEMS + 3:R_ITEMS + 5] = len(play_items).to_bytes(2, "little")
    p = WIN1
    if p + len(lit) + len(dark) + len(build_items) > BUILD_OFF:
        raise DoesNotFit(f"the overlays: the file is {p + len(lit) + len(dark) + len(build_items)} bytes, the build code starts at {BUILD_OFF}")
    rec[R_LIT:R_LIT + 3] = p.to_bytes(3, "little")
    out[p:p + len(lit)] = lit
    p += len(lit)
    rec[R_DARK:R_DARK + 3] = p.to_bytes(3, "little")
    out[p:p + len(dark)] = dark
    p += len(dark)
    out[p:p + len(build_items)] = build_items                  # (core rooms.s ITEMS_R finds them behind the dark overlay)
    out[:256] = rec
    lay = {"bolts": LOADBUF + at["bolts"] if window else 0, "scripts": addr,
           "extra": sorted(set(c64_sound.IDS) - rel - set(addr) - {17} - set(c64_sound.COMMON))}
    return bytes(out), lay


def split_items(items):
    """the items block (count, then per item: object index, bx, y lo, y hi, w, h, the 'with' bytes, the 'without' bytes:
    w * h each) -> (the play-time block: headers + 'without' bytes, the build's: headers + 'with' bytes)"""
    if not items:
        return b"", b""
    play, build, p = bytearray([items[0]]), bytearray([items[0]]), 1
    for _ in range(items[0]):
        n = items[p + 4] * items[p + 5]
        hdr = items[p:p + 6]
        play += hdr + items[p + 6 + n:p + 6 + 2 * n]
        build += hdr + items[p + 6:p + 6 + n]
        p += 6 + 2 * n
    assert p == len(items)
    return bytes(play), bytes(build)


def has_mirror(data):
    """a finished room file (record offsets patched): its cycle block follows the items block"""
    if data[0] == 0xFF:
        return False
    ioff = int.from_bytes(data[R_ITEMS:R_ITEMS + 3], "little")
    ilen = int.from_bytes(data[R_ITEMS + 3:R_ITEMS + 5], "little")
    return mirror_rect(data[ioff + ilen:ioff + ilen + 12]) is not None


def has_window(data):
    """the cycle block's flags (core cycles.s CYINIT: byte 3 bit 2, STORMFLAG): the room has a window"""
    if data[0] == 0xFF:
        return False
    ioff = int.from_bytes(data[R_ITEMS:R_ITEMS + 3], "little")
    ilen = int.from_bytes(data[R_ITEMS + 3:R_ITEMS + 5], "little")
    return bool(data[ioff + ilen + 3] & 4)


LAYOUT = {}


def layout_of(chain, name):
    if not LAYOUT:
        LAYOUT.update(json.load(open(os.path.join(OUT, "layout.json"))))
    return LAYOUT[f"{chain}/{name}"]


def add_code(data, name, chain=0):
    """a room file with its code (the program has to be assembled): the room build's (build/c64/BUILDWIN.bin, linked
    from core rooms.s / cycles.s) in every file, in the window's slots the enemies' (ANWIN.bin, core anim.s), the
    lightning's (LIGHTWIN.bin, storm.s), the mirror's (MIRWIN.bin) or the vent markers' (MARKWIN.bin) and the sound
    engine's (SNDWIN.bin) with the room's script table (name: the file's, G<house><room - 1>)"""
    import c64_sound
    out = bytearray(data)
    if data[0] == 0xFF:
        return bytes(out)
    lay = layout_of(chain, name)

    def put(slot, code, what):
        lo, hi = SLOTS[slot]
        assert len(code) <= hi - lo, f"{what}: {len(code)} bytes in a slot of {hi - lo}"
        assert not any(out[lo:lo + len(code)]), f"{name}: the {what} slot is not free"
        out[lo:lo + len(code)] = code

    rd = lambda f: open(os.path.join(OUT, f), "rb").read()
    if has_window(data):
        code = bytearray(rd("LIGHTWIN.bin"))
        o = symbol("STHSRC") + 1 - C["LIGHTWIN"]
        code[o:o + 2] = struct.pack("<H", lay["bolts"])
        put("light", bytes(code), "lightning")
    if has_enemies(data):
        put("an", rd("ANWIN.bin"), "enemies")
    if has_mirror(data):
        code = rd("MIRWIN.bin")
        lo = C["MIRWIN"] - LOADBUF
        assert lo + len(code) <= SLOTS["mir"][1], f"mirror code {len(code)} bytes"
        out[lo:lo + len(code)] = code
    else:
        put("mark", rd("MARKWIN.bin"), "vent markers")
    eng = rd("SNDWIN.bin")
    lo = C["SNDWIN"] - LOADBUF
    assert len(eng) <= SNDTAB_OFF - lo, f"sound engine {len(eng)} bytes"
    assert not any(out[lo:lo + SLOTS["snd"][1] - lo]), f"{name}: the sound slot is not free"
    out[lo:lo + len(eng)] = eng
    addr = {int(n): a for n, a in lay["scripts"].items()}          # (JSON: string keys)
    com = symbol("SNDCOM")                      # the music: every room's (sound.s SNDCOM)
    scripts, _ = SCRIPTS()
    for n in c64_sound.COMMON:
        addr[n] = com
        com += len(scripts[n])
    endb = SNDTAB_OFF + 2 * len(c64_sound.IDS)
    out[endb] = c64_sound.END
    for i, n in enumerate(c64_sound.IDS):
        struct.pack_into("<H", out, SNDTAB_OFF + 2 * i, int(addr.get(n, LOADBUF + endb)) - 1)
    code = rd("BUILDWIN.bin")
    assert BUILD_OFF + len(code) <= 0x3800, "build code"
    out += code
    return bytes(out)


_SCRIPTS = None
_SYMS = {}


def symbol(name):
    """a label's value in the linked C64 program (build/c64/glider.dbg)"""
    if not _SYMS:
        import re
        for line in open(os.path.join(OUT, "glider.dbg")):
            m = re.match(r'sym\s.*name="(\w+)".*val=0x([0-9A-F]+)', line)
            if m:
                _SYMS[m.group(1)] = int(m.group(2), 16)
    return _SYMS[name]


def SCRIPTS():
    global _SCRIPTS
    if _SCRIPTS is None:
        import c64_sound
        _SCRIPTS = c64_sound.scripts()
    return _SCRIPTS


def transport_targets(d):
    """the rooms (per house file) that Transport (an E_MOVE event's parameter) takes the glider to: {k: set}"""
    out = {}
    for f in os.listdir(d):
        if f[0] != "R":
            continue
        rec = open(os.path.join(d, f), "rb").read()[:256]
        if rec[0] == 0xFF:
            continue
        for i in range(rec[31]):
            ev = rec[64 + 12 * i:76 + 12 * i]
            if ev[0] == 4:                              # E_MOVE: the destination room (a word)
                out.setdefault(int(f[1]), set()).add(ev[10] | ev[11] << 8)
    return out


def chain_dir(c):
    return os.path.join(md.ALL_OUT, str(c))


def room_files(chains=None, verbose=False):
    """build/c64/data/<chain>/G<house><room - 1>: one file per room (the BBC's are pairs), without the code (add_code
    puts it in once the program is assembled); layout.json.  -> {chain: None, or why it does not fit: the first room
    that does not}"""
    art = rr.load_art()
    sheet, masks = art[128], rr.sprite_masks(art)
    layout, verdict = {}, {}
    for c in (range(len(md.CHAINS)) if chains is None else chains):
        d = chain_dir(c)
        out_dir = os.path.join(ROOT_DATA, str(c))
        os.makedirs(out_dir, exist_ok=True)
        for f in os.listdir(out_dir):
            os.remove(os.path.join(out_dir, f))
        names = json.load(open(os.path.join(d, "chain.json")))
        wins = json.load(open(os.path.join(d, "windows.json")))
        kinds = json.load(open(os.path.join(d, "kinds.json")))
        trans = transport_targets(d)
        why = []
        for k in range(len(names)):
            nr = open(os.path.join(d, f"H{k}"), "rb").read()[0]
            for r in range(nr):
                pair = open(os.path.join(d, f"R{k}{r:02d}"), "rb").read()
                ctx = dict(kinds=kinds[str(k)][r], transport=r + 1 in trans.get(k, ()), window=wins[str(k)][r],
                           seed=storm_seed(c, k, r + 1))
                name = f"G{k}{r:02d}"
                try:
                    data, lay = room_window(pair, sheet, masks, ctx)
                except (DoesNotFit, AssertionError) as e:
                    why.append(f"{names[k]} room {r + 1}: {e}")
                    continue
                open(os.path.join(out_dir, name), "wb").write(data)
                layout[f"{c}/{name}"] = lay
        verdict[c] = why[0] if why else None
        if verbose:
            print(f"  {md.CHAINS[c]}: " + (f"{len(why)} rooms do not fit, e.g. {why[0]}" if why else "every room fits"))
    json.dump(layout, open(os.path.join(OUT, "layout.json"), "w"))
    import re
    json.dump([[c, md.CHAINS[c], re.sub(r"[^a-z0-9]+", "-", md.CHAINS[c].lower()).strip("-")]
               for c in sorted(verdict) if verdict[c] is None], open(os.path.join(OUT, "houses.json"), "w"))
    return verdict


def main():
    os.makedirs(OUT, exist_ok=True)
    verdict = room_files(verbose=True)
    worst = 0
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
