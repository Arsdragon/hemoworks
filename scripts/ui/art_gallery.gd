extends CanvasLayer
## Contact sheet for the codex. Keep at most one page of thumbnails resident.
signal picked(chapter: int, position: int)
signal dismissed

const Catalog = preload("res://scripts/ui/art_catalogue.gd")
const PER_PAGE := 12
const W := 1512
const H := 842
const FG := Color("#f3f9ff")
const SUB := Color("#b1cada")
const MINT := Color("#57f7dd")
const BLUSH := Color("#ff89aa")
const INK := Color("#081629")
var query: LineEdit
var hits: Array[int] = []
var page_start := 0
var selection := 0
var section := -1
var only_section := false
var _thumbs: Array[Dictionary] = []
var _root: Panel
var _scope: Button
var _pages: Label
var _summary: Label
var _empty: Label
var _prev: Button
var _next: Button
var _exit: Button
var _down := Vector2.INF
var _swiped := false
var _active := false

func _put(node: Control, rect: Rect2, parent: Control = null) -> void:
	(_root if parent == null else parent).add_child(node)
	node.position = rect.position
	node.size = rect.size
	node.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _label(title: String, rect: Rect2, points: int, ink: Color, parent: Control = null) -> Label:
	var l := Label.new()
	l.add_theme_font_override("font", ArkArt.font(660 if points >= 18 else 540))
	l.add_theme_font_size_override("font_size", points)
	l.add_theme_color_override("font_color", ink)
	l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.text = title
	_put(l, rect, parent)
	return l

func _key(rect: Rect2, title: String, cb: Callable, ink: Color = MINT) -> Button:
	var b := Button.new()
	_put(b, rect)
	b.add_theme_stylebox_override("normal", UITheme.key_box(INK, Color(ink, 0.42), 1, 3))
	b.add_theme_stylebox_override("hover", UITheme.key_box(INK.lerp(ink, 0.10), ink, 2, 3))
	b.add_theme_stylebox_override("pressed", UITheme.key_box(INK.lerp(ink, 0.17), FG, 2, 3))
	b.add_theme_stylebox_override("disabled", UITheme.key_box(INK, Color(ink, 0.15), 1, 3))
	b.add_theme_color_override("font_color", ink)
	b.add_theme_font_size_override("font_size", 19)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.focus_mode = Control.FOCUS_NONE
	b.text = title
	b.pressed.connect(cb)
	return b

func setup(id: int, memory: Dictionary) -> void:
	layer = 23
	name = "ArtGallery"
	process_mode = PROCESS_MODE_ALWAYS
	section = Catalog.address(id).x
	only_section = bool(memory.get("only", false))
	var bg := ColorRect.new()
	bg.theme = ArkArt.theme()
	bg.color = Color("#05091af4")
	bg.mouse_force_pass_scroll_events = false
	add_child(bg)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root = Panel.new()
	_root.add_theme_stylebox_override("panel", UITheme.window_box(12, MINT))
	bg.add_child(_root)
	_root.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_root.offset_left = -W / 2.0
	_root.offset_right = W / 2.0
	_root.offset_top = -H / 2.0
	_root.offset_bottom = H / 2.0
	_label(Loc.t("PLATES_GRID"), Rect2(36, 22, 343, 42), 32, FG)
	_summary = _label("", Rect2(39, 63, 332, 26), 17, MINT)
	query = LineEdit.new()
	_put(query, Rect2(398, 29, 642, 58))
	query.mouse_filter = Control.MOUSE_FILTER_STOP
	query.add_theme_font_size_override("font_size", 20)
	query.placeholder_text = Loc.t("PLATES_FOCUS")
	query.clear_button_enabled = true
	query.max_length = 84
	query.text = str(memory.get("q", ""))
	query.text_changed.connect(func(_s: String): _filter())
	query.text_submitted.connect(func(_s: String): _accept())
	_scope = _key(Rect2(1056, 29, 242, 58), "", _toggle_mode)
	_exit = _key(Rect2(1314, 29, 164, 58), Loc.t("PLATES_BACK"), dismiss, BLUSH)
	for i in PER_PAGE:
		var card := _key(Rect2(32 + (i % 4) * 365, 103 + floori(i / 4.0) * 216, 353, 205), "", _pick.bind(i), SUB)
		var icon := ArkArt.picture(null, Vector2.ZERO)
		_put(icon, Rect2(9, 7, 335, 151), card)
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		var no := _label("", Rect2(17, 159, 45, 38), 16, MINT, card)
		var title := _label("", Rect2(65, 159, 278, 38), 17, FG, card)
		_thumbs.append({"card": card, "image": icon, "num": no, "title": title})
	_empty = _label(Loc.t("PLATES_EMPTY"), Rect2(60, 320, W - 120, 130), 26, SUB)
	_empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var note := _label(Loc.t("PLATES_HINT"), Rect2(41, 759, 967, 60), 17, SUB)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_prev = _key(Rect2(1096, 758, 81, 60), "‹", _page.bind(-1))
	_prev.accessibility_name = Loc.t("PLATES_PREV")
	_pages = _label("", Rect2(1184, 758, 207, 60), 18, FG)
	_pages.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_next = _key(Rect2(1398, 758, 81, 60), "›", _page.bind(1))
	_next.accessibility_name = Loc.t("PLATES_NEXT")
	_active = true
	_filter(id)
	Audio.play_sfx("panel_open")

func _filter(id: int = -1) -> void:
	hits = Catalog.search(query.text, section if only_section else -1)
	selection = maxi(hits.find(id), 0)
	page_start = selection - (selection % PER_PAGE)
	_refresh()

func _toggle_mode() -> void:
	only_section = not only_section
	_filter()
	Audio.play_sfx("click")

func _refresh() -> void:
	_summary.text = Loc.t("PLATES_COUNTS", [hits.size(), Catalog.count()])
	_scope.text = Loc.t("PLATES_ALL_TAG", [Catalog.count()]) if only_section else Loc.t("PLATES_SECTION")
	_empty.visible = hits.is_empty()
	_pages.text = "" if hits.is_empty() else Loc.t("PLATES_PAGE", [floori(page_start / float(PER_PAGE)) + 1, ceili(hits.size() / float(PER_PAGE))])
	_prev.disabled = page_start == 0
	_next.disabled = page_start + PER_PAGE >= hits.size()
	for i in _thumbs.size():
		var slot := _thumbs[i]
		var b: Button = slot.card
		var thumb: TextureRect = slot.image
		b.visible = i + page_start < hits.size()
		if not b.visible:
			thumb.texture = null
			continue
		var id := hits[i + page_start]
		var p := Catalog.plate(id)
		thumb.texture = Catalog.image(id, true)
		slot.num.text = "%03d" % id
		slot.title.text = Loc.field(p, "name")
		b.tooltip_text = Catalog.caption(p) + "   ·   " + slot.title.text
		b.accessibility_name = b.tooltip_text
	_mark()

func _mark() -> void:
	for i in _thumbs.size():
		var selected := selection == i + page_start
		var card: Button = _thumbs[i].card
		card.add_theme_stylebox_override("normal", UITheme.key_box(
			INK.lerp(MINT, 0.08) if selected else INK, MINT if selected else Color(SUB, 0.25), 2 if selected else 1, 3))

func _move(to: int) -> void:
	if hits.is_empty():
		return
	selection = clampi(to, 0, hits.size() - 1)
	if selection < page_start or selection >= page_start + PER_PAGE:
		page_start = selection - selection % PER_PAGE
		_refresh()
	else:
		_mark()

func _page(dir: int) -> void:
	if hits.is_empty() or (dir > 0 and _next.disabled) or (dir < 0 and _prev.disabled):
		return
	_move(page_start + PER_PAGE * dir)
	Audio.play_sfx("click")

func _pick(slot: int) -> void:
	if _swiped:
		return
	selection = slot + page_start
	_accept()

func _accept() -> void:
	if selection < 0 or selection >= hits.size() or not _active:
		return
	var loc := Catalog.address(hits[selection])
	_active = false
	query.release_focus()
	picked.emit(loc.x, loc.y)
	queue_free()
	Audio.play_sfx("click")

func dismiss() -> void:
	if _active:
		_active = false
		query.release_focus()
		dismissed.emit()
		queue_free()
		Audio.play_sfx("panel_close")

func state() -> Dictionary:
	return {"q":query.text, "only":only_section}

func _input(event: InputEvent) -> void:
	if not _active:
		return
	if event is InputEventMouseButton:
		if event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_page(1 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				_down = event.position
				_swiped = false
			elif _down.is_finite():
				var d: Vector2 = event.position - _down
				if _down.y > _root.position.y + 100 and _down.y < _root.position.y + 748 and absf(d.x) >= 78 and absf(d.x) > absf(d.y):
					_swiped = true
					_page(-1 if d.x > 0 else 1)
				_down = Vector2.INF

func handle_key(event: InputEventKey) -> bool:
	if not _active:
		return false
	if event.keycode == KEY_ESCAPE:
		if query.has_focus():
			query.release_focus()
		else:
			dismiss()
		return true
	if event.keycode == KEY_F and (event.ctrl_pressed or event.meta_pressed):
		query.grab_focus()
		query.select_all()
		return true
	if event.keycode in [KEY_PAGEDOWN, KEY_PAGEUP]:
		_page(1 if event.keycode == KEY_PAGEDOWN else -1)
		return true
	if query.has_focus():
		if event.keycode != KEY_DOWN:
			return false
		query.release_focus()
		return true
	match event.keycode:
		KEY_HOME: _move(0)
		KEY_END: _move(hits.size() - 1)
		KEY_LEFT: _move(selection - 1)
		KEY_RIGHT: _move(selection + 1)
		KEY_UP: _move(selection - 4)
		KEY_DOWN: _move(selection + 4)
		KEY_ENTER, KEY_SPACE, KEY_KP_ENTER: _accept()
		KEY_TAB: query.grab_focus()
	return true
