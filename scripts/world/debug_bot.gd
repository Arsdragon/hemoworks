extends Node
## Balance autoplay bot (owner: agent "balance").
## Plays a campaign like a decent new player using ONLY the public Sim build API
## (`can_place_organ`, `place_organ`, `place_vessel`, `set_bpm`, ...). No core files
## are touched: everything here rides the documented interface.
##
## Run headless, fixed timestep:
##   <godot console> --headless --path . --fixed-fps 20 -- --bot --frames=40000
##   --bot=idle  -> builds nothing (do-nothing baseline for tuning).

var world
var sim: Sim
var args := {}

var _next_think := 0.0
var _last_wave := 0
var _peak_infected := 0
var _last_built_id := -1
## Sac position -> gland organ id. One sac only ever gets one planned gland: the
## network needs a tick before `_sac_covered` can see the new turret.
var _sac_gland_claims := {}

## Every organ the bot places is remembered so destroyed buildings can be rebuilt.
## id -> {"def": def_id, "cell": Vector2i}
var _plans := {}

## Debug flags: --bot=nolymph skips the lymph node so phage pressure can be measured.
var _no_lymph := false

const RESERVE := 40.0
const GUT_RESERVE := 20.0
const TURRET_RESERVE := 100.0
const THINK_INTERVAL := 2.0
const MAX_LUNGS := 8
const MAX_GUTS := 8
const MAX_LIVERS := 4
const MAX_TURRETS := 36
const MAX_LYMPHS := 2
const MAX_MEMBRANES := 12
## New content (balance3): inland spore sacs need a fast ranged answer, and a
## stem cell near each end of the body keeps the trunk / defense line repaired.
const SAC_RANGE_CELLS := 6.0
const STEM_FIRST_WAVE := 6
const STEM_SECOND_WAVE := 10


func setup(w: Node, a: Dictionary) -> void:
	world = w
	args = a
	sim = world.sim
	# Only the opt-in replay suite fixes enemy rolls. Normal runs keep their
	# variation and use the unmodified gameplay code for every decision.
	if args.has("enemy-seed") and world.enemies != null:
		world.enemies._rng.seed = int(args["enemy-seed"])
		print("BOT_REPLAY enemy_seed=", world.enemies._rng.seed)
	_no_lymph = str(args.get("bot", "")).find("nolymph") >= 0
	Game.settings["tutorial_done"] = true  # memory only; never saved
	if world.get("tutorial") != null:
		world.tutorial.queue_free()
	sim.speed = 3.0
	sim.ticked.connect(_on_tick)
	sim.game_over.connect(_on_game_over)
	if world.get("waves") != null:
		world.waves.wave_started.connect(_on_wave_started)
	if str(args.get("bot", "")) == "idle":
		print("BOT idle: builds nothing")
	else:
		print("BOT start mode=%s seed=%d" % [sim.mode, sim.seed_value])


# ------------------------------------------------------------------ events

func _on_tick() -> void:
	if sim == null or sim.ended:
		return
	if sim.time < _next_think:
		return
	_next_think = sim.time + THINK_INTERVAL
	var infected_now := 0
	for o in sim.organs:
		if o.infection > 0.05:
			infected_now += 1
	_peak_infected = maxi(_peak_infected, infected_now)
	if str(args.get("bot", "")) == "idle":
		return
	_think()


func _on_wave_started(n: int) -> void:
	_last_wave = n
	_log()
	_log_detail()


func _on_game_over(victory: bool) -> void:
	_log()
	_log_detail()
	print("BOT_RESULT %s wave=%d t=%.1f" % ["victory" if victory else "defeat", _current_wave(), sim.time])
	print("HEART_DMG ", Organ.heart_dmg_log)
	if not sim.meta_result.is_empty():
		print("META_RESULT ", sim.meta_result)
	set_process(false)
	ArkShutdown.request(get_tree())


func _current_wave() -> int:
	if world.get("waves") != null:
		return int(world.waves.wave)
	return _last_wave


func _log() -> void:
	var enemies := 0
	if world.get("enemies") != null and world.enemies.has_method("count"):
		enemies = int(world.enemies.count())
	var hp := 0
	if sim.heart != null:
		hp = int(sim.heart.hp)
	print("BOT t=%.1f wave=%d biomass=%.1f glucose=%.1f O2=%.2f tox=%.1f perf=%.2f organs=%d enemies=%d heart_hp=%d" % [
		sim.time, _current_wave(), sim.biomass, sim.glucose, sim.oxygen, sim.toxins,
		sim.network.global_perfusion, sim.organs.size(), enemies, hp])


## Extra diagnostics for balancing (kept on a separate line so the BOT line stays stable).
func _log_detail() -> void:
	var organs: Dictionary = {}
	var infected := 0
	for o in sim.organs:
		organs[o.def_id] = int(organs.get(o.def_id, 0)) + 1
		if o.infection > 0.05:
			infected += 1
	var sacs := 0
	var em = world.get("enemies")
	if em != null:
		for e in em.enemies:
			if e != null and bool(e.alive) and str(e.def_id) in ["spore_sac", "tumor"]:
				sacs += 1
	print("BOT_EXTRA g+%.2f g-%.2f bpm=%.0f lungs=%d guts=%d livers=%d turrets=%d/%d close=%d lymph=%d stems=%d sacs=%d infected=%d peak_inf=%d beds=%d" % [
		sim.glucose_income, sim.glucose_upkeep, sim.heart_bpm,
		int(organs.get("lung", 0)), int(organs.get("gut", 0)), int(organs.get("liver", 0)),
		int(organs.get("mast_cell", 0)) + int(organs.get("antibody_gland", 0)),
		mini(MAX_TURRETS, 6 + _current_wave() * 2), _count_close_turrets(),
		int(organs.get("lymph_node", 0)), _planned_count("stem_cell"), sacs,
		infected, maxi(_peak_infected, infected), _living_beds()])
	_peak_infected = 0


# ------------------------------------------------------------------ strategy

func _think() -> void:
	_spend_genes()
	# More pressure when the heart cannot feed everybody; do not pay for a racing
	# pulse when the network is already comfortable (heart upkeep grows >linearly).
	if sim.network.global_perfusion < 0.82 and sim.heart_bpm < 110.0:
		sim.set_bpm(110.0)
	elif sim.network.global_perfusion < 0.96 and sim.heart_bpm < 95.0:
		sim.set_bpm(95.0)
	elif sim.network.global_perfusion > 0.995 and sim.heart_bpm > 95.0:
		sim.set_bpm(maxf(95.0, sim.heart_bpm - 3.0))
	for _i in 12:
		if not _act():
			break


## One build decision. Returns true if it did something (so _think loops again).
func _act() -> bool:
	if _rebuild_lost():
		return true
	if _reconnect_organs():
		return true
	if _do_sacs():
		return true
	if _drop_depleted_guts():
		return true
	if _need_gut() and _build_gut():
		return true
	if _need_lung() and _build_support("lung"):
		return true
	if _need_liver() and _build_support("liver"):
		return true
	if _do_stems():
		return true
	if _do_defense():
		return true
	if _need_lymph() and _build_support("lymph_node"):
		return true
	if _do_membranes():
		return true
	if _do_arteries():
		return true
	return false


func _count(def_id: String) -> int:
	var n := 0
	for o in sim.organs:
		if o.def_id == def_id:
			n += 1
	return n


func _need_gut() -> bool:
	if _count("gut") >= MAX_GUTS:
		return false
	var net: float = sim.glucose_income - sim.glucose_upkeep
	return sim.glucose < 180.0 or net < 1.0


func _need_lung() -> bool:
	return _count("lung") < MAX_LUNGS and sim.oxygen < 0.97


func _need_liver() -> bool:
	var n: int = _count("liver")
	if n >= MAX_LIVERS:
		return false
	if n == 0:
		return sim.toxins > 20.0 or sim.toxin_rate > 0.05
	return sim.toxins > 40.0 and sim.toxin_rate > 0.05


func _need_lymph() -> bool:
	if _no_lymph:
		return false
	var want := 0
	var w: int = _current_wave()
	if w >= 4:
		want = 1
	if w >= 10:
		want = 2
	return _count("lymph_node") < want


## Place an organ, run a vessel line to it, enforce the biomass reserve and remember it.
func _build_at(def_id: String, cell: Vector2i) -> bool:
	_last_built_id = -1
	var cost: float = sim.organ_cost(def_id)
	var reserve: float = RESERVE
	if def_id == "gut":
		reserve = GUT_RESERVE
	elif def_id == "mast_cell" or def_id == "antibody_gland":
		# Keep enough back to replace a gut if glucose turns down next wave.
		reserve = TURRET_RESERVE
	if sim.biomass < cost + reserve + 8.0:
		return false
	var o: Organ = sim.place_organ(def_id, cell)
	if o == null:
		return false
	_plans[o.id] = {"def": def_id, "cell": cell}
	_last_built_id = int(o.id)
	_connect(o)
	return true


func _build_support(def_id: String) -> bool:
	var spot := _near_heart_spot(def_id)
	if spot == Vector2i(-1, -1):
		return false
	return _build_at(def_id, spot)


# ------------------------------------------------------------------ new content

## Inland spore sacs sprout away from the breaches and keep the map busy forever.
## Build a ranged gland within 6 cells as soon as no living turret covers the sac.
func _do_sacs() -> bool:
	var em = world.get("enemies")
	if em == null:
		return false
	var all: Array = em.enemies
	for e in all:
		if e == null or not bool(e.alive) or not (str(e.def_id) in ["spore_sac", "tumor"]):
			continue
		var pos: Vector2 = e.pos
		if _sac_covered(pos):
			continue
		var key := Grid.world_to_cell(pos)
		var claim: int = int(_sac_gland_claims.get(key, -1))
		if claim >= 0 and sim.organ_by_id.has(claim):
			continue
		if claim >= 0:
			_sac_gland_claims.erase(key)
		var spot: Vector2i = _sac_gland_spot(pos)
		if spot != Vector2i(-1, -1) and _build_at("antibody_gland", spot):
			_sac_gland_claims[key] = _last_built_id
			return true
	return false


func _sac_covered(pos: Vector2) -> bool:
	for o in sim.organs:
		if not o.has_role("turret_aoe") and not o.has_role("turret_ranged"):
			continue
		if o.efficiency <= 0.05:
			continue
		var fallback: float = 2.8 if o.has_role("turret_aoe") else 7.5
		var reach: float = o.num("range", fallback) * Grid.CELL * sim.mod("turret_range")
		if o.center().distance_to(pos) <= reach:
			return true
	return false


## Best free 2x2 slot inside SAC_RANGE_CELLS, preferring one close to live blood
## so the vessel line to it stays short. `_build_at` connects it to the network.
func _sac_gland_spot(sac: Vector2) -> Vector2i:
	var center: Vector2i = Grid.world_to_cell(sac)
	var best := Vector2i(-1, -1)
	var best_score: float = -1.0e9
	for dy in range(-6, 7):
		for dx in range(-6, 7):
			var c: Vector2i = center + Vector2i(dx, dy)
			var ds: float = Vector2(c - center).length()
			if ds > SAC_RANGE_CELLS:
				continue
			if sim.can_place_organ("antibody_gland", c) != "":
				continue
			var dv: float = _nearest_connected_vessel_dist(c)
			if dv < 0.0 or dv > 12.0:
				continue
			var score: float = -dv * 3.0 - ds * 0.3
			if score > best_score:
				best_score = score
				best = c
	return best


func _nearest_connected_vessel_dist(c: Vector2i) -> float:
	var g: Grid = sim.grid
	var net: VesselNetwork = sim.network
	if net.dist.size() != g.w * g.h:
		return -1.0
	var best: float = 1.0e9
	for item in net.order:
		var i: int = int(item)
		if net.dist[i] == VesselNetwork.UNREACHED:
			continue
		var vc: Vector2i = g.cell_of(i)
		if not g.conducts(vc):
			continue
		best = minf(best, Vector2(vc - c).length())
	return best


## One stem cell near the trunk after wave 6, another near the defense line after
## wave 10. Lost ones are rebuilt from _plans, so count those as intended builds.
func _do_stems() -> bool:
	var w: int = _current_wave()
	var want: int = 0
	if w >= STEM_SECOND_WAVE:
		want = 2
	elif w >= STEM_FIRST_WAVE:
		want = 1
	var have: int = _planned_count("stem_cell")
	if want <= 0 or have >= want:
		return false
	var spot := Vector2i(-1, -1)
	if have == 0:
		spot = _near_heart_spot("stem_cell")
	else:
		var breaches: Array = sim.grid.breaches
		if not breaches.is_empty():
			spot = _defense_spot(breaches[0], "stem_cell")
			if spot == Vector2i(-1, -1):
				spot = _area_defense_spot(breaches[0], "stem_cell", 5.0, 12.0)
	# The heart ring fills up early; fall back to a wider spiral so the scheduled
	# stem cells are not silently skipped.
	if spot == Vector2i(-1, -1):
		spot = _spiral_spot(sim.heart.cell, "stem_cell", 12)
	if spot == Vector2i(-1, -1):
		return false
	return _build_at("stem_cell", spot)


## Alive organs plus planned rebuilds of this type (each lost organ keeps its plan).
func _planned_count(def_id: String) -> int:
	var n: int = _count(def_id)
	for id in _plans:
		var rec: Dictionary = _plans[id]
		if str(rec.get("def", "")) == def_id and not sim.organ_by_id.has(id):
			n += 1
	return n


# ------------------------------------------------------------------ economy

## Nutrient cells with something left in them (cheap diagnostic for the report).
func _living_beds() -> int:
	var g: Grid = sim.grid
	var n := 0
	for i in g.nutrient.size():
		if g.tissue[i] == Grid.T_NUTRIENT and g.nutrient[i] > 0.0:
			n += 1
	return n


func _gut_nutrient(o: Organ) -> Array:
	var g: Grid = sim.grid
	var live := 0
	var total := 0.0
	for c in o.cells():
		var i: int = g.idx(c)
		if g.tissue[i] == Grid.T_NUTRIENT and g.nutrient[i] > 0.0:
			live += 1
			total += float(g.nutrient[i])
	return [live, total]


## A gut whose whole footprint is exhausted produces nothing: refund half and move on.
func _drop_depleted_guts() -> bool:
	for o in sim.organs:
		if o.def_id != "gut":
			continue
		var info: Array = _gut_nutrient(o)
		if int(info[0]) == 0 or (int(info[0]) <= 1 and float(info[1]) < 60.0):
			if sim.remove_at(o.cell):
				_plans.erase(o.id)
				return true
	return false


## Best unclaimed nutrient bed: favour 2x2 patches with 3-4 live cells close to the heart.
func _build_gut() -> bool:
	var spot := _best_gut_spot()
	if spot == Vector2i(-1, -1):
		return false
	return _build_at("gut", spot)


func _best_gut_spot() -> Vector2i:
	var g: Grid = sim.grid
	var claimed := {}
	for o in sim.organs:
		if o.def_id == "gut":
			for c in o.cells():
				claimed[g.idx(c)] = true
	var hc := Vector2(sim.heart.cell)
	var best := Vector2i(-1, -1)
	var best_score := -1.0e9
	for y in g.h - 1:
		for x in g.w - 1:
			var c := Vector2i(x, y)
			if sim.can_place_organ("gut", c) != "":
				continue
			var live := 0
			var fresh := 0
			var amount := 0.0
			for dy in 2:
				for dx in 2:
					var cc: Vector2i = c + Vector2i(dx, dy)
					var i: int = g.idx(cc)
					if g.tissue[i] == Grid.T_NUTRIENT and g.nutrient[i] > 0.0:
						live += 1
						amount += minf(float(g.nutrient[i]), 600.0)
						if not claimed.has(i):
							fresh += 1
			if live == 0 or fresh == 0:
				continue
			var d: float = Vector2(c).distance_to(hc)
			var score: float = float(fresh) * 14.0 + float(live) * 5.0 + minf(amount, 2400.0) / 200.0 - d * 0.25
			if score > best_score:
				best_score = score
				best = c
	return best


## Replace organs destroyed by enemies/infection at their old spot (or nearby).
func _rebuild_lost() -> bool:
	for id in _plans.keys():
		if sim.organ_by_id.has(id):
			continue
		var rec: Dictionary = _plans[id]
		var def_id: String = str(rec.get("def", ""))
		var old: Vector2i = rec.get("cell", Vector2i(-1, -1))
		var spot := old
		if sim.can_place_organ(def_id, spot) != "":
			if def_id == "mast_cell" or def_id == "antibody_gland":
				var breaches: Array = sim.grid.breaches
				if not breaches.is_empty():
					spot = _area_defense_spot(breaches[0], def_id, 3.0, 15.0)
				else:
					spot = _spiral_spot(old, def_id, 8)
			else:
				spot = _spiral_spot(old, def_id, 5)
		if spot == Vector2i(-1, -1) and def_id == "gut":
			spot = _best_gut_spot()
		if spot != Vector2i(-1, -1) and _build_at(def_id, spot):
			_plans.erase(id)
			return true
		# Keep the plan: a vessel may occupy the old cell now, but a later scan can
		# find a new slot. Returning false simply ends this think step.
	return false


# ------------------------------------------------------------------ defense

## Scale defense with the wave. Build a close mast-cell last line first (mast range is
## only 2.8 cells), then add alternating long/short turrets on each breach approach.
func _do_defense() -> bool:
	var g: Grid = sim.grid
	var turrets: int = _count("mast_cell") + _count("antibody_gland")
	var want: int = mini(MAX_TURRETS, 6 + _current_wave() * 2)
	if turrets >= want or g.breaches.is_empty():
		return false
	var close_want: int = mini(6, maxi(3, g.breaches.size() * 2))
	var close_now: int = _count_close_turrets()
	# Try the close histamine line first, but never let an unavailable close slot block
	# the forward turrets (lost turrets leave their old cells full of vessels).
	if close_now < close_want:
		var close_spot: Vector2i = _close_defense_spot(close_now)
		if close_spot != Vector2i(-1, -1) and _build_at("mast_cell", close_spot):
			return true
	var forward: int = turrets - close_now
	var def_id: String = "mast_cell" if forward % 2 == 0 else "antibody_gland"
	var s: Vector2i = _defense_spot(g.breaches[forward % g.breaches.size()], def_id)
	if s == Vector2i(-1, -1):
		return false
	return _build_at(def_id, s)


## Turrets close enough to the heart to catch everything that leaks past the outer line.
func _count_close_turrets() -> int:
	if sim.heart == null:
		return 0
	var hc: Vector2 = sim.heart.center()
	var n := 0
	for o in sim.organs:
		if not o.has_role("turret_aoe") and not o.has_role("turret_ranged"):
			continue
		if o.center().distance_to(hc) <= 5.5 * Grid.CELL:
			n += 1
	return n


func _do_membranes() -> bool:
	if _count("membrane") >= MAX_MEMBRANES:
		return false
	var s := _membrane_spot()
	if s == Vector2i(-1, -1):
		return false
	return _build_at("membrane", s)


func _do_arteries() -> bool:
	if sim.network.max_stress <= 0.85:
		return false
	var g: Grid = sim.grid
	var best := -1
	var best_s := 0.0
	for i in sim.network.order:
		if g.vessel[i] == Grid.V_VESSEL:
			var s: float = sim.network.stress[i]
			if s > best_s:
				best_s = s
				best = i
	if best < 0:
		return false
	var c := g.cell_of(best)
	if sim.can_place_vessel(c, "artery") != "":
		return false
	sim.place_vessel(c, "artery")
	return true


# ------------------------------------------------------------------ spots

func _near_heart_spot(def_id: String) -> Vector2i:
	var hc: Vector2 = Vector2(sim.heart.cell) + Vector2(sim.heart.size) * 0.5
	return _spiral_spot(Vector2i(hc), def_id, 7)


## Close-in histamine line: scan the whole 3–7 cell ring around the heart for a free
## 2x2 slot, preferring the requested breach direction. Vessels from earlier organs
## occupy many cells, so a narrow ray often finds nothing.
func _close_defense_spot(i: int) -> Vector2i:
	var g: Grid = sim.grid
	var hc: Vector2 = sim.heart.center()
	var b: Vector2i = g.breaches[i % g.breaches.size()]
	var dir: Vector2 = Vector2(b) * Grid.CELL - hc
	if dir.length() < 0.001:
		dir = Vector2.RIGHT
	dir = dir.normalized()
	var center_cell := Grid.world_to_cell(hc)
	var best := Vector2i(-1, -1)
	var best_score := -1.0e9
	for dy in range(-7, 8):
		for dx in range(-7, 8):
			var c: Vector2i = center_cell + Vector2i(dx, dy)
			var d: float = Vector2(dx, dy).length()
			if d < 3.0 or d > 7.0:
				continue
			if sim.can_place_organ("mast_cell", c) != "":
				continue
			var outward: Vector2 = Vector2(dx, dy).normalized()
			var score: float = outward.dot(dir) * 4.0 + (7.0 - d) * 0.5
			if score > best_score:
				best_score = score
				best = c
	return best


## A cell roughly `dist` cells from the heart toward a breach (defense line).
func _defense_spot(breach: Vector2i, def_id: String) -> Vector2i:
	var hc: Vector2 = Vector2(sim.heart.cell) + Vector2(sim.heart.size) * 0.5
	var dir: Vector2 = Vector2(breach) - hc
	if dir.length() < 0.001:
		dir = Vector2.RIGHT
	dir = dir.normalized()
	var dists: Array[float] = [8.0, 7.0, 9.0, 6.0, 10.0, 11.0, 12.0]
	for dist in dists:
		var s := _spiral_spot(Vector2i(hc + dir * dist), def_id, 6)
		if s != Vector2i(-1, -1):
			return s
	return _area_defense_spot(breach, def_id, 5.0, 15.0)


## Broad fallback when vessels/other organs block the narrow approach line.
func _area_defense_spot(breach: Vector2i, def_id: String, min_d: float, max_d: float) -> Vector2i:
	var hc: Vector2 = Vector2(sim.heart.cell) + Vector2(sim.heart.size) * 0.5
	var center_cell := Grid.world_to_cell(hc)
	var dir: Vector2 = Vector2(breach) - hc
	if dir.length() < 0.001:
		dir = Vector2.RIGHT
	dir = dir.normalized()
	var r: int = int(ceil(max_d))
	var best := Vector2i(-1, -1)
	var best_score := -1.0e9
	for dy in range(-r, r + 1):
		for dx in range(-r, r + 1):
			var c: Vector2i = center_cell + Vector2i(dx, dy)
			var d: float = Vector2(dx, dy).length()
			if d < min_d or d > max_d:
				continue
			if sim.can_place_organ(def_id, c) != "":
				continue
			var outward: Vector2 = Vector2(dx, dy).normalized()
			var score: float = outward.dot(dir) * 5.0 - absf(d - 8.0)
			if score > best_score:
				best_score = score
				best = c
	return best


## Small wall just in front of the defense line (closer to the breach).
func _membrane_spot() -> Vector2i:
	var g: Grid = sim.grid
	var hc: Vector2 = Vector2(sim.heart.cell) + Vector2(sim.heart.size) * 0.5
	var dists: Array[float] = [5.0, 4.0, 6.0, 7.0]
	for b in g.breaches:
		var dir: Vector2 = Vector2(b) - hc
		if dir.length() < 0.001:
			dir = Vector2.RIGHT
		dir = dir.normalized()
		for dist in dists:
			var s := _spiral_spot(Vector2i(hc + dir * dist), "membrane", 3)
			if s != Vector2i(-1, -1):
				return s
	return Vector2i(-1, -1)


## First placeable cell for `def_id` in an expanding square around `center`.
func _spiral_spot(center: Vector2i, def_id: String, radius: int) -> Vector2i:
	for r in radius + 1:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var c := center + Vector2i(dx, dy)
				if sim.can_place_organ(def_id, c) == "":
					return c
	return Vector2i(-1, -1)


# ------------------------------------------------------------------ vessels

## Run a vessel line from the existing network to `o` (uses the public Sim API).
## Returns true when at least one vessel was laid (also repairs ruptured branches).
func _connect(o: Organ) -> bool:
	var path := _route_to(o)
	var g: Grid = sim.grid
	var laid := false
	for c in path:
		var i: int = g.idx(c)
		if g.vessel[i] == Grid.V_NONE and sim.place_vessel(c, "vessel"):
			laid = true
	return laid


## Drillers rupture vessels; an organ with `flow > 0` and no connection is dead weight.
func _reconnect_organs() -> bool:
	for o in sim.organs:
		if o.is_heart() or o.connected or o.num("flow") <= 0.0:
			continue
		if _connect(o):
			return true
	return false


## BFS from the connected network (existing vessels + free heart border cells) to a
## free border cell of `o`. Returns the cells to lay vessels on (including the root).
func _route_to(o: Organ) -> Array:
	var g: Grid = sim.grid
	var n: int = g.w * g.h
	# Already connected to the heart? (a conducting but severed branch does not count)
	var net: VesselNetwork = sim.network
	var net_ready: bool = net.dist.size() == n
	for c in o.border_cells():
		if g.in_bounds(c) and g.conducts(c) and net_ready and net.dist[g.idx(c)] != VesselNetwork.UNREACHED:
			return []
	# Goals: free border cells that can hold a vessel.
	var goals := {}
	for c in o.border_cells():
		if g.in_bounds(c) and g.is_buildable_ground(c) and g.get_occupant(c) == -1:
			goals[g.idx(c)] = true
	if goals.is_empty():
		return []
	# Roots: existing conducting vessels, plus free heart-border cells.
	var prev := {}
	var queue: Array[int] = []
	for c in sim.heart.border_cells():
		if g.in_bounds(c) and g.is_buildable_ground(c) and g.get_occupant(c) == -1:
			var i: int = g.idx(c)
			if not prev.has(i):
				prev[i] = -1
				queue.append(i)
	for i in n:
		if g.conducts(g.cell_of(i)) and net_ready and net.dist[i] != VesselNetwork.UNREACHED and not prev.has(i):
			prev[i] = -1
			queue.append(i)
	var head := 0
	while head < queue.size():
		var i: int = queue[head]
		head += 1
		if goals.has(i):
			var path: Array = []
			var cur: int = i
			while prev[cur] != -1:
				path.append(g.cell_of(cur))
				cur = prev[cur]
			path.append(g.cell_of(cur))
			path.reverse()
			return path
		var c := g.cell_of(i)
		for d in Grid.DIRS:
			var nc: Vector2i = c + d
			if not g.in_bounds(nc):
				continue
			var ni: int = g.idx(nc)
			if prev.has(ni):
				continue
			if not g.is_buildable_ground(nc):
				continue
			if g.get_occupant(nc) != -1:
				continue
			prev[ni] = i
			queue.append(ni)
	return []


# ------------------------------------------------------------------ genes

func _spend_genes() -> void:
	# Defense first: a faster/harder-hitting last line matters more than extra economy.
	var priority: Array[String] = [
		"killer_cells", "fever_control", "white_blood", "athlete_heart",
		"elastic_vessels", "symbiotic_flora", "regenerative_tissue",
		"iron_liver", "cartilage_armor", "long_reach", "deep_breath",
		"frugal_metabolism",
	]
	for id in priority:
		if sim.can_mutate(id) == "":
			sim.apply_mutation(id)
			return
	var best_id := ""
	var best_cost := 1 << 30
	for id in Defs.mutations:
		if sim.can_mutate(id) != "":
			continue
		var cost: int = int(Defs.mutations[id].get("cost", 1))
		if cost < best_cost:
			best_cost = cost
			best_id = id
	if best_id != "":
		sim.apply_mutation(best_id)
