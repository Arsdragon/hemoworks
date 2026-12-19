class_name BloodInfection
extends RefCounted
## Blood-borne pathogens: "your logistics is the enemy's highway".
## Pathogens ride the network downstream (away from the heart), enter organs they pass,
## infected organs become breeding grounds. Lymph nodes filter, closed valves block,
## dead ends dump the pathogen into tissue as creep.
## Organs get clean again in three ways: a slow base decay, curers (lymph node, spleen: organ_cure
## and cure_radius in data/organs.json) whose radius reaches them, and the player's flush
## (Sim.flush_organ: o.data["flush_t"] > 0). A bred pathogen never re-enters the organ it came from,
## and switched-off or flushing organs take no germs. Balance numbers: data/infection.json.

const BASE_SPEED := 3.0      # fallback for "base_speed": cells per second at 80 bpm
const MAX_PATHOGENS := 500   # fallback for "max_pathogens"

var sim
## Each pathogen: {"c": cell index, "n": next cell index, "t": 0..1 progress, "age": seconds,
## "src": id of the organ that bred it, -1 for none (it never enters that organ)}
var pathogens: Array = []
## Lymph filtering: organ id -> PackedInt32Array of filtered cell indices
var _lymph_cells := {}
var _lymph_budget := {}
## Organ cure: organ id -> Array of curer ids (organs with organ_cure) whose cure_radius reaches it
var _curers := {}
var _filter_dirty := true

func _init(s) -> void:
	sim = s

func mark_dirty() -> void:
	_filter_dirty = true

## Puts `count` pathogens on a vessel cell. `src` = id of the organ that bred them (they skip it).
func inject(cell: Vector2i, count: int = 1, src: int = -1) -> void:
	var g: Grid = sim.grid
	if not g.conducts(cell):
		return
	var i := g.idx(cell)
	var cap: int = int(Defs.infection_num("max_pathogens", MAX_PATHOGENS))
	for k in count:
		if pathogens.size() >= cap:
			return
		pathogens.append({"c": i, "n": i, "t": 1.0, "age": 0.0, "src": src})

func count() -> int:
	return pathogens.size()

## Pixel position of a pathogen (for rendering).
func position_of(p: Dictionary) -> Vector2:
	var g: Grid = sim.grid
	var a := Grid.cell_center(g.cell_of(p["c"]))
	var b := Grid.cell_center(g.cell_of(p["n"]))
	return a.lerp(b, clampf(p["t"], 0.0, 1.0))

## True when the curer's cure ring (cure_radius cells around its centre, the ring the player sees)
## reaches visibly into the organ's body: a quarter cell inside its footprint.
static func cure_reaches(curer, o) -> bool:
	if curer == null or o == null or curer == o:
		return false
	var r: float = curer.num("cure_radius", 0.0) * Grid.CELL
	if r <= 0.0 or curer.num("organ_cure", 0.0) <= 0.0:
		return false
	var c: Vector2 = curer.center()
	var body: Rect2 = o.rect().grow(-Grid.CELL * 0.25)
	var nearest := Vector2(clampf(c.x, body.position.x, body.end.x), clampf(c.y, body.position.y, body.end.y))
	return nearest.distance_to(c) <= r

## The curers (lymph nodes, the spleen) whose cure radius reaches this organ, fed or not.
func curers_of(o) -> Array:
	var out: Array = []
	if o == null:
		return out
	if _filter_dirty:
		_rebuild_filters()
	for cid in _curers.get(o.id, []):
		var c = sim.organ_by_id.get(cid)
		if c != null:
			out.append(c)
	return out

## Infection the curers around this organ remove per second (0..1 units); only working curers count.
func lymph_cure_rate(o) -> float:
	var rate := 0.0
	for c in curers_of(o):
		if c.efficiency > 0.1:
			rate += c.num("organ_cure", 0.0) * c.efficiency
	return rate * sim.mod("lymph_rate")

## Can this organ catch germs from the blood right now? Lymph nodes and walls never do; a switched-off
## organ gets no blood and a flushing one is being washed out, so neither takes any in.
static func can_catch(o) -> bool:
	if o == null or o.has_role("lymph") or o.has_role("wall") or not o.enabled:
		return false
	return float(o.data.get("flush_t", 0.0)) <= 0.0

func _rebuild_filters() -> void:
	_filter_dirty = false
	_lymph_cells.clear()
	_curers.clear()
	var g: Grid = sim.grid
	for o in sim.organs:
		if o.num("cure_radius", 0.0) > 0.0 and o.num("organ_cure", 0.0) > 0.0:
			for other in sim.organs:
				if cure_reaches(o, other):
					if not _curers.has(other.id):
						_curers[other.id] = []
					_curers[other.id].append(o.id)
		if not o.has_role("lymph") and not o.has_role("spleen"):
			continue
		var r := int(o.num("filter_radius", 3))
		var arr := PackedInt32Array()
		for y in range(o.cell.y - r, o.cell.y + o.size.y + r):
			for x in range(o.cell.x - r, o.cell.x + o.size.x + r):
				var c := Vector2i(x, y)
				if g.in_bounds(c) and g.vessel[g.idx(c)] != Grid.V_NONE:
					arr.append(g.idx(c))
		_lymph_cells[o.id] = arr

func update(dt: float) -> void:
	var g: Grid = sim.grid
	var net: VesselNetwork = sim.network
	if _filter_dirty:
		_rebuild_filters()
	var enter_chance: float = Defs.infection_num("enter_chance", 0.55)
	var organ_dose: float = Defs.infection_num("organ_dose", 0.2)
	var heart_dose: float = Defs.infection_num("heart_dose", 0.06)
	var pass_mult: float = Defs.infection_num("pass_mult", 0.5)
	var decay: float = Defs.infection_num("decay", 0.015)
	var damage_per_s: float = Defs.infection_num("damage_per_s", 5.0)
	var breed_at: float = Defs.infection_num("breed_threshold", 0.5)
	var breed_every: float = Defs.infection_num("breed_interval", 4.0)
	var budget_cap: float = Defs.infection_num("lymph_budget_cap", 4.0)
	var flush_cure: float = Defs.flush_num("cure_rate", 0.2)
	var speed: float = Defs.infection_num("base_speed", BASE_SPEED) * sim.heart_bpm / 80.0 * sim.mod("pathogen_speed")
	# --- lymph kill budget ---
	var filter_of := {}  # cell index -> lymph organ
	for o in sim.organs:
		if (not o.has_role("lymph") and not o.has_role("spleen")) or not _lymph_cells.has(o.id):
			continue
		_lymph_budget[o.id] = minf(budget_cap, float(_lymph_budget.get(o.id, 0.0)) + o.num("kill_rate", 3.0) * o.efficiency * dt * sim.mod("lymph_rate"))
		for i in _lymph_cells[o.id]:
			filter_of[i] = o
	# --- move ---
	var keep: Array = []
	for p in pathogens:
		p["age"] += dt
		if not net.passes(p["n"]):
			# vessel / organ under it vanished (rupture, removal, valve closed) -> spill into tissue
			_spill(p["c"])
			continue
		var lymph = filter_of.get(p["n"])
		if lymph != null and _lymph_budget.get(lymph.id, 0.0) >= 1.0:
			_lymph_budget[lymph.id] -= 1.0
			sim.pathogen_killed.emit(position_of(p))
			sim.stats["pathogens_caught"] += 1
			continue
		var mult := 1.3 if g.vessel[p["n"]] == Grid.V_ARTERY else 1.0
		p["t"] += dt * speed * mult
		if p["t"] < 1.0:
			keep.append(p)
			continue
		p["c"] = p["n"]
		p["t"] = 0.0
		var ci: int = p["c"]
		var src: int = int(p.get("src", -1))
		# riding through a pass-through organ: it may take hold right there
		var inside: int = net.organ_pass[ci] if ci < net.organ_pass.size() else -1
		if inside >= 0:
			var host = sim.organ_by_id.get(inside)
			if host != null and host.id != src and can_catch(host) and sim.rng.randf() < enter_chance * pass_mult:
				host.infection = minf(1.0, host.infection + (heart_dose if host.is_heart() else organ_dose))
				sim.organ_infected.emit(host)
				continue
		# try to enter an organ the vessel touches (never the one that bred this pathogen: if that is
		# the only neighbour, the pathogen just rides on downstream)
		var cand_organs: Array = []
		var cc := g.cell_of(ci)
		for d in Grid.DIRS:
			var oid := g.get_occupant(cc + d)
			if oid >= 0 and oid != src:
				var o = sim.organ_by_id.get(oid)
				if o != null and can_catch(o) and o not in cand_organs:
					cand_organs.append(o)
		if inside < 0 and cand_organs.size() > 0 and sim.rng.randf() < enter_chance:
			var target = cand_organs[sim.rng.randi() % cand_organs.size()]
			# the heart has strong innate immunity: pathogens take hold far less easily
			var dose: float = heart_dose if target.is_heart() else organ_dose
			target.infection = minf(1.0, target.infection + dose)
			sim.organ_infected.emit(target)
			continue
		var nexts := net.downstream(g, ci)
		if nexts.is_empty():
			_spill(ci)
			continue
		p["n"] = nexts[sim.rng.randi() % nexts.size()]
		keep.append(p)
	pathogens = keep
	# --- organs: infection damage, cure (decay + curers + flush), breeding ---
	# o.data["cure_rate"] = infection removed per second right now (the inspector shows the trend)
	for o in sim.organs:
		var flush_t: float = float(o.data.get("flush_t", 0.0))
		if o.infection <= 0.0 and flush_t <= 0.0:
			if o.data.has("cure_rate"):
				o.data.erase("cure_rate")
			continue
		var rate: float = decay + lymph_cure_rate(o)
		if flush_t > 0.0:
			rate += flush_cure
		o.data["cure_rate"] = rate
		o.damage(o.infection * damage_per_s * dt)
		o.infection = maxf(0.0, o.infection - rate * dt)
		if flush_t > 0.0:
			flush_t -= dt
			if o.infection <= 0.0 or flush_t <= 0.0:
				_end_flush(o)
			else:
				o.data["flush_t"] = flush_t
			continue
		# a switched-off or cut-off organ breeds nothing: it has no blood to release germs into
		if o.infection > breed_at and o.enabled and o.connected:
			o.data["breed_t"] = float(o.data.get("breed_t", 0.0)) + dt
			if o.data["breed_t"] >= breed_every:
				o.data["breed_t"] = 0.0
				var p: PackedInt32Array = net.ports.get(o.id, PackedInt32Array())
				if p.size() > 0:
					inject(g.cell_of(p[sim.rng.randi() % p.size()]), 1, o.id)

## The flush is over (the organ is clean or its time ran out): the organ works again.
func _end_flush(o) -> void:
	var from: float = float(o.data.get("flush_from", o.infection))
	o.data.erase("flush_t")
	o.data.erase("flush_from")
	var cured: float = maxf(0.0, from - o.infection)
	if sim.has_signal("organ_flush_ended"):
		sim.organ_flush_ended.emit(o, cured)
	var organ_name: String = Loc.field(o.def, "name")
	if o.infection >= 0.01:
		sim.notify.emit(Loc.t("N_FLUSHED_LEFT", [organ_name, int(round(o.infection * 100.0))]), "info")
	else:
		sim.notify.emit(Loc.t("N_FLUSHED", [organ_name]), "good")

func _spill(ci: int) -> void:
	var g: Grid = sim.grid
	g.infection[ci] = minf(1.0, g.infection[ci] + Defs.infection_num("spill_creep", 0.35))
	g.tissue_dirty = true

func to_save() -> Array:
	return pathogens.duplicate(true)

func from_save(a: Array) -> void:
	pathogens = []
	for p in a:
		if typeof(p) != TYPE_DICTIONARY:
			continue
		pathogens.append({"c": int(p.get("c", 0)), "n": int(p.get("n", 0)), "t": float(p.get("t", 0.0)),
			"age": float(p.get("age", 0.0)), "src": int(p.get("src", -1))})
