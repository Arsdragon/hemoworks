extends CanvasLayer
## Stage for a live ward. The backdrop sits below the world, independent
## of camera zoom. All gameplay geometry still comes from MapView's own
## grid textures, including its paused-build and closed-valve previews.

const DEPTH := preload("res://shaders/reef_depth.gdshader")
const FIELD := preload("res://shaders/reef_field.gdshader")
const PALETTE := preload("res://scripts/view/reef_palette.gd")
const PAD := 8
var _garden := preload("res://scripts/view/reef_fringe.gd").new()
var _region := ""
var _view: MapView
var _model: Sim
var _field: ShaderMaterial
var _depth: ShaderMaterial
var _shore: ImageTexture
var _clock := 0.0
var _dirty := true
var _outline := PackedByteArray()
var _contour := PackedByteArray()
var _span := Vector2i.ZERO


func setup(view: MapView, model: Sim) -> void:
	layer = -5
	name = "ReefStage"
	_model = model
	_view = view
	_region = PALETTE.scene(model)
	var palette: Array = PALETTE.swatches(model)
	view.add_child(_garden)
	_garden.setup()
	_depth = ShaderMaterial.new()
	_depth.shader = DEPTH
	_depth.set_shader_parameter("basin", load("res://assets/depth/%s.webp" % _region))
	_depth.set_shader_parameter("glint", Color(palette[4]))
	var basin := ColorRect.new()
	basin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	basin.material = _depth
	basin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(basin)
	get_viewport().size_changed.connect(_fit)
	_fit()

	# Retain the renderer's bindings even on drivers that clear the
	# uniforms on shader replacement. MapView keeps updating this material.
	_field = view._mat
	var pins := {}
	for key in ["grid_size", "margin", "tex_color", "tex_mask", "tex_cell",
			"tex_nutrient", "tex_mould"]:
		var value = _field.get_shader_parameter(key)
		if value != null:
			pins[key] = value
	pins["tex_valve"] = view._valve_tex
	pins["nacre"] = preload("res://assets/depth/nacre.webp")
	_field.shader = FIELD
	for key in pins:
		_field.set_shader_parameter(key, pins[key])
	for i in 4:
		_field.set_shader_parameter(["shade_ink", "flesh", "opal", "fringe"][i], Color(palette[i]))
	_field.set_shader_parameter("seed_shift", float(posmod(model.seed_value, 233)))
	_field.set_shader_parameter("heart_at", model.heart.center() / Grid.CELL if model.heart != null else Vector2.ZERO)
	_field.set_shader_parameter("border", float(PAD))
	_field.set_shader_parameter("biome", PALETTE.REGIONS.keys().find(_region))
	_span = Vector2i(model.grid.w + 2 * PAD, model.grid.h + 2 * PAD)
	model.tissue_changed.connect(_terrain_changed)
	model.vessels_changed.connect(_structures_changed)
	model.organ_added.connect(_structures_changed)
	model.organ_removed.connect(_structures_changed)
	Game.settings_changed.connect(_settings)
	_settings()
	_rebuild()


func _settings() -> void:
	var contrast := 1.0 if bool(Game.settings.get("high_contrast", false)) else 0.0
	_garden.visible = contrast < 0.5
	_depth.set_shader_parameter("contrast", contrast)
	_field.set_shader_parameter("high_contrast", contrast)


func _fit() -> void:
	var size := get_viewport().get_visible_rect().size
	if size.x < 1.0 or size.y < 1.0:
		return
	var ratio := maxf(size.x, size.y) / minf(size.x, size.y)
	var fit := Vector2(minf(1.0, ratio * 0.5625), minf(1.0, 1.77778 / ratio))
	_depth.set_shader_parameter("aspect", Vector2(fit.y, fit.x) if size.y > size.x else fit)


func _terrain_changed() -> void:
	# Depletion and infection also emit this signal. The coastline is
	# independent of the amount of glucose or pathogens present.
	if _outline != _model.grid.tissue:
		_dirty = true


func _structures_changed(_a = null, _b = null) -> void:
	_dirty = true


func _process(delta: float) -> void:
	if _dirty:
		_rebuild()
	var still := UIMotion.reduced()
	var pulse := 0.0
	var shift := Vector2.ZERO
	if not still:
		if not _model.paused and not _model.ended:
			_clock += minf(delta, 0.1)
		pulse = pow(1.0 - fposmod(_model.beat_clock, 1.0), 3.0)
		var camera := get_viewport().get_camera_2d()
		if camera != null:
			var size := Vector2(_model.grid.w, _model.grid.h) * Grid.CELL
			shift = (camera.get_screen_center_position() / size - Vector2(0.5, 0.5)).clampf(-0.65, 0.65) * 0.061
	_depth.set_shader_parameter("camera_offset", shift)
	_depth.set_shader_parameter("clock_sec", _clock)
	_depth.set_shader_parameter("heartbeat", pulse)
	_field.set_shader_parameter("current_time", _clock)
	_field.set_shader_parameter("breath", pulse)
	_garden.illuminate(_clock, pulse)


## A padded, signed distance to the tissue boundary in cell units.
## Two chamfer passes run only when the shape changes. Darkness outside
## the tissue fades smoothly even when a ward touches a map boundary.
func _coast(g: Grid) -> void:
	var w := _span.x
	var h := _span.y
	var n := w * h
	var inside := PackedByteArray()
	inside.resize(n)
	for y in g.h:
		for x in g.w:
			if g.tissue[y * g.w + x] != Grid.T_VOID:
				inside[(y + PAD) * w + x + PAD] = 1
	var d := PackedFloat32Array()
	d.resize(n)
	d.fill(float(PAD))
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			var k := y * w + x
			if inside[k] != inside[k + 1] or inside[k] != inside[k - 1] or inside[k] != inside[k + w] or inside[k] != inside[k - w]:
				d[k] = 0.5
			else:
				d[k] = minf(minf(d[k], minf(d[k - 1], d[k - w]) + 1.0), minf(d[k - w - 1], d[k - w + 1]) + 1.41421)
	for y in range(h - 2, 0, -1):
		for x in range(w - 2, 0, -1):
			var k := y * w + x
			d[k] = minf(minf(d[k], minf(d[k + 1], d[k + w]) + 1.0), minf(d[k + w - 1], d[k + w + 1]) + 1.41421)
	_contour.resize(n * 4)
	_contour.fill(0)
	for k in n:
		_contour[k * 4] = clampi(roundi(127.5 + d[k] * (15.0 if inside[k] else -15.0)), 0, 255)
	_outline = g.tissue.duplicate()
	_garden.grow_fringe(g, _view._outer_void(g), _model.seed_value, _region)


func _rebuild() -> void:
	_dirty = false
	var g := _model.grid
	if _outline != g.tissue:
		_coast(g)
	var bytes := _contour.duplicate()
	for y in g.h:
		for x in g.w:
			var k := y * g.w + x
			var offset := ((y + PAD) * _span.x + x + PAD) * 4
			bytes[offset + 1] = 255 if g.occupant[k] >= 0 else 0
			bytes[offset + 2] = 255 if g.vessel[k] != Grid.V_NONE else 0
			bytes[offset + 3] = 255 if g.tissue[k] == Grid.T_NECROTIC else 0
	var data := Image.create_from_data(_span.x, _span.y, false, Image.FORMAT_RGBA8, bytes)
	if _shore == null:
		_shore = ImageTexture.create_from_image(data)
		_field.set_shader_parameter("shore", _shore)
	else:
		_shore.update(data)
