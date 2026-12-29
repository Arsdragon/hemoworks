extends SceneTree
## Only run in an isolated profile. No game arguments so the real save paths,
## focus handling, menus and resume actions are exercised exactly as shipped.

var count := 0
var failed := 0
var game
var store
var boards

func _initialize() -> void:
	begin.call_deferred()


func expect(condition: bool, label: String) -> void:
	count += 1
	if not condition:
		print("RUN FAIL ", label)
		failed += 1


func frames(n: int = 2):
	for i in n:
		await process_frame


func begin():
	if OS.get_environment("HEMOWORKS_QA") != "1":
		quit(2)
		return
	game = root.get_node("Game")
	store = load("res://scripts/world/run_files.gd")
	boards = load("res://scripts/world/practice_boards.gd")
	game.set_setting("reduced_motion", true)
	await exchange()
	await battle()
	await lessons()
	await library()
	await exits()
	print("RUN %d/%d passed" % [count - failed, count])
	load("res://scripts/ui/ark_shutdown.gd").request(self, 0 if failed == 0 else 1)


func put(path: String, data: Dictionary) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()


func battle():
	game.start_game("endless", 987, "", "hard")
	await game.sim_started
	var w = current_scene
	var s = w.sim
	s.paused = true
	s.speed = 2.0
	s.heart.cooldown = 1.76
	s.beat_clock = 3.42
	w.camera.zoom = Vector2.ONE * 1.45
	w.camera.focus_world(s.heart.center() + Vector2(30, 78))
	var cam: Vector2 = w.camera.position
	var emitter: Vector2 = s.heart.center()
	var a = w.enemies.spawn("spore_mite", emitter + Vector2(-186, -35))
	var gone = w.enemies.spawn("spore_mite", emitter + Vector2(40, 100))
	var b = w.enemies.spawn("driller", emitter + Vector2(140, 55))
	gone.alive = false
	w.defense._fire(s.heart, b)
	w.defense._targets[s.heart.id] = b
	var pos: Vector2 = w.defense._shots[0].pos
	var hp: float = b.hp
	var other_hp: float = a.hp
	var before := str(s.rng.state)
	var private_rng := str(w.enemies._rng.state)
	var path: String = store.MANUAL
	var saved: bool = store.write(s, path, {}, true)
	expect(saved, "write a live battle")
	var raw: Dictionary = s.to_save()
	expect(store.valid(raw), "in-memory battle")
	var old: Dictionary = raw.duplicate(true)
	old.systems.erase("session")
	old.systems.erase("camera")
	old.systems.defense = {}
	expect(store.valid(old), "old battle without optional fields")
	for k in ["tissue", "infection", "vessel_hp", "nutrient", "vessel", "valve_closed"]:
		var bad: Dictionary = raw.duplicate(true)
		bad[k] = bad[k].left(4)
		expect(not store.valid(bad), "truncated grid " + k)
	for changed in [{"organs":[]}, {"version":9999}, {"ended":true}, {"stats":[]},
		{"w":-50}, {"h":null}, {"biomass":"300"}, {"breaches":[[-1,0]]}, {"systems":{"waves":null}},
		{"difficulty":"missing"}, {"level_id":"unknown"}, {"level_id":7}, {"next_organ_id":1},
		{"seed":false}, {"time":-1}, {"mutations":[{}]}, {"mods":{"heart_output":[]}}, {"oxygen":-2},
		{"systems":{"waves":{"spawned_all":[]}}}, {"breaches":[[0.2,0]]}, {"saved_msec":1.0e20},
		{"pathogens":[{"c":-200,"n":0}]}, {"systems":{"condition":{"soot":[[2]]}}}]:
		var broken: Dictionary = raw.duplicate(true)
		broken.merge(changed, true)
		expect(not store.valid(broken), "bad shape " + str(changed.keys()))
	for changed in [{"enabled":[]}, {"level":-3}, {"data":{"aura_t":[]}}, {"def":"unknown"}, {"hp":null}, {"id":-1}, {"x":-1}, {"y":999}]:
		var broken: Dictionary = raw.duplicate(true)
		broken.organs[0].merge(changed, true)
		expect(not store.valid(broken), "bad organ " + str(changed.keys()))
	if not saved:
		return
	var initial := FileAccess.get_file_as_bytes(path)
	s.glucose = 40
	expect(store.write(s, path, {}, true), "manual slot rotates")
	expect(FileAccess.get_file_as_bytes(path+".bak") == initial, "previous good copy")
	put(path, {"version":1,"w":8})
	var recovered: Dictionary = store.resolve(path, true)
	expect(recovered.get("backup", false), "use local fallback for truncated save")
	expect(store.resolve(path).is_empty(), "never revive from backup in auto slot")
	put(path, {"version":9999})
	expect(store.resolve(path, true).is_empty(), "do not replace forward version with backup")
	expect(not store.write(s, path, {}, true), "refuse to overwrite a newer save")
	put(path, {"version":1})
	expect(store.write(s, path, {}, true), "repair current primary")
	expect(FileAccess.get_file_as_bytes(path+".bak") == initial, "do not promote corruption")
	game.start_game("endless", 987, path)
	await game.sim_started
	w = current_scene
	s = w.sim
	expect(s.difficulty == "hard" and s.speed == 2.0 and s.paused, "difficulty, time scale and pause")
	expect(is_equal_approx(s.heart.cooldown, 1.76), "turret reload")
	expect(is_equal_approx(s.beat_clock, 3.42), "heartbeat phase")
	expect(w.camera.position.is_equal_approx(cam) and is_equal_approx(w.camera.zoom.x, 1.45), "view")
	expect(str(s.rng.state) == before and str(w.enemies._rng.state) == private_rng, "both random streams")
	expect(w.enemies.enemies.size() == 2, "drop dead units")
	expect(w.defense._shots.size() == 1, "projectile restored")
	if w.defense._shots.size() == 1 and w.enemies.enemies.size() == 2:
		var shot: Dictionary = w.defense._shots[0]
		expect(shot.pos.is_equal_approx(pos) and shot.target == w.enemies.enemies[1], "projectile target remapping")
		expect(w.defense._targets.get(s.heart.id) == shot.target, "target lock restored")
		for i in 45:
			w.defense._update_shots(1.0/30.0)
		expect(w.defense._shots.is_empty() and w.enemies.enemies[1].hp < hp, "resolved hit")
		expect(is_equal_approx(w.enemies.enemies[0].hp, other_hp), "other unit unharmed")
	w.enemies.enemies.clear()
	w.defense._targets.clear()
	w.waves.call_next_wave()
	var rng := str(w.enemies._rng.state)
	expect(store.write(s, path), "save before first spawn")
	game.start_game("endless", 987, path)
	await game.sim_started
	expect(str(current_scene.enemies._rng.state) == rng, "generator restored with zero enemies")
	expect(current_scene.waves.scheduled_count() > 0, "queue retained")
	await frames()


func lessons():
	var user_path: String = store.MANUAL
	var old_manual := FileAccess.get_file_as_bytes(user_path)
	game.start_game("tutorial", 654)
	await game.sim_started
	var t = current_scene.tutorial
	var s = current_scene.sim
	var slot: String = store.LESSON
	var steps: Array = t._steps
	expect(steps.size() == store.LESSON_STEPS.size(), "lesson catalogue")
	for i in steps.size():
		expect(steps[i].title == store.LESSON_STEPS[i], "stable lesson key " + str(i))
	t._enter_step(3)
	t._on_help_pressed()
	t._check_step(0.0)
	expect(t._done_time >= 0.0, "assisted build complete")
	expect(t._save_progress(), "tutorial checkpoint")
	expect(not store.resolve(slot).is_empty(), "lesson is readable")
	game.start_game("tutorial",654,slot)
	await game.sim_started
	t = current_scene.tutorial
	expect(t._step == 3 and t._done_time >= 0.0, "completed step remembered")
	expect(t._goal_plan("trunk") and t._next_button.visible, "player's blueprint retained")
	t._enter_step(35)
	s = current_scene.sim
	var genes: int = s.genes
	expect(genes >= 2, "gene lesson begins")
	expect(t._save_progress(), "save evolution")
	game.start_game("tutorial",654,slot)
	await game.sim_started
	t = current_scene.tutorial
	expect(t._step == 35 and current_scene.sim.genes == genes, "no duplicated genes")
	t._enter_step(37)
	t._run_spawn_queue(2.0)
	var spawned: int = t._spawned_count
	var pending: int = t._spawn_queue.size()
	var live: int = current_scene.enemies.count()
	expect(spawned > 0 and pending > 0 and live > 0, "mixed exam state")
	t._on_exit_pressed()
	var remaining: float = t._spawn_queue.front().t
	var clock: float = t._spawn_clock
	await frames(36)
	expect(t._spawn_clock == clock and current_scene.sim.paused, "exit dialog freezes lesson")
	t._on_exit_cancel()
	expect(not current_scene.sim.paused, "cancel restores the prior state")
	t._on_exit_pressed()
	t._on_exit_confirm()
	await scene_changed
	var check: Dictionary = store.resolve(slot)
	expect(not check.is_empty(), "leave during attack")
	game.start_game("tutorial",654,slot)
	await game.sim_started
	t = current_scene.tutorial
	expect(t._step == 37 and t._spawned_count == spawned, "exam counter")
	expect(current_scene.enemies.count() == live, "no duplicate initial units")
	expect(t._spawn_queue.size() == pending and is_equal_approx(t._spawn_clock, clock), "pending attacks")
	expect(is_equal_approx(t._spawn_queue.front().t, remaining), "first unspent spawn")
	t._run_spawn_queue(remaining - clock + 0.01)
	expect(t._spawned_count == spawned + 1 and t._spawn_queue.size() == pending - 1, "next spawn occurs once")
	t._enter_step(39)
	expect(not FileAccess.file_exists(slot), "completed lesson removed")
	expect(old_manual == FileAccess.get_file_as_bytes(user_path), "tutorial leaves manual save alone")
	await frames()


func tap(button: Control):
	var p := button.get_global_rect().get_center()
	expect(button.is_visible_in_tree() and root.get_visible_rect().has_point(p), "button in view " + button.name)
	var move := InputEventMouseMotion.new()
	move.position = p
	move.global_position = p
	root.push_input(move, true)
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.pressed = pressed
		e.position = p
		e.global_position = p
		e.button_index = MOUSE_BUTTON_LEFT
		root.push_input(e, true)
		await frames()


func shot(label: String):
	var output := OS.get_environment("HEMOWORKS_RUN_QA_SHOTS")
	if not output.is_empty() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(output.path_join(label + ".png"))


func act(menu, key: String):
	var pos: int = menu._button_keys.find(key)
	expect(pos >= 0, "menu offers " + key)
	if pos >= 0:
		await tap(menu._buttons[pos])
		await frames(9)


func preview_wings(shelf, language: String):
	var pick: int = -1
	for i in shelf._items.size():
		if shelf._items[i].lab == 2:
			pick = i
			break
	if pick == -1:
		expect(false, "Twin Wings should be in the library")
		return
	if pick >= 5:
		await tap(shelf._next)
	await tap(shelf._rows[pick % 5])
	expect(shelf._selected == pick and shelf._map._marks.size() == shelf._items[pick].data.organs.size(), "select Twin Wings in " + language)
	await frames(4)
	await shot("runs-wings-" + language)
	if pick >= 5:
		await tap(shelf._previous)
	else:
		await tap(shelf._rows[0])


func library():
	var lib = load("res://scripts/world/run_library.gd")
	var manual: String = store.MANUAL
	var before := FileAccess.get_file_as_bytes(manual)
	expect(lib.inspect("user://anything.json").is_empty(), "only known slots")
	for n in [1, 2, 3, 101, 111]:
		var board = boards.build(n, "normal")
		expect(store.write(board, boards.slot(n), {}, true), "store board " + str(n))
		board.free()
	expect(lib.inspect(boards.slot(111), 111).is_empty(), "locked rehearsal stays locked")
	expect(lib.inspect(boards.slot(2), 3).is_empty(), "lab file cannot impersonate another")
	game.start_game("tutorial", 654)
	await game.sim_started
	current_scene.tutorial._enter_step(3)
	current_scene.tutorial._on_help_pressed()
	current_scene.tutorial._check_step(0.0)
	await frames()
	expect(current_scene.hud.checkpoint(), "lesson via HUD")
	var lesson := FileAccess.get_file_as_bytes(store.LESSON)
	game.start_level("airlock", "easy")
	await game.sim_started
	var hud = current_scene.hud
	var intro = current_scene.get_node("WardIntro")
	hud._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	expect(hud._menu_kind == "" and current_scene.sim.paused, "no hidden pause menu beneath ward intro")
	expect(store.resolve(store.RETURN).data.systems.session.paused == intro._was_paused, "intro pause is temporary")
	intro._close()
	await frames(19)
	current_scene.sim.paused = true
	hud._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	await frames(10)
	expect(paused and hud._menu_kind == "pause", "focus out stops time")
	expect(lib.scan().latest.path == store.RETURN, "focus loss checkpoint")
	expect(FileAccess.get_file_as_bytes(manual) == before, "focus cannot overwrite manual")
	await tap(hud._save_button)
	expect(hud._confirming, "overwriting another game asks")
	expect(FileAccess.get_file_as_bytes(manual) == before, "cancellable overwrite")
	await shot("runs-confirm")
	hud._close_menu()
	expect(not hud._confirming and paused, "escape from overwrite")
	var wave := FileAccess.get_file_as_bytes(store.AUTO) if FileAccess.file_exists(store.AUTO) else PackedByteArray()
	hud._leave(false)
	await scene_changed
	await frames(30)
	var menu = current_scene
	expect(menu._continue_save.data.level_id == "airlock", "shortcut points to last ward")
	expect(menu._lesson_save.path == store.LESSON, "lesson separate from Continue")
	var all: Array = lib.scan().all
	expect(all.size() > 5, "multiple pages")
	expect(FileAccess.get_file_as_bytes(manual) == before, "manual preserved")
	if not wave.is_empty():
		expect(FileAccess.get_file_as_bytes(store.AUTO) == wave, "wave preserved")
	await shot("runs-menu")
	await act(menu, "RUN_SAVES")
	if not menu._panel_open:
		expect(false, "shelf opened")
		return
	var shelf = menu._center.get_child(0)
	expect(shelf._items.size() == all.size(), "all slots shown")
	expect(shelf._map._tissue != null and shelf._map._marks.size() == all[0].data.organs.size(), "preview matches state")
	await shot("runs-shelf")
	await preview_wings(shelf, "ru")
	await tap(shelf._next)
	expect(shelf._selected == 5, "next page")
	await tap(shelf._previous)
	expect(shelf._selected == 0, "previous page")
	await tap(shelf._rows[2])
	expect(shelf._selected == 2, "tap row")
	for i in shelf._items.size():
		if shelf._items[i].lab == 1:
			if i >= 5:
				shelf._turn(1)
			shelf._pick(i % 5)
			shelf.focus_first()
			await frames(5)
			await shot("runs-practice")
			break
	await tap(shelf._close)
	await frames(10)
	expect(not menu._panel_open, "close shelf")
	await act(menu, "MENU_TUTORIAL")
	shelf = menu._center.get_child(0)
	expect(shelf._fresh.visible and shelf._items[shelf._selected].path == store.LESSON, "tutorial shortcut selects lesson")
	await shot("runs-lesson")
	await tap(shelf._fresh)
	expect(shelf._confirm and FileAccess.get_file_as_bytes(store.LESSON) == lesson, "guard against accidental restart")
	expect(FileAccess.get_file_as_bytes(manual) == before, "browsing never writes manual")
	shelf._play.pressed.emit()
	await game.sim_started
	expect(current_scene.tutorial._step == 3 and current_scene.tutorial._goal_plan("trunk"), "resume via shelf")
	game.go_to_menu()
	await scene_changed
	await frames(20)
	menu = current_scene
	menu._continue_game()
	await game.sim_started
	expect(current_scene.sim.paused and current_scene.sim.level_id == "airlock", "real Continue")
	var fresh: Dictionary = lib.inspect(manual)
	put(manual, {"bad":true})
	expect(not lib.resume(fresh), "ignore changed file")
	var slot: Dictionary = lib.inspect(manual)
	expect(slot.backup, "recovery listed")
	hud = current_scene.hud
	hud._open_pause_menu()
	hud._load_game()
	expect(hud._confirming, "confirm recovery")
	var load_button = hud._menu_content.get_child(1)
	load_button.pressed.emit()
	await game.sim_started
	expect(game.pending.load_path == manual + ".bak", "physical fallback path")
	expect(current_scene.sim.seed_value == 987, "backup loaded instead of fresh random run")
	current_scene.hud._open_pause_menu()
	current_scene.hud._ask_save()
	current_scene.hud._menu_content.get_child(1).pressed.emit()
	expect(not lib.inspect(manual).backup, "repair primary from game")
	expect(FileAccess.get_file_as_bytes(store.LESSON) == lesson, "other runs preserve lesson")


func exits():
	var loc = root.get_node("Loc")
	loc.set_language("en")
	game.start_game("endless", 9874)
	await game.sim_started
	var hud = current_scene.hud
	var s = current_scene.sim
	put(store.RETURN, {"version":9999})
	hud._open_pause_menu()
	hud._leave(false)
	expect(hud._confirming and paused and current_scene.sim == s, "failed exit stays in game")
	expect(store._raw(store.RETURN).version == 9999, "forward version protected")
	put(store.RETURN, {"damaged":true})
	hud._close_menu()
	expect(hud.checkpoint(), "retry")
	s.end_game(false)
	expect(not FileAccess.file_exists(store.RETURN), "game over clears return point")
	expect(FileAccess.file_exists(store.MANUAL), "manual checkpoint remains")
	await frames()
	game.go_to_menu()
	await scene_changed
	await frames(21)
	var menu = current_scene
	expect(menu._continue_save.path in [store.MANUAL, store.AUTO], "choose latest remaining save")
	await act(menu, "RUN_SAVES")
	var shelf = menu._center.get_child(0)
	await shot("runs-en")
	await preview_wings(shelf, "en")
	var entry: Dictionary = shelf._items[shelf._selected]
	put(entry.path, {"version":9999})
	await tap(shelf._play)
	expect(shelf._play.disabled and shelf._note.text != "", "refresh before loading changed file")
	expect(boards.resume(1), "enter reef")
	await game.sim_started
	hud = current_scene.hud
	hud._open_pause_menu()
	hud._leave(false)
	await frames(12)
	await shot("runs-practice-leave")
	expect(hud._confirming, "leaving practice asks")
	hud._menu_content.get_child(1).pressed.emit()
	await scene_changed
	await frames()
	expect(not boards.lookup(1).is_empty(), "save and leave lab")
	expect(not FileAccess.file_exists(store.RETURN), "practice never takes over Continue")


func exchange():
	var lib = load("res://scripts/world/run_library.gd")
	var transfer = load("res://scripts/world/run_exchange.gd")
	game.go_to_menu()
	await scene_changed
	await frames(24)
	var menu = current_scene
	await shot("runs-first")
	await act(menu, "RUN_SAVES")
	if not menu._panel_open:
		expect(false, "shelf available before starting a game")
		return
	var shelf = menu._center.get_child(0)
	expect(shelf._blank.visible and shelf._export_file.disabled, "empty library offers import")
	await shot("runs-empty")
	shelf._picker._receive("No saves here")
	expect(shelf._note.text != "" and shelf._items.is_empty(), "invalid payload is inert")
	var local = boards.build(1, "normal")
	var raw: Dictionary = local.to_save()
	local.free()
	# Named layouts must come from the live game with the battle systems.
	expect(not transfer._allowed(raw), "incomplete exchange rejected")
	expect(boards.start(1), "make fresh practice")
	await game.sim_started
	current_scene.sim.paused = true
	var d: Dictionary = current_scene.sim.to_save()
	d.saved_msec = int(Time.get_unix_time_from_system() * 1000)
	d.profile = {"id":"support_secret"}
	d.systems.plugin = "user://settings.json"
	var item := {"data": d, "stamp": d.saved_msec}
	var bytes: PackedByteArray = transfer.encode(item)
	expect(bytes.size() > 0 and bytes.size() < transfer.LIMIT, "portable file")
	var message := bytes.get_string_from_utf8()
	var valid: Dictionary = transfer.decode(message)
	expect(not valid.is_empty() and valid.lab == 1, "portable practice identity")
	if valid.is_empty():
		return
	expect(not message.contains("user://") and not message.contains("support_secret") and not message.contains("settings.json"), "no local paths or profile")
	expect(valid.kind == "RUN_TEMP" and not valid.data.has("profile") and not valid.data.systems.has("plugin"), "only known run fields travel")
	expect(d.has("profile") and d.systems.has("plugin"), "export leaves source fields unchanged")
	d.erase("profile")
	d.systems.erase("plugin")
	expect(transfer.decode(message.left(-1)).is_empty(), "truncated file")
	expect(transfer.decode("X".repeat(transfer.LIMIT + 1)).is_empty(), "excessive file")
	var envelope: Dictionary = JSON.parse_string(message)
	envelope.payload += " "
	expect(transfer.decode(JSON.stringify(envelope)).is_empty(), "changed text fails integrity check")
	for extra in [{"mode":"endless"}, {"level_id":"airlock"}, {"stats":{"practice_board":510}}, {"stats":{"practice_board":1.5}}]:
		var broken: Dictionary = d.duplicate(true)
		broken.merge(extra, true)
		expect(not transfer._allowed(broken), "bad lab identity " + str(extra))
	var later: Dictionary = d.duplicate(true)
	later.stats[boards.MARK] = 111
	later.level_id = boards.entry(111).art
	expect(transfer.locked({"data":later}), "foreign campaign gates")
	game.go_to_menu()
	await scene_changed
	await frames(23)
	menu = current_scene
	await act(menu, "RUN_SAVES")
	shelf = menu._center.get_child(0)
	var picker = shelf._picker
	var temp := FileAccess.create_temp(FileAccess.READ_WRITE, "hemo-qa", "json", true)
	var path := temp.get_path_absolute()
	temp.close()
	picker._bytes = bytes
	picker._picked(path, true)
	expect(FileAccess.get_file_as_bytes(path) == bytes, "export actual bytes")
	picker._picked(path, false)
	DirAccess.remove_absolute(path)
	picker._bytes = bytes
	picker._picked(ProjectSettings.globalize_path(store.MANUAL), true)
	expect(not FileAccess.file_exists(store.MANUAL), "cannot export directly over a local slot")
	picker._receive(message)
	await frames(5)
	expect(not shelf._blank.visible and shelf._items.size() == 1, "one imported item, no duplicates")
	expect(lib.scan().all.is_empty(), "preview does not take a slot")
	await shot("runs-import")
	shelf._play.pressed.emit()
	await game.sim_started
	expect(boards.index(current_scene.sim) == 1, "launch from portable copy")
	expect(current_scene.sim.organs.size() == d.organs.size() and current_scene.sim.paused, "imported organs and pause")
	expect(not FileAccess.file_exists(boards.slot(1)), "playing leaves local lab untouched")
	await frames()
	expect(not FileAccess.file_exists(game.pending.load_path), "temporary copy removed")
	var hud = current_scene.hud
	var reef: String = boards.slot(1)
	hud._open_pause_menu()
	var parallel: Dictionary = d.duplicate(true)
	parallel.biomass -= 25.0
	put(reef, parallel)
	var previous := FileAccess.get_file_as_bytes(reef)
	hud._ask_save()
	if not hud._confirming:
		expect(false, "same seed and time still require confirmation on import")
		return
	expect(previous == FileAccess.get_file_as_bytes(reef), "identical map cannot hide a different run")
	hud._menu_content.get_child(1).pressed.emit()
	var kept := FileAccess.get_file_as_bytes(reef)
	expect(previous == FileAccess.get_file_as_bytes(reef + ".bak"), "backup holds the replaced local run")
	expect(hud._already_saved(hud._slot_header()), "recognise current save")
	hud._save_game()
	expect(previous == FileAccess.get_file_as_bytes(reef + ".bak"), "repeat save keeps previous run")
	expect(kept == FileAccess.get_file_as_bytes(reef), "repeat save avoids needless rewrite")
	current_scene.sim.biomass += 1.0
	expect(not hud._already_saved(hud._slot_header()), "edits while time is frozen still count")
	hud._leave(false)
	if not hud._confirming:
		expect(false, "ask before leaving a modified board")
		return
	put(reef, parallel)
	hud._menu_content.get_child(1).pressed.emit()
	expect(previous == FileAccess.get_file_as_bytes(reef), "stale exit cannot overwrite a changed slot")
	hud._ask_save()
	if not hud._confirming:
		expect(false, "another writer replaced our copy")
		return
	hud._menu_content.get_child(1).pressed.emit()
	hud._leave(false)
	if current_scene != null and hud._confirming:
		expect(false, "no second prompt immediately after saving")
		game.go_to_menu()
	await scene_changed
	expect(current_scene != null and current_scene.get("sim") == null, "one save then exit")
