class_name UITheme
extends RefCounted
## Shared soft UI look. Use: some_control.theme = UITheme.get_theme()
## Colors are public constants so every screen uses the same palette.

## "Medical monitor" look: dark glass panels, thin neon lines, one bright colour per vital channel.
const BG := Color(0.025, 0.05, 0.075, 0.88)        # panel glass (deep teal-black)
const BG_LIGHT := Color(0.05, 0.095, 0.125, 0.94)
const CARD_BG := Color(0.035, 0.07, 0.095, 1.0)     # description cards and tooltips: opaque
const BORDER := Color(0.36, 0.92, 0.95, 0.32)      # cyan neon hairline
const TEXT := Color(0.93, 0.98, 1.0)
const TEXT_DIM := Color(0.58, 0.76, 0.82)
const ACCENT := Color(0.25, 0.96, 0.86)            # monitor teal
const PINK := Color(1.0, 0.42, 0.56)               # pulse coral
const AMBER := Color(1.0, 0.78, 0.30)
const GOOD := Color(0.42, 1.0, 0.64)
const WARN := Color(1.0, 0.72, 0.26)
const BAD := Color(1.0, 0.34, 0.42)
const O2 := Color(0.38, 0.84, 1.0)
const TOXIN := Color(0.74, 1.0, 0.32)
const GLUCOSE := Color(1.0, 0.80, 0.30)
const BIOMASS := Color(1.0, 0.50, 0.84)

static var _theme: Theme

static func font(weight: int = 500) -> Font:
	var f := SystemFont.new()
	f.font_names = PackedStringArray(["Bahnschrift", "Segoe UI", "Arial"])
	f.font_weight = weight
	f.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	return f

static func box(bg: Color = BG, radius: int = 14, border: Color = BORDER, border_w: int = 1, pad: int = 10) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = bg
	# instrument panels: crisp, only slightly rounded corners
	if radius >= 12:
		radius = 9
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(border_w)
	s.set_content_margin_all(pad)
	s.anti_aliasing = true
	# solid panels: a faint neon halo in their border colour, like a lit monitor bezel
	if radius >= 8 and bg.a >= 0.8:
		s.shadow_color = Color(border.r, border.g, border.b, 0.10)
		s.shadow_size = 9
		s.shadow_offset = Vector2.ZERO
	return s

## One vital channel of the monitor: a chamfered glass tile with the channel colour on top.
## Solid: the battlefield never shows through the numbers (no grid or glare under text).
static func monitor_box(color: Color, pad: int = 9) -> MonitorBox:
	var s := MonitorBox.new()
	s.bg_color = Color(BG.r, BG.g, BG.b, 0.9)
	s.border_color = Color(color, 0.5)
	s.accent = color
	s.cut = 8.0
	s.grid = 0.0
	s.solid = true
	s.bracket_len = 10.0
	s.top_line = 2.0
	s.halo = 0.35
	s.set_content_margin_all(pad)
	return s

## A big window: a monitor screen set into a living membrane rim. Call MonitorBox.animate(panel)
## once so the rim breathes and the heartbeat in the bottom bezel blinks. The screen itself is
## solid dark glass: windows are full of text, so no grid, glare or sweep runs under it.
static func window_box(pad: int = 20, accent: Color = ACCENT) -> MonitorBox:
	var s := MonitorBox.new()
	s.bg_color = Color(0.018, 0.042, 0.066, 1.0)
	s.border_color = Color(accent, 0.42)
	s.accent = accent
	s.cut = 20.0
	s.grid = 0.0
	s.solid = true
	s.bracket_len = 30.0
	s.flesh = true
	s.set_content_margin_all(pad)
	return s

## An inner screen or card: chamfered glass with corner brackets in the border colour.
## Cards hold text, so they are solid (opaque, no grid or glare). `grid_px` is kept for old
## callers and ignored. For a see-through decorative tint, set `.solid = false` on the result.
static func screen_box(bg: Color = BG_LIGHT, border: Color = BORDER, pad: int = 10, _grid_px: float = 0.0, cut_px: float = 10.0) -> MonitorBox:
	var s := MonitorBox.new()
	s.bg_color = bg
	s.border_color = border
	s.accent = Color(border.r, border.g, border.b, clampf(border.a * 2.2 + 0.15, 0.35, 0.95))
	s.cut = cut_px
	s.grid = 0.0
	s.solid = true
	s.glare = false
	s.bracket_len = clampf(cut_px * 1.4, 8.0, 22.0)
	s.set_content_margin_all(pad)
	return s

## A description card (gene, ward, codex entry, hover text): an opaque dark screen, a hairline
## bezel, corner brackets, nothing drawn behind the words.
static func card_box(border: Color = Color(BORDER, 0.5), pad: int = 10, cut_px: float = 12.0) -> MonitorBox:
	return screen_box(CARD_BG, border, pad, 0.0, cut_px)

## A chamfered instrument key (buttons, tabs, list rows). glow 0..1 adds a halo (hover).
static func key_box(bg: Color, border: Color, border_w: int = 1, pad: int = 8, glow: float = 0.0, cut_px: float = 7.0) -> MonitorBox:
	var s := MonitorBox.new()
	s.bg_color = bg
	s.border_color = border
	s.border_w = float(border_w)
	s.accent = border
	s.cut = cut_px
	s.grid = 0.0
	s.brackets = false
	s.glare = bg.a > 0.3
	s.halo = glow
	s.set_content_margin_all(pad)
	return s

## A living membrane (the parts the player acts with). See OrganicBox.
static func organic_box(tint: Color = PINK, pad: int = 10, rad: float = 18.0, hl: float = 0.0, seed_v: int = 0) -> StyleBox:
	var s := OrganicBox.new()
	s.tint = tint
	s.radius = rad
	s.highlight = hl
	s.seed_value = seed_v
	s.content_margin_left = pad
	s.content_margin_right = pad
	s.content_margin_top = pad
	s.content_margin_bottom = pad
	return s

## Drop-in replacements with box()'s signature: sbox = a chamfered card with corner brackets,
## kbox = a chamfered key (buttons, tabs, rows). The radius only sizes the chamfer.
static func sbox(bg: Color = BG, radius: int = 12, border: Color = BORDER, border_w: int = 1, pad: int = 10) -> MonitorBox:
	var s := screen_box(bg, border, pad, 0.0, clampf(float(radius) * 0.75, 6.0, 12.0))
	s.border_w = float(maxi(border_w, 1))
	return s

static func kbox(bg: Color = BG, radius: int = 10, border: Color = BORDER, border_w: int = 1, pad: int = 8) -> MonitorBox:
	return key_box(bg, border, border_w, pad, 0.0, clampf(float(radius) * 0.6, 5.0, 9.0))

## A glowing variant (hovered buttons, highlighted cards): the shadow becomes a coloured halo.
static func glow_box(bg: Color, radius: int, glow: Color, border_w: int = 1, pad: int = 8) -> StyleBoxFlat:
	var s := box(bg, radius, glow, border_w, pad)
	s.shadow_color = Color(glow, 0.28)
	s.shadow_size = 9
	s.shadow_offset = Vector2.ZERO
	return s

## The title every window uses (one colour, one size): put it first in the header row.
static func window_title(text: String, size: int = 28) -> Label:
	var l := Label.new()
	l.text = text
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", font(800))
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", ACCENT)
	return l

## The one close control of every window: a small chamfered '×' key, last in the header row.
## `callback` closes the window (and plays its own click).
static func close_key(callback: Callable) -> Button:
	var b := Button.new()
	b.text = "×"
	b.tooltip_text = Loc.t("UIP_CLOSE_ESC")
	b.custom_minimum_size = Vector2(44, 40)
	b.focus_mode = Control.FOCUS_NONE
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	b.add_theme_font_override("font", font(600))
	b.add_theme_font_size_override("font_size", 26)
	b.add_theme_stylebox_override("normal", kbox(Color(0.07, 0.04, 0.08, 0.92), 10, Color(PINK, 0.55), 1, 2))
	b.add_theme_stylebox_override("hover", kbox(Color(0.24, 0.07, 0.13, 1.0), 10, PINK, 1, 2))
	b.add_theme_stylebox_override("pressed", kbox(Color(0.34, 0.08, 0.16, 1.0), 10, Color.WHITE, 2, 2))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", Color(1.0, 0.80, 0.86))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.mouse_entered.connect(func() -> void: Audio.play_sfx("hover"))
	if callback.is_valid():
		b.pressed.connect(callback)
	animate_key(b)
	return b

## Instrument-key motion: UIMotion.bind_key (halo glow + press squash) plus a smooth blend from the
## key's normal look into its own hover look (fill and border), instead of an instant style swap.
## `sweep`: primary keys also flash their top line once on press.
static func animate_key(b: BaseButton, glow: float = 0.8, sweep: bool = false) -> void:
	if b == null or b.has_meta("ui_motion_bound"):
		return
	var t := get_theme()
	var n: StyleBox = b.get_theme_stylebox("normal") if b.has_theme_stylebox_override("normal") else t.get_stylebox("normal", "Button")
	var h: StyleBox = b.get_theme_stylebox("hover") if b.has_theme_stylebox_override("hover") else t.get_stylebox("hover", "Button")
	if n is MonitorBox:
		b.add_theme_stylebox_override("normal", n)
	UIMotion.bind_key(b, glow)
	var box := b.get_theme_stylebox("normal") as MonitorBox
	if box == null:
		return
	if sweep:
		b.button_down.connect(func() -> void:
			if UIMotion.reduced():
				return
			var set_line := func(v: float) -> void:
				box.top_line = v
				b.queue_redraw()
			var tw := b.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
			tw.tween_method(set_line, 4.0, 0.0, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT))
	var hb := h as MonitorBox
	if hb == null or hb == n:
		return
	var n_bg: Color = box.bg_color
	var n_border: Color = box.border_color
	var h_bg: Color = hb.bg_color
	var h_border: Color = hb.border_color
	var state := [0.0]
	var mix := func(v: float) -> void:
		state[0] = v
		box.bg_color = n_bg.lerp(h_bg, v)
		box.border_color = n_border.lerp(h_border, v)
		b.queue_redraw()
	b.mouse_entered.connect(func() -> void:
		if b.disabled:
			return
		if UIMotion.reduced():
			mix.call(1.0)
			return
		b.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).tween_method(mix, float(state[0]), 1.0, 0.12))
	b.mouse_exited.connect(func() -> void:
		if UIMotion.reduced():
			mix.call(0.0)
			return
		b.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).tween_method(mix, float(state[0]), 0.0, 0.16))

## "70.0" -> "70", "2.50" -> "2.5": numbers for people, not for debuggers.
static func trim_num(v: float, decimals: int = 2) -> String:
	var s := String.num(v, decimals)
	if s.contains("."):
		s = s.rstrip("0").rstrip(".")
	return s

static var _switch_tex := {}

## A drawn on/off switch (40x22 pill) for CheckButtons: on = a lit teal track with the knob right,
## off = a dim glass track with a hairline and the knob left. Cached.
static func switch_icon(on: bool, disabled: bool = false) -> Texture2D:
	var key := ("on" if on else "off") + ("_d" if disabled else "")
	if _switch_tex.has(key):
		return _switch_tex[key]
	var w := 40
	var h := 22
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var track: Color = Color(ACCENT.darkened(0.12), 0.95) if on else Color(1, 1, 1, 0.10)
	var line: Color = Color(ACCENT.lightened(0.3), 0.9) if on else Color(BORDER, 0.6)
	var knob: Color = Color(1, 1, 1, 1) if on else TEXT_DIM
	if disabled:
		track.a *= 0.45
		line.a *= 0.45
		knob.a *= 0.45
	var r: float = float(h) * 0.5 - 1.0
	var a := Vector2(1.0 + r, float(h) * 0.5)
	var b := Vector2(float(w) - 1.0 - r, float(h) * 0.5)
	var kc := Vector2(float(w) - 11.0, float(h) * 0.5) if on else Vector2(11.0, float(h) * 0.5)
	var kr := 7.0
	for y in h:
		for x in w:
			var p := Vector2(float(x) + 0.5, float(y) + 0.5)
			var q := Vector2(clampf(p.x, a.x, b.x), a.y)
			var d: float = p.distance_to(q) - r
			var col := Color(0, 0, 0, 0)
			col = col.blend(Color(track, track.a * clampf(0.5 - d, 0.0, 1.0)))
			col = col.blend(Color(line, line.a * clampf(1.0 - absf(d + 0.6), 0.0, 1.0)))
			# the knob, with a soft shadow under it
			var sd: float = p.distance_to(kc + Vector2(0.0, 1.0)) - kr - 0.6
			col = col.blend(Color(0, 0, 0, 0.30 * clampf(0.5 - sd, 0.0, 1.0) * knob.a))
			var kd: float = p.distance_to(kc) - kr
			col = col.blend(Color(knob, knob.a * clampf(0.5 - kd, 0.0, 1.0)))
			img.set_pixel(x, y, col)
	var tex := ImageTexture.create_from_image(img)
	_switch_tex[key] = tex
	return tex

static func get_theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font = font(500)
	t.default_font_size = 18
	t.set_stylebox("panel", "PanelContainer", screen_box(BG, BORDER, 10, 0.0, 9.0))
	t.set_stylebox("panel", "Panel", screen_box(BG, BORDER, 10, 0.0, 9.0))
	t.set_color("font_color", "Label", TEXT)
	# instrument keys: chamfered dark glass, a turquoise halo on hover, sunk and tinted when pressed
	t.set_stylebox("normal", "Button", key_box(Color(0.03, 0.08, 0.11, 0.95), Color(ACCENT, 0.42), 1, 8))
	t.set_stylebox("hover", "Button", key_box(Color(0.05, 0.19, 0.21, 1.0), ACCENT, 1, 8, 0.8))
	t.set_stylebox("pressed", "Button", key_box(Color(0.08, 0.32, 0.31, 1.0), ACCENT, 2, 8))
	t.set_stylebox("disabled", "Button", key_box(Color(0.035, 0.06, 0.08, 0.85), Color(BORDER, 0.14), 1, 8))
	t.set_stylebox("focus", "Button", key_box(Color(0, 0, 0, 0), Color(ACCENT, 0.85), 2, 8))
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", Color.WHITE)
	t.set_color("font_disabled_color", "Button", TEXT_DIM.darkened(0.3))
	t.set_stylebox("slider", "HSlider", box(Color(1, 1, 1, 0.08), 4, BORDER, 0, 2))
	t.set_stylebox("grabber_area", "HSlider", box(ACCENT, 4, ACCENT, 0, 2))
	t.set_stylebox("grabber_area_highlight", "HSlider", box(ACCENT.lightened(0.2), 4, ACCENT, 0, 2))
	# hover texts: opaque, so nothing behind them shows through the words
	t.set_stylebox("panel", "TooltipPanel", screen_box(Color(0.02, 0.06, 0.085, 1.0), Color(ACCENT, 0.5), 9, 0.0, 7.0))
	# scrollbars: thin rounded pink grabbers on an invisible track
	for sb in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", sb, box(Color(1, 1, 1, 0.04), 6, Color(0, 0, 0, 0), 0, 3))
		t.set_stylebox("grabber", sb, box(Color(ACCENT, 0.4), 6, Color(0, 0, 0, 0), 0, 3))
		t.set_stylebox("grabber_highlight", sb, box(Color(ACCENT, 0.7), 6, Color(0, 0, 0, 0), 0, 3))
		t.set_stylebox("grabber_pressed", sb, box(ACCENT, 6, Color(0, 0, 0, 0), 0, 3))
	# text fields
	t.set_stylebox("normal", "LineEdit", key_box(Color(0.02, 0.05, 0.07, 0.92), Color(BORDER, 0.4), 1, 8))
	t.set_stylebox("focus", "LineEdit", key_box(Color(0.02, 0.06, 0.08, 0.96), ACCENT, 1, 8, 0.7))
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("caret_color", "LineEdit", ACCENT)
	# dropdown lists
	t.set_stylebox("panel", "PopupMenu", screen_box(Color(0.02, 0.06, 0.085, 0.98), Color(BORDER, 0.5), 8, 0.0, 8.0))
	t.set_stylebox("hover", "PopupMenu", box(Color(ACCENT, 0.22), 8, Color(0, 0, 0, 0), 0, 4))
	t.set_color("font_color", "PopupMenu", TEXT)
	t.set_color("font_hover_color", "PopupMenu", Color.WHITE)
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_stylebox("background", "ProgressBar", box(Color(0, 0, 0, 0.35), 6, Color(0, 0, 0, 0), 0, 0))
	t.set_stylebox("fill", "ProgressBar", box(ACCENT, 6, Color(0, 0, 0, 0), 0, 0))
	_theme = t
	return t
