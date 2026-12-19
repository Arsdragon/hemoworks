"""Assembles the Steam trailer from recorded footage + branding with ffmpeg.
Inputs: build/trailer/showcase.avi (godot --write-movie, see debug_showcase.gd),
        assets/branding/{keyart_graded,logo}.png, assets/branding/steam/screenshots/05_evolution.png,
        assets/audio/music_ambient.ogg, music_tension.ogg (CC0, see CREDITS.md)
Run:    python tools/make_trailer.py [ru|en]   ->  build/trailer/hemoworks_trailer_<lang>.mp4"""
import os, subprocess, sys, glob

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
FF = glob.glob(os.path.expandvars(r"%LOCALAPPDATA%\Microsoft\WinGet\Packages\Gyan.FFmpeg*\*\bin\ffmpeg.exe"))[0]
OUT = os.path.join(ROOT, "build", "trailer")
LANG = sys.argv[1] if len(sys.argv) > 1 else "en"
FONT = "C\\:/Windows/Fonts/segoeuib.ttf"
FONT_L = "C\\:/Windows/Fonts/segoeui.ttf"
W, H, FPS = 1920, 1080, 30

T = {
    "en": ["Deep inside a living ark, an ancient infection wakes.", "You are its immune system.",
           "Grow vessels. Feed the organs.", "Your blood is their highway.", "Evolve with every wave.",
           "Wishlist on Steam"],
    "ru": ["В глубине живого Ковчега просыпается древняя инфекция.", "Ты — его иммунная система.",
           "Прокладывай сосуды. Корми органы.", "Твоя кровь — их шоссе.", "Эволюционируй с каждой волной.",
           "Добавь в желаемое в Steam"],
}[LANG]

def esc(t):
    return t.replace("\\", "\\\\").replace(":", "\\:").replace("'", "’").replace(",", "\\,")

def caption(text, y="h-170", size=54):
    return (f"drawtext=fontfile='{FONT}':text='{esc(text)}':fontsize={size}:fontcolor=white:"
            f"x=(w-text_w)/2:y={y}:box=1:boxcolor=0x1b1530@0.55:boxborderw=22:shadowcolor=0x000000@0.5:shadowx=2:shadowy=3")

def run(args):
    r = subprocess.run([FF, "-y", "-loglevel", "error"] + args, capture_output=True, text=True)
    if r.returncode != 0:
        print(r.stderr[-1500:]); sys.exit(1)

def seg_image(name, img, dur, vf_extra=""):
    path = os.path.join(OUT, name)
    frames = int(dur * FPS)
    vf = (f"scale={W*2}:{H*2},zoompan=z='min(zoom+0.0007,1.10)':x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)':d={frames}:s={W}x{H}:fps={FPS},"
          f"fade=in:0:12,fade=out:{frames-12}:12" + ("," + vf_extra if vf_extra else ""))
    run(["-loop", "1", "-i", img, "-vf", vf, "-t", str(dur), "-r", str(FPS), "-pix_fmt", "yuv420p", "-c:v", "libx264", "-crf", "18", path])
    return path

def seg_text(name, text, dur):
    path = os.path.join(OUT, name)
    frames = int(dur * FPS)
    vf = (f"drawtext=fontfile='{FONT}':text='{esc(text)}':fontsize=64:fontcolor=0xffd9e0:x=(w-text_w)/2:y=(h-text_h)/2,"
          f"fade=in:0:12,fade=out:{frames-12}:12")
    run(["-f", "lavfi", "-i", f"color=c=0x1b1530:s={W}x{H}:d={dur}:r={FPS}", "-vf", vf, "-pix_fmt", "yuv420p", "-c:v", "libx264", "-crf", "18", path])
    return path

def seg_clip(name, src, start, dur, text=None):
    path = os.path.join(OUT, name)
    frames = int(dur * FPS)
    vf = f"scale={W}:{H}:flags=lanczos,fade=in:0:10,fade=out:{frames-10}:10"
    if text:
        vf += "," + caption(text)
    run(["-ss", str(start), "-t", str(dur), "-i", src, "-vf", vf, "-r", str(FPS), "-an", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-crf", "18", path])
    return path

def end_card(name, dur):
    path = os.path.join(OUT, name)
    frames = int(dur * FPS)
    key = os.path.join(ROOT, "assets", "branding", "keyart_graded.png")
    logo = os.path.join(ROOT, "assets", "branding", "logo.png")
    fc = (f"[0:v]scale={W}:{H},eq=brightness=-0.12,boxblur=6[bg];[1:v]scale=1100:-1[lg];"
          f"[bg][lg]overlay=(W-w)/2:(H-h)/2-60,"
          f"drawtext=fontfile='{FONT_L}':text='{esc(T[5])}':fontsize=46:fontcolor=0x5ee6d0:x=(w-text_w)/2:y=h/2+170:box=1:boxcolor=0x1b1530@0.75:boxborderw=18,"
          f"fade=in:0:15,fade=out:{frames-20}:20[v]")
    run(["-loop", "1", "-t", str(dur), "-i", key, "-loop", "1", "-t", str(dur), "-i", logo, "-filter_complex", fc,
         "-map", "[v]", "-r", str(FPS), "-pix_fmt", "yuv420p", "-c:v", "libx264", "-crf", "18", path])
    return path

showcase = os.path.join(OUT, "showcase.avi")
parts = [
    seg_image("s1.mp4", os.path.join(ROOT, "assets", "branding", "keyart_graded.png"), 4.0, caption(T[0], "h-150", 50)),
    seg_text("s2.mp4", T[1], 2.8),
    seg_clip("s3.mp4", showcase, 0.5, 9.0, T[2]),
    seg_clip("s4.mp4", showcase, 9.5, 9.5),
    seg_clip("s5.mp4", showcase, 21.0, 10.0, T[3]),
    seg_image("s6.mp4", os.path.join(ROOT, "assets", "branding", "steam", "screenshots", "05_evolution.png"), 3.5, caption(T[4])),
    end_card("s7.mp4", 4.5),
]
lst = os.path.join(OUT, "list.txt")
with open(lst, "w", encoding="utf-8") as f:
    for p in parts:
        f.write(f"file '{p}'\n")
video = os.path.join(OUT, "video_only.mp4")
run(["-f", "concat", "-safe", "0", "-i", lst, "-c", "copy", video])
total = 4.0 + 2.8 + 9.0 + 9.5 + 10.0 + 3.5 + 4.5
amb = os.path.join(ROOT, "assets", "audio", "music_ambient.ogg")
ten = os.path.join(ROOT, "assets", "audio", "music_tension.ogg")
audio = os.path.join(OUT, "audio.wav")
run(["-i", amb, "-i", ten, "-filter_complex",
     f"[0:a]atrim=0:20,afade=t=in:d=1.5[a0];[1:a]atrim=0:{total-17}[a1];[a0][a1]acrossfade=d=3,afade=t=out:st={total-2.5}:d=2.5,aresample=44100[a]",
     "-map", "[a]", "-ac", "2", audio])
final = os.path.join(OUT, f"hemoworks_trailer_{LANG}.mp4")
run(["-i", video, "-i", audio, "-c:v", "copy", "-c:a", "aac", "-b:a", "192k", "-shortest", "-movflags", "+faststart", final])
print("trailer:", final, f"{total:.1f}s")
