#!/usr/bin/env python3
"""Model of the vent markers (source/core/marks.s, user 2026-11-27) for the pixel-exact tests of both simulators.

A lift (event kind 2) or blower (3) whose column is partly in the window but whose source is not - the lift's
bottom / the blower's top is outside - gets a row of arrows on the window's bottom / top cell row (the first room
row below the strip): 6 lines of each cell in its columns, white above and below the arrow."""
import numpy as np

LIFT = [0x00, 0x18, 0x3C, 0x66, 0xC3, 0x00]          # lines 2-7 of the bottom row
BLOW = [0x00, 0xC3, 0x66, 0x3C, 0x18, 0x00]          # lines 0-5 of the top row
E_LIFT, E_DROP = 2, 3
R_EV = 64


def events(sim):
    """[(kind, l, t, r, b)] of the room in the simulator's memory (at most 16 events)"""
    L, m = sim.L, sim.c.m
    out = []
    for i in range(min(m[L["NEV"]], 16)):
        e = L["RECORD"] + R_EV + 12 * i
        w = lambda o: m[e + o] | (m[e + o + 1] << 8)
        out.append((m[e], w(2), w(4), w(6), w(8)))
    return out


def cells(evs, vx, vy, win_rows):
    """[(room row, first column, last column, kind 0 lift / 1 blower)] shown in the window at cell (vx, vy)"""
    tv, bv = vy + 1, vy + win_rows - 1
    out = []
    for kind, l, t, r, b in evs:
        if kind not in (E_LIFT, E_DROP):
            continue
        cl, cr, ct, cb = l >> 3, (r - 1) >> 3, t >> 3, (b - 1) >> 3
        if kind == E_LIFT:
            if not (bv < cb and ct <= bv):
                continue
            row, k = bv, 0
        else:
            if not (ct < tv and cb >= tv):
                continue
            row, k = tv, 1
        first, last = max(cl, vx), min(cr, vx + 39)
        if first <= last:
            out.append((row, first, last, k))
    return out


def apply(v, evs, vx, vy, win_rows, room=False):
    """v: the window's picture (win_rows * 8, 320), or with room=True the whole room (344, 512): 1 = black,
    changed in place"""
    for row, first, last, k in cells(evs, vx, vy, win_rows):
        pat, line = (LIFT, 2) if k == 0 else (BLOW, 0)
        for c in range(first, last + 1):
            for i, byte in enumerate(pat):
                y, x = (row - vy) * 8 + line + i, (c - vx) * 8
                if room:
                    y, x = y + vy * 8, x + vx * 8
                v[y, x:x + 8] = np.unpackbits(np.array([byte], np.uint8))
    return v
