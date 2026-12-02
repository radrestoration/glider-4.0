"""Reference for the core's cycle objects (source/core/cycles.s), written from the Mac
source (G-PlayUtils.p ExtractEventRects' Frame*/Ready*, G-PlayActive.p MoveCycleObs,
DrawScene), not from the 6502 code: used by sim_test.py to check it update by update."""

CANDLE, GREASE, OUTLET, DRIP, TOAST, BALL, FISH, TEA = 11, 18, 25, 32, 33, 34, 35, 36
IGNORE, CRASH, SLIDE, ZAP, SPILL, STEAM, BURN = 0, 1, 10, 16, 21, 24, 5


class Rng:
    """16-bit Galois LFSR (taps $B400) + the Mac's Randomize range formula"""
    def __init__(self, state):
        self.s = state

    def randomize(self, rng):
        c = self.s & 1
        self.s >>= 1
        if c:
            self.s ^= 0xB400
        return ((self.s & 0x7FFF) * rng) >> 15


def s16(v):
    v &= 0xFFFF
    return v - 0x10000 if v & 0x8000 else v


class Cycles:
    def __init__(self, room, tick, rng, collected):
        """room: house room dict; collected(i) -> True if object i (0-based) was spilt"""
        self.ev = {}            # event index -> [effect, l, t, r, b, param]
        self.obj = []
        self.tick = tick
        self.flip = 0
        for i, o in enumerate(room["objects"][:room["nobj"]]):
            k = o["kind"]
            t, l, b, r = o["rect"]
            a = o["amount"]
            c = dict(kind=k, tied=i, vel=0, phase=0)
            if k == CANDLE:
                cx = (r + l) // 2
                self.ev[i] = [BURN, cx - 12, a, cx + 4, t, b - 48]
                c.update(pos=rng.randomize(3) + 48, x=l + 5, y=t - 12)
            elif k == OUTLET:
                self.ev[i] = [ZAP, l, t, r, b, 0]
                c.update(accel=25, reset=a, pos=tick, x=l, y=t)
            elif k == GREASE:
                spilt = (not o["isOn"]) or collected(i)
                if not spilt:
                    self.ev[i] = [SPILL, l, t, r, b, 0]
                    c.update(reset=0, accel=18, vel=r, pos=a)
                else:
                    self.ev[i] = [SLIDE, r, b - 5, a, b, 0]
                    c.update(reset=999, accel=59, vel=a, pos=a)
                c.update(x=l, y=t)
            elif k == DRIP:
                self.ev[i] = [CRASH, l, t, r, b, 0]
                c.update(hold=(l, t, r, b), reset=a * 32, accel=12, pos=b * 32, phase=53)
            elif k in (TOAST, BALL, FISH):
                if k == TOAST:
                    rect = (l + 3, b - 3, l + 35, b + 28)
                    reset = (b - 3) * 32
                    c.update(phase=60, clip=(a, t))
                elif k == BALL:
                    rect = (l, t, r, b)
                    reset = b * 32
                else:
                    rect = (l + 8, t + 24, l + 24, t + 40)
                    reset = (t + 24) * 32
                    c.update(phase=69)
                self.ev[i] = [CRASH] + list(rect) + [0]
                tmp, v = (a + 32) * 32, 0
                while True:
                    v += 8
                    tmp += v
                    if tmp > reset:
                        break
                c.update(reset=reset, accel=8, pos=reset, vel=-v, extra=o["extra"])
            elif k == TEA:
                self.ev[i] = [IGNORE, max(l - 128, 0), max(t - 128, 24), l, t, 0]
                c.update(phase=0, pos=a, reset=a + rng.randomize(120))
            else:
                continue
            self.obj.append(c)

    def step(self):
        self.tick = (self.tick + 2) & 0xFFFF
        self.flip ^= 1
        past = lambda v: (v - self.tick) & 0x8000 != 0     # (cycles.s TICKPAST: the difference's sign)
        for c in self.obj:
            k, e = c["kind"], self.ev[c["tied"]]
            if k == CANDLE:
                c["pos"] += 1
                if c["pos"] > 50:
                    c["pos"] = 48
            elif k == GREASE:
                if e[0] == IGNORE:
                    e[0] = SLIDE
                    c["reset"] = 1
                elif c["reset"] not in (0, 999):
                    c["reset"] += 1
                    if c["reset"] > 4:
                        c["vel"] += 1
                        e[3] += 1
                        if c["vel"] > c["pos"]:
                            c["reset"] = 999
                    else:
                        c["accel"] = 58 if c["reset"] < 3 else 59
            elif k == OUTLET:
                if c["accel"] == 25:
                    if past(c["pos"]):
                        c["accel"] = self.flip + 51
                        c["pos"] = self.tick
                        e[5] = 1
                else:
                    if past((c["pos"] + 60) & 0xFFFF):
                        c["accel"] = 25
                        c["pos"] = (self.tick + c["reset"]) & 0xFFFF
                        e[5] = 0
                    else:
                        c["accel"] = self.flip + 51
            elif k == DRIP:
                if c["phase"] < 57:
                    if self.flip:
                        c["phase"] += 1
                        if c["phase"] == 57:
                            c["pos"] += 160
                else:
                    c["vel"] += c["accel"]
                    c["pos"] += c["vel"]
                    if c["pos"] > c["reset"]:
                        c["vel"] = 0
                        c["pos"] = c["hold"][3] * 32
                        e[1:5] = list(c["hold"])
                        c["phase"] = 53
                    self.move(c, e)
            elif k in (TOAST, FISH):
                if c["phase"] != 0:
                    if k == TOAST:
                        if self.flip == 0:
                            c["phase"] += 1
                            if c["phase"] > 65:
                                c["phase"] = 60
                    else:
                        if -16 < c["vel"] < 16:
                            c["phase"] = 69
                        else:
                            c["phase"] = 66 if c["vel"] < 0 else 68
                    c["vel"] += c["accel"]
                    c["pos"] += c["vel"]
                    if c["pos"] > c["reset"]:
                        c["vel"] = -c["vel"]
                        c["pos"] = c["reset"]
                        c["reset"] = (self.tick + c["extra"]) & 0xFFFF
                        c["phase"] = 0
                    self.move(c, e)
                elif past(c["reset"]):
                    c["reset"] = c["pos"]
                    c["phase"] = 60 if k == TOAST else 66
            elif k == BALL:
                c["vel"] += c["accel"]
                c["pos"] += c["vel"]
                if c["pos"] > c["reset"]:
                    c["vel"] = -c["vel"]
                    c["pos"] = c["reset"]
                self.move(c, e)
            elif k == TEA:
                if past(c["reset"]):
                    e[0] = STEAM
                    c["phase"] += 1
                    if c["phase"] > 10:
                        c["phase"] = 0
                        e[0] = IGNORE
                        c["reset"] = (self.tick + c["pos"]) & 0xFFFF

    @staticmethod
    def move(c, e):
        diff = (c["pos"] >> 5) - e[4]
        e[4] += diff
        e[2] += diff

    def picture(self, c):
        """(srcRect number, x, y) DrawScene would draw, or None"""
        k, e = c["kind"], self.ev[c["tied"]]
        if k == CANDLE:
            return c["pos"], c["x"], c["y"]
        if k in (OUTLET, GREASE):
            return c["accel"], c["x"], c["y"]
        if k == BALL:
            return BALL, e[1], e[2]
        if k == DRIP:
            return c["phase"], e[1], e[2]
        if k == TOAST:
            return (c["phase"], e[1], e[2]) if c["phase"] else None
        if k == FISH:
            return (c["phase"] or 69), e[1], e[2]
        return None
