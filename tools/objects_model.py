#!/usr/bin/env python3
"""What the screen should show for a room's cycle objects (candle flames, outlets, grease, drips, toast,
ball, fish): the Mac art drawn through its mask at the positions the core left in DR_FRAME / DR_XL .. DR_CBH
(source/core/cycles.s), the toast clipped to above its toaster.  Used by the simulators' pixel checks.

draw(room, sim, art): room = the room picture (rows x 512, 1 = black), changed in place; sim.b(name, i)
reads one byte of a variable."""
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bbc_assets as ba  # noqa: E402
import render_room as rr  # noqa: E402

_MASKS = {}


def s16(sim, lo, hi, i):
    v = sim.b(lo, i) | sim.b(hi, i) << 8
    return v - 0x10000 if v & 0x8000 else v


def draw(room, sim, art):
    sheet = art[128]
    if id(art) not in _MASKS:
        _MASKS[id(art)] = rr.sprite_masks(art)          # (with the one fix to the copter art, as the assets use)
    masks = _MASKS[id(art)]
    for i in range(sim.b("CY_N")):
        f = sim.b("DR_FRAME", i)
        if f == 0xFF:
            continue
        rect = ba.CYCLE_PICS[sim.b("CY_KIND", i)][f]
        x, y = s16(sim, "DR_XL", "DR_XH", i), s16(sim, "DR_YL", "DR_YH", i)
        cb = s16(sim, "DR_CBL", "DR_CBH", i)
        ct = s16(sim, "DR_CTL", "DR_CTH", i)
        l, t, r, b = rect
        for yy in range(b - t):
            ry = y + yy
            if not (0 <= ry < room.shape[0]) or (cb != 0x7FFF and not ct <= ry < cb):
                continue
            for xx in range(r - l):
                rx = x + xx
                if 0 <= rx < room.shape[1] and masks[t + yy, l + xx]:
                    room[ry, rx] = sheet[t + yy, l + xx]
    for i in range(sim.b("AN_N")):                                  # the enemies (core anim.s), after the glider
        f = sim.b("DA_FRAME", i)
        if f == 0xFF:
            continue
        rect = ba.ANIM_PICS[sim.b("AN_KIND")][f][0]
        x, y = s16(sim, "AN_XL", "AN_XH", i), s16(sim, "AN_YL", "AN_YH", i)
        l, t, r, b = rect
        for yy in range(b - t):
            ry = y + yy
            if not 0 <= ry < room.shape[0]:
                continue
            for xx in range(r - l):
                rx = x + xx
                if 0 <= rx < room.shape[1] and masks[t + yy, l + xx]:
                    room[ry, rx] = sheet[t + yy, l + xx]
