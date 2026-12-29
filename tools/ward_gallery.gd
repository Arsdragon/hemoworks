extends SceneTree
## Capture the same interactive overview a player opens with End. Takes
## campaign saves from tools/steam_replay.gd -- --gallery in a QA profile.

var failed := false


func _initialize() -> void:
	run.call_deferred()


func _wait(count: int) -> void:
	for frame in count:
		await process_frame


func run() -> void:
	var src := OS.get_environment("HEMOWORKS_REPLAYS")
	var folder := OS.get_environment("HEMOWORKS_MEDIA")
	if OS.get_environment("HEMOWORKS_QA") != "1" or DisplayServer.get_name() == "headless":
		quit(2)
		return
	if not src.is_absolute_path() or not folder.is_absolute_path():
		quit(2)
		return
	var lang := "en" if "--en" in OS.get_cmdline_user_args() else "ru"
	var dest := folder.path_join("wards").path_join(lang)
	DirAccess.make_dir_recursive_absolute(dest)
	var game = root.get_node("Game")
	game.settings.edge_scroll = false
	game.settings.lang = lang
	root.get_node("Loc").set_language(lang)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	root.warp_mouse(Vector2(128.0, 115.0))
	for level: Dictionary in root.get_node("Meta").levels:
		var id: String = level.id
		if OS.get_environment("WARD") not in ["", id]:
			continue
		var path := src.path_join(id + "-02.json")
		if not FileAccess.file_exists(path):
			path = src.path_join(id + "-00.json")
		if not FileAccess.file_exists(path):
			printerr("No capture for ", id)
			failed = true
			continue
		game.start_game("campaign", 1, path)
		await scene_changed
		await _wait(5)
		var w = current_scene
		var overview = w.hud.tactical.overview
		overview.toggle_view()
		await _wait(16)
		await RenderingServer.frame_post_draw
		var photo := root.get_texture().get_image()
		if w.sim.level_id != id or not overview._active or photo.save_webp(dest.path_join(id + ".webp"), true, 0.94) != OK:
			failed = true
			printerr("No overview for ", id)
		else:
			print("WARD ", id, " ", photo.get_size(), " ", w.sim.organs.size(), " organs")
	load("res://scripts/ui/ark_shutdown.gd").request(self, 1 if failed else 0)
