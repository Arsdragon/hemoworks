// HEMOWORKS support server: a Cloudflare Worker with a D1 database (see README.md).
// Every player has up to two separate threads (channels):
//   letter  letters anyone can send, answered by the developer
//   chat    the live chat of Supporter DLC owners
// The developer's desk app lists the threads, reads them and replies with the ADMIN_TOKEN.
//
// Player API   POST /v1/messages   {player_id, player_key, channel: letter|chat, topic, text, name, meta, supporter, steam_ticket}
//                                  (clients from before the split send kind: letter|chat instead of channel)
//              GET  /v1/thread?player_id=&player_key=&channel=letter|chat&since=<message id>
//                                  (no channel: both channels in one list, as before the split)
//              GET  /v1/status?player_id=&player_key=[&channel=]
//                                  -> {unread (that channel, or both), exists, channels: {letter: {unread, exists, status}, chat: {...}}}
// Desk API     (Authorization: Bearer <ADMIN_TOKEN>)
//              GET  /admin/threads?channel=letter|chat|all&filter=all|supporter|unread|closed
//              GET  /admin/thread?player_id=&channel=     (no channel: the thread updated last)
//              POST /admin/reply   {player_id, channel, text}       (no channel: the thread updated last)
//              POST /admin/status  {player_id, channel, status: open|closed}   (no channel: both threads)
//              POST /admin/delete  {player_id}            (a player asked to erase their data: both threads)
//
// Chat requires fresh verification of the Supporter DLC. Letters always work independently.
//   secrets STEAM_WEB_API_KEY (publisher key), vars STEAM_APP_ID, SUPPORTER_DLC_ID.

const CHANNELS = ["letter", "chat"];
const LIMITS = { letter: 5, chat: 80, ip: 200 };   // per day
const MAX_TEXT = 2000;
const MAX_META = 6000;

export default {
	async fetch(request, env) {
		try {
			return await route(request, env);
		} catch (err) {
			console.error("Support request failed");
			return json({ error: "server_error" }, 500);
		}
	},
};

async function route(request, env) {
	const url = new URL(request.url);
	const path = url.pathname.replace(/\/+$/, "") || "/";
	if (path === "/" || path === "/health") return json({ ok: true, service: "hemoworks-support", channels: CHANNELS });
	if (path.startsWith("/admin/")) {
		if (!adminOk(request, env)) return json({ error: "unauthorized" }, 401);
		if (path === "/admin/threads" && request.method === "GET") return adminThreads(env, url);
		if (path === "/admin/thread" && request.method === "GET") return adminThread(env, url);
		if (path === "/admin/reply" && request.method === "POST") return adminReply(env, await body(request));
		if (path === "/admin/status" && request.method === "POST") return adminStatus(env, await body(request));
		if (path === "/admin/delete" && request.method === "POST") return adminDelete(env, await body(request));
		return json({ error: "not_found" }, 404);
	}
	if (path === "/v1/messages" && request.method === "POST") return postMessage(request, env, await body(request));
	if (path === "/v1/thread" && request.method === "GET") return getThread(env, url);
	if (path === "/v1/status" && request.method === "GET") return getStatus(env, url);
	return json({ error: "not_found" }, 404);
}

function channelOf(value) {
	return CHANNELS.includes(value) ? value : "";
}

// ------------------------------------------------------------------ player side

async function postMessage(request, env, b) {
	if (!b) return json({ error: "bad_json" }, 400);
	const pid = String(b.player_id || "");
	const key = String(b.player_key || "");
	if (!/^[a-f0-9]{32}$/.test(pid) || !/^[a-f0-9]{64}$/.test(key)) return json({ error: "bad_identity" }, 400);
	// clients from before the split send only kind (letter | chat), and that is the channel
	const channel = channelOf(b.channel) || (b.kind === "chat" ? "chat" : "letter");
	const text = String(b.text || "").trim();
	if (text.length < 2) return json({ error: "empty" }, 400);
	if (text.length > MAX_TEXT) return json({ error: "too_long", max: MAX_TEXT }, 400);
	const topic = channel === "letter" ? String(b.topic || "").slice(0, 40) : "";
	let meta = "";
	if (b.meta && typeof b.meta === "object") meta = JSON.stringify(b.meta).slice(0, MAX_META);

	const now = Date.now();
	const keyHash = await sha256(key);
	const own = (await env.DB.prepare("SELECT * FROM threads WHERE player_id = ?").bind(pid).all()).results || [];
	if (own.some((t) => t.key_hash !== keyHash)) return json({ error: "bad_identity" }, 403);
	const named = own.find((t) => t.name);
	const name = String(b.name || "").trim().slice(0, 40) || (named ? named.name : "");

	let supporter = own.some((t) => t.supporter && t.steam_id) ? 1 : 0;
	let steamId = (own.find((t) => t.steam_id) || { steam_id: "" }).steam_id;

	const day = Math.floor(now / 86400000);
	const ip = request.headers.get("CF-Connecting-IP") || "unknown";
	const ipHash = (await sha256(`${ip}:${day}:${env.ADMIN_TOKEN || ""}`)).slice(0, 16);   // never store raw addresses
	if (!(await take(env, `ip:${ipHash}:${day}`, LIMITS.ip, day))) return json({ error: "rate_limited" }, 429);
	if (channel === "chat") {
		// An old badge or a client-provided boolean is never authorization.
		const check = await supporterCheck(env, b.steam_ticket);
		if (check.unavailable) return json({ error: "steam_unavailable" }, 503);
		if (!check.owns || (steamId && steamId !== check.steam_id))
			return json({ error: "not_supporter" }, 403);
		const proof = await sha256(b.steam_ticket.toLowerCase());
		// Reuse the D1 per-day buckets. Store only a short-lived digest.
		if (!(await take(env, "ticket:" + proof, 1, day)))
			return json({ error: "not_supporter" }, 403);
		steamId = check.steam_id;
		supporter = 1;
	}
	if (!(await take(env, `${pid}:${channel}:${day}`, LIMITS[channel], day))) return json({ error: "rate_limited" }, 429);

	const res = await env.DB.batch([
		env.DB.prepare(
			`INSERT INTO threads (player_id, channel, key_hash, name, supporter, steam_id, meta, created, updated, unread_dev)
			 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?8, 1)
			 ON CONFLICT(player_id, channel) DO UPDATE SET
				name = CASE WHEN excluded.name <> '' THEN excluded.name ELSE threads.name END,
				meta = CASE WHEN excluded.meta <> '' THEN excluded.meta ELSE threads.meta END,
				updated = excluded.updated, unread_dev = threads.unread_dev + 1, status = 'open'`
		).bind(pid, channel, keyHash, name, supporter, steamId, meta, now),
		// the Supporter mark and the Steam id belong to the player, so both threads get them
		env.DB.prepare("UPDATE threads SET supporter = ?, steam_id = ? WHERE player_id = ?").bind(supporter, steamId, pid),
		env.DB.prepare(
			"INSERT INTO messages (player_id, channel, sender, kind, topic, text, ts) VALUES (?, ?, 'player', ?, ?, ?, ?)"
		).bind(pid, channel, channel, topic, text, now),
	]);
	return json({ ok: true, id: res[2].meta.last_row_id, ts: now, channel, supporter: !!supporter });
}

async function getThread(env, url) {
	const own = await ownThreads(env, url);
	if (!own) return json({ error: "bad_identity" }, 403);
	const channel = channelOf(url.searchParams.get("channel"));
	const since = parseInt(url.searchParams.get("since") || "0", 10) || 0;
	const pid = url.searchParams.get("player_id");
	const thread = channel ? own.find((t) => t.channel === channel) : own[0];
	let rows;
	if (channel) {
		rows = await env.DB.prepare(
			"SELECT id, channel, sender, kind, topic, text, ts FROM messages WHERE player_id = ? AND channel = ? AND id > ? ORDER BY id LIMIT 300"
		).bind(pid, channel, since).all();
		if (thread && thread.unread_player > 0)
			await env.DB.prepare("UPDATE threads SET unread_player = 0 WHERE player_id = ? AND channel = ?").bind(pid, channel).run();
	} else {
		// a client from before the split: both channels in one list
		rows = await env.DB.prepare(
			"SELECT id, channel, sender, kind, topic, text, ts FROM messages WHERE player_id = ? AND id > ? ORDER BY id LIMIT 300"
		).bind(pid, since).all();
		if (own.some((t) => t.unread_player > 0))
			await env.DB.prepare("UPDATE threads SET unread_player = 0 WHERE player_id = ?").bind(pid).run();
	}
	return json({
		ok: true, channel: channel || "all", messages: rows.results || [],
		status: thread ? thread.status : "open", exists: !!thread, supporter: own.some((t) => t.supporter),
	});
}

async function getStatus(env, url) {
	const own = await ownThreads(env, url);
	if (!own) return json({ ok: true, unread: 0, exists: false });
	const channels = {};
	let total = 0;
	for (const ch of CHANNELS) {
		const t = own.find((x) => x.channel === ch);
		channels[ch] = { unread: t ? t.unread_player : 0, exists: !!t, status: t ? t.status : "" };
		total += channels[ch].unread;
	}
	const channel = channelOf(url.searchParams.get("channel"));
	if (channel) return json({ ok: true, unread: channels[channel].unread, exists: channels[channel].exists, channels });
	return json({ ok: true, unread: total, exists: own.length > 0, channels });
}

// The player's threads (none yet: an empty list), or null when the id or key is wrong.
async function ownThreads(env, url) {
	const pid = url.searchParams.get("player_id") || "";
	const key = url.searchParams.get("player_key") || "";
	if (!/^[a-f0-9]{32}$/.test(pid) || !/^[a-f0-9]{64}$/.test(key)) return null;
	const own = (await env.DB.prepare("SELECT * FROM threads WHERE player_id = ? ORDER BY updated DESC").bind(pid).all()).results || [];
	const keyHash = await sha256(key);
	if (own.some((t) => t.key_hash !== keyHash)) return null;
	return own;
}

// ------------------------------------------------------------------ desk side

async function adminThreads(env, url) {
	const filter = url.searchParams.get("filter") || "all";
	// desk apps from before the split ask for filter=letters
	const channel = channelOf(url.searchParams.get("channel")) || (filter === "letters" ? "letter" : filter === "chats" ? "chat" : "");
	const open = "t.status = 'open'";
	let where = {
		all: open, open, letters: open, chats: open,
		supporter: "t.status = 'open' AND t.supporter = 1",
		unread: "t.unread_dev > 0",
		closed: "t.status = 'closed'",
	}[filter] || "1 = 1";
	if (channel) where += " AND t.channel = ?";
	const stmt = env.DB.prepare(
		`SELECT t.player_id, t.channel, t.name, t.supporter, t.status, t.updated, t.unread_dev,
			(SELECT text FROM messages m WHERE m.player_id = t.player_id AND m.channel = t.channel ORDER BY id DESC LIMIT 1) AS last_text,
			(SELECT sender FROM messages m WHERE m.player_id = t.player_id AND m.channel = t.channel ORDER BY id DESC LIMIT 1) AS last_sender
		 FROM threads t WHERE ${where} ORDER BY t.updated DESC LIMIT 300`
	);
	const rows = await (channel ? stmt.bind(channel) : stmt).all();
	const per = await env.DB.prepare(
		"SELECT channel, COUNT(*) AS threads, COALESCE(SUM(unread_dev), 0) AS unread FROM threads WHERE status = 'open' GROUP BY channel"
	).all();
	const totals = { threads: 0, unread: 0 };
	for (const ch of CHANNELS) totals[ch] = { threads: 0, unread: 0 };
	for (const r of per.results || []) {
		if (!totals[r.channel]) continue;
		totals[r.channel] = { threads: r.threads, unread: r.unread };
		totals.threads += r.threads;
		totals.unread += r.unread;
	}
	return json({ ok: true, channel: channel || "all", threads: rows.results || [], totals });
}

async function adminThread(env, url) {
	const pid = url.searchParams.get("player_id") || "";
	const channel = channelOf(url.searchParams.get("channel"));
	const all = (await env.DB.prepare(
		"SELECT player_id, channel, name, supporter, steam_id, status, meta, created, updated, unread_dev FROM threads WHERE player_id = ? ORDER BY updated DESC"
	).bind(pid).all()).results || [];
	const thread = channel ? all.find((t) => t.channel === channel) : all[0];
	if (!thread) return json({ error: "not_found" }, 404);
	if (!thread.meta) thread.meta = (all.find((t) => t.meta) || { meta: "" }).meta;   // chat lines carry no system info
	const rows = await env.DB.prepare(
		"SELECT id, channel, sender, kind, topic, text, ts FROM messages WHERE player_id = ? AND channel = ? ORDER BY id LIMIT 1000"
	).bind(pid, thread.channel).all();
	if (thread.unread_dev > 0)
		await env.DB.prepare("UPDATE threads SET unread_dev = 0 WHERE player_id = ? AND channel = ?").bind(pid, thread.channel).run();
	const others = all.filter((t) => t !== thread).map((t) => ({ channel: t.channel, status: t.status, unread_dev: t.unread_dev, updated: t.updated }));
	return json({ ok: true, thread, messages: rows.results || [], others });
}

async function adminReply(env, b) {
	if (!b) return json({ error: "bad_json" }, 400);
	const pid = String(b.player_id || "");
	const text = String(b.text || "").trim();
	if (!text || text.length > MAX_TEXT * 2) return json({ error: "bad_text" }, 400);
	let channel = channelOf(b.channel);
	if (!channel) {
		// desk apps from before the split: answer where the player wrote last
		const last = await env.DB.prepare("SELECT channel FROM threads WHERE player_id = ? ORDER BY updated DESC LIMIT 1").bind(pid).first();
		if (!last) return json({ error: "not_found" }, 404);
		channel = last.channel;
	}
	const now = Date.now();
	const ok = await env.DB.prepare(
		"UPDATE threads SET updated = ?, unread_player = unread_player + 1, status = 'open' WHERE player_id = ? AND channel = ?"
	).bind(now, pid, channel).run();
	if (!ok.meta.changes) return json({ error: "not_found" }, 404);
	const res = await env.DB.prepare(
		"INSERT INTO messages (player_id, channel, sender, kind, topic, text, ts) VALUES (?, ?, 'dev', 'reply', '', ?, ?)"
	).bind(pid, channel, text, now).run();
	return json({ ok: true, id: res.meta.last_row_id, ts: now, channel });
}

async function adminDelete(env, b) {
	const pid = String((b && b.player_id) || "");
	const channel = channelOf(b && b.channel);
	if (channel) {
		await env.DB.batch([
			env.DB.prepare("DELETE FROM messages WHERE player_id = ? AND channel = ?").bind(pid, channel),
			env.DB.prepare("DELETE FROM threads WHERE player_id = ? AND channel = ?").bind(pid, channel),
		]);
	} else {
		await env.DB.batch([
			env.DB.prepare("DELETE FROM messages WHERE player_id = ?").bind(pid),
			env.DB.prepare("DELETE FROM threads WHERE player_id = ?").bind(pid),
		]);
	}
	return json({ ok: true });
}

async function adminStatus(env, b) {
	if (!b || !["open", "closed"].includes(b.status)) return json({ error: "bad_status" }, 400);
	const pid = String(b.player_id || "");
	const channel = channelOf(b.channel);
	if (channel) await env.DB.prepare("UPDATE threads SET status = ? WHERE player_id = ? AND channel = ?").bind(b.status, pid, channel).run();
	else await env.DB.prepare("UPDATE threads SET status = ? WHERE player_id = ?").bind(b.status, pid).run();
	return json({ ok: true });
}

// ------------------------------------------------------------------ helpers

async function supporterCheck(env, ticket) {
	const game = String(env.STEAM_APP_ID || "");
	const dlc = String(env.SUPPORTER_DLC_ID || "");
	const valid = (id) => /^[1-9][0-9]{0,9}$/.test(id) && Number(id) <= 4294967295;
	if (!env.STEAM_WEB_API_KEY || !valid(game) || !valid(dlc) || game === dlc)
		return { unavailable: true };
	if (typeof ticket !== "string" || !/^(?:[a-f0-9]{2}){1,2560}$/i.test(ticket))
		return { owns: false };
	const request = async (path, params) => {
		const url = new URL("https://partner.steam-api.com/" + path + "/");
		url.search = new URLSearchParams({ key: env.STEAM_WEB_API_KEY, ...params });
		const answer = await fetch(url, { redirect: "error", signal: AbortSignal.timeout(4500) });
		if (!answer.ok) throw Error("Steam unavailable");
		return answer.json();
	};
	try {
		const auth = await request("ISteamUserAuth/AuthenticateUserTicket/v1", {
			appid: game, ticket, identity: "hemoworks-support",
		});
		const player = auth?.response?.params;
		if (player?.result !== "OK" || typeof player.steamid !== "string" || !/^[1-9][0-9]{16}$/.test(player.steamid))
			return { owns: false };
		const dlcInfo = await request("ISteamUser/CheckAppOwnership/v2", {
			steamid: player.steamid, appid: dlc,
		});
		return { owns: dlcInfo?.appownership?.ownsapp === true, steam_id: player.steamid };
	} catch {
		// URLs and exceptions can contain a ticket or publisher key. Never log them.
		return { unavailable: true };
	}
}

async function take(env, bucket, limit, day) {
	if (Math.random() < 0.02) await env.DB.prepare("DELETE FROM quota WHERE day < ?").bind(day - 1).run();
	const row = await env.DB.prepare(
		"INSERT INTO quota (bucket, n, day) VALUES (?, 1, ?) ON CONFLICT(bucket) DO UPDATE SET n = n + 1 RETURNING n"
	).bind(bucket, day).first();
	return row && row.n <= limit;
}

function adminOk(request, env) {
	const got = (request.headers.get("Authorization") || "").replace(/^Bearer\s+/i, "");
	const want = env.ADMIN_TOKEN || "";
	if (!want || got.length !== want.length) return false;
	let diff = 0;
	for (let i = 0; i < want.length; i++) diff |= got.charCodeAt(i) ^ want.charCodeAt(i);
	return diff === 0;
}

async function sha256(s) {
	const buf = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
	return [...new Uint8Array(buf)].map((x) => x.toString(16).padStart(2, "0")).join("");
}

async function body(request) {
	try { return await request.json(); } catch { return null; }
}

function json(obj, status = 200) {
	return new Response(JSON.stringify(obj), {
		status,
		headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
	});
}
