extends SceneTree
## Integration tests for the touch-only interface, including Android-style
## mouse emulation. tools/qa.py supplies a temporary user data directory.

var passed := 0
var checks := 0
var w
var hud
var tool
var dock
var s
var game

func _initialize() -> void:
	call_deferred("_run")

func _step(count: int = 2) -> void:
	for i in count:
		await process_frame

func _check(ok: bool, text: String) -> void:
	checks += 1
	if ok:
		passed += 1
	else:
		print("TOUCH FAIL ", text)

func _touch(id: int, pos: Vector2, down: bool, cancel: bool = false) -> void:
	var e := InputEventScreenTouch.new()
	e.index = id
	e.position = pos
	e.pressed = down
	e.canceled = cancel
	root.push_input(e, true)

func _drag(id: int, pos: Vector2) -> void:
	var e := InputEventScreenDrag.new()
	e.index = id
	e.position = pos
	root.push_input(e, true)

func _mouse(pos: Vector2, down: bool) -> void:
	var e := InputEventMouseButton.new()
	e.device = InputEvent.DEVICE_ID_EMULATION
	e.button_index = MOUSE_BUTTON_LEFT
	e.position = pos
	e.global_position = pos
	e.pressed = down
	root.push_input(e, true)

func _tap(pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.device = InputEvent.DEVICE_ID_EMULATION
	mm.position = pos
	mm.global_position = pos
	root.push_input(mm, true)
	_mouse(pos, true)
	_touch(0, pos, true)
	_mouse(pos, false)
	_touch(0, pos, false)
	await _step(4)

func _button(b: Control) -> void:
	await _tap(b.get_global_rect().get_center())

func _screen(p: Vector2) -> Vector2:
	return root.get_canvas_transform() * p

func _load(n: int) -> void:
	var boards = load("res://scripts/world/practice_boards.gd")
	_check(boards.start(n), "start layout")
	await _step(24)
	w = current_scene
	s = w.sim
	hud = w.hud
	tool = w.build_tool
	dock = hud.touch
	_check(dock != null and dock.visible, "touch toolbar visible")
	s.paused = true

func _run() -> void:
	game = root.get_node("Game")
	for lang in ["ru", "en"]:
		root.get_node("Loc").set_language(lang)
		game.settings.reduced_motion = lang == "en"
		game.settings.high_contrast = lang == "en"
		await _load(2)
		await _motion()
		await _catalog()
		await _map()
		await _load(3)
		await _bridge()
		await _load(1)
		await _nutrients()
	current_scene.queue_free()
	await _step(6)
	print("TOUCH ", passed, "/", checks, " passed")
	quit(int(passed != checks))

func _motion() -> void:
	var center := root.get_visible_rect().size * 0.5
	var cam = w.camera
	var at: Vector2 = cam.position
	var start_zoom: float = cam.zoom.x
	var pipes: PackedByteArray = s.grid.vessel.duplicate()
	var mass: float = s.biomass
	await _tap(center)
	_check(hud._pinned_organ == s.heart, "tap to diagnose heart")
	await _button(dock.clear_tool)
	_check(hud._pinned_organ == null, "dismiss pinned organ")
	_touch(0, center, true)
	_drag(0, center + Vector2(105, 0))
	_touch(0, center + Vector2(105, 0), false)
	await _step()
	_check(cam.position.x < at.x - 50 and hud._pinned_organ == null, "pan without tapping")
	cam.focus_world(at)
	await _button(hud._build_buttons["vessel"])
	_check(tool.selected == "vessel", "quick select")
	var left := center - Vector2(160, 0)
	var right := center + Vector2(160, 0)
	_touch(0, left, true)
	_drag(0, left + Vector2(20, 0))
	await _step()
	_check(tool.is_drawing() and s.grid.vessel == pipes, "nothing built while dragging")
	_touch(1, right, true)
	_check(not tool.is_drawing(), "second finger discards pending line")
	_drag(0, left - Vector2(110, 0))
	_drag(1, right + Vector2(110, 0))
	_touch(0, left, false)
	_touch(1, right, false)
	await _step()
	_check(cam.zoom.x > start_zoom * 1.4 and s.grid.vessel == pipes and s.biomass == mass, "pinch without construction")
	cam.zoom = Vector2.ONE * start_zoom
	cam.focus_world(at)
	var site := Vector2i(-1, -1)
	for i in s.grid.vessel.size():
		var c: Vector2i = s.grid.cell_of(i)
		if _screen(Vector2(c * 32) + Vector2(16, 16)).distance_to(center) > 204:
			continue
		var good := true
		for n in 4:
			var cell := c + Vector2i(n, 0)
			if not s.grid.is_free(cell) or s.can_place_vessel(cell, "vessel") != "":
				good = false
		if good:
			site = c
			break
	_check(site.x >= 0, "short construction site")
	var a := _screen(Vector2(site * 32) + Vector2(16, 16))
	var b := _screen(Vector2(site * 32) + Vector2(112, 16))
	_touch(0, a, true)
	_drag(0, b)
	_touch(0, b, false, true)
	_check(s.grid.vessel == pipes and s.biomass == mass, "cancelled stroke")
	_touch(0, a, true)
	_drag(0, b)
	_touch(0, dock.catalog.get_global_rect().get_center(), false)
	_check(s.grid.vessel == pipes, "lifting over toolbar cancels")
	_mouse(a, true)
	_touch(0, a, true)
	_drag(0, b)
	_mouse(b, false)
	_touch(0, b, false)
	await _step()
	_check(s.grid.vessel != pipes and tool._undo.size() == 1 and s.biomass == mass - 4 * s.vessel_cost("vessel"), "build once despite emulated mouse")
	await _button(dock.undo)
	_check(s.grid.vessel == pipes and is_equal_approx(mass, s.biomass), "undo whole line")
	await _button(dock.clear_tool)
	_check(tool.selected == "", "clear tool")

func _catalog() -> void:
	var amount: float = s.biomass
	await _button(dock.catalog)
	_check(dock.is_open() and paused, "open build catalogue")
	if not dock.is_open():
		return
	_check(dock._cards.size() == dock._items.size(), "all available tools have a card")
	for id in dock._items:
		var card: Button = dock._cards[id]
		_check(dock._sheet.get_global_rect().encloses(card.get_global_rect()), "inside sheet " + str(id))
	await _button(dock._cards["antibody_gland"])
	_check(dock._candidate == "antibody_gland" and tool.selected == "", "inspect without selecting")
	await _button(dock._accept)
	_check(tool.selected == "antibody_gland" and not paused and s.paused and s.biomass == amount, "select keeps manual pause and biomass")
	await _button(dock.clear_tool)
	await _button(dock.menu)
	_check(hud._menu_kind == "pause" and paused, "open pause from menu key")
	dock.open_help()
	_check(dock.is_open(), "touch help")
	dock.close_sheet()
	_check(paused and hud._menu_kind == "pause", "return to pause")
	hud._close_menu()
	await _step(20)

func _map() -> void:
	var m = hud.tactical
	for button in [m._radar_open, m._home, m._fold]:
		_check(button.size.x >= 56 and button.size.y >= 56, "large radar touch target")
	await _button(m._fold)
	_check(not m.small.visible and not m.is_open, "collapse map")
	await _button(m._fold)
	_check(m.small.visible and not m.is_open, "expand map")
	await _button(m._radar_open)
	_check(m.is_open and paused, "open map without keyboard")
	if not m.is_open:
		return
	_check(m._info.text == root.get_node("Loc").t("TOUCH_SCAN_MOVE"), "touch map hint")
	await _button(m._tabs[1])
	_check(m.lens == 1, "flow tab")
	var middle: Vector2 = m.chart.get_global_rect().get_center()
	_touch(0, middle - Vector2(100, 0), true)
	_touch(1, middle + Vector2(100, 0), true)
	_drag(1, middle + Vector2(250, 0))
	_touch(1, middle + Vector2(250, 0), false)
	_touch(0, middle - Vector2(100, 0), false)
	_check(m.is_open and m.chart.magnification > 1.5, "pinch open chart")
	await _button(m._plan_button)
	_check(m._planner.visible, "plan with touch")
	await _button(m._planner._materials[1])
	_check(m._planner.kind == "artery", "material")
	var old: float = s.biomass
	await _button(m._planner._confirm)
	_check(not m.is_open and s.paused and s.biomass < old, "confirm and keep manual pause")
	await _button(dock.undo)
	_check(is_equal_approx(old, s.biomass), "undo planned route")

func _bridge() -> void:
	var m = hud.tactical
	m.open()
	m._change(1, false)
	await _step()
	await _button(m._places[0])
	var valve := Vector2i(23, 30)
	_check(not m.is_open and not s.grid.conducts(valve), "locate valve without opening")
	await _tap(_screen(Vector2(valve * 32) + Vector2(16, 16)))
	_check(s.grid.conducts(valve), "tap toggles exactly once")

func _nutrients() -> void:
	var m = hud.tactical
	m.open()
	m._change(2, false)
	await _step()
	var p: Vector2 = m.scan.points[0].pos
	await _button(m._places[0])
	_check(not m.is_open and tool.selected == "gut", "select harvester and site in one tap")
	var pos := _screen(p)
	_touch(0, pos, true)
	_touch(1, pos + Vector2(120, 0), true)
	_touch(1, pos + Vector2(120, 0), false)
	_touch(0, pos, false)
	var cell := Vector2i(p / 32.0 - Vector2.ONE)
	_check(s.organ_at(cell) == null, "two fingers place no organs")
	await _tap(pos)
	var o = s.organ_at(cell)
	_check(o != null and o.def_id == "gut", "tap places organ on previewed cell")
