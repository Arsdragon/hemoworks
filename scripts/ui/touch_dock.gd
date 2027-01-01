class_name TouchDock
extends Control
## A short row leaves room for the radar and evolution. The full catalogue
## is paused so descriptions, cost and footprint can be read before choosing.

const QUICK := ["vessel", "artery", "valve", "lung", "gut", "remove"]
const GOAL_TOOLS := {
	"HUD_GOAL_LUNG": "lung", "HUD_GOAL_GUT": "gut", "HUD_GOAL_LIVER": "liver",
	"HUD_LINK_LUNG": "vessel", "HUD_LINK_GUT": "vessel", "HUD_LINK_LIVER": "vessel",
	"HUD_GOAL_DEFENSE": "mast_cell",
}
const INK := Color("#081427")
const AQUA := Color("#6efaea")
const SALMON := Color("#ff8fa6")
const GOLD := Color("#ffd17c")
const PAPER := Color("#f5f9ff")
const MUTED := Color("#c2dceb")
const SHEET_SIZE := Vector2(1432, 824)
var gestures: TouchGestures
var catalog: Button
var menu: Button
var clear_tool: Button
var undo: Button
var _hud
var _world
var _tool
var _dock: PanelContainer
var _rows: VBoxContainer
var _row: HBoxContainer
var _actions: HBoxContainer
var _portrait := false
var _sheet_close: Button
var _sheet_title: Label
var _help_cards: Array[Control] = []
var _modal: CanvasLayer
var _sheet: Panel
var _items: Array = []
var _cards := {}
var _candidate := ""
var _preview: TextureRect
var _name: Label
var _cost: Label
var _detail: Label
var _accept: Button
var _resume_tree := false
var goal_tool: Button
var _recommendation := ""

func setup(hud, world) -> void:
	_hud = hud
	_world = world
	_tool = world.build_tool
	name = "TouchDock"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	gestures = TouchGestures.new()
	gestures.setup(hud, world)
	add_child(gestures)
	_items = _hud.VESSEL_ITEMS.duplicate()
	for id in Defs.organ_order:
		if _hud.sim.organ_available(str(id)):
			_items.append(str(id))
	_items.append("remove")
	_menu_button()
	_build_dock()
	if _hud.sim.mode != "tutorial" and PracticeBoards.index(_hud.sim) == 0:
		_goal_shortcut()
		_tool.build_undone.connect(refresh_paused_goal, CONNECT_DEFERRED)
	_tool.selection_changed.connect(_selected)
	Loc.language_changed.connect(_translate)
	_translate()
	get_viewport().size_changed.connect(_layout_sheet, CONNECT_DEFERRED)

func _key(parent: Control, size_hint: Vector2, color: Color, cb: Callable, points: int = 20) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.custom_minimum_size = size_hint
	b.add_theme_font_override("font", ArkArt.font(670))
	b.add_theme_font_size_override("font_size", points)
	b.add_theme_color_override("font_color", color)
	b.add_theme_color_override("font_hover_color", PAPER)
	b.add_theme_color_override("font_pressed_color", PAPER)
	b.add_theme_stylebox_override("normal", UITheme.kbox(INK, 10, Color(color, 0.54), 1, 5))
	b.add_theme_stylebox_override("hover", UITheme.kbox(Color("#162b40"), 10, color, 2, 5))
	b.add_theme_stylebox_override("pressed", UITheme.kbox(INK.lerp(color, 0.23), 10, color, 2, 5))
	b.add_theme_stylebox_override("disabled", UITheme.kbox(INK, 10, Color(MUTED, 0.2), 1, 5))
	b.pressed.connect(cb)
	parent.add_child(b)
	return b

func _cell(key: Button, ink: Color, seed_v: int) -> void:
	for state: String in ["normal", "hover", "pressed"]:
		var box := UITheme.organic_box(ink, 5, 23.0, 0.1 if state == "normal" else 0.9, seed_v)
		box.body = INK
		key.add_theme_stylebox_override(state, box)
	var dim := UITheme.organic_box(MUTED.darkened(0.65), 5, 23.0, 0.0, seed_v)
	dim.body = INK
	dim.animate = false
	key.add_theme_stylebox_override("disabled", dim)
	_hud._organic_panels.append(key)

## A reminder can select the right tool even if it is not in the quick
## row. Placing an organ always needs a separate tap on the field.
func _goal_shortcut() -> void:
	var panel: PanelContainer = _hud._goal_panel
	var label: Label = _hud._goal_label
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 10)
	panel.add_child(row)
	goal_tool = _key(row, Vector2(214, 56), AQUA, _take_suggestion, 18)
	goal_tool.add_theme_constant_override("icon_max_width", 42)
	goal_tool.add_theme_constant_override("h_separation", 7)
	_cell(goal_tool, AQUA, 25)
	label.reparent(row, false)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.custom_minimum_size.x = 480
	label.add_theme_font_size_override("font_size", 19)
	panel.custom_minimum_size.y = 68
	panel.resized.connect(_hud._fit_touch, CONNECT_DEFERRED)


func set_goal(key: String) -> void:
	var hint := Loc.t("TOUCH_" + key) if not key.is_empty() else ""
	if hint == _hud._goal_label.text:
		return
	_hud._goal_label.text = hint
	if goal_tool == null:
		return
	var id: String = GOAL_TOOLS.get(key, "")
	_recommendation = id if id in _items else ""
	goal_tool.visible = not _recommendation.is_empty()
	if goal_tool.visible:
		goal_tool.text = _item_name(id)
		goal_tool.icon = _icon(id)
		goal_tool.accessibility_name = goal_tool.text + ". " + _hud._goal_label.text
		_goal_color()


func _goal_color() -> void:
	if goal_tool != null and goal_tool.visible:
		var color := GOLD if _tool.selected == _recommendation else AQUA
		if goal_tool.get_theme_color("font_color") == color:
			return
		goal_tool.add_theme_color_override("font_color", color)
		goal_tool.add_theme_color_override("font_hover_color", color)


func _take_suggestion() -> void:
	if _recommendation == "" or not visible or is_open() or gestures._blocked():
		return
	gestures.cancel()
	_tool.select(_recommendation)
	Audio.play_sfx("click")


func refresh_paused_goal() -> void:
	if goal_tool != null and _hud.sim.paused and not _hud.sim.ended:
		_hud._update_goal()


func _menu_button() -> void:
	menu = _key(self, Vector2(84, 84), AQUA, _pause)
	_cell(menu, AQUA, 10)
	menu.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	menu.offset_left = -98
	menu.offset_right = -14
	menu.offset_top = 12
	menu.offset_bottom = 96
	menu.draw.connect(func() -> void:
		for y in [29.0, 42.0, 55.0]:
			menu.draw_line(Vector2(21, y), Vector2(63, y), AQUA, 4.0, true))

func _build_dock() -> void:
	_dock = PanelContainer.new()
	_dock.mouse_filter = Control.MOUSE_FILTER_STOP
	_dock.add_theme_stylebox_override("panel", UITheme.organic_box(AQUA, 8, 32, 0.2, 21))
	_hud._organic_panels.append(_dock)
	add_child(_dock)
	_dock.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_dock.offset_left = -516
	_dock.offset_right = 516
	_dock.offset_top = -112
	_dock.offset_bottom = -10
	_rows = VBoxContainer.new()
	_rows.add_theme_constant_override("separation", 10)
	_dock.add_child(_rows)
	var row := HBoxContainer.new()
	_row = row
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 8)
	_rows.add_child(row)
	_actions = HBoxContainer.new()
	_actions.add_theme_constant_override("separation", 10)
	_actions.visible = false
	_rows.add_child(_actions)
	catalog = _key(row, Vector2(214, 82), AQUA, open_catalog, 19)
	catalog.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	catalog.add_theme_constant_override("icon_max_width", 48)
	catalog.clip_text = true
	catalog.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for id: String in QUICK:
		if not _items.has(id):
			continue
		var b: Button = _hud._make_build_button(id, 82)
		b.custom_minimum_size.y = 82
		b.accessibility_name = _item_name(id)
		_hud._build_buttons[id] = b
		row.add_child(b)
	undo = _key(row, Vector2(114, 82), GOLD, _undo, 18)
	clear_tool = _key(row, Vector2(114, 82), SALMON, _cancel, 18)
	_cell(catalog, AQUA, 5)
	_cell(undo, GOLD, 15)
	_cell(clear_tool, SALMON, 23)

## Reuse the same buttons, focus, callbacks and undo state in both layouts.
func fit_dock(tall: bool, area: Rect2, factor: float) -> float:
	if tall != _portrait:
		_portrait = tall
		for b: Button in [catalog, undo, clear_tool]:
			b.reparent(_actions if tall else _row, false)
		_actions.visible = tall
		if not tall:
			_row.move_child(catalog, 0)
		for id in QUICK:
			if _hud._build_buttons.has(id):
				var tool: Button = _hud._build_buttons[id]
				tool.size_flags_horizontal = Control.SIZE_EXPAND_FILL if tall else Control.SIZE_FILL
				tool.custom_minimum_size = Vector2(92, 94) if tall else Vector2(82, 82)
		for b: Button in [undo, clear_tool]:
			b.custom_minimum_size.x = 150 if tall else 114
	_dock.scale = Vector2.ONE * factor
	var bar := Vector2(floorf((area.size.x - 48.0) / factor), 204.0) if tall else Vector2(1032, 102)
	_dock.pivot_offset = Vector2(bar.x / 2.0, bar.y)
	_dock.size = bar
	_dock.position = Vector2(area.get_center().x - bar.x * 0.5, area.end.y - bar.y - (24 if tall else 10))
	return area.end.y - (bar.y * factor + (52 if tall else 24))

func _translate() -> void:
	menu.accessibility_name = Loc.t("TOUCH_MENU")
	undo.text = Loc.t("TOUCH_UNDO")
	clear_tool.text = Loc.t("TOUCH_CLEAR")
	for id in _hud._build_buttons:
		_hud._build_buttons[id].accessibility_name = _item_name(str(id))
	_selected(str(_tool.selected))

func _item_name(id: String) -> String:
	return Loc.t("HUD_REMOVE") if id == "remove" else Loc.field(_hud._definition_for(id), "name")

func _icon(id: String) -> Texture2D:
	if id == "" or id == "remove":
		return ArkArt.icon("symbiont" if id == "" else "biomass")
	return ArkArt.field_icon(id)

func refresh_icons() -> void:
	if is_instance_valid(catalog):
		catalog.icon = _icon(str(_tool.selected))
	if is_instance_valid(goal_tool) and not _recommendation.is_empty():
		goal_tool.icon = _icon(_recommendation)

func _selected(id: String) -> void:
	_goal_color()
	catalog.text = Loc.t("TOUCH_BUILD") if id.is_empty() else _item_name(id)
	catalog.icon = _icon(id)
	catalog.accessibility_name = Loc.t("TOUCH_BUILD") + " · " + catalog.text
	clear_tool.disabled = id.is_empty() and not _hud.has_pin()
	if not id.is_empty():
		_hud.clear_pin()

func _cancel() -> void:
	gestures.cancel()
	_hud.clear_pin()
	_tool.select("")
	_hud._update_inspector()
	Audio.play_sfx("click")

func _undo() -> void:
	gestures.cancel()
	_tool._undo_last()
	_hud._update_inspector()

func _pause() -> void:
	gestures.cancel()
	_hud._open_pause_menu()

func _process(_delta: float) -> void:
	visible = not _hud.sim.ended and not get_tree().paused and not _hud.is_menu_open() \
			and not _hud._evo_open() and not _hud._controls_open and not _world.has_node("WardIntro")
	if visible:
		clear_tool.disabled = _tool.selected == "" and not _hud.has_pin()
		undo.disabled = _tool._undo.is_empty() or _hud.sim.time - float(_tool._undo[-1].time) > _tool.UNDO_WINDOW

func over_ui(p: Vector2) -> bool:
	var parts := [_dock, menu, _hud._inspector_panel, _hud._wave_stack, _hud._vitals_panel, _hud._ability_box, _hud._goal_panel]
	var evo = _hud._evolution_panel()
	if evo != null:
		parts.append(evo._btn)
	if _hud.tactical != null:
		parts.append(_hud.tactical.radar)
	if _hud.scope != null:
		parts.append(_hud.scope.target)
		parts.append(_hud.scope.strip)
	if _world.has_node("Tutorial"):
		parts.append(_world.get_node("Tutorial").get("_card"))
	for c in parts:
		if c is Control and c.is_visible_in_tree() and c.get_global_rect().has_point(p):
			return true
	return false

func _put(parent: Control, c: Control, rect: Rect2) -> void:
	parent.add_child(c)
	c.position = rect.position
	c.size = rect.size
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE

func _label(parent: Control, text: String, rect: Rect2, points: int, ink: Color = PAPER, weight: int = 580) -> Label:
	var l := Label.new()
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", ink)
	l.add_theme_font_override("font", ArkArt.font(weight))
	l.add_theme_font_size_override("font_size", points)
	_put(parent, l, rect)
	# Wrap only after the label has its final width.
	l.text = text
	return l

func is_open() -> bool:
	return _modal != null

func _show_sheet(title: String) -> void:
	gestures.cancel()
	_resume_tree = not get_tree().paused
	get_tree().paused = true
	_modal = CanvasLayer.new()
	_modal.layer = 48
	_modal.process_mode = Node.PROCESS_MODE_ALWAYS
	_hud.add_child(_modal)
	var shade := ColorRect.new()
	shade.color = Color(0.01, 0.02, 0.07, 0.84)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal.add_child(shade)
	_sheet = Panel.new()
	shade.add_child(_sheet)
	_sheet.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_sheet.offset_left = -SHEET_SIZE.x * 0.5
	_sheet.offset_right = SHEET_SIZE.x * 0.5
	_sheet.offset_top = -SHEET_SIZE.y * 0.5
	_sheet.offset_bottom = SHEET_SIZE.y * 0.5
	_sheet.theme = ArkArt.theme()
	_sheet.mouse_filter = Control.MOUSE_FILTER_STOP
	_sheet.add_theme_stylebox_override("panel", UITheme.window_box(8, AQUA))
	MonitorBox.animate(_sheet)
	_put(_sheet, ArkArt.glyph("symbiont", 68), Rect2(30, 19, 68, 68))
	_sheet_title = _label(_sheet, title, Rect2(122, 14, 960, 74), 35, PAPER, 740)
	var close := _key(_sheet, Vector2(210, 70), MUTED, close_sheet, 22)
	_sheet_close = close
	close.position = Vector2(1192, 18)
	close.text = Loc.t("TOUCH_BACK")
	Audio.play_sfx("panel_open")

func close_sheet() -> void:
	if not is_open():
		return
	_help_cards.clear()
	_modal.queue_free()
	_modal = null
	_sheet = null
	_cards.clear()
	if _resume_tree:
		get_tree().paused = false
	Audio.play_sfx("panel_close")

func _input(event: InputEvent) -> void:
	if not is_open() or not event is InputEventKey:
		return
	if event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		close_sheet()
	get_viewport().set_input_as_handled()

func open_catalog() -> void:
	if is_open() or get_tree().paused or _hud.sim.ended:
		return
	_show_sheet(Loc.t("TOUCH_CATALOG"))
	for i in _items.size():
		var id := str(_items[i])
		var card := _key(_sheet, Vector2(267, 111), AQUA, _choose.bind(id))
		card.position = Vector2(29 + (i % 5) * 277, 112 + floori(i / 5.0) * 123)
		card.accessibility_name = _item_name(id)
		var pic := ArkArt.glyph(id if id != "remove" else "biomass", 66)
		if id == "remove":
			var cross := _label(card, "×", Rect2(13, 14, 62, 74), 53, SALMON, 680)
			cross.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			pic.free()
		else:
			pic.texture = _icon(id)
			_put(card, pic, Rect2(10, 21, 66, 66))
		_label(card, _item_name(id), Rect2(88, 8, 170, 61), 19, PAPER, 650)
		var cost: float = _hud._item_cost(id)
		var price := UITheme.trim_num(cost, 2) if id != "remove" else Loc.t("TOUCH_ERASE")
		if id != "remove":
			_put(card, ArkArt.glyph("biomass", 23), Rect2(88, 73, 23, 23))
		_label(card, price, Rect2(118 if id != "remove" else 88, 67, 145, 35), 19,
				GOLD if cost <= _hud.sim.biomass else SALMON, 690)
		_cards[id] = card
	var base := Panel.new()
	base.add_theme_stylebox_override("panel", UITheme.sbox(Color("#101f37"), 15, Color(MUTED, 0.25), 1, 5))
	_put(_sheet, base, Rect2(29, 617, 1374, 174))
	_preview = ArkArt.glyph("symbiont", 100)
	_put(base, _preview, Rect2(22, 35, 100, 100))
	_name = _label(base, "", Rect2(146, 15, 420, 41), 27, AQUA, 730)
	_cost = _label(base, "", Rect2(576, 15, 464, 41), 20, GOLD)
	_cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_detail = _label(base, "", Rect2(146, 58, 899, 101), 19, MUTED)
	_accept = _key(base, Vector2(264, 95), AQUA, _pick)
	_accept.position = Vector2(1084, 39)
	ArkArt.primary(_accept, 24)
	_accept.text = Loc.t("TOUCH_SELECT")
	_choose(str(_tool.selected) if _cards.has(_tool.selected) else "vessel")
	_layout_sheet()

func _choose(id: String) -> void:
	_candidate = id
	for key: String in _cards:
		var b: Button = _cards[key]
		var chosen := key == id
		b.add_theme_stylebox_override("normal", UITheme.kbox(Color("#10323e") if chosen else INK, 10,
				AQUA if chosen else Color(AQUA, 0.28), 2 if chosen else 1, 5))
	var d: Dictionary = _hud._definition_for(id)
	_name.text = _item_name(id)
	_detail.text = Loc.t("TOUCH_HUD_REMOVE_DESC") if id == "remove" else Loc.field(d, "desc")
	_preview.texture = _icon(id)
	var price: float = _hud._item_cost(id)
	_cost.text = Loc.t("TOUCH_PRICE", [UITheme.trim_num(price, 2)]) if id != "remove" else ""
	if d.has("size"):
		_cost.text += "    ·    %d × %d" % [int(d["size"][0]), int(d["size"][1])]
	_cost.add_theme_color_override("font_color", GOLD if price <= _hud.sim.biomass else SALMON)

func _pick() -> void:
	if _cards.has(_candidate):
		_tool.select(_candidate)
		close_sheet()

func open_help() -> void:
	if is_open():
		return
	_show_sheet(Loc.t("TOUCH_GUIDE"))
	var entries := ["PAN", "ZOOM", "BUILD", "PIPE", "CELLS", "UNDO", "MAP", "SAVE"]
	var icons := ["heart", "symbiont", "lung", "vessel", "stem_cell", "biomass", "valve", "nerve_node"]
	for i in entries.size():
		var card := Panel.new()
		_help_cards.append(card)
		card.add_theme_stylebox_override("panel", UITheme.sbox(INK, 12, Color(AQUA, 0.28), 1, 6))
		_put(_sheet, card, Rect2(28 + i % 2 * 695, 110 + floori(i / 2.0) * 174, 680, 157))
		_put(card, ArkArt.glyph(icons[i], 88), Rect2(23, 33, 88, 88))
		var topic: String = entries[i]
		_label(card, Loc.t("TOUCH_H_" + topic), Rect2(133, 12, 526, 40), 23, AQUA, 690)
		_label(card, Loc.t("TOUCH_P_" + topic), Rect2(133, 53, 520, 90), 19, PAPER, 520)
	_layout_sheet()

## In portrait the catalogue fits in three columns with a larger detail
## card. Rotation while browsing keeps the candidate and the pause intact.
func _layout_sheet() -> void:
	if not is_open() or not is_instance_valid(_sheet):
		return
	var screen := get_viewport_rect().size
	var tall := PhoneLayout.portrait(screen)
	var help := not _help_cards.is_empty()
	var cols := 3 if tall else 5
	var rows := ceili(float(_cards.size()) / cols)
	var window := SHEET_SIZE
	if tall:
		window = Vector2(736, 1510) if help else Vector2(878, 462 + rows * 123)
	PhoneLayout.sheet(_sheet, window, tall)
	_sheet_close.position = Vector2(window.x - 240, 18)
	_sheet_title.size.x = window.x - 370
	if help:
		for i in _help_cards.size():
			_help_cards[i].position = Vector2(28, 110 + i * 174) if tall else Vector2(28 + i % 2 * 695, 110 + floori(i / 2.0) * 174)
		return
	for i in _items.size():
		var card: Button = _cards[_items[i]]
		card.position = Vector2(29 + (i % cols) * 277, 112 + floori(float(i) / cols) * 123)
	var base := _preview.get_parent() as Panel
	base.position.y = window.y - 332 if tall else 617
	base.size = Vector2(820, 305) if tall else Vector2(1374, 174)
	_preview.position = Vector2(22, 16) if tall else Vector2(22, 35)
	_name.size.x = 650 if tall else 420
	_cost.position = Vector2(146, 60) if tall else Vector2(576, 15)
	_cost.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if tall else HORIZONTAL_ALIGNMENT_RIGHT
	_detail.position = Vector2(22, 106) if tall else Vector2(146, 58)
	_detail.size = Vector2(776, 95) if tall else Vector2(899, 101)
	_accept.position = Vector2(22, 205) if tall else Vector2(1084, 39)
	_accept.custom_minimum_size = Vector2(776, 80) if tall else Vector2(264, 95)
	_accept.size = _accept.custom_minimum_size
