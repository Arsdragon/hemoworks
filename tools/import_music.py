"""Imports licensed music (CC0, see CREDITS.md) as seamless OGG loops.
Usage: python tools/import_music.py <folder with the downloaded originals>
Maps: cosmic_navigation_loop.flac -> music_ambient, pulse.ogg -> music_tension,
      urgent.ogg -> music_boss, title.ogg -> music_menu   (into assets/audio/*.ogg)"""
import os, sys, glob, subprocess, tempfile, wave
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FF = glob.glob(os.path.expandvars(r"%LOCALAPPDATA%\Microsoft\WinGet\Packages\Gyan.FFmpeg*\*\bin\ffmpeg.exe"))[0]
SRC = sys.argv[1]
MAP = {"cosmic_navigation_loop.flac": ("music_ambient", 0.0), "pulse.ogg": ("music_tension", 1.2),
       "urgent.ogg": ("music_boss", 1.2), "title.ogg": ("music_menu", 2.0)}

def run(a):
    subprocess.run([FF, "-y", "-loglevel", "error"] + a, check=True)

for src, (dst, xf) in MAP.items():
    tmp = tempfile.mktemp(suffix=".wav")
    run(["-i", os.path.join(SRC, src), "-ar", "44100", "-ac", "2", "-c:a", "pcm_s16le", tmp])
    w = wave.open(tmp); n = w.getnframes()
    a = np.frombuffer(w.readframes(n), dtype=np.int16).astype(np.float32).reshape(-1, 2); w.close()
    if xf > 0:  # equal-power crossfade of the tail into the head -> seamless loop
        k = int(xf * 44100)
        t = np.linspace(0, 1, k, dtype=np.float32)[:, None]
        head = a[-k:] * np.cos(t * np.pi / 2) + a[:k] * np.sin(t * np.pi / 2)
        a = np.concatenate([head, a[k:-k]])
    a = np.clip(a, -32768, 32767).astype(np.int16)
    w = wave.open(tmp, "wb"); w.setnchannels(2); w.setsampwidth(2); w.setframerate(44100); w.writeframes(a.tobytes()); w.close()
    out = os.path.join(ROOT, "assets", "audio", dst + ".ogg")
    run(["-i", tmp, "-c:a", "libvorbis", "-q:a", "4", out])
    os.remove(tmp)
    print(f"{src} -> {dst}.ogg  {len(a)/44100:.1f}s  {os.path.getsize(out)//1024} KB")
