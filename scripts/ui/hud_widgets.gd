extends RefCounted
## Small code-drawn controls used only by the in-game HUD.


class ECG:
	extends Control

	var tint := UITheme.ACCENT
	var _samples := PackedFloat32Array()
	var _sample_clock := 0.0
	var _beat_age := 10.0
	var initial_bpm := 80.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_samples.resize(72)
		# Seed the history from the current pacemaker. Subsequent samples use sim.beat.
		var period := 60.0 / maxf(1.0, initial_bpm)
		for i in _samples.size():
			_samples[i] = _trace(fposmod(float(i + 1 - _samples.size()) / 30.0, period))

	func beat() -> void:
		_beat_age = 0.0

	func _process(delta: float) -> void:
		_beat_age += delta
		_sample_clock += delta
		var step := 1.0 / 30.0
		while _sample_clock >= step:
			_sample_clock -= step
			_advance_sample()
		queue_redraw()

	func _advance_sample() -> void:
		if _samples.is_empty():
			return
		for i in range(_samples.size() - 1):
			_samples[i] = _samples[i + 1]
		_samples[_samples.size() - 1] = _trace(_beat_age)

	func _trace(age: float) -> float:
		if age < 0.045:
			return 0.16
		if age < 0.085:
			return -0.28
		if age < 0.125:
			return 1.0
		if age < 0.175:
			return -0.48
		if age < 0.24:
			return 0.13
		return 0.025 * sin(age * 13.0)

	func _draw() -> void:
		if size.x <= 1.0 or size.y <= 1.0 or _samples.size() < 2:
			return
		var mid := size.y * 0.54
		# monitor grid
		for k in 5:
			var gx := size.x * float(k) / 4.0
			draw_line(Vector2(gx, 0.0), Vector2(gx, size.y), Color(tint, 0.07), 1.0)
		draw_line(Vector2(0.0, mid), Vector2(size.x, mid), Color(tint, 0.16), 1.0, true)
		var points := PackedVector2Array()
		for i in _samples.size():
			var x := float(i) / float(_samples.size() - 1) * size.x
			var y := mid - _samples[i] * size.y * 0.42
			points.append(Vector2(x, y))
		draw_polyline(points, Color(tint, 0.22), 5.0, true)   # phosphor glow
		draw_polyline(points, tint, 1.9, true)
		draw_circle(points[points.size() - 1], 2.6, Color(1, 1, 1, 0.9))


class Glyph:
	extends Control

	var kind := ""
	var tint := Color.WHITE
	var icon_texture: Texture2D = null
	## Build-bar style: soft coloured glow + contact shadow behind the sprite, 3D tubes for vessels.
	var tile := false
	var glow := Color(0, 0, 0, 0)

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if size.x <= 0.0 or size.y <= 0.0:
			return
		var center := size * 0.5
		if tile and glow.a > 0.0:
			var gr := minf(size.x, size.y) * 0.5
			for i in 6:
				var k := 1.0 - float(i) / 6.0
				draw_circle(center, gr * (0.45 + 0.55 * k), Color(glow, glow.a * 0.09))
		if icon_texture != null:
			var side := minf(size.x, size.y) * (1.04 if tile else 0.9)
			var rect := Rect2((size - Vector2.ONE * side) * 0.5, Vector2.ONE * side)
			if tile:
				draw_texture_rect(icon_texture, Rect2(rect.position + Vector2(1.5, 3.0), rect.size), false, Color(0.08, 0.02, 0.12, 0.35))
			draw_texture_rect(icon_texture, rect, false, tint)
			return
		var radius := minf(size.x, size.y) * (0.38 if tile else 0.31)
		if tile and kind in ["vessel", "artery", "valve"]:
			_draw_tube(center, radius)
			return
		match kind:
			"pulse":
				var points := PackedVector2Array([
					center + Vector2(-radius, 0.0),
					center + Vector2(-radius * 0.45, 0.0),
					center + Vector2(-radius * 0.15, -radius * 0.75),
					center + Vector2(radius * 0.18, radius * 0.72),
					center + Vector2(radius * 0.48, 0.0),
					center + Vector2(radius, 0.0),
				])
				draw_polyline(points, tint, 2.0, true)
			"perfusion":
				draw_arc(center, radius, -PI * 0.8, PI * 0.65, 28, Color(tint, 0.3), 3.0, true)
				draw_arc(center, radius, -PI * 0.8, PI * 0.32, 20, tint, 3.0, true)
				draw_circle(center, 2.3, tint)
			"oxygen":
				draw_circle(center + Vector2(-radius * 0.28, 0.0), radius * 0.51, Color(tint, 0.25))
				draw_arc(center + Vector2(-radius * 0.28, 0.0), radius * 0.51, 0.0, TAU, 28, tint, 1.8, true)
				draw_circle(center + Vector2(radius * 0.62, -radius * 0.45), radius * 0.25, tint)
			"toxins":
				var points := PackedVector2Array([
					center + Vector2(0.0, -radius),
					center + Vector2(radius * 0.9, radius * 0.72),
					center + Vector2(-radius * 0.9, radius * 0.72),
					center + Vector2(0.0, -radius),
				])
				draw_polyline(points, tint, 1.8, true)
				draw_circle(center + Vector2(0.0, radius * 0.28), 2.0, tint)
				draw_line(center + Vector2(0.0, -radius * 0.35), center + Vector2(0.0, radius * 0.05), tint, 2.0, true)
			"glucose":
				draw_circle(center, radius, Color(tint, 0.24))
				draw_arc(center, radius, 0.0, TAU, 32, tint, 1.8, true)
				draw_line(center + Vector2(-radius * 0.45, 0.0), center + Vector2(radius * 0.45, 0.0), tint, 2.0, true)
				draw_line(center + Vector2(0.0, -radius * 0.45), center + Vector2(0.0, radius * 0.45), tint, 2.0, true)
			"biomass":
				draw_circle(center + Vector2(-radius * 0.35, radius * 0.15), radius * 0.61, Color(tint, 0.85))
				draw_circle(center + Vector2(radius * 0.35, -radius * 0.2), radius * 0.58, tint)
				draw_circle(center + Vector2(radius * 0.22, radius * 0.54), radius * 0.39, tint.lightened(0.12))
			"remove":
				draw_circle(center, radius, Color(tint, 0.16))
				draw_arc(center, radius, 0.0, TAU, 28, tint, 1.6, true)
				draw_line(center + Vector2(-radius * 0.45, -radius * 0.45), center + Vector2(radius * 0.45, radius * 0.45), tint, 2.2, true)
				draw_line(center + Vector2(radius * 0.45, -radius * 0.45), center + Vector2(-radius * 0.45, radius * 0.45), tint, 2.2, true)
			"vessel", "artery", "valve":
				draw_circle(center, radius * 1.08, Color(tint, 0.17))
				var width := 5.0 if kind == "artery" else 3.0
				draw_line(center + Vector2(-radius, 0.0), center + Vector2(radius, 0.0), tint, width, true)
				draw_circle(center + Vector2(-radius, 0.0), width * 0.65, tint)
				draw_circle(center + Vector2(radius, 0.0), width * 0.65, tint)
				if kind == "valve":
					draw_polyline(PackedVector2Array([
						center + Vector2(-radius * 0.45, -radius * 0.55),
						center + Vector2(0.0, 0.0),
						center + Vector2(radius * 0.45, -radius * 0.55),
					]), tint, 1.8, true)
			_:
				draw_circle(center, radius * 1.12, Color(tint, 0.18))
				draw_circle(center, radius * 0.82, tint)
				draw_circle(center + Vector2(-radius * 0.22, -radius * 0.25), radius * 0.24, tint.lightened(0.3))


	## A short diagonal piece of vessel shaded like the in-game ones (wall, lumen, gloss).
	func _draw_tube(center: Vector2, radius: float) -> void:
		var hw := 3.6 if kind != "artery" else 6.0
		var wall := Color(0.92, 0.46, 0.56) if kind != "artery" else Color(0.78, 0.28, 0.44)
		var lumen := Color(1.0, 0.68, 0.72) if kind != "artery" else Color(0.97, 0.52, 0.60)
		var a := center + Vector2(-radius, radius * 0.55)
		var b := center + Vector2(radius, -radius * 0.55)
		var sh := Vector2(1.5, 3.0)
		draw_line(a + sh, b + sh, Color(0.08, 0.02, 0.12, 0.35), hw * 2.0 + 2.0, true)
		draw_circle(a + sh, hw + 1.0, Color(0.08, 0.02, 0.12, 0.35))
		draw_circle(b + sh, hw + 1.0, Color(0.08, 0.02, 0.12, 0.35))
		for layer in 2:
			var w: float = hw if layer == 0 else hw * 0.55
			var c: Color = wall if layer == 0 else lumen
			draw_line(a, b, c, w * 2.0, true)
			draw_circle(a, w, c)
			draw_circle(b, w, c)
		var n := (b - a).normalized().orthogonal()
		if n.y > 0.0:
			n = -n
		draw_line(a + n * hw * 0.45, b + n * hw * 0.45, Color(1, 1, 1, 0.45), maxf(1.0, hw * 0.35), true)
		# little bulges like the vessel segments in the world
		for t in [0.3, 0.7]:
			draw_circle(a.lerp(b, t), hw * 1.12, Color(wall, 0.85))
			draw_circle(a.lerp(b, t), hw * 0.6, lumen)
		if kind == "valve":
			draw_circle(center, hw * 1.9, Color(0.32, 0.86, 0.78))
			draw_circle(center, hw * 1.25, lumen)
			draw_arc(center, hw * 1.9, PI * 1.1, PI * 1.6, 10, Color(1, 1, 1, 0.5), 1.2, true)


## Round, code-drawn button for one active ability (fever / antibiotic).
## The HUD feeds it cooldown/active state; all visuals are drawn here.
class AbilityButton extends Control:
	signal pressed

	var id := ""
	var glyph := ""
	var tint: Color = UITheme.ACCENT
	var hotkey := ""
	var cd := 0.0
	var cd_max := 1.0
	var active := 0.0
	var active_max := 1.0
	var usable := true
	var reduced := false

	var _hotkey_label: Label
	var _status_label: Label
	var _clock := 0.0
	var _hover_tween

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		focus_mode = Control.FOCUS_NONE
		_hotkey_label = Label.new()
		_hotkey_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hotkey_label.add_theme_font_size_override("font_size", 11)
		_hotkey_label.add_theme_color_override("font_color", UITheme.TEXT)
		_hotkey_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var kb := UITheme.box(Color(0.07, 0.04, 0.12, 0.9), 6, Color(1, 1, 1, 0.12), 1, 0)
		kb.content_margin_left = 3.0
		kb.content_margin_right = 3.0
		_hotkey_label.add_theme_stylebox_override("normal", kb)
		add_child(_hotkey_label)
		_status_label = Label.new()
		_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_status_label.add_theme_font_size_override("font_size", 13)
		_status_label.add_theme_color_override("font_color", UITheme.TEXT)
		_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		add_child(_status_label)

	func _ready() -> void:
		_hotkey_label.anchor_left = 1.0
		_hotkey_label.anchor_right = 1.0
		_hotkey_label.offset_left = -16.0
		_hotkey_label.offset_top = -4.0
		_hotkey_label.offset_right = 2.0
		_hotkey_label.offset_bottom = 12.0
		_status_label.anchor_left = 0.0
		_status_label.anchor_right = 1.0
		_status_label.anchor_top = 1.0
		_status_label.anchor_bottom = 1.0
		_status_label.offset_left = 0.0
		_status_label.offset_right = 0.0
		_status_label.offset_top = -18.0
		_status_label.offset_bottom = -1.0
		_hotkey_label.text = hotkey
		_hotkey_label.visible = not TouchGestures.enabled()
		mouse_entered.connect(_hover_in)
		mouse_exited.connect(_hover_out)

	func set_state(p_cd: float, p_cd_max: float, p_active: float, p_active_max: float, p_usable: bool) -> void:
		cd = p_cd
		cd_max = maxf(0.01, p_cd_max)
		active = p_active
		active_max = maxf(0.01, p_active_max)
		usable = p_usable
		var alpha: float = 1.0 if usable else 0.55
		_hotkey_label.modulate.a = alpha
		_status_label.modulate.a = alpha
		_status_label.text = _status_text()
		queue_redraw()

	func _status_text() -> String:
		if active > 0.0:
			return str(maxi(1, int(ceil(active))))
		if cd > 0.0:
			return str(maxi(1, int(ceil(cd))))
		return ""

	func _process(delta: float) -> void:
		_clock += delta
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mouse := event as InputEventMouseButton
			if mouse.button_index == MOUSE_BUTTON_LEFT and mouse.pressed:
				pressed.emit()
				accept_event()

	func _hover_in() -> void:
		_tween_scale(1.08)

	func _hover_out() -> void:
		_tween_scale(1.0)

	func _tween_scale(target: float) -> void:
		pivot_offset = size * 0.5
		if _hover_tween != null and _hover_tween is Tween and (_hover_tween as Tween).is_valid():
			(_hover_tween as Tween).kill()
		if reduced:
			scale = Vector2.ONE * target
			return
		var tween := create_tween()
		tween.tween_property(self, "scale", Vector2.ONE * target, 0.12) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		_hover_tween = tween

	func _draw() -> void:
		if size.x <= 1.0 or size.y <= 1.0:
			return
		var center := size * 0.5
		var radius := minf(size.x, size.y) * 0.40
		var alpha: float = 1.0 if usable else 0.52
		draw_circle(center + Vector2(0.0, 2.0), radius * 1.16, Color(0.02, 0.01, 0.05, 0.30 * alpha))
		draw_circle(center, radius * 1.12, Color(tint.r, tint.g, tint.b, 0.12 * alpha))
		draw_circle(center, radius, Color(UITheme.BG_LIGHT.r, UITheme.BG_LIGHT.g, UITheme.BG_LIGHT.b, 0.96))
		draw_arc(center, radius, 0.0, TAU, 40,
			Color(UITheme.BORDER.r, UITheme.BORDER.g, UITheme.BORDER.b, alpha), 1.5, true)

		if active > 0.0:
			var pulse: float = 1.0
			if not reduced:
				pulse = 0.5 + 0.5 * sin(_clock * 5.4)
			var ring_radius: float = radius + 2.0 + 1.5 * pulse
			draw_arc(center, ring_radius, 0.0, TAU, 40,
				Color(tint.r, tint.g, tint.b, 0.42 + 0.48 * pulse), 2.0 + 1.5 * pulse, true)

		_draw_glyph(center, radius * 0.56, alpha)

		if cd > 0.0:
			var fraction: float = clampf(cd / cd_max, 0.0, 1.0)
			draw_arc(center, radius + 1.0, -PI * 0.5, -PI * 0.5 + TAU * fraction, 48,
				Color(0.98, 0.83, 0.94, 0.92 * alpha), 4.0, true)

	func _draw_glyph(center: Vector2, radius: float, alpha: float) -> void:
		var texture := ArkArt.icon(glyph)
		if texture != null:
			var extent := Vector2.ONE * radius * 3.05
			draw_texture_rect(texture, Rect2(center - extent * 0.5, extent), false, Color(Color.WHITE, alpha))
			return
		match glyph:
			"fever":
				# Soft coral flame, with a lighter core.
				var flame := PackedVector2Array([
					center + Vector2(0.0, -radius * 1.25),
					center + Vector2(radius * 0.58, -radius * 0.26),
					center + Vector2(radius * 0.43, radius * 0.55),
					center + Vector2(0.0, radius * 0.86),
					center + Vector2(-radius * 0.43, radius * 0.55),
					center + Vector2(-radius * 0.58, -radius * 0.26),
				])
				draw_colored_polygon(flame, Color(tint.r, tint.g, tint.b, 0.90 * alpha))
				var core := PackedVector2Array([
					center + Vector2(radius * 0.06, -radius * 0.42),
					center + Vector2(radius * 0.34, radius * 0.14),
					center + Vector2(0.0, radius * 0.55),
					center + Vector2(-radius * 0.30, radius * 0.08),
				])
				draw_colored_polygon(core, Color(1.0, 0.95, 0.76, 0.88 * alpha))
			"antibiotic":
				# Capsule pill: mint half and pale half, rotated diagonally.
				var width: float = radius * 1.65
				var height: float = radius * 0.68
				draw_set_transform(center, -PI * 0.25, Vector2.ONE)
				draw_rect(Rect2(-width * 0.5, -height * 0.5, width * 0.5, height),
					Color(0.99, 0.99, 1.0, 0.95 * alpha))
				draw_rect(Rect2(0.0, -height * 0.5, width * 0.5, height),
					Color(tint.r, tint.g, tint.b, 0.95 * alpha))
				draw_circle(Vector2(-width * 0.5 + height * 0.5, 0.0), height * 0.5,
					Color(0.99, 0.99, 1.0, 0.95 * alpha))
				draw_circle(Vector2(width * 0.5 - height * 0.5, 0.0), height * 0.5,
					Color(tint.r, tint.g, tint.b, 0.95 * alpha))
				draw_line(Vector2(0.0, -height * 0.5), Vector2(0.0, height * 0.5),
					Color(UITheme.BG.r, UITheme.BG.g, UITheme.BG.b, 0.55 * alpha), 1.6, true)
				draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
			_:
				draw_circle(center, radius * 0.8, Color(tint.r, tint.g, tint.b, 0.85 * alpha))


class PauseSignal extends Control:
	## Frozen heartbeat behind the pause window. The two halves meet behind the panel.
	func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var center := size * 0.5
		var col := ArkArt.AQUA
		for side in [-1.0, 1.0]:
			var points := PackedVector2Array()
			var colors := PackedColorArray()
			for q: Vector2 in [Vector2(0.15, 0), Vector2(0.22, 0), Vector2(0.231, -9),
					Vector2(0.243, 0), Vector2(0.254, 0), Vector2(0.26, 17), Vector2(0.268, -51),
					Vector2(0.277, 32), Vector2(0.284, -7), Vector2(0.291, 0), Vector2(0.315, 0),
					Vector2(0.33, -10), Vector2(0.348, 0), Vector2(0.433, 0), Vector2(0.49, 0)]:
				points.append(center + Vector2(q.x * size.x * side, q.y))
				colors.append(Color(col, 1.0 - smoothstep(0.32, 0.46, q.x)))
			for width: float in [24.0, 12.0, 5.0, 2.2]:
				var tints := PackedColorArray()
				for color in colors:
					tints.append(Color(color, color.a * (1.0 if width < 3.0 else 0.62 / width)))
				draw_polyline_colors(points, tints, width, true)


## Full-screen soft vignette. Alpha grows towards the edges.
class Vignette extends ColorRect:
	const SHADER_CODE := "shader_type canvas_item;\n" + \
		"uniform float strength : hint_range(0.0, 1.0) = 0.0;\n" + \
		"uniform vec4 tint : source_color = vec4(0.66, 0.24, 0.48, 1.0);\n" + \
		"void fragment() {\n" + \
		"  vec2 p = UV * 2.0 - 1.0;\n" + \
		"  float d = length(p * vec2(0.82, 1.0));\n" + \
		"  float edge = smoothstep(0.52, 1.06, d);\n" + \
		"  COLOR = vec4(tint.rgb, edge * strength * 0.62);\n" + \
		"}\n"

	var _material: ShaderMaterial
	var strength := 0.0

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		var shader := Shader.new()
		shader.code = SHADER_CODE
		_material = ShaderMaterial.new()
		_material.shader = shader
		material = _material

	func set_strength(value: float) -> void:
		strength = clampf(value, 0.0, 1.0)
		if _material != null:
			_material.set_shader_parameter("strength", strength)

	func set_tint(value: Color) -> void:
		if _material != null:
			_material.set_shader_parameter("tint", value)


## Rating stars for the result card (StarArt), drawn as one centred group.
## Stars earned on an earlier run (below new_from) simply fade in gold. Stars earned now pop in one
## after another (overshoot, sparkle burst, a major-triad chime) and get a small "new" tag. Empty slots
## below the record (best) keep a faint gold outline. 3/3 earned now ends with a bigger burst.
class Stars extends Control:
	var count := 0
	var max_count := 3
	var new_from := 0          # stars [0, new_from) were already earned before this run
	var best := 0              # the record for this ward (after this run)
	var animate := true        # false: everything final at once (reduced motion, language rebuild)
	var start_delay := 0.9     # the first new star lands after the victory jingle's attack
	var tag_new := true        # false: no "new" tags (endless / sandbox keep no star record)
	var old_delay := 0.6       # earlier stars fade in once the card is up
	var _t := 0.0
	var _popped: Array = []
	var _bursts: Array = []
	var _final_fired := false
	var _font: Font
	const GAP := 0.38
	const POP := 0.42
	# the 1st/2nd/3rd star popped on this run: D6, F#6, A6 (a D-major triad), then star_full for 3/3.
	# The files sit at their loudness tier: pitch 1.0, 0 dB.
	const STAR_SFX := ["star_1", "star_2", "star_3"]

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_font = ArkArt.font(800)
		if UIMotion.reduced():
			animate = false
		for i in max_count:
			_popped.append(not animate)
		_final_fired = not animate

	## Seconds (from creation) when star i starts its pop.
	func star_time(i: int) -> float:
		return start_delay + GAP * float(maxi(0, i - new_from))

	## Seconds (from creation) when every star has landed: the DNA counter starts then.
	func landed_time() -> float:
		if not animate:
			return 0.0
		if count > new_from:
			return star_time(count - 1) + POP
		return old_delay + 0.3

	## Jump to the final state (a click on the card skips the show).
	func finish() -> void:
		animate = false
		_bursts.clear()
		_final_fired = true
		queue_redraw()

	func _process(delta: float) -> void:
		_t += delta
		if animate:
			for i in range(new_from, mini(count, _popped.size())):
				if not _popped[i] and _t >= star_time(i):
					_popped[i] = true
					_bursts.append({"i": i, "age": 0.0, "parts": StarArt.make_burst(10), "life": 0.9, "ring": 2.05})
					var sfx: String = str(STAR_SFX[clampi(i - new_from, 0, STAR_SFX.size() - 1)])
					Audio.play_sfx_pitch(sfx, 1.0, 0.0)
			if not _final_fired and count >= max_count and count > new_from:
				var last_t: float = star_time(count - 1)
				if _t >= last_t + 0.18 and _t < last_t + 0.25 + 0.5:
					if not has_meta("star_full"):
						set_meta("star_full", true)
						Audio.play_sfx_pitch("star_full", 1.0, 0.0)
				if _t >= last_t + 0.25:
					_final_fired = true
					_bursts.append({"i": int(float(max_count) * 0.5), "age": 0.0, "parts": StarArt.make_burst(16), "life": 1.1, "ring": 2.6})
		for b in _bursts:
			b["age"] = float(b["age"]) + delta
		_bursts = _bursts.filter(func(b): return float(b["age"]) < float(b["life"]))
		queue_redraw()

	func _step() -> float:
		return minf(size.x / float(maxi(1, max_count)), size.y * 1.15)

	func _center(i: int) -> Vector2:
		var step: float = _step()
		var x0: float = size.x * 0.5 - step * float(max_count - 1) * 0.5
		return Vector2(x0 + step * float(i), size.y * 0.42)

	func _radius() -> float:
		return minf(_step() * 0.40, size.y * 0.36)

	func _draw() -> void:
		if size.x <= 1.0 or size.y <= 1.0:
			return
		var r: float = _radius()
		var step: float = _step()
		for i in mini(count, max_count):   # blooms first, so none lies over a neighbour
			var ga := 1.0
			if animate:
				if i < new_from:
					ga = clampf((_t - old_delay) / 0.25, 0.0, 1.0)
				else:
					ga = clampf((_t - star_time(i)) / POP, 0.0, 1.0)
			if ga > 0.0:
				var breathe: float = 0.85 + 0.15 * sin(_t * 2.0 + float(i)) if not UIMotion.reduced() else 1.0
				StarArt.draw_glow(self, _center(i), r, step, ga * breathe)
		for i in max_count:
			var c := _center(i)
			if i >= count:
				StarArt.draw(self, c, r * 0.86, false)
				if i < best:   # the record: a faint gold outline in the empty slot
					var o := StarArt.outline(c, r * 0.86)
					o.append(o[0])
					draw_polyline(o, Color(1.0, 0.80, 0.28, 0.45), 1.5, true)
				continue
			var bob: float = sin(_t * 2.2 + float(i) * 1.3) * r * 0.04 if animate else 0.0
			var shine: float = StarArt.shine_at(_t, i) if animate else -1.0
			if i < new_from:
				var a: float = clampf((_t - old_delay) / 0.25, 0.0, 1.0) if animate else 1.0
				if a < 1.0:
					StarArt.draw(self, c, r * 0.86, false, -1.0, 1.0, 1.0 - a)
				StarArt.draw(self, c + Vector2(0.0, bob), r, true, shine, 1.0, a)
				continue
			var since: float = _t - star_time(i)
			if animate and since < 0.0:
				StarArt.draw(self, c, r * 0.86, false)   # its slot waits
				continue
			var pop := 1.0
			if animate and since < POP:
				pop = StarArt.ease_back(since / POP, 1.9)
			StarArt.draw(self, c + Vector2(0.0, bob), r, true, shine, pop)
			# a small "new" tag under a star earned on this run
			var ta: float = clampf((since - POP) / 0.3, 0.0, 1.0) if animate else 1.0
			if tag_new and ta > 0.0 and _font != null:
				var tag: String = Loc.t("HUDP_STAR_NEW")
				var tw: float = _font.get_string_size(tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
				var tp: Vector2 = c + Vector2(-tw * 0.5, r * 1.55)
				draw_string_outline(_font, tp, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, 4, Color(0.10, 0.04, 0.02, 0.7 * ta))
				draw_string(_font, tp, tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1.0, 0.96, 0.66, ta))
		for b in _bursts:
			StarArt.draw_burst(self, _center(int(b["i"])), r, b["parts"], float(b["age"]), float(b["life"]), float(b["ring"]))


## The DNA reward on the result card, drawn by hand (a Label inside a VBox cannot be scaled):
## an amber helix and "+N ДНК" that counts up once the stars have landed, a short receipt of where
## the DNA came from (each row fades in as the counter passes it) and the total as an amber chip.
class DnaReward extends Control:
	var amount := 0
	var rows: Array = []        # [{"name": String, "value": String, "at": 0..1 share of the count}]
	var total := -1             # >= 0: show the "total DNA" chip
	var total_text := ""
	var animate := true
	var start_delay := 0.0
	var _t := 0.0
	var _shown := 0
	var _last_click := -10.0
	var _end_t := -10.0
	var _done := false
	var _sparks: Array = []
	var _font_big: Font
	var _font: Font
	var _chip_box: MonitorBox
	const HEAD_H := 46.0
	const ROW_H := 19.0
	const CHIP_H := 30.0
	# dna_tick climbs the counter in key: E6 F#6 A6 B6 D7 (no free glide, no random spread)
	const TICK_PITCH := [1.0, 1.12246, 1.33484, 1.49831, 1.78180]

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_font_big = ArkArt.font(800)
		_font = ArkArt.font(600)
		_chip_box = UITheme.sbox(Color(0.06, 0.05, 0.03, 0.92), 10, Color(UITheme.AMBER, 0.5), 1, 6)
		_chip_box.brackets = false
		if UIMotion.reduced():
			animate = false
		if not animate:
			_shown = amount
			_done = true
		custom_minimum_size = Vector2(maxf(custom_minimum_size.x, 300.0), wanted_height())

	func wanted_height() -> float:
		var h: float = HEAD_H + ROW_H * float(rows.size())
		if total >= 0:
			h += CHIP_H + 8.0
		return h

	func duration() -> float:
		return clampf(0.5 + 0.05 * float(amount), 0.6, 1.4)

	## Seconds (from creation) when the counter has finished.
	func end_time() -> float:
		return start_delay + duration() if animate else 0.0

	func finish() -> void:
		animate = false
		_shown = amount
		_done = true
		_sparks.clear()
		queue_redraw()

	func _progress() -> float:
		if not animate:
			return 1.0
		return clampf((_t - start_delay) / duration(), 0.0, 1.0)

	func _process(delta: float) -> void:
		_t += delta
		if animate and not _done and _t >= start_delay:
			var u: float = _progress()
			var v: int = int(round(float(amount) * (1.0 - pow(1.0 - u, 3.0))))
			if v != _shown:
				_shown = v
				if _t - _last_click >= 0.045:
					_last_click = _t
					# the note follows the number (its share of the total), so the slow ease-out tail
					# climbs to D7 before dna_total lands
					var share: float = float(v) / float(maxi(1, amount))
					var step: int = clampi(int(share * float(TICK_PITCH.size())), 0, TICK_PITCH.size() - 1)
					Audio.play_sfx_pitch("dna_tick", float(TICK_PITCH[step]))
			if u >= 1.0:
				_done = true
				_shown = amount
				_end_t = _t
				if amount > 0:
					Audio.play_sfx_pitch("dna_total", 1.0, 0.0)
					for k in 6:
						var a: float = TAU * float(k) / 6.0 + randf_range(-0.3, 0.3)
						_sparks.append({"a": a, "d": randf_range(0.8, 1.3), "s": randf_range(0.6, 1.0)})
		queue_redraw()

	func _head_scale() -> float:
		if not animate or _end_t < 0.0:
			return 1.0
		var k: float = (_t - _end_t) / 0.3
		if k >= 1.0 or k < 0.0:
			return 1.0
		# 1 -> 1.22 -> 1: a quick swell on the way up, an ease-out-back settle
		if k < 0.3:
			return 1.0 + 0.22 * (k / 0.3)
		return 1.22 - 0.22 * StarArt.ease_back((k - 0.3) / 0.7, 1.7)

	func _draw() -> void:
		if size.x <= 1.0 or _font_big == null:
			return
		var u: float = _progress()
		var head_a := 1.0
		if animate:   # dim "+0" while the stars land, full once the counter runs
			head_a = clampf((_t - 0.4) / 0.3, 0.0, 1.0) * lerpf(0.45, 1.0, clampf((_t - start_delay) / 0.2, 0.0, 1.0))
		# head: helix + "+N ДНК", centred
		var text: String = Loc.t("HUD_DNA_EARNED", [_shown])
		var fs := 30
		var tw: float = _font_big.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		var helix_w := 22.0
		var w: float = helix_w + 8.0 + tw
		var hc := Vector2(size.x * 0.5, HEAD_H * 0.5)
		var s: float = _head_scale()
		draw_set_transform(hc, 0.0, Vector2(s, s))
		var x0: float = -w * 0.5
		_draw_helix(Vector2(x0 + helix_w * 0.5, 0.0), 14.0, Color(UITheme.AMBER, head_a))
		var base := Vector2(x0 + helix_w + 8.0, fs * 0.36)
		draw_string_outline(_font_big, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0.10, 0.05, 0.0, 0.55 * head_a))
		draw_string(_font_big, base, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(UITheme.AMBER, head_a))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		# sparkles when the count lands
		if animate and _end_t >= 0.0:
			var age: float = _t - _end_t
			if age < 0.8:
				var f: float = 1.0 - age / 0.8
				for sp in _sparks:
					var dir := Vector2(cos(float(sp["a"])), sin(float(sp["a"])) * 0.55)
					var p: Vector2 = hc + dir * (w * 0.5 + 10.0) * float(sp["d"]) * (0.7 + 0.5 * (1.0 - f))
					StarArt.sparkle(self, p, 7.0 * float(sp["s"]) * f, Color(1.0, 0.86, 0.45, f), age * 4.0)
		# the receipt
		var rw: float = minf(size.x - 20.0, 300.0)
		var rx: float = (size.x - rw) * 0.5
		var y: float = HEAD_H
		for row in rows:
			var at: float = float(row.get("at", 1.0))
			var ra: float = 1.0
			if animate:
				ra = clampf((u - at) / 0.12 + 1.0, 0.0, 1.0) if _t >= start_delay else 0.0
				if at >= 0.999:
					ra = 1.0 if _done else 0.0
			if ra > 0.0:
				var by: float = y + ROW_H * 0.72
				draw_string(_font, Vector2(rx, by), str(row.get("name", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(UITheme.TEXT_DIM, ra))
				var val: String = str(row.get("value", ""))
				var vw: float = _font.get_string_size(val, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
				draw_string(_font, Vector2(rx + rw - vw, by), val, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(UITheme.AMBER, ra))
				# a dotted leader between the name and the value
				var nw: float = _font.get_string_size(str(row.get("name", "")), HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
				var lx: float = rx + nw + 8.0
				while lx < rx + rw - vw - 8.0:
					draw_circle(Vector2(lx, by - 4.0), 0.9, Color(UITheme.TEXT_DIM, 0.35 * ra))
					lx += 6.0
			y += ROW_H
		# the total, as the amber chip used in the Host map header
		if total >= 0:
			var ca: float = 1.0 if not animate or _done else 0.0
			if animate and _done and _end_t >= 0.0:
				ca = clampf((_t - _end_t) / 0.3, 0.0, 1.0)
			if ca > 0.0:
				var ct: String = total_text
				var cw: float = _font.get_string_size(ct, HORIZONTAL_ALIGNMENT_LEFT, -1, 14).x + 46.0
				var cr := Rect2(Vector2((size.x - cw) * 0.5, y + 8.0), Vector2(cw, CHIP_H - 4.0))
				_chip_box.bg_color = Color(0.06, 0.05, 0.03, 0.92 * ca)
				_chip_box.border_color = Color(UITheme.AMBER, 0.5 * ca)
				draw_style_box(_chip_box, cr)
				_draw_helix(cr.position + Vector2(17.0, cr.size.y * 0.5), 8.0, Color(UITheme.AMBER, ca))
				draw_string(_font, cr.position + Vector2(32.0, cr.size.y * 0.5 + 5.0), ct, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(UITheme.AMBER, ca))

	## The DNA helix of CampaignMap.DnaGlyph, centred at c with half-height r.
	func _draw_helix(c: Vector2, r: float, tint: Color) -> void:
		var pa := PackedVector2Array()
		var pb := PackedVector2Array()
		var spin: float = _t * 1.6 if not UIMotion.reduced() else 0.0
		for i in 16:
			var t: float = float(i) / 15.0
			var sn: float = sin(t * TAU * 1.3 + spin)
			var y: float = c.y - r + t * r * 2.0
			pa.append(Vector2(c.x + sn * r * 0.55, y))
			pb.append(Vector2(c.x - sn * r * 0.55, y))
		draw_polyline(pa, tint, 2.2, true)
		draw_polyline(pb, tint.lightened(0.25), 2.2, true)
		for k in 3:
			var t2: float = (float(k) + 0.5) / 3.0
			var s2: float = sin(t2 * TAU * 1.3 + spin)
			var y2: float = c.y - r + t2 * r * 2.0
			draw_line(Vector2(c.x + s2 * r * 0.55, y2), Vector2(c.x - s2 * r * 0.55, y2), Color(tint, tint.a * 0.55), 1.4, true)


## Off-screen attack markers: a coral chevron at the screen edge pointing at an organ that was
## bitten in the last moments and is outside the view. The HUD fills `marks` each frame.
class HitChevrons extends Control:
	var marks: Array = []      # [{"pos": Vector2 (screen), "dir": Vector2, "k": 0..1 freshness, "heart": bool}]
	var _t := 0.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_marks(m: Array) -> void:
		if m.is_empty() and marks.is_empty():
			return
		marks = m
		queue_redraw()

	func _process(delta: float) -> void:
		_t += delta
		if not marks.is_empty():
			queue_redraw()

	func _draw() -> void:
		var reduced: bool = UIMotion.reduced()
		for m in marks:
			var p: Vector2 = m["pos"]
			var d: Vector2 = m["dir"]
			var k: float = float(m["k"])
			var big: bool = bool(m.get("heart", false))
			var s: float = (17.0 if big else 12.0) * (1.0 + (0.0 if reduced else 0.12 * sin(_t * 9.0)))
			var col := Color(1.0, 0.45, 0.50, 0.35 + 0.6 * k)
			var n := d.orthogonal()
			var tip: Vector2 = p + d * s
			var pts := PackedVector2Array([tip, p - d * s * 0.2 + n * s, p + d * s * 0.15, p - d * s * 0.2 - n * s])
			draw_circle(p, s * 1.35, Color(1.0, 0.45, 0.50, 0.10 * k + 0.05))
			draw_colored_polygon(pts, col)
			var outline := pts.duplicate()
			outline.append(pts[0])
			draw_polyline(outline, Color(0.18, 0.04, 0.08, 0.6 * (0.4 + 0.6 * k)), 1.4, true)
			if big:
				# a tiny heart glyph behind the chevron: the heart itself is being hit
				var hc: Vector2 = p - d * s * 0.9
				draw_circle(hc + Vector2(-3.0, -1.5), 3.4, col)
				draw_circle(hc + Vector2(3.0, -1.5), 3.4, col)
				draw_colored_polygon(PackedVector2Array([hc + Vector2(-6.2, 0.0), hc + Vector2(6.2, 0.0), hc + Vector2(0.0, 6.5)]), col)


## One achievement medal on the result card: pops in after `delay` with an overshoot and a sparkle
## burst (StarArt), then rests. Static under reduced motion.
class Medal extends Control:
	var award_id := ""
	var kind := "star"
	var delay := 0.0
	var animate := true
	var _t := 0.0
	var _parts: Array = []
	var _landed := false
	const POP := 0.42

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		if UIMotion.reduced():
			animate = false
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		_parts = StarArt.make_burst(8)

	func finish() -> void:
		animate = false
		queue_redraw()

	func _process(delta: float) -> void:
		_t += delta
		if not animate:
			set_process(false)
			queue_redraw()
			return
		if not _landed and _t >= delay + POP * 0.7:
			_landed = true
			Audio.play_sfx_pitch("notify_good", 1.5, -4.0)
		if _t > delay + POP + 1.0:
			animate = false
		queue_redraw()

	func _draw() -> void:
		var r: float = minf(size.x, size.y) * 0.42
		var c: Vector2 = size * 0.5
		if not animate:
			ArkArt.draw_medal(self, award_id, c, r * 1.16, kind)
			return
		var u: float = (_t - delay) / POP
		if u <= 0.0:
			return
		ArkArt.draw_medal(self, award_id, c, r * 1.16 * StarArt.ease_back(u, 1.9), kind, clampf(u * 3.0, 0.0, 1.0), true)
		if _landed:
			StarArt.draw_burst(self, c, r, _parts, _t - delay - POP * 0.7, 0.8, 2.0)


## Gentle pastel petals falling over the victory screen (UI space).
class Petals extends Control:
	const LIFETIME := 4.0
	var _petals: Array = []
	var _age := 0.0
	var _alpha := 1.0
	var _rng := RandomNumberGenerator.new()

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		start()

	func start() -> void:
		_rng.randomize()
		_petals.clear()
		var palette: Array = [UITheme.PINK, UITheme.ACCENT, UITheme.AMBER, Color(0.84, 0.72, 0.98, 1.0)]
		for i in 60:
			_petals.append({
				"x": _rng.randf_range(0.0, 1.0),
				"y": _rng.randf_range(-0.35, 0.95),
				"vx": _rng.randf_range(-0.035, 0.035),
				"vy": _rng.randf_range(0.10, 0.24),
				"r": _rng.randf_range(3.5, 7.5),
				"rot": _rng.randf_range(0.0, TAU),
				"spin": _rng.randf_range(-1.8, 1.8),
				"color": palette[i % palette.size()],
			})
		_age = 0.0
		_alpha = 1.0
		set_process(true)

	func _process(delta: float) -> void:
		_age += delta
		if _age >= LIFETIME:
			_alpha = 0.0
			set_process(false)
			queue_redraw()
			return
		_alpha = 1.0 - clampf((_age - 3.2) / 0.8, 0.0, 1.0)
		for item in _petals:
			var petal: Dictionary = item
			petal["x"] = float(petal["x"]) + float(petal["vx"]) * delta
			petal["y"] = float(petal["y"]) + float(petal["vy"]) * delta
			petal["rot"] = float(petal["rot"]) + float(petal["spin"]) * delta
			if float(petal["y"]) > 1.15:
				petal["y"] = -0.15
			if float(petal["x"]) < -0.1:
				petal["x"] = 1.1
			elif float(petal["x"]) > 1.1:
				petal["x"] = -0.1
		queue_redraw()

	func _draw() -> void:
		if size.x <= 1.0 or size.y <= 1.0 or _alpha <= 0.0:
			return
		for item in _petals:
			var petal: Dictionary = item
			var color: Color = petal["color"]
			var pos := Vector2(float(petal["x"]) * size.x, float(petal["y"]) * size.y)
			draw_set_transform(pos, float(petal["rot"]), Vector2(1.0, 0.56))
			draw_circle(Vector2.ZERO, float(petal["r"]), Color(color.r, color.g, color.b, color.a * _alpha * 0.85))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Trend line of one vital (last ~60 samples), drawn like a monitor trace with a soft fill.
class Sparkline:
	extends Control

	var color := Color.WHITE
	var capacity := 60
	var min_span := 1.0
	var _samples := PackedFloat32Array()

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func push(v: float) -> void:
		_samples.append(v)
		while _samples.size() > capacity:
			_samples.remove_at(0)
		queue_redraw()

	func _draw() -> void:
		if size.x < 4.0 or size.y < 4.0:
			return
		for k in 3:
			var gy := (size.y - 1.0) * float(k) / 2.0
			draw_line(Vector2(0.0, gy), Vector2(size.x, gy), Color(color, 0.07), 1.0)
		var n := _samples.size()
		if n < 2:
			return
		var lo := _samples[0]
		var hi := _samples[0]
		for v in _samples:
			lo = minf(lo, v)
			hi = maxf(hi, v)
		var flat: bool = hi - lo < min_span * 0.5
		if hi - lo < min_span:
			var m := (hi + lo) * 0.5
			lo = m - min_span * 0.5
			hi = m + min_span * 0.5
		var pts := PackedVector2Array()
		for i in n:
			var x := size.x * float(i + capacity - n) / float(capacity - 1)
			var y := size.y - 1.5 - (_samples[i] - lo) / (hi - lo) * (size.y - 3.0)
			pts.append(Vector2(x, y))
		# early in a run only a few samples exist at the right end: a dim lead-in keeps the trace
		# spanning the whole chip, so it reads as a graph and not as a stray mark
		if n < capacity and pts[0].x > 1.0:
			draw_line(Vector2(0.0, pts[0].y), pts[0], Color(color, 0.25), 1.0, true)
		var poly := pts.duplicate()
		poly.append(Vector2(pts[n - 1].x, size.y))
		poly.append(Vector2(pts[0].x, size.y))
		draw_colored_polygon(poly, Color(color, 0.10))
		draw_polyline(pts, Color(color, 0.28), 3.5, true)
		draw_polyline(pts, color, 1.4, true)
		if not flat:
			draw_circle(pts[n - 1], 2.4, color)
