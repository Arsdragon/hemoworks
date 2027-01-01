extends CanvasLayer
## In-game medical monitor: vitals, waves, construction, inspection and menus.

const ModelLab := preload("res://scripts/ui/model_lab.gd")
var _lab: ModelLab
var _field_models := preload("res://scripts/ui/field_models.gd").new()
const TacticalMap = preload("res://scripts/ui/tactical_map.gd")
const Widgets = preload("res://scripts/ui/hud_widgets.gd")
const SAVE_PATH := RunFiles.MANUAL
const TOAST_HOLD := 5.0
const TOAST_MAX := 5
const TOAST_W := 326.0
## Tallest the inspector grows before it scrolls: an infected organ needs its hint and "Flush" key.
const INSPECTOR_MAX_H := 452.0
const HOVER_THROTTLE := 0.08
const BANNER_HOLD := 3.0
const COUNTDOWN_CHIP_SEC := 5.0
## The minus sign of the HUD numbers. An en dash: the UI font (Bahnschrift) has no U+2212, whose
## fallback glyph is taller and pushes its line a few pixels down against its neighbours.
const MINUS := "–"
const TISSUE_KEYS := ["T_VOID", "T_TISSUE", "T_NUTRIENT", "T_NECROTIC", "T_WALL"]
const VESSEL_ITEMS := ["vessel", "artery", "valve"]
## Two banks of seven keys. Index 1 follows the organs actually unlocked in this run.
const CONTROLS_KEYS := [
	"CAMERA", "BUILD", "VESSELS", "VALVE", "PAINT", "PIPETTE", "REMOVE",
	"PAUSE", "SPEED", "ABILITIES", "EVOLUTION", "ESCAPE", "FEEDBACK", "HELP"
]
const TOOLTIP_STATS := [
	["flow", "HUD_STAT_FLOW"],
	["o2_use", "HUD_STAT_O2_USE"],
	["o2_out", "HUD_STAT_O2_OUT"],
	["glucose_use", "HUD_STAT_GLUCOSE_USE"],
	["glucose_out", "HUD_STAT_GLUCOSE_OUT"],
	["biomass_out", "HUD_STAT_BIOMASS_OUT"],
	["toxin_out", "HUD_STAT_TOXIN_OUT"],
	["toxin_filter", "HUD_STAT_TOXIN_FILTER"],
	["capacity", "HUD_STAT_CAPACITY"],
	["range", "HUD_STAT_RANGE"],
	["radius", "HUD_STAT_RANGE"],
	["damage", "HUD_STAT_DAMAGE"],
]

var sim: Sim

var tactical: TacticalMap
var touch: TouchDock
var _root: Control
var _pulse_value: Label
var _pulse_box: VBoxContainer
var _ecg
var _bpm_slider: HSlider
var _vitals := {}
var _vitals_panel: PanelContainer
var _vitals_grid: GridContainer
var _target_top := 133.0
var _banner_zoom := 1.0
var _wave_label: Label
var _call_wave_button: Button
var _pause_button: Button
var _speed_buttons := {}
var _speed_group: ButtonGroup
var _goal_panel: PanelContainer
var _goal_label: Label
var _goal_key := ""
var _build_buttons := {}
var _build_cost_labels := {}
var _build_images: Dictionary = {}
var _classic_icons: bool
var _tooltip_panel: PanelContainer
var _tooltip_content: VBoxContainer
var _tooltip_id := ""
var _inspector_content: VBoxContainer
var _inspector_panel: PanelContainer
var _pinned_organ: Organ = null
const NO_VESSEL := Vector2i(-1, -1)
var _pinned_vessel := NO_VESSEL
var _toast_box: VBoxContainer
var scope
var _wave_stack: VBoxContainer
var _wave_box: PanelContainer
var _ability_box: PanelContainer
var _ability_caption: Label
var _toasts: Array = []
var _menu_overlay: Control
var _menu_panel: PanelContainer
var _menu_content: VBoxContainer
var _menu_kind := ""
var _last_victory := false
var _ui_clock := 0.0

var _vignette
var _wave_banner: PanelContainer
var _banner_title: Label
var _banner_icons: HBoxContainer
var _banner_warning: Label
var _banner_tween
var _banner_target_y := 0.0
var _banner_age := -1.0
var _banner_wave := -1
var _countdown_chip: PanelContainer
var _countdown_label: Label
var _last_countdown_sec := -1
var _genes_reminder_wave := -1
var _controls_overlay: Control
var _controls_content: VBoxContainer
var _controls_button: Button
var _controls_open := false
var _confetti
var _hover_tweens := {}
var _last_hover_sfx := -10.0
var _beat_age := 10.0

# Active abilities (buttons, cooldown feedback and screen flashes).
var _ability_buttons := {}
var _ability_keys := {}
var _fever_vignette
var _flash: ColorRect
var _flash_tween

# Motion and polish (windows, result card, vitals).
var _menu_shade: ColorRect
var _pause_signal: Control
var _controls_panel: PanelContainer
var _controls_shade: ColorRect
var _wave_status: Label            # the ward's disease line, under the wave text
var _ecg_clock := 0.0              # real-time beat clock for the ECG trace (ignores sim speed)
var _heart_ghost := 100.0          # the "lost" segment trailing behind the heart bar, percent
var _heart_ghost_hold := 0.0
var _last_biomass := -1.0
var _last_glucose := -1.0
var _chevrons                      # Widgets.HitChevrons: off-screen attacks
var _result_animated := false      # the result card plays its show once (not on language change)
var _result_anim_active := false
var _result_finishers: Array = []  # callables that jump the card to its final state
var _result_tween: Tween
var _result_buttons: HBoxContainer
var _result_medals: VBoxContainer
var _result_medal_delay := 0.0
var _save_button: Button
var _load_button: Button
var _confirming := false
var _visible_slot := {}
var _own_manual := ""
var _heart_last := -1.0            # heart bar value last frame (detects damage for the ghost)
var _last_genes := -1
var _chevron_clock := 0.0
var _mutation_prefix := ""


## The support window (F8 / pause menu) is up: it counts as a menu for hotkeys.
func _support_open() -> bool:
	return _root != null and _root.get_node_or_null("SupportCover") != null


func _evo_open() -> bool:
	var evo = _evolution_panel()
	return evo != null and bool(evo.get("is_open"))


func setup(s: Sim) -> void:
	ArkShutdown.watch(get_tree())
	preload("res://scripts/ui/steam_bridge.gd").start()
	if OS.has_feature("android"):
		get_tree().quit_on_go_back = false
	sim = s
	var organ_layer := get_parent().get_node_or_null("OrganLayer") as OrganLayer
	if organ_layer != null:
		_field_models.attach(organ_layer)
	var current := preload("res://scripts/ui/organism_sound.gd").new()
	current.sim = sim
	add_child(current)
	_classic_icons = ArkArt.classic()
	Game.settings_changed.connect(_refresh_icons)
	s.systems["session"] = RunState.new(s)
	if Game.pending.get("load_path", "") == _manual_path() and FileAccess.file_exists(_manual_path()):
		_own_manual = FileAccess.get_sha256(_manual_path())
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	if sim.mode == "tutorial":
		_goal_panel.visible = false
		_call_wave_button.visible = false
	if not sim.ticked.is_connected(_on_tick):
		sim.ticked.connect(_on_tick)
	if not sim.beat.is_connected(_on_beat):
		sim.beat.connect(_on_beat)
	if not sim.notify.is_connected(_on_notify):
		sim.notify.connect(_on_notify)
	if not sim.game_over.is_connected(_on_game_over):
		sim.game_over.connect(_on_game_over)
	if not sim.ability_used.is_connected(_on_ability_used):
		sim.ability_used.connect(_on_ability_used)
	if not sim.organ_flushed.is_connected(_on_organ_flushed):
		sim.organ_flushed.connect(_on_organ_flushed)
	if not sim.organ_flush_ended.is_connected(_on_organ_flush_ended):
		sim.organ_flush_ended.connect(_on_organ_flush_ended)
	if not Loc.language_changed.is_connected(_rebuild_texts):
		Loc.language_changed.connect(_rebuild_texts)
	var tool = _build_tool()
	if tool != null and not tool.selection_changed.is_connected(_on_selection_changed):
		tool.selection_changed.connect(_on_selection_changed)
		tool.build_undone.connect(_update_inspector, CONNECT_DEFERRED)
		_on_selection_changed(str(tool.selected))
	_connect_waves()
	_rebuild_texts()


func _connect_waves() -> void:
	var waves = _wave_system()
	if waves == null or not waves.has_signal("wave_started"):
		return
	var callback := Callable(self, "_on_wave_started")
	if not waves.is_connected("wave_started", callback):
		waves.connect("wave_started", callback)


# ------------------------------------------------------------------ feedback widgets

func _build_vignette() -> void:
	_vignette = Widgets.Vignette.new()
	_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_vignette)
	# A second, warm vignette for fever; the danger one stays pink and independent.
	_fever_vignette = Widgets.Vignette.new()
	_fever_vignette.set_tint(Color(1.0, 0.56, 0.30, 1.0))
	_fever_vignette.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fever_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fever_vignette.set_strength(0.0)
	_root.add_child(_fever_vignette)


func _build_flash() -> void:
	_flash = ColorRect.new()
	_flash.color = Color(0.66, 1.0, 0.86, 0.32)  # pale mint
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flash.visible = false
	_root.add_child(_flash)


func _build_wave_banner() -> void:
	_wave_banner = PanelContainer.new()
	_wave_banner.anchor_left = 0.5
	_wave_banner.anchor_right = 0.5
	_wave_banner.offset_left = -240.0
	_wave_banner.offset_right = 240.0
	_wave_banner.offset_top = 132.0
	_wave_banner.offset_bottom = 196.0
	_wave_banner.pivot_offset = Vector2(240.0, 32.0)
	_wave_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var wb := UITheme.monitor_box(UITheme.ACCENT, 9)
	wb.bg_color = Color(UITheme.BG, 0.84)
	_wave_banner.add_theme_stylebox_override("panel", wb)
	_root.add_child(_wave_banner)
	_banner_target_y = _wave_banner.position.y
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wave_banner.add_child(column)
	_banner_title = _label("", 18, UITheme.ACCENT)
	_banner_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_banner_title)
	_banner_icons = HBoxContainer.new()
	_banner_icons.alignment = BoxContainer.ALIGNMENT_CENTER
	_banner_icons.add_theme_constant_override("separation", 14)
	_banner_icons.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_banner_icons)
	_banner_warning = _label("HUD_WAVE_MOTHER", 15, UITheme.BAD)
	_banner_warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_banner_warning)
	_wave_banner.visible = false


func _build_countdown_chip() -> void:
	_countdown_chip = PanelContainer.new()
	_countdown_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_countdown_chip.anchor_left = 0.5
	_countdown_chip.anchor_right = 0.5
	_countdown_chip.offset_left = -118.0
	_countdown_chip.offset_right = 118.0
	_countdown_chip.offset_top = 160.0
	_countdown_chip.offset_bottom = 204.0
	_countdown_chip.add_theme_stylebox_override("panel", UITheme.organic_box(UITheme.AMBER, 8, 16.0, 0.22, 38))
	_organic_panels.append(_countdown_chip)
	_root.add_child(_countdown_chip)
	_countdown_label = _label("", 15, UITheme.AMBER)
	_countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_countdown_chip.add_child(_countdown_label)
	_countdown_chip.visible = false


func _build_controls() -> void:
	_controls_button = Button.new()
	_controls_button.text = Loc.t("HUD_CONTROLS_BUTTON")
	_controls_button.tooltip_text = Loc.t("HUD_CONTROLS_TITLE")
	_controls_button.focus_mode = Control.FOCUS_NONE
	_controls_button.custom_minimum_size = Vector2(36.0, 36.0)
	_controls_button.anchor_left = 1.0
	_controls_button.anchor_right = 1.0
	_controls_button.offset_left = -56.0
	_controls_button.offset_right = -16.0
	_controls_button.offset_top = 12.0
	_controls_button.offset_bottom = 48.0
	_controls_button.pivot_offset = Vector2(18.0, 18.0)
	# the same chamfered instrument key as the rest of the monitor (was a plain rounded box)
	_controls_button.add_theme_stylebox_override("normal", UITheme.kbox(UITheme.BG_LIGHT, 10, Color(UITheme.ACCENT, 0.42), 1, 4))
	_controls_button.add_theme_stylebox_override("pressed", UITheme.key_box(Color(0.08, 0.32, 0.31, 1.0), UITheme.ACCENT, 2, 4, 0.0, 6.0))
	_controls_button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	LivingRim.inset(_controls_button, UITheme.ACCENT)
	_controls_button.pressed.connect(_toggle_controls)
	_bind_motion(_controls_button, false)
	_root.add_child(_controls_button)
	_controls_button.visible = touch == null

	_controls_overlay = Control.new()
	_controls_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_controls_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	var shade := ColorRect.new()
	_frost(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_controls_overlay.add_child(shade)
	_controls_shade = shade
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_STOP
	_controls_overlay.add_child(center)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.custom_minimum_size = Vector2(1256.0, 0.0)
	panel.add_theme_stylebox_override("panel", UITheme.window_box(20, UITheme.ACCENT))
	MonitorBox.animate(panel)
	center.add_child(panel)
	_controls_panel = panel
	_controls_content = VBoxContainer.new()
	_controls_content.add_theme_constant_override("separation", 7)
	panel.add_child(_controls_content)
	_fill_controls_content()
	_controls_overlay.visible = false
	_root.add_child(_controls_overlay)


func _fill_controls_content() -> void:
	if _controls_content == null:
		return
	_clear(_controls_content)
	var heading := _centered_title(Loc.t("HUD_CONTROLS_TITLE"), 30, UITheme.TEXT)
	heading.add_theme_font_override("font", ArkArt.font(760))
	_controls_content.add_child(heading)
	var codes: Array[String] = ["W A S D", _organ_hotkeys(), "V   R   C", Loc.t("ARK_CONTROL_CLICK"),
			"Shift + " + Loc.t("ARK_CONTROL_DRAG"), "Q", "X", Loc.t("ARK_CONTROL_SPACE"),
			"×1  ×2  ×3", "F   B", "E", "Esc", "F8", "F1   ?"]
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 22)
	_controls_content.add_child(columns)
	for side in 2:
		var stack := VBoxContainer.new()
		stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		stack.add_theme_constant_override("separation", 8)
		columns.add_child(stack)
		var color := ArkArt.CORAL if side == 0 else ArkArt.AQUA
		for row in 7:
			var idx: int = side * 7 + row
			var piece := PanelContainer.new()
			piece.custom_minimum_size.y = 76
			piece.add_theme_stylebox_override("panel", UITheme.card_box(Color(color, 0.33), 10, 8))
			stack.add_child(piece)
			var strip := HBoxContainer.new()
			strip.add_theme_constant_override("separation", 14)
			piece.add_child(strip)
			var keycap := _centered_title(codes[idx], 16, color)
			keycap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			keycap.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			keycap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			keycap.custom_minimum_size = Vector2(148, 40)
			keycap.add_theme_font_override("font", ArkArt.font(740))
			keycap.add_theme_stylebox_override("normal", UITheme.kbox(Color(color, 0.13), 7, Color(color, 0.68), 1, 5))
			strip.add_child(keycap)
			var text := _label(Loc.t("ARK_DO_" + CONTROLS_KEYS[idx]), 15, UITheme.TEXT)
			text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			strip.add_child(text)
	if tactical != null:
		_controls_content.add_child(_centered_title(Loc.t("SCAN_KEYS"), 16, ArkArt.AQUA))
	var close := _button(Loc.t("HUD_CONTROLS_CLOSE"), _toggle_controls, true, false)
	close.custom_minimum_size = Vector2(200.0, 40.0)
	close.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_controls_content.add_child(close)


## "1–9, 0, M — select an organ": built from the hotkeys of the organs this run can build.
func _organ_hotkeys() -> String:
	var keys: Array = []
	for id in Defs.organ_order:
		if sim != null and not sim.organ_available(str(id)):
			continue
		var k: String = str(Defs.organ(str(id)).get("hotkey", "")).to_upper()
		if k != "" and not keys.has(k):
			keys.append(k)
	if keys.is_empty():
		return "1–9"
	# compress a run of digits 1..9 into "1–9"
	var digits: Array = []
	var rest: Array = []
	for k in keys:
		if str(k).length() == 1 and str(k) >= "1" and str(k) <= "9":
			digits.append(int(str(k)))
		else:
			rest.append(str(k))
	digits.sort()
	var parts: Array = []
	if digits.size() >= 3 and int(digits[digits.size() - 1]) - int(digits[0]) == digits.size() - 1:
		parts.append("%d–%d" % [int(digits[0]), int(digits[digits.size() - 1])])
	else:
		for d in digits:
			parts.append(str(d))
	parts.append_array(rest)
	return ", ".join(PackedStringArray(parts))


## UIMotion plays panel_open / panel_close; `sound` = false when another window takes over at once
## (the pause menu folds the controls away under its own open sound).
func _toggle_controls(sound: bool = true) -> void:
	if touch != null:
		touch.open_help()
		return
	_controls_open = not _controls_open
	if _controls_open:
		_controls_overlay.visible = true
		UIMotion.open(_controls_panel, _controls_shade, sound)
	else:
		var hide_overlay := func() -> void:
			if not _controls_open and is_instance_valid(_controls_overlay):
				_controls_overlay.visible = false
		UIMotion.close(_controls_panel, _controls_shade, hide_overlay, sound)


# ------------------------------------------------------------------ construction

func _build_ui() -> void:
	_root = Control.new()
	_root.name = "HUDRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.process_mode = Node.PROCESS_MODE_ALWAYS
	_root.theme = ArkArt.theme()
	add_child(_root)

	_build_vignette()
	_chevrons = Widgets.HitChevrons.new()
	_chevrons.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(_chevrons)
	_build_flash()
	_build_vitals()
	_build_goal()
	_build_wave_banner()
	_build_countdown_chip()
	_build_wave_panel()
	_build_ability_panel()
	if TouchGestures.enabled():
		touch = TouchDock.new()
		_root.add_child(touch)
		touch.setup(self, get_parent())
	else:
		_build_palette()
	_build_inspector()
	_build_build_tooltip()
	_build_controls()
	_build_menu_overlay()
	_build_toasts()
	if sim.mode != "tutorial":
		tactical = TacticalMap.new()
		add_child(tactical)
		tactical.setup(sim, self, get_parent())
		scope = preload("res://scripts/ui/wave_scope.gd").new()
		add_child(scope)
		scope.setup(self, get_parent())
		# The boss shortcut belongs to the field, below the help and pause sheets.
		_root.move_child(scope.target, _controls_overlay.get_index())
	if touch != null:
		get_viewport().size_changed.connect(_fit_touch, CONNECT_DEFERRED)
		_menu_panel.resized.connect(_fit_pause_dialog, CONNECT_DEFERRED)
		_goal_panel.visibility_changed.connect(_fit_touch, CONNECT_DEFERRED)
		_wave_box.resized.connect(_fit_touch, CONNECT_DEFERRED)
		_fit_touch.call_deferred()


func _fit_pause_dialog() -> void:
	if is_inside_tree() and is_instance_valid(_menu_panel):
		PhoneLayout.dialog(_menu_panel.get_parent(), _menu_panel)


func _fit_touch() -> void:
	if is_inside_tree() and touch != null and not is_queued_for_deletion():
		PhoneLayout.fit_hud(self)


func _build_vitals() -> void:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# the monitor strip starts right of the status panel and runs to the help button
	panel.anchor_left = 0.0
	panel.anchor_right = 0.0
	panel.offset_left = 282.0
	panel.offset_right = 1490.0
	panel.offset_top = 10.0
	panel.offset_bottom = 121.0
	panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_root.add_child(panel)

	_vitals_panel = panel
	var row := GridContainer.new()
	_vitals_grid = row
	row.columns = 6
	row.add_theme_constant_override("h_separation", 8)
	row.add_theme_constant_override("v_separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)

	# the heart's own channel: big rate, neon ECG, the pace slider
	var pulse_panel := PanelContainer.new()
	pulse_panel.add_theme_stylebox_override("panel", UITheme.monitor_box(UITheme.PINK, 8))
	pulse_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_child(pulse_panel)
	_organic_panels.append(pulse_panel)
	_pulse_box = VBoxContainer.new()
	_pulse_box.custom_minimum_size.x = 258.0
	_pulse_box.add_theme_constant_override("separation", 0)
	_pulse_box.mouse_filter = Control.MOUSE_FILTER_STOP
	pulse_panel.add_child(_pulse_box)
	var pulse_title := _label("HUD_PULSE", 13, UITheme.PINK)
	pulse_title.add_theme_font_override("font", ArkArt.font(630))
	_pulse_box.add_child(pulse_title)
	var pulse_row := HBoxContainer.new()
	pulse_row.add_theme_constant_override("separation", 8)
	pulse_row.mouse_filter = Control.MOUSE_FILTER_STOP
	_pulse_box.add_child(pulse_row)
	pulse_row.add_child(ArkArt.glyph("heart", 33))
	_pulse_value = _label("80", 33, UITheme.PINK)
	_pulse_value.custom_minimum_size.x = 62.0
	_pulse_value.add_theme_font_override("font", ArkArt.font(760))
	pulse_row.add_child(_pulse_value)
	_ecg = Widgets.ECG.new()
	_ecg.tint = UITheme.PINK
	_ecg.initial_bpm = sim.heart_bpm
	_ecg.custom_minimum_size = Vector2(112.0, 38.0)
	_ecg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_ecg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pulse_row.add_child(_ecg)
	# the pace control on its own labelled row (it used to sit glued to the end of the trace)
	var pace_row := HBoxContainer.new()
	pace_row.add_theme_constant_override("separation", 5)
	pace_row.mouse_filter = Control.MOUSE_FILTER_STOP
	_pulse_box.add_child(pace_row)
	_pace_label = _label("HUDP_PACE", 10, Color(UITheme.PINK, 0.85))
	_pace_label.custom_minimum_size.x = 38.0
	pace_row.add_child(_pace_label)
	pace_row.add_child(_label(str(int(Sim.BPM_MIN)), 9, UITheme.TEXT_DIM))
	_bpm_slider = HSlider.new()
	_bpm_slider.min_value = Sim.BPM_MIN
	_bpm_slider.max_value = Sim.BPM_MAX
	_bpm_slider.step = 1.0
	_bpm_slider.value = sim.heart_bpm
	_bpm_slider.custom_minimum_size = Vector2(90.0, 16.0)
	_bpm_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_bpm_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bpm_slider.focus_mode = Control.FOCUS_NONE
	_bpm_slider.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_style_pace_slider(_bpm_slider)
	_bpm_slider.value_changed.connect(_on_bpm_changed)
	pace_row.add_child(_bpm_slider)
	pace_row.add_child(_label(str(int(Sim.BPM_MAX)), 9, UITheme.TEXT_DIM))
	# the heart's own health, right under its trace
	var hp_row := HBoxContainer.new()
	hp_row.add_theme_constant_override("separation", 8)
	hp_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pulse_box.add_child(hp_row)
	_hp_title = _label("HUD_HEART_HP", 10, Color(UITheme.PINK, 0.9))
	_hp_title.custom_minimum_size.x = 38.0
	hp_row.add_child(_hp_title)
	_heart_bar = ProgressBar.new()
	_heart_bar.show_percentage = false
	_heart_bar.custom_minimum_size = Vector2(96.0, 9.0)
	_heart_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_heart_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_heart_bar.add_theme_stylebox_override("background", UITheme.box(Color(1, 1, 1, 0.07), 4, Color(0, 0, 0, 0), 0, 0))
	_heart_bar.add_theme_stylebox_override("fill", UITheme.box(UITheme.PINK, 4, Color(0, 0, 0, 0), 0, 0))
	_heart_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_heart_bar.draw.connect(_draw_heart_ghost)
	hp_row.add_child(_heart_bar)
	_heart_hp_label = _label("", 10, UITheme.TEXT_DIM)
	hp_row.add_child(_heart_hp_label)

	# wide enough for "выброс 140 · нужно 120" (the sub-line clips instead of wrapping)
	_make_vital(row, "perfusion", "HUD_PERFUSION", "rbc", Color(0.42, 1.0, 0.70), 174.0, "%d%%")
	_make_vital(row, "oxygen", "HUD_OXYGEN", "oxygen", UITheme.O2, 174.0, "%d%%")
	_make_vital(row, "toxins", "HUD_TOXINS", "toxin", UITheme.TOXIN, 126.0, "%d%%")
	_make_vital(row, "glucose", "HUD_GLUCOSE", "glucose", UITheme.GLUCOSE, 178.0, "%d / " + str(int(Sim.GLUCOSE_CAP)))
	_make_vital(row, "biomass", "HUD_BIOMASS", "biomass", UITheme.BIOMASS, 150.0, "%d")


## The pace slider in the heart's own colour: a thin pink track and a round pink knob.
func _style_pace_slider(s: HSlider) -> void:
	var track := UITheme.box(Color(1, 1, 1, 0.08), 3, Color(UITheme.PINK, 0.22), 1, 0)
	track.content_margin_top = 2.0
	track.content_margin_bottom = 2.0
	var fill := UITheme.box(Color(UITheme.PINK, 0.75), 3, Color(0, 0, 0, 0), 0, 0)
	fill.content_margin_top = 2.0
	fill.content_margin_bottom = 2.0
	var fill_hi := UITheme.box(UITheme.PINK, 3, Color(0, 0, 0, 0), 0, 0)
	fill_hi.content_margin_top = 2.0
	fill_hi.content_margin_bottom = 2.0
	s.add_theme_stylebox_override("slider", track)
	s.add_theme_stylebox_override("grabber_area", fill)
	s.add_theme_stylebox_override("grabber_area_highlight", fill_hi)
	s.add_theme_icon_override("grabber", _knob_texture(UITheme.PINK))
	s.add_theme_icon_override("grabber_highlight", _knob_texture(UITheme.PINK.lightened(0.35)))


static var _knobs := {}

static func _knob_texture(col: Color) -> Texture2D:
	var key: String = col.to_html()
	if _knobs.has(key):
		return _knobs[key]
	var n := 14
	var img := Image.create_empty(n, n, false, Image.FORMAT_RGBA8)
	var c := Vector2(n * 0.5 - 0.5, n * 0.5 - 0.5)
	for y in n:
		for x in n:
			var d: float = Vector2(x, y).distance_to(c)
			var a: float = clampf(6.2 - d, 0.0, 1.0)
			var px: Color = col.lerp(Color.WHITE, 0.55) if d < 2.6 else col
			img.set_pixel(x, y, Color(px, a))
	var tex := ImageTexture.create_from_image(img)
	_knobs[key] = tex
	return tex


func _make_vital(parent: Container, id: String, key: String, glyph: String, color: Color, width: float, fmt: String = "%d") -> void:
	var panel := PanelContainer.new()
	var box_style := UITheme.monitor_box(color, 8)
	_organic_panels.append(panel)
	panel.add_theme_stylebox_override("panel", box_style)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	parent.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size.x = width
	box.add_theme_constant_override("separation", 0)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 4)
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(head)
	head.add_child(ArkArt.glyph(glyph, 25))
	var title := _label(key, 13, color)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_override("font", ArkArt.font(630))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	# the number sits in a plain holder so it can pop (a VBox would reset its scale)
	var value := _label("—", 27, color)
	value.add_theme_font_override("font", ArkArt.font(730))
	var holder := Control.new()
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.custom_minimum_size = Vector2(0.0, value.get_combined_minimum_size().y)
	holder.add_child(value)
	holder.resized.connect(func() -> void:
		if is_instance_valid(value):
			value.size = holder.size)
	box.add_child(holder)
	var spark = Widgets.Sparkline.new()
	spark.color = color
	spark.custom_minimum_size = Vector2(width, 15.0)
	box.add_child(spark)
	var sub := _label("", 11, UITheme.TEXT_DIM)
	sub.clip_text = true
	box.add_child(sub)
	_vitals[id] = {
		"box": panel,
		"style": box_style,
		"key": key,
		"title": title,
		"value": value,
		"sub": sub,
		"spark": spark,
		"color": color,
		"bad": false,
		"fmt": fmt,
		"target": 0.0,
		"shown": -1.0,
		"text_n": -999999,
	}


func _build_goal() -> void:
	_goal_panel = PanelContainer.new()
	_goal_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_goal_panel.anchor_left = 0.5
	_goal_panel.anchor_right = 0.5
	_goal_panel.offset_left = -385.0
	_goal_panel.offset_right = 385.0
	_goal_panel.offset_top = 126.0
	_goal_panel.offset_bottom = 159.0
	_goal_panel.add_theme_stylebox_override("panel", UITheme.organic_box(UITheme.ACCENT, 5, 14.0, 0.0, 23))
	_organic_panels.append(_goal_panel)
	_root.add_child(_goal_panel)
	_goal_label = _label("", 14, UITheme.TEXT)
	_goal_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_goal_panel.add_child(_goal_label)
	_goal_panel.visible = false


func _build_wave_panel() -> void:
	# A single layout pass keeps the controls clear of the changing condition
	# text, including the very first tick and language changes.
	_wave_stack = VBoxContainer.new()
	_wave_stack.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wave_stack.position = Vector2(14, 10)
	_wave_stack.size = Vector2(256, 0)
	_wave_stack.add_theme_constant_override("separation", 10)
	_root.add_child(_wave_stack)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.custom_minimum_size.x = 256.0
	panel.add_theme_stylebox_override("panel", UITheme.monitor_box(UITheme.ACCENT, 10))
	_wave_stack.add_child(panel)
	_wave_box = panel
	_organic_panels.append(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 7)
	panel.add_child(column)
	_wave_label = _label("", 14, UITheme.TEXT)
	_wave_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_wave_label)
	# the ward's disease line gets its own small warning label instead of wrapping into the timer
	_wave_status = _label("", 11, UITheme.WARN)
	_wave_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_wave_status.visible = false
	column.add_child(_wave_status)
	_call_wave_button = _button("HUD_CALL_NOW", _call_next_wave, false, false)
	_call_wave_button.custom_minimum_size.y = 32.0
	LivingRim.inset(_call_wave_button, UITheme.ACCENT)
	column.add_child(_call_wave_button)
	var speed_row := HBoxContainer.new()
	speed_row.add_theme_constant_override("separation", 5)
	column.add_child(speed_row)
	_pause_button = _button("HUD_PAUSE", _toggle_pause, false, false)
	LivingRim.inset(_pause_button, UITheme.ACCENT)
	_pause_button.add_theme_font_size_override("font_size", 14)
	_pause_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if TouchGestures.enabled():
		_pause_button.custom_minimum_size.y = 56
		_call_wave_button.custom_minimum_size.y = 56
	speed_row.add_child(_pause_button)
	_speed_group = ButtonGroup.new()
	for speed in [1, 2, 3]:
		var button := _button("HUD_SPEED_" + str(speed), Callable(), false, false)
		button.toggle_mode = true
		button.button_group = _speed_group
		button.custom_minimum_size.x = 46.0 if TouchGestures.enabled() else 39.0
		LivingRim.inset(button, UITheme.ACCENT)
		button.add_theme_font_size_override("font_size", 15)
		button.pressed.connect(_on_speed_pressed.bind(float(speed)))
		speed_row.add_child(button)
		_speed_buttons[speed] = button


func _build_ability_panel() -> void:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.custom_minimum_size = Vector2(256.0, 104.0)
	panel.add_theme_stylebox_override("panel", UITheme.organic_box(UITheme.PINK, 10, 26.0, 0.0, 3))
	_organic_panels.append(panel)
	_wave_stack.add_child(panel)
	_ability_box = panel
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	panel.add_child(column)
	_ability_caption = _label("HUD_ABILITIES", 13, Color("#f9dbea"))
	column.add_child(_ability_caption)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	column.add_child(row)
	for raw_id in Defs.ability_order:
		var id := str(raw_id)
		var definition: Dictionary = Defs.abilities.get(id, {})
		if definition.is_empty():
			continue
		var button = Widgets.AbilityButton.new()
		button.custom_minimum_size = Vector2(66.0, 66.0)
		button.id = id
		button.glyph = id
		button.tint = Defs.color(definition, "color", UITheme.ACCENT)
		button.hotkey = str(definition.get("hotkey", "")).to_upper()
		button.cd_max = maxf(0.01, Defs.num(definition, "cooldown", 1.0))
		button.active_max = maxf(0.01, Defs.num(definition, "duration", 0.0))
		button.pressed.connect(_on_ability_pressed.bind(id))
		button.mouse_entered.connect(_on_ability_hover)
		row.add_child(button)
		_ability_buttons[id] = button
		var key: String = str(button.hotkey)
		if key != "":
			_ability_keys[key] = id
	_update_ability_texts()


func _update_ability_texts() -> void:
	for id in _ability_buttons:
		var button = _ability_buttons[id]
		var definition: Dictionary = Defs.abilities.get(str(id), {})
		if definition.is_empty():
			continue
		var tooltip: String = Loc.field(definition, "name") + "\n" \
			+ Loc.field(definition, "desc") + "\n" \
			+ Loc.t("HUD_ABILITY_CD", [int(round(Defs.num(definition, "cooldown")))]) + "\n" \
			+ Loc.t("HUD_ABILITY_COST", [int(round(Defs.num(definition, "glucose_cost")))])
		button.tooltip_text = tooltip


func _build_palette() -> void:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -500.0
	panel.offset_right = 500.0
	panel.offset_top = -108.0
	panel.offset_bottom = -14.0
	panel.add_theme_stylebox_override("panel", UITheme.organic_box(UITheme.PINK, 10, 30.0, 0.0, 11))
	_organic_panels.append(panel)
	_root.add_child(panel)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(row)
	var items: Array = VESSEL_ITEMS.duplicate()
	for id in Defs.organ_order:
		if sim == null or sim.organ_available(str(id)):
			items.append(str(id))
	items.append("remove")
	# keep the bar within ~1000 px: buttons get narrower once Genome unlocks add organs
	var bw: float = clampf(floor(1000.0 / float(items.size())) - 6.0, 52.0, 70.0)
	panel.offset_left = -(bw + 6.0) * float(items.size()) * 0.5 - 10.0
	panel.offset_right = -panel.offset_left
	for item in items:
		var id := str(item)
		var button := _make_build_button(id, bw)
		row.add_child(button)
		_build_buttons[id] = button


func _make_build_button(id: String, width: float = 70.0) -> Button:
	var button := _plain_button("", _on_build_button_pressed.bind(id))
	button.custom_minimum_size = Vector2(width, 71.0)
	_organic_panels.append(button)
	var seed_v: int = id.hash() % 97
	var cell_n := UITheme.organic_box(Color(1.0, 0.62, 0.72), 3, 16.0, 0.0, seed_v)
	cell_n.body = Color(0.16, 0.05, 0.12, 0.82)
	var cell_h := UITheme.organic_box(Color(1.0, 0.75, 0.82), 3, 16.0, 1.0, seed_v)
	cell_h.body = Color(0.24, 0.08, 0.17, 0.9)
	button.add_theme_stylebox_override("normal", cell_n)
	button.add_theme_stylebox_override("hover", cell_h)
	button.add_theme_stylebox_override("pressed", cell_h)
	button.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	button.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var definition: Dictionary = _definition_for(id)
	var color := UITheme.BAD if id == "remove" else Defs.color(definition, "color", _fallback_item_color(id))
	var hotkey := "X" if id == "remove" else str(definition.get("hotkey", ""))
	if id == "artery":
		hotkey = "R"

	var margin := MarginContainer.new()
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		margin.add_theme_constant_override(side, 3)
	button.add_child(margin)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_theme_constant_override("separation", 0)
	margin.add_child(column)
	# hotkey: a small corner badge over the icon instead of a whole row
	var key_label := _label(hotkey, 11, UITheme.TEXT_DIM)
	key_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	key_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	key_label.add_theme_font_override("font", ArkArt.font(700))
	var key_box := UITheme.box(Color(0.07, 0.04, 0.12, 0.88), 6, Color(1, 1, 1, 0.10), 1, 0)
	key_box.content_margin_left = 4.0
	key_box.content_margin_right = 4.0
	key_label.add_theme_stylebox_override("normal", key_box)
	key_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	key_label.offset_left = -21.0
	key_label.offset_right = -3.0
	key_label.offset_top = 3.0
	key_label.offset_bottom = 19.0
	button.add_child(key_label)
	key_label.visible = touch == null
	var glyph = Widgets.Glyph.new()
	glyph.kind = id
	glyph.tile = true
	glyph.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	glyph.glow = Color(color, 0.9)
	glyph.tint = Color.WHITE if id != "remove" else color
	glyph.custom_minimum_size = Vector2(minf(50.0, width - 10.0), 48.0)
	glyph.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	glyph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if id != "remove":
		glyph.tint = color
		var sprite_id := str(definition.get("sprite", id))
		glyph.icon_texture = ArkArt.field_icon(sprite_id)
		_build_images[sprite_id] = glyph
		if glyph.icon_texture != null:
			glyph.tint = Color.from_string(str(definition.get("tint", "#ffffff")), Color.WHITE)
	column.add_child(glyph)
	var cost_label := _label("", 12, UITheme.TEXT)
	cost_label.add_theme_font_override("font", ArkArt.font(610))
	cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cost_label.custom_minimum_size.y = 15.0
	column.add_child(cost_label)
	_build_cost_labels[id] = cost_label
	button.mouse_entered.connect(_on_build_hover_enter.bind(button, id))
	button.mouse_exited.connect(_on_build_hover_exit.bind(button))
	return button


func _refresh_icons() -> void:
	if _classic_icons == ArkArt.classic():
		return
	_classic_icons = ArkArt.classic()
	for id: String in _build_images:
		var glyph = _build_images[id]
		if is_instance_valid(glyph):
			glyph.icon_texture = ArkArt.field_icon(id)
			glyph.queue_redraw()
	if is_instance_valid(touch):
		touch.refresh_icons()
	if is_instance_valid(_inspector_content):
		_update_inspector()


func _on_build_hover_enter(button: Button, id: String) -> void:
	if touch != null:
		return
	_hover_sfx()
	_tween_build_scale(button, 1.06)
	_show_build_tooltip(id)


func _on_build_hover_exit(button: Button) -> void:
	_tween_build_scale(button, 1.0)
	_hide_build_tooltip(_tooltip_id)


func _tween_build_scale(button: Button, target: float) -> void:
	if not is_instance_valid(button):
		return
	var key: int = button.get_instance_id()
	var previous = _hover_tweens.get(key)
	if previous != null and previous is Tween and (previous as Tween).is_valid():
		(previous as Tween).kill()
	button.pivot_offset = Vector2(button.custom_minimum_size.x * 0.5, button.custom_minimum_size.y * 0.5)
	var wanted := Vector2.ONE * target
	if bool(Game.settings.get("reduced_motion", false)):
		button.scale = wanted
		return
	var tween := create_tween()
	tween.tween_property(button, "scale", wanted, 0.12) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_hover_tweens[key] = tween


func _build_build_tooltip() -> void:
	_tooltip_panel = PanelContainer.new()
	_tooltip_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_tooltip_panel.anchor_left = 0.5
	_tooltip_panel.anchor_right = 0.5
	_tooltip_panel.anchor_top = 1.0
	_tooltip_panel.anchor_bottom = 1.0
	_tooltip_panel.offset_left = -335.0
	_tooltip_panel.offset_right = 335.0
	_tooltip_panel.offset_top = -430.0
	_tooltip_panel.offset_bottom = -118.0
	_tooltip_panel.add_theme_stylebox_override("panel", UITheme.sbox(UITheme.BG_LIGHT, 12, Color(UITheme.ACCENT, 0.6), 1, 12))
	_root.add_child(_tooltip_panel)
	_tooltip_content = VBoxContainer.new()
	_tooltip_content.add_theme_constant_override("separation", 7)
	_tooltip_panel.add_child(_tooltip_content)
	_tooltip_panel.visible = false


func _build_inspector() -> void:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -332.0
	panel.offset_right = -16.0
	panel.offset_bottom = -118.0
	panel.offset_top = -118.0 - 200.0
	panel.add_theme_stylebox_override("panel", UITheme.monitor_box(UITheme.ACCENT, 12))
	_root.add_child(panel)
	_inspector_panel = panel
	_organic_panels.append(panel)
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	panel.add_child(scroll)
	_inspector_content = VBoxContainer.new()
	_inspector_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inspector_content.add_theme_constant_override("separation", 8)
	scroll.add_child(_inspector_content)
	_inspector_content.minimum_size_changed.connect(_fit_inspector, CONNECT_DEFERRED)


func _frost(shade: ColorRect) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://shaders/ark_glass.gdshader")
	shade.material = mat


func _build_menu_overlay() -> void:
	_menu_overlay = Control.new()
	_menu_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_menu_overlay)
	var shade := ColorRect.new()
	_frost(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	_menu_overlay.add_child(shade)
	_menu_shade = shade
	_pause_signal = Widgets.PauseSignal.new()
	_pause_signal.hide()
	shade.add_child(_pause_signal)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_STOP
	_menu_overlay.add_child(center)
	_menu_panel = PanelContainer.new()
	_menu_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_menu_panel.custom_minimum_size = Vector2(440.0, 0.0)
	_menu_panel.add_theme_stylebox_override("panel", UITheme.window_box(22, UITheme.ACCENT))
	MonitorBox.animate(_menu_panel)
	_menu_panel.gui_input.connect(_on_menu_panel_input)
	center.add_child(_menu_panel)
	_menu_content = VBoxContainer.new()
	_menu_content.add_theme_constant_override("separation", 10)
	_menu_panel.add_child(_menu_content)
	_menu_overlay.visible = false


func _build_toasts() -> void:
	_toast_box = VBoxContainer.new()
	_toast_box.anchor_left = 1.0
	_toast_box.anchor_right = 1.0
	_toast_box.offset_left = -342.0
	_toast_box.offset_right = -16.0
	_toast_box.offset_top = 132.0
	_toast_box.offset_bottom = 442.0
	_toast_box.alignment = BoxContainer.ALIGNMENT_BEGIN
	_toast_box.add_theme_constant_override("separation", 7)
	_toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_toast_box)


# ------------------------------------------------------------------ tick / language

var _hud_tick := 0

func _on_tick() -> void:
	if sim == null or sim.grid == null:
		return
	# numbers refresh 5x per second: plenty for the eye, half the UI cost
	_hud_tick += 1
	if _hud_tick % 2 == 1:
		return
	_update_vitals()
	_update_wave_panel()
	_update_build_costs()
	_update_goal()
	_update_inspector()
	_check_genes_reminder()


func _rebuild_texts() -> void:
	if _root == null or sim == null:
		return
	if touch != null:
		_fit_touch.call_deferred()
	for id in _vitals:
		var entry: Dictionary = _vitals[id]
		var title: Label = entry["title"]
		title.text = Loc.t(str(entry["key"]))
	for child in _pulse_box.get_children():
		if child is Label:
			(child as Label).text = Loc.t("HUD_PULSE")
	if _ability_caption != null:
		_ability_caption.text = Loc.t("HUD_ABILITIES")
	if _pace_label != null:
		_pace_label.text = Loc.t("HUDP_PACE")
	if _hp_title != null:
		_hp_title.text = Loc.t("HUD_HEART_HP")
	_mutation_prefix = ""
	_update_vitals()
	_update_wave_panel()
	_call_wave_button.text = Loc.t("HUD_CALL_NOW")
	_pause_button.text = Loc.t("HUD_RESUME") if sim.paused else Loc.t("HUD_PAUSE")
	_update_build_costs()
	_update_ability_texts()
	_update_goal()
	_update_inspector()
	if _banner_wave > 0:
		_fill_wave_banner(_banner_wave)
	_fill_controls_content()
	if _controls_button != null:
		_controls_button.tooltip_text = Loc.t("HUD_CONTROLS_TITLE")
	if _tooltip_panel.visible and _tooltip_id != "":
		_show_build_tooltip(_tooltip_id)
	match _menu_kind:
		"pause":
			_show_pause_content()
		"settings":
			_show_settings_content()
		"gameover":
			_show_gameover_content()


func _update_vitals() -> void:
	_pulse_value.text = str(int(round(sim.heart_bpm)))
	if _heart_bar != null and sim.heart != null:
		var hr: float = sim.heart.hp / maxf(sim.heart.max_hp, 1.0)
		_heart_bar.value = hr * 100.0
		_heart_hp_label.text = "%d / %d" % [int(ceil(sim.heart.hp)), int(sim.heart.max_hp)]
		var fill: Color = UITheme.PINK if hr > 0.5 else (UITheme.WARN if hr > 0.25 else UITheme.BAD)
		(_heart_bar.get_theme_stylebox("fill") as StyleBoxFlat).bg_color = fill
	_bpm_slider.set_value_no_signal(sim.heart_bpm)
	var pulse_tip := Loc.t("HUD_PULSE_TIP")
	_pulse_box.tooltip_text = pulse_tip
	_bpm_slider.tooltip_text = pulse_tip

	var perfusion: float = sim.network.global_perfusion
	var heart_output: float = sim.network.heart_output
	var total_demand: float = sim.network.total_demand
	# sub-lines say what the two numbers are, as whole numbers; nothing at all while both are 0
	var perf_sub := ""
	if heart_output > 0.5 or total_demand > 0.5:
		perf_sub = Loc.t("HUDP_SUB_PERFUSION", [int(round(heart_output)), int(round(total_demand))])
	_set_vital("perfusion", perfusion * 100.0, perf_sub, _level_low(perfusion, 0.9, 0.7))
	_set_vital_tooltip("perfusion", Loc.t("HUD_PERFUSION_TIP") + "\n" +
		Loc.t("HUD_PERFUSION_DETAIL", [_num(heart_output), _num(total_demand)]))

	var o2_sub := ""
	if sim.o2_supply > 0.5 or sim.o2_demand > 0.5:
		o2_sub = Loc.t("HUDP_SUB_OXYGEN", [int(round(sim.o2_supply)), int(round(sim.o2_demand))])
	_set_vital("oxygen", sim.oxygen * 100.0, o2_sub, _level_low(sim.oxygen, 0.8, 0.5))
	_set_vital_tooltip("oxygen", Loc.t("HUD_OXYGEN_TIP") + "\n" +
		Loc.t("HUD_OXYGEN_DETAIL", [_num(sim.o2_supply), _num(sim.o2_demand)]))

	# clean blood with the liver idling: no "−0.7/с" under a 0% (nothing is being cleared)
	var tox_sub: String = "" if sim.toxins < 0.5 and sim.toxin_rate < 0.05 else Loc.t("HUD_NET_RATE", [_signed(sim.toxin_rate)])
	_set_vital("toxins", sim.toxins, tox_sub, _level_high(sim.toxins, 40.0, 70.0))
	_set_vital_tooltip("toxins", Loc.t("HUD_TOXINS_TIP") + "\n" +
		Loc.t("HUD_NET_RATE", [_signed(sim.toxin_rate)]))

	var net_glucose: float = sim.glucose_income - sim.glucose_upkeep
	var glu_sub := ""
	if sim.glucose_income > 0.05 or sim.glucose_upkeep > 0.05:
		glu_sub = Loc.t("HUDP_SUB_GLUCOSE", [_signed(net_glucose)])
	_set_vital("glucose", sim.glucose, glu_sub, 2 if sim.glucose < 30.0 else 0)
	_set_vital_tooltip("glucose", Loc.t("HUD_GLUCOSE_TIP") + "\n" +
		Loc.t("HUD_GLUCOSE_DETAIL", [_signed(sim.glucose_income), _num(sim.glucose_upkeep)]))

	var bio_sub: String = "" if absf(sim.biomass_income) < 0.05 else Loc.t("HUD_BIOMASS_RATE", [_signed(sim.biomass_income)])
	_set_vital("biomass", floorf(sim.biomass), bio_sub, 0)
	_vital_change_feedback("biomass", sim.biomass, _last_biomass)
	_vital_change_feedback("glucose", sim.glucose, _last_glucose)
	_last_biomass = sim.biomass
	_last_glucose = sim.glucose
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _trend_ms >= 1000 and not sim.paused:
		_trend_ms = now_ms
		_push_trend("perfusion", perfusion * 100.0, 10.0)
		_push_trend("oxygen", sim.oxygen * 100.0, 10.0)
		_push_trend("toxins", sim.toxins, 10.0)
		_push_trend("glucose", sim.glucose, 30.0)
		_push_trend("biomass", sim.biomass, 50.0)
	_set_vital_tooltip("biomass", Loc.t("HUD_BIOMASS_TIP") + "\n" +
		Loc.t("HUD_BIOMASS_RATE", [_signed(sim.biomass_income)]))


var _trend_ms := 0
var _heart_bar: ProgressBar
var _heart_hp_label: Label

func _push_trend(id: String, v: float, span: float) -> void:
	if not _vitals.has(id):
		return
	var spark = _vitals[id].get("spark")
	if spark != null:
		spark.min_span = span
		spark.push(v)


## Sets a vital's target number (the label glides to it in _update_vital_numbers) and its sub-line.
func _set_vital(id: String, target: float, sub: String, level: int) -> void:
	if not _vitals.has(id):
		return
	var entry: Dictionary = _vitals[id]
	var value_label: Label = entry["value"]
	var sub_label: Label = entry["sub"]
	entry["target"] = maxf(0.0, target)
	if sub_label.text != sub:
		sub_label.text = sub
	var color: Color = entry["color"]
	if level == 1:
		color = UITheme.WARN
	elif level == 2:
		color = UITheme.BAD
	value_label.add_theme_color_override("font_color", color)
	entry["bad"] = level == 2
	if level != 2:
		value_label.modulate.a = 1.0


## Spending shows where it went: a "−80" rises from the number and the tile's halo flashes.
## A big gain (≥ 10) makes the number pop.
func _vital_change_feedback(id: String, now_v: float, last_v: float) -> void:
	if last_v < 0.0 or not _vitals.has(id) or sim == null or sim.ended:
		return
	var entry: Dictionary = _vitals[id]
	var drop: float = last_v - now_v
	var value_label: Label = entry["value"]
	var color: Color = entry["color"]
	if drop >= 5.0:
		if not UIMotion.reduced():
			var at: Vector2 = value_label.global_position - _root.global_position + Vector2(46.0, -2.0)
			UIMotion.float_label(_root, at, MINUS + str(int(round(drop))), color, 15)
		var panel: Control = entry["box"]
		var box: MonitorBox = entry.get("style")
		if box != null:
			var set_halo := func(v: float) -> void:
				if is_instance_valid(panel):
					box.halo = v
					panel.queue_redraw()
			var tw := panel.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			tw.tween_method(set_halo, 0.35, 1.0, 0.12).set_trans(Tween.TRANS_SINE)
			tw.tween_method(set_halo, 1.0, 0.35, 0.23).set_trans(Tween.TRANS_SINE)
	elif -drop >= 10.0 and id == "biomass" and not UIMotion.reduced():
		value_label.pivot_offset = Vector2(0.0, value_label.size.y * 0.5)
		var tp := value_label.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		tp.tween_property(value_label, "scale", Vector2.ONE * 1.15, 0.07).set_trans(Tween.TRANS_SINE)
		tp.tween_property(value_label, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _set_vital_tooltip(id: String, text: String) -> void:
	if not _vitals.has(id):
		return
	var entry: Dictionary = _vitals[id]
	var box: Control = entry["box"]
	box.tooltip_text = text


func _update_wave_panel() -> void:
	var waves = _wave_system()
	var has_wave: bool = waves != null and "wave" in waves
	var has_total: bool = waves != null and "total_waves" in waves
	var has_time: bool = waves != null and "time_to_next" in waves
	var wave: int = int(waves.wave) if has_wave else 0
	var total: int = int(waves.total_waves) if has_total else 0
	var remaining: float = maxf(0.0, float(waves.time_to_next)) if has_time else 0.0
	if scope != null:
		scope.refresh()
	var show_call: bool = waves != null and waves.has_method("call_next_wave")
	var lines: Array = []
	if sim.mode == "tutorial":
		lines.append(Loc.t("HUD_TUTORIAL_MODE"))
		show_call = false
	elif sim.mode == "sandbox":
		# no timer in the petri dish: waves come only when you call them
		var board := PracticeBoards.index(sim)
		lines.append(PracticeBoards.title(board) if board > 0 else Loc.t("MENU_SANDBOX"))
		if wave > 0:
			lines.append(Loc.t("HUD_WAVE_BANNER_ENDLESS", [wave]))
	elif waves != null:
		if sim.level_id != "":
			lines.append(Loc.field(sim.level, "name"))
		var last_wave: bool = sim.mode == "campaign" and total > 0 and wave >= total
		if sim.mode == "endless":
			# endless has no total: "Wave 5", plus the record to beat
			if wave > 0:
				lines.append(Loc.t("HUD_WAVE_BANNER_ENDLESS", [wave]))
			var best: int = int(Game.settings.get("best_endless_wave", 0))
			if best > 0:
				lines.append(Loc.t("HUDP_WAVE_RECORD", [maxi(best, wave)]))
		elif wave <= 0:
			if total > 0:
				lines.append(Loc.t("HUDP_WAVES_AHEAD", [total]))
		else:
			lines.append(Loc.t("HUD_WAVE_NUMBER", [wave, total]))
		if last_wave:
			# the final wave has no timer and nothing to call: count down the enemies instead
			var w = _world()
			var left: int = 0
			if w != null and w.get("enemies") != null and w.enemies.has_method("count"):
				left = int(w.enemies.count())
			lines.append(Loc.t("HUDP_WAVE_LAST", [left]))
			var queued: int = waves.scheduled_count()
			if queued > 0:
				lines.append(Loc.t("SCOPE_QUEUED", [queued]))
			show_call = false
		elif has_time and remaining > 0.0 and scope == null:
			var clock := _format_clock(remaining, true)
			lines.append(Loc.t("HUDP_FIRST_WAVE_IN", [clock]) if wave <= 0 else Loc.t("HUD_WAVE_NEXT", [clock]))
	var text: String = "\n".join(PackedStringArray(lines))
	_wave_label.visible = text != ""
	if _wave_label.text != text:
		_wave_label.text = text
	var status := ""
	if sim.level_id != "" and sim.condition != null and sim.mode != "tutorial":
		status = str(sim.condition.status_line())
	if _wave_status.text != status:
		_wave_status.text = status
		_wave_status.visible = status != ""
	if _call_wave_button.visible != show_call:
		_call_wave_button.visible = show_call
	_call_wave_button.disabled = sim.ended
	_pause_button.text = Loc.t("HUD_RESUME") if sim.paused else Loc.t("HUD_PAUSE")
	for speed in _speed_buttons:
		var button: Button = _speed_buttons[speed]
		button.set_pressed_no_signal(is_equal_approx(sim.speed, float(speed)))
	_update_countdown_chip(has_time, waves)


## The centre chip takes over the countdown for the last few seconds (the panel line hides then).
func _countdown_active(has_time: bool, remaining: float) -> bool:
	return has_time and sim != null and not sim.ended and (scope == null or not scope.target.visible) and sim.mode not in ["sandbox", "tutorial"] \
		and remaining > 0.0 and remaining <= COUNTDOWN_CHIP_SEC


func _update_countdown_chip(has_time: bool, waves) -> void:
	if _countdown_chip == null:
		return
	var remaining: float = float(waves.time_to_next) if has_time and waves != null else 0.0
	var active: bool = waves != null and _countdown_active(has_time, remaining)
	if not active:
		_countdown_chip.visible = false
		_last_countdown_sec = -1
		return
	_countdown_chip.visible = true
	var seconds: int = maxi(1, int(ceil(remaining)))
	_countdown_label.text = Loc.t("HUD_WAVE_COUNTDOWN_CHIP", [seconds])
	if seconds <= 3 and seconds != _last_countdown_sec:
		_last_countdown_sec = seconds
		# 3 and 2 on the same note, 1 a fourth up (D6): exact pitches, no random spread
		Audio.play_sfx_pitch("countdown", 1.33484 if seconds == 1 else 1.0)


func _on_wave_started(n: int) -> void:
	_banner_wave = n
	_show_wave_banner(n)
	_update_wave_panel()


func _show_wave_banner(n: int) -> void:
	if _wave_banner == null:
		return
	_fill_wave_banner(n)
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	if touch == null:
		_banner_target_y = maxf(132.0, _goal_panel.get_global_rect().end.y + 10.0) if _goal_panel.visible else 132.0
	_wave_banner.visible = true
	_wave_banner.modulate.a = 1.0
	_banner_age = 0.0
	var reduced: bool = bool(Game.settings.get("reduced_motion", false))
	if reduced:
		_wave_banner.position.y = _banner_target_y
		return
	_wave_banner.position.y = _banner_target_y + 16.0
	_banner_tween = create_tween()
	_banner_tween.tween_property(_wave_banner, "position:y", _banner_target_y, 0.42) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_banner_tween.parallel().tween_property(_wave_banner, "modulate:a", 1.0, 0.30) \
		.from(0.0).set_trans(Tween.TRANS_SINE)


func _fill_wave_banner(n: int) -> void:
	if _banner_title == null or sim == null:
		return
	var total: int = int((_wave_system() as Object).get("total_waves")) if _wave_system() != null else 0
	if sim.mode == "endless" or total <= 0:
		_banner_title.text = Loc.t("HUD_WAVE_BANNER_ENDLESS", [n])
	else:
		_banner_title.text = Loc.t("HUD_WAVE_BANNER", [n, total])
	_clear(_banner_icons)
	var composition: Dictionary = _wave_composition(n)
	for id in composition:
		var enemy_id: String = str(id)
		var count: int = int(composition[id])
		if count <= 0:
			continue
		var chip := HBoxContainer.new()
		chip.add_theme_constant_override("separation", 4)
		chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var icon = Widgets.Glyph.new()
		icon.kind = enemy_id
		icon.icon_texture = ArkArt.field_icon(enemy_id)
		icon.tint = Color.WHITE if icon.icon_texture != null else Color(0.74, 0.45, 0.95)
		icon.custom_minimum_size = Vector2(24.0, 24.0)
		chip.add_child(icon)
		var count_label := _label(str(count), 14, UITheme.TEXT)
		chip.add_child(count_label)
		var enemy_def: Dictionary = Defs.enemy(enemy_id)
		chip.tooltip_text = Loc.field(enemy_def, "name")
		_banner_icons.add_child(chip)
	var mother: bool = composition.has("spore_mother") and int(composition["spore_mother"]) > 0
	_banner_warning.visible = mother


func _fade_out_banner() -> void:
	if _banner_tween != null and _banner_tween.is_valid():
		_banner_tween.kill()
	var reduced: bool = bool(Game.settings.get("reduced_motion", false))
	_banner_tween = create_tween()
	_banner_tween.tween_property(_wave_banner, "modulate:a", 0.0, 0.02 if reduced else 0.55)
	_banner_tween.tween_callback(_hide_wave_banner)


func _hide_wave_banner() -> void:
	if _wave_banner != null:
		_wave_banner.visible = false
		_wave_banner.scale = Vector2.ONE * _banner_zoom
		if _banner_warning != null:
			_banner_warning.modulate.a = 1.0


func _wave_composition(n: int) -> Dictionary:
	var groups := {}
	var waves = _wave_system()
	if waves != null:
		for g: Dictionary in waves.forecast(n):
			var id := str(g.enemy)
			groups[id] = int(groups.get(id, 0)) + int(g.left)
	return groups


func _check_genes_reminder() -> void:
	if sim == null:
		return
	# a new gene floats up from the heart, so the reward is seen where the action is
	var g: int = int(sim.genes)
	if _last_genes >= 0 and g > _last_genes and not sim.ended and sim.heart != null:
		var w = _world()
		if w != null and w.get("fx") != null and w.fx.has_method("float_text"):
			w.fx.float_text(sim.heart.center() + Vector2(0.0, -44.0), Loc.t("HUDP_GENE_FLOAT", [g - _last_genes]), UITheme.AMBER)
	_last_genes = g
	if sim.ended or g <= 0:
		return
	var current_wave: int = 0
	var waves = _wave_system()
	if waves != null:
		current_wave = int(waves.wave)
	if current_wave == _genes_reminder_wave:
		return
	var evolution = _evolution_panel()
	if evolution == null or bool(evolution.get("is_open")):
		return
	# only when a mutation can actually be bought right now
	if evolution.has_method("can_buy_any"):
		if not bool(evolution.call("can_buy_any")):
			return
	elif evolution.has_method("_can_buy_any") and not bool(evolution.call("_can_buy_any")):
		return
	_genes_reminder_wave = current_wave
	_add_toast(TouchGestures.phrase("HUD_GENES_READY"), "good")


func _update_build_costs() -> void:
	for id in _build_buttons:
		var item := str(id)
		var cost: float = _item_cost(item)
		var label: Label = _build_cost_labels[item]
		label.text = "—" if item == "remove" else str(int(round(cost)))
		var affordable: bool = item == "remove" or sim.biomass + 0.001 >= cost
		label.add_theme_color_override("font_color", UITheme.TEXT_DIM if affordable else UITheme.BAD)
		var button: Button = _build_buttons[item]
		button.modulate = Color.WHITE if affordable else Color(0.62, 0.58, 0.66, 0.72)
		if _tooltip_panel.visible and _tooltip_id == item:
			_show_build_tooltip(item)


func _update_goal() -> void:
	if sim.mode == "tutorial":
		_goal_panel.visible = false
		return
	if PracticeBoards.index(sim) != 0:
		_goal_key = PracticeBoards.objective(sim)
		_goal_panel.visible = _goal_key != "" and not sim.ended
		if _goal_key == "DRILL_AIM":
			_goal_label.text = PracticeBoards.task(PracticeBoards.index(sim))
		else:
			_goal_label.text = Loc.t(("TOUCH_" if touch != null else "") + _goal_key) if _goal_key != "" else ""
		return
	var key := ""
	var has_lung := false
	var has_gut := false
	var has_liver := false
	var has_defense := false
	var fed_lung := false
	var fed_gut := false
	var fed_liver := false
	# On a construction pause the next network tick may be minutes away.
	# Ask the same isolated preview used by the ward map. Never advance Sim.
	var organs: Array = sim.organs
	if touch != null and sim.paused and sim.grid.vessels_dirty and sim.heart != null and not sim.ended:
		organs = SupplyPlan.new(sim).organs
	for organ in organs:
		var o: Organ = organ
		if o.has_role("lung"):
			has_lung = true
			fed_lung = fed_lung or o.connected
		if o.def_id == "gut":
			has_gut = true
			fed_gut = fed_gut or o.connected
		if o.has_role("liver"):
			has_liver = true
			fed_liver = fed_liver or o.connected
		if o.has_role("wall") or o.has_role("turret_aoe") or o.has_role("turret_ranged"):
			has_defense = true
	if not has_lung:
		key = "HUD_GOAL_LUNG"
	elif touch != null and not fed_lung:
		key = "HUD_LINK_LUNG"
	elif not has_gut:
		key = "HUD_GOAL_GUT"
	elif touch != null and not fed_gut:
		key = "HUD_LINK_GUT"
	elif sim.toxins > 30.0 and not has_liver:
		key = "HUD_GOAL_LIVER"
	elif touch != null and sim.toxins > 30.0 and not fed_liver:
		key = "HUD_LINK_LIVER"
	elif sim.time >= 90.0 and not has_defense:
		key = "HUD_GOAL_DEFENSE"
	_goal_key = key
	_goal_panel.visible = key != "" and not sim.ended
	if touch != null:
		touch.set_goal(key)
	else:
		_goal_label.text = Loc.t(key) if key != "" else ""


func _on_beat() -> void:
	pass   # the trace and the vignette pulse follow a real-time clock (see _update_ecg_clock)


func _on_bpm_changed(value: float) -> void:
	if sim != null:
		sim.set_bpm(value)


func _level_low(value: float, warn: float, bad: float) -> int:
	if value < bad:
		return 2
	if value < warn:
		return 1
	return 0


func _level_high(value: float, warn: float, bad: float) -> int:
	if value > bad:
		return 2
	if value > warn:
		return 1
	return 0


# ------------------------------------------------------------------ build palette / rich tooltip

func _on_build_button_pressed(id: String) -> void:
	var tool = _build_tool()
	if tool == null:
		return
	tool.select("" if touch != null and tool.selected == id else id)
	Audio.play_sfx("click")


func _on_selection_changed(item: String) -> void:
	if _pinned_vessel != NO_VESSEL:
		clear_pin()
		_update_inspector.call_deferred()
	for id in _build_buttons:
		var button: Button = _build_buttons[id]
		var seed_v: int = str(id).hash() % 97
		if str(id) == item:
			var sel := UITheme.organic_box(UITheme.ACCENT, 3, 16.0, 1.0, seed_v)
			sel.body = Color(0.04, 0.22, 0.22, 0.92)
			button.add_theme_stylebox_override("normal", sel)
		else:
			var cell_n := UITheme.organic_box(Color(1.0, 0.62, 0.72), 3, 16.0, 0.0, seed_v)
			cell_n.body = Color(0.16, 0.05, 0.12, 0.82)
			button.add_theme_stylebox_override("normal", cell_n)


func _definition_for(id: String) -> Dictionary:
	if id in VESSEL_ITEMS:
		return Defs.vessel(id)
	if id != "remove":
		return Defs.organ(id)
	return {}


func _item_cost(id: String) -> float:
	if id == "remove":
		return 0.0
	if id in VESSEL_ITEMS:
		return sim.vessel_cost(id)
	return sim.organ_cost(id)


func _fallback_item_color(id: String) -> Color:
	match id:
		"vessel":
			return UITheme.PINK
		"artery":
			return UITheme.BIOMASS
		"valve":
			return UITheme.ACCENT
	return UITheme.ACCENT


func _show_build_tooltip(id: String) -> void:
	if _tooltip_panel == null:
		return
	_tooltip_id = id
	_clear(_tooltip_content)
	var definition: Dictionary = _definition_for(id)
	var title := Loc.t("HUD_REMOVE") if id == "remove" else Loc.field(definition, "name")
	var description := Loc.t("HUD_REMOVE_DESC") if id == "remove" else Loc.field(definition, "desc")
	var color := UITheme.BAD if id == "remove" else Defs.color(definition, "color", _fallback_item_color(id))
	var title_label := _label(title, 22, color)
	_tooltip_content.add_child(title_label)
	var desc_label := _label(description, 14, UITheme.TEXT_DIM)
	desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tooltip_content.add_child(desc_label)
	for r in definition.get("synergy", []):
		var partner: Dictionary = Defs.organ(str(r.get("with", "")))
		var syn_label := _label(Loc.t("HUD_SYNERGY_RULE", [Loc.field(partner, "name"), int(round(float(r.get("bonus", 0.0)) * 100.0))]), 14, UITheme.AMBER)
		syn_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_tooltip_content.add_child(syn_label)
	if id != "remove":
		var cost_label := _label(Loc.t("HUD_COST", [int(round(_item_cost(id)))]), 15, UITheme.AMBER)
		_tooltip_content.add_child(cost_label)
		if definition.has("size"):
			var dimensions: Array = definition.get("size", [1, 1])
			var size_label := _label(Loc.t("HUD_SIZE", [int(dimensions[0]), int(dimensions[1])]), 14, UITheme.TEXT)
			_tooltip_content.add_child(size_label)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 3)
	_tooltip_content.add_child(grid)
	if id != "remove":
		for stat in TOOLTIP_STATS:
			var key := str(stat[0])
			if not definition.has(key):
				continue
			_add_stat(grid, str(stat[1]), _num(Defs.num(definition, key)), UITheme.TEXT)
	_tooltip_panel.visible = true


func _hide_build_tooltip(id: String) -> void:
	if _tooltip_id == id:
		_tooltip_id = ""
		_tooltip_panel.visible = false


# ------------------------------------------------------------------ inspector

## The inspector panel grows with its content instead of always being 460 px tall.
func _fit_inspector() -> void:
	if _inspector_panel == null or _inspector_content == null:
		return
	var h: float = _inspector_content.get_combined_minimum_size().y + 26.0
	_inspector_panel.offset_top = _inspector_panel.offset_bottom - clampf(h, 70.0, INSPECTOR_MAX_H)
	if touch != null:
		_inspector_panel.pivot_offset = _inspector_panel.size

func _update_inspector() -> void:
	_fit_inspector.call_deferred()
	if _inspector_content == null or sim == null or sim.grid == null:
		return
	# never under a held mouse button: a key that moved or left before the release would lose the click
	if _inspector_panel != null and _inspector_panel.visible and Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) \
			and _inspector_panel.get_global_rect().has_point(_inspector_panel.get_global_mouse_position()):
		return
	# The panel refreshes several times a second. The new content is built aside; when only figures
	# changed they are copied into the controls already on screen, so a key under the cursor stays
	# the same key: its hover glow, its tooltip and a click on it survive the refresh.
	var live: VBoxContainer = _inspector_content
	var fresh := VBoxContainer.new()
	_inspector_content = fresh
	_fill_inspector()
	_inspector_content = live
	if str(live.get_meta("ctx", "")) == str(fresh.get_meta("ctx", "")) and _insp_same(live, fresh):
		_insp_copy(live, fresh)
	else:
		_clear(live)
		for child in fresh.get_children():
			fresh.remove_child(child)
			live.add_child(child)
		live.set_meta("ctx", str(fresh.get_meta("ctx", "")))
	fresh.queue_free()


## True when two builds of the inspector hold the same controls in the same order, so only their
## figures differ. Keys are told apart by their "act" tag, labels by size, wrapping and alignment.
func _insp_same(a: Node, b: Node) -> bool:
	if a == null or b == null or a.get_class() != b.get_class():
		return false
	if a is Button:
		return str(a.get_meta("act", "")) == str(b.get_meta("act", ""))
	if a is Label:
		var la := a as Label
		var lb := b as Label
		return la.autowrap_mode == lb.autowrap_mode and la.horizontal_alignment == lb.horizontal_alignment \
			and la.get_theme_font_size("font_size") == lb.get_theme_font_size("font_size")
	if a.get_child_count() != b.get_child_count():
		return false
	for i in a.get_child_count():
		if not _insp_same(a.get_child(i), b.get_child(i)):
			return false
	return true


## Copies the figures of a new build (b) into the controls on screen (a); see _insp_same.
func _insp_copy(a: Node, b: Node) -> void:
	if a == null or b == null:
		return
	if a is Label and b is Label:
		var la := a as Label
		var lb := b as Label
		if la.text != lb.text:
			la.text = lb.text
		var col: Color = lb.get_theme_color("font_color")
		if la.get_theme_color("font_color") != col:
			la.add_theme_color_override("font_color", col)
		return
	if a is Button and b is Button:
		var ba := a as Button
		var bb := b as Button
		if ba.text != bb.text:
			ba.text = bb.text
		if ba.disabled != bb.disabled:
			ba.disabled = bb.disabled
		ba.tooltip_text = bb.tooltip_text
		for c in ["font_color", "font_hover_color"]:
			if bb.has_theme_color_override(c):
				var want: Color = bb.get_theme_color(c)
				if not ba.has_theme_color_override(c) or ba.get_theme_color(c) != want:
					ba.add_theme_color_override(c, want)
			elif ba.has_theme_color_override(c):
				ba.remove_theme_color_override(c)
		return
	if a is TextureRect and b is TextureRect:
		if a.texture != b.texture:
			a.texture = b.texture
		return
	if a is ProgressBar and b is ProgressBar:
		var pa := a as ProgressBar
		var pb := b as ProgressBar
		pa.max_value = pb.max_value
		pa.value = pb.value
		var fill: Color = pb.get_meta("fill", Color.BLACK)
		if pa.get_meta("fill", Color.BLACK) != fill:
			pa.set_meta("fill", fill)
			pa.add_theme_stylebox_override("fill", UITheme.box(fill, 6, Color.TRANSPARENT, 0, 0))
		return
	for i in mini(a.get_child_count(), b.get_child_count()):
		_insp_copy(a.get_child(i), b.get_child(i))


func has_pin() -> bool:
	return _pinned_organ != null or _pinned_vessel != NO_VESSEL


func clear_pin() -> void:
	_pinned_organ = null
	_pinned_vessel = NO_VESSEL
	var tool = _build_tool()
	if tool != null:
		tool.pinned_vessel = NO_VESSEL


func pin_cell(cell: Vector2i) -> void:
	clear_pin()
	if sim.grid.in_bounds(cell):
		_pinned_organ = sim.organ_at(cell)
		if _pinned_organ == null and sim.grid.get_vessel(cell) != Grid.V_NONE:
			_pinned_vessel = cell
			_build_tool().pinned_vessel = cell
	_update_inspector()


## Builds the inspector's content for the pinned organ or the cell under the cursor into
## _inspector_content, and tags it ("ctx") with what it shows.
func _fill_inspector() -> void:
	if _pinned_organ != null:
		var existing = sim.organ_by_id.get(_pinned_organ.id)
		if existing != _pinned_organ:
			_pinned_organ = null
	var tool = _build_tool()
	if _pinned_vessel != NO_VESSEL and sim.grid.get_vessel(_pinned_vessel) == Grid.V_NONE:
		clear_pin()
	var cell := _pinned_vessel
	if _pinned_organ != null:
		cell = _pinned_organ.cell
	elif _pinned_vessel == NO_VESSEL and tool != null and touch == null:
		cell = tool.hover_cell
	if touch != null and not has_pin():
		_inspector_panel.visible = false
		return
	var heading := Loc.t("HUD_PINNED" if _pinned_organ != null else "PIPE_SELECTED") if has_pin() else Loc.t("HUD_INSPECTOR")
	var heading_label := _label(heading, 12, UITheme.ACCENT if has_pin() else UITheme.TEXT_DIM)
	_inspector_content.add_child(heading_label)
	if not sim.grid.in_bounds(cell):
		_inspector_panel.visible = false
		var hint := _label(Loc.t("HUD_INSPECTOR_HINT"), 14, UITheme.TEXT_DIM)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_inspector_content.add_child(hint)
		return
	var info: Dictionary = sim.get_cell_info(cell)
	# plain tissue under the cursor: nothing worth a panel (keeps the battlefield clean)
	var worth: bool = _pinned_organ != null or info.has("organ") \
		or int(info.get("vessel", Grid.V_NONE)) != Grid.V_NONE \
		or float(info.get("nutrient", 0.0)) > 0.5 or float(info.get("infection", 0.0)) > 0.05
	_inspector_panel.visible = worth
	if not worth:
		return
	if info.has("organ"):
		var shown := info["organ"] as Organ
		if shown != null:
			# the keys below act on this very organ: another organ always gets new keys
			_inspector_content.set_meta("ctx", "organ:%d" % shown.get_instance_id())
		_inspect_organ(shown)
	elif int(info.get("vessel", Grid.V_NONE)) != Grid.V_NONE:
		_inspector_content.set_meta("ctx", "vessel:%s:%s" % [str(_pinned_vessel), str(info.vessel)])
		_inspect_vessel(info)
	else:
		_inspector_content.set_meta("ctx", "tissue")
		_inspect_tissue(info)


func _inspect_model(row: HBoxContainer, id: String) -> void:
	if not has_pin() or not ModelLab.available(id):
		return
	var button := _button("LAB_SHORT", _open_model.bind(id), false, false)
	button.set_meta("act", "model:"+id)
	button.custom_minimum_size = Vector2(62, 46) if touch != null else Vector2(55, 40)
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.accessibility_name = Loc.t("LAB_PICK", [ModelLab.label_for(id)])
	button.tooltip_text = Loc.t("LAB_OPEN")
	button.add_theme_font_override("font", ArkArt.font(760))
	button.add_theme_color_override("font_color", ArkArt.AQUA)
	row.add_child(button)


func _open_model(id: String, from_scope: bool = false) -> void:
	if from_scope:
		if scope == null or not scope.is_open or _menu_kind != "" or _support_open() or _map_open():
			return
	elif is_menu_open():
		return
	if _lab != null or _controls_open or _evo_open() or sim.ended or not ModelLab.available(id):
		return
	var paused_before := get_tree().paused
	get_tree().paused = true
	_lab = ModelLab.new()
	add_child(_lab)
	_lab.dismissed.connect(func() -> void:
		_lab = null
		# Losing application focus while studying a specimen can open the pause menu.
		if _menu_kind == "" and not sim.ended:
			get_tree().paused = paused_before
	)
	_lab.setup(id)


func _inspect_organ(o: Organ) -> void:
	if o == null:
		return
	var title := Loc.field(o.def, "name")
	if not o.is_heart():
		title += "  " + Loc.t("HUD_LEVEL_N", [_roman(o.level)])
	var organ_row := HBoxContainer.new()
	organ_row.add_theme_constant_override("separation", 9)
	_inspector_content.add_child(organ_row)
	var portrait := ArkArt.glyph(str(o.def.get("sprite", o.def_id)), 40)
	if not ArkArt.classic() and ArkArt.sculpt(o.def_id) != null:
		portrait.texture = ArkArt.sculpt(o.def_id)
	organ_row.add_child(portrait)
	var organ_title := _label(title, 21, Defs.color(o.def))
	organ_title.add_theme_font_override("font", ArkArt.font(740))
	organ_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	organ_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	organ_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	organ_row.add_child(organ_title)
	_inspect_model(organ_row, o.def_id)
	_add_bar(Loc.t("HUD_HP"), o.hp, o.max_hp, UITheme.GOOD if o.hp > o.max_hp * 0.35 else UITheme.BAD,
		"%d / %d" % [int(ceil(o.hp)), int(round(o.max_hp))])
	# the figures: a two-column grid, then the infection on a row of its own (its trend is too
	# long for the value column: it pushed every other figure out of the panel)
	var block := VBoxContainer.new()
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block.add_theme_constant_override("separation", 4)
	_inspector_content.add_child(block)
	var stats := _inspector_grid(block)
	if o.is_heart():
		# the heart is the source: its own figures instead of perfusion / distance to itself
		_add_stat(stats, "HUDP_INSP_PULSE", Loc.t("HUDP_INSP_BPM", [int(round(sim.heart_bpm))]), UITheme.TEXT)
		_add_stat(stats, "HUDP_INSP_OUTPUT", "%d / %d" % [int(round(sim.network.heart_output)), int(round(sim.network.total_demand))], UITheme.TEXT)
	else:
		_add_stat(stats, "HUD_EFFICIENCY", "%d%%" % int(round(o.efficiency * 100.0)), UITheme.TEXT)
		_add_stat(stats, "HUD_PERFUSION", "%d%%" % int(round(o.perfusion * 100.0)), UITheme.TEXT)
		_add_stat(stats, "HUD_DISTANCE", _distance_text(o.dist), UITheme.TEXT)
	var infection_color := UITheme.BAD if o.infection > 0.25 else UITheme.TEXT
	_add_wide_stat(block, "HUD_INFECTION", _infection_text(o), infection_color)
	var syn: Array = sim.synergy.get(o.id, []) if sim.synergy_mult(o) > 1.0 else []
	if not syn.is_empty():
		_inspector_content.add_child(_label(Loc.t("HUD_SYNERGY", [int(round((float(syn[0]) - 1.0) * 100.0))]), 13, UITheme.AMBER))
	# the infection row, the hint under it and the flush bar already say "infected" and "being flushed"
	var help: bool = _has_infection_help(o)
	var status_lines := 0
	for state in o.status:
		var state_key := str(state)
		if help and (state_key == "infected" or state_key == "flushing"):
			continue
		var status_label := _label(Loc.t("S_" + state_key.to_upper()), 13, UITheme.WARN)
		status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_inspector_content.add_child(status_label)
		status_lines += 1
	if status_lines == 0 and not help:
		_inspector_content.add_child(_label(Loc.t("HUD_STATUS_OK"), 13, UITheme.GOOD))
	if help:
		_add_infection_help(o)
	if tactical != null and not o.is_heart() and o.enabled and not o.connected and o.num("flow") > 0.0:
		var route := _button(TouchGestures.phrase("PLAN_ACTION"), tactical.plan_organ.bind(o), false, false)
		route.set_meta("act", "plan")
		route.icon = ArkArt.field_icon("vessel")
		route.add_theme_constant_override("icon_max_width", 27)
		_inspector_content.add_child(route)
	if not o.is_heart():
		var why: String = sim.can_upgrade(o)
		var up_text: String
		if why == "E_MAX_LEVEL":
			up_text = Loc.t("HUD_MAX_LEVEL") if o.level >= 3 else Loc.t("HUD_MAX_LEVEL_GENOME")
		else:
			up_text = Loc.t("HUD_UPGRADE", [_roman(o.level + 1), int(sim.upgrade_cost(o))])
		var up := _button(up_text, _on_upgrade_organ.bind(o), false, false)
		up.set_meta("act", "upgrade")
		up.disabled = why != ""
		up.tooltip_text = Loc.t("HUD_UPGRADE_TIP")
		_inspector_content.add_child(up)
	if o.is_heart():
		return   # the heart can be neither switched off nor removed: no dead buttons
	var toggle := _button(Loc.t("HUD_SWITCH_ON") if not o.enabled else Loc.t("HUD_SWITCH_OFF"), _on_toggle_organ.bind(o), false, false)
	toggle.set_meta("act", "toggle")
	_inspector_content.add_child(toggle)
	# cutting out an infected organ bursts it (germs into the blood, mould on the ground): say so
	var bursts: bool = sim.will_burst(o)
	var remove := _button(Loc.t("HUD_REMOVE_BURST") if bursts else Loc.t("HUD_REMOVE"), _on_remove_organ.bind(o), false, false)
	remove.set_meta("act", "remove")
	if bursts:
		remove.add_theme_color_override("font_color", UITheme.WARN)
		remove.add_theme_color_override("font_hover_color", UITheme.WARN.lightened(0.25))
		remove.tooltip_text = Loc.t("HUD_REMOVE_BURST_TIP")
	_inspector_content.add_child(remove)


## "64% ↓ 6,5%/с · ~10 с": the organ's infection, how fast it falls right now and when it is gone.
## The rate is what BloodInfection removes this tick (decay + lymph nodes in range + a flush).
func _infection_text(o: Organ) -> String:
	var pct := "%d%%" % int(round(o.infection * 100.0))
	var rate: float = float(o.data.get("cure_rate", 0.0))
	if o.infection < 0.01 or rate <= 0.0:
		return pct
	return Loc.t("HUD_INF_TREND", [pct, _dec(rate * 100.0), int(ceil(o.infection / rate))])


## An infected (or flushing) organ gets its own lines under the figures; see _add_infection_help.
func _has_infection_help(o: Organ) -> bool:
	if o == null or sim == null or sim.blood == null:
		return false
	return o.infection >= 0.01 or sim.is_flushing(o)


## Under the status lines of an infected organ. While it is flushed: the flush bar. Otherwise
## what cleans it now (a lymph node in range or nothing) and the "Flush" key with its price.
## A key that is off says why twice: in the line under it and in its tooltip.
func _add_infection_help(o: Organ) -> void:
	if not _has_infection_help(o):
		return
	if sim.is_flushing(o) and not o.is_heart():
		var left: float = float(o.data.get("flush_t", 0.0))
		var rate: float = float(o.data.get("cure_rate", 0.0))
		var eta: float = minf(left, o.infection / rate) if rate > 0.0 else left
		_add_bar(Loc.t("HUD_FLUSHING"), left, sim.flush_duration(), UITheme.GOOD,
			Loc.t("HUD_FLUSH_LEFT", [int(ceil(maxf(eta, 0.0)))]))
		return
	var curers: Array = sim.blood.curers_of(o)
	var lymph_rate: float = sim.blood.lymph_cure_rate(o)
	var working: Array = []
	for c in curers:
		if c != null and c.efficiency > 0.1:
			working.append(c)
	var hint := ""
	var hint_color := UITheme.TEXT_DIM
	if not working.is_empty() and lymph_rate > 0.0:
		var first_name: String = Loc.field(working[0].def, "name")
		if working.size() == 1:
			hint = Loc.t("HUD_INF_LYMPH", [first_name, _dec(lymph_rate * 100.0)])
		else:
			hint = Loc.t("HUD_INF_LYMPH_N", [first_name, working.size() - 1, _dec(lymph_rate * 100.0)])
		hint_color = UITheme.GOOD
	elif not curers.is_empty() and curers[0] != null:
		hint = Loc.t("HUD_INF_LYMPH_IDLE", [Loc.field(curers[0].def, "name")])
		hint_color = UITheme.WARN
	else:
		hint = Loc.t("HUD_INF_NO_LYMPH")
	var hint_label := _label(hint, 12, hint_color)
	hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspector_content.add_child(hint_label)
	if o.is_heart():
		var hotkey := str(Defs.abilities.get("antibiotic", {}).get("hotkey", "B"))
		var heart_hint := Loc.t("TOUCH_HUD_INF_HEART") if touch != null else Loc.t("HUD_INF_HEART", [hotkey])
		var heart_label := _label(heart_hint, 12, UITheme.TEXT_DIM)
		heart_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_inspector_content.add_child(heart_label)
		return
	var reason: String = sim.can_flush(o)
	if reason == "E_NOT_INFECTED":
		return
	var flush := _button(Loc.t("HUD_FLUSH", [int(sim.flush_cost(o))]), _on_flush_organ.bind(o), false, false)
	flush.set_meta("act", "flush")
	flush.disabled = reason != ""
	var tip: String = Loc.t("HUD_FLUSH_TIP", [_num(sim.flush_duration())])
	flush.tooltip_text = tip if reason == "" else Loc.t(reason) + "\n" + tip
	_inspector_content.add_child(flush)
	if reason != "":
		var why := _label(Loc.t(reason), 12, UITheme.WARN)
		why.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_inspector_content.add_child(why)


func _on_flush_organ(o: Organ) -> void:
	if o == null or sim == null:
		return
	var reason: String = sim.can_flush(o)
	# success is silent here: _on_organ_flushed plays the wash and draws it
	if reason != "" or not sim.flush_organ(o):
		_add_toast(Loc.t(reason if reason != "" else "E_UNKNOWN"), "bad", 2.2)
		Audio.play_sfx("error")
	_update_inspector()


## A flush starts: a mint wash rolls over the organ.
func _on_organ_flushed(o) -> void:
	if o == null:
		return
	# the antibiotic's wash, pitched up: the same cure for one organ
	Audio.play_sfx("antibiotic", null, 1.2)
	var w = _world()
	if w == null or w.get("fx") == null:
		return
	var fx = w.fx
	if not fx.has_method("ring"):
		return
	var c: Vector2 = o.center()
	var px: float = float(maxi(o.size.x, o.size.y)) * Grid.CELL
	fx.ring(c, Color(FxLayer.MINT, 0.85), px * 0.95, 0.7, 3.0)
	fx.ring(c, Color(FxLayer.MINT, 0.5), px * 0.6, 0.55, 2.0, 0.15)
	fx.burst(c, FxLayer.MINT, 10, 0.6)


## A flush is over: "−64%" rises from the organ in mint.
func _on_organ_flush_ended(o, cured: float) -> void:
	if o == null:
		return
	var w = _world()
	if w == null or w.get("fx") == null:
		return
	var fx = w.fx
	if not fx.has_method("ring"):
		return
	var c: Vector2 = o.center()
	fx.ring(c, Color(FxLayer.MINT, 0.6), float(maxi(o.size.x, o.size.y)) * Grid.CELL * 0.7, 0.45, 2.0)
	if cured >= 0.01:
		var top: Vector2 = c - Vector2(0.0, float(o.size.y) * Grid.CELL * 0.5 + 6.0)
		fx.float_text(top, "%s%d%%" % [MINUS, int(round(cured * 100.0))], FxLayer.MINT)


func _inspect_vessel(info: Dictionary) -> void:
	var kind := str(info.get("vessel_kind", VesselNetwork.vessel_key(int(info.get("vessel", Grid.V_VESSEL)))))
	var definition: Dictionary = Defs.vessel(kind)
	var cell: Vector2i = info.cell
	var i := sim.grid.idx(cell)
	var pinned := _pinned_vessel == cell
	var snapshot: bool = pinned and sim.grid.vessels_dirty
	if snapshot:
		# A paused upgrade should immediately show what the next tick will do.
		var net := SupplyPlan.new(sim).network
		info.dist = net.dist[i]
		info.load = net.load[i]
		info.capacity = net.capacity[i]
		info.stress = net.stress[i]
		info.pressure = net.pressure_at(net.dist[i], sim.heart, sim.mod("heart_range")) if sim.heart != null else 0.0
		info.hp = sim.grid.vessel_hp[i]
		info.valve_closed = sim.grid.valve_closed[i] == 1
	var stress: float = float(info.get("stress", 0.0))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	_inspector_content.add_child(row)
	var portrait := ArkArt.glyph(kind, 40)
	var art := "valve_shut" if kind == "valve" and bool(info.get("valve_closed", false)) else kind
	if not ArkArt.classic() and ArkArt.sculpt(art) != null:
		portrait.texture = ArkArt.sculpt(art)
	row.add_child(portrait)
	var title := _label(Loc.field(definition, "name"), 21, _fallback_item_color(kind))
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	row.add_child(title)
	_inspect_model(row, kind)
	if stress > 1.0:
		var alert := _label("PIPE_ALARM", 15, UITheme.WARN)
		alert.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(alert)
	var vhp: float = float(info.get("hp", 0.0))
	var vmax: float = Defs.num(definition, "hp", 60.0) * sim.mod("vessel_hp")
	_add_bar(Loc.t("HUD_HP"), vhp, vmax, UITheme.GOOD if vhp > vmax * 0.35 else UITheme.BAD,
		"%d / %d" % [int(ceil(vhp)), int(round(vmax))])
	var load_value: float = float(info.get("load", 0.0))
	var capacity: float = float(info.get("capacity", 0.0))
	_add_bar(Loc.t("PIPE_CAP"), load_value, capacity, UITheme.WARN if stress > 1.0 else UITheme.ACCENT,
			"%s / %s" % [_num(load_value), _num(capacity)])
	var stats := _inspector_grid()
	_add_stat(stats, "PIPE_RATE", Loc.t("HUDP_INSP_BPM", [roundi(sim.heart_bpm)]), UITheme.PINK)
	_add_stat(stats, "HUD_STRESS", "%d%%" % int(round(stress * 100.0)), UITheme.BAD if stress > 1.0 else UITheme.TEXT)
	var pressure: float = float(info.get("pressure", 0.0))
	_add_stat(stats, "HUD_PRESSURE", "%d%%" % int(round(pressure * 100.0)), UITheme.TEXT)
	_add_stat(stats, "HUD_DISTANCE", _distance_text(int(info.get("dist", -1))), UITheme.TEXT)
	if kind == "valve":
		var closed := bool(info.get("valve_closed", false))
		_add_stat(stats, "HUD_VALVE", Loc.t("HUD_CLOSED") if closed else Loc.t("HUD_OPEN"), UITheme.WARN if closed else UITheme.GOOD)

	if snapshot:
		_inspector_content.add_child(_label("PIPE_SNAPSHOT", 12, UITheme.ACCENT))
	var blocked: bool = sim.condition != null and sim.condition.blocks(i)
	var hint := ""
	if blocked:
		hint = "PIPE_LEAK"
	elif int(info.get("dist", -1)) < 0 and kind != "valve":
		hint = "PIPE_CUT"
	elif stress > 1.0 and kind != "vessel":
		hint = "PIPE_RELIEF"
	elif stress > 1.0 and not pinned:
		hint = "PIPE_PIN"
	if hint != "":
		var help := _label(hint, 13, UITheme.WARN)
		help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_inspector_content.add_child(help)
	if not pinned or kind != "vessel" or blocked:
		return
	var fee: float = maxf(0.0, sim.vessel_cost("artery") - sim.vessel_cost("vessel"))
	var why: String = sim.can_place_vessel(cell, "artery")
	if load_value > 0.0:
		var new_limit: float = Defs.num(Defs.vessel("artery"), "capacity", 8.0) * sim.mod("vessel_capacity")
		if sim.condition != null:
			new_limit *= sim.condition.capacity_mult(i)
		var next_stress := stress * capacity / maxf(new_limit, 0.001)
		var line := _label(Loc.t("PIPE_PREVIEW", [roundi(stress * 100), roundi(next_stress * 100)]), 13,
				UITheme.GOOD if next_stress <= 1.0 else UITheme.WARN)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_inspector_content.add_child(line)
	var button := _button(Loc.t("PIPE_REINFORCE", [_num(fee)]), _reinforce.bind(cell), false, false)
	button.set_meta("act", "reinforce")
	button.disabled = why != "" or sim.ended
	button.icon = ArkArt.field_icon("artery")
	button.add_theme_constant_override("icon_max_width", 39)
	button.custom_minimum_size.y = 64.0 if touch != null else 48.0
	button.tooltip_text = Loc.t(why) if why != "" else ""
	_inspector_content.add_child(button)


func _reinforce(cell: Vector2i) -> void:
	if not is_menu_open() and cell == _pinned_vessel and not _build_tool().reinforce(cell):
		Audio.play_sfx("error")
	_update_inspector.call_deferred()
	_update_vitals.call_deferred()


func _inspect_tissue(info: Dictionary) -> void:
	var tissue := int(info.get("tissue", Grid.T_VOID))
	tissue = clampi(tissue, 0, TISSUE_KEYS.size() - 1)
	_inspector_content.add_child(_label(Loc.t(TISSUE_KEYS[tissue]), 20, UITheme.TEXT))
	var stats := _inspector_grid()
	_add_stat(stats, "HUD_NUTRIENT", str(int(round(float(info.get("nutrient", 0.0))))), UITheme.TEXT)
	var infection: float = float(info.get("infection", 0.0))
	_add_stat(stats, "HUD_INFECTION", "%d%%" % int(round(infection * 100.0)), UITheme.BAD if infection > 0.25 else UITheme.TEXT)


func _inspector_grid(parent: Node = null) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 4)
	if parent != null:
		parent.add_child(grid)
	else:
		_inspector_content.add_child(grid)
	return grid


## A figure on a row of its own, for values too long for the grid's value column. The title gives
## way (it is cut with "…") before the value would leave the panel.
func _add_wide_stat(parent: Node, key: String, value: String, color: Color) -> void:
	if parent == null:
		return
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)
	var title := _label(Loc.t(key), 13, UITheme.TEXT_DIM)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(title)
	var value_label := _label(value, 13, color)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(value_label)


func _add_stat(grid: GridContainer, key: String, value: String, color: Color) -> void:
	var title := _label(Loc.t(key), 13, UITheme.TEXT_DIM)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	grid.add_child(title)
	var value_label := _label(value, 13, color)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	grid.add_child(value_label)


## A labelled bar with its value on the right ("1984 / 2000"), so health is shown once.
func _add_bar(title: String, value: float, maximum: float, color: Color, value_text: String = "") -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_inspector_content.add_child(row)
	var label := _label(title, 13, UITheme.TEXT_DIM)
	row.add_child(label)
	var bar := ProgressBar.new()
	bar.min_value = 0.0
	bar.max_value = maxf(1.0, maximum)
	bar.value = clampf(value, 0.0, bar.max_value)
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(42.0, 11.0)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.add_theme_stylebox_override("fill", UITheme.box(color, 6, Color.TRANSPARENT, 0, 0))
	bar.set_meta("fill", color)   # _insp_copy repaints the bar only when this changes
	row.add_child(bar)
	if value_text != "":
		var v := _label(value_text, 13, UITheme.TEXT)
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		row.add_child(v)


func _on_toggle_organ(o: Organ) -> void:
	if o == null:
		return
	sim.toggle_organ(o)
	Audio.play_sfx("click")
	_update_inspector()


func _on_upgrade_organ(o: Organ) -> void:
	# success is silent here: Audio plays organ_level_up and OrganLayer draws it (sim.organ_upgraded)
	if o == null or not sim.upgrade_organ(o):
		Audio.play_sfx("error")
	_update_inspector()


static func _roman(n: int) -> String:
	return ["", "I", "II", "III", "IV", "V"][clampi(n, 0, 5)]


func _on_remove_organ(o: Organ) -> void:
	if o == null:
		return
	if sim.remove_at(o.cell):
		Audio.play_sfx("remove")
		if _pinned_organ == o:
			_pinned_organ = null
	else:
		Audio.play_sfx("error")
	_update_inspector()


# ------------------------------------------------------------------ notifications

func _on_notify(text: String, kind: String) -> void:
	if _toast_hidden(text, kind):
		return
	_add_toast(text, kind)
	# one sound per moment: a rupture, a lost organ or a mould burst already said it (T3+ within
	# 250 ms), so the toast stays quiet then; "info" toasts never sound
	var sound := ""
	match kind:
		"good":
			sound = "notify_good"
		"warn":
			sound = "toast_warn"
		"bad":
			sound = "notify_bad"
	if sound != "" and _ms_since_audio_event() > 250:
		Audio.play_sfx(sound)


## Milliseconds since the last T3-or-louder sound started (Audio.ms_since_event); "long ago" when
## the Audio build has no such counter.
func _ms_since_audio_event() -> int:
	if Audio.has_method("ms_since_event"):
		return int(Audio.call("ms_since_event"))
	return 1 << 30


## The Evolution card already says "taken": no second confirmation (or sound) hidden behind the window.
func _toast_hidden(text: String, kind: String) -> bool:
	if _mutation_prefix == "":
		_mutation_prefix = Loc.t("N_MUTATION", [""]).strip_edges()
	return kind == "good" and _evo_open() and _mutation_prefix != "" and text.begins_with(_mutation_prefix)


## Toasts live in plain slots inside the column: the slot's height glides open and shut so the
## stack slides instead of jumping, and the card itself slides in from the right and out again.
func _add_toast(text: String, kind: String, hold: float = TOAST_HOLD) -> void:
	if _toast_box == null:
		return
	if _toast_hidden(text, kind):
		return
	while _toasts.size() >= TOAST_MAX:
		_dismiss_toast(_toasts[0], true)
	var color := UITheme.ACCENT
	match kind:
		"good":
			color = UITheme.GOOD
		"warn":
			color = UITheme.WARN
		"bad":
			color = UITheme.BAD
	var slot := Control.new()
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.custom_minimum_size = Vector2(TOAST_W, 0.0)
	_toast_box.add_child(slot)
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var alarm := UITheme.monitor_box(color, 9)
	alarm.left_bar = 4.0    # an alarm bar in the event's colour
	panel.add_theme_stylebox_override("panel", alarm)
	panel.custom_minimum_size.x = TOAST_W
	panel.modulate.a = 0.0
	slot.add_child(panel)
	var label := _label(text, 14, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = TOAST_W - 40.0
	panel.add_child(label)
	panel.size = Vector2(TOAST_W, 0.0)
	var entry := {"slot": slot, "node": panel, "box": alarm, "kind": kind, "age": 0.0, "hold": maxf(0.5, hold)}
	_toasts.append(entry)
	_enter_toast(entry)


func _enter_toast(entry: Dictionary) -> void:
	if not is_inside_tree():
		return
	await get_tree().process_frame   # let the card size its wrapped text first
	var slot = entry.get("slot")
	var panel = entry.get("node")
	if not is_instance_valid(slot) or not is_instance_valid(panel) or bool(entry.get("leaving", false)):
		return
	var h: float = maxf(panel.get_combined_minimum_size().y, panel.size.y)
	panel.size = Vector2(TOAST_W, h)
	if UIMotion.reduced():
		slot.custom_minimum_size.y = h
		slot.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).tween_property(panel, "modulate:a", 1.0, 0.2)
		return
	panel.position.x = 48.0
	var tw: Tween = slot.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).set_parallel()
	tw.tween_property(slot, "custom_minimum_size:y", h, 0.18).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(panel, "position:x", 0.0, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(panel, "modulate:a", 1.0, 0.2)
	if str(entry.get("kind", "")) == "bad":
		# the alarm bar throbs once as a bad event lands
		var box: MonitorBox = entry.get("box")
		var set_bar := func(v: float) -> void:
			if is_instance_valid(panel):
				box.left_bar = v
				panel.queue_redraw()
		var tb: Tween = slot.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		tb.tween_method(set_bar, 4.0, 9.0, 0.12).set_trans(Tween.TRANS_SINE)
		tb.tween_method(set_bar, 9.0, 4.0, 0.18).set_trans(Tween.TRANS_SINE)


## One-shot exit: slide right and fade, then close the gap, then free. `fast` = pushed out by a
## newer toast.
func _dismiss_toast(entry: Dictionary, fast: bool) -> void:
	_toasts.erase(entry)
	if bool(entry.get("leaving", false)):
		return
	entry["leaving"] = true
	var slot = entry.get("slot")
	var panel = entry.get("node")
	if not is_instance_valid(slot):
		return
	if not is_instance_valid(panel):
		slot.queue_free()
		return
	var d: float = 0.12 if fast else 0.25
	var tw: Tween = slot.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	if UIMotion.reduced():
		tw.tween_property(panel, "modulate:a", 0.0, d)
		tw.tween_callback(slot.queue_free)
		return
	tw.set_parallel()
	tw.tween_property(panel, "position:x", 36.0, d).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	tw.tween_property(panel, "modulate:a", 0.0, d)
	tw.chain().tween_property(slot, "custom_minimum_size:y", 0.0, 0.16).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tw.chain().tween_callback(slot.queue_free)


func _process(delta: float) -> void:
	if not Sim.PROFILE:
		_prof_process(delta)
		return
	var __t := Time.get_ticks_usec()
	_prof_process(delta)
	Sim.prof["  frame:hud.gd._process"] = int(Sim.prof.get("  frame:hud.gd._process", 0)) + Time.get_ticks_usec() - __t

var _organic_panels: Array = []
var _membrane_time := 0.0

func _prof_process(delta: float) -> void:
	_field_models.advance()
	var reduced: bool = UIMotion.reduced()
	# notifications wait behind the pause / result window and the Evolution window instead of
	# sticking out from under them; they do not age while hidden
	var toasts_on := true
	if _toast_box != null and _menu_overlay != null:
		toasts_on = not is_menu_open() and not _menu_overlay.visible and not _controls_overlay.visible and not _evo_open() and not _support_open()
		if touch != null and touch.gestures != null and touch.gestures.lens.visible:
			toasts_on = false
		_toast_box.visible = toasts_on
	_ui_clock += delta
	_membrane_time -= delta
	if not reduced and _membrane_time <= 0.0:
		_membrane_time = 1.0 / 20.0
		for p in _organic_panels:
			if is_instance_valid(p) and p.is_visible_in_tree():
				p.queue_redraw()
	_update_feedback(delta)
	_update_abilities_ui()
	_update_ecg_clock(delta)
	_update_vital_numbers(delta, reduced)
	_update_heart_ghost(delta, reduced)
	_chevron_clock += delta
	if _chevron_clock >= 0.066:
		_chevron_clock = 0.0
		_update_chevrons()
	for id in _vitals:
		var entry: Dictionary = _vitals[id]
		if not bool(entry.get("bad", false)):
			continue
		var value_label: Label = entry["value"]
		if reduced:
			value_label.modulate.a = 1.0
		else:
			value_label.modulate.a = 0.76 + 0.24 * (0.5 + 0.5 * sin(_ui_clock * 4.5))
	if toasts_on:
		for toast in _toasts.duplicate():
			var t: Dictionary = toast
			t["age"] = float(t["age"]) + delta
			if float(t["age"]) > float(t.get("hold", TOAST_HOLD)):
				_dismiss_toast(t, false)


## The pulse trace beats on a real-time clock at the displayed rate, so at x3 it does not turn into
## a comb while the number still says 80. A paused or stopped heart draws a flat line.
func _update_ecg_clock(delta: float) -> void:
	if sim == null or _ecg == null or sim.heart == null or sim.ended or sim.paused:
		return
	if get_tree().paused:
		return
	_ecg_clock += delta * maxf(1.0, sim.heart_bpm) / 60.0
	if _ecg_clock >= 1.0:
		_ecg_clock = fmod(_ecg_clock, 1.0)
		_ecg.beat()
		_beat_age = 0.0


## Vital numbers glide to their target instead of jumping (5 updates a second otherwise).
func _update_vital_numbers(delta: float, reduced: bool) -> void:
	var k: float = 1.0 - exp(-delta * 10.0)
	for id in _vitals:
		var entry: Dictionary = _vitals[id]
		var target: float = float(entry.get("target", 0.0))
		var shown: float = float(entry.get("shown", -1.0))
		if reduced or shown < 0.0 or absf(target - shown) < 0.5:
			shown = target
		else:
			shown = lerpf(shown, target, k)
		entry["shown"] = shown
		var n: int = int(round(shown))
		if n != int(entry.get("text_n", -999999)):
			entry["text_n"] = n
			var value_label: Label = entry["value"]
			value_label.text = str(entry.get("fmt", "%d")) % n


func _update_heart_ghost(delta: float, reduced: bool) -> void:
	if _heart_bar == null:
		return
	var v: float = _heart_bar.value
	var before: float = _heart_ghost
	if reduced or v >= _heart_ghost:
		_heart_ghost = v
		_heart_ghost_hold = 0.0
	else:
		if v < _heart_last - 0.01:
			_heart_ghost_hold = 0.3     # a fresh hit: the lost chunk lingers a moment
		if _heart_ghost_hold > 0.0:
			_heart_ghost_hold -= delta
		else:
			_heart_ghost = move_toward(_heart_ghost, v, 40.0 * delta)
	_heart_last = v
	if not is_equal_approx(before, _heart_ghost):
		_heart_bar.queue_redraw()


## The lost segment of the heart bar: a pale chunk from the fill end to where health just was.
func _draw_heart_ghost() -> void:
	if _heart_bar == null or _heart_ghost <= _heart_bar.value + 0.05:
		return
	var w: float = _heart_bar.size.x
	var x0: float = w * clampf(_heart_bar.value / 100.0, 0.0, 1.0)
	var x1: float = w * clampf(_heart_ghost / 100.0, 0.0, 1.0)
	if x1 - x0 < 0.5:
		return
	_heart_bar.draw_rect(Rect2(x0, 0.0, x1 - x0, _heart_bar.size.y), Color(1, 1, 1, 0.45))


## Coral chevrons at the screen edge point at organs bitten in the last 1.5 s that are out of view.
## Membranes are skipped (they are meant to take hits). A click on a chevron jumps the camera there.
func _update_chevrons() -> void:
	if _chevrons == null:
		return
	var marks: Array = []
	var w = _world()
	if sim != null and not sim.ended and w != null and _menu_kind == "":
		var layer = w.get("organ_layer")
		var hits = layer.get("_hit_t") if layer != null else null
		if typeof(hits) == TYPE_DICTIONARY and not (hits as Dictionary).is_empty():
			var now: float = Time.get_ticks_msec() / 1000.0
			var xf: Transform2D = get_viewport().get_canvas_transform()
			var vr: Rect2 = get_viewport().get_visible_rect()
			# the markers ride a frame inside the HUD: 40 px from the sides, under the vitals strip
			# and above the build palette, so no panel covers them
			var inner := Rect2(vr.position + Vector2(40.0, 140.0), vr.size - Vector2(80.0, 140.0 + 128.0))
			var mid: Vector2 = inner.get_center()
			for organ in sim.organs:
				var o: Organ = organ
				if o.has_role("wall"):
					continue
				var since: float = now - float((hits as Dictionary).get(o.id, -100.0))
				if since > 1.5 or since < 0.0:
					continue
				var sp: Vector2 = xf * o.center()
				if vr.grow(-8.0).has_point(sp):
					continue
				var d: Vector2 = sp - mid
				if d.length() < 1.0:
					continue
				var kx: float = (inner.size.x * 0.5) / maxf(0.001, absf(d.x))
				var ky: float = (inner.size.y * 0.5) / maxf(0.001, absf(d.y))
				var pos: Vector2 = _chevron_avoid(mid + d * minf(kx, ky), kx > ky, mid)
				var mark := {"pos": pos, "dir": d.normalized(), "k": 1.0 - since / 1.5, "heart": o.is_heart(), "id": o.id}
				# one chevron per spot: the freshest (or the heart) wins
				var merged := false
				for m in marks:
					if (m["pos"] as Vector2).distance_to(pos) < 44.0:
						merged = true
						if mark["heart"] or float(mark["k"]) > float(m["k"]):
							m.merge(mark, true)
						break
				if not merged and marks.size() < 6:
					marks.append(mark)
	_chevrons.set_marks(marks)


## A marker that lands under a side panel (wave panel, abilities, inspector) slides along its edge
## past the panel. `on_top_bottom` = it sits on the top or bottom edge of the marker frame.
func _chevron_avoid(pos: Vector2, on_top_bottom: bool, mid: Vector2) -> Vector2:
	for p in [_wave_box, _ability_box, _inspector_panel, tactical.radar if tactical != null else null]:
		var panel: Control = p
		if panel == null or not panel.is_visible_in_tree():
			continue
		var r: Rect2 = panel.get_global_rect().grow(18.0)
		if not r.has_point(pos):
			continue
		if on_top_bottom:
			pos.x = r.end.x if r.get_center().x < mid.x else r.position.x
		else:
			pos.y = r.end.y if r.get_center().y < mid.y else r.position.y
	return pos


func _update_feedback(delta: float) -> void:
	var reduced: bool = bool(Game.settings.get("reduced_motion", false))
	_beat_age += delta
	if _vignette != null and sim != null and sim.heart != null:
		var ratio: float = 0.0
		if sim.heart.max_hp > 0.0:
			ratio = clampf(sim.heart.hp / sim.heart.max_hp, 0.0, 1.0)
		var danger: float = 0.0
		if ratio < 0.4:
			danger = clampf((0.4 - ratio) / 0.4, 0.0, 1.0)
		var pulse: float = 1.0
		if not reduced:
			pulse = 0.78 + 0.22 * exp(-_beat_age * 6.0)
		_vignette.set_strength(danger * pulse)
	if _fever_vignette != null and sim != null:
		var fever_state: Dictionary = sim.ability_state.get("fever", {})
		var fever_left: float = maxf(0.0, float(fever_state.get("active", 0.0)))
		if fever_left > 0.0:
			var warmth: float = 0.15
			if not reduced:
				warmth = 0.12 + 0.09 * (0.5 + 0.5 * sin(_ui_clock * 2.8))
			var fade: float = clampf(fever_left / 2.0, 0.0, 1.0)
			_fever_vignette.set_strength(warmth * fade)
		else:
			_fever_vignette.set_strength(0.0)
	if _countdown_chip != null and _countdown_chip.visible:
		_countdown_chip.modulate.a = 1.0 if reduced else 0.72 + 0.28 * (0.5 + 0.5 * sin(_ui_clock * 4.2))
	if _wave_banner == null or not _wave_banner.visible or _banner_age < 0.0:
		return
	_banner_age += delta
	if _banner_age >= BANNER_HOLD:
		_banner_age = -1.0
		_fade_out_banner()
	if _banner_warning.visible and not reduced:
		_banner_warning.modulate.a = 0.62 + 0.38 * (0.5 + 0.5 * sin(_ui_clock * 7.0))
		var swell: float = 1.0 + 0.014 * (0.5 + 0.5 * sin(_ui_clock * 6.2))
		_wave_banner.scale = Vector2(swell, swell) * _banner_zoom
	else:
		_banner_warning.modulate.a = 1.0
		_wave_banner.scale = Vector2.ONE * _banner_zoom


# ------------------------------------------------------------------ active abilities

func _update_abilities_ui() -> void:
	if sim == null:
		return
	var reduced: bool = bool(Game.settings.get("reduced_motion", false))
	for id in _ability_buttons:
		var key := str(id)
		var button = _ability_buttons[id]
		var state: Dictionary = sim.ability_state.get(key, {})
		button.reduced = reduced
		button.set_state(
			maxf(0.0, float(state.get("cd", 0.0))),
			maxf(0.01, float(button.cd_max)),
			maxf(0.0, float(state.get("active", 0.0))),
			maxf(0.01, float(button.active_max)),
			not sim.ended and sim.can_use_ability(key) == "")


func _on_ability_hover() -> void:
	if _ui_clock - _last_hover_sfx >= HOVER_THROTTLE:
		_last_hover_sfx = _ui_clock
		Audio.play_sfx("hover")


func _on_ability_pressed(id: String) -> void:
	_try_use_ability(id)


func _try_use_ability(id: String) -> void:
	if sim == null or sim.ended:
		return
	var reason: String = sim.can_use_ability(id)
	if reason == "":
		# a cast is silent here: Audio plays fever_on / antibiotic on sim.ability_used
		if not sim.use_ability(id):
			_add_toast(Loc.t("E_UNKNOWN"), "bad", 2.2)
			Audio.play_sfx("error")
		return
	_add_toast(Loc.t(reason), "bad", 2.2)
	Audio.play_sfx("error")


func _on_ability_used(id: String) -> void:
	if id != "antibiotic" or _flash == null:
		return
	if _flash_tween != null and _flash_tween is Tween and (_flash_tween as Tween).is_valid():
		(_flash_tween as Tween).kill()
	var reduced: bool = bool(Game.settings.get("reduced_motion", false))
	_flash.visible = true
	_flash.modulate.a = 1.0
	var tween := create_tween()
	tween.tween_property(_flash, "modulate:a", 0.0, 0.15 if reduced else 0.4) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_callback(_hide_flash)
	_flash_tween = tween


func _hide_flash() -> void:
	if _flash != null:
		_flash.visible = false


# ------------------------------------------------------------------ pause / settings / game over

## Alt+Tab, the Steam overlay or a Steam Deck going to sleep pauses the game.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and OS.has_feature("android"):
		TouchGestures.back()
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		if is_instance_valid(touch) and touch.is_open():
			touch.close_sheet()
		if is_instance_valid(sim) and not sim.ended and OS.get_cmdline_user_args().is_empty() and is_instance_valid(_menu_content):
			# The intro and Evolution already pause the simulation and draw
			# above the HUD. A second menu would be hidden under them.
			if _menu_kind == "" and get_parent().get_node_or_null("WardIntro") == null and not _evo_open():
				_open_pause_menu()
			if not checkpoint():
				_add_toast(Loc.t("HUD_SAVE_FAILED"), "bad")


func _open_pause_menu() -> void:
	if sim == null or sim.ended:
		return
	if scope != null and scope.is_open:
		scope.close(false)
	if _map_open():
		tactical.close(false)
	if _controls_open:
		_toggle_controls(false)   # folded away silently: the pause window's open sound covers it
	get_tree().paused = true
	var was_open: bool = _menu_kind != ""
	_menu_kind = "pause"
	_confirming = false
	_menu_overlay.visible = true
	_tooltip_panel.visible = false
	_tooltip_id = ""
	_show_pause_content()
	if not was_open:
		# the window powers on like a monitor (a thin line unfolding), the dim fades in (and
		# UIMotion plays panel_open)
		UIMotion.open(_menu_panel, _menu_shade)


func _close_menu() -> void:
	if _confirming:
		_show_pause_content()
		return
	if _menu_kind == "gameover" or _menu_kind == "":
		return
	_menu_kind = ""
	_confirming = false
	get_tree().paused = false
	# UIMotion plays panel_close (Resume key or Esc alike)
	UIMotion.close(_menu_panel, _menu_shade, func() -> void:
		if _menu_kind == "" and is_instance_valid(_menu_overlay):
			_menu_overlay.visible = false
			_menu_panel.scale = Vector2.ONE
			_menu_panel.modulate.a = 1.0)


func _show_pause_content() -> void:
	_confirming = false
	var switching: bool = _menu_kind == "settings"
	_menu_kind = "pause"
	_clear(_menu_content)
	_save_button = null
	_load_button = null
	_pause_signal.show()
	var header := HBoxContainer.new()
	header.alignment = BoxContainer.ALIGNMENT_CENTER
	header.add_theme_constant_override("separation", 12)
	_menu_content.add_child(header)
	header.add_child(ArkArt.glyph("symbiont", 63))
	var caption := _centered_title(Loc.t("HUD_PAUSE"), 36, UITheme.TEXT)
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.add_theme_font_override("font", ArkArt.font(740))
	header.add_child(caption)
	_menu_content.add_child(_button(Loc.t("HUD_RESUME"), _close_menu, true, false))
	if sim.mode != "tutorial":
		# The lesson checkpoints itself. Practice has one slot per layout.
		_save_button = _button(Loc.t("HUD_SAVE"), _ask_save, false, false)
		_menu_content.add_child(_save_button)
		_visible_slot = _slot_header()
		_load_button = _button(_slot_label(_visible_slot), _load_game)
		_load_button.disabled = _visible_slot.is_empty()
		_menu_content.add_child(_load_button)
	if touch != null:
		_menu_content.add_child(_button(Loc.t("TOUCH_GUIDE"), touch.open_help))
	_menu_content.add_child(_button(Loc.t("HUD_SETTINGS"), _show_settings))
	# no click: the support window plays its own panel_open
	if not OS.has_feature("offline_preview"):
		_menu_content.add_child(_button(Loc.t("HUD_SUPPORT"), _open_support, false, false))
	_menu_content.add_child(_button(Loc.t("HUD_MAIN_MENU"), _leave.bind(false)))
	if not OS.has_feature("web"):
		_menu_content.add_child(_button(Loc.t("HUD_QUIT"), _quit_game))
	for control in _menu_content.get_children():
		if control is Button:
			control.custom_minimum_size.y = 49.0
			control.add_theme_font_override("font", ArkArt.font(630))
			control.add_theme_font_size_override("font_size", 19)
	if touch == null:
		_menu_content.add_child(_centered_title(Loc.t("HUD_CONTROLS_HINT"), 13, UITheme.TEXT_DIM))
	var lab := PracticeBoards.index(sim)
	if lab > 0:
		_menu_content.add_child(_centered_title(Loc.t("LAB_SLOT", [PracticeBoards.title(lab)]), 14, ArkArt.AQUA))
	elif sim.mode != "tutorial":
		var region := Loc.t("BIOME_" + MapView.biome_for(sim).to_upper())
		_menu_content.add_child(_centered_title(Loc.t("HUD_SEED_INFO", [sim.seed_value, region]), 13, UITheme.TEXT_DIM))
	if switching:
		UIMotion.refresh(_menu_content, 0.0)


## A return point never owns the wave, manual or laboratory slot.
func checkpoint() -> bool:
	if not is_instance_valid(sim) or sim.ended or not OS.get_cmdline_user_args().is_empty():
		return true
	if sim.mode == "tutorial":
		var lesson = get_parent().get_node_or_null("Tutorial")
		return lesson == null or lesson._save_progress()
	if PracticeBoards.index(sim) != 0:
		return true
	return RunFiles.write(sim, RunFiles.RETURN)


func _quit_game() -> void:
	_leave(true)


func _leave(quit: bool) -> void:
	if not is_instance_valid(sim) or sim.ended or not OS.get_cmdline_user_args().is_empty():
		_finish_leave(quit)
		return
	if PracticeBoards.index(sim) > 0:
		var slot := _slot_header()
		if _already_saved(slot):
			_finish_leave(quit)
			return
		var question := Loc.t("RUN_LAB_LEAVE", [PracticeBoards.title(PracticeBoards.index(sim))])
		if not slot.is_empty() and not _same_run(slot):
			question = Loc.t("RUN_OVERWRITE", [RunLibrary.title(slot), RunLibrary.date(slot)])
		_confirm(question, "RUN_SAVE_EXIT", _save_lab_exit.bind(quit, slot), _finish_leave.bind(quit))
	elif checkpoint():
		_finish_leave(quit)
	else:
		_confirm(Loc.t("RUN_LEAVE_FAILED"), "RUN_RETRY", _leave.bind(quit), _finish_leave.bind(quit))


func _save_lab_exit(quit: bool, slot: Dictionary) -> void:
	if _slot_header() != slot:
		_slot_changed()
	elif RunFiles.write(sim, _manual_path(), {}, true):
		_finish_leave(quit)
	else:
		_confirm(Loc.t("RUN_LEAVE_FAILED"), "RUN_RETRY", _save_lab_exit.bind(quit, slot), _finish_leave.bind(quit))


func _finish_leave(quit: bool) -> void:
	if quit:
		ArkShutdown.request(get_tree())
	else:
		Game.go_to_menu()


## The support window (letters to the developer, Supporter chat) opens over the pause menu with
## the same power-on motion; it counts as a menu while it is up.
func _open_support() -> void:
	if OS.has_feature("offline_preview") or _support_open():
		return
	var was_paused: bool = sim.paused
	sim.paused = true
	var cover := Control.new()
	cover.name = "SupportCover"
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(cover)
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.0, 0.0, 0.55)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_STOP
	cover.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cover.add_child(center)
	var panel := SupportPanel.new()
	panel.closed.connect(func() -> void:
		if not is_instance_valid(cover) or cover.has_meta("closing"):
			return
		cover.set_meta("closing", true)
		if sim != null and _menu_kind == "":
			sim.paused = was_paused
		UIMotion.close(panel, shade, cover.queue_free))
	center.add_child(panel)
	UIMotion.open(panel, shade)   # plays panel_open; the close above plays panel_close
	panel.focus_first.call_deferred()


func _show_settings() -> void:
	_menu_kind = "settings"
	_menu_overlay.visible = true
	_show_settings_content()
	UIMotion.refresh(_menu_content, 0.0)


## Settings (× or Esc) back to the pause page: the window stays up, so a click, not panel_close
## (the settings panel itself no longer clicks on close).
func _back_to_pause() -> void:
	Audio.play_sfx("click")
	_show_pause_content()


func _show_settings_content() -> void:
	_pause_signal.hide()
	_menu_kind = "settings"
	_clear(_menu_content)
	# the full settings panel from the main menu (display, accessibility, assist...) when available
	if ResourceLoader.exists("res://scripts/ui/settings_panel.gd"):
		var panel = load("res://scripts/ui/settings_panel.gd").new()
		panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
		_menu_content.add_child(panel)
		if panel.has_signal("closed"):
			panel.closed.connect(_back_to_pause)
		return
	_menu_content.add_child(_centered_title(Loc.t("HUD_SETTINGS"), 26, UITheme.TEXT))
	var language_row := HBoxContainer.new()
	language_row.add_theme_constant_override("separation", 12)
	_menu_content.add_child(language_row)
	var language_label := _label(Loc.t("HUD_LANGUAGE"), 16, UITheme.TEXT)
	language_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	language_row.add_child(language_label)
	language_row.add_child(_button(Loc.t("HUD_SWITCH_LANGUAGE"), _toggle_language))
	_add_volume_slider("HUD_VOLUME_MASTER", "vol_master")
	_add_volume_slider("HUD_VOLUME_MUSIC", "vol_music")
	_add_volume_slider("HUD_VOLUME_SFX", "vol_sfx")
	_menu_content.add_child(_button(Loc.t("HUD_BACK"), _show_pause_content))


func _add_volume_slider(label_key: String, setting_key: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	_menu_content.add_child(row)
	var label := _label(Loc.t(label_key), 16, UITheme.TEXT)
	label.custom_minimum_size.x = 135.0
	row.add_child(label)
	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 1.0
	slider.step = 0.01
	slider.custom_minimum_size = Vector2(210.0, 24.0)
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.value = float(Game.settings.get(setting_key, 0.8))
	slider.value_changed.connect(_on_volume_changed.bind(setting_key))
	row.add_child(slider)


func _on_volume_changed(value: float, setting_key: String) -> void:
	Game.set_setting(setting_key, value)


func _toggle_language() -> void:
	var next_language := "en" if Loc.lang == "ru" else "ru"
	Game.set_setting("lang", next_language)


## Save answers inside the pause card (the toast column is hidden behind it): the key says
## "Saved" for a moment and the Load key shows the new slot.
func _save_game() -> void:
	if _confirming:
		_show_pause_content()
	# A second click while paused must not replace the recovery file
	# with another copy of the exact same moment.
	var ok := _already_saved(_slot_header()) or RunFiles.write(sim, _manual_path(), {}, true)
	if ok:
		_own_manual = FileAccess.get_sha256(_manual_path())
	Audio.play_sfx("notify_good" if ok else "notify_bad")
	if _save_button == null or not is_instance_valid(_save_button) or _menu_kind != "pause":
		_add_toast(Loc.t("HUD_SAVE_OK") if ok else Loc.t("HUD_SAVE_FAILED"), "good" if ok else "bad")
		return
	var b: Button = _save_button
	b.text = Loc.t("HUDP_SAVED_INLINE") if ok else Loc.t("HUD_SAVE_FAILED")
	b.disabled = true
	var tw := b.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_interval(1.5)
	tw.tween_callback(func() -> void:
		if is_instance_valid(b):
			b.text = Loc.t("HUD_SAVE")
			b.disabled = false)
	if _load_button != null and is_instance_valid(_load_button):
		_visible_slot = _slot_header()
		_load_button.text = _slot_label(_visible_slot)
		_load_button.disabled = _visible_slot.is_empty()


var _pace_label: Label
var _hp_title: Label

func _manual_path() -> String:
	var lab := PracticeBoards.index(sim)
	return PracticeBoards.slot(lab) if lab > 0 else SAVE_PATH


func _slot_header() -> Dictionary:
	return RunLibrary.inspect(_manual_path(), PracticeBoards.index(sim))


func _slot_label(slot: Dictionary) -> String:
	if slot.is_empty():
		return Loc.t("HUD_LOAD")
	var t := RunLibrary.date(slot).right(5)
	var action := Loc.t("RUN_COPY" if slot.backup else "HUD_LOAD")
	return "%s  ·  %s  ·  %s" % [action, RunLibrary.title(slot), t]


func _same_run(slot: Dictionary) -> bool:
	# Two games on a fixed campaign map or practice layout have the same
	# seed, difficulty and level. Only trust the file actually loaded or
	# written by this world. Imported runs must confirm any replacement.
	return not _own_manual.is_empty() and not slot.backup and FileAccess.get_sha256(slot.path) == _own_manual


func _already_saved(slot: Dictionary) -> bool:
	if slot.is_empty() or not _same_run(slot):
		return false
	var state: Dictionary = sim.to_save()
	state.saved_msec = int(slot.stamp)
	return JSON.stringify(state, "", true, true).sha256_text() == _own_manual


func _ask_save() -> void:
	var slot := _slot_header()
	if not slot.is_empty() and (not _same_run(slot) or slot.backup or sim.time < float(slot.data.get("time", 0))):
		_confirm(Loc.t("RUN_OVERWRITE", [RunLibrary.title(slot), RunLibrary.date(slot)]),
			"HUD_SAVE", _save_checked.bind(slot))
	else:
		_save_game()


func _save_checked(slot: Dictionary) -> void:
	if _slot_header() == slot:
		_save_game()
	else:
		_slot_changed()


func _load_game() -> void:
	var slot := _slot_header()
	if slot.is_empty() or slot != _visible_slot:
		_slot_changed()
		return
	if slot.backup or not _same_run(slot):
		var message := Loc.t("RUN_RECOVERED") if slot.backup else Loc.t("HUDP_LOAD_CONFIRM", [RunLibrary.title(slot)])
		_confirm(message, "HUDP_LOAD_YES", _do_load.bind(slot))
	else:
		_do_load(slot)


func _do_load(slot: Dictionary) -> void:
	if not RunLibrary.resume(slot):
		_slot_changed()


func _slot_changed() -> void:
	_show_pause_content()
	_add_toast(Loc.t("RUN_CHANGED"), "warn")
	Audio.play_sfx("error")


## Replace the pause actions while asking so a double tap cannot bypass
## confirmation or overflow the screen. Escape and Back always cancel.
func _confirm(question: String, yes: String, accept: Callable, discard: Callable = Callable()) -> void:
	if _menu_kind != "pause":
		_open_pause_menu()
	_confirming = true
	_clear(_menu_content)
	_save_button = null
	_load_button = null
	var message := _centered_title(question, 19, UITheme.WARN)
	message.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	message.custom_minimum_size.x = 392.0
	_menu_content.add_child(message)
	_menu_content.add_child(_button(Loc.t(yes), accept, true))
	if discard.is_valid():
		_menu_content.add_child(_button(Loc.t("RUN_DISCARD"), discard))
	var cancel := _button(Loc.t("HUDP_LOAD_NO"), _show_pause_content)
	_menu_content.add_child(cancel)
	for control in _menu_content.get_children():
		if control is Button:
			control.custom_minimum_size.y = 56.0
			control.focus_mode = Control.FOCUS_ALL
	cancel.grab_focus()


func _on_game_over(victory: bool) -> void:
	if OS.get_cmdline_user_args().is_empty() and PracticeBoards.index(sim) == 0:
		RunFiles.clear_matching(RunFiles.RETURN, sim)
	_last_victory = victory
	var was_menu: bool = _menu_kind != ""
	_pause_signal.hide()
	_menu_kind = "gameover"
	_confirming = false
	_menu_overlay.visible = true
	_goal_panel.visible = false
	if _countdown_chip != null:
		_countdown_chip.visible = false
	_tooltip_panel.visible = false
	_tooltip_id = ""
	_controls_open = false
	_controls_overlay.visible = false
	if _chevrons != null:
		_chevrons.set_marks([])
	if _confetti != null and is_instance_valid(_confetti):
		_confetti.queue_free()
	var reduced: bool = UIMotion.reduced()
	# defeat: the window's own heartbeat stops (a flat red trace in the bottom bezel)
	var wb := _menu_panel.get_theme_stylebox("panel") as MonitorBox
	if wb != null:
		wb.flatline = not victory
	# the backdrop comes first (shade, painting), the card follows once they are half in
	if not was_menu:
		_menu_shade.modulate.a = 0.0
	var bt := create_tween()
	bt.tween_property(_menu_shade, "modulate:a", 1.0, 0.3)
	var splash_path := "res://assets/branding/splash_victory.png" if victory else "res://assets/branding/splash_defeat.png"
	if ResourceLoader.exists(splash_path):
		var splash := TextureRect.new()
		splash.texture = load(splash_path)
		splash.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		splash.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		splash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		splash.mouse_filter = Control.MOUSE_FILTER_IGNORE
		splash.modulate.a = 0.0
		_menu_overlay.add_child(splash)
		_menu_overlay.move_child(splash, 1)   # above the shade, behind the result card
		create_tween().tween_property(splash, "modulate:a", 1.0, 0.9)
	if victory and not reduced:
		_confetti = Widgets.Petals.new()
		_menu_overlay.add_child(_confetti)
		_menu_overlay.move_child(_confetti, 1)  # above the shade, behind the result card
	_menu_panel.scale = Vector2.ONE
	_menu_panel.modulate.a = 0.0
	_result_animated = false
	_show_gameover_content(true)
	var ct := create_tween()
	ct.tween_interval(0.1 if reduced else 0.35)
	ct.tween_callback(_reveal_result_card)


func _reveal_result_card() -> void:
	if _menu_kind != "gameover" or not is_instance_valid(_menu_panel):
		return
	# a pause-menu close that was still folding the window (death right after unpausing) may have
	# left it squashed: the fades below do not touch the scale
	_menu_panel.scale = Vector2.ONE
	if UIMotion.reduced():
		create_tween().tween_property(_menu_panel, "modulate:a", 1.0, 0.2)
	elif _last_victory:
		UIMotion.open(_menu_panel, null, false)   # silent: the victory stinger is still ringing
	else:
		# a loss does not power on: a slow, quiet fade
		create_tween().tween_property(_menu_panel, "modulate:a", 1.0, 0.5).set_trans(Tween.TRANS_SINE)


var _result_stat_rows: Array = []   # [label, final value, "int"|"time"] counted up on the card

## The result card. With `animate` (only the first build after game over) it plays once: stars land,
## then the DNA counts up with its receipt while the numbers count, achievements pop, buttons last.
## A click, Enter or Space jumps to the end. Language changes rebuild it in its final state.
func _show_gameover_content(animate: bool = false) -> void:
	_kill_result_anim()
	_clear(_menu_content)
	animate = animate and not _result_animated and not UIMotion.reduced()
	_result_animated = true
	_result_stat_rows = []
	var victory: bool = _last_victory
	var mr: Dictionary = sim.meta_result
	var ward: bool = sim.level_id != "" and sim.level_id != "ark_heart"
	var title := Loc.t("HUD_VICTORY") if victory else Loc.t("HUD_DEFEAT")
	if ward:
		title = Loc.t("HUD_WARD_CURED", [Loc.field(sim.level, "name")]) if victory else Loc.t("HUD_WARD_LOST", [Loc.field(sim.level, "name")])
	var color := UITheme.GOOD if victory else UITheme.BAD
	_menu_content.add_child(_centered_title(title, 30, color))
	# the rating comes first, right under the title
	var stars = null
	var hint: Label = null
	if victory:
		stars = Widgets.Stars.new()
		var count: int = int(mr.get("stars", 0)) if sim.level_id != "" else _star_rating()
		stars.count = count
		stars.max_count = 3
		if sim.level_id != "":
			stars.new_from = clampi(count - int(mr.get("new_stars", 0)), 0, count)
			stars.best = maxi(count, Meta.level_stars(sim.level_id))
		else:
			# no star record outside the wards: the stars still pop, but carry no "new" tag
			stars.new_from = 0
			stars.best = count
			stars.tag_new = false
		stars.animate = animate
		stars.custom_minimum_size = Vector2(240.0, 70.0)
		stars.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		stars.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_menu_content.add_child(stars)
		if sim.mode == "campaign" and sim.level_id != "":
			# why this many: the heart's health against the star thresholds
			hint = _centered_title(_stars_hint(count), 13, UITheme.TEXT_DIM)
			_menu_content.add_child(hint)
	var subtitle := Loc.t("HUD_VICTORY_SUB") if victory else Loc.t("HUD_DEFEAT_SUB")
	if ward:
		subtitle = Loc.t("HUD_WARD_CURED_SUB") if victory else Loc.t("HUD_WARD_LOST_SUB")
	var sub_label := _centered_title(subtitle, 15, UITheme.TEXT_DIM)
	sub_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_label.custom_minimum_size.x = 420.0
	_menu_content.add_child(sub_label)
	# the DNA reward (amber, a helix, counted up) with where it came from
	var t_dna: float = 0.0
	if animate:
		t_dna = float(stars.landed_time()) if stars != null else 0.6
	# a loss has no count-ups: the numbers are simply there, the keys come once the card is in
	var count_up: bool = animate and victory
	var dna_w = null
	if not mr.is_empty():
		var amount: int = int(mr.get("dna", 0))
		if amount > 0:
			dna_w = Widgets.DnaReward.new()
			dna_w.amount = amount
			dna_w.rows = _dna_rows(mr)
			dna_w.total = Meta.dna()
			dna_w.total_text = Loc.t("HUDP_DNA_TOTAL_CHIP", [Meta.dna()])
			dna_w.animate = animate and victory
			dna_w.start_delay = t_dna
			dna_w.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
			_menu_content.add_child(dna_w)
		elif Meta.dna() > 0:
			_menu_content.add_child(_centered_title(Loc.t("HUDP_DNA_TOTAL_CHIP", [Meta.dna()]), 13, UITheme.AMBER))
	var t_end: float = t_dna + 0.6 if victory else 0.6
	if dna_w != null and animate:
		t_end = maxf(t_end, float(dna_w.end_time()))
	# achievements earned in this run (filled in once the tracker has booked the game-over ones)
	_result_medals = VBoxContainer.new()
	_result_medals.alignment = BoxContainer.ALIGNMENT_CENTER
	_result_medals.add_theme_constant_override("separation", 4)
	_result_medals.visible = false
	_menu_content.add_child(_result_medals)
	_result_medal_delay = t_end + 0.1 if animate else 0.0
	_add_result_medals.call_deferred(animate)
	# the numbers: rows that are 0 are left out (kills and time always stay)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	grid.custom_minimum_size.x = 340.0
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 3)
	_menu_content.add_child(grid)
	_result_stat(grid, "HUD_STAT_KILLS", int(sim.stats.get("kills", 0)), "int", count_up)
	for pair in [["HUD_STAT_ORGANS_BUILT", "organs_built"], ["HUD_STAT_ORGANS_LOST", "organs_lost"],
			["HUD_STAT_RUPTURES", "ruptures"], ["HUD_STAT_PATHOGENS", "pathogens_caught"]]:
		var v: int = int(sim.stats.get(str(pair[1]), 0))
		if v > 0:
			_result_stat(grid, str(pair[0]), v, "int", count_up)
	var wave_no: int = int(sim.stats.get("max_wave", 0))
	var waves = _wave_system()
	if waves != null and "wave" in waves:
		wave_no = maxi(wave_no, int(waves.wave))
	var total: int = int(waves.total_waves) if waves != null and "total_waves" in waves else 0
	if sim.mode == "campaign" and total > 0:
		_add_result_stat(grid, "HUD_STAT_WAVE", "%d / %d" % [total if victory else mini(wave_no, total), total])
	elif wave_no > 0:
		_result_stat(grid, "HUD_STAT_WAVE", wave_no, "int", count_up)
	_result_stat(grid, "HUD_STAT_TIME", int(floor(sim.time)), "time", count_up)
	_add_result_stat(grid, "HUD_STAT_DIFFICULTY", Loc.t(_difficulty_key()))
	var spacer := Control.new()
	spacer.custom_minimum_size.y = 12.0
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_menu_content.add_child(spacer)
	_result_buttons = HBoxContainer.new()
	_result_buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	_result_buttons.add_theme_constant_override("separation", 12)
	if sim.level_id != "":
		var nxt: String = _next_level_id()
		var has_next: bool = victory and nxt != ""
		if has_next:
			_result_buttons.add_child(_result_button("HUD_NEXT_LEVEL", Game.start_level.bind(nxt, sim.difficulty), true))
		_result_buttons.add_child(_result_button("HUD_PLAY_AGAIN", _restart_game, not victory))
		_result_buttons.add_child(_result_button("HUD_TO_MAP", Game.go_to_campaign_map, victory and not has_next))
	else:
		_result_buttons.add_child(_result_button("HUD_PLAY_AGAIN", _restart_game, true))
		_result_buttons.add_child(_result_button("HUD_TO_MENU", Game.go_to_menu))
	_menu_content.add_child(_result_buttons)
	if not animate:
		return
	# --- the one-time show
	_result_anim_active = true
	if stars != null:
		_result_finishers.append(Callable(stars, "finish"))
	if dna_w != null:
		_result_finishers.append(Callable(dna_w, "finish"))
	_result_tween = create_tween().set_parallel()
	if hint != null and stars != null:
		hint.modulate.a = 0.0
		_result_tween.tween_property(hint, "modulate:a", 1.0, 0.3).set_delay(float(stars.landed_time()))
		var h: Label = hint
		_result_finishers.append(func() -> void:
			if is_instance_valid(h):
				h.modulate.a = 1.0)
	for row in _result_stat_rows:
		var lab: Label = row[0]
		var final_v: float = float(row[1])
		var as_time: bool = str(row[2]) == "time"
		var setter := func(v: float) -> void:
			if is_instance_valid(lab):
				lab.text = _format_minutes(v) if as_time else str(int(round(v)))
		_result_tween.tween_method(setter, 0.0, final_v, 0.6).set_delay(t_dna) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_result_buttons.modulate.a = 0.0
	for b in _result_buttons.get_children():
		(b as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	_result_tween.tween_property(_result_buttons, "modulate:a", 1.0, 0.2).set_delay(t_end + 0.15)
	_result_tween.chain().tween_callback(_end_result_anim)


func _result_button(key: String, callback: Callable, primary: bool = false) -> Button:
	var b := _button(Loc.t(key), callback, primary)
	b.custom_minimum_size = Vector2(170.0, 42.0)
	return b


## A stat row whose number counts up from 0 during the show.
func _result_stat(grid: GridContainer, key: String, value: int, kind: String, animate: bool) -> void:
	var final_text: String = _format_minutes(float(value)) if kind == "time" else str(value)
	var lab := _add_result_stat(grid, key, final_text)
	if animate:
		lab.text = _format_minutes(0.0) if kind == "time" else "0"
		_result_stat_rows.append([lab, value, kind])


func _kill_result_anim() -> void:
	if _result_tween != null and _result_tween.is_valid():
		_result_tween.kill()
	_result_tween = null
	_result_finishers = []
	_result_anim_active = false


## Jump the card to its final state (a click, Enter or Space during the show).
func _finish_result_anim() -> void:
	if not _result_anim_active:
		return
	if _result_tween != null and _result_tween.is_valid():
		_result_tween.kill()
	for f in _result_finishers:
		var c: Callable = f
		if c.is_valid():
			c.call()
	for row in _result_stat_rows:
		var lab = row[0]
		if is_instance_valid(lab):
			(lab as Label).text = _format_minutes(float(row[1])) if str(row[2]) == "time" else str(int(row[1]))
	_end_result_anim()


func _end_result_anim() -> void:
	_result_anim_active = false
	_result_finishers = []
	if _result_buttons != null and is_instance_valid(_result_buttons):
		_result_buttons.modulate.a = 1.0
		for b in _result_buttons.get_children():
			(b as Control).mouse_filter = Control.MOUSE_FILTER_STOP


func _on_menu_panel_input(event: InputEvent) -> void:
	if _menu_kind != "gameover" or not _result_anim_active:
		return
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
		_finish_result_anim()
		_menu_panel.accept_event()


## "The heart kept 72%. Next star from 85%" (or "...: flawless" with all three).
func _stars_hint(count: int) -> String:
	var ratio: float = 0.0
	if sim.heart != null:
		ratio = clampf(sim.heart.hp / maxf(sim.heart.max_hp, 1.0), 0.0, 1.0)
	var pct: int = int(round(ratio * 100.0))
	var th: Array = Meta.campaign.get("stars_hp", [0.0, 0.5, 0.85])
	if count >= 3 or count >= th.size():
		return Loc.t("HUDP_STARS_PERFECT", [pct])
	return Loc.t("HUDP_STARS_NEXT", [pct, int(round(float(th[maxi(0, count)]) * 100.0))])


## Where the DNA came from: the ward reward, the first clear, new stars, the Genome multiplier.
## "at" = the share of the count at which the row fades in.
func _dna_rows(mr: Dictionary) -> Array:
	var parts: Array = []
	if sim.mode == "campaign" and sim.level_id != "":
		var l: Dictionary = Meta.level(sim.level_id)
		if bool(mr.get("victory", false)):
			parts.append([Loc.t("HUDP_DNA_ROW_CLEAR"), float(l.get("reward", 3))])
			if bool(mr.get("first", false)):
				parts.append([Loc.t("HUDP_DNA_ROW_FIRST"), float(l.get("first_bonus", 0))])
			var ns: int = int(mr.get("new_stars", 0))
			if ns > 0:
				parts.append([Loc.t("HUDP_DNA_ROW_STARS", [ns]), float(ns) * float(Meta.campaign.get("star_bonus", 1))])
		else:
			var wd: int = int(sim.stats.get("max_wave", 0))
			parts.append([Loc.t("HUDP_DNA_ROW_WAVES", [wd]), floor(float(wd) * float(Meta.campaign.get("defeat_dna_per_wave", 0.5)))])
	elif sim.mode == "endless":
		var we: int = int(sim.stats.get("max_wave", 0))
		parts.append([Loc.t("HUDP_DNA_ROW_WAVES", [we]), floor(float(we) / 3.0)])
	var raw: float = 0.0
	for p in parts:
		raw += float(p[1])
	var rows: Array = []
	var run: float = 0.0
	for p in parts:
		if float(p[1]) <= 0.0:
			continue
		run += float(p[1])
		rows.append({"name": str(p[0]), "value": "+" + UITheme.trim_num(float(p[1]), 1), "at": run / maxf(raw, 0.001)})
	var gain: float = Meta.dna_gain()
	if gain > 1.001 and not rows.is_empty():
		rows.append({"name": Loc.t("HUDP_DNA_ROW_GENOME"), "value": "×" + UITheme.trim_num(gain, 2), "at": 1.0})
	return rows


## Achievements unlocked in this run, as small gold medals on the card (the corner toast is
## skipped for unlocks that happen at the end, so they are celebrated here instead).
func _add_result_medals(animate: bool) -> void:
	if _result_medals == null or not is_instance_valid(_result_medals) or _menu_kind != "gameover":
		return
	if _result_medals.get_child_count() > 0:
		return   # two card builds in one frame queue two calls: the row is filled once
	var w = _world()
	if w == null:
		return
	var tracker = w.get_node_or_null("Achievements")
	if tracker == null:
		return
	var ids = tracker.get("session_unlocked")
	if typeof(ids) != TYPE_ARRAY or (ids as Array).is_empty():
		return
	var all: Array = ids
	var list: Array = all.slice(maxi(0, all.size() - 4))
	var defs = tracker.get("_defs")
	_result_medals.visible = true
	var head := _centered_title(Loc.t("HUDP_ACH_EARNED"), 13, UITheme.AMBER)
	_result_medals.add_child(head)
	if animate and _result_anim_active:
		# the caption arrives with the first medal, not before it
		head.modulate.a = 0.0
		var ht := head.create_tween()
		ht.tween_interval(_result_medal_delay)
		ht.tween_property(head, "modulate:a", 1.0, 0.25)
		_result_finishers.append(func() -> void:
			if is_instance_valid(head):
				head.modulate.a = 1.0)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 18)
	_result_medals.add_child(row)
	var i := 0
	for id in list:
		var d: Dictionary = {}
		if typeof(defs) == TYPE_DICTIONARY:
			var raw = (defs as Dictionary).get(str(id), {})
			if typeof(raw) == TYPE_DICTIONARY:
				d = raw
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", 6)
		var m = Widgets.Medal.new()
		m.award_id = str(id)
		m.kind = StarArt.ach_icon(str(id), str(d.get("icon", "star")))
		m.custom_minimum_size = Vector2(40.0, 40.0)
		m.animate = animate and _result_anim_active
		m.delay = _result_medal_delay + 0.15 * float(i)
		item.add_child(m)
		var name_l := _label(Loc.field(d, "name"), 12, UITheme.TEXT)
		name_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		item.add_child(name_l)
		row.add_child(item)
		if m.animate:
			_result_finishers.append(Callable(m, "finish"))
			name_l.modulate.a = 0.0
			var nt := name_l.create_tween()
			nt.tween_interval(m.delay + 0.3)
			nt.tween_property(name_l, "modulate:a", 1.0, 0.25)
			_result_finishers.append(func() -> void:
				if is_instance_valid(name_l):
					name_l.modulate.a = 1.0)
		i += 1


## The next main-line ward after this one; after a side ward, the first open unwon ward.
func _next_level_id() -> String:
	var i: int = Meta.level_index(sim.level_id)
	if i < 0:
		return ""
	if not bool(sim.level.get("side", false)):
		for q in range(i + 1, Meta.levels.size()):
			var l: Dictionary = Meta.levels[q]
			if bool(l.get("side", false)):
				continue
			var id := str(l["id"])
			return id if Meta.level_unlocked(id) else ""
		return ""
	var nxt: String = Meta.next_level_id()
	return nxt if nxt != sim.level_id and Meta.level_unlocked(nxt) and not Meta.level_won(nxt) else ""


func _add_result_stat(grid: GridContainer, key: String, value: String) -> Label:
	var label := _label(key, 14, UITheme.TEXT_DIM)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(label)
	var amount := _label(value, 14, UITheme.TEXT)
	amount.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	grid.add_child(amount)
	return amount


## Non-ward runs use the same heart thresholds as the wards (at least one star for a win).
func _star_rating() -> int:
	if sim == null or sim.heart == null or sim.heart.max_hp <= 0.0:
		return 1
	var ratio: float = clampf(sim.heart.hp / sim.heart.max_hp, 0.0, 1.0)
	return maxi(1, Meta.stars_for(ratio))


## One source of difficulty names: the menus' MENU_DIFF_* keys.
func _difficulty_key() -> String:
	var value := "normal"
	if sim != null and str(sim.difficulty) != "":
		value = str(sim.difficulty)
	return "MENU_DIFF_" + value.to_upper()


func _format_minutes(seconds: float) -> String:
	var total: int = maxi(0, int(floor(seconds)))
	return "%02d:%02d" % [int(total / 60), total % 60]


func _restart_game() -> void:
	var lab := PracticeBoards.index(sim)
	if lab > 0:
		if not PracticeBoards.start(lab, sim.difficulty):
			sim.notify.emit(Loc.t("LAB_ERROR"), "warn")
	elif sim.level_id != "":
		Game.start_level(sim.level_id, sim.difficulty)
	else:
		Game.start_game(sim.mode)


# ------------------------------------------------------------------ input

func _unhandled_input(event: InputEvent) -> void:
	if sim == null or _lab != null:
		return
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return
		# the support window handles its own keys (Esc closes it); nothing leaks to the game
		if _support_open():
			return
		if _menu_kind == "gameover" and _result_anim_active and key.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]:
			_finish_result_anim()
			get_viewport().set_input_as_handled()
			return
		if key.keycode == KEY_F8 and not _text_focused():
			_open_support()
			get_viewport().set_input_as_handled()
			return
		var wants_help: bool = key.keycode == KEY_F1 or (key.unicode == 63 \
			and not key.ctrl_pressed and not key.alt_pressed and not key.meta_pressed)
		if wants_help and _menu_kind == "":
			_toggle_controls()
			get_viewport().set_input_as_handled()
			return
		if key.keycode >= 32 and key.keycode <= 126 and not key.ctrl_pressed \
				and not key.alt_pressed and not key.meta_pressed:
			var letter := String.chr(key.keycode).to_upper()
			if _ability_keys.has(letter) and not is_menu_open() and not _controls_open \
					and not sim.ended and not _text_focused():
				_try_use_ability(str(_ability_keys[letter]))
				get_viewport().set_input_as_handled()
				return
		if key.keycode == KEY_ESCAPE:
			if _controls_open:
				_toggle_controls()
				get_viewport().set_input_as_handled()
				return
			var had_pin := has_pin()
			clear_pin()
			_update_inspector()
			if had_pin and _menu_kind == "" and _build_tool().selected == "":
				get_viewport().set_input_as_handled()
				return
			if _menu_kind == "settings":
				_back_to_pause()
				get_viewport().set_input_as_handled()
			elif _menu_kind == "pause":
				_close_menu()
				get_viewport().set_input_as_handled()
			elif _menu_kind == "gameover":
				get_viewport().set_input_as_handled()
			else:
				var tool = _build_tool()
				if tool == null or str(tool.selected) == "":
					_open_pause_menu()
					get_viewport().set_input_as_handled()
		elif key.keycode == KEY_SPACE and not is_menu_open() and not _controls_open and not sim.ended:
			_toggle_pause()
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mouse := event as InputEventMouseButton
		if not mouse.pressed or mouse.button_index != MOUSE_BUTTON_LEFT or is_menu_open():
			return
		# a click on an off-screen attack marker jumps the camera to the bitten organ
		if _chevrons != null and _jump_to_chevron(mouse.position):
			get_viewport().set_input_as_handled()
			return
		var tool = _build_tool()
		if tool == null or str(tool.selected) != "":
			return
		var cell := Grid.world_to_cell(tool.get_global_mouse_position())
		pin_cell(cell)
		if sim.grid.in_bounds(cell) and sim.grid.get_vessel(cell) == Grid.V_VALVE:
			_update_inspector.call_deferred()


func _jump_to_chevron(screen_pos: Vector2) -> bool:
	for m in _chevrons.marks:
		if (m["pos"] as Vector2).distance_to(screen_pos) > 26.0:
			continue
		var o = sim.organ_by_id.get(m["id"])
		var w = _world()
		if o == null or w == null or w.get("camera") == null:
			return false
		w.camera.focus_world((o as Organ).center())
		Audio.play_sfx("click")
		return true
	return false


## True while the pause / settings / game-over menu or the support window covers the screen.
func is_menu_open() -> bool:
	return _lab != null or _menu_kind != "" or _support_open() or _map_open() or (scope != null and scope.is_open)


func _map_open() -> bool:
	return tactical != null and tactical.is_open


func _text_focused() -> bool:
	var focused = get_viewport().gui_get_focus_owner()
	return focused is LineEdit or focused is TextEdit


func _toggle_pause() -> void:
	if sim == null or sim.ended:
		return
	sim.paused = not sim.paused
	_pause_button.text = Loc.t("HUD_RESUME") if sim.paused else Loc.t("HUD_PAUSE")
	Audio.play_sfx("click")


func _on_speed_pressed(value: float) -> void:
	if sim != null:
		sim.speed = value
		Audio.play_sfx("click")


func _call_next_wave() -> void:
	var waves = _wave_system()
	if waves != null and waves.has_method("call_next_wave"):
		waves.call_next_wave()   # no click: wave_start sounds at once


# ------------------------------------------------------------------ small helpers

func _world():
	# toasts and the Evolution check can arrive while the world is leaving the tree: get_tree() is
	# null then, and a call on it is a hard crash in a release build
	if not is_inside_tree():
		return null
	return get_tree().current_scene


func _build_tool():
	var world = _world()
	if world == null:
		return null
	return world.get("build_tool")


func _wave_system():
	var world = _world()
	if world == null:
		return null
	return world.get("waves")


func _evolution_panel():
	var world = _world()
	if world == null:
		return null
	return world.get("evolution")


func _label(text: String, font_size: int = 16, color: Color = UITheme.TEXT) -> Label:
	var label := Label.new()
	label.text = Loc.t(text)
	# readability pass: small print grows the most
	var fs: int = font_size + (2 if font_size <= 14 else 1)
	label.add_theme_font_size_override("font_size", fs)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## An instrument key of the HUD: hover glow + press squash (UITheme.animate_key), a hover tick and a
## click. `primary` = the coral key of the main action. `click` = false when the callback plays
## its own sound (place, error, notify...).
func _button(text: String, callback: Callable, primary: bool = false, click: bool = true) -> Button:
	var button := _plain_button(text, callback)
	if primary:
		_style_primary(button)
	_bind_motion(button, click, primary)
	return button


## A bare HUD button (the build palette styles and animates its own cells).
func _plain_button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = Loc.t(text)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.custom_minimum_size.y = 36.0
	if callback.is_valid():
		button.pressed.connect(callback)
	return button


func _bind_motion(b: BaseButton, click: bool = true, sweep: bool = false) -> void:
	UITheme.animate_key(b, 0.8, sweep)
	b.mouse_entered.connect(func() -> void:
		if not b.disabled:
			_hover_sfx())
	if click:
		b.pressed.connect(func() -> void: Audio.play_sfx("click"))


func _hover_sfx() -> void:
	if _ui_clock - _last_hover_sfx >= HOVER_THROTTLE:
		_last_hover_sfx = _ui_clock
		Audio.play_sfx("hover")


## The coral key of the main action (the same look as "Начать" on the Host map).
func _style_primary(b: Button) -> void:
	b.add_theme_stylebox_override("normal", UITheme.kbox(UITheme.PINK.darkened(0.42), 14,
		Color(UITheme.PINK.lightened(0.15), 0.9), 2, 10))
	b.add_theme_stylebox_override("hover", UITheme.kbox(UITheme.PINK.darkened(0.30), 14,
		UITheme.PINK.lightened(0.3), 2, 10))
	b.add_theme_stylebox_override("pressed", UITheme.kbox(UITheme.PINK.darkened(0.52), 14,
		Color.WHITE, 2, 10))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("disabled", UITheme.kbox(Color(0.16, 0.13, 0.21, 0.6), 14,
		Color(UITheme.BORDER, 0.22), 1, 10))
	b.add_theme_color_override("font_color", Color(1.0, 0.96, 0.97))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(UITheme.TEXT_DIM, 0.55))


func _centered_title(text: String, font_size: int, color: Color) -> Label:
	var label := _label(text, font_size, color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label


func _clear(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


func _distance_text(distance: int) -> String:
	return "—" if distance < 0 else str(distance)


## Numbers for people: whole numbers from 10 up, one decimal below (and never a trailing ".0"),
## so a value does not flip between "70" and "61.0" from one update to the next.
func _num(value: float) -> String:
	if absf(value) >= 10.0 or is_equal_approx(value, roundf(value)):
		return str(int(roundf(value)))
	var s := "%.1f" % value
	if s.ends_with(".0"):
		s = s.substr(0, s.length() - 2)
	return s


## _num with the decimal comma in Russian ("6,5"), the point in English ("6.5").
func _dec(value: float) -> String:
	var s := _num(value)
	return s.replace(".", ",") if Loc.lang == "ru" else s


func _signed(value: float) -> String:
	if value >= 0.0:
		return "+" + _num(value)
	return MINUS + _num(absf(value))


func _format_clock(seconds: float, round_up: bool) -> String:
	var total := maxi(0, int(ceil(seconds)) if round_up else int(floor(seconds)))
	var hours := int(total / 3600)
	var minutes := int((total % 3600) / 60)
	var secs := total % 60
	if hours > 0 and not round_up:
		return "%d:%02d:%02d" % [hours, minutes, secs]
	if round_up:
		minutes = int(total / 60)
	return "%d:%02d" % [minutes, secs]
