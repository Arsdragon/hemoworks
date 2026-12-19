class_name MenuCredits
extends PanelContainer
## Credits dialog (owner: agent "menu"): grouped sections (creator, art, music with each track and
## its author, sound effects, engine, font), the facts from CREDITS.md. Emits `closed` on × / Esc.

signal closed

## [heading key, [line keys]]
const SECTIONS := [
	["UIP_CR_CREATOR_H", ["UIP_CR_CREATOR"]],
	["UIP_CR_ART_H", ["UIP_CR_ART"]],
	["UIP_CR_MUSIC_H", ["UIP_CR_MUSIC_1", "UIP_CR_MUSIC_2", "UIP_CR_MUSIC_3"]],
	["UIP_CR_SFX_H", ["UIP_CR_SFX"]],
	["UIP_CR_ENGINE_H", ["UIP_CR_ENGINE"]],
	["UIP_CR_FONT_H", ["UIP_CR_FONT"]],
]

var _title: Label
var _thanks: Label
var _texts: Array[Label] = []
var _text_keys: Array[String] = []
var _rows: Array[Control] = []


func _ready() -> void:
	theme = UITheme.get_theme()
	custom_minimum_size = Vector2(640, 0)
	_build()
	if not Loc.language_changed.is_connected(_rebuild_texts):
		Loc.language_changed.connect(_rebuild_texts)
	_play_rows()


func _build() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 26)
	add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	margin.add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	col.add_child(head)
	_title = UITheme.window_title("")
	head.add_child(_title)
	head.add_child(UITheme.close_key(_on_close))

	if ResourceLoader.exists("res://assets/branding/logo.png"):
		var logo := TextureRect.new()
		logo.texture = load("res://assets/branding/logo.png")
		logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		logo.custom_minimum_size = Vector2(0, 70)
		logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(logo)

	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.custom_minimum_size = Vector2(0, 360)
	col.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 12)
	scroll.add_child(list)

	for sec in SECTIONS:
		var block := VBoxContainer.new()
		block.add_theme_constant_override("separation", 3)
		list.add_child(block)
		_rows.append(block)
		var h := _text(str(sec[0]), 13, UITheme.AMBER, 700)
		h.uppercase = true
		block.add_child(h)
		for k in sec[1]:
			var m := MarginContainer.new()
			m.add_theme_constant_override("margin_left", 12)
			block.add_child(m)
			m.add_child(_text(str(k), 16, UITheme.TEXT, 500))

	_thanks = _text("UIP_CR_THANKS", 17, UITheme.PINK, 700)
	_thanks.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_thanks)
	_rows.append(_thanks)

	_rebuild_texts()


func _text(key: String, size: int, color: Color, weight: int) -> Label:
	var l := Label.new()
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", UITheme.font(weight))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	_texts.append(l)
	_text_keys.append(key)
	return l


## The sections fade in one after another (alpha only: they live in containers).
func _play_rows() -> void:
	if UIMotion.reduced():
		return
	var tw := create_tween().set_parallel().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	for i in _rows.size():
		var r := _rows[i]
		r.modulate.a = 0.0
		tw.tween_property(r, "modulate:a", 1.0, 0.3).set_delay(0.18 + 0.07 * float(i))


## No sound here: the main menu closes the window with UIMotion.close (panel_close, × and Esc alike).
func _on_close() -> void:
	closed.emit()


func focus_first() -> void:
	pass


func _rebuild_texts() -> void:
	if _title == null:
		return
	_title.text = Loc.t("MENU_CREDITS")
	for i in _texts.size():
		_texts[i].text = Loc.t(_text_keys[i])
