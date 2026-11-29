#!/usr/bin/env python3
"""The Mac's sampled sounds (tools/sound_extract.py) as SN76489 effects: tone and noise at 50
updates a second, one tone channel and the noise channel per effect.

analyse(pcm, rate) -> frames: [(tone_period, tone_atten, noise_rate, noise_atten)] per 20 ms
  - 20 ms frames; the loudest frame of the sound sets 0 dB
  - the pitch by YIN; a pitched frame between 122 Hz and 4 kHz is TONE (125,000 / period, 10 bit
    period), one between 33 and 122 Hz (below the tone channels) is BASS: periodic noise clocked
    by tone 2, noise_rate 3, period = N, 125,000 / (15 N) Hz (the BBC chip's 15 bit register: the
    smspower.org SN76489 notes); else NOISE (white; the rate by the spectral centroid)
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
NOISE_DIV = (512, 1024, 2048)     # the noise shift register is clocked at 4 MHz / 512, 1024 or 2048 (the three fixed
                                  # rates: 7.8, 3.9, 2.0 kHz - the same counter as a tone of period 16, 32, 64)
VOL = [10 ** (-2 * a / 20) for a in range(15)] + [0.0]       # 2 dB per step, 15 = off
OUT_RATE = 22050
# the game shifts the noise with tone 2 (noise control 3) at these periods: 244 / 122 / 122 shifts a second - the low,
# rumbling noise of the first previews (the user chose those); the chip's own fixed rates (NOISE_DIV) are a bright hiss
NZPER = (512, 1023, 1023)


BASS_MIN = 33                     # periodic noise (below): 125,000 / (15 * N) Hz with N 68..255 (one script byte)
YIN_TH = 0.35                     # YIN: a frame is pitched when its normalised difference dips below this


def _yin(seg, n, lmin, lmax):
    """the period (in samples) of seg[:n] by YIN (de Cheveigne & Kawahara 2002): the first dip of the cumulative mean
    normalised difference below YIN_TH (its local minimum), else the deepest one; -> (lag, dip)"""
    d = np.array([np.dot(seg[:n] - seg[l:l + n], seg[:n] - seg[l:l + n]) for l in range(1, lmax + 1)])
    cm = d * np.arange(1, lmax + 1) / np.maximum(np.cumsum(d), 1e-12)
    for l in range(lmin, lmax):
        if cm[l - 1] < YIN_TH:
            while l < lmax and cm[l] < cm[l - 1]:
                l += 1
            return l, cm[l - 1]
    l = lmin + int(np.argmin(cm[lmin - 1:lmax - 1]))
    return l, cm[l - 1]


def analyse(pcm, rate):
    n = int(rate * FRAME)
    nfr = max(1, int(np.ceil(len(pcm) / n)))
    lagmin, lagmax = int(rate / 4000), int(rate / BASS_MIN)
    pad = np.zeros(nfr * n + lagmax + 2, np.float32)
    pad[:len(pcm)] = pcm
    rms = np.array([np.sqrt(np.mean(pad[i * n:(i + 1) * n] ** 2)) for i in range(nfr)])
    top = rms.max() or 1.0
    frames = []
    for i in range(nfr):
        seg = pad[i * n:i * n + n + lagmax + 1].astype(np.float64)
        seg = seg - seg[:n].mean()
        core = seg[:n]
        r = rms[i]
        if r < 0.03 * top:
            frames.append((0, 15, 0, 15))
            continue
        atten = int(min(15, max(0, round(-20 * np.log10(r / top) / 2))))
        lag, dip = _yin(seg, n, lagmin, lagmax)
        f = rate / lag
        if dip < YIN_TH and f >= CLOCK / 1023:                       # tone
            frames.append((int(min(1023, max(1, round(CLOCK / f)))), atten, 0, 15))
        elif dip < YIN_TH:                                           # bass: periodic noise clocked by tone 2
            frames.append((int(min(255, max(68, round(CLOCK / (15 * f))))), 15, 3, atten))
        else:                                                        # noise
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
    pacc, ppos = 0.0, 0
    for i, (period, ta, nrate, na) in enumerate(frames):
        seg = np.zeros(n, np.float32)
        if ta < 15 and period:
            f = CLOCK / period
            t = phase + np.arange(n) * f / OUT_RATE
            seg += VOL[ta] * np.where((t % 1.0) < 0.5, 1.0, -1.0) * 0.5
            phase = (phase + n * f / OUT_RATE) % 1.0
        if na < 15 and nrate == 3:                                   # periodic: 1 in 15, a shift per tone 2 cycle
            step = (CLOCK / period) / OUT_RATE
            for k in range(n):
                pacc += step
                while pacc >= 1.0:
                    pacc -= 1.0
                    ppos = (ppos + 1) % 15
                seg[k] += VOL[na] * ((1.0 if ppos == 0 else 0.0) - 1 / 15)
        elif na < 15:
            step = (CLOCK / NZPER[nrate]) / OUT_RATE               # shift register clocks per output sample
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
        noise = sum(1 for f in frames if f[3] < 15 and f[2] < 3)
        bass = sum(1 for f in frames if f[3] < 15 and f[2] == 3)
        base = f"{n:02d}_{name.replace(' ', '').replace('!', '')}"
        write_wav(os.path.join(outdir, base + "_orig.wav"), resample(pcm * 2, rate, OUT_RATE), OUT_RATE)
        write_wav(os.path.join(outdir, base + "_sn.wav"), render(frames), OUT_RATE)
        total += len(frames)
        print(f"{n:2d} {name:16s} {len(frames):3d} frames: {tone:3d} tone, {bass:3d} bass, {noise:3d} noise")
    print(f"{total} frames in all; written to {outdir}")


if __name__ == "__main__":
    main()
