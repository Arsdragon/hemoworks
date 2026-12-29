extends Node2D
## A reef that actually follows the outside of this ward. The plant roots
## sit on the coast under the field. No input, physics or simulation RNG.
## Drawing is cached until the outline changes. Only the light moves.

const PLANTS := preload("res://assets/depth/polyps.webp")
# Source rectangles and the separate root positions from the sprite sheet.
const CROWNS := [
	Rect2(5, 3, 500, 449), Rect2(521, 3, 492, 449), Rect2(1032, 3, 501, 449),
	Rect2(8, 470, 488, 540), Rect2(526, 478, 480, 532), Rect2(1029, 478, 503, 532)
]
const ROOTS := [
	Vector2(239, 438), Vector2(748, 438), Vector2(1249, 438),
	Vector2(245, 987), Vector2(735, 973), Vector2(1253, 980)
]
const GARDENS := {
	"reef": [0, 0, 4, 5], "lagoon": [1, 1, 3, 5], "dunes": [2, 2, 0, 5],
	"ash": [3, 3, 2], "candy": [4, 4, 5], "artery": [5, 5, 0, 2],
	"rhythm": [0, 5, 5, 4], "pollen": [2, 2, 5, 1], "clot": [0, 0, 3],
	"bloom": [1, 1, 4], "mirror": [3, 3, 5, 4]
}
var _sprites: Array[Dictionary] = []
var _light := ShaderMaterial.new()


func setup() -> void:
	name = "Littoral"
	z_index = -1
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_light.shader = preload("res://shaders/reef_glint.gdshader")
	material = _light


func _exterior(g: Grid, outside: PackedByteArray, c: Vector2i) -> bool:
	return not g.in_bounds(c) or outside[g.idx(c)] != 0


func _clear(g: Grid, cell: Vector2i, used: Array[Vector2i]) -> bool:
	for breach in g.breaches:
		if cell.distance_squared_to(breach) < 30:
			return false
	for other in used:
		if cell.distance_squared_to(other) < 31:
			return false
	return true


func grow_fringe(g: Grid, outside: PackedByteArray, seed_value: int, region: String) -> void:
	_sprites.clear()
	var local := RandomNumberGenerator.new()
	local.seed = seed_value + 7013
	var used: Array[Vector2i] = []
	var species: Array = GARDENS[region]
	var coast: Array[Vector2i] = []
	for k in g.tissue.size():
		if g.tissue[k] == Grid.T_VOID:
			continue
		var cell := g.cell_of(k)
		for d: Vector2i in Grid.DIRS:
			if _exterior(g, outside, cell + d):
				coast.append(cell)
				break
	# Pick without replacement. Using Array.shuffle here would affect the
	# global RNG used by other parts of the scene.
	var target := clampi(roundi(coast.size() / 12.0), 5, 19)
	while not coast.is_empty() and used.size() < target:
		var choice := local.randi_range(0, coast.size() - 1)
		var cell: Vector2i = coast[choice]
		coast[choice] = coast.back()
		coast.pop_back()
		if not _clear(g, cell, used):
			continue
		# Average the exterior directions across the nearest two cells.
		var normal := Vector2.ZERO
		for i in range(-2, 3):
			for j in range(-2, 3):
				if _exterior(g, outside, cell + Vector2i(i, j)):
					normal += Vector2(i, j).normalized()
		if normal.length_squared() < 7.0:
			continue
		normal = normal.normalized()
		if not _exterior(g, outside, cell + Vector2i((normal * 3.0).round())):
			continue
		used.append(cell)
		var anchor := Grid.cell_center(cell)
		var height := local.randf_range(79.0, 155.0)
		var direction := normal.angle() + PI * 0.5
		var side := 1.0 if local.randf() > 0.5 else -1.0
		var count := local.randi_range(1, 3)
		for n in count:
			var size := height * (1.0 if n == 0 else local.randf_range(0.47, 0.78))
			var fan := local.randf_range(-0.15, 0.15) if n == 0 else side * local.randf_range(0.46, 0.88)
			var pos := anchor + normal.orthogonal() * (fan * -19.0)
			var kind: int = species[local.randi_range(0, species.size() - 1)]
			var alpha := local.randf_range(0.71, 0.89) if n == 0 else local.randf_range(0.68, 0.84)
			var sx := local.randf_range(0.74, 1.06) * side
			_sprites.append({"pos": pos, "rot": direction + fan, "size": Vector2(sx, 1.0) * (size / 442.0),
					"kind": kind, "tint": Color(0.97, 0.96, 1.0, alpha)})
			if n > 0:
				side = -side
	queue_redraw()


func illuminate(clock_sec: float, pulse: float) -> void:
	if visible:
		_light.set_shader_parameter("t", clock_sec)
		_light.set_shader_parameter("pulse", pulse)


func _draw() -> void:
	for sprite in _sprites:
		var k: int = sprite.kind
		var rect: Rect2 = CROWNS[k]
		var at: Vector2 = ROOTS[k]
		draw_set_transform(sprite.pos, sprite.rot, sprite.size)
		draw_texture_rect_region(PLANTS, Rect2(rect.position - at, rect.size), rect, sprite.tint)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
