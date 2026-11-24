"""Glider's code-drawn objects, B&W branches only, line for line from
G-PlayUtils.p (DrawTable 226, DrawShelf 329, DrawMirror 417, DrawCabinet 449,
DrawWindow 639).  Each takes a quickdraw.Port, the object's boundRect as
(left, top, right, bottom), and for table/shelf a copy_mask(src_rect, dst_rect)
callback that does CopyMask from the object sheet."""
import quickdraw as qd
from quickdraw import inset, offset

K_FLOOR = 325


def pdiv(a, b):
    """Pascal div: truncates toward zero"""
    q = abs(a) // abs(b)
    return q if (a >= 0) == (b >= 0) else -q


def _rel_poly(start, moves):
    """MoveTo(start) then Line(dx,dy) for ('d', dx, dy) / LineTo for ('a', x, y)"""
    pts = [start]
    x, y = start
    for k, a, b in moves:
        if k == "d":
            x, y = x + a, y + b
        else:
            x, y = a, b
        pts.append((x, y))
    return pts


def draw_table(p, rect, src_rect, copy_mask):
    l, t, r, b = rect
    p.pen_normal()
    p.fill_rect(rect, qd.GRAY)
    p.frame_rect(rect)
    p.move_to(l + 1, b - 2)
    p.line_to(r - 1, b - 2)
    p.pat = qd.WHITE
    p.move_to(l + 1, t + 1)
    p.line_to(r - 2, t + 1)

    p.pen_normal()                                   # table shadow
    sh = (l, K_FLOOR, r, K_FLOOR + 20)
    sh = offset(sh, pdiv(t - K_FLOOR, 5), 0)
    p.mode, p.pat = "or", qd.GRAY
    p.paint_oval(sh)
    p.pen_normal()

    mid = (l + r) // 2                               # support (operands are >= 0)
    p.pw = 5
    p.move_to(mid - 2, b)
    p.line_to(mid - 2, K_FLOOR - 7)
    p.pat = qd.WHITE
    p.pw = 1
    p.move_to(mid + 1, b + (r - l) // 8)
    p.line_to(mid + 1, K_FLOOR - 7)
    p.pat = qd.GRAY
    p.move_to(mid + 0, b + (r - l) // 8)
    p.line_to(mid + 0, K_FLOOR - 7)
    p.pen_normal()

    sl, st, sr, sb = src_rect                        # base
    dst = (mid - 31, K_FLOOR - 7, mid - 31 + sr - sl, K_FLOOR - 7 + sb - st)
    copy_mask(src_rect, dst)


def draw_shelf(p, rect, src_rect, copy_mask):
    l, t, r, b = rect
    p.pen_normal()
    p.fill_rect(rect, qd.GRAY)
    p.frame_rect(rect)
    p.move_to(l + 1, b - 2)
    p.line_to(r - 1, b - 2)
    p.pat = qd.WHITE
    p.move_to(l + 1, t + 1)
    p.line_to(r - 2, t + 1)
    p.pen_normal()

    pts = _rel_poly((r, b - 1), [("d", -15, 15), ("a", l - 15, b + 14), ("d", 0, -5),
                                 ("d", 15, -15), ("d", 0, 5), ("a", r, b - 1)])
    p.mode, p.pat = "or", qd.GRAY
    p.paint_poly(pts)
    p.pen_normal()

    sl, st, sr, sb = src_rect
    w, h = sr - sl, sb - st
    copy_mask(src_rect, (l + 15, b - 2, l + 15 + w, b - 2 + h))
    copy_mask(src_rect, (r - 25, b - 2, r - 25 + w, b - 2 + h))


def draw_mirror(p, rect):
    p.pen_normal()
    p.fill_rect(rect, qd.GRAY)
    p.frame_rect(rect)
    rr = inset(rect, 3, 3)
    p.fill_rect(rr, qd.WHITE)
    p.frame_rect(rr)
    p.pen_normal()


def _panel_lines(p, tr):
    tl, tt, trr, tb = tr
    p.pat = qd.WHITE
    p.move_to(tl + 3, tt + 3)
    p.line_to(tl + 3, tb - 4)
    p.line_to(trr - 4, tb - 4)
    p.pat = qd.BLACK
    p.line_to(trr - 4, tt + 3)
    p.line_to(tl + 3, tt + 3)


def draw_cabinet(p, rect):
    l, t, r, b = rect
    p.pen_normal()
    if b > 280:
        tr = (l, t, r, b - 5)
        p.fill_rect(tr, qd.GRAY)
        p.frame_rect(tr)
        tr = inset(rect, 2, 0)
        tr = (tr[0], tr[3] - 5, tr[2], tr[3])
        p.fill_rect(tr, qd.DKGRAY)
        p.frame_rect(tr)
        tr = (l - 2, t, r + 2, t + 7)
        p.fill_rect(tr, qd.LTGRAY)
        p.frame_rect(tr)
        p.move_to(tr[0] + 2, tr[3])
        p.line_to(tr[2] - 3, tr[3])
        pts = _rel_poly((l, t + 5), [("d", -15, 15), ("a", l - 15, b - 10), ("a", l, b),
                                     ("a", l, t + 5)])
        p.mode, p.pat = "or", qd.GRAY
        p.paint_poly(pts)
        p.pen_normal()
        off = 5
    else:
        p.fill_rect(rect, qd.GRAY)
        p.frame_rect(rect)
        pts = _rel_poly((l, t), [("d", -15, 15), ("a", l - 15, b + 15), ("a", r - 15, b + 15),
                                 ("d", 15, -15), ("a", l, b), ("a", l, t)])
        p.mode, p.pat = "or", qd.GRAY
        p.paint_poly(pts)
        p.pen_normal()
        off = 0
    panels = (r - l) // 48
    if panels == 0:
        tr = inset(rect, 5, 5 + off)
        p.frame_rect(tr)
        _panel_lines(p, tr)
    else:
        width = ((r - l) - (panels + 1) * 5) // panels
        tr = (l + 5, t + 5 + off, l + 5 + width, b - 5 - off)
        for _ in range(panels):
            p.frame_rect(tr)
            _panel_lines(p, tr)
            tr = offset(tr, width + 5, 0)
    p.pen_normal()


def _gray_n_frame(p, rect):
    p.fill_rect(rect, qd.GRAY)
    p.frame_rect(rect)


def _gray_lite(p, rect):
    l, t, r, b = rect
    p.pat = qd.WHITE
    p.move_to(l + 1, t + 1)
    p.line_to(r - 2, t + 1)
    p.line_to(r - 2, b - 2)
    p.pen_normal()
    p.move_to(l + 1, t + 1)
    p.line_to(l + 1, b - 2)
    p.line_to(r - 2, b - 2)


def _gray_lo(p, rect):
    l, t, r, b = rect
    p.pat = qd.WHITE
    p.move_to(l - 1, t)
    p.line_to(l - 1, b)
    p.line_to(r - 1, b)
    p.pen_normal()
    p.move_to(l, t - 1)
    p.line_to(r, t - 1)
    p.line_to(r, b)


def draw_window(p, rect, is_open):
    l, t, r, b = rect
    p.pen_normal()
    pts = _rel_poly((l, t), [("d", -10, 10), ("d", 0, 5), ("d", 5, 5), ("a", l - 5, b - 10),
                             ("d", -5, 5), ("d", 0, 5), ("d", 5, 5), ("a", r - 5, b + 5),
                             ("a", r, b), ("a", l, b), ("a", l, t)])
    p.mode, p.pat = "or", qd.GRAY
    p.paint_poly(pts)
    p.pen_normal()

    _gray_n_frame(p, rect)
    _gray_lite(p, rect)
    tr = (l - 4, t, r + 4, t + 6)
    _gray_n_frame(p, tr)
    _gray_lite(p, tr)
    tr = (l - 2, t + 6, r + 2, t + 10)
    _gray_n_frame(p, tr)
    tr = (l - 4, b - 6, r + 4, b)
    _gray_n_frame(p, tr)
    _gray_lite(p, tr)
    tr = (l - 2, b - 10, r + 2, b - 5)
    _gray_n_frame(p, tr)
    _gray_lite(p, tr)
    tr = inset(rect, 8, 16)
    _gray_n_frame(p, tr)
    _gray_lo(p, tr)
    mid = (b + t) // 2

    tr = inset(rect, 8, 16)                          # top pane
    tr = (tr[0], tr[1], tr[2], mid + 2)
    _gray_n_frame(p, tr)
    tr = inset(tr, 6, 6)
    _gray_lo(p, tr)
    tr = inset(tr, 2, 2)
    _gray_lo(p, tr)
    tr = inset(tr, 2, 2)
    p.fill_rect(tr, qd.BLACK)
    _gray_lo(p, tr)

    tr = inset(rect, 8, 16)                          # fill bottom black
    tr = (tr[0], mid + 2, tr[2], tr[3])
    p.fill_rect(tr, qd.BLACK)

    tr = inset(rect, 8, 16)                          # bottom pane
    tr = (tr[0], mid - 2, tr[2], tr[3])
    if is_open:
        tr = offset(tr, 0, 26 - (b - t) // 2)
    _gray_n_frame(p, tr)
    tr = inset(tr, 6, 6)
    _gray_lo(p, tr)
    tr = inset(tr, 2, 2)
    _gray_lo(p, tr)
    tr = inset(tr, 2, 2)
    p.fill_rect(tr, qd.BLACK)
    _gray_lo(p, tr)
