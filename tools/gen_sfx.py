#!/usr/bin/env python3
"""HEMOWORKS designed SFX palette generator.

Implements the sound brief (audit 2026-12-01, sections 4-6 and 9): every SFX
is synthesised from scratch with numpy/scipy, no samples.

Sonic identity ("the Host sings in D; the crystals do not"):
  * everything that belongs to the living ship (heart, tissue, blood, immune
    cells, UI monitor, rewards) is tonal and uses only D major pentatonic
    (D E F# A B), with C#/G as rare colour notes;
  * everything the crystalline invaders do is inharmonic (free-bar and
    glass-bowl partial ratios, crackle, scrape).

Mastering per file:
  high-pass (30 Hz for heart/boss/big events, 40-60 Hz for low pops, 70-400 Hz
  for the rest), 1 ms safety fade-in, cosine fade-out to true zero, loudness
  normalised to the tier target in L100 (BS.1770 K-weighted maximum over any
  100 ms window), then a zero-phase look-ahead limiter only if the
  4x-oversampled true peak would exceed -1.5 dBFS.

Automatic checks (report.csv "checks" column, red names on the sheet):
  L100 within 1 dB of the tier target, true peak, tail budget, energy above
  200 Hz, energy above 6 kHz (T0-T3), key (tonal sounds), limiter gain, and
  since the critic pass (2026-12-02): L100 lost on a 300 Hz laptop speaker
  (<= 4 dB unless excepted), approximate sharpness for T0-T2 (<= 2.0 acum),
  and confusable pairs (pairs.csv, onset-aligned mel-spectrogram corr < 0.85).

Output (44.1 kHz, mono, 16-bit PCM):
  <out>/wav/<name>.wav        every sound (variant 1 for sounds with variants)
  <out>/wav/<name>_<k>.wav    k = 1..n for frequent sounds (round-robin pool)
  <out>/report.csv            measurements and automatic checks per file
  <out>/pairs.csv             similarity of sounds that must stay distinct
  <out>/spectrograms.png      contact sheet, one panel per sound
  <out>/montage*.wav          optional 60 s battle fatigue test (--montage)

Deterministic: every sound and variant has its own fixed seed.
Exit code 1 when any check fails.

Usage:
  python tools/gen_sfx.py --out <dir> [--only a,b] [--no-sheet]
                          [--montage <music_tension.wav>]
  (decode the montage music first, stereo 44.1 kHz:
   ffmpeg -i assets/audio/music_tension.ogg -ar 44100 music_tension.wav)
"""

from __future__ import annotations

import argparse
import csv
import glob
import math
import os
import re
import shutil
import sys
import time
import wave
import zlib

import numpy as np
from scipy.ndimage import minimum_filter1d, uniform_filter1d
from scipy.signal import (butter, fftconvolve, find_peaks, istft, lfilter,
                          resample_poly, sosfilt, stft)

SR = 44100
SEED = 20261201
TAU = 2.0 * math.pi
LN1000 = math.log(1000.0)  # exp(-LN1000 * t / t60) reaches -60 dB at t60
TP_CEIL_DB = -1.5

# =========================================================================== pitch

_PC = {"C": 0, "C#": 1, "D": 2, "D#": 3, "E": 4, "F": 5, "F#": 6, "G": 7,
       "G#": 8, "A": 9, "A#": 10, "B": 11}
_PC_NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
PENTA = {2, 4, 6, 9, 11}   # D E F# A B
COLOUR = {1, 7}            # C# G (allowed rarely)


def N(name: str) -> float:
    """Equal-tempered frequency of a note name such as 'F#5' (A4 = 440 Hz)."""
    m = re.fullmatch(r"([A-G]#?)(\d)", name)
    midi = 12 * (int(m.group(2)) + 1) + _PC[m.group(1)]
    return 440.0 * 2.0 ** ((midi - 69) / 12.0)


def detune(f, cents: float):
    return f * 2.0 ** (cents / 1200.0)


# =========================================================================== basics


def ns(dur: float) -> int:
    return max(1, int(round(dur * SR)))


def tt(dur: float) -> np.ndarray:
    return np.arange(ns(dur)) / SR


def buf(dur: float) -> np.ndarray:
    return np.zeros(ns(dur))


def db(x: float) -> float:
    return 10.0 ** (x / 20.0)


def put(dst: np.ndarray, src: np.ndarray, at: float = 0.0, gain: float = 1.0) -> np.ndarray:
    """Mix src into dst at `at` seconds (clipped to dst)."""
    i = int(round(at * SR))
    if i >= len(dst):
        return dst
    j = min(len(dst), i + len(src))
    dst[i:j] += gain * src[: j - i]
    return dst


def peaknorm(x: np.ndarray) -> np.ndarray:
    p = float(np.max(np.abs(x)))
    return x / p if p > 1e-12 else x


def rmsnorm(x: np.ndarray) -> np.ndarray:
    r = float(np.sqrt(np.mean(x * x)))
    return x / r if r > 1e-12 else x


def sat(x: np.ndarray, drive: float = 1.5) -> np.ndarray:
    """Gentle tanh saturation that keeps the input peak level."""
    p = float(np.max(np.abs(x)))
    if p < 1e-12:
        return x
    return np.tanh(drive * x / p) / math.tanh(drive) * p


# =========================================================================== envelopes


def env_ar(dur: float, attack: float = 0.002, t60: float = 0.1, hold: float = 0.0) -> np.ndarray:
    """Raised-cosine attack, optional hold, exponential decay (t60 = time to -60 dB)."""
    t = tt(dur)
    e = np.exp(-LN1000 * np.maximum(t - attack - hold, 0.0) / max(t60, 1e-4))
    if attack > 0:
        u = np.clip(t / attack, 0.0, 1.0)
        e = e * (0.5 - 0.5 * np.cos(np.pi * u))
    return e


def env_pts(dur: float, pts) -> np.ndarray:
    """Breakpoint curve [(t, value), ...] with cosine interpolation (holds the ends)."""
    t = tt(dur)
    ts = np.array([p[0] for p in pts], float)
    vs = np.array([p[1] for p in pts], float)
    i = np.clip(np.searchsorted(ts, t, side="right") - 1, 0, len(ts) - 2)
    span = np.maximum(ts[i + 1] - ts[i], 1e-9)
    u = np.clip((t - ts[i]) / span, 0.0, 1.0)
    w = 0.5 - 0.5 * np.cos(np.pi * u)
    return vs[i] + (vs[i + 1] - vs[i]) * w


# =========================================================================== frequency paths


def fpath(f, dur: float) -> np.ndarray:
    n = ns(dur)
    if np.ndim(f) == 0:
        return np.full(n, float(f))
    f = np.asarray(f, float)
    if len(f) >= n:
        return f[:n]
    return np.concatenate([f, np.full(n - len(f), f[-1])])


def fexp(f0: float, f1: float, dur: float, tau: float) -> np.ndarray:
    """Exponential approach from f0 to f1 (pitch drops, landing glides)."""
    return f1 + (f0 - f1) * np.exp(-tt(dur) / tau)


def flog(f0: float, f1: float, dur: float, t0: float = 0.0, t1: float | None = None,
         s: bool = False) -> np.ndarray:
    """Log-frequency glide between t0 and t1, held outside; optional S-curve."""
    t = tt(dur)
    t1 = dur if t1 is None else t1
    u = np.clip((t - t0) / max(t1 - t0, 1e-9), 0.0, 1.0)
    if s:
        u = 0.5 - 0.5 * np.cos(np.pi * u)
    return f0 * (f1 / f0) ** u


def sw(v0: float, v1: float, t0: float, t1: float, log: bool = True, s: bool = True):
    """Callable time -> value sweep for the STFT noise shapers."""
    def fn(t):
        u = np.clip((t - t0) / max(t1 - t0, 1e-9), 0.0, 1.0)
        if s:
            u = 0.5 - 0.5 * np.cos(np.pi * u)
        return v0 * (v1 / v0) ** u if log else v0 + (v1 - v0) * u
    return fn


def phase(f, dur: float, ph0: float = 0.0) -> np.ndarray:
    fp = fpath(f, dur)
    return ph0 + TAU * (np.cumsum(fp) - fp[0]) / SR


# =========================================================================== oscillators


def sine(f, dur: float, ph0: float = 0.0) -> np.ndarray:
    return np.sin(phase(f, dur, ph0))


def additive(f, dur: float, parts, ph0: float = 0.0) -> np.ndarray:
    """Partials on one phase path. parts: (ratio, level_db[, t60])."""
    ph = phase(f, dur, ph0)
    fmax = float(np.max(fpath(f, dur)))
    t = tt(dur)
    out = np.zeros(len(ph))
    for k, p in enumerate(parts):
        r, lev = p[0], p[1]
        if r * fmax > 18000.0:
            continue
        y = np.sin(r * ph + 0.7 * k)
        if len(p) > 2 and p[2]:
            y = y * np.exp(-LN1000 * t / p[2])
        out += db(lev) * y
    return out


# Harmonic sets that stay inside the key.  On a D or A root, 5/10/15 give
# F#/C# (in set / colour); harmonic 7 (C on D) is always skipped.
KEYED = (1, 2, 3, 4, 5, 6, 8, 9, 10, 12, 15, 16)
KEYED_SAFE = (1, 2, 3, 4, 6, 8, 12, 16)   # octaves and fifths only: any root


def ksaw(f, dur: float, harms=KEYED, tilt: float = 1.0, ph0: float = 0.0) -> np.ndarray:
    """Band-limited additive 'saw' using only in-key harmonics."""
    ph = phase(f, dur, ph0)
    fmax = float(np.max(fpath(f, dur)))
    out = np.zeros(len(ph))
    for h in harms:
        if h * fmax > 16000.0:
            continue
        out += np.sin(h * ph + 0.37 * h) / h ** tilt
    return out


# =========================================================================== filters and noise


def _sos(kind: str, f, order: int):
    return butter(order, f, btype=kind, fs=SR, output="sos")


def lpf(x: np.ndarray, fc: float, order: int = 2) -> np.ndarray:
    return sosfilt(_sos("lowpass", min(fc, SR * 0.45), order), x)


def hpf(x: np.ndarray, fc: float, order: int = 2) -> np.ndarray:
    return sosfilt(_sos("highpass", fc, order), x)


def bpf(x: np.ndarray, lo: float, hi: float, order: int = 2) -> np.ndarray:
    return sosfilt(_sos("bandpass", [lo, min(hi, SR * 0.45)], order), x)


def nband(dur: float, lo: float, hi: float, rng, order: int = 2) -> np.ndarray:
    """Band-passed white noise, unit RMS (20 ms filter pre-roll discarded)."""
    pre = ns(0.02)
    x = bpf(rng.standard_normal(ns(dur) + pre), lo, hi, order)[pre:]
    return rmsnorm(x[: ns(dur)])


def snoise(dur: float, rng, gain, nper: int = 1024) -> np.ndarray:
    """Noise shaped in the STFT domain by gain(t, f): moving bands, formants."""
    hop = nper // 4
    n = ns(dur)
    x = rng.standard_normal(n + nper)
    f, t, z = stft(x, fs=SR, nperseg=nper, noverlap=nper - hop)
    g = np.broadcast_to(gain(t[None, :], f[:, None]), z.shape)
    _, y = istft(z * g, fs=SR, nperseg=nper, noverlap=nper - hop)
    return rmsnorm(y[:n])


def _val(v, t):
    return v(t) if callable(v) else v


def g_band(fc, bw_oct: float = 0.5, lo: float = 20.0, hi: float = 20000.0):
    """Gaussian band on a log-frequency axis (centre may move), soft lo/hi limits."""
    def g(t, f):
        ff = np.maximum(f, 1.0)
        gg = np.exp(-0.5 * (np.log2(ff / _val(fc, t)) / bw_oct) ** 2)
        return gg / (1.0 + (lo / ff) ** 8) / (1.0 + (ff / hi) ** 8)
    return g


def g_formant(f1, f2, b1: float = 110.0, b2: float = 160.0, l2_db: float = -4.0):
    """Two vowel-like formant peaks (may move): wet squelch, gulp, 'kh', 'oo'."""
    def g(t, f):
        a = np.exp(-0.5 * ((f - _val(f1, t)) / b1) ** 2)
        b = db(l2_db) * np.exp(-0.5 * ((f - _val(f2, t)) / b2) ** 2)
        return a + b
    return g


def lp_sweep(x: np.ndarray, fc, poles: int = 2, block: int = 32) -> np.ndarray:
    """Time-varying one-pole low-pass cascade (fc: scalar, array or callable of t)."""
    n = len(x)
    t = np.arange(n) / SR
    if callable(fc):
        fcs = fc(t)
    elif np.ndim(fc) == 0:
        fcs = np.full(n, float(fc))
    else:
        fcs = np.asarray(fc, float)
        fcs = np.concatenate([fcs, np.full(max(0, n - len(fcs)), fcs[-1])])[:n]
    y = np.asarray(x, float)
    for _ in range(poles):
        z = np.zeros(1)
        out = np.empty(n)
        for i in range(0, n, block):
            c = fcs[min(i + block // 2, n - 1)]
            a = 1.0 - math.exp(-TAU * c / SR)
            seg, z = lfilter([a], [1.0, a - 1.0], y[i:i + block], zi=z)
            out[i:i + block] = seg
        y = out
    return y


_IR_CACHE: dict = {}


def reverb(x: np.ndarray, t60: float = 0.6, wet: float = 0.2, predelay: float = 0.012,
           damp: float = 6500.0, hf_mult: float = 0.45) -> np.ndarray:
    """Short convolution reverb with a generated, HF-damped decaying-noise IR."""
    key = (round(t60, 3), predelay, damp, hf_mult)
    if key not in _IR_CACHE:
        r = np.random.default_rng([SEED, 99, int(t60 * 1000)])
        t = tt(t60 * 1.05)
        nz = r.standard_normal(len(t))
        low = lpf(nz, 2200.0) * np.exp(-LN1000 * t / t60)
        high = hpf(nz, 2200.0) * np.exp(-LN1000 * t / (t60 * hf_mult))
        ir = lpf(low + high, damp) * np.clip(t / 0.006, 0.0, 1.0)
        ir = np.concatenate([np.zeros(ns(predelay)), ir])
        _IR_CACHE[key] = ir / math.sqrt(float(np.sum(ir ** 2)))
    y = fftconvolve(x, _IR_CACHE[key])[: len(x)]
    return x + wet * y


# =========================================================================== instruments


def blip(f: float, dur: float = 0.08, attack: float = 0.002, t60: float = 0.07,
         h2_db: float = -16.0) -> np.ndarray:
    """Monitor blip: sine plus a soft octave partial."""
    return additive(f, dur, ((1, 0.0), (2, h2_db))) * env_ar(dur, attack, t60)


def pluck(f: float, dur: float, t60: float = 0.12,
          parts=((1, 0.0), (2, -9.0), (3, -15.0), (4, -21.0)), attack: float = 0.002) -> np.ndarray:
    """Soft muted pluck: upper harmonics die faster."""
    t = tt(dur)
    out = np.zeros(len(t))
    for k, (r, lev) in enumerate(parts):
        out += db(lev) * np.sin(TAU * f * r * t + 0.6 * k) * np.exp(-LN1000 * t / (t60 / (1 + 0.6 * (r - 1))))
    return out * env_ar(dur, attack, 1e9)


def bubble(f: float, dur: float = 0.05, rise: float = 0.35, t60: float | None = None,
           land: float = 0.0, land_tau: float = 0.004, attack: float = 0.0008) -> np.ndarray:
    """Minnaert bubble. land > 0: glide up from f*(1-land) and land on f (pitched)."""
    t = tt(dur)
    if land > 0:
        fp = f * (1.0 - land * np.exp(-t / land_tau))
    else:
        fp = f * (1.0 + rise * t / dur)
    return np.sin(phase(fp, dur)) * env_ar(dur, attack, t60 or dur)


def plop(f0: float, f1: float, dur: float, tau: float = 0.015, t60: float | None = None,
         attack: float = 0.001, harms=((1, 0.0),), drive: float = 0.0) -> np.ndarray:
    """Body thump / wet plop: sine (plus harmonics) with a fast pitch drop."""
    y = additive(fexp(f0, f1, dur, tau), dur, harms) * env_ar(dur, attack, t60 or dur)
    return sat(y, drive) if drive > 0 else y


BELL = ((1, 0.0, 1.0), (2, -12.0, 0.55), (3, -20.0, 0.38))


def bell(f: float, dur: float, t60: float = 0.8, parts=BELL, attack: float = 0.002,
         ting_db: float | None = -20.0, beat: float = 0.0) -> np.ndarray:
    """Harmonic glass-celesta bell (consonant, unlike the enemies' glass).

    The strike 'ting' uses harmonics 4 and 6 (two octaves, octave+fifth), so
    even the bright onset stays in key.
    """
    t = tt(dur)
    out = np.zeros(len(t))
    for k, (r, lev, m) in enumerate(parts):
        fr = f * r
        if fr > 17000.0:
            continue
        y = np.sin(TAU * fr * t + 0.5 * k)
        if beat:
            y = 0.82 * y + 0.18 * np.sin(TAU * (fr + beat * r) * t + 1.1 * k)
        out += db(lev) * y * np.exp(-LN1000 * t / (t60 * m))
    if ting_db is not None:
        for r, lev in ((4, 0.0), (6, -5.0)):
            if f * r < 17000.0:
                out += db(ting_db + lev) * np.sin(TAU * f * r * t) * np.exp(-LN1000 * t / 0.035)
    return out * env_ar(dur, attack, 1e9)


BAR = (1.0, 2.756, 5.404, 8.933)    # free-bar modes
BOWL = (1.0, 2.32, 4.25, 6.63)      # glass-bowl modes


def glass(f0: float, dur: float, ratios=BAR, levels=(0, -7, -14, -20),
          t60s=(0.25, 0.14, 0.07, 0.04), rng=None, jitter: float = 0.006,
          attack: float = 0.0004, beat: float = 0.0, fmax: float = 16000.0) -> np.ndarray:
    """Inharmonic crystal partials, each with its own fast decay."""
    t = tt(dur)
    out = np.zeros(len(t))
    for k, r in enumerate(ratios):
        if k >= len(levels):
            break
        jit = rng.uniform(-jitter, jitter) if rng is not None else 0.0
        fr = f0 * r * (1.0 + jit)
        if fr > fmax:
            continue
        ph = rng.uniform(0, TAU) if rng is not None else 0.0
        y = np.sin(TAU * fr * t + ph)
        if beat:
            y = 0.75 * y + 0.25 * np.sin(TAU * (fr + beat * (k + 1)) * t)
        out += db(levels[k]) * y * np.exp(-LN1000 * t / t60s[k])
    return out * env_ar(dur, attack, 1e9)


def crackle(dur: float, rate: float, rng, lo: float, hi: float, env=None) -> np.ndarray:
    """Sparse random impulses through a resonant band: fizz, crackle, scratch."""
    n = ns(dur)
    x = np.zeros(n)
    k = max(1, int(rng.poisson(rate * dur)))
    idx = rng.integers(0, n, k)
    amp = rng.lognormal(0.0, 0.7, k) * rng.choice([-1.0, 1.0], k)
    np.add.at(x, idx, amp)
    if env is not None:
        x *= env
    return peaknorm(bpf(x, lo, hi, 2))


def sparkle(dur: float, rng, lo: float = 6000.0, hi: float = 10000.0, density: float = 160.0) -> np.ndarray:
    """Reward 'air': sparse tiny high pings plus a faint wash (6-10 kHz)."""
    out = buf(dur)
    k = max(3, int(rng.poisson(density * dur)))
    for _ in range(k):
        at = rng.uniform(0.0, max(dur - 0.008, 0.001))
        f = rng.uniform(lo, hi)
        g = (0.55 + 0.45 * rng.random()) * (1.0 - 0.7 * at / dur)
        put(out, np.sin(TAU * f * tt(0.007)) * env_ar(0.007, 0.0006, 0.006), at, g)
    wash = nband(dur, lo, hi, rng) * env_pts(dur, [(0, 0), (0.15 * dur, 1), (dur, 0)])
    out += 0.12 * wash
    return peaknorm(out)


# Critic pass: harmonics 4-6 and the knock carry the beat on a 300 Hz-limited
# laptop speaker (L100 loss 6.0 -> 3.9 dB); the fundamental stays as sub weight.
HEART_W = (0.35, 0.6, 0.85, 0.95, 0.85, 0.65)


def heart_thump(f0: float, f1: float, dur: float = 0.22, rng=None, t60: float = 0.16,
                weights=HEART_W, knock_db: float = -5.0, tick_db: float = -16.0) -> np.ndarray:
    """One heart sound: pitch-dropping sine body whose 2nd-6th harmonics carry
    most of the energy (laptops hear the beat through the missing fundamental,
    the sub stays as weight), a soft 180-650 Hz knock and the valve tick.
    Warm: the caller low-passes everything at 1 kHz."""
    t = tt(dur)
    ph = phase(fexp(f0, f1, dur, 0.022), dur)
    body = np.zeros(len(t))
    for k, w in enumerate(weights, 1):
        body += w * np.sin(k * ph + 0.4 * k) * np.exp(-LN1000 * t / (t60 / (1 + 0.12 * (k - 1))))
    body = sat(peaknorm(body * env_ar(dur, 0.003, 1e9)), 1.4)
    if rng is not None:
        put(body, nband(0.05, 180, 650, rng) * env_ar(0.05, 0.0015, 0.04), 0.0, db(knock_db))
        put(body, nband(0.008, 150, 600, rng) * env_ar(0.008, 0.0005, 0.007), 0.0, db(tick_db))
    return body


HEART_LP = 1000.0


def lubdub(rng, gap: float = 0.12, lub: float = 1.0, dub: float = 0.72, dur: float = 0.35) -> np.ndarray:
    out = buf(dur)
    put(out, heart_thump(N("D2"), 60.0, 0.24, rng), 0.0, lub)
    if dub > 0:
        put(out, heart_thump(N("A1"), 46.0, 0.2, rng, t60=0.145), gap, dub)
    return lpf(out, HEART_LP)


# =========================================================================== 6.1 UI


def s_hover(rng, v):
    d = 0.034
    out = buf(d)
    f = N("A6")
    put(out, sine(f, d) * env_ar(d, 0.0015, 0.024 if v == 1 else 0.019))
    put(out, sine(2 * f, d, 0.6) * env_ar(d, 0.001, 0.01), 0.0, db(-20))
    put(out, nband(0.005, 3000, 5000, rng) * env_ar(0.005, 0.0005, 0.004), 0.0, db(-26))
    return out


def s_click(rng, v):
    d = 0.06
    out = buf(d)
    tri = additive(N("A5"), d, ((1, 0.0), (3, -19.1), (5, -28.0)))
    put(out, tri * env_ar(d, 0.002, (0.048, 0.044, 0.052)[v - 1]))
    fb = (180.0, 172.0, 190.0)[v - 1]
    put(out, sine(flog(fb, 250.0, 0.026), 0.026) * env_ar(0.026, 0.001, 0.026), 0.0, db(-10))
    put(out, nband(0.0015, 2000, 5000, rng) * env_ar(0.0015, 0.0002, 0.0012), 0.0, db(-24))
    return lpf(out, 5000)


def s_panel_open(rng, v):
    d = 0.24
    out = buf(d)
    whff = snoise(0.16, rng, g_band(sw(600.0, 2500.0, 0.0, 0.15), 0.45), nper=512)
    put(out, whff * env_pts(0.16, [(0, 0), (0.075, 1), (0.16, 0)]), 0.0, db(-12))
    put(out, blip(N("A5"), 0.1, 0.002, 0.09), 0.045)
    put(out, blip(N("D6"), 0.12, 0.002, 0.1), 0.08)
    put(out, plop(230, 185, 0.03, 0.01, 0.025), 0.0, db(-12))
    return lpf(reverb(out, 0.25, 0.09), 7000)


def s_panel_close(rng, v):
    d = 0.2
    out = buf(d)
    put(out, blip(N("D6"), 0.1, 0.002, 0.08), 0.0)
    put(out, blip(N("A5"), 0.1, 0.002, 0.085), 0.035)
    whff = snoise(0.13, rng, g_band(sw(2500.0, 600.0, 0.0, 0.13), 0.45), nper=512)
    put(out, whff * env_pts(0.13, [(0, 0), (0.035, 1), (0.13, 0)]), 0.0, db(-12))
    put(out, plop(205, 165, 0.03, 0.01, 0.025), 0.095, db(-12))
    return lpf(reverb(out, 0.25, 0.08), 7000)


ERROR_PARTS = ((1, -2.0), (2, -3.0), (3, -7.0), (4, -12.0))   # octave/fifth partials only


def s_error(rng, v):
    # Critic pass: the brief's laptop fix was not met (L100 loss 4.3 dB on a
    # 300 Hz speaker, 12.6 dB on a phone).  Partials 2-4 now carry the dyad and
    # the rubber bonk sits higher and softer: loss 2.2 / 6 dB, still warm.
    d = 0.2
    out = buf(d)
    for k, at in enumerate((0.0, 0.07)):
        m = 1.0 if k == 0 else 0.97          # detuned drop, not an interval
        g = 1.0 if k == 0 else 0.85
        dy = pluck(N("A3") * m, 0.13, 0.11, ERROR_PARTS) + db(-2) * pluck(N("E4") * m, 0.13, 0.1, ERROR_PARTS)
        put(out, dy, at, g)
        put(out, plop(200 * m, 150 * m, 0.05, 0.015, 0.045), at, db(-10) * g)
    return lpf(out, 3000)


def s_countdown(rng, v):
    d = 0.13
    out = buf(d)
    f = N("A5")
    e = env_pts(d, [(0, 0), (0.004, 1), (0.075, 0.62), (0.125, 0)])
    put(out, (sine(f, d) + db(-14) * sine(2 * f, d, 0.5)) * e)
    put(out, nband(0.006, 1000, 3000, rng) * env_ar(0.006, 0.0005, 0.005), 0.0, db(-26))
    return out


def s_toast_warn(rng, v):
    d = 0.26
    out = buf(d)
    for at in (0.0, 0.09):
        y = additive(N("E5"), 0.13, ((1, 0.0), (2, -16.0), (3, -19.0))) * env_ar(0.13, 0.003, 0.08)
        put(out, y, at)
        put(out, plop(240, 205, 0.045, 0.012, 0.04), at, db(-14))
    return out


def s_notify_good(rng, v):
    d = 0.4
    out = buf(d)
    put(out, bell(N("A5"), 0.3, 0.35), 0.0)
    put(out, bell(N("D6"), 0.26, 0.32), 0.06)
    put(out, sparkle(0.06, rng, 6000.0, 9000.0), 0.06, db(-24))
    return reverb(out, 0.5, 0.18)


def s_notify_bad(rng, v):
    d = 0.42
    out = buf(d)
    parts = ((1, 0.0), (2, -12.0), (3, -22.0))
    put(out, additive(N("B4"), 0.26, parts) * env_ar(0.26, 0.008, 0.25), 0.0)
    put(out, additive(N("F#4"), 0.29, parts) * env_ar(0.29, 0.008, 0.27), 0.13, 0.95)
    bed = sine(N("B3"), d) * env_pts(d, [(0, 0), (0.03, 1), (0.25, 0.7), (d, 0)])
    put(out, bed, 0.0, db(-14))
    b2 = N("B2")
    swell = 0.5 * (additive(b2, 0.42, ((1, 0.0), (2, -6.0))) + additive(b2 + 0.7, 0.42, ((1, 0.0), (2, -6.0)), 1.3))
    put(out, swell * env_pts(0.42, [(0, 0), (0.12, 1), (0.3, 0.5), (0.42, 0)]), 0.0, db(-10))
    return out


def s_letter_send(rng, v):
    d = 0.5
    out = buf(d)
    put(out, plop(300, 210, 0.04, 0.01, 0.035), 0.0, db(-10))           # capsule in
    fc = lambda t: np.where(t < 0.2, 400.0 * (3000.0 / 400.0) ** np.clip(t / 0.2, 0, 1),
                            3000.0 * (1900.0 / 3000.0) ** np.clip((t - 0.2) / 0.1, 0, 1))
    w = snoise(0.3, rng, g_band(fc, 0.5), nper=512)
    t = tt(0.3)
    w *= (1.0 + 0.15 * np.sin(TAU * 22.0 * t)) * env_pts(0.3, [(0, 0), (0.16, 1), (0.3, 0)])
    put(out, w, 0.0, db(-9))
    put(out, bubble(520.0, 0.06, rise=0.6, t60=0.05), 0.27, db(-6))
    put(out, blip(N("D6"), 0.12, 0.002, 0.09, -14.0), 0.31)
    return lpf(reverb(out, 0.35, 0.12), 7000)


def s_support_reply(rng, v):
    d = 0.42
    out = buf(d)
    for at, nm in ((0.0, "D6"), (0.08, "A5"), (0.16, "D6")):
        put(out, bell(N(nm), 0.2, 0.25), at, 0.9 if at else 1.0)
    put(out, sparkle(0.12, rng), 0.16, db(-24))
    return reverb(out, 0.45, 0.16)


# =========================================================================== 6.2 building, tissue, blood


def s_place(rng, v):
    d = 0.22
    out = buf(d)
    # Critic pass: the 260-110 Hz plop alone set the level, so place lost 6.2 dB
    # on a laptop speaker (vessel_place 0 dB: the lighter sound became the louder
    # one) and matched wall_hit almost exactly (joint spectrogram corr 0.93).
    # The bubble and the D4 ring now carry the "blorp"; the plop is the weight.
    j = (1.0, 0.965, 1.035)[v - 1]
    put(out, plop(260 * j, 120 * j, 0.1, 0.02, 0.07, harms=((1, 0.0), (2, -6.0), (3, -12.0)), drive=1.6),
        0.0, db(-7))
    put(out, bubble(400 * j * rng.uniform(0.97, 1.03), 0.06, rise=0.75, t60=0.05), 0.03, db(0))
    ring = additive(N("D4"), 0.18, ((1, 0.0), (2, -9.0))) * env_ar(0.18, 0.004, 0.18)
    put(out, ring, 0.004, db(-5))
    wet = snoise(0.06, rng, g_formant(520.0, 1000.0, 140.0, 200.0), nper=512)
    put(out, wet * env_ar(0.06, 0.002, 0.05), 0.0, db(-14))
    return lpf(out, 5000)


def s_vessel_place(rng, v):
    d = 0.3
    out = buf(d)
    fill = snoise(0.25, rng, g_band(sw(500.0, 2200.0, 0.0, 0.22), 0.55), nper=512)
    put(out, fill * env_pts(0.25, [(0, 0.35), (0.03, 1), (0.17, 0.75), (0.25, 0)]), 0.0, db(-11))
    put(out, plop(230, 150, 0.06, 0.015, 0.05), 0.0, db(-8))
    at = 0.035
    notes = (N("A5"), N("B5"), N("D6"))
    for i in range(int(rng.integers(4, 7))):
        f = notes[int(rng.integers(0, 3))]
        put(out, bubble(f, 0.04, land=0.18, land_tau=0.005, t60=0.035), at, db(-6 - 1.2 * i))
        at += rng.uniform(0.025, 0.04)
    return lpf(out, 6000)


def s_membrane_place(rng, v):
    d = 0.2
    out = buf(d)
    # critic pass: body harmonics 2-3 and a stronger "oo" (laptop loss was 4.5 dB)
    put(out, plop(190, 140, 0.08, 0.02, 0.065, harms=((1, 0.0), (2, -5.0), (3, -11.0)), drive=1.6))
    oo = snoise(0.09, rng, g_formant(350.0, 800.0, 90.0, 140.0, -3.0), nper=512)
    put(out, oo * env_pts(0.09, [(0, 0), (0.012, 1), (0.05, 0.6), (0.09, 0)]), 0.004, db(-8))
    at = 0.03
    for i in range(8):                                   # rubber creak
        g = nband(0.003, 1500, 3000, rng) * env_ar(0.003, 0.0003, 0.0025)
        put(out, g, at, db(-22) * (1 - i * 0.07))
        at += 0.007 + 0.0025 * i
    return lpf(out, 5000)


def s_remove(rng, v):
    d = 0.22
    out = buf(d)
    inh = snoise(0.115, rng, g_band(sw(1400.0, 500.0, 0.0, 0.115), 0.7, 300.0, 1500.0), nper=512)
    put(out, inh * env_pts(0.115, [(0, 0.3), (0.1, 1), (0.115, 0)]), 0.0, db(-10))
    gl = sine(flog(500.0, 220.0, 0.125), 0.125) * env_pts(0.125, [(0, 0.45), (0.085, 1), (0.125, 0)])
    put(out, gl, 0.0, db(-2))
    put(out, bell(N("A4"), 0.09, 0.09, ting_db=-14.0), 0.122, db(-9))
    return lpf(out, 5000)


def _valve(rng, mode: str):
    d = 0.2
    out = buf(d)
    k = {"toggle": 1.0, "open": 1.08, "close": 0.92}[mode]
    tok = sine(420 * k, 0.035) * env_ar(0.035, 0.0006, 0.028)
    tok += db(-6) * sine(1300 * k, 0.035, 0.5) * env_ar(0.035, 0.0004, 0.016)
    put(out, tok)
    if mode == "toggle":
        fc, e = 1700.0, env_ar(0.17, 0.002, 0.12)
    elif mode == "open":
        fc, e = sw(1000.0, 2400.0, 0.0, 0.14), env_pts(0.17, [(0, 0.2), (0.09, 1), (0.17, 0)])
    else:   # 4 ms ramp: the hiss used to start at full level (an HF spike at 4 ms)
        fc, e = sw(2400.0, 1000.0, 0.0, 0.14), env_pts(0.17, [(0, 0), (0.004, 1), (0.12, 0.3), (0.17, 0)])
    hiss = snoise(0.17, rng, g_band(fc, 0.55, 900.0, 3200.0), nper=512)
    put(out, hiss * e, 0.004, db(-9))
    return lpf(out, 4000)


def s_valve(rng, v):
    return _valve(rng, "toggle")


def s_valve_open(rng, v):
    return _valve(rng, "open")


def s_valve_close(rng, v):
    return _valve(rng, "close")


def s_organ_connected(rng, v):
    d = 0.4
    out = buf(d)
    inh = snoise(0.27, rng, g_band(sw(300.0, 1500.0, 0.0, 0.25), 0.6), nper=512)
    put(out, inh * env_pts(0.27, [(0, 0), (0.18, 1), (0.27, 0)]), 0.0, db(-14))
    for f, lev in ((N("A4"), 0.0), (N("D5"), -2.0)):
        put(out, additive(f, 0.38, ((1, 0.0), (2, -14.0))) * env_ar(0.38, 0.04, 0.42), 0.0, db(lev))
    put(out, bubble(N("A5"), 0.05, land=0.15, t60=0.045), 0.29, db(-10))
    return reverb(lpf(out, 6000), 0.45, 0.16)


def s_organ_disconnected(rng, v):
    d = 0.35
    out = buf(d)
    ex = snoise(0.3, rng, g_band(sw(1200.0, 300.0, 0.0, 0.3), 0.6), nper=512)
    put(out, ex * env_pts(0.3, [(0, 0), (0.04, 1), (0.3, 0)]), 0.0, db(-12))
    # partials 2-3 so the 247 Hz sag survives small speakers (laptop loss was 4.3 dB)
    tone = additive(flog(N("B3"), N("B3") * 0.97, 0.32, 0.1, 0.3), 0.32, ((1, 0.0), (2, -5.0), (3, -11.0)))
    put(out, tone * env_pts(0.32, [(0, 0), (0.02, 1), (0.32, 0)]))
    return lpf(out, 4000)


def s_rupture(rng, v):
    d = 0.4
    out = buf(d)
    t = tt(0.16)
    am = 1.0 + 0.85 * np.sin(TAU * np.cumsum(60.0 + 10.0 * np.sin(TAU * 7.0 * t)) / SR)
    tear = nband(0.16, 400, 3000, rng) * am * env_pts(0.16, [(0, 0), (0.004, 1), (0.1, 0.55), (0.16, 0)])
    put(out, tear, 0.0, db(-9))
    put(out, plop(120, 60, 0.14, 0.02, 0.12, harms=((1, 0.0), (2, -6.0), (3, -14.0)), drive=1.8))
    for k, at in enumerate((0.12, 0.17, 0.235)):
        j = rng.uniform(0.92, 1.08)
        put(out, sine(flog(900 * j, 500 * j, 0.05), 0.05) * env_ar(0.05, 0.0008, 0.045), at, db(-8 - 2 * k))
    return lpf(out, 4000)


# =========================================================================== 6.3 heart and body states


def s_heartbeat(rng, v):
    gap, lub, dub = ((0.12, 1.0, 0.72), (0.118, 0.95, 0.68), (0.123, 1.0, 0.76))[v - 1]
    return lubdub(rng, gap, lub, dub, 0.35)


def s_heart_skip(rng, v):
    d = 0.9
    out = buf(d)
    put(out, heart_thump(N("D2"), 60.0, 0.24, rng), 0.0)
    put(out, heart_thump(N("D2"), 60.0, 0.24, rng), 0.38, 0.9)
    put(out, heart_thump(N("D2"), 60.0, 0.22, rng), 0.47, 0.75)
    put(out, heart_thump(N("A1"), 46.0, 0.2, rng, t60=0.145), 0.59, 0.7)
    out = lpf(out, HEART_LP)
    b1 = N("B1")
    swl = 0.5 * (ksaw(b1, 0.56, KEYED_SAFE, tilt=0.4) + ksaw(b1 + 0.6, 0.56, KEYED_SAFE, tilt=0.4, ph0=1.0))
    swl = sat(peaknorm(lpf(swl, 450.0)), 1.3) * env_pts(0.56, [(0, 0), (0.25, 1), (0.56, 0)])
    put(out, swl, 0.28, db(-9))
    return out


def s_heart_danger(rng, v):
    d = 0.8
    out = buf(d)
    for at in (0.0, 0.25, 0.5):
        b = additive(N("F#5"), 0.11, ((1, 0.0), (2, -8.0), (3, -14.0), (4, -18.0)))
        put(out, b * env_pts(0.11, [(0, 0), (0.005, 1), (0.09, 0.8), (0.11, 0)]), at)
    put(out, lpf(heart_thump(N("D2"), 60.0, 0.24, rng), HEART_LP), 0.0, db(-3))
    return reverb(out, 0.3, 0.1)


def _groan(dur: float) -> np.ndarray:
    t = tt(dur)
    vib = 1.0 + 0.004 * np.sin(TAU * 4.2 * t)
    a = ksaw(N("B1") * vib, dur, KEYED_SAFE, tilt=0.45)
    b = ksaw(N("C2") * vib, dur, KEYED_SAFE, tilt=0.45, ph0=0.8)
    return sat(peaknorm(lpf(a + b, 520.0)), 1.6)


def s_condition_flare(rng, v):
    d = 0.9
    out = buf(d)
    put(out, _groan(0.86) * env_ar(0.86, 0.08, 0.75))
    wz = snoise(0.6, rng, g_band(sw(400.0, 1200.0, 0.0, 0.5), 0.35), nper=1024)
    put(out, wz * env_pts(0.6, [(0, 0), (0.25, 1), (0.6, 0)]), 0.12, db(-13))
    put(out, plop(115, 70, 0.14, 0.02, 0.12, harms=((1, 0.0), (2, -6.0), (3, -12.0)), drive=1.5), 0.0, db(-3))
    put(out, nband(0.03, 200, 900, rng) * env_ar(0.03, 0.001, 0.025), 0.0, db(-18))
    return out


def s_condition_flare_cough(rng, v):
    d = 0.9
    out = buf(d)
    put(out, _groan(0.86) * env_ar(0.86, 0.08, 0.7), 0.0, db(-10))
    for k, at in enumerate((0.02, 0.25)):
        kh = snoise(0.1, rng, g_formant(700.0, 1800.0, 160.0, 260.0, -3.0), nper=512)
        e = env_pts(0.1, [(0, 0), (0.006, 1), (0.035, 0.65), (0.1, 0)])
        g = 1.0 if k == 0 else 0.8
        put(out, kh * e, at, db(-6) * g)
        put(out, plop(150, 95, 0.08, 0.015, 0.07, harms=((1, 0.0), (2, -6.0))), at, db(-6) * g)
    return lpf(out, 5000)


# =========================================================================== 6.4 immune defence


def s_shot(rng, v):
    d = 0.12
    out = buf(d)
    # Critic pass: shot is 27 % of the battle bed's loudness and the music has
    # nothing above 500 Hz to mask it, so its 1-4 kHz puff was the main source of
    # "sizzle".  Puff moved to 0.8-3 kHz and shortened, tick softened.
    j = (1.0, 0.93, 1.07, 0.97)[v - 1]
    put(out, sine(fexp(900 * j, 600 * j, 0.03, 0.008), 0.03) * env_ar(0.03, 0.0005, 0.026))
    put(out, nband(0.06, 800, 3000, rng) * env_ar(0.06, 0.001, 0.05), 0.001, db(-11))
    put(out, nband(0.0012, 2000, 4500, rng) * env_ar(0.0012, 0.0001, 0.001), 0.0, db(-24))
    return lpf(out, 5000)


def s_burst(rng, v):
    d = 0.3
    out = buf(d)
    j = (1.0, 0.92, 1.08)[v - 1]
    # critic pass: pop harmonics 2-3 so the transient survives a laptop (loss was 4.1-4.6 dB)
    put(out, plop(300 * j, 150 * j, 0.06, 0.012, 0.045, harms=((1, 0.0), (2, -5.0), (3, -11.0)), drive=1.6))
    put(out, crackle(0.22, 900.0, rng, 2000.0, 6000.0, env=env_ar(0.22, 0.001, 0.2)), 0.002, db(-8))
    for _ in range(int(rng.integers(5, 9))):
        put(out, bubble(rng.uniform(500, 1400), 0.03, rise=0.5, t60=0.028),
            rng.uniform(0.01, 0.2), db(rng.uniform(-16, -10)))
    return lpf(out, 7000)


def s_macrophage_bite(rng, v):
    d = 0.18
    out = buf(d)
    j = (1.0, 0.93, 1.06)[v - 1]
    put(out, plop(180 * j, 110 * j, 0.11, 0.03, 0.095, harms=((1, 0.0), (2, -6.0), (3, -12.0)), drive=1.8))
    gulp = snoise(0.12, rng, g_formant(sw(500.0, 300.0, 0, 0.11), sw(900.0, 600.0, 0, 0.11), 110.0, 150.0, -3.0),
                  nper=512)
    put(out, gulp * env_pts(0.12, [(0, 0), (0.01, 1), (0.07, 0.7), (0.12, 0)]), 0.008, db(-9))
    for _ in range(int(rng.integers(3, 6))):
        g = glass(rng.uniform(2000, 3600), 0.025, (1.0, 1.41, 2.2), (0, -5, -10), (0.018, 0.012, 0.008), rng)
        put(out, g, rng.uniform(0.0, 0.04), db(-12))
    return lpf(out, 6000)


def s_nk_lance(rng, v):
    d = 0.35
    out = buf(d)
    j = (1.0, 0.97)[v - 1]
    c = 0.07
    ch = additive(flog(600.0 * j, N("A5") * j, c), c, ((1, 0.0), (2, -8.0)))
    put(out, ch * env_pts(c, [(0, 0.25), (0.062, 1), (c, 0.5)]), 0.0, db(-6))
    put(out, nband(0.002, 2000, 7000, rng) * env_ar(0.002, 0.0001, 0.0018), c, db(-8))
    put(out, sine(3000.0, 0.004) * env_ar(0.004, 0.0002, 0.003), c, db(-8))
    crack = glass(rng.uniform(1500, 1800), 0.13, BOWL + (8.1,), (0, -5, -12, -20, -26),
                  (0.12, 0.08, 0.04, 0.025, 0.015), rng)
    put(out, crack, c)
    put(out, plop(95.0, 85.0, 0.13, 0.03, 0.11, harms=((1, 0.0), (2, -3.0)), drive=1.6), c, db(-2))
    return reverb(lpf(out, 8000), 0.3, 0.1)


# =========================================================================== 6.5 crystal enemies (inharmonic)


def s_enemy_hit(rng, v):
    d = 0.12
    out = buf(d)
    # Critic pass: the 215 Hz thud vanished on laptops (L100 loss 6.1 dB) and the
    # sound read like `shot` (same 120 ms envelope, joint corr 0.70).  A short
    # wet "flinch" squelch (tissue being bitten) now sits under the glass teeth.
    sets = ((2100, 3300, 4700), (1900, 3000), (2300, 3600, 4400), (2000, 3150, 4500))
    j = rng.uniform(0.96, 1.04)
    put(out, plop(290 * j, 190 * j, 0.045, 0.012, 0.032, harms=((1, 0.0), (2, -6.0)), drive=1.4), 0.0, db(-2))
    sq = snoise(0.05, rng, g_formant(sw(500.0 * j, 350.0 * j, 0.0, 0.045), sw(1100.0 * j, 800.0 * j, 0.0, 0.045),
                                     120.0, 180.0, -4.0), nper=512)
    put(out, sq * env_ar(0.05, 0.002, 0.04), 0.0, db(-7))
    at = 0.004
    for k, f in enumerate(sets[v - 1]):                  # teeth: scratches spread over ~60 ms (a gnaw)
        g = crackle(0.016, 2500.0, rng, f / 1.18, f * 1.18) * env_ar(0.016, 0.0008, 0.014)
        g += 0.5 * glass(f * 1.02, 0.016, (1.0, 1.61), (0, -8), (0.012, 0.008), rng)
        put(out, g, at, db(-9 - 2 * k))
        at += rng.uniform(0.022, 0.04)
    return lpf(out, 6000)


def s_wall_hit(rng, v):
    d = 0.12
    out = buf(d)
    # Critic pass: the tonal plop made wall_hit a quiet copy of `place` (joint
    # corr 0.93) and of the heartbeat (0.77).  The rubber formant now leads and
    # the body is shorter: a dull, unpitched "thup".
    j = (1.0, 0.94, 1.06)[v - 1]
    put(out, plop(235 * j, 130 * j, 0.06, 0.012, 0.045, harms=((1, 0.0), (2, -6.0)), drive=1.5), 0.0, db(-4))
    rub = snoise(0.06, rng, g_formant(sw(520.0 * j, 380.0 * j, 0.0, 0.05), 850.0 * j, 130.0, 170.0, -4.0), nper=512)
    put(out, rub * env_ar(0.06, 0.0015, 0.05), 0.0, db(-3))
    return lpf(out, 2500)


# Critic pass: enemy_die is 21 % of the battle bed and its ringing 1.65-2.6 kHz
# fundamental (t60 0.24 s) plus 2.4-4.2 kHz tinks made a constant glassy wash
# at 6+/s.  Bases stay inside the brief's 1.6-2.6 kHz, but the ring decays at
# 35/s (the brief's fast end), tinks and crackle sit lower and the top is 6 kHz.
DIE_BASE = (1600.0, 1800.0, 2000.0, 2200.0, 2380.0)


def _shatter(rng, base: float, d: float = 0.26) -> np.ndarray:
    out = buf(d)
    l2 = -7.0 if base * 2.756 < 6000 else -12.0
    put(out, glass(base, d, BAR[:3], (0.0, l2, -20.0), (0.2, 0.1, 0.04), rng))
    put(out, glass(base * rng.uniform(0.27, 0.33), 0.09, (1.0, 1.58, 2.31), (0, -4, -8),
                   (0.07, 0.05, 0.035), rng), 0.0, db(-3))
    put(out, crackle(0.07, 1600.0, rng, 2500.0, 5000.0, env=env_ar(0.07, 0.0005, 0.06)), 0.0, db(-15))
    for k, at in enumerate(np.sort(rng.uniform(0.012, 0.12, 6))):
        put(out, glass(rng.uniform(2000, 3600), 0.045, BAR[:2], (0, -18), (0.04, 0.015), rng),
            at, db(-14 - 1.2 * k))
    return out


def s_enemy_die(rng, v):
    return lpf(_shatter(rng, DIE_BASE[v - 1] * rng.uniform(0.98, 1.02)), 6000)


def s_sac_pop(rng, v):
    d = 0.6
    out = buf(d)
    put(out, plop(160, 70, 0.22, 0.03, 0.17, harms=((1, 0.0), (2, -5.0), (3, -12.0)), drive=1.8))
    dust = snoise(0.32, rng, g_band(1800.0, 1.0, 800.0, 4000.0), nper=512)
    put(out, dust * env_pts(0.32, [(0, 0), (0.03, 1), (0.32, 0)]), 0.01, db(-12))
    put(out, lpf(_shatter(rng, 1800.0 * 0.7, 0.3), 6000), 0.004, db(-6))
    for at, nm in ((0.2, "A4"), (0.3, "D5")):
        put(out, additive(N(nm), 0.3, ((1, 0.0), (2, -12.0))) * env_ar(0.3, 0.012, 0.32), at, db(-8))
    return reverb(out, 0.45, 0.12)


def s_phage_inject(rng, v):
    d = 0.25
    out = buf(d)
    put(out, nband(0.016, 4000, 6000, rng) * env_ar(0.016, 0.0005, 0.013), 0.0, db(-16))
    put(out, glass(rng.uniform(3000, 3500), 0.06, BOWL[:2], (0, -8), (0.05, 0.03), rng), 0.0, db(-8))
    sq = snoise(0.18, rng, g_band(sw(1500.0, 600.0, 0.0, 0.16), 0.6), nper=512)
    put(out, sq * env_pts(0.18, [(0, 0), (0.015, 1), (0.18, 0)]), 0.02, db(-14))
    for k, f in enumerate(np.geomspace(900.0, 400.0, 6)):
        put(out, bubble(f * rng.uniform(0.95, 1.05), 0.035, rise=0.3, t60=0.03), 0.02 + 0.027 * k, db(-4 - k))
    return lpf(out, 7000)


def s_boss_roar(rng, v):
    d = 2.0
    out = buf(d)
    t = tt(d)
    # crystal fracture.  Critic pass: 4 dB lower than before.  The crack alone set
    # the L100 (-13 at 0 ms) while the groan body sat at -16/-17, so the
    # boss's long-window loudness (L400 -15.8) fell below fever_on/antibiotic.
    put(out, nband(0.08, 1500, 7000, rng) * env_ar(0.08, 0.0004, 0.06), 0.0, db(-14))
    put(out, glass(1250.0, 0.6, BOWL, (0, -3, -7, -12), (0.5, 0.32, 0.2, 0.12), rng, beat=1.3), 0.0, db(-8))
    put(out, crackle(0.3, 1800.0, rng, 1000.0, 6000.0, env=env_ar(0.3, 0.001, 0.25)), 0.0, db(-16))
    # sub drones (F#1 / B1) with slow beating
    sub = (sine(N("F#1"), d) + sine(N("F#1") + 0.8, d, 1.0)
           + 0.8 * sine(N("B1"), d, 0.4) + 0.8 * sine(N("B1") + 0.6, d, 2.0)
           + 0.5 * sine(2 * N("F#1"), d, 0.9) + 0.4 * sine(2 * N("B1"), d, 2.4))
    put(out, sat(peaknorm(sub), 1.3) * env_pts(d, [(0, 0), (0.12, 1), (1.2, 0.7), (1.75, 0)]), 0.0, db(-6))
    # crystalline groan, 200-900 Hz: detuned inharmonic partials, 5 Hz vibrato, roughness
    base = 205.0 * (1.0 - 0.08 * np.clip((t - 0.3) / 1.3, 0, 1)) * (1.0 + 0.012 * np.sin(TAU * 5.0 * t))
    gr = np.zeros(len(t))
    for r, lev in zip((1.0, 1.47, 2.09, 2.81, 3.56, 4.32), (0, -2, -4, -6, -9, -12)):
        for dt in (-1.4, 1.6):
            gr += db(lev) * np.sin(phase(base * r + dt, d, rng.uniform(0, TAU)))
    rough = 1.0 + 0.35 * np.sin(TAU * 31.0 * t + 2.0 * np.sin(TAU * 3.1 * t))
    gr = peaknorm(bpf(sat(peaknorm(gr * rough), 2.0), 180.0, 1000.0))
    put(out, gr * env_pts(d, [(0, 0), (0.08, 0.45), (0.38, 1), (1.0, 0.75), (1.72, 0)]), 0.0, db(-1))
    # glass choir, 600-1600 Hz with tremolo
    ch = np.zeros(len(t))
    for k, r in enumerate((1.0, 1.32, 1.73, 2.31)):
        for dt in (-2.5, 2.5):
            ch += db(-2.0 * k) * np.sin(phase(640.0 * r + dt, d, rng.uniform(0, TAU)))
    trem = 1.0 - 0.4 * (0.5 + 0.5 * np.sin(TAU * 6.5 * t))
    ch = peaknorm(ch * trem) * env_pts(d, [(0, 0), (0.3, 0), (0.65, 1), (1.3, 0.6), (1.75, 0)])
    put(out, reverb(ch, 1.2, 0.35), 0.0, db(-9))
    return reverb(out, 0.9, 0.12)


def s_boss_die(rng, v):
    d = 2.0
    out = buf(d)
    put(out, nband(0.06, 1000, 7000, rng) * env_ar(0.06, 0.0004, 0.05), 0.0, db(-8))
    put(out, crackle(0.5, 1500.0, rng, 1500.0, 7000.0, env=env_ar(0.5, 0.001, 0.45)), 0.0, db(-14))
    grains = buf(0.9)
    for i in range(40):                                  # glass collapse, cascading down
        u = i / 39.0
        at = 0.6 * u ** 0.85 + rng.uniform(0, 0.015)
        f = 4000.0 * (600.0 / 4000.0) ** u * rng.uniform(0.9, 1.1)
        put(grains, glass(f, 0.16, BAR[:3], (0, -8, -16), (0.13, 0.07, 0.035), rng), at,
            (1.0 - 0.55 * u) * rng.uniform(0.6, 1.0))
    put(out, reverb(peaknorm(grains), 1.2, 0.25), 0.0, db(-3))
    boom = plop(58.0, 46.0, 1.0, 0.1, 0.85, attack=0.003,
                harms=((1, 0.0), (2, -3.0), (3, -5.0), (4, -10.0)), drive=1.6)
    put(out, boom, 0.0, db(-7))
    rd = 1.5                                             # the Host breathes out: D major
    pad = np.zeros(ns(rd))
    for nm, lev in (("D3", 0.0), ("A3", -2.0), ("F#4", -4.0), ("D4", -6.0)):
        for c in (-4.0, 4.0):
            pad += db(lev) * ksaw(detune(N(nm), c), rd, (1, 2, 3, 4, 6), tilt=1.3, ph0=rng.uniform(0, TAU))
    pad = lp_sweep(pad, sw(600.0, 1800.0, 0.0, 0.4), 2)
    # Critic pass: +4 dB.  The D-major "breath" sat 6-10 dB under the shatter
    # (-17..-22 vs -12 L100), so the triumph read as an afterthought.
    put(out, peaknorm(pad) * env_pts(rd, [(0, 0), (0.18, 1), (0.5, 0.75), (1.45, 0)]), 0.5, db(2))
    put(out, bell(N("D6"), 1.2, 1.2, beat=0.7), 0.55, db(-10))
    put(out, bell(N("A6"), 1.1, 1.1, beat=0.9), 0.7, db(-12))
    put(out, sparkle(0.7, rng), 0.5, db(-24))
    return reverb(out, 1.4, 0.18)


# =========================================================================== 6.6 blood infection

PK_NOTES = ("A5", "B5", "D6", "E6")


def s_pathogen_kill(rng, v):
    d = 0.16
    out = buf(d)
    f = N(PK_NOTES[v - 1])
    fp = f * (1.0 - 0.04 * np.exp(-tt(d) / 0.004))        # 4 % upward glide landing on the note
    put(out, additive(fp, d, ((1, 0.0), (2, -16.0))) * env_ar(d, 0.001, 0.13))
    put(out, crackle(0.05, 700.0, rng, 3000.0, 6000.0, env=env_ar(0.05, 0.001, 0.04)), 0.0, db(-24))
    return lpf(out, 7000)


def s_infect(rng, v):
    d = 0.3
    out = buf(d)
    # Critic pass: P1 warning that lost 4.3 dB on laptops / 10.5 dB on phones.
    # Gloops a little higher, and the B3+C4 rub (the "wrong" cue) at -10 dB
    # with its octave instead of -14 dB, so the meaning survives small speakers.
    put(out, plop(250, 160, 0.15, 0.04, 0.14, attack=0.004, harms=((1, 0.0), (2, -6.0)), drive=1.5))
    put(out, plop(200, 135, 0.1, 0.03, 0.09, attack=0.004, harms=((1, 0.0), (2, -6.0)), drive=1.5), 0.11, db(-6))
    sq = snoise(0.2, rng, g_formant(sw(420.0, 260.0, 0, 0.18), sw(760.0, 520.0, 0, 0.18), 110.0, 150.0, -3.0),
                nper=512)
    put(out, sq * env_pts(0.2, [(0, 0), (0.02, 1), (0.2, 0)]), 0.005, db(-11))
    for nm in ("B3", "C4"):                               # the one dark rub
        put(out, additive(N(nm), 0.26, ((1, 0.0), (2, -7.0))) * env_ar(0.26, 0.02, 0.26), 0.03, db(-10))
    return lpf(out, 2500)


def s_mould_burst(rng, v):
    d = 0.7
    out = buf(d)
    put(out, plop(150, 60, 0.22, 0.025, 0.17, harms=((1, 0.0), (2, -5.0), (3, -10.0)), drive=1.8))
    cl = snoise(0.6, rng, g_band(1000.0, 1.2, 300.0, 3000.0), nper=1024)
    put(out, cl * env_pts(0.6, [(0, 0), (0.1, 1), (0.6, 0)]), 0.01, db(-12))
    sp = crackle(0.5, 260.0, rng, 1500.0, 5000.0, env=env_pts(0.5, [(0, 0.3), (0.1, 1), (0.5, 0)]))
    put(out, sp, 0.05, db(-16))
    tl = 0.6
    for a, b in (("B3", "F#3"), ("D4", "A3")):            # B-minor third sinking a fourth
        fp = flog(N(a), N(b), tl, 0.12, 0.32, s=True)
        put(out, additive(fp, tl, ((1, 0.0), (2, -10.0), (3, -18.0))) * env_ar(tl, 0.02, 0.6), 0.05, db(-7))
    return lpf(out, 6000)


def s_organ_lost(rng, v):
    d = 0.9
    out = buf(d)
    for at, nm, lev, dn in ((0.0, "F#4", 0.0, 0.5), (0.12, "D4", -1.0, 0.55), (0.24, "B3", -1.0, 0.64)):
        f = N(nm)
        fp = f * (1.0 + 0.035 * np.exp(-tt(dn) / 0.012))   # sigh: glide in from above
        y = additive(fp, dn, ((1, 0.0), (2, -10.0), (3, -17.0))) * env_ar(dn, 0.006, dn * 1.1)
        put(out, y, at, db(lev))
    br = snoise(0.5, rng, g_band(sw(1200.0, 300.0, 0.0, 0.5), 0.6), nper=1024)
    put(out, br * env_pts(0.5, [(0, 0), (0.06, 1), (0.5, 0)]), 0.02, db(-16))
    put(out, additive(N("B2"), 0.85, ((1, 0.0), (2, -6.0))) * env_pts(0.85, [(0, 0), (0.15, 1), (0.85, 0)]),
        0.0, db(-9))
    return reverb(out, 0.6, 0.15)


# =========================================================================== 6.7 abilities


def s_fever_on(rng, v):
    d = 1.35
    out = buf(d)
    rise = flog(1.0, 2.0, d, 0.3, 0.6, s=True)            # D2+A2 swooping up into D3+A3
    body = np.zeros(ns(d))
    for nm, lev in (("D2", 0.0), ("A2", -3.0)):
        for c in (-5.0, 5.0):
            body += db(lev) * ksaw(detune(N(nm), c) * rise, d, (1, 2, 3, 4, 5, 6, 8), tilt=0.8,
                                   ph0=rng.uniform(0, TAU))
    body = lp_sweep(body, sw(500.0, 2200.0, 0.1, 0.8), 2)
    body = sat(peaknorm(body), 1.5) * env_pts(d, [(0, 0), (0.1, 0.45), (0.72, 1), (0.92, 0.7), (1.1, 0)])
    put(out, body, 0.0, db(-2))
    haze = snoise(1.1, rng, g_band(2200.0, 1.0, 1000.0, 5000.0), nper=1024)
    haze *= 1.0 - 0.6 * (0.5 + 0.5 * np.sin(TAU * 12.0 * tt(1.1)))
    put(out, haze * env_pts(1.1, [(0, 0), (0.5, 1), (0.85, 0.5), (1.0, 0)]), 0.05, db(-20))
    put(out, lubdub(rng, 0.12, 1.0, 0.7, 0.35), 0.0, db(-4))
    put(out, lubdub(rng, 0.1, 1.0, 0.75, 0.3), 0.38, db(-3))
    return reverb(out, 0.6, 0.12)


def s_fever_off(rng, v):
    d = 0.6
    out = buf(d)
    nz = snoise(0.56, rng, g_band(sw(2000.0, 400.0, 0.0, 0.5), 0.6), nper=1024)
    put(out, nz * env_pts(0.56, [(0, 0), (0.03, 1), (0.56, 0)]), 0.0, db(-12))
    fp = flog(N("A3"), N("D3"), 0.58, 0.12, 0.24, s=True)
    put(out, additive(fp, 0.58, ((1, 0.0), (2, -10.0), (3, -18.0)))
        * env_pts(0.58, [(0, 0), (0.03, 1), (0.3, 0.6), (0.58, 0)]))
    return lpf(out, 5000)


def s_antibiotic(rng, v):
    # Critic pass: the wash parked at 4 kHz for a second (centroid 4.5 kHz, the
    # sharpest file in the set at near-milestone loudness).  It now crests at
    # 2.6 kHz and falls back while it fades, and a bubble splash marks the cast
    # at 0 ms (the level used to peak 0.45 s after the button press).
    d = 1.6
    out = buf(d)
    fc = lambda t: np.where(t < 0.45, 300.0 * (2600.0 / 300.0) ** np.clip(t / 0.45, 0, 1),
                            2600.0 * (1400.0 / 2600.0) ** np.clip((t - 0.45) / 1.0, 0, 1))
    wash = snoise(1.5, rng, g_band(fc, 0.7), nper=1024)
    put(out, wash * env_pts(1.5, [(0, 0), (0.06, 1), (0.4, 0.75), (1.5, 0)]), 0.0, db(-14))
    for k, nm in enumerate(("D5", "A5", "D6")):          # splash on the cast
        put(out, bubble(N(nm), 0.06, land=0.2, land_tau=0.005, t60=0.055), 0.004 + 0.018 * k, db(-4 - 2 * k))
    scale = ("D5", "E5", "F#5", "A5", "B5", "D6", "E6", "F#6", "A6", "B6", "D7")
    for i in range(20):                                   # mint bubble cascade
        u = i / 19.0
        at = max(0.0, 0.05 + 0.85 * u ** 0.9 + rng.uniform(-0.01, 0.01))
        k = int(np.clip(round(u * 10 + rng.uniform(-1.2, 1.2)), 0, 10))
        put(out, bubble(N(scale[k]), 0.07, land=0.15, land_tau=0.006, t60=0.07), at, db(-6 - 4 * u))
    sh = np.zeros(ns(1.25))
    for nm, lev in (("A6", 0.0), ("D7", -2.0)):
        sh += db(lev) * (sine(N(nm), 1.25) + 0.5 * sine(N(nm) + 1.5, 1.25, 1.0))
    put(out, sh * env_pts(1.25, [(0, 0), (0.15, 1), (1.25, 0)]), 0.3, db(-22))
    put(out, additive(N("D2"), 1.4, ((1, 0.0), (2, -4.0), (3, -9.0), (4, -14.0)))
        * env_pts(1.4, [(0, 0), (0.25, 1), (1.4, 0)]), 0.0, db(-8))
    return lpf(reverb(out, 1.0, 0.2), 7000)


# =========================================================================== 6.8 waves, results, meta

# Critic pass: weight moved from harmonics 1-3 to 4-6 (laptop L100 loss 5.4 dB before).
HORN = {1: 0.4, 2: 0.6, 3: 0.9, 4: 1.0, 5: 0.85, 6: 0.7, 8: 0.42, 9: 0.26, 10: 0.2, 12: 0.13,
        15: 0.06, 16: 0.05}


def s_wave_start(rng, v):
    d = 2.2
    out = buf(d)
    t = tt(d)
    f = N("D2") * (1.0 - 0.03 * np.exp(-t / 0.05)) * (1.0 + 0.003 * np.sin(TAU * 4.5 * t))
    ph = phase(f, d)
    horn = np.zeros(len(t))
    for h, a in HORN.items():                          # weak fundamental, brassy 3rd-5th
        horn += a * np.sin(h * ph + 0.3 * h)
    horn = lp_sweep(horn, env_pts(d, [(0, 250), (0.7, 1500), (1.7, 600)]), 2)
    horn = sat(peaknorm(horn), 1.4) * env_pts(d, [(0, 0), (0.15, 0.8), (0.6, 1), (1.3, 0.85), (1.8, 0)])
    put(out, horn)
    for at, g in ((0.0, 0.85), (0.18, 1.0)):
        put(out, plop(165, 95, 0.22, 0.02, 0.2, harms=((1, 0.0), (2, -6.0), (3, -12.0)), drive=1.6), at, db(-2) * g)
        put(out, nband(0.03, 120, 600, rng) * env_ar(0.03, 0.001, 0.025), at, db(-16) * g)
    air = snoise(1.6, rng, g_band(sw(500.0, 3000.0, 0.0, 1.3), 0.8), nper=1024)
    put(out, air * env_pts(1.6, [(0, 0), (1.0, 1), (1.6, 0)]), 0.2, db(-24))
    return reverb(out, 1.2, 0.16)


def s_wave_cleared(rng, v):
    d = 1.2
    out = buf(d)
    br = snoise(1.0, rng, g_band(800.0, 1.0, 300.0, 2000.0), nper=1024)
    put(out, br * env_pts(1.0, [(0, 0), (0.3, 1), (1.0, 0)]), 0.0, db(-20))
    for k, (nm, lev) in enumerate((("D4", 0.0), ("F#4", -2.0), ("A4", -2.0), ("E5", -4.0))):
        for c in (-3.0, 3.0):
            y = additive(detune(N(nm), c), 1.15, ((1, 0.0), (2, -14.0))) * env_ar(1.15, 0.08, 1.3)
            put(out, y, 0.02 * k, db(lev) * 0.5)
    put(out, bell(N("A5"), 0.95, 0.9, beat=0.6), 0.15, db(-6))
    return reverb(out, 1.0, 0.22)


CELESTA = ((1, 0.0, 1.0), (2, -10.0, 0.5), (3, -18.0, 0.33), (4, -24.0, 0.25))


def s_victory(rng, v):
    d = 3.0
    out = buf(d)
    for k, nm in enumerate(("D4", "F#4", "A4", "D5")):
        put(out, bell(N(nm), 1.4, 1.3, CELESTA, beat=0.5), 0.11 * k, db(-1))
        put(out, bell(2 * N(nm), 0.9, 0.8), 0.11 * k + 0.004, db(-10))
    pd = 2.5
    pad = np.zeros(ns(pd))
    for nm, lev in (("D3", -2.0), ("A3", -3.0), ("D4", -4.0), ("F#4", -5.0), ("A4", -6.0), ("E5", -8.0)):
        for c in (-4.0, 4.0):
            pad += db(lev) * ksaw(detune(N(nm), c), pd, (1, 2, 3, 4), tilt=1.4, ph0=rng.uniform(0, TAU))
    pad = peaknorm(lpf(pad, 1500.0)) * env_pts(pd, [(0, 0), (0.35, 1), (1.4, 0.7), (2.45, 0)])
    put(out, pad, 0.45, db(-7))
    put(out, bell(N("E5"), 2.2, 2.0, beat=0.6), 0.55, db(-4))
    put(out, bell(N("A5"), 2.1, 1.9, beat=0.7), 0.7, db(-5))
    put(out, sparkle(1.6, rng), 0.4, db(-24))
    sh = (sine(N("A6"), 2.0) + 0.6 * sine(N("D7"), 2.0, 1.0)) * (1 - 0.3 * (0.5 + 0.5 * np.sin(TAU * 5.5 * tt(2.0))))
    put(out, sh * env_pts(2.0, [(0, 0), (0.4, 1), (2.0, 0)]), 0.6, db(-26))
    return reverb(out, 1.6, 0.25)


def s_defeat(rng, v):
    d = 3.0
    out = buf(d)
    for at, g in ((0.0, 1.0), (0.6, 0.72), (1.5, 0.45)):   # the heart slows and stops
        put(out, lubdub(rng, 0.13, 1.0, 0.7, 0.35), at, db(-2) * g)
    for at, nm, lev in ((0.15, "F#4", 0.0), (0.75, "D4", -1.0), (1.45, "B3", -1.0)):
        dn = 1.3
        fp = N(nm) * (1.0 + 0.06 * np.exp(-tt(dn) / 0.03))
        y = additive(fp, dn, ((1, 0.0), (2, -9.0), (3, -16.0))) * env_ar(dn, 0.03, 1.4)
        put(out, y, at, db(lev - 4))
    drone = additive(N("B1"), 2.9, ((1, 0.0), (2, -3.0), (3, -8.0), (4, -12.0)))
    put(out, drone * env_pts(2.9, [(0, 0), (0.3, 1), (2.1, 0.55), (2.6, 0)]), 0.0, db(-8))
    pad = np.zeros(ns(2.8))
    for nm in ("B2", "D3", "F#3"):
        pad += ksaw(N(nm), 2.8, KEYED_SAFE, tilt=1.3, ph0=rng.uniform(0, TAU))
    put(out, peaknorm(lpf(pad, 700.0)) * env_pts(2.8, [(0, 0), (0.6, 1), (2.45, 0)]), 0.1, db(-12))
    return reverb(out, 1.4, 0.2)


def _star(rng, nm: str):
    d = 0.6
    out = buf(d)
    put(out, bubble(900.0, 0.025, rise=0.4, t60=0.02), 0.0, db(-10))
    put(out, nband(0.002, 2000, 6000, rng) * env_ar(0.002, 0.0001, 0.0018), 0.0, db(-20))
    put(out, bell(N(nm), d, 0.9), 0.002)
    put(out, sparkle(0.08, rng), 0.0, db(-18))
    return reverb(out, 0.5, 0.15)


def s_star_1(rng, v):
    return _star(rng, "D6")


def s_star_2(rng, v):
    return _star(rng, "F#6")


def s_star_3(rng, v):
    return _star(rng, "A6")


def s_star_full(rng, v):
    d = 0.9
    out = buf(d)
    for k, (nm, lev) in enumerate((("D6", 0.0), ("A6", -2.0), ("D7", -4.0))):
        put(out, bell(N(nm), d, 1.3, beat=0.8), 0.015 * k, db(lev))
    put(out, bubble(900.0, 0.025, rise=0.4, t60=0.02), 0.0, db(-10))
    put(out, sparkle(0.6, rng), 0.02, db(-18))
    sh = sine(N("A7"), 0.8) * (1 - 0.4 * (0.5 + 0.5 * np.sin(TAU * 7.0 * tt(0.8))))
    put(out, sh * env_pts(0.8, [(0, 0), (0.15, 1), (0.8, 0)]), 0.05, db(-28))
    return reverb(out, 0.9, 0.25)


def s_dna_tick(rng, v):
    d = 0.036
    fp = N("E6") * (1.0 - 0.06 * np.exp(-tt(d) / 0.0025))
    return additive(fp, d, ((1, 0.0), (2, -18.0))) * env_ar(d, 0.001, 0.03)


def s_dna_total(rng, v):
    d = 0.5
    out = buf(d)
    put(out, bubble(700.0, 0.03, rise=0.5, t60=0.025), 0.0, db(-8))
    for k, (nm, lev) in enumerate((("A5", 0.0), ("D6", -1.0), ("F#6", -3.0))):
        put(out, bell(N(nm), d, 0.8), 0.01 * k, db(lev))
    for k in range(7):                                   # coin shimmer
        nm = ("A6", "D7", "F#7", "A7")[k % 4]
        put(out, bell(N(nm), 0.08, 0.07, ((1, 0.0, 1.0),), ting_db=None), 0.03 + 0.024 * k, db(-14 - k))
    return reverb(out, 0.6, 0.18)


def s_achievement(rng, v):
    d = 1.2
    out = buf(d)
    for k, nm in enumerate(("A5", "D6", "F#6", "A6")):
        put(out, bell(N(nm), 1.1, 1.0, beat=0.6), 0.07 * k, db(-0.5 * k))
    sh = np.zeros(ns(0.95))
    for nm, lev in (("D7", 0.0), ("A6", -3.0)):
        sh += db(lev) * (sine(N(nm), 0.95) + 0.6 * sine(N(nm) + 2.0, 0.95, 1.3))
    sh *= 1 - 0.35 * (0.5 + 0.5 * np.sin(TAU * 7.0 * tt(0.95)))
    put(out, sh * env_pts(0.95, [(0, 0), (0.2, 1), (0.95, 0)]), 0.21, db(-22))
    put(out, sparkle(0.7, rng), 0.22, db(-24))
    pad = sine(N("D5"), 1.0) + 0.7 * sine(N("A5"), 1.0, 1.0)
    put(out, pad * env_pts(1.0, [(0, 0), (0.25, 1), (1.0, 0)]), 0.05, db(-16))
    return reverb(out, 1.0, 0.25)


def _bubbly_pluck(f: float, dur: float = 0.4, t60: float = 0.35) -> np.ndarray:
    fp = f * (1.0 - 0.08 * np.exp(-tt(dur) / 0.004))
    parts = ((1, 0.0, t60), (2, -10.0, t60 * 0.5), (3, -18.0, t60 * 0.35))
    return additive(fp, dur, parts) * env_ar(dur, 0.002, 1e9)


def _helix(out, seq_a, seq_b, step: float, offset: float, at0: float = 0.0, t60: float = 0.35):
    """Two interleaved rising arpeggios, each note doubled at +-4 cents (chorus)."""
    for seq, off in ((seq_a, 0.0), (seq_b, offset)):
        for k, nm in enumerate(seq):
            for c in (-4.0, 4.0):
                put(out, _bubbly_pluck(detune(N(nm), c), t60=t60), at0 + off + step * k, 0.5 * db(-0.8 * k))


def s_mutation(rng, v):
    d = 0.6
    out = buf(d)
    _helix(out, ("D5", "F#5", "A5"), ("A5", "B5", "D6"), 0.07, 0.035)
    swp = snoise(0.36, rng, g_formant(sw(400.0, 900.0, 0, 0.3), sw(900.0, 2200.0, 0, 0.3), 120.0, 220.0, -3.0),
                 nper=512)
    put(out, swp * env_pts(0.36, [(0, 0), (0.15, 1), (0.36, 0)]), 0.0, db(-18))
    return reverb(out, 0.5, 0.18)


def s_genome_unlock(rng, v):
    d = 1.35
    out = buf(d)
    _helix(out, ("D5", "F#5", "A5", "D6"), ("A5", "B5", "D6", "F#6"), 0.1, 0.05, 0.02, t60=0.6)
    bloom = np.zeros(ns(1.15))
    for nm, lev in (("D2", 0.0), ("D3", -3.0), ("A2", -6.0)):
        for c in (-5.0, 5.0):
            bloom += db(lev) * ksaw(detune(N(nm), c), 1.15, (1, 2, 3, 4, 5, 6, 8), tilt=1.1, ph0=rng.uniform(0, TAU))
    bloom = lp_sweep(bloom, env_pts(1.15, [(0, 200), (0.35, 900), (1.1, 400)]), 2)
    bloom = sat(peaknorm(bloom), 1.4) * env_pts(1.15, [(0, 0), (0.25, 1), (0.6, 0.55), (0.95, 0)])
    put(out, bloom, 0.0, db(-4))
    put(out, sparkle(0.8, rng), 0.3, db(-22))
    sh = sine(N("D7"), 0.9) + 0.7 * sine(N("A6"), 0.9, 0.5)
    put(out, sh * env_pts(0.9, [(0, 0), (0.2, 1), (0.9, 0)]), 0.3, db(-24))
    return reverb(out, 1.3, 0.28)


def s_organ_level_up(rng, v):
    d = 0.7
    out = buf(d)
    for k, nm in enumerate(("D5", "F#5", "A5")):
        put(out, bell(N(nm), 0.68, 0.9, beat=0.5), 0.04 * k, db(-0.5 * k))
    swl = additive(N("D4"), 0.66, ((1, 0.0), (2, -10.0), (3, -16.0)))
    put(out, swl * env_pts(0.66, [(0, 0), (0.1, 1), (0.3, 0.6), (0.66, 0)]), 0.0, db(-8))
    put(out, sparkle(0.3, rng), 0.06, db(-22))
    return reverb(out, 0.6, 0.2)


# =========================================================================== registry


# Laptop rule, critic pass: "40 % of the energy above 200 Hz" let sounds through
# that still lost 6 dB on a real small speaker.  Every file is also played
# through a laptop model (4th-order high-pass at 300 Hz) and may lose at most
# LAPTOP_LOSS_DB of its L100.  Sub-heavy stingers get a little more room.
LAPTOP_LOSS_DB = 4.0
LAPTOP_LOSS_EXCEPT = {"heartbeat": 4.5, "heart_skip": 5.0, "fever_on": 5.0, "genome_unlock": 5.0,
                      "defeat": 5.0, "wave_start": 4.5, "condition_flare": 4.5}
# Fatigue rule, critic pass: frequent sounds (T0-T2) stay under this approximate
# sharpness (acum, DIN 45692-style weighting on 1/3-octave bands).
SHARP_MAX_FREQUENT = 2.0


class Spec:
    def __init__(self, name, fn, tier, target, desc, variants=1, hp=100.0, tonal=False,
                 tail=None, lowshare=None):
        self.name, self.fn, self.tier, self.target, self.desc = name, fn, tier, target, desc
        self.variants, self.hp, self.tonal = variants, hp, tonal
        # audible-length budget (s): brief section 4.4, or the sound's own spec
        self.tail = tail if tail is not None else {"T0": 0.25, "T1": 0.25, "T2": 0.25, "T3": 0.5}.get(tier)
        # laptop rule: (min % of energy, above Hz)
        self.lowshare = lowshare or (40.0, 200.0)
        self.laptop = LAPTOP_LOSS_EXCEPT.get(name, LAPTOP_LOSS_DB)


SPECS = [
    # --- UI: medical monitor and living membrane
    Spec("hover", s_hover, "T0", -36, "A6 glass tick with a whisper of air; texture under the music", 2, 400, True),
    Spec("click", s_click, "T1", -29, "A5 triangle press over a tiny 180-250 Hz membrane bubble", 3, 120, True),
    Spec("panel_open", s_panel_open, "T3", -21, "monitor powering on: rising glass whoosh, A5 then D6 blips, membrane thup", 1, 120, True),
    Spec("panel_close", s_panel_close, "T3", -22, "mirror of panel_open: D6 then A5 blips, falling whoosh, soft latch", 1, 120, True),
    Spec("error", s_error, "T3", -20, "friendly 'uh-uh': muted A3+E4 pluck dyad (partials 2-4 carry it) twice, second 3 % flat, soft rubber bonk", 1, 150, False, None, (70.0, 200.0)),
    Spec("countdown", s_countdown, "T3", -19, "patient-monitor beep on A5 (caller pitches the 1 to D6 with 1.33484)", 1, 200, True),
    Spec("toast_warn", s_toast_warn, "T3", -20, "heads-up pager: two soft E5 blips with a faint membrane thump", 1, 120, True),
    Spec("notify_good", s_notify_good, "T3", -20, "light 'yes': A5 to D6 glass bells and a touch of air", 1, 200, True),
    Spec("notify_bad", s_notify_bad, "T4", -17, "soft 'uh-oh': B4 to F#4 falling fourth over a beating B2/B3 bed", 1, 60, True),
    Spec("letter_send", s_letter_send, "T3", -20, "pneumatic capsule: tube whoosh with doppler fall, pop, D6 confirm blip", 1, 120, True),
    Spec("support_reply", s_support_reply, "T3", -21, "'you've got mail': D6-A5-D6 bell blips with air", 1, 200, True),
    # --- building, tissue and blood
    Spec("place", s_place, "T3", -20, "plump organ 'blorp': rising bubble and D4 ring over a 260-120 Hz plop, wet formant", 3, 100),
    Spec("vessel_place", s_vessel_place, "T3", -21, "liquid zip-slurp: noise band filling 500-2200 Hz plus pitched A5/B5/D6 bubbles", 1, 100),
    Spec("membrane_place", s_membrane_place, "T3", -21, "rubbery stretch thwump: 190-140 Hz body, 'oo' formant, tiny creak", 1, 80),
    Spec("remove", s_remove, "T3", -21, "neutral suck-back: reverse inhale and 500-220 Hz glide, A4 refund ting", 1, 100),
    Spec("valve", s_valve, "T3", -22, "soft sphincter tok-shff: damped 420 Hz/1.3 kHz tok, 1-3 kHz wet hiss", 1, 150),
    Spec("valve_open", s_valve_open, "T3", -22, "valve variant: brighter tok, hiss rising 1.0-2.4 kHz", 1, 150),
    Spec("valve_close", s_valve_close, "T3", -22, "valve variant: darker tok, hiss falling 2.4-1.0 kHz", 1, 150),
    Spec("organ_connected", s_organ_connected, "T3", -20, "first breath: rising inhale, soft A4+D5 dyad, a closing bubble", 1, 120, True),
    Spec("organ_disconnected", s_organ_disconnected, "T3", -24, "quiet exhale: noise falling 1200-300 Hz, B3 sagging 3 %", 1, 100, True),
    Spec("rupture", s_rupture, "T4", -17, "wet tear: rough 400-3000 Hz rip with 60 Hz AM, 120-60 Hz pop, three droplets", 1, 40, False, 0.4),
    # --- heart and body states
    Spec("heartbeat", s_heartbeat, "T2", -24, "warm lub-dub: D2 and A1 pitch-dropping bodies with strong 2nd-6th harmonics, 180-650 Hz knock, valve tick", 3, 30, False, 0.3),
    Spec("heart_skip", s_heart_skip, "T4", -17, "arrhythmia: lub, gap, lub-lub-dub over a beating B1 swell", 1, 30, False, 0.9),
    Spec("heart_danger", s_heart_danger, "T4", -15, "soft medical alarm: three F#5 pulses (IEC medium priority) over a heart thump", 1, 40, True, 0.8),
    Spec("condition_flare", s_condition_flare, "T4", -17, "body groan: B1+C2 rub swell, 400-1200 Hz wheeze, dull wet thump", 1, 30, False, 0.9),
    Spec("condition_flare_cough", s_condition_flare_cough, "T4", -17, "smoker-ward variant: two 'kh' cough bursts (F1 700, F2 1800 Hz) over a low groan", 1, 40, False, 0.9),
    # --- immune defence
    Spec("shot", s_shot, "T2", -25, "antibody spit 'pfft-tik': 900-600 Hz pop, breathy 0.8-3 kHz puff, soft tick", 4, 250),
    Spec("burst", s_burst, "T2", -24, "mast cell fizz 'pshh-blip': instant 300-150 Hz pop, 2-6 kHz fizz grains, bubbles", 3, 100),
    Spec("macrophage_bite", s_macrophage_bite, "T2", -24, "friendly chomp-gulp: 180-110 Hz body, 'o-u' formant gulp, glass crunch grains", 3, 80),
    Spec("nk_lance", s_nk_lance, "T3", -20, "NK zip-crack: 600 Hz to A5 charge, snap, inharmonic glass crack, 90 Hz thump", 2, 60),
    # --- crystal enemies
    Spec("enemy_hit", s_enemy_hit, "T2", -26, "crystal bites our organ: muted 290-190 Hz thud, wet flinch squelch, 2-3 rough glass scratch grains", 4, 140),
    Spec("wall_hit", s_wall_hit, "T1", -29, "membrane holds: unpitched rubbery 'thup', formant noise over a short 235-130 Hz body, no glass", 3, 120),
    Spec("enemy_die", s_enemy_die, "T2", -25, "small crystal shatter: free-bar partials on a 1.6-2.4 kHz base (fast decay), low crunch, crackle, tinks", 5, 300, False, 0.3),
    Spec("sac_pop", s_sac_pop, "T4", -17, "pustule gone: low wet pop, spore dust, shatter at 0.7 pitch, relief A4 then D5", 1, 45, False, 0.6),
    Spec("phage_inject", s_phage_inject, "T2", -24, "sneaky needle: glass tsk, bowl ping, wet squirt of bubbles falling 900-400 Hz", 1, 200),
    Spec("boss_roar", s_boss_roar, "T5", -13, "Spore Mother: crystal fracture, F#1/B1 beating subs, 200-900 Hz glass groan, tremolo glass choir", 1, 30, False, 2.0, (50.0, 150.0)),
    Spec("boss_die", s_boss_die, "T5", -12, "massive shatter: 40 glass grains cascading down, 50 Hz boom, then a warm D-major breath", 1, 30, False, 2.0),
    # --- blood infection
    Spec("pathogen_kill", s_pathogen_kill, "T2", -26, "tidy 'gotcha': glass bubble ping landing on A5/B5/D6/E6 (one note per variant)", 4, 300, True),
    Spec("infect", s_infect, "T2", -23, "creeping 'uh-oh': two slow gloops, muffled squelch, dark B3+C4 rub", 1, 90, False, 0.3),
    Spec("mould_burst", s_mould_burst, "T4", -16, "gross-but-cute: wet 150-60 Hz pop, spore cloud, crackling spores, B-minor third sinking a fourth", 1, 40, True, 0.7),
    Spec("organ_lost", s_organ_lost, "T4", -15, "brief loss: F#4-D4-B3 sighing glides, deflating breath, low B2 swell", 1, 60, True, 0.9),
    # --- abilities
    Spec("fever_on", s_fever_on, "T4", -14, "heat rising: D2+A2 keyed-saw swell gliding to D3+A3, opening filter, heat haze, two quickening heartbeats", 1, 30, True, 1.35),
    Spec("fever_off", s_fever_off, "T3", -22, "cooling exhale: noise falling 2000-400 Hz, A3 gliding down to D3", 1, 80, True, 0.6),
    Spec("antibiotic", s_antibiotic, "T4", -14, "cleansing wave: bubble splash on the cast, wash cresting at 2.6 kHz, 20 mint bubbles up D pentatonic, A6/D7 shimmer, D2 swell", 1, 30, True, 1.6),
    # --- waves, results and meta
    Spec("wave_start", s_wave_start, "T5", -13, "organic conch horn on D2 (brassy 3rd-6th harmonics, filter opens to 1.5 kHz), two drum thumps", 1, 30, True, 2.2, (50.0, 150.0)),
    Spec("wave_cleared", s_wave_cleared, "T4", -17, "we held: Dadd9 bloom (D4 F#4 A4 E5), A5 glass bell, soft breath", 1, 80, True, 1.2),
    Spec("victory", s_victory, "T5", -12, "D-major celesta arpeggio D4-F#4-A4-D5 into a Dadd9 pad ending on E5/A5, air", 1, 35, True, 3.0),
    Spec("defeat", s_defeat, "T5", -13, "the heart slows and stops; F#4-D4-B3 falling over a low B1, dark B-minor pad", 1, 30, True, 3.0),
    Spec("star_1", s_star_1, "T4", -17, "rating star 1: D6 glass celesta with pop and air sparkle", 1, 200, True, 0.6),
    Spec("star_2", s_star_2, "T4", -17, "rating star 2: F#6 glass celesta with pop and air sparkle", 1, 200, True, 0.6),
    Spec("star_3", s_star_3, "T4", -17, "rating star 3: A6 glass celesta with pop and air sparkle", 1, 200, True, 0.6),
    Spec("star_full", s_star_full, "T5", -15, "crowning sparkle: D6+A6+D7 bell chord bloom, long shimmer", 1, 200, True, 0.9),
    Spec("dna_tick", s_dna_tick, "T1", -30, "tiny bubbly coin: E6 sine with a 10 ms upward landing glide", 1, 300, True),
    Spec("dna_total", s_dna_total, "T4", -17, "organic ka-ching: A5+D6+F#6 bell chord, bubble pop, coin shimmer roll", 1, 150, True, 0.5),
    Spec("achievement", s_achievement, "T4", -15, "collectible: A5-D6-F#6-A6 bell arpeggio, shimmering D7/A6, sparkle", 1, 150, True, 1.2),
    Spec("mutation", s_mutation, "T4", -17, "helix twist: interleaved D5-F#5-A5 / A5-B5-D6 bubbly plucks, chorus, wet swoop", 1, 150, True, 0.6),
    Spec("genome_unlock", s_genome_unlock, "T5", -14, "grand growth: slower 4-step helix over a D2/D3 keyed-saw bloom, long shimmer", 1, 30, True, 1.35),
    Spec("organ_level_up", s_organ_level_up, "T4", -16, "proud: D5-F#5-A5 bells 40 ms apart over a warm D4 swell, air", 1, 100, True, 0.7),
]


# =========================================================================== mastering and measurement


def kweight(x: np.ndarray) -> np.ndarray:
    """BS.1770 K-weighting (same as sfx_new/kloud.py)."""
    g_, q_, fc = 4.0, 1 / math.sqrt(2), 1500.0
    a_ = 10 ** (g_ / 40)
    w0 = 2 * math.pi * fc / SR
    al = math.sin(w0) / (2 * q_)
    c = math.cos(w0)
    b = [a_ * ((a_ + 1) + (a_ - 1) * c + 2 * math.sqrt(a_) * al), -2 * a_ * ((a_ - 1) + (a_ + 1) * c),
         a_ * ((a_ + 1) + (a_ - 1) * c - 2 * math.sqrt(a_) * al)]
    a = [(a_ + 1) - (a_ - 1) * c + 2 * math.sqrt(a_) * al, 2 * ((a_ - 1) - (a_ + 1) * c),
         (a_ + 1) - (a_ - 1) * c - 2 * math.sqrt(a_) * al]
    y = lfilter(b, a, x)
    q_, fc = 0.5, 38.0
    w0 = 2 * math.pi * fc / SR
    al = math.sin(w0) / (2 * q_)
    c = math.cos(w0)
    return lfilter([(1 + c) / 2, -(1 + c), (1 + c) / 2], [1 + al, -2 * c, 1 - al], y)


def lmax(x: np.ndarray, win_s: float = 0.1) -> float:
    """Maximum K-weighted loudness over any window (L100 for 0.1 s)."""
    y = kweight(np.concatenate([x, np.zeros(int(SR * win_s))]))
    w = max(1, int(SR * win_s))
    c = np.concatenate([[0.0], np.cumsum(y * y)])
    ms = (c[w:] - c[:-w]) / w
    return -0.691 + 10 * math.log10(max(float(ms.max()), 1e-12))


def true_peak(x: np.ndarray) -> float:
    return float(np.max(np.abs(resample_poly(x, 4, 1))))


def _limit(x: np.ndarray, ceil_lin: float):
    """Zero-phase look-ahead peak limiter on the 4x-oversampled envelope."""
    m = len(x)
    up = np.abs(resample_poly(x, 4, 1))[: 4 * m]
    if len(up) < 4 * m:
        up = np.concatenate([up, np.zeros(4 * m - len(up))])
    pk = up.reshape(m, 4).max(axis=1)
    g = np.minimum(1.0, ceil_lin / np.maximum(pk, 1e-12))
    g = minimum_filter1d(g, size=2 * ns(0.02) + 1)          # +-20 ms hold (look-ahead and release)
    g = uniform_filter1d(g, size=ns(0.016))                  # 16 ms smoothing, stays under the hold
    return x * g, g


def master(x: np.ndarray, spec: Spec):
    x = np.asarray(x, float).copy()
    x = hpf(x - float(np.mean(x)), spec.hp, 2)              # DC and lane high-pass
    n = len(x)
    fi = min(ns(0.001), n // 4)
    x[:fi] *= 0.5 - 0.5 * np.cos(np.pi * np.arange(fi) / fi)
    dur = n / SR
    fo = min(ns(min(max(0.12 * dur, 0.008), 0.25)), n // 3)
    x[n - fo:] *= 0.5 + 0.5 * np.cos(np.pi * np.arange(1, fo + 1) / fo)   # last sample exactly 0
    ceil = db(TP_CEIL_DB - 0.05)
    gtot = np.ones(n)
    for _ in range(10):
        x *= db(spec.target - lmax(x))
        if true_peak(x) <= ceil:
            break
        x, g = _limit(x, ceil * 0.985)
        gtot *= g
    tp = true_peak(x)
    if tp > ceil:
        x *= ceil / tp
    gr = max(0.0, -20 * math.log10(max(float(gtot.min()), 1e-9)))
    return x, gr


def to_pcm(x: np.ndarray) -> np.ndarray:
    return np.round(np.clip(x, -1.0, 1.0) * 32767.0).astype(np.int16)


def write_wav(path: str, pcm: np.ndarray) -> None:
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


def read_wav(path: str):
    with wave.open(path, "rb") as w:
        sr, ch, sw_ = w.getframerate(), w.getnchannels(), w.getsampwidth()
        raw = w.readframes(w.getnframes())
    if sw_ != 2:
        raise ValueError(f"{path}: only 16-bit PCM is supported")
    x = np.frombuffer(raw, dtype=np.int16).astype(np.float64) / 32768.0
    if ch > 1:
        x = x.reshape(-1, ch).mean(axis=1)
    return x, sr


def pitch_check(x: np.ndarray, lo: float = 70.0, hi: float = 6000.0, within: float = 9.0, maxn: int = 5):
    """Strongest spectral peaks vs the D-pentatonic table.

    Welch-averaged spectrum (Hann frames up to 186 ms, 75 % overlap, zero
    padded): noise and reverb layers average out, stable partials remain.
    Returns (worst |cents| among in-set peaks, [peak labels], [problems])."""
    nz = np.nonzero(np.abs(x) > 1e-4)[0]
    if len(nz) < 64:
        return 0.0, [], []
    x = x[nz[0]: nz[-1] + 1]
    n = len(x)
    seg = min(8192, 1 << int(math.floor(math.log2(n))))
    nfft = max(1 << 16, 4 * seg)
    hop = max(1, seg // 4)
    win = np.hanning(seg)
    acc = np.zeros(nfft // 2 + 1)
    for s0 in range(0, max(1, n - seg + 1), hop):
        acc += np.abs(np.fft.rfft(x[s0:s0 + seg] * win, nfft)) ** 2
    mag = 10 * np.log10(acc + 1e-20)
    f = np.fft.rfftfreq(nfft, 1.0 / SR)
    m = mag
    i0, i1 = int(np.searchsorted(f, lo)), int(np.searchsorted(f, hi))
    pk, _ = find_peaks(m[i0:i1], prominence=6.0)          # band edges can never be peaks
    pk = pk + i0
    if not len(pk):
        return 0.0, [], []
    # tonal peaks only: at least 10 dB above the median level within +-2 semitones
    # (random peaks of the whoosh/air layers sit only 5-8 dB above that median)
    keep = []
    for i in pk:
        sel = (f >= f[i] / 1.12246) & (f <= f[i] * 1.12246)
        if m[i] - float(np.median(m[sel])) >= 10.0:
            keep.append(i)
    pk = np.array(keep, int)
    if not len(pk):
        return 0.0, [], []
    top = pk[m[pk] >= m[pk].max() - within]
    top = top[np.argsort(-m[top])][:maxn]
    labels, problems, worst = [], [], 0.0
    df = f[1] - f[0]
    for i in top:
        a_, b_, c_ = mag[i - 1], mag[i], mag[i + 1]
        den = a_ - 2 * b_ + c_
        fr = f[i] + (0.5 * (a_ - c_) / den if den else 0.0) * df
        midi = 69 + 12 * math.log2(fr / 440.0)
        near = int(round(midi))
        pc = near % 12
        cts = (midi - near) * 100.0
        # a very short blip has a broad peak whose pitch is inherently blurred:
        # allow a quarter of its -3 dB width (in cents), capped at 30 cents
        lo_i, hi_i = i, i
        while lo_i > 0 and mag[lo_i] > mag[i] - 3.0:
            lo_i -= 1
        while hi_i < len(mag) - 1 and mag[hi_i] > mag[i] - 3.0:
            hi_i += 1
        width_c = 1200.0 * math.log2(max(f[hi_i], 1.0) / max(f[lo_i], 1.0))
        tol = min(30.0, max(15.0, 0.25 * width_c))
        name = f"{_PC_NAMES[pc]}{near // 12 - 1}"
        tag = "" if pc in PENTA else ("(colour)" if pc in COLOUR else "(OUT)")
        labels.append(f"{name}{cts:+.0f}c{tag}")
        if pc not in PENTA and pc not in COLOUR:
            problems.append(f"{name} out of key")
        else:
            worst = max(worst, abs(cts))
            if abs(cts) > tol:
                problems.append(f"{name} {cts:+.0f} cents (tol {tol:.0f})")
    return worst, labels, problems


_LAPTOP_SOS = butter(4, 300.0, btype="highpass", fs=SR, output="sos")


def laptop_loss(x: np.ndarray) -> float:
    """L100 lost on a small laptop speaker (modelled as a 4th-order 300 Hz high-pass)."""
    return lmax(x) - lmax(sosfilt(_LAPTOP_SOS, x))


def sharpness(x: np.ndarray) -> float:
    """Approximate sharpness in acum (Zwicker / DIN 45692 style weighting).

    1/3-octave band powers, specific loudness ~ E^0.23 per band, Bark position
    and the DIN g(z) high-frequency weight.  Good for ranking sounds of one
    set, not a calibrated psychoacoustic value."""
    p = np.abs(np.fft.rfft(x * np.hanning(len(x)))) ** 2
    f = np.fft.rfftfreq(len(x), 1.0 / SR)
    bark = lambda hz: 13.0 * math.atan(0.00076 * hz) + 3.5 * math.atan((hz / 7500.0) ** 2)
    edges = 25.0 * 2.0 ** (np.arange(30) / 3.0)
    num = den = 0.0
    for lo, hi in zip(edges[:-1], edges[1:]):
        m = (f >= lo) & (f < hi)
        if not m.any():
            continue
        z = bark(math.sqrt(lo * hi))
        dz = max(1e-3, bark(hi) - bark(lo))
        nz = float(p[m].sum() + 1e-30) ** 0.23
        gz = 1.0 if z <= 15.8 else 0.15 * math.exp(0.42 * (z - 15.8)) + 0.85
        num += nz * gz * z * dz
        den += nz * dz
    return 0.11 * num / max(den, 1e-30)


def analyse(x: np.ndarray) -> dict:
    n = len(x)
    peak = float(np.max(np.abs(x))) + 1e-12
    rms = float(np.sqrt(np.mean(x * x))) + 1e-12
    win = int(0.01 * SR)
    env = np.sqrt(np.convolve(x * x, np.ones(win) / win, mode="same"))
    idx = np.nonzero(env > peak * 0.01)[0]
    tail = idx[-1] / SR if len(idx) else 0.0
    xw = np.abs(np.fft.rfft(x * np.hanning(n)))
    f = np.fft.rfftfreq(n, 1.0 / SR)
    cent = float((f * xw).sum() / max(xw.sum(), 1e-12))
    p = np.abs(np.fft.rfft(x)) ** 2
    tot = max(float(p.sum()), 1e-20)
    share = lambda m: 100.0 * float(p[m].sum()) / tot
    return {
        "duration_s": n / SR, "peak_dbfs": 20 * math.log10(peak), "rms_db": 20 * math.log10(rms),
        "centroid_hz": cent, "true_peak_dbfs": 20 * math.log10(true_peak(x) + 1e-12),
        "l100": lmax(x, 0.1), "l400": lmax(x, 0.4), "tail40_s": tail,
        "pct_above_150": share(f > 150), "pct_above_200": share(f > 200), "pct_below_150": share(f < 150),
        "pct_above_4k": share(f > 4000), "pct_above_6k": share(f > 6000),
        "pct_2k_5k": share((f > 2000) & (f < 5000)), "laptop_loss_db": laptop_loss(x),
        "sharpness_acum": sharpness(x),
    }


def run_checks(spec: Spec, m: dict, gr: float, pitch) -> list:
    bad = []
    if m["laptop_loss_db"] > spec.laptop + 0.05:
        bad.append(f"laptop -{m['laptop_loss_db']:.1f} dB > {spec.laptop:.1f}")
    if spec.tier in ("T0", "T1", "T2") and m["sharpness_acum"] > SHARP_MAX_FREQUENT:
        bad.append(f"sharpness {m['sharpness_acum']:.2f} acum")
    if abs(m["l100"] - spec.target) > 1.0:
        bad.append(f"L100 {m['l100']:.1f} vs {spec.target}")
    if m["true_peak_dbfs"] > TP_CEIL_DB + 0.05:
        bad.append(f"TP {m['true_peak_dbfs']:.2f}")
    if spec.tail is not None and m["tail40_s"] > spec.tail + 0.02:
        bad.append(f"tail {m['tail40_s']:.2f}>{spec.tail:.2f}")
    need, above = spec.lowshare
    got = m["pct_above_200"] if above == 200.0 else m["pct_above_150"]
    if got < need:
        bad.append(f">{above:.0f}Hz {got:.0f}%<{need:.0f}%")
    if spec.tier in ("T0", "T1", "T2", "T3") and m["pct_above_6k"] >= 8.0:
        bad.append(f">6k {m['pct_above_6k']:.1f}%")
    if gr > 6.0:
        bad.append(f"limiter {gr:.1f} dB")
    if spec.tonal:
        bad.extend(pitch[2])
    return bad


# =========================================================================== contact sheet

_INFERNO = np.array([[0, 0, 4], [40, 11, 84], [101, 21, 110], [159, 42, 99], [212, 72, 66],
                     [245, 125, 21], [250, 193, 39], [252, 255, 164]], float)


def _cmap(v: np.ndarray) -> np.ndarray:
    pos = np.linspace(0.0, 1.0, len(_INFERNO))
    return np.stack([np.interp(v, pos, _INFERNO[:, c]) for c in range(3)], axis=-1).astype(np.uint8)


def _spectro(x: np.ndarray, w: int, h: int, fmin: float = 30.0, fmax: float = 18000.0, dyn: float = 80.0):
    n = len(x)
    nper = int(2 ** np.clip(round(math.log2(max(n / 6.0, 128))), 8, 11))
    nfft = max(4096, nper)
    pad = np.concatenate([np.zeros(nper // 2), x, np.zeros(nper)])
    hop = max(1, int(math.ceil(n / float(w))))
    starts = np.arange(0, n, hop)
    frames = pad[starts[:, None] + np.arange(nper)[None, :]] * np.hanning(nper)
    s = 20 * np.log10(np.abs(np.fft.rfft(frames, nfft, axis=1)) + 1e-9)
    f = np.fft.rfftfreq(nfft, 1.0 / SR)
    rows = np.geomspace(fmax, fmin, h)
    img = np.stack([np.interp(rows, f, s[k]) for k in range(len(starts))], axis=1)
    img -= img.max()
    cols = np.linspace(0, len(starts) - 1, w).round().astype(int)
    return _cmap(np.clip((img[:, cols] + dyn) / dyn, 0.0, 1.0)), rows


def contact_sheet(items, path: str) -> None:
    from PIL import Image, ImageDraw, ImageFont
    try:
        f_title = ImageFont.load_default(size=14)
        f_small = ImageFont.load_default(size=11)
        f_head = ImageFont.load_default(size=18)
    except TypeError:
        f_title = f_small = f_head = ImageFont.load_default()
    cols, pw, sh, eh, th, gap = 6, 300, 130, 26, 36, 10
    ph = th + sh + eh
    rows = int(math.ceil(len(items) / cols))
    head = 54
    img = Image.new("RGB", (cols * (pw + gap) + gap, head + rows * (ph + gap) + gap), (18, 16, 24))
    dr = ImageDraw.Draw(img)
    dr.text((gap, 10), "HEMOWORKS SFX palette: spectrograms (log 30 Hz-18 kHz, 80 dB per panel; dotted lines 200 Hz / "
            "1 kHz / 6 kHz)", fill=(235, 235, 245), font=f_head)
    dr.text((gap, 32), "Strip under each panel: peak level per column, -60..0 dBFS (shared scale shows the tiers); "
            "cyan line = -40 dB tail point. Red name = an automatic check failed.", fill=(170, 170, 190), font=f_small)
    for i, (spec, x, m, bad) in enumerate(items):
        cx = gap + (i % cols) * (pw + gap)
        cy = head + gap + (i // cols) * (ph + gap)
        rgb, freqs = _spectro(x, pw, sh)
        img.paste(Image.fromarray(rgb), (cx, cy + th))
        for fl, lab in ((200.0, "200"), (1000.0, "1k"), (6000.0, "6k")):
            y = cy + th + int(np.argmin(np.abs(freqs - fl)))
            for xx in range(cx, cx + pw, 6):
                dr.point((xx, y), fill=(200, 200, 220))
            dr.text((cx + pw - 22, y - 12), lab, fill=(220, 220, 235), font=f_small)
        col = (255, 110, 110) if bad else (240, 240, 250)
        dr.text((cx + 2, cy + 1), f"{spec.name}  [{spec.tier} {spec.target}]", fill=col, font=f_title)
        dr.text((cx + 2, cy + 19), f"L100 {m['l100']:.1f} TP {m['true_peak_dbfs']:.1f} {m['duration_s']:.2f}s "
                f"lap -{m['laptop_loss_db']:.1f} shp {m['sharpness_acum']:.2f}", fill=(175, 175, 195), font=f_small)
        ey = cy + th + sh
        dr.rectangle([cx, ey, cx + pw - 1, ey + eh - 1], fill=(30, 28, 40))
        edges = np.linspace(0, len(x), pw + 1).astype(int)
        for k in range(pw):
            seg = x[edges[k]: max(edges[k + 1], edges[k] + 1)]
            lv = 20 * math.log10(float(np.max(np.abs(seg))) + 1e-9)
            hgt = int(np.clip((lv + 60.0) / 60.0, 0, 1) * (eh - 2))
            if hgt > 0:
                dr.line([(cx + k, ey + eh - 1), (cx + k, ey + eh - 1 - hgt)], fill=(120, 200, 170))
        dur = len(x) / SR
        step = 0.1 if dur <= 1.0 else 0.5
        for k in range(1, int(dur / step) + 1):
            xx = cx + int(k * step / dur * pw)
            dr.line([(xx, ey), (xx, ey + 4)], fill=(230, 230, 230))
        xt = cx + int(min(m["tail40_s"] / dur, 1.0) * (pw - 1))
        dr.line([(xt, ey), (xt, ey + eh - 1)], fill=(80, 220, 255))
    img.save(path)


# =========================================================================== confusable pairs

# Sounds with different meanings that can play in the same moment (critic
# pass).  Similarity = correlation of the onset-aligned mel spectrograms
# (40 bands, 60 Hz-12 kHz, -60 dB floor); place/wall_hit measured 0.93 before.
DISTINCT_PAIRS = (
    ("place", "wall_hit"), ("heartbeat", "wall_hit"), ("place", "membrane_place"), ("place", "vessel_place"),
    ("place", "remove"), ("shot", "enemy_hit"), ("enemy_hit", "wall_hit"), ("enemy_hit", "enemy_die"),
    ("shot", "burst"), ("burst", "macrophage_bite"), ("shot", "nk_lance"), ("enemy_die", "pathogen_kill"),
    ("click", "countdown"), ("error", "notify_bad"), ("error", "toast_warn"), ("panel_open", "notify_good"),
    ("notify_good", "support_reply"), ("infect", "mould_burst"), ("organ_lost", "notify_bad"),
    ("remove", "organ_disconnected"), ("organ_connected", "organ_disconnected"), ("wave_start", "boss_roar"),
)
PAIR_MAX = 0.85


def _melspec(x: np.ndarray) -> np.ndarray:
    f, _, z = stft(x, fs=SR, nperseg=1024, noverlap=768)
    p = np.abs(z) ** 2
    mel = lambda hz: 2595.0 * np.log10(1.0 + hz / 700.0)
    e = 700.0 * (10.0 ** (np.linspace(mel(60.0), mel(12000.0), 41) / 2595.0) - 1.0)
    s = 10.0 * np.log10(np.stack([p[(f >= a) & (f < b)].sum(0) for a, b in zip(e[:-1], e[1:])]) + 1e-14)
    return np.maximum(s - s.max(), -60.0)


def similarity(a: np.ndarray, b: np.ndarray) -> float:
    sa, sb = _melspec(a), _melspec(b)
    m = min(sa.shape[1], sb.shape[1])
    u, w = sa[:, :m].ravel(), sb[:, :m].ravel()
    u, w = u - u.mean(), w - w.mean()
    return float(np.dot(u, w) / (np.linalg.norm(u) * np.linalg.norm(w) + 1e-12))


def pair_report(lib: dict, out_dir: str) -> int:
    rows, bad = [], 0
    for a, b in DISTINCT_PAIRS:
        if a in lib and b in lib:
            s = similarity(lib[a][0], lib[b][0])
            bad += s >= PAIR_MAX
            rows.append((a, b, s))
    with open(os.path.join(out_dir, "pairs.csv"), "w", newline="", encoding="utf-8") as fh:
        wr = csv.writer(fh)
        wr.writerow(["sound_a", "sound_b", "similarity", "ok"])
        for a, b, s in rows:
            wr.writerow([a, b, f"{s:.2f}", "ok" if s < PAIR_MAX else "TOO SIMILAR"])
    top = sorted(rows, key=lambda r: -r[2])[:5]
    print(f"\npairs: {bad} of {len(rows)} at or above {PAIR_MAX}; most similar: "
          + ", ".join(f"{a}/{b} {s:.2f}" for a, b, s in top))
    return bad


# =========================================================================== fatigue montage


# Battle bed at the brief's section-9 rates, plus the two battle sounds that the
# new wiring adds (macrophage_bite, wall_hit), with the runtime rules of
# section 5 (pitch variation, minimum interval, voice cap).
# name: (events per s, runtime gain dB, pitch var, min interval s, max voices, positional)
MONTAGE_PLAN = {
    "heartbeat": (1.5, -6.0, 0.02, 0.33, 1, False),     # runtime gain ~0.5 at ~90 bpm
    "shot": (8.0, 0.0, 0.05, 0.045, 3, True),
    "burst": (3.0, 0.0, 0.06, 0.06, 3, True),
    "macrophage_bite": (1.0, 0.0, 0.06, 0.06, 2, True),
    "enemy_hit": (6.0, 0.0, 0.06, 0.09, 2, True),
    "wall_hit": (3.0, 0.0, 0.06, 0.12, 2, True),
    "enemy_die": (6.0, 0.0, 0.06, 0.05, 4, True),
    "pathogen_kill": (2.0, 0.0, 0.0, 0.1, 2, True),
}
BUS_SFX_DB = 20 * math.log10(0.8)     # Game.settings vol_sfx default
BUS_MUSIC_DB = 20 * math.log10(0.6)   # vol_music default
# audio.gd (2026-12-02) also sets the music *player* to linear_to_db(vol_music * vol_master),
# so the music is attenuated twice: -6.4 dB below what the brief's loudness scheme assumes.
MUSIC_PLAYER_TODAY_DB = 20 * math.log10(0.6 * 0.8)


def lufs_integrated(y: np.ndarray) -> float:
    """BS.1770-4 gated integrated loudness. y: mono (played centred, L = R) or (n, 2)."""
    chans = [y, y] if y.ndim == 1 else [y[:, 0], y[:, 1]]
    k = [kweight(c) ** 2 for c in chans]
    w, h = ns(0.4), ns(0.1)
    b = np.array([sum(float(np.mean(c[i:i + w])) for c in k) for i in range(0, len(k[0]) - w + 1, h)])
    lev = lambda v: -0.691 + 10 * np.log10(v + 1e-20)
    b = b[lev(b) > -70.0]
    b = b[lev(b) > lev(float(np.mean(b))) - 10.0]
    return float(lev(float(np.mean(b))))


def read_wav_stereo(path: str):
    with wave.open(path, "rb") as w:
        sr, ch, sw_ = w.getframerate(), w.getnchannels(), w.getsampwidth()
        raw = w.readframes(w.getnframes())
    if sw_ != 2:
        raise ValueError(f"{path}: only 16-bit PCM is supported")
    x = np.frombuffer(raw, dtype=np.int16).astype(np.float64).reshape(-1, ch) / 32768.0
    return (np.repeat(x, 2, axis=1) if ch == 1 else x[:, :2]), sr


def montage(music_path: str, out_dir: str, lib: dict) -> None:
    """60 s battle bed over music_tension (brief section 9), measured the way the game plays it.

    music_path: music_tension decoded to 16-bit WAV, ideally stereo 44.1 kHz, e.g.
    ffmpeg -i assets/audio/music_tension.ogg -ar 44100 music_tension.wav"""
    rng = np.random.default_rng(SEED + 5)
    dur = 60.0
    n = ns(dur)
    sfx = np.zeros(n + ns(1.0))
    energy = {}
    for name, (rate, gain_db, pv, mint, vmax, pos) in MONTAGE_PLAN.items():
        variants = lib.get(name)
        if not variants:
            continue
        acc = np.zeros(len(sfx))
        t, last, busy = 0.0, -1.0, []
        while True:
            t += (1.0 / rate) if name == "heartbeat" else rng.exponential(1.0 / rate)
            if t >= dur:
                break
            busy = [e for e in busy if e > t]
            if t - last < mint or len(busy) >= vmax:
                continue
            last = t
            x = variants[int(rng.integers(0, len(variants)))]
            p = 1.0 + rng.uniform(-pv, pv)
            if abs(p - 1.0) > 1e-6:
                x = np.interp(np.arange(0, len(x) - 1, p), np.arange(len(x)), x)
            busy.append(t + len(x) / SR)
            put(acc, x, t, db(gain_db) * (db(rng.uniform(-6.0, 0.0)) if pos else 1.0))
        energy[name] = float(np.sum(kweight(acc) ** 2))
        sfx += acc
    sfx = sfx[:n] * db(BUS_SFX_DB)
    mus, msr = read_wav_stereo(music_path)
    if msr != SR:
        mus = resample_poly(mus, SR, msr, axis=0)
    mus = np.tile(mus, (int(math.ceil(n / len(mus))), 1))[:n] * db(BUS_MUSIC_DB)
    mix = mus + sfx[:, None]
    write_wav_stereo = lambda path, y: _write_stereo(path, y * 0.95 / max(float(np.max(np.abs(y))), 1e-9))
    write_wav_stereo(os.path.join(out_dir, "montage.wav"), mix)
    write_wav_stereo(os.path.join(out_dir, "montage_laptop_hp200.wav"), hpf(mix.T, 200.0, 4).T)
    write_wav(os.path.join(out_dir, "montage_sfx_only.wav"), to_pcm(sfx * 0.95 / max(np.max(np.abs(sfx)), 1e-9)))
    lm, ls = lufs_integrated(mus), lufs_integrated(sfx)
    k = kweight(sfx)
    w, h = ns(3.0), ns(0.5)
    c = np.concatenate([[0.0], np.cumsum(2 * k * k)])
    st = -0.691 + 10 * np.log10((c[w::h] - c[:-w:h]) / w + 1e-20)
    spec_m = np.abs(np.fft.rfft(mus.mean(axis=1))) ** 2
    spec_s = np.abs(np.fft.rfft(sfx)) ** 2
    f = np.fft.rfftfreq(n, 1.0 / SR)
    band = lambda p, a, b: 10 * math.log10(float(p[(f >= a) & (f < b)].sum()) + 1e-20)
    tot = sum(energy.values()) or 1.0
    print("\nmontage (gated BS.1770, music on its bus, SFX centred on the SFX bus):")
    print(f"  music_tension {lm:.1f} LUFS, battle bed {ls:.1f} LUFS -> bed {ls - lm:+.1f} LU vs music "
          f"({ls - lm - MUSIC_PLAYER_TODAY_DB:+.1f} LU with today's double music attenuation in audio.gd)")
    print(f"  bed short-term 3 s: median {np.median(st):.1f}, p95 {np.percentile(st, 95):.1f}")
    print("  bed loudness share: " + ", ".join(f"{k_} {100 * v / tot:.0f}%" for k_, v in
                                                sorted(energy.items(), key=lambda kv: -kv[1])))
    print("  bed vs music per band: " + "  ".join(f"{a}-{b} Hz {band(spec_s, a, b) - band(spec_m, a, b):+.0f} dB"
                                                  for a, b in ((20, 200), (200, 1000), (1000, 2000), (2000, 5000),
                                                               (5000, 10000))))


def _write_stereo(path: str, y: np.ndarray) -> None:
    pcm = np.round(np.clip(y, -1.0, 1.0) * 32767.0).astype(np.int16)
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(pcm.tobytes())


# =========================================================================== main


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--out", default=os.path.join(os.getcwd(), "sfx_new"),
                    help="output folder (wav/ subfolder, report.csv, spectrograms.png)")
    ap.add_argument("--only", default="", help="comma-separated sound names")
    ap.add_argument("--no-sheet", action="store_true", help="skip the spectrogram contact sheet")
    ap.add_argument("--montage", default="", help="music WAV (decoded music_tension) for the 60 s fatigue montage")
    args = ap.parse_args()

    out_dir = os.path.abspath(args.out)
    wav_dir = os.path.join(out_dir, "wav")
    os.makedirs(wav_dir, exist_ok=True)
    only = {s.strip() for s in args.only.split(",") if s.strip()}
    if not only:
        for old in glob.glob(os.path.join(wav_dir, "*.wav")):
            os.remove(old)

    t0 = time.time()
    rows, sheet, lib, fails = [], [], {}, 0
    print(f"{'file':<24}{'tier':>5}{'L100':>7}{'TP':>7}{'dur':>6}{'tail':>6}{'>200':>6}{'>6k':>6}{'lap':>6}"
          f"{'shp':>6}{'GR':>5}  pitch / checks")
    for spec in SPECS:
        if only and spec.name not in only:
            continue
        for v in range(1, spec.variants + 1):
            rng = np.random.default_rng([SEED, zlib.crc32(spec.name.encode()), v])
            x, gr = master(spec.fn(rng, v), spec)
            pcm = to_pcm(x)
            y = pcm.astype(np.float64) / 32768.0
            fname = spec.name if spec.variants == 1 else f"{spec.name}_{v}"
            write_wav(os.path.join(wav_dir, fname + ".wav"), pcm)
            m = analyse(y)
            pitch = pitch_check(y)          # informational for all, enforced for tonal sounds
            bad = run_checks(spec, m, gr, pitch)
            fails += bool(bad)
            names = [fname] + ([spec.name] if spec.variants > 1 and v == 1 else [])
            if spec.variants > 1 and v == 1:
                shutil.copyfile(os.path.join(wav_dir, fname + ".wav"), os.path.join(wav_dir, spec.name + ".wav"))
            for nm in names:
                rows.append({
                    "name": nm, "duration_s": f"{m['duration_s']:.3f}", "peak_dbfs": f"{m['peak_dbfs']:.2f}",
                    "rms_db": f"{m['rms_db']:.2f}", "centroid_hz": f"{m['centroid_hz']:.0f}",
                    "true_peak_dbfs": f"{m['true_peak_dbfs']:.2f}", "l100": f"{m['l100']:.2f}",
                    "l400": f"{m['l400']:.2f}", "tier": spec.tier, "target_l100": spec.target,
                    "tail40_s": f"{m['tail40_s']:.3f}",
                    "tail_budget_s": "" if spec.tail is None else f"{spec.tail:.2f}",
                    "pct_above_200": f"{m['pct_above_200']:.1f}", "pct_below_150": f"{m['pct_below_150']:.1f}",
                    "pct_above_4k": f"{m['pct_above_4k']:.1f}", "pct_above_6k": f"{m['pct_above_6k']:.1f}",
                    "pct_2k_5k": f"{m['pct_2k_5k']:.1f}", "laptop_loss_db": f"{m['laptop_loss_db']:.1f}",
                    "sharpness_acum": f"{m['sharpness_acum']:.2f}",
                    "limiter_gr_db": f"{gr:.1f}", "pitch_peaks": " ".join(pitch[1]),
                    "checks": "ok" if not bad else "; ".join(bad),
                    "variant_of": spec.name if spec.variants > 1 else "",
                    "copy_of": f"{spec.name}_1" if nm == spec.name and spec.variants > 1 else "",
                    "description": spec.desc,
                })
            print(f"{fname:<24}{spec.tier:>5}{m['l100']:7.1f}{m['true_peak_dbfs']:7.1f}{m['duration_s']:6.2f}"
                  f"{m['tail40_s']:6.2f}{m['pct_above_200']:6.0f}{m['pct_above_6k']:6.1f}{-m['laptop_loss_db']:6.1f}"
                  f"{m['sharpness_acum']:6.2f}{gr:5.1f}  "
                  f"{' '.join(pitch[1])}{'  !! ' + '; '.join(bad) if bad else ''}")
            lib.setdefault(spec.name, []).append(y)
            if v == 1:
                sheet.append((spec, y, m, bad))

    if not only:
        with open(os.path.join(out_dir, "report.csv"), "w", newline="", encoding="utf-8") as fh:
            wr = csv.DictWriter(fh, fieldnames=list(rows[0].keys()))
            wr.writeheader()
            wr.writerows(rows)
        if not args.no_sheet:
            contact_sheet(sheet, os.path.join(out_dir, "spectrograms.png"))
        fails += pair_report(lib, out_dir)
    if args.montage:
        montage(args.montage, out_dir, lib)
    print(f"\n{len(rows)} files, {fails} failed checks (files + pairs), {time.time() - t0:.1f} s -> {out_dir}")
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
