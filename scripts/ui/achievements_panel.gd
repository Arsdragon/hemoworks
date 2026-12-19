class_name AchievementsPanel
extends PanelContainer
## Achievements browser (owner: agent "achievements").
## Earned achievements are gold medals with their own stamped glyph, newest first; locked ones are
## sunken sockets with a small padlock. Cards earned since the gallery was last opened pulse once
## and carry a "NEW" chip. The header shows the progress as a gold bar.

signal closed

const DATA_PATH := "res://data/achievements.json"
const SAVE_PATH := "user://achievements.json"
const CARD_H := 96.0          # every card the same height, so the list scrolls in whole rows
const CARD_SEP := 12
const ROWS_VISIBLE := 4


## The medal of one card (StarArt): gold with the glyph when earned, a socket and a lock when not.
class AchIcon extends Control:
	var icon_kind: String = "star"
	var unlocked := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if size.x <= 1.0 or size.y <= 1.0:
			return
		var c: Vector2 = size * 0.5
		var r: float = minf(size.x, size.y) * 0.42
		if unlocked:
			StarArt.draw_ach_medal(self, c, r, icon_kind, 1.0, true)
		else:
			StarArt.draw_ach_locked(self, c, r, icon_kind, 1.0)


## The header progress: a thin gold bar with a sparkle riding its end.
class ProgressBarGold extends Control:
	var value := 0.0      # 0..1

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var h: float = size.y
		var track := UITheme.box(Color(1, 1, 1, 0.06), 5, Color(1, 1, 1, 0.08), 1, 0)
		draw_style_box(track, Rect2(Vector2.ZERO, size))
		var w: float = size.x * clampf(value, 0.0, 1.0)
		if w < 1.0:
			return
		var pts := PackedVector2Array([Vector2(0, 0), Vector2(w, 0), Vector2(w, h), Vector2(0, h)])
		var cols := PackedColorArray([StarArt.GOLD_TOP.lerp(StarArt.GOLD_MID, 0.4), StarArt.GOLD_MID,
			StarArt.GOLD_DEEP, StarArt.GOLD_MID.lerp(StarArt.GOLD_DEEP, 0.5)])
		draw_polygon(pts, cols)
		draw_line(Vector2(1.0, 1.0), Vector2(maxf(1.0, w - 1.0), 1.0), Color(1.0, 0.98, 0.85, 0.45), 1.0)
		StarArt.sparkle(self, Vector2(w, h * 0.5), h * 0.95, Color(1.0, 0.97, 0.8, 0.95), 0.0)


## A soft fade at the bottom of the list: the next row melts into the window instead of being cut.
class BottomFade extends Control:
	var color := Color(0.018, 0.042, 0.066, 0.96)

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var pts := PackedVector2Array([Vector2(0, 0), Vector2(size.x, 0), size, Vector2(0, size.y)])
		var cols := PackedColorArray([Color(color, 0.0), Color(color, 0.0), color, color])
		draw_polygon(pts, cols)


var _defs: Dictionary = {}
var _order: Array[String] = []
var _unlocked: Dictionary = {}
var _seen_at := 0
var _title: Label
var _progress: Label
var _bar: ProgressBarGold
var _grid: GridContainer
var _scroll: ScrollContainer
var _close_btn: Button
var _cards_built_once := false


func _ready() -> void:
	theme = UITheme.get_theme()
	custom_minimum_size = Vector2(860, 0)
	_seen_at = int(Game.settings.get("ach_seen_at", 0))
	_load_data()
	_build()
	if not Loc.language_changed.is_connected(_rebuild_texts):
		Loc.language_changed.connect(_rebuild_texts)


## The '×' key takes no keyboard focus (Esc closes the window in the main menu), so nothing is
## grabbed here: grab_focus() on it only printed an engine warning on every open.
func focus_first() -> void:
	if _close_btn != null and _close_btn.focus_mode != Control.FOCUS_NONE:
		_close_btn.grab_focus()


func _load_data() -> void:
	_defs = {}
	_order = []
	_unlocked = {}
	if FileAccess.file_exists(DATA_PATH):
		var raw = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
		if typeof(raw) == TYPE_DICTIONARY:
			var root: Dictionary = raw
			var ach: Variant = root.get("achievements", {})
			if typeof(ach) == TYPE_DICTIONARY:
				var ad: Dictionary = ach
				for k in ad:
					var id := str(k)
					var v: Variant = ad[k]
					if typeof(v) == TYPE_DICTIONARY:
						_defs[id] = (v as Dictionary).duplicate(true)
						_order.append(id)
	if FileAccess.file_exists(SAVE_PATH):
		var raw2 = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
		if typeof(raw2) == TYPE_DICTIONARY:
			var root2: Dictionary = raw2
			var u: Variant = root2.get("unlocked", {})
			if typeof(u) == TYPE_DICTIONARY:
				var ud: Dictionary = u
				for k in ud:
					_unlocked[str(k)] = int(ud[k])


## Earned first (newest first), then the locked ones in their data order.
func _sorted_ids() -> Array:
	var got: Array = []
	var locked: Array = []
	for id in _order:
		if _unlocked.has(id):
			got.append(id)
		else:
			locked.append(id)
	got.sort_custom(func(a, b) -> bool: return int(_unlocked.get(a, 0)) > int(_unlocked.get(b, 0)))
	return got + locked


func _build() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 24)
	margin.add_theme_constant_override("margin_right", 24)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	add_child(margin)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	margin.add_child(vb)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	vb.add_child(header)

	_title = Label.new()
	_title.add_theme_font_override("font", UITheme.font(800))
	_title.add_theme_font_size_override("font_size", 28)
	_title.add_theme_color_override("font_color", UITheme.ACCENT)
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)

	_bar = ProgressBarGold.new()
	_bar.custom_minimum_size = Vector2(200, 10)
	_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_bar.value = float(_unlocked.size()) / float(maxi(1, _order.size()))
	header.add_child(_bar)

	_progress = Label.new()
	_progress.add_theme_font_override("font", UITheme.font(700))
	_progress.add_theme_font_size_override("font_size", 20)
	_progress.add_theme_color_override("font_color", UITheme.AMBER)
	_progress.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_progress)

	# the same '×' key, top right, as every other window (it plays its click in _on_close)
	_close_btn = UITheme.close_key(_on_close)
	header.add_child(_close_btn)

	var sep := HSeparator.new()
	vb.add_child(sep)

	# the list shows whole rows; a soft fade marks that it scrolls
	var list_box := Control.new()
	list_box.custom_minimum_size = Vector2(0, CARD_H * ROWS_VISIBLE + CARD_SEP * (ROWS_VISIBLE - 1))
	list_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vb.add_child(list_box)

	_scroll = ScrollContainer.new()
	_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_box.add_child(_scroll)

	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid.add_theme_constant_override("h_separation", 12)
	_grid.add_theme_constant_override("v_separation", CARD_SEP)
	_scroll.add_child(_grid)

	var fade := BottomFade.new()
	fade.anchor_left = 0.0
	fade.anchor_right = 1.0
	fade.anchor_top = 1.0
	fade.anchor_bottom = 1.0
	fade.offset_top = -28.0
	fade.offset_right = -14.0    # keep the scrollbar clear
	list_box.add_child(fade)
	var sync_fade := func() -> void:
		if is_instance_valid(fade) and is_instance_valid(_scroll):
			var sb := _scroll.get_v_scroll_bar()
			fade.visible = sb.max_value > sb.page + 2.0 and sb.value < sb.max_value - sb.page - 2.0
	_scroll.get_v_scroll_bar().value_changed.connect(func(_v: float) -> void: sync_fade.call())
	_scroll.get_v_scroll_bar().changed.connect(sync_fade)

	_rebuild_texts()


func _build_cards() -> void:
	for c in _grid.get_children():
		_grid.remove_child(c)
		c.queue_free()
	var i := 0
	var stagger: bool = not _cards_built_once and not UIMotion.reduced()
	for id in _sorted_ids():
		var def: Dictionary = _defs.get(id, {})
		var card := _make_card(str(id), def)
		_grid.add_child(card)
		if stagger:
			_pulse_fresh(card, i)
		if stagger and i < 12:
			# the cards settle in one after another as the window opens
			card.modulate.a = 0.0
			var tw := card.create_tween()
			tw.tween_interval(0.12 + 0.03 * float(i))
			tw.tween_property(card, "modulate:a", 1.0, 0.2)
		i += 1
	_cards_built_once = true


func _make_card(id: String, def: Dictionary) -> PanelContainer:
	var unlocked: bool = _unlocked.has(id)
	var ts: int = int(_unlocked.get(id, 0))
	var fresh: bool = unlocked and ts > _seen_at and _seen_at > 0
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(390, CARD_H)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box: MonitorBox
	if unlocked:
		# a warm gold frame and a lit screen for what is earned
		box = UITheme.sbox(Color(0.075, 0.07, 0.06, 0.94), 12, Color(UITheme.AMBER, 0.55), 1, 10)
		box.accent = UITheme.AMBER
		box.top_line = 1.5
	else:
		box = UITheme.sbox(Color(0.035, 0.04, 0.06, 0.8), 12, Color(UITheme.BORDER, 0.18), 1, 10)
		box.brackets = false
		box.glare = false
	card.add_theme_stylebox_override("panel", box)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	card.add_child(hb)

	var icon := AchIcon.new()
	icon.icon_kind = StarArt.ach_icon(id, str(def.get("icon", "star")))
	icon.unlocked = unlocked
	icon.custom_minimum_size = Vector2(56, 56)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(icon)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 2)
	hb.add_child(vb)

	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 8)
	vb.add_child(name_row)
	var name_l := Label.new()
	name_l.text = Loc.field(def, "name")
	name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.add_theme_font_override("font", UITheme.font(700))
	name_l.add_theme_font_size_override("font_size", 16)
	name_l.add_theme_color_override("font_color", UITheme.TEXT if unlocked else Color(UITheme.TEXT_DIM, 0.85))
	name_row.add_child(name_l)
	if fresh:
		var chip := Label.new()
		chip.text = Loc.t("HUDP_ACH_NEW")
		chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		chip.add_theme_font_override("font", UITheme.font(800))
		chip.add_theme_font_size_override("font_size", 11)
		chip.add_theme_color_override("font_color", Color(0.12, 0.06, 0.01))
		var cb := UITheme.kbox(UITheme.AMBER, 8, UITheme.AMBER.lightened(0.3), 1, 2)
		cb.content_margin_left = 7.0
		cb.content_margin_right = 7.0
		chip.add_theme_stylebox_override("normal", cb)
		name_row.add_child(chip)

	var desc_l := Label.new()
	desc_l.text = Loc.field(def, "desc")
	desc_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc_l.add_theme_font_size_override("font_size", 13)
	desc_l.add_theme_color_override("font_color", UITheme.TEXT_DIM if unlocked else Color(UITheme.TEXT_DIM, 0.7))
	vb.add_child(desc_l)

	var state_l := Label.new()
	state_l.add_theme_font_size_override("font_size", 12)
	if unlocked:
		state_l.text = Loc.t("ACH_UNLOCKED_ON", [_format_date(ts)])
		state_l.add_theme_color_override("font_color", Color(UITheme.AMBER, 0.9))
	else:
		state_l.text = Loc.t("ACH_LOCKED")
		state_l.add_theme_color_override("font_color", Color(UITheme.TEXT_DIM, 0.6))
	vb.add_child(state_l)

	if fresh:
		box.halo = 0.3
		card.set_meta("fresh_box", box)
	return card


## One glow pulse for what is new since the last visit (after the card is in the tree).
func _pulse_fresh(card: PanelContainer, n: int) -> void:
	if not card.has_meta("fresh_box") or UIMotion.reduced():
		return
	var box: MonitorBox = card.get_meta("fresh_box")
	var set_halo := func(v: float) -> void:
		if is_instance_valid(card):
			box.halo = v
			card.queue_redraw()
	set_halo.call(0.0)
	var tw := card.create_tween()
	tw.tween_interval(0.3 + 0.08 * float(n))
	tw.tween_method(set_halo, 1.4, 0.3, 0.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _rebuild_texts() -> void:
	if _title == null:
		return
	_title.text = Loc.t("ACH_TITLE")
	var unlocked_n: int = _unlocked.size()
	var total_n: int = _order.size()
	_progress.text = Loc.t("ACH_PROGRESS", [unlocked_n, total_n])
	_close_btn.tooltip_text = Loc.t("UIP_CLOSE_ESC")
	_build_cards()


## "24.11.2026" in the player's own time zone.
func _format_date(unix_time: int) -> String:
	if unix_time <= 0:
		return ""
	var bias: int = int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var d: Dictionary = Time.get_datetime_dict_from_unix_time(unix_time + bias)
	return "%02d.%02d.%04d" % [int(d.get("day", 0)), int(d.get("month", 0)), int(d.get("year", 0))]


## No sound here: the main menu closes the window with UIMotion.close (panel_close, × and Esc alike).
func _on_close() -> void:
	closed.emit()


## Remember the visit (however the window was closed): what unlocks after now counts as new.
func _exit_tree() -> void:
	Game.settings["ach_seen_at"] = int(Time.get_unix_time_from_system())
	Game.save_settings()
