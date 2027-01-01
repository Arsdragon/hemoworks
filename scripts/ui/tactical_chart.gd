class_name TacticalChart
extends Control
## Projects a live grid into a centred, aspect-preserving chart. Both charts use
## the same transform for sprites, the camera brackets, hit tests and dragging.

const TISSUE := preload("res://shaders/tactical_tissue.gdshader")
const INK := Color("#091025")
const FLOW := TacticalScan.Lens.FLOW
const FOOD := TacticalScan.Lens.FOOD
const HUES := TacticalScan.HUES

var scan: TacticalScan
var camera: Camera2D
var mini := false
var lens := 0
var field := Rect2()
var focus := -1
var probe := Vector2.INF
var clock := 0.0
var _tissue: ColorRect
var _marks: Control
var _shader: ShaderMaterial
var _contrast := false
var _path := PackedVector2Array()
var _supply_line := PackedVector2Array()
var magnification := 1.0
var _base := Vector2.ZERO
var _return_view := Rect2()
var _labels := PackedVector2Array()
var proposed: Array[Vector2i] = []
var planned_target := Vector2.INF

func setup(source: TacticalScan, cam: Camera2D, small: bool) -> void:
	scan = source
	camera = cam
	mini = small
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_force_pass_scroll_events = false
	mouse_default_cursor_shape = Control.CURSOR_CROSS
	_shader = ShaderMaterial.new()
	_shader.shader = TISSUE
	_shader.set_shader_parameter("cells", scan.texture)
	_shader.set_shader_parameter("grid_size", scan.extent / Grid.CELL)
	_shader.set_shader_parameter("mini", mini)
	var palette: Array = preload("res://scripts/view/reef_palette.gd").swatches(scan.sim)
	_shader.set_shader_parameter("tissue", Color(palette[1]))
	_shader.set_shader_parameter("rim_hue", Color(palette[3]))
	_tissue = ColorRect.new()
	_tissue.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tissue.material = _shader
	add_child(_tissue)
	_marks = Control.new()
	_marks.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marks.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_marks.draw.connect(_draw_marks)
	add_child(_marks)
	resized.connect(_fit)
	_fit()

func _fit() -> void:
	var available := size - Vector2.ONE * (8.0 if mini else 50.0)
	if minf(available.x, available.y) < 1.0:
		return
	var factor := minf(available.x / scan.extent.x, available.y / scan.extent.y)
	_base = scan.extent * factor
	_marks.size = size
	reset_view()

func reset_view() -> void:
	_set_view(_base, (size - _base) * 0.5)

func zoom_at(local: Vector2, by: float) -> void:
	var factor := clampf(magnification * by, 1.0, 3.25)
	var dims := _base * factor
	_set_view(dims, local - world_at(local) / scan.extent * dims)

func pan(offset: Vector2) -> void:
	_set_view(field.size, field.position + offset)

func _set_view(dims: Vector2, origin: Vector2) -> void:
	magnification = dims.x / _base.x
	var excess := (dims - size).max(Vector2.ZERO) * 0.5
	var midpoint := (size - dims) * 0.5
	field = Rect2(origin.clamp(midpoint - excess, midpoint + excess), dims)
	_tissue.position = field.position
	_tissue.size = dims
	_project_line()
	if not mini and not planned_target.is_finite():
		_layout_labels()
	queue_redraw()

func _project_line() -> void:
	_path.clear()
	for point in _supply_line:
		_path.append(project(point))
	_marks.queue_redraw()

func project(pos: Vector2) -> Vector2:
	return field.position + pos / scan.extent * field.size

func world_at(local: Vector2) -> Vector2:
	return ((local - field.position) / field.size * scan.extent).clamp(
			Vector2.ZERO, scan.extent - Vector2.ONE * 0.01)

func change_lens(index: int) -> void:
	lens = index
	_shader.set_shader_parameter("lens", lens)
	_layout_labels()
	set_probe(Vector2.INF)
	queue_redraw()

func display_plan(target: Vector2, tiles: Array[Vector2i], projection: SupplyPlan) -> void:
	var starting := not planned_target.is_finite() and target.is_finite()
	proposed = tiles
	planned_target = target
	_supply_line.clear()
	if not target.is_finite() or projection == null:
		if _return_view.has_area():
			_set_view(_return_view.size, _return_view.position)
			_return_view = Rect2()
		else:
			_project_line()
		return
	_supply_line = scan.route(target, projection)
	if not starting:
		_project_line()
		return
	_return_view = field
	var hull := Rect2(target, Vector2.ZERO)
	for c in tiles:
		hull = hull.expand(Grid.cell_center(c))
	for point in _supply_line:
		hull = hull.expand(point)
	hull = hull.grow(6.0 * Grid.CELL)
	var fit := size / (hull.size / scan.extent * _base)
	var dims := _base * clampf(minf(fit.x, fit.y), 1.0, 2.65)
	_set_view(dims, size * 0.5 - hull.get_center() / scan.extent * dims)

func set_probe(pos: Vector2, idx: int = -1) -> void:
	if planned_target.is_finite():
		return
	focus = idx
	probe = pos
	_supply_line.clear()
	if lens == FLOW and pos.is_finite():
		_supply_line = scan.route(pos)
	_project_line()

func tick(seconds: float) -> void:
	clock = seconds
	var contrast := bool(Game.settings.get("high_contrast", false))
	if _contrast != contrast:
		_contrast = contrast
		_shader.set_shader_parameter("contrast", contrast)
		queue_redraw()
	_marks.queue_redraw()

func _draw() -> void:
	if field.size.x <= 0:
		return
	var ctr := field.get_center()
	var hue: Color = HUES[lens] if not mini else UITheme.ACCENT
	draw_rect(Rect2(Vector2.ZERO, size), Color("#080d21"))
	if mini:
		return
	for j in 4:
		draw_arc(ctr, field.size.y * float(j + 1) * 0.16, 0, TAU, 128, Color(hue, 0.105), 1.0, true)
	var spacing := field.size.x * 8.0 / scan.grid.w
	for axis in 2:
		var dir := Vector2.RIGHT if axis == 0 else Vector2.DOWN
		var along := Vector2.DOWN if axis == 0 else Vector2.RIGHT
		for k in range(ceili(field.size[axis] / spacing)):
			var p := field.position + dir * float(k) * spacing
			var end := p + along * field.size[1 - axis]
			draw_dashed_line(p, end, Color(TacticalScan.DIM, 0.105), 1.0, 3.0)
			for edge in [p, end]:
				draw_line(edge - along * 3.0, edge + along * 3.0, Color(hue, 0.56), 1.3)
			var label := "%02d" % (k * 8 + 1)
			var offset := Vector2(-13,-8) if axis == 0 else Vector2(-31,5)
			draw_string(ArkArt.font(580), (p + offset).round(), label,
					HORIZONTAL_ALIGNMENT_CENTER, 26, 13, Color(TacticalScan.DIM, 0.87))
	draw_rect(field, Color(hue, 0.22), false, 1.0)
	draw_rect(Rect2(Vector2.ZERO, size), Color(hue, 0.40), false, 1.0)

func _sprite(icon: String, pos: Vector2, side: float, alpha: float = 1.0) -> void:
	var tex := ArkArt.field_icon(icon)
	if tex == null:
		return
	var dims := Vector2(tex.get_size())
	dims *= side / maxf(dims.x, dims.y)
	_marks.draw_texture_rect(tex, Rect2(pos - dims * 0.5, dims), false, Color(Color.WHITE, alpha))

func _dot(pos: Vector2, radius: float, ink: Color) -> void:
	_marks.draw_circle(pos, radius, ink, true, -1.0, true)

func _ring(pos: Vector2, radius: float, ink: Color, stroke: float) -> void:
	_marks.draw_arc(pos, radius, 0, TAU, 36, ink, stroke, true)

func _draw_marks() -> void:
	if not is_visible_in_tree() or field.size.x < 1.0:
		return
	var unit := field.size.x / scan.grid.w
	var shimmer := 0.5 + 0.5 * sin(clock * 3.5)
	if not mini and lens != FLOW:
		_draw_food(unit)
	_draw_zones()
	_draw_network(unit)
	_draw_organs(unit)
	_draw_blockages(unit)
	_draw_danger(shimmer)
	_draw_camera()
	if planned_target.is_finite():
		_draw_proposal(unit, shimmer)
	elif not mini:
		_draw_targets(shimmer)

func _draw_food(unit: float) -> void:
	var g := scan.grid
	for i in scan.deposits:
		var c := g.cell_of(i)
		var p := project(Grid.cell_center(c))
		if lens == FOOD:
			_dot(p, unit * 0.30, Color("#e88821"))
			_dot(p - Vector2.ONE * 0.08 * unit, 0.15 * unit, Color("#fff2a5"))
		elif (c.x + c.y * 2) % 5 == 0:
			_sprite("nutrient", p, unit * 1.74)
		else:
			_dot(p, unit * (0.12 + 0.035 * (i % 4)), Color("#f7a639"))
			_dot(p - Vector2.ONE * 0.06 * unit, 0.086 * unit, Color("#fff7bc"))

func _draw_zones() -> void:
	var state = scan.sim.condition
	if state == null:
		return
	var factor := field.size.x / scan.extent.x
	for kind in ["soot", "mucus", "clouds"]:
		var icon: String = "pollen" if kind == "clouds" else kind
		var color := Color("#493258") if kind == "soot" else Color("#caff9a") if kind == "mucus" else Color("#ffb733")
		for zone: Dictionary in state.get(kind):
			var p := project(zone.c)
			var r := float(zone.r) * factor
			_dot(p, r, Color(color, 0.35))
			if not mini:
				_sprite(icon, p, r * 1.86, 0.74)
				_ring(p, r, Color(color, 0.79), 1.2)

func _draw_blockages(unit: float) -> void:
	var state = scan.sim.condition
	if state == null:
		return
	for kind in ["plaque", "clots"]:
		var blocked: bool = kind == "clots"
		for i: int in state.get(kind):
			var p := project(Grid.cell_center(scan.grid.cell_of(i)))
			_dot(p, unit * 0.78, HUES[0] if blocked else HUES[2])
			if not mini:
				_sprite("clot" if blocked else "plaque", p, unit * 1.6)
	var rogue: Organ = scan.sim.organ_by_id.get(state.rogue_id)
	if rogue != null:
		_ring(project(rogue.center()), unit * 1.55, Color("#ff1e5c"), 3.2)

func _draw_network(unit: float) -> void:
	var g := scan.grid
	var net := scan.net()
	var solved := scan.network_ready()
	var valves: Array[int] = []
	var width := maxf(1.65, unit * 0.56)
	for i in scan.vessels:
		var c := g.cell_of(i)
		var p := project(Grid.cell_center(c))
		var tint := Color("#d23761")
		if lens == FLOW:
			tint = HUES[1]
			if not solved or net.dist[i] < 0:
				tint = TacticalScan.NO_FLOW
			elif net.stress[i] > 1.0:
				tint = HUES[0]
			elif net.stress[i] >= 0.8:
				tint = HUES[2]
		elif lens == FOOD:
			tint = Color("#e399a5")
		elif solved and net.stress[i] > 1.0:
			tint = Color("#ff371e")
		var stroke := width * (1.20 if g.vessel[i] == Grid.V_ARTERY else 1.0)
		var outer := tint.darkened(0.38) if not mini and stroke >= 8.0 else tint
		if g.vessel[i] == Grid.V_VALVE:
			valves.append(i)
		for d in Grid.DIRS:
			var adj := c + d
			if not g.in_bounds(adj):
				continue
			var j := g.idx(adj)
			if g.vessel[j] == Grid.V_NONE:
				var outlet: Organ = scan.sim.organ_by_id.get(g.occupant[j])
				if outlet == null or (not outlet.is_heart() and outlet.num("flow") <= 0.0):
					continue
			var reach := 0.52 if g.vessel[j] != Grid.V_NONE else 0.86
			var end := p + Vector2(d) * unit * reach
			if not mini:
				_marks.draw_line(p, end, Color(INK, 0.57), stroke + 2.0, true)
			_marks.draw_line(p, end, outer, stroke, not mini)
			if not mini and stroke >= 8.0:
				_marks.draw_line(p, end, tint, stroke * 0.72, true)
				var lift := Vector2(-absf(d.y), -absf(d.x)) * stroke * 0.14
				_marks.draw_line(p + lift, end + lift, Color(Color.WHITE, 0.4), stroke * 0.12, true)
		_dot(p, stroke * 0.50, tint)
		if not mini and solved and net.dist[i] > 0 and net.load[i] > 0.0:
			var phase := fposmod(net.dist[i] - clock * 5.0, 5.0)
			if phase < 1.6:
				_dot(p, stroke * 0.32, Color("#fff1c6"))
	if _path.size() > 1:
		_marks.draw_polyline(_path, Color(HUES[1], 0.35), 15.0, true)
		_marks.draw_polyline(_path, HUES[1], 6.3, true)
		_marks.draw_polyline(_path, Color.WHITE, 2.5, true)
	for i in valves:
		var center := project(Grid.cell_center(g.cell_of(i)))
		var shut := g.valve_closed[i] == 1
		if mini:
			_dot(center, 2.0, HUES[2] if shut else Color.WHITE)
		else:
			_dot(center, unit * 0.64, INK)
			_sprite("valve_shut" if shut else "valve", center, unit * 1.4)

func _draw_organs(unit: float) -> void:
	var solved := scan.network_ready()
	for o: Organ in scan.sim.organs:
		var p := project(o.center())
		var side := maxf(o.size.x, o.size.y) * unit
		if o.has_role("wall"):
			var stone := Rect2(p - Vector2.ONE * side * 0.46, Vector2.ONE * side * 0.92)
			if mini:
				_marks.draw_rect(stone, Color("#c16b76"))
			else:
				_sprite("membrane", p, side * 1.04)
			continue
		var heart := o.is_heart()
		var source: Organ = scan.forecast.by_id[o.id] if scan.forecast != null else o
		var starved := solved and o.enabled and o.num("flow") > 0.0 and not source.connected
		var alert := starved or o.infection > 0.0 or o.hp / maxf(o.max_hp, 1.0) < 0.5
		if mini and not heart:
			_dot(p, 3.5, INK)
			_dot(p, 2.3, HUES[0] if alert else UITheme.ACCENT if o.enabled else TacticalScan.NO_FLOW)
			continue
		var large := heart or (lens == FOOD and o.has_role("harvester"))
		side = (17.0 if mini else maxf(side + 3.0, 25.0) * (1.21 if large else 1.0))
		_dot(p, side * 0.57, Color(INK, 0.72))
		if alert:
			_ring(p, side * 0.58, TacticalScan.LILAC if o.infection > 0 else HUES[0], 2.8)
		elif large or _contrast:
			_ring(p, side * 0.57, Color.WHITE, 1.35)
		_sprite(o.def_id, p, side, 1.0 if o.enabled else 0.53)
		if not mini and (alert or not o.enabled):
			var badge := p + Vector2(0.37,-0.37) * side
			_dot(badge, 7.0, INK)
			_marks.draw_string(ArkArt.font(770), badge + Vector2(-7,5), "!" if alert else "–",
					HORIZONTAL_ALIGNMENT_CENTER, 14, 14, HUES[0] if alert else Color.WHITE)

func _draw_danger(pulse: float) -> void:
	var g := scan.grid
	for i in g.breaches.size():
		var p := project(Grid.cell_center(g.breaches[i]))
		var hot := scan.active.has(i)
		var tint := HUES[0] if hot else TacticalScan.LILAC
		var radius := (5.0 if mini else 14.5 * sqrt(magnification)) * (1.16 if hot else 1.0)
		_dot(p, radius, Color("#300d50"))
		_ring(p, radius, tint, 1.3 if mini else 2.0)
		if hot:
			_ring(p, radius * (1.3 + pulse * 0.45), Color(tint, 0.88 - pulse * 0.56), 2.0)
		if mini:
			_dot(p, 2.2, tint)
		else:
			_sprite("breach", p, 2.05 * radius)
	for warn in scan.inland:
		var p := project(warn.pos)
		var r := 6.0 if mini else 18.0
		_ring(p, r * (1.0 + pulse * 0.25), HUES[0], 2.5)
		_sprite("spore_sac", p, r * 1.8)
	if not mini and lens != FOOD and scan.sim.blood != null:
		for germ: Dictionary in scan.sim.blood.pathogens:
			var pt := project(scan.sim.blood.position_of(germ))
			_dot(pt, 4.5, Color("#4e136b"))
			_dot(pt, 2.1, Color("#ed93ff"))
	for e in scan.hostiles:
		if not e.alive:
			continue
		var p := project(e.pos)
		var boss: bool = str(e.behaviour) == "boss"
		var radius := (3.2 if mini else 9.0 * sqrt(magnification)) * (1.75 if boss else 1.0)
		if mini or lens != TacticalScan.Lens.DANGER:
			var r := radius if mini else radius * 0.57
			var shape := PackedVector2Array([p + Vector2.UP*r, p + Vector2.RIGHT*r,
					p + Vector2.DOWN*r, p + Vector2.LEFT*r, p + Vector2.UP*r])
			_marks.draw_colored_polygon(shape.slice(0,4), Color("#f71c6a"))
			_marks.draw_polyline(shape, INK, 1.12, true)
		else:
			_dot(p, radius * 1.14, Color("#470f53"))
			_ring(p, radius * 1.06, Color("#fb1e71"), 1.7)
			_sprite(str(e.def_id), p, radius * 2.15)

func _brackets(rect: Rect2, color: Color, len_px: float, width: float) -> void:
	for direction in [Vector2(-1,-1), Vector2(1,-1), Vector2(-1,1), Vector2(1,1)]:
		var corner: Vector2 = rect.get_center() + rect.size * direction * 0.5
		var leg: Vector2 = direction * minf(len_px, 0.5 * minf(rect.size.x, rect.size.y))
		_marks.draw_polyline(PackedVector2Array([corner - Vector2(leg.x, 0), corner,
				corner - Vector2(0, leg.y)]), color, width, true)

func _draw_camera() -> void:
	if camera == null:
		return   # layout preview in the Petri Dish
	var half := camera.get_viewport_rect().size * 0.5 / camera.zoom
	var p := camera.get_screen_center_position()
	var clipped := Rect2(p - half, half * 2.0).intersection(Rect2(Vector2.ZERO, scan.extent))
	if not clipped.has_area():
		return
	var view := Rect2(project(clipped.position), clipped.size / scan.extent * field.size)
	if mini:
		_marks.draw_rect(view, Color(Color.WHITE, 0.13))
	_marks.draw_rect(view, Color(INK, 0.67), false, 2.8)
	_marks.draw_rect(view, Color(Color.WHITE, 0.84 if mini else 0.63), false, 1.2)
	_brackets(view, Color.WHITE, 7.0 if mini else 18.0, 2.4 if mini else 3.0)

func _draw_targets(pulse: float) -> void:
	for i in scan.points.size():
		var item := scan.points[i]
		var p := project(item.pos)
		var lit := focus == i
		var hue: Color = item.hue
		if lens == FOOD:
			var extent := Vector2(scan.bed_size) * field.size.x / scan.grid.w
			var spot := Rect2(p - extent * 0.5, extent)
			_marks.draw_rect(spot, Color(INK, 0.56))
			_marks.draw_rect(spot, hue, false, 2.0)
			_sprite("gut", p, extent.x)
		if lit:
			_ring(p, 22.0 + 5.0 * pulse, Color(hue, 0.64), 2.4)
		var key := _labels[i]
		if not Rect2(Vector2.ZERO, size).has_point(p):
			continue
		_marks.draw_line(p + p.direction_to(key) * 11.0, key, INK, 2.6, true)
		_dot(key, 13.5, INK)
		_dot(key, 11.5, hue if lit else INK)
		_ring(key, 11.8, hue, 1.6)
		_marks.draw_string(ArkArt.font(770), key + Vector2(-10,5), str(i + 1),
				HORIZONTAL_ALIGNMENT_CENTER, 20, 15, INK if lit else Color.WHITE)
	if probe.is_finite():
		var p := project(probe)
		var hit := Rect2(p - Vector2.ONE * 16.0, Vector2.ONE * 32.0)
		_brackets(hit, INK, 8, 4.4)
		_brackets(hit, Color.WHITE, 8, 2.0)

## Try short leader lines first. Keep badges over empty space and make sure
## drawing and pointer selection use exactly the same final badge centres.
func _layout_labels() -> void:
	_labels.clear()
	if mini:
		return
	var occupied := PackedVector2Array()
	var clearance := PackedFloat32Array()
	for o: Organ in scan.sim.organs:
		occupied.append(project(o.center()))
		clearance.append(15.0 + (22.0 if o.is_heart() else 7.0 if o.has_role("wall") else 15.0) * magnification)
	for e in scan.hostiles:
		occupied.append(project(e.pos))
		clearance.append(26.0)
	for c in scan.grid.breaches:
		occupied.append(project(Grid.cell_center(c)))
		clearance.append(32.0)
	for item in scan.points:
		occupied.append(project(item.pos))
		clearance.append(30.0)
	var bounds := Rect2(Vector2(18, 19), size - Vector2(36, 38))
	for item in scan.points:
		var p := project(item.pos)
		var result := p
		var best := INF
		var outward := (p - field.get_center()).angle()
		for radius in [34.0, 47.0, 62.0, 84.0]:
			for n in 12:
				var q: Vector2 = p + Vector2.from_angle(outward + n * TAU / 12.0) * radius
				if not bounds.has_point(q) or Rect2(-8, -8, 82, 180).has_point(q):
					continue
				var score := q.distance_to(p) * 0.28 - q.distance_to(field.get_center()) * 0.04
				for k in occupied.size():
					score += maxf(0.0, clearance[k] - q.distance_to(occupied[k])) * 4.0
				if score < best:
					result = q
					best = score
		_labels.append(result)
		occupied.append(result)
		clearance.append(34.0)

func label_at(local: Vector2) -> int:
	for i in _labels.size():
		if not Rect2(Vector2.ZERO, size).has_point(project(scan.points[i].pos)):
			continue
		if local.distance_to(_labels[i]) <= 14.0:
			return i
	return -1

func _draw_proposal(unit: float, pulse: float) -> void:
	for c in proposed:
		var p := project(Grid.cell_center(c))
		_dot(p, unit * 0.49, INK)
		_dot(p, unit * 0.35, HUES[2])
		_dot(p - Vector2.ONE * 0.8, unit * 0.15, Color.WHITE)
	var target := project(planned_target)
	var radius := maxf(18.0, unit * 1.35)
	_ring(target, radius, INK, 5.0)
	_ring(target, radius, HUES[2], 2.8)
	_ring(target, radius + 4.0 + 8.0 * pulse, Color(HUES[2], 0.85 - pulse * 0.5), 1.8)
	var pad := Vector2.ONE * (radius + 13.0)
	_brackets(Rect2(target - pad, pad * 2.0), HUES[2], 13.0, 2.8)
