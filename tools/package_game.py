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
    "arm64": ("Linux-ARM64", ["HEMOWORKS.arm64"], "Для Linux на ARM64. Запустите ./HEMOWORKS.arm64. При необходимости выполните chmod +x HEMOWORKS.arm64.",
              "For ARM64 Linux, run ./HEMOWORKS.arm64. If needed, use chmod +x HEMOWORKS.arm64."),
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

В обучении F2 открывает памятку, в бою — прогноз волн.
На карте кампании нажмите M, чтобы изучить отсек и потренироваться.
Попробуйте «Новая игра → Чашка Петри → Два крыла → Начать практику».
Нажмите T, выберите «Кровоток» и нажмите G для расчёта пути к стволовой клетке.
V и R меняют тип сосуда. Enter строит ветвь. Ctrl+Z отменяет её в течение 15 секунд игры.
На карте Tab меняет режим, 1–4 переносят камеру к цели, H возвращает к сердцу.
Сохраните практику вручную в меню паузы. Выберите то же поле и нажмите «Продолжить».
F1 открывает управление. Пробел ставит игру на паузу. Esc открывает меню.
На сенсорном экране выберите «Постройки» и проведите сосуд пальцем. Двумя пальцами двигайте и масштабируйте карту. В меню паузы есть инструкция по жестам.
Откройте «Энциклопедия → Атлас». Ctrl+F ищет среди 236 рисунков по названию или номеру.
Язык можно сменить в настройках.

Extract the entire archive.
{eng}

F2 opens the handbook during the tutorial and the wave forecast in battle.
Press M on the campaign map to survey a ward and practise there.
Try New game → Petri dish → Twin Wings → Start practice.
Press T, choose Blood flow and press G to plan a route to the stem cell.
Compare V and R, then press Enter to build. Ctrl+Z undoes the branch within 15 seconds of game time.
On the map, Tab switches views, 1–4 jump to targets and H returns to the heart.
Save practice in the pause menu. Choose the same layout and select Resume.
F1 shows controls. Space pauses the simulation. Esc opens the menu.
On a touchscreen, choose Build and draw a vessel with one finger. Use two fingers to pan and zoom. Find the gesture guide in the pause menu.
Open Codex → Atlas and press Ctrl+F to search 236 illustrations by name or number.
Choose English or Russian in Settings.

https://hemoworks.mysticdough256.chatgpt.site/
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
            info.external_attr = (0o100755 if name in {"linux", "arm64"} else 0o100644) << 16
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
        p.error("Expected windows, linux, arm64 or web.")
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
