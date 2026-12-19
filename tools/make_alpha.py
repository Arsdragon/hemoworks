"""Build the alpha-test archive: build/alpha/HEMOWORKS_alpha_<version>.zip

    python tools/make_alpha.py [--allow-no-support]

Exports the release exe, adds the testers' read-me, zips it and prints the size and SHA-256.
Refuses to build when the support endpoint in data/support.json is empty or points at this
machine (testers' letters would go nowhere), unless --allow-no-support is given.
"""
import hashlib, json, os, re, shutil, subprocess, sys, zipfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
GODOT = os.path.expandvars(r"%USERPROFILE%\tools\godot\Godot_v4.7.2-stable_win64_console.exe")


def main():
    cfg = json.load(open(os.path.join(ROOT, "data", "support.json"), encoding="utf-8"))
    endpoint = str(cfg.get("endpoint", "")).strip()
    if (not endpoint.startswith("http") or "127.0.0.1" in endpoint or "localhost" in endpoint) \
            and "--allow-no-support" not in sys.argv:
        sys.exit("data/support.json has no public support endpoint yet: testers could not send letters.\n"
                 "Deploy the server (support/README.md) and set \"endpoint\", or pass --allow-no-support.")
    godot_cfg = open(os.path.join(ROOT, "project.godot"), encoding="utf-8").read()
    version = re.search(r'config/version="([^"]+)"', godot_cfg).group(1)

    out_dir = os.path.join(ROOT, "build", "alpha", "HEMOWORKS")
    os.makedirs(out_dir, exist_ok=True)
    exe = os.path.join(out_dir, "HEMOWORKS.exe")
    print("exporting", exe, flush=True)
    p = subprocess.run([GODOT, "--headless", "--path", ROOT, "--export-release", "Windows Desktop", exe],
                       capture_output=True, text=True, encoding="utf-8", errors="replace")
    if p.returncode != 0 or not os.path.exists(exe):
        sys.exit("export failed:\n" + p.stdout[-2000:] + p.stderr[-2000:])
    for extra in os.listdir(out_dir):
        if extra.endswith(".console.exe"):
            os.remove(os.path.join(out_dir, extra))   # testers get one exe only
    shutil.copy(os.path.join(ROOT, "docs", "alpha", "README_TESTERS.txt"), os.path.join(out_dir, "Прочитай меня - Read me.txt"))

    zpath = os.path.join(ROOT, "build", "alpha", f"HEMOWORKS_alpha_{version}.zip")
    with zipfile.ZipFile(zpath, "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for name in sorted(os.listdir(out_dir)):
            z.write(os.path.join(out_dir, name), arcname=f"HEMOWORKS_alpha_{version}/{name}")
    digest = hashlib.sha256(open(zpath, "rb").read()).hexdigest()
    print(f"{zpath}\n{os.path.getsize(zpath) / 1e6:.1f} MB  sha256 {digest}")
    if not endpoint.startswith("http"):
        print("WARNING: built without a support endpoint (the Support window will say it is not connected).")


if __name__ == "__main__":
    main()
