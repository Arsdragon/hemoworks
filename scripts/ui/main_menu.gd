extends Control
## Main menu (owner: agent "menu"): animated backdrop, title, button column,
## and modal dialogs (new game / settings / credits).
## CI / smoke-test behaviour: any user args after "--" auto-start a campaign.

const BG_SHADER := preload("res://shaders/menu_bg.gdshader")
const BEAT_BPM := 70.0
const REDUCED_MOTION_SCALE := 0.0

var _bg: ColorRect
var _bg_mat: ShaderMaterial
var _main_col: VBoxContainer
var _logo_inset: MarginContainer
var _overlay: Control
var _dim: ColorRect
var _center: CenterContainer
var _subtitle: Label
var _version_label: Label
var _tutorial_hint: Label
var _continue_info: Label
var _continue_save := {}
var _lesson_save := {}
var _first_button: Button
var _refocus: Button
var _buttons: Array[Button] = []
var _button_keys: Array[String] = []
var _cells := {}                 # Button -> {"box": OrganicBox, "hover": bool, "focus": bool, "tw": Tween}

var _time_s := 0.0
var _beat_clock := 0.0

## A window is logically open (the overlay may still be fading out after it closed).
var _panel_open := false
var _overlay_gen := 0
var _main_tw: Tween
var _entrance_tw: Tween
var _closing_block: Control


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST and OS.has_feature("android"):
		if _panel_open or _overlay != null and _overlay.visible:
			TouchGestures.back()
		else:
			ArkShutdown.request(get_tree())

func _ready() -> void:
	ArkShutdown.watch(get_tree())
	preload("res://scripts/ui/steam_bridge.gd").start()
	var specimen := ""
	# The download page passes the chosen locale in the Web URL. Consume it
	# once so returning from a ward preserves changes made in Settings.
	if OS.has_feature("web") and not Engine.has_meta("web_start_language"):
		Engine.set_meta("web_start_language", true)
		var location = JavaScriptBridge.get_interface("location")
		if location != null:
			for part in str(location.search).trim_prefix("?").split("&"):
				if part in ["lang=ru", "lang=en"]:
					Game.set_setting("lang", part.right(2))
				elif part.begins_with("model=") and CodexPanel.ModelLab.available(part.trim_prefix("model=")):
					specimen = part.trim_prefix("model=")
	if OS.has_feature("android"):
		get_tree().quit_on_go_back = false
	var _menushot := ""
	var _menupanel := ""
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--menushot="):
			_menushot = str(a).trim_prefix("--menushot=")
		if str(a).begins_with("--menupanel="):
			_menupanel = str(a).trim_prefix("--menupanel=")
	var game_args := OS.get_cmdline_user_args()
	# --touch is also a preview of the regular menu on a desktop touchscreen.
	if not game_args.is_empty() and game_args != PackedStringArray(["--touch"]) and _menushot == "":
		Game.start_game.call_deferred("campaign")
		return
	if _menushot != "":
		_debug_shot.call_deferred(_menushot, _menupanel)
	theme = ArkArt.theme()
	_build_ui()
	if TouchGestures.enabled():
		get_viewport().size_changed.connect(_fit_phone, CONNECT_DEFERRED)
		_fit_phone()
	Audio.play_music("music_menu")
	if not Loc.language_changed.is_connected(_rebuild_texts):
		Loc.language_changed.connect(_rebuild_texts)
	if not Game.settings_changed.is_connected(_on_settings_changed):
		Game.settings_changed.connect(_on_settings_changed)
	_on_settings_changed()
	_first_button = _default_button()
	if _first_button != null:
		_first_button.grab_focus()
	# (debug shots skip the entrance unless --entrance asks to see it)
	if (_menushot == "" or OS.get_cmdline_user_args().has("--entrance")) and not Game.open_campaign_map and specimen.is_empty():
		_play_entrance()
	if Game.open_campaign_map:
		Game.open_campaign_map = false
		_open_campaign_map.call_deferred()
	elif not specimen.is_empty():
		_open_codex.call_deferred(specimen)
	# Android may end suspended apps routinely. This APK has no network
	# permission, so it cannot offer to send reports or receive replies.
	if OS.has_feature("offline_preview"):
		Game.crashed_last_time = false
		return
	_check_support_replies.call_deferred()
	if Game.crashed_last_time:
		Game.crashed_last_time = false   # ask once
		_offer_crash_report.call_deferred()


var _art_mat: ShaderMaterial
var _record: Label
var _art: TextureRect

func _fit_phone() -> void:
	if is_inside_tree() and not is_queued_for_deletion():
		PhoneLayout.fit_menu(self)


var _rim_timer := 0.0

func _process(delta: float) -> void:
	# the menu buttons are living cells: let their membranes breathe
	_rim_timer -= delta
	if _rim_timer <= 0.0 and not UIMotion.reduced():
		_rim_timer = 1.0 / 24.0
		for b in _buttons:
			if is_instance_valid(b) and b.is_visible_in_tree():
				b.queue_redraw()
	if _art_mat != null:
		_art_mat.set_shader_parameter("t", _time_s)
		if _art != null:
			_art_mat.set_shader_parameter("rect_size", _art.size)
	if _bg_mat == null:
		return
	var motion: float = REDUCED_MOTION_SCALE if bool(Game.settings.get("reduced_motion", false)) else 1.0
	_time_s += delta * motion
	_beat_clock += delta * BEAT_BPM / 60.0 * motion
	_bg_mat.set_shader_parameter("time_s", _time_s)
	_bg_mat.set_shader_parameter("beat_clock", _beat_clock)
	_bg_mat.set_shader_parameter("viewport_size", get_viewport_rect().size)


func _build_ui() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)

	# --- animated backdrop (dark plum space, drifting cells, heart glow)
	_bg = ColorRect.new()
	_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_bg_mat = ShaderMaterial.new()
	_bg_mat.shader = BG_SHADER
	_bg.material = _bg_mat
	add_child(_bg)

	# Keep the title composition clear behind the navigation column.
	var art_path := "res://assets/branding/keyart_graded.png"
	if art_path != "":
		var art := TextureRect.new()
		art.texture = load(art_path)
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		art.anchor_left = 0.0
		art.anchor_right = 1.0
		art.anchor_bottom = 1.0
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fade := ShaderMaterial.new()
		fade.shader = preload("res://shaders/ark_title.gdshader")
		art.material = fade
		_art_mat = fade
		_art = art
		add_child(art)

	# --- left column: title, subtitle, buttons. Sized so the longest list (Continue + hints + record,
	# 10 keys) still fits the 900 px screen; anchored to the bottom so it can never run off it.
	_main_col = VBoxContainer.new()
	_main_col.anchor_bottom = 1.0
	_main_col.offset_left = 76
	_main_col.offset_top = 30
	_main_col.offset_right = 494
	_main_col.offset_bottom = -32
	_main_col.alignment = BoxContainer.ALIGNMENT_CENTER
	_main_col.add_theme_constant_override("separation", 9)
	add_child(_main_col)

	if ResourceLoader.exists("res://assets/branding/logo.png"):
		var logo := TextureRect.new()
		logo.texture = load("res://assets/branding/logo.png")
		logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		logo.custom_minimum_size = Vector2(418, 124)
		logo.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var inset := MarginContainer.new()
		_logo_inset = inset
		inset.add_theme_constant_override("margin_left", -31)
		_main_col.add_child(inset)
		inset.add_child(logo)
	var title := Label.new()
	title.visible = not ResourceLoader.exists("res://assets/branding/logo.png")
	title.text = "HEMOWORKS"
	title.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title.add_theme_font_override("font", ArkArt.font(800))
	title.add_theme_font_size_override("font_size", 84)
	title.add_theme_color_override("font_color", UITheme.TEXT)
	title.add_theme_color_override("font_outline_color", Color(UITheme.PINK, 0.28))
	title.add_theme_constant_override("outline_size", 12)
	title.add_theme_color_override("font_shadow_color", Color(UITheme.PINK, 0.30))
	title.add_theme_constant_override("shadow_offset_x", 0)
	title.add_theme_constant_override("shadow_offset_y", 8)
	_main_col.add_child(title)

	_subtitle = Label.new()
	_subtitle.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_subtitle.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_subtitle.custom_minimum_size.x = 356
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.add_theme_font_override("font", ArkArt.font(550))
	_subtitle.add_theme_font_size_override("font_size", 21)
	_subtitle.add_theme_color_override("font_color", Color("#c9e3f2"))
	_main_col.add_child(_subtitle)

	var best := int(Game.settings.get("best_endless_wave", 0))
	if best > 0:
		_record = Label.new()
		_record.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_record.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_record.add_theme_font_size_override("font_size", 15)
		_record.add_theme_color_override("font_color", UITheme.AMBER)
		_record.text = Loc.t("MENU_RECORD", [best])
		_main_col.add_child(_record)
	_main_col.add_child(_spacer(12))

	# Continue is a shortcut for the latest ordinary run. Never hide a
	# practice board, recovery copy or a lesson behind that shortcut.
	var library := RunLibrary.scan()
	_continue_save = library.latest
	_lesson_save = library.lesson
	if not _continue_save.is_empty():
		_main_col.add_theme_constant_override("separation", 6)
		_add_file_row("MENU_CONTINUE")
		_continue_info = _hint_label(UITheme.AMBER)
		_main_col.add_child(_continue_info)
	var tutorial_done := bool(Game.settings.get("tutorial_done", false))
	if tutorial_done:
		_add_new_game_button()
	_add_button("MENU_TUTORIAL")
	_tutorial_hint = _hint_label(UITheme.ACCENT)
	_main_col.add_child(_tutorial_hint)
	if not tutorial_done:
		_add_new_game_button()
	_add_button("MENU_CODEX")
	_add_button("MENU_GENOME")
	_add_button("MENU_ACHIEVEMENTS")
	if not OS.has_feature("offline_preview"):
		_add_button("MENU_SUPPORT")
	_add_button("MENU_SETTINGS")
	_add_button("MENU_CREDITS")
	if not OS.has_feature("web"):
		_add_button("MENU_QUIT")

	# --- version label, bottom-right
	_version_label = Label.new()
	_version_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_version_label.offset_left = -160
	_version_label.offset_top = -36
	_version_label.offset_right = -18
	_version_label.offset_bottom = -14
	_version_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_version_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_version_label.add_theme_font_size_override("font_size", 13)
	_version_label.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	add_child(_version_label)

	# --- modal overlay for dialogs
	_overlay = Control.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.visible = false
	add_child(_overlay)

	_dim = ColorRect.new()
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.color = Color(0.012, 0.024, 0.08, 0.79)
	_overlay.add_child(_dim)

	_center = CenterContainer.new()
	_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.add_child(_center)

	# swallows clicks on a window while it fades out
	_closing_block = Control.new()
	_closing_block.set_anchors_preset(Control.PRESET_FULL_RECT)
	_closing_block.mouse_filter = Control.MOUSE_FILTER_STOP
	_closing_block.visible = false
	_overlay.add_child(_closing_block)

	_rebuild_texts()


const CELL_TINT := Color(1.0, 0.42, 0.56)        # UITheme.PINK: a resting cell
const CELL_TINT_HOT := ArkArt.AQUA

func _add_new_game_button() -> void:
	if _continue_save.is_empty():
		_add_file_row("MENU_NEW_GAME")
	else:
		_add_button("MENU_NEW_GAME")


func _add_file_row(first: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	_main_col.add_child(row)
	_add_button(first, row)
	_add_button("RUN_SAVES", row)


func _add_button(key: String, row: HBoxContainer = null) -> void:
	var b := Button.new()
	b.text = Loc.t(key)
	b.custom_minimum_size = Vector2(198 if row else 356, 50)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	b.add_theme_font_override("font", ArkArt.font(625))
	b.add_theme_font_size_override("font_size", 19 if row else 23)
	var seed_v: int = key.hash() % 89
	# one living cell per key for normal and hover: hover blends its glow and tint (no hard swap);
	# focus is only an extra teal rim around the same cell
	var cell := UITheme.organic_box(CELL_TINT, 10, 22.0, 0.0, seed_v) as OrganicBox
	cell.menu_key = true
	cell.content_margin_left = 47 if row else 56
	cell.content_margin_top = 5
	cell.content_margin_bottom = 5
	b.add_theme_stylebox_override("normal", cell)
	b.add_theme_stylebox_override("hover", cell)
	var pressed := UITheme.organic_box(UITheme.ACCENT, 10, 22.0, 1.0, seed_v) as OrganicBox
	pressed.menu_key = true
	pressed.content_margin_left = 47 if row else 56
	pressed.content_margin_top = 5
	pressed.content_margin_bottom = 5
	b.add_theme_stylebox_override("pressed", pressed)
	var ring := UITheme.organic_box(UITheme.ACCENT, 10, 22.0, 0.7, seed_v) as OrganicBox
	ring.outline_only = true
	ring.content_margin_left = 47 if row else 56
	ring.content_margin_top = 5
	ring.content_margin_bottom = 5
	b.add_theme_stylebox_override("focus", ring)
	_cells[b] = {"box": cell, "hover": false, "focus": false, "tw": null}
	b.mouse_entered.connect(func() -> void:
		Audio.play_sfx("hover")
		_set_cell_state(b, "hover", true))
	b.mouse_exited.connect(_set_cell_state.bind(b, "hover", false))
	b.focus_entered.connect(_set_cell_state.bind(b, "focus", true))
	b.focus_exited.connect(_set_cell_state.bind(b, "focus", false))
	b.button_down.connect(func() -> void:
		if UIMotion.reduced() or not is_instance_valid(b):
			return
		b.pivot_offset = Vector2(0.0, b.size.y * 0.5)
		create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).tween_property(b, "scale", Vector2(0.97, 0.97), 0.05))
	b.button_up.connect(func() -> void:
		if not is_instance_valid(b):
			return
		if UIMotion.reduced():
			b.scale = Vector2.ONE
			return
		create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).tween_property(b, "scale", Vector2.ONE, 0.18) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT))
	b.pressed.connect(_on_menu_button.bind(key))
	if row:
		row.add_child(b)
	else:
		_main_col.add_child(b)
	_buttons.append(b)
	_button_keys.append(key)
	if _first_button == null:
		_first_button = b


## Hover / focus blend of a menu cell: highlight 0..1 and the membrane tint, over 0.15 s.
func _set_cell_state(b: Button, what: String, on: bool) -> void:
	if not _cells.has(b) or not is_instance_valid(b):
		return
	var st: Dictionary = _cells[b]
	st[what] = on
	var cell: OrganicBox = st["box"]
	var target: float = 1.0 if bool(st["hover"]) else (0.92 if bool(st["focus"]) else 0.0)
	var old_tw: Tween = st["tw"]
	if old_tw != null and old_tw.is_valid():
		old_tw.kill()
	var apply := func(v: float) -> void:
		cell.highlight = v
		cell.tint = CELL_TINT.lerp(CELL_TINT_HOT, clampf(v, 0.0, 1.0))
		if is_instance_valid(b):
			b.queue_redraw()
	if UIMotion.reduced() or not is_inside_tree():
		apply.call(target)
		return
	var tw := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_method(apply, cell.highlight, target, 0.15).set_trans(Tween.TRANS_SINE)
	st["tw"] = tw


## Small coloured note under a key (tutorial hint, what Continue resumes).
func _hint_label(color: Color) -> Label:
	var l := Label.new()
	l.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", 14)
	l.add_theme_color_override("font_color", color)
	return l


func _continue_text() -> String:
	if _continue_save.is_empty():
		return ""
	return RunLibrary.title(_continue_save) + "  ·  " + RunLibrary.progress(_continue_save)


## The key that gets focus: Continue when there is a run to resume, else New game for returning
## players, the tutorial for newcomers.
func _default_button() -> Button:
	var keys: Array[String] = ["MENU_CONTINUE"]
	keys.append("MENU_NEW_GAME" if bool(Game.settings.get("tutorial_done", false)) else "MENU_TUTORIAL")
	for k in keys:
		var i := _button_keys.find(k)
		if i >= 0:
			return _buttons[i]
	return _buttons[0] if not _buttons.is_empty() else null


## Entrance: the painting fades in, the column slides in, and the keys bud off it one by one.
func _play_entrance() -> void:
	if _art_mat != null:
		_art_mat.set_shader_parameter("reveal", 0.0)
	_main_col.modulate.a = 0.0
	for b in _buttons:
		b.modulate.a = 0.0
	# two frames: the column needs its layout, and the frames that loaded the menu (the painting,
	# the fonts) are long; their delta would swallow the start of every tween created before
	var tree := get_tree()
	for k in 2:
		await tree.process_frame
	if not is_inside_tree() or _main_col == null:
		return
	if _art_mat != null:
		var mat := _art_mat
		var set_reveal := func(v: float) -> void:
			mat.set_shader_parameter("reveal", v)
		var atw := create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		atw.tween_method(set_reveal, 0.0, 1.0, 1.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if _panel_open:
		_finish_entrance()
		return
	_col_x = _main_col.position.x
	var tw := create_tween().set_parallel().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_entrance_tw = tw
	if UIMotion.reduced():
		tw.tween_property(_main_col, "modulate:a", 1.0, 0.2)
		for b in _buttons:
			tw.tween_property(b, "modulate:a", 1.0, 0.2)
		return
	_main_col.position.x = _col_x - 24.0
	tw.tween_property(_main_col, "position:x", _col_x, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_main_col, "modulate:a", 1.0, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for i in _buttons.size():
		var b := _buttons[i]
		b.pivot_offset = Vector2(0.0, b.size.y * 0.5)
		b.scale = Vector2(0.88, 0.88)
		var d: float = 0.15 + 0.045 * float(i)
		tw.tween_property(b, "modulate:a", 1.0, 0.2).set_delay(d)
		tw.tween_property(b, "scale", Vector2.ONE, 0.32).set_delay(d).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

var _col_x := -1.0

## Jump the entrance to its end state (a window opened before it finished).
func _finish_entrance() -> void:
	if _entrance_tw != null and _entrance_tw.is_valid():
		_entrance_tw.kill()
	_entrance_tw = null
	if _col_x >= 0.0:
		_main_col.position.x = _col_x
	for b in _buttons:
		if is_instance_valid(b):
			b.modulate.a = 1.0
			b.scale = Vector2.ONE


## Fade the menu column (and the version tag) out under a window, or back in after it.
func _fade_main(show: bool) -> void:
	_finish_entrance()
	if _main_tw != null and _main_tw.is_valid():
		_main_tw.kill()
	_main_tw = create_tween().set_parallel().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	if show:
		_main_col.visible = true
		_version_label.visible = true
		_main_tw.tween_property(_main_col, "modulate:a", 1.0, 0.15)
		_main_tw.tween_property(_version_label, "modulate:a", 1.0, 0.15)
	else:
		_main_tw.tween_property(_main_col, "modulate:a", 0.0, 0.12)
		_main_tw.tween_property(_version_label, "modulate:a", 0.0, 0.12)
		# hidden for real afterwards, so keyboard focus can never press a key behind the window
		_main_tw.chain().tween_callback(func() -> void:
			_main_col.visible = false
			_version_label.visible = false)


func _on_menu_button(key: String) -> void:
	# a key that opens a window is heard as that window's panel_open (UIMotion.open), not a click
	if key in ["MENU_TUTORIAL", "MENU_CONTINUE", "MENU_QUIT"]:
		Audio.play_sfx("click")
	_refocus = null
	for i in _buttons.size():
		if _button_keys[i] == key:
			_refocus = _buttons[i]
	match key:
		"MENU_TUTORIAL":
			_open_tutorial()
		"RUN_SAVES":
			_open_shelf()
		"MENU_CONTINUE":
			_continue_game()
		"MENU_NEW_GAME":
			_open_new_game()
		"MENU_CODEX":
			_open_codex()
		"MENU_GENOME":
			_open_genome()
		"MENU_ACHIEVEMENTS":
			_open_achievements()
		"MENU_SUPPORT":
			_open_support()
		"MENU_SETTINGS":
			_open_settings()
		"MENU_CREDITS":
			_open_credits()
		"MENU_QUIT":
			ArkShutdown.request(get_tree())


func _continue_game() -> void:
	if not RunLibrary.resume(_continue_save):
		_open_shelf("", true)


func _open_tutorial() -> void:
	if RunLibrary.inspect(RunFiles.LESSON).is_empty():
		Game.start_game("tutorial")
	else:
		_open_shelf(RunFiles.LESSON)


func _open_shelf(prefer: String = "", changed: bool = false) -> void:
	var shelf := SaveShelf.new()
	shelf.prefer = prefer
	shelf.changed = changed
	shelf.closed.connect(_close_overlay)
	_open_panel(shelf)


func _open_new_game() -> void:
	var p: MenuNewGame = MenuNewGame.new()
	p.start_requested.connect(_on_start_requested)
	p.campaign_requested.connect(_on_campaign_requested)
	p.closed.connect(_close_overlay)
	_open_panel(p)


func _open_campaign_map() -> void:
	var p: CampaignMap = CampaignMap.new()
	p.tutorial_requested.connect(_open_tutorial)
	p.closed.connect(_close_overlay)
	_open_panel(p)


func _open_genome() -> void:
	var p: GenomePanel = GenomePanel.new()
	p.closed.connect(_close_overlay)
	_open_panel(p)


func _on_campaign_requested() -> void:
	_open_campaign_map()


func _open_achievements() -> void:
	var p: AchievementsPanel = AchievementsPanel.new()
	p.closed.connect(_close_overlay)
	_open_panel(p)


func _open_codex(specimen: String = "") -> void:
	var p: CodexPanel = CodexPanel.new()
	p.closed.connect(_close_overlay)
	_open_panel(p)
	if not specimen.is_empty():
		p.open_model(specimen)


func _open_support() -> void:
	var p := SupportPanel.new()
	p.closed.connect(_close_overlay)
	p.closed.connect(_check_support_replies)
	_open_panel(p)


## The last run did not exit cleanly: offer to send the developer a report with its log.
func _offer_crash_report() -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = Loc.t("CRASH_TITLE")
	dlg.dialog_text = Loc.t("CRASH_TEXT")
	dlg.dialog_autowrap = true
	dlg.ok_button_text = Loc.t("CRASH_SEND")
	dlg.cancel_button_text = Loc.t("CRASH_SKIP")
	dlg.theme = UITheme.get_theme()
	dlg.add_theme_stylebox_override("panel", UITheme.window_box(18, UITheme.ACCENT))
	add_child(dlg)
	dlg.confirmed.connect(func():
		Game.crashed_last_time = true   # keep the crashed run's log attached
		var p := SupportPanel.new()
		p.closed.connect(_close_overlay)
		p.closed.connect(func(): Game.crashed_last_time = false)
		_open_panel(p)
		p.prepare_crash_report())
	dlg.popup_centered(Vector2i(620, 210))


## A small "reply" mark on the Support button when the developer has answered.
func _check_support_replies() -> void:
	if not SupportClient.is_configured() or not SupportClient.has_identity():
		return
	var c := SupportClient.new()
	add_child(c)
	c.status_loaded.connect(func(unread: int):
		c.queue_free()
		var i := _button_keys.find("MENU_SUPPORT")
		if i >= 0 and i < _buttons.size():
			_buttons[i].text = Loc.t("MENU_SUPPORT_UNREAD") if unread > 0 else Loc.t("MENU_SUPPORT"))
	c.load_status()


func _open_settings() -> void:
	var p: SettingsPanel = SettingsPanel.new()
	p.closed.connect(_close_overlay)
	_open_panel(p)


func _open_credits() -> void:
	var p: MenuCredits = MenuCredits.new()
	p.closed.connect(_close_overlay)
	_open_panel(p)


func _on_start_requested(mode: String, seed_value: int) -> void:
	Game.start_game(mode, seed_value)


func _open_panel(content: Control) -> void:
	_panel_open = true
	_overlay_gen += 1
	# nothing behind the window may keep keyboard focus (Enter would press a menu key under it)
	if is_inside_tree():
		get_viewport().gui_release_focus()
	_fade_main(false)
	_clear_center()
	_center.add_child(content)
	# settings, achievements, new game, credits: give them the monitor window (the others set their own)
	if content is PanelContainer and not content.has_theme_stylebox_override("panel"):
		content.add_theme_stylebox_override("panel", UITheme.window_box(16, UITheme.ACCENT))
	if content is PanelContainer and content.get_node_or_null("MonitorBreath") == null:
		MonitorBox.animate(content)
	_overlay.visible = true
	_closing_block.visible = false
	_open_motion(content, _overlay_gen)   # UIMotion.open plays panel_open (UIMotion.close panel_close)
	if content.has_method("focus_first"):
		content.call("focus_first")


## The window powers on one frame late: the frame that built it (textures, layout) is long, and its
## delta would otherwise swallow the whole 0.26 s animation. Hidden until then.
func _open_motion(content: Control, gen: int) -> void:
	content.modulate.a = 0.0
	_dim.modulate.a = 0.0
	await get_tree().process_frame
	if not is_instance_valid(content) or not content.is_inside_tree() or gen != _overlay_gen:
		return
	if TouchGestures.enabled():
		PhoneLayout.dialog(_center, content)
		content.resized.connect(_fit_current_dialog, CONNECT_DEFERRED)
	UIMotion.open(content, _dim)


func _fit_current_dialog() -> void:
	if is_inside_tree() and _panel_open and _center.get_child_count() > 0:
		PhoneLayout.dialog(_center, _center.get_child(0))


## Closing is logical at once (Esc spam, the debug tours), visual over ~0.14 s.
func _close_overlay() -> void:
	if not _panel_open:
		return
	_panel_open = false
	_overlay_gen += 1
	var gen := _overlay_gen
	var panel: Control = null
	if _center.get_child_count() > 0:
		panel = _center.get_child(0) as Control
	# the fading window takes no more clicks, and no more keys (Enter must not start a ward from a
	# map that is already closing); its power-down tween still runs (UIMotion tweens are PAUSE_PROCESS)
	_closing_block.visible = true
	if panel != null:
		panel.process_mode = Node.PROCESS_MODE_DISABLED
	UIMotion.close(panel, _dim, func() -> void:
		if gen != _overlay_gen or not is_instance_valid(_overlay):
			return
		_overlay.visible = false
		_closing_block.visible = false
		_clear_center())
	_fade_main(true)
	if _refocus != null and is_instance_valid(_refocus):
		_refocus.grab_focus()
	elif _first_button != null:
		_first_button.grab_focus()


func _clear_center() -> void:
	for c in _center.get_children():
		_center.remove_child(c)
		c.queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if _overlay == null or not _panel_open:
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
			_close_overlay()
			get_viewport().set_input_as_handled()


func _on_settings_changed() -> void:
	if _art_mat != null:
		_art_mat.set_shader_parameter("high_contrast", 1.0 if bool(Game.settings.get("high_contrast", false)) else 0.0)
	if _bg_mat != null:
		_bg_mat.set_shader_parameter("high_contrast", 1.0 if bool(Game.settings.get("high_contrast", false)) else 0.0)
	if _tutorial_hint != null:
		_tutorial_hint.visible = not _lesson_save.is_empty() or not bool(Game.settings.get("tutorial_done", false))


func _rebuild_texts() -> void:
	if _subtitle == null:
		return
	_subtitle.text = Loc.t("MENU_SUBTITLE")
	_version_label.text = Loc.t("MENU_VERSION")
	if preload("res://scripts/ui/steam_bridge.gd").guest():
		_version_label.offset_left = -442
		_version_label.text = Loc.t("STEAM_GUEST") + "   ·   " + _version_label.text
	if _record != null:
		_record.text = Loc.t("MENU_RECORD", [int(Game.settings.get("best_endless_wave", 0))])
	if _tutorial_hint != null:
		_tutorial_hint.text = "  " + (Loc.t("MENU_TUTORIAL_HINT") if _lesson_save.is_empty() else RunLibrary.progress(_lesson_save))
		_tutorial_hint.visible = not _lesson_save.is_empty() or not bool(Game.settings.get("tutorial_done", false))
	if _continue_info != null:
		_continue_info.text = "  " + _continue_text()
	for i in _buttons.size():
		_buttons[i].text = Loc.t(_button_keys[i])


func _spacer(w: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, w)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


## Debug: --menushot=PATH [--menupanel=new|settings|credits] saves a screenshot of the menu and quits.
## Debug: hover every gene long enough for its tooltip, then click it (like a player browsing).
func _genome_tour() -> void:
	for i in 30:
		await get_tree().process_frame
	var tree: Control = null
	for n in find_children("*", "Control", true, false):
		if n.has_signal("node_pressed") and n.has_method("_hit") and n.get_script() != null \
				and str(n.get_class()) == "Control" and n.has_method("_draw_icon"):
			tree = n
			break
	if tree == null:
		print("TOUR genome tree not found")
		return
	for raw_id in Meta.node_order:
		var nid := str(raw_id)
		var p: Vector2 = tree.get_global_transform_with_canvas() * tree.call("_node_center", nid)
		print("TOUR hover ", nid, " at ", p)
		for k in 4:
			var mm := InputEventMouseMotion.new()
			mm.position = p + Vector2(k, 0)
			mm.global_position = mm.position
			Input.parse_input_event(mm)
			await get_tree().process_frame
		for k in 50:
			await get_tree().process_frame
		print("TOUR click ", nid)
		var mb := InputEventMouseButton.new()
		mb.button_index = MOUSE_BUTTON_LEFT
		mb.position = p
		mb.global_position = p
		mb.pressed = true
		Input.parse_input_event(mb)
		var mu := mb.duplicate()
		mu.pressed = false
		Input.parse_input_event(mu)
		for k in 12:
			await get_tree().process_frame
	print("TOUR genome done")

func _debug_shot(path: String, panel: String) -> void:
	if OS.get_cmdline_user_args().has("--reducedmotion"):
		Game.settings["reduced_motion"] = true   # debug runs never save the settings
	if OS.get_cmdline_user_args().has("--lang=en"):
		Game.settings["lang"] = "en"   # in memory only (debug runs never save the settings)
		Loc.set_language("en")
	if OS.get_cmdline_user_args().has("--menuwarm"):
		# open the panel from a warmed-up menu (the first frames compile shaders), like a player would
		for k in 90:
			await get_tree().process_frame
	if OS.get_cmdline_user_args().has("--fakeprogress"):
		# debug: a few won wards with 3/2/1 stars, in memory only (debug runs never save the profile)
		var lv: Dictionary = {}
		lv["airlock"] = {"won": 1, "stars": 3}
		lv["lymph_lagoon"] = {"won": 1, "stars": 2}
		lv["allergy"] = {"won": 1, "stars": 1}
		Meta.profile["levels"] = lv
		Meta.profile["dna"] = 7
		Meta.changed.emit()
	match panel:
		"new":
			_open_new_game()
		"new_setup":
			_open_new_game()
			await get_tree().process_frame
			var ng := _center.get_child(0) as MenuNewGame
			if ng != null:
				ng._on_mode("endless")
		"achievements":
			_open_achievements()
		"models":
			_open_codex("heart")
		"codex", "atlas", "atlas_full":
			_open_codex()
			if panel != "codex":
				await get_tree().process_frame
				var archive := _center.get_child(0) as CodexPanel
				if archive != null:
					archive.open_atlas(0 if panel == "atlas" else 3, 0, panel == "atlas_full")
		"campaign":
			_open_campaign_map()
		"genome":
			_open_genome()
		"settings":
			_open_settings()
		"credits":
			_open_credits()
		"support":
			_open_support()
		"crash", "crash_send":
			# debug: the "last run crashed" offer, and (crash_send) the letter it opens
			Game.crash_log_path = Game._previous_log()
			_offer_crash_report()
			if panel == "crash_send":
				for k in 30:
					await get_tree().process_frame
				for n in get_children():
					if n is ConfirmationDialog:
						(n as ConfirmationDialog).confirmed.emit()
						(n as ConfirmationDialog).hide()
		"support_send":
			# debug: write a letter and (with --supporter) a chat line through the real panel
			_open_support()
			await get_tree().process_frame
			var sp: SupportPanel = _center.get_child(0) as SupportPanel
			sp._show_page("letter")
			sp._topic.select(0)
			sp._name.text = "Тестер"
			sp._text.text = "Игра вылетела, когда я нажал Esc в Геноме. Версия 0.3."
			sp._send_letter()
			var t0 := Time.get_ticks_msec()
			while sp._sending and Time.get_ticks_msec() - t0 < 8000:
				await get_tree().process_frame
			print("SUPTEST letter status=", sp._status.text)
			if SupportClient.is_supporter():
				sp._show_page("thread")
				sp._chat_text.text = "А можно добавить ещё один отсек про грипп?"
				sp._send_chat()
				t0 = Time.get_ticks_msec()
				while sp._sending and Time.get_ticks_msec() - t0 < 8000:
					await get_tree().process_frame
				for k in 60:
					await get_tree().process_frame
				print("SUPTEST chat bubbles=", sp._list.get_child_count(), " status=", sp._thread_status.text)
		"genome_tour":
			_open_genome()
			await _genome_tour()
		"genome_buy":
			# debug (with --fakeprogress for DNA): learn the first gene, then shoot mid-celebration
			_open_genome()
			for k in 40:
				await get_tree().process_frame
			var gp := _center.get_child(0) as GenomePanel
			if gp != null and not Meta.node_order.is_empty():
				gp._on_buy(str(Meta.node_order[0]))
				print("GENOMEBUY owned=", Meta.owns(str(Meta.node_order[0])), " dna=", Meta.dna())
		"esc_tour":
			# open every menu panel and leave it with Esc, as a player would
			for pn in ["new", "campaign", "genome", "codex", "achievements", "settings", "credits", "support"]:
				match pn:
					"new": _open_new_game()
					"campaign": _open_campaign_map()
					"genome": _open_genome()
					"codex": _open_codex()
					"achievements": _open_achievements()
					"settings": _open_settings()
					"credits": _open_credits()
					"support": _open_support()
				for k in 20:
					await get_tree().process_frame
				print("TOUR esc ", pn)
				var ev := InputEventKey.new()
				ev.keycode = KEY_ESCAPE
				ev.physical_keycode = KEY_ESCAPE
				ev.pressed = true
				Input.parse_input_event(ev)
				var up := ev.duplicate()
				up.pressed = false
				Input.parse_input_event(up)
				for k in 20:
					await get_tree().process_frame
				print("TOUR esc ok ", pn, " overlay=", _panel_open, " shown=", _overlay.visible, " panels=", _center.get_child_count())
				if _panel_open:
					_close_overlay()
			print("TOUR esc done")
	var wait := 90   # --menuframes=N: shoot earlier / later (mid-animation checks)
	for a in OS.get_cmdline_user_args():
		if str(a).begins_with("--menuframes="):
			wait = maxi(1, int(str(a).trim_prefix("--menuframes=")))
	for i in wait:
		await get_tree().process_frame
	if path != "none":   # "none" = headless QA tour, no screenshot
		get_viewport().get_texture().get_image().save_png(path)
	print("MENUTOUR done ", panel)
	ArkShutdown.request(get_tree())
