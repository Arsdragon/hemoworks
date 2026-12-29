class_name Conditions
extends Node2D
## Level diseases. Every campaign ward is a different illness with its own rule
## (data/campaign.json -> level "condition": {"id", "every", ...}). Logic runs on sim ticks, so it
## pauses and speeds up with the game; the visible parts (soot, mucus, plaque) are drawn here,
## under the organs. Sim / VesselNetwork ask organ_factor(), capacity_mult() and heart_factor().
##
##   cold          mucus blobs near the wounds slow enemies down (a gentle first ward)
##   bacteremia    germs appear in the blood on their own every few seconds
##   poisoning     periodic toxin surges on top of x1.5 toxin output
##   smoker        soot patches choke lungs; coughing fits stun enemies but tear at vessels
##   diabetes      too much glucose corrodes vessels; guts work in sugar surges
##   atherosclerosis  plaque builds up in vessels and narrows them until they are rebuilt
##   arrhythmia    the heart regularly stumbles and pumps at half strength for a few seconds
##   allergy       pollen clouds drift over the map: vessels inside swell (less capacity) and
##                 mast cells inside overreact, scalding the organs around them
##   thrombosis    clots form in vessels and block them completely until they dissolve
##   tumor         a growing tumour (a stationary enemy) steals glucose and spreads mould;
##                 more seed over time, and the ward is only won once they are all destroyed
##   autoimmune    every so often one of your defenders turns on its own neighbours; switch it off

var sim
var id := ""
var cfg := {}
var _t := 0.0
var _event_t := 0.0
var soot: Array = []      # {"c": Vector2 px, "r": float px, "s": int seed}
var mucus: Array = []     # {"c": Vector2 px, "r": float px, "life": float}
var plaque := {}          # vessel cell index -> vessel type it grew on
var _stutter := 0.0
var clouds: Array = []    # allergy: {"c": Vector2 px, "v": Vector2 px/s, "r": float px}
var clots := {}           # thrombosis: vessel cell index -> seconds left
var rogue_id := -1        # autoimmune: organ id that is currently rebelling
var rogue_t := 0.0
var _slow_t := 0.0        # shared 1 s timer for the slower per-second effects
var _sugar_t := 0.0
var _notified := {}
var _rng := RandomNumberGenerator.new()

const MUCUS_LIFE := 70.0

var _restored := false


func setup(s) -> void:
	sim = s
	cfg = s.level.get("condition", {})
	id = str(cfg.get("id", ""))
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var flow := preload("res://scripts/view/microcirculation.gd").new()
	add_child(flow)
	flow.setup(s, id == "diabetes")
	_rng.seed = int(s.seed_value) * 31 + 7
	if id == "":
		return
	s.condition = self
	s.systems["condition"] = self
	s.ticked.connect(_on_tick)
	_event_t = float(cfg.get("first", cfg.get("every", 60.0)))
	if id == "smoker":
		_make_soot()
	if id == "allergy":
		_make_clouds()
	if id == "tumor":
		_seed_tumor.call_deferred()


func _seed_tumor() -> void:
	# World restores saved enemies synchronously after setup. Starting a fresh
	# tumour here on every load would multiply them, even after eradication.
	if not _restored:
		_spawn_tumor()

# ------------------------------------------------------------------ hooks used by Sim / network

## Work multiplier for an organ (Sim._update_organs).
func organ_factor(o) -> float:
	match id:
		"smoker":
			if _in_soot(o.center()):
				return 0.55 if o.has_role("lung") else 0.9
		"diabetes":
			if o.has_role("harvester"):
				return 0.65 + 0.55 * (0.5 + 0.5 * sin(_t * TAU / 45.0))
	return 1.0

## Capacity multiplier of a vessel cell (VesselNetwork.rebuild).
func capacity_mult(i: int) -> float:
	var m := 0.35 if plaque.has(i) else 1.0
	if id == "allergy" and not clouds.is_empty() and _in_cloud(Grid.cell_center(sim.grid.cell_of(i))):
		m *= float(cfg.get("swell", 0.6))
	return m

## A clot blocks the vessel cell completely (VesselNetwork._mark_cells).
func blocks(i: int) -> bool:
	return clots.has(i)

## Heart output multiplier (VesselNetwork.compute).
func heart_factor() -> float:
	return 0.5 if _stutter > 0.0 else 1.0

func is_stuttering() -> bool:
	return _stutter > 0.0

## One short line for the HUD: what the disease is doing / when it strikes next.
func status_line() -> String:
	var sec: int = maxi(0, int(ceil(_event_t)))
	var started: bool = _waves_started()
	match id:
		"cold":
			return Loc.t("CS_COLD", [mucus.size()])
		"bacteremia":
			return Loc.t("CS_BACTERIA", [sec]) if started else Loc.t("CS_CALM")
		"poisoning":
			return Loc.t("CS_TOXIN", [sec]) if started else Loc.t("CS_CALM")
		"smoker":
			return Loc.t("CS_COUGH", [sec]) if started else Loc.t("CS_CALM")
		"diabetes":
			return Loc.t("CS_SUGAR_BAD") if sim.glucose >= float(cfg.get("limit", 220.0)) else Loc.t("CS_SUGAR_OK", [int(cfg.get("limit", 220.0))])
		"atherosclerosis":
			return Loc.t("CS_PLAQUE", [plaque.size(), sec]) if started else Loc.t("CS_CALM")
		"arrhythmia":
			if _stutter > 0.0:
				return Loc.t("CS_ARRHYTHMIA_NOW")
			return Loc.t("CS_ARRHYTHMIA", [sec]) if started else Loc.t("CS_CALM")
		"allergy":
			return Loc.t("CS_ALLERGY", [clouds.size()])
		"thrombosis":
			return Loc.t("CS_CLOTS", [clots.size(), sec]) if started else Loc.t("CS_CALM")
		"tumor":
			return Loc.t("CS_TUMOR", [_tumors().size()])
		"autoimmune":
			if rogue_id >= 0:
				var o = sim.organ_by_id.get(rogue_id)
				if o != null:
					return Loc.t("CS_ROGUE_NOW", [Loc.field(o.def, "name"), int(ceil(rogue_t))])
			return Loc.t("CS_ROGUE", [sec]) if started else Loc.t("CS_CALM")
	return ""

# ------------------------------------------------------------------ tick

func _world():
	return get_parent()

## Periodic events start with the first wave; the build phase before it stays calm.
func _waves_started() -> bool:
	var w = _world()
	return w != null and w.get("waves") != null and int(w.waves.wave) >= 1

func _on_tick() -> void:
	if sim == null or sim.ended:
		return
	var dt := 1.0 / Sim.TICK_RATE
	_t += dt
	match id:
		"cold":
			_tick_cold(dt)
		"atherosclerosis":
			_clean_plaque()
	if _stutter > 0.0:
		_stutter = maxf(0.0, _stutter - dt)
	if id == "diabetes":
		_tick_sugar(dt)
	match id:
		"allergy":
			_tick_clouds(dt)
		"thrombosis":
			_tick_clots(dt)
		"tumor":
			_tick_tumors(dt)
		"autoimmune":
			_tick_rogue(dt)
	if not _waves_started() and id != "cold":
		return
	_event_t -= dt
	if _event_t > 0.0:
		return
	_event_t = float(cfg.get("every", 60.0))
	match id:
		"cold":
			_spawn_mucus()
		"bacteremia":
			_bacteria_burst()
		"poisoning":
			_toxin_surge()
		"smoker":
			_cough()
		"atherosclerosis":
			_grow_plaque()
		"arrhythmia":
			_stumble()
		"thrombosis":
			_form_clots()
		"tumor":
			if _tumors().size() < int(cfg.get("max", 3)):
				_spawn_tumor(true)
		"autoimmune":
			_start_rogue()

func _process(_d: float) -> void:
	if id != "":
		queue_redraw()

func _notify(key: String, kind: String = "bad", every: float = 0.0, args: Array = []) -> void:
	if every > 0.0 and _t - float(_notified.get(key, -1e9)) < every:
		return
	_notified[key] = _t
	sim.notify.emit(Loc.t(key, args), kind)

## A disease event: its sting, then its toast (sound first, so the HUD skips the toast's own
## sound). Throttled together with the toast, so a frequent event does not sting every time.
func _flare(key: String, kind: String = "bad", every: float = 0.0, args: Array = [], sound: String = "condition_flare") -> void:
	if every > 0.0 and _t - float(_notified.get(key, -1e9)) < every:
		return
	Audio.play_sfx(sound)
	_notify(key, kind, every, args)

func _fx():
	var w = _world()
	return w.get("fx") if w != null else null

func _shake(amount: float) -> void:
	var w = _world()
	if w != null and w.has_method("_shake"):
		w._shake(amount)

# ------------------------------------------------------------------ cold: mucus

func _spawn_mucus() -> void:
	var g: Grid = sim.grid
	if g.breaches.is_empty() or mucus.size() >= int(cfg.get("max", 8)):
		return
	var b: Vector2i = g.breaches[_rng.randi() % g.breaches.size()]
	for attempt in 20:
		var c := b + Vector2i(_rng.randi_range(-8, 8), _rng.randi_range(-8, 8))
		if g.in_bounds(c) and g.is_walkable(c) and Vector2(c - b).length() >= 3.0:
			mucus.append({"c": Grid.cell_center(c), "r": _rng.randf_range(1.6, 2.4) * Grid.CELL, "life": MUCUS_LIFE})
			return

func _tick_cold(dt: float) -> void:
	var w = _world()
	var em = w.get("enemies") if w != null else null
	var keep: Array = []
	for m in mucus:
		m["life"] = float(m["life"]) - dt
		if float(m["life"]) <= 0.0:
			continue
		keep.append(m)
		if em != null and em.has_method("get_enemies_in_radius"):
			for e in em.get_enemies_in_radius(m["c"], float(m["r"])):
				em.apply_slow(e, float(cfg.get("slow", 0.55)), 0.3)
	mucus = keep

# ------------------------------------------------------------------ bacteremia

func _bacteria_burst() -> void:
	var g: Grid = sim.grid
	var net: VesselNetwork = sim.network
	var cand: Array = []
	for i in net.order:
		if net.dist[i] >= 3 and g.vessel[i] != Grid.V_NONE:
			cand.append(i)
	if cand.is_empty():
		return
	var w = _world()
	var wave: int = int(w.waves.wave) if w != null and w.get("waves") != null else 1
	var n: int = mini(3 + wave / 2, int(cfg.get("max", 8)))
	var ci: int = cand[_rng.randi() % cand.size()]
	var cell := g.cell_of(ci)
	sim.blood.inject(cell, n)
	var fx = _fx()
	if fx != null:
		fx.ring(Grid.cell_center(cell), Color(0.7, 0.45, 0.95, 0.8), 28.0, 0.6)
	_flare("C_BACTERIA", "bad", 20.0)

# ------------------------------------------------------------------ poisoning

func _toxin_surge() -> void:
	sim.toxins = minf(100.0, sim.toxins + float(cfg.get("amount", 16.0)))
	var fx = _fx()
	if fx != null:
		for o in sim.organs:
			if _rng.randf() < 0.3:
				fx.burst(o.center(), Color(0.6, 0.9, 0.35), 5)
	_flare("C_TOXIN_SURGE")

# ------------------------------------------------------------------ smoker: soot + cough

func _make_soot() -> void:
	var g: Grid = sim.grid
	var hc: Vector2 = sim.heart.center() if sim.heart != null else Vector2.ZERO
	var tries := 0
	while soot.size() < int(cfg.get("patches", 6)) and tries < 400:
		tries += 1
		var c := Vector2i(_rng.randi_range(4, g.w - 5), _rng.randi_range(4, g.h - 5))
		if not g.is_solid_ground(c):
			continue
		var p := Grid.cell_center(c)
		if p.distance_to(hc) < 5.0 * Grid.CELL:
			continue
		soot.append({"c": p, "r": _rng.randf_range(3.0, 5.5) * Grid.CELL, "s": _rng.randi()})

func _in_soot(p: Vector2) -> bool:
	for s in soot:
		if p.distance_to(s["c"]) <= float(s["r"]):
			return true
	return false

func _cough() -> void:
	var w = _world()
	var em = w.get("enemies") if w != null else null
	if em != null and "enemies" in em:
		for e in em.enemies:
			if e.alive:
				em.apply_slow(e, 0.05, float(cfg.get("stun", 2.0)))
	# the cough sounds first; the vessels it tears then sound their own ruptures
	Audio.play_sfx("condition_flare_cough")
	# the spasm tears at a few random vessels
	var g: Grid = sim.grid
	var cells: Array = []
	for i in g.vessel.size():
		if g.vessel[i] != Grid.V_NONE:
			cells.append(i)
	for k in mini(int(cfg.get("tears", 5)), cells.size()):
		var i: int = cells[_rng.randi() % cells.size()]
		sim.damage_vessel(g.cell_of(i), float(cfg.get("tear_damage", 40.0)))
	_shake(9.0)
	_notify("C_COUGH", "warn")

# ------------------------------------------------------------------ diabetes

func _tick_sugar(dt: float) -> void:
	if sim.glucose < float(cfg.get("limit", 220.0)):
		return
	_sugar_t -= dt
	if _sugar_t > 0.0:
		return
	_sugar_t = 2.0
	var g: Grid = sim.grid
	var net: VesselNetwork = sim.network
	if net.order.is_empty():
		return
	var i: int = net.order[_rng.randi() % net.order.size()]
	if g.vessel[i] == Grid.V_NONE:
		return
	sim.damage_vessel(g.cell_of(i), float(cfg.get("corrode", 45.0)))
	var fx = _fx()
	if fx != null:
		fx.burst(Grid.cell_center(g.cell_of(i)), Color(1.0, 0.97, 0.9), 5)
	_notify("C_SUGAR", "warn", 30.0)

# ------------------------------------------------------------------ atherosclerosis

func _grow_plaque() -> void:
	var g: Grid = sim.grid
	var net: VesselNetwork = sim.network
	if plaque.size() >= int(cfg.get("max", 40)):
		return
	var cand: Array = []
	for i in net.order:
		var v: int = g.vessel[i]
		if (v == Grid.V_VESSEL or v == Grid.V_ARTERY) and not plaque.has(i) and net.dist[i] >= 2:
			cand.append(i)
	if cand.is_empty():
		return
	var i: int = cand[_rng.randi() % cand.size()]
	plaque[i] = g.vessel[i]
	g.vessels_dirty = true
	_flare("C_PLAQUE", "warn", 60.0)

## Plaque disappears when its vessel is removed or rebuilt as another type.
func _clean_plaque() -> void:
	var g: Grid = sim.grid
	var gone: Array = []
	for i in plaque:
		if g.vessel[int(i)] != int(plaque[i]):
			gone.append(i)
	for i in gone:
		plaque.erase(i)
	if not gone.is_empty():
		g.vessels_dirty = true

# ------------------------------------------------------------------ arrhythmia

func _stumble() -> void:
	_stutter = float(cfg.get("duration", 6.0))
	_shake(5.0)
	# one stumble sound (heart_skip), played before the toast so the HUD stays quiet
	_flare("C_ARRHYTHMIA", "bad", 0.0, [], "heart_skip")

# ------------------------------------------------------------------ allergy: pollen clouds

func _make_clouds() -> void:
	var g: Grid = sim.grid
	for k in int(cfg.get("clouds", 3)):
		var c := Vector2(_rng.randf_range(0.15, 0.85) * g.w, _rng.randf_range(0.15, 0.85) * g.h) * Grid.CELL
		var ang := _rng.randf() * TAU
		var spd: float = _rng.randf_range(0.35, 0.6) * Grid.CELL
		clouds.append({"c": c, "v": Vector2(cos(ang), sin(ang)) * spd, "r": _rng.randf_range(4.0, 6.0) * Grid.CELL})

func _in_cloud(p: Vector2) -> bool:
	for c in clouds:
		if p.distance_to(c["c"]) <= float(c["r"]):
			return true
	return false

func _tick_clouds(dt: float) -> void:
	var g: Grid = sim.grid
	var size := Vector2(g.w, g.h) * Grid.CELL
	for c in clouds:
		var pos: Vector2 = c["c"] + c["v"] * dt
		var v: Vector2 = c["v"]
		if pos.x < 0.0 or pos.x > size.x:
			v.x = -v.x
		if pos.y < 0.0 or pos.y > size.y:
			v.y = -v.y
		c["v"] = v
		c["c"] = pos.clamp(Vector2.ZERO, size)
	_slow_t -= dt
	if _slow_t > 0.0:
		return
	_slow_t = 1.0
	g.vessels_dirty = true   # swelling moves with the clouds
	# mast cells caught in pollen overreact and scald their neighbours
	var hit := false
	for o in sim.organs:
		if not o.has_role("turret_aoe") or not o.enabled or o.efficiency <= 0.05 or not _in_cloud(o.center()):
			continue
		for other in sim.organs:
			if other == o or other.is_heart():
				continue
			if other.center().distance_to(o.center()) <= float(cfg.get("scald_radius", 2.6)) * Grid.CELL:
				other.damage(float(cfg.get("scald", 6.0)))
				hit = true
		var fx = _fx()
		if fx != null:
			fx.ring(o.center(), Color(1.0, 0.6, 0.75, 0.7), Grid.CELL * 2.6, 0.5)
	if hit:
		_notify("C_ALLERGY", "warn", 30.0)

# ------------------------------------------------------------------ thrombosis: clots

func _form_clots() -> void:
	var g: Grid = sim.grid
	var net: VesselNetwork = sim.network
	var cand: Array = []
	for i in net.order:
		var v: int = g.vessel[i]
		if (v == Grid.V_VESSEL or v == Grid.V_ARTERY) and not clots.has(i) and net.dist[i] >= 3:
			cand.append(i)
	for k in mini(int(cfg.get("per_event", 2)), cand.size()):
		var i: int = cand[_rng.randi() % cand.size()]
		clots[i] = float(cfg.get("life", 35.0))
	g.vessels_dirty = true
	if cand.is_empty():
		_notify("C_CLOT", "warn", 25.0)
	else:
		_flare("C_CLOT", "warn", 25.0)

func _tick_clots(dt: float) -> void:
	if clots.is_empty():
		return
	var g: Grid = sim.grid
	var gone: Array = []
	for i in clots:
		clots[i] = float(clots[i]) - dt
		# a clot dissolves when its time runs out or the vessel is removed / rebuilt
		if float(clots[i]) <= 0.0 or g.vessel[int(i)] == Grid.V_NONE:
			gone.append(i)
	for i in gone:
		clots.erase(i)
	if not gone.is_empty():
		g.vessels_dirty = true

# ------------------------------------------------------------------ tumour

func _tumors() -> Array:
	var out: Array = []
	var w = _world()
	var em = w.get("enemies") if w != null else null
	if em == null or not ("enemies" in em):
		return out
	for e in em.enemies:
		if e.alive and e.def_id == "tumor":
			out.append(e)
	return out

## `flare`: a new tumour during the ward stings (the first one, seeded at the start, is quiet).
func _spawn_tumor(flare: bool = false) -> void:
	var w = _world()
	var em = w.get("enemies") if w != null else null
	if em == null or not em.has_method("spawn") or sim.heart == null:
		return
	var g: Grid = sim.grid
	var hc: Vector2i = sim.heart.cell
	for attempt in 60:
		var c: Vector2i = hc + Vector2i(_rng.randi_range(-18, 18), _rng.randi_range(-14, 14))
		var d: float = Vector2(c - hc).length()
		if d < 11.0 or d > 19.0 or not g.in_bounds(c) or not g.is_walkable(c):
			continue
		var near_wound := false
		for b in g.breaches:
			if Vector2(c - b).length() < 8.0:
				near_wound = true
		if near_wound:
			continue
		em.spawn("tumor", Grid.cell_center(c))
		if flare:
			_flare("C_TUMOR", "bad", 5.0)
		else:
			_notify("C_TUMOR", "bad", 5.0)
		return

func _tick_tumors(dt: float) -> void:
	var list := _tumors()
	for e in list:
		var grow: float = float(cfg.get("grow", 5.0)) * dt
		e.max_hp += grow
		e.hp = minf(e.max_hp, e.hp + grow)
		e.creep_radius = minf(4.5, e.creep_radius + 0.004 * dt)
		e.radius = minf(46.0, e.radius + 0.02 * dt)
	if not list.is_empty():
		sim.glucose = maxf(0.0, sim.glucose - float(cfg.get("drain", 0.25)) * float(list.size()) * dt)

# ------------------------------------------------------------------ autoimmune: rogue defenders

func _start_rogue() -> void:
	var cand: Array = []
	for o in sim.organs:
		if not o.enabled or o.efficiency <= 0.1:
			continue
		for r in ["turret_aoe", "turret_ranged", "turret_melee", "turret_sniper", "slow_aura"]:
			if o.has_role(r):
				cand.append(o)
				break
	if cand.is_empty():
		return
	var o = cand[_rng.randi() % cand.size()]
	rogue_id = o.id
	rogue_t = float(cfg.get("duration", 12.0))
	_shake(3.0)
	_flare("C_ROGUE", "bad", 0.0, [Loc.field(o.def, "name")])

func _tick_rogue(dt: float) -> void:
	if rogue_id < 0:
		return
	rogue_t -= dt
	var o = sim.organ_by_id.get(rogue_id)
	if o == null or rogue_t <= 0.0:
		rogue_id = -1
		return
	if not o.enabled:
		return   # switched off by the player: the rebellion fizzles harmlessly
	_slow_t -= dt
	if _slow_t > 0.0:
		return
	_slow_t = 1.0
	var best = null
	var bd := 1e9
	for other in sim.organs:
		if other == o:
			continue
		var d: float = other.center().distance_to(o.center())
		if d < bd and d <= float(cfg.get("reach", 4.5)) * Grid.CELL:
			bd = d
			best = other
	if best != null:
		best.damage(float(cfg.get("damage", 14.0)))
		var fx = _fx()
		if fx != null:
			fx.burst(best.center(), Color(1.0, 0.35, 0.4), 5)

# ------------------------------------------------------------------ save / load

func to_save() -> Dictionary:
	var sp: Array = []
	for s in soot:
		sp.append([s["c"].x, s["c"].y, s["r"], s["s"]])
	var mp: Array = []
	for m in mucus:
		mp.append([m["c"].x, m["c"].y, m["r"], m["life"]])
	var cl: Array = []
	for c in clouds:
		cl.append([c["c"].x, c["c"].y, c["v"].x, c["v"].y, c["r"]])
	return {"t": _t, "slow_t": _slow_t, "sugar_t": _sugar_t, "notified": _notified.duplicate(), "rng": str(_rng.state), "event_t": _event_t, "stutter": _stutter, "soot": sp, "mucus": mp,
		"plaque": plaque.keys().map(func(k): return [int(k), int(plaque[k])]),
		"clouds": cl, "clots": clots.keys().map(func(k): return [int(k), float(clots[k])]),
		"rogue": [rogue_id, rogue_t]}

func from_save(d) -> void:
	if typeof(d) != TYPE_DICTIONARY:
		return
	_restored = true
	var state := str(d.get("rng", ""))
	if state.is_valid_int():
		_rng.state = int(state)
	_t = float(d.get("t", 0.0))
	_slow_t = clampf(float(d.get("slow_t", 0.0)), 0.0, 1.0)
	if RunFiles.number(d.get("sugar_t")):
		_sugar_t = clampf(d.sugar_t, 0.0, 2.0)
	if d.get("notified") is Dictionary:
		for key in d.notified:
			if RunFiles.number(d.notified[key]):
				_notified[key] = d.notified[key]
	_event_t = float(d.get("event_t", _event_t))
	_stutter = float(d.get("stutter", 0.0))
	if d.has("soot"):
		soot.clear()
		for a in d["soot"]:
			soot.append({"c": Vector2(float(a[0]), float(a[1])), "r": float(a[2]), "s": int(a[3])})
	mucus.clear()
	for a in d.get("mucus", []):
		mucus.append({"c": Vector2(float(a[0]), float(a[1])), "r": float(a[2]), "life": float(a[3])})
	plaque.clear()
	for a in d.get("plaque", []):
		plaque[int(a[0])] = int(a[1])
	if d.has("clouds"):
		clouds.clear()
		for a in d["clouds"]:
			clouds.append({"c": Vector2(float(a[0]), float(a[1])), "v": Vector2(float(a[2]), float(a[3])), "r": float(a[4])})
	clots.clear()
	for a in d.get("clots", []):
		clots[int(a[0])] = float(a[1])
	var rg: Array = d.get("rogue", [-1, 0.0])
	rogue_id = int(rg[0])
	rogue_t = float(rg[1])
	sim.grid.vessels_dirty = true

# ------------------------------------------------------------------ drawing (under the organs)

func _detail_sprite(kind: String, center: Vector2, diameter: float, opacity: float = 1.0) -> void:
	var tex := ArkArt.icon(kind)
	if tex == null:
		return
	var extent := Vector2.ONE * diameter
	draw_texture_rect(tex, Rect2(center - extent * 0.5, extent), false, Color(Color.WHITE, opacity))


func _draw() -> void:
	if sim == null or id == "":
		return
	var now: float = 0.0 if UIMotion.reduced() else sim.time
	match id:
		"smoker":
			_draw_soot()
		"cold":
			_draw_mucus(now)
		"atherosclerosis":
			_draw_plaque()
		"allergy":
			_draw_clouds(now)
		"thrombosis":
			_draw_clots(now)
		"autoimmune":
			if rogue_id >= 0:
				var ro = sim.organ_by_id.get(rogue_id)
				if ro != null:
					var k2: float = 0.5 + 0.5 * sin(now * 10.0)
					var rr2: float = ro.rect().size.x * 0.75
					draw_circle(ro.center(), rr2, Color(1.0, 0.2, 0.3, 0.10 + 0.08 * k2))
					draw_arc(ro.center(), rr2, 0.0, TAU, 40, Color(1.0, 0.3, 0.35, 0.7 * (0.5 + 0.5 * k2)), 3.0, true)
		"arrhythmia":
			if _stutter > 0.0 and sim.heart != null:
				var k: float = 0.5 + 0.5 * sin(now * 14.0)
				var hr: float = sim.heart.rect().size.x
				draw_arc(sim.heart.center(), hr * (0.62 + 0.06 * k), 0.0, TAU, 48, Color(1.0, 0.3, 0.4, 0.55 * k), 4.0, true)

func _draw_soot() -> void:
	for s in soot:
		var c: Vector2 = s["c"]
		var r: float = s["r"]
		var rng := RandomNumberGenerator.new()
		rng.seed = int(s["s"])
		draw_circle(c, r, Color(0.22, 0.17, 0.2, 0.10))
		for k in 9:
			var off := Vector2(rng.randf_range(-0.55, 0.55), rng.randf_range(-0.55, 0.55)) * r
			draw_circle(c + off, r * rng.randf_range(0.25, 0.5), Color(0.2, 0.15, 0.17, 0.08))
		_detail_sprite("soot", c, r * 1.94, 0.60)
		for k in 24:
			var a := rng.randf() * TAU
			var d := sqrt(rng.randf()) * r * 0.95
			draw_circle(c + Vector2(cos(a), sin(a)) * d, rng.randf_range(1.0, 2.6), Color(0.16, 0.12, 0.13, 0.35))

func _draw_mucus(now: float) -> void:
	for m in mucus:
		var c: Vector2 = m["c"]
		var r: float = m["r"]
		var life: float = float(m["life"])
		var a: float = clampf(life / 6.0, 0.0, 1.0) * clampf((MUCUS_LIFE - life) / 1.5, 0.0, 1.0)
		var wob: float = 1.0 + 0.04 * sin(now * 1.7 + c.x * 0.01)
		draw_circle(c, r * wob, Color(0.82, 0.93, 0.55, 0.22 * a))
		_detail_sprite("mucus", c, 2.14 * r, a * 0.72)
		draw_arc(c, r * wob, 0.0, TAU, 32, Color(0.7, 0.85, 0.45, 0.4 * a), 2.0, true)
		draw_circle(c + Vector2(-r * 0.35, -r * 0.4), r * 0.16, Color(1, 1, 0.95, 0.5 * a))

func _draw_plaque() -> void:
	var g: Grid = sim.grid
	for i in plaque:
		var p: Vector2 = Grid.cell_center(g.cell_of(int(i)))
		var h: int = int(i) * 2654435761 % 1000
		var o1 := Vector2(float(h % 7) - 3.0, float(h % 5) - 2.0)
		_detail_sprite("plaque", p + o1, 21.0)

func _draw_clouds(now: float) -> void:
	for c in clouds:
		var ctr: Vector2 = c["c"]
		var r: float = c["r"]
		draw_circle(ctr, r, Color(1.0, 0.92, 0.45, 0.10))
		draw_circle(ctr, r * 0.72, Color(1.0, 0.94, 0.55, 0.08))
		draw_arc(ctr, r, 0.0, TAU, 40, Color(1.0, 0.88, 0.4, 0.25), 1.5, true)
		var rng := RandomNumberGenerator.new()
		rng.seed = int(r) * 13 + 7
		for k in 26:
			var a: float = rng.randf() * TAU + now * rng.randf_range(-0.3, 0.3)
			var d: float = sqrt(rng.randf()) * r * 0.95
			var p := ctr + Vector2(cos(a), sin(a)) * d
			if k % 3 == 0:
				_detail_sprite("pollen", p, 13.0, 0.92)
			else:
				draw_circle(p, 1.8, Color(1.0, 0.85, 0.3, 0.55))

func _draw_clots(now: float) -> void:
	var g: Grid = sim.grid
	for i in clots:
		var p: Vector2 = Grid.cell_center(g.cell_of(int(i)))
		var life: float = float(clots[i])
		var k: float = clampf(life / 6.0, 0.0, 1.0)   # fades as it dissolves
		_detail_sprite("clot", p, 25.0, k)
		draw_arc(p, 11.0 + sin(now * 3.0) * 1.0, 0.0, TAU, 20, Color(1.0, 0.3, 0.4, 0.35 * k), 1.5, true)
