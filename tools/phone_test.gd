extends "res://tools/touch_test.gd"
## Real viewport size changes, using the same input paths as touch_test.
## Only run in an isolated profile. No local saves or profile are reused.

const UPRIGHT := Vector2i(610, 1280)
const WIDE := Vector2i(1280, 610)
const SHAPES := [UPRIGHT, WIDE, Vector2i(360, 800), Vector2i(800, 360),
	Vector2i(540, 960), Vector2i(960, 540), Vector2i(768, 1024),
	Vector2i(1024, 768), Vector2i(900, 920), Vector2i(720, 720)]


func _resize(pixels: Vector2i) -> void:
	root.size = pixels
	await _step(9)
	var view := root.get_visible_rect().size
	_check((view.y > view.x) == (pixels.y > pixels.x), "orientation tracks viewport " + str(pixels))


func _inside(c: Control, name: String) -> void:
	var rect := c.get_global_rect()
	_check(c.is_visible_in_tree() and rect.has_area() and root.get_visible_rect().grow(1.0).encloses(rect),
		"%s %s inside %s" % [name, rect, root.size])


func _apart(a: Control, b: Control, name: String) -> void:
	if a.is_visible_in_tree() and b.is_visible_in_tree():
		_check(not a.get_global_rect().grow(-1).intersects(b.get_global_rect().grow(-1)),
			"%s at %s %s vs %s" % [name, root.size, a.get_global_rect(), b.get_global_rect()])


func _run() -> void:
	if OS.get_environment("HEMOWORKS_QA") != "1" or not "--touch" in OS.get_cmdline_user_args():
		quit(2)
		return
	game = root.get_node("Game")
	for lang in ["ru", "en"]:
		root.get_node("Loc").set_language(lang)
		game.settings.reduced_motion = lang == "en"
		game.settings.high_contrast = lang == "en"
		await _menus()
		await _battle()
		await _sheets()
		await _suggestions()
		await _lesson()
		current_scene.queue_free()
		await _step(8)
	print("PHONE ", passed, "/", checks, " passed")
	load("res://scripts/ui/ark_shutdown.gd").request(self, 0 if passed == checks else 1)


func _menus() -> void:
	await _resize(UPRIGHT)
	var menu = load("res://scenes/main.tscn").instantiate()
	root.add_child(menu)
	current_scene = menu
	await _step(38)
	_inside(menu._main_col, "upright menu")
	for b in menu._buttons:
		_inside(b, b.text)
	menu._open_new_game()
	await _step(12)
	var panel = menu._center.get_child(0)
	for b in panel._mode_buttons:
		_inside(b, "mode")
	panel._show_setup("sandbox")
	panel._select_layout(2)
	for dim in [UPRIGHT, WIDE, UPRIGHT]:
		await _resize(dim)
		_inside(panel, "practice menu")
		_inside(panel._start_btn, "practice start")
		_check(panel._layout == 2, "kept selected board")
	menu._close_overlay()
	await _step(9)
	menu._open_settings()
	await _step(12)
	for dim in [WIDE, UPRIGHT]:
		await _resize(dim)
		_inside(menu._center.get_child(0), "options")
	menu._close_overlay()
	await _step(8)
	menu._open_campaign_map()
	await _step(12)
	var wards = menu._center.get_child(0)
	for dim in [UPRIGHT, WIDE]:
		await _resize(dim)
		_inside(wards, "campaign")
		_inside(wards._view, "ward map")
	wards._survey()
	await _step(12)
	for dim in [UPRIGHT, WIDE]:
		await _resize(dim)
		_inside(wards.survey.drill, "drill")
		_inside(wards.survey.field, "ward preview")
		_inside(wards.survey.back, "preview close")
	wards.survey._close()
	await _step(10)
	menu._close_overlay()
	await _step(10)


func _battle() -> void:
	await _load(2)
	var mass: float = s.biomass
	var pipes: PackedByteArray = s.grid.vessel.duplicate()
	var camera_pos: Vector2 = w.camera.position
	var camera_zoom: Vector2 = w.camera.zoom
	var organs: int = s.organs.size()
	await _button(hud._build_buttons["vessel"])
	for dim: Vector2i in SHAPES:
		var center := root.get_visible_rect().size * 0.5
		var point := center - Vector2(114, 0)
		_touch(0, point, true)
		_drag(0, point + Vector2(55, 11))
		await _step(9)
		var lens = dock.gestures.lens
		_inside(lens.glass, "inspection lens")
		_check(lens.cell == tool._drag_to, "magnifier follows the live preview cell")
		_check(not lens.glass.get_global_rect().has_point(point + Vector2(55, 11)), "lens above or beside fingertip")
		_check(tool.is_drawing(), "preview begins before resize")
		await _resize(dim)
		_touch(0, point + Vector2(55, 11), false)
		await _step()
		_check(not lens.visible, "lens dismissed after a turn")
		_check(not tool.is_drawing() and dock.gestures._touches.is_empty(), "old stroke cancelled")
		_check(s == current_scene.sim and tool.selected == "vessel" and s.paused, "same run, tool and pause")
		_check(s.biomass == mass and pipes == s.grid.vessel and organs == s.organs.size(), "no accidental construction")
		_check(w.camera.position.is_equal_approx(camera_pos) and w.camera.zoom.is_equal_approx(camera_zoom), "camera retained")
		_check(hud._vitals_grid.columns == (3 if dim.y > dim.x else 6), "vital layout")
		var radar: Control = hud.tactical.radar
		for c in [dock.menu, dock._dock, dock.catalog, dock.undo, dock.clear_tool, hud._vitals_panel,
				hud.tactical._home, hud.tactical._fold, hud.tactical.overview, hud.tactical._radar_open,
				hud._ability_box, hud._wave_box, hud.scope.strip, radar, w.evolution._btn]:
			_inside(c, str(c.name))
		for id in hud._build_buttons:
			_inside(hud._build_buttons[id], id)
		_apart(hud._wave_box, hud._ability_box, "waves and abilities")
		_apart(hud._vitals_panel, hud._wave_box, "vitals and waves")
		_apart(hud._vitals_panel, dock.menu, "vitals and menu")
		_apart(hud._ability_box, dock.menu, "abilities and menu")
		_apart(radar, dock._dock, "radar and tools")
		_apart(hud.tactical._home, hud.tactical.overview, "heart and overview")
		_apart(hud.tactical.overview, hud.tactical._fold, "overview and fold")
		_apart(hud.tactical._radar_open, hud.tactical._home, "chart and heart")
		_check(hud.tactical.overview.size.x >= 56, "large overview target")
		_apart(w.evolution._btn, dock._dock, "evolution and tools")
		_apart(hud._ability_box, radar, "abilities and radar")
		_check(not dock.over_ui(root.get_visible_rect().get_center()), "usable field centre")
	await _resize(UPRIGHT)
	var center := root.get_visible_rect().get_center()
	_touch(0, center, true)
	await _step(9)
	_check(dock.gestures.lens.visible, "loupe shown on hold")
	_touch(1, center + Vector2(70, 0), true)
	_check(not dock.gestures.lens.visible, "loupe cancelled on second finger")
	_touch(0, center, false)
	_touch(1, center + Vector2(70, 0), false)
	await _step(2)
	await _button(hud.tactical.overview)
	await _step(13)
	_check(hud.tactical.overview._active, "overview by touch")
	await _resize(WIDE)
	await _step(5)
	_check(hud.tactical.overview._active and w.camera.zoom.x < 0.53, "overview reframed after turn")
	await _button(hud.tactical.overview)
	await _step(13)
	_check(camera_pos.is_equal_approx(w.camera.position) and camera_zoom.is_equal_approx(w.camera.zoom), "overview return")
	_check(s.biomass == mass and pipes == s.grid.vessel and tool.selected == "vessel", "tool and tissue preserved")
	await _resize(UPRIGHT)
	await _button(dock.clear_tool)
	await _tap(root.get_visible_rect().get_center())
	_check(hud._pinned_organ == s.heart, "portrait touch picks heart")
	await _step(5)
	_inside(hud._inspector_panel, "inspector")
	_apart(hud._inspector_panel, w.evolution._btn, "inspector and evolution")
	await _resize(WIDE)
	_check(hud._pinned_organ == s.heart, "selection retained")
	await _button(dock.clear_tool)


func _sheets() -> void:
	await _button(dock.catalog)
	_check(dock.is_open(), "catalogue open")
	await _button(dock._cards.lung)
	for dim in [UPRIGHT, WIDE, UPRIGHT]:
		await _resize(dim)
		_check(paused and dock._candidate == "lung", "catalogue retained")
		_inside(dock._accept, "confirm")
		_inside(dock._sheet_close, "catalogue close")
		for c in dock._cards.values():
			_inside(c, "catalogue item")
	await _button(dock._accept)
	_check(not paused and tool.selected == "lung", "portrait pick")
	await _button(hud.tactical._radar_open)
	_check(hud.tactical.is_open and paused, "chart opened")
	await _button(hud.tactical._tabs[1])
	for dim in [WIDE, UPRIGHT]:
		await _resize(dim)
		_check(hud.tactical.lens == 1, "map layer retained")
		_inside(hud.tactical._close, "chart close")
		_inside(hud.tactical.chart, "chart")
		_inside(hud.tactical._plan_button, "supply plan")
	await _button(hud.tactical._close)
	await _button(hud.scope.strip)
	_check(hud.scope.is_open and paused, "schedule opened")
	await _button(hud.scope._cards[2])
	for dim in [WIDE, UPRIGHT]:
		await _resize(dim)
		_check(hud.scope._selected == 3, "forecast retained")
		_inside(hud.scope._back, "schedule close")
		_inside(hud.scope._next_wave, "schedule next")
		for c in hud.scope._cards:
			_inside(c, "wave")
	await _button(hud.scope._back)
	await _button(dock.menu)
	await _step(12)
	for dim in [WIDE, UPRIGHT]:
		await _resize(dim)
		_inside(hud._menu_panel, "pause")
		_check(hud.is_menu_open(), "pause retained")
	hud._close_menu()
	await _step(10)
	w.evolution.open()
	await _step(12)
	for dim in [WIDE, UPRIGHT]:
		await _resize(dim)
		_inside(w.evolution._window, "evolution")
	w.evolution.close()
	await _step(12)


func _suggestions() -> void:
	# A touch-only shortcut must never place a building. Construct the
	# first branch while paused, rotate partway through and then undo it.
	await _resize(UPRIGHT)
	game.start_game("sandbox", 54277, "", "normal")
	await game.sim_started
	await _step(24)
	w = current_scene
	s = w.sim
	hud = w.hud
	tool = w.build_tool
	dock = hud.touch
	s.paused = true
	var origin: Vector2i = s.heart.cell
	var cost_before: float = s.biomass
	var clock: float = s.time
	var loc = root.get_node("Loc")
	_check(dock.goal_tool != null and hud._goal_key == "HUD_GOAL_LUNG", "first build shortcut")
	if dock.goal_tool == null:
		return
	for dim in [UPRIGHT, WIDE, Vector2i(360, 800), Vector2i(900, 920), UPRIGHT]:
		await _resize(dim)
		_inside(dock.goal_tool, "goal tool")
		_inside(hud._goal_label, "action hint")
		_apart(hud._goal_panel, hud._vitals_panel, "hint and vitals")
		_check(hud._goal_panel.size.y <= 82 and not dock.over_ui(root.get_visible_rect().get_center()), "compact hint")
		_check(hud._goal_label.text == loc.t("TOUCH_HUD_GOAL_LUNG"), "gesture instead of hotkey")
	await _button(dock.goal_tool)
	_check(tool.selected == "lung" and s.organs.size() == 1 and s.biomass == cost_before, "select without spending")
	await _tap(_screen(Vector2(origin + Vector2i(5, 1)) * 32))
	_check(s.organs.size() == 2 and hud._goal_key == "HUD_LINK_LUNG", "connect new lung")
	await _resize(WIDE)
	_check(hud._goal_label.text == loc.t("TOUCH_HUD_LINK_LUNG"), "direction survives rotation")
	await _button(dock.goal_tool)
	_check(tool.selected == "vessel", "select connection")
	var joint := origin + Vector2i(3, 1)
	await _tap(_screen(Vector2(joint) * 32 + Vector2(16, 16)))
	_check(s.grid.get_vessel(joint) != Grid.V_NONE and hud._goal_key == "HUD_GOAL_GUT", "paused connection preview")
	_check(s.grid.vessels_dirty and s.time == clock and s.paused, "preview never advances simulation")
	await _resize(UPRIGHT)
	await _button(dock.goal_tool)
	_check(tool.selected == "gut", "next shortcut")
	await _button(dock.undo)
	_check(s.grid.get_vessel(joint) == Grid.V_NONE and hud._goal_key == "HUD_LINK_LUNG", "undo restores instruction")
	_check(tool.selected == "gut" and s.time == clock, "advice does not switch tools")
	for key in ["HUD_GENES_READY", "TL_S33B_TEXT", "HUD_REMOVE_DESC", "CX_ART_GENES"]:
		var hint: String = dock.gestures.phrase(key)
		_check(hint == loc.t("TOUCH_" + key) and hint != "TOUCH_" + key, "localized " + key)


func _lesson() -> void:
	game.start_game("tutorial")
	await game.sim_started
	await _step(10)
	var lesson = current_scene.get_node("Tutorial")
	for dim in [WIDE, UPRIGHT, Vector2i(900, 920)]:
		await _resize(dim)
		_inside(lesson._card, "lesson")
		_apart(lesson._card, current_scene.hud.touch._dock, "lesson and tools")
		_apart(lesson._card, current_scene.hud._wave_box, "lesson and controls")
