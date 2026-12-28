extends SceneTree
## Render the running game's own viewport. No compositing. Run after steam_replay.gd.
var game
var dest := ""
var failed := false
var source := ""

func _initialize() -> void:
	run.call_deferred()

func wait_frames(n: int) -> void:
	for i in n:
		await process_frame

func capture(title: String, frames: int = 5) -> void:
	await wait_frames(frames)
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	if frame.get_size() != Vector2i(1920,1080) or frame.save_jpg(dest.path_join(title+".jpg"),0.97) != OK:
		printerr("Cannot export ", title, " ", frame.get_size())
		failed = true
	else:
		print("SCENE ",title, " ", frame.get_size())

func play(slot: String, focus: Vector2, z: float) -> bool:
	var path := source.path_join(slot+".json")
	if not FileAccess.file_exists(path):
		printerr("Missing replay ", slot)
		failed = true
		return false
	game.start_game("campaign",1,path)
	await scene_changed
	await wait_frames(4)
	var w = current_scene
	w.camera.zoom = Vector2.ONE * z
	w.camera.focus_world(focus)
	return true

func run() -> void:
	var folder := OS.get_environment("HEMOWORKS_MEDIA")
	source = OS.get_environment("HEMOWORKS_REPLAYS")
	if OS.get_environment("HEMOWORKS_QA") != "1" or not folder.is_absolute_path() or DisplayServer.get_name() == "headless":
		quit(2)
		return
	var lang := "en" if "--en" in OS.get_cmdline_user_args() else "ru"
	dest = folder.path_join("screenshots").path_join(lang)
	DirAccess.make_dir_recursive_absolute(dest)
	game = root.get_node("Game")
	game.settings.tutorial_done = true
	game.settings.edge_scroll = false
	game.settings.lang = lang
	root.get_node("Loc").set_language(lang)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	root.warp_mouse(Vector2(1340,162))
	if await play("airlock-02",Vector2(1032,902),1.47):
		await capture("01-airlock",24)
		var w = current_scene
		w.hud.tactical.open()
		await capture("02-defence")
		w.hud.tactical.close()
		await wait_frames(3)
		w.camera.zoom = Vector2.ONE * 1.98
		w.camera.focus_world(Vector2(881,960))
		w.sim.use_ability("fever")
		await capture("03-ambush",12)
	if await play("allergy-01", Vector2(1110,882),1.15):
		await capture("04-allergy",21)
		var w = current_scene
		w.hud.scope.open()
		await capture("05-waves")
		w.hud.scope.close()
		w.camera.zoom = Vector2.ONE * 2.0
		w.camera.focus_world(Vector2(1337,736))
		await capture("06-phage",15)
	var labs = load("res://scripts/world/practice_boards.gd")
	if labs.start(2,"normal"):
		await scene_changed
		await wait_frames(12)
		var w = current_scene
		w.camera.zoom = Vector2.ONE * 1.62
		w.camera.focus_world(w.sim.heart.center())
		await capture("07-wings",10)
		var map = w.hud.tactical
		map.lens = map.FLOW
		map.open()
		await wait_frames(3)
		map._open_first_plan()
		await capture("08-route")
		map.close()
	if not "--quick" in OS.get_cmdline_user_args():
		if await play("tumor-02", Vector2(1242,759),1.57):
			await capture("09-tumor",21)
		if await play("thrombosis-02", Vector2(1013,865),1.38):
			current_scene.sim.use_ability("antibiotic")
			await capture("10-clot",14)
		if await play("ark_heart-03", Vector2(1168,875),1.14):
			await capture("11-arrhythmia",15)
			var w = current_scene
			w.hud.scope.open()
			await wait_frames(3)
			w.hud.scope._select(14)
			await capture("12-forecast")
			w.hud.scope.close()
	load("res://scripts/ui/ark_shutdown.gd").request(self, 1 if failed else 0)
