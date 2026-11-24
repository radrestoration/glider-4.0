#!/usr/bin/env python3
"""Glider_Sound_Files/snd.r (Rez source of the Mac 'snd ' resources, hex data) -> PCM.
Each resource is a type 1 'snd ': header (format 1, one synth = sampled, init, commands) with a
bufferCmd pointing at a sampled sound header: samplePtr, length, sampleRate (Fixed 16.16),
loopStart, loopEnd, encode (0 = standard 8 bit), baseFrequency; then the unsigned bytes.
DoTheSound(n) plays resource 1000 + n (G-GlobalUtils.p DoTheSound -> SMSStart(n))."""
import os
import re
import struct

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
SND_R = os.path.join(os.path.dirname(HERE), "Glider_Sound_Files", "snd.r")


def load():
    """-> {resource id: (name, rate in Hz, samples as float -1..1)}"""
    text = open(SND_R, encoding="latin-1").read()
    out = {}
    for m in re.finditer(r"data 'snd ' \((\d+), \"([^\"]*)\"\) \{(.*?)\n\};", text, re.S):
        rid, name, body = int(m.group(1)), m.group(2), m.group(3)
        hexs = "".join(re.findall(r'\$"([0-9A-Fa-f ]*)"', body)).replace(" ", "")
        data = bytes.fromhex(hexs)
        fmt, nsyn = struct.unpack(">hh", data[:4])
        assert fmt == 1, (rid, fmt)
        p = 4 + 6 * nsyn                       # synth list: id (2) + init option (4) each
        ncmd = struct.unpack(">h", data[p:p + 2])[0]
        p += 2
        sample_off = None
        for i in range(ncmd):
            cmd, p1, p2 = struct.unpack(">hhi", data[p:p + 8])
            p += 8
            if (cmd & 0x7FFF) in (80, 81):     # bufferCmd / soundCmd: param2 = offset of the sound header
                sample_off = p2
        assert sample_off is not None, rid
        ptr, length, rate = struct.unpack(">iiI", data[sample_off:sample_off + 12])
        encode = data[sample_off + 20]
        assert encode == 0, (rid, encode)
        pcm = np.frombuffer(data[sample_off + 22:sample_off + 22 + length], np.uint8).astype(np.float32)
        out[rid] = (name, rate / 65536.0, (pcm - 128.0) / 128.0)
    return out


if __name__ == "__main__":
    for rid, (name, rate, x) in sorted(load().items()):
        print(f"{rid - 1000:2d} {name:16s} {rate:8.1f} Hz {len(x):6d} samples {len(x) / rate:5.2f} s  peak {abs(x).max():.2f}")
