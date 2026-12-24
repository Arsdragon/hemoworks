extends Node2D
## Cosmetic layer between the tissue shader and the level hazards. It reads the
## simulation's existing shortest paths and uses no simulation random numbers.
## One phase for all edges of a given depth keeps the red cells continuous at forks.

const RBC := preload("res://assets/sprites/atlas/rbc.png")
const NUTRIENT := preload("res://assets/sprites/atlas/nutrient.png")
const SUGAR := preload("res://assets/sprites/atlas/sugar.png")
const MOULD := preload("res://assets/sprites/atlas/mould.png")
const SPACING := 1.68
var _sim: Sim
var _deposits := PackedInt32Array()
var _branches := PackedInt32Array()   # pairs of conducting cell indices
var _ground_dirty := true
var _network_dirty := true
var _redraw_time := 0.0
var _sugar := false


func setup(model: Sim, is_diabetic: bool) -> void:
	_sim = model
	_sugar = is_diabetic
	show_behind_parent = true
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	model.tissue_changed.connect(_invalidate_tissue)
	model.vessels_changed.connect(_invalidate_paths)
	Game.settings_changed.connect(queue_redraw)


func _invalidate_tissue() -> void:
	_ground_dirty = true


func _invalidate_paths() -> void:
	_network_dirty = true


func _process(delta: float) -> void:
	if _sim == null or _sim.grid == null or _sim.network == null:
		return
	_redraw_time += delta
	if _redraw_time < 1.0 / 48.0 and not (_network_dirty or _ground_dirty):
		return
	_redraw_time = 0.0
	if _network_dirty:
		_rebuild_paths()
		_network_dirty = false
	if _ground_dirty:
		_rebuild_deposits()
		_ground_dirty = false
	queue_redraw()


func _rebuild_deposits() -> void:
	var g: Grid = _sim.grid
	_deposits.clear()
	# Sparse stable flecks remain legible when a whole area is colonised.
	for i in g.tissue.size():
		if (g.tissue[i] == Grid.T_NUTRIENT or g.infection[i] > 0.14) and (i * 31 + i / g.w * 7) % 4 == 0:
			_deposits.append(i)


func _rebuild_paths() -> void:
	var g: Grid = _sim.grid
	var net := _sim.network
	_branches.clear()
	if net.dist.size() != g.vessel.size():
		return
	for i in net.order:
		if g.vessel[i] == Grid.V_NONE or net.dist[i] < 1:
			continue
		var cell := g.cell_of(i)
		for offset in Grid.DIRS:
			var neighbor := cell + offset
			if not g.in_bounds(neighbor):
				continue
			var j := g.idx(neighbor)
			if net.dist[j] == net.dist[i] + 1 and net.linked(i, j) and g.vessel[j] != Grid.V_NONE:
				_branches.append(i)
				_branches.append(j)


func _draw() -> void:
	if _sim == null or _sim.grid == null:
		return
	var g: Grid = _sim.grid
	var net := _sim.network
	var bounds := get_canvas_transform().affine_inverse() * get_viewport_rect()
	bounds = bounds.grow(42.0)
	var reduced := UIMotion.reduced()
	_draw_deposits(g, bounds)
	if g.vessels_dirty or net == null or net.load.size() != g.vessel.size() or reduced:
		return
	var clock := _sim.beat_clock * 2.45
	var zoom := get_canvas_transform().get_scale().x
	if zoom < 0.42:
		return
	for e in range(0, _branches.size(), 2):
		var i: int = _branches[e]
		var j: int = _branches[e + 1]
		if net.load[j] <= 0.0 or g.valve_closed[i] != 0 or g.valve_closed[j] != 0:
			continue
		# Never obscure a gate, a stress alarm, or a clot that just appeared.
		if net.stress[i] > 0.90 or net.stress[j] > 0.90 or not net.linked(i, j):
			continue
		var f := fposmod(clock - float(net.dist[i]), SPACING)
		if f >= 1.0:
			continue
		var a := Grid.cell_center(g.cell_of(i))
		if not bounds.has_point(a):
			continue
		var b := Grid.cell_center(g.cell_of(j))
		var where := a.lerp(b, f)
		var opacity := clampf(zoom * 1.25, 0.52, 0.98)
		if g.vessel[i] == Grid.V_VALVE:
			opacity *= smoothstep(0.3, 0.55, f)
		if g.vessel[j] == Grid.V_VALVE:
			opacity *= 1.0 - smoothstep(0.45, 0.7, f)
		var scale_factor := 1.24 if g.vessel[i] == Grid.V_ARTERY else 1.0
		var extent := Vector2(10.3, 7.9) * scale_factor
		draw_set_transform(where, (b - a).angle() + 0.22 * sin(clock + i), Vector2.ONE)
		draw_texture_rect(RBC, Rect2(-extent * 0.5, extent), false, Color(Color.WHITE, opacity))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_deposits(g: Grid, bounds: Rect2) -> void:
	for i in _deposits:
		if g.occupant[i] >= 0 or g.vessel[i] != Grid.V_NONE:
			continue
		var pos := Grid.cell_center(g.cell_of(i))
		if not bounds.has_point(pos):
			continue
		var infected := g.infection[i] > 0.14
		var amount := g.infection[i] if infected else clampf(g.nutrient[i] / 300.0, 0.0, 1.0)
		if amount < 0.04:
			continue
		var tex := MOULD if infected else (SUGAR if _sugar else NUTRIENT)
		var diameter := 11.0 + float((i * 1171) % 11) + amount * 5.0
		var extent := Vector2.ONE * diameter
		pos += Vector2(sin(i * 7.8), cos(i * 1.3)) * 4.0
		draw_texture_rect(tex, Rect2(pos - extent * 0.5, extent), false, Color(Color.WHITE, 0.35 + 0.55 * amount))
