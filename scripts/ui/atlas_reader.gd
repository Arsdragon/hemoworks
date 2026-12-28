extends VBoxContainer
## One page at a time. A second TextureRect presents the same GPU texture at full size.
## All input stays local to the codex, including the overlay's Escape key.

const Catalog = preload("res://scripts/ui/art_catalogue.gd")
signal browse(number: int)
var _down := Vector2.INF
var _browse: Button
var _plates: Array
var _index := 0
var _pic: TextureRect
var _title: Label
var _counter: Label
var _zoom: CanvasLayer
var _full_pic: TextureRect
var _full_title: Label


func setup(plates: Array, page: int, height: float) -> void:
	_plates = plates
	name = "ArtReader"
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 11)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	add_child(head)
	_title = _heading()
	head.add_child(_title)
	_counter = Label.new()
	_counter.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_counter.add_theme_color_override("font_color", ArkArt.AQUA)
	_counter.add_theme_font_override("font", ArkArt.font(680))
	_counter.add_theme_font_size_override("font_size", 19)
	head.add_child(_counter)
	var frame := PanelContainer.new()
	frame.add_theme_stylebox_override("panel", UITheme.card_box(Color(ArkArt.AQUA, 0.4), 5, 7))
	add_child(frame)
	_pic = ArkArt.picture(null, Vector2(0, height))
	_pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_pic.mouse_filter = Control.MOUSE_FILTER_STOP
	_pic.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_pic.tooltip_text = Loc.t("ARK_VIEW")
	_pic.gui_input.connect(_picture_input.bind(false))
	frame.add_child(_pic)
	var controls := HBoxContainer.new()
	controls.alignment = BoxContainer.ALIGNMENT_CENTER
	controls.add_theme_constant_override("separation", 10)
	add_child(controls)
	controls.add_child(_arrow(false))
	var expand := Button.new()
	expand.custom_minimum_size = Vector2(220, 44)
	expand.focus_mode = Control.FOCUS_NONE
	expand.text = Loc.t("ARK_VIEW")
	expand.pressed.connect(enlarge)
	UITheme.animate_key(expand)
	controls.add_child(expand)
	controls.add_child(_arrow(true))
	_browse = Button.new()
	_browse.text = Loc.t("PLATES_ALL_TAG", [Catalog.count()])
	_browse.tooltip_text = Loc.t("PLATES_SHOW") + "   ·   Ctrl+F"
	_browse.focus_mode = Control.FOCUS_NONE
	_browse.custom_minimum_size = Vector2(210, 44)
	_browse.pressed.connect(open_gallery)
	UITheme.animate_key(_browse)
	controls.add_child(_browse)
	_go(page)


func open_gallery() -> void:
	if not _plates.is_empty() and _zoom == null:
		browse.emit(int(_plates[_index].id))


func _heading() -> Label:
	var l := Label.new()
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.add_theme_font_override("font", ArkArt.font(720))
	l.add_theme_font_size_override("font_size", 25)
	l.add_theme_color_override("font_color", ArkArt.BRIGHT)
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	return l


func _arrow(next: bool) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(72, 56) if TouchGestures.enabled() else Vector2(62, 44)
	b.focus_mode = Control.FOCUS_NONE
	b.text = "›" if next else "‹"
	b.add_theme_font_size_override("font_size", 26)
	b.tooltip_text = Loc.t("ARK_ATLAS_NEXT" if next else "ARK_ATLAS_PREV")
	b.pressed.connect(turn_page.bind(1 if next else -1))
	UITheme.animate_key(b)
	return b


func _go(pos: int) -> void:
	if _plates.is_empty():
		return
	_index = posmod(pos, _plates.size())
	var plate: Dictionary = _plates[_index]
	var path := str(plate.get("path", ""))
	_pic.texture = load(path) if ResourceLoader.exists(path) else null
	_title.text = Loc.field(plate, "name")
	_counter.text = Catalog.caption(plate) + "    /    %02d · %02d" % [_index + 1, _plates.size()]
	if _zoom != null:
		_full_pic.texture = _pic.texture
		_full_title.text = _title.text + "    ·    " + _counter.text
	UIMotion.refresh(_full_pic if _zoom != null else _pic)


func turn_page(direction: int) -> void:
	Audio.play_sfx("click")
	_go(_index + direction)


func _picture_input(event: InputEvent, full: bool) -> void:
	if not event is InputEventMouseButton:
		return
	if event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_down = event.position
		elif _down.is_finite():
			var diff: Vector2 = event.position - _down
			_down = Vector2.INF
			if absf(diff.x) > 70 and absf(diff.x) > absf(diff.y):
				turn_page(-1 if diff.x > 0 else 1)
			elif diff.length() < 28:
				if full:
					_shrink()
				else:
					enlarge()
		accept_event()
	elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		turn_page(-1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1)
		accept_event()


func enlarge() -> void:
	if _zoom != null:
		return
	_zoom = CanvasLayer.new()
	_zoom.layer = 22
	add_child(_zoom)
	var veil := ColorRect.new()
	veil.color = Color("#05091a")
	veil.theme = ArkArt.theme()
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_zoom.add_child(veil)
	var column := VBoxContainer.new()
	veil.add_child(column)
	column.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	column.offset_left = 22
	column.offset_right = -22
	column.offset_top = 12
	column.offset_bottom = -12
	column.add_theme_constant_override("separation", 10)
	_full_pic = ArkArt.picture(_pic.texture, Vector2.ZERO)
	_full_pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_full_pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_full_pic.mouse_filter = Control.MOUSE_FILTER_STOP
	_full_pic.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_full_pic.gui_input.connect(_picture_input.bind(true))
	column.add_child(_full_pic)
	var foot := HBoxContainer.new()
	foot.add_theme_constant_override("separation", 12)
	column.add_child(foot)
	foot.add_child(_arrow(false))
	_full_title = _heading()
	_full_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_full_title.text = _title.text + "    ·    " + _counter.text
	foot.add_child(_full_title)
	foot.add_child(_arrow(true))
	foot.add_child(UITheme.close_key(_shrink))
	Audio.play_sfx("panel_open")
	UIMotion.refresh(veil)


func _shrink() -> void:
	if _zoom != null:
		_zoom.queue_free()
		_zoom = null
		Audio.play_sfx("panel_close")


func handle_key(key: Key) -> bool:
	if key in [KEY_PAGEUP, KEY_PAGEDOWN]:
		turn_page(1 if key == KEY_PAGEDOWN else -1)
		return true
	if _zoom == null:
		return false
	match key:
		KEY_ESCAPE, KEY_SPACE, KEY_ENTER, KEY_KP_ENTER:
			_shrink()
		KEY_LEFT, KEY_UP:
			turn_page(-1)
		KEY_RIGHT, KEY_DOWN:
			turn_page(1)
		KEY_HOME:
			_go(0)
		KEY_END:
			_go(_plates.size() - 1)
	return true
