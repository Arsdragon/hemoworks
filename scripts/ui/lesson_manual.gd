extends CanvasLayer
## Browsing the lesson text must never advance a task, spawn an enemy or
## run a chapter's on_enter callback. Only the live tutorial owns its step.
const Catalog = preload("res://scripts/ui/art_catalogue.gd")
const INK := Color("#091527")
const PAPER := Color("#f5faff")
const TEAL := Color("#5afae2")
const PINK := Color("#ff8da9")
const DIM := Color("#bcd3e7")
const MARKS := ["host","lung","gut","liver","mast_cell","artery","pathogen","mutagen","heart_seal"]
var current := 0
var chapter := 0
var close_button: Button
var steps: Array[Button] = []
var tabs: Array[Button] = []
var _lesson
var _hud
var _panel: Panel
var _preview: TextureRect
var _head: Label
var _title: Label
var _body: Label
var _progress: Label
var _closing := false

func setup(lesson, hud) -> void:
	_lesson = lesson
	_hud = hud
	name = "LessonManual"
	layer = 24
	process_mode = PROCESS_MODE_ALWAYS
	get_tree().paused = true
	_build()
	show_step(_lesson._step)
	Audio.play_sfx("panel_open")

func _place(node: Control, rect: Rect2) -> void:
	_panel.add_child(node)
	node.position = rect.position
	node.size = rect.size
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _text(title: String, rect: Rect2, points: int, ink: Color, weight: int = 580) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", ArkArt.font(weight))
	l.add_theme_color_override("font_color", ink)
	l.add_theme_font_size_override("font_size", points)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_place(l, rect)
	l.text = title
	return l

func _key(text: String, rect: Rect2, action: Callable, color: Color) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_color_override("font_color", color)
	b.add_theme_font_size_override("font_size", 19)
	b.add_theme_font_override("font", ArkArt.font(620))
	b.add_theme_stylebox_override("normal", UITheme.key_box(INK, Color(color, 0.35), 1, 4))
	b.add_theme_stylebox_override("hover", UITheme.key_box(INK.lerp(color, 0.13), color, 2, 4))
	b.add_theme_stylebox_override("pressed", UITheme.key_box(INK.lerp(color, 0.24), PAPER, 2, 4))
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_place(b,rect)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.pressed.connect(action)
	return b

func _build() -> void:
	var shade := ColorRect.new()
	shade.theme = ArkArt.theme()
	shade.color = Color("#040918ee")
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_force_pass_scroll_events = false
	_panel = Panel.new()
	shade.add_child(_panel)
	_panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_panel.offset_left = -755
	_panel.offset_right = 755
	_panel.offset_top = -426
	_panel.offset_bottom = 426
	_panel.add_theme_stylebox_override("panel", UITheme.window_box(12, TEAL))
	_text(Loc.t("BOOK_TITLE"), Rect2(41, 22, 370, 66), 25, PAPER, 750)
	for i in MARKS.size():
		var b := _key(str(i + 1), Rect2(419 + i * 84, 25, 76, 62), _browse.bind(i), TEAL)
		b.icon = ArkArt.icon(MARKS[i])
		b.add_theme_constant_override("icon_max_width", 34)
		b.tooltip_text = Loc.t("TL_CH%d" % (i + 1))
		b.accessibility_name = b.tooltip_text
		tabs.append(b)
	close_button = _key(Loc.t("BOOK_CLOSE"), Rect2(1218, 25, 255, 62), close, PINK)
	ArkArt.primary(close_button, 21)
	_preview = ArkArt.picture(null, Vector2.ZERO)
	_place(_preview, Rect2(35, 104, 870, 441))
	_text(Loc.t("BOOK_NOTE"), Rect2(39, 548, 861, 52), 16, DIM, 490)
	_title = _text("", Rect2(39, 603, 867, 50), 25, TEAL, 740)
	_body = _text("", Rect2(39, 657, 862, 174), 18, PAPER, 500)
	_body.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_head = _text("", Rect2(938, 94, 535, 65), 24, PAPER, 720)
	var max_steps := 0
	for c in MARKS.size():
		max_steps = maxi(max_steps, _indices(c).size())
	var stride := floorf(583.0 / maxi(1, max_steps))
	for i in max_steps:
		var b := _key("", Rect2(940, 166 + i * stride, 531, stride - 4), _select.bind(i), PAPER)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		steps.append(b)
	_progress = _text("", Rect2(947, 754, 222, 62), 18, DIM)
	_key(Loc.t("BOOK_NOW"), Rect2(1188, 759, 281, 58), _now, TEAL)

func _indices(c: int) -> Array[int]:
	var entries: Array[int] = []
	var key := "TL_CH%d" % (c + 1)
	for i in _lesson._steps.size():
		if _lesson._steps[i].chapter == key:
			entries.append(i)
	return entries

func _browse(i: int) -> void:
	var list := _indices(i)
	if not list.is_empty():
		show_step(_lesson._step if list.has(_lesson._step) else list[0])

func _select(i: int) -> void:
	var targets := _indices(chapter)
	if i < targets.size():
		show_step(targets[i])

func _now() -> void:
	show_step(_lesson._step)

func show_step(n: int) -> void:
	current = clampi(n, 0, _lesson._steps.size() - 1)
	var data: Dictionary = _lesson._steps[current]
	chapter = int(str(data.chapter).trim_prefix("TL_CH")) - 1
	_head.text = Loc.t(data.chapter)
	_title.text = Loc.t(data.title)
	# Reflow the narrow tutorial card for the wider handbook.
	_body.text = TouchGestures.phrase(data.text).replace("\n\n", "\u2029").replace("\n", " ").replace("\u2029", "\n\n")
	_progress.text = Loc.t("BOOK_SELECT", [current + 1, _lesson._steps.size()])
	_preview.texture = Catalog.image(105 + chapter)
	var targets := _indices(chapter)
	for i in tabs.size():
		var ink := TEAL if i == chapter else DIM
		tabs[i].add_theme_stylebox_override("normal", UITheme.key_box(
			INK.lerp(ink, 0.14) if i == chapter else INK, ink if i == chapter else Color(ink, 0.3), 2 if i == chapter else 1, 4))
	for i in steps.size():
		var b := steps[i]
		b.visible = i < targets.size()
		if not b.visible:
			continue
		var item := targets[i]
		var tint := PINK if item == _lesson._step else TEAL if item == current else DIM
		var prefix := "    %02d    " % (item + 1)
		b.text = prefix + Loc.t(_lesson._steps[item].title)
		b.add_theme_color_override("font_color", tint)
		b.add_theme_stylebox_override("normal", UITheme.key_box(
			INK.lerp(tint, 0.15) if item == current else INK, tint if item == current else Color(tint, 0.24), 2 if item == current else 1, 4))
		b.accessibility_name = Loc.t("BOOK_LIVE", [b.text]) if item == _lesson._step else b.text

func _input(event: InputEvent) -> void:
	if _closing or not event is InputEventKey:
		return
	get_viewport().set_input_as_handled()
	if not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_ESCAPE, KEY_F2, KEY_ENTER, KEY_KP_ENTER:
			close()
		KEY_LEFT, KEY_PAGEUP:
			_browse(posmod(chapter - 1, MARKS.size()))
		KEY_RIGHT, KEY_PAGEDOWN:
			_browse((chapter + 1) % MARKS.size())
		KEY_UP: show_step(current - 1)
		KEY_DOWN: show_step(current + 1)
		KEY_HOME: _now()
		_:
			if event.keycode >= KEY_1 and event.keycode <= KEY_9:
				_browse(event.keycode - KEY_1)

func close(sound: bool = true) -> void:
	if _closing:
		return
	_closing = true
	_lesson.manual = null
	if not _hud.is_menu_open() and not _lesson.sim.ended:
		get_tree().paused = false
	if sound:
		Audio.play_sfx("click")
	queue_free()
