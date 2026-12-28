"""Copy the in-game atlas and convert the two gameplay films for on-demand viewing."""
from hashlib import sha256
from pathlib import Path
import json
import shutil
import subprocess
from zipfile import ZipFile

PROJECT = Path(__file__).resolve().parents[1]
POSTERS = ("01-airlock", "09-tumor", "08-route", "12-forecast", "11-arrhythmia")


def digest(path):
    h = sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1048576), b""):
            h.update(block)
    return h.hexdigest()


def convert(source, target, width, quality):
    subprocess.run([
        "magick", "-limit", "thread", "1", source, "-resize", f"{width}x>",
        "-strip", "-quality", str(quality), target
    ], check=True)


def atlas(dest):
    out = dest / "art/plates"
    out.mkdir(exist_ok=True, parents=True)
    source = json.loads((PROJECT/"data/atlas.json").read_text(encoding="utf-8"))
    entries, seen = [], set()
    for chapter in source:
        for plate in chapter["plates"]:
            number = int(plate["id"])
            if number in seen or number < 1:
                raise ValueError("Invalid plate ID")
            seen.add(number)
            entries.append({"id":number, "ru":plate["name_ru"], "en":plate["name_en"],
                            "chapter_ru":chapter["name_ru"], "chapter_en":chapter["name_en"]})
            for kind in ("path", "mini"):
                path = (PROJECT / plate[kind].removeprefix("res://")).resolve()
                if PROJECT / "assets" not in path.parents or path.suffix not in (".webp", ".png"):
                    raise ValueError(f"Invalid resource on plate {number}")
                name = ("m" if kind == "mini" else "p") + f"{number:03}.webp"
                if path.suffix == ".webp":
                    shutil.copyfile(path, out/name)
                else:
                    convert(path, out/name, 1440, 88)
    if len(seen) != 236 or len(source) != 20:
        raise ValueError("Update the gallery counters to match the new catalogue")
    encoded = json.dumps(entries, ensure_ascii=False, separators=(",",":"))
    (dest/"art/catalogue.js").write_text("const plates = " + encoded + ";\n", encoding="utf-8")
    print(f"Atlas · {len(entries)} plates in {len(source)} chapters", flush=True)


def movie(src, output):
    # Preserve the game's existing mix. Source files stay available in Full HD.
    subprocess.run([
        "ffmpeg", "-nostdin", "-loglevel", "error", "-threads", "1", "-i", src, "-map", "0:v:0", "-map", "0:a:0",
        "-vf", "scale=1280:720:flags=lanczos", "-c:v", "libx264", "-threads", "2", "-preset", "veryfast",
        "-crf", "24", "-maxrate", "2800k", "-bufsize", "3200k", "-g", "60", "-pix_fmt", "yuv420p",
        "-c:a", "aac", "-b:a", "128k", "-movflags", "+faststart", "-map_metadata", "-1", "-n", output
    ],check=True)
    if output.stat().st_size > 20_000_000:
        raise ValueError(f"Large video for a static site: {output}")


def prepare(files, dest):
    dest.mkdir(exist_ok=True, parents=True)
    if any(dest.iterdir()):
        raise ValueError("Choose a new empty media directory")
    atlas(dest)
    with ZipFile(files/"HEMOWORKS-Steam-Prep.zip") as kit:
        for lang in ("ru","en"):
            target = dest / "img" / lang
            target.mkdir(parents=True)
            for key in POSTERS:
                raw = kit.read(f"HEMOWORKS-Steam-Prep/screenshots/{lang}/{key}.jpg")
                (target / (key+".jpg")).write_bytes(raw)
            film = files / ("HEMOWORKS-Gameplay-"+lang.upper()+".mp4")
            movie(film, dest/("game-"+lang+".mp4"))
            print(f"Playback preview · {lang.upper()}", flush=True)
    stamp = {f.name:digest(f) for f in (PROJECT/"data/atlas.json",files/"HEMOWORKS-Steam-Prep.zip",
             files/"HEMOWORKS-Gameplay-RU.mp4", files/"HEMOWORKS-Gameplay-EN.mp4")}
    (dest/".inputs").write_text(json.dumps(stamp), encoding="utf-8")


def reuse(files, cache, dest):
    inputs = json.loads((cache/".inputs").read_text(encoding="utf-8"))
    for name in ("atlas.json", "HEMOWORKS-Steam-Prep.zip", "HEMOWORKS-Gameplay-RU.mp4","HEMOWORKS-Gameplay-EN.mp4"):
        path = PROJECT / "data" / name if name == "atlas.json" else files / name
        if inputs[name] != digest(path):
            raise ValueError("Inputs changed. Use a fresh media cache.")
    for folder in ("art","img"):
        shutil.copytree(cache/folder, dest/folder, dirs_exist_ok=True)
    for lang in ("ru","en"):
        shutil.copyfile(cache/f"game-{lang}.mp4",dest/f"game-{lang}.mp4")


if __name__ == "__main__":
    import argparse
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--files", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    args = parser.parse_args()
    prepare(args.files, args.out)
