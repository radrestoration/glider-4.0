#!/usr/bin/env python3
"""C64 prototype discs (VICE's c1541):
  glider-c64.d81  the program + every BG / G / H file of the house chain, SCORES, the overlay (OVL) and
                  its screens / sprites (title, help, closing)
                  (1581, SD2IEC, ...)
  glider-c64-<house>.d81  the same for every other house whose rooms all fit the room files (build/c64/houses.json,
                  tools/c64_assets.py): the program is the same, the room files, headers and scores are the house's
  glider-c64.d64  1541: the program + the first house file's header and its group
                  files from room 1 on, with the backgrounds they use, as many as fit
                  one side - for timing loads on a real 1541 (flying past the last room
                  on it: red border, disc error)
Group files and backgrounds are LZSA2-packed (tools/lzsa2.py) and get a load address that
puts their end at $C800 (the game loads them at their own address and unpacks in place
to $8800); the house headers get $8800 (loaded with secondary address 0 to HDR).  Names are written in lower case, which c1541 turns into
the plain PETSCII capitals the game asks for ("G00", "BG3").
usage: make_disc.py <c1541> <out.d81> [<out.d64>]"""
import os
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(HERE)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import lzsa2  # noqa: E402
import c64_assets  # noqa: E402
D = os.path.join(ROOT, "build", "data")
CD = os.path.join(ROOT, "build", "c64", "data")           # the room files per house chain (tools/c64_assets.py)
HD = os.path.join(ROOT, "build", "data", "houses")        # the house headers, scores per chain (tools/make_data.py --all)
PRG = os.path.join(ROOT, "build", "glider-c64.prg")
OVLD = os.path.join(ROOT, "build", "c64", "ovl")         # title / closing screens (tools/c64_ovl_assets.py)
OVL_PACKED = ["TMENU", "THELP1", "THELP2", "THELP3", "THELP4", "TCLOSE", "TABOUT1", "TABOUT2", "TABICN", "TIDLE", "TPANEL"]
OVL_RAW = ["TSPR", "TCSPR"]
D64_BLOCKS = 664


def blocks(n):
    return (n + 253) // 254


def rooms_bg():
    """background per room of the first house file of The House (header H0: rooms, next, ROOMBG)"""
    h = open(os.path.join(D, "H0"), "rb").read()
    return list(h[2:2 + h[0]])


def write(c1541, image, kind, files, tmp):
    if os.path.exists(image):
        os.remove(image)
    cmd = [c1541, "-format", "glider,gl", kind, image]
    for name, path in files:
        cmd += ["-write", path, name]
    subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL)


def disc(c1541, image, chain, d64=None):
    """one disc: the house chain `chain` (0: The House)"""
    cd = os.path.join(CD, str(chain))
    hd = os.path.join(HD, str(chain))
    with tempfile.TemporaryDirectory() as tmp:
        def prg(name):
            if name[0] == "G":
                data = c64_assets.add_code(open(os.path.join(cd, name), "rb").read(), name, chain)
            else:
                data = open(os.path.join(hd if name[0] == "H" or name == "SCORES" else D, name), "rb").read()
            p = os.path.join(tmp, name)
            if name[0] == "G" or name.startswith("BG"):
                data = lzsa2.pack(data, 0x4000)         # 16 KB: $8800-$C7FF
                addr = 0xC800 - len(data)
            else:
                addr = 0x8800
            open(p, "wb").write(bytes([addr & 0xFF, addr >> 8]) + data)
            return p, len(data) + 2

        def ovl(name):
            """the overlay (OVL at $3200), its packed screens (ending at $C800: loaded at their own address,
            below bitmap A's last line), its raw sprite files (loaded to CSBUF)"""
            if name == "OVL":
                data, addr = open(os.path.join(ROOT, "build", "c64", "OVL"), "rb").read(), 0x3200
            else:
                data = open(os.path.join(OVLD, name), "rb").read()
                addr = 0xC800 - len(data) if name in OVL_PACKED else 0x5600
                assert name not in OVL_PACKED or addr >= 0xBF40, f"{name}: {len(data)} bytes reach bitmap A"
            p = os.path.join(tmp, name)
            open(p, "wb").write(bytes([addr & 0xFF, addr >> 8]) + data)
            return p, len(data) + 2
        ovlf = [(n.lower(), ovl(n)) for n in ["OVL"] + OVL_PACKED + OVL_RAW]

        groups = sorted(os.listdir(cd)) + sorted(f for f in os.listdir(hd) if f[0] == "H" and f[1:].isdigit())
        bgs = sorted(f for f in os.listdir(D) if f.startswith("BG"))
        allf = [(n, p) for n, (p, _) in ovlf] + [(n.lower(), prg(n)[0]) for n in bgs + groups + ["SCORES"]]
        write(c1541, image, "d81", [("glider", PRG)] + allf, tmp)
        if not d64:
            return
        rbg = rooms_bg()
        h0 = prg("H0")
        sc = prg("SCORES")
        used = blocks(os.path.getsize(PRG)) + blocks(h0[1]) + blocks(sc[1]) + sum(blocks(sz) for _, (_, sz) in ovlf)
        files, have_bg = [("glider", PRG), ("h0", h0[0]), ("scores", sc[0])] + [(n, p) for n, (p, _) in ovlf], set()
        last = 0
        for room in range(len(rbg)):
            need = []
            if rbg[room] != 0xFF and rbg[room] not in have_bg:
                need.append(f"BG{rbg[room]}")
            new = [(n, prg(n)) for n in [f"G0{room:02d}"] + sorted(set(need))]
            cost = sum(blocks(sz) for _, (_, sz) in new)
            if used + cost > D64_BLOCKS:
                break
            used += cost
            have_bg |= {int(n[2:]) for n in need}
            files += [(n.lower(), p) for n, (p, _) in new]
            last = room + 1
        write(c1541, d64, "d64", files, tmp)
        return last, used


def main():
    c1541, d81 = sys.argv[1:3]
    d64 = sys.argv[3] if len(sys.argv) > 3 else None   # the 1541 disc is optional (not built by make)
    got = disc(c1541, d81, 0, d64)
    print(f"wrote {d81} (The House)" + (f", {d64} (rooms 1-{got[0]}, {got[1]} of {D64_BLOCKS} blocks)" if d64 else ""))
    import json
    houses = json.load(open(os.path.join(ROOT, "build", "c64", "houses.json")))
    for c, name, slug in houses:
        if c:
            out = os.path.join(os.path.dirname(d81), f"glider-c64-{slug}.d81")
            disc(c1541, out, c)
            print(f"wrote {out} ({name})")


if __name__ == "__main__":
    main()
