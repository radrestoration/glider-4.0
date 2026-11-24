#!/usr/bin/env python3
"""A logo (any image: dark artwork on a light ground) -> a 45 x 58 plaque sprite for the compact
Mac's place (tools/computer_art.py): white rounded plaque with a black frame, the logo centred in
the inside area (41 x 54), scaled to fit with area averaging and a threshold, so thin shapes
survive.  Writes build/art/plaque_<name>.png (preview, 8x) and prints the ASCII sprite.
usage: logo_plaque.py <image> [name] [threshold 0-1 on the lowest colour channel (default 0.7: below this is ink)]"""
import os
import sys

import numpy as np
from PIL import Image

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import computer_art as ca  # noqa: E402


def plaque(path, threshold=0.7, margin=2, stipple_red=True):
    im = Image.open(path)
    if im.mode in ("RGBA", "LA", "P"):                             # a transparent ground counts as white
        im = im.convert("RGBA")
        bg = Image.new("RGBA", im.size, (255, 255, 255, 255))
        im = Image.alpha_composite(bg, im)
    rgb = np.asarray(im.convert("RGB"), np.float32)
    # ink = anything that is not near white: the lowest colour channel (a coloured logo, highlights
    # and gradients included, counts as ink; plain luminance would bite out the light parts)
    low = rgb.min(axis=2) / 255.0
    dark = low < 0.75
    # red areas (the Commodore flag's lower half) are drawn as a stipple, so the two tones of the
    # flag stay apart in one bit
    red = (rgb[..., 0] > 150) & (rgb[..., 1] < 110) & (rgb[..., 2] < 110) if stipple_red else np.zeros_like(dark)
    ys, xs = np.nonzero(dark)
    box = (slice(ys.min(), ys.max() + 1), slice(xs.min(), xs.max() + 1))
    iw, ih = ca.W - 4 - 2 * margin, ca.H - 4 - 2 * margin          # inside the frame, with a margin
    h0, w0 = dark[box].shape
    s = min(iw / w0, ih / h0)
    w, h = max(1, round(w0 * s)), max(1, round(h0 * s))

    def shrink(m):
        return np.asarray(Image.fromarray((m[box] * 255).astype(np.uint8)).resize((w, h), Image.BOX), np.float32) / 255.0

    solid = shrink(dark & ~red)
    redf = shrink(red)
    yy, xx = np.mgrid[0:h, 0:w]
    ink = (solid > 1 - threshold) | ((redf > 0.5) & ((xx + yy) % 2 == 0))
    c = ca.Canvas()
    c.box(0, 0, ca.W - 1, ca.H - 1, r=2)
    x0, y0 = (ca.W - w) // 2, (ca.H - h) // 2
    c.c[y0:y0 + h, x0:x0 + w][ink] = 1
    return c.c


if __name__ == "__main__":
    path = sys.argv[1]
    name = sys.argv[2] if len(sys.argv) > 2 else os.path.splitext(os.path.basename(path))[0]
    thr = float(sys.argv[3]) if len(sys.argv) > 3 else 0.7
    c = plaque(path, thr)
    out = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "build", "art")
    os.makedirs(out, exist_ok=True)
    img = np.where(c == 1, 0, 255).astype(np.uint8)
    Image.fromarray(img).resize((ca.W * 8, ca.H * 8), Image.NEAREST).save(os.path.join(out, f"plaque_{name}.png"))
    for row in c:
        print("".join("#" if v == 1 else "." for v in row))
