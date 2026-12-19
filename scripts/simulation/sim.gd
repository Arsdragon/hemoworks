class_name Sim
extends Node
## The simulation of one run. Owns the grid, organs, blood network and economy.
## Fixed tick (TICK_RATE Hz), independent from rendering. Views only read from it.
## Other systems (enemies, waves, defense) are separate nodes that receive `sim` and
## register themselves in `systems` so they get saved/loaded.

signal ticked
signal organ_added(organ)
signal organ_removed(organ, destroyed: bool)
signal organ_infected(organ)
signal vessels_changed
signal tissue_changed
signal vessel_ruptured(cell: Vector2i)
signal pathogen_killed(pos: Vector2)
signal beat
signal notify(text: String, kind: String)   # kind: "info" | "good" | "warn" | "bad"
signal game_over(victory: bool)
signal ability_used(id: String)
signal organ_upgraded(organ)
## An infected organ was cut out and burst: its germs spill into the blood, its ground turns to
## mould (Audio plays mould_burst). Emitted before the "bad" toast.
signal organ_burst(organ)
## The player started a flush ("Промыть") on an infected organ: it rests for a few seconds while
## the infection washes out (o.data["flush_t"] counts down). For FX and sound.
signal organ_flushed(organ)
## A flush is over: the organ works again. cured = infection the flush took away (0..1).
signal organ_flush_ended(organ, cured: float)

const TICK_RATE := 10.0
const SAVE_VERSION := 1
const AUTOSAVE_PATH := "user://autosave.json"
const BPM_MIN := 50.0
const BPM_MAX := 140.0
const GLUCOSE_CAP := 300.0

var grid: Grid
var network := VesselNetwork.new()
var blood: BloodInfection
var rng := RandomNumberGenerator.new()

var organs: Array = []
var organ_by_id := {}
var next_organ_id := 1
var heart: Organ = null

# --- economy / vitals ---
var biomass := 300.0
var glucose := 150.0
var toxins := 0.0          # 0..100 %
var oxygen := 1.0          # 0..1 saturation
var heart_bpm := 80.0
var o2_supply := 0.0
var o2_demand := 0.0
var glucose_income := 0.0  # per second
var glucose_upkeep := 0.0  # per second
var biomass_income := 0.0  # per second
var toxin_rate := 0.0      # net per second
var starving := false

# --- run state ---
var seed_value := 1
var mode := "campaign"
var time := 0.0
var beat_clock := 0.0      # accumulates beats (bpm/60 per second); shaders use it for pulses
var paused := false
var speed := 1.0
var ended := false
var genes := 0
## "easy" | "normal" | "hard" — multipliers read with diff(key).
var difficulty := "normal"
const DIFFICULTY := {
	"easy": {"enemy_hp": 0.7, "enemy_damage": 0.7, "wave_count": 0.75, "wave_delay": 1.25, "start_biomass": 1.4},
	"normal": {"enemy_hp": 1.0, "enemy_damage": 1.0, "wave_count": 1.0, "wave_delay": 1.0, "start_biomass": 1.0},
	"hard": {"enemy_hp": 1.7, "enemy_damage": 1.5, "wave_count": 1.6, "wave_delay": 0.75, "start_biomass": 0.8},
}
## Multiplicative modifiers from mutations, e.g. {"vessel_capacity": 1.3}. Read with mod(key).
var mods := {}
## Campaign level being played ("" = free run). `level` is its dict from data/campaign.json.
var level_id := ""
var level := {}
## Highest in-run organ level (Genome "Cell Maturity" raises it).
var max_level := 2
## Filled by end_game() for campaign / endless runs: what Meta.record_result*() returned.
var meta_result := {}
## The level's disease (Conditions node) or null; asked for organ / vessel / heart multipliers.
var condition = null
## Neighbour synergies: organ id -> [multiplier, partner ids]. Rebuilt when organs change.
var synergy := {}
var _syn_dirty := true
## Run statistics for the end screen: kills, organs_built, organs_lost, ruptures, pathogens_caught, max_wave.
var stats := {"kills": 0, "organs_built": 0, "organs_lost": 0, "ruptures": 0, "pathogens_caught": 0, "max_wave": 0}
var mutations: Array = []
## Active abilities (data/abilities.json): id -> {"cd": cooldown left, "active": time left}
var ability_state := {}
var _temp_mods := {}
## View hints (read by the world layers, never saved): biomass refunded by the last remove_at,
## and the ids of organs whose infection the last antibiotic lowered.
var last_refund := 0.0
var last_cured: Array = []
## name -> Node/Object with to_save() -> Variant and from_save(Variant); also optional reset().
var systems := {}
## Bookkeeping for one-shot warnings.
var _warned := {}
var _acc := 0.0
var _creep_acc := 0.0

# ------------------------------------------------------------------ setup

func setup_new(seed_v: int, run_mode: String = "campaign", diff_level: String = "normal", lvl_id: String = "") -> void:
	seed_value = seed_v
	mode = run_mode
	difficulty = diff_level if DIFFICULTY.has(diff_level) else "normal"
	rng.seed = seed_v
	blood = null
	_apply_meta(lvl_id)
	if mode == "tutorial":
		grid = MapGen.generate_tutorial()
		blood = BloodInfection.new(self)
		place_organ("heart", MapGen.tutorial_heart_cell(), true)
		biomass = 500.0
		glucose = 200.0
		return
	grid = MapGen.generate(seed_v, int(level.get("breaches", 3)), str(level.get("layout", "blob")))
	blood = BloodInfection.new(self)
	place_organ("heart", MapGen.heart_cell(), true)
	biomass *= diff("start_biomass")
	if mode != "tutorial":
		biomass += Meta.start_bonus("biomass")
		genes += int(Meta.start_bonus("genes"))
	if mode == "sandbox":
		biomass = 99999.0
		glucose = GLUCOSE_CAP

func _process(delta: float) -> void:
	if grid == null or ended:
		return
	if paused or get_tree().paused:
		return
	var d := delta * speed
	time += d
	var prev := beat_clock
	beat_clock += d * heart_bpm / 60.0
	if floor(beat_clock) != floor(prev):
		beat.emit()
	_acc += d
	var step := 1.0 / TICK_RATE
	var guard := 0
	if _acc > step * 4.0:
		_acc = step * 4.0   # slow frame: drop time instead of spiralling
	while _acc >= step and guard < 4:
		_acc -= step
		guard += 1
		_tick(step)

## How far the current frame is between the last sim tick and the next one (0..1).
## Views lerp from the previous tick's position to the current one with it.
func tick_alpha() -> float:
	return clampf(_acc * TICK_RATE, 0.0, 1.0)

# ------------------------------------------------------------------ tick

## DEBUG profiler: stage -> accumulated microseconds (only filled when PROFILE is true).
static var PROFILE := false
static var prof := {}

func _p(stage: String, t0: int) -> int:
	var t1 := Time.get_ticks_usec()
	if PROFILE:
		prof[stage] = int(prof.get(stage, 0)) + (t1 - t0)
	return t1

func _tick(dt: float) -> void:
	var t := Time.get_ticks_usec()
	if PROFILE:
		prof["ticks"] = int(prof.get("ticks", 0)) + 1000
	if grid.vessels_dirty:
		network.rebuild(self)
		blood.mark_dirty()
		t = _p("rebuild", t)
		vessels_changed.emit()
		t = _p("vessels_changed_handlers", t)
	network.compute(self)
	t = _p("net_compute", t)
	_update_abilities(dt)
	_update_vessels(dt)
	t = _p("vessels", t)
	_update_organs(dt)
	t = _p("organs", t)
	blood.update(dt)
	t = _p("blood", t)
	_creep_acc += dt
	if _creep_acc >= 0.5:
		_update_creep(_creep_acc)
		_creep_acc = 0.0
		t = _p("creep", t)
	_cleanup_dead()
	if grid.tissue_dirty:
		grid.tissue_dirty = false
		tissue_changed.emit()
		t = _p("tissue_changed_handlers", t)
	if PROFILE:
		for con in ticked.get_connections():
			var cb: Callable = con["callable"]
			var t0 := Time.get_ticks_usec()
			cb.call()
			var obj = cb.get_object()
			var key := "  tick:%s.%s" % [str(obj.get_script().resource_path.get_file()) if obj and obj.get_script() else "?", cb.get_method()]
			prof[key] = int(prof.get(key, 0)) + Time.get_ticks_usec() - t0
	else:
		ticked.emit()
	t = _p("ticked_handlers", t)

func diff(key: String) -> float:
	var v := float(DIFFICULTY.get(difficulty, DIFFICULTY["normal"]).get(key, 1.0))
	if key == "enemy_hp":
		v *= float(level.get("hp", 1.0))
	elif key == "wave_count":
		v *= float(level.get("count", 1.0))
	return v

## Genome upgrades + the campaign level's own modifiers become the starting mods.
func _apply_meta(lvl_id: String) -> void:
	mods = {}
	level_id = ""
	level = {}
	max_level = 2
	if mode == "tutorial":
		return
	mods = Meta.meta_mods()
	max_level = Meta.max_organ_level()
	if lvl_id != "":
		level = Meta.level(lvl_id)
		if not level.is_empty():
			level_id = lvl_id
			var lm: Dictionary = level.get("mods", {})
			for k in lm:
				mods[k] = float(mods.get(k, 1.0)) * float(lm[k])

## Wave indices (into Defs.waves) this run plays; empty = the full authored list.
func level_waves() -> Array:
	return level.get("waves", [])

## Can this organ be built in this run? (Genome unlocks; sandbox has everything.)
func organ_available(def_id: String) -> bool:
	if mode == "sandbox":
		return true
	if not bool(Defs.organ(def_id).get("locked", false)):
		return true
	return mode != "tutorial" and Meta.organ_unlocked(def_id)

## Max HP of an organ from its definition, the HP mods and its level.
func base_max_hp(o: Organ) -> float:
	var hp := Defs.num(o.def, "hp", 100.0)
	hp *= mod("heart_hp") if o.is_heart() else mod("organ_hp")
	return hp * pow(1.25, float(o.level - 1))

# ------------------------------------------------------------------ organ upgrades

func upgrade_cost(o: Organ) -> float:
	return roundf(organ_cost(o.def_id) * (0.6 if o.level <= 1 else 1.0))

## "" when the organ can be upgraded now, else a Loc key.
func can_upgrade(o: Organ) -> String:
	if o == null or o.is_heart():
		return "E_NOT_UPGRADABLE"
	if o.level >= max_level:
		return "E_MAX_LEVEL"
	if biomass < upgrade_cost(o):
		return "E_NO_BIOMASS"
	return ""

func upgrade_organ(o: Organ) -> bool:
	if can_upgrade(o) != "":
		return false
	biomass -= upgrade_cost(o)
	var ratio: float = o.hp / maxf(o.max_hp, 1.0)
	o.level += 1
	o.max_hp = base_max_hp(o)
	o.hp = minf(o.max_hp, o.max_hp * ratio + o.max_hp * 0.25)
	stats["upgrades"] = int(stats.get("upgrades", 0)) + 1
	organ_upgraded.emit(o)
	return true

func mod(key: String, default: float = 1.0) -> float:
	return float(mods.get(key, default)) * float(_temp_mods.get(key, 1.0))

# ------------------------------------------------------------------ active abilities

## "" when the ability can be used now, else a Loc key.
func can_use_ability(id: String) -> String:
	var d: Dictionary = Defs.abilities.get(id, {})
	if d.is_empty():
		return "E_UNKNOWN"
	var st: Dictionary = ability_state.get(id, {})
	if float(st.get("cd", 0.0)) > 0.0:
		return "E_COOLDOWN"
	if float(st.get("active", 0.0)) > 0.0:
		return "E_ACTIVE"
	if glucose < float(d.get("glucose_cost", 0)):
		return "E_NO_GLUCOSE"
	return ""

func use_ability(id: String) -> bool:
	if ended or can_use_ability(id) != "":
		return false
	var d: Dictionary = Defs.abilities[id]
	glucose -= float(d.get("glucose_cost", 0))
	ability_state[id] = {"cd": float(d.get("cooldown", 60)) * mod("ability_cooldown"), "active": float(d.get("duration", 0))}
	if id == "antibiotic":
		var killed := blood.count()
		for p in blood.pathogens:
			pathogen_killed.emit(blood.position_of(p))
		blood.pathogens = []
		stats["pathogens_caught"] += killed
		var cure_o := float(d.get("cure_organs", 0.6))
		last_cured = []
		for o in organs:
			if o.infection > 0.01:
				last_cured.append(o.id)
			o.infection = maxf(0.0, o.infection - cure_o)
		var cure_t := float(d.get("cure_tissue", 0.6))
		for i in grid.w * grid.h:
			if grid.tissue[i] != Grid.T_NECROTIC and grid.infection[i] > 0.0:
				grid.infection[i] = maxf(0.0, grid.infection[i] - cure_t)
		grid.tissue_dirty = true
	_refresh_temp_mods()
	ability_used.emit(id)
	return true

func _update_abilities(dt: float) -> void:
	var wear := 0.0
	for id in ability_state:
		var st: Dictionary = ability_state[id]
		st["cd"] = maxf(0.0, float(st.get("cd", 0.0)) - dt)
		if float(st.get("active", 0.0)) > 0.0:
			st["active"] = maxf(0.0, float(st["active"]) - dt)
			wear += float(Defs.abilities.get(id, {}).get("organ_wear", 0.0))
			if st["active"] <= 0.0:
				_refresh_temp_mods()
	if wear > 0.0:
		for o in organs:
			if not o.is_heart() and not o.has_role("wall"):
				o.damage(wear * dt)

func _refresh_temp_mods() -> void:
	_temp_mods.clear()
	for id in ability_state:
		if float(ability_state[id].get("active", 0.0)) > 0.0:
			var tm: Dictionary = Defs.abilities.get(id, {}).get("temp_mods", {})
			for k in tm:
				_temp_mods[k] = float(_temp_mods.get(k, 1.0)) * float(tm[k])

# ------------------------------------------------------------------ flush ("Промыть")
# A per-organ cure for glucose: the organ switches off for a few seconds while the infection washes
# out (BloodInfection.update applies flush.cure_rate while o.data["flush_t"] > 0). Numbers: the
# "flush" block of data/infection.json.

## Glucose a flush of this organ costs now: the more infected, the dearer.
func flush_cost(o: Organ) -> float:
	if o == null:
		return 0.0
	return roundf(Defs.flush_num("glucose_base", 15.0) + Defs.flush_num("glucose_per_infection", 35.0) * o.infection)

## Seconds a flush lasts at most (it ends early once the organ is clean).
func flush_duration() -> float:
	return Defs.flush_num("duration", 6.0)

func is_flushing(o: Organ) -> bool:
	return o != null and float(o.data.get("flush_t", 0.0)) > 0.0

## "" when the organ can be flushed now, else a Loc key. The heart keeps the antibiotic as its cure.
func can_flush(o: Organ) -> String:
	if o == null or o.is_heart():
		return "E_NOT_FLUSHABLE"
	if is_flushing(o):
		return "E_FLUSHING"
	if o.infection < Defs.flush_num("min_infection", 0.05):
		return "E_NOT_INFECTED"
	if glucose < flush_cost(o):
		return "E_NO_GLUCOSE"
	return ""

## Starts a flush: pays the glucose and rests the organ. A switched-off organ stays off afterwards.
func flush_organ(o: Organ) -> bool:
	if ended or can_flush(o) != "":
		return false
	glucose -= flush_cost(o)
	o.data["flush_t"] = flush_duration()
	o.data["flush_from"] = o.infection
	o.data["breed_t"] = 0.0
	stats["flushes"] = int(stats.get("flushes", 0)) + 1
	organ_flushed.emit(o)
	return true

func ability_active(id: String) -> bool:
	return float(ability_state.get(id, {}).get("active", 0.0)) > 0.0

## Buys a mutation from data/mutations.json with genes. Returns "" or a Loc error key.
func can_mutate(id: String) -> String:
	var d: Dictionary = Defs.mutations.get(id, {})
	if d.is_empty():
		return "E_UNKNOWN"
	if id in mutations:
		return "E_OWNED"
	for req in d.get("requires", []):
		if not (req in mutations):
			return "E_REQUIRES"
	if genes < int(d.get("cost", 1)):
		return "E_NO_GENES"
	return ""

func apply_mutation(id: String, free: bool = false) -> bool:
	if not free and can_mutate(id) != "":
		return false
	var d: Dictionary = Defs.mutations.get(id, {})
	if not free:
		genes -= int(d.get("cost", 1))
	mutations.append(id)
	var eff: Dictionary = d.get("effects", {})
	for k in eff:
		# the permanent multiplier only: mod() also includes active abilities' temporary
		# multipliers (Fever), which must not be baked in
		mods[k] = float(mods.get(k, 1.0)) * float(eff[k])
	grid.vessels_dirty = true
	notify.emit(Loc.t("N_MUTATION", [Loc.field(d, "name")]), "good")
	return true

func heart_strength() -> float:
	if heart == null:
		return 0.0
	# a wounded heart still pumps at >= 75%: damage hurts, but must not cascade into a death spiral
	var s := 0.75 + 0.25 * heart.hp / heart.max_hp
	if starving:
		s *= 0.75
	return s

func _update_vessels(dt: float) -> void:
	var ruptured: Array[Vector2i] = []
	for i in network.order:
		var s := network.stress[i]
		var maxhp := Defs.num(Defs.vessel(VesselNetwork.vessel_key(grid.vessel[i])), "hp", 60.0) * mod("vessel_hp")
		if s > 1.0:
			grid.vessel_hp[i] -= (s - 1.0) * 6.0 * dt
			if grid.vessel_hp[i] <= 0.0:
				ruptured.append(grid.cell_of(i))
		elif grid.vessel_hp[i] < maxhp:
			grid.vessel_hp[i] = minf(maxhp, grid.vessel_hp[i] + 2.0 * dt)
	for c in ruptured:
		_rupture(c)

func _rupture(c: Vector2i) -> void:
	var i := grid.idx(c)
	grid.vessel[i] = Grid.V_NONE
	grid.valve_closed[i] = 0
	grid.vessel_hp[i] = 0.0
	grid.vessels_dirty = true
	toxins = minf(100.0, toxins + 3.0)
	vessel_ruptured.emit(c)
	stats["ruptures"] += 1
	if _once("rupture", 20.0):
		notify.emit(Loc.t("N_RUPTURE"), "bad")

func _update_organs(dt: float) -> void:
	var gp := network.global_perfusion
	var tox_factor := 1.0 - clampf((toxins - 40.0) / 60.0, 0.0, 1.0) * 0.6
	var o2_factor := pow(oxygen, 0.8)
	# nerve boost from previous efficiencies
	for o in organs:
		o.boost = 1.0
	for n in organs:
		if n.has_role("nerve") and n.efficiency > 0.05:
			var r: float = n.num("radius", 6) * Grid.CELL
			for o in organs:
				if o != n and not o.is_heart() and o.center().distance_to(n.center()) <= r:
					o.boost = minf(1.6, o.boost + n.num("boost", 0.25) * n.efficiency)
	var supply := 0.0
	var demand := 0.0
	var g_in := 0.0
	var g_up := 0.0
	var b_in := 0.0
	var tox := 0.0
	var breed_at: float = Defs.infection_num("breed_threshold", 0.5)
	for o in organs:
		o.status.clear()
		var flow: float = o.num("flow")
		if o.is_heart():
			o.efficiency = heart_strength()
			o.perfusion = 1.0
			if starving:
				o.status.append("starving")
			if o.infection > 0.01:
				o.status.append("infected")
			if o.infection > breed_at and o.connected:
				o.status.append("breeding")
			supply += o.num("o2_out") * mod("o2_out")
			g_up += o.num("glucose_use") * pow(heart_bpm / 80.0, 1.5) * mod("heart_upkeep")
			g_in += o.num("glucose_out")
			b_in += o.num("biomass_out")
			tox += o.num("toxin_out")
			continue
		var flushing: bool = float(o.data.get("flush_t", 0.0)) > 0.0
		if not o.enabled:
			o.perfusion = 0.0
			o.efficiency = 0.0
			o.status.append("disabled")
			if flushing:
				o.status.append("flushing")
			continue
		# flushing ("Промыть"): the organ rests and does no work while the infection washes out.
		# The network is left alone, so nothing has to be rebuilt.
		if flushing:
			o.perfusion = 0.0
			o.efficiency = 0.0
			o.status.append("flushing")
			continue
		if flow <= 0.0:
			o.perfusion = 1.0
		elif not o.connected:
			o.perfusion = 0.0
			o.status.append("no_connection")
		else:
			o.perfusion = gp * o.delivery * o.pressure
			if gp < 0.95:
				o.status.append("heart_overloaded")
			if o.delivery < 0.9:
				o.status.append("vessel_overload")
			if o.pressure < 0.8:
				o.status.append("low_pressure")
		var e: float = o.perfusion
		if o.connected or flow <= 0.0:
			demand += o.num("o2_use")
			g_up += o.num("glucose_use") * mod("organ_upkeep")
		if not o.has_role("lung") and o.num("o2_use") > 0.0:
			e *= o2_factor
			if oxygen < 0.9:
				o.status.append("low_oxygen")
		if tox_factor < 0.99:
			e *= tox_factor
			o.status.append("toxins")
		if starving:
			e *= 0.25
			o.status.append("starving")
		if o.infection > 0.01:
			e *= 1.0 - o.infection * 0.6
			o.status.append("infected")
			if o.infection > breed_at and o.connected:
				o.status.append("breeding")
		e *= o.boost * o.level_mult() * synergy_mult(o)
		if condition != null:
			e *= condition.organ_factor(o)
		if o.has_role("harvester"):
			e *= _harvest(o, e, dt)
		o.efficiency = e
		supply += o.num("o2_out") * e * mod("o2_out")
		g_in += o.num("glucose_out") * e * mod("glucose_out")
		b_in += o.num("biomass_out") * e * mod("biomass_out")
		tox += o.num("toxin_out") * e * mod("toxin_out")
		tox -= o.num("toxin_filter") * e * mod("toxin_filter")
		# membranes / walls regenerate with glucose
		var regen: float = o.num("regen") * mod("regen")
		if regen > 0.0 and o.hp < o.max_hp and glucose > 0.0:
			var amt := minf(regen * dt * (0.25 if starving else 1.0), o.max_hp - o.hp)
			o.heal(amt)
			glucose = maxf(0.0, glucose - amt * o.num("glucose_per_hp", 0.02))
	_update_repair(dt)
	_homeostasis_assist(dt)
	o2_supply = supply
	o2_demand = demand
	var target := 1.0 if demand <= 0.001 else minf(1.0, supply / demand)
	oxygen = lerpf(oxygen, target, 1.0 - exp(-dt * 1.2))
	glucose_income = g_in
	glucose_upkeep = g_up
	biomass_income = b_in
	glucose = clampf(glucose + (g_in - g_up) * dt, 0.0, GLUCOSE_CAP)
	biomass += b_in * dt
	toxin_rate = tox - 0.04
	toxins = clampf(toxins + toxin_rate * dt, 0.0, 100.0)
	var was_starving := starving
	starving = glucose <= 0.01 and g_up > g_in
	if starving and not was_starving:
		notify.emit(Loc.t("N_STARVING"), "bad")
	# damage from homeostasis failures
	if starving and heart != null:
		heart.damage(5.0 * dt)
	if toxins > 70.0:
		var td := (toxins - 70.0) * 0.15 * dt
		for o in organs:
			o.damage(td)
		if _once("toxins", 25.0):
			notify.emit(Loc.t("N_TOXINS"), "warn")
	if oxygen < 0.5 and o2_demand > 0.0 and _once("oxygen", 30.0):
		notify.emit(Loc.t("N_OXYGEN"), "warn")
	if network.global_perfusion < 0.7 and _once("heart_load", 30.0):
		notify.emit(Loc.t("N_HEART_LOAD"), "warn")

var _assist_t := 0.0

## Optional accessibility helper (settings: homeostasis_assist): steers the pulse automatically —
## up when organs lack blood and vessels have headroom, down when vessels strain or glucose runs out.
func _homeostasis_assist(dt: float) -> void:
	if not bool(Game.settings.get("homeostasis_assist", false)) or mode == "tutorial":
		return
	_assist_t += dt
	if _assist_t < 1.5:
		return
	_assist_t = 0.0
	var target := heart_bpm
	if network.max_stress > 0.98 or starving or glucose < 25.0:
		target -= 4.0
	elif network.global_perfusion < 0.97 and network.max_stress < 0.85:
		target += 4.0
	elif network.global_perfusion >= 0.999 and heart_bpm > 80.0 and network.max_stress < 0.6:
		target -= 2.0   # drift back to a calm resting pulse to save glucose
	set_bpm(target)

## Repair organs (stem cell): mend damaged organs and vessels around them, paying glucose.
func _update_repair(dt: float) -> void:
	for r in organs:
		if not r.has_role("repair"):
			continue
		r.data["healing"] = false
		if r.efficiency <= 0.05 or glucose <= 0.0:
			continue
		var rad: float = r.num("repair_radius", 4.0)
		var ctr: Vector2 = r.center()
		var budget: float = r.num("repair_rate", 8.0) * r.efficiency * dt
		var spent := 0.0
		for o in organs:
			if o == r or o.hp >= o.max_hp or budget - spent <= 0.0:
				continue
			if o.center().distance_to(ctr) <= rad * Grid.CELL:
				var amt := minf(o.max_hp - o.hp, budget - spent)
				o.heal(amt)
				spent += amt
		var rr := int(ceil(rad))
		var rc := Grid.world_to_cell(ctr)
		for y in range(rc.y - rr, rc.y + rr + 1):
			for x in range(rc.x - rr, rc.x + rr + 1):
				if budget - spent <= 0.0:
					break
				var c := Vector2i(x, y)
				if not grid.in_bounds(c):
					continue
				var i := grid.idx(c)
				var v := grid.vessel[i]
				if v == Grid.V_NONE:
					continue
				var vmax := Defs.num(Defs.vessel(VesselNetwork.vessel_key(v)), "hp", 60.0) * mod("vessel_hp")
				if grid.vessel_hp[i] < vmax:
					var amt := minf(vmax - grid.vessel_hp[i], budget - spent)
					grid.vessel_hp[i] += amt
					spent += amt
		if spent > 0.0:
			r.data["healing"] = true
			glucose = maxf(0.0, glucose - spent * r.num("glucose_per_hp", 0.02))

## Harvester (gut): drains nutrient cells under its footprint. Returns 0..1 factor.
func _harvest(o: Organ, e: float, dt: float) -> float:
	var cells_with := 0
	var total := 0
	for c in o.cells():
		total += 1
		var i := grid.idx(c)
		if grid.tissue[i] == Grid.T_NUTRIENT and grid.nutrient[i] > 0.0:
			cells_with += 1
	if cells_with == 0:
		o.status.append("depleted")
		return 0.0
	var drain := o.num("drain", 1.5) * e * dt / cells_with * mod("nutrient_drain")
	for c in o.cells():
		var i := grid.idx(c)
		if grid.tissue[i] == Grid.T_NUTRIENT and grid.nutrient[i] > 0.0:
			grid.nutrient[i] = maxf(0.0, grid.nutrient[i] - drain)
			if grid.nutrient[i] <= 0.0:
				grid.tissue_dirty = true
	return float(cells_with) / total

## Tissue creep: diffusion with decay; wounds/necrotic cells are permanent sources.
## Glucose surplus slows decay (overfeeding the body feeds the infection).
func _update_creep(dt: float) -> void:
	var w := grid.w
	var h := grid.h
	var inf := grid.infection
	var nxt := inf.duplicate()
	var k := 0.035 * (1.4 - (glucose / GLUCOSE_CAP) * 0.8) * mod("creep_decay")
	var D := 0.16
	var lymph_cells := {}
	for o in organs:
		if o.has_role("lymph") and o.efficiency > 0.1:
			var r := int(o.num("cleanse_radius", 4))
			for y in range(o.cell.y - r, o.cell.y + o.size.y + r):
				for x in range(o.cell.x - r, o.cell.x + o.size.x + r):
					lymph_cells[y * w + x] = true
	var changed := false
	for y in h:
		for x in w:
			var i := y * w + x
			var t := grid.tissue[i]
			if t == Grid.T_NECROTIC:
				nxt[i] = 1.0
				continue
			if t != Grid.T_TISSUE and t != Grid.T_NUTRIENT:
				nxt[i] = 0.0
				continue
			var v := inf[i]
			# clean cell with clean neighbours: nothing to diffuse (the vast majority of cells)
			if v == 0.0 and (x == 0 or inf[i - 1] == 0.0) and (x == w - 1 or inf[i + 1] == 0.0) 					and (y == 0 or inf[i - w] == 0.0) and (y == h - 1 or inf[i + w] == 0.0):
				continue
			var lap := 0.0
			var nb := 0
			if x > 0 and _creep_ground(i - 1):
				lap += inf[i - 1]; nb += 1
			if x < w - 1 and _creep_ground(i + 1):
				lap += inf[i + 1]; nb += 1
			if y > 0 and _creep_ground(i - w):
				lap += inf[i - w]; nb += 1
			if y < h - 1 and _creep_ground(i + w):
				lap += inf[i + w]; nb += 1
			lap -= nb * v
			var kk := k * (5.0 if lymph_cells.has(i) else 1.0)
			var nv := clampf(v + dt * (D * lap - kk * v), 0.0, 1.0)
			if nv < 0.02:
				nv = 0.0
			if absf(nv - v) > 0.01:
				changed = true
			nxt[i] = nv
	grid.infection = nxt
	if changed:
		grid.tissue_dirty = true
	# creep hurts what stands on it and seeps into vessels
	for o in organs:
		var m := 0.0
		for c in o.cells():
			m = maxf(m, nxt[grid.idx(c)])
		if m > 0.3:
			o.damage(m * 3.0 * dt)
	for i in network.order:
		if nxt[i] > 0.5:
			grid.vessel_hp[i] -= nxt[i] * 2.0 * dt
			if rng.randf() < 0.03 * dt * nxt[i]:
				blood.inject(grid.cell_of(i), 1)
			if grid.vessel_hp[i] <= 0.0:
				_rupture(grid.cell_of(i))

func _creep_ground(i: int) -> bool:
	var t := grid.tissue[i]
	return t == Grid.T_TISSUE or t == Grid.T_NUTRIENT or t == Grid.T_NECROTIC

func _cleanup_dead() -> void:
	# in the tutorial the heart cannot die: mistakes are for learning, not for losing
	if mode == "tutorial" and heart != null:
		heart.hp = maxf(heart.hp, heart.max_hp * 0.35)
	var dead: Array = []
	for o in organs:
		if o.hp <= 0.0:
			dead.append(o)
	for o in dead:
		if o == heart:
			remove_organ(o, true)
			end_game(false)
			return
		remove_organ(o, true)
		stats["organs_lost"] += 1
		notify.emit(Loc.t("N_ORGAN_LOST", [Loc.field(o.def, "name")]), "bad")

func _once(key: String, cooldown: float) -> bool:
	var last: float = _warned.get(key, -1e9)
	if time - last < cooldown:
		return false
	_warned[key] = time
	return true

func end_game(victory: bool) -> void:
	if ended:
		return
	ended = true
	var waves_done := int(stats.get("max_wave", 0))
	if victory and level_id != "":
		waves_done = level_waves().size()
	if mode == "campaign" and level_id != "":
		var ratio: float = heart.hp / maxf(heart.max_hp, 1.0) if heart != null else 0.0
		meta_result = Meta.record_result(level_id, victory, ratio, waves_done)
	elif mode == "endless":
		meta_result = Meta.record_endless(waves_done)
	# a finished run must not come back through "Continue" (that would undo a defeat or pay a
	# ward's reward twice): drop the autosave. Debug / bot runs never touch the player's files.
	if OS.get_cmdline_user_args().is_empty():
		_drop_own_autosave()
	game_over.emit(victory)

## Deletes the autosave when it belongs to this run. Another run's save (this run ended before
## its first wave wrote one, e.g. a tutorial or a quick defeat) keeps its "Continue".
func _drop_own_autosave() -> void:
	if not FileAccess.file_exists(AUTOSAVE_PATH):
		return
	var d: Dictionary = read_save_file(AUTOSAVE_PATH)
	if not d.is_empty() and (int(d.get("seed", 0)) != seed_value or str(d.get("mode", "")) != mode
			or str(d.get("level_id", "")) != level_id):
		return
	DirAccess.remove_absolute(ProjectSettings.globalize_path(AUTOSAVE_PATH))

# ------------------------------------------------------------------ resources API

func spend_glucose(amount: float) -> bool:
	if glucose < amount:
		return false
	glucose -= amount
	return true

func add_biomass(amount: float) -> void:
	biomass += amount

func add_glucose(amount: float) -> void:
	glucose = clampf(glucose + amount, 0.0, GLUCOSE_CAP)

func set_bpm(v: float) -> void:
	heart_bpm = clampf(v, BPM_MIN, BPM_MAX)

# ------------------------------------------------------------------ build API
## All can_* return "" when allowed, otherwise a Loc key explaining why.

func organ_cost(def_id: String) -> float:
	return roundf(Defs.num(Defs.organ(def_id), "cost", 0.0) * mod("build_cost"))

func vessel_cost(kind: String) -> float:
	return Defs.num(Defs.vessel(kind), "cost", 1.0) * mod("build_cost")

func can_place_organ(def_id: String, at: Vector2i) -> String:
	var d := Defs.organ(def_id)
	if d.is_empty():
		return "E_UNKNOWN"
	if not bool(d.get("buildable", true)):
		return "E_NOT_BUILDABLE"
	if not organ_available(def_id):
		return "E_LOCKED"
	var s = d.get("size", [1, 1])
	var needs_nutrient := bool(d.get("needs_nutrient", false))
	var has_nutrient := false
	for y in int(s[1]):
		for x in int(s[0]):
			var c := at + Vector2i(x, y)
			if not grid.in_bounds(c) or not grid.is_buildable_ground(c):
				return "E_BAD_GROUND"
			var i := grid.idx(c)
			if grid.occupant[i] != -1 or grid.vessel[i] != Grid.V_NONE:
				return "E_OCCUPIED"
			if grid.tissue[i] == Grid.T_NUTRIENT and grid.nutrient[i] > 0.0:
				has_nutrient = true
	if needs_nutrient and not has_nutrient:
		return "E_NEEDS_NUTRIENT"
	if biomass < organ_cost(def_id):
		return "E_NO_BIOMASS"
	return ""

func place_organ(def_id: String, at: Vector2i, free: bool = false) -> Organ:
	if not free and can_place_organ(def_id, at) != "":
		return null
	var o := Organ.new()
	o.setup(next_organ_id, def_id, Defs.organ(def_id), at)
	next_organ_id += 1
	o.max_hp = base_max_hp(o)
	o.hp = o.max_hp
	_add_organ(o)
	if not free:
		biomass -= organ_cost(def_id)
		stats["organs_built"] += 1
	return o

func _add_organ(o: Organ) -> void:
	_syn_dirty = true
	organs.append(o)
	organ_by_id[o.id] = o
	for c in o.cells():
		grid.occupant[grid.idx(c)] = o.id
	if o.is_heart():
		heart = o
	grid.vessels_dirty = true
	grid.occupancy_dirty = true
	organ_added.emit(o)

## Organs whose footprint touches this one's (edge neighbours), each once.
func neighbours_of(o: Organ) -> Array:
	var out: Array = []
	for c in o.border_cells():
		var oid := grid.get_occupant(c)
		if oid >= 0 and oid != o.id:
			var n = organ_by_id.get(oid)
			if n != null and not out.has(n):
				out.append(n)
	return out

func synergy_mult(o: Organ) -> float:
	if _syn_dirty:
		_update_synergy()
	var e: Array = synergy.get(o.id, [])
	return float(e[0]) if not e.is_empty() else 1.0

func _update_synergy() -> void:
	_syn_dirty = false
	synergy.clear()
	for o in organs:
		var rules: Array = o.def.get("synergy", [])
		if rules.is_empty():
			continue
		var mult := 1.0
		var partners: Array = []
		var nbs := neighbours_of(o)
		for r in rules:
			for n in nbs:
				if n.def_id == str(r.get("with", "")):
					mult += float(r.get("bonus", 0.0))
					partners.append(n.id)
					break
		if mult > 1.0:
			synergy[o.id] = [mult, partners]

## Bonus an organ of this kind would get at `at` (build preview).
func synergy_preview(def_id: String, at: Vector2i) -> float:
	var d := Defs.organ(def_id)
	var rules: Array = d.get("synergy", [])
	var bonus := 0.0
	if rules.is_empty():
		return bonus
	var probe := Organ.new()
	probe.setup(-1, def_id, d, at)
	var nbs := neighbours_of(probe)
	for r in rules:
		for n in nbs:
			if n.def_id == str(r.get("with", "")):
				bonus += float(r.get("bonus", 0.0))
				break
	return bonus

func remove_organ(o: Organ, destroyed: bool = false) -> void:
	_syn_dirty = true
	if not organ_by_id.has(o.id):
		return
	organs.erase(o)
	organ_by_id.erase(o.id)
	for c in o.cells():
		if grid.in_bounds(c) and grid.occupant[grid.idx(c)] == o.id:
			grid.occupant[grid.idx(c)] = -1
	if o == heart and not destroyed:
		heart = null
	grid.vessels_dirty = true
	grid.occupancy_dirty = true
	organ_removed.emit(o, destroyed)

func can_place_vessel(c: Vector2i, kind: String = "vessel") -> String:
	if not grid.in_bounds(c) or not grid.is_buildable_ground(c):
		return "E_BAD_GROUND"
	var i := grid.idx(c)
	if grid.occupant[i] != -1:
		return "E_OCCUPIED"
	var cur := grid.vessel[i]
	var want := _vessel_type(kind)
	if cur == want:
		return "E_OCCUPIED"
	var cost := vessel_cost(kind)
	if cur != Grid.V_NONE:
		cost -= vessel_cost(VesselNetwork.vessel_key(cur))  # upgrade / replace pays the difference
	if biomass < maxf(cost, 0.0):
		return "E_NO_BIOMASS"
	return ""

## Places or replaces (upgrades) a vessel. kind: "vessel" | "artery" | "valve".
func place_vessel(c: Vector2i, kind: String = "vessel") -> bool:
	if can_place_vessel(c, kind) != "":
		return false
	var i := grid.idx(c)
	var cur := grid.vessel[i]
	var cost := vessel_cost(kind)
	if cur != Grid.V_NONE:
		cost -= vessel_cost(VesselNetwork.vessel_key(cur))
	biomass -= maxf(cost, 0.0)
	grid.vessel[i] = _vessel_type(kind)
	grid.vessel_hp[i] = Defs.num(Defs.vessel(kind), "hp", 60.0) * mod("vessel_hp")
	grid.valve_closed[i] = 0
	grid.vessels_dirty = true
	return true

func _vessel_type(kind: String) -> int:
	match kind:
		"artery":
			return Grid.V_ARTERY
		"valve":
			return Grid.V_VALVE
	return Grid.V_VESSEL

## Removes an organ or vessel at cell, refunding 50% (heart cannot be removed).
func remove_at(c: Vector2i) -> bool:
	if not grid.in_bounds(c):
		return false
	var i := grid.idx(c)
	var oid := grid.occupant[i]
	if oid != -1:
		var o: Organ = organ_by_id.get(oid)
		if o == null or o.is_heart():
			return false
		# infected tissue is not recyclable, and cutting it out bursts it: the germs inside
		# spill into the blood and the ground it stood on turns to mould
		last_refund = organ_cost(o.def_id) * 0.5 * (o.hp / o.max_hp) * (1.0 - o.infection)
		biomass += last_refund
		if will_burst(o):
			_burst_infected(o)
		remove_organ(o, false)
		return true
	if grid.vessel[i] != Grid.V_NONE:
		last_refund = vessel_cost(VesselNetwork.vessel_key(grid.vessel[i])) * 0.5
		biomass += last_refund
		grid.vessel[i] = Grid.V_NONE
		grid.valve_closed[i] = 0
		grid.vessels_dirty = true
		return true
	return false

## True when removing this organ now bursts it (infected tissue): the inspector warns on its key.
func will_burst(o: Organ) -> bool:
	return o != null and not o.is_heart() and o.infection > Defs.infection_num("burst_threshold", 0.05)

func _burst_infected(o: Organ) -> void:
	var n := int(ceil(o.infection * 3.0 * float(o.size.x * o.size.y)))
	var ports: PackedInt32Array = network.ports.get(o.id, PackedInt32Array())
	if ports.size() > 0:
		for k in n:
			blood.inject(grid.cell_of(ports[rng.randi() % ports.size()]), 1, o.id)
	for c in o.cells():
		var i := grid.idx(c)
		grid.infection[i] = maxf(grid.infection[i], 0.45 + 0.55 * o.infection)
	grid.tissue_dirty = true
	# the burst's own sound first, so the HUD skips the toast's sound
	organ_burst.emit(o)
	notify.emit(Loc.t("N_INFECTED_BURST"), "bad")

func toggle_valve(c: Vector2i) -> bool:
	if not grid.in_bounds(c):
		return false
	var i := grid.idx(c)
	if grid.vessel[i] != Grid.V_VALVE:
		return false
	grid.valve_closed[i] = 0 if grid.valve_closed[i] == 1 else 1
	grid.vessels_dirty = true
	return true

func toggle_organ(o: Organ) -> void:
	if o.is_heart():
		return
	o.enabled = not o.enabled
	grid.vessels_dirty = true

func damage_vessel(c: Vector2i, amount: float) -> void:
	if not grid.in_bounds(c):
		return
	var i := grid.idx(c)
	if grid.vessel[i] == Grid.V_NONE:
		return
	grid.vessel_hp[i] -= amount
	if grid.vessel_hp[i] <= 0.0:
		_rupture(c)

func organ_at(c: Vector2i) -> Organ:
	var oid := grid.get_occupant(c)
	return organ_by_id.get(oid) if oid != -1 else null

## Everything the inspector needs about a cell.
func get_cell_info(c: Vector2i) -> Dictionary:
	if not grid.in_bounds(c):
		return {}
	var i := grid.idx(c)
	var info := {
		"cell": c,
		"tissue": grid.tissue[i],
		"nutrient": grid.nutrient[i],
		"infection": grid.infection[i],
		"vessel": grid.vessel[i],
	}
	if grid.vessel[i] != Grid.V_NONE and network.dist.size() == grid.w * grid.h:
		info["vessel_kind"] = VesselNetwork.vessel_key(grid.vessel[i])
		info["dist"] = network.dist[i]
		info["load"] = network.load[i]
		info["capacity"] = network.capacity[i]
		info["stress"] = network.stress[i]
		info["hp"] = grid.vessel_hp[i]
		info["valve_closed"] = grid.valve_closed[i] == 1
		info["pressure"] = network.pressure_at(network.dist[i], heart, mod("heart_range")) if heart else 0.0
	var o := organ_at(c)
	if o != null:
		info["organ"] = o
	return info

# ------------------------------------------------------------------ save / load

func to_save() -> Dictionary:
	var org := []
	for o in organs:
		org.append(o.to_save())
	var sys := {}
	for k in systems:
		if systems[k].has_method("to_save"):
			sys[k] = systems[k].to_save()
	return {
		"version": SAVE_VERSION,
		"ended": ended,   # true for saves written after the run ended (the menu must not resume them)
		"seed": seed_value, "mode": mode, "time": time, "genes": genes,
		"mods": mods, "mutations": mutations, "difficulty": difficulty, "stats": stats,
		"level_id": level_id, "max_level": max_level,
		"abilities": ability_state,
		"biomass": biomass, "glucose": glucose, "toxins": toxins, "oxygen": oxygen, "bpm": heart_bpm,
		"w": grid.w, "h": grid.h,
		"tissue": Marshalls.raw_to_base64(grid.tissue),
		"nutrient": Marshalls.raw_to_base64(grid.nutrient.to_byte_array()),
		"infection": Marshalls.raw_to_base64(grid.infection.to_byte_array()),
		"vessel": Marshalls.raw_to_base64(grid.vessel),
		"vessel_hp": Marshalls.raw_to_base64(grid.vessel_hp.to_byte_array()),
		"valve_closed": Marshalls.raw_to_base64(grid.valve_closed),
		"breaches": grid.breaches.map(func(b): return [b.x, b.y]),
		"organs": org, "next_organ_id": next_organ_id,
		"pathogens": blood.to_save(),
		"systems": sys,
	}

func load_save(d: Dictionary) -> void:
	seed_value = int(d.get("seed", 1))
	mode = str(d.get("mode", "campaign"))
	rng.seed = seed_value + int(d.get("time", 0))
	time = float(d.get("time", 0.0))
	genes = int(d.get("genes", 0))
	mods = d.get("mods", {})
	difficulty = str(d.get("difficulty", "normal"))
	level_id = str(d.get("level_id", ""))
	level = Meta.level(level_id) if level_id != "" else {}
	max_level = int(d.get("max_level", 2))
	ability_state = d.get("abilities", {})
	_refresh_temp_mods()
	var st: Dictionary = d.get("stats", {})
	for k in st:
		stats[k] = int(st[k])
	mutations = d.get("mutations", [])
	biomass = float(d["biomass"]); glucose = float(d["glucose"]); toxins = float(d["toxins"])
	oxygen = float(d.get("oxygen", 1.0)); heart_bpm = float(d.get("bpm", 80.0))
	grid = Grid.new(int(d["w"]), int(d["h"]))
	grid.tissue = Marshalls.base64_to_raw(d["tissue"])
	grid.nutrient = Marshalls.base64_to_raw(d["nutrient"]).to_float32_array()
	grid.infection = Marshalls.base64_to_raw(d["infection"]).to_float32_array()
	grid.vessel = Marshalls.base64_to_raw(d["vessel"])
	grid.vessel_hp = Marshalls.base64_to_raw(d["vessel_hp"]).to_float32_array()
	grid.valve_closed = Marshalls.base64_to_raw(d["valve_closed"])
	grid.breaches.clear()
	for b in d.get("breaches", []):
		grid.breaches.append(Vector2i(int(b[0]), int(b[1])))
	blood = BloodInfection.new(self)
	organs.clear()
	organ_by_id.clear()
	heart = null
	for od in d["organs"]:
		var o := Organ.new()
		o.setup(int(od["id"]), str(od["def"]), Defs.organ(str(od["def"])), Vector2i(int(od["x"]), int(od["y"])))
		o.level = int(od.get("level", 1))
		o.max_hp = base_max_hp(o)
		o.hp = minf(float(od["hp"]), o.max_hp); o.enabled = bool(od.get("enabled", true)); o.infection = float(od.get("infection", 0.0))
		# old or damaged saves: no "data" (or not a dictionary) means no flush, no breeding timer
		var saved_data = od.get("data", {})
		if typeof(saved_data) == TYPE_DICTIONARY:
			o.data = saved_data
		_add_organ(o)
	next_organ_id = int(d.get("next_organ_id", organs.size() + 1))
	blood.from_save(d.get("pathogens", []))
	grid.vessels_dirty = true
	grid.tissue_dirty = true

## Call after all systems have been created and setup(sim) was called on them.
func load_systems(d: Dictionary) -> void:
	var sys: Dictionary = d.get("systems", {})
	for k in sys:
		if systems.has(k) and systems[k].has_method("from_save"):
			systems[k].from_save(sys[k])

func save_to_file(path: String) -> bool:
	# write to a temp file first, then swap: a crash mid-write never destroys the previous save
	var tmp := path + ".tmp"
	var ft := FileAccess.open(tmp, FileAccess.WRITE)
	if ft == null:
		return false
	ft.store_string(JSON.stringify(to_save()))
	ft.close()
	var real := ProjectSettings.globalize_path(path)
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(real)
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), real) == OK

## True when `d` looks like a complete save this version can load.
static func is_valid_save(d: Dictionary) -> bool:
	for k in ["version", "w", "h", "tissue", "nutrient", "infection", "vessel", "vessel_hp", "valve_closed", "organs", "biomass", "glucose", "toxins"]:
		if not d.has(k):
			return false
	if int(d["version"]) > SAVE_VERSION:
		return false
	var n := int(d["w"]) * int(d["h"])
	if n <= 0 or Marshalls.base64_to_raw(str(d["tissue"])).size() != n:
		return false
	var has_heart := false
	for od in d["organs"]:
		if typeof(od) == TYPE_DICTIONARY and str(od.get("def", "")) == "heart":
			has_heart = true
	return has_heart

static func read_save_file(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if typeof(d) == TYPE_DICTIONARY else {}
