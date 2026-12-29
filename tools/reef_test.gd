extends "res://tools/touch_test.gd"
## With a renderer this additionally reads back a real build gesture at
## three stretch ratios. A visible lens can still contain the wrong pixels.

var _palettes := {}
var _plates := {}
var _graphics := false


func _run() -> void:
	if OS.get_environment("HEMOWORKS_QA") != "1" or not "--touch" in OS.get_cmdline_user_args():
		quit(2)
		return
	game = root.get_node("Game")
	_graphics = DisplayServer.get_name() != "headless"
	var file := FileAccess.open("res://data/campaign.json", FileAccess.READ)
	var campaign: Dictionary = JSON.parse_string(file.get_as_text())
	for level: Dictionary in campaign.levels:
		await _ward(level.id)
	_check(_plates.size() == campaign.levels.size(), "one painting per ward")
	_check(_palettes.size() == campaign.levels.size(), "unique lighting per ward")
	game.set_setting("high_contrast", false)
	game.set_setting("reduced_motion", false)
	await _load(2)
	# GLES3 with 16 fragment units leaves the canvas material units 1..8.
	# A 9th binding collides with the engine's white specular fallback.
	var source: String = w.map_view._mat.shader.code
	_check(source.count("uniform sampler") <= 8, "field fits the GLES3 canvas sampler budget")
	for dim in [Vector2i(1280, 610), Vector2i(610, 1280), Vector2i(900, 920)]:
		root.size = dim
		await _step(8)
		if _graphics:
			await _check_tissue(dim)
		await _hold(dim)
	print("REEF ", passed, "/", checks, " passed")
	load("res://scripts/ui/ark_shutdown.gd").request(self, 0 if passed == checks else 1)


func _ward(id: String) -> void:
	game.start_level(id, "normal")
	await game.sim_started
	await _step(3)
	var world := current_scene
	var stage = world.fx.get_node_or_null("ReefStage")
	_check(stage != null, id + " mounted")
	if stage == null:
		return
	var model = world.sim
	var rng_state: int = model.rng.state
	var terrain: PackedByteArray = model.grid.tissue.duplicate()
	var plate = stage._depth.get_shader_parameter("basin")
	_check(plate is Texture2D and plate.get_width() >= 1280, id + " depth texture")
	if plate != null:
		_plates[plate.resource_path] = true
	_palettes[stage._region] = true
	_check(stage._field == world.map_view._mat, id + " shares live grid")
	for key in ["tex_mask", "tex_color", "tex_cell", "tex_valve", "shore", "nacre"]:
		_check(stage._field.get_shader_parameter(key) is Texture2D, id + " live " + key)
	var g = model.grid
	_check(stage._span == Vector2i(g.w, g.h) + Vector2i.ONE * stage.PAD * 2, id + " shoreline margin")
	var mask_ok := true
	for i in terrain.size():
		var c: Vector2i = g.cell_of(i)
		var k: int = (c.y + stage.PAD) * stage._span.x + c.x + stage.PAD
		if (stage._contour[k * 4] > 127) != (terrain[i] != g.T_VOID):
			mask_ok = false
	_check(mask_ok, id + " all playable cells match artwork")
	var foliage_ok: bool = not stage._garden._sprites.is_empty()
	for spr: Dictionary in stage._garden._sprites:
		for breach: Vector2i in g.breaches:
			if spr.pos.distance_to(g.cell_center(breach)) < 4.0 * g.CELL:
				foliage_ok = false
	_check(foliage_ok, id + " clear breach entrances")
	var reference: Array = stage._garden._sprites.duplicate(true)
	stage._coast(g)
	_check(reference == stage._garden._sprites, id + " stable planting")
	game.set_setting("high_contrast", true)
	_check(not stage._garden.visible, id + " contrast hides decoration")
	game.set_setting("reduced_motion", true)
	var previous: float = stage._clock
	stage._process(0.1)
	_check(is_equal_approx(previous, stage._clock) and is_zero_approx(stage._field.get_shader_parameter("breath")),
			id + " still under reduced motion")
	game.set_setting("high_contrast", false)
	game.set_setting("reduced_motion", false)
	_check(stage._garden.visible, id + " normal view restored")
	_check(model.rng.state == rng_state and terrain == g.tissue, id + " cosmetics have no simulation effects")


func _check_tissue(dim: Vector2i) -> void:
	# Test actual pixels over the warm, healthy surface. An all-white edge
	# texture incorrectly shades every cell purple, even beyond the body.
	await RenderingServer.frame_post_draw
	var frame := root.get_texture().get_image()
	var canvas := root.get_screen_transform() * root.get_canvas_transform()
	var sample_rect := Rect2(Vector2(frame.get_size()) * Vector2(0.22, 0.34), Vector2(frame.get_size()) * Vector2(0.56, 0.31))
	var healthy := 0
	var seen := 0
	for i in s.grid.tissue.size():
		if s.grid.tissue[i] == Grid.T_VOID or s.grid.occupant[i] >= 0 or s.grid.vessel[i] != Grid.V_NONE:
			continue
		var point: Vector2 = canvas * Grid.cell_center(s.grid.cell_of(i))
		if sample_rect.has_point(point):
			var tone := frame.get_pixelv(Vector2i(point))
			seen += 1
			if tone.r > 0.57 and tone.r > tone.b + 0.038:
				healthy += 1
	_check(seen >= 30 and healthy * 2 > seen, str(dim) + " healthy wings %d/%d" % [healthy, seen])


func _hold(dim: Vector2i) -> void:
	var lens = dock.gestures.lens
	var center := root.get_visible_rect().get_center()
	tool.select("vessel")
	_touch(1, center + Vector2(70, 0), true)
	await _step(4)
	_drag(1, center + Vector2(175, 77))
	await _step(10)
	_check(lens.visible and lens.cell == tool._drag_to, str(dim) + " target")
	var copy: Rect2 = lens._copy.rect
	var screen := root.get_screen_transform()
	var world: Vector2 = root.get_canvas_transform() * s.grid.cell_center(lens.cell)
	var target: Vector2 = screen * world
	_check(copy.has_point(target) and copy.get_area() < float(dim.x * dim.y) * 0.12, str(dim) + " bounded copy")
	if _graphics:
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		var pole: Vector2 = screen * lens.glass.get_global_rect().get_center()
		var sample := frame.get_pixelv(Vector2i(pole.round()))
		var source := frame.get_pixelv(Vector2i(target.floor()))
		_check(sample.v > 0.20, str(dim) + " lens has live pixels")
		_check(absf(sample.r - source.r) + absf(sample.g - source.g) + absf(sample.b - source.b) < 0.61,
				str(dim) + " centre matches field")
		_check(lens.caption.visible and not lens.caption.text.is_empty(), str(dim) + " cost outside lens")
	_touch(1, center, false, true)
	await _step(2)
	_check(not lens.visible, str(dim) + " lens freed on cancel")
