#!/usr/bin/env python3
"""HEMOWORKS procedural audio generator.

Generates the original procedural sounds. The separate Sound recordings
listed in tools/sound/game.sha256 are preserved when refreshing this bank.

Output (mono, 16-bit PCM WAV):
    assets/audio/<name>.wav             44.1 kHz SFX
    assets/audio/music_ambient.wav      22.05 kHz, 64 s seamless loop
    assets/audio/music_tension.wav      22.05 kHz, 64 s seamless loop
    assets/audio/music_boss.wav         22.05 kHz, 64 s seamless loop

Deterministic: a fixed random seed makes every run byte-identical.

Usage:
    python tools/gen_audio.py
"""

from __future__ import annotations

import math
from pathlib import Path
import os
import wave

import numpy as np

SR_SFX = 44100
SR_MUSIC = 22050
SEED = 20261122
OUT_DIR = os.path.join(
    os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "assets", "audio"
)

SOUND_LIST = Path(__file__).with_name("sound") / "game.sha256"
KEEP = {line.split(maxsplit=1)[1] for line in SOUND_LIST.read_text(encoding="utf-8").splitlines() if line}
rng = np.random.default_rng(SEED)
# Extra sounds use their own generator: the original SFX and music must stay
# byte-identical for the fixed seed, so they never consume draws from `rng`.
rng_extra = np.random.default_rng(SEED + 1)

TAU = 2.0 * math.pi


# --------------------------------------------------------------------------- helpers


def _n(dur: float, sr: int) -> int:
    return max(1, int(round(dur * sr)))


def tline(dur: float, sr: int = SR_SFX) -> np.ndarray:
    return np.arange(_n(dur, sr), dtype=np.float64) / float(sr)


def silence(dur: float, sr: int = SR_SFX) -> np.ndarray:
    return np.zeros(_n(dur, sr), dtype=np.float64)


def tone(
    freq: float,
    dur: float,
    decay: float = 6.0,
    sr: int = SR_SFX,
    kind: str = "sine",
    phase: float = 0.0,
) -> np.ndarray:
    """Single tone with an exponential decay envelope."""
    t = tline(dur, sr)
    if kind == "tri":
        y = 2.0 * np.abs(2.0 * ((freq * t + phase / TAU) % 1.0) - 1.0) - 1.0
    else:
        y = np.sin(TAU * freq * t + phase)
    if decay > 0.0:
        y *= np.exp(-t * decay)
    return y


def sweep(
    f0: float,
    f1: float,
    dur: float,
    decay: float = 0.0,
    sr: int = SR_SFX,
    curve: float = 1.0,
) -> np.ndarray:
    """Glide from f0 to f1 (phase-continuous) with an optional decay."""
    t = tline(dur, sr)
    frac = np.clip(t / max(dur, 1e-6), 0.0, 1.0)
    freq = f0 + (f1 - f0) * (frac**curve)
    phase = TAU * np.cumsum(freq) / float(sr)
    y = np.sin(phase)
    if decay > 0.0:
        y *= np.exp(-t * decay)
    return y


def band_noise(
    dur: float,
    lo: float,
    hi: float,
    sr: int = SR_SFX,
    decay: float = 0.0,
    rng_src=None,
) -> np.ndarray:
    """White noise band-limited with an FFT mask (soft, no per-sample loop).

    `rng_src` lets newer sounds draw from an isolated generator so the legacy
    sounds and music keep their exact seeded output.
    """
    source = rng if rng_src is None else rng_src
    n = _n(dur, sr)
    x = source.standard_normal(n)
    spec = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(n, 1.0 / float(sr))
    lo = max(float(lo), 20.0)
    hi = min(float(hi), sr * 0.45)
    mask = np.zeros_like(freqs)
    mask[(freqs >= lo) & (freqs <= hi)] = 1.0
    y = np.fft.irfft(spec * mask, n)
    if decay > 0.0:
        y *= np.exp(-tline(dur, sr) * decay)
    return y


def mix_at(dst: np.ndarray, src: np.ndarray, at: float, sr: int = SR_SFX) -> None:
    """Add src into dst at `at` seconds (clipped to the buffer)."""
    i = int(round(at * sr))
    if i >= len(dst):
        return
    if i < 0:
        src = src[-i:]
        i = 0
    j = min(len(dst), i + len(src))
    dst[i:j] += src[: j - i]


def fade_edges(x: np.ndarray, ms: float = 3.0, sr: int = SR_SFX) -> np.ndarray:
    """Tiny fade in/out so playback never clicks."""
    n = _n(ms / 1000.0, sr)
    n = min(n, len(x) // 2)
    if n <= 0:
        return x
    x[:n] *= np.linspace(0.0, 1.0, n)
    x[-n:] *= np.linspace(1.0, 0.0, n)
    return x


def normalize(x: np.ndarray, peak_db: float) -> np.ndarray:
    peak = float(np.max(np.abs(x)))
    if peak <= 1e-9:
        return x
    return x * (10.0 ** (peak_db / 20.0) / peak)


def write_wav(name: str, x: np.ndarray, sr: int, peak_db: float) -> None:
    # Keep drawing the legacy samples in the original order so later sounds
    # retain exactly the same random sequence. Only skip the disk write.
    if name + ".wav" in KEEP:
        return
    x = normalize(np.asarray(x, dtype=np.float64), peak_db)
    x = fade_edges(x, 4.0 if sr == SR_SFX else 0.0, sr)
    pcm = np.clip(x, -1.0, 1.0)
    pcm = np.round(pcm * 32767.0).astype(np.int16)
    path = os.path.join(OUT_DIR, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sr)
        w.writeframes(pcm.tobytes())
    print(f"  {name:<16} {sr:>5} Hz  {len(x) / sr:6.2f} s  {os.path.getsize(path) / 1024:7.1f} KiB")


# --------------------------------------------------------------------------- SFX


def sfx_place() -> np.ndarray:
    out = silence(0.30)
    mix_at(out, sweep(320.0, 88.0, 0.24, decay=13.0, curve=2.4), 0.0)
    mix_at(out, tone(620.0, 0.06, decay=45.0) * 0.22, 0.01)
    mix_at(out, band_noise(0.08, 250.0, 1400.0, decay=40.0) * 0.16, 0.0)
    return out


def sfx_remove() -> np.ndarray:
    out = silence(0.26)
    mix_at(out, sweep(95.0, 330.0, 0.20, decay=16.0, curve=0.6), 0.0)
    mix_at(out, tone(480.0, 0.05, decay=50.0) * 0.18, 0.16)
    mix_at(out, band_noise(0.06, 300.0, 1600.0, decay=45.0) * 0.12, 0.15)
    return out


def sfx_error() -> np.ndarray:
    out = silence(0.42)
    for at, freq in ((0.0, 146.8), (0.13, 110.0)):
        blip = tone(freq, 0.15, decay=14.0) + tone(freq * 2.0, 0.15, decay=20.0) * 0.25
        mix_at(out, blip * 0.8, at)
    return out


def sfx_valve() -> np.ndarray:
    out = silence(0.32)
    mix_at(out, band_noise(0.02, 900.0, 4000.0, decay=120.0) * 0.8, 0.0)
    mix_at(out, tone(180.0, 0.05, decay=60.0) * 0.18, 0.0)
    mix_at(out, band_noise(0.28, 1200.0, 6500.0, decay=9.0) * 0.30, 0.006)
    return out


def sfx_click() -> np.ndarray:
    out = silence(0.04)
    mix_at(out, tone(1900.0, 0.02, decay=120.0) * 0.7, 0.0)
    mix_at(out, band_noise(0.008, 1500.0, 5000.0, decay=200.0) * 0.4, 0.0)
    return out


def sfx_hover() -> np.ndarray:
    out = silence(0.03)
    mix_at(out, tone(2800.0, 0.012, decay=200.0) * 0.6, 0.0)
    mix_at(out, band_noise(0.006, 2000.0, 6000.0, decay=250.0) * 0.2, 0.0)
    return out


def sfx_wave_start() -> np.ndarray:
    dur = 2.6
    out = silence(dur)
    t = tline(dur)
    swell = np.clip(t / 0.7, 0.0, 1.0) ** 1.6 * np.clip((dur - t) / 1.1, 0.0, 1.0)
    horn = (
        np.sin(TAU * 55.0 * t + 0.4 * np.sin(TAU * 0.7 * t))
        + 0.5 * np.sin(TAU * 82.5 * t)
        + 0.22 * np.sin(TAU * 110.0 * t)
    )
    out += horn * swell * 0.5
    for at, freq, amp in ((0.25, 58.0, 1.0), (0.42, 48.0, 0.6), (1.35, 58.0, 0.8), (1.52, 48.0, 0.5)):
        mix_at(out, tone(freq, 0.22, decay=20.0) * amp * 0.45, at)
    out += band_noise(dur, 200.0, 1200.0) * swell * 0.05
    return out


def sfx_enemy_die() -> np.ndarray:
    out = silence(0.8)
    partials = ((1568.0, 7.0, 0.50), (2093.0, 9.0, 0.40), (2637.0, 11.0, 0.30), (3136.0, 14.0, 0.20), (3951.0, 17.0, 0.12))
    for freq, decay, amp in partials:
        detune = 1.0 + float(rng.uniform(-0.01, 0.01))
        mix_at(out, tone(freq * detune, 0.7, decay=decay) * amp, float(rng.uniform(0.0, 0.05)))
    mix_at(out, band_noise(0.25, 2000.0, 8000.0, decay=16.0) * 0.10, 0.0)
    return out


def sfx_enemy_hit() -> np.ndarray:
    out = silence(0.10)
    mix_at(out, tone(2400.0, 0.06, decay=60.0), 0.0)
    mix_at(out, tone(3600.0, 0.05, decay=70.0) * 0.5, 0.0)
    return out


def sfx_organ_lost() -> np.ndarray:
    dur = 1.0
    out = silence(dur)
    mix_at(out, sweep(392.0, 196.0, 0.9, decay=3.2, curve=1.4), 0.0)
    mix_at(out, tone(311.1, 0.8, decay=4.5) * 0.30, 0.06)
    mix_at(out, tone(155.6, 0.9, decay=3.0) * 0.30, 0.10)
    return out


def sfx_shot() -> np.ndarray:
    out = silence(0.16)
    mix_at(out, sweep(760.0, 180.0, 0.11, decay=20.0, curve=1.6), 0.0)
    mix_at(out, band_noise(0.05, 600.0, 3000.0, decay=55.0) * 0.12, 0.0)
    return out


def sfx_burst() -> np.ndarray:
    dur = 0.45
    t = tline(dur)
    env = np.sin(np.pi * np.clip(t / dur, 0.0, 1.0)) ** 1.5
    out = band_noise(dur, 180.0, 1800.0) * env * 0.7
    out += sweep(120.0, 60.0, dur, curve=0.5) * env * 0.30
    return out


def sfx_rupture() -> np.ndarray:
    dur = 0.5
    out = silence(dur)
    mix_at(out, sweep(140.0, 45.0, 0.16, decay=18.0, curve=1.5), 0.0)
    mix_at(out, tone(90.0, 0.10, decay=30.0) * 0.35, 0.0)
    mix_at(out, band_noise(0.40, 400.0, 5000.0, decay=8.0) * 0.45, 0.01)
    return out


def sfx_pathogen_kill() -> np.ndarray:
    out = silence(0.5)
    for i, freq in enumerate((1318.5, 1568.0, 1975.5, 2637.0)):
        mix_at(out, tone(freq, 0.30, decay=16.0 + i * 3.0) * 0.32, 0.03 * i + float(rng.uniform(0.0, 0.02)))
    mix_at(out, band_noise(0.12, 3000.0, 9000.0, decay=30.0) * 0.08, 0.0)
    return out


def sfx_notify_bad() -> np.ndarray:
    out = silence(0.42)
    for at, freq in ((0.0, 349.23), (0.16, 261.63)):
        blip = tone(freq, 0.18, decay=8.0) + tone(freq * 2.0, 0.18, decay=12.0) * 0.22
        mix_at(out, blip * 0.75, at)
    return out


def sfx_notify_good() -> np.ndarray:
    out = silence(0.75)
    for at, freq, amp in ((0.0, 659.25, 0.5), (0.10, 987.77, 0.35), (0.20, 1318.5, 0.25)):
        mix_at(out, tone(freq, 0.65, decay=5.0) * amp, at)
    mix_at(out, band_noise(0.20, 4000.0, 10000.0, decay=25.0) * 0.05, 0.0)
    return out


def sfx_victory() -> np.ndarray:
    dur = 3.0
    out = silence(dur)
    for at, freq in ((0.0, 261.63), (0.22, 329.63), (0.44, 392.0), (0.66, 523.25)):
        mix_at(out, tone(freq, 1.3, decay=2.6) * 0.45, at)
        mix_at(out, tone(freq * 2.0, 0.9, decay=3.2) * 0.10, at)
    t = tline(dur)
    swell = np.clip(t / 0.5, 0.0, 1.0) * np.clip((dur - t) / 0.8, 0.0, 1.0)
    for freq, amp in ((261.63, 0.22), (329.63, 0.18), (392.0, 0.15), (523.25, 0.10), (659.25, 0.06)):
        out += np.sin(TAU * freq * t) * amp * swell * 0.6
    out += band_noise(dur, 2500.0, 8000.0) * swell * 0.018
    return out


def sfx_defeat() -> np.ndarray:
    dur = 3.0
    out = silence(dur)
    mix_at(out, sweep(293.66, 110.0, 2.6, decay=1.2, curve=1.3), 0.0)
    t = tline(dur)
    swell = np.clip(t / 0.4, 0.0, 1.0) * np.clip((dur - t) / 1.0, 0.0, 1.0)
    for freq, amp in ((220.0, 0.20), (261.63, 0.15), (329.63, 0.10), (55.0, 0.25)):
        out += np.sin(TAU * freq * t) * amp * swell * 0.6
    out += band_noise(dur, 300.0, 1200.0) * swell * 0.02
    return out


def sfx_heartbeat() -> np.ndarray:
    out = silence(0.5)
    for at, freq, amp, decay in ((0.0, 62.0, 1.0, 18.0), (0.13, 48.0, 0.65, 22.0)):
        mix_at(out, tone(freq, 0.22, decay=decay) * amp, at)
        mix_at(out, tone(freq * 2.0, 0.12, decay=decay * 1.5) * amp * 0.25, at)
    return out


# ------------------------------------------------------------------ extra SFX
# (all draw from rng_extra so the sounds above and the music stay identical)


def sfx_boss_roar() -> np.ndarray:
    """Low crystalline groan: detuned sub-drones under trembling glass partials."""
    dur = 1.6
    t = tline(dur)
    env = np.clip(t / 0.22, 0.0, 1.0) ** 1.2 * np.clip((dur - t) / 0.6, 0.0, 1.0) ** 1.5
    out = np.zeros_like(t)
    for f, a in ((46.0, 1.0), (69.0, 0.55), (92.0, 0.32), (138.0, 0.16)):
        vib = 1.0 + 0.010 * np.sin(TAU * 5.3 * t + f * 0.017)
        out += a * np.sin(TAU * np.cumsum(f * vib) / float(SR_SFX))
    for f, a in ((311.0, 0.22), (466.0, 0.15), (623.0, 0.10), (932.0, 0.06)):
        trem = 0.60 + 0.40 * np.sin(TAU * 3.7 * t + f * 0.011)
        out += a * trem * np.sin(TAU * f * t + 0.7)
    out *= env
    out += band_noise(dur, 90.0, 700.0, decay=3.2, rng_src=rng_extra) * env * 0.16
    return out


def sfx_achievement() -> np.ndarray:
    """Sparkly major chime: a bright C-major arpeggio with a ringing triad tail."""
    dur = 1.2
    out = silence(dur)
    for at, f in ((0.0, 523.25), (0.12, 659.25), (0.24, 783.99), (0.36, 1046.5)):
        mix_at(out, tone(f, 0.9, decay=3.6) * 0.42, at)
        mix_at(out, tone(f * 2.0, 0.5, decay=5.5) * 0.12, at)
    t = tline(dur)
    swell = np.clip(t / 0.15, 0.0, 1.0) * np.clip((dur - t) / 0.5, 0.0, 1.0)
    for f in (523.25, 659.25, 783.99, 1046.5):
        out += np.sin(TAU * f * t + 0.3) * 0.08 * swell
    out += band_noise(dur, 4000.0, 11000.0, decay=1.5, rng_src=rng_extra) * swell * 0.03
    return out


def sfx_panel_open() -> np.ndarray:
    """Soft airy whoosh up: low breath recedes as a bright air band blooms."""
    dur = 0.2
    t = tline(dur)
    env = np.sin(np.pi * np.clip(t / dur, 0.0, 1.0)) ** 1.3
    lo = band_noise(dur, 400.0, 1600.0, rng_src=rng_extra) * np.clip(1.0 - t / dur, 0.0, 1.0)
    hi = band_noise(dur, 1500.0, 6000.0, rng_src=rng_extra) * np.clip(t / dur, 0.0, 1.0)
    return (lo * 0.45 + hi * 0.55) * env * 0.9 + sweep(380.0, 1200.0, dur, curve=1.5) * env * 0.12


def sfx_panel_close() -> np.ndarray:
    """Whoosh down: the bright air band folds back into a low breath."""
    dur = 0.2
    t = tline(dur)
    env = np.sin(np.pi * np.clip(t / dur, 0.0, 1.0)) ** 1.3
    hi = band_noise(dur, 1500.0, 6000.0, rng_src=rng_extra) * np.clip(1.0 - t / dur, 0.0, 1.0)
    lo = band_noise(dur, 400.0, 1600.0, rng_src=rng_extra) * np.clip(t / dur, 0.0, 1.0)
    return (hi * 0.55 + lo * 0.45) * env * 0.9 + sweep(1200.0, 380.0, dur, curve=1.5) * env * 0.12


def sfx_wall_hit() -> np.ndarray:
    """Soft muffled thud: a short low knock with no sharp transient."""
    dur = 0.15
    out = silence(dur)
    # Start a few ms in so the encoder's 4 ms fade does not shave the peak.
    mix_at(out, sweep(150.0, 58.0, 0.12, decay=28.0, curve=1.6), 0.006)
    mix_at(out, tone(78.0, 0.08, decay=40.0) * 0.4, 0.006)
    mix_at(out, band_noise(0.09, 120.0, 700.0, decay=32.0, rng_src=rng_extra) * 0.35, 0.006)
    return out


SFX = [
    ("place", sfx_place, -3.0),
    ("remove", sfx_remove, -3.0),
    ("error", sfx_error, -5.0),
    ("valve", sfx_valve, -4.0),
    ("click", sfx_click, -14.0),
    ("hover", sfx_hover, -20.0),
    ("wave_start", sfx_wave_start, -3.0),
    ("enemy_die", sfx_enemy_die, -4.0),
    ("enemy_hit", sfx_enemy_hit, -10.0),
    ("organ_lost", sfx_organ_lost, -4.0),
    ("shot", sfx_shot, -6.0),
    ("burst", sfx_burst, -6.0),
    ("rupture", sfx_rupture, -4.0),
    ("pathogen_kill", sfx_pathogen_kill, -5.0),
    ("notify_bad", sfx_notify_bad, -5.0),
    ("notify_good", sfx_notify_good, -4.0),
    ("victory", sfx_victory, -3.0),
    ("defeat", sfx_defeat, -3.0),
    ("heartbeat", sfx_heartbeat, -8.0),
    ("boss_roar", sfx_boss_roar, -3.0),
    ("achievement", sfx_achievement, -3.0),
    ("panel_open", sfx_panel_open, -3.0),
    ("panel_close", sfx_panel_close, -3.0),
    ("wall_hit", sfx_wall_hit, -3.0),
]


# --------------------------------------------------------------------------- music

MUSIC_DUR = 64.0
MUSIC_FADE = 2.0


def _loopify(x: np.ndarray, n: int, fade_n: int) -> np.ndarray:
    """Blend the rendered tail into the head so the loop point is click-free."""
    y = x[:n].copy()
    if fade_n <= 0 or n + fade_n > len(x):
        return y
    w = np.linspace(0.0, 1.0, fade_n, dtype=np.float64)
    y[:fade_n] = x[:fade_n] * w + x[n : n + fade_n] * (1.0 - w)
    return y


def _add_bell(out: np.ndarray, sr: int, at: float, freq: float, amp: float, decay: float) -> None:
    dur = 3.0
    t = tline(dur, sr)
    y = (
        np.sin(TAU * freq * t)
        + 0.32 * np.sin(TAU * freq * 2.01 * t)
        + 0.12 * np.sin(TAU * freq * 3.99 * t)
    ) * np.exp(-t * decay)
    mix_at(out, y * amp, at, sr)


def _add_bubble(out: np.ndarray, sr: int, at: float, freq: float, amp: float) -> None:
    dur = 0.09
    t = tline(dur, sr)
    f = freq * (1.0 + 0.8 * t / dur)
    phase = TAU * np.cumsum(f) / float(sr)
    y = np.sin(phase) * np.exp(-t * 30.0)
    mix_at(out, y * amp, at, sr)


def make_ambient() -> np.ndarray:
    sr = SR_MUSIC
    n = _n(MUSIC_DUR + MUSIC_FADE, sr)
    t = np.arange(n, dtype=np.float64) / float(sr)

    # Slow breathing pad: A minor add9, detuned sines, LFO periods divide 64 s.
    pad = np.zeros(n)
    chord = (
        (55.0, 0.30),
        (110.0, 0.26),
        (164.81, 0.18),
        (220.0, 0.15),
        (261.63, 0.10),
        (329.63, 0.07),
    )
    for k, (freq, amp) in enumerate(chord):
        period = 16.0 if k % 2 == 0 else 32.0
        lfo = 0.5 + 0.5 * np.sin(TAU * t / period + k * 1.7)
        for detune in (-0.0018, 0.0, 0.0018):
            pad += amp * (0.65 + 0.35 * lfo) * np.sin(
                TAU * freq * (1.0 + detune) * t + float(rng.uniform(0.0, TAU))
            )
    pad *= 0.75 + 0.25 * (0.5 + 0.5 * np.sin(TAU * t / 32.0))

    bells = np.zeros(n)
    pentatonic = (440.0, 523.25, 587.33, 659.25, 783.99, 880.0)
    for at in np.sort(rng.uniform(1.0, MUSIC_DUR - 3.5, 20)):
        freq = float(pentatonic[int(rng.integers(0, len(pentatonic)))])
        _add_bell(bells, sr, float(at), freq, float(rng.uniform(0.08, 0.16)), float(rng.uniform(1.6, 2.8)))

    bubbles = np.zeros(n)
    for at in np.sort(rng.uniform(0.0, MUSIC_DUR - 0.3, 36)):
        _add_bubble(bubbles, sr, float(at), float(rng.uniform(350.0, 900.0)), float(rng.uniform(0.012, 0.028)))

    shimmer = band_noise(MUSIC_DUR + MUSIC_FADE, 3000.0, 9000.0, sr) * (
        0.006 + 0.006 * (0.5 + 0.5 * np.sin(TAU * t / 16.0))
    )

    mix = pad * 0.55 + bells + bubbles + shimmer
    return _loopify(mix, _n(MUSIC_DUR, sr), _n(MUSIC_FADE, sr))


def make_tension() -> np.ndarray:
    sr = SR_MUSIC
    n = _n(MUSIC_DUR + MUSIC_FADE, sr)
    t = np.arange(n, dtype=np.float64) / float(sr)

    pad = np.zeros(n)
    chord = (
        (55.0, 0.30),
        (82.41, 0.20),
        (110.0, 0.16),
        (116.54, 0.07),
        (130.81, 0.10),
    )
    for k, (freq, amp) in enumerate(chord):
        period = 8.0 if k % 2 == 0 else 16.0
        lfo = 0.5 + 0.5 * np.sin(TAU * t / period + k * 2.1)
        for detune in (-0.0022, 0.0, 0.0022):
            pad += amp * (0.55 + 0.45 * lfo) * np.sin(
                TAU * freq * (1.0 + detune) * t + float(rng.uniform(0.0, TAU))
            )
    pad *= 0.8 + 0.2 * (0.5 + 0.5 * np.sin(TAU * t / 32.0))

    # Low pulse at 80 bpm.
    pulse = np.zeros(n)
    period = 60.0 / 80.0
    at = 0.0
    while at < MUSIC_DUR:
        mix_at(pulse, sweep(48.0, 34.0, 0.30, decay=13.0, sr=sr, curve=1.4), at, sr)
        mix_at(pulse, band_noise(0.02, 400.0, 2500.0, sr=sr, decay=140.0) * 0.05, at, sr)
        at += period

    bells = np.zeros(n)
    low_pentatonic = (220.0, 261.63, 293.66, 329.63)
    for when in np.sort(rng.uniform(2.0, MUSIC_DUR - 3.5, 10)):
        freq = float(low_pentatonic[int(rng.integers(0, len(low_pentatonic)))])
        _add_bell(bells, sr, float(when), freq, float(rng.uniform(0.05, 0.09)), float(rng.uniform(2.0, 3.2)))

    shimmer = band_noise(MUSIC_DUR + MUSIC_FADE, 1500.0, 6000.0, sr) * (
        0.004 + 0.003 * (0.5 + 0.5 * np.sin(TAU * t / 16.0))
    )

    mix = pad * 0.5 + pulse * 0.30 + bells + shimmer
    return _loopify(mix, _n(MUSIC_DUR, sr), _n(MUSIC_FADE, sr))


def make_boss() -> np.ndarray:
    """64 s A-minor boss loop: urgent ~110 bpm pulse, swelling drones, bells.

    Each 16 s phrase opens on a dissonant tritone and resolves to the tonic,
    so the motif keeps pressing forward without turning harsh.
    """
    sr = SR_MUSIC
    n = _n(MUSIC_DUR + MUSIC_FADE, sr)
    t = np.arange(n, dtype=np.float64) / float(sr)

    # Low swelling drones. LFO periods divide 64 s so the seam stays smooth.
    pad = np.zeros(n)
    chord = (
        (55.0, 0.32),     # A1
        (82.41, 0.22),    # E2
        (110.0, 0.20),    # A2
        (130.81, 0.11),   # C3
        (164.81, 0.08),   # E3
    )
    for k, (freq, amp) in enumerate(chord):
        period = 8.0 if k % 2 == 0 else 16.0
        lfo = 0.5 + 0.5 * np.sin(TAU * t / period + k * 1.3)
        for detune in (-0.0020, 0.0, 0.0020):
            pad += amp * (0.55 + 0.45 * lfo) * np.sin(
                TAU * freq * (1.0 + detune) * t + float(rng_extra.uniform(0.0, TAU))
            )
    # Uneasy Bb shadow: strongest at the start of each phrase, gone by the resolution.
    phrase = (t % 16.0) / 16.0
    unease = np.clip(1.0 - phrase / 0.55, 0.0, 1.0)
    for freq, amp in ((58.27, 0.16), (116.54, 0.08), (233.08, 0.035)):
        pad += amp * unease * np.sin(TAU * freq * t + 0.9)
    pad *= 0.85 + 0.15 * (0.5 + 0.5 * np.sin(TAU * t / 32.0))

    # Deep lub-dub heartbeat: 118 beats in 64 s (~110 bpm), accented every 4.
    pulse = np.zeros(n)
    beat = MUSIC_DUR / 118.0
    k = 0
    while k * beat < MUSIC_DUR + MUSIC_FADE:
        at = k * beat
        accent = 1.15 if k % 4 == 0 else 0.8
        mix_at(pulse, sweep(42.0, 30.0, 0.26, decay=15.0, sr=sr, curve=1.5) * accent, at, sr)
        mix_at(pulse, sweep(34.0, 26.0, 0.20, decay=18.0, sr=sr, curve=1.5) * accent * 0.55, at + 0.14, sr)
        mix_at(pulse, band_noise(0.02, 300.0, 1600.0, sr=sr, decay=160.0, rng_src=rng_extra) * 0.05, at, sr)
        k += 1

    # Dissonant bells open each phrase; an A-minor arpeggio resolves it.
    bells = np.zeros(n)
    dissonant = ((466.16, 659.25), (554.37, 783.99), (415.30, 622.25))
    resolved = (440.0, 523.25, 659.25, 880.0)
    for phrase_i in range(4):
        base = phrase_i * 16.0
        for j, (f1, f2) in enumerate(dissonant):
            when = base + j * 1.5
            _add_bell(bells, sr, when, f1, 0.085, 2.4)
            _add_bell(bells, sr, when + 0.06, f2, 0.055, 2.8)
        for j, freq in enumerate(resolved):
            _add_bell(bells, sr, base + 8.0 + j * 1.2, freq, 0.10 - j * 0.014, 1.9)

    shimmer = band_noise(MUSIC_DUR + MUSIC_FADE, 1200.0, 5200.0, sr, rng_src=rng_extra) * (
        0.004 + 0.003 * (0.5 + 0.5 * np.sin(TAU * t / 16.0))
    )

    mix = pad * 0.55 + pulse * 0.34 + bells + shimmer
    return _loopify(mix, _n(MUSIC_DUR, sr), _n(MUSIC_FADE, sr))


# --------------------------------------------------------------------------- main


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    print(f"Generating audio into {OUT_DIR}")
    print("SFX:")
    for name, fn, peak_db in SFX:
        write_wav(name, fn(), SR_SFX, peak_db)
    print("Music:")
    write_wav("music_ambient", make_ambient(), SR_MUSIC, -6.0)
    write_wav("music_tension", make_tension(), SR_MUSIC, -6.0)
    write_wav("music_boss", make_boss(), SR_MUSIC, -6.0)
    print("Done.")


if __name__ == "__main__":
    main()
