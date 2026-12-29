class_name RunPicker
extends Node
## A native file prompt for desktop and Android, and a user-initiated local
## file input on the Web. Never request storage or network permissions.

signal received(item: Dictionary)
signal notice(key: String)
var _dialog: FileDialog
var _folder := ""
var _bytes := PackedByteArray()
# Hold JavaScript callbacks until the chooser finishes or this page closes.
var _input: JavaScriptObject
var _reader: JavaScriptObject
var _change: JavaScriptObject
var _read: JavaScriptObject
var _error: JavaScriptObject


func _exit_tree() -> void:
	_detach_web()


func _filename() -> String:
	return "HEMOWORKS-" + Time.get_datetime_string_from_system().replace(":", "-") + ".json"


func save(item: Dictionary) -> void:
	var buffer := RunExchange.encode(item)
	if buffer.is_empty():
		notice.emit("RUN_WRITE_ERROR")
		return
	if OS.has_feature("web"):
		JavaScriptBridge.download_buffer(buffer, _filename(), "application/json")
		notice.emit("RUN_DOWNLOAD")
		return
	_bytes = buffer
	_choose(true)


func choose() -> void:
	if OS.has_feature("web"):
		_choose_web()
	else:
		_choose(false)


func _directory() -> String:
	if OS.has_feature("android"):
		# Content URIs come from Android's system picker and do not
		# correspond to a directory the game can browse.
		return ""
	if not _folder.is_empty() and DirAccess.dir_exists_absolute(_folder):
		return _folder
	var downloads := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	if downloads.is_absolute_path() and DirAccess.dir_exists_absolute(downloads):
		return downloads
	# On Linux without xdg-user-dir Godot may return ".".
	var home := OS.get_environment("USERPROFILE" if OS.has_feature("windows") else "HOME")
	if home.is_absolute_path() and DirAccess.dir_exists_absolute(home):
		var fallback := home.path_join("Downloads")
		return fallback if DirAccess.dir_exists_absolute(fallback) else home
	return ""


func _choose(writing: bool) -> void:
	if is_instance_valid(_dialog):
		return
	_dialog = FileDialog.new()
	_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE if writing else FileDialog.FILE_MODE_OPEN_FILE
	_dialog.mode_overrides_title = false
	_dialog.title = Loc.t("RUN_EXPORT" if writing else "RUN_IMPORT")
	_dialog.filters = PackedStringArray(["*.json;HEMOWORKS;application/json"])
	_dialog.deleting_enabled = false
	_dialog.exclusive = true
	_dialog.transient = true
	_dialog.use_native_dialog = DisplayServer.has_feature(DisplayServer.FEATURE_NATIVE_DIALOG_FILE)
	_dialog.canceled.connect(_end_dialog)
	_dialog.file_selected.connect(_picked.bind(writing))
	add_child(_dialog)
	var folder := _directory()
	if not folder.is_empty():
		_dialog.current_dir = folder
	if writing:
		_dialog.current_file = _filename()
	_dialog.popup_centered_ratio(0.75)
	if not _dialog.use_native_dialog:
		_dialog.get_ok_button().text = Loc.t("HUD_SAVE" if writing else "RUN_IMPORT")
		_dialog.get_cancel_button().text = Loc.t("HUDP_LOAD_NO")


func _end_dialog() -> void:
	_bytes = PackedByteArray()
	if is_instance_valid(_dialog):
		_dialog.queue_free()
		_dialog = null


func _picked(path: String, writing: bool) -> void:
	var buffer := _bytes
	_end_dialog()
	if path.is_empty():
		return
	if not OS.has_feature("android") and path.is_absolute_path():
		_folder = path.get_base_dir()
	if writing:
		# Never allow a file picker to overwrite the active profile.
		var dest := ProjectSettings.globalize_path(path).simplify_path().replace("\\", "/").to_lower()
		var profile := OS.get_user_data_dir().simplify_path().replace("\\", "/").to_lower() + "/"
		if dest.begins_with(profile) or buffer.is_empty():
			notice.emit("RUN_WRITE_ERROR")
			return
		var output := FileAccess.open(path, FileAccess.WRITE)
		if output == null:
			notice.emit("RUN_WRITE_ERROR")
			return
		var ok := output.store_buffer(buffer)
		output.flush()
		ok = ok and output.get_error() == OK
		output.close()
		notice.emit("RUN_EXPORTED" if ok else "RUN_WRITE_ERROR")
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > RunExchange.LIMIT:
		notice.emit("RUN_READ_ERROR")
		return
	_receive(file.get_as_text())


func _receive(text: String) -> void:
	var item := RunExchange.decode(text)
	if item.is_empty():
		notice.emit("RUN_READ_ERROR")
	elif RunExchange.locked(item):
		notice.emit("RUN_LOCKED")
	else:
		received.emit(item)


func _choose_web() -> void:
	_detach_web()
	var document := JavaScriptBridge.get_interface("document")
	if document == null:
		notice.emit("RUN_READ_ERROR")
		return
	_input = document.createElement("input")
	_input.type = "file"
	_input.accept = ".json,application/json"
	_change = JavaScriptBridge.create_callback(_chosen_web)
	_input.onchange = _change
	_input.click()


func _chosen_web(_event: Array) -> void:
	if _input == null or _input.files.length < 1:
		return
	var file = _input.files[0]
	if file.size > RunExchange.LIMIT:
		_failed_web([])
		return
	_reader = JavaScriptBridge.create_object("FileReader")
	_read = JavaScriptBridge.create_callback(_loaded_web)
	_error = JavaScriptBridge.create_callback(_failed_web)
	_reader.onload = _read
	_reader.onerror = _error
	_reader.readAsText(file, "UTF-8")


func _loaded_web(_event: Array) -> void:
	if _reader == null:
		return
	var data := str(_reader.result)
	_detach_web()
	_receive(data)


func _failed_web(_event: Array) -> void:
	_detach_web()
	notice.emit("RUN_READ_ERROR")


func _detach_web() -> void:
	if _input != null:
		_input.onchange = null
		_input = null
	if _reader != null:
		_reader.onload = null
		_reader.onerror = null
		_reader = null
	_change = null
	_read = null
	_error = null
