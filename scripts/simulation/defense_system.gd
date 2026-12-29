extends Node2D
## Defense system (owner: agent "defense"). Runs turret organs and their projectiles.
##   turret_aoe (mast cell)     -> histamine shockwave + passive tissue cleanse
##   turret_ranged (antibody gland) -> homing antibody projectiles
##   lymph (lymph node)         -> heals nearby organs, pulses a soft green aura
##   turret_melee (macrophage)  -> bites the nearest enemy in reach, heals itself from the bite
##   turret_sniper (NK cell)    -> instant long-range strike on the toughest enemy in range
##   slow_aura (complement)     -> slows enemies in range and makes them take more damage
## Enemies come from world.enemies (documented API only), never edited here.
## Everything is frame-rate driven, scaled by sim.speed and frozen while paused.

const SHOT_LIFE := 3.0
const CLEANSE_INTERVAL := 3.0
const CLEANSE_STRENGTH := 0.25
const AURA_INTERVAL := 2.4
const RETRY_DELAY := 0.25        # pause after a failed glucose payment
const WARN_COOLDOWN := 30.0
const SCAN_INTERVAL := 0.2

## Live projectiles. Only their numeric data and save-local target indices go to disk.
var _shots: Array = []
## organ id -> enemy. Kept here (not in organ.data) so save files stay JSON-safe.
var _targets := {}
var _warn_t := 0.0
var _prune_t := 0.0
## NK strikes being drawn: {"from", "to", "t"} (seconds left).
var _beams: Array = []
var _aura_t := 0.0
var _world = null

var sim

func setup(s) -> void:
	sim = s
	_world = null
	sim.beat.connect(_on_heart_beat)

## Innate immunity of the heart: every beat a soft shockwave hits enemies right next to it.
## Keeps a few leaked mites from killing the run, big waves still overwhelm it.
func _on_heart_beat() -> void:
	if sim == null or sim.ended or sim.heart == null:
		return
	var h = sim.heart
	var dmg: float = h.num("pulse_damage", 7.0) * clampf(h.efficiency, 0.3, 1.0) * sim.mod("turret_damage")
	var r: float = h.num("pulse_range", 3.6) * Grid.CELL
	var hit := _enemies_near(h.center(), r)
	if hit.is_empty():
		return
	for e in hit:
		_hurt(e, dmg, "heart_pulse", h.center())
	_ring(h.center(), Color(1.0, 0.62, 0.72, 0.8), r, 0.5)

func to_save() -> Dictionary:
	var slots := {}
	var controller = sim.systems.get("enemies")
	if controller != null:
		# Match EnemyManager.to_save() exactly, including dead entries not
		# yet pruned from the live list. No object references cross a save.
		for e in controller.enemies:
			if e.alive:
				slots[e] = slots.size()
	var cooldowns := {}
	for o in sim.organs:
		if o.cooldown > 0.0:
			cooldowns[str(o.id)] = o.cooldown
	var locks := {}
	for id in _targets:
		if slots.has(_targets[id]) and sim.organ_by_id.has(id):
			locks[str(id)] = slots[_targets[id]]
	var flying: Array = []
	for p in _shots:
		var pos: Vector2 = p.pos
		var vel: Vector2 = p.vel
		flying.append({"x": pos.x, "y": pos.y, "vx": vel.x, "vy": vel.y,
			"enemy": slots.get(p.target, -1), "life": p.life, "dmg": p.dmg, "spd": p.spd})
	return {"cooldowns": cooldowns, "locks": locks, "shots": flying,
		"warn": _warn_t, "aura": _aura_t, "prune": _prune_t}


func from_save(d) -> void:
	_shots.clear()
	_targets.clear()
	_beams.clear()
	_warn_t = 0.0
	_aura_t = 0.0
	_prune_t = 0.0
	if not d is Dictionary:
		return
	if RunFiles.number(d.get("warn")):
		_warn_t = clampf(d.warn, 0.0, WARN_COOLDOWN)
	if RunFiles.number(d.get("aura")):
		_aura_t = maxf(0.0, d.aura)
	if RunFiles.number(d.get("prune")):
		_prune_t = maxf(0.0, d.prune)
	if d.get("cooldowns") is Dictionary:
		for o in sim.organs:
			var cd = d.cooldowns.get(str(o.id))
			if RunFiles.number(cd):
				o.cooldown = maxf(0.0, cd)
	# System order depends on the JSON writer. Link before sim_started
	# regardless of whether defense or enemies was deserialized first.
	var em = sim.systems.get("enemies")
	if em != null and (d.has("locks") or d.has("shots")):
		if em.loaded_roster:
			_link_shots(d)
		else:
			em.roster_restored.connect(_link_shots.bind(d), CONNECT_ONE_SHOT)


func _link_shots(d: Dictionary) -> void:
	var controller = sim.systems.get("enemies")
	if controller == null:
		return
	var enemies: Array = controller.enemies
	if d.get("locks") is Dictionary:
		for o in sim.organs:
			var idx = d.locks.get(str(o.id))
			if RunFiles.number(idx) and idx >= 0 and idx < enemies.size():
				_targets[o.id] = enemies[int(idx)]
	if not d.get("shots") is Array:
		return
	for p in d.shots:
		if not p is Dictionary:
			continue
		var ok := true
		for k in ["x", "y", "vx", "vy", "life", "enemy", "dmg", "spd"]:
			if not RunFiles.number(p.get(k)):
				ok = false
				break
		if not ok or p.life <= 0.0 or p.life > SHOT_LIFE or p.spd <= 0.0 or p.dmg < 0:
			continue
		var i := int(p.enemy)
		_shots.append({"pos": Vector2(p.x, p.y), "vel": Vector2(p.vx, p.vy),
			"target": enemies[i] if i >= 0 and i < enemies.size() else null,
			"life": float(p.life), "dmg": float(p.dmg), "spd": float(p.spd)})

# ------------------------------------------------------------------ update

func _process(delta: float) -> void:
	if not Sim.PROFILE:
		_prof_process(delta)
		return
	var __t := Time.get_ticks_usec()
	_prof_process(delta)
	Sim.prof["  frame:defense_system.gd._process"] = int(Sim.prof.get("  frame:defense_system.gd._process", 0)) + Time.get_ticks_usec() - __t

func _prof_process(delta: float) -> void:
	if sim == null or sim.grid == null:
		return
	if sim.paused or sim.ended or get_tree().paused:
		return
	var dt: float = delta * sim.speed
	if dt <= 0.0:
		return
	_world = get_tree().current_scene
	_warn_t = maxf(0.0, _warn_t - dt)
	_prune_t -= dt
	if _prune_t <= 0.0:
		_prune_t = 2.0
		_prune_targets()
	for o in sim.organs:
		if o.efficiency <= 0.05:
			continue
		if o.has_role("turret_aoe"):
			_tick_mast(o, dt)
		elif o.has_role("turret_ranged"):
			_tick_ranged(o, dt)
		elif o.has_role("lymph"):
			_tick_lymph(o, dt)
		elif o.has_role("turret_melee"):
			_tick_melee(o, dt)
		elif o.has_role("turret_sniper"):
			_tick_sniper(o, dt)
	_aura_t -= dt
	if _aura_t <= 0.0:
		_aura_t = 0.25
		for o in sim.organs:
			if o.has_role("slow_aura") and o.efficiency > 0.05:
				_tick_complement(o)
	for b in _beams:
		b["t"] = float(b["t"]) - dt
	_beams = _beams.filter(func(b): return float(b["t"]) > 0.0)
	_update_shots(dt)
	queue_redraw()

## Drops cached targets of removed organs / dead enemies (runs every other second).
func _prune_targets() -> void:
	for id in _targets.keys():
		if not sim.organ_by_id.has(id) or not _alive(_targets[id]):
			_targets.erase(id)

# ------------------------------------------------------------------ mast cell (AoE)

func _tick_mast(o, dt: float) -> void:
	var eff: float = clampf(o.efficiency, 0.05, 2.0)
	var range_cells: float = o.num("range", 2.8) * sim.mod("turret_range")
	var range_px: float = range_cells * Grid.CELL
	# Passive cleanse: works with no enemies and costs no glucose, every 3 s.
	var ct: float = float(o.data.get("cleanse_t", 0.0)) + dt
	if ct >= CLEANSE_INTERVAL:
		ct -= CLEANSE_INTERVAL
		_cleanse_creep(o, range_cells, CLEANSE_STRENGTH)
	o.data["cleanse_t"] = ct
	o.cooldown = maxf(0.0, float(o.cooldown) - dt)
	if o.cooldown > 0.0:
		return
	var hits := _enemies_near(o.center(), range_px)
	if hits.is_empty():
		return
	var cost: float = o.num("shot_glucose", 0.15)
	if cost > 0.0 and not sim.spend_glucose(cost):
		o.cooldown = RETRY_DELAY
		_warn_no_glucose()
		return
	o.cooldown = o.num("cooldown", 0.9) / (eff * sim.mod("turret_rate"))
	o.data["fired_ms"] = Time.get_ticks_msec()
	var dmg: float = o.num("damage", 14.0) * sim.mod("turret_damage")
	var c: Vector2 = o.center()
	for e in hits:
		_hurt(e, dmg, "histamine", c)
	var col: Color = UITheme.PINK
	col.a = 0.55
	_ring(c, col, range_px * 0.85, 0.5)
	Audio.play_sfx("burst", c)
	_cleanse_creep(o, range_cells, CLEANSE_STRENGTH)

## Washes tissue creep out of the organ's range (necrotic wounds stay forever).
func _cleanse_creep(o, radius_cells: float, amount: float) -> void:
	var g: Grid = sim.grid
	if g == null or radius_cells <= 0.0:
		return
	var center: Vector2 = o.center()
	var cc := Grid.world_to_cell(center)
	var r := int(ceil(radius_cells))
	var reach: float = radius_cells * Grid.CELL
	var changed := false
	for y in range(cc.y - r, cc.y + r + 1):
		for x in range(cc.x - r, cc.x + r + 1):
			var c := Vector2i(x, y)
			if not g.in_bounds(c):
				continue
			var i: int = g.idx(c)
			if g.tissue[i] == Grid.T_NECROTIC:
				continue
			var v: float = g.infection[i]
			if v <= 0.0:
				continue
			if Grid.cell_center(c).distance_to(center) > reach:
				continue
			g.infection[i] = maxf(0.0, v - amount)
			changed = true
	if changed:
		g.tissue_dirty = true

# ------------------------------------------------------------------ antibody gland (ranged)

func _tick_ranged(o, dt: float) -> void:
	var eff: float = clampf(o.efficiency, 0.05, 2.0)
	var range_px: float = o.num("range", 7.5) * Grid.CELL * sim.mod("turret_range")
	o.cooldown = maxf(0.0, float(o.cooldown) - dt)
	var tgt = _targets.get(o.id, null)
	if tgt != null and not _alive(tgt):
		tgt = null
		_targets.erase(o.id)
	if tgt != null and _enemy_pos(tgt).distance_to(o.center()) > range_px * 1.15:
		tgt = null
		_targets.erase(o.id)
	# Retarget on a small throttle so the aim indicator follows even between shots.
	var scan: float = float(o.data.get("scan_t", 0.0)) - dt
	if tgt == null and scan <= 0.0:
		scan = SCAN_INTERVAL
		tgt = _nearest(o.center(), range_px)
		if tgt != null:
			_targets[o.id] = tgt
	o.data["scan_t"] = maxf(scan, 0.0)
	if tgt == null or o.cooldown > 0.0:
		return
	var cost: float = o.num("shot_glucose", 0.25)
	if cost > 0.0 and not sim.spend_glucose(cost):
		o.cooldown = RETRY_DELAY
		_warn_no_glucose()
		return
	o.cooldown = o.num("cooldown", 0.7) / (eff * sim.mod("turret_rate"))
	o.data["fired_ms"] = Time.get_ticks_msec()
	_fire(o, tgt)

## World position the ranged organ is aiming at, or null (used by OrganLayer to turn it).
func aim_of(o):
	var tgt = _targets.get(o.id, null)
	if tgt == null or not _alive(tgt):
		return null
	return _enemy_draw_pos(tgt)

func _fire(o, tgt) -> void:
	var c: Vector2 = o.center()
	var dir: Vector2 = _enemy_draw_pos(tgt) - c
	if dir.length() > 0.001:
		dir = dir.normalized()
	else:
		dir = Vector2.RIGHT
	var spd: float = maxf(o.num("projectile_speed", 260.0), 30.0)
	var off: float = o.size.x * Grid.CELL * 0.34
	_shots.append({
		"pos": c + dir * off,
		"vel": dir * spd,
		"target": tgt,
		"life": SHOT_LIFE,
		"dmg": o.num("damage", 9.0) * sim.mod("turret_damage"),
		"spd": spd,
	})
	Audio.play_sfx("shot", c)

# ------------------------------------------------------------------ projectiles

func _update_shots(dt: float) -> void:
	if _shots.is_empty():
		return
	var keep: Array = []
	var g: Grid = sim.grid
	for p in _shots:
		p["life"] = float(p["life"]) - dt
		if float(p["life"]) <= 0.0:
			continue
		var pos: Vector2 = p["pos"]
		var vel: Vector2 = p["vel"]
		var spd: float = float(p["spd"])
		var tgt = p["target"]
		if tgt != null and not _alive(tgt):
			tgt = null
			p["target"] = null
		var step: float = spd * dt
		if tgt != null:
			# chase the sprite: it moves every frame, while pos jumps on the 10 Hz sim tick
			# and would put a kink into the trail on every tick
			var dest: Vector2 = _enemy_draw_pos(tgt)
			var to_t: Vector2 = dest - pos
			var dist: float = to_t.length()
			if dist <= step + _enemy_radius(tgt) + 6.0:
				_hurt(tgt, float(p["dmg"]), "antibody", dest - vel)
				var hit_col: Color = UITheme.ACCENT
				hit_col.a = 0.9
				_burst(dest, hit_col, 5)
				continue
			var want: Vector2 = (to_t / maxf(dist, 0.001)) * spd
			vel = vel.lerp(want, clampf(dt * 10.0, 0.0, 1.0))
			if vel.length() > 0.001:
				vel = vel.normalized() * spd
			p["vel"] = vel
		pos += vel * dt
		if g != null and not g.in_bounds(Grid.world_to_cell(pos)):
			continue
		p["pos"] = pos
		keep.append(p)
	_shots = keep

# ------------------------------------------------------------------ macrophage (melee)

func _tick_melee(o, dt: float) -> void:
	var eff: float = clampf(o.efficiency, 0.05, 2.0)
	o.cooldown = maxf(0.0, float(o.cooldown) - dt)
	if o.cooldown > 0.0:
		return
	var reach: float = o.num("range", 1.7) * Grid.CELL * sim.mod("turret_range") + o.size.x * Grid.CELL * 0.5
	var tgt = _nearest(o.center(), reach)
	if tgt == null:
		return
	var cost: float = o.num("shot_glucose", 0.12)
	if cost > 0.0 and not sim.spend_glucose(cost):
		o.cooldown = RETRY_DELAY
		_warn_no_glucose()
		return
	o.cooldown = o.num("cooldown", 1.5) / (eff * sim.mod("turret_rate"))
	o.data["fired_ms"] = Time.get_ticks_msec()
	var dmg: float = o.num("damage", 55.0) * sim.mod("turret_damage") * minf(eff, 1.6)
	var pos: Vector2 = _enemy_draw_pos(tgt)
	_hurt(tgt, dmg, "bite", o.center())
	o.heal(dmg * o.num("lifesteal", 0.35))
	_ring(pos, Color(0.79, 0.65, 1.0, 0.7), 16.0, 0.3)
	_burst(pos, Color(0.85, 0.72, 1.0), 6)
	Audio.play_sfx("macrophage_bite", pos)

# ------------------------------------------------------------------ NK cell (sniper)

func _tick_sniper(o, dt: float) -> void:
	var eff: float = clampf(o.efficiency, 0.05, 2.0)
	o.cooldown = maxf(0.0, float(o.cooldown) - dt)
	if o.cooldown > 0.0:
		return
	var range_px: float = o.num("range", 12.0) * Grid.CELL * sim.mod("turret_range")
	# the toughest enemy in range (bosses and sacs first)
	var best = null
	var best_hp := -1.0
	for e in _enemies_near(o.center(), range_px):
		var hp: float = float(e.hp)
		if hp > best_hp:
			best_hp = hp
			best = e
	if best == null:
		return
	var cost: float = o.num("shot_glucose", 0.5)
	if cost > 0.0 and not sim.spend_glucose(cost):
		o.cooldown = RETRY_DELAY
		_warn_no_glucose()
		return
	o.cooldown = o.num("cooldown", 2.8) / (eff * sim.mod("turret_rate"))
	o.data["fired_ms"] = Time.get_ticks_msec()
	_targets[o.id] = best
	var pos: Vector2 = _enemy_draw_pos(best)
	_beams.append({"from": o.center(), "to": pos, "t": 0.22})
	_hurt(best, o.num("damage", 110.0) * sim.mod("turret_damage") * minf(eff, 1.6), "granzyme", o.center())
	_ring(pos, Color(1.0, 0.48, 0.61, 0.8), 22.0, 0.35)
	Audio.play_sfx("nk_lance", o.center())

# ------------------------------------------------------------------ complement (slow aura)

func _tick_complement(o) -> void:
	var em = _enemy_manager()
	if em == null or not em.has_method("apply_slow"):
		return
	var r: float = o.num("range", 3.4) * Grid.CELL * sim.mod("turret_range")
	var eff: float = clampf(o.efficiency, 0.0, 1.6)
	var slow: float = 1.0 - (1.0 - o.num("slow", 0.5)) * minf(eff, 1.2)
	var vuln: float = 1.0 + (o.num("vulnerable", 1.3) - 1.0) * eff
	for e in _enemies_near(o.center(), r):
		em.apply_slow(e, slow, 0.6)
		em.apply_vuln(e, vuln, 0.6)

# ------------------------------------------------------------------ lymph node

func _tick_lymph(o, dt: float) -> void:
	var radius_px: float = o.num("filter_radius", 3.0) * Grid.CELL
	var amount: float = o.num("heal", 3.0) * o.efficiency
	if amount > 0.0:
		var c: Vector2 = o.center()
		for other in sim.organs:
			if other == o:
				continue
			var ohp: float = other.hp
			var omax: float = other.max_hp
			if ohp >= omax:
				continue
			if other.center().distance_to(c) <= radius_px:
				other.heal(amount * dt)
	var t: float = float(o.data.get("aura_t", 0.0)) + dt
	if t >= AURA_INTERVAL:
		t -= AURA_INTERVAL
		var aura: Color = UITheme.GOOD
		aura.a = 0.5
		_ring(o.center(), aura, radius_px, 1.0)
	o.data["aura_t"] = t

# ------------------------------------------------------------------ drawing

func _draw() -> void:
	if not Sim.PROFILE:
		_prof_draw()
		return
	var __t := Time.get_ticks_usec()
	_prof_draw()
	Sim.prof["  frame:defense_system.gd._draw"] = int(Sim.prof.get("  frame:defense_system.gd._draw", 0)) + Time.get_ticks_usec() - __t

func _prof_draw() -> void:
	if sim == null:
		return
	_draw_aim()
	_draw_shots()
	_draw_auras()
	_draw_beams()

## Small glowing pointer from each aimed turret toward its current target.
func _draw_aim() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var pulse: float = 0.30 + 0.10 * sin(now * 6.0)
	for o in sim.organs:
		if not o.has_role("turret_ranged"):
			continue
		var tgt = _targets.get(o.id, null)
		if tgt == null or not _alive(tgt):
			continue
		var c: Vector2 = o.center()
		var dir: Vector2 = _enemy_draw_pos(tgt) - c
		if dir.length() < 1.0:
			continue
		dir = dir.normalized()
		var col: Color = UITheme.ACCENT
		col.a = pulse
		draw_line(c + dir * 10.0, c + dir * 26.0, col, 2.0, true)
		draw_circle(c + dir * 28.0, 2.0, col)

func _draw_shots() -> void:
	var col: Color = UITheme.ACCENT.lightened(0.35)
	for p in _shots:
		var pos: Vector2 = p["pos"]
		var vel: Vector2 = p["vel"]
		var dir: Vector2 = vel.normalized()
		if dir.length() < 0.001:
			continue
		var side := Vector2(-dir.y, dir.x)
		# short fading trail
		for k in 3:
			var fade: float = 0.30 - k * 0.09
			var tc := col
			tc.a = fade
			draw_circle(pos - dir * (8.0 + 6.0 * k), 3.0 - k * 0.7, tc)
		# soft glow + Y-shaped antibody glyph
		var glow := col
		glow.a = 0.16
		draw_circle(pos, 6.5, glow)
		var arm: float = 6.0
		var spread: float = 4.5
		draw_line(pos + dir * arm + side * spread, pos, col, 2.0, true)
		draw_line(pos + dir * arm - side * spread, pos, col, 2.0, true)
		draw_line(pos, pos - dir * 5.0, col, 2.0, true)
		draw_circle(pos, 1.8, Color.WHITE)

func _draw_beams() -> void:
	for b in _beams:
		var k: float = clampf(float(b["t"]) / 0.22, 0.0, 1.0)
		var a: Vector2 = b["from"]
		var c: Vector2 = b["to"]
		draw_line(a, c, Color(1.0, 0.45, 0.6, 0.25 * k), 9.0 * k + 2.0, true)
		draw_line(a, c, Color(1.0, 0.85, 0.9, 0.9 * k), 2.2, true)

func _draw_auras() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	for o in sim.organs:
		if o.has_role("slow_aura") and o.efficiency > 0.05:
			var rr: float = o.num("range", 3.4) * Grid.CELL * sim.mod("turret_range")
			var wob: float = 0.96 + 0.03 * sin(now * 1.2 + float(o.id))
			draw_circle(o.center(), rr * wob, Color(1.0, 0.84, 0.45, 0.06))
			draw_arc(o.center(), rr * wob, 0.0, TAU, 40, Color(1.0, 0.86, 0.5, 0.22), 2.0, true)
			continue
		if not o.has_role("lymph"):
			continue
		var r: float = o.num("filter_radius", 3.0) * Grid.CELL
		var wave: float = 0.85 + 0.06 * sin(now * 1.5 + float(o.id))
		var col: Color = UITheme.GOOD
		col.a = 0.10 + 0.04 * sin(now * 1.5 + float(o.id))
		draw_arc(o.center(), r * wave, 0.0, TAU, 32, col, 2.0, true)

# ------------------------------------------------------------------ world / enemy helpers

## Current world scene (cached, re-resolved every frame and after scene changes).
func _scene():
	if _world != null and is_instance_valid(_world):
		return _world
	_world = get_tree().current_scene
	if _world == null:
		_world = get_parent()
	return _world

func _enemies_near(pos: Vector2, radius: float) -> Array:
	var out: Array = []
	var em = _enemy_manager()
	if em == null or not em.has_method("get_enemies_in_radius"):
		return out
	var raw = em.get_enemies_in_radius(pos, radius)
	if typeof(raw) != TYPE_ARRAY:
		return out
	for e in raw:
		if _alive(e):
			out.append(e)
	return out

func _nearest(pos: Vector2, radius: float):
	var em = _enemy_manager()
	if em == null or not em.has_method("nearest_enemy"):
		return null
	var e = em.nearest_enemy(pos, radius)
	return e if _alive(e) else null

func _enemy_manager():
	var w = _scene()
	if w == null:
		return null
	return w.get("enemies")

## `from` = where the blow came from (shooter / shot origin): the unit recoils away from it.
func _hurt(e, amount: float, kind: String, from: Vector2 = Vector2.INF) -> void:
	var em = _enemy_manager()
	if em == null or not em.has_method("damage_enemy"):
		return
	em.damage_enemy(e, amount, kind, from)

## Enemy objects expose `alive`, `pos`, `radius` (see AGENTS.md). Dictionaries are
## tolerated too so a data-driven manager keeps working.
func _alive(e) -> bool:
	if e == null:
		return false
	if typeof(e) == TYPE_DICTIONARY:
		return bool(e.get("alive", true))
	if not is_instance_valid(e):
		return false
	var v = e.get("alive")
	return true if v == null else bool(v)

func _enemy_pos(e) -> Vector2:
	if e == null:
		return Vector2.ZERO
	var p = e.get("pos")
	if typeof(p) == TYPE_VECTOR2:
		return p
	return Vector2.ZERO

## Where the enemy's sprite is this frame. The enemy manager draws units between two sim
## ticks, so the sprite trails `pos` by up to one tick. Everything the player sees (shots,
## beams, aim pointers, hit effects) uses this; range checks stay on `pos`.
func _enemy_draw_pos(e) -> Vector2:
	if e == null:
		return Vector2.ZERO
	var p = e.get("draw_pos")
	if typeof(p) == TYPE_VECTOR2:
		return p
	return _enemy_pos(e)

func _enemy_radius(e) -> float:
	if e == null:
		return 10.0
	var r = e.get("radius")
	if typeof(r) == TYPE_FLOAT or typeof(r) == TYPE_INT:
		return float(r)
	return 10.0

func _fx_node():
	var w = _scene()
	if w == null:
		return null
	return w.get("fx")

func _ring(pos: Vector2, col: Color, radius: float, life: float = 0.45) -> void:
	var fx = _fx_node()
	if fx != null and fx.has_method("ring"):
		fx.ring(pos, col, radius, life)

func _burst(pos: Vector2, col: Color, count: int = 6) -> void:
	var fx = _fx_node()
	if fx != null and fx.has_method("burst"):
		fx.burst(pos, col, count)

func _warn_no_glucose() -> void:
	if _warn_t > 0.0:
		return
	_warn_t = WARN_COOLDOWN
	sim.notify.emit(Loc.t("DEF_NO_GLUCOSE"), "warn")
