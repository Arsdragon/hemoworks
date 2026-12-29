class_name SaveShelf
extends Panel
## The shelf lists the game's existing save slots, newest first. Laboratory
## layouts keep their private files and respect the campaign's unlocks.

signal closed

const PAGE := 5
const LEFT := 40
const RIGHT := 636
var prefer := ""
var changed := false
var _picker: RunPicker
var _load_file: Button
var _export_file: Button
var _blank: Control
var _empty_illustration: Control
var _empty_title: Label
var _empty_body: Label
var _items: Array[Dictionary] = []
var _rows: Array[Button] = []
var _summary: Label
var _title: Label
var _sub: Label
var _note: Label
var _actions: Label
var _details: Control
var _play: Button
var _fresh: Button
var _close: Button
var _previous: Button
var _next: Button
var _page_label: Label
var _map: SavedMap
var _stats: Array[Label] = []
var _selected := 0
var _confirm := false


func _ready() -> void:
	custom_minimum_size = Vector2(1440, 806)
	theme = ArkArt.theme()
	add_theme_stylebox_override("panel", UITheme.window_box(14, UITheme.ACCENT))
	var library := RunLibrary.scan()
	_items = library.all
	_text(self, Loc.t("RUN_SAVES"), 40, 24, 470, 52, 36, UITheme.TEXT, 750)
	_close = _key(Loc.t("MENU_BACK"), 1224, 25, 176, 55, closed.emit)
	_picker = RunPicker.new()
	add_child(_picker)
	_picker.notice.connect(_notice)
	_picker.received.connect(_receive)
	_load_file = _key(Loc.t("RUN_IMPORT"), 634, 25, 277, 55, _picker.choose)
	_export_file = _key(Loc.t("RUN_EXPORT"), 927, 25, 277, 55, _export)
	_note = _text(self, "", LEFT, 77, 1340, 29, 17, UITheme.WARN)
	if changed:
		_note.text = Loc.t("RUN_CHANGED")
	elif library.bad:
		_note.text = Loc.t("RUN_UNREADABLE", [library.bad])
	for i in _items.size():
		if _items[i].path == prefer:
			_selected = i
			break
	for i in PAGE:
		var b := _key("", LEFT, 108 + i * 119, 565, 108, _pick.bind(i))
		b.focus_entered.connect(_focus_row.bind(i))
		_rows.append(b)
	_previous = _key("‹", LEFT, 715, 86, 54, _turn.bind(-1))
	_next = _key("›", 519, 715, 86, 54, _turn.bind(1))
	_page_label = _text(self, "", 135, 712, 370, 56, 20, UITheme.TEXT_DIM)
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_details = Control.new()
	_details.mouse_filter = MOUSE_FILTER_IGNORE
	_details.position = Vector2(RIGHT, 102)
	_details.size = Vector2(764, 584)
	add_child(_details)
	_title = _text(_details, "", 0, 0, 764, 42, 30, UITheme.TEXT, 700)
	_sub = _text(_details, "", 0, 44, 764, 32, 19, UITheme.ACCENT, 550)
	_map = SavedMap.new()
	_map.position = Vector2(0, 91)
	_map.size = Vector2(764, 390)
	_map.clip_contents = true
	_map.mouse_filter = MOUSE_FILTER_IGNORE
	_details.add_child(_map)
	var labels := ["RUN_BIOMASS", "RUN_GLUCOSE", "RUN_ORGANS", "RUN_ATTACKERS"]
	var icons := ["biomass", "glucose", "heart_seal", "pathogen"]
	for i in 4:
		var x := i * 192
		var art := ArkArt.glyph(icons[i], 44)
		art.position = Vector2(x, 506)
		art.size = Vector2(44, 44)
		_details.add_child(art)
		_stats.append(_text(_details, "", x + 54, 493, 135, 36, 24, UITheme.TEXT, 700))
		_text(_details, Loc.t(labels[i]), x + 54, 529, 135, 30, 17, UITheme.TEXT_DIM)
	_summary = _text(self, "", RIGHT, 675, 764, 30, 17, UITheme.WARN, 550)
	_play = _key(Loc.t("MENU_CONTINUE"), 1060, 711, 340, 62, _resume)
	ArkArt.primary(_play, 24)
	_fresh = _key(Loc.t("RUN_NEW"), RIGHT, 711, 392, 62, _restart)
	_actions = _text(self, "", RIGHT, 716, 420, 52, 18, UITheme.TEXT_DIM)
	_blank = Control.new()
	_blank.mouse_filter = MOUSE_FILTER_IGNORE
	add_child(_blank)
	var art := ArkArt.glyph("heart", 152)
	_empty_illustration = art
	art.position = Vector2(644, 207)
	art.size = Vector2(152, 152)
	_blank.add_child(art)
	var empty := _text(_blank, Loc.t("RUN_EMPTY"), 50, 369, 1340, 60, 33, UITheme.TEXT, 725)
	_empty_title = empty
	empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var help := _text(_blank, Loc.t("RUN_EMPTY_HELP"), 50, 443, 1340, 124, 22, UITheme.TEXT_DIM)
	help.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_body = help
	_refresh()
	if TouchGestures.enabled():
		get_viewport().size_changed.connect(_fit_shelf, CONNECT_DEFERRED)
		_fit_shelf()


func _fit_shelf() -> void:
	var tall := PhoneLayout.portrait(get_viewport_rect().size)
	var populated := not _items.is_empty()
	var slots := mini(PAGE, _items.size())
	var detail_y := 326 + 119 * slots
	var width := 844 if tall else 1440
	custom_minimum_size = Vector2(width, detail_y + 698 if populated else 816) if tall else Vector2(1440, 806)
	_close.position.x = width - 216
	_load_file.position = Vector2(40, 100) if tall else Vector2(634, 25)
	_export_file.position = Vector2(434, 100) if tall else Vector2(927, 25)
	_load_file.size = Vector2(370, 68) if tall else Vector2(277, 55)
	_export_file.size = _load_file.size
	_note.position.y = 180 if tall else 77
	_note.size = Vector2(764, 61) if tall else Vector2(1340, 29)
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if tall else TextServer.AUTOWRAP_OFF
	for i in PAGE:
		var b := _rows[i]
		b.position.y = (238 if tall else 108) + i * 119
		b.size.x = 764 if tall else 565
		for c in b.get_children():
			if c is Label:
				c.size.x = b.size.x - 132
	_previous.position = Vector2(40, detail_y - 76) if tall else Vector2(40, 715)
	_next.position = Vector2(718, detail_y - 76) if tall else Vector2(519, 715)
	_page_label.position = Vector2(237, detail_y - 76) if tall else Vector2(135, 712)
	_details.position = Vector2(40, detail_y) if tall else Vector2(RIGHT, 102)
	_summary.position = Vector2(40, detail_y + 566) if tall else Vector2(RIGHT, 675)
	_fresh.position = Vector2(40, detail_y + 610) if tall else Vector2(RIGHT, 711)
	_play.position = Vector2(464, detail_y + 610) if tall else Vector2(1060, 711)
	_actions.position = Vector2(40, detail_y + 615) if tall else Vector2(RIGHT, 716)
	_empty_illustration.position.x = width * 0.5 - 76.0
	for l: Label in [_empty_title, _empty_body]:
		l.size.x = width - 100
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART if tall else TextServer.AUTOWRAP_OFF
	_empty_illustration.position.y = 258 if tall else 207
	_empty_title.position.y = 427 if tall else 369
	_empty_body.position.y = 517 if tall else 443
	_empty_body.size.y = 230 if tall else 124


func _text(parent: Control, message: String, x: int, y: int, w: int, h: int, pt: int, tint: Color, weight: int = 500) -> Label:
	var label := Label.new()
	label.position = Vector2(x, y)
	label.size = Vector2(w, h)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", ArkArt.font(weight))
	label.add_theme_font_size_override("font_size", pt)
	label.add_theme_color_override("font_color", tint)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.clip_text = true
	label.text = message
	parent.add_child(label)
	return label


func _key(message: String, x: int, y: int, w: int, h: int, callback: Callable) -> Button:
	var key := Button.new()
	key.position = Vector2(x, y)
	key.size = Vector2(w, h)
	key.text = message
	key.add_theme_font_size_override("font_size", 21)
	key.pressed.connect(callback)
	key.mouse_entered.connect(func() -> void: Audio.play_sfx("hover"))
	add_child(key)
	return key


func _page() -> int:
	return floori(_selected / float(PAGE))


func _thumbnail(item: Dictionary) -> Texture2D:
	var level := str(item.data.get("level_id", ""))
	if level == "" and item.lab:
		level = str(PracticeBoards.entry(item.lab).get("art", ""))
	if level != "" and not Meta.level(level).is_empty() and ResourceLoader.exists(ArkArt.WARDS % level):
		return load(ArkArt.WARDS % level)
	var icons := {"tutorial": "heart", "endless": "nk_cell", "sandbox": "stem_cell"}
	return ArkArt.icon(icons.get(item.data.mode, "heart"))


func _refresh() -> void:
	_blank.visible = _items.is_empty()
	_export_file.disabled = _blank.visible
	for key in [_page_label, _details, _play, _summary]:
		key.visible = not _blank.visible
	if _blank.visible:
		for key in _rows + [_previous, _next, _fresh, _actions]:
			key.visible = false
		return
	var pages := ceili(_items.size() / float(PAGE))
	_previous.visible = pages > 1
	_next.visible = pages > 1
	_page_label.text = "%d   /   %d" % [_page() + 1, pages] if pages > 1 else Loc.t("RUN_COUNT", [_items.size()])
	for i in _rows.size():
		var index := _page() * PAGE + i
		var b := _rows[i]
		b.visible = index < _items.size()
		for child in b.get_children():
			child.free()
		if not b.visible:
			continue
		var item := _items[index]
		var pic := ArkArt.picture(_thumbnail(item), Vector2(88, 88), true)
		pic.position = Vector2(12, 10)
		pic.size = Vector2(88, 88)
		pic.mouse_filter = MOUSE_FILTER_IGNORE
		b.add_child(pic)
		var kind := Loc.t(item.kind)
		if item.backup:
			kind += "  ·  " + Loc.t("RUN_COPY")
		_text(b, kind, 118, 7, 432, 26, 17, UITheme.WARN if item.backup else UITheme.ACCENT, 600)
		_text(b, RunLibrary.title(item), 118, 33, 432, 39, 23, UITheme.TEXT, 675)
		_text(b, RunLibrary.date(item) + "   ·   " + RunLibrary.progress(item), 118, 71, 432, 28, 17, UITheme.TEXT_DIM)
		b.accessibility_name = kind + ", " + RunLibrary.title(item) + ", " + RunLibrary.progress(item) + ", " + RunLibrary.date(item)
	_show_details()
	if TouchGestures.enabled():
		_fit_shelf()


func _show_details() -> void:
	_confirm = false
	var item := _items[_selected]
	var d: Dictionary = item.data
	for i in _rows.size():
		var on := i == _selected % PAGE
		var box := UITheme.key_box(Color("#133449") if on else Color("#0e2032"),
			UITheme.ACCENT if on else UITheme.BORDER, 2 if on else 1, 4, 0.4 if on else 0.0, 11)
		var b := _rows[i]
		b.add_theme_stylebox_override("normal", box)
		b.add_theme_stylebox_override("focus", UITheme.key_box(Color.TRANSPARENT, UITheme.TEXT, 2, 4, 0.1, 11))
	_title.text = RunLibrary.title(item)
	var parts := PackedStringArray([RunLibrary.progress(item)])
	if d.mode != "tutorial":
		parts.append(Loc.t("MENU_DIFF_" + str(d.get("difficulty", "normal")).to_upper()))
	parts.append(RunLibrary.duration(item))
	_sub.text = "    ·    ".join(parts)
	_map.show_run(d)
	_stats[0].text = str(floori(d.biomass))
	_stats[1].text = str(floori(d.glucose))
	_stats[2].text = str(d.organs.size())
	_stats[3].text = str(d.get("systems", {}).get("enemies", []).size())
	var external := bool(item.get("external", false))
	_summary.text = Loc.t("RUN_RECOVERED") if item.backup else ""
	if external:
		_summary.text = Loc.t("RUN_TUTORIAL_IMPORT" if d.mode == "tutorial" else "RUN_KEEP")
	_play.text = Loc.t("RUN_OPEN" if external else "MENU_CONTINUE")
	_fresh.visible = item.path == RunFiles.LESSON
	_fresh.text = Loc.t("RUN_NEW")
	_actions.visible = not _fresh.visible
	_actions.text = Loc.t("RUN_SEED", [int(d.get("seed", 0))])
	_play.disabled = false


func focus_first() -> void:
	if _items.is_empty():
		_load_file.grab_focus()
	else:
		_rows[_selected % PAGE].grab_focus()


func _focus_row(i: int) -> void:
	if i != _selected % PAGE:
		_pick(i)


func _pick(i: int) -> void:
	var index := _page() * PAGE + i
	if index >= _items.size():
		return
	if index != _selected or _confirm:
		_selected = index
		_show_details()


func _turn(direction: int) -> void:
	var pages := ceili(_items.size() / float(PAGE))
	_selected = posmod(_page() + direction, pages) * PAGE
	_refresh()
	focus_first()


func _unhandled_key_input(event: InputEvent) -> void:
	if not event.pressed or event.echo or _items.size() <= PAGE:
		return
	if event.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]:
		_turn(1 if event.keycode == KEY_PAGEDOWN else -1)
		get_viewport().set_input_as_handled()


func _export() -> void:
	if not _items.is_empty():
		_picker.save(_items[_selected])


func _notice(key: String) -> void:
	_note.text = Loc.t(key)
	var ok := key in ["RUN_EXPORTED", "RUN_DOWNLOAD", "RUN_IMPORT_READY"]
	_note.add_theme_color_override("font_color", UITheme.ACCENT if ok else UITheme.WARN)


func _receive(item: Dictionary) -> void:
	if not _items.is_empty() and _items[0].get("external", false):
		_items.pop_front()
	_items.push_front(item)
	_selected = 0
	_refresh()
	_notice("RUN_IMPORT_READY")
	focus_first()


func _resume() -> void:
	var item := _items[_selected]
	if item.get("external", false):
		if not RunExchange.play(item):
			_notice("RUN_READ_ERROR")
		return
	if not RunLibrary.resume(item):
		_note.text = Loc.t("RUN_CHANGED")
		_play.disabled = true


func _restart() -> void:
	if _items[_selected].path != RunFiles.LESSON:
		return
	if not _confirm:
		_confirm = true
		_fresh.text = Loc.t("RUN_CONFIRM")
		_summary.text = Loc.t("RUN_RESTART")
		return
	Game.start_game("tutorial")
