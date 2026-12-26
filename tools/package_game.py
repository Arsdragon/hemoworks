"""Pack previously exported desktop and web builds without copying a developer profile."""
from pathlib import Path
from tempfile import TemporaryDirectory
import argparse
import os
import subprocess
import zipfile

ROOT = Path(__file__).resolve().parents[1]
TARGETS = {
    "windows": ("Windows", ["HEMOWORKS.exe"], "Запустите HEMOWORKS.exe. Установка не требуется.",
                "Run HEMOWORKS.exe. No installation is required."),
    "linux": ("Linux", ["HEMOWORKS.x86_64"], "Запустите ./HEMOWORKS.x86_64. При необходимости дайте файлу право на запуск командой chmod +x HEMOWORKS.x86_64.",
              "Run ./HEMOWORKS.x86_64. If needed, use chmod +x HEMOWORKS.x86_64."),
    "web": ("Web", ["index.html", "index.js", "index.pck", "index.wasm", "index.png",
            "index.icon.png", "index.apple-touch-icon.png", "index.audio.worklet.js", "index.audio.position.worklet.js"],
            "Откройте терминал в этой папке и запустите локальный сервер Python 3.\npython -m http.server 8080 --bind 127.0.0.1\nОткройте http://127.0.0.1:8080/ в браузере с WebGL 2.0. В Linux или macOS команда может называться python3.",
            "Serve this directory over HTTP. With Python 3 run\npython -m http.server 8080 --bind 127.0.0.1\nOpen http://127.0.0.1:8080/ in a WebGL 2 browser. On Linux or macOS use python3 if needed."),
}
NOTICE_FILES = ["CREDITS.md", "assets/fonts/Onest-OFL.txt", "licenses/music_cc0.txt"]


def pack(name, folder, dest, engine_notice):
    platform, files, rus, eng = TARGETS[name]
    root = "HEMOWORKS-" + platform
    summary = f"""HEMOWORKS   /   {platform}   /   Godot 4.7.2
Arsdrako   ·   Внутри Носителя

Распакуйте архив целиком.
{rus}

Начните с обучения. В кампании можно выбрать сложность.
F1 открывает управление. Пробел ставит игру на паузу. Esc открывает меню.
Энциклопедия содержит иллюстрированный атлас. Нажмите на рисунок для увеличения.
Язык можно сменить в настройках.

Extract the entire archive.
{eng}

Start with the tutorial. Select a difficulty on the campaign map.
F1 shows controls. Space pauses the simulation. Esc opens the menu.
Open the illustrated atlas in the codex and select a picture to enlarge it.
Choose English or Russian in Settings.

https://github.com/Arsdragon/hemoworks
"""
    for file in files:
        path = folder / file
        if not path.is_file() or not path.stat().st_size or path.is_symlink():
            raise ValueError(f"Missing or invalid export file {path}")
    target = dest / (root + ".zip")
    temporary = target.with_suffix(".zip.part")
    with zipfile.ZipFile(temporary, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        for file in files:
            info = zipfile.ZipInfo.from_file(folder / file, f"{root}/{file}")
            info.create_system = 3
            info.external_attr = (0o100755 if name == "linux" else 0o100644) << 16
            info.compress_type = zipfile.ZIP_DEFLATED
            with (folder / file).open("rb") as src, z.open(info, "w") as dst:
                for part in iter(lambda: src.read(1 << 20), b""):
                    dst.write(part)
        for path in NOTICE_FILES:
            z.write(ROOT / path, f"{root}/{path}")
        z.write(engine_notice, f"{root}/licenses/Godot.txt")
        z.writestr(root + "/README.txt", summary.encode("utf-8-sig"))
    with zipfile.ZipFile(temporary) as z:
        broken = z.testzip()
        if broken:
            raise IOError(f"Corrupt ZIP member {broken}")
    temporary.replace(target)
    print(f"{target.name}   {target.stat().st_size:,} bytes", flush=True)


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("platforms", nargs="*", default=list(TARGETS))
    p.add_argument("--builds", type=Path, default=ROOT / "build")
    p.add_argument("--dest", type=Path, default=ROOT / "build" / "dist")
    p.add_argument("--godot", default=os.getenv("GODOT", "godot"))
    args = p.parse_args()
    if set(args.platforms) - set(TARGETS):
        p.error("Expected windows, linux or web.")
    args.dest.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory() as tmp:
        notice = Path(tmp) / "Godot.txt"
        # No project is loaded here, so generating legal notices never touches a save slot.
        subprocess.run([args.godot, "--headless", "--script", str(ROOT / "tools/export_notices.gd"),
                        "--", str(notice)], cwd=tmp, check=True)
        if "Permission is hereby granted" not in notice.read_text(encoding="utf-8"):
            raise RuntimeError("Could not collect engine notices")
        for platform in args.platforms:
            pack(platform, args.builds / platform, args.dest, notice)


if __name__ == "__main__":
    main()
