"""Makes the music loops seamless: equal-power crossfade of the tail into the head.
Run after tools/gen_audio.py:  python tools/fix_loops.py"""
import wave, numpy as np, os, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
XF = 1.5  # seconds

def fix(path):
    w = wave.open(path); p = w.getparams(); n = w.getnframes()
    a = np.frombuffer(w.readframes(n), dtype=np.int16).astype(np.float32); w.close()
    a = a.reshape(-1, p.nchannels)
    k = int(XF * p.framerate)
    head, tail = a[:k], a[-k:]
    t = np.linspace(0.0, 1.0, k, dtype=np.float32)[:, None]
    blended = tail * np.cos(t * np.pi / 2) + head * np.sin(t * np.pi / 2)
    out = np.concatenate([blended, a[k:-k]])  # loop = crossfaded head + body; tail is consumed
    out = np.clip(out, -32768, 32767).astype(np.int16)
    w = wave.open(path, "wb"); w.setparams(p); w.writeframes(out.tobytes()); w.close()
    seam = abs(float(out[0, 0]) - float(out[-1, 0])) / 32768
    print(f"{os.path.basename(path)}: {len(out)/p.framerate:.2f}s seam={seam:.4f}")

for name in ("music_ambient.wav", "music_tension.wav", "music_boss.wav"):
    fix(os.path.join(ROOT, "assets", "audio", name))
