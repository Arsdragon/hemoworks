class_name VesselNetwork
extends RefCounted
## Blood network solver.
##
## Model (cheap and readable, no fluid physics):
##  1. BFS from the heart over conducting vessel cells -> dist per cell (shortest-path DAG).
##  2. Every connected organ demands `flow`. Heart output = flow_out * bpm/80.
##     If demand > output, everybody gets the same share (global perfusion).
##  3. Each organ's demand enters at its closest ports and is walked back to the heart
##     along the DAG, split equally between parents -> `load` per vessel cell.
##  4. stress = load / capacity * sqrt(bpm/80). stress > 1 throttles everything downstream
##     (`delivery`) and damages the vessel until it ruptures.
##  5. Pressure falls with distance beyond the heart's free range (range grows with bpm).
##  Organs that are fed with blood (flow > 0, enabled, not the heart) pass it on: their cells
##  join the network, so a vessel leaving such an organ on another side is supplied through it.
##  Two different organs that merely touch do not share blood.

const UNREACHED := -1
const PUMP_OFFSET := 6   # a pump acts as if the heart were this many cells away

var dist := PackedInt32Array()
## Distance from the nearest working pump organ (role "pump"), -1 = none. Pumps re-pressurise
## the blood: an organ's effective distance is min(dist, pump_dist + pump offset).
var pump_dist := PackedInt32Array()
var load := PackedFloat32Array()
var capacity := PackedFloat32Array()
var stress := PackedFloat32Array()
var delivery := PackedFloat32Array()
## Reached cells in BFS order (ascending dist).
var order := PackedInt32Array()
var max_dist := 0
## organ id -> PackedInt32Array of adjacent conducting cell indices
var ports := {}
## Per cell: 0 = no blood, 1 = conducting vessel, 2 = cell of a pass-through organ.
var cond := PackedByteArray()
## Per cell: id of the pass-through organ covering it, -1 = none.
var organ_pass := PackedInt32Array()

var heart_output := 0.0
var total_demand := 0.0
var global_perfusion := 1.0
var bpm_factor := 1.0
var max_stress := 0.0

func rebuild(sim) -> void:
	var g: Grid = sim.grid
	var n := g.w * g.h
	dist.resize(n)
	dist.fill(UNREACHED)
	load.resize(n)
	capacity.resize(n)
	stress.resize(n)
	delivery.resize(n)
	capacity.fill(0.0)
	for i in n:
		var v := g.vessel[i]
		if v != Grid.V_NONE:
			capacity[i] = Defs.num(Defs.vessel(vessel_key(v)), "capacity", 8.0) * sim.mod("vessel_capacity")
			if sim.condition != null:
				capacity[i] *= sim.condition.capacity_mult(i)
	_mark_cells(sim)
	order = PackedInt32Array()
	var queue := PackedInt32Array()
	if sim.heart != null:
		for c in sim.heart.border_cells():
			if g.conducts(c):
				var i := g.idx(c)
				if dist[i] == UNREACHED:
					dist[i] = 1
					queue.append(i)
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		order.append(i)
		var c := g.cell_of(i)
		for d in Grid.DIRS:
			var nc := c + d
			if g.in_bounds(nc):
				var ni := g.idx(nc)
				if dist[ni] == UNREACHED and linked(i, ni):
					dist[ni] = dist[i] + 1
					queue.append(ni)
	max_dist = dist[order[order.size() - 1]] if order.size() > 0 else 0
	_pump_bfs(sim)
	ports.clear()
	for o in sim.organs:
		var arr := PackedInt32Array()
		for c in o.border_cells():
			if g.conducts(c):
				arr.append(g.idx(c))
		ports[o.id] = arr
	g.vessels_dirty = false

func _mark_cells(sim) -> void:
	var g: Grid = sim.grid
	var n := g.w * g.h
	cond.resize(n)
	cond.fill(0)
	organ_pass.resize(n)
	organ_pass.fill(-1)
	var cond_sys = sim.condition
	for i in n:
		if g.vessel[i] != Grid.V_NONE and not (g.vessel[i] == Grid.V_VALVE and g.valve_closed[i] == 1):
			cond[i] = 1
			if cond_sys != null and cond_sys.blocks(i):
				cond[i] = 0   # a clot plugs the vessel
	for o in sim.organs:
		if o.is_heart() or not o.enabled or o.num("flow") <= 0.0:
			continue
		for c in o.cells():
			if g.in_bounds(c):
				var i := g.idx(c)
				cond[i] = 2
				organ_pass[i] = o.id

## Can blood move between neighbouring cells a and b?
func linked(a: int, b: int) -> bool:
	var ca := cond[a]
	var cb := cond[b]
	if ca == 0 or cb == 0:
		return false
	if ca == 2 and cb == 2:
		return organ_pass[a] == organ_pass[b]
	return true

## Does blood flow in cell i at all (vessel or pass-through organ)?
func passes(i: int) -> bool:
	return i >= 0 and i < cond.size() and cond[i] != 0

## Multi-source BFS from the ports of connected pumps (enabled ones) over conducting cells.
func _pump_bfs(sim) -> void:
	var g: Grid = sim.grid
	pump_dist.resize(g.w * g.h)
	pump_dist.fill(UNREACHED)
	var q := PackedInt32Array()
	for o in sim.organs:
		if not o.has_role("pump") or not o.enabled:
			continue
		for c in o.border_cells():
			if g.conducts(c):
				var i := g.idx(c)
				if dist[i] != UNREACHED and pump_dist[i] == UNREACHED:
					pump_dist[i] = 1
					q.append(i)
	var head := 0
	while head < q.size():
		var i := q[head]
		head += 1
		var c := g.cell_of(i)
		for d in Grid.DIRS:
			var nc := c + d
			if g.in_bounds(nc):
				var ni := g.idx(nc)
				if pump_dist[ni] == UNREACHED and linked(i, ni):
					pump_dist[ni] = pump_dist[i] + 1
					q.append(ni)

## Effective pressure distance of a port cell (heart distance, shortened by pumps).
func effective_dist(i: int, pump_offset: int) -> int:
	var d := dist[i]
	if d == UNREACHED:
		return UNREACHED
	if pump_dist.size() > i and pump_dist[i] != UNREACHED:
		d = mini(d, pump_dist[i] + pump_offset)
	return d

static func vessel_key(v: int) -> String:
	match v:
		Grid.V_ARTERY:
			return "artery"
		Grid.V_VALVE:
			return "valve"
	return "vessel"

## Pressure factor for a given network distance.
func pressure_at(d: int, heart, range_mult: float = 1.0) -> float:
	if d < 0:
		return 0.0
	var free_range := Defs.num(heart.def, "range", 16.0) * bpm_factor * bpm_factor * range_mult
	var falloff := Defs.num(heart.def, "falloff", 45.0)
	return clampf(1.0 - maxf(0.0, d - free_range) / falloff, 0.2, 1.0)

func compute(sim) -> void:
	var g: Grid = sim.grid
	var heart = sim.heart
	if heart == null:
		return
	bpm_factor = sqrt(sim.heart_bpm / 80.0)
	heart_output = Defs.num(heart.def, "flow_out", 40.0) * (sim.heart_bpm / 80.0) * sim.heart_strength() * sim.mod("heart_output")
	if sim.condition != null:
		heart_output *= sim.condition.heart_factor()
	# 1. connection + demand
	total_demand = 0.0
	for o in sim.organs:
		if o.is_heart():
			o.connected = true
			o.dist = 0
			o.pressure = 1.0
			o.delivery = 1.0
			continue
		var p: PackedInt32Array = ports.get(o.id, PackedInt32Array())
		var best := 1 << 30
		for i in p:
			if dist[i] != UNREACHED and dist[i] < best:
				best = dist[i]
		o.connected = best < (1 << 30)
		o.dist = best if o.connected else -1
		if o.connected and o.enabled:
			total_demand += o.num("flow")
	global_perfusion = 1.0 if total_demand <= 0.001 else minf(1.0, heart_output / total_demand)
	# 2. inject demand at the closest ports
	load.fill(0.0)
	for o in sim.organs:
		if o.is_heart() or not o.connected or not o.enabled:
			continue
		var amount: float = o.num("flow") * global_perfusion
		if amount <= 0.0:
			continue
		var p: PackedInt32Array = ports[o.id]
		var cnt := 0
		for i in p:
			if dist[i] == o.dist:
				cnt += 1
		var share: float = amount / cnt
		for i in p:
			if dist[i] == o.dist:
				load[i] += share
	# 3. walk loads back to the heart (descending dist)
	for k in range(order.size() - 1, -1, -1):
		var i := order[k]
		var d := dist[i]
		if d <= 1 or load[i] <= 0.0:
			continue
		var c := g.cell_of(i)
		var parents := 0
		for dd in Grid.DIRS:
			var nc := c + dd
			if g.in_bounds(nc):
				var ni := g.idx(nc)
				if dist[ni] == d - 1 and linked(i, ni):
					parents += 1
		if parents == 0:
			continue
		var part := load[i] / parents
		for dd in Grid.DIRS:
			var nc := c + dd
			if g.in_bounds(nc):
				var ni := g.idx(nc)
				if dist[ni] == d - 1 and linked(i, ni):
					load[ni] += part
	# 4. stress + delivery (ascending dist). Unreached cells (a closed valve, a cut-off branch)
	# carry no blood: clear them first so they do not keep the stress of an older network.
	stress.fill(0.0)
	delivery.fill(0.0)
	max_stress = 0.0
	for k in order.size():
		var i := order[k]
		var s := 0.0
		if capacity[i] > 0.0:
			s = load[i] / capacity[i] * bpm_factor
		stress[i] = s
		max_stress = maxf(max_stress, s)
		var own := 1.0 if s <= 1.0 else 1.0 / s
		var d := dist[i]
		if d <= 1:
			delivery[i] = own
			continue
		var c := g.cell_of(i)
		var sum := 0.0
		var cnt := 0
		for dd in Grid.DIRS:
			var nc := c + dd
			if g.in_bounds(nc):
				var ni := g.idx(nc)
				if dist[ni] == d - 1 and linked(i, ni):
					sum += delivery[ni]
					cnt += 1
		delivery[i] = own * (sum / cnt if cnt > 0 else 1.0)
	# 5. per-organ factors
	for o in sim.organs:
		if o.is_heart():
			continue
		if not o.connected:
			o.pressure = 0.0
			o.delivery = 0.0
			continue
		var best_del := 0.0
		for i in ports[o.id]:
			if dist[i] != UNREACHED:
				best_del = maxf(best_del, delivery[i])
		o.delivery = best_del
		var eff_d: int = o.dist
		for i in ports[o.id]:
			if dist[i] != UNREACHED:
				eff_d = mini(eff_d, effective_dist(i, PUMP_OFFSET))
		o.pressure = pressure_at(eff_d, heart, sim.mod("heart_range"))

## Cells downstream of `i` (dist + 1), used by blood-borne pathogens.
func downstream(g: Grid, i: int) -> Array[int]:
	var out: Array[int] = []
	var d := dist[i]
	var c := g.cell_of(i)
	for dd in Grid.DIRS:
		var nc := c + dd
		if g.in_bounds(nc):
			var ni := g.idx(nc)
			if linked(i, ni) and (d == UNREACHED or dist[ni] == d + 1):
				out.append(ni)
	return out
