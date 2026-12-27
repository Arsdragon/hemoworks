class_name TacticalScan
extends RefCounted
## A read-only view of the same cells and queues the player can see on the field.
## The radar refreshes the small lists only. Sorting and build probes run on demand.

enum Lens { DANGER, FLOW, FOOD }
const LENSES := ["SCAN_DANGER", "SCAN_FLOW", "SCAN_FOOD"]
const TISSUES := ["T_VOID", "T_TISSUE", "T_NUTRIENT", "T_NECROTIC", "T_WALL"]
const HUES := [Color("#ff819c"), Color("#57f8e0"), Color("#ffcd6b")]
const LILAC := Color("#e1adff")
const DIM := Color("#a8c4da")
const NO_FLOW := Color("#bec7ea")

var sim: Sim
var grid: Grid
var extent: Vector2
var texture: ImageTexture
var vessels := PackedInt32Array()
var deposits := PackedInt32Array()
var hostiles: Array = []
var active: Dictionary = {}
var inland: Array[Dictionary] = []
var points: Array[Dictionary] = []
var disconnected := 0
var overload := 0
## Closed valve index -> enabled organs that opening just this valve would reconnect.
var gate_links := {}
var covered := 0
var supply := 0.0
var bed_size: Vector2i
var forecast: SupplyPlan
var _terrain_dirty := true
var _pipes_dirty := true

func _init(source: Sim) -> void:
	sim = source
	grid = sim.grid
	extent = Vector2(grid.w, grid.h) * Grid.CELL
	var dims: Array = Defs.organ("gut").get("size", [2, 2])
	bed_size = Vector2i(int(dims[0]), int(dims[1]))
	sim.vessels_changed.connect(_pipes_changed)
	sim.tissue_changed.connect(_terrain_changed)

func _pipes_changed() -> void:
	_pipes_dirty = true

func _terrain_changed() -> void:
	_terrain_dirty = true

func net() -> VesselNetwork:
	return forecast.network if forecast != null else sim.network

func network_ready() -> bool:
	return forecast != null or (not grid.vessels_dirty and sim.network.dist.size() == grid.w * grid.h)

func refresh(detail: bool = false) -> void:
	# While paused, a valve, a removed organ or a new vessel may have
	# invalidated the live solver. Preview without touching its dirty flags.
	gate_links.clear()
	forecast = SupplyPlan.new(sim) if detail and grid.vessels_dirty else null
	# Masks pack solid ground, food, infection and cartilage into one texel per cell.
	if detail or _terrain_dirty:
		deposits.clear()
		var mask := PackedByteArray()
		mask.resize(4 * grid.w * grid.h)
		for i in grid.tissue.size():
			var t: int = grid.tissue[i]
			if t == Grid.T_VOID:
				continue
			mask[4 * i] = 255
			if t == Grid.T_NUTRIENT and grid.nutrient[i] > 0.0:
				mask[4 * i + 1] = 255
				deposits.append(i)
			mask[4 * i + 2] = 255 if t == Grid.T_NECROTIC else int(grid.infection[i] * 255.0)
			mask[4 * i + 3] = 255 if t == Grid.T_WALL else 0
		var image := Image.create_from_data(grid.w, grid.h, false, Image.FORMAT_RGBA8, mask)
		if texture == null:
			texture = ImageTexture.create_from_image(image)
		else:
			texture.update(image)
		_terrain_dirty = false
	if detail or _pipes_dirty or grid.vessels_dirty:
		vessels.clear()
		for i in grid.vessel.size():
			if grid.vessel[i] != Grid.V_NONE:
				vessels.append(i)
		_pipes_dirty = false
	hostiles.clear()
	var enemies = sim.systems.get("enemies")
	if enemies != null:
		for e in enemies.enemies:
			if e.alive:
				hostiles.append(e)
	active.clear()
	inland.clear()
	var waves = sim.systems.get("waves")
	if waves == null:
		return
	# Use only active spawn warnings. Unassigned spawns can use any open wound.
	var state: Dictionary = waves.to_save()
	for group: Dictionary in state.get("pending", []):
		if int(group.left) <= 0:
			continue
		if group.spawn == "inland":
			if float(group.warn_t) > 0.0:
				inland.append({"pos": Vector2(group.warn_x, group.warn_y), "time": ceilf(group.warn_t)})
		elif int(group.breach) >= 0 and int(group.breach) < grid.breaches.size():
			active[int(group.breach)] = true
		else:
			for i in grid.breaches.size():
				active[i] = true

func heart_pos() -> Vector2:
	return sim.heart.center() if sim.heart != null else extent * 0.5

func _item(pos: Vector2, icon: String, title: String, detail: String, hue: Color, rank: float) -> void:
	points.append({"pos": pos, "icon": icon, "title": title, "detail": detail,
			"hue": hue, "rank": rank})

func assess(lens: int) -> void:
	points.clear()
	match lens:
		Lens.DANGER:
			_find_threats()
		Lens.FLOW:
			_trace_flow()
		Lens.FOOD:
			_find_beds()
	points.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.rank) > float(b.rank))
	# Neighbouring attackers or multiple cells of one pipe make a single camera target.
	var keep: Array[Dictionary] = []
	for point in points:
		var near := false
		var gap := 6.0 if lens == Lens.FOOD else 3.0
		for prev in keep:
			if (point.pos as Vector2).distance_to(prev.pos) < gap * Grid.CELL:
				near = true
				break
		if not near:
			keep.append(point)
			if keep.size() == 4:
				break
	points = keep

func _find_threats() -> void:
	var state = sim.condition
	if state != null:
		var rebel: Organ = sim.organ_by_id.get(state.rogue_id)
		if rebel != null:
			_item(rebel.center(), rebel.def_id, Loc.field(rebel.def, "name"), Loc.t("SCAN_ROGUE"), HUES[0], 13)
		if state.is_stuttering():
			_item(heart_pos(), "heart", Loc.t("SCAN_SPASM"), state.status_line(), HUES[0], 10)
	for warn in inland:
		_item(warn.pos, "spore_sac", Loc.t("SCAN_SPROUT"), Loc.t("SCAN_SECONDS", [int(warn.time)]),
				HUES[0], 12)
	for e in hostiles:
		var distance: float = (e.pos as Vector2).distance_to(heart_pos()) / Grid.CELL
		var boss: bool = str(e.behaviour) == "boss"
		_item(e.pos, str(e.def_id), Loc.field(e.def, "name"), Loc.t("SCAN_DISTANCE", [roundi(distance)]),
				HUES[0], (11.0 if boss else 8.0) - distance / 100.0)
	for o: Organ in sim.organs:
		if o.infection > 0.0:
			_item(o.center(), o.def_id, Loc.field(o.def, "name"), Loc.t("SCAN_INFECTION", [ceili(o.infection * 100)]),
					LILAC, 5.0 + o.infection)
	for i in grid.breaches.size():
		var p := Grid.cell_center(grid.breaches[i])
		var hot := active.has(i)
		_item(p, "breach", Loc.t("SCAN_BREACH", [i + 1]), Loc.t("SCAN_ACTIVE" if hot else "SCAN_RIM"),
				HUES[0] if hot else LILAC, (4.0 if hot else 2.0) - i * 0.01)

func _trace_flow() -> void:
	disconnected = 0
	overload = 0
	if not network_ready():
		return
	var network := net()
	var list: Array = forecast.organs if forecast != null else sim.organs
	for o: Organ in list:
		if o.is_heart() or not o.enabled or o.num("flow") <= 0.0:
			continue
		var ratio := clampf(o.perfusion, 0.0, 1.0)
		if not o.connected:
			disconnected += 1
		_item(o.center(), o.def_id, Loc.field(o.def, "name"),
				Loc.t("SCAN_PERFUSION", [roundi(100.0 * ratio)]) if o.connected else Loc.t("S_NO_CONNECTION"),
				HUES[1] if ratio >= 0.99 else HUES[2] if o.connected else HUES[0],
				(2.0 - ratio) if o.connected else 9.0)
	if disconnected > 0 and grid.valve_closed.has(1) and gate_links.is_empty():
		_find_gates(network)
	for i in vessels:
		if network.stress[i] > 1.0:
			overload += 1
		var kind := VesselNetwork.vessel_key(grid.vessel[i])
		var point := Grid.cell_center(grid.cell_of(i))
		var title := Loc.field(Defs.vessel(kind), "name")
		if sim.condition != null and sim.condition.blocks(i):
			_item(point, "clot", Loc.t("SCAN_CLOT"),
					Loc.t("SCAN_CLEAR", [ceili(sim.condition.clots[i])]), HUES[0], 12)
		elif grid.valve_closed[i] == 1:
			var count := int(gate_links.get(i, 0))
			_item(point, "valve_shut", title, _gate_label(i), HUES[2],
					10.0 + count / float(list.size()) if count > 0 else 4.0)
		elif sim.condition != null and sim.condition.plaque.has(i):
			_item(point, "plaque", Loc.t("SCAN_NARROW"), Loc.t("SCAN_CAPACITY",
					[roundi(sim.condition.capacity_mult(i) * 100.0)]), HUES[2], 5)
		elif network.dist[i] < 0:
			_item(point, kind, title, Loc.t("S_NO_CONNECTION"), NO_FLOW, 3)
		elif network.stress[i] > 0.0:
			var stress: float = network.stress[i]
			var high := stress > 1.0
			_item(point, kind, title, Loc.t("SCAN_LOAD", [roundi(100 * stress)]),
					HUES[0] if high else HUES[2] if stress >= 0.8 else HUES[1],
					(6.0 if high else 0.5) + stress)

func _gate_label(i: int) -> String:
	if gate_links.has(i):
		return Loc.t("SCAN_RECONNECT", [gate_links[i]])
	return Loc.t("SCAN_CLOSED")

## Flood each isolated piece once. A valve is useful only if it borders both
## the live network and a piece with organs. Count each piece at most once
## per valve, even when a loop touches the same valve on multiple sides.
func _find_gates(network: VesselNetwork) -> void:
	if sim.heart == null:
		return
	var pieces := {}
	var counts: Array[int] = []
	for gate in vessels:
		if grid.valve_closed[gate] != 1 or (sim.condition != null and sim.condition.blocks(gate)):
			continue
		var live := false
		var nearby := {}
		for dir in Grid.DIRS:
			var p := grid.cell_of(gate) + dir
			if not grid.in_bounds(p):
				continue
			var i := grid.idx(p)
			if grid.occupant[i] == sim.heart.id or (network.dist[i] >= 0 and network.passes(i)):
				live = true
			elif network.passes(i):
				if not pieces.has(i):
					counts.append(_isolated_piece(network, i, pieces, counts.size()))
				nearby[pieces[i]] = true
		if live:
			var count := 0
			for group: int in nearby:
				count += counts[group]
			if count > 0:
				gate_links[gate] = count

func _isolated_piece(network: VesselNetwork, start: int, pieces: Dictionary, group: int) -> int:
	var queue: Array[int] = [start]
	pieces[start] = group
	var organs := {}
	var head := 0
	while head < queue.size():
		var i := queue[head]
		head += 1
		if network.organ_pass[i] >= 0:
			organs[network.organ_pass[i]] = true
		var cell := grid.cell_of(i)
		for dir in Grid.DIRS:
			var p := cell + dir
			if not grid.in_bounds(p):
				continue
			var j := grid.idx(p)
			if network.dist[j] < 0 and not pieces.has(j) and network.linked(i, j):
				pieces[j] = group
				queue.append(j)
	return organs.size()

func _find_beds() -> void:
	supply = 0.0
	covered = 0
	var candidates := {}
	for i in deposits:
		supply += grid.nutrient[i]
		var cell := grid.cell_of(i)
		var organ := sim.organ_at(cell)
		if organ != null and organ.has_role("harvester"):
			covered += 1
		if organ != null or grid.vessel[i] != Grid.V_NONE:
			continue
		for y in bed_size.y:
			for x in bed_size.x:
				var corner := cell - Vector2i(x, y)
				candidates[corner] = float(candidates.get(corner, 0.0)) + grid.nutrient[i]
	for corner: Vector2i in candidates:
		var reason := sim.can_place_organ("gut", corner)
		if reason != "" and reason != "E_NO_BIOMASS":
			continue
		var pos := (Vector2(corner) + Vector2(bed_size) * 0.5) * Grid.CELL
		var amount: float = candidates[corner]
		_item(pos, "nutrient", Loc.t("SCAN_SITE", [corner.x + 1, corner.y + 1]), Loc.t("SCAN_STOCK", [ceili(amount)]),
				HUES[2], amount)

## Highlight one actual supply route. Follow decreasing BFS distances, including
## cells inside pass-through organs. Never run the solver or edit the simulation.
func route(pos: Vector2, plan: SupplyPlan = null) -> PackedVector2Array:
	var line := PackedVector2Array()
	var c := Grid.world_to_cell(pos)
	if not network_ready() or not grid.in_bounds(c):
		return line
	var net := plan.network if plan != null else self.net()
	var i := grid.idx(c)
	var o := sim.organ_at(c)
	if o != null:
		var best := 2147483647
		for port: int in net.ports.get(o.id, []):
			if net.dist[port] > 0 and net.dist[port] < best:
				best = net.dist[port]
				i = port
		if best == 2147483647 or o.is_heart() or not o.enabled or o.num("flow") <= 0.0:
			return line
		line.append(o.center())
	while net.dist[i] > 0:
		c = grid.cell_of(i)
		line.append(Grid.cell_center(c))
		if net.dist[i] == 1:
			line.append(heart_pos())
			break
		var next := -1
		for d in Grid.DIRS:
			if not grid.in_bounds(c + d):
				continue
			var j := grid.idx(c + d)
			if net.dist[j] == net.dist[i] - 1 and net.linked(i, j):
				next = j
				break
		if next < 0:
			break
		i = next
	return line

func describe(pos: Vector2) -> String:
	var cell := Grid.world_to_cell(pos)
	if not grid.in_bounds(cell):
		return ""
	for e in hostiles:
		if (e.pos as Vector2).distance_to(pos) < maxf(21.0, e.radius):
			return Loc.field(e.def, "name") + "   ·   " + Loc.t("SCAN_HP", [ceili(e.hp), ceili(e.max_hp)])
	var wound := grid.breaches.find(cell)
	if wound >= 0:
		return Loc.t("SCAN_BREACH", [wound + 1]) + "   ·   " + Loc.t("SCAN_ACTIVE" if active.has(wound) else "SCAN_RIM")
	var state = sim.condition
	if state != null:
		var index := grid.idx(cell)
		if state.blocks(index):
			return Loc.t("SCAN_CLOT") + "   ·   " + Loc.t("SCAN_CLEAR", [ceili(state.clots[index])])
		if state.plaque.has(index):
			return Loc.t("SCAN_NARROW") + "   ·   " + Loc.t("SCAN_CAPACITY", [roundi(state.capacity_mult(index) * 100.0)])
	var o := sim.organ_at(cell)
	if o != null:
		return Loc.field(o.def, "name") + "   ·   " + Loc.t("SCAN_HP", [ceili(o.hp), roundi(o.max_hp)])
	var i := grid.idx(cell)
	if grid.vessel[i] != Grid.V_NONE:
		var key := VesselNetwork.vessel_key(grid.vessel[i])
		var title := Loc.field(Defs.vessel(key), "name")
		if grid.valve_closed[i] == 1:
			return title + "   ·   " + _gate_label(i)
		if network_ready():
			if net().dist[i] < 0:
				return title + "   ·   " + Loc.t("S_NO_CONNECTION")
			return title + "   ·   " + Loc.t("SCAN_LOAD", [roundi(100 * net().stress[i])])
		return title
	if state != null:
		for zone: Dictionary in state.soot:
			if pos.distance_to(zone.c) <= float(zone.r):
				return Loc.t("SCAN_SOOT")
		for zone: Dictionary in state.mucus:
			if pos.distance_to(zone.c) <= float(zone.r):
				return Loc.t("SCAN_MUCUS")
		for zone: Dictionary in state.clouds:
			if pos.distance_to(zone.c) <= float(zone.r):
				return Loc.t("SCAN_POLLEN")
	if grid.tissue[i] == Grid.T_NUTRIENT:
		return Loc.t("SCAN_STOCK", [ceili(grid.nutrient[i])])
	var label := Loc.t(TISSUES[grid.tissue[i]])
	if grid.infection[i] > 0.0:
		label += "   ·   " + Loc.t("SCAN_INFECTION", [ceili(grid.infection[i] * 100.0)])
	return label
