class_name Grid
extends RefCounted
## Cell storage for the map. All arrays are flat, index = y * w + x.

const CELL := 32

enum { T_VOID, T_TISSUE, T_NUTRIENT, T_NECROTIC, T_WALL }
enum { V_NONE, V_VESSEL, V_ARTERY, V_VALVE }

const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var w := 0
var h := 0
var tissue := PackedByteArray()
## Remaining nutrient in a T_NUTRIENT cell (0 = depleted).
var nutrient := PackedFloat32Array()
## Tissue infection / creep, 0..1.
var infection := PackedFloat32Array()
var vessel := PackedByteArray()
var vessel_hp := PackedFloat32Array()
var valve_closed := PackedByteArray()
## Organ id occupying the cell, -1 = none.
var occupant := PackedInt32Array()
## Cells where external waves breach into the body (map edge entry points).
var breaches: Array[Vector2i] = []

var vessels_dirty := true
var tissue_dirty := true
var occupancy_dirty := true

func _init(width: int = 1, height: int = 1) -> void:
	w = width
	h = height
	var n := w * h
	tissue.resize(n)
	nutrient.resize(n)
	infection.resize(n)
	vessel.resize(n)
	vessel_hp.resize(n)
	valve_closed.resize(n)
	occupant.resize(n)
	occupant.fill(-1)

func idx(c: Vector2i) -> int:
	return c.y * w + c.x

func cell_of(i: int) -> Vector2i:
	return Vector2i(i % w, i / w)

func in_bounds(c: Vector2i) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < w and c.y < h

func get_tissue(c: Vector2i) -> int:
	return tissue[idx(c)] if in_bounds(c) else T_VOID

func get_vessel(c: Vector2i) -> int:
	return vessel[idx(c)] if in_bounds(c) else V_NONE

func get_occupant(c: Vector2i) -> int:
	return occupant[idx(c)] if in_bounds(c) else -1

func is_solid_ground(c: Vector2i) -> bool:
	var t := get_tissue(c)
	return t == T_TISSUE or t == T_NUTRIENT or t == T_NECROTIC

## Ground where organs/vessels may be built (ignores what is already there).
func is_buildable_ground(c: Vector2i) -> bool:
	var t := get_tissue(c)
	return t == T_TISSUE or t == T_NUTRIENT

## Free buildable cell: ground ok, no organ, no vessel.
func is_free(c: Vector2i) -> bool:
	if not is_buildable_ground(c):
		return false
	var i := idx(c)
	return occupant[i] == -1 and vessel[i] == V_NONE

## Vessel cell that carries blood (closed valves do not).
func conducts(c: Vector2i) -> bool:
	if not in_bounds(c):
		return false
	var i := idx(c)
	var v := vessel[i]
	if v == V_NONE:
		return false
	if v == V_VALVE and valve_closed[i] == 1:
		return false
	return true

## Ground walkable by enemies (organs/membranes block, enemies attack them).
func is_walkable(c: Vector2i) -> bool:
	return is_solid_ground(c) and get_occupant(c) == -1

static func cell_center(c: Vector2i) -> Vector2:
	return Vector2(c.x * CELL + CELL * 0.5, c.y * CELL + CELL * 0.5)

static func world_to_cell(p: Vector2) -> Vector2i:
	return Vector2i(floori(p.x / CELL), floori(p.y / CELL))
