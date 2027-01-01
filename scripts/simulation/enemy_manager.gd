extends Node2D
## Enemy manager (owner: agent "enemies"). Units, A* pathfinding, behaviour, combat and drawing.
## Public API (other systems depend on it):
##   spawn(enemy_id: String, pos: Vector2) -> Object
##   get_enemies_in_radius(pos: Vector2, radius: float) -> Array
##   nearest_enemy(pos: Vector2, radius: float) -> Object   (null if none)
##   damage_enemy(e, amount: float, kind: String = "", from: Vector2 = Vector2.INF) -> void
##   signal boss_spawned(e)
##   count() -> int
##   to_save() -> Variant / from_save(data) -> void
## Units advance on sim.ticked, so a fixed-step --sim fast-forward moves them as well.

## A boss (Spore Mother) has just emerged; the world shakes the camera.
signal boss_spawned(e)
signal roster_restored
var loaded_roster := false

const PoseCycle := preload("res://scripts/ui/model_cycle.gd")
const ATTACK_RING := 12.0
const ARRIVE_PAD := 6.0

# --- movement smoothing (see _advance and _prof_process) ---
const CUT_RADIUS := 0.35 * Grid.CELL      # this close to a cell centre a unit already steers at the next cell
const CUT_RADIUS_MAX := 0.45 * Grid.CELL
const TURN_RATE := 7.0                    # heading easing, 1/s (0.7 of the remaining angle per 10 Hz tick)
const SEP_SHARE := 0.4                    # crowding may add at most this share of the unit's own speed
const SNAP_DIST := 2.0 * Grid.CELL        # a longer jump within one tick is a teleport: drawn at once
const RETARGET_GAIN := 1.0 * Grid.CELL    # a phage changes vessel only for one at least this much closer
const WOBBLE_REF_SPEED := 45.0            # faster units get a longer stride, so the walk wobble does not buzz

# --- staying on the tissue (see _ground_clamp, _slide, _settle, _spawn_point_near) ---
const GROUND_MARGIN := 10.0               # px a unit keeps from void or cartilage beside its cell (its radius if smaller)
const SETTLE_RADIUS := 8                  # cells searched around a spawn point that is off the tissue, then the whole map
const SPAWN_TRIES := 10                   # directions tried for a child before it appears on its parent
const SPAWN_SAMPLE := 6.0                 # px between the ground checks on the line from parent to child

# --- visuals (draw-only; nothing here affects movement or combat) ---
const HIT_FLASH := 0.08
const KNOCK_MAX := 4.0                    # px, cap of the hit recoil
const KNOCK_RISE := 0.035                 # s, how fast the sprite leans into a recoil
const KNOCK_FADE := 18.0                  # px/s, how fast a recoil lets go
const MIN_DRAW_SIZE := 25.0
const MITE_ART := {"armored": "mite_armor", "swift": "mite_fast", "splitter": "mite_split", "regen": "mite_regen"}
const LILAC := Color(0.82, 0.72, 1.0)
const SHADOW_COL := Color(0.17, 0.10, 0.29)
const HP_BG := Color(0.10, 0.06, 0.16, 0.78)
const HP_FILL := Color(0.84, 0.70, 1.0)
const HP_LOW := Color(1.0, 0.54, 0.62)


class Enemy extends RefCounted:
	# --- public view (AGENTS.md) ---
	var def_id := ""
	var def := {}
	var pos := Vector2.ZERO
	var hp := 1.0
	var max_hp := 1.0
	var radius := 9.0
	var alive := true

	# --- data-driven stats ---
	var speed := 40.0
	var damage := 5.0
	var attack_rate := 1.0
	var behaviour := "walker"
	var color := Color.WHITE
	var spikes := 7
	var drop := 0.0
	var sprite: Texture2D = null
	var variant_art := ""
	var cycle: PoseCycle
	var inject := 0
	var vessel_damage := 0.0
	var creep := 0.0
	var spawn_id := ""
	var spawn_count := 0
	var spawn_interval := 0.0
	var spawn_enemy := ""
	var max_children := 0
	var creep_radius := 0.0

	# --- runtime ---
	var angle := 0.0
	var atk_t := 0.0
	var repath_t := 0.0
	var spawn_t := 0.0
	var creep_t := 0.0
	# complement: slowed (speed x slow_mult) and vulnerable (damage x vuln_mult) while the timers run
	var elite := ""      # "", "armored", "swift", "splitter", "regen"
	var slow_t := 0.0
	var slow_mult := 1.0
	var vuln_t := 0.0
	var vuln_mult := 1.0
	var live_kids := 0
	var parent_sac: Enemy = null
	var flash := 0.0
	var phase := 0.0
	var path: Array = []              # remaining cells (Vector2i), next one first
	var path_target := Vector2i(-1, -1)
	var last_cell := Vector2i(-1, -1)
	var prev_pos := Vector2.ZERO      # pos one sim tick ago; the view draws between prev_pos and pos
	var heading := Vector2.ZERO       # eased travel direction (unit vector, zero before the first step)
	var blocked := false              # phage: no vessel can be reached on foot, so it gnaws at what is in the way

	# --- visuals (draw-only) ---
	var vis_angle := 0.0             # smoothed sprite rotation
	var faced := false               # vis_angle is set (toward the heart at spawn, else by the first step)
	var walked := 0.0                # distance travelled, drives the walk wobble
	var draw_pos := Vector2.ZERO     # where the sprite is this frame (between prev_pos and pos)
	var spark_cd := 0.0              # throttles hit sparks
	var flash_tex: Texture2D = null  # pre-built white silhouette for the hit flash
	var born := -100.0               # real time it appeared (emerge animation)
	var emerge := 0.35               # emerge duration (the boss takes longer)
	var knock := Vector2.ZERO        # draw-only recoil; eases toward knock_to every frame
	var knock_to := Vector2.ZERO     # where the last hit pushes the sprite; fades back to zero
	var knock_peak := 0.0            # strength of the running recoil (a new one waits until half has faded)


var sim
var enemies: Array = []
var _classic: bool
var _still: bool
var _cycles: Dictionary = {}
var _flash_tex: Dictionary = {}       # def_id -> white silhouette texture (built once)

var _astar: AStarGrid2D = null
var _astar_free: AStarGrid2D = null   # same grid with organs solid: for units that cannot bite (phages)
var _comp := PackedInt32Array()       # per cell: id of its patch of connected free ground, -1 for anything else
var _astar_w := 0
var _astar_h := 0
var _rebuild_cd := 0.0
var _hit_sfx_cd := 0.0
var _inject_sfx_ms := -100000         # real ms of the last phage_inject sound (one per 300 ms)
var _loading := false                 # from_save: units appear without the emerge / boss event
var _ticks_unseen := 0                # sim ticks since the last frame (more than 4 = a fast-forward)
var _rng := RandomNumberGenerator.new()
var _tuning := {
	"organ_weight": 12.0,
	"repath_interval": 0.5,
	"rebuild_interval": 0.5,
	"separation_force": 42.0,
	"hit_flash": 0.12,
	"max_enemies": 220,
	"blocked_bite": 3.0,
}


func setup(s) -> void:
	sim = s
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_gc["on"] = OS.get_cmdline_user_args().has("--groundcheck")   # TEMP-E2
	_rng.randomize()
	_load_tuning()
	_classic = ArkArt.classic()
	_still = UIMotion.reduced()
	if not Game.settings_changed.is_connected(_refresh_art):
		Game.settings_changed.connect(_refresh_art)
	if sim != null and not sim.ticked.is_connected(_on_tick):
		sim.ticked.connect(_on_tick)
	if sim != null:
		sim.vessels_changed.connect(func(): _conduct_dirty = true)


func _refresh_art() -> void:
	if _classic == ArkArt.classic() and _still == UIMotion.reduced():
		return
	_classic = ArkArt.classic()
	_still = UIMotion.reduced()
	_cycles.clear()
	_flash_tex.clear()
	for e in enemies:
		_apply_art(e)
	queue_redraw()


func _apply_art(e: Enemy) -> void:
	var id := str(e.def.get("sprite", e.def_id))
	if e.def_id == "spore_mite":
		e.variant_art = e.elite
		id = str(MITE_ART.get(e.elite, "spore_mite"))
	e.sprite = null if _classic else ArkArt.sculpt(id)
	if e.sprite == null:
		e.sprite = ArkArt.icon(id)
	e.flash_tex = _flash_tex_for(id, e.sprite)
	e.cycle = null
	if not _classic and not _still:
		if not _cycles.has(id):
			var strip := PoseCycle.new(id)
			_cycles[id] = null if strip.frames.is_empty() else strip
		e.cycle = _cycles[id]


func _load_tuning() -> void:
	var path := "res://data/enemies.json"
	if not FileAccess.file_exists(path):
		return
	var raw = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(raw) != TYPE_DICTIONARY:
		return
	var all: Dictionary = raw
	var t = all.get("tuning", {})
	if typeof(t) != TYPE_DICTIONARY:
		return
	var td: Dictionary = t
	for k in td:
		_tuning[k] = td[k]


func _t(key: String, default: float) -> float:
	return float(_tuning.get(key, default))


## Hit-flash length: the data-driven tuning value (enemies.json "tuning.hit_flash").
func _flash_dur() -> float:
	return maxf(0.02, _t("hit_flash", HIT_FLASH))


# ------------------------------------------------------------------ public API

func spawn(enemy_id: String, pos: Vector2) -> Object:
	if sim == null or sim.grid == null:
		return null
	var d: Dictionary = Defs.enemy(enemy_id)
	if d.is_empty():
		return null
	var limit: int = int(_t("max_enemies", 220.0))
	if enemies.size() >= limit and str(d.get("behaviour", "")) != "boss":
		return null
	var e := Enemy.new()
	e.def_id = enemy_id
	e.def = d
	e.radius = maxf(2.0, Defs.num(d, "radius", 9.0))
	# Never off the tissue: a point in the void, in cartilage or outside the map moves to the
	# nearest free ground cell. A wound cell (where waves enter) is ground, so it stays as it is.
	e.pos = _settle(pos, _margin_of(e.radius))
	if _gc["on"]: _gc_spawn(enemy_id, pos, e.pos)   # TEMP-E2
	e.max_hp = maxf(1.0, Defs.num(d, "hp", 40.0) * sim.diff("enemy_hp"))
	e.hp = e.max_hp
	e.speed = maxf(1.0, Defs.num(d, "speed", 40.0))
	e.damage = maxf(0.0, Defs.num(d, "damage", 5.0) * sim.diff("enemy_damage"))
	e.attack_rate = maxf(0.1, Defs.num(d, "attack_rate", 1.0))
	e.behaviour = str(d.get("behaviour", "walker"))
	e.color = Defs.color(d, "color", Color(0.71, 0.55, 0.94))
	e.spikes = maxi(3, int(d.get("spikes", 7)))
	e.drop = Defs.num(d, "biomass_drop", 0.0)
	e.inject = maxi(0, int(d.get("inject", 0)))
	e.vessel_damage = Defs.num(d, "vessel_damage", 0.0)
	e.creep = Defs.num(d, "creep", 0.0)
	e.spawn_id = str(d.get("spawn_id", "spore_mite"))
	e.spawn_count = maxi(0, int(d.get("spawn_count", 0)))
	e.spawn_interval = maxf(0.0, Defs.num(d, "spawn_interval", 0.0))
	e.spawn_enemy = str(d.get("spawn_enemy", ""))
	e.max_children = maxi(0, int(d.get("max_children", 0)))
	e.creep_radius = Defs.num(d, "creep_radius", 0.0)
	e.spawn_t = e.spawn_interval * (0.4 + 0.6 * _rng.randf())
	e.creep_t = 0.5
	e.phase = _rng.randf() * TAU
	e.atk_t = _rng.randf() * 0.25
	e.repath_t = _rng.randf() * _t("repath_interval", 0.5)
	e.last_cell = Grid.world_to_cell(e.pos)
	e.draw_pos = e.pos
	e.prev_pos = e.pos
	if sim.heart != null and e.behaviour != "sac":
		# Face the heart from the start. The first step then turns the sprite a little; it
		# does not swing it round from angle 0.
		var to_heart: Vector2 = sim.heart.center() - e.pos
		if to_heart.length_squared() > 1.0:
			e.angle = to_heart.angle()
			e.faced = true
	e.vis_angle = e.angle
	if not _loading:
		_roll_elite(e)
	_apply_art(e)
	if not _loading:
		e.born = Time.get_ticks_msec() / 1000.0
	enemies.append(e)
	if e.behaviour == "boss":
		e.emerge = 0.9
		if not _loading:
			_boss_entrance(e)
	queue_redraw()
	return e


## The Spore Mother tears in: three staggered lilac rings, crystal shards and a camera shake
## (world.gd listens to boss_spawned).
func _boss_entrance(e) -> void:
	var fx = _fx()
	if fx != null:
		var sz: float = _draw_size(e)
		if fx.has_method("ring"):
			for k in 3:
				fx.ring(e.pos, Color(0.82, 0.54, 0.98, 0.75 - 0.15 * float(k)), sz * (0.8 + 0.45 * float(k)), 0.7, 3.5, 0.18 * float(k))
		if fx.has_method("shards"):
			fx.shards(e.pos, LILAC, 16, 60.0)
	boss_spawned.emit(e)


func get_enemies_in_radius(pos: Vector2, radius: float) -> Array:
	var out: Array = []
	for e in enemies:
		if not e.alive:
			continue
		if pos.distance_to(e.pos) <= radius + e.radius:
			out.append(e)
	return out


func nearest_enemy(pos: Vector2, radius: float) -> Object:
	var best = null
	var bd: float = radius
	for e in enemies:
		if not e.alive:
			continue
		var dist: float = pos.distance_to(e.pos) - e.radius
		if dist <= bd:
			bd = dist
			best = e
	return best


## Complement aura: slow (speed multiplier) and vulnerability (damage taken multiplier).
func apply_slow(e, mult: float, duration: float) -> void:
	if e == null or not (e is Enemy) or not e.alive:
		return
	e.slow_mult = minf(e.slow_mult, mult) if e.slow_t > 0.0 else mult
	e.slow_t = maxf(e.slow_t, duration)

func apply_vuln(e, mult: float, duration: float) -> void:
	if e == null or not (e is Enemy) or not e.alive:
		return
	e.vuln_mult = maxf(e.vuln_mult, mult) if e.vuln_t > 0.0 else mult
	e.vuln_t = maxf(e.vuln_t, duration)

const ELITES := ["armored", "swift", "splitter", "regen"]
const ELITE_COLORS := {"armored": Color(0.82, 0.86, 0.95), "swift": Color(0.4, 0.95, 1.0),
	"splitter": Color(0.6, 1.0, 0.5), "regen": Color(1.0, 0.5, 0.7)}

## From wave 3 on, a growing share of ordinary enemies arrives as an elite variant.
func _roll_elite(e) -> void:
	if e.behaviour == "boss" or e.behaviour == "sac":
		return
	var w = get_tree().current_scene
	var wave: int = int(w.waves.wave) if w != null and w.get("waves") != null else 0
	var chance: float = clampf(0.035 * float(wave - 2), 0.0, 0.22)
	if sim.difficulty == "hard":
		chance *= 1.35
	elif sim.difficulty == "easy":
		chance *= 0.6
	if chance <= 0.0 or _rng.randf() >= chance:
		return
	_make_elite(e, ELITES[_rng.randi() % ELITES.size()])


func _make_elite(e: Enemy, variant: String) -> void:
	if not ELITES.has(variant) or e.behaviour in ["boss", "sac"] or not e.elite.is_empty():
		return
	e.elite = variant
	match e.elite:
		"armored":
			e.max_hp *= 1.8
			e.speed *= 0.85
			e.radius *= 1.12
		"swift":
			e.max_hp *= 0.8
			e.speed *= 1.6
		"splitter":
			e.max_hp *= 1.2
		"regen":
			e.max_hp *= 1.3
	e.hp = e.max_hp

## `from` (optional) is where the blow came from (the shooter or the shot's origin): the unit
## recoils away from it a few pixels (draw-only, skipped under reduced motion).
func damage_enemy(e, amount: float, _kind: String = "", from: Vector2 = Vector2.INF) -> void:
	if e == null or not e.alive:
		return
	if not (e is Enemy):
		return
	if e.elite == "armored":
		amount *= 0.7
	if e.vuln_t > 0.0:
		amount *= e.vuln_mult
	e.hp -= amount
	e.flash = _flash_dur()
	var big: bool = amount > float(e.max_hp) * 0.25
	var at: Vector2 = _fx_pos(e)   # effects land on the sprite, not on the sim position
	if from.is_finite() and not UIMotion.reduced():
		var away: Vector2 = e.pos - from
		# A new recoil starts only when the last one has faded to half. Rapid fire from several
		# sides then nudges the unit; it does not shake it.
		if away.length() > 0.01 and float(e.knock_to.length()) <= float(e.knock_peak) * 0.5:
			e.knock_peak = clampf(amount / maxf(1.0, float(e.max_hp)) * 40.0, 1.5, KNOCK_MAX)
			e.knock_to = away.normalized() * float(e.knock_peak)
	if e.hp > 0.0:
		# Tiny lilac sparks on every hit, throttled so rapid fire stays cheap.
		if e.spark_cd <= 0.0 or big:
			e.spark_cd = 0.12
			var hit_fx = _fx()
			if hit_fx != null and hit_fx.has_method("burst"):
				hit_fx.burst(at, LILAC, 3)
			if big and hit_fx != null and hit_fx.has_method("ring"):
				hit_fx.ring(at, Color(1, 1, 1, 0.7), _draw_size(e) * 0.6, 0.25)
		return
	e.hp = 0.0
	e.alive = false
	if e.parent_sac != null and is_instance_valid(e.parent_sac):
		e.parent_sac.live_kids = maxi(0, e.parent_sac.live_kids - 1)
		e.parent_sac = null
	sim.stats["kills"] += 1
	if e.drop > 0.0:
		var gain: float = e.drop * (1.5 if e.elite != "" else 1.0)
		sim.add_biomass(gain)
		var kill_fx = _fx()
		if kill_fx != null and kill_fx.has_method("float_text") and roundi(gain) >= 1:
			kill_fx.float_text(at + Vector2(0, -12), "+%d" % roundi(gain), UITheme.BIOMASS, "bio")
	_spleen_bounty(e.pos, at)
	if e.elite == "splitter":
		# it bursts into two fresh mites
		for k in 2:
			spawn("spore_mite", _spawn_point_near(e.pos, 8.0, 12.0))
	var fx = _fx()
	if fx != null:
		var n: int = 12 if e.behaviour == "boss" else clampi(8 + int(e.radius / 6.0), 8, 12)
		var sz: float = _draw_size(e)
		if e.behaviour == "sac":
			n = 20
			if fx.has_method("shards"):
				fx.shards(at, e.color.lightened(0.22), n, sz * 1.2)
			elif fx.has_method("burst"):
				fx.burst(at, e.color.lightened(0.15), n)
			if fx.has_method("ring"):
				fx.ring(at, e.color.lightened(0.35), maxf(28.0, sz * 1.1), 0.65)
				fx.ring(at, LILAC, maxf(20.0, sz * 0.8), 0.45)
		else:
			if fx.has_method("shards"):
				fx.shards(at, e.color.lightened(0.18), n, sz)
			elif fx.has_method("burst"):
				fx.burst(at, e.color, n)
			if fx.has_method("ring"):
				fx.ring(at, e.color.lightened(0.3), maxf(16.0, sz * 0.75), 0.5)
	# the death sound goes before the toast, so the HUD does not stack its own sound on it
	_death_sfx(e)
	if e.behaviour == "sac":
		sim.notify.emit(Loc.t("SAC_DESTROYED"), "good")
	queue_redraw()


## Sacs and tumours pop, the Spore Mother shatters, small fry break with a pitch per kind.
## Sac / boss stingers are non-positional (they belong to the protected voice pool).
func _death_sfx(e) -> void:
	match str(e.behaviour):
		"sac":
			Audio.play_sfx("sac_pop")
		"boss":
			Audio.play_sfx("boss_die")
		"driller":
			Audio.play_sfx("enemy_die", e.pos, 0.8)
		"phage":
			Audio.play_sfx("enemy_die", e.pos, 1.15)
		_:
			Audio.play_sfx("enemy_die", e.pos)


func count() -> int:
	var n := 0
	for e in enemies:
		if e.alive:
			n += 1
	return n


func to_save():
	var out: Array = []
	# Compact, save-local references keep a sac's cap correct when some
	# siblings are already dead. Leave the old array format readable.
	var slots := {}
	for e in enemies:
		if e.alive:
			slots[e] = slots.size()
	for e in enemies:
		if not e.alive:
			continue
		var rec := {
			"id": e.def_id,
			"x": e.pos.x,
			"y": e.pos.y,
			"hp": e.hp,
			"max": e.max_hp,
			"attack_in": e.atk_t,
			"heading": [e.heading.x, e.heading.y],
			"prev": [e.prev_pos.x, e.prev_pos.y],
			"repath": e.repath_t, "blocked": e.blocked,
			"target": sim.grid.idx(e.path_target) if sim.grid.in_bounds(e.path_target) else -1,
			"path": e.path.map(func(c: Vector2i) -> int: return sim.grid.idx(c)),
		}
		if out.is_empty():
			# JSON numbers cannot safely represent a full 64-bit RNG state.
			rec["rng"] = str(_rng.state)
			# Equal-cost paths are shared within a group. Keep that choice
			# and the next rebuild time even when the first walker has died.
			if _astar != null and not sim.grid.occupancy_dirty:
				var hops := []
				for c: Vector2i in _next_hop:
					hops.append([sim.grid.idx(c), sim.grid.idx(_next_hop[c])])
				rec["routes"] = {"hops": hops, "goal": sim.grid.idx(_hop_target) if sim.grid.in_bounds(_hop_target) else -1,
					"rebuild": _rebuild_cd}
		if e.parent_sac != null and slots.has(e.parent_sac):
			rec["parent"] = slots[e.parent_sac]
		if e.elite != "":
			rec["elite"] = e.elite
		if e.slow_t > 0:
			rec["slow"] = [e.slow_t, e.slow_mult]
		if e.vuln_t > 0:
			rec["vulnerable"] = [e.vuln_t, e.vuln_mult]
		if e.behaviour in ["sac", "boss"]:
			rec["spawn_t"] = e.spawn_t
			rec["creep_t"] = e.creep_t
		if e.behaviour == "sac":
			rec["live_kids"] = e.live_kids
		out.append(rec)
	return out


func from_save(d) -> void:
	loaded_roster = false
	enemies = []
	_astar = null
	_astar_free = null
	_comp = PackedInt32Array()
	_rebuild_cd = 0.0
	_next_hop.clear()
	_hop_target = Vector2i(-1, -1)
	if typeof(d) != TYPE_ARRAY:
		return
	var arr: Array = d
	_loading = true
	_from_save_items(arr)
	_loading = false
	loaded_roster = true
	roster_restored.emit()
	queue_redraw()


func _from_save_items(arr: Array) -> void:
	var restored := {}
	var parents := {}
	for slot in arr.size():
		var item = arr[slot]
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = item
		var e: Enemy = spawn(str(rec.get("id", "")), Vector2(float(rec.get("x", 0.0)), float(rec.get("y", 0.0)))) as Enemy
		if e == null:
			continue
		restored[slot] = e
		var parent_slot := int(rec.get("parent", -1))
		if parent_slot >= 0:
			parents[slot] = parent_slot
		_make_elite(e, str(rec.get("elite", "")))
		e.atk_t = maxf(0.0, float(rec.get("attack_in", e.atk_t)))
		_restore_walk(e, rec)
		var slow = rec.get("slow")
		if slow is Array and slow.size() == 2:
			apply_slow(e, clampf(float(slow[1]), 0.0, 1.0), maxf(0.0, float(slow[0])))
		var vuln = rec.get("vulnerable")
		if vuln is Array and vuln.size() == 2:
			apply_vuln(e, maxf(1.0, float(vuln[1])), maxf(0.0, float(vuln[0])))
		# Saved max already includes elite, difficulty and endless modifiers.
		e.max_hp = maxf(1.0, float(rec.get("max", e.max_hp)))
		e.hp = clampf(float(rec.get("hp", e.hp)), 0.001, e.max_hp)
		if e.behaviour in ["sac", "boss"]:
			e.spawn_t = maxf(0.0, float(rec.get("spawn_t", e.spawn_t)))
			e.creep_t = maxf(0.0, float(rec.get("creep_t", e.creep_t)))
	# Legacy saves have no references. Never trust a stale counter, and never
	# create cycles or refer to a missing slot in a partially recovered save.
	for slot: int in parents:
		var parent: Enemy = restored.get(parents[slot])
		var child: Enemy = restored[slot]
		if parent != null and parent.behaviour == "sac" and child.behaviour != "sac" \
				and child.def_id == parent.spawn_enemy and child != parent:
			child.parent_sac = parent
			parent.live_kids += 1
	if not arr.is_empty() and arr[0] is Dictionary:
		_restore_routes(arr[0].get("routes"))
		var state := str(arr[0].get("rng", ""))
		if state.is_valid_int():
			_rng.state = int(state)
	queue_redraw()


func _cell_id(v: Variant) -> bool:
	return RunFiles.number(v) and v >= 0 and v < sim.grid.w * sim.grid.h and v == int(v)


func _restore_walk(e: Enemy, rec: Dictionary) -> void:
	if not RunFiles.vector(rec.get("heading"), 2) or not RunFiles.number(rec.get("repath")):
		return
	var dir := Vector2(rec.heading[0], rec.heading[1])
	if dir.length_squared() > 1.001:
		return
	e.heading = dir
	if dir != Vector2.ZERO:
		e.angle = dir.angle()
		e.vis_angle = e.angle
	if RunFiles.vector(rec.get("prev"), 2):
		var prev := Vector2(rec.prev[0], rec.prev[1])
		if prev.distance_to(e.pos) < SNAP_DIST:
			e.prev_pos = prev
	if not _cell_id(rec.get("target")) or not rec.get("path") is Array:
		return
	var g: Grid = sim.grid
	if rec.path.size() > g.w * g.h:
		return
	var path := []
	for i in rec.path:
		if not _cell_id(i):
			return
		path.append(g.cell_of(int(i)))
	e.path = path
	e.path_target = g.cell_of(int(rec.target))
	e.repath_t = clampf(rec.repath, 0.0, _t("repath_interval", 0.5) * 1.15)
	e.blocked = rec.get("blocked") is bool and rec.blocked


func _restore_routes(routes: Variant) -> void:
	if not routes is Dictionary or not routes.get("hops") is Array or not RunFiles.number(routes.get("rebuild")):
		return
	var g: Grid = sim.grid
	if routes.hops.size() > g.w * g.h:
		return
	var links := {}
	for pair in routes.hops:
		if not RunFiles.vector(pair, 2) or not _cell_id(pair[0]) or not _cell_id(pair[1]):
			return
		var cell := g.cell_of(int(pair[0]))
		var to := g.cell_of(int(pair[1]))
		if cell == to or cell.distance_squared_to(to) > 2:
			return
		links[cell] = to
	_rebuild_astar()
	g.occupancy_dirty = false
	_rebuild_cd = clampf(routes.rebuild, 0.0, _t("rebuild_interval", 0.5))
	if _cell_id(routes.get("goal")):
		_hop_target = g.cell_of(int(routes.goal))
		_next_hop = links


# ------------------------------------------------------------------ simulation

func _on_tick() -> void:
	_ticks_unseen += 1
	if sim == null or sim.grid == null or sim.ended or enemies.is_empty():
		return
	var dt: float = 1.0 / Sim.TICK_RATE
	_hit_sfx_cd = maxf(0.0, _hit_sfx_cd - dt)
	_maybe_rebuild_astar(dt)
	var buckets := _separation_grid()
	for e in enemies:
		if not e.alive:
			continue
		# remembered for every unit on every tick (also for ones that stand and bite), so the
		# view never glides from a stale position
		e.prev_pos = e.pos
		_update_enemy(e, dt, buckets)
	if _gc["on"]: _gc_tick()   # TEMP-E2
	_cleanup()
	queue_redraw()


## Visual smoothing runs per frame (movement itself stays on the 10 Hz sim tick).
func _process(delta: float) -> void:
	if not Sim.PROFILE:
		_prof_process(delta)
		return
	var __t := Time.get_ticks_usec()
	_prof_process(delta)
	Sim.prof["  frame:enemy_manager.gd._process"] = int(Sim.prof.get("  frame:enemy_manager.gd._process", 0)) + Time.get_ticks_usec() - __t

func _prof_process(delta: float) -> void:
	_ticks_unseen = 0
	if sim == null or enemies.is_empty():
		return
	# Units move on the 10 Hz sim tick only. Every frame draws them part of the way from the
	# previous tick's position to the current one, so they glide instead of hopping.
	var a: float = 1.0
	if sim.has_method("tick_alpha"):
		a = clampf(float(sim.tick_alpha()), 0.0, 1.0)
	var turn_k: float = 1.0 - exp(-delta * 12.0)
	var knock_k: float = 1.0 - exp(-delta / KNOCK_RISE)
	var snap2: float = SNAP_DIST * SNAP_DIST
	for e in enemies:
		if not e.alive:
			continue
		var seg: Vector2 = e.pos - e.prev_pos
		var seg2: float = seg.length_squared()
		var p: Vector2 = e.pos
		if seg2 <= snap2:
			p = e.prev_pos + seg * a
		var d: float = p.distance_to(e.draw_pos)
		if d > 0.001 and d <= SNAP_DIST:
			e.walked += d
			# Face the eased heading. A push from the crowd moves the unit but does not turn it.
			if seg2 > 0.09:
				var face: Vector2 = e.heading if e.heading != Vector2.ZERO else seg
				if not e.faced:
					e.faced = true   # the first step: face it at once, no spin-up from angle 0
					e.vis_angle = face.angle()
				else:
					e.vis_angle = lerp_angle(e.vis_angle, face.angle(), turn_k)
		e.draw_pos = p
		e.spark_cd = maxf(0.0, e.spark_cd - delta)
		e.flash = maxf(0.0, e.flash - delta)
		if e.knock_to != Vector2.ZERO or e.knock != Vector2.ZERO:
			# the sprite leans into the recoil over a few frames, then the recoil lets go
			e.knock = e.knock.lerp(e.knock_to, knock_k)
			e.knock_to = e.knock_to.move_toward(Vector2.ZERO, delta * KNOCK_FADE)
			if e.knock_to == Vector2.ZERO and float(e.knock.length_squared()) < 0.01:
				e.knock = Vector2.ZERO
				e.knock_peak = 0.0
	queue_redraw()


## Where the effects of a unit belong: on its sprite, which trails the sim position by up to
## one tick. While no frames are drawn (a --sim fast-forward) the sim position is used.
func _fx_pos(e) -> Vector2:
	if e == null:
		return Vector2.ZERO
	return e.pos if _ticks_unseen > 4 else e.draw_pos


func _maybe_rebuild_astar(dt: float) -> void:
	var g: Grid = sim.grid
	_rebuild_cd -= dt
	var need: bool = _astar == null or g.occupancy_dirty or _astar_w != g.w or _astar_h != g.h
	if need and _rebuild_cd <= 0.0:
		_rebuild_astar()
		g.occupancy_dirty = false
		_rebuild_cd = _t("rebuild_interval", 0.5)


func _rebuild_astar() -> void:
	var g: Grid = sim.grid
	_next_hop.clear()
	_astar_w = g.w
	_astar_h = g.h
	_astar = AStarGrid2D.new()
	_astar.region = Rect2i(0, 0, g.w, g.h)
	_astar.cell_size = Vector2(Grid.CELL, Grid.CELL)
	_astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar.update()   # note: update() clears point data, so set weights after this
	# Second grid for units that cannot bite: an organ is a wall there, so they walk round it.
	_astar_free = AStarGrid2D.new()
	_astar_free.region = _astar.region
	_astar_free.cell_size = _astar.cell_size
	_astar_free.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	_astar_free.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	_astar_free.update()
	var ow: float = _t("organ_weight", 12.0)
	var open_cells := PackedByteArray()   # 1 = free ground (tissue, no organ)
	open_cells.resize(g.w * g.h)
	for y in g.h:
		for x in g.w:
			var c := Vector2i(x, y)
			var ground: bool = g.is_solid_ground(c)
			var organ: bool = g.get_occupant(c) != -1
			_astar.set_point_solid(c, not ground)
			if organ:
				_astar.set_point_weight_scale(c, ow)
			if ground and not organ:
				open_cells[y * g.w + x] = 1
			else:
				_astar_free.set_point_solid(c, true)
	_label_components(open_cells, g.w, g.h)


## Numbers every patch of connected free ground (4-neighbour flood fill) into _comp. Two cells
## with the same number can be walked between without biting through anything.
func _label_components(open_cells: PackedByteArray, w: int, h: int) -> void:
	var n: int = w * h
	_comp.resize(n)
	_comp.fill(-1)
	var stack := PackedInt32Array()
	var id: int = 0
	for i in n:
		if open_cells[i] == 0 or _comp[i] != -1:
			continue
		_comp[i] = id
		stack.append(i)
		while not stack.is_empty():
			var k: int = stack[stack.size() - 1]
			stack.resize(stack.size() - 1)
			var x: int = k % w
			if x > 0 and open_cells[k - 1] == 1 and _comp[k - 1] == -1:
				_comp[k - 1] = id
				stack.append(k - 1)
			if x < w - 1 and open_cells[k + 1] == 1 and _comp[k + 1] == -1:
				_comp[k + 1] = id
				stack.append(k + 1)
			if k >= w and open_cells[k - w] == 1 and _comp[k - w] == -1:
				_comp[k - w] = id
				stack.append(k - w)
			if k + w < n and open_cells[k + w] == 1 and _comp[k + w] == -1:
				_comp[k + w] = id
				stack.append(k + w)
		id += 1


## The free-ground patch of a cell, or -1 (an organ, void, cartilage, off the map, not built yet).
func _comp_at(c: Vector2i) -> int:
	if c.x < 0 or c.y < 0 or c.x >= _astar_w or c.y >= _astar_h:
		return -1
	var i: int = c.y * _astar_w + c.x
	return _comp[i] if i < _comp.size() else -1


func _update_enemy(e, dt: float, buckets: Dictionary) -> void:
	var g: Grid = sim.grid
	e.atk_t = maxf(0.0, e.atk_t - dt)
	if e.elite == "regen" and e.hp < e.max_hp:
		e.hp = minf(e.max_hp, e.hp + e.max_hp * 0.04 * dt)
	e.slow_t = maxf(0.0, e.slow_t - dt)
	e.vuln_t = maxf(0.0, e.vuln_t - dt)
	var spd: float = e.speed * (e.slow_mult if e.slow_t > 0.0 else 1.0)

	if e.behaviour == "boss":
		_tick_boss(e, dt)
	if e.behaviour == "sac":
		_tick_sac(e, dt)
		return

	# A phage that is standing on live blood instantly dives in.
	if e.behaviour == "phage" and e.inject > 0:
		var here := Grid.world_to_cell(e.pos)
		if g.in_bounds(here) and g.conducts(here) and e.pos.distance_to(Grid.cell_center(here)) <= e.radius + ARRIVE_PAD:
			_inject(e)
			return

	var target := _target_cell(e)
	if target == Vector2i(-1, -1):
		return
	e.repath_t -= dt
	if e.repath_t <= 0.0 or e.path.is_empty() or e.path_target != target:
		_repath(e, target)
	if e.path.is_empty():
		return

	# Organs are high-weight, not solid: when one is in our way, chew through it.
	var current := Grid.world_to_cell(e.pos)
	var blocker = sim.organ_at(current)
	if blocker == null:
		blocker = sim.organ_at(e.path[0])
	if blocker != null and _in_reach(e, blocker):
		if e.behaviour == "phage" and not e.blocked:
			# A phage has a way round, so it never stops to bite. An organ in front of it means
			# its path is out of date (the organ is new): wait for the next path.
			if _gc["on"]: _gc["wait"] += 1   # TEMP-E2
			e.repath_t = 0.0
			return
		_attack(e, blocker)
		return

	var from: Vector2 = e.pos
	_advance(e, spd, dt)
	# Crowding is a separate, capped nudge. It applies on every tick, also when a waypoint was
	# just passed, so units do not pile up on cell centres and then twitch apart.
	var push: Vector2 = _separation(e, buckets).limit_length(spd * SEP_SHARE) * dt
	if push != Vector2.ZERO:
		e.pos = _nudged(e.pos, push)
	# Whatever moved the unit, it ends the tick on the tissue and a little away from its edge.
	e.pos = _clamp_pos(_ground_clamp(_slide(from, e.pos), _margin_of(e.radius)))
	var now_cell := Grid.world_to_cell(e.pos)
	if now_cell != e.last_cell:
		if e.behaviour == "driller" and g.in_bounds(now_cell):
			var i := g.idx(now_cell)
			if e.vessel_damage > 0.0 and g.vessel[i] != Grid.V_NONE:
				sim.damage_vessel(now_cell, e.vessel_damage)
			if e.creep > 0.0:
				g.infection[i] = minf(1.0, g.infection[i] + e.creep)
				g.tissue_dirty = true
		e.last_cell = now_cell

	# Phages complete their dive as soon as the target vessel is reached.
	if e.behaviour == "phage" and e.inject > 0:
		if e.pos.distance_to(Grid.cell_center(e.path_target)) <= e.radius + ARRIVE_PAD:
			_inject(e)


## One tick of walking along e.path. The whole step is always spent: a waypoint reached in the
## middle of a step is passed, not stopped at. Corners are rounded (a little before a cell centre
## the unit already steers at the following cell) and the heading turns at a limited rate.
func _advance(e, spd: float, dt: float) -> void:
	var budget: float = spd * dt
	if budget <= 0.0:
		return
	# at least one step long, so a fast unit cannot hop over the radius in a single tick
	var cut_r: float = clampf(budget * 1.1, CUT_RADIUS, CUT_RADIUS_MAX)
	var turn: float = clampf(dt * TURN_RATE, 0.0, 1.0)
	var landed: bool = false
	var guard: int = 0
	while budget > 0.001 and not e.path.is_empty() and guard < 6:
		guard += 1
		var nc: Vector2i = e.path[0]
		var organ_ahead: bool = sim.organ_at(nc) != null
		if organ_ahead and landed:
			break   # an organ is next: stop on this cell, the bite check runs on the next tick
		var to: Vector2 = Grid.cell_center(nc) - e.pos
		var dist: float = to.length()
		if not organ_ahead and e.path.size() > 1 and dist <= cut_r and _can_cut(nc, e.path[1]):
			e.path.remove_at(0)   # close enough: round the corner toward the following cell
			continue
		if dist <= budget:
			# the last cell of the path, or the one in front of an organ: land on its centre
			if dist > 0.01:
				e.heading = _turned(e.heading, to / dist, turn)
			e.pos += to
			budget -= dist
			e.path.remove_at(0)
			landed = true
			continue
		var want: Vector2 = to / dist
		var from: Vector2 = e.pos
		e.heading = _turned(e.heading, want, turn)
		var np: Vector2 = from + e.heading * budget
		if _strays(from, np, nc):
			# The eased arc would swing over the void or clip an organ beside the path (and
			# the unit would stop to bite it): turn at once instead.
			e.heading = want
			np = from + want * budget
			if _strays(from, np, nc):
				np = _through_corner(from, nc, budget)
				if np.distance_squared_to(from) > 0.0001:
					e.heading = (np - from).normalized()
		e.pos = np
		budget = 0.0
	if e.heading != Vector2.ZERO:
		e.angle = e.heading.angle()


## `h` turned toward the unit vector `want` by the share `k` of the angle between them.
static func _turned(h: Vector2, want: Vector2, k: float) -> Vector2:
	if h == Vector2.ZERO or k >= 1.0:
		return want
	return h.rotated(h.angle_to(want) * k).normalized()


## Corners are cut only between two free ground cells (no organ on either). A diagonal step is
## rounded only when both cells beside it are free too: organs are not obstacles for A*, so a
## path may squeeze diagonally past one.
func _can_cut(a: Vector2i, b: Vector2i) -> bool:
	var g: Grid = sim.grid
	if not (g.is_walkable(a) and g.is_walkable(b)):
		return false
	if a.x != b.x and a.y != b.y:
		return g.is_walkable(Vector2i(a.x, b.y)) and g.is_walkable(Vector2i(b.x, a.y))
	return true


## True when a step from `from` to `np` would end on a cell the unit has no business on: not
## the cell it stands on, not the path cell `nc` it is steering at, and not free ground.
func _strays(from: Vector2, np: Vector2, nc: Vector2i) -> bool:
	var c: Vector2i = Grid.world_to_cell(np)
	if c == nc or c == Grid.world_to_cell(from):
		return false
	return not sim.grid.is_walkable(c)


## A diagonal step whose straight line clips a blocked neighbour cell. The unit walks to the
## corner the two cells share (that keeps it inside its own cell) and crosses there. Returns the
## new position. For anything but a diagonal neighbour it is the plain straight step.
func _through_corner(pos: Vector2, nc: Vector2i, budget: float) -> Vector2:
	var c: Vector2i = Grid.world_to_cell(pos)
	var dc: Vector2i = nc - c
	if absi(dc.x) != 1 or absi(dc.y) != 1:
		return pos.move_toward(Grid.cell_center(nc), budget)
	var corner: Vector2 = (Grid.cell_center(c) + Grid.cell_center(nc)) * 0.5
	var k_out: Vector2 = corner + Vector2(dc)   # 1 px inside the next cell
	if pos.distance_to(k_out) <= maxf(budget, 3.0):
		return k_out
	return pos.move_toward(corner - Vector2(dc), budget)   # 1 px inside the current cell


## True when the world point is on a cell no unit can stand on (void, cartilage, off the map).
func _solid_at(p: Vector2) -> bool:
	if sim == null or sim.grid == null:
		return true
	return not sim.grid.is_solid_ground(Grid.world_to_cell(p))


## `p + push`, unless the push would move the unit onto another cell that is not free ground
## (void, cartilage, or an organ: a shoved unit must not start biting an organ beside its path).
## Then only the axis that stays clear is applied, or nothing.
func _nudged(p: Vector2, push: Vector2) -> Vector2:
	if _solid_at(p):
		return p + push   # a unit that is already off the ground is on its way out: not held back
	var home: Vector2i = Grid.world_to_cell(p)
	var q: Vector2 = p + push
	if _push_ok(q, home):
		return q
	q = Vector2(p.x + push.x, p.y)
	if _push_ok(q, home):
		return q
	q = Vector2(p.x, p.y + push.y)
	if _push_ok(q, home):
		return q
	return p


func _push_ok(q: Vector2, home: Vector2i) -> bool:
	var c: Vector2i = Grid.world_to_cell(q)
	return c == home or sim.grid.is_walkable(c)


## How far a unit of this radius keeps from the edge of the tissue. Small enough that a corridor
## one cell wide still leaves room to move.
static func _margin_of(radius: float) -> float:
	return clampf(radius, 0.0, GROUND_MARGIN)


## `p` moved away from the void and cartilage around its cell, so that it keeps `m` px from
## them: from the cells beside it along each axis, and from the corner of a diagonal cell.
## Organ cells count as ground (units bite organs, they do not avoid them). A point that is
## not on the tissue itself comes back unchanged.
func _ground_clamp(p: Vector2, m: float) -> Vector2:
	if m <= 0.0 or sim == null or sim.grid == null:
		return p
	var cell: float = float(Grid.CELL)
	var c: Vector2i = Grid.world_to_cell(p)
	var lo: Vector2 = Vector2(c) * cell
	var lx: float = p.x - lo.x
	var ly: float = p.y - lo.y
	if lx >= m and lx <= cell - m and ly >= m and ly <= cell - m:
		return p   # the middle of the cell is clear of every edge
	var g: Grid = sim.grid
	if not g.is_solid_ground(c):
		return p
	var west: bool = g.is_solid_ground(c + Vector2i(-1, 0))
	var east: bool = g.is_solid_ground(c + Vector2i(1, 0))
	var north: bool = g.is_solid_ground(c + Vector2i(0, -1))
	var south: bool = g.is_solid_ground(c + Vector2i(0, 1))
	var q: Vector2 = p
	if not west:
		q.x = maxf(q.x, lo.x + m)
	if not east:
		q.x = minf(q.x, lo.x + cell - m)
	if not north:
		q.y = maxf(q.y, lo.y + m)
	if not south:
		q.y = minf(q.y, lo.y + cell - m)
	# an outer corner: the cells on both sides are ground, the diagonal one is not
	if west and north and not g.is_solid_ground(c + Vector2i(-1, -1)):
		q = _off_corner(q, lo, Vector2(1, 1), m)
	if east and north and not g.is_solid_ground(c + Vector2i(1, -1)):
		q = _off_corner(q, lo + Vector2(cell, 0.0), Vector2(-1, 1), m)
	if west and south and not g.is_solid_ground(c + Vector2i(-1, 1)):
		q = _off_corner(q, lo + Vector2(0.0, cell), Vector2(1, -1), m)
	if east and south and not g.is_solid_ground(c + Vector2i(1, 1)):
		q = _off_corner(q, lo + Vector2(cell, cell), Vector2(-1, -1), m)
	return q


## `q` pushed out of the circle of radius `m` around `corner`. `inward` points from the corner
## into the unit's own cell (used when the unit sits exactly on the corner).
static func _off_corner(q: Vector2, corner: Vector2, inward: Vector2, m: float) -> Vector2:
	var off: Vector2 = q - corner
	var d: float = off.length()
	if d >= m:
		return q
	if d < 0.001:
		return corner + inward.normalized() * m
	return corner + off / d * m


## One tick's move from `old` to `np`, stopped at the edge of the tissue: if the new cell is
## void or cartilage the unit slides along the edge (one axis of the move is kept) or stays.
## A step is always shorter than a cell, so at most one cell border is crossed. A unit that is
## already off the tissue is not held back: it is on its way in.
func _slide(old: Vector2, np: Vector2) -> Vector2:
	var g: Grid = sim.grid
	var co: Vector2i = Grid.world_to_cell(old)
	var cn: Vector2i = Grid.world_to_cell(np)
	if cn == co or g.is_solid_ground(cn) or not g.is_solid_ground(co):
		return np
	var q: Vector2 = Vector2(np.x, old.y)
	if g.is_solid_ground(Grid.world_to_cell(q)):
		return q
	q = Vector2(old.x, np.y)
	if g.is_solid_ground(Grid.world_to_cell(q)):
		return q
	return old


## Where a unit asked to appear at `pos` really appears. On the tissue: the same point, kept
## `m` px from the edge. In the void, in cartilage or off the map: the closest point of the
## nearest free ground cell.
func _settle(pos: Vector2, m: float) -> Vector2:
	var g: Grid = sim.grid
	var p: Vector2 = _clamp_pos(pos)
	if not g.is_solid_ground(Grid.world_to_cell(p)):
		var n: Vector2i = _nearest_walkable(p, SETTLE_RADIUS)
		if n == Vector2i(-1, -1):
			return p   # a map with no free ground at all
		var cell: float = float(Grid.CELL)
		var lo: Vector2 = Vector2(n) * cell
		p = Vector2(clampf(p.x, lo.x + m, lo.x + cell - m), clampf(p.y, lo.y + m, lo.y + cell - m))
	return _ground_clamp(p, m)


## The free ground cell (tissue with no organ on it) whose centre is closest to `p`. Square
## rings around the cell of `p` out to `rad_max` cells first, then the whole map.
## (-1, -1) only when the map has no free ground.
func _nearest_walkable(p: Vector2, rad_max: int) -> Vector2i:
	var g: Grid = sim.grid
	var cell: float = float(Grid.CELL)
	var c: Vector2i = Grid.world_to_cell(p)
	var best := Vector2i(-1, -1)
	var bd: float = INF
	for rad in range(0, rad_max + 1):
		# a cell on ring `rad` is at least (rad - 0.5) cells away, so a closer hit ends the search
		if best != Vector2i(-1, -1) and (float(rad) - 0.5) * cell >= sqrt(bd):
			return best
		for y in range(c.y - rad, c.y + rad + 1):
			var whole_row: bool = absi(y - c.y) == rad
			var x_step: int = 1 if whole_row else maxi(1, 2 * rad)
			for x in range(c.x - rad, c.x + rad + 1, x_step):
				var n := Vector2i(x, y)
				if not g.is_walkable(n):
					continue
				var d: float = Grid.cell_center(n).distance_squared_to(p)
				if d < bd:
					bd = d
					best = n
	if best != Vector2i(-1, -1):
		return best
	for y in g.h:
		for x in g.w:
			var n := Vector2i(x, y)
			if not g.is_walkable(n):
				continue
			var d: float = Grid.cell_center(n).distance_squared_to(p)
			if d < bd:
				bd = d
				best = n
	return best


## A point for a child of the unit at `origin`, `rmin`..`rmax` px away. The point is on free
## ground and so is the whole line to it, so a child never appears behind a membrane, across
## cartilage or in the void. With no such point around, the child appears on its parent.
func _spawn_point_near(origin: Vector2, rmin: float, rmax: float) -> Vector2:
	var a0: float = _rng.randf() * TAU
	for k in SPAWN_TRIES:
		var dir: Vector2 = Vector2.from_angle(a0 + float(k) * 2.399963)   # golden angle: the tries fan out
		var r: float = _rng.randf_range(rmin, rmax)
		if _clear_line(origin, dir, r):
			return origin + dir * r
	return origin


## True when the straight line from `origin` to `origin + dir * r` runs over free ground only.
## The parent's own cell is not checked (it may stand on anything).
func _clear_line(origin: Vector2, dir: Vector2, r: float) -> bool:
	var g: Grid = sim.grid
	var home: Vector2i = Grid.world_to_cell(origin)
	var steps: int = maxi(1, ceili(r / SPAWN_SAMPLE))
	for s in range(steps, 0, -1):   # the far end first: that is where most tries fail
		var c: Vector2i = Grid.world_to_cell(origin + dir * (r * float(s) / float(steps)))
		if c != home and not g.is_walkable(c):
			return false
	return true


func _target_cell(e) -> Vector2i:
	var g: Grid = sim.grid
	if e.behaviour == "phage":
		# A phage cannot bite, so it wants a vessel it can walk to: one on its own patch of free
		# ground. Only when there is none it heads for the nearest vessel anyway and gnaws at
		# whatever is in the way (see _attack).
		var comp: int = _comp_at(Grid.world_to_cell(e.pos))
		var vc := Vector2i(-1, -1)
		if comp >= 0:
			vc = _nearest_conducting(g, e.pos, comp)
		e.blocked = vc == Vector2i(-1, -1)
		if e.blocked:
			vc = _nearest_conducting(g, e.pos, -1)
		if vc != Vector2i(-1, -1):
			# Stay on the vessel it is already heading for unless another one is clearly closer.
			# Without this two near-equal vessels make the phage change target, and repath, on
			# every tick.
			var cur: Vector2i = e.path_target
			if cur != vc and g.in_bounds(cur) and g.conducts(cur) and (e.blocked or _comp_at(cur) == comp):
				var d_cur: float = e.pos.distance_to(Grid.cell_center(cur))
				var d_new: float = e.pos.distance_to(Grid.cell_center(vc))
				if d_new > d_cur - RETARGET_GAIN:
					return cur
			return vc
	if sim.heart != null:
		var h: Organ = sim.heart
		return h.cell + Vector2i(int(h.size.x / 2), int(h.size.y / 2))
	return Vector2i(-1, -1)


var _conduct_cells := PackedVector2Array()   # centres of conducting cells (cache)
var _conduct_idx := PackedInt32Array()       # their cell indices (same order)
var _conduct_dirty := true

## The conducting cell closest to `pos`. With `comp` >= 0 only cells on that patch of free
## ground count (see _label_components); -1 takes any.
func _nearest_conducting(g: Grid, pos: Vector2, comp: int = -1) -> Vector2i:
	if _conduct_dirty:
		_conduct_dirty = false
		_conduct_cells.clear()
		_conduct_idx.clear()
		for i in g.w * g.h:
			var c := g.cell_of(i)
			if g.conducts(c):
				_conduct_cells.append(Grid.cell_center(c))
				_conduct_idx.append(i)
	var best := Vector2(-1, -1)
	var bd: float = 1.0e18
	var comp_n: int = _comp.size()
	for k in _conduct_cells.size():
		if comp >= 0:
			var ci: int = _conduct_idx[k]
			if ci >= comp_n or _comp[ci] != comp:
				continue
		var p: Vector2 = _conduct_cells[k]
		var d: float = p.distance_squared_to(pos)
		if d < bd:
			bd = d
			best = p
	if best.x < 0.0:
		return Vector2i(-1, -1)
	return Grid.world_to_cell(best)


## Path sharing: next_hop[cell] = the following cell on a known shortest path to the heart.
## Enemies standing on any cell of a previously found path just follow it (no new A* query).
## Cleared whenever the A* grid is rebuilt (buildings changed).
var _next_hop := {}
var _hop_target := Vector2i(-1, -1)

func _repath(e, target: Vector2i) -> void:
	var g: Grid = sim.grid
	var start := Grid.world_to_cell(e.pos)
	# a phage that can walk to its vessel takes the grid where organs are walls
	var round_organs: bool = e.behaviour == "phage" and not e.blocked and _astar_free != null
	if not round_organs and target == _hop_target and _next_hop.has(start) and _astar != null and not _astar.is_point_solid(start):
		e.path_target = target
		e.path = []
		var c := start
		var guard := 0
		while c != target and _next_hop.has(c) and guard < 48:
			c = _next_hop[c]
			e.path.append(c)
			guard += 1
		if not e.path.is_empty():
			e.repath_t = _t("repath_interval", 0.5) * (0.85 + 0.3 * _rng.randf())
			return
	if not g.in_bounds(start):
		start = _clamp_cell(start)
	if not g.in_bounds(target):
		target = _clamp_cell(target)
	e.path_target = target
	var found: Array = []
	if _astar != null and _astar.is_point_solid(start):
		# off the tissue (should not happen: spawn() and the movement keep units on it): walk
		# straight to the nearest free ground cell
		var esc := _nearest_open(start)
		found = [start, esc] if esc != Vector2i(-1, -1) else []
	elif round_organs:
		found = _astar_free.get_id_path(start, target, true)
	elif _astar != null:
		found = _astar.get_id_path(start, target, true)
	e.path = []
	for i in range(1, found.size()):
		e.path.append(found[i])
	if e.path.is_empty() and start == target:
		# Already on the target cell, but not at its centre yet: walk there. Without this a
		# phage that repaths just inside its vessel cell has no path and stands still for good.
		e.path.append(target)
	# remember the hops toward the heart so others can reuse this path
	if e.behaviour != "phage" and found.size() > 1:
		if _hop_target != target:
			_next_hop.clear()
			_hop_target = target
		# Only cells that have no hop yet. Every cell keeps one route, so units that follow
		# each other do not zig-zag between equal-cost variants of the path.
		for i in range(found.size() - 1):
			if not _next_hop.has(found[i]):
				_next_hop[found[i]] = found[i + 1]
	var base: float = _t("repath_interval", 0.5)
	e.repath_t = base * (0.85 + 0.3 * _rng.randf())


## An organ can only be bitten from right next to it.
func _in_reach(e, o) -> bool:
	var r: Rect2 = o.rect().grow(e.radius + 10.0)
	return r.has_point(e.pos)


## Closest free ground cell around `c`: never an organ cell, so a unit that is off the tissue
## walks back onto it and does not bite a wall from the void. Radius 6 first, then the whole
## map, so the unit always gets a way back.
func _nearest_open(c: Vector2i) -> Vector2i:
	return _nearest_walkable(Grid.cell_center(c), 6)


func _attack(e, o) -> void:
	if e.atk_t > 0.0:
		return
	e.atk_t = e.attack_rate
	var dmg: float = e.damage
	if dmg <= 0.0:
		# A unit that cannot hurt organs (a phage) bites only when it is walled in. The bite is
		# weak, but it is never zero, so the unit cannot stand at a wall for good.
		dmg = maxf(0.0, _t("blocked_bite", 3.0) * float(sim.diff("enemy_damage")))
	if _gc["on"] and e.damage <= 0.0: _gc["nibble"] += 1   # TEMP-E2
	if _gc["on"] and dmg <= 0.0: _gc["zero"] += 1   # TEMP-E2
	o.damage(dmg)
	var fx = _fx()
	if fx != null and fx.has_method("ring"):
		fx.ring(_fx_pos(e), e.color, ATTACK_RING + e.radius, 0.3)
	if _hit_sfx_cd <= 0.0:
		# a membrane gives a dull rubber thup; a real organ being bitten is the louder enemy_hit
		Audio.play_sfx("wall_hit" if o.has_role("wall") else "enemy_hit", e.pos)
		_hit_sfx_cd = 0.07


func _inject(e) -> void:
	var g: Grid = sim.grid
	var cell: Vector2i = Grid.world_to_cell(e.pos)
	if g.in_bounds(cell) and g.conducts(cell):
		sim.blood.inject(cell, e.inject)
	var fx = _fx()
	if fx != null:
		var cp: Vector2 = Grid.cell_center(cell) if g.in_bounds(cell) else _fx_pos(e)
		var sz: float = _draw_size(e)
		if fx.has_method("dive"):
			fx.dive(cp, e.color, 10, maxf(14.0, sz * 0.7), 0.45)
		if fx.has_method("ring"):
			fx.ring(cp, e.color.lightened(0.25), maxf(14.0, sz * 0.6), 0.4)
	var ms: int = Time.get_ticks_msec()
	if ms - _inject_sfx_ms >= 300:
		_inject_sfx_ms = ms
		Audio.play_sfx("phage_inject", e.pos)
	e.alive = false   # no biomass drop: the phage is inside the blood now


func _tick_boss(e, dt: float) -> void:
	if e.spawn_interval <= 0.0 or e.spawn_count <= 0:
		return
	e.spawn_t -= dt
	if e.spawn_t > 0.0:
		return
	e.spawn_t = e.spawn_interval
	for _k in e.spawn_count:
		spawn(e.spawn_id, _spawn_point_near(e.pos, e.radius + 12.0, e.radius + 34.0))


func _tick_sac(e, dt: float) -> void:
	var g: Grid = sim.grid
	e.creep_t -= dt
	if e.creep_t <= 0.0:
		e.creep_t = 0.5
		var cc: Vector2i = Grid.world_to_cell(e.pos)
		var rad: int = ceili(float(e.creep_radius))
		var r2: float = float(e.creep_radius) * float(e.creep_radius)
		for dy in range(-rad, rad + 1):
			for dx in range(-rad, rad + 1):
				if float(dx * dx + dy * dy) > r2:
					continue
				var nc: Vector2i = cc + Vector2i(dx, dy)
				if not g.in_bounds(nc):
					continue
				g.infection[g.idx(nc)] = 1.0
		if e.creep_radius > 0.0:
			g.tissue_dirty = true

	if e.spawn_interval <= 0.0 or e.spawn_enemy == "" or e.max_children <= 0:
		return
	e.spawn_t -= dt
	if e.spawn_t > 0.0:
		return
	e.spawn_t = e.spawn_interval
	if e.live_kids >= e.max_children:
		return
	var kid = spawn(e.spawn_enemy, _spawn_point_near(e.pos, e.radius + 8.0, e.radius + 14.0))
	if kid != null and kid is Enemy:
		var ke: Enemy = kid as Enemy
		ke.parent_sac = e
		e.live_kids += 1


func _separation_grid() -> Dictionary:
	var g: Grid = sim.grid
	var buckets := {}
	for e in enemies:
		if not e.alive:
			continue
		var c := Grid.world_to_cell(e.pos)
		if not g.in_bounds(c):
			c = _clamp_cell(c)
		var key: int = c.y * g.w + c.x
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(e)
	return buckets


func _separation(e, buckets: Dictionary) -> Vector2:
	var g: Grid = sim.grid
	var c := Grid.world_to_cell(e.pos)
	var out := Vector2.ZERO
	var force: float = _t("separation_force", 42.0)
	for dy in range(-1, 2):
		for dx in range(-1, 2):
			var nc := c + Vector2i(dx, dy)
			if not g.in_bounds(nc):
				continue
			var arr = buckets.get(nc.y * g.w + nc.x, [])
			for other in arr:
				if other == e or not other.alive:
					continue
				var delta: Vector2 = e.pos - other.pos
				var d: float = delta.length()
				var want: float = (e.radius + other.radius) * 0.95
				if d < 0.001 or d >= want:
					continue
				out += (delta / d) * (1.0 - d / want) * force
	return out


var _gc := {"on": false, "bad": 0, "edge": 0, "inorgan": 0, "ticks": 0, "samples": 0, "spawns": 0, "settled": 0, "far": 0.0, "nibble": 0, "zero": 0, "wait": 0, "stuck": 0, "shown": 0}   # TEMP-E2
func _gc_spawn(id: String, asked: Vector2, got: Vector2) -> void:   # TEMP-E2
	_gc["spawns"] += 1   # TEMP-E2
	var moved: float = asked.distance_to(got)   # TEMP-E2
	if not sim.grid.is_solid_ground(Grid.world_to_cell(asked)):   # TEMP-E2
		_gc["settled"] += 1   # TEMP-E2
		_gc["far"] = maxf(float(_gc["far"]), moved)   # TEMP-E2
	if not sim.grid.is_solid_ground(Grid.world_to_cell(got)):   # TEMP-E2
		print("GROUNDCHECK spawn still off ground: ", id, " asked=", asked, " got=", got)   # TEMP-E2
func _gc_tick() -> void:   # TEMP-E2
	var g: Grid = sim.grid   # TEMP-E2
	_gc["ticks"] += 1   # TEMP-E2
	for e in enemies:   # TEMP-E2
		if not e.alive:   # TEMP-E2
			continue   # TEMP-E2
		_gc["samples"] += 1   # TEMP-E2
		var c: Vector2i = Grid.world_to_cell(e.pos)   # TEMP-E2
		if not g.is_solid_ground(c):   # TEMP-E2
			_gc["bad"] += 1   # TEMP-E2
			if int(_gc["shown"]) < 12:   # TEMP-E2
				_gc["shown"] += 1   # TEMP-E2
				print("GROUNDCHECK off ground: ", e.def_id, " pos=", e.pos, " cell=", c, " t=", sim.time)   # TEMP-E2
		else:   # TEMP-E2
			if g.get_occupant(c) != -1 and e.behaviour != "sac":   # TEMP-E2
				_gc["inorgan"] += 1   # TEMP-E2
			var m: float = _margin_of(e.radius) - 0.05   # TEMP-E2
			if _ground_clamp(e.pos, m).distance_to(e.pos) > 0.01:   # TEMP-E2
				_gc["edge"] += 1   # TEMP-E2
				if int(_gc["shown"]) < 12:   # TEMP-E2
					_gc["shown"] += 1   # TEMP-E2
					print("GROUNDCHECK near edge: ", e.def_id, " pos=", e.pos, " cell=", c, " t=", sim.time)   # TEMP-E2
		if e.behaviour != "sac" and e.path.is_empty() and e.pos == e.prev_pos:   # TEMP-E2
			_gc["stuck"] += 1   # TEMP-E2
	if int(_gc["ticks"]) % 100 == 0:   # TEMP-E2
		_gc_print()   # TEMP-E2
func _gc_print() -> void:   # TEMP-E2
	print("GROUNDCHECK bad=%d edge=%d ticks=%d samples=%d alive=%d spawns=%d settled=%d (max move %.0f px) inorgan=%d phage_nibble=%d zero_bites=%d phage_wait=%d nopath_ticks=%d" % [_gc["bad"], _gc["edge"], _gc["ticks"], _gc["samples"], count(), _gc["spawns"], _gc["settled"], _gc["far"], _gc["inorgan"], _gc["nibble"], _gc["zero"], _gc["wait"], _gc["stuck"]])   # TEMP-E2
func _exit_tree() -> void:   # TEMP-E2
	if _gc["on"]: _gc_print()   # TEMP-E2

func _cleanup() -> void:
	var keep: Array = []
	for e in enemies:
		if e.alive:
			keep.append(e)
	enemies = keep


func _clamp_pos(p: Vector2) -> Vector2:
	var g: Grid = sim.grid
	return Vector2(
		clampf(p.x, 8.0, maxf(8.0, float(g.w * Grid.CELL) - 8.0)),
		clampf(p.y, 8.0, maxf(8.0, float(g.h * Grid.CELL) - 8.0))
	)


func _clamp_cell(c: Vector2i) -> Vector2i:
	var g: Grid = sim.grid
	return Vector2i(clampi(c.x, 0, g.w - 1), clampi(c.y, 0, g.h - 1))


func _world():
	if not is_inside_tree():
		return null   # scene teardown: get_tree() would be null (a hard crash in release builds)
	var w = get_tree().current_scene
	if w == null:
		w = get_parent()
	return w


func _fx():
	var w = _world()
	return w.get("fx") if w != null else null


# ------------------------------------------------------------------ drawing

func _draw() -> void:
	if not Sim.PROFILE:
		_prof_draw()
		return
	var __t := Time.get_ticks_usec()
	_prof_draw()
	Sim.prof["  frame:enemy_manager.gd._draw"] = int(Sim.prof.get("  frame:enemy_manager.gd._draw", 0)) + Time.get_ticks_usec() - __t

func _prof_draw() -> void:
	if sim == null or enemies.is_empty():
		return
	var reduced: bool = bool(Game.settings.get("reduced_motion", false))
	var now: float = Time.get_ticks_msec() / 1000.0
	for e in enemies:
		if not e.alive:
			continue
		_draw_enemy(e, now, reduced)


var _halo_t: GradientTexture2D
var _shadow_t: GradientTexture2D

static func _radial(c: Color, a0: float, a_mid: float) -> GradientTexture2D:
	var g := Gradient.new()
	g.set_color(0, Color(c, a0))
	g.set_color(1, Color(c, 0.0))
	g.add_point(0.6, Color(c, a_mid))
	var t := GradientTexture2D.new()
	t.gradient = g
	t.fill = GradientTexture2D.FILL_RADIAL
	t.fill_from = Vector2(0.5, 0.5)
	t.fill_to = Vector2(1.0, 0.5)
	t.width = 64
	t.height = 64
	return t

func _halo_tex() -> GradientTexture2D:
	if _halo_t == null:
		_halo_t = _radial(LILAC, 0.16, 0.08)
	return _halo_t

func _shadow_tex() -> GradientTexture2D:
	if _shadow_t == null:
		_shadow_t = _radial(SHADOW_COL, 0.30, 0.16)
	return _shadow_t

## One enemy: halo, shadow, sprite (with smooth facing + walk squash), status bar.
## Spleens turn enemies killed near them into biomass.
## `pos` is the sim position (range check), `fx_pos` is where the sprite was (the popup).
func _spleen_bounty(pos: Vector2, fx_pos: Vector2) -> void:
	for o in sim.organs:
		if not o.has_role("spleen") or o.efficiency <= 0.05:
			continue
		if o.center().distance_to(pos) <= o.num("bounty_radius", 7.0) * Grid.CELL:
			var amount: float = o.num("bounty", 6.0) * minf(o.efficiency, 2.0)
			sim.add_biomass(amount)
			var fx = _fx()
			if fx != null and fx.has_method("float_text"):
				# merges with the kill's own "+N" popup (same tag, same spot)
				fx.float_text(fx_pos + Vector2(0, -12), "+%d" % int(round(amount)), UITheme.BIOMASS, "bio")
			return

func _draw_enemy(e, now: float, reduced: bool) -> void:
	# A saved elite can be restored after spawn. Resolve its matching silhouette
	# only when the variant changes, keeping all species recognisable.
	if e.def_id == "spore_mite" and e.elite != e.variant_art:
		_apply_art(e)
	var size: float = _draw_size(e)
	var real_pos: Vector2 = e.pos
	# emerge: the unit grows out of the wound (ease-out-back) and fades in; alpha only when reduced
	var ek: float = clampf((now - float(e.born)) / maxf(0.05, float(e.emerge)), 0.0, 1.0)
	var alpha: float = ek
	# the smoothed position between two sim ticks (see _prof_process), not the raw tick position
	var dpos: Vector2 = e.draw_pos
	if not reduced:
		if ek < 1.0:
			size *= maxf(0.05, _ease_back(ek))
			dpos += Vector2(0.0, 6.0 * (1.0 - ek))
		dpos += e.knock
	# every draw below uses e.pos: draw at the visual position, restore after
	e.pos = dpos
	_draw_enemy_at(e, now, reduced, size, alpha)
	e.pos = real_pos


## 0 -> 1 with a soft overshoot (easeOutBack).
static func _ease_back(x: float) -> float:
	if x >= 1.0:
		return 1.0
	var c1 := 1.70158
	var y := x - 1.0
	return 1.0 + (c1 + 1.0) * y * y * y + c1 * y * y


func _draw_enemy_at(e, now: float, reduced: bool, size: float, alpha: float) -> void:
	if e.elite != "" and alpha > 0.6:
		_draw_elite_aura(e, size, now)
	if e.slow_t > 0.0:
		# complement proteins sticking to it: a soft golden fuzz
		draw_circle(e.pos, size * 0.62, Color(1.0, 0.84, 0.45, 0.16 * alpha))
		draw_arc(e.pos, size * 0.62, 0.0, TAU, 20, Color(1.0, 0.86, 0.5, 0.45 * alpha), 1.5, true)
	var flash_k: float = clampf(float(e.flash) / _flash_dur(), 0.0, 1.0)
	var breath: float = 0.0 if reduced else sin(now * 2.1 + float(e.phase)) * 0.05

	# Faint lilac halo + soft drop shadow, each a single pre-baked radial texture (cheap to draw).
	var hr: float = size * (0.78 + breath)
	draw_texture_rect(_halo_tex(), Rect2(e.pos - Vector2(hr, hr), Vector2(hr, hr) * 2.0), false, Color(1, 1, 1, alpha))
	var sw: float = size * 0.44
	var sc: Vector2 = e.pos + Vector2(0.0, size * 0.16 + 2.0)
	draw_texture_rect(_shadow_tex(), Rect2(sc - Vector2(sw, sw * 0.42), Vector2(sw * 2.0, sw * 0.84)), false, Color(1, 1, 1, alpha))

	var is_sac: bool = e.behaviour == "sac"
	var wob: float = 0.0
	if not reduced:
		if is_sac:
			wob = sin(now * 1.5 + float(e.phase)) * 0.045
		else:
			# fast units take a longer stride, so a phage waves at about the pace of a mite
			var stride: float = 0.55 * minf(1.0, WOBBLE_REF_SPEED / maxf(1.0, float(e.speed)))
			wob = sin(float(e.walked) * stride + float(e.phase)) * 0.055
	if is_sac:
		var pulse: float = 0.5 + 0.5 * sin(now * 1.8 + float(e.phase))
		var pore: Color = LILAC
		pore.a = (0.10 + 0.10 * pulse) * alpha
		draw_circle(e.pos, size * (0.34 + 0.04 * pulse), pore)
		pore.a = (0.18 + 0.12 * pulse) * alpha
		draw_circle(e.pos + Vector2(size * 0.08, -size * 0.05), size * 0.10, pore)
		draw_circle(e.pos + Vector2(-size * 0.10, size * 0.06), size * 0.08, Color(pore.r, pore.g, pore.b, (0.14 + 0.10 * pulse) * alpha))
	if e.sprite != null:
		var sprite: Texture2D = e.sprite
		if not reduced and e.cycle != null:
			sprite = e.cycle.infection(sim.time,e.walked,e.phase)
		var sz := sprite.get_size()
		var base: float = size / maxf(maxf(sz.x, sz.y), 1.0)
		var rot: float = 0.0 if is_sac else float(e.vis_angle)
		# a fresh hit squashes the unit a little (it flinches); not under reduced motion
		var sq := Vector2.ONE
		if flash_k > 0.0 and not reduced:
			sq = Vector2(1.0 + 0.15 * flash_k, 1.0 - 0.12 * flash_k)
		draw_set_transform(e.pos, rot, Vector2(base * (1.0 + wob) * sq.x, base * (1.0 - wob) * sq.y))
		draw_texture(sprite, -sz * 0.5, Color(1, 1, 1, alpha))
		if flash_k > 0.0 and e.flash_tex != null:
			# the silhouette may be a smaller copy: stretch it over the sprite's rect
			draw_texture_rect(e.flash_tex, Rect2(-sz * 0.5, sz), false, Color(1.0, 1.0, 1.0, flash_k * alpha))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
	else:
		_draw_spikes(e, now, wob, reduced, flash_k)

	if alpha < 1.0:
		return
	if e.behaviour == "boss":
		_draw_boss_bar(e, size)
	elif float(e.hp) < float(e.max_hp) - 0.001:
		_draw_hp_bar(e, size)


## Visual sprite size: phage ~22 px up to the spore mother ~110 px.
func _draw_size(e) -> float:
	var factor: float = 2.9
	match str(e.behaviour):
		"phage":
			factor = 3.3
		"driller":
			factor = 2.7
		"boss":
			factor = 4.6
	var diameter: float = maxf(MIN_DRAW_SIZE, float(e.radius) * factor)
	return diameter * (1.28 if e.elite != "" else 1.06)


func _draw_spikes(e, now: float, wob: float, reduced: bool, flash_k: float) -> void:
	var col: Color = e.color
	if flash_k > 0.0:
		col = col.lerp(Color.WHITE, flash_k)
	var pts := PackedVector2Array()
	var n: int = int(e.spikes) * 2
	var spin: float = float(e.vis_angle) + (0.0 if reduced else now * 0.35)
	var rad: float = maxf(MIN_DRAW_SIZE, float(e.radius) * 2.0) * 0.5
	for i in n:
		var ang: float = spin + TAU * float(i) / float(n)
		var rr: float = rad * (1.0 + wob * sin(float(i) * 1.7 + float(e.phase)))
		if i % 2 == 1:
			rr *= 0.45
		pts.append(e.pos + Vector2(cos(ang), sin(ang)) * rr)
	draw_colored_polygon(pts, col)
	var core: Color = col.lightened(0.25)
	core.a = 0.9
	draw_circle(e.pos, rad * 0.42, core)
	draw_circle(e.pos - Vector2(rad * 0.12, rad * 0.12), rad * 0.13, Color.WHITE)


## Thin rounded bar, only while damaged.
func _draw_hp_bar(e, size: float) -> void:
	var f: float = clampf(float(e.hp) / maxf(1.0, float(e.max_hp)), 0.0, 1.0)
	var width: float = clampf(size * 0.72, 16.0, 58.0)
	var height: float = 3.2
	var p: Vector2 = Vector2(float(e.pos.x) - width * 0.5, float(e.pos.y) - size * 0.52 - 6.0)
	_draw_round_rect(Rect2(p - Vector2(1.0, 1.0), Vector2(width + 2.0, height + 2.0)), HP_BG)
	_draw_round_rect(Rect2(p, Vector2(width, height)), Color(0.26, 0.18, 0.36, 0.55))
	var fill: Color = HP_FILL.lerp(HP_LOW, 1.0 - f)
	_draw_round_rect(Rect2(p, Vector2(maxf(height, width * f), height)), fill)


## Boss keeps its big bar above the (much larger) sprite.
func _draw_boss_bar(e, size: float) -> void:
	var width: float = maxf(float(e.radius) * 3.2, size * 0.8)
	var height: float = 7.0
	var p: Vector2 = Vector2(float(e.pos.x) - width * 0.5, float(e.pos.y) - size * 0.5 - 18.0)
	var f: float = clampf(float(e.hp) / maxf(1.0, float(e.max_hp)), 0.0, 1.0)
	_draw_round_rect(Rect2(p - Vector2(2.0, 2.0), Vector2(width + 4.0, height + 4.0)), Color(0.10, 0.06, 0.15, 0.85))
	_draw_round_rect(Rect2(p, Vector2(width, height)), Color(0.24, 0.16, 0.32, 0.9))
	var fill: Color = HP_FILL.lerp(HP_LOW, 1.0 - f)
	_draw_round_rect(Rect2(p, Vector2(maxf(height, width * f), height)), fill)


func _draw_round_rect(r: Rect2, col: Color) -> void:
	var rad: float = r.size.y * 0.5
	if r.size.x <= r.size.y:
		draw_circle(r.position + r.size * 0.5, rad, col)
		return
	draw_rect(Rect2(r.position + Vector2(rad, 0.0), Vector2(r.size.x - rad * 2.0, r.size.y)), col)
	draw_circle(r.position + Vector2(rad, rad), rad, col)
	draw_circle(Vector2(r.position.x + r.size.x - rad, r.position.y + rad), rad, col)


## Pre-builds a white silhouette once per enemy type (never inside _draw). The builder is shared
## with the organ hit / upgrade flashes (OrganLayer.silhouette, cached per key).
func _flash_tex_for(enemy_id: String, src: Texture2D) -> Texture2D:
	if src == null:
		return null
	if _flash_tex.has(enemy_id):
		return _flash_tex[enemy_id] as Texture2D
	var tex: Texture2D = OrganLayer.silhouette(("enemy:" if _classic else "sculpt:") + enemy_id, src)
	_flash_tex[enemy_id] = tex
	return tex


## A readable halo for elites: steel plates, cyan speed streaks, green buds or a pink pulse.
func _draw_elite_aura(e, size: float, now: float) -> void:
	var col: Color = ELITE_COLORS.get(e.elite, Color.WHITE)
	var r: float = size * 0.57
	match e.elite:
		"armored":
			for k in 6:
				var a: float = TAU * float(k) / 6.0 + now * 0.4
				draw_arc(e.pos, r, a, a + 0.7, 6, Color(col, 0.85), 3.5, true)
		"swift":
			var back := Vector2.from_angle(float(e.vis_angle) + PI)
			for k in 3:
				var o := back.orthogonal() * (float(k) - 1.0) * size * 0.22
				draw_line(e.pos + back * size * 0.45 + o, e.pos + back * size * (0.9 + 0.1 * float(k)) + o, Color(col, 0.6), 2.0, true)
			draw_arc(e.pos, r, 0.0, TAU, 24, Color(col, 0.45), 1.5, true)
		"splitter":
			for k in 4:
				var a2: float = TAU * float(k) / 4.0 + now * 1.2
				draw_circle(e.pos + Vector2(cos(a2), sin(a2)) * r, 3.0, Color(col, 0.9))
			draw_arc(e.pos, r, 0.0, TAU, 24, Color(col, 0.35), 1.5, true)
		"regen":
			var k3: float = 0.5 + 0.5 * sin(now * 4.0 + float(e.phase))
			draw_circle(e.pos, r * (0.95 + 0.1 * k3), Color(col, 0.10 + 0.08 * k3))
			draw_arc(e.pos, r * (0.95 + 0.1 * k3), 0.0, TAU, 24, Color(col, 0.6), 1.5, true)
