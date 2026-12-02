#!/usr/bin/env python3
"""Read the resources out of Glider_405/Glider.r, a DeRez listing of the application's
resource fork (Mac line endings, MacRoman text): blocks of the form

    data 'TYPE' (id[, "name"][, attributes]) {
        $"0123 4567 ..."            /* comment */
    };

load() returns {type: {id: bytes}}.
"""
import os
import re

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GLIDER_R = os.path.join(ROOT, "Glider_405", "Glider.r")

_BLOCK = re.compile(r"^data '(.{4})' \((-?\d+)[^)]*\) \{\n(.*?)^\};", re.S | re.M)
_HEX = re.compile(r'\$"([0-9A-Fa-f ]*)"')


def load(path=GLIDER_R):
    text = open(path, "rb").read().decode("mac_roman").replace("\r", "\n")
    out = {}
    for m in _BLOCK.finditer(text):
        hexs = "".join(_HEX.findall(m.group(3))).replace(" ", "")
        out.setdefault(m.group(1), {})[int(m.group(2))] = bytes.fromhex(hexs)
    return out


def icon(res, n):
    """'ICON' n: 32 x 32, 1 bit, rows of 4 bytes (1 = black) -> list of 32 rows of 32 ints"""
    d = res["ICON"][n]
    assert len(d) == 128
    return [[(d[y * 4 + x // 8] >> (7 - x % 8)) & 1 for x in range(32)] for y in range(32)]
