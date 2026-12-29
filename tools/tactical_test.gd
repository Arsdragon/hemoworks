extends SceneTree
## Integration checks. Run via tools/qa.py, which provides a disposable user profile.
## Events go through the viewport just like real shortcuts and clicks.

var checks := 0
var failed := 0
var game
var loc

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		print("TACTICAL FAIL ", label)
		failed += 1

func _step(frames: int = 2) -> void:
	for i in frames:
		await process_frame

func _key(code: Key, physical: Key = KEY_NONE, echo: bool = false, ctrl: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = physical
	event.pressed = true
	event.echo = echo
	event.ctrl_pressed = ctrl
	root.push_input(event, true)
	var release := event.duplicate() as InputEventKey
	release.pressed = false
	root.push_input(release, true)
	await _step()

func _click(pos: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	motion.global_position = pos
	root.push_input(motion, true)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.position = pos
		e.global_position = pos
		e.button_index = button
		e.pressed = down
		root.push_input(e, true)
	await _step()

func _run() -> void:
	game = root.get_node("Game")
	loc = root.get_node("Loc")
	for lang in ["ru", "en"]:
		loc.set_language(lang)
		game.settings.reduced_motion = lang == "en"
		game.settings.high_contrast = lang == "en"
		game.pending = {"level": "thin_air", "mode": "campaign", "seed": 4404}
		var world = load("res://scenes/world.tscn").instantiate()
		root.add_child(world)
		current_scene = world
		await _step(2)
		load("res://scripts/world/debug_shot.gd").build_demo(world.sim)
		await _step(20)
		await _exercise(world)
		current_scene = null
		world.queue_free()
		await _step(3)
	# Release active sounds before the accelerated test tree exits.
	root.get_node("Audio").set_process(false)
	for player in root.get_node("Audio").get_children():
		if player is AudioStreamPlayer or player is AudioStreamPlayer2D:
			player.stop()
	await _step(32)
	print("TACTICAL ", checks - failed, "/", checks, " passed")
	quit(int(failed > 0))

func _exercise(w) -> void:
	var hud = w.hud
	var m = hud.tactical
	var s = w.sim
	var cam = w.camera
	var tool = w.build_tool
	var heart: Vector2 = s.heart.center()
	var seed_state = s.rng.state
	var wound: Vector2 = (Vector2(s.grid.breaches[0]) + Vector2.ONE * 0.5) * 32.0
	_check(m != null and m.radar.visible, "radar is available")
	_check(not hud._wave_box.get_global_rect().intersects(hud._ability_box.get_global_rect()),
			"wave controls do not cover abilities")
	_check(m.small.world_at(m.small.project(wound)).distance_to(wound) < 0.02, "projection round trip")
	await _click(m._fold.get_global_rect().get_center())
	_check(not m.small.visible and m.radar.size.y < 60, "collapse")
	await _click(m._fold.get_global_rect().get_center())
	_check(m.small.visible and m.radar.size.y > 200, "expand")
	s.paused = true
	s.speed = 3.0
	tool.select("vessel")
	var start: float = s.time
	var items: int = s.organs.size()
	var biomass: float = s.biomass
	var view := [cam.position, cam.zoom]
	await _key(KEY_0)
	_check(not m.overview._active and cam.position.is_equal_approx(view[0]), "pump shortcut never moves camera")
	if tool._hotkeys.has("0"):
		_check(tool.selected == str(tool._hotkeys["0"]), "pump still selected by zero")
	tool.select("vessel")
	await _key(KEY_END)
	await _step(20)
	_check(m.overview._active and cam.zoom.x < view[1].x, "fit ward shortcut")
	_check(tool.selected == "vessel" and s.paused and s.speed == 3.0, "live overview preserves build mode and tempo")
	await _click(m.overview.get_global_rect().get_center())
	await _step(20)
	_check(view[0].is_equal_approx(cam.position) and view[1].is_equal_approx(cam.zoom), "restore previous view")
	cam._zoom_at(Vector2(179, 86), 1.12)
	await _click(m.small.global_position + m.small.project(wound))
	await _step(5)
	_check(cam.position.distance_to(wound) < 1.0, "radar jump cancels wheel anchor")
	_check(s.biomass == biomass and not tool.is_drawing(), "no building through the radar")
	await _key(KEY_H)
	_check(cam.position.is_equal_approx(heart), "H returns to the heart")
	await _key(KEY_M)
	_check(not m.is_open, "macrophage key preserved")
	tool.select("vessel")
	await _key(KEY_T, KEY_T, true)
	_check(not m.is_open, "key repeat ignored")
	await _key(KEY_NONE, KEY_T)
	_check(m.is_open and paused and hud.is_menu_open(), "physical T opens on any layout")
	if not m.is_open:
		return
	_check(m._frame.get_global_rect().size.x >= 1400, "expanded chart is laid out")
	var pos: Vector2 = m.chart.global_position + m.chart.project(wound)
	_check(not m.scan.points.is_empty(), "known breach targets")
	var old_view: Rect2 = m.chart.field
	var pivot: Vector2 = m.chart.project(heart) + Vector2(42, -20)
	var under_cursor: Vector2 = m.chart.world_at(pivot)
	var z: Vector2 = cam.zoom
	await _click(m.chart.global_position + pivot, MOUSE_BUTTON_WHEEL_UP)
	_check(m.chart.magnification > 1.0 and m.chart.world_at(pivot).distance_to(under_cursor) < 0.1,
			"wheel anchors to the same map tile")
	await _key(KEY_EQUAL)
	_check(m.chart.magnification > 1.5 and cam.zoom == z, "chart zoom is independent of camera")
	var previous: Vector2 = m.chart.field.position
	await _drag(m.chart.global_position + pivot, Vector2(-47, 36))
	_check(m.chart.field.position.distance_to(previous + Vector2(-47,36)) < 0.1 and m.is_open,
			"a chart drag pans without jumping")
	await _key(KEY_0)
	_check(m.chart.field.is_equal_approx(old_view), "zoom reset fits whole grid")
	for i in m.scan.points.size():
		_check(m.chart.label_at(m.chart._labels[i]) == i, "label hit-test %d" % i)
	await _key(KEY_E)
	await _key(KEY_SPACE)
	await _key(KEY_F1)
	await _key(KEY_X)
	_check(not w.evolution.is_open and not hud._controls_open and tool.selected == "vessel",
			"no keys leak to other panels or build tool")
	await _key(KEY_TAB)
	_check(m.lens == 1, "cycle lenses")
	var path_found := false
	for o in s.organs:
		if o.is_heart() or not o.connected or o.num("flow") <= 0:
			continue
		var route: PackedVector2Array = m.scan.route(o.center())
		if route.size() > 2 and route[0] == o.center() and route[-1] == heart:
			path_found = true
			break
	_check(path_found, "supply route terminates at heart")
	await _key(KEY_RIGHT)
	_check(m.lens == 2 and not m.scan.points.is_empty(), "nutrient sites")
	for item in m.scan.points:
		var corner := Vector2i(item.pos / 32.0 - Vector2(m.scan.bed_size) * 0.5)
		_check(s.can_place_organ("gut", corner) == "", "recommended footprint is clear")
	await _key(KEY_DOWN)
	_check(m._focused == 0, "keyboard target selection")
	await _key(KEY_LEFT)
	await _key(KEY_ESCAPE)
	_check(not m.is_open and not paused and hud._menu_kind == "", "Esc closes only the chart")
	_check(s.paused and s.speed == 3.0 and s.time == start, "manual pause and speed preserved")
	_check(s.rng.state == seed_state and s.organs.size() == items and s.biomass == biomass,
			"no simulation or RNG side effects")
	await _click(m._radar_open.get_global_rect().get_center())
	_check(m.is_open, "header button opens chart")
	await _click(pos)
	_check(not m.is_open and cam.position.distance_to(wound) < 1.0, "map click centres camera")
	_check(tool.selected == "vessel" and not tool.is_drawing(), "no stroke from closing click")
	await _key(KEY_HOME)
	s.paused = false
	await _step(3)
	await _key(KEY_T)
	var frozen: float = s.time
	await _step(7)
	_check(s.time == frozen, "expanded chart freezes a running wave")
	var expected: Vector2 = m.scan.points[0].pos
	await _key(KEY_1)
	_check(not m.is_open and not paused and not s.paused and s.time > frozen, "number resumes play")
	_check(cam.position.distance_to(expected) < 0.1 and tool.selected == "vessel", "target hotkey consumed")
	await _key(KEY_T)
	await _click(Vector2(500,400), MOUSE_BUTTON_RIGHT)
	_check(not m.is_open and tool.selected == "vessel", "right click closes without deselecting")
	await _key(KEY_E)
	await _key(KEY_T)
	_check(w.evolution.is_open and not m.is_open, "evolution wins")
	await _key(KEY_ESCAPE)
	await _step(18)
	tool.select("")
	await _key(KEY_ESCAPE)
	await _key(KEY_T)
	_check(hud._menu_kind == "pause" and not m.is_open, "pause menu wins")
	await _key(KEY_ESCAPE)
	await _step(20)
	_check(not paused and not m.is_open, "clean resume")
	await _plan_checks(w)

func _plan_checks(w) -> void:
	var hud = w.hud
	var s = w.sim
	var m = hud.tactical
	var tool = w.build_tool
	var target = null
	for o in s.organs:
		if o.enabled and o.num("flow") > 0 and not o.connected:
			target = o
			break
	_check(target != null, "demo has a disconnected organ")
	if target == null:
		return
	s.paused = true
	var biomass: float = s.biomass
	var before: PackedByteArray = s.grid.vessel.duplicate()
	var dist: PackedInt32Array = s.network.dist.duplicate()
	var valve: PackedByteArray = s.grid.valve_closed.duplicate()
	var seed_state = s.rng.state
	hud._pinned_organ = target
	await _key(KEY_G)
	_check(m.is_open and m._planner.visible, "G opens pinned organ plan")
	var proposal = m._planner
	var cells: Array[Vector2i] = proposal.cells.duplicate()
	_check(not cells.is_empty() and not proposal._confirm.disabled, "feasible vessel quote")
	_check(m.chart.magnification > 1.0 and m.chart.planned_target == target.center(),
			"short connection is magnified")
	for cell in cells:
		var point: Vector2 = m.chart.project((Vector2(cell) + Vector2.ONE * 0.5) * 32.0)
		_check(Rect2(Vector2.ZERO, m.chart.size).has_point(point), "new pipe is visible in proposal")
	for cell in cells:
		_check(s.grid.is_free(cell), "new tiles only")
	await _key(KEY_R)
	_check(proposal.kind == "artery" and proposal.after.by_id[target.id].connected,
			"quote alternative connects the organ")
	var predicted: float = proposal.after.by_id[target.id].perfusion
	var peak: float = proposal.after.network.max_stress
	_check(s.biomass == biomass and s.grid.vessel == before and s.grid.valve_closed == valve and
			s.network.dist == dist and not s.grid.vessels_dirty and s.rng.state == seed_state and not target.connected,
			"pricing has no impact on live organs, network, biomass, valves or RNG")
	await _key(KEY_ESCAPE)
	_check(m.is_open and not proposal.visible and s.grid.vessel == before and m.chart.magnification == 1.0,
			"cancel preserves the grid and restores previous view")
	await _key(KEY_G)
	s.biomass = 0
	await _key(KEY_ENTER)
	_check(proposal.visible and s.grid.vessel == before and s.biomass == 0, "stale quote cannot build a partial route")
	await _key(KEY_R)
	_check(proposal._confirm.disabled, "insufficient resources disable confirm")
	s.biomass = biomass
	await _key(KEY_V)
	await _key(KEY_R)
	await _key(KEY_ENTER)
	_check(not m.is_open and not paused and s.paused and s.grid.vessels_dirty, "confirm returns to paused field")
	_check(is_equal_approx(biomass - s.biomass, cells.size() * s.vessel_cost("artery")), "price matches construction")
	_check(s.grid.vessel != before and s.grid.valve_closed == valve and tool._undo.size() == 1,
			"route is one undo action and leaves existing valves untouched")
	for cell in cells:
		_check(s.grid.get_vessel(cell) == 2, "artery placed on quoted tile")
	await _key(KEY_T)
	_check(m.scan.forecast != null and m.scan.forecast.by_id[target.id].connected and
			s.grid.vessels_dirty and not target.connected, "dirty grid preview isolated from next tick")
	await _key(KEY_ESCAPE)
	s.paused = false
	await _step(5)
	s.paused = true
	_check(target.connected and is_equal_approx(predicted, target.perfusion) and
			is_equal_approx(peak, s.network.max_stress), "actual solver agrees with forecast")
	await _key(KEY_Z, KEY_NONE, false, true)
	_check(s.grid.vessel == before and s.grid.valve_closed == valve and tool._undo.is_empty(),
			"one undo restores the original layout and valve states")
	_check(is_equal_approx(s.last_refund, 0.0), "undo does not leave residual refund")
	s.paused = false

func _drag(start: Vector2, delta: Vector2) -> void:
	var press := InputEventMouseButton.new()
	press.position = start
	press.global_position = start
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	root.push_input(press, true)
	var motion := InputEventMouseMotion.new()
	motion.position = start + delta
	motion.global_position = motion.position
	motion.relative = delta
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion, true)
	var release := press.duplicate() as InputEventMouseButton
	release.position = start + delta
	release.global_position = release.position
	release.pressed = false
	root.push_input(release, true)
	await _step()
