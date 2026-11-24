#!/usr/bin/env python3
"""The Mac's sampled sounds (tools/sound_extract.py) as SN76489 effects: tone and noise at 50
updates a second, one tone channel and the noise channel per effect.

analyse(pcm, rate) -> frames: [(tone_period, tone_atten, noise_rate, noise_atten)] per 20 ms
  - 20 ms frames; the loudest frame of the sound sets 0 dB
  - a frame is TONE when its autocorrelation has a clear peak between 122 Hz and 4 kHz (the
    chip's range: 125,000 / period with a 10 bit period), else NOISE (white; the rate by the
    spectral centroid: three fixed rates, the BBC's chip clock is 4 MHz)
  - attenuation in the chip's steps of 2 dB (0 = loud, 15 = off)
render(frames) -> 22,050 Hz float samples: what the chip would make of the frames

usage: sound_synth.py [outdir]   writes <n>_<name>_orig.wav and _sn.wav for every sound
(the headless way to hear the conversion; the game plays the same frames)"""
import os
import struct
import sys
import wave

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import sound_extract  # noqa: E402

CLOCK = 4_000_000 / 32            # the SN76489's tone counter rate on the BBC: 125,000 Hz
FRAME = 0.02                      # 50 updates a second
NOISE_DIV = (512, 1024, 2048)     # noise shift register clock = 4 MHz / 32 / 16 ... the three fixed rates
VOL = [10 ** (-2 * a / 20) for a in range(15)] + [0.0]       # 2 dB per step, 15 = off
OUT_RATE = 22050


def analyse(pcm, rate):
    n = int(rate * FRAME)
    nfr = max(1, int(np.ceil(len(pcm) / n)))
    pad = np.zeros(nfr * n + 400, np.float32)
    pad[:len(pcm)] = pcm
    rms = np.array([np.sqrt(np.mean(pad[i * n:(i + 1) * n] ** 2)) for i in range(nfr)])
    top = rms.max() or 1.0
    frames = []
    lagmin, lagmax = int(rate / 4000), int(rate / 122)
    for i in range(nfr):
        seg = pad[i * n:i * n + n + lagmax]
        core = seg[:n] - seg[:n].mean()
        r = rms[i]
        if r < 0.03 * top:
            frames.append((0, 15, 0, 15))
            continue
        atten = int(min(15, max(0, round(-20 * np.log10(r / top) / 2))))
        e0 = np.dot(core, core) + 1e-9
        best, bl = 0.0, 0
        for lag in range(lagmin, lagmax + 1):
            sh = seg[lag:lag + n] - seg[lag:lag + n].mean()
            c = np.dot(core, sh) / np.sqrt(e0 * (np.dot(sh, sh) + 1e-9))
            if c > best:
                best, bl = c, lag
        if best > 0.55:                                   # tonal
            f = rate / bl
            period = int(min(1023, max(1, round(CLOCK / f))))
            frames.append((period, atten, 0, 15))
        else:                                             # noise
            spec = np.abs(np.fft.rfft(core * np.hanning(n)))
            freqs = np.fft.rfftfreq(n, 1 / rate)
            cen = (spec * freqs).sum() / (spec.sum() + 1e-9)
            nr = 0 if cen > 3500 else (1 if cen > 1800 else 2)
            frames.append((0, 15, nr, atten))
    return frames


def render(frames):
    n = int(OUT_RATE * FRAME)
    out = np.zeros(len(frames) * n, np.float32)
    phase = 0.0
    lfsr = 0x8000
    nacc = 0.0
    nbit = 1
    for i, (period, ta, nrate, na) in enumerate(frames):
        seg = np.zeros(n, np.float32)
        if ta < 15 and period:
            f = CLOCK / period
            t = phase + np.arange(n) * f / OUT_RATE
            seg += VOL[ta] * np.where((t % 1.0) < 0.5, 1.0, -1.0) * 0.5
            phase = (phase + n * f / OUT_RATE) % 1.0
        if na < 15:
            step = (4_000_000 / 32 / NOISE_DIV[nrate]) / OUT_RATE      # shift register clocks per output sample
            for k in range(n):
                nacc += step
                while nacc >= 1.0:
                    nacc -= 1.0
                    fb = (lfsr ^ (lfsr >> 3)) & 1                      # white noise: taps 0 and 3
                    lfsr = (lfsr >> 1) | (fb << 15)
                    nbit = lfsr & 1
                seg[k] += VOL[na] * (1.0 if nbit else -1.0) * 0.5
        out[i * n:(i + 1) * n] = seg
    return out


def write_wav(path, x, rate):
    x = np.clip(x, -1, 1)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(int(rate))
        w.writeframes((x * 32000).astype("<i2").tobytes())


def resample(x, r0, r1):
    n = int(len(x) * r1 / r0)
    return np.interp(np.arange(n) * r0 / r1, np.arange(len(x)), x).astype(np.float32)


def main():
    outdir = sys.argv[1] if len(sys.argv) > 1 else os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "build", "sound_preview")
    os.makedirs(outdir, exist_ok=True)
    total = 0
    for rid, (name, rate, pcm) in sorted(sound_extract.load().items()):
        n = rid - 1000
        frames = analyse(pcm, rate)
        tone = sum(1 for f in frames if f[1] < 15)
        noise = sum(1 for f in frames if f[3] < 15)
        base = f"{n:02d}_{name.replace(' ', '').replace('!', '')}"
        write_wav(os.path.join(outdir, base + "_orig.wav"), resample(pcm * 2, rate, OUT_RATE), OUT_RATE)
        write_wav(os.path.join(outdir, base + "_sn.wav"), render(frames), OUT_RATE)
        total += len(frames)
        print(f"{n:2d} {name:16s} {len(frames):3d} frames: {tone:3d} tone, {noise:3d} noise")
    print(f"{total} frames in all; written to {outdir}")


if __name__ == "__main__":
    main()
