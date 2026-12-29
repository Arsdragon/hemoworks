class_name MenuNewGame
extends PanelContainer
## "New game" dialog (owner: agent "menu"). Step 1: pick a mode (the Host map, endless or sandbox;
## the tutorial has its own key in the main menu). Step 2, only for endless and sandbox (the modes
## that use them): difficulty and an optional seed, then Start.
## Emits start_requested(mode, seed), campaign_requested, and `closed` on × / Esc.

signal start_requested(mode: String, seed_value: int)
signal campaign_requested
signal closed

const MODES := [
	{"id": "campaign", "name": "MENU_CAMPAIGN", "desc": "MENU_CAMPAIGN_DESC"},
	{"id": "endless", "name": "MENU_ENDLESS", "desc": "MENU_ENDLESS_DESC"},
	{"id": "sandbox", "name": "MENU_SANDBOX", "desc": "MENU_SANDBOX_DESC"},
]
const LANDSCAPES := {
	"campaign": "res://assets/branding/menu/menu_01.png",
	"endless": "res://assets/branding/menu/menu_04.png",
	"sandbox": "res://assets/branding/menu/menu_03.png",
}
const INKS := {"campaign": ArkArt.CORAL, "endless": Color("#e6a3ff"), "sandbox": ArkArt.AQUA}
const DIFFICULTIES := [
	{"id": "easy", "name": "MENU_DIFF_EASY", "desc": "MENU_DIFF_EASY_DESC"},
	{"id": "normal", "name": "MENU_DIFF_NORMAL", "desc": "MENU_DIFF_NORMAL_DESC"},
	{"id": "hard", "name": "MENU_DIFF_HARD", "desc": "MENU_DIFF_HARD_DESC"},
]

var _title: Label
var _seed_label: Label
var _seed_edit: LineEdit
var _dice_btn: Button
var _first: Button
var _diff_label: Label
var _diff_group := ButtonGroup.new()

var _step_modes: BoxContainer
var _exit_modes: Button
var _mode_titles: Array[Label] = []
var _vista: TextureRect
var _step_setup: VBoxContainer
var _setup_title: Label
var _setup_desc: Label
var _start_btn: Button
var _resume_btn: Button
var _back_btn: Button
var _mode := ""
var _layout := 0
var _choices: GridContainer
var _choice_buttons: Array[Button] = []
var _choice_titles: Array[Label] = []
var _practice_note: Label
var _seed_row: HBoxContainer

var _mode_buttons: Array[Button] = []
var _mode_name_keys: Array[String] = []
var _mode_descs: Array[Label] = []
var _mode_desc_keys: Array[String] = []
var _diff_buttons: Array[Button] = []
var _diff_name_keys: Array[String] = []
var _diff_descs: Array[Label] = []
var _diff_desc_keys: Array[String] = []


func _ready() -> void:
	theme = ArkArt.theme()
	custom_minimum_size = Vector2(1248, 0)
	_build()
	if TouchGestures.enabled():
		get_viewport().size_changed.connect(_fit_modes, CONNECT_DEFERRED)
		_fit_modes()
	if not Loc.language_changed.is_connected(_rebuild_texts):
		Loc.language_changed.connect(_rebuild_texts)


func _fit_modes() -> void:
	var tall := PhoneLayout.portrait(get_viewport_rect().size)
	_step_modes.vertical = tall
	_choices.columns = 2 if tall else 4
	_back_btn.custom_minimum_size.y = 68 if tall else 46
	_start_btn.custom_minimum_size.y = 68 if tall else 54
	_resume_btn.custom_minimum_size.y = 68 if tall else 54
	_dice_btn.custom_minimum_size = Vector2(62, 62) if tall else Vector2(44, 38)
	for b: Button in _diff_buttons:
		b.custom_minimum_size.y = 60 if tall else 38
	for description: Label in _diff_descs:
		description.custom_minimum_size.y = 54 if tall else 30
	custom_minimum_size.x = (760 if _step_setup.visible else 662) if tall else 1248
	_exit_modes.custom_minimum_size = Vector2(65, 65) if tall else Vector2(44, 44)
	for b: Button in _mode_buttons:
		b.custom_minimum_size.y = 379 if tall else 410


func _build() -> void:
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 28)
	margin.add_theme_constant_override("margin_right", 28)
	margin.add_theme_constant_override("margin_top", 22)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	margin.add_child(col)

	# header: the shared window title and the one close key
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	col.add_child(head)
	_title = UITheme.window_title("", 35)
	_title.add_theme_font_override("font", ArkArt.font(740))
	_title.add_theme_color_override("font_color", ArkArt.BRIGHT)
	head.add_child(_title)
	_exit_modes = UITheme.close_key(_on_close)
	head.add_child(_exit_modes)

	col.add_child(_spacer(6))

	# --- step 1: the modes
	_step_modes = BoxContainer.new()
	_step_modes.add_theme_constant_override("separation", 18)
	col.add_child(_step_modes)
	for m in MODES:
		var mode_id: String = str(m.get("id"))
		_add_mode(_step_modes, mode_id, str(m.get("name")), str(m.get("desc")))

	# --- step 2: difficulty and seed for endless / sandbox
	_step_setup = VBoxContainer.new()
	_step_setup.add_theme_constant_override("separation", 10)
	_step_setup.visible = false
	col.add_child(_step_setup)
	_vista = ArkArt.picture(null, Vector2(0, 160), true)
	_step_setup.add_child(_vista)
	_choices = GridContainer.new()
	_choices.columns = 4
	_choices.add_theme_constant_override("h_separation", 14)
	_choices.add_theme_constant_override("v_separation", 14)
	_choices.hide()
	_step_setup.add_child(_choices)

	_setup_title = Label.new()
	_setup_title.add_theme_font_override("font", ArkArt.font(700))
	_setup_title.add_theme_font_size_override("font_size", 22)
	_setup_title.add_theme_color_override("font_color", UITheme.TEXT)
	_step_setup.add_child(_setup_title)
	_setup_desc = Label.new()
	_setup_desc.add_theme_font_size_override("font_size", 14)
	_setup_desc.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	_setup_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_step_setup.add_child(_setup_desc)
	_step_setup.add_child(_spacer(4))

	_add_difficulty(_step_setup)
	_step_setup.add_child(_spacer(6))

	_practice_note = Label.new()
	_practice_note.add_theme_color_override("font_color", Color("#ffd08a"))
	_practice_note.add_theme_font_size_override("font_size", 15)
	_practice_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_practice_note.custom_minimum_size.y = 38
	_practice_note.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_practice_note.hide()
	_step_setup.add_child(_practice_note)
	var seed_row := HBoxContainer.new()
	_seed_row = seed_row
	seed_row.add_theme_constant_override("separation", 10)
	_step_setup.add_child(seed_row)
	_seed_label = Label.new()
	_seed_label.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	seed_row.add_child(_seed_label)
	_seed_edit = LineEdit.new()
	_seed_edit.max_length = 9
	_seed_edit.focus_mode = Control.FOCUS_ALL
	_seed_edit.custom_minimum_size = Vector2(320, 38)
	_seed_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_seed_edit.alignment = HORIZONTAL_ALIGNMENT_CENTER
	_seed_edit.text_changed.connect(_on_seed_changed)
	_seed_edit.text_submitted.connect(func(_t: String) -> void: _on_start())
	seed_row.add_child(_seed_edit)
	_dice_btn = Button.new()
	_dice_btn.icon = _dice_icon()
	_dice_btn.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_dice_btn.custom_minimum_size = Vector2(44, 38)
	_dice_btn.mouse_entered.connect(func() -> void: Audio.play_sfx("hover"))
	_dice_btn.pressed.connect(_on_dice)
	UITheme.animate_key(_dice_btn)
	seed_row.add_child(_dice_btn)

	_step_setup.add_child(_spacer(10))
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 12)
	_step_setup.add_child(actions)
	_back_btn = Button.new()
	_back_btn.custom_minimum_size = Vector2(150, 46)
	_back_btn.add_theme_font_size_override("font_size", 18)
	_back_btn.mouse_entered.connect(func() -> void: Audio.play_sfx("hover"))
	_back_btn.pressed.connect(_on_back)
	UITheme.animate_key(_back_btn)
	actions.add_child(_back_btn)
	var fill := Control.new()
	fill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(fill)
	_resume_btn = Button.new()
	_resume_btn.custom_minimum_size = Vector2(260, 54)
	_resume_btn.add_theme_font_override("font", ArkArt.font(680))
	_resume_btn.add_theme_font_size_override("font_size", 19)
	_resume_btn.add_theme_color_override("font_color", ArkArt.AQUA)
	_resume_btn.mouse_entered.connect(func() -> void: Audio.play_sfx("hover"))
	_resume_btn.pressed.connect(_resume_practice)
	UITheme.animate_key(_resume_btn)
	_resume_btn.hide()
	actions.add_child(_resume_btn)
	_start_btn = Button.new()
	_start_btn.custom_minimum_size = Vector2(260, 54)
	ArkArt.primary(_start_btn, 22)
	_start_btn.mouse_entered.connect(func() -> void: Audio.play_sfx("hover"))
	_start_btn.pressed.connect(_on_start)
	actions.add_child(_start_btn)

	_rebuild_texts()


func _add_difficulty(parent: Control) -> void:
	_diff_label = Label.new()
	_diff_label.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	parent.add_child(_diff_label)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	parent.add_child(row)

	for i in DIFFICULTIES.size():
		var d: Dictionary = DIFFICULTIES[i]
		var id: String = str(d.get("id"))
		var name_key: String = str(d.get("name"))
		var desc_key: String = str(d.get("desc"))
		var cell := VBoxContainer.new()
		cell.custom_minimum_size = Vector2(166.0, 0.0)
		cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cell.add_theme_constant_override("separation", 2)
		row.add_child(cell)

		var b := Button.new()
		b.text = Loc.t(name_key)
		b.toggle_mode = true
		b.button_group = _diff_group
		b.custom_minimum_size = Vector2(0.0, 38.0)
		b.add_theme_font_override("font", ArkArt.font(700))
		b.add_theme_font_size_override("font_size", 16)
		b.mouse_entered.connect(func() -> void: Audio.play_sfx("hover"))
		b.pressed.connect(_on_difficulty.bind(id))
		UITheme.animate_key(b)
		cell.add_child(b)
		_diff_buttons.append(b)
		_diff_name_keys.append(name_key)

		var desc := Label.new()
		desc.text = Loc.t(desc_key)
		desc.add_theme_font_size_override("font_size", 12)
		desc.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.custom_minimum_size = Vector2(0.0, 30.0)
		desc.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cell.add_child(desc)
		_diff_descs.append(desc)
		_diff_desc_keys.append(desc_key)

	_refresh_difficulty()


func _refresh_difficulty() -> void:
	var current: String = str(Game.settings.get("difficulty", "normal"))
	var known := false
	for d in DIFFICULTIES:
		if str(d.get("id")) == current:
			known = true
			break
	if not known:
		current = "normal"
	for i in DIFFICULTIES.size():
		var id: String = str(DIFFICULTIES[i].get("id"))
		_diff_buttons[i].set_pressed_no_signal(id == current)


func _on_difficulty(id: String) -> void:
	Audio.play_sfx("click")
	Game.set_setting("difficulty", id)
	_refresh_difficulty()


func _add_mode(parent: Control, mode_id: String, name_key: String, desc_key: String) -> void:
	var ink: Color = INKS.get(mode_id, ArkArt.AQUA)
	var b := Button.new()
	b.custom_minimum_size = Vector2(348, 410)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_stylebox_override("normal", UITheme.key_box(ArkArt.INK, Color(ink, 0.50), 1, 11, 0.2, 16))
	b.add_theme_stylebox_override("hover", UITheme.key_box(ArkArt.INK.lerp(ink, 0.13), ink, 2, 11, 0.9, 16))
	b.add_theme_stylebox_override("pressed", UITheme.key_box(ArkArt.INK.lerp(ink, 0.22), ink, 2, 11, 1, 16))
	b.add_theme_stylebox_override("focus", UITheme.key_box(Color.TRANSPARENT, ink, 2, 11, 0.55, 16))
	b.mouse_entered.connect(func() -> void: Audio.play_sfx("hover"))
	b.pressed.connect(_on_mode.bind(mode_id))
	UITheme.animate_key(b)
	parent.add_child(b)
	_mode_buttons.append(b)
	_mode_name_keys.append(name_key)
	if _first == null:
		_first = b
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 17)
	b.add_child(col)
	col.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 15
	col.offset_right = -15
	col.offset_top = 15
	col.offset_bottom = -15
	var art := ArkArt.picture(load(LANDSCAPES[mode_id]), Vector2(0, 218), true)
	col.add_child(art)
	var name_l := Label.new()
	name_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_l.add_theme_font_override("font", ArkArt.font(730))
	name_l.add_theme_font_size_override("font_size", 25)
	name_l.add_theme_color_override("font_color", ink)
	col.add_child(name_l)
	_mode_titles.append(name_l)
	var d := Label.new()
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	d.mouse_filter = Control.MOUSE_FILTER_IGNORE
	d.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	d.add_theme_font_size_override("font_size", 18)
	d.add_theme_color_override("font_color", Color("#d4e6f5"))
	col.add_child(d)
	_mode_descs.append(d)
	_mode_desc_keys.append(desc_key)

func _on_mode(mode_id: String) -> void:
	if mode_id == "campaign":
		campaign_requested.emit()   # no click: the Host map window plays its own panel_open
		return
	Audio.play_sfx("click")
	_show_setup(mode_id)


## Step 2 for endless / sandbox.
func _show_setup(mode_id: String) -> void:
	_mode = mode_id
	_layout = 0
	_vista.visible = mode_id != "sandbox"
	_choices.visible = mode_id == "sandbox"
	if _choices.visible and _choice_buttons.is_empty():
		_build_layouts()
	_vista.texture = load(LANDSCAPES[mode_id])
	_step_modes.visible = false
	_step_setup.visible = true
	if TouchGestures.enabled():
		_fit_modes()
	_rebuild_texts()
	UIMotion.refresh(_step_setup)
	if _start_btn != null:
		_start_btn.grab_focus()


func _show_modes() -> void:
	_mode = ""
	_step_setup.visible = false
	_step_modes.visible = true
	if TouchGestures.enabled():
		_fit_modes()
	UIMotion.refresh(_step_modes)
	focus_first()


func _on_start() -> void:
	if _mode == "":
		return
	Audio.play_sfx("click")
	if _mode == "sandbox" and _layout > 0:
		if not PracticeBoards.start(_layout):
			_practice_note.text = Loc.t("LAB_ERROR")
			Audio.play_sfx("error")
		return
	var txt: String = _seed_edit.text.strip_edges()
	var seed_value := 0
	if txt.is_valid_int():
		seed_value = int(txt)
	start_requested.emit(_mode, seed_value)


## The seed is a whole number: anything else typed into it is dropped as it is typed.
func _on_seed_changed(t: String) -> void:
	var clean := ""
	for ch in t:
		if ch >= "0" and ch <= "9":
			clean += ch
	if clean != t:
		var caret := _seed_edit.caret_column
		_seed_edit.text = clean
		_seed_edit.caret_column = mini(caret, clean.length())


func _on_dice() -> void:
	Audio.play_sfx("click")
	_seed_edit.text = str(randi_range(1, 999999999))
	_seed_edit.caret_column = _seed_edit.text.length()


func _on_back() -> void:
	Audio.play_sfx("click")
	_show_modes()


## No sound here: the main menu closes the window with UIMotion.close (panel_close, × and Esc alike).
func _on_close() -> void:
	closed.emit()


## Esc on step 2 goes back to the modes; on step 1 the menu closes the window.
func _unhandled_input(event: InputEvent) -> void:
	if not _step_setup.visible or not is_visible_in_tree():
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
			get_viewport().set_input_as_handled()
			_on_back()


func focus_first() -> void:
	if _first != null:
		_first.grab_focus()


func _rebuild_texts() -> void:
	if _title == null:
		return
	_title.text = Loc.t("MENU_NEW_GAME")
	_seed_label.text = Loc.t("MENU_SEED")
	_seed_edit.placeholder_text = Loc.t("MENU_SEED_HINT")
	_seed_edit.tooltip_text = Loc.t("UIP_NG_SEED_TIP")
	_dice_btn.tooltip_text = Loc.t("UIP_NG_DICE")
	_back_btn.text = Loc.t("UIP_NG_BACK")
	_start_btn.text = Loc.t("UIP_NG_START")
	_diff_label.text = Loc.t("MENU_DIFFICULTY")
	for i in _diff_buttons.size():
		_diff_buttons[i].text = Loc.t(_diff_name_keys[i])
		_diff_descs[i].text = Loc.t(_diff_desc_keys[i])
	for i in _mode_buttons.size():
		_mode_titles[i].text = Loc.t(_mode_name_keys[i])
		_mode_buttons[i].accessibility_name = _mode_titles[i].text
		_mode_descs[i].text = Loc.t(_mode_desc_keys[i])
	if _mode != "":
		for m in MODES:
			if str(m.get("id")) == _mode:
				_setup_title.text = Loc.t(str(m.get("name")))
				_setup_desc.text = Loc.t(str(m.get("desc")))
	_refresh_layouts()


static var _dice_tex: Texture2D

## A small drawn die (five pips) for the random-seed key. Cached.
static func _dice_icon() -> Texture2D:
	if _dice_tex != null:
		return _dice_tex
	var n := 22
	var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var face := Color(UITheme.ACCENT, 0.9)
	var pips: Array[Vector2] = [Vector2(6.5, 6.5), Vector2(15.5, 6.5), Vector2(11, 11), Vector2(6.5, 15.5), Vector2(15.5, 15.5)]
	for y in n:
		for x in n:
			var p := Vector2(float(x) + 0.5, float(y) + 0.5)
			# rounded square outline (radius 4) of the die
			var q := Vector2(clampf(p.x, 5.0, 17.0), clampf(p.y, 5.0, 17.0))
			var d: float = p.distance_to(q) - 4.0
			var col := Color(0, 0, 0, 0)
			col = col.blend(Color(face, face.a * clampf(1.2 - absf(d + 0.2), 0.0, 1.0)))
			for c in pips:
				var pd: float = p.distance_to(c) - 1.7
				col = col.blend(Color(face, face.a * clampf(0.5 - pd, 0.0, 1.0)))
			img.set_pixel(x, y, col)
	_dice_tex = ImageTexture.create_from_image(img)
	return _dice_tex


func _spacer(w: int) -> Control:
	var c := Control.new()
	c.custom_minimum_size = Vector2(w, w)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c

## The same blueprints drive the three illustrations and the playable grid.
## Build them lazily when the player actually enters the Petri Dish.
func _build_layouts() -> void:
	var group := ButtonGroup.new()
	for n in PracticeBoards.BOARDS.size():
		var b := Button.new()
		b.custom_minimum_size = Vector2(242, 212)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		b.toggle_mode = true
		b.button_group = group
		b.pressed.connect(_select_layout.bind(n))
		b.mouse_entered.connect(func() -> void: Audio.play_sfx("hover"))
		b.add_theme_stylebox_override("normal", UITheme.kbox(ArkArt.INK, 10, Color(ArkArt.AQUA, 0.26), 1, 4))
		b.add_theme_stylebox_override("hover", UITheme.kbox(Color("#152a39"), 10, ArkArt.AQUA, 1, 4))
		b.add_theme_stylebox_override("pressed", UITheme.kbox(Color("#12353c"), 10, ArkArt.AQUA, 2, 4))
		b.add_theme_stylebox_override("hover_pressed", b.get_theme_stylebox("pressed"))
		b.add_theme_stylebox_override("focus", UITheme.kbox(Color.TRANSPARENT, 10, Color.WHITE, 1, 4))
		_choices.add_child(b)
		_choice_buttons.append(b)
		var art: Control
		if n == 0:
			art = ArkArt.picture(load(LANDSCAPES.sandbox), Vector2.ZERO, true)
		else:
			var demo := PracticeBoards.build(n, "normal")
			if demo == null:
				b.disabled = true
				art = Control.new()
			else:
				demo.process_mode = Node.PROCESS_MODE_DISABLED
				b.add_child(demo)
				demo.network.rebuild(demo)
				demo.network.compute(demo)
				var data := TacticalScan.new(demo)
				data.refresh()
				var view := TacticalChart.new()
				view.setup(data, null, true)
				view.tick(0.0)
				art = view
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(art)
		art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		art.offset_left = 10
		art.offset_right = -10
		art.offset_top = 10
		art.offset_bottom = -49
		var label := Label.new()
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_override("font", ArkArt.font(690))
		label.add_theme_font_size_override("font_size", 20)
		b.add_child(label)
		label.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
		label.offset_top = -48
		label.offset_bottom = -4
		_choice_titles.append(label)

func _select_layout(n: int) -> void:
	_layout = n
	Audio.play_sfx("click")
	_rebuild_texts()

func _resume_practice() -> void:
	if _mode != "sandbox" or _layout == 0:
		return
	if not PracticeBoards.resume(_layout):
		_practice_note.text = Loc.t("LAB_ERROR")
		_resume_btn.hide()
		Audio.play_sfx("error")
	else:
		Audio.play_sfx("click")

func _refresh_layouts() -> void:
	var practice := _mode == "sandbox" and _layout > 0
	_seed_row.visible = not practice
	_practice_note.visible = practice
	_resume_btn.hide()
	if _mode != "sandbox":
		return
	_choices.accessibility_name = Loc.t("LAB_CARDS")
	for n in _choice_buttons.size():
		var active := n == _layout
		var caption := PracticeBoards.title(n)
		_choice_buttons[n].accessibility_name = caption
		_choice_buttons[n].set_pressed_no_signal(active)
		_choice_titles[n].text = caption
		_choice_titles[n].add_theme_color_override("font_color", ArkArt.AQUA if active else ArkArt.BRIGHT)
	if practice:
		_setup_title.text = PracticeBoards.title(_layout)
		_setup_desc.text = TouchGestures.phrase("LAB_GOAL_" + str(PracticeBoards.BOARDS[_layout]).to_upper())
		_practice_note.text = Loc.t("LAB_NOTE")
		_start_btn.text = Loc.t("LAB_START")
		var save := PracticeBoards.saved(_layout)
		if not save.is_empty():
			var elapsed := maxi(0, int(save.get("time", 0)))
			var stamp := "%02d:%02d" % [floori(elapsed / 60.0), elapsed % 60]
			_resume_btn.text = Loc.t("LAB_RESUME", [stamp])
			_resume_btn.show()
			_start_btn.text = Loc.t("LAB_NEW")
			_practice_note.text = Loc.t("LAB_NOTE_SAVED")
