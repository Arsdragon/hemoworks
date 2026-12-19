class_name SupportClient
extends Node
## Talks to the HEMOWORKS support server (support/server: worker.js on Cloudflare, or dev_server.py).
## Every player gets a random id + secret key (user://support_id.json) on their first letter; the key
## proves the threads are theirs. A player has two separate threads (channels): "letter" (letters,
## open to everyone) and "chat" (the live chat, needs the Supporter DLC).
## Config: res://data/support.json ("endpoint"); debug builds also take -- --support-endpoint=URL
## and -- --supporter (pretend the DLC is owned).

signal sent(channel: String, ok: bool, error: String)
signal thread_loaded(channel: String, ok: bool, messages: Array, error: String)
signal status_loaded(unread: int)                  # replies not seen yet, both channels together
signal channels_loaded(unread: Dictionary)         # the same per channel: {"letter": n, "chat": n}

const CHANNELS := ["letter", "chat"]
const ID_PATH := "user://support_id.json"
const CONFIG_PATH := "res://data/support.json"
const TIMEOUT := 12.0

static var _config: Dictionary = {}
static var _last_unread := 0   # the unread count of the last answered status check (this session)

## The developer answered: support_reply once when the unread count rises (one sound per check, so
## at most once per poll). An offline check changes nothing.
static func note_unread(unread: int) -> void:
	if unread > _last_unread:
		Audio.play_sfx("support_reply")
	_last_unread = maxi(0, unread)

static func config() -> Dictionary:
	if _config.is_empty():
		_config = {"endpoint": "", "poll_seconds": 12, "supporter_dlc_app_id": 0}
		if FileAccess.file_exists(CONFIG_PATH):
			var d = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
			if typeof(d) == TYPE_DICTIONARY:
				_config.merge(d, true)
	return _config

static func endpoint() -> String:
	var url := str(config().get("endpoint", ""))
	# the developer's own machine can point any build at a test server with this file
	if FileAccess.file_exists("user://support_endpoint.txt"):
		var local := FileAccess.get_file_as_string("user://support_endpoint.txt").strip_edges()
		if local.begins_with("http"):
			url = local
	if OS.is_debug_build():
		for a in OS.get_cmdline_user_args():
			if str(a).begins_with("--support-endpoint="):
				url = str(a).trim_prefix("--support-endpoint=")
	return url.strip_edges().trim_suffix("/")

static func is_configured() -> bool:
	return endpoint().begins_with("http")

## Supporter DLC: through GodotSteam when it is in the build, otherwise never (debug: --supporter).
static func is_supporter() -> bool:
	if OS.is_debug_build() and "--supporter" in OS.get_cmdline_user_args():
		return true
	# local testing only: a flag file works when the build talks to a server on this machine
	if FileAccess.file_exists("user://dev_supporter") and endpoint().contains("127.0.0.1"):
		return true
	var dlc := int(config().get("supporter_dlc_app_id", 0))
	if dlc > 0 and Engine.has_singleton("Steam"):
		var steam = Engine.get_singleton("Steam")
		if steam.has_method("isDLCInstalled"):
			return bool(steam.call("isDLCInstalled", dlc))
	return false

static func has_identity() -> bool:
	return FileAccess.file_exists(ID_PATH)

static func identity() -> Dictionary:
	if FileAccess.file_exists(ID_PATH):
		var d = JSON.parse_string(FileAccess.get_file_as_string(ID_PATH))
		if typeof(d) == TYPE_DICTIONARY and str(d.get("player_id", "")).length() == 32 and str(d.get("player_key", "")).length() == 64:
			return d
	var c := Crypto.new()
	var d := {"player_id": c.generate_random_bytes(16).hex_encode(), "player_key": c.generate_random_bytes(32).hex_encode()}
	var f := FileAccess.open(ID_PATH, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(d))
	return d

## What a bug report needs, with the player's home folder blanked out of the log.
static func system_info(with_log: bool) -> Dictionary:
	var info := {
		"game": str(ProjectSettings.get_setting("application/config/version", "")),
		"build": "debug" if OS.is_debug_build() else "release",
		"os": OS.get_name() + " " + OS.get_version(),
		"gpu": RenderingServer.get_video_adapter_name(),
		"gpu_vendor": RenderingServer.get_video_adapter_vendor(),
		"screen": "%dx%d" % [DisplayServer.screen_get_size().x, DisplayServer.screen_get_size().y],
		"lang": str(Game.settings.get("lang", "")),
		"locale": OS.get_locale(),
	}
	if Game.sim != null:
		info["mode"] = str(Game.sim.mode)
		info["level"] = str(Game.sim.level_id)
		info["time"] = int(Game.sim.time)
	if with_log:
		info["log"] = _log_tail(60)
		if Game.crashed_last_time and Game.crash_log_path != "":
			info["crash_log"] = _log_tail(80, Game.crash_log_path)
	return info

static func _log_tail(lines: int, path: String = "user://logs/godot.log") -> String:
	if not FileAccess.file_exists(path):
		return ""
	var all := FileAccess.get_file_as_string(path).split("\n")
	var tail := "\n".join(all.slice(maxi(0, all.size() - lines)))
	for secret in [ProjectSettings.globalize_path("user://"), OS.get_environment("USERPROFILE"), OS.get_environment("HOME")]:
		if str(secret).length() > 3:
			tail = tail.replace(str(secret), "~").replace(str(secret).replace("\\", "/"), "~")
	return tail.right(4000)

# ------------------------------------------------------------------ requests

## Sends a letter (channel "letter", with a topic and optional system info) or a chat line ("chat").
func send(channel: String, topic: String, text: String, player_name: String, attach_info: bool) -> void:
	if not CHANNELS.has(channel):
		channel = "letter"
	if not is_configured():
		sent.emit(channel, false, "not_configured")
		return
	var id := identity()
	var payload := {
		"player_id": id["player_id"], "player_key": id["player_key"],
		# "kind" too, so a server from before the split still files the line correctly
		"channel": channel, "kind": channel, "topic": topic, "text": text, "name": player_name,
		"supporter": is_supporter(),
	}
	if attach_info:
		payload["meta"] = system_info(true)
	_request("/v1/messages", HTTPClient.METHOD_POST, payload, func(ok: bool, _data: Dictionary, err: String):
		sent.emit(channel, ok, err if not ok else ""))

## The messages of one channel newer than `since` (a message id). Reading it marks its replies seen.
func load_thread(channel: String, since: int = 0) -> void:
	if not is_configured():
		thread_loaded.emit(channel, false, [], "not_configured")
		return
	if not has_identity():
		thread_loaded.emit(channel, true, [], "")
		return
	var id := identity()
	var q := "/v1/thread?player_id=%s&player_key=%s&channel=%s&since=%d" % [id["player_id"], id["player_key"], channel, since]
	_request(q, HTTPClient.METHOD_GET, {}, func(ok: bool, data: Dictionary, err: String):
		var list: Array = []
		if ok:
			var raw = data.get("messages", [])
			# a server from before the split sends both channels and no channel field: a line's kind
			# names its channel, and a reply belongs to the player message right before it
			var guess := channel
			if typeof(raw) == TYPE_ARRAY:
				for m in raw:
					if typeof(m) != TYPE_DICTIONARY:
						continue
					var md: Dictionary = m
					var ch := str(md.get("channel", ""))
					if not CHANNELS.has(ch):
						var kind := str(md.get("kind", ""))
						ch = kind if CHANNELS.has(kind) else guess
						if str(md.get("sender", "")) == "player":
							guess = ch
					if ch == channel:
						list.append(md)
		thread_loaded.emit(channel, ok, list, err))

## Unread replies: status_loaded(total) and channels_loaded({letter, chat}). `quiet` skips the reply
## chime (the support window plays its own).
func load_status(quiet: bool = false) -> void:
	if not is_configured() or not has_identity():
		channels_loaded.emit({"letter": 0, "chat": 0})
		status_loaded.emit(0)
		return
	var id := identity()
	var q := "/v1/status?player_id=%s&player_key=%s" % [id["player_id"], id["player_key"]]
	_request(q, HTTPClient.METHOD_GET, {}, func(ok: bool, data: Dictionary, _err: String):
		var unread: int = int(data.get("unread", 0)) if ok else 0
		var per := {"letter": 0, "chat": 0}
		var chans = data.get("channels", null) if ok else null
		if typeof(chans) == TYPE_DICTIONARY:
			var cd: Dictionary = chans
			for ch in CHANNELS:
				var c = cd.get(ch, null)
				if typeof(c) == TYPE_DICTIONARY:
					var one: Dictionary = c
					per[ch] = int(one.get("unread", 0))
		else:
			per["letter"] = unread   # a server from before the split counts everything together
		if ok:
			if quiet:
				_last_unread = maxi(0, unread)
			else:
				note_unread(unread)
		channels_loaded.emit(per)
		status_loaded.emit(unread))

## Many home networks hand out IPv6 addresses that go nowhere, and Godot tries IPv6 first, so a
## request can hang until the timeout. Talk to the server over IPv4 when it has an IPv4 address,
## keeping its real name for TLS (SNI + certificate check) and the Host header.
static func ipv4_url(http: HTTPRequest, url: String, headers: PackedStringArray) -> String:
	var cut := url.find("://")
	if cut < 0 or url.left(cut) != "https":
		return url
	var rest := url.substr(cut + 3)
	var slash := rest.find("/")
	var host_port := rest if slash < 0 else rest.left(slash)
	var tail := "" if slash < 0 else rest.substr(slash)
	var host := host_port.get_slice(":", 0)
	if host.is_valid_ip_address():
		return url
	var v4 := IP.resolve_hostname(host, IP.TYPE_IPV4)
	if v4 == "":
		return url
	http.set_tls_options(TLSOptions.client(null, host))
	headers.append("Host: " + host_port)
	var port := "" if host_port.find(":") < 0 else ":" + host_port.get_slice(":", 1)
	return "https://" + v4 + port + tail


func _request(path: String, method: int, payload: Dictionary, done: Callable) -> void:
	var http := HTTPRequest.new()
	http.timeout = TIMEOUT
	add_child(http)
	http.request_completed.connect(func(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray):
		http.queue_free()
		var data = JSON.parse_string(body.get_string_from_utf8()) if body.size() > 0 else null
		var d: Dictionary = data if typeof(data) == TYPE_DICTIONARY else {}
		if result != HTTPRequest.RESULT_SUCCESS:
			done.call(false, d, "offline")
		elif code >= 200 and code < 300 and bool(d.get("ok", false)):
			done.call(true, d, "")
		else:
			done.call(false, d, str(d.get("error", "http_%d" % code))))
	var headers := PackedStringArray(["Content-Type: application/json"])
	var url := ipv4_url(http, endpoint() + path, headers)
	var err := http.request(url, headers, method, JSON.stringify(payload) if method == HTTPClient.METHOD_POST else "")
	if err != OK:
		http.queue_free()
		done.call(false, {}, "offline")
