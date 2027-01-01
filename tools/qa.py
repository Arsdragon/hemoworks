"""HEMOWORKS QA suite. Run:  python tools/qa.py [--quick]
Runs headless Godot checks and prints PASS/FAIL per check. Exit code 1 if anything failed."""
import json, os, re, subprocess, sys, glob, shutil, tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
WINDOWS_GODOT = os.path.expandvars(r"%USERPROFILE%\tools\godot\Godot_v4.7.2-stable_win64_console.exe")
GODOT = os.getenv("GODOT") or (WINDOWS_GODOT if os.path.isfile(WINDOWS_GODOT) else shutil.which("godot"))
if not GODOT:
    sys.exit("Set GODOT to the Godot 4.7.2 console executable or add godot to PATH.")
QUICK = "--quick" in sys.argv
results = []

# Keep test saves, credentials and the local mock database separate from real user data.
qa_dir = tempfile.TemporaryDirectory(prefix="hemoworks-qa-")
QA_ENV = dict(os.environ, APPDATA=qa_dir.name, XDG_DATA_HOME=qa_dir.name, HEMOWORKS_QA="1")
if sys.platform == "darwin":
    QA_ENV["HOME"] = qa_dir.name

def godot(args, timeout=600, env=None):
    p = subprocess.run([GODOT, "--headless", "--path", ROOT] + args, capture_output=True, text=True,
                       encoding="utf-8", errors="replace", timeout=timeout, env=QA_ENV if env is None else env)
    output = p.stdout + p.stderr
    if p.returncode:
        output += f"\nERROR: Godot exited with code {p.returncode}\n"
    return output

def errors_in(out):
    bad = []
    for line in out.splitlines():
        if ("SCRIPT ERROR" in line or "Parse Error" in line or line.startswith("ERROR:")) \
                and "leaked" not in line and "resources still in use" not in line:
            bad.append(line.strip())
    return bad

def check(name, ok, detail=""):
    results.append((name, ok, detail))
    print(("PASS " if ok else "FAIL ") + name + ("  — " + detail if detail else ""), flush=True)

# 1. import
out = godot(["--import"], 900)
check("import", not errors_in(out), "; ".join(errors_in(out)[:3]))

# 2. every mode / difficulty boots and simulates
for mode in ["campaign", "endless", "sandbox", "tutorial"]:
    for diff in (["normal"] if QUICK else ["easy", "normal", "hard"]):
        out = godot(["--", "--mode=" + mode, "--difficulty=" + diff, "--demo" if mode != "tutorial" else "--x",
                     "--enemies", "--sim=20", "--frames=40", "--report"])
        rep = [l for l in out.splitlines() if l.startswith("REPORT")]
        err = errors_in(out)
        check(f"run {mode}/{diff}", bool(rep) and not err, (err[:2] or rep[:1] or ["no REPORT"])[0][:160])

# A direct scene-tree exit bypasses the window-close and results handlers.
# Exercise short and full battles with the looping level ambience active.
def shutdown_issues(log):
    return errors_in(log) + [line for line in log.splitlines()
                             if "leaked at exit" in line or "resources still in use" in line]


for frames in (2, 30):
    out = godot(["--fixed-fps", "60", "--", "--demo", "--enemies", "--sim=30",
                 f"--frames={frames}", "--report"])
    issues = shutdown_issues(out)
    check(f"release level audio on direct exit at frame {frames}",
          any(line.startswith("REPORT ") for line in out.splitlines()) and not issues,
          issues[0] if issues else "")

# Quit while the result animation has scheduled rewards and sound callbacks.
for outcome in ("win", "loss"):
    out = godot(["--fixed-fps", "20", "--", "--demo", f"--endgame={outcome}", "--frames=3"])
    issues = shutdown_issues(out)
    check("clean shutdown during " + outcome, not issues, issues[0] if issues else "")

# Keep input inside the real viewport and check that route forecasts match live ticks.
out = godot(["--fixed-fps", "60", "--script", "res://tools/tactical_test.gd",
             "--", "--qa-chart", "--frames=800"])
tactical = re.search(r"TACTICAL (\d+)/(\d+) passed", out)
issues = errors_in(out) + [line for line in out.splitlines() if line.startswith("TACTICAL FAIL")]
check("tactical map and vessel planner", bool(tactical) and int(tactical[1]) > 0
      and tactical[1] == tactical[2] and not issues,
      issues[0] if issues else tactical[0] if tactical else "missing tactical report")

# Exercise practice without game arguments so the real menu and autosave paths run.
out = godot(["--fixed-fps", "60", "--script", "res://tools/practice_test.gd"], 90)
practice = re.search(r"PRACTICE (\d+)/(\d+) passed", out)
issues = errors_in(out) + [line for line in out.splitlines() if line.startswith("PRACTICE FAIL")]
check("Petri Dish layouts, objectives and save isolation", bool(practice) and int(practice[1]) > 0
      and practice[1] == practice[2] and not issues,
      issues[0] if issues else practice[0] if practice else "missing practice report")

# These tests deliberately replace and damage saves. Never reuse another test's profile.
def isolated_report(script, marker, title, timeout, args=()):
    with tempfile.TemporaryDirectory(prefix="hemoworks-" + script + "-") as folder:
        env = dict(QA_ENV, APPDATA=folder, XDG_DATA_HOME=folder)
        if sys.platform == "darwin":
            env["HOME"] = folder
        log = godot(["--fixed-fps", "30", "--script", "res://tools/" + script + "_test.gd", *args], timeout, env)
        report = re.search(r"^" + marker + r" (\d+)/(\d+) passed$", log, re.M)
        problems = errors_in(log) + [l for l in log.splitlines() if l.startswith(marker + " FAIL")
                                     or "leaked at exit" in l or "resources still in use" in l]
        check(title, bool(report) and int(report[1]) > 0 and report[1] == report[2] and not problems,
              problems[0] if problems else report[0] if report else "missing " + marker + " report")

isolated_report("run", "RUN", "battle resume, file transfer, saves menu and recovery", 160)
isolated_report("continuity", "CONTINUITY", "all wards, uninterrupted vs. wave and mid-combat saves", 300)
isolated_report("lesson_resume", "LESSON", "finish the tutorial across 38 save and resume cycles", 240)

isolated_report("reef", "REEF", "all ward art, safe placement, contrast and magnifier alignment", 120,
                ("--", "--touch"))
isolated_report("models", "MODELS", "3D lab, field art, pose controls and interruption on rotation", 160,
                ("--", "--touch"))
isolated_report("phone", "PHONE", "portrait and landscape layout, rotation during taps, plan, lesson and menu", 150,
                ("--", "--touch"))

# Exercise mobile gestures with emulated mouse events as well as native touches.
out = godot(["--fixed-fps", "60", "--script", "res://tools/touch_test.gd",
             "--", "--touch", "--frames=3000"], 120)
touch = re.search(r"TOUCH (\d+)/(\d+) passed", out)
issues = errors_in(out) + [line for line in out.splitlines() if line.startswith("TOUCH FAIL")]
check("touch gestures, catalogue, undo and map", bool(touch) and int(touch[1]) > 0
      and touch[1] == touch[2] and not issues,
      issues[0] if issues else touch[0] if touch else "missing touch report")

# Survey, manual waves, thumbnails, upgrades and campaign save isolation.
for touch_ui in ([False] if QUICK else [False, True]):
    params = ["--fixed-fps", "30", "--script", "res://tools/field_test.gd"]
    out = godot(params + (["--", "--touch"] if touch_ui else []), 180)
    suite = re.search(r"FIELD (\d+)/(\d+) passed", out)
    issues = errors_in(out) + [line for line in out.splitlines() if line.startswith("FIELD FAIL")
                               or "leaked at exit" in line or "resources still in use" in line]
    check("field instruments and 11 drills " + ("(touch)" if touch_ui else "(mouse)"),
          bool(suite) and suite[1] == suite[2] and int(suite[1]) > 1000 and not issues,
          issues[0] if issues else suite[0] if suite else "missing instruments report")

# 3. save / load round trip
out = godot(["--", "--demo", "--enemies", "--sim=15", "--saveload", "--frames=20"])
m = re.search(r"SAVELOAD ok=(\w+).*", out)
check("save/load round trip", bool(m) and m.group(1) == "true" and not errors_in(out), m.group(0) if m else "no SAVELOAD line")

out = godot(["--", "--demo", "--sim=5", "--savefile", "--frames=10"])
m = re.search(r"SAVEFILE write=(\w+) valid=(\w+) rejects_damaged=(\w+)", out)
check("save file write/validate/reject damaged", bool(m) and m.groups() == ("true", "true", "true"), m.group(0) if m else "no SAVEFILE line")

# 4. localisation: every Loc.t("KEY") literal exists with ru + en
table = {}
for f in glob.glob(os.path.join(ROOT, "locale", "*.json")):
    table.update(json.load(open(f, encoding="utf-8")))
missing, half = set(), set()
for f in glob.glob(os.path.join(ROOT, "scripts", "**", "*.gd"), recursive=True):
    for key in re.findall(r'Loc\.t\("([A-Z0-9_]+)"', open(f, encoding="utf-8").read()):
        if key.endswith("_") or key in ("KEY", "KEY_WITH_ARGS"):
            continue  # prefixes built at runtime / doc examples
        if key not in table:
            missing.add(key)
        elif not table[key].get("ru") or not table[key].get("en"):
            half.add(key)
for k, v in table.items():
    if isinstance(v, dict) and (not v.get("ru") or not v.get("en")):
        half.add(k)
check("locale keys exist", not missing, ", ".join(sorted(missing))[:300])
check("locale ru+en complete", not half, ", ".join(sorted(half))[:300])
for f in glob.glob(os.path.join(ROOT, "data", "*.json")):
    d = json.load(open(f, encoding="utf-8"))
    bad = []
    def walk(x, path=""):
        if isinstance(x, dict):
            for key in list(x.keys()):
                if key.endswith("_ru") and (key[:-3] + "_en") not in x:
                    bad.append(path + "/" + key)
                walk(x[key], path + "/" + str(key))
        elif isinstance(x, list):
            for i, y in enumerate(x):
                walk(y, path + f"[{i}]")
    walk(d)
    check("data ru/en pairs " + os.path.basename(f), not bad, ", ".join(bad[:5]))

# 4b. map generator: 100 seeds must be playable (reachable wounds, nutrients near the heart, space)
out = godot(["--", "--mapcheck=100", "--frames=3"])
m = re.search(r"MAPCHECK done bad=(\d+) of (\d+)", out)
check("map seeds playable", bool(m) and m.group(1) == "0", m.group(0) if m else "no MAPCHECK line")

# 4c. menu panels driven like a player: open each one and leave with Esc; hover + click every gene.
# A null call here is only a SCRIPT ERROR in debug but a hard crash in the release build.
for tour in ("esc_tour", "genome_tour"):
    # The escape tour also visits the support dialog. Disable the live endpoint.
    out = godot(["--", "--menushot=none", "--menupanel=" + tour, "--support-endpoint="], 300)
    ok = ("MENUTOUR done " + tour) in out and not errors_in(out)
    check("menu tour " + tour, ok, "; ".join(errors_in(out)[:2]) or ("" if ok else "no MENUTOUR line"))

# 4d. support: a throwaway local server, then the game's support window sends a letter and a
# Supporter chat line through it. Letters and the chat are two separate channels, so the server
# must hold two threads for the one player (the letter only in "letter", the chat line only in
# "chat"), and each tab of the window must show only its own message.
import socket, time, urllib.request
with socket.socket() as s_:
    s_.bind(("127.0.0.1", 0)); port = s_.getsockname()[1]
db = os.path.join(qa_dir.name, "support.sqlite")
sup_base = f"http://127.0.0.1:{port}"
sup_http = urllib.request.build_opener(urllib.request.ProxyHandler({}))   # never through a system proxy

def desk(path):
    """What the developer's desk app would get from the test server."""
    req = urllib.request.Request(sup_base + path, headers={"Authorization": "Bearer qa"})
    with sup_http.open(req, timeout=10) as r:
        return json.loads(r.read().decode("utf-8"))

srv = subprocess.Popen([sys.executable, os.path.join(ROOT, "support", "server", "dev_server.py"), "--port", str(port),
                        "--admin-token", "qa", "--db", db, "--quiet"])
out, sup_threads, sup_msgs, sup_err = "", [], {}, ""
try:
    for _ in range(40):   # until the server listens (10 s at most)
        try:
            sup_http.open(sup_base + "/health", timeout=1).read()
            break
        except OSError:
            time.sleep(0.25)
    out = godot(["--", "--menushot=none", "--menupanel=support_send", "--menuframes=240",
                 f"--support-endpoint={sup_base}", "--supporter"], 180)
    sup_threads = desk("/admin/threads?channel=all").get("threads", [])
    for t in sup_threads:
        one = desk(f"/admin/thread?player_id={t['player_id']}&channel={t['channel']}")
        sup_msgs[t["channel"]] = [(m["channel"], m["kind"], m["sender"]) for m in one.get("messages", [])]
    only_letters = [t["channel"] for t in desk("/admin/threads?channel=letter").get("threads", [])]
    only_chats = [t["channel"] for t in desk("/admin/threads?channel=chat").get("threads", [])]
except Exception as e:   # the server did not start or answered nonsense
    sup_err = f"{type(e).__name__}: {e}"
    only_letters, only_chats = [], []
finally:
    srv.terminate()
    srv.wait(timeout=10)
# on the server: one player, two threads, one message in each, and the channel filter tells them apart
on_server = (len(sup_threads) == 2 and len({t["player_id"] for t in sup_threads}) == 1
             and sup_msgs.get("letter") == [("letter", "letter", "player")]
             and sup_msgs.get("chat") == [("chat", "chat", "player")]
             and only_letters == ["letter"] and only_chats == ["chat"])
# in the window: the last time each tab loaded, it showed exactly its own message
in_window = {}
for ch, n in re.findall(r"SUPTEST log (letter|chat) bubbles=(\d+)", out):
    in_window[ch] = int(n)
ok = ("SUPTEST letter status=" in out and "SUPTEST chat bubbles=" in out and on_server
      and in_window == {"letter": 1, "chat": 1} and not sup_err and not errors_in(out))
check("support: letter and supporter chat land in separate threads", ok,
      f"server threads={sorted(sup_msgs.items())} window={sorted(in_window.items())} "
      + sup_err + "; ".join(errors_in(out)[:2]))

# Steamworks preflight. The in-memory Steam API and SQLite fixtures have no live network.
# The profile fixture uses its own empty directory.
shared_env = QA_ENV
with tempfile.TemporaryDirectory(prefix="hemo-steam-profile-") as steam_dir:
    QA_ENV = dict(shared_env,APPDATA=steam_dir,XDG_DATA_HOME=steam_dir)
    if sys.platform == 'darwin':
        QA_ENV["HOME"] = steam_dir
    out = godot(["--script","res://tools/steam_test.gd"],90)
    QA_ENV = shared_env
steam = re.search(r"STEAM (\d+)/(\d+) passed",out)
issues = errors_in(out) + [l for l in out.splitlines() if "leaked at exit" in l or "STEAM FAIL" in l]
check("offline Steam client and DLC", bool(steam and steam[1] == steam[2] and int(steam[1]) >= 24)
      and not issues, issues[0] if issues else steam[0] if steam else "missing report")
sound = subprocess.run([sys.executable, "-B", os.path.join(ROOT,"tools","sound","verify.py")],
                       capture_output=True, text=True, timeout=60, encoding="utf-8", errors="replace")
check("Sound library, levels, loop seams and Blender timing", sound.returncode==0,
      sound.stderr[-280:] if sound.returncode else sound.stdout.strip())
prep = subprocess.run([sys.executable,os.path.join(ROOT,"tools","steam_prepare_test.py")], env=QA_ENV,
                      capture_output=True, text=True, timeout=240)
check("SteamPipe templates, isolated export and cloud allowlist", prep.returncode==0, prep.stderr[-280:] if prep.returncode else "")
node = shutil.which("node")
if node and subprocess.run([node,"-e","require('node:sqlite')"],capture_output=True).returncode == 0:
    worker = subprocess.run([node, "--test", os.path.join(ROOT, "support/server/worker.test.mjs")],
                            capture_output=True, text=True, timeout=90)
    check("offline support worker and SQLite ownership checks", worker.returncode==0,
          worker.stdout[:300] if worker.returncode else "")
else:
    print("SKIP offline support worker (requires Node with node:sqlite)")

# 5. tutorial bot
out = godot(["--fixed-fps", "30", "--", "--mode=tutorial", "--tutbot", "--frames=200000"], 900)
m = re.search(r"TUTBOT_RESULT ok=(\d+) stuck=(\[[^\]]*\])", out)
fails = [l for l in out.splitlines() if "ACTION FAILED" in l]
check("tutorial bot", bool(m) and m.group(2) == "[]" and not fails and not errors_in(out),
      (m.group(0) if m else "no result") + (" | " + fails[0] if fails else ""))

# 5b. a campaign level from data/campaign.json: the bot must win it and earn DNA
out = godot(["--fixed-fps", "20", "--", "--level=airlock", "--bot", "--frames=60000", "--report"], 900)
m = re.search(r"BOT_RESULT (victory|defeat) wave=(\d+)", out)
d = re.search(r'META_RESULT \{.*?"dna": (\d+)', out)
check("campaign level bot (airlock)", bool(m) and m.group(1) == "victory" and bool(d) and int(d.group(1)) > 0 and not errors_in(out),
      (m.group(0) if m else "no BOT_RESULT") + (" dna=" + d.group(1) if d else " no META_RESULT"))

# 6. campaign bot (slow)
if not QUICK:
    out = godot(["--fixed-fps", "20", "--", "--bot", "--frames=60000", "--report"], 1500)
    m = re.search(r"BOT_RESULT (\w+) wave=(\d+)", out)
    check("campaign bot", bool(m) and not errors_in(out), m.group(0) if m else "no BOT_RESULT")

failed = [r for r in results if not r[1]]
print(f"\nQA: {len(results) - len(failed)}/{len(results)} passed")
qa_dir.cleanup()
sys.exit(1 if failed else 0)
