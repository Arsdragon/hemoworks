extends SupportClient
## Only chat gets a fresh web API ticket. The ticket exists in memory until
## completion, timeout or panel close. Never follow a redirect with a ticket.
const Bridge = preload("res://scripts/ui/steam_bridge.gd")
const SERVICE := "hemoworks-support"
const TICKET_TIMEOUT := 8.0
const MAX_TICKET := 2560
var _steam: Object
var _ticket := 0
var _pending := {}
var _done: Callable
var _timer: Timer
var _posted := false
var _url := ""


static func available() -> bool:
	if OS.has_feature("steam"):
		return Bridge.chat_client() != null and trusted_url()
	return local_preview() and SupportClient.is_supporter()


static func local_preview() -> bool:
	return OS.is_debug_build() and (SupportClient.endpoint().begins_with("http://127.0.0.1:") \
		or SupportClient.endpoint().begins_with("http://localhost:"))


static func trusted_url() -> bool:
	var configured := str(SupportClient.config().get("endpoint", "")).strip_edges().trim_suffix("/")
	return configured.begins_with("https://") and SupportClient.endpoint() == configured


func _request(path: String, method: int, payload: Dictionary, done: Callable) -> void:
	if path != "/v1/messages" or method != HTTPClient.METHOD_POST or payload.get("channel", "") != "chat":
		super(path, method, payload, done)
		return
	if not OS.has_feature("steam") and local_preview():
		super(path, method, payload, done)
		return
	_begin(Bridge.chat_client(), payload, done)


func _begin(api: Object, payload: Dictionary, done: Callable) -> void:
	if api == null or not trusted_url() or _steam != null:
		done.call(false, {}, "steam_unavailable")
		return
	_steam = api
	_url = endpoint()
	_done = done
	_pending = payload.duplicate()
	_pending.erase("supporter")
	_pending.erase("meta")
	_steam.connect("get_ticket_for_web_api", _on_ticket)
	_ticket = int(_steam.call("getAuthTicketForWebApi", SERVICE))
	if _ticket <= 0:
		_finish(false, {}, "steam_unavailable")
		return
	_timer = Timer.new()
	_timer.one_shot = true
	_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_timer.timeout.connect(_finish.bind(false, {}, "steam_unavailable"))
	add_child(_timer)
	_timer.start(TICKET_TIMEOUT)


func _on_ticket(handle: int, result: int, size: int, data: PackedByteArray) -> void:
	if _ticket == 0 or handle != _ticket or _posted:
		return
	if result != 1 or size <= 0 or size > MAX_TICKET or data.size() < size \
			or not trusted_url() or endpoint() != _url:
		_finish(false, {}, "steam_unavailable")
		return
	_posted = true
	_timer.stop()
	var body := _pending
	_pending = {}
	body["steam_ticket"] = data.slice(0, size).hex_encode()
	_post_ticket(body)


func _post_ticket(body: Dictionary) -> void:
	var http := HTTPRequest.new()
	http.timeout = TIMEOUT
	http.max_redirects = 0
	http.body_size_limit = 64 * 1024
	http.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(http)
	http.request_completed.connect(func(result: int, status: int, _headers: PackedStringArray, bytes: PackedByteArray):
		http.queue_free()
		if result != HTTPRequest.RESULT_SUCCESS:
			_finish(false, {}, "offline")
			return
		var answer = JSON.parse_string(bytes.get_string_from_utf8()) if not bytes.is_empty() else null
		if status >= 200 and status < 300 and answer is Dictionary and answer.get("ok", false) == true:
			_finish(true, answer, "")
		else:
			var code := str(answer.get("error", "")) if answer is Dictionary else ""
			_finish(false, {}, code if code in ["rate_limited","not_supporter","too_long"] else "steam_unavailable"))
	var headers := PackedStringArray(["Content-Type: application/json"])
	var address := ipv4_url(http, _url + "/v1/messages", headers)
	var err := http.request(address, headers, HTTPClient.METHOD_POST, JSON.stringify(body))
	if err != OK:
		http.queue_free()
		_finish(false, {}, "offline")


func _finish(ok: bool, reply: Dictionary, reason: String) -> void:
	var done := _done
	_release()
	if done.is_valid():
		done.call(ok, reply, reason)


func _exit_tree() -> void:
	_release()


func _release() -> void:
	if _timer != null:
		_timer.stop()
		_timer.queue_free()
		_timer = null
	if is_instance_valid(_steam):
		if _steam.is_connected("get_ticket_for_web_api", _on_ticket):
			_steam.disconnect("get_ticket_for_web_api", _on_ticket)
		if _ticket > 0:
			_steam.call("cancelAuthTicket", _ticket)
	_steam = null
	_ticket = 0
	_posted = false
	_url = ""
	_done = Callable()
	_pending = {}
