#!/usr/bin/env python3
"""Parse Glider 4.0 house files (raw data fork, 13830 bytes).

Layout derived from houseRec / roomData / objectData in
Glider_405/Sources/G-Globals.p (MPW/THINK Pascal packing: Booleans are
1 byte, Integers word-aligned, string[n] = n+1 bytes padded to even).
  houseRec header = 1270 bytes, then 40 x roomData (314 bytes each).
"""
import struct
import sys

HOUSE_SIZE = 13830
ROOM_BASE = 1270
ROOM_SIZE = 314

OBJ_NAMES = {
    0: "nulObj", 1: "table", 2: "shelf", 3: "books", 4: "cabnet",
    5: "extRct", 6: "obsRct", 8: "flrVnt", 9: "celVnt", 10: "celDct",
    11: "candle", 12: "lftFan", 13: "ritFan", 16: "clock", 17: "paper",
    18: "grease", 19: "bnsRct", 20: "battry", 21: "rbrBnd", 24: "litSwt",
    25: "outlet", 26: "thermo", 27: "shredr", 28: "pwrSwt", 29: "guitar",
    32: "drip", 33: "toastr", 34: "ball", 35: "fshBwl", 36: "teaKtl",
    37: "window", 40: "paintg", 41: "mirror", 42: "basket", 43: "macTsh",
    44: "upStar", 45: "dnStar",
}


def pstr(b):
    return b[1:1 + b[0]].decode("mac_roman")


def parse(path):
    d = open(path, "rb").read()
    if len(d) != HOUSE_SIZE:
        raise ValueError(f"{path}: {len(d)} bytes, expected {HOUSE_SIZE}")
    version, nrooms = struct.unpack(">hh", d[0:4])
    house = {
        "version": version,
        "nrooms": nrooms,
        "pictFile": pstr(d[1168:1202]),
        "nextFile": pstr(d[1202:1236]),
        "firstFile": pstr(d[1236:1270]),
        "rooms": [],
    }
    for i in range(nrooms):
        r = d[ROOM_BASE + i * ROOM_SIZE:ROOM_BASE + (i + 1) * ROOM_SIZE]
        nobj, back = struct.unpack(">hh", r[26:30])
        room = {
            "name": pstr(r[0:26]),
            "nobj": nobj,
            "backPictID": back,
            "tileOrder": list(struct.unpack(">8h", r[30:46])),
            "leftOpen": bool(r[46]),
            "rightOpen": bool(r[47]),
            "animateKind": struct.unpack(">h", r[48:50])[0],
            "animateNumber": struct.unpack(">h", r[50:52])[0],
            "animateDelay": struct.unpack(">i", r[52:56])[0],
            "conditionCode": struct.unpack(">h", r[56:58])[0],
            "objects": [],
        }
        for j in range(16):
            o = r[58 + j * 16:58 + (j + 1) * 16]
            kind, t, l, b, rt, amount, extra = struct.unpack(">h4hhh", o[:14])
            room["objects"].append({
                "kind": kind, "name": OBJ_NAMES.get(kind, f"?{kind}"),
                "rect": (t, l, b, rt), "amount": amount, "extra": extra,
                "isOn": bool(o[14]),
            })
        house["rooms"].append(room)
    return house


if __name__ == "__main__":
    h = parse(sys.argv[1])
    print(f"version {h['version']}  rooms {h['nrooms']}  pictFile '{h['pictFile']}'"
          f"  next '{h['nextFile']}'  first '{h['firstFile']}'")
    for i, r in enumerate(h["rooms"], 1):
        objs = ", ".join(o["name"] for o in r["objects"][:r["nobj"]])
        print(f"{i:2d} {r['name']:<24} back {r['backPictID']} tiles {r['tileOrder']}"
              f" L{int(r['leftOpen'])}R{int(r['rightOpen'])}  {objs}")
