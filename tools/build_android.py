"""Export the offline Android preview with Godot 4.7.2 and Android Build Tools 36.

With no keystore this produces an unsigned APK. The optional signing arguments
belong to apksigner and are never passed to Godot or copied into the project.
"""
import argparse
import os
import re
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import zipfile

ROOT = Path(__file__).resolve().parents[1]
INPUTS = ("scenes", "scripts", "shaders", "data", "locale", "assets")
ICONS = ("icon.png", "icon.png.import", "icon.svg", "icon.svg.import")
ABIS = ("arm64-v8a", "armeabi-v7a", "x86_64")


def stage(project, godot):
    project.mkdir()
    for name in INPUTS:
        shutil.copytree(ROOT / name, project / name)
    for name in (*ICONS, "export_presets.cfg"):
        shutil.copyfile(ROOT / name, project / name)
    # Import mobile textures only in this disposable copy, without changing
    # desktop imports or the project's shared renderer configuration.
    config = (ROOT / "project.godot").read_text(encoding="utf-8")
    # Let Android use both portrait and landscape positions, including
    # their reverse variants. Keep the desktop editor at its normal size.
    key = "window/handheld/orientation"
    if "[display]" not in config:
        raise ValueError("Missing display section in project.godot")
    config = "\n".join(line for line in config.split("\n") if not line.startswith(key + "="))
    config = config.replace("[display]", f"[display]\n{key}=6", 1)  # Godot SCREEN_SENSOR
    section = "[rendering]"
    if section not in config:
        raise ValueError("Missing rendering section in project.godot")
    # The engine also compiles its default 3D scene shader in 2D games.
    # Limit unused forward lights to fit smaller GLES uniform budgets.
    options = {
        "textures/vram_compression/import_etc2_astc": "true",
        "limits/opengl/max_lights_per_object": "2",
        "limits/opengl/max_renderable_lights": "8",
        "shading/overrides/force_vertex_shading": "true",
    }
    for key, value in options.items():
        if key + "=" not in config:
            config = config.replace(section, f"{section}\n{key}={value}", 1)
    (project / "project.godot").write_text(config, encoding="utf-8")
    notices = project / "assets/notices"
    notices.mkdir(exist_ok=True)
    shutil.copyfile(ROOT / "CREDITS.md", notices / "CREDITS.txt")
    shutil.copyfile(ROOT / "licenses/music_cc0.txt", notices / "music_cc0.txt")
    subprocess.run([godot, "--headless", "--script", ROOT / "tools/export_notices.gd",
                    "--", notices / "Godot.txt"], cwd=project.parent, check=True)
    if "Permission is hereby granted" not in (notices / "Godot.txt").read_text(encoding="utf-8"):
        raise RuntimeError("Missing Godot notices")


def smoke(project, godot):
    # Some scenes load scripts at runtime. Import alone cannot catch errors in them.
    profile = str(project.parent / "profile")
    env = dict(os.environ, XDG_DATA_HOME=profile, APPDATA=profile, HEMOWORKS_QA="1")
    if sys.platform == "darwin":
        env["HOME"] = profile
    output = subprocess.run([godot, "--headless", "--path", project, "--", "--demo",
                             "--touch", "--enemies", "--frames=4", "--report"],
                            env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            text=True, errors="replace", timeout=120)
    if (output.returncode or "REPORT t=" not in output.stdout
            or "SCRIPT ERROR:" in output.stdout or "Parse Error" in output.stdout):
        print(output.stdout)
        raise RuntimeError("Android project could not start the touch demo")


def export(project, godot, apk):
    for command in (["--import"], ["--export-release", "Android", apk]):
        process = subprocess.run([godot, "--headless", "--path", project, *command],
                                 text=True, errors="replace", stdout=subprocess.PIPE,
                                 stderr=subprocess.STDOUT)
        if process.returncode or "ERROR:" in process.stdout:
            print(process.stdout)
            raise RuntimeError(f"Godot {command[0]} failed")
        if command[0] == "--import":
            smoke(project, godot)
        for line in process.stdout.splitlines():
            if "WARNING:" in line:
                print(line)
    # The 4.7.2 template keeps a reference to themed_icon.xml even when
    # the exporter installs the selected adaptive icon as icon.xml only.
    with zipfile.ZipFile(apk, "a") as bundle:
        icon = "res/mipmap-anydpi-v26/icon.xml"
        themed = "res/mipmap-anydpi-v26/themed_icon.xml"
        if icon in bundle.namelist() and themed not in bundle.namelist():
            bundle.writestr(themed, bundle.read(icon), compress_type=zipfile.ZIP_DEFLATED)


def inspect(apk):
    with zipfile.ZipFile(apk) as bundle:
        for entry in ["AndroidManifest.xml", "assets/project.binary",
                      "assets/data/practice.json", "assets/locale/touch.json",
                      "assets/scripts/ui/touch_dock.gd.remap",
                      "assets/scripts/ui/phone_layout.gd.remap",
                      "assets/scripts/ui/living_rim.gd.remap",
                      "assets/assets/notices/Godot.txt", "assets/assets/fonts/Onest-OFL.txt",
                      *[f"lib/{abi}/libgodot_android.so" for abi in ABIS]]:
            if not bundle.getinfo(entry).file_size:
                raise ValueError(f"Empty APK member {entry}")
        broken = bundle.testzip()
        if broken:
            raise ValueError(f"Bad APK member {broken}")
    subprocess.run(["zipalign", "-c", "-P", "16", "4", apk], check=True)
    manifest = subprocess.check_output(["aapt2", "dump", "xmltree", apk, "--file", "AndroidManifest.xml"],
                                       text=True, errors="replace")
    # Godot 4.7.2 maps SCREEN_SENSOR to Android FULL_USER. All four
    # rotations are available when the device allows automatic rotation.
    if not re.search(r":screenOrientation\(0x[0-9a-f]+\)=(?:13|0x0*d)\s", manifest, re.I):
        raise ValueError("Android build must allow all four rotations (FULL_USER)")
    changes = re.search(r":configChanges\(0x[0-9a-f]+\)=(0x[0-9a-f]+|[0-9]+)", manifest, re.I)
    if not changes or (int(changes[1], 0) & 0x480) != 0x480:
        raise ValueError("Android activity must handle orientation and screen size changes")
    print("Android FULL_USER rotation and live resizing verified")
    info = subprocess.check_output(["aapt2", "dump", "badging", apk], text=True, errors="replace")
    for line in info.splitlines():
        if line.startswith(("package:", "minSdkVersion:", "targetSdkVersion:", "native-code:")):
            print(line)
        if line.startswith("uses-permission"):
            raise ValueError(f"Unexpected permission in offline preview: {line}")
    if "name='com.arsdragon.hemoworks.preview'" not in info:
        raise ValueError("Unexpected Android package name")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path)
    parser.add_argument("--godot", default=os.getenv("GODOT", "godot"))
    parser.add_argument("--keystore", type=Path)
    parser.add_argument("--alias")
    parser.add_argument("--password-file", type=Path,
                        help="Local password file outside the source tree. Default: apksigner prompt.")
    args = parser.parse_args()
    if bool(args.keystore) != bool(args.alias) or (args.password_file and not args.keystore):
        parser.error("Use --keystore and --alias together when signing.")
    for path in [args.keystore, args.password_file]:
        if path and (not path.is_file() or ROOT in path.resolve().parents):
            parser.error("Point to existing signing files outside the source tree.")
    name = "HEMOWORKS-Android.apk" if args.keystore else "HEMOWORKS-unsigned.apk"
    out = args.out or ROOT / "build/android" / name
    if out.suffix.lower() != ".apk" or out.is_symlink():
        parser.error("Choose an APK output path.")
    out.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix="hemoworks-") as temp:
        project = Path(temp) / "project"
        unsigned = Path(temp) / "unsigned.apk"
        print("Preparing clean Android project…", flush=True)
        stage(project, args.godot)
        print("Importing and exporting…", flush=True)
        export(project, args.godot, unsigned)
        result = unsigned
        if args.keystore:
            result = Path(temp) / "signed.apk"
            cmd = ["apksigner", "sign", "--ks", args.keystore, "--ks-key-alias", args.alias,
                   "--v4-signing-enabled", "false", "--out", result]
            if args.password_file:
                cmd.extend(["--ks-pass", f"file:{args.password_file}"])
            subprocess.run([*cmd, unsigned], check=True)
            subprocess.run(["apksigner", "verify", "--verbose", result], check=True)
        inspect(result)
        with TemporaryDirectory(dir=out.parent) as target:
            copy = Path(target) / name
            shutil.copyfile(result, copy)
            copy.replace(out)
    print(f"{out} ({out.stat().st_size:,} bytes)")
    if not args.keystore:
        print("Unsigned APK. Sign it before installing.")


if __name__ == "__main__":
    main()
