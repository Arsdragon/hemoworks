extends Node
## Global app state: settings, current simulation, scene switching.

signal sim_started(sim)
signal settings_changed

const SETTINGS_PATH := "user://settings.json"
const WORLD_SCENE := "res://scenes/world.tscn"
const MENU_SCENE := "res://scenes/main.tscn"

## The running simulation (Sim node) or null when in menus.
var sim = null
## Parameters for the next world load: { "seed": int, "mode": "campaign"|"endless"|"sandbox", "load_path": "" }
var pending := {"seed": 0, "mode": "campaign", "load_path": "", "difficulty": "normal"}

var settings := {
	"lang": "ru",
	"vol_master": 0.8,
	"vol_music": 0.6,
	"vol_sfx": 0.8,
	"vol_ui": 0.7,
	"fullscreen": false,
	"high_contrast": false,
	"reduced_motion": false,
	"edge_scroll": false,
	"homeostasis_assist": false,
	"tutorial_done": false,
	"difficulty": "normal",
	"best_endless_wave": 0,
	"vsync": true,
	"max_fps": 0,
}

const SESSION_LOCK := "user://session.lock"
## True when the previous run ended without a clean exit (crash, killed process, power loss).
var crashed_last_time := false
## That run's log (Godot renames the previous godot.log when a new run starts).
var crash_log_path := ""

func _ready() -> void:
	_migrate_user_dir()
	load_settings()
	process_mode = Node.PROCESS_MODE_ALWAYS
	if OS.get_cmdline_user_args().is_empty():
		crashed_last_time = FileAccess.file_exists(SESSION_LOCK)
		if crashed_last_time:
			crash_log_path = _previous_log()
		var f := FileAccess.open(SESSION_LOCK, FileAccess.WRITE)
		if f != null:
			f.store_string(Time.get_datetime_string_from_system())

## A clean exit (menu, window close, Alt+F4) removes the lock.
func _exit_tree() -> void:
	if OS.get_cmdline_user_args().is_empty() and FileAccess.file_exists(SESSION_LOCK):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SESSION_LOCK))

func _previous_log() -> String:
	var dir := DirAccess.open("user://logs")
	if dir == null:
		return ""
	var best := ""
	var best_t := 0
	for f in dir.get_files():
		if f.begins_with("godot") and f.ends_with(".log") and f != "godot.log":
			var t := FileAccess.get_modified_time("user://logs/" + f)
			if t > best_t:
				best_t = t
				best = "user://logs/" + f
	return best

## Saves used to live in %APPDATA%/Godot/app_userdata/HEMOWORKS; the game now has its own folder
## (%APPDATA%/HEMOWORKS, project setting use_custom_user_dir). Copy the old files over once.
func _migrate_user_dir() -> void:
	if not bool(ProjectSettings.get_setting("application/config/use_custom_user_dir", false)):
		return
	if FileAccess.file_exists("user://settings.json"):
		return
	var old := OS.get_data_dir().path_join("Godot/app_userdata/HEMOWORKS")
	var dir := DirAccess.open(old)
	if dir == null:
		return
	for f in dir.get_files():
		if f.ends_with(".json") and not f.begins_with("qa_"):
			DirAccess.copy_absolute(old.path_join(f), OS.get_user_data_dir().path_join(f))

func register_sim(s) -> void:
	sim = s
	sim_started.emit(s)

func start_game(mode: String = "campaign", seed_value: int = 0, load_path: String = "", difficulty: String = "", level_id: String = "") -> void:
	if seed_value == 0:
		seed_value = randi() % 1000000 + 1
	if difficulty == "":
		difficulty = str(settings.get("difficulty", "normal"))
	pending = {"seed": seed_value, "mode": mode, "load_path": load_path, "difficulty": difficulty, "level": level_id}
	get_tree().paused = false
	get_tree().change_scene_to_file(WORLD_SCENE)

## Starts a campaign level (data/campaign.json) on its fixed map seed.
func start_level(level_id: String, difficulty: String = "") -> void:
	var l: Dictionary = Meta.level(level_id)
	start_game("campaign", int(l.get("seed", 0)), "", difficulty, level_id)

## Set before returning to the menu: the menu opens the campaign map right away.
var open_campaign_map := false

func go_to_campaign_map() -> void:
	open_campaign_map = true
	go_to_menu()

func go_to_menu() -> void:
	sim = null
	get_tree().paused = false
	get_tree().change_scene_to_file(MENU_SCENE)

func set_setting(key: String, value) -> void:
	settings[key] = value
	_apply_settings()
	save_settings()
	settings_changed.emit()

func load_settings() -> void:
	if FileAccess.file_exists(SETTINGS_PATH):
		var d = JSON.parse_string(FileAccess.get_file_as_string(SETTINGS_PATH))
		if typeof(d) == TYPE_DICTIONARY:
			for k in d:
				settings[k] = d[k]
	_apply_settings()

func save_settings() -> void:
	# debug / bot / screenshot runs (any user args) never touch the player's real settings file
	if not OS.get_cmdline_user_args().is_empty():
		return
	var f := FileAccess.open(SETTINGS_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(settings, "\t"))

func _apply_settings() -> void:
	Loc.set_language(str(settings.get("lang", "ru")))
	# Only switch when windowed <-> fullscreen really changes: a maximized window must stay
	# maximized when the player moves a volume slider (it used to snap back to a small window).
	if DisplayServer.get_name() != "headless":
		var want_full: bool = bool(settings.get("fullscreen", false))
		var cur := DisplayServer.window_get_mode()
		var is_full: bool = cur == DisplayServer.WINDOW_MODE_FULLSCREEN or cur == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
		if want_full and not is_full:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		elif not want_full and is_full:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	if DisplayServer.get_name() != "headless":
		var vs := DisplayServer.VSYNC_ENABLED if settings.get("vsync", true) else DisplayServer.VSYNC_DISABLED
		if DisplayServer.window_get_vsync_mode() != vs:
			DisplayServer.window_set_vsync_mode(vs)
	Engine.max_fps = int(settings.get("max_fps", 0))
	if has_node("/root/Audio") and get_node("/root/Audio").has_method("apply_volumes"):
		get_node("/root/Audio").apply_volumes()
