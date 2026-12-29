extends CanvasLayer
## A campaign preview with the same generator, difficulty and loadout as Start.
## The isolated model has no tree, never ticks and owns no player saves.
signal dismissed
const Catalog = preload("res://scripts/ui/art_catalogue.gd")
const WaveQueue = preload("res://scripts/simulation/wave_manager.gd")
const SEA := Color("#57f8e2")
const ROSE := Color("#ff829d")
const GOLD := Color("#ffcf74")
const ICE := Color("#f0f7ff")
const MIST := Color("#bed5e5")
const INK := Color("#081528")
const TABS := ["DRILL_PREVIEW", "DRILL_FOOD", "DRILL_PLATE"]
var model: Sim
var scan: TacticalScan
var field: TacticalChart
var sample: TextureRect
var drill: Button
var resume: Button
var back: Button
var _panel: Panel
var _right_col: Control
var _divider: ColorRect
var _difficulty_tag: Label
var _readout: Label
var _view := 0
var _tabs: Array[Button] = []
var _id := 0
var _level: Dictionary
var _difficulty := ""
var _clock := 0.0
var _leaving := false

func setup(level: Dictionary, difficulty: String) -> void:
	name = "WardSurvey"
	layer = 18
	_level = level
	_difficulty = difficulty
	_id = PracticeBoards.rehearsal(level.id)
	model = Sim.new()
	model.setup_new(int(level.seed), "campaign", difficulty, level.id)
	# These two hazards have fields on the very first frame, prior to any wave.
	if level.get("condition", {}).get("id", "") in ["smoker", "allergy"]:
		var conditions := Conditions.new()
		model.add_child(conditions)
		conditions.setup(model)
	var waves = WaveQueue.new()
	model.add_child(waves)
	waves.setup(model)
	scan = TacticalScan.new(model)
	scan.refresh(true)
	_build(waves)
	MonitorBox.animate(_panel)
	if TouchGestures.enabled():
		get_viewport().size_changed.connect(_fit_plan, CONNECT_DEFERRED)
		_fit_plan()
	_choose(0)
	Audio.play_sfx("panel_open")

func _exit_tree() -> void:
	if is_instance_valid(model):
		model.free()

func _add(node: Control, rect: Rect2) -> void:
	var parent: Control = _right_col if _right_col != null else _panel
	parent.add_child(node)
	node.position = rect.position
	node.size = rect.size
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _label(title: String, rect: Rect2, points: int, color: Color, weight: int = 580) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", ArkArt.font(weight))
	l.add_theme_color_override("font_color", color)
	l.add_theme_font_size_override("font_size", points)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_add(l, rect)
	l.text = title
	return l

func _key(title: String, rect: Rect2, cb: Callable, color: Color = SEA) -> Button:
	var b := Button.new()
	b.text = Loc.t(title)
	b.add_theme_font_override("font", ArkArt.font(680))
	b.add_theme_font_size_override("font_size", 20)
	b.add_theme_color_override("font_color", color)
	b.add_theme_stylebox_override("normal", UITheme.key_box(INK, Color(color, 0.54), 1, 3))
	b.add_theme_stylebox_override("hover", UITheme.key_box(INK.lerp(color, 0.12), color, 2, 3))
	b.add_theme_stylebox_override("pressed", UITheme.key_box(INK.lerp(color, 0.24), ICE, 2, 3))
	_add(b, rect)
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(cb)
	return b

func _build(waves) -> void:
	var bg := ColorRect.new()
	bg.theme = ArkArt.theme()
	bg.color = Color("#06091bee")
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_force_pass_scroll_events = false
	_panel = Panel.new()
	_panel.add_theme_stylebox_override("panel", UITheme.window_box(14, SEA))
	bg.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_panel.offset_left = -753
	_panel.offset_right = 753
	_panel.offset_top = -414
	_panel.offset_bottom = 414
	_label(Loc.t("DRILL_TITLE"), Rect2(41, 15, 420, 27), 17, SEA)
	_label(Loc.field(_level, "name"), Rect2(39, 40, 540, 48), 30, ICE, 770)
	for i in TABS.size():
		var b := _key(TABS[i], Rect2(558 + i * 185, 26, 175, 59), _choose.bind(i), [ROSE, GOLD, SEA][i])
		_tabs.append(b)
	back = _key("DRILL_PLAN", Rect2(1272, 26, 199, 59), _close, MIST)
	_difficulty_tag = _label(Loc.t("MENU_DIFF_" + _difficulty.to_upper()), Rect2(1119, 26, 144, 59), 17, MIST)
	_difficulty_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	field = TacticalChart.new()
	_add(field, Rect2(29, 98, 924, 653))
	field.setup(scan, null, false)
	field.gui_input.connect(_probe)
	sample = ArkArt.picture(null, Vector2.ZERO)
	_add(sample, Rect2(35, 109, 911, 629))
	_readout = _label("", Rect2(42, 751, 909, 54), 18, MIST)
	var ridge := ColorRect.new()
	_divider = ridge
	ridge.color = Color(SEA, 0.20)
	_add(ridge, Rect2(961, 109, 1, 676))
	_right_col = Control.new()
	_right_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(_right_col)
	_label(Loc.t("DRILL_STORY"), Rect2(991, 101, 471, 38), 24, SEA, 700)
	_label(Loc.field(_level, "desc"), Rect2(991, 142, 471, 154), 19, ICE, 500).vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_label(Loc.t("DRILL_TERRAIN", [model.grid.w, model.grid.h, model.grid.breaches.size(), scan.deposits.size()]),
		Rect2(991, 292, 474, 55), 16, MIST)
	var delay: int = ceili(waves.delay_before(1))
	_label(Loc.t("DRILL_THREATS", ["%d:%02d" % [floori(delay / 60.0), delay % 60]]), Rect2(991, 364, 472, 41), 22, ROSE, 680)
	var pieces: Array = waves.forecast(1)
	for i in pieces.size():
		var part: Dictionary = pieces[i]
		var x := 991 + i * 113
		var pict := ArkArt.glyph(part.enemy, 56)
		_add(pict, Rect2(x, 409, 56, 56))
		_label("×%d" % part.left, Rect2(x + 58, 407, 58, 62), 21, ICE)
	var rule := ColorRect.new()
	rule.color = Color(MIST, 0.21)
	_add(rule, Rect2(988, 492, 474, 1))
	var playable := Meta.level_unlocked(_level.id)
	_label(Loc.t("DRILL_CAP"), Rect2(991, 508, 470, 44), 23, GOLD, 700)
	_label(PracticeBoards.task(_id), Rect2(991, 552, 474, 65), 19, ICE, 610)
	_label(Loc.t("DRILL_INFO" if playable else "DRILL_LOCK"), Rect2(991, 614, 481, 95), 17, MIST, 510)
	var saved := PracticeBoards.saved(_id) if playable else {}
	drill = _key("DRILL_GO" if saved.is_empty() else "DRILL_RESTART", Rect2(990, 727, 477 if saved.is_empty() else 232, 65), _start.bind(false))
	drill.disabled = not playable
	if playable and saved.is_empty():
		ArkArt.primary(drill, 23)
	if not saved.is_empty():
		resume = _key("DRILL_AGAIN", Rect2(1234, 727, 233, 65), _start.bind(true))
		ArkArt.primary(resume, 21)
		resume.tooltip_text = Loc.t("DRILL_LOADED", [int(saved.stats.get("max_wave", 0))])

func _fit_plan() -> void:
	var tall := PhoneLayout.portrait(get_viewport().get_visible_rect().size)
	PhoneLayout.sheet(_panel, Vector2(982, 1962) if tall else Vector2(1506, 828), tall)
	for i in _tabs.size():
		_tabs[i].position = Vector2(29 + i * 313, 96) if tall else Vector2(558 + i * 185, 26)
		_tabs[i].size.x = 297 if tall else 175
	back.position.x = 753 if tall else 1272
	_difficulty_tag.position.x = 600 if tall else 1119
	_divider.visible = not tall
	field.position.y = 175 if tall else 98
	sample.position.y = 186 if tall else 109
	_readout.position.y = 828 if tall else 751
	_right_col.pivot_offset = Vector2(1230, 101)
	_right_col.position = Vector2(491 - 1230, 900 - 101) if tall else Vector2.ZERO
	_right_col.scale = Vector2.ONE * (1.46 if tall else 1.0)

func _probe(event: InputEvent) -> void:
	if not event is InputEventMouseMotion and not (event is InputEventMouseButton and event.pressed):
		return
	var cursor: Vector2 = event.position
	var label := field.label_at(cursor)
	if label < 0 and not field.field.has_point(cursor):
		return
	var pos: Vector2 = scan.points[label].pos if label >= 0 else field.world_at(cursor)
	var c := Grid.world_to_cell(pos)
	field.set_probe(pos, label)
	_readout.text = "%02d, %02d    ·    %s" % [c.x + 1, c.y + 1, scan.describe(pos)]

func _process(delta: float) -> void:
	if field != null and field.visible:
		_clock += delta
		if not UIMotion.reduced():
			field.tick(_clock)

func _choose(tab: int) -> void:
	_view = tab
	sample.visible = tab == 2
	field.visible = not sample.visible
	for i in _tabs.size():
		var color: Color = [ROSE, GOLD, SEA][i]
		var selected := i == _view
		_tabs[i].add_theme_stylebox_override("normal", UITheme.key_box(
			INK.lerp(color, 0.13) if selected else INK, color if selected else Color(color, 0.38), 2 if selected else 1, 3))
	if sample.visible:
		sample.texture = Catalog.image(PracticeBoards.entry(_id).study)
		_readout.text = Loc.t("DRILL_DRAWN")
	else:
		sample.texture = null
		var lens := TacticalScan.Lens.DANGER if tab == 0 else TacticalScan.Lens.FOOD
		scan.assess(lens)
		field.change_lens(lens)
		field.tick(0)
		_readout.text = Loc.t("DRILL_PLACE")

func _start(restore: bool) -> void:
	if _leaving or not Meta.level_unlocked(_level.id):
		return
	var ok := PracticeBoards.resume(_id) if restore else PracticeBoards.start(_id, _difficulty)
	if not ok:
		_readout.text = Loc.t("LAB_ERROR")
		Audio.play_sfx("error")
		return
	_leaving = true

func _close() -> void:
	if _leaving:
		return
	_leaving = true
	dismissed.emit()
	Audio.play_sfx("panel_close")
	queue_free()

func handle_key(code: Key) -> void:
	match code:
		KEY_ESCAPE, KEY_M: _close()
		KEY_RIGHT, KEY_TAB: _choose((_view + 1) % TABS.size())
		KEY_LEFT: _choose(posmod(_view - 1, TABS.size()))
		KEY_1, KEY_2, KEY_3: _choose(code - KEY_1)
