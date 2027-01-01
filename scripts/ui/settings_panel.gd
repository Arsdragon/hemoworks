class_name SettingsPanel
extends PanelContainer
## Reusable settings dialog (owner: agent "menu").
## Reads and writes Game.settings via Game.set_setting(key, value).
## Emits `closed` when the Close button is pressed.

signal closed

const VOL_DEFAULTS := {
	"vol_master": 0.8,
	"vol_music": 0.6,
	"vol_sfx": 0.8,
	"vol_ui": 0.7,
}

var _body: BoxContainer
var _title: Label
var _fps_btn: Button
var _fps_label: Label
var _close_key: Button
var _btn_ru: Button
var _btn_en: Button
var _switches: Dictionary = {}

var _labels: Array[Label] = []
var _label_keys: Array[String] = []
var _buttons: Array[Button] = []
var _button_keys: Array[String] = []
var _sliders: Array[HSlider] = []
var _pct_labels: Array[Label] = []


func _ready() -> void:
	theme = ArkArt.theme()
	custom_minimum_size = Vector2(1172, 0)
	_build()
	if TouchGestures.enabled():
		get_viewport().size_changed.connect(_fit_settings, CONNECT_DEFERRED)
		_fit_settings()
	Game.settings_changed.connect(_sync_toggles)
	if not Loc.language_changed.is_connected(_rebuild_texts):
		Loc.language_changed.connect(_rebuild_texts)


func _fit_settings() -> void:
	var tall := PhoneLayout.portrait(get_viewport_rect().size)
	_body.vertical = tall
	custom_minimum_size.x = 652.0 if tall else 1172.0
	_close_key.custom_minimum_size = Vector2(65, 65) if tall else Vector2(44, 44)


func _build() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)

	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 14)
	margin.add_child(page)

	# header: the shared window title and the one close key
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	page.add_child(head)
	_title = UITheme.window_title("")
	head.add_child(_title)
	_close_key = UITheme.close_key(_on_close)
	head.add_child(_close_key)

	page.add_child(_sep())
	var body := BoxContainer.new()
	_body = body
	body.add_theme_constant_override("separation", 32)
	page.add_child(body)
	var switches := VBoxContainer.new()
	switches.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	switches.add_theme_constant_override("separation", 12)
	body.add_child(switches)
	var col := VBoxContainer.new()
	col.custom_minimum_size.x = 536
	col.add_theme_constant_override("separation", 11)
	body.add_child(col)
	col.add_child(preload("res://scripts/ui/ark_preview.gd").new())

	# --- language
	var lang_row := HBoxContainer.new()
	lang_row.add_theme_constant_override("separation", 12)
	col.add_child(lang_row)
	_add_label(lang_row, "MENU_LANGUAGE", 200)
	_btn_ru = _add_lang_button(lang_row, "MENU_LANG_RU", "ru")
	_btn_en = _add_lang_button(lang_row, "MENU_LANG_EN", "en")

	col.add_child(_sep())

	# --- volumes
	_add_slider_row(col, "MENU_VOL_MASTER", "vol_master")
	_add_slider_row(col, "MENU_VOL_MUSIC", "vol_music")
	_add_slider_row(col, "MENU_VOL_SFX", "vol_sfx")
	_add_slider_row(col, "MENU_VOL_UI", "vol_ui")
	_add_check(col, "LAB_QUIET", "mute_current", "LAB_QUIET_HINT")

	# --- toggles (display), then the accessibility ones, each with a short line on what it does
	_add_check(switches, "MENU_FULLSCREEN", "fullscreen")
	_add_check(switches, "MENU_VSYNC", "vsync")
	_add_fps_row(switches)
	_add_check(switches, "MENU_HIGH_CONTRAST", "high_contrast", "UIP_DESC_HIGH_CONTRAST")
	_add_check(switches, "MENU_REDUCED_MOTION", "reduced_motion", "UIP_DESC_REDUCED_MOTION")
	_add_check(switches, "LAB_CLASSIC", "classic_sprites", "LAB_CLASSIC_HINT")
	_add_check(switches, "MENU_EDGE_SCROLL", "edge_scroll", "UIP_DESC_EDGE_SCROLL")
	_add_check(switches, "MENU_HOMEOSTASIS", "homeostasis_assist", "UIP_DESC_HOMEOSTASIS")

	_rebuild_texts()


func _add_label(parent: Control, key: String, min_w: int = 0) -> Label:
	var l := Label.new()
	l.text = Loc.t(key)
	if min_w > 0:
		l.custom_minimum_size = Vector2(min_w, 0)
	l.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	parent.add_child(l)
	_labels.append(l)
	_label_keys.append(key)
	return l


func _add_lang_button(parent: Control, key: String, code: String) -> Button:
	var b := Button.new()
	b.text = Loc.t(key)
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(150, 40)
	b.mouse_entered.connect(func() -> void: Audio.play_sfx("hover"))
	b.pressed.connect(_on_lang_pressed.bind(code))
	UITheme.animate_key(b)
	parent.add_child(b)
	_buttons.append(b)
	_button_keys.append(key)
	return b


func _add_slider_row(parent: Control, key: String, setting_key: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	_add_label(row, key, 200)

	var default: float = float(VOL_DEFAULTS.get(setting_key, 0.8))
	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.focus_mode = Control.FOCUS_ALL
	sl.custom_minimum_size = Vector2(190, 28)
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.set_value_no_signal(clampf(float(Game.settings.get(setting_key, default)), 0.0, 1.0))
	sl.value_changed.connect(_on_volume_changed.bind(setting_key, _sliders.size()))
	row.add_child(sl)
	_sliders.append(sl)

	var pct := Label.new()
	pct.text = _fmt_pct(sl.value)
	pct.custom_minimum_size = Vector2(52, 0)
	pct.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	pct.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	row.add_child(pct)
	_pct_labels.append(pct)


const FPS_CHOICES := [0, 30, 60, 120, 144]

## Frame-rate cap: cycles through FPS_CHOICES (0 = unlimited). Same row key as the toggles.
func _add_fps_row(parent: Control) -> void:
	var row := PanelContainer.new()
	# thinner top / bottom padding than a toggle row: with the key inside, it is as tall as the others
	var rb := _row_box(false)
	rb.content_margin_top = 3.0
	rb.content_margin_bottom = 3.0
	row.add_theme_stylebox_override("panel", rb)
	parent.add_child(row)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 12)
	row.add_child(h)
	_fps_label = Label.new()
	_fps_label.text = Loc.t("MENU_FPS_LIMIT")
	_fps_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fps_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_fps_label.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	h.add_child(_fps_label)
	var b := Button.new()
	b.custom_minimum_size = Vector2(190, 28)
	b.add_theme_font_size_override("font_size", 16)
	var cur := int(Game.settings.get("max_fps", 0))
	b.text = _fps_text(cur)
	b.mouse_entered.connect(func() -> void: Audio.play_sfx("hover"))
	b.pressed.connect(func() -> void:
		var v := int(Game.settings.get("max_fps", 0))
		var i := FPS_CHOICES.find(v)
		var nv: int = FPS_CHOICES[(i + 1) % FPS_CHOICES.size()]
		Game.set_setting("max_fps", nv)
		b.text = _fps_text(nv)
		Audio.play_sfx("click"))
	UITheme.animate_key(b)
	h.add_child(b)
	_fps_btn = b

## "‹ 60 ›": the arrows say that the key cycles through the choices.
static func _fps_text(v: int) -> String:
	return "‹  %s  ›" % (Loc.t("MENU_FPS_UNLIMITED") if v <= 0 else str(v))

## The row key of a toggle: chamfered dark glass, a little brighter under the mouse.
func _row_box(hover: bool) -> MonitorBox:
	if hover:
		return UITheme.kbox(Color(0.05, 0.15, 0.17, 0.98), 10, Color(UITheme.ACCENT, 0.7), 1, 8)
	return UITheme.kbox(Color(0.03, 0.07, 0.10, 0.92), 10, Color(UITheme.ACCENT, 0.22), 1, 8)

func _add_check(parent: Control, key: String, setting_key: String, desc_key: String = "") -> void:
	var b := CheckButton.new()
	b.text = Loc.t(key)
	b.toggle_mode = true
	b.custom_minimum_size = Vector2(0, 38)
	b.add_theme_stylebox_override("normal", _row_box(false))
	b.add_theme_stylebox_override("hover", _row_box(true))
	b.add_theme_stylebox_override("focus", UITheme.kbox(Color(0, 0, 0, 0), 10, Color(UITheme.ACCENT, 0.8), 2, 8))
	# on / off is shown by the switch alone: the row looks the same in both states
	b.add_theme_icon_override("checked", UITheme.switch_icon(true))
	b.add_theme_icon_override("unchecked", UITheme.switch_icon(false))
	b.add_theme_icon_override("checked_disabled", UITheme.switch_icon(true, true))
	b.add_theme_icon_override("unchecked_disabled", UITheme.switch_icon(false, true))
	b.add_theme_icon_override("checked_mirrored", UITheme.switch_icon(true))
	b.add_theme_icon_override("unchecked_mirrored", UITheme.switch_icon(false))
	b.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	b.add_theme_color_override("font_pressed_color", UITheme.TEXT)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_focus_color", UITheme.TEXT)
	b.mouse_entered.connect(func() -> void: Audio.play_sfx("hover"))
	b.set_pressed_no_signal(bool(Game.settings.get(setting_key, false)))
	b.toggled.connect(_on_check_toggled.bind(setting_key))
	_switches[setting_key] = b
	UITheme.animate_key(b, 0.5)
	# pressed / hover-pressed share the (animated) normal box, so 'on' never lights up the whole row
	var shared: StyleBox = b.get_theme_stylebox("normal")
	b.add_theme_stylebox_override("pressed", shared)
	b.add_theme_stylebox_override("hover_pressed", shared)
	_buttons.append(b)
	_button_keys.append(key)
	if desc_key == "":
		parent.add_child(b)
		return
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 1)
	parent.add_child(box)
	box.add_child(b)
	var m := MarginContainer.new()
	m.add_theme_constant_override("margin_left", 14)
	box.add_child(m)
	var d := Label.new()
	d.text = Loc.t(desc_key)
	d.add_theme_font_size_override("font_size", 14)
	d.add_theme_color_override("font_color", Color(UITheme.TEXT_DIM, 0.85))
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_child(d)
	_labels.append(d)
	_label_keys.append(desc_key)


func _on_lang_pressed(code: String) -> void:
	Audio.play_sfx("click")
	Game.set_setting("lang", code)
	_sync_lang_buttons()


func _on_volume_changed(value: float, setting_key: String, idx: int) -> void:
	Game.set_setting(setting_key, value)
	var pct: Label = _pct_labels[idx]
	pct.text = _fmt_pct(value)


func _sync_toggles() -> void:
	for setting_key in _switches:
		var toggle: CheckButton = _switches[setting_key]
		toggle.set_pressed_no_signal(bool(Game.settings.get(setting_key, false)))


func _on_check_toggled(pressed: bool, setting_key: String) -> void:
	Audio.play_sfx("click")
	Game.set_setting(setting_key, pressed)


## No sound here: the main menu closes the window with UIMotion.close (panel_close), and the pause
## menu plays its own click when it switches back to the pause page.
func _on_close() -> void:
	closed.emit()


func focus_first() -> void:
	if _btn_ru != null:
		_btn_ru.grab_focus()


func _rebuild_texts() -> void:
	if _title == null:
		return
	_title.text = Loc.t("MENU_SETTINGS")
	if _fps_label != null:
		_fps_label.text = Loc.t("MENU_FPS_LIMIT")
	if _close_key != null:
		_close_key.tooltip_text = Loc.t("UIP_CLOSE_ESC")   # the language is switched in this window
	if _fps_btn != null:
		_fps_btn.text = _fps_text(int(Game.settings.get("max_fps", 0)))
	for i in _labels.size():
		_labels[i].text = Loc.t(_label_keys[i])
	for i in _buttons.size():
		_buttons[i].text = Loc.t(_button_keys[i])
	for i in _sliders.size():
		_pct_labels[i].text = _fmt_pct(_sliders[i].value)
	_sync_lang_buttons()


func _sync_lang_buttons() -> void:
	if _btn_ru != null:
		_btn_ru.set_pressed_no_signal(Loc.lang == "ru")
	if _btn_en != null:
		_btn_en.set_pressed_no_signal(Loc.lang == "en")


func _fmt_pct(v: float) -> String:
	return "%d%%" % [int(round(v * 100.0))]


func _sep() -> Control:
	var s := HSeparator.new()
	s.add_theme_constant_override("separation", 8)
	return s
