"""Local copy of the HEMOWORKS support server (same API as worker.js), for testing the game and the
desk app without Cloudflare, or for self-hosting on any machine with Python 3.9+.

    python support/server/dev_server.py --port 8787 --admin-token devtoken [--db support.sqlite]

Then point the game at it with  -- --support-endpoint=http://127.0.0.1:8787  (debug builds) or by
setting "endpoint" in data/support.json, and the desk app at the same URL with the same token.
A database file from before letters and chat were split is upgraded on start
(migrations/0001_channels.sql), the same way the live D1 database is.
"""
import argparse, hashlib, hmac, json, re, sqlite3, threading, time
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse, parse_qs

CHANNELS = ("letter", "chat")
LIMITS = {"letter": 5, "chat": 80, "ip": 200}
MAX_TEXT = 2000
MAX_META = 6000
PID = re.compile(r"^[a-f0-9]{32}$")
KEY = re.compile(r"^[a-f0-9]{64}$")
HERE = Path(__file__).resolve().parent

ARGS = None
DB_LOCK = threading.Lock()
DB = None


def sha256(s):
    return hashlib.sha256(s.encode("utf-8")).hexdigest()


def channel_of(value):
    return value if value in CHANNELS else ""


def q(sql, args=(), one=False):
    with DB_LOCK:
        cur = DB.execute(sql, args)
        rows = [dict(r) for r in cur.fetchall()]
        DB.commit()
        last = cur.lastrowid
        changes = cur.rowcount
    if one:
        return rows[0] if rows else None
    return rows, last, changes


def take(bucket, limit, day):
    q("DELETE FROM quota WHERE day < ?", (day - 1,))
    row = q("INSERT INTO quota (bucket, n, day) VALUES (?, 1, ?) ON CONFLICT(bucket) DO UPDATE SET n = n + 1 RETURNING n",
            (bucket, day), one=True)
    return row is not None and row["n"] <= limit


def open_db(path):
    """Opens (or creates) the database and brings an old one up to the current layout."""
    db = sqlite3.connect(path, check_same_thread=False)
    db.row_factory = sqlite3.Row
    cols = [r["name"] for r in db.execute("PRAGMA table_info(threads)")]
    if cols and "channel" not in cols:
        db.executescript((HERE / "migrations" / "0001_channels.sql").read_text(encoding="utf-8"))
        print("support db upgraded: letters and chat are separate threads now", flush=True)
    db.executescript((HERE / "schema.sql").read_text(encoding="utf-8"))
    return db


class Handler(BaseHTTPRequestHandler):
    server_version = "hemoworks-support-dev"

    def log_message(self, fmt, *a):
        if not ARGS.quiet:
            super().log_message(fmt, *a)

    def _json(self, obj, status=200):
        data = json.dumps(obj, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("content-type", "application/json; charset=utf-8")
        self.send_header("cache-control", "no-store")
        self.send_header("content-length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def _body(self):
        try:
            n = int(self.headers.get("content-length") or 0)
            if n > 64 * 1024:
                return None
            return json.loads(self.rfile.read(n).decode("utf-8")) if n else None
        except Exception:
            return None

    def _admin(self):
        got = (self.headers.get("Authorization") or "").replace("Bearer ", "", 1).strip()
        return bool(ARGS.admin_token) and hmac.compare_digest(got, ARGS.admin_token)

    def do_GET(self):
        u = urlparse(self.path)
        p = u.path.rstrip("/") or "/"
        qs = {k: v[0] for k, v in parse_qs(u.query).items()}
        if p in ("/", "/health"):
            return self._json({"ok": True, "service": "hemoworks-support", "channels": list(CHANNELS), "dev": True})
        if p == "/v1/thread":
            return self.get_thread(qs)
        if p == "/v1/status":
            return self.get_status(qs)
        if p.startswith("/admin/"):
            if not self._admin():
                return self._json({"error": "unauthorized"}, 401)
            if p == "/admin/threads":
                return self.admin_threads(qs)
            if p == "/admin/thread":
                return self.admin_thread(qs)
        return self._json({"error": "not_found"}, 404)

    def do_POST(self):
        p = urlparse(self.path).path.rstrip("/")
        b = self._body()
        if p == "/v1/messages":
            return self.post_message(b)
        if p.startswith("/admin/"):
            if not self._admin():
                return self._json({"error": "unauthorized"}, 401)
            if p == "/admin/reply":
                return self.admin_reply(b)
            if p == "/admin/status":
                return self.admin_status(b)
            if p == "/admin/delete":
                return self.admin_delete(b)
        return self._json({"error": "not_found"}, 404)

    # ---------------------------------------------------------- player side
    def post_message(self, b):
        if not isinstance(b, dict):
            return self._json({"error": "bad_json"}, 400)
        pid, key = str(b.get("player_id", "")), str(b.get("player_key", ""))
        if not PID.match(pid) or not KEY.match(key):
            return self._json({"error": "bad_identity"}, 400)
        # clients from before the split send only kind (letter | chat), and that is the channel
        channel = channel_of(b.get("channel")) or ("chat" if b.get("kind") == "chat" else "letter")
        text = str(b.get("text", "")).strip()
        if len(text) < 2:
            return self._json({"error": "empty"}, 400)
        if len(text) > MAX_TEXT:
            return self._json({"error": "too_long", "max": MAX_TEXT}, 400)
        topic = str(b.get("topic", ""))[:40] if channel == "letter" else ""
        meta = json.dumps(b["meta"], ensure_ascii=False)[:MAX_META] if isinstance(b.get("meta"), dict) else ""
        now = int(time.time() * 1000)
        kh = sha256(key)
        own, _, _ = q("SELECT * FROM threads WHERE player_id = ?", (pid,))
        if any(t["key_hash"] != kh for t in own):
            return self._json({"error": "bad_identity"}, 403)
        named = [t["name"] for t in own if t["name"]]
        name = str(b.get("name", "")).strip()[:40] or (named[0] if named else "")
        supporter = 1 if any(t["supporter"] for t in own) else 0
        steam_id = next((t["steam_id"] for t in own if t["steam_id"]), "")
        if b.get("supporter"):
            supporter = 1  # the dev server has no Steam check: it trusts the game
        if channel == "chat" and not supporter:
            return self._json({"error": "not_supporter"}, 403)
        day = now // 86400000
        ip_hash = sha256(f"{self.client_address[0]}:{day}:{ARGS.admin_token}")[:16]   # never store raw addresses
        if not take(f"ip:{ip_hash}:{day}", LIMITS["ip"], day) or not take(f"{pid}:{channel}:{day}", LIMITS[channel], day):
            return self._json({"error": "rate_limited"}, 429)
        with DB_LOCK:
            DB.execute("""INSERT INTO threads (player_id, channel, key_hash, name, supporter, steam_id, meta, created, updated, unread_dev)
                VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?8, 1)
                ON CONFLICT(player_id, channel) DO UPDATE SET
                    name = CASE WHEN excluded.name <> '' THEN excluded.name ELSE threads.name END,
                    meta = CASE WHEN excluded.meta <> '' THEN excluded.meta ELSE threads.meta END,
                    updated = excluded.updated, unread_dev = threads.unread_dev + 1, status = 'open'""",
                       (pid, channel, kh, name, supporter, steam_id, meta, now))
            # the Supporter mark and the Steam id belong to the player, so both threads get them
            DB.execute("UPDATE threads SET supporter = ?, steam_id = ? WHERE player_id = ?", (supporter, steam_id, pid))
            cur = DB.execute("INSERT INTO messages (player_id, channel, sender, kind, topic, text, ts) VALUES (?, ?, 'player', ?, ?, ?, ?)",
                             (pid, channel, channel, topic, text, now))
            DB.commit()
            last = cur.lastrowid
        return self._json({"ok": True, "id": last, "ts": now, "channel": channel, "supporter": bool(supporter)})

    def _own(self, qs):
        """The player's threads (none yet: an empty list), or None when the id or key is wrong."""
        pid, key = qs.get("player_id", ""), qs.get("player_key", "")
        if not PID.match(pid) or not KEY.match(key):
            return None
        own, _, _ = q("SELECT * FROM threads WHERE player_id = ? ORDER BY updated DESC", (pid,))
        kh = sha256(key)
        return None if any(t["key_hash"] != kh for t in own) else own

    def get_thread(self, qs):
        own = self._own(qs)
        if own is None:
            return self._json({"error": "bad_identity"}, 403)
        channel = channel_of(qs.get("channel"))
        pid = qs["player_id"]
        try:
            since = int(qs.get("since", "0") or 0)
        except ValueError:
            since = 0
        th = next((t for t in own if t["channel"] == channel), None) if channel else (own[0] if own else None)
        if channel:
            rows, _, _ = q("SELECT id, channel, sender, kind, topic, text, ts FROM messages WHERE player_id = ? AND channel = ? AND id > ? ORDER BY id LIMIT 300",
                           (pid, channel, since))
            if th and th["unread_player"] > 0:
                q("UPDATE threads SET unread_player = 0 WHERE player_id = ? AND channel = ?", (pid, channel))
        else:
            # a client from before the split: both channels in one list
            rows, _, _ = q("SELECT id, channel, sender, kind, topic, text, ts FROM messages WHERE player_id = ? AND id > ? ORDER BY id LIMIT 300",
                           (pid, since))
            if any(t["unread_player"] > 0 for t in own):
                q("UPDATE threads SET unread_player = 0 WHERE player_id = ?", (pid,))
        return self._json({"ok": True, "channel": channel or "all", "messages": rows, "status": th["status"] if th else "open",
                           "exists": th is not None, "supporter": any(t["supporter"] for t in own)})

    def get_status(self, qs):
        own = self._own(qs)
        if own is None:
            return self._json({"ok": True, "unread": 0, "exists": False})
        channels = {}
        for ch in CHANNELS:
            t = next((x for x in own if x["channel"] == ch), None)
            channels[ch] = {"unread": t["unread_player"] if t else 0, "exists": t is not None, "status": t["status"] if t else ""}
        channel = channel_of(qs.get("channel"))
        if channel:
            return self._json({"ok": True, "unread": channels[channel]["unread"], "exists": channels[channel]["exists"], "channels": channels})
        return self._json({"ok": True, "unread": sum(c["unread"] for c in channels.values()), "exists": bool(own), "channels": channels})

    # ---------------------------------------------------------- desk side
    def admin_threads(self, qs):
        flt = qs.get("filter", "all")
        # desk apps from before the split ask for filter=letters
        channel = channel_of(qs.get("channel")) or {"letters": "letter", "chats": "chat"}.get(flt, "")
        opened = "t.status = 'open'"
        where = {"all": opened, "open": opened, "letters": opened, "chats": opened,
                 "supporter": "t.status = 'open' AND t.supporter = 1", "unread": "t.unread_dev > 0",
                 "closed": "t.status = 'closed'"}.get(flt, "1 = 1")
        args = ()
        if channel:
            where += " AND t.channel = ?"
            args = (channel,)
        rows, _, _ = q(f"""SELECT t.player_id, t.channel, t.name, t.supporter, t.status, t.updated, t.unread_dev,
            (SELECT text FROM messages m WHERE m.player_id = t.player_id AND m.channel = t.channel ORDER BY id DESC LIMIT 1) AS last_text,
            (SELECT sender FROM messages m WHERE m.player_id = t.player_id AND m.channel = t.channel ORDER BY id DESC LIMIT 1) AS last_sender
            FROM threads t WHERE {where} ORDER BY t.updated DESC LIMIT 300""", args)
        per, _, _ = q("SELECT channel, COUNT(*) AS threads, COALESCE(SUM(unread_dev), 0) AS unread FROM threads WHERE status = 'open' GROUP BY channel")
        totals = {"threads": 0, "unread": 0}
        for ch in CHANNELS:
            totals[ch] = {"threads": 0, "unread": 0}
        for r in per:
            if r["channel"] in CHANNELS:
                totals[r["channel"]] = {"threads": r["threads"], "unread": r["unread"]}
                totals["threads"] += r["threads"]
                totals["unread"] += r["unread"]
        return self._json({"ok": True, "channel": channel or "all", "threads": rows, "totals": totals})

    def admin_thread(self, qs):
        pid = qs.get("player_id", "")
        channel = channel_of(qs.get("channel"))
        allt, _, _ = q("SELECT player_id, channel, name, supporter, steam_id, status, meta, created, updated, unread_dev FROM threads WHERE player_id = ? ORDER BY updated DESC", (pid,))
        th = next((t for t in allt if t["channel"] == channel), None) if channel else (allt[0] if allt else None)
        if not th:
            return self._json({"error": "not_found"}, 404)
        if not th["meta"]:
            th["meta"] = next((t["meta"] for t in allt if t["meta"]), "")   # chat lines carry no system info
        rows, _, _ = q("SELECT id, channel, sender, kind, topic, text, ts FROM messages WHERE player_id = ? AND channel = ? ORDER BY id LIMIT 1000", (pid, th["channel"]))
        if th["unread_dev"] > 0:
            q("UPDATE threads SET unread_dev = 0 WHERE player_id = ? AND channel = ?", (pid, th["channel"]))
        others = [{"channel": t["channel"], "status": t["status"], "unread_dev": t["unread_dev"], "updated": t["updated"]}
                  for t in allt if t["channel"] != th["channel"]]
        return self._json({"ok": True, "thread": th, "messages": rows, "others": others})

    def admin_reply(self, b):
        if not isinstance(b, dict):
            return self._json({"error": "bad_json"}, 400)
        pid, text = str(b.get("player_id", "")), str(b.get("text", "")).strip()
        if not text or len(text) > MAX_TEXT * 2:
            return self._json({"error": "bad_text"}, 400)
        channel = channel_of(b.get("channel"))
        if not channel:
            # desk apps from before the split: answer where the player wrote last
            last = q("SELECT channel FROM threads WHERE player_id = ? ORDER BY updated DESC LIMIT 1", (pid,), one=True)
            if not last:
                return self._json({"error": "not_found"}, 404)
            channel = last["channel"]
        now = int(time.time() * 1000)
        _, _, changes = q("UPDATE threads SET updated = ?, unread_player = unread_player + 1, status = 'open' WHERE player_id = ? AND channel = ?", (now, pid, channel))
        if not changes:
            return self._json({"error": "not_found"}, 404)
        _, last, _ = q("INSERT INTO messages (player_id, channel, sender, kind, topic, text, ts) VALUES (?, ?, 'dev', 'reply', '', ?, ?)", (pid, channel, text, now))
        return self._json({"ok": True, "id": last, "ts": now, "channel": channel})

    def admin_delete(self, b):
        b = b if isinstance(b, dict) else {}
        pid = str(b.get("player_id", ""))
        channel = channel_of(b.get("channel"))
        if channel:
            q("DELETE FROM messages WHERE player_id = ? AND channel = ?", (pid, channel))
            q("DELETE FROM threads WHERE player_id = ? AND channel = ?", (pid, channel))
        else:
            q("DELETE FROM messages WHERE player_id = ?", (pid,))
            q("DELETE FROM threads WHERE player_id = ?", (pid,))
        return self._json({"ok": True})

    def admin_status(self, b):
        if not isinstance(b, dict) or b.get("status") not in ("open", "closed"):
            return self._json({"error": "bad_status"}, 400)
        pid = str(b.get("player_id", ""))
        channel = channel_of(b.get("channel"))
        if channel:
            q("UPDATE threads SET status = ? WHERE player_id = ? AND channel = ?", (b["status"], pid, channel))
        else:
            q("UPDATE threads SET status = ? WHERE player_id = ?", (b["status"], pid))
        return self._json({"ok": True})


def main():
    global ARGS, DB
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8787)
    ap.add_argument("--admin-token", default="")
    ap.add_argument("--db", default=str(HERE / "support_dev.sqlite"))
    ap.add_argument("--quiet", action="store_true")
    ARGS = ap.parse_args()
    if not ARGS.admin_token:
        raise SystemExit("--admin-token is required (the desk app signs in with it)")
    DB = open_db(ARGS.db)
    srv = ThreadingHTTPServer((ARGS.host, ARGS.port), Handler)
    print(f"hemoworks support dev server on http://{ARGS.host}:{ARGS.port}  db={ARGS.db}", flush=True)
    srv.serve_forever()


if __name__ == "__main__":
    main()
