"""One masked sprite as pre-shifted byte columns (used by tools/bbc_assets.py).

Bit = 1 means black (Mac convention).  Image layout: per byte column, H 'keep' bytes (AND mask:
1 = screen pixel shows through) then H data bytes (already ANDed with the opaque mask)."""
import numpy as np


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
