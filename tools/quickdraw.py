"""Just enough 1-bit QuickDraw to redraw Glider's code-drawn furniture
(DrawTable / DrawShelf / DrawCabinet / DrawWindow / DrawMirror in G-PlayUtils.p).

Bitmap: numpy uint8 [y, x], 1 = black (Mac convention).
Coordinates are QuickDraw grid coordinates: a Rect (l, t, r, b) covers pixels
l..r-1, t..b-1.  The pen hangs below and to the right of the pen location.

Patterns are the standard QuickDraw globals (white, black, gray, ltGray, dkGray),
aligned to the port origin, so pixel (x, y) uses row y & 7, bit 7 - (x & 7).
NOT verified against a Mac: the pattern bytes below are the standard QuickDraw
values as I know them (Inside Macintosh I), and PaintOval / PaintRgn are
pixel-centre approximations of QuickDraw's own scan conversion.  Both are only
used for the grey-patterned shadows and fills.
"""
import numpy as np

WHITE = [0x00] * 8
BLACK = [0xFF] * 8
GRAY = [0xAA, 0x55] * 4
LTGRAY = [0x88, 0x22] * 4
DKGRAY = [0x77, 0xDD] * 4


def _pat_area(pat, t, l, b, r):
    yy, xx = np.mgrid[t:b, l:r]
    rows = np.array(pat, np.uint8)[yy & 7]
    return ((rows >> (7 - (xx & 7))) & 1).astype(np.uint8)


class Port:
    def __init__(self, bits):
        self.v = bits
        self.h, self.w = bits.shape
        self.pen_normal()
        self.px = self.py = 0

    def pen_normal(self):
        self.pat = BLACK
        self.mode = "copy"           # 'copy' (patCopy) or 'or' (patOr)
        self.pw = self.ph = 1

    # ---- primitives ------------------------------------------------------
    def _paint(self, mask_fn, t, l, b, r, pat=None, mode=None):
        pat = self.pat if pat is None else pat
        mode = self.mode if mode is None else mode
        t, l = max(t, 0), max(l, 0)
        b, r = min(b, self.h), min(r, self.w)
        if b <= t or r <= l:
            return
        src = _pat_area(pat, t, l, b, r)
        m = mask_fn(t, l, b, r) if mask_fn else np.ones((b - t, r - l), bool)
        dst = self.v[t:b, l:r]
        if mode == "or":
            dst[m] |= src[m]
        else:
            dst[m] = src[m]

    def fill_rect(self, rect, pat):
        l, t, r, b = rect
        self._paint(None, t, l, b, r, pat, "copy")

    def paint_rect(self, rect):
        l, t, r, b = rect
        self._paint(None, t, l, b, r)

    def frame_rect(self, rect):
        l, t, r, b = rect
        if r <= l or b <= t:
            return
        for rr in ((l, t, r, t + 1), (l, b - 1, r, b), (l, t, l + 1, b), (r - 1, t, r, b)):
            self.paint_rect(rr)

    def move_to(self, x, y):
        self.px, self.py = x, y

    def line_to(self, x, y):
        x0, y0 = self.px, self.py
        if x0 == x or y0 == y:                       # all lines Glider draws are straight
            l, r = min(x0, x), max(x0, x) + self.pw
            t, b = min(y0, y), max(y0, y) + self.ph
            self.paint_rect((l, t, r, b))
        else:
            raise ValueError("diagonal LineTo not needed")
        self.px, self.py = x, y

    def paint_oval(self, rect):
        l, t, r, b = rect
        cx, cy = (l + r) / 2, (t + b) / 2
        rx, ry = (r - l) / 2, (b - t) / 2

        def m(t_, l_, b_, r_):
            yy, xx = np.mgrid[t_:b_, l_:r_]
            return ((xx + 0.5 - cx) / rx) ** 2 + ((yy + 0.5 - cy) / ry) ** 2 <= 1

        self._paint(m, t, l, b, r)

    def paint_poly(self, pts):
        """region made by OpenRgn + lines through pts (closed polygon)"""
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        l, r, t, b = min(xs), max(xs), min(ys), max(ys)

        def m(t_, l_, b_, r_):
            yy, xx = np.mgrid[t_:b_, l_:r_]
            px, py = xx + 0.5, yy + 0.5
            inside = np.zeros(px.shape, bool)
            n = len(pts)
            for i in range(n):
                x1, y1 = pts[i]
                x2, y2 = pts[(i + 1) % n]
                if y1 == y2:
                    continue
                c = ((y1 > py) != (y2 > py))
                xint = x1 + (py - y1) * (x2 - x1) / (y2 - y1)
                inside ^= c & (px < xint)
            return inside

        self._paint(m, t, l, b, r)


def inset(rect, dx, dy):
    l, t, r, b = rect
    return (l + dx, t + dy, r - dx, b - dy)


def offset(rect, dx, dy):
    l, t, r, b = rect
    return (l + dx, t + dy, r + dx, b + dy)
