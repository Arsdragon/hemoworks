class_name WardIntro
extends CanvasLayer
## Full-screen title card shown when a campaign ward starts: the disease's painting
## (assets/branding/wards/<id>.png), its name, what makes it special, and the symbiont's log.
## The simulation waits underneath; a click, Space, Enter or Esc starts the ward (the first one
## during the entrance only completes it). While the card is up it swallows every key, so no
## hotkey fires behind it.

const START_KEYS := [KEY_SPACE, KEY_ENTER, KEY_ESCAPE, KEY_KP_ENTER]
const LINE_W := 220.0

var sim
var _root: Control
var _column: VBoxContainer
var _wash: TextureRect
var _done := false
var _was_paused := false
var _art: TextureRect
var _line: ColorRect
var _log_text: Label
var _hint: Label
## [node, delay] pairs of the staggered entrance
var _items: Array = []
var _stagger: Tween
var _staggering := false
var _kb: Tween
var _fade_tw: Tween
## the painting, its shade and the text: they fade in over the opaque dark backdrop, so the world
## underneath never shows through before the card has covered it
var _fade_nodes: Array[CanvasItem] = []

func setup(s) -> void:
	sim = s
	layer = 9
	process_mode = Node.PROCESS_MODE_ALWAYS
	if sim.level_id == "" or sim.time > 1.0:
		queue_free()
		return
	var args := OS.get_cmdline_user_args()
	if not args.is_empty() and not ("--wardintro" in args):
		queue_free()
		return
	_was_paused = sim.paused
	sim.paused = true
	_build()

func _build() -> void:
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.theme = ArkArt.theme()
	_root.gui_input.connect(_on_input)
	add_child(_root)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.02, 0.05)
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bg)
	var path := "res://assets/branding/wards/%s.png" % sim.level_id
	if not ResourceLoader.exists(path):
		path = "res://assets/branding/keyart_graded.png"
	_art = TextureRect.new()
	_art.texture = load(path)
	_art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_art)
	_fade_nodes.append(_art)
	# darken the left side for the text: dense under the whole text column, gone by 3/4 of the width
	var shade := TextureRect.new()
	var gr := Gradient.new()
	gr.set_color(0, Color(0.016, 0.026, 0.09, 0.96))
	gr.set_color(1, Color(0.03, 0.02, 0.06, 0.0))
	gr.add_point(0.5, Color(0.018, 0.024, 0.084, 0.66))
	gr.add_point(0.75, Color(0.03, 0.02, 0.06, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = gr
	gt.width = 256
	gt.height = 4
	shade.texture = gt
	shade.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	shade.stretch_mode = TextureRect.STRETCH_SCALE
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(shade)
	_fade_nodes.append(shade)

	var col := VBoxContainer.new()
	_column = col
	_wash = shade
	col.anchor_top = 0.5
	col.anchor_bottom = 0.5
	col.offset_left = 78.0
	col.offset_right = 722.0
	col.offset_top = -300.0
	col.offset_bottom = 280.0
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 14)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(col)
	_fade_nodes.append(col)
	var lv: Dictionary = sim.level
	var kicker := _label(_kicker_text(lv), 18, UITheme.ACCENT)
	kicker.uppercase = true   # TextServer casing (String.to_upper misses Cyrillic)
	col.add_child(kicker)
	_items.append([kicker, 0.10])
	var title := _label(Loc.field(lv, "name"), 68, Color("#fff1e3"))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_font_override("font", ArkArt.font(790))
	title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.6))
	title.add_theme_constant_override("shadow_offset_y", 4)
	col.add_child(title)
	_items.append([title, 0.25])
	# an ECG-like accent line under the title (it grows out under the name)
	_line = ColorRect.new()
	_line.color = Color(UITheme.PINK, 0.85)
	_line.custom_minimum_size = Vector2(LINE_W, 3.0)
	_line.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(_line)
	var desc := _label(Loc.field(lv, "desc"), 21, UITheme.TEXT)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_color_override("font_outline_color", Color(0.03, 0.02, 0.06, 0.55))
	desc.add_theme_constant_override("outline_size", 6)
	col.add_child(desc)
	_items.append([desc, 0.45])
	var waves := _label(Loc.t("WI_WAVES", [(lv.get("waves", []) as Array).size()]), 17, UITheme.TEXT_DIM)
	col.add_child(waves)
	_items.append([waves, 0.55])
	var log_entry: Dictionary = _lore_entry()
	if not log_entry.is_empty():
		var log_box := PanelContainer.new()
		log_box.add_theme_stylebox_override("panel", UITheme.monitor_box(UITheme.ACCENT, 12))
		log_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		col.add_child(log_box)
		_items.append([log_box, 0.70])
		var lb := VBoxContainer.new()
		lb.add_theme_constant_override("separation", 6)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 16)
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		log_box.add_child(row)
		row.add_child(ArkArt.glyph("symbiont", 55))
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(lb)
		lb.add_child(_label(Loc.field(log_entry, "title"), 15, UITheme.ACCENT))
		_log_text = _label(Loc.field(log_entry, "text"), 17, Color(0.86, 0.94, 0.96))
		_log_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		# typed out without re-wrapping: the box keeps its full height, nothing below it jumps
		_log_text.visible_characters_behavior = TextServer.VC_CHARS_AFTER_SHAPING
		lb.add_child(_log_text)
	_hint = _label("WI_START", 17, ArkArt.BRIGHT)
	_hint.text = TouchGestures.phrase("WI_START")
	_hint.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_hint.add_theme_stylebox_override("normal", UITheme.key_box(ArkArt.INK, ArkArt.AQUA, 1, 12))
	col.add_child(_hint)
	for n in _fade_nodes:
		n.modulate.a = 0.0
	if TouchGestures.enabled():
		get_viewport().size_changed.connect(_fit_intro, CONNECT_DEFERRED)
		_fit_intro()
	_play_entrance()
	Audio.play_sfx("panel_open")

func _fit_intro() -> void:
	var area := PhoneLayout.usable(get_viewport())
	var tall := PhoneLayout.portrait(area.size)
	var factor := minf(2.07, minf((area.size.x - 170.0) / 644.0, area.size.y / 1150.0)) if tall else 1.0
	var gradient := _wash.texture as GradientTexture2D
	gradient.fill_from = Vector2.DOWN if tall else Vector2.ZERO
	gradient.fill_to = Vector2.ZERO if tall else Vector2.RIGHT
	_column.scale = Vector2.ONE * factor
	var column_h := maxf(_column.get_combined_minimum_size().y, 580.0)
	var pos := Vector2(area.get_center().x - factor * 322.0, area.end.y - column_h * factor - 105.0) if tall else Vector2(area.position.x + 78, area.get_center().y - 300)
	_column.position = pos
	_art.pivot_offset = _art.size * 0.5

## The card fades in; kicker, title, line, description, waves, the log (typed out) and the hint
## arrive in turn, while the painting slowly drifts closer (Ken Burns). Reduced motion: the fade only.
func _play_entrance() -> void:
	var reduced := UIMotion.reduced()
	if not reduced:
		for it in _items:
			(it[0] as CanvasItem).modulate.a = 0.0
		_hint.modulate.a = 0.0
		_line.custom_minimum_size.x = 0.0
		if _log_text != null:
			_log_text.visible_ratio = 0.0
		_staggering = true
	# the tweens start two frames late: the frames that built the ward (map, textures) are long, and
	# their delta would swallow the fade and half of the stagger; the layout also settles meanwhile
	var tree := get_tree()
	for k in 2:
		await tree.process_frame
	if _done or not is_inside_tree():
		return
	_fade_tw = create_tween().set_parallel()
	for n in _fade_nodes:
		_fade_tw.tween_property(n, "modulate:a", 1.0, 0.6)
	if reduced or not _staggering:
		return
	var tw := create_tween().set_parallel()
	_stagger = tw
	for it in _items:
		tw.tween_property(it[0], "modulate:a", 1.0, 0.35).set_delay(float(it[1])).set_trans(Tween.TRANS_SINE)
	tw.tween_property(_line, "custom_minimum_size:x", LINE_W, 0.45).set_delay(0.3) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var hint_at := 1.2
	if _log_text != null:
		var typing: float = clampf(float(_log_text.text.length()) / 70.0, 0.4, 4.0)
		tw.tween_property(_log_text, "visible_ratio", 1.0, typing).set_delay(0.8)
		hint_at = maxf(hint_at, 0.8 + typing * 0.5)
	tw.tween_property(_hint, "modulate:a", 1.0, 0.4).set_delay(hint_at)
	tw.chain().tween_callback(_finish_entrance)
	# the painting drifts in
	if not is_instance_valid(_art):
		return
	_art.pivot_offset = _art.size * 0.5
	_kb = create_tween().set_parallel()
	_kb.tween_property(_art, "scale", Vector2.ONE * 1.06, 14.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_kb.tween_property(_art, "position:x", _art.position.x - 10.0, 14.0).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

## Jump the entrance to its end (the first click / key during it), then start the hint's pulse.
func _finish_entrance() -> void:
	if _stagger != null and _stagger.is_valid():
		_stagger.kill()
	_stagger = null
	_staggering = false
	for it in _items:
		if is_instance_valid(it[0]):
			(it[0] as CanvasItem).modulate.a = 1.0
	_line.custom_minimum_size.x = LINE_W
	if _log_text != null:
		_log_text.visible_ratio = 1.0
	_hint.modulate.a = 1.0
	if UIMotion.reduced() or _done:
		return
	var pulse := create_tween().set_loops()
	pulse.tween_property(_hint, "modulate:a", 0.6, 0.9).set_trans(Tween.TRANS_SINE)
	pulse.tween_property(_hint, "modulate:a", 1.0, 0.9).set_trans(Tween.TRANS_SINE)

func _kicker_text(lv: Dictionary) -> String:
	if bool(lv.get("side", false)):
		return Loc.t("CM_SIDE_WARD")
	var main_n := 0
	var main_i := 0
	var idx: int = Meta.level_index(str(lv.get("id", "")))
	for q in Meta.levels.size():
		if not bool(Meta.levels[q].get("side", false)):
			main_n += 1
			if q <= idx:
				main_i += 1
	return Loc.t("WI_WARD", [main_i, main_n])

func _lore_entry() -> Dictionary:
	if not FileAccess.file_exists("res://data/lore.json"):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/lore.json"))
	if typeof(d) != TYPE_DICTIONARY:
		return {}
	return (d as Dictionary).get("levels", {}).get(sim.level_id, {})

func _label(text: String, size: int, color: Color) -> Label:
	var l := Label.new()
	l.text = Loc.t(text)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	# a soft dark outline keeps the text readable on the lighter paintings
	l.add_theme_color_override("font_outline_color", Color(0.04, 0.02, 0.07, 0.7))
	l.add_theme_constant_override("outline_size", maxi(4, int(size / 5)))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

func _on_input(event: InputEvent) -> void:
	var mb := event as InputEventMouseButton
	if mb != null and mb.pressed:
		_advance()

## Every key stops here while the card is up (no ability, build or Evolution hotkey behind it);
## only Space, Enter and Esc act on the card itself.
func _input(event: InputEvent) -> void:
	var k := event as InputEventKey
	# (_root == null: setup() dropped the card, it is only waiting to be freed)
	if k == null or _done or _root == null or not is_inside_tree():
		return
	get_viewport().set_input_as_handled()
	if k.pressed and not k.echo and k.keycode in START_KEYS:
		_advance()

func _advance() -> void:
	if _staggering:
		_finish_entrance()
	else:
		_close()

func _close() -> void:
	if _done:
		return
	_done = true
	Audio.play_sfx("panel_close")   # the title card is a window: it closes like one
	if _stagger != null and _stagger.is_valid():
		_stagger.kill()
	if _fade_tw != null and _fade_tw.is_valid():
		_fade_tw.kill()
	var tw := create_tween().set_parallel()
	tw.tween_property(_root, "modulate:a", 0.0, 0.45)
	# diving into the ward: the painting keeps moving in as it fades
	if not UIMotion.reduced() and is_instance_valid(_art):
		if _kb != null and _kb.is_valid():
			_kb.kill()
		_art.pivot_offset = _art.size * 0.5
		tw.tween_property(_art, "scale", Vector2.ONE * 1.14, 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tw.chain().tween_callback(func():
		if sim != null:
			sim.paused = _was_paused
		queue_free())
