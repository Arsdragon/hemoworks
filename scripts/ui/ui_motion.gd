class_name UIMotion
extends RefCounted
## Shared interface motion. Every helper respects Game.settings.reduced_motion (alpha-only, shorter)
## and runs its tweens in TWEEN_PAUSE_PROCESS so it also works while the game tree is paused.
##
##   UIMotion.open(panel, dim)            a window powers on: dim fades, the panel fades and
##                                        unfolds from a thin line (a monitor switching on)
##   UIMotion.close(panel, dim, done)     the reverse, then done.call()
##   (open/close also play panel_open / panel_close: call sites must not add their own click or
##    panel sound; pass sound = false where a bigger sound already covers it, e.g. the result card)
##   UIMotion.refresh(node)               a quick crossfade after content was rebuilt
##   UIMotion.bind_key(button)            hover halo glow + press squash for MonitorBox keys
##   UIMotion.punch(control, amount)      a short scale punch (purchases, rewards)
##   UIMotion.float_label(parent, pos, text, color)   "+5" / "−80" that rises and fades

static func reduced() -> bool:
	return bool(Game.settings.get("reduced_motion", false))

static func _tween(node: Node) -> Tween:
	return node.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)

static func open(panel: Control, dim: CanvasItem = null, sound: bool = true) -> void:
	if panel == null:
		return
	panel.modulate.a = 0.0
	panel.process_mode = Node.PROCESS_MODE_INHERIT
	if dim != null:
		dim.modulate.a = 0.0
	# a node outside the tree has no SceneTree (get_tree() on it is an error)
	if not panel.is_inside_tree():
		return
	if sound:
		Audio.play_sfx("panel_open")   # the one open sound of every window
	# wait two frames: the parent container has to size the panel first (and resets its scale), and
	# the first frame's delta still contains the time spent building a heavy window
	var tree := panel.get_tree()
	if tree == null:
		return
	await tree.process_frame
	if not is_instance_valid(panel) or not panel.is_inside_tree():
		return
	await tree.process_frame
	if not is_instance_valid(panel) or not panel.is_inside_tree():
		return
	var tw := _tween(panel).set_parallel()
	if dim != null and is_instance_valid(dim):
		tw.tween_property(dim, "modulate:a", 1.0, 0.18)
	if reduced():
		tw.tween_property(panel, "modulate:a", 1.0, 0.12)
		return
	panel.pivot_offset = panel.size * 0.5
	panel.scale = Vector2(1.0, 0.04)
	tw.tween_property(panel, "modulate:a", 1.0, 0.16)
	tw.tween_property(panel, "scale", Vector2.ONE, 0.26).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_OUT)

static func close(panel: Control, dim: CanvasItem = null, done: Callable = Callable(), sound: bool = true) -> void:
	if panel == null or not is_instance_valid(panel):
		if done.is_valid():
			done.call()
		return
	if sound:
		Audio.play_sfx("panel_close")   # the one close sound of every window (button, × or Esc)
	panel.process_mode = Node.PROCESS_MODE_DISABLED   # no clicks or keys while it fades out
	var tw := _tween(panel).set_parallel()
	if dim != null and is_instance_valid(dim):
		tw.tween_property(dim, "modulate:a", 0.0, 0.14)
	if reduced():
		tw.tween_property(panel, "modulate:a", 0.0, 0.1)
	else:
		panel.pivot_offset = panel.size * 0.5
		tw.tween_property(panel, "modulate:a", 0.0, 0.14)
		tw.tween_property(panel, "scale", Vector2(1.0, 0.04), 0.14).set_trans(Tween.TRANS_EXPO).set_ease(Tween.EASE_IN)
	if done.is_valid():
		tw.chain().tween_callback(done)

static func refresh(node: CanvasItem, from_alpha: float = 0.35) -> void:
	if node == null or not is_instance_valid(node):
		return
	node.modulate.a = from_alpha
	_tween(node).tween_property(node, "modulate:a", 1.0, 0.08 if reduced() else 0.14).set_trans(Tween.TRANS_SINE)

## Hover glow and press squash for a Button styled with MonitorBox keys (UITheme.key_box/kbox/sbox).
## The button gets its own copy of its normal box, used for normal and hover, whose halo is tweened.
static func bind_key(b: BaseButton, glow: float = 0.8) -> void:
	if b == null or b.has_meta("ui_motion_bound"):
		return
	b.set_meta("ui_motion_bound", true)
	var base = b.get_theme_stylebox("normal")
	if base is MonitorBox:
		var box: MonitorBox = base.duplicate()
		box.halo = 0.0
		b.add_theme_stylebox_override("normal", box)
		b.add_theme_stylebox_override("hover", box)
		var set_halo := func(v: float):
			box.halo = v
			b.queue_redraw()
		b.mouse_entered.connect(func():
			if b.disabled:
				return
			if reduced():
				set_halo.call(glow)
			else:
				_tween(b).tween_method(set_halo, box.halo, glow, 0.12))
		b.mouse_exited.connect(func():
			if reduced():
				set_halo.call(0.0)
			else:
				_tween(b).tween_method(set_halo, box.halo, 0.0, 0.16))
	b.button_down.connect(func():
		if reduced():
			return
		b.pivot_offset = b.size * 0.5
		_tween(b).tween_property(b, "scale", Vector2(0.96, 0.96), 0.05))
	b.button_up.connect(func():
		if reduced():
			b.scale = Vector2.ONE
			return
		_tween(b).tween_property(b, "scale", Vector2.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT))

## A short scale punch. Only for controls NOT laid out by a container (containers reset scale),
## or wrap the control in a plain Control first.
static func punch(c: Control, amount: float = 0.08) -> void:
	if c == null or not is_instance_valid(c) or reduced():
		return
	c.pivot_offset = c.size * 0.5
	var tw := _tween(c)
	tw.tween_property(c, "scale", Vector2.ONE * (1.0 + amount), 0.08)
	tw.tween_property(c, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

## A small label that rises from `pos` (in parent coordinates) and fades: costs, gains, refunds.
static func float_label(parent: Control, pos: Vector2, text: String, color: Color, size: int = 15) -> void:
	if parent == null or not is_instance_valid(parent):
		return
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", UITheme.font(800))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0.05, 0.02, 0.08, 0.85))
	l.add_theme_constant_override("outline_size", 4)
	parent.add_child(l)
	l.position = pos
	var tw := _tween(l).set_parallel()
	if not reduced():
		tw.tween_property(l, "position:y", pos.y - 18.0, 0.7).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(l, "modulate:a", 0.0, 0.7).set_delay(0.25)
	tw.chain().tween_callback(l.queue_free)
