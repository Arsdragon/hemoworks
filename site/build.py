"""Build the static bilingual download site directly from release files."""
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile
import argparse
import gzip
import hashlib
import json
import shutil
import subprocess

import media
import pages
import model_pages

HERE = Path(__file__).resolve().parent
CHUNK = 7_500_000


def manifest(files):
    entries = {}
    for name in sorted(pages.files.values()):
        path = files / name
        if not path.is_file() or path.is_symlink() or path.stat().st_size == 0:
            raise ValueError(f"Missing or unsafe release artifact {name}")
        entries[name] = dict(size=path.stat().st_size, sha256=media.digest(path),
                             url=f"{pages.base}/releases/download/{pages.rev}/{name}")
    sums = "".join(f"{e['sha256']}  {name}\n" for name,e in entries.items())
    checksum_path = files/"SHA256SUMS.txt"
    if checksum_path.is_file():
        expected = {line.split()[1]:line.split()[0] for line in checksum_path.read_text(encoding="utf-8").splitlines() if line}
        if {k:v["sha256"] for k,v in entries.items()} != expected:
            raise ValueError("Release files differ from SHA256SUMS.txt")
    return entries,sums


def assemble_player(archive, play):
    chunks = play/"data"
    chunks.mkdir()
    table = {}
    with ZipFile(archive) as z:
        for file in ("index.js","index.audio.position.worklet.js","index.audio.worklet.js",
                     "index.icon.png","index.apple-touch-icon.png","CREDITS.md",
                     "licenses/Godot.txt","licenses/music_cc0.txt","assets/fonts/Onest-OFL.txt"):
            data = z.read("HEMOWORKS-Web/"+file)
            if file == "index.js":
                hook = b"return fetch(file).then(function (response)"
                if data.count(hook) != 1:
                    raise ValueError("The Godot loader changed. Review the preload hook.")
                data = data.replace(hook,b"return window.fetchHemoworksAsset(file).then(function (response)")
                # The site retries each individual part. Never repeat an entire
                # multi-part download after the failed part exhausted retries.
                retries = b"const DOWNLOAD_ATTEMPTS_MAX = 4;"
                if data.count(retries) != 1 or b"load_status.done = true; controller.error(err)" not in data:
                    raise ValueError("Repackage the Web build with tools/package_game.py")
                data = data.replace(retries, b"const DOWNLOAD_ATTEMPTS_MAX = 1;")
            (play/file).parent.mkdir(parents=True, exist_ok=True)
            (play/file).write_bytes(data)
        for ext in ("wasm","pck"):
            name = "index."+ext
            raw = z.read("HEMOWORKS-Web/"+name)
            compressed = gzip.compress(raw, compresslevel=8, mtime=0)
            parts, lengths = [], []
            for offset in range(0, len(compressed), CHUNK):
                blob = compressed[offset:offset+CHUNK]
                digest = hashlib.sha256(blob).hexdigest()[:16]
                part = f"{ext}-{len(parts)}-{digest}.bin"
                (chunks/part).write_bytes(blob)
                parts.append(part)
                lengths.append(len(blob))
            restored = gzip.decompress(b"".join((chunks/f).read_bytes() for f in parts))
            if raw != restored:
                raise ValueError("Invalid browser payload for "+name)
            table[name] = dict(parts=parts,lengths=lengths,size=len(raw),mime="application/wasm" if ext=="wasm" else "application/octet-stream")
            print(name,len(raw),"bytes verified",flush=True)
    (play/"data-map.js").write_text("const filesByName = " + json.dumps(table, indent=2) + ";\n", encoding="utf-8")
    index = play / "index.html"
    source = index.read_text(encoding="utf-8")
    for asset in ("player.css","data-map.js","index.js","player.js"):
        source = source.replace(f'"{asset}"',f'"{asset}?v={media.digest(play/asset)[:16]}"')
    index.write_text(source,encoding="utf-8")


def build(files, dest, cache):
    if dest.exists() and (not dest.is_dir() or dest.is_symlink() or any(dest.iterdir())):
        raise ValueError("Use an empty output directory")
    info, sums = manifest(files)
    shutil.copytree(HERE/"static", dest, dirs_exist_ok=True)
    (dest/"SHA256SUMS.txt").write_text(sums,encoding="utf-8",newline="\n")
    if cache:
        media.reuse(files,cache,dest)
    else:
        with TemporaryDirectory() as tmp:
            media.prepare(files,Path(tmp))
            media.reuse(files,Path(tmp),dest)
    assemble_player(files/"HEMOWORKS-Web.zip",dest/"play")
    model_pages.assets(dest)
    # Reuse the exact clip from the Blender pack. The full gallery stays
    # available as an image for browsers without accelerated graphics.
    with ZipFile(files/pages.files["models"]) as pack:
        clip = dest/"models/Living-Atlas.mp4"
        clip.write_bytes(pack.read("HEMOWORKS-Blender/Living-Atlas.mp4"))
        with TemporaryDirectory() as work:
            poster = Path(work)/"heart.png"
            subprocess.run(["ffmpeg","-v","error","-ss","0.5","-i",str(clip),
                            "-frames:v","1","-threads","1",str(poster)], check=True)
            media.convert(poster,dest/"img/living-atlas.webp",1280,92)
            full = Path(work)/"Atlas.png"
            full.write_bytes(pack.read("HEMOWORKS-Blender/Atlas.png"))
            media.convert(full,dest/"img/models.webp",3400,94)
    with ZipFile(files/pages.files["sound"]) as pack:
        for ext in ("mp3","wav"):
            name = "HEMOWORKS-Sound."+ext
            (dest/"models"/name).write_bytes(pack.read("HEMOWORKS-Sound/"+name))
    for en in (False,True):
        preview = "saves-en.webp" if en else "saves.webp"
        shutil.copyfile(HERE.parent/"docs"/"visual-remake"/preview, dest/"img"/preview)
        pages.page(dest,info,en)
        pages.gallery(dest,info,en)
        model_pages.page(dest,info,en)
    print(f"Generated {sum(f.is_file() for f in dest.rglob('*'))} static files in {dest}")


if __name__ == "__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--files",type=Path,required=True,help="Directory with all game, film, artwork and source files")
    parser.add_argument("--out",type=Path,required=True,help="Empty output directory")
    parser.add_argument("--cache",type=Path,help="Optional matching output of site/media.py")
    args=parser.parse_args()
    build(args.files.resolve(),args.out.resolve(),args.cache.resolve() if args.cache else None)
