"""Replay the fixed campaign wards with the shipped, unaided test bot.

This measures regressions in one strategy, not human win rates. The seed from
each ward also initializes the independent enemy generator for the test.
A defeat is a valid simulation result.
"""
import argparse
import csv
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
from time import monotonic

BASE = Path(__file__).resolve().parents[1]
DIFFICULTIES = ("easy", "normal", "hard")
WARD_LIST = json.loads((BASE / "data/campaign.json").read_text(encoding="utf-8"))["levels"]


def play(executable, level, difficulty, logs):
    name = level["id"]
    started = monotonic()
    with tempfile.TemporaryDirectory(prefix="ark-ward-") as home:
        env = dict(os.environ, XDG_DATA_HOME=home, APPDATA=home, HEMOWORKS_QA="1")
        if os.sys.platform == "darwin":
            env["HOME"] = home
        result = subprocess.run(
            [executable, "--headless", "--path", str(BASE), "--fixed-fps", "20", "--",
             f"--level={name}", f"--difficulty={difficulty}", "--bot", f"--enemy-seed={level['seed']}", "--frames=60000", "--report"],
            env=env, timeout=1600, capture_output=True, encoding="utf-8", errors="replace")
    log = result.stdout + result.stderr
    (logs / f"{name}-{difficulty}.log").write_text(log, encoding="utf-8")
    match = re.search(r"BOT_RESULT (victory|defeat) wave=(\d+) t=([0-9.]+)", log)
    damage = re.findall(r"heart_hp=(-?\d+)", log)
    errors = [line for line in log.splitlines() if "SCRIPT ERROR" in line or
              "Parse Error" in line or line.startswith("ERROR:") or "leaked at exit" in line]
    ok = (result.returncode == 0 and not errors and match and damage
          and f"BOT_REPLAY enemy_seed={level['seed']}" in log)
    return {
        "ward": name, "seed": int(level["seed"]), "difficulty": difficulty,
        "result": match[1] if ok else "error", "wave": int(match[2]) if match else 0,
        "total_waves": len(level["waves"]), "time_s": float(match[3]) if match else None,
        "heart_hp": int(damage[-1]) if damage else None, "runtime_s": round(monotonic() - started, 1),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, required=True, help="Empty directory for the CSV and per-run logs.")
    parser.add_argument("--difficulty", nargs="+", choices=DIFFICULTIES, default=list(DIFFICULTIES))
    parser.add_argument("--ward", nargs="+", choices=[level["id"] for level in WARD_LIST])
    args = parser.parse_args()
    game = os.environ.get("GODOT") or shutil.which("godot")
    if not game:
        parser.error("Supply GODOT or put Godot 4.7.2 on PATH.")
    args.out.mkdir(parents=True, exist_ok=True)
    writer = None
    failures = 0
    with (args.out / "results.csv").open("x", newline="", encoding="utf-8") as file:
        for level in WARD_LIST:
            if args.ward and level["id"] not in args.ward:
                continue
            for difficulty in args.difficulty:
                row = play(game, level, difficulty, args.out)
                if writer is None:
                    writer = csv.DictWriter(file, fieldnames=list(row))
                    writer.writeheader()
                writer.writerow(row)
                file.flush()
                failures += int(row["result"] == "error")
                print("{ward} / {difficulty}   {result}   {wave}/{total_waves}   {runtime_s}s".format(**row), flush=True)
    return int(failures > 0)


if __name__ == "__main__":
    raise SystemExit(main())
