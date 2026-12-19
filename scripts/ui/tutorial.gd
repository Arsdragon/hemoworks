extends CanvasLayer
## Guided first-run tutorial for campaign games.

const FIRST_STEP := 1
const LAST_STEP := 10
const PANEL_LEFT := 24.0
const PANEL_RIGHT := 392.0
const PANEL_TOP := -326.0
const PANEL_BOTTOM := -96.0
const HIGHLIGHT_MARGIN := 34.0

var sim: Sim
var _step := FIRST_STEP
var _pulse_time := 0.0
var _overlay: Control
var _panel: PanelContainer
var _counter: Label
var _title: Label
var _body: Label
var _next_button: Button
var _skip_button: Button


func _init() -> void:
	layer = 4
	process_mode = Node.PROCESS_MODE_ALWAYS


func setup(s: Sim) -> void:
	sim = s
	if sim == null or sim.mode != "campaign" or bool(Game.settings.get("tutorial_done", false)) or sim.time >= 5.0:
		queue_free()
		return
	_build_ui()
	if not sim.ticked.is_connected(_on_sim_tick):
		sim.ticked.connect(_on_sim_tick)
	if not Loc.language_changed.is_connected(_refresh_text):
		Loc.language_changed.connect(_refresh_text)
	_refresh_text()


func _build_ui() -> void:
	_overlay = Control.new()
	_overlay.name = "TutorialOverlay"
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_highlight)
	add_child(_overlay)

	_panel = PanelContainer.new()
	_panel.name = "TutorialPanel"
	_panel.anchor_left = 0.0
	_panel.anchor_top = 1.0
	_panel.anchor_right = 0.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = PANEL_LEFT
	_panel.offset_top = PANEL_TOP
	_panel.offset_right = PANEL_RIGHT
	_panel.offset_bottom = PANEL_BOTTOM
	_panel.custom_minimum_size = Vector2(350.0, 210.0)
	_panel.theme = UITheme.get_theme()
	_panel.add_theme_stylebox_override("panel", UITheme.sbox(UITheme.BG, 16, UITheme.BORDER, 1, 14))
	add_child(_panel)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 7)
	_panel.add_child(content)

	_counter = Label.new()
	_counter.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_counter.add_theme_color_override("font_color", UITheme.ACCENT)
	_counter.add_theme_font_size_override("font_size", 13)
	content.add_child(_counter)

	_title = Label.new()
	_title.add_theme_color_override("font_color", UITheme.TEXT)
	_title.add_theme_font_size_override("font_size", 19)
	_title.add_theme_font_override("font", UITheme.font(700))
	_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_title)

	_body = Label.new()
	_body.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	_body.add_theme_font_size_override("font_size", 15)
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(_body)

	var actions := HBoxContainer.new()
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 10)
	content.add_child(actions)

	_skip_button = Button.new()
	_skip_button.flat = true
	_skip_button.focus_mode = Control.FOCUS_NONE
	_skip_button.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	_skip_button.add_theme_color_override("font_hover_color", UITheme.ACCENT)
	_skip_button.add_theme_font_size_override("font_size", 13)
	_skip_button.pressed.connect(_on_skip_pressed)
	actions.add_child(_skip_button)

	_next_button = Button.new()
	_next_button.custom_minimum_size = Vector2(96.0, 38.0)
	_next_button.focus_mode = Control.FOCUS_NONE
	_next_button.pressed.connect(_on_next_pressed)
	actions.add_child(_next_button)


func _refresh_text() -> void:
	if _counter == null:
		return
	_counter.text = Loc.t("TUT_STEP_COUNT", [_step, LAST_STEP])
	_title.text = Loc.t(_title_key(_step))
	_body.text = Loc.t(_body_key(_step))
	_skip_button.text = Loc.t("TUT_SKIP")
	_next_button.text = Loc.t("TUT_FINISH") if _step == LAST_STEP else Loc.t("TUT_NEXT")
	_next_button.visible = _is_info_step(_step) or _step == LAST_STEP


func _title_key(step_id: int) -> String:
	match step_id:
		1: return "TUT_TITLE_1"
		2: return "TUT_TITLE_2"
		3: return "TUT_TITLE_3"
		4: return "TUT_TITLE_4"
		5: return "TUT_TITLE_5"
		6: return "TUT_TITLE_6"
		7: return "TUT_TITLE_7"
		8: return "TUT_TITLE_8"
		9: return "TUT_TITLE_9"
		_: return "TUT_TITLE_10"


func _body_key(step_id: int) -> String:
	match step_id:
		1: return "TUT_BODY_1"
		2: return "TUT_BODY_2"
		3: return "TUT_BODY_3"
		4: return "TUT_BODY_4"
		5: return "TUT_BODY_5"
		6: return "TUT_BODY_6"
		7: return "TUT_BODY_7"
		8: return "TUT_BODY_8"
		9: return "TUT_BODY_9"
		_: return "TUT_BODY_10"


func _is_info_step(step_id: int) -> bool:
	return step_id == 1 or step_id == 5 or step_id == 6 or step_id == 9


func _on_sim_tick() -> void:
	if sim == null or sim.ended:
		return
	_hold_first_waves()
	if _step == 2 and _vessel_path_ready():
		_advance_step()
	elif _step == 3 and _has_connected_organ("lung"):
		_advance_step()
	elif _step == 4 and _gut_ready():
		_advance_step()
	elif _step == 7 and _has_connected_organ("liver"):
		_advance_step()
	elif _step == 8 and _has_turret():
		_advance_step()


func _hold_first_waves() -> void:
	if _step > 7:
		return
	var world := get_tree().current_scene
	if world == null or not ("waves" in world):
		return
	var waves: Object = world.get("waves")
	if waves != null and "time_to_next" in waves and float(waves.get("time_to_next")) < 45.0:
		waves.set("time_to_next", 45.0)


func _vessel_path_ready() -> bool:
	return sim.network != null and sim.network.order.size() >= 4


func _has_connected_organ(def_id: String) -> bool:
	for organ in sim.organs:
		var o: Organ = organ
		if o.def_id == def_id and o.connected:
			return true
	return false


func _gut_ready() -> bool:
	for organ in sim.organs:
		var o: Organ = organ
		if o.def_id == "gut" and o.connected and o.efficiency > 0.2:
			return true
	return false


func _has_turret() -> bool:
	for organ in sim.organs:
		var o: Organ = organ
		if o.has_role("turret_aoe") or o.has_role("turret_ranged"):
			return true
	return false


func _on_next_pressed() -> void:
	if _step == LAST_STEP:
		_finish_tutorial()
	else:
		_advance_step()


func _on_skip_pressed() -> void:
	Game.set_setting("tutorial_done", true)
	_hide_tutorial()


func _advance_step() -> void:
	if _step >= LAST_STEP:
		_finish_tutorial()   # the finish has its own sound: no step chime under it
		return
	Audio.play_sfx("notify_good")
	_step += 1
	_refresh_text()
	_overlay.queue_redraw()


func _finish_tutorial() -> void:
	Game.set_setting("tutorial_done", true)
	Audio.play_sfx("achievement")   # the tutorial finish counts as an achievement moment
	_hide_tutorial()


func _hide_tutorial() -> void:
	if sim != null and sim.ticked.is_connected(_on_sim_tick):
		sim.ticked.disconnect(_on_sim_tick)
	if Loc.language_changed.is_connected(_refresh_text):
		Loc.language_changed.disconnect(_refresh_text)
	queue_free()


func _process(delta: float) -> void:
	_pulse_time += delta
	if _overlay != null:
		_overlay.queue_redraw()


func _draw_highlight() -> void:
	if sim == null or sim.grid == null or not _has_highlight():
		return
	var target: Vector2 = _highlight_world_position()
	if target == Vector2(-1.0, -1.0):
		return
	var screen_pos: Vector2 = _overlay.get_viewport().get_canvas_transform() * target
	var viewport_size: Vector2 = _overlay.get_viewport_rect().size
	var safe_rect := Rect2(Vector2(HIGHLIGHT_MARGIN, HIGHLIGHT_MARGIN),
			viewport_size - Vector2(HIGHLIGHT_MARGIN * 2.0, HIGHLIGHT_MARGIN * 2.0))
	var pulse: float = 0.5 + 0.5 * sin(_pulse_time * 3.2)
	if safe_rect.has_point(screen_pos):
		_draw_ring(screen_pos, 22.0 + pulse * 4.0, pulse)
	else:
		_draw_edge_arrow(screen_pos, safe_rect, pulse)


func _has_highlight() -> bool:
	return _step == 2 or _step == 4 or _step == 8


func _highlight_world_position() -> Vector2:
	if _step == 2 and sim.heart != null:
		return sim.heart.center()
	if _step == 4:
		return _nearest_nutrient_position()
	if _step == 8 and not sim.grid.breaches.is_empty():
		return Grid.cell_center(sim.grid.breaches[0])
	return Vector2(-1.0, -1.0)


func _nearest_nutrient_position() -> Vector2:
	if sim.heart == null:
		return Vector2(-1.0, -1.0)
	var best := Vector2(-1.0, -1.0)
	var best_distance: float = INF
	for y in range(sim.grid.h):
		for x in range(sim.grid.w):
			var cell := Vector2i(x, y)
			var index: int = sim.grid.idx(cell)
			if sim.grid.tissue[index] != Grid.T_NUTRIENT or sim.grid.nutrient[index] <= 0.0:
				continue
			var position: Vector2 = Grid.cell_center(cell)
			var distance: float = position.distance_squared_to(sim.heart.center())
			if distance < best_distance:
				best_distance = distance
				best = position
	return best


func _draw_ring(center: Vector2, radius: float, pulse: float) -> void:
	var glow := Color(UITheme.ACCENT.r, UITheme.ACCENT.g, UITheme.ACCENT.b, 0.10 + pulse * 0.08)
	var ring := Color(UITheme.ACCENT.r, UITheme.ACCENT.g, UITheme.ACCENT.b, 0.62 + pulse * 0.32)
	_overlay.draw_circle(center, radius + 8.0, glow)
	_overlay.draw_arc(center, radius, 0.0, TAU, 48, ring, 3.0, true)
	_overlay.draw_arc(center, radius - 6.0, 0.0, TAU, 48, Color(ring.r, ring.g, ring.b, ring.a * 0.55), 1.5, true)


func _draw_edge_arrow(target: Vector2, safe_rect: Rect2, pulse: float) -> void:
	var viewport_center: Vector2 = _overlay.get_viewport_rect().size * 0.5
	var direction: Vector2 = target - viewport_center
	if direction.length_squared() < 0.001:
		direction = Vector2.RIGHT
	direction = direction.normalized()
	var edge: Vector2 = target.clamp(safe_rect.position, safe_rect.end)
	if safe_rect.has_point(target):
		edge = viewport_center + direction * 100.0
		edge = edge.clamp(safe_rect.position, safe_rect.end)
	var side: Vector2 = Vector2(-direction.y, direction.x)
	var size: float = 14.0 + pulse * 2.0
	_overlay.draw_circle(edge, size + 6.0, Color(UITheme.ACCENT.r, UITheme.ACCENT.g, UITheme.ACCENT.b, 0.16))
	var points := PackedVector2Array([
		edge + direction * size,
		edge - direction * size * 0.75 + side * size * 0.72,
		edge - direction * size * 0.75 - side * size * 0.72,
	])
	_overlay.draw_colored_polygon(points, Color(UITheme.ACCENT.r, UITheme.ACCENT.g, UITheme.ACCENT.b, 0.92))
