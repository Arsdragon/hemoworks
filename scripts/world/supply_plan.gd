class_name SupplyPlan
extends RefCounted
## Snapshot for construction previews. VesselNetwork.rebuild writes the dirty
## bit, and compute writes into organs. Give both methods isolated data, even
## when the player has already changed a frozen grid since its last tick.

var grid: Grid
var heart: Organ
var organs: Array[Organ] = []
var by_id := {}
var network := VesselNetwork.new()
var heart_bpm: float
var condition
var _source: Sim

func _init(sim: Sim, additions: Array[Vector2i] = [], kind: String = "vessel") -> void:
	_source = sim
	condition = sim.condition
	heart_bpm = sim.heart_bpm
	var g := sim.grid
	grid = Grid.new(g.w, g.h)
	# Packed arrays are copy-on-write. Only the vessel array needs a private copy.
	grid.tissue = g.tissue
	grid.occupant = g.occupant
	grid.valve_closed = g.valve_closed
	grid.vessel = g.vessel.duplicate()
	for c in additions:
		grid.vessel[grid.idx(c)] = Grid.V_ARTERY if kind == "artery" else Grid.V_VESSEL
	for real: Organ in sim.organs:
		var o := Organ.new()
		o.setup(real.id, real.def_id, real.def, real.cell)
		o.enabled = real.enabled
		o.level = real.level
		o.infection = real.infection
		organs.append(o)
		by_id[o.id] = o
		if o.is_heart():
			heart = o
	network.rebuild(self)
	network.compute(self)
	for o in organs:
		var real: Organ = sim.organ_by_id[o.id]
		if o.is_heart():
			o.perfusion = 1.0
		elif o.enabled and o.connected and float(real.data.get("flush_t", 0)) <= 0.0:
			o.perfusion = network.global_perfusion * o.delivery * o.pressure

func mod(key: String) -> float:
	return _source.mod(key)

func heart_strength() -> float:
	return _source.heart_strength()

func _pass(i: int) -> bool:
	if grid.occupant[i] >= 0 or (condition != null and condition.blocks(i)):
		return false
	if grid.vessel[i] != Grid.V_NONE:
		return network.passes(i)
	return grid.tissue[i] in [Grid.T_TISSUE, Grid.T_NUTRIENT]

## 0-1 breadth-first search from free ports back to the live network. Existing
## conducting pipes cost zero. Each empty cell costs one. The first visit is
## optimal because the cost of entering a cell is independent of its predecessor.
## A closed valve or a clot can be bypassed, but never replaced by the planner.
func connect_to(id: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var o: Organ = by_id.get(id)
	if o == null or o.is_heart() or not o.enabled or o.connected or o.num("flow") <= 0.0 or heart == null:
		return result
	var parent := PackedInt32Array()
	parent.resize(grid.w * grid.h)
	parent.fill(-2)
	var now: Array[int] = []
	var later: Array[int] = []
	for c in o.border_cells():
		if not grid.in_bounds(c):
			continue
		var i := grid.idx(c)
		if _pass(i) and parent[i] == -2:
			parent[i] = -1
			if grid.vessel[i] != Grid.V_NONE:
				now.append(i)
			else:
				later.append(i)
	var head := 0
	while head < now.size() or not later.is_empty():
		if head >= now.size():
			now = later
			later = []
			head = 0
		var i := now[head]
		head += 1
		var at := grid.cell_of(i)
		var reached := network.dist[i] >= 0
		for d in Grid.DIRS:
			var c := at + d
			if not grid.in_bounds(c):
				continue
			var j := grid.idx(c)
			# at is a vessel or a free tile that will become one. An active
			# pass-through organ (or the heart) may supply it directly.
			if grid.occupant[j] == heart.id or network.dist[j] >= 0:
				reached = true
				break
			if parent[j] != -2 or not _pass(j):
				continue
			parent[j] = i
			if grid.vessel[j] == Grid.V_NONE:
				later.append(j)
			else:
				now.append(j)
		if reached:
			while i >= 0:
				if grid.vessel[i] == Grid.V_NONE:
					result.append(grid.cell_of(i))
				i = parent[i]
			return result
	return result

## Validate the whole quote before committing. Sim charges per cell, so
## reproduce that order when a mutation gives fractional construction costs.
static func validate(sim: Sim, path: Array[Vector2i], kind: String) -> String:
	if path.is_empty() or kind not in ["vessel", "artery"] or sim.ended:
		return "PLAN_NO_PATH"
	var room := sim.biomass
	var unit := sim.vessel_cost(kind)
	var seen := {}
	for cell in path:
		if seen.has(cell) or not sim.grid.is_free(cell):
			return "PLAN_CHANGED"
		if sim.condition != null and sim.condition.blocks(sim.grid.idx(cell)):
			return "PLAN_CHANGED"
		if room < unit:
			return "E_NO_BIOMASS"
		var why := sim.can_place_vessel(cell, kind)
		if why != "":
			return why
		seen[cell] = true
		room -= unit
	return ""
