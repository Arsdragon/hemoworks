extends CanvasLayer
## Always-available instrument for live wards. Only the expanded chart owns a
## tree pause. A manual pause (sim.paused), game speed and build choice survive.

const SupplyPanel = preload("res://scripts/ui/supply_panel.gd")
const INK := Color("#0a1022")
const PAPER := Color("#f3f7ff")
const SEA := Color("#61f7e2")
const MUTED := Color("#b4cfdf")
const DANGER := TacticalScan.Lens.DANGER
const FLOW := TacticalScan.Lens.FLOW
const FOOD := TacticalScan.Lens.FOOD
const HUES := TacticalScan.HUES
const BOX := Vector2(1520, 832)
const RADAR_H := 234.0
const RADAR_SMALL := 49.0
const TOUCH_EXTRA := 29.0

static var _folded := false
var scan: TacticalScan
var radar: Panel
var small: TacticalChart
var chart: TacticalChart
var is_open := false
var lens := DANGER
var _hud
var _world
var _sim: Sim
var _radar_open: Button
var _fold: Button
var _home: Button
var overview := preload("res://scripts/ui/ward_view.gd").new()
var _total: Label
var _cover: Control
var _frame: Panel
var _sidebar: Control
var _back: Button
var _close: Button
var _plus: Button
var _minus: Button
var _planner: SupplyPanel
var _plan_button: Button
var _tabs: Array[Button] = []
var _places: Array[Button] = []
var _stats: Array[Label] = []
var _names: Array[Label] = []
var _icons: Array[TextureRect] = []
var _title: Label
var _time: Label
var _caption: Label
var _hint: Label
var _empty: Label
var _empty_art: Control
var _info: Label
var _coord: Label
var _banner: TextureRect
var _legend: HBoxContainer
var _drag := false
var _clock := 0.0
var _interval := 0.0
var _resume_tree := false
var _focused := -1
var _pan_origin := Vector2.INF
var _pan_prev := Vector2.ZERO
var _panning := false
var _pinch: Dictionary[int, Vector2] = {}
var _pinching := false
var _fit_button: Button
var _beacon: Control
var _beacon_at := Vector2.INF
var _beacon_life := 0.0
var _beacon_bed := false

func setup(s: Sim, parent_hud, world) -> void:
	name = "TacticalMap"
	layer = 8
	process_mode = Node.PROCESS_MODE_ALWAYS
	_hud = parent_hud
	if _hud.touch != null:
		get_viewport().size_changed.connect(_fit_chart_screen, CONNECT_DEFERRED)
	_world = world
	_sim = s
	scan = TacticalScan.new(s)
	scan.refresh()
	_beacon = Control.new()
	_beacon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_beacon.draw.connect(_draw_beacon)
	_hud._root.add_child(_beacon)
	_hud._root.move_child(_beacon, 1)
	_build_radar()
	Loc.language_changed.connect(_translate)
	_translate()
	s.game_over.connect(_ended)

func _slot(parent: Node, node: Control, rect: Rect2) -> void:
	node.position = rect.position
	node.size = rect.size
	parent.add_child(node)

func _label(parent: Node, rect: Rect2, points: int, ink: Color, weight: int = 550,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", ArkArt.font(weight))
	label.add_theme_font_size_override("font_size", points)
	label.add_theme_color_override("font_color", ink)
	label.horizontal_alignment = align
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.clip_text = true
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_slot(parent, label, rect)
	return label

func _image(parent: Node, id: String, rect: Rect2) -> TextureRect:
	var pic := ArkArt.picture(ArkArt.icon(id), Vector2.ZERO)
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_slot(parent, pic, rect)
	return pic

func _paint_key(b: Button, hue: Color, active: bool = false) -> void:
	var tint := Color("#101d31").lerp(hue, 0.19 if active else 0.018)
	b.add_theme_stylebox_override("normal", UITheme.kbox(tint, 8, Color(hue, 1.0 if active else 0.41), 2 if active else 1, 3))
	b.add_theme_stylebox_override("hover", UITheme.kbox(tint.lerp(hue, 0.16), 8, hue, 2, 3))
	b.add_theme_stylebox_override("pressed", UITheme.kbox(tint.lerp(hue, 0.27), 8, hue, 2, 3))
	b.add_theme_color_override("font_color", hue if active else PAPER)
	b.add_theme_color_override("font_hover_color", Color.WHITE)

func _key(parent: Node, rect: Rect2, text: String, cb: Callable, ink: Color = SEA,
		points: int = 18) -> Button:
	var b := Button.new()
	b.theme = ArkArt.theme()
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.mouse_force_pass_scroll_events = false
	b.add_theme_font_override("font", ArkArt.font(670))
	b.add_theme_font_size_override("font_size", points)
	b.add_theme_constant_override("h_separation", 8)
	b.text = text
	_paint_key(b, ink)
	b.pressed.connect(cb)
	_slot(parent, b, rect)
	return b

func _build_radar() -> void:
	radar = Panel.new()
	_hud._organic_panels.append(radar)
	radar.name = "Radar"
	radar.theme = ArkArt.theme()
	radar.mouse_filter = Control.MOUSE_FILTER_STOP
	radar.mouse_force_pass_scroll_events = false
	radar.add_theme_stylebox_override("panel", UITheme.monitor_box(SEA, 6))
	radar.anchor_top = 1.0
	radar.anchor_bottom = 1.0
	radar.offset_left = 14
	radar.offset_right = 270
	radar.offset_bottom = -14
	_hud._root.add_child(radar)
	var finger: bool = _hud.touch != null
	if finger:
		_radar_open = _key(radar, Rect2(8, 7, 57, 64), "", open, SEA, 16)
		LivingRim.inset(_radar_open, SEA, 2, 28)
		_image(radar, "spore_mite", Rect2(12, 39, 22, 23))
		_total = _label(radar, Rect2(32, 36, 32, 28), 16, PAPER, 735, HORIZONTAL_ALIGNMENT_CENTER)
	else:
		_radar_open = _key(radar, Rect2(8, 7, 75, 35), "", open, SEA, 15)
		LivingRim.inset(_radar_open, SEA)
		_image(radar, "spore_mite", Rect2(86, 12, 23, 24))
		_total = _label(radar, Rect2(106, 8, 29, 34), 16, PAPER, 735, HORIZONTAL_ALIGNMENT_CENTER)
	_home = _key(radar, Rect2(70, 7, 56, 64) if finger else Rect2(136, 7, 35, 35), "", _heart, HUES[0])
	_home.icon = ArkArt.icon("heart")
	_home.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_home.add_theme_constant_override("icon_max_width", 34 if finger else 25)
	LivingRim.inset(_home, HUES[0])
	radar.add_child(overview)
	overview.setup(_hud, _world, Vector2(131 if finger else 175, 7), Vector2(56, 64) if finger else Vector2(35, 35))
	_fold = _key(radar, Rect2(192, 7, 56, 64) if finger else Rect2(214, 7, 34, 35), "", _toggle_radar, MUTED, 26 if finger else 21)
	LivingRim.inset(_fold, MUTED)
	small = TacticalChart.new()
	_slot(radar, small, Rect2(8, 48 + (TOUCH_EXTRA if finger else 0.0), 240, 177))
	small.setup(scan, _world.camera, true)
	small.gui_input.connect(_radar_input)
	_fold_radar()

func fit_radar(area: Rect2, bottom: float, factor: float, tall: bool) -> void:
	radar.offset_left = area.position.x + (24.0 if tall else 14.0)
	radar.offset_right = radar.offset_left + 256.0
	radar.offset_bottom = (bottom if tall else area.end.y - 14.0) - get_viewport().get_visible_rect().size.y
	radar.scale = Vector2.ONE * factor
	_fold_radar()

func _fold_radar() -> void:
	radar.offset_top = radar.offset_bottom - (RADAR_SMALL if _folded else RADAR_H) - (TOUCH_EXTRA if _hud.touch != null else 0.0)
	radar.pivot_offset = Vector2(0, radar.size.y)
	small.visible = not _folded
	_fold.text = "+" if _folded else "–"
	_fold.tooltip_text = Loc.t("SCAN_SHOW" if _folded else "SCAN_HIDE")

func _toggle_radar() -> void:
	_folded = not _folded
	_fold_radar()
	Audio.play_sfx("click")

func _translate() -> void:
	_radar_open.text = Loc.t("SCAN_MINI") + ("" if _hud.touch != null else "  T")
	_radar_open.tooltip_text = TouchGestures.phrase("SCAN_OPEN")
	_home.tooltip_text = Loc.t("SCAN_HEART") + ("" if _hud.touch != null else "  ·  H")
	small.tooltip_text = TouchGestures.phrase("SCAN_DRAG")
	_fold_radar()
	if _cover != null:
		_cover.queue_free()
		_cover = null
		_chart_rebuild()

func _chart_rebuild() -> void:
	_tabs.clear()
	_places.clear()
	_stats.clear()
	_names.clear()
	_icons.clear()
	if is_open:
		_build_cover()
		_refresh_cover()

func _blocked() -> bool:
	return _sim.ended or _hud.is_menu_open() or _hud._controls_open or _hud._evo_open() \
			or _hud._text_focused() or _world.has_node("WardIntro") or get_tree().paused

func _process(delta: float) -> void:
	if _sim == null or not is_inside_tree():
		return
	var lore = _world.get_node_or_null("Lore")
	var story: bool = lore != null and lore.get("_active") == true
	radar.visible = not is_open and not story and not _blocked()
	if _drag and (not radar.visible or not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)):
		_drag = false
	if _beacon_life > 0:
		_beacon_life = maxf(0.0, _beacon_life - delta)
		_beacon.queue_redraw()
	if not is_open and not radar.visible:
		return
	if not UIMotion.reduced():
		_clock += delta
	else:
		_clock = 0.0
	_interval -= delta
	if _interval > 0.0:
		return
	_interval = 1.0 / 18.0 if is_open else 0.10
	if is_open:
		if not UIMotion.reduced():
			chart.tick(_clock)
	else:
		scan.refresh()
		_total.text = str(scan.hostiles.size())
		_total.add_theme_font_size_override("font_size", 14 if scan.hostiles.size() >= 100 else 16)
		_total.add_theme_color_override("font_color", HUES[0] if not scan.hostiles.is_empty() else PAPER)
		if not _folded:
			small.tick(_clock)

func _radar_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_drag = event.pressed
		if _drag:
			_jump(small.world_at(event.position), false, false)
		small.accept_event()
	elif event is InputEventMouseMotion and _drag:
		_jump(small.world_at(event.position), false, false)
		small.accept_event()

func _build_cover() -> void:
	_cover = Control.new()
	_cover.name = "ChartCover"
	_cover.theme = ArkArt.theme()
	_cover.mouse_filter = Control.MOUSE_FILTER_STOP
	_cover.mouse_force_pass_scroll_events = false
	_cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(_cover)
	var shade := ColorRect.new()
	shade.color = Color(0.019, 0.028, 0.092, 0.86)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_cover.add_child(shade)
	_frame = Panel.new()
	_frame.set_anchors_preset(Control.PRESET_CENTER)
	_frame.offset_left = -BOX.x * 0.5
	_frame.offset_right = BOX.x * 0.5
	_frame.offset_top = -BOX.y * 0.5
	_frame.offset_bottom = BOX.y * 0.5
	_frame.add_theme_stylebox_override("panel", UITheme.window_box(0, SEA))
	_cover.add_child(_frame)
	MonitorBox.animate(_frame)
	_image(_frame, "heart_seal", Rect2(23, 14, 61, 61))
	_label(_frame, Rect2(98, 12, 309, 62), 34, PAPER, 780).text = Loc.t("SCAN_MAP")
	var finger: bool = _hud.touch != null
	var top := 11 if finger else 19
	var height := 66 if finger else 51
	for i in 3:
		var b := _key(_frame, Rect2(410 + i * 190, top, 180, height),
				Loc.t(TacticalScan.LENSES[i]), _change.bind(i), HUES[i], 19)
		b.icon = ArkArt.icon(["spore_mite", "artery", "nutrient"][i])
		b.add_theme_constant_override("icon_max_width", 34)
		_tabs.append(b)
	var back := _key(_frame, Rect2(1101, top, 209, height), Loc.t("SCAN_HEART") + ("" if _hud.touch != null else "   H"), _heart, HUES[0])
	_back = back
	back.icon = ArkArt.icon("heart")
	back.add_theme_constant_override("icon_max_width", 31)
	_close = _key(_frame, Rect2(1322, top, 172, height), Loc.t("SCAN_CLOSE") + ("" if _hud.touch != null else "   Esc"), close, MUTED)
	chart = TacticalChart.new()
	_slot(_frame, chart, Rect2(24, 87, 962, 669))
	chart.setup(scan, _world.camera, false)
	chart.gui_input.connect(_chart_input)
	chart.mouse_exited.connect(_clear_probe)
	_plus = _key(_frame, Rect2(32, 97, 62, 62) if finger else Rect2(32, 97, 48, 44), "+", _zoom.bind(1.33), SEA, 24)
	_plus.tooltip_text = TouchGestures.phrase("SCAN_ZOOM_IN")
	_minus = _key(_frame, Rect2(32, 166, 62, 62) if finger else Rect2(32, 146, 48, 44), "–", _zoom.bind(1.0 / 1.33), SEA, 24)
	_minus.tooltip_text = TouchGestures.phrase("SCAN_ZOOM_OUT")
	_fit_button = _key(_frame, Rect2(32, 235, 62, 62) if finger else Rect2(32, 195, 48, 44), "1×", _fit_chart, MUTED, 17)
	_fit_button.tooltip_text = TouchGestures.phrase("SCAN_ZOOM_RESET")
	_coord = _label(_frame, Rect2(28, 765, 92, 48), 17, SEA, 690, HORIZONTAL_ALIGNMENT_CENTER)
	_info = _label(_frame, Rect2(128, 765, 386, 48), 17, PAPER, 530)
	_legend = HBoxContainer.new()
	_legend.alignment = BoxContainer.ALIGNMENT_END
	_legend.add_theme_constant_override("separation", 14)
	_slot(_frame, _legend, Rect2(518, 762, 466, 52))
	_build_sidebar()
	if finger:
		_fit_chart_screen()

func _fit_chart_screen() -> void:
	# Interrupted pans and pinches are cancelled, without resetting
	# the selected lens, zoom level or route under consideration.
	_pinch.clear()
	_pinching = false
	_pan_origin = Vector2.INF
	_panning = false
	_drag = false
	if not is_instance_valid(_cover) or _cover.is_queued_for_deletion():
		return
	var tall := PhoneLayout.portrait(get_viewport().get_visible_rect().size)
	PhoneLayout.sheet(_frame, Vector2(1010, 1982) if tall else BOX, tall)
	for i in _tabs.size():
		_tabs[i].position = Vector2(24 + i * 324, 94) if tall else Vector2(410 + i * 190, 11)
		_tabs[i].size.x = 314 if tall else 180
	_back.position.x = 590 if tall else 1101
	_close.position.x = 812 if tall else 1322
	var drop := 88 if tall else 0
	chart.position.y = 87 + drop
	_plus.position.y = 97 + drop
	_minus.position.y = 166 + drop
	_fit_button.position.y = 235 + drop
	_coord.position.y = 765 + drop
	_info.position.y = 765 + drop
	_legend.position.y = 762 + drop
	_sidebar.pivot_offset = Vector2(1250, 87)
	_sidebar.position = Vector2(505 - 1250, 921 - 87) if tall else Vector2.ZERO
	_sidebar.scale = Vector2.ONE * (1.4 if tall else 1.0)

func _build_sidebar() -> void:
	_sidebar = Control.new()
	_sidebar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame.add_child(_sidebar)
	_banner = ArkArt.picture(null, Vector2.ZERO, true)
	_slot(_sidebar, _banner, Rect2(1006, 87, 488, 157))
	var gradient := GradientTexture2D.new()
	gradient.gradient = Gradient.new()
	gradient.fill_from = Vector2(0.5, 0.0)
	gradient.fill_to = Vector2(0.5, 1.0)
	gradient.gradient.colors = PackedColorArray([Color(INK, 0.04), Color(INK, 0.99)])
	var fade := ArkArt.picture(gradient, Vector2.ZERO)
	fade.stretch_mode = TextureRect.STRETCH_SCALE
	_slot(_banner, fade, Rect2(Vector2.ZERO, _banner.size))
	_title = _label(_banner, Rect2(18, 71, 453, 49), 32, Color.WHITE, 795)
	_title.add_theme_color_override("font_shadow_color", Color(INK, 0.86))
	_title.add_theme_constant_override("shadow_offset_y", 3)
	_time = _label(_banner, Rect2(19, 115, 453, 34), 17, PAPER, 595)
	for i in 2:
		var left := 1016 + 245 * i
		_icons.append(_image(_sidebar, "", Rect2(left, 263, 45, 45)))
		_stats.append(_label(_sidebar, Rect2(left + 58, 248, 175, 43), 30, PAPER, 755))
		_names.append(_label(_sidebar, Rect2(left + 58, 289, 178, 27), 16, MUTED))
	_caption = _label(_sidebar, Rect2(1007, 329, 304, 40), 22, SEA, 710)
	_label(_sidebar, Rect2(1280, 330, 213, 40), 15, MUTED, 580,
			HORIZONTAL_ALIGNMENT_RIGHT).text = TouchGestures.phrase("SCAN_PICK")
	for i in 4:
		var row := _key(_sidebar, Rect2(1006, 377 + i * 79, 488, 71), "", _go_to.bind(i))
		_places.append(row)
		var num := _label(row, Rect2(10, 16, 34, 39), 20, SEA, 730, HORIZONTAL_ALIGNMENT_CENTER)
		num.name = "Key"
		num.text = str(i + 1)
		_image(row, "", Rect2(54, 10, 52, 52)).name = "Pic"
		_label(row, Rect2(123, 6, 324, 31), 20, PAPER, 690).name = "Name"
		_label(row, Rect2(123, 36, 325, 25), 16, MUTED).name = "Detail"
		_label(row, Rect2(447, 8, 30, 52), 29, PAPER, 530, HORIZONTAL_ALIGNMENT_CENTER).text = "›"
		row.mouse_entered.connect(_focus.bind(i))
		row.mouse_exited.connect(_blur.bind(i))
	_empty_art = Control.new()
	_empty_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slot(_sidebar, _empty_art, Rect2(1073, 407, 360, 118))
	_image(_empty_art, "heart", Rect2(19, 5, 112, 108))
	_image(_empty_art, "vessel", Rect2(130, 6, 110, 106))
	_image(_empty_art, "lung", Rect2(241, 8, 101, 102))
	_empty = _label(_sidebar, Rect2(1042, 528, 408, 128), 21, MUTED, 540, HORIZONTAL_ALIGNMENT_CENTER)
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_hint = _label(_sidebar, Rect2(1007, 696, 485, 65), 17, PAPER)
	_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label(_sidebar, Rect2(1007, 766, 487, 44), 17, SEA, 635).text = TouchGestures.phrase("SCAN_CYCLE")
	_plan_button = _key(_sidebar, Rect2(1226, 761, 267, 58) if _hud.touch != null else Rect2(1226, 769, 267, 42), TouchGestures.phrase("PLAN_PATH"), _open_first_plan, SEA, 17)
	_planner = SupplyPanel.new()
	_slot(_sidebar, _planner, Rect2(1002, 251, 496, 566))
	_planner.setup(self, _sim, _world.build_tool)
	_planner.cancelled.connect(_leave_plan)
	_planner.placed.connect(_after_build)

func _refresh_cover() -> void:
	var board := PracticeBoards.index(_sim)
	var path := ArkArt.WARDS % (PracticeBoards.entry(board).art if board > 0 else _sim.level_id)
	if not ResourceLoader.exists(path):
		path = "res://assets/branding/keyart_graded.png"
	_banner.texture = load(path)
	_title.text = Loc.field(_sim.level, "name") if _sim.level_id != "" else Loc.t(
			"BIOME_" + MapView.biome_for(_sim).to_upper())
	if board > 0:
		_title.text = PracticeBoards.title(board)
	var waves = _world.waves
	_time.text = Loc.t("SCAN_PAUSED")
	if board > 0:
		_time.text += "    /    " + Loc.t("LAB_PROGRESS")
	if waves != null and _sim.mode != "sandbox":
		var count := int(waves.wave)
		if count < int(waves.total_waves) or _sim.mode == "endless":
			var t := maxi(0, ceili(waves.time_to_next))
			_time.text += "    /    " + Loc.t("SCAN_NEXT", [count + 1, "%d:%02d" % [floori(t / 60.0), t % 60]])
		else:
			_time.text += "    /    " + Loc.t("SCAN_WAVE", [count])
	_change(lens, false)

func _metric(index: int, icon: String, key: String, value: int, hue: Color) -> void:
	_icons[index].texture = ArkArt.icon(icon)
	_stats[index].text = str(value)
	_stats[index].add_theme_color_override("font_color", hue)
	_names[index].text = Loc.t(key)

func _leg(key: String, hue: Color, icon: String = "") -> void:
	var group := HBoxContainer.new()
	group.add_theme_constant_override("separation", 5)
	_legend.add_child(group)
	if icon != "":
		group.add_child(ArkArt.picture(ArkArt.icon(icon), Vector2(23,23)))
	else:
		var line := ColorRect.new()
		line.custom_minimum_size = Vector2(15, 5)
		line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.color = hue
		group.add_child(line)
	var text := Label.new()
	text.add_theme_font_override("font", ArkArt.font(570))
	text.add_theme_font_size_override("font_size", 15)
	text.add_theme_color_override("font_color", PAPER)
	text.text = Loc.t(key)
	group.add_child(text)

func _change(index: int, sound: bool = true) -> void:
	if sound:
		Audio.play_sfx("click")
	if _planner.visible:
		_planner.clear()
	lens = index
	scan.assess(index)
	_plan_button.visible = lens == FLOW and scan.disconnected > 0
	chart.change_lens(index)
	chart.tick(_clock)
	_clear_probe()
	for i in 3:
		_paint_key(_tabs[i], HUES[i], i == index)
	for old in _legend.get_children():
		_legend.remove_child(old)
		old.queue_free()
	_legend.size = Vector2(466, 52)
	var no_data := "SCAN_IDLE"
	match lens:
		DANGER:
			_metric(0, "spore_mite", "SCAN_ENEMIES", scan.hostiles.size(), HUES[0])
			_metric(1, "pathogen", "SCAN_GERMS", _sim.blood.count(), TacticalScan.LILAC)
			_leg("SCAN_WOUND", TacticalScan.LILAC, "breach")
			_leg("SCAN_INTRUDER", HUES[0], "spore_mite")
			_leg("SCAN_SPORE", TacticalScan.LILAC, "pathogen")
		FLOW:
			_metric(0, "valve_shut", "SCAN_SEPARATE", scan.disconnected, HUES[2])
			_metric(1, "vessel", "SCAN_STRESSED", scan.overload, HUES[0])
			if not scan.network_ready():
				no_data = "SCAN_WAIT"
				for stat in _stats:
					stat.text = "–"
			else:
				no_data = "SCAN_NOPIPE" if scan.vessels.is_empty() else "SCAN_READY"
			_leg("SCAN_CONNECTED", HUES[1])
			_leg("SCAN_EXCESS", HUES[0])
			_leg("SCAN_BLOCK", TacticalScan.NO_FLOW)
		FOOD:
			_metric(0, "nutrient", "SCAN_TOTAL", ceili(scan.supply), HUES[2])
			_metric(1, "gut", "SCAN_MINED", scan.covered, HUES[1])
			no_data = "SCAN_NOSITES" if _sim.organ_available("gut") else "SCAN_LOCKED"
			_leg("SCAN_NUTRIENT", HUES[2], "nutrient")
			_leg("SCAN_BEST", HUES[1], "gut")
	_leg("SCAN_VIEW", Color.WHITE)
	_caption.text = Loc.t(["SCAN_WATCH", "SCAN_CIRCUIT", "SCAN_SITES"][index])
	_caption.add_theme_color_override("font_color", HUES[index])
	_hint.text = TouchGestures.phrase("SCAN_TIP%d" % index) if not scan.points.is_empty() else ""
	if _plan_button.visible:
		_hint.text = TouchGestures.phrase("SCAN_GATE_TIP" if not scan.gate_links.is_empty() else "PLAN_POSSIBLE")
	_empty.visible = scan.points.is_empty()
	_empty_art.visible = _empty.visible and lens == FLOW and no_data == "SCAN_NOPIPE"
	_empty.position.y = 528 if _empty_art.visible else 461
	_empty.text = Loc.t(no_data) if _empty.visible else ""
	for i in _places.size():
		var row := _places[i]
		row.visible = i < scan.points.size()
		if row.visible:
			var item := scan.points[i]
			row.get_node("Key").add_theme_color_override("font_color", item.hue)
			row.get_node("Pic").texture = ArkArt.icon(item.icon)
			row.get_node("Name").text = item.title
			row.get_node("Detail").text = item.detail
			_paint_key(row, item.hue)

func open() -> void:
	if is_open or _blocked() or _world.build_tool.is_drawing():
		return
	is_open = true
	_resume_tree = not get_tree().paused
	get_tree().paused = true
	_drag = false
	_beacon_life = 0.0
	_beacon.queue_redraw()
	radar.hide()
	_hud._hide_build_tooltip(_hud._tooltip_id)
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null:
		focused.release_focus()
	scan.refresh(true)
	if _cover == null:
		_build_cover()
	_cover.show()
	_pan_origin = Vector2.INF
	_panning = false
	chart.reset_view()
	_refresh_cover()
	Audio.play_sfx("panel_open")

func close(sound: bool = true) -> void:
	if not is_open:
		return
	if _planner.visible:
		_planner.clear()
	is_open = false
	_pinch.clear()
	_pinching = false
	_cover.hide()
	_banner.texture = null
	if _resume_tree:
		get_tree().paused = false
	_resume_tree = false
	_interval = 0.0
	if sound:
		Audio.play_sfx("panel_close")

func _ended(_victory: bool) -> void:
	close(false)
	radar.hide()

func _focus(i: int) -> void:
	if not is_open or _planner.visible or i < 0 or i >= scan.points.size():
		return
	_focused = i
	var item := scan.points[i]
	if not Rect2(Vector2.ZERO, chart.size).grow(-40.0).has_point(chart.project(item.pos)):
		chart.pan(chart.size * 0.5 - chart.project(item.pos))
	chart.set_probe(item.pos, i)
	_readout(item.pos, item.title)
	_paint_key(_places[i], item.hue, true)

func _blur(i: int) -> void:
	if i >= 0 and i < scan.points.size() and i < _places.size():
		_paint_key(_places[i], scan.points[i].hue)
	if _focused == i:
		_clear_probe()

func _clear_probe() -> void:
	_focused = -1
	chart.set_probe(Vector2.INF)
	_coord.text = "%d × %d" % [scan.grid.w, scan.grid.h]
	_info.text = TouchGestures.phrase("SCAN_MOVE")

func _readout(pos: Vector2, name_override: String = "") -> void:
	var cell := Grid.world_to_cell(pos)
	if _focused >= 0 and lens == FOOD:
		cell -= scan.bed_size / 2
	_coord.text = "%02d / %02d" % [cell.x + 1, cell.y + 1]
	_info.text = name_override if name_override != "" else scan.describe(pos)

func _chart_input(event: InputEvent) -> void:
	if not is_open or not (event is InputEventMouseMotion or event is InputEventMouseButton):
		return
	var local: Vector2 = event.position
	if event is InputEventMouseButton:
		if event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			if event.pressed:
				chart.zoom_at(local, 1.24 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.24)
				_clear_probe()
			chart.accept_event()
			return
		if event.button_index not in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE]:
			return
		if event.pressed:
			_pan_origin = local
			_pan_prev = local
			_panning = event.button_index == MOUSE_BUTTON_MIDDLE
			chart.accept_event()
			return
		var was_drag := _panning or not _pan_origin.is_finite() or _pan_origin.distance_to(local) > 5.0
		_pan_origin = Vector2.INF
		_panning = false
		if was_drag or not Rect2(Vector2.ZERO, chart.size).has_point(local):
			chart.accept_event()
			return
	elif _pan_origin.is_finite():
		if _panning or local.distance_to(_pan_origin) > 5.0:
			_panning = true
			chart.pan(local - _pan_prev)
			_pan_prev = local
			chart.accept_event()
		return
	if _planner.visible:
		if chart.field.has_point(local):
			_readout(chart.world_at(local))
		return
	var hit := chart.label_at(local)
	if _focused != -1 and _focused != hit:
		_blur(_focused)
	if not chart.field.has_point(local) and hit < 0:
		_clear_probe()
		return
	var pos := chart.world_at(local)
	if event is InputEventMouseMotion:
		if hit >= 0:
			_focus(hit)
		else:
			chart.set_probe(pos)
			_readout(pos)
	elif not event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		chart.accept_event()
		if hit >= 0:
			_go_to(hit)
		elif lens == FLOW and (event.shift_pressed or (_hud.touch != null and _eligible(_sim.organ_at(Grid.world_to_cell(pos))))):
			plan_organ(_sim.organ_at(Grid.world_to_cell(pos)))
		else:
			_jump(pos)

func _heart() -> void:
	if not is_open and (_blocked() or _world.build_tool.is_drawing()):
		return
	_jump(scan.heart_pos())

func _go_to(i: int) -> void:
	if i < 0 or i >= scan.points.size():
		return
	if lens == FLOW and (_hud.touch != null or Input.is_key_pressed(KEY_SHIFT)):
		var organ := _sim.organ_at(Grid.world_to_cell(scan.points[i].pos))
		if _eligible(organ):
			plan_organ(organ)
			return
	var bed := lens == FOOD
	if bed and (_hud.touch != null or Input.is_key_pressed(KEY_SHIFT)):
		_world.build_tool.select("gut")
	elif _hud.touch != null and scan.points[i].icon == "valve_shut":
		_world.build_tool.select("")
	var picked: Vector2 = scan.points[i].pos
	var cell := Grid.world_to_cell(picked)
	if lens == FLOW and _sim.grid.in_bounds(cell) and _sim.grid.get_vessel(cell) != Grid.V_NONE and _world.build_tool.selected == "":
		_hud.pin_cell(cell)
	_jump(picked, true, true, bed)

func _jump(pos: Vector2, sound: bool = true, mark: bool = true, bed: bool = false) -> void:
	if is_open:
		close(false)
	_world.camera.focus_world(pos)
	if sound:
		Audio.play_sfx("click")
	if mark:
		_beacon_at = pos
		_beacon_bed = bed
		_beacon_life = 4.0 if bed else 1.1
		_beacon.queue_redraw()
	small.tick(_clock)

func _draw_beacon() -> void:
	if _beacon_life <= 0.0 or is_open or _sim.ended:
		return
	var xf := get_viewport().get_canvas_transform()
	var p := xf * _beacon_at
	var fade := 1.0 if UIMotion.reduced() else minf(1.0, 3.0 * _beacon_life)
	if _beacon_bed:
		var footprint: Vector2 = Vector2(scan.bed_size) * Grid.CELL * _world.camera.zoom.x
		var r := Rect2(p - footprint * 0.5, footprint)
		_beacon.draw_rect(r, Color(INK, fade * 0.75), false, 6.0)
		_beacon.draw_rect(r, Color(HUES[2], fade), false, 3.0)
	else:
		var radius := 37.0 if UIMotion.reduced() else 28.0 + _beacon_life * _beacon_life * 42.0
		for k in 4:
			var start := k * PI * 0.5 + 0.26
			_beacon.draw_arc(p, radius, start, start + 1.05, 16, Color(INK, fade), 5.0, true)
			_beacon.draw_arc(p, radius, start, start + 1.05, 16, Color(SEA, fade), 2.5, true)

func _pinch_chart(event: InputEvent) -> void:
	var at: Vector2 = chart.get_global_transform_with_canvas().affine_inverse() * event.position
	var idx: int = event.index
	if event is InputEventScreenTouch:
		if event.pressed and not event.canceled and Rect2(Vector2.ZERO, chart.size).has_point(at):
			_pinch[idx] = at
			if _pinch.size() == 2:
				_pinching = true
				_pan_origin = Vector2.INF
				_panning = false
				_clear_probe()
		else:
			_pinch.erase(idx)
			if _pinch.is_empty():
				_pinching = false
				_pan_prev = Vector2.ZERO
	elif _pinch.has(idx):
		var old := _pinch[idx]
		_pinch[idx] = at
		if _pinch.size() == 2:
			var ids := _pinch.keys()
			var pivot := _pinch[ids[1] if ids[0] == idx else ids[0]]
			var factor := maxf(32.0, at.distance_to(pivot)) / maxf(32.0, old.distance_to(pivot))
			chart.zoom_at((old + pivot) * 0.5, factor)
			chart.pan((at - old) * 0.5)

func _input(event: InputEvent) -> void:
	if is_open and (event is InputEventScreenTouch or event is InputEventScreenDrag):
		_pinch_chart(event)
	if is_open and _pinching and event is InputEventMouse:
		get_viewport().set_input_as_handled()
		return
	if is_open and event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		if event.pressed:
			if _planner.visible:
				_leave_plan()
			else:
				close()
		get_viewport().set_input_as_handled()
		return
	if not event is InputEventKey:
		return
	var key := event as InputEventKey
	if is_open:
		get_viewport().set_input_as_handled()
	if not key.pressed or key.echo or key.ctrl_pressed or key.alt_pressed or key.meta_pressed:
		return
	var code := key.keycode
	if key.physical_keycode in [KEY_T, KEY_H, KEY_G, KEY_V, KEY_R]:
		code = key.physical_keycode
	if not is_open:
		if code not in [KEY_T, KEY_H, KEY_HOME, KEY_G, KEY_END] or _blocked():
			return
		if code == KEY_T:
			open()
		elif code == KEY_END:
			overview.toggle_view()
		elif code == KEY_G:
			var o: Organ = _hud._pinned_organ
			if o == null:
				o = _sim.organ_at(_world.build_tool.hover_cell)
			if _eligible(o):
				plan_organ(o)
			else:
				_sim.notify.emit(Loc.t("PLAN_DISABLED"), "info")
		else:
			_heart()
		get_viewport().set_input_as_handled()
		return
	if code in [KEY_PLUS, KEY_EQUAL, KEY_KP_ADD, KEY_MINUS, KEY_KP_SUBTRACT, KEY_0, KEY_KP_0]:
		if code in [KEY_0, KEY_KP_0]:
			_fit_chart()
		else:
			_zoom(1.0 / 1.33 if code in [KEY_MINUS, KEY_KP_SUBTRACT] else 1.33)
		return
	if _planner.visible:
		match code:
			KEY_V:
				_planner.quote("vessel")
			KEY_R:
				_planner.quote("artery")
			KEY_ENTER, KEY_KP_ENTER:
				_planner.confirm()
			KEY_ESCAPE, KEY_G:
				_leave_plan()
			KEY_T:
				close()
			KEY_H, KEY_HOME:
				_heart()
		return
	match code:
		KEY_G:
			if _plan_button.visible:
				_open_first_plan()
		KEY_ESCAPE, KEY_T:
			close()
		KEY_H, KEY_HOME:
			_heart()
		KEY_1, KEY_2, KEY_3, KEY_4:
			_go_to(code - KEY_1)
		KEY_LEFT, KEY_RIGHT, KEY_TAB:
			var step := -1 if code == KEY_LEFT or (code == KEY_TAB and key.shift_pressed) else 1
			_change(posmod(lens + step, 3))
		KEY_DOWN, KEY_UP:
			if scan.points.is_empty():
				return
			var i := 0 if _focused < 0 else _focused + (1 if code == KEY_DOWN else -1)
			if _focused >= 0:
				_blur(_focused)
			_focus(posmod(i, scan.points.size()))
		KEY_ENTER, KEY_KP_ENTER:
			_go_to(maxi(0, _focused))

func _eligible(o: Organ) -> bool:
	if o == null or o.is_heart() or not o.enabled or o.num("flow") <= 0.0:
		return false
	if is_open and scan.forecast != null:
		return not scan.forecast.by_id[o.id].connected
	return not o.connected or _sim.grid.vessels_dirty

func _open_first_plan() -> void:
	if _focused >= 0:
		var current := _sim.organ_at(Grid.world_to_cell(scan.points[_focused].pos))
		if _eligible(current):
			plan_organ(current)
			return
	for o: Organ in _sim.organs:
		if _eligible(o):
			plan_organ(o)
			return

func plan_organ(o: Organ) -> void:
	if o == null or not _sim.organ_by_id.has(o.id) or not _eligible(o):
		return
	if not is_open:
		lens = FLOW
		open()
	if not is_open:
		return
	if lens != FLOW:
		_change(FLOW)
	_clear_probe()
	_planner.start(o)
	_readout(o.center(), Loc.field(o.def, "name"))
	Audio.play_sfx("click")

func _leave_plan() -> void:
	_planner.clear()
	_change(FLOW)

func _after_build(pos: Vector2) -> void:
	_jump(pos, false)

func _zoom(factor: float) -> void:
	chart.zoom_at(chart.size * 0.5, factor)
	_clear_probe()
	Audio.play_sfx("click")

func _fit_chart() -> void:
	chart.reset_view()
	_clear_probe()
	Audio.play_sfx("click")
