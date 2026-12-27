extends SceneTree
## Exercise the same Petri Dish menu, scene transition and world loader as a player.
## Run via tools/qa.py with a disposable user directory and no game arguments.

const AUTO := "user://autosave.json"
const MANUAL := "user://save_manual.json"
const ACHIEVEMENTS := "user://achievements.json"
var checks := 0
var failed := 0
var game
var boards

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> bool:
	checks += 1
	if not ok:
		failed += 1
		print("PRACTICE FAIL ", label)
	return ok

func _step(frames: int) -> void:
	for i in frames:
		await process_frame

func _contents(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""

func _run() -> void:
	if OS.get_environment("HEMOWORKS_QA") != "1" or not OS.get_cmdline_user_args().is_empty():
		print("Run this test with tools/qa.py in a disposable profile.")
		quit(2)
		return
	game = root.get_node("Game")
	boards = load("res://scripts/world/practice_boards.gd")
	var before := _contents(AUTO)
	var normal_save := _contents(MANUAL)
	var awards := _contents(ACHIEVEMENTS)
	for n in range(1, boards.BOARDS.size()):
		await _play(n)
		_check(_contents(MANUAL) == normal_save, "ordinary save unchanged after layout %d" % n)
		_check(_contents(AUTO) == before, "Continue unchanged after layout %d" % n)
		_check(_contents(ACHIEVEMENTS) == awards, "achievements unchanged after layout %d" % n)
	for n in range(1, boards.BOARDS.size()):
		_check(not boards.saved(n).is_empty(), "all slots still available %d" % n)
	game.go_to_menu()
	await _step(6)
	# Release active sounds before the accelerated test tree exits.
	root.get_node("Audio").set_process(false)
	for player in root.get_node("Audio").get_children():
		if player is AudioStreamPlayer or player is AudioStreamPlayer2D:
			player.stop()
	await _step(32)
	print("PRACTICE %d/%d passed" % [checks - failed, checks])
	quit(1 if failed != 0 else 0)

func _play(n: int) -> void:
	root.get_node("Loc").set_language("en" if n == 2 else "ru")
	game.go_to_menu()
	await _step(7)
	if not _check(current_scene != null and current_scene.has_method("_open_new_game"), "menu"):
		return
	current_scene._open_new_game()
	var setup = current_scene._center.get_child(0)
	setup._on_mode("sandbox")
	await _step(6)
	_check(setup._layout == 0 and setup._seed_row.visible, "fresh seed still available")
	if not _check(setup._choice_buttons.size() == boards.BOARDS.size(), "layout choices"):
		return
	_check(not setup._choice_buttons[n].disabled, "available preview")
	setup._choice_buttons[n].pressed.emit()
	_check(setup._layout == n and not setup._seed_row.visible and setup._practice_note.visible, "practice note")
	_check(setup._setup_title.text == boards.title(n), "localized layout name")
	setup._on_start()
	await _step(26)
	if not _check(current_scene != null and current_scene.get("sim") != null, "start layout %d" % n):
		return
	var world = current_scene
	var sim = world.sim
	var map = world.hud.tactical
	_check(sim.mode == "sandbox" and boards.index(sim) == n, "practice, not campaign")
	_check(not FileAccess.file_exists(game.pending.load_path), "released temporary save")
	_check(sim.is_valid_save(sim.to_save()), "valid starter network")
	_check(sim.stats.organs_built == 0, "no free construction credit")
	_check(world.get_node("Achievements")._debug, "no achievement writes")
	_check(world.waves.wave == 0 and not sim.ended, "starts in free build")
	_check(boards.objective(sim) != "" and world.hud._goal_panel.visible, "task starts unfinished")
	_check(is_equal_approx(world.camera.zoom.x, float(boards.entry(n).zoom)), "overview camera")
	match n:
		1:
			map.open()
			map._change(2, false)
			if not _check(map.scan.points.size() == 4, "four nutrient suggestions"):
				return
			var pos: Vector2 = map.scan.points[0].pos
			var corner := Vector2i(pos / 32.0 - Vector2(map.scan.bed_size) * 0.5)
			map._go_to(0)
			var gut = sim.place_organ("gut", corner)
			if not _check(gut != null, "place gut at suggested site"):
				return
			await _step(9)
			if not gut.connected:
				map.plan_organ(gut)
				_check(map._planner.visible, "route to new gut")
				map._planner.confirm()
		2:
			map.open()
			map._change(1, false)
			map._open_first_plan()
			_check(map._planner.visible, "repair the right wing")
			map._planner.confirm()
		3:
			var cell: Array = boards.entry(n).goal
			var gate := Vector2i(int(cell[0]), int(cell[1]))
			map.open()
			map._change(1, false)
			var restored_count: int = map.scan.gate_links.get(sim.grid.idx(gate), 0)
			_check(restored_count > 0 and restored_count == map.scan.disconnected, "valve reconnects all five organs")
			_check(not map.scan.points.is_empty() and map.scan.points[0].icon == "valve_shut", "gate above symptoms")
			map._go_to(0)
			_check(not sim.grid.conducts(gate), "inspecting a valve leaves it closed")
			world.build_tool.select("")
			world.build_tool._press(gate, false)
			_check(sim.grid.conducts(gate), "open bridge valve")
			await _step(10)
			map.open()
			_check(map.scan.gate_links.is_empty() and map.scan.disconnected == 0, "valve forecast matches live network")
			map.close(false)
	await _step(25)
	_check(not map.is_open and not paused, "time resumes")
	_check(sim.stats.get(boards.FINISHED, 0) == 1 and not world.hud._goal_panel.visible, "task %d complete" % n)
	world.waves.call_next_wave()
	await _step(7)
	_check(world.waves.wave == 1, "can call a wave after task")
	world.hud._open_pause_menu()
	await _step(3)
	_check(world.hud._manual_path() == boards.slot(n), "practice has its own slot")
	world.hud._save_button.pressed.emit()
	await _step(4)
	if not _check(not boards.saved(n).is_empty() and not world.hud._load_button.disabled, "save through pause menu"):
		return
	var original := _contents(boards.slot(n))
	_check(world.hud._load_button.text.contains(boards.title(n)), "slot identifies layout")
	world.hud._load_button.pressed.emit()
	await _step(24)
	var restored = current_scene.sim
	_check(boards.index(restored) == n and restored.stats.get(boards.FINISHED, 0) == 1, "manual save retains task")
	_check(current_scene.waves.wave == 1 and not current_scene.hud._goal_panel.visible, "wave state restored")
	current_scene.hud._restart_game()
	await _step(24)
	_check(boards.index(current_scene.sim) == n and current_scene.waves.wave == 0, "same layout on restart")
	_check(boards.objective(current_scene.sim) != "", "restart resets task")
	_check(_contents(boards.slot(n)) == original, "restart does not erase save")
	game.go_to_menu()
	await _step(7)
	current_scene._open_new_game()
	var menu = current_scene._center.get_child(0)
	menu._on_mode("sandbox")
	_check(not menu._resume_btn.visible, "blank sandbox hides resume")
	menu._choice_buttons[n].pressed.emit()
	if not _check(menu._resume_btn.visible, "saved layout offers resume"):
		return
	menu._resume_btn.pressed.emit()
	await _step(24)
	_check(boards.index(current_scene.sim) == n and current_scene.waves.wave == 1, "resume practice from main menu")
	_check(current_scene.sim.stats.get(boards.FINISHED, 0) == 1, "resume preserves completion")
