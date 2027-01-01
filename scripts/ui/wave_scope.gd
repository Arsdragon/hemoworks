extends CanvasLayer
## Preview the actual queues, without spawning enemies or consuming randomness.
## The strip belongs to the live HUD. Only the expanded schedule pauses the tree.
const AQUA := Color("#63fdeb")
const ICE := Color("#effaff")
const MIST := Color("#afd1e0")
const PINK := Color("#ff899e")
const LILAC := Color("#d2a4ff")
const INK := Color("#07152a")
const LIMIT := 8
const SHEET := Vector2(1440, 808)
const ALERT_TIME := 10.0

var is_open := false
var strip: Button
var target: Button
var _hud
var _world
var _waves
var _sim: Sim
var _cards: Array[Button] = []
var _studies: Array[Button] = []
var _next: Dictionary = {}
var _seen_wave := -1
var _boss
var _remnant
var _has_mother := false
var _span := 0.0
var _shade: ColorRect
var _frame: Panel
var _back: Button
var _next_wave: Button
var _tall := false
var _detail: Control
var _prev: Button
var _following: Button
var _first := 1
var _selected := 1
var _resume_tree := false

func setup(hud, world) -> void:
	name = "WaveScope"
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = 9
	_hud = hud
	_world = world
	_waves = world.waves
	_sim = hud.sim
	if _hud.touch != null:
		get_viewport().size_changed.connect(_fit_scope, CONNECT_DEFERRED)
	strip = _button(_hud._call_wave_button.get_parent(), Rect2(), "", open, AQUA)
	strip.name = "Forecast"
	LivingRim.inset(strip, AQUA)
	strip.get_parent().move_child(strip, _hud._call_wave_button.get_index())
	strip.custom_minimum_size = Vector2(0, 85 if _hud.touch != null else 75)
	strip.draw.connect(_draw_strip)
	target = _button(_hud._root, Rect2(0, 0, 486, 76), "", _target_boss, PINK)
	target.name = "SporeMother"
	LivingRim.inset(target, PINK)
	target.anchor_left = 0.5
	target.anchor_right = 0.5
	target.offset_left = -243
	target.offset_right = 243
	target.offset_top = 133
	target.offset_bottom = 209
	target.draw.connect(_draw_target)
	target.visible = false
	Loc.language_changed.connect(_translate)
	_sim.game_over.connect(_ended)
	_translate()
	refresh()

func _translate() -> void:
	strip.tooltip_text = Loc.t("SCOPE_HELP") + ("   ·   F2" if _hud.touch == null else "")
	target.tooltip_text = Loc.t("SCOPE_ZOOM")
	target.accessibility_name = target.tooltip_text
	if is_open:
		close(false)
	strip.queue_redraw()
	target.queue_redraw()

func _ended(_won: bool) -> void:
	if is_open:
		close(false)
	target.hide()
	strip.hide()

func _button(parent: Control, rect: Rect2, text: String, action: Callable, ink: Color) -> Button:
	var b := Button.new()
	parent.add_child(b)
	b.position = rect.position
	b.size = rect.size
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_override("font", ArkArt.font(650))
	b.add_theme_font_size_override("font_size", 21)
	b.add_theme_color_override("font_color", ink)
	b.add_theme_stylebox_override("normal", UITheme.key_box(INK, Color(ink, 0.44), 1, 3))
	b.add_theme_stylebox_override("hover", UITheme.key_box(INK.lerp(ink, 0.10), ink, 2, 3, 0.2))
	b.add_theme_stylebox_override("pressed", UITheme.key_box(INK.lerp(ink, 0.23), ICE, 2, 3))
	b.add_theme_stylebox_override("disabled", UITheme.key_box(Color(INK, 0.7), Color(ink, 0.16), 1, 3))
	b.pressed.connect(action)
	return b

static func _word(node: Control, title: String, x: float, y: float, pt: int, ink: Color, w: float, align: int = HORIZONTAL_ALIGNMENT_LEFT, weight: int = 650) -> void:
	node.draw_string(ArkArt.font(weight), Vector2(x, y), title, align, w, pt, ink)

static func _icon(node: Control, id: String, x: float, y: float, side: float) -> void:
	var tex := ArkArt.field_icon(id)
	if tex != null:
		node.draw_texture_rect(tex, Rect2(x, y, side, side), false)

func _last() -> int:
	# Manual and endless waves cycle, so preview a rolling window.
	return int(_waves.total_waves) if _sim.mode == "campaign" else int(_waves.wave) + LIMIT * 2

func refresh() -> void:
	if _sim.ended or _waves == null:
		return
	var n: int = _waves.wave
	if n != _seen_wave:
		_seen_wave = n
		_next = _hud._wave_composition(n + 1)
		_has_mother = _next.has("spore_mother")
		_span = _waves.delay_before(n + 1)
		strip.visible = not _next.is_empty()
		var info := PackedStringArray([Loc.t("SCOPE_NUM", [n + 1])])
		for id: String in _next:
			info.append("%s ×%d" % [Loc.field(Defs.enemy(id), "name"), _next[id]])
		strip.accessibility_name = " · ".join(info)
	# Track the same living boss even when two waves have been called together.
	if _boss == null or not _boss.alive:
		_boss = null
		if _world.enemies != null:
			for e in _world.enemies.enemies:
				if e.alive and e.behaviour == "boss":
					_boss = e
					break
	if not _next.is_empty():
		strip.queue_redraw()
	# Stationary sources do not walk towards the heart. Once the final
	# queue drains, let the player find the pocket keeping the ward open.
	_remnant = null
	if _boss == null and _sim.mode == "campaign" and n >= _waves.total_waves \
			and _waves.total_waves > 0 and _waves.scheduled_count() == 0 and _world.enemies != null:
		var count: int = _world.enemies.count()
		for e in _world.enemies.enemies:
			if e.alive and e.behaviour == "sac":
				_remnant = e
				break
			if e.alive and count <= 5 and _remnant == null:
				_remnant = e
	var imminent: bool = warning()
	target.visible = (_boss != null or _remnant != null or imminent) and not _hud._wave_banner.visible
	if target.visible:
		target.offset_top = _hud._target_top if _hud.touch != null else (165 if _hud._goal_panel.visible else 133)
		target.offset_bottom = target.offset_top + 76
		target.tooltip_text = Loc.t("SCOPE_ZOOM" if _boss != null else "SCOPE_HELP")
		if _remnant != null:
			target.tooltip_text = Loc.t("SCOPE_POCKET", [Loc.field(_remnant.def, "name")])
		target.accessibility_name = target.tooltip_text
		target.queue_redraw()

func warning() -> bool:
	return _boss == null and _has_mother and _span > 0 and _waves.time_to_next > 0 and _waves.time_to_next <= ALERT_TIME

func _draw_strip() -> void:
	if _next.is_empty():
		return
	var w := strip.size.x
	var h := strip.size.y
	var tone := PINK if _has_mother else AQUA
	var n: int = _waves.wave + 1
	var manual := _sim.mode == "sandbox"
	var clock: String = Loc.t("SCOPE_MANUAL") if manual else _hud._format_clock(_waves.time_to_next, true)
	_word(strip, Loc.t("SCOPE_NUM", [n]), 10, 20, 15, ICE, w - 100)
	_word(strip, clock, w - 101, 20, 15, tone, 78, HORIZONTAL_ALIGNMENT_RIGHT)
	_word(strip, "›", w - 17, 21, 22, tone, 15)
	var fraction := 1.0 if manual else clampf(1.0 - float(_waves.time_to_next) / maxf(0.001, _span), 0.0, 1.0)
	var segments := mini(int(_waves.total_waves), 24) if _sim.mode == "campaign" else 1
	var stride := (w - 18) / maxi(segments, 1)
	for i in segments:
		var value := fraction if segments == 1 else clampf(float(n - 1 - i) + fraction, 0.0, 1.0)
		var rc := Rect2(10 + stride * i, 27, stride - 2, 4)
		strip.draw_rect(rc, Color(tone, 0.2))
		rc.size.x *= value
		strip.draw_rect(rc, tone)
	var count := _next.size()
	var gap := (w - 10) / count
	var side := minf(gap - 24, h - 37)
	var x := 5.0
	for id: String in _next:
		var px := x + (gap - side - 24) * 0.5
		_icon(strip, id, px, 33 + (h - 36 - side) * 0.5, side)
		_word(strip, "×%d" % _next[id], px + side, 39 + (h - 35) * 0.5, 14 if count > 3 else 16, PINK if id == "spore_mother" else ICE, 32)
		x += gap

func _draw_target() -> void:
	var focus = _boss if _boss != null else _remnant
	if focus == null and not warning():
		return
	var frac: float
	var left: String
	var right: String
	if focus == null:
		frac = clampf(float(_waves.time_to_next) / ALERT_TIME, 0.0, 1.0)
		left = Loc.t("SCOPE_BOSS", [int(ceil(_waves.time_to_next))])
		right = ""
	else:
		frac = clampf(float(focus.hp) / maxf(1.0, focus.max_hp), 0.0, 1.0)
		left = Loc.field(focus.def, "name")
		right = "%d / %d" % [ceili(focus.hp), ceili(focus.max_hp)]
	_icon(target, "spore_mother" if focus == null else str(focus.def_id), 12, 5, 66)
	_word(target, left, 88, 33, 22, PINK, 364 if right.is_empty() else 207, HORIZONTAL_ALIGNMENT_LEFT, 750)
	_word(target, right, 258, 33, 19, ICE, 193, HORIZONTAL_ALIGNMENT_RIGHT)
	_word(target, "›", 461, 44, 30, ICE, 22)
	for i in 20:
		var rc := Rect2(88 + i * 18, 46, 16, 8)
		var tint := LILAC.lerp(PINK, i / 19.0)
		target.draw_rect(rc, Color(tint, 0.20))
		rc.size.x *= clampf(frac * 20 - i, 0, 1)
		target.draw_rect(rc, tint)

func _target_boss() -> void:
	if _boss != null and _boss.alive:
		_hud.tactical._jump(_boss.pos)
	elif _remnant != null and _remnant.alive:
		_hud.tactical._jump(_remnant.pos)
	elif warning():
		open()

func _can_open() -> bool:
	return not (_sim.ended or get_tree().paused or _hud.is_menu_open() or _hud._evo_open()
		or _hud._controls_open or _hud._text_focused() or _world.has_node("WardIntro")
		or _world.build_tool.is_drawing() or _last() < 1)

func open() -> void:
	if is_open or not _can_open():
		return
	if _hud.touch != null:
		_hud.touch.gestures.cancel()
	is_open = true
	_resume_tree = not get_tree().paused
	get_tree().paused = true
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null:
		focused.release_focus()
	_build_sheet()
	_go_next()
	Audio.play_sfx("panel_open")

func close(sound: bool = true) -> void:
	if not is_open:
		return
	is_open = false
	_shade.hide()
	_shade.queue_free()
	_cards.clear()
	_studies.clear()
	if _resume_tree and not _sim.ended and not _hud.is_menu_open():
		get_tree().paused = false
	_resume_tree = false
	if sound:
		Audio.play_sfx("click")

func _input(event: InputEvent) -> void:
	if _hud._lab != null:
		return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	var key := event as InputEventKey
	if not is_open:
		if key.keycode == KEY_F2 and not (key.ctrl_pressed or key.meta_pressed or key.alt_pressed) and _can_open():
			open()
			get_viewport().set_input_as_handled()
		return
	get_viewport().set_input_as_handled()
	match key.keycode:
		KEY_ESCAPE, KEY_F2, KEY_ENTER, KEY_KP_ENTER:
			close()
		KEY_RIGHT, KEY_DOWN:
			_select(_selected + 1)
		KEY_LEFT, KEY_UP:
			_select(_selected - 1)
		KEY_M:
			if not _studies.is_empty():
				_studies.front().pressed.emit()
		KEY_HOME:
			_go_next()
		KEY_END:
			_select(_last())

func _build_sheet() -> void:
	_shade = ColorRect.new()
	_shade.color = Color("#040919e5")
	_shade.theme = ArkArt.theme()
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shade.mouse_force_pass_scroll_events = false
	add_child(_shade)
	_frame = Panel.new()
	_frame.add_theme_stylebox_override("panel", UITheme.window_box(14, AQUA))
	_shade.add_child(_frame)
	_frame.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_frame.offset_left = -SHEET.x * 0.5
	_frame.offset_right = SHEET.x * 0.5
	_frame.offset_top = -SHEET.y * 0.5
	_frame.offset_bottom = SHEET.y * 0.5
	MonitorBox.animate(_frame)
	_frame.draw.connect(_draw_sheet)
	_back = _button(_frame, Rect2(1214, 24, 194, 60), Loc.t("SCOPE_BACK"), close, AQUA)
	_prev = _button(_frame, Rect2(30, 108, 60, 108), "‹", _page.bind(-1), MIST)
	_prev.accessibility_name = Loc.t("SCOPE_PREV")
	_following = _button(_frame, Rect2(1350, 108, 60, 108), "›", _page.bind(1), MIST)
	_following.accessibility_name = Loc.t("SCOPE_FUTURE")
	for i in LIMIT:
		var b := _button(_frame, Rect2(104 + i * 155, 108, 146, 108), "", _choose.bind(i), AQUA)
		b.draw.connect(_draw_card.bind(i))
		_cards.append(b)
	_detail = Control.new()
	_frame.add_child(_detail)
	_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail.position = Vector2(28, 234)
	_detail.size = Vector2(1384, 475)
	_detail.draw.connect(_draw_details)
	_next_wave = _button(_frame, Rect2(1076, 726, 330, 56), Loc.t("SCOPE_OPEN_NEXT"), _go_next, AQUA)

	if _hud.touch != null:
		_fit_scope()

func _fit_scope() -> void:
	if not is_open or not is_instance_valid(_frame):
		return
	_tall = PhoneLayout.portrait(get_viewport().get_visible_rect().size)
	PhoneLayout.sheet(_frame, Vector2(868, 1328) if _tall else SHEET, _tall)
	_back.position.x = 642 if _tall else 1214
	_prev.size.y = 230 if _tall else 108
	_following.size.y = _prev.size.y
	_following.position.x = 778 if _tall else 1350
	for i in _cards.size():
		var card := _cards[i]
		card.position = Vector2(118 + (i % 4) * 161, 108 + floori(i / 4.0) * 122) if _tall else Vector2(104 + i * 155, 108)
	_detail.position = Vector2(28, 364 if _tall else 234)
	_detail.size = Vector2(812, 817) if _tall else Vector2(1384, 475)
	_next_wave.position = Vector2(506, 1222) if _tall else Vector2(1076, 726)
	_next_wave.size.y = 76 if _tall else 56
	_fit_studies()
	_detail.queue_redraw()
	_frame.queue_redraw()

func _go_next() -> void:
	_select(mini(int(_waves.wave) + 1, _last()))

func _choose(slot: int) -> void:
	_select(_first + slot)

func _page(dir: int) -> void:
	_select(_first + (LIMIT if dir > 0 else -1))

func _select(n: int) -> void:
	_selected = clampi(n, 1, _last())
	_first = 1 + floori(float(_selected - 1) / LIMIT) * LIMIT
	_prev.disabled = _first <= 1
	_following.disabled = _first + LIMIT > _last()
	for i in LIMIT:
		var btn := _cards[i]
		var wave := _first + i
		btn.visible = wave <= _last()
		if not btn.visible:
			continue
		var groups: Dictionary = _hud._wave_composition(wave)
		var tone := PINK if groups.has("spore_mother") else AQUA
		btn.accessibility_name = Loc.t("SCOPE_NUM", [wave]) + " · " + _arrival(wave)
		btn.add_theme_stylebox_override("normal", UITheme.key_box(INK.lerp(tone, 0.17) if _selected == wave else INK,
			tone if _selected == wave else Color(tone, 0.32), 2 if _selected == wave else 1, 3))
		btn.queue_redraw()
	_detail.queue_redraw()
	for old in _studies:
		_detail.remove_child(old)
		old.queue_free()
	_studies.clear()
	for group: Dictionary in _waves.forecast(_selected):
		var id := str(group.enemy)
		# The portrait, name and count are one large target on a phone.
		var b := _button(_detail, Rect2(), "", _hud._open_model.bind(id,true), LILAC)
		b.accessibility_name = Loc.t("LAB_PICK", [Loc.field(Defs.enemy(id),"name")])
		b.tooltip_text = Loc.t("LAB_OPEN")
		b.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
		b.add_theme_stylebox_override("hover", UITheme.key_box(Color(LILAC,.065), Color(LILAC,.48),1,4))
		b.add_theme_stylebox_override("pressed", UITheme.key_box(Color(LILAC,.115), LILAC,1,4))
		b.set_meta("model", id)
		_studies.append(b)
	_fit_studies()

func _fit_studies() -> void:
	for i in _studies.size():
		var b := _studies[i]
		var y := 86 + (181 if _tall else 96)*i
		b.position = Vector2(6,y)
		b.size = Vector2(361,88)

func _arrival(n: int) -> String:
	if n <= _waves.wave:
		return Loc.t("SCOPE_OLD") if n < _waves.wave else Loc.t("SCOPE_NOW")
	if _sim.mode == "sandbox":
		return Loc.t("SCOPE_OFF")
	var eta: float = _waves.time_to_next
	for j in range(int(_waves.wave) + 2, n + 1):
		eta += _waves.delay_before(j)
	return Loc.t("SCOPE_LATER", [_hud._format_clock(eta, true)])

func _draw_card(i: int) -> void:
	if not is_open or _cards.size() <= i:
		return
	var n := _first + i
	if n > _last():
		return
	var b := _cards[i]
	var groups: Dictionary = _hud._wave_composition(n)
	var tone := PINK if groups.has("spore_mother") else AQUA
	_word(b, Loc.t("SCOPE_NUM", [n]), 5, 28, 19, tone if n == _selected else ICE, 136, HORIZONTAL_ALIGNMENT_CENTER)
	var side := minf(39, 130.0 / maxi(1, groups.size()))
	var x := (146 - side * groups.size()) * 0.5
	for key: String in groups:
		_icon(b, key, x, 53 - side / 2, side)
		x += side
	_word(b, _arrival(n), 6, 92, 16, tone if n > _waves.wave else MIST, 134, HORIZONTAL_ALIGNMENT_CENTER)

func _draw_sheet() -> void:
	_icon(_frame, "breach", 37, 22, 62)
	_word(_frame, Loc.t("SCOPE_TITLE"), 115, 67, 36, ICE, 510, HORIZONTAL_ALIGNMENT_LEFT, 780)
	if _tall:
		_word(_frame, Loc.t("SCOPE_PAUSED"), 115, 93, 18, MIST, 438)
		_frame.draw_line(Vector2(35, 1194), Vector2(833, 1194), Color(MIST, 0.25))
		var note := Loc.t("SCOPE_MANUAL_HINT" if _sim.mode == "sandbox" else "SCOPE_BASE")
		_frame.draw_multiline_string(ArkArt.font(500), Vector2(35, 1235), note, HORIZONTAL_ALIGNMENT_LEFT, 448, 18, 4, MIST)
		return
	_word(_frame, Loc.t("SCOPE_PAUSED"), 741, 62, 20, MIST, 432, HORIZONTAL_ALIGNMENT_RIGHT)
	_frame.draw_line(Vector2(35, 712), Vector2(1405, 712), Color(MIST, 0.25))
	_word(_frame, Loc.t("SCOPE_MANUAL_HINT" if _sim.mode == "sandbox" else "SCOPE_BASE"), 41, 760, 17, MIST, 1018, HORIZONTAL_ALIGNMENT_LEFT, 500)

func _draw_details() -> void:
	if not is_open:
		return
	var groups: Array = _waves.forecast(_selected)
	var total := 0
	for group: Dictionary in groups:
		total += int(group.left)
	_word(_detail, Loc.t("SCOPE_NUM", [_selected]) + "   /   " + _arrival(_selected), 14, 35, 26, AQUA, 700)
	_word(_detail, Loc.t("SCOPE_SCAN", [total]), 450 if _tall else 751, 35, 20, ICE, 342 if _tall else 613, HORIZONTAL_ALIGNMENT_RIGHT)
	var headers := ["SCOPE_BODY", "SCOPE_VITAL", "SCOPE_HIT", "SCOPE_ARRIVAL", "SCOPE_INFO"]
	for i in (4 if _tall else headers.size()):
		_word(_detail, Loc.t(headers[i]), [18, 381, 520, 632, 821][i], 73, 17, MIST, 270)
	var box := UITheme.card_box(Color(AQUA, 0.22), 4)
	for i in groups.size():
		var g: Dictionary = groups[i]
		var id := str(g.enemy)
		var d := Defs.enemy(id)
		var y := 86.0 + (181 if _tall else 96) * i
		var tone := PINK if id == "spore_mother" else LILAC
		_detail.draw_style_box(box, Rect2(6, y, 800, 170) if _tall else Rect2(6, y, 1370, 88))
		_icon(_detail, id, 17, y + 7, 72)
		_word(_detail, Loc.field(d, "name"), 102, y + 37, 21, ICE, 275)
		_word(_detail, "×%d" % int(g.left), 102, y + 68, 22, tone, 190)
		_detail.draw_style_box(UITheme.key_box(INK, Color(LILAC,.54),1,5), Rect2(205,y+43,153,37))
		_word(_detail, Loc.t("LAB_OPEN"), 205, y+68, 19, LILAC, 153, HORIZONTAL_ALIGNMENT_CENTER)
		var hp: float = maxf(1.0, Defs.num(d, "hp", 40.0) * _sim.diff("enemy_hp")) * float(g.hp_mult)
		var hit: float = maxf(0.0, Defs.num(d, "damage", 5.0) * _sim.diff("enemy_damage"))
		_word(_detail, str(ceili(hp)), 381, y + 52, 23, AQUA, 138)
		_word(_detail, _hud._num(hit), 520, y + 52, 23, PINK, 106)
		_word(_detail, Loc.t("SCOPE_SAC" if g.spawn == "inland" else "SCOPE_EDGE"), 632, y + 52, 19, tone, 180)
		_detail.draw_multiline_string(ArkArt.font(500), Vector2(22, y + 105) if _tall else Vector2(821, y + 29), Loc.field(d, "desc"),
			HORIZONTAL_ALIGNMENT_LEFT, 754 if _tall else 533, 19 if _tall else 17, 3, ICE)
