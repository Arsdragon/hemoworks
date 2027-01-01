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


def web_loader(raw):
    """Fix bus routing, full-sample loops and startup errors in the 4.7.2 Web export.

    Godot's generated glue drops the result of the stream reader and of
    several promises during WASM setup. A reset connection can then leave
    the progress indicator on screen indefinitely. Only edit the packaged
    JavaScript, and reject unexpected export templates.
    """
    source = raw.decode("utf-8").replace("\r\n", "\n")
    changes = [
        # Godot 4.7.2 maps AudioServer.add_bus() to addAt(-1). Bus.create()
        # already appended the bus. Moving it again with JS splice(-2, ...)
        # moves it ahead of Master, disconnecting Master from the speakers.
        ("static addAt(index){const newBus=GodotAudio.Bus.create();if(index!==newBus.getId()){",
         "static addAt(index){const newBus=GodotAudio.Bus.create();if(index>=0&&index!==newBus.getId()){"),
        # All forward loops in HEMOWORKS run from zero to the end of the
        # clip. A deferred 'ended' callback repeats the initial seek offset
        # on every lap. Loop in the audio device so each new lap starts at
        # zero even if a slow frame delays the main thread.
        ("_addEndedListener(){if(this._onended!=null){",
         "_addEndedListener(){const clip=this.getSample();"
         'if(clip.loopMode==="forward"&&clip.loopBegin===0){this._source.loop=true}'
         "if(this._onended!=null){"),
        ("getPlaybackPosition(){return this._playbackPosition}",
         "getPlaybackPosition(){const t=this._playbackPosition;"
         "return this._source?.loop&&this._source.buffer?.duration?t%this._source.buffer.duration:t}"),
        ("onloadprogress(reader, controller).then(function () {\n\t\t\t\t\tcontroller.close();\n\t\t\t\t});",
         "return onloadprogress(reader, controller).then(function () {\n\t\t\t\t\tcontroller.close();\n"
         "\t\t\t\t}, function (err) { load_status.done = true; controller.error(err); });"),
        ("Config.prototype.getModuleConfig = function (loadPath, response) {",
         "Config.prototype.getModuleConfig = function (loadPath, response, reject) {"),
        ("WebAssembly.instantiateStreaming(Promise.resolve(r), imports).then(done);",
         "WebAssembly.instantiateStreaming(Promise.resolve(r), imports).then(done).catch(reject);"),
        ("WebAssembly.instantiate(buffer, imports).then(done);\n\t\t\t\t\t});",
         "return WebAssembly.instantiate(buffer, imports).then(done);\n\t\t\t\t\t}).catch(reject);"),
        ("Godot(me.config.getModuleConfig(loadPath, cloned)).then(function (module) {",
         "return Godot(me.config.getModuleConfig(loadPath, cloned, reject)).then(function (module) {"),
        ("module['initFS'](paths).then(function (err) {", "return module['initFS'](paths).then(function (err) {"),
        ("\t\t\t\t\t\t});\n\t\t\t\t\t});\n\t\t\t\t}\n\t\t\t\tpreloader.setProgressFunc",
         "\t\t\t\t\t\t}).catch(reject);\n\t\t\t\t\t});\n\t\t\t\t}\n\t\t\t\tpreloader.setProgressFunc"),
    ]
    for before, after in changes:
        if source.count(before) != 1:
            raise ValueError(f"Unexpected Godot loader. Review the hook for {before.splitlines()[0]}")
        source = source.replace(before, after)
    return source.encode("utf-8")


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
Сохраните практику в меню паузы. В главном меню откройте «Сохранения» и выберите нужную карту.
Для переноса одной партии нажмите «Скачать копию». На другом устройстве выберите «Сохранения» → «Открыть файл».
Проверьте карту и нажмите «Играть». Чтобы оставить партию на устройстве, сохраните её в меню паузы.
Профиль, ДНК и достижения остаются на исходном устройстве. Сначала откройте нужный отсек в кампании.
Обучение запоминает пройденные шаги отдельно. В браузере скачайте копию перед очисткой данных сайта.
F1 открывает управление. Пробел ставит игру на паузу. Esc открывает меню.
Во время боя нажмите End или рамку у сердца на мини-карте, чтобы увидеть весь отсек. Повторите, чтобы вернуться.
Вертикально и горизонтально можно играть в одной партии. При повороте незаконченная постройка отменяется.
Задержите палец над клеткой во время строительства, чтобы рассмотреть её через лупу.
На сенсорном экране выберите «Постройки» и проведите сосуд пальцем. Двумя пальцами двигайте и масштабируйте карту. В меню паузы есть инструкция по жестам.
Откройте «Энциклопедия → Атлас». Ctrl+F ищет среди 236 рисунков по названию или номеру.
Нажмите M в энциклопедии или выберите «3D» у закреплённого органа или сосуда. В прогнозе волн коснитесь портрета врага.
Поворачивайте модель пальцем или мышью, меняйте масштаб двумя пальцами или колёсиком. F выделяет детали, пробел останавливает движение.
Нажмите S или «Слушать», чтобы услышать модель. Клавиши запятой и точки сдвигают анимацию на один кадр назад и вперёд.
В настройках можно отключить шум течения, изменить язык и включить «Классические спрайты».

Extract the entire archive.
{eng}

F2 opens the handbook during the tutorial and the wave forecast in battle.
Press M on the campaign map to survey a ward and practise there.
Try New game → Petri dish → Twin Wings → Start practice.
Press T, choose Blood flow and press G to plan a route to the stem cell.
Compare V and R, then press Enter to build. Ctrl+Z undoes the branch within 15 seconds of game time.
On the map, Tab switches views, 1–4 jump to targets and H returns to the heart.
Save practice in the pause menu. Open Saved games on the main menu and choose a map.
To transfer a single run, choose Export a copy. On your other device choose Saved games → Open file.
Check the map and press Play. Save in the pause menu to keep the run there.
Profile, DNA and achievements stay on the original device. Unlock the corresponding campaign ward first.
The tutorial tracks completed steps separately. Export a copy before clearing your browser's site data.
F1 shows controls. Space pauses the simulation. Esc opens the menu.
Press End or tap the frame by the heart on the minimap to see the entire ward. Repeat to return.
Turn between portrait and landscape in the same game. Rotation cancels unfinished strokes.
Hold your finger over a tile while building to magnify it.
On a touchscreen, choose Build and draw a vessel with one finger. Use two fingers to pan and zoom. Find the gesture guide in the pause menu.
Open Codex → Atlas and press Ctrl+F to search 236 illustrations by name or number.
Press M in the Codex or select 3D on a pinned organ or vessel. Tap an enemy portrait in the wave forecast.
Drag to rotate. Pinch or scroll to zoom. F isolates details and Space freezes motion.
Press S or Listen to hear the model. Press comma or period to step backward or forward by one frame.
In Settings you can mute the current, choose your language and toggle Classic sprites.

https://hemoworks.mysticdough256.chatgpt.site/models/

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
            if name == "web" and file == "index.js":
                z.writestr(info, web_loader((folder / file).read_bytes()))
                continue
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
