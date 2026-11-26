#!/usr/bin/env python3
"""Model of the vertical camera (source/core/camera.s CAMVERT / CAMDOWN, user 2026-11-26) and a test both
simulators run (bbc/sim_test.py, c64/sim_test.py): the camera stays until the glider, moving down (LIFT > 0),
passes 3/5 of the window; then it heads as far down as it goes with the glider CAM_MARGIN lines below the
window's top; likewise moving up past 3/5 of the way up; within 8 lines of an edge it goes that way anyway."""
MARGIN = 16


def target(camy, camty, gy, lift, win_rows):
    vh, ymax = (win_rows - 1) * 8, 43 - win_rows
    rel = gy + 10 - (camy * 8 + 8)
    down = rel >= vh - 8 or (rel >= vh * 3 // 5 and lift > 0)
    up = rel < 8 or (rel < vh * 2 // 5 and lift < 0)
    if down:
        return max(0, min(ymax, (gy - MARGIN - 8) // 8))
    if up:
        return max(0, min(ymax, (gy + 20 + MARGIN - 8 + 7 - vh) // 8))
    return camty


def camera_test(sim, win_rows, jump=False):
    """CAMSNAP at the ceiling, then CAMERA each update while the glider falls to the floor (2 px), rises (-4),
    falls fast (+7) and rises fast (-7): CAMTY and CAMY against the model; the glider never leaves the window"""
    L, m = sim.L, sim.c.m

    def put(name, v, n=2):
        for i in range(n):
            m[L[name] + i] = (v >> (8 * i)) & 0xFF
    put("GX", 200)
    put("GY", 30)
    m[L["LIFT"]] = 0
    sim.call(L["CAMSNAP"])
    errs = []
    camty = max(0, min(43 - win_rows, (30 - MARGIN - 8) // 8))
    camy = camty
    if (m[L["CAMY"]], m[L["CAMTY"]]) != (camy, camty):
        errs.append(f"CAMSNAP: camera {m[L['CAMY']]} / {m[L['CAMTY']]}, want {camy} / {camty}")
    gy, out = 30, 0
    for k, lift in enumerate([2] * 140 + [-4] * 70 + [7] * 40 + [-7] * 40):
        gy = max(24, min(305, gy + lift))
        put("GY", gy)
        m[L["LIFT"]] = lift & 0xFF
        sim.call(L["CAMERA"])
        camty = target(camy, camty, gy, lift, win_rows)
        camy = camty if jump else camy + (camty > camy) - (camty < camy)   # (the C64 jumps: CAM_VJUMP)
        got = (m[L["CAMY"]], m[L["CAMTY"]])
        if got != (camy, camty):
            errs.append(f"update {k} (GY {gy}, LIFT {lift}): camera {got}, want {(camy, camty)}")
            camy, camty = got
        rel = gy + 10 - (camy * 8 + 8)
        if not (0 <= rel < (win_rows - 1) * 8):
            out += 1
    if out > 6:                                       # (while the camera pans: a few updates at most)
        errs.append(f"the glider's centre was outside the window in {out} updates")
    print("camera (vertical):", "PASS" if not errs else "FAIL: " + "; ".join(errs[:4]))
    return 1 if errs else 0
