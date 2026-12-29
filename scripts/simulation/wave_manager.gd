extends Node2D
## Wave manager (owner: agent "enemies"). Timer, wave composition, victory, breach markers.
## Public API used by the HUD and tutorial:
##   var wave: int, var total_waves: int, var time_to_next: float
##   func call_next_wave() -> void
##   signal wave_started(n)
## Updates on sim.ticked so fixed-step fast-forward also advances the wave timer.

signal wave_started(n)

var sim
var wave := 0
var total_waves: int = 0
var time_to_next: float = 0.0

## Live spawn queues: {"enemy", "left", "interval", "timer", "breach", "hp_mult"}.
var _pending: Array = []
var _spawned_all := true
var _font: Font
var _pulse := 0.0
## Breach animation (view only, never saved): breach index -> real time of its last spawn.
var _breach_spit := {}
const SPIT_FX_GAP := 0.15   # at most one spawn puff per breach per this many seconds
const COUNTDOWN_LABEL_S := 5.0   # the per-wound countdown shows only in the last seconds
const BREACH_LILAC := Color(0.82, 0.54, 0.98)
const BREACH_VIOLET := Color(0.66, 0.38, 0.94)
var _tuning := {
	"manual_call_bonus": 0.1,
	"endless_hp_growth": 0.12,
	"endless_count_growth": 0.12,
	"endless_pool": 5,
	"default_delay": 75.0,
}


func setup(s) -> void:
	sim = s
	_font = UITheme.font(700)
	_load_tuning()
	total_waves = Defs.waves.size()
	if sim != null and not sim.level_waves().is_empty():
		total_waves = sim.level_waves().size()
	if sim != null:
		if sim.mode in ["sandbox", "tutorial"]:
			time_to_next = 0.0
		else:
			time_to_next = _delay_for(0)
		if not sim.ticked.is_connected(_on_tick):
			sim.ticked.connect(_on_tick)


func _load_tuning() -> void:
	var path := "res://data/waves.json"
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


# ------------------------------------------------------------------ public API

func call_next_wave() -> void:
	if sim == null or sim.grid == null or sim.ended:
		return
	if sim.mode == "campaign" and total_waves > 0 and wave >= total_waves:
		return
	# Calling early is rewarded: a tenth of the current biomass, straight into the bank.
	var bonus: float = sim.biomass * _t("manual_call_bonus", 0.1)
	if bonus > 0.0:
		sim.add_biomass(bonus)
	_start_next_wave()
	_checkpoint()


func to_save():
	var queued: Array = []
	for item in _pending:
		var g: Dictionary = item
		var wp: Vector2 = g.get("warn_pos", Vector2.ZERO)
		queued.append({
			"enemy": str(g.get("enemy", "spore_mite")),
			"left": int(g.get("left", 0)),
			"interval": float(g.get("interval", 1.0)),
			"timer": float(g.get("timer", 0.0)),
			"breach": int(g.get("breach", -1)),
			"hp_mult": float(g.get("hp_mult", 1.0)),
			"spawn": str(g.get("spawn", "breach")),
			"warn_t": float(g.get("warn_t", 0.0)),
			"warn_x": wp.x,
			"warn_y": wp.y,
		})
	return {
		"wave": wave,
		"time_to_next": time_to_next,
		"pending": queued,
		"spawned_all": _spawned_all,
	}


func from_save(d) -> void:
	_pending = []
	_spawned_all = true
	time_to_next = 0.0
	if typeof(d) != TYPE_DICTIONARY:
		wave = 0
		return
	var s: Dictionary = d
	wave = maxi(0, int(s.get("wave", 0)))
	time_to_next = maxf(0.0, float(s.get("time_to_next", 0.0)))
	if sim != null and sim.mode == "endless" and wave > total_waves:
		total_waves = wave
	var q = s.get("pending", [])
	if typeof(q) == TYPE_ARRAY:
		for item in q:
			if typeof(item) != TYPE_DICTIONARY:
				continue
			var rec: Dictionary = item
			_pending.append({
				"enemy": str(rec.get("enemy", "spore_mite")),
				"left": maxi(0, int(rec.get("left", 0))),
				"interval": maxf(0.2, float(rec.get("interval", 1.0))),
				"timer": float(rec.get("timer", 0.0)),
				"breach": int(rec.get("breach", -1)),
				"hp_mult": maxf(1.0, float(rec.get("hp_mult", 1.0))),
				"spawn": str(rec.get("spawn", "breach")),
				"warn_t": maxf(0.0, float(rec.get("warn_t", 0.0))),
				"warn_pos": Vector2(float(rec.get("warn_x", 0.0)), float(rec.get("warn_y", 0.0))),
			})
	_spawned_all = bool(s.get("spawned_all", _pending.is_empty())) and _pending.is_empty()


# ------------------------------------------------------------------ ticks

func _on_tick() -> void:
	if sim == null or sim.grid == null or sim.ended:
		return
	var dt: float = 1.0 / Sim.TICK_RATE
	var automatic: bool = not (sim.mode in ["sandbox", "tutorial"])
	if automatic:
		if total_waves <= 0 or (sim.mode == "campaign" and wave >= total_waves):
			automatic = false
	var first_tick := false
	if automatic:
		time_to_next -= dt
		if time_to_next <= 0.0:
			_start_next_wave()
			first_tick = true
	_update_pending(dt)
	_check_victory()
	# The first group can already have spawned in this tick. Saving
	# earlier would silently spend a second tick on that first spawn.
	if first_tick and not sim.ended:
		_checkpoint()


func _start_next_wave() -> void:
	wave += 1
	if sim.mode == "endless" and wave > total_waves:
		total_waves = wave
	time_to_next = _delay_for(wave)
	sim.genes += 1
	sim.stats["max_wave"] = maxi(int(sim.stats.get("max_wave", 0)), wave)
	var groups: Array = forecast(wave)
	# The HUD banner announces every wave; the explanatory toast is only for the very first one
	# (and only when it really comes through the rim wounds: inland sacs have their own warning).
	# the horn sounds before the toast, so the HUD does not add toast_warn on top of it
	Audio.play_sfx("wave_start")
	if wave == 1 and _has_breach_group(groups):
		sim.notify.emit(Loc.t("WAVE_START", [wave]), "warn")
	wave_started.emit(wave)
	_wave_start_fx()

	_pending.append_array(groups)
	_spawned_all = _pending.is_empty()


func _checkpoint() -> void:
	# Sandbox practice has a private slot. Lessons have their own clock.
	if OS.get_cmdline_user_args().is_empty() and sim.mode != "tutorial" and PracticeBoards.index(sim) == 0:
		if not RunFiles.write(sim, RunFiles.AUTO):
			sim.notify.emit(Loc.t("RUN_WAVE_FAILED"), "warn")


## One source for the HUD, the almanac and the actual spawn queue.
## Every call returns new dictionaries and never rolls an elite or a spawn position.
func forecast(n: int) -> Array:
	var result: Array = []
	if sim == null or n < 1 or (sim.mode == "campaign" and n > total_waves):
		return result
	var groups := _groups_for_wave(n)
	var mult: float = _hp_multiplier(n)
	for item in groups:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var g: Dictionary = item
		var count: int = maxi(0, int(round(float(g.get("count", 1)) * sim.diff("wave_count"))))
		if sim.mode == "endless":
			var growth: float = 1.0 + _t("endless_count_growth", 0.12)
			count = int(ceil(float(count) * pow(growth, float(_extra_cycle(n)))))
			count = mini(count, 40)
		if count <= 0:
			continue
		result.append({
			"enemy": str(g.get("enemy", "spore_mite")),
			"left": count,
			"interval": maxf(0.2, float(g.get("interval", 1.0))),
			"timer": 0.0,
			"breach": int(g.get("breach", -1)),
			"hp_mult": mult,
			"spawn": str(g.get("spawn", "breach")),
			"warn_t": 0.0,
			"warn_pos": Vector2.ZERO,
		})
	return result


func delay_before(n: int) -> float:
	if n <= 0 or sim == null or sim.mode in ["sandbox", "tutorial"]:
		return 0.0
	return _delay_for(n - 1)


func scheduled_count() -> int:
	var result := 0
	for entry: Dictionary in _pending:
		result += int(entry.left)
	return result


static func _has_breach_group(groups: Array) -> bool:
	for item in groups:
		if typeof(item) == TYPE_DICTIONARY and str((item as Dictionary).get("spawn", "breach")) != "inland":
			return true
	return false


## The world's FxLayer, or null (headless teardown, scene change).
func _fx():
	if not is_inside_tree():
		return null
	var w = get_parent()
	if w != null and "fx" in w and w.fx != null and is_instance_valid(w.fx):
		return w.fx
	return null


## A wave begins: every wound flares with a wide lilac ring. (The mutagen it pays floats up from
## the heart through the HUD, which watches sim.genes for every source: no second popup here.)
func _wave_start_fx() -> void:
	var fx = _fx()
	if fx == null or sim == null or sim.grid == null:
		return
	for c in sim.grid.breaches:
		var p: Vector2 = Grid.cell_center(c)
		fx.ring(p, Color(BREACH_LILAC, 0.75), 3.0 * Grid.CELL, 0.8, 3.5)
		fx.ring(p, Color(1.0, 1.0, 1.0, 0.4), 1.6 * Grid.CELL, 0.5, 2.0, 0.1)


## Spawn puff at a wound (throttled per breach) and remember the spit for the breach animation.
func _spit_fx(bi: int, pos: Vector2) -> void:
	var now: float = Time.get_ticks_msec() / 1000.0
	if bi >= 0:
		if now - float(_breach_spit.get(bi, -10.0)) < SPIT_FX_GAP:
			return
		_breach_spit[bi] = now
	var fx = _fx()
	if fx == null:
		return
	fx.ring(pos, Color(BREACH_LILAC, 0.7), 18.0, 0.35)
	fx.burst(pos, BREACH_VIOLET, 4)


## Campaign levels play their own list of authored waves (indices into Defs.waves).
func _level_index(n: int) -> int:
	var lw: Array = sim.level_waves() if sim != null else []
	if not lw.is_empty() and sim.mode == "sandbox" and n >= lw.size():
		n = n % lw.size()
	if lw.is_empty() or n < 0 or n >= lw.size():
		return -1
	return clampi(int(lw[n]), 0, Defs.waves.size() - 1)

func _groups_for_wave(n: int) -> Array:
	var authored: int = Defs.waves.size()
	if authored <= 0:
		return []
	var li := _level_index(n - 1)
	if li >= 0:
		var lrec = Defs.waves[li]
		return (lrec as Dictionary).get("groups", []) if typeof(lrec) == TYPE_DICTIONARY else []
	# Manual Petri waves keep using the final pool after the authored list.
	# They do not get the endless-mode stat multipliers.
	if sim != null and sim.mode in ["endless", "sandbox"] and n > authored:
		var pool: int = clampi(int(_t("endless_pool", 5.0)), 1, authored)
		var start: int = authored - pool
		var slot: int = (n - 1 - start) % pool
		var rec = Defs.waves[start + slot]
		if typeof(rec) != TYPE_DICTIONARY:
			return []
		var d: Dictionary = rec
		return d.get("groups", [])
	if n <= authored:
		var rec2 = Defs.waves[n - 1]
		if typeof(rec2) != TYPE_DICTIONARY:
			return []
		var d2: Dictionary = rec2
		return d2.get("groups", [])
	return []


func _delay_for(n: int) -> float:
	var authored: int = Defs.waves.size()
	if authored <= 0:
		return _t("default_delay", 75.0)
	var idx: int = n
	if sim != null and not sim.level_waves().is_empty():
		if n >= sim.level_waves().size():
			return 0.0
		var lrec = Defs.waves[_level_index(n)]
		var ld: float = float((lrec as Dictionary).get("delay", _t("default_delay", 75.0))) if typeof(lrec) == TYPE_DICTIONARY else _t("default_delay", 75.0)
		if n == 0:
			ld = maxf(ld, 130.0)   # always some quiet time to build before the first wave
		return maxf(1.0, ld * sim.diff("wave_delay"))
	if idx >= authored:
		if sim != null and sim.mode == "endless":
			var pool: int = clampi(int(_t("endless_pool", 5.0)), 1, authored)
			idx = authored - pool + ((n - authored) % pool)
		else:
			return 0.0
	idx = clampi(idx, 0, authored - 1)
	var rec = Defs.waves[idx]
	if typeof(rec) != TYPE_DICTIONARY:
		return _t("default_delay", 75.0)
	var d: Dictionary = rec
	return maxf(1.0, float(d.get("delay", _t("default_delay", 75.0))) * (sim.diff("wave_delay") if sim != null else 1.0))


## How many full extra loops of the last five waves we have completed.
func _extra_cycle(n: int) -> int:
	var authored: int = Defs.waves.size()
	var pool: int = clampi(int(_t("endless_pool", 5.0)), 1, maxi(1, authored))
	if n <= authored:
		return 0
	return maxi(1, int(floor(float(n - 1 - (authored - pool)) / float(pool))))


func _hp_multiplier(n: int) -> float:
	if sim == null or sim.mode != "endless":
		return 1.0
	var growth: float = 1.0 + _t("endless_hp_growth", 0.12)
	return pow(growth, float(_extra_cycle(n)))


func _update_pending(dt: float) -> void:
	if _pending.is_empty():
		_spawned_all = true
		return
	var any_left := false
	for item in _pending:
		var g: Dictionary = item
		var left: int = int(g.get("left", 0))
		if left <= 0:
			continue
		any_left = true
		var interval: float = maxf(0.2, float(g.get("interval", 1.0)))
		if str(g.get("spawn", "breach")) == "inland":
			var warn_t: float = float(g.get("warn_t", 0.0))
			if warn_t > 0.0:
				warn_t -= dt
				if warn_t <= 0.0:
					_spawn_inland(g)
					left -= 1
					g["warn_t"] = 0.0
					g["timer"] = interval
				else:
					g["warn_t"] = warn_t
			else:
				g["timer"] = float(g.get("timer", 0.0)) - dt
				if float(g["timer"]) <= 0.0 and left > 0:
					_begin_inland_warning(g)
			g["left"] = left
			continue
		g["timer"] = float(g.get("timer", 0.0)) - dt
		var guard := 0
		while float(g["timer"]) <= 0.0 and left > 0 and guard < 8:
			_spawn_one(g)
			left -= 1
			g["timer"] = float(g["timer"]) + interval
			guard += 1
		g["left"] = left
	_gc_pending()
	_spawned_all = not any_left


func _gc_pending() -> void:
	var keep: Array = []
	for item in _pending:
		var g: Dictionary = item
		if int(g.get("left", 0)) > 0:
			keep.append(item)
	_pending = keep


func _spawn_one(g: Dictionary) -> void:
	var em = _enemy_manager()
	if em == null or not em.has_method("spawn"):
		return
	var grid: Grid = sim.grid
	var c := Vector2i(-1, -1)
	var bi: int = -1
	if grid.breaches.size() > 0:
		bi = int(g.get("breach", -1))
		if bi < 0 or bi >= grid.breaches.size():
			bi = sim.rng.randi() % grid.breaches.size()
		c = grid.breaches[bi]
	else:
		c = Vector2i(sim.rng.randi() % maxi(1, grid.w), 0)
	var pos: Vector2 = Grid.cell_center(c) + Vector2(
		sim.rng.randf_range(-7.0, 7.0),
		sim.rng.randf_range(-7.0, 7.0)
	)
	var e = em.spawn(str(g.get("enemy", "spore_mite")), pos)
	if e == null:
		return
	_spit_fx(bi, Grid.cell_center(c))
	var mult: float = float(g.get("hp_mult", 1.0))
	if mult > 1.0:
		e.max_hp *= mult
		e.hp = e.max_hp


func _begin_inland_warning(g: Dictionary) -> void:
	var c: Vector2i = _pick_inland_cell()
	var pos: Vector2 = Grid.cell_center(c)
	g["warn_pos"] = pos
	g["warn_t"] = 5.0
	sim.notify.emit(Loc.t("SAC_SPROUTING"), "warn")


func _spawn_inland(g: Dictionary) -> void:
	var em = _enemy_manager()
	if em == null or not em.has_method("spawn"):
		return
	var pos: Vector2 = g.get("warn_pos", Vector2.ZERO)
	if pos == Vector2.ZERO:
		pos = Grid.cell_center(_pick_inland_cell())
	var e = em.spawn(str(g.get("enemy", "spore_mite")), pos)
	if e == null:
		return
	_spit_fx(-1, pos)
	var mult: float = float(g.get("hp_mult", 1.0))
	if mult > 1.0:
		e.max_hp *= mult
		e.hp = e.max_hp


func _pick_inland_cell() -> Vector2i:
	var grid: Grid = sim.grid
	var heart_center := Vector2i(grid.w / 2, grid.h / 2)
	if sim.heart != null:
		var h: Organ = sim.heart
		heart_center = h.cell + Vector2i(int(h.size.x / 2), int(h.size.y / 2))
	for _i in 200:
		var x: int = sim.rng.randi_range(1, maxi(1, grid.w - 2))
		var y: int = sim.rng.randi_range(1, maxi(1, grid.h - 2))
		var c := Vector2i(x, y)
		if not grid.is_walkable(c):
			continue
		var dc: float = Vector2(c - heart_center).length()
		if dc < 14.0 or dc > 24.0:
			continue
		var ok := true
		for o in sim.organs:
			if o == null:
				continue
			var oc: Vector2i = o.cell + Vector2i(int(o.size.x / 2), int(o.size.y / 2))
			if Vector2(c - oc).length() < 5.0:
				ok = false
				break
		if not ok:
			continue
		for b in grid.breaches:
			if Vector2(c - b).length() < 6.0:
				ok = false
				break
		if ok:
			return c
	if not grid.breaches.is_empty():
		var bi: int = sim.rng.randi() % grid.breaches.size()
		return grid.breaches[bi]
	return Vector2i(clampi(heart_center.x + 16, 1, grid.w - 2), clampi(heart_center.y, 1, grid.h - 2))


func _check_victory() -> void:
	if sim.mode != "campaign" or sim.ended or total_waves <= 0:
		return
	if wave < total_waves or not _spawned_all:
		return
	var em = _enemy_manager()
	var left: int = em.count() if em != null and em.has_method("count") else 0
	if left == 0:
		sim.end_game(true)


func _enemy_manager():
	if not is_inside_tree():
		return null
	var w = get_tree().current_scene
	if w == null:
		w = get_parent()
	return w.get("enemies") if w != null else null


# ------------------------------------------------------------------ drawing

func _process(delta: float) -> void:
	_pulse += delta
	queue_redraw()


func _draw() -> void:
	if sim == null or sim.grid == null or sim.ended:
		return
	var grid: Grid = sim.grid
	var reduced: bool = UIMotion.reduced()
	if not grid.breaches.is_empty():
		var count_down: bool = not (sim.mode in ["sandbox", "tutorial"]) and total_waves > 0 and (wave < total_waves or sim.mode == "endless") and time_to_next <= COUNTDOWN_LABEL_S
		var label := ""
		if count_down and _font != null:
			label = Loc.t("WAVE_COUNTDOWN", [maxi(0, int(ceil(time_to_next)))])
		# which wounds are spitting right now (a live spawn queue targets them)
		var all_active := false
		var active := {}
		for item in _pending:
			var g: Dictionary = item
			if int(g.get("left", 0)) <= 0 or str(g.get("spawn", "breach")) == "inland":
				continue
			var gb: int = int(g.get("breach", -1))
			if gb < 0 or gb >= grid.breaches.size():
				all_active = true
			else:
				active[gb] = true
		var now: float = Time.get_ticks_msec() / 1000.0
		for bi in grid.breaches.size():
			var c: Vector2i = grid.breaches[bi]
			var p: Vector2 = Grid.cell_center(c)
			var hot: bool = all_active or active.has(bi)
			var speed: float = 6.0 if hot else 2.6
			var pulse: float = 0.5 if reduced else 0.5 + 0.5 * sin(_pulse * speed + float(c.x + c.y) * 0.35)
			var grow: float = 1.4 if hot else 1.0
			# the wound contracts for a moment each time it spits something out
			var since: float = now - float(_breach_spit.get(bi, -10.0))
			if since < 0.12 and not reduced:
				grow *= 1.0 - 0.3 * (1.0 - since / 0.12)
			var wob: float = 0.5 if reduced else pulse
			var halo := Color(BREACH_VIOLET, (0.10 + 0.08 * pulse) * (1.3 if hot else 1.0))
			draw_circle(p, (15.0 + 6.0 * wob) * grow, halo)
			var size := Vector2.ONE * (39.0 * grow)
			draw_texture_rect(preload("res://assets/sprites/atlas/breach.png"), Rect2(p - size * 0.5, size), false,
				Color(Color.WHITE, 1.0 if hot else 0.87))
			var ring := Color(BREACH_LILAC, 0.32 + 0.25 * pulse)
			draw_arc(p, (12.0 + 3.0 * wob) * grow, 0.0, TAU, 28, ring, 2.0, true)
			if label != "":
				_draw_label(p + Vector2(0, -31), label, pulse)
	for item in _pending:
		var g: Dictionary = item
		var warn_t: float = float(g.get("warn_t", 0.0))
		if warn_t <= 0.0:
			continue
		var wp: Vector2 = g.get("warn_pos", Vector2.ZERO)
		var pulse: float = 0.5 if reduced else 0.5 + 0.5 * sin(_pulse * 5.0)
		var alpha: float = 0.18 + 0.18 * pulse
		var col := Color(0.62, 0.34, 0.95, alpha)
		draw_circle(wp, 18.0 + 8.0 * pulse, Color(0.55, 0.28, 0.90, 0.10 + 0.08 * pulse))
		draw_arc(wp, 16.0 + 5.0 * pulse, 0.0, TAU, 28, col, 2.5, true)
		draw_arc(wp, 8.0 + 2.0 * pulse, 0.0, TAU, 20, Color(0.78, 0.58, 1.0, 0.22 + 0.18 * pulse), 1.5, true)


## Countdown over a wound: centred, outlined so it reads on any tissue, gently brightening.
func _draw_label(p: Vector2, text: String, pulse: float) -> void:
	var fs := 14
	var w: float = _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var at := p - Vector2(w * 0.5, 0.0)
	draw_string_outline(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(0.12, 0.05, 0.16, 0.85))
	draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, UITheme.TEXT.lerp(Color(1.0, 0.86, 1.0), 0.3 * pulse))
