extends Node2D
## A small, input-transparent magnifier for a held build gesture. The
## control only sees a copy of the field before the HUD is drawn. Nothing
## is copied during normal play, pinching, navigation or menu interaction.

const HOLD := 0.14
const LENS := preload("res://shaders/inspection_lens.gdshader")
var _copy := BackBufferCopy.new()
var glass := ColorRect.new()
var _surface := ShaderMaterial.new()
var caption := Label.new()
var _age := 0.0
var _readout_text := ""
var _hud
var _tool
var cell := Vector2i(-1, -1)


func setup(hud, tool) -> void:
	name = "BuildLoupe"
	_hud = hud
	_tool = tool
	_copy.copy_mode = BackBufferCopy.COPY_MODE_RECT
	add_child(_copy)
	_surface.shader = LENS
	glass.material = _surface
	glass.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(glass)
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	caption.add_theme_font_override("font", ArkArt.font(680))
	caption.add_theme_stylebox_override("normal", UITheme.box(Color("#071026f9"), 11, Color("#77f6edb8"), 1, 5))
	add_child(caption)
	hide()


func dismiss() -> void:
	_age = 0.0
	hide()


func update_stroke(delta: float) -> void:
	if not _tool._finger.is_finite() or _tool.selected == "":
		dismiss()
		return
	_age += delta
	if _age < HOLD:
		return
	var screen := get_viewport().get_visible_rect()
	var canvas := get_viewport().get_canvas_transform()
	var unit := canvas.get_scale().x * Grid.CELL
	var tall := PhoneLayout.portrait(screen.size)
	var diameter := minf(380.0, screen.size.y * 0.119) if tall else 205.0
	var pointer: Vector2 = canvas * _tool._finger
	if _hud.touch.over_ui(pointer) or not screen.has_point(pointer):
		hide()
		return
	cell = Grid.world_to_cell(_tool._finger)
	var target := canvas * Grid.cell_center(cell)
	var side := minf(unit * 4.8, diameter * 0.83)
	var view := PhoneLayout.usable(get_viewport())
	var radius := diameter * 0.5
	var at := _placement(view, pointer, radius)
	if not at.is_finite():
		hide()
		return
	# Compatibility copies pixels in the render target. UI units can be
	# more than twice that size in a portrait window with stretch enabled.
	var factor := get_viewport().get_screen_transform().get_scale()
	var pixels := screen.size * factor
	var extent := Vector2.ONE * side * factor
	var box := Rect2(target * factor - extent * 0.5, extent)
	_copy.rect = box.grow(5.0).intersection(Rect2(Vector2.ZERO, pixels))
	glass.position = (at - Vector2.ONE * radius).round()
	glass.size = Vector2.ONE * diameter
	_surface.set_shader_parameter("focus", target / screen.size)
	_surface.set_shader_parameter("span", Vector2.ONE * side / screen.size)
	_surface.set_shader_parameter("mark_size", unit / side)
	_surface.set_shader_parameter("ink", UITheme.PINK if _tool.selected == "remove" else UITheme.ACCENT)
	_surface.set_shader_parameter("steady", 1.0 if UIMotion.reduced() else smoothstep(HOLD, HOLD + 0.10, _age))
	_readout(view, at, radius, pointer)
	show()


func _readout(view: Rect2, at: Vector2, radius: float, pointer: Vector2) -> void:
	var labels: PackedStringArray = _tool.touch_labels
	caption.visible = labels.size() > 0
	if not caption.visible:
		return
	var k := maxf(1.0, radius / 102.5)
	var points := roundi(18.0 * k)
	var text := "  ·  ".join(labels)
	if _readout_text != text or caption.get_theme_font_size("font_size") != points:
		_readout_text = text
		caption.add_theme_font_size_override("font_size", points)
		var font := caption.get_theme_font("font")
		# A Label initially measures autowrap at width zero on some font
		# backends. Wrap the few preview words before measuring the capsule.
		var lines := PackedStringArray()
		var line := ""
		for word in text.split(" ", false):
			var next := word if line.is_empty() else line + " " + word
			if not line.is_empty() and font.get_string_size(next, HORIZONTAL_ALIGNMENT_LEFT, -1.0, points).x > 341.0 * k:
				lines.append(line)
				line = word
			else:
				line = next
		lines.append(line)
		caption.text = "\n".join(lines)
	caption.size = caption.get_combined_minimum_size() + Vector2(12.0, 0.0) * k
	caption.add_theme_color_override("font_color", _tool.touch_ink)
	var y := at.y + radius * 0.89
	if y + caption.size.y > view.end.y - 7.0 or at.y > pointer.y + radius:
		y = at.y - radius * 0.89 - caption.size.y
	var pos := Vector2(at.x - caption.size.x * 0.5, y)
	caption.position = pos.clamp(view.position, view.end - caption.size).round()


func _placement(view: Rect2, pointer: Vector2, radius: float) -> Vector2:
	var clear := view.grow(-radius - 7.0)
	var choices := [Vector2.UP, Vector2.RIGHT, Vector2.LEFT, Vector2.DOWN]
	var blocked: Array[Rect2] = []
	for node in [_hud._vitals_panel, _hud._goal_panel, _hud._wave_box, _hud._ability_box,
			_hud._inspector_panel, _hud.touch.menu, _hud.touch._dock, _hud._wave_banner]:
		if node is Control and node.is_visible_in_tree():
			blocked.append(node.get_global_rect().grow(radius * 0.86))
	if _hud.tactical != null:
		blocked.append(_hud.tactical.radar.get_global_rect().grow(radius * 0.86))
	if _hud.scope != null and _hud.scope.strip.visible:
		blocked.append(_hud.scope.strip.get_global_rect().grow(radius * 0.86))
	for d: Vector2 in choices:
		var p := (pointer + d * radius * 2.18).clamp(clear.position, clear.end)
		if p.distance_to(pointer) < radius * 1.70:
			continue
		var ok := true
		for area in blocked:
			if area.has_point(p):
				ok = false
				break
		if ok:
			return p
	return Vector2.INF
