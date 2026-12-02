#!/usr/bin/env python3
"""BBC Master assets: pre-shifted sprites for sideways bank 6 and the address
tables of source/platform/bbc (screen rows, clean-room columns, sprite directory).

Outputs to build/bbc/: SPR6, bbc_data.inc, BURN, Gknn (BBC copies of build/data's
group files), disc/ (the packed disc files: Gknn and B0-B9 = BG0-BG9, LZSA2 - see
lzsa2.py; each is loaded to end at &5800 and unpacked by source/core/lzsa2.s)
SPR6: per image (glideRct 0-9, shadoRct 0-1, 8 shifts each) the column-trimmed
keep/data bytes (sprite_image.sprite_image), plus each image's per-column
(top, count) descriptor, all in the bank; then the unshifted rubber band (BANDSRC).
Clean room: column-major, 344 lines per byte column, columns 0-39 in bank 4,
40-63 in bank 5, both from &8002 (&8000-&8001 = zero guard).

Cycle objects (candle flames, outlets, grease, drips, toast, ball, fish): their
pictures never move sideways, so each room's set is pre-shifted for where it sits and
appended to the BBC copy of the group file, as a chunk list the game copies into the
picture cache at room entry (main.s HAL_ROOMREADY): bank 5 &BF98-&BFFF (CBASE, SHREDI, CHDR)
and bank 4 &B5C2-&BFFF (the pictures, above room columns 0-39; 2,622 bytes, the biggest room needs 2,522).  The room's cycle
block header (make_data.cycles) gets the list's file offset.
  chunk list: [bank, addr lo, addr hi, len lo, len hi, bytes...]..., 0
  CBASE (&BF98, 16 bytes): per cycle slot, cache image of its kind's picture 0
    (picture p = CBASE + p, the order of source/core/cycles.s FRAMEOF); CBASE[14]:
    the enemies' picture 0 (ANIM_PICS order = source/core/anim.s DA_FRAME)
  SHREDI (&BFA8, 8 bytes): per x & 7, cache image of the shredded glider ($FF: none)
    (shredIt: drawn at the shredder's eventRect.left + 12, so one shift per shredder)
  CHDR (&BFB0, 4 bytes per image, at most CACHE_MAX): W, bank, addr lo, addr hi;
    at addr: W (top, count) pairs, then the column bytes (sprite_image.sprite_image).
    Images 0-2 are the rubber band (main.s BANDINIT / BANDMAKE, shifted at runtime
    from BANDSRC), 3 the floating score (render.s FLOATMAKE); the room's start at
    BAND_IMGS.
BURN: the burning glider (glideRct 24-27, 8 shifts each: 9.6 KB), loaded at boot into
the Master's shadow RAM &3000-&57FF (unused: only &5800-&7FFF is the shadow screen).
  &3000: per image (frame * 8 + shift) W, addr lo, addr hi, length / 2; images from
  &3080 as in the cache.  The renderer copies one at a time to bank 5 (main.s BURNBUF).
"""
import json
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_data as md  # noqa: E402
import sprite_image as mm  # noqa: E402
import lzsa2  # noqa: E402
import render_room as rr  # noqa: E402

OUT = os.path.join(md.ROOT, "build", "bbc")
BANK4_COLS = 40
LOADBUF_MAX = 0x2800            # main RAM &3000-&57FF
CBASE, SHREDI, CHDR, CACHE_MAX, BAND_IMGS = 0xBF60, 0xBF70, 0xBF78, 34, 4   # the most a room needs: 4 + 30
CACHE7 = (0x9D00, 0xA3F0)       # bank 7 pictures: after FAR7's code (+ room for the house files' loader)
WININFO = 0xA3F0                # bank 7: the window's panes (platform.inc), above FAR7
ANBASE_SLOT = 14                # CBASE[14]: the room's enemy picture 0 (platform.inc ANBASE)
# enemies (source/core/anim.s: picture order, and why each is stored at one shift)
ANIM_PICS = {
    0: [((48, 0, 112, 22), 0), ((304, 0, 368, 22), 0)],                      # dart, crushed
    1: [((160, 33 * k, 192, 33 * k + 32), (k & 1) * 4) for k in range(8)]
       + [((304, 276, 336, 308), 0), ((304, 276, 336, 308), 4)],             # copter, crushed
    2: [((112, 229, 144, 261), 0), ((112, 262, 144, 294), 0), ((112, 295, 144, 327), 0),
        ((304, 309, 336, 341), 0)],                                          # balloon, popped
}
R_ANKIND, R_ANNUM = 11, 12
BAND_RECTS = [(192, 155, 208, 162), (192, 163, 208, 170), (192, 171, 208, 178)]  # bandRct
CACHE5 = (CHDR + 4 * CACHE_MAX, 0xC000)       # bank 5 pictures: none any more (the sound engine has the room)
CACHE4 = (0x8002 + BANK4_COLS * md.LINES, 0xC000)
R_ITEMS, R_NEV, R_EV = 26, 31, 64     # source/core/core.inc
E_SHRED = 18
BURN_RECTS = [(256, t, 304, t + 36) for t in (24, 61, 98, 135)]   # glideRct 24-27
SHRED_RECT = (256, 172, 304, 208)       # DoSpecial shredding: bottom h lines of this
# Mac srcRect[] (G-Initialize.p InitAllOtherGlobalVars) of the cycle pictures, in
# FRAMEOF order per objectIs kind
CYCLE_PICS = {
    11: [(144, 189, 160, 201), (144, 202, 160, 214), (144, 215, 160, 227)],    # candle 48-50
    25: [rr.SRC[25], (160, 290, 192, 315), (160, 316, 192, 341)],             # outlet 25 51 52
    18: [rr.SRC[18], (112, 169, 144, 198), (112, 199, 144, 228)],             # grease 18 58 59
    32: [(192, 0, 208, 13), (192, 14, 208, 27), (192, 28, 208, 41),
         (192, 42, 208, 55), (192, 56, 208, 70)],                           # drip 53-57
    33: [(304, 84 + 32 * i, 336, 115 + 32 * i) for i in range(6)],           # toast 60-65
    34: [rr.SRC[34]],                                                       # ball
    35: [(144, 109 + 17 * i, 160, 125 + 17 * i) for i in range(4)],          # fish 66-69
}
AT_EVENT = (32, 33, 34, 35)     # drawn at eventRect[tiedTo].left (else at the block's x)


def houses():
    """[(k, rooms)] for the house files H0, H1, ... in build/data"""
    out, k = [], 0
    while os.path.exists(os.path.join(md.ROOT, "build", "data", f"H{k}")):
        out.append((k, open(os.path.join(md.ROOT, "build", "data", f"H{k}"), "rb").read()[0]))
        k += 1
    return out


# ---- disc layout (make_disc.py uses the same): which side (drive 0 / 2) holds each
# house file's groups + header, and each background.  Side 0 always: !BOOT, TITLE (+ screens), GAME,
# BOOTI, SPR6, B5, BURN, SCORES, GOVER, house 0.
SIDE_SECTORS = 798              # 800 less the catalogue
SIDE_FILES = 31
RESERVE = {"GLIDER": 0x2200, "GOVER": 0x2800, "TITLE": 0x3000}      # not built yet when this runs


def secs(n):
    return (n + 255) // 256


DISC = os.path.join(OUT, "disc")
PACKEND = 0x5800                # packed files end here (platform.inc)


BGEND = 0x7A00                  # a packed background is loaded to end here (main screen RAM), then copied to bank 7
BGMAX = 0x1800                  # bank 7 &A6D0-&BECF holds it (platform.inc BGPACK; the decoder at &BED0)
HALFMAX = 0x2600                # one half unpacked: &5800-&7DFF (platform.inc BGSRC; &7E00 is BGROWS)


def bg_file(d):
    """a background (342 rows, each PackBits on its own) as two independently packed halves, split at a block of
    8 rows: [block B of the split, length of half 1 (2)] half 1, half 2, length of it all (2).  The 6502 unpacks
    one half at a time into main RAM (the screen), so the clean room is scattered from there."""
    starts, pos = [], 0
    for _ in range(342):
        starts.append(pos)
        out = 0
        while out < 64:
            h = d[pos]
            pos += 1
            if h < 128:
                pos += h + 1
                out += h + 1
            elif h > 128:
                pos += 1
                out += 257 - h
    assert pos == len(d)
    best = None
    for b in range(1, 43):
        cut = starts[8 * b]
        worst = max(cut, len(d) - cut)
        if best is None or worst < best[0]:
            best = (worst, b, cut)
    worst, b, cut = best
    assert worst <= HALFMAX, f"background half {worst} bytes"
    c1, c2 = lzsa2.compress(d[:cut]), lzsa2.compress(d[cut:])
    body = bytes([b, len(c1) & 255, len(c1) >> 8]) + c1 + c2
    assert len(body) <= BGMAX - 2, f"packed background {len(body)} bytes"
    return body + bytes([len(body) & 255, len(body) >> 8])


def pack_files():
    """build/bbc/Gknn and build/data/BGn -> build/bbc/disc/Gknn, Bn (packed)"""
    os.makedirs(DISC, exist_ok=True)
    for f in os.listdir(DISC):
        os.remove(os.path.join(DISC, f))
    for n in range(10):
        d = open(os.path.join(md.ROOT, "build", "data", f"BG{n}"), "rb").read()
        open(os.path.join(DISC, f"B{n}"), "wb").write(bg_file(d))


def layout():
    """-> {"G<k>": drive, "BG<n>": drive}, files per side"""
    def size(*p):
        if p[0] == "bbc" and p[1][0] == "G":
            p = ("bbc", "disc", p[1])
        if p[0] == "data" and p[1].startswith("BG"):
            p = ("bbc", "disc", "B" + p[1][2:])
        return os.path.getsize(os.path.join(md.ROOT, "build", *p))
    side = {0: [0, 0], 2: [0, 0]}           # sectors, files
    fixed = [RESERVE["GLIDER"], RESERVE["GOVER"], 0x200, size("bbc", "SPR6"),
        0x1700, size("bbc", "BURN"), size("data", "SCORES"), 64, 0x100,   # .., DEC7
        RESERVE["TITLE"], 0x600, 0xF00, 0x1500, 0x400,   # TITLE, TMENU, THELP (both pages), TABOUT, TSPR
        0x500, 0xC00]                                    # TCLOSE, TCSPR
    side[0] = [sum(secs(n) for n in fixed), len(fixed)]
    items = []
    for k, nr in houses():
        files = [f"G{k}{g:02d}" for g in range((nr + 1) // 2)]
        sz = sum(secs(size("bbc", f)) for f in files) + secs(HDR)
        items.append((sz, len(files) + 1, f"G{k}"))
    for n in range(10):
        items.append((secs(size("data", f"BG{n}")), 1, f"BG{n}"))
    where = {}
    for sz, nf, key in sorted(items, reverse=True):
        for d in sorted(side, key=lambda d: side[d][0]):
            if side[d][0] + sz <= SIDE_SECTORS and side[d][1] + nf <= SIDE_FILES:
                side[d][0] += sz
                side[d][1] += nf
                where[key] = d
                break
        else:
            raise ValueError(f"disc full: {key}")
    return where, side


HDR = 2 + 5 * 40                # make_data.HDR_SIZE


def room_images(grp, slot, sheet, masks, base):
    """a room's cycle / shredder / enemy pictures, pre-shifted for where they sit:
    -> (blk, images [(width in bytes, descriptor + column bytes)], cbase [16], shredi [8]) or None;
    image numbers in cbase / shredi are base + index (BBC: base BAND_IMGS; the C64: 0)"""
    rec = grp[slot * 256:(slot + 1) * 256]
    if rec[0] == 0xFF:
        return None
    off = rec[R_ITEMS] | rec[R_ITEMS + 1] << 8 | rec[R_ITEMS + 2] << 16
    blk = off + struct.unpack_from("<H", rec, R_ITEMS + 3)[0]
    n = grp[blk]
    images, groups, cbase = [], {}, [0] * 16
    for i in range(n):
        e = blk + 12 + 18 * i
        kind, tied = grp[e], grp[e + 1]
        if kind not in CYCLE_PICS:
            continue
        x = struct.unpack_from("<h", grp, e + 4)[0]
        if kind in AT_EVENT:
            x = struct.unpack_from("<h", rec, R_EV + 12 * tied + 2)[0]
        key = (kind, x & 7)
        if key not in groups:
            groups[key] = len(images)
            for r in CYCLE_PICS[kind]:
                data, wb, desc = mm.sprite_image(sheet, masks, r, x & 7)
                assert wb <= 9, "main.s DESC holds 9 columns"
                images.append((wb, bytes(b for tc in desc for b in tc) + data))
        cbase[i] = base + groups[key]
    shredi = [0xFF] * 8
    for j in range(min(rec[R_NEV], 16)):
        eff, _, l = struct.unpack_from("<BBh", rec, R_EV + 12 * j)
        if eff == E_SHRED and shredi[(l + 12) & 7] == 0xFF:
            shredi[(l + 12) & 7] = base + len(images)
            data, wb, desc = mm.sprite_image(sheet, masks, SHRED_RECT, (l + 12) & 7)
            images.append((wb, bytes(b for tc in desc for b in tc) + data))
    if rec[R_ANNUM] and rec[R_ANNUM] < 0x80 and rec[R_ANKIND] in ANIM_PICS:
        cbase[ANBASE_SLOT] = base + len(images)
        for r, s in ANIM_PICS[rec[R_ANKIND]]:
            data, wb, desc = mm.sprite_image(sheet, masks, r, s)
            assert wb <= 9, "main.s DESC holds 9 columns"
            images.append((wb, bytes(b for tc in desc for b in tc) + data))
    return blk, images, cbase, shredi


def panes(win):
    """G-PlayUtils.p FrameWindow: the lightning's windowRgn = two rectangles (l t r b) from the window's boundRect"""
    l, t, r, b, is_open = win
    mid = (b + t) // 2
    ins = lambda q, dx, dy: (q[0] + dx, q[1] + dy, q[2] - dx, q[3] - dy)
    base = ins((l, t, r, b), 8, 16)
    if is_open:
        top = (base[0], mid - 2, base[2], base[3])
        dy = 26 - (b - t) // 2
        top = ins((top[0], top[1] + dy, top[2], top[3] + dy), 10, 10)
        bot = (base[0], mid + 10, base[2], base[3])
    else:
        top = ins((base[0], base[1], base[2], mid + 2), 10, 10)
        bot = ins((base[0], mid - 2, base[2], base[3]), 10, 10)
    return top, bot


def room_cache(grp, slot, sheet, masks, win=None):
    """-> (block offset in grp, chunk list bytes) or None: the room's cycle pictures (and its window's panes,
    for the lightning: bank 7 WININFO)"""
    got = room_images(grp, slot, sheet, masks, BAND_IMGS)
    if got is None:
        return None
    blk, images, cbase, shredi = got
    if not images and win is None:
        return None
    if not images:
        out = bytearray()
        top, bot = panes(win)
        b = struct.pack("<8h", *top, *bot)
        out.extend(bytes([7, WININFO & 0xFF, WININFO >> 8]) + struct.pack("<H", len(b)) + b)
        out.append(0)
        return blk, bytes(out), 0
    assert BAND_IMGS + len(images) <= CACHE_MAX, f"{len(images)} cycle pictures in one room"
    regions = {5: [CACHE5[0], bytearray()], 4: [CACHE4[0], bytearray()]}
    hdr = bytearray()
    place = [None] * len(images)
    regions = {4: [CACHE4[0], bytearray()], 7: [CACHE7[0], bytearray()]}
    for k in sorted(range(len(images)), key=lambda k: -len(images[k][1])):   # biggest first
        wb, b = images[k]
        for bank in (4, 7):
            start, buf = regions[bank]
            lim = CACHE4[1] if bank == 4 else CACHE7[1]
            if start + len(buf) + len(b) <= lim:
                place[k] = (bank, start + len(buf))
                buf += b
                break
        else:
            raise ValueError("cycle pictures do not fit the cache")
    for k, (wb, b) in enumerate(images):
        bank, a = place[k]
        hdr += bytes([wb, bank, a & 0xFF, a >> 8])
    out = bytearray()

    def chunk(bank, addr, b):
        out.extend(bytes([bank, addr & 0xFF, addr >> 8]) + struct.pack("<H", len(b)) + b)

    chunk(5, CBASE, bytes(cbase) + bytes(shredi))
    chunk(5, CHDR + 4 * BAND_IMGS, hdr)
    for bank in (4, 7):
        if regions[bank][1]:
            chunk(bank, regions[bank][0], bytes(regions[bank][1]))
    if win is not None:
        top, bot = panes(win)
        chunk(7, WININFO, struct.pack("<8h", *top, *bot))
    out.append(0)
    return blk, bytes(out), sum(len(b) for _, b in images)


def burn_file(sheet, masks):
    hdr, body = bytearray(), bytearray()
    for r in BURN_RECTS:
        for s in range(8):
            data, wb, desc = mm.sprite_image(sheet, masks, r, s)
            b = bytes(x for tc in desc for x in tc) + data
            assert len(b) % 2 == 0 and len(b) <= 0x142, "platform.inc BURNBUF (to FLTBUF)"
            a = 0x3080 + len(body)
            hdr += bytes([wb, a & 0xFF, a >> 8, len(b) // 2])
            body += b
    out = bytes(hdr) + bytes(0x80 - len(hdr)) + bytes(body)
    assert len(out) <= 0x2610, "shadow RAM &3000-&560F (BOOTI loads at &5610 and loads BURN)"
    open(os.path.join(OUT, "BURN"), "wb").write(out)
    return len(out)


def group_copies():
    """build/data/Gknn -> build/bbc/Gknn with each room's cycle pictures appended"""
    art = rr.load_art()
    sheet, masks = art[128], rr.sprite_masks(art)
    worst = 0
    for f in os.listdir(OUT):
        if f[:1] == "G" and f[1:].isdigit():
            os.remove(os.path.join(OUT, f))
    wins = json.load(open(os.path.join(md.ROOT, "build", "data", "windows.json")))
    for k, nr in houses():
        for g in range((nr + 1) // 2):
            name = f"G{k}{g:02d}"
            grp = bytearray(open(os.path.join(md.ROOT, "build", "data", name), "rb").read())
            for slot in range(min(2, nr - 2 * g)):
                c = room_cache(grp, slot, sheet, masks, wins[str(k)][2 * g + slot])
                if c is None:
                    continue
                blk, lst, size = c
                worst = max(worst, size)
                struct.pack_into("<H", grp, blk + 1, len(grp))
                grp += lst
            assert len(grp) <= LOADBUF_MAX, f"BBC group file {name}: {len(grp)} bytes"
            open(os.path.join(OUT, name), "wb").write(grp)
    return worst


# ---- every house (2026-12-01): one disc file per house file, rooms read at an offset (io.s / far7.s)
HOUSES_OUT = os.path.join(OUT, "houses")
HF_INDEX = 5 * md.MAXROOMS                # per room: offset (3 bytes), length (2) of its packed block


def house_name(c, k):
    """the disc file of chain c's house file k: "H" + chain letter + file number"""
    return f"H{chr(65 + c)}{k}"


ROOMPACKEND = 0x7E00            # a room's packed block is loaded to end here (main screen RAM: not shown during a
                                #   room build; BGROWS from &7E00) and unpacked to LOADBUF (&3000): the room's data
                                #   must end by &5800 (it stays while the room is played), its picture list (copied
                                #   to the banks by the build) may run on past it (io.s HAL_LOADGROUP)


def room_block(grp, sheet, masks, win):
    """a one-room file (make_data --all: record at 0) + its cycle pictures (and panes) -> packed block"""
    grp = bytearray(grp)
    assert len(grp) <= LOADBUF_MAX, f"room data {len(grp)} bytes (LOADBUF_MAX {LOADBUF_MAX})"
    c = room_cache(grp, 0, sheet, masks, win)
    if c is not None:
        blk, lst, size = c
        struct.pack_into("<H", grp, blk + 1, len(grp))
        grp += lst
    return lzsa2.pack(bytes(grp), ROOMPACKEND - 0x3000), len(grp)


def house_files():
    """build/bbc/houses/H<c><k>: [the chain's high scores (first file only)] header, room index, packed rooms;
    houses.json: per chain its name, files and sizes"""
    art = rr.load_art()
    sheet, masks = art[128], rr.sprite_masks(art)
    os.makedirs(HOUSES_OUT, exist_ok=True)
    for f in os.listdir(HOUSES_OUT):
        os.remove(os.path.join(HOUSES_OUT, f))
    src = os.path.join(md.ALL_OUT)
    info, worst = [], (0, "")
    for c, hname in enumerate(md.CHAINS):
        d = os.path.join(src, str(c))
        names = json.load(open(os.path.join(d, "chain.json")))
        wins = json.load(open(os.path.join(d, "windows.json")))
        files = []
        for k in range(len(names)):
            hdr = open(os.path.join(d, f"H{k}"), "rb").read()
            nr = hdr[0]
            pre = open(os.path.join(d, "SCORES"), "rb").read() if k == 0 else b""
            base = len(pre) + len(hdr) + HF_INDEX
            index, body = bytearray(), bytearray()
            for r in range(nr):
                blk, size = room_block(open(os.path.join(d, f"R{k}{r:02d}"), "rb").read(), sheet, masks,
                                       wins[str(k)][r])
                worst = max(worst, (size, f"{names[k]} room {r + 1}"))
                off = base + len(body)
                index += bytes([off & 255, (off >> 8) & 255, off >> 16, len(blk) & 255, len(blk) >> 8])
                body += blk
            index += bytes(HF_INDEX - len(index))
            data = pre + hdr + bytes(index) + bytes(body)
            open(os.path.join(HOUSES_OUT, house_name(c, k)), "wb").write(data)
            files.append([house_name(c, k), names[k], len(data)])
        info.append({"name": hname, "files": files})
    json.dump(info, open(os.path.join(HOUSES_OUT, "houses.json"), "w"), indent=1)
    return info, worst


# every disc (user 2026-12-01: "Program on every disc"): side 0 the program, the title's and game over's files, the
# backgrounds, PREFS (FIXED: reserves for the files not built when this runs; make_disc.py checks the real sizes),
# then whole house chains (The House on disc 1, the others biggest first), each file on whichever side has room
FIXED = {"!BOOT": 0x100, "TITLE": 0x2200, "GAME": 0x2200, "TMENU": 0xA00, "THELP": 0xF00, "TABOUT": 0x1500,
         "TSPR": 0x1000, "SPR6": 0x4100, "B5": 0x1B60, "DEC7": 0x200, "BURN": 0x2610, "SND": 0x400, "FAR7": 0x1E00,
         "BOOTI": 0x200, "PREFS": 0x100, "TCLOSE": 0x500, "TCSPR": 0xC00, "GOVER": 0x1900}   # (SPR6: + SND6)


def disc_layout(info=None):
    """-> [{"side": {0: [names], 2: [names]}, "free": {side: [sectors, files]}}, ...] and per chain (disc number 1..,
    drive bits: file k on drive 2).  Chains first-fit in that order; a disc's files are put on its two sides by
    trying every way (a disc holds a few files)"""
    import itertools
    if info is None:
        info = json.load(open(os.path.join(HOUSES_OUT, "houses.json")))
    used0 = sum(secs(v) for v in FIXED.values()) + sum(
        secs(os.path.getsize(os.path.join(DISC, f"B{n}"))) for n in range(10))
    cap = {0: (SIDE_SECTORS - used0, SIDE_FILES - len(FIXED) - 10), 2: (SIDE_SECTORS, SIDE_FILES)}

    def sides(files):
        """files [(name, size)] -> {name: side} or None: the way that leaves the most room on the fuller side"""
        best = None
        for pick in itertools.product((0, 2), repeat=len(files)):
            use = {sd: [sum(secs(f[1]) for f, p in zip(files, pick) if p == sd),
                        sum(1 for p in pick if p == sd)] for sd in (0, 2)}
            if all(use[sd][0] <= cap[sd][0] and use[sd][1] <= cap[sd][1] for sd in (0, 2)):
                slack = min(cap[sd][0] - use[sd][0] for sd in (0, 2))
                if best is None or slack > best[0]:
                    best = (slack, dict(zip([f[0] for f in files], pick)), use)
        return best
    discs = []                                  # [chains]
    order = [0] + sorted(range(1, len(info)), key=lambda c: -sum(f[2] for f in info[c]["files"]))
    for c in order:
        for d in discs + [None]:
            chains = (d or []) + [c]
            if sides([(f[0], f[2]) for ch in chains for f in info[ch]["files"]]):
                if d is None:
                    discs.append(chains)
                else:
                    d.append(c)
                break
        else:
            raise ValueError(f"{info[c]['name']} does not fit a disc")
    out, where = [], {}
    for i, chains in enumerate(discs):
        slack, side, use = sides([(f[0], f[2]) for ch in chains for f in info[ch]["files"]])
        out.append({"side": {sd: [n for n, p in side.items() if p == sd] for sd in (0, 2)},
                    "free": {sd: [cap[sd][0] - use[sd][0], cap[sd][1] - use[sd][1]] for sd in (0, 2)}})
        for ch in chains:
            where[ch] = (i + 1, sum(1 << k for k, f in enumerate(info[ch]["files"]) if side[f[0]] == 2))
    return out, where


def main():
    if sys.argv[1:2] == ["--houses"]:
        info, worst = house_files()
        tot = 0
        for h in info:
            sz = sum(f[2] for f in h["files"])
            tot += sz
            print(f"  {h['name']}: {len(h['files'])} files, {sz // 1024} KB")
        print(f"  all: {tot // 1024} KB; biggest room with its pictures: {worst}")
        return
    os.makedirs(OUT, exist_ok=True)
    art = rr.load_art()
    # sprites: bank 6 = data + descriptors
    sheet, masks = art[128], art[129]
    bank = bytearray()
    images, cache, dcache = [], {}, {}

    def add(rect, s):
        key = (rect, s)
        if key not in cache:
            data, wb, desc = mm.sprite_image(sheet, masks, rect, s)
            daddr = 0x8000 + len(bank)
            bank.extend(data)
            dk = tuple(desc)
            if dk not in dcache:
                dcache[dk] = 0x8000 + len(bank)
                for t, c in desc:
                    bank.extend((t, c))
            cache[key] = (daddr, wb, dcache[dk])
        images.append(cache[key])

    for r in md.GLIDE:
        for s in range(8):
            add(r, s)
    g_shadow = len(images)
    for r in md.SHADO:
        for s in range(8):
            add(r, s)
    # rubber band, unshifted (main.s BANDMAKE): per frame, per line: mask hi, mask lo,
    # data hi, data lo (16 pixels; data = art AND mask)
    bandsrc = 0x8000 + len(bank)
    for l, t, r, b in BAND_RECTS:
        for y in range(t, b):
            m = int("".join(str(int(v)) for v in masks[y, l:r]), 2)
            d = int("".join(str(int(v)) for v in (sheet[y, l:r] & masks[y, l:r])), 2)
            bank.extend([m >> 8, m & 0xFF, d >> 8, d & 0xFF])
    assert len(bank) <= 0x4000, len(bank)
    open(os.path.join(OUT, "SPR6"), "wb").write(bank)

    L = ["; generated by tools/bbc_assets.py - do not edit",
         "G_GLIDER = 0", f"G_SHADOW = {g_shadow}", f"BANDSRC = ${bandsrc:04X}       ; bank 6",
         ".segment \"RODATA\""]

    def table(name, vals):
        L.append(f"{name}:")
        for i in range(0, len(vals), 16):
            L.append("        .byte " + ",".join(f"${v & 0xFF:02X}" for v in vals[i:i + 16]))

    rows = [0x5800 + (r * 320) % 0x2800 for r in range(43)]
    table("ROWLO", [a & 0xFF for a in rows])
    table("ROWHI", [a >> 8 for a in rows])
    table("COL8LO", [(c * 8) & 0xFF for c in range(64)])
    table("COL8HI", [(c * 8) >> 8 for c in range(64)])
    table("R8LO", [(r * 8) & 0xFF for r in range(43)])
    table("R8HI", [(r * 8) >> 8 for r in range(43)])
    # +2: zero guard at &8000-&8001 of banks 4 and 5 (OVERLAY reads two lines up)
    vc = [0x8002 + (c if c < BANK4_COLS else c - BANK4_COLS) * md.LINES for c in range(64)]
    table("VCOLLO", [a & 0xFF for a in vc])
    table("VCOLHI", [a >> 8 for a in vc])
    table("VCOLBANK", [4 if c < BANK4_COLS else 5 for c in range(64)])
    table("IMG_LO", [i[0] & 0xFF for i in images])
    table("IMG_HI", [i[0] >> 8 for i in images])
    table("IMG_W", [i[1] for i in images])
    table("IMG_DLO", [i[2] & 0xFF for i in images])
    table("IMG_DHI", [i[2] >> 8 for i in images])

    info, worst = house_files()
    pack_files()
    art2 = rr.load_art()
    nb = burn_file(art2[128], rr.sprite_masks(art2))
    # GameOver letters (G-PlaySetUp.p 279: G a m e O v r, 34 x 45, srcCopy from the
    # player sheet): per letter 45 lines x 5 bytes (bits past 34 unused) - gover.s
    L.append(".segment \"GOVERD\"")
    let = []
    for t in (33, 77, 121, 165, 209, 253, 297):
        for y in range(t, t + 45):
            row = list(sheet[y, 375:409].astype(int)) + [0] * 6
            let += [int("".join(map(str, row[i * 8:i * 8 + 8])), 2) for i in range(5)]
    table("LETTERS", let)
    L.append(".segment \"RODATA\"")
    open(os.path.join(OUT, "bbc_data.inc"), "w").write("\n".join(L) + "\n")
    print(f"SPR6 {len(bank)} bytes, {len(images)} images; biggest room with its pictures {worst}; BURN {nb} bytes; "
          f"houses {sum(f[2] for h in info for f in h['files']) // 1024} KB")


if __name__ == "__main__":
    main()
