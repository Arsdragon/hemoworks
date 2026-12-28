extends RefCounted
## Optional GodotSteam 4 integration. There is no SDK or Steam App ID in a
## public export. Only the staged desktop presets get the "steam" feature.
## Configure GodotSteam for manual initialization and embedded callbacks.
static var _started := false
static var _client: Object
static var _user := 0
static var _app := 0
static var _ready_for_stats := false
static var _pending := {}
static var _allowed := {}


static func start() -> void:
	if _started or not OS.has_feature("steam"):
		return
	_started = true
	var cfg := SupportClient.config()
	if not OS.get_cmdline_user_args().is_empty():
		cfg["supporter_dlc_app_id"] = 0
		return
	var api := Engine.get_singleton("Steam") if Engine.has_singleton("Steam") else null
	var online := _init_client(api, int(cfg.get("steam_app_id", 0)), int(cfg.get("supporter_dlc_app_id", 0)))
	if not online:
		# SupportClient also reads this in memory. Do not call Apps on a
		# singleton that loaded but couldn't contact a matching Steam client.
		cfg["supporter_dlc_app_id"] = 0
	if not _use_saves(_user if online else 0):
		# Never fall back to a different user's save slots on disk errors.
		_client = null
		cfg["supporter_dlc_app_id"] = 0
		push_error("Cannot open the Steam save directory.")
		(Engine.get_main_loop() as SceneTree).quit(1)
		return
	if online:
		_setup_achievements()


## The staged build boots in a neutral directory. Steam's launch options do
## not set a user ID. Resolve it via the loaded SDK before showing the menu,
## then reload *all* user data, including the support identity and manual slots.
static func _use_saves(account: int) -> bool:
	if account < 0:
		return false
	var root := (Engine.get_main_loop() as SceneTree).root
	var game = root.get_node("Game")
	var meta = root.get_node("Meta")
	var boot_lock := ProjectSettings.globalize_path(game.SESSION_LOCK)
	var folder := "HEMOWORKS/steam/" + (str(account) if account > 0 else "guest")
	ProjectSettings.set_setting("application/config/custom_user_dir_name", folder)
	var path := OS.get_user_data_dir().replace("\\", "/")
	if not path.ends_with("/" + folder) or DirAccess.make_dir_recursive_absolute(path) != OK:
		return false
	var session := ProjectSettings.globalize_path(game.SESSION_LOCK)
	game.crashed_last_time = FileAccess.file_exists(session)
	# Never attach a log from the shared bootstrap process to a player letter.
	game.crash_log_path = ""
	if boot_lock != session and FileAccess.file_exists(boot_lock):
		var lock := FileAccess.open(session, FileAccess.WRITE)
		if lock == null:
			return false
		lock.store_string(Time.get_datetime_string_from_system())
		lock.close()
		DirAccess.remove_absolute(boot_lock)
	var empty = game.get_script().new()
	game.settings = empty.settings.duplicate(true)
	empty.free()
	game.load_settings()
	meta.load_profile()
	return true


static func _init_client(api: Object, game_id: int, dlc: int) -> bool:
	if api == null or game_id <= 0 or game_id == dlc or dlc < 0:
		return false
	for method: String in ["steamInitEx", "getAppID", "getSteamID", "isDLCInstalled"]:
		if not api.has_method(method):
			return false
	var result = api.call("steamInitEx", game_id, true)
	if not result is Dictionary or int(result.get("status", -1)) != 0:
		return false
	if int(api.call("getAppID")) != game_id:
		return false
	_user = int(api.call("getSteamID"))
	if _user <= 0:
		return false
	_client = api
	_app = game_id
	return true


static func _setup_achievements() -> void:
	for method: String in ["getAchievement", "setAchievement", "storeStats", "requestUserStats"]:
		if not _client.has_method(method):
			return
	if not _client.has_signal("user_stats_received"):
		return
	var definitions = JSON.parse_string(FileAccess.get_file_as_string("res://data/achievements.json"))
	if not definitions is Dictionary:
		return
	_allowed = definitions.get("achievements", {})
	var path := "user://achievements.json"
	if FileAccess.file_exists(path):
		var saved = JSON.parse_string(FileAccess.get_file_as_string(path))
		if saved is Dictionary and saved.get("unlocked") is Dictionary:
			for key in saved.unlocked:
				if _allowed.has(key):
					_pending[key] = true
	_client.connect("user_stats_received", _on_stats)
	_client.call("requestUserStats", _user)


static func _on_stats(game_id: int, result: int, user_id: int) -> void:
	if _client == null or game_id != _app or user_id != _user or result != 1:
		return
	_ready_for_stats = true
	_flush()


static func unlock(id: String) -> void:
	if _client == null or not _allowed.has(id):
		return
	_pending[id] = true
	_flush()


static func _flush() -> void:
	if not _ready_for_stats or _pending.is_empty() or int(_client.call("getSteamID")) != _user:
		return
	var changed: Array[String] = []
	for key: String in _pending.keys():
		var state = _client.call("getAchievement", key)
		if not state is Dictionary or state.get("ret", false) != true:
			continue
		if state.get("achieved", false) == true:
			_pending.erase(key)
		elif _client.call("setAchievement", key) == true:
			changed.append(key)
	if not changed.is_empty() and _client.call("storeStats") == true:
		for key in changed:
			_pending.erase(key)


static func guest() -> bool:
	return OS.has_feature("steam") and _client == null


static func chat_client() -> Object:
	if _client == null or _app <= 0 or int(_client.call("getSteamID")) != _user:
		return null
	var dlc := int(SupportClient.config().get("supporter_dlc_app_id", 0))
	if dlc <= 0 or dlc == _app or not _client.call("isDLCInstalled", dlc):
		return null
	for method: String in ["getAuthTicketForWebApi", "cancelAuthTicket"]:
		if not _client.has_method(method):
			return null
	return _client if _client.has_signal("get_ticket_for_web_api") else null
