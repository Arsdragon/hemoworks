extends Node
## Audio manager (autoload "Audio").
## Owns the buses, the SFX voice pools, the per-sound settings table, the music and the sounds
## that follow from Sim / system signals.
##
## Public API (other scripts rely on it):
##   play_sfx(name, pos = null, pitch_mul = 1.0)  round-robin variant (name_1..name_n), the sound's
##       table settings (bus, random pitch spread, max voices, minimum interval, protected pool for
##       T4/T5, ducking for T5); positional when pos is a Vector2.
##   play_sfx_pitch(name, pitch, volume_db = 0.0)  exact pitch, no random spread; still routed by
##       the table (bus, voices, minimum interval).
##   ms_since_event() -> int  milliseconds since the last T3-or-louder sound started (toasts play
##       their sound only when this is above 250).
##   play_music(name), apply_volumes()
## Played here from signals, so call sites must NOT also play them: heartbeat (beat), infect,
## organ_level_up, fever_on / fever_off, antibiotic, heart_danger, wave_cleared, mould_burst,
## organ_lost, rupture, pathogen_kill, victory / defeat, boss_roar (boss_spawned) + all music.
## The files are tier-normalised (sfx handoff 2026-12-02): every per-sound volume is 0 dB.

const SFX_DIR := "res://assets/audio/"
const MUSIC_DIR := "res://assets/audio/"
const SFX_POOL_SIZE := 12
const PROT_POOL_SIZE := 4
const POS_POOL_SIZE := 12
const MAX_VARIANTS := 16
const CROSSFADE_SEC := 2.0
const BOSS_FADE_SEC := 0.5
const OVER_FADE_SEC := 0.6

## Settings for names missing from the table.
const DEF_BUS := "SFX"
const DEF_SPREAD := 0.03
const DEF_VOICES := 2
const DEF_GAP_MS := 40
const DEF_TIER := 2

## T5 ducking: Music bus and the T2-or-quieter battle sounds, for the sound's length + 300 ms.
const DUCK_MUSIC_DB := -5.0
const DUCK_BATTLE_DB := -3.0
const DUCK_TAIL_MS := 300
## Pause (tree paused or the evolution panel open): low-pass + a little quieter on the Music bus.
const PAUSE_LP_HZ := 900.0
const PAUSE_MUSIC_DB := -3.0
## Game-over beds under the result card.
const VICTORY_BED_DB := -6.0
const DEFEAT_BED_DB := -10.0
const DEFEAT_LP_HZ := 600.0

## Heartbeat: at most 3 per second of real time.
const HEARTBEAT_MIN_MS := 333
## heart_danger: below 35 % of max HP fires, above 50 % re-arms, at least 20 s apart.
const DANGER_BELOW := 0.35
const DANGER_REARM := 0.5
const DANGER_GAP_MS := 20000
## infect: at most once per second per organ (the table adds 500 ms globally).
const INFECT_PER_ORGAN_MS := 1000
## Antibiotic: the cast replaces the many tiny pathogen pings.
const ANTIBIOTIC_PK_BLOCK_MS := 300

## Threat music: tension on wave_started or >= 3 mobile enemies; leave after 8 s with none,
## at least 20 s in a state. Scanned four times a second.
const THREAT_SCAN_SEC := 0.25
const TENSION_ENTER_COUNT := 3
const CALM_EXIT_SEC := 8.0
const MIN_STATE_MS := 20000
## wave_cleared waits this long with no mobile enemy (and the wave fully spawned) before it plays.
const CLEAR_CONFIRM_SEC := 0.6
## boss_die (2 s) is the sound of a boss wave's end: wave_cleared stays quiet this long after it.
const BOSS_DIE_COVER_MS := 2500

var _buses_ready := false
var _table: Dictionary = {}
var _sfx_cache: Dictionary = {}
var _variant_cache: Dictionary = {}
var _last_variant: Dictionary = {}
var _music_cache: Dictionary = {}

var _sfx_pool: Array[AudioStreamPlayer] = []
var _prot_pool: Array[AudioStreamPlayer] = []
var _pos_pool: Array[AudioStreamPlayer2D] = []
var _all_voices: Array = []
var _last_play_ms: Dictionary = {}
var _last_event_ms := -1000000
var _duck_until_ms := -1000000
var _pk_block_until_ms := -1000000
var _pk_queued := false
var _pk_pos = null

var _music_a: AudioStreamPlayer
var _music_b: AudioStreamPlayer
var _music_active: AudioStreamPlayer
var _music_inactive: AudioStreamPlayer
var _music_current := ""
## Player level of the active track (the buses carry the settings): 0 dB, or a game-over bed.
var _music_target_db := 0.0
## player instance id -> {"from", "to", "t", "dur", "stop"}
var _fades: Dictionary = {}
## track name -> playback position, so a track resumes where it left off.
var _music_pos: Dictionary = {}
var _ambient_offset_done := false
var _music_bus_base_db := 0.0
var _music_bus_applied_db := 999.0
var _duck_cur_db := 0.0
var _pause_cur_db := 0.0
var _bed_lowpass := false
var _lp_state := -1.0

var _sim: Sim = null
var _world = null
var _em = null
var _waves = null
var _rng := RandomNumberGenerator.new()
## Pending timed actions: {"at": ms, "kind": "sfx"|"bed", "name": String, "victory": bool}
var _sched: Array = []

# heartbeat
var _beat_n := 0
# heart danger
var _danger_armed := true
var _danger_last_ms := -1000000
# fever
var _fever_was := false
# infect, organ id -> ms
var _infect_last: Dictionary = {}
# boss fallback watch (only when the enemy manager has no boss_spawned signal)
var _boss_seen: Dictionary = {}
var _boss_signal := false
# threat music state: "" (no sim) | "ambient" | "tension" | "boss" | "over"
var _mstate := ""
var _mstate_since_ms := 0
var _calm_sec := 0.0
var _scan_acc := 0.0
# wave_cleared bookkeeping
var _clear_pending := false
var _wave_live := false
var _saw_mobile := false
var _clear_t := 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_rng.randomize()
	_build_table()
	_ensure_buses()
	_build_sfx_pools()
	_build_music_players()
	if not Game.sim_started.is_connected(_on_sim_started):
		Game.sim_started.connect(_on_sim_started)
	apply_volumes()
	call_deferred("_warm_cache")
	# Menu / no-sim state.
	if Game.sim == null:
		play_music("music_menu")


func _process(delta: float) -> void:
	_check_sim_alive()
	_tick_sched()
	_tick_music_fade(delta)
	_tick_music_bus(delta)
	if _sim == null:
		return
	_tick_boss_watch()
	_tick_vitals()
	_tick_threat(delta)


# ---------------------------------------------------------------------------
# Per-sound table (sfx handoff section 5)

func _build_table() -> void:
	_table.clear()
	# UI bus
	_def(["hover"], "UI", 0.02, 1, 60, 0)
	_def(["click"], "UI", 0.01, 2, 40, 1)
	_def(["dna_tick"], "UI", 0.0, 2, 40, 1)
	_def(["countdown"], "UI", 0.0, 1, 120, 3)
	_def(["panel_open", "panel_close", "error", "toast_warn", "notify_good", "letter_send",
		"support_reply"], "UI", 0.0, 1, 120, 3)
	_def(["notify_bad"], "UI", 0.0, 1, 120, 4)
	_def(["star_1", "star_2", "star_3", "dna_total", "mutation", "achievement"], "UI", 0.0, 2, 0, 4, true)
	_def(["star_full", "genome_unlock"], "UI", 0.0, 2, 0, 5, true)
	# battle bed (positional when the caller gives a position)
	_def(["heartbeat"], "SFX", 0.02, 1, HEARTBEAT_MIN_MS, 2)
	_def(["shot"], "SFX", 0.05, 3, 45, 2)
	_def(["burst"], "SFX", 0.06, 3, 60, 2)
	_def(["macrophage_bite"], "SFX", 0.06, 2, 60, 2)
	_def(["nk_lance"], "SFX", 0.03, 1, 0, 3)
	_def(["enemy_hit"], "SFX", 0.06, 2, 90, 2)
	_def(["wall_hit"], "SFX", 0.06, 2, 120, 1)
	_def(["enemy_die"], "SFX", 0.06, 4, 50, 2)
	_def(["pathogen_kill"], "SFX", 0.0, 2, 100, 2)
	_def(["phage_inject"], "SFX", 0.04, 1, 300, 2)
	_def(["infect"], "SFX", 0.03, 1, 500, 2)
	# building
	_def(["place", "vessel_place", "membrane_place", "remove", "valve", "valve_open", "valve_close"],
		"SFX", 0.03, 2, 40, 3)
	_def(["organ_connected"], "SFX", 0.0, 1, 250, 3)
	_def(["organ_disconnected"], "SFX", 0.0, 1, 1000, 3)
	_def(["rupture"], "SFX", 0.04, 2, 150, 4)
	# protected events (a short minimum interval folds a double call into one sound)
	_def(["organ_level_up", "organ_lost", "mould_burst", "sac_pop", "heart_skip", "heart_danger",
		"condition_flare", "condition_flare_cough", "wave_cleared", "fever_on", "antibiotic"],
		"SFX", 0.0, 1, 250, 4, true)
	_def(["fever_off"], "SFX", 0.0, 1, 250, 3, true)
	# T5 milestones: protected, duck the music and the battle bed
	_def(["wave_start"], "SFX", 0.0, 1, 1500, 5, true)
	_def(["boss_roar"], "SFX", 0.0, 1, 2000, 5, true)
	_def(["boss_die"], "SFX", 0.0, 1, 1500, 5, true)
	_def(["victory", "defeat"], "SFX", 0.0, 1, 3000, 5, true)


func _def(names: Array, bus: String, spread: float, voices: int, gap_ms: int, tier: int, prot: bool = false) -> void:
	for n in names:
		_table[str(n)] = {"bus": bus, "spread": spread, "voices": voices, "gap": gap_ms, "tier": tier, "prot": prot}


func _cfg(sfx_name: String) -> Dictionary:
	if _table.has(sfx_name):
		var d: Dictionary = _table[sfx_name]
		return d
	return {"bus": DEF_BUS, "spread": DEF_SPREAD, "voices": DEF_VOICES, "gap": DEF_GAP_MS, "tier": DEF_TIER, "prot": false}


## Loads every table sound once, so the first shot of a battle does not hitch on a disk read.
func _warm_cache() -> void:
	for k in _table.keys():
		var n: String = str(k)
		_get_variants(n)
		_get_sfx_stream(n)


# ---------------------------------------------------------------------------
# Buses / volumes

func _ensure_buses() -> void:
	if _buses_ready:
		return
	_ensure_bus("Music")
	_ensure_bus("SFX")
	_ensure_bus("UI")
	_ensure_limiter_on_master()
	_ensure_music_lowpass()
	_buses_ready = true


func _ensure_bus(bus_name: String) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx != -1:
		return
	AudioServer.add_bus()
	var new_idx := AudioServer.bus_count - 1
	AudioServer.set_bus_name(new_idx, bus_name)
	AudioServer.set_bus_send(new_idx, "Master")


func _ensure_limiter_on_master() -> void:
	var master_idx := AudioServer.get_bus_index("Master")
	if master_idx == -1:
		return
	for i in range(AudioServer.get_bus_effect_count(master_idx)):
		var fx: AudioEffect = AudioServer.get_bus_effect(master_idx, i)
		if fx is AudioEffectHardLimiter:
			return
	var limiter := AudioEffectHardLimiter.new()
	AudioServer.add_bus_effect(master_idx, limiter)


## A low-pass on the Music bus, off by default: the pause menu and the defeat bed switch it on.
func _ensure_music_lowpass() -> void:
	var bi := AudioServer.get_bus_index("Music")
	if bi == -1:
		return
	if _music_lp_index(bi) != -1:
		return
	var lp := AudioEffectLowPassFilter.new()
	lp.cutoff_hz = PAUSE_LP_HZ
	AudioServer.add_bus_effect(bi, lp)
	var fi := _music_lp_index(bi)
	if fi != -1:
		AudioServer.set_bus_effect_enabled(bi, fi, false)


func _music_lp_index(bus_idx: int) -> int:
	for i in range(AudioServer.get_bus_effect_count(bus_idx)):
		var fx: AudioEffect = AudioServer.get_bus_effect(bus_idx, i)
		if fx is AudioEffectLowPassFilter:
			return i
	return -1


## The buses carry the volume settings; the music players only fade between -80 and 0 dB
## (this used to apply the music and master settings twice).
func apply_volumes() -> void:
	_ensure_buses()
	var vol_master: float = float(Game.settings.get("vol_master", 0.8))
	var vol_music: float = float(Game.settings.get("vol_music", 0.6))
	var vol_sfx: float = float(Game.settings.get("vol_sfx", 0.8))
	var vol_ui: float = float(Game.settings.get("vol_ui", 0.7))
	_set_bus_linear("Master", vol_master)
	_set_bus_linear("SFX", vol_sfx)
	_set_bus_linear("UI", vol_ui)
	_music_bus_base_db = _linear_to_db_safe(vol_music)
	_music_bus_applied_db = 999.0
	_apply_music_bus()


func _set_bus_linear(bus_name: String, linear: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx == -1:
		return
	AudioServer.set_bus_volume_db(idx, _linear_to_db_safe(linear))


func _linear_to_db_safe(linear: float) -> float:
	if linear <= 0.001:
		return -80.0
	return linear_to_db(linear)


## Music bus = the music setting + T5 ducking + the pause dip.
func _apply_music_bus() -> void:
	var idx := AudioServer.get_bus_index("Music")
	if idx == -1:
		return
	var db: float = _music_bus_base_db + _duck_cur_db + _pause_cur_db
	if _music_bus_base_db <= -79.0:
		db = -80.0
	db = maxf(db, -80.0)
	if absf(db - _music_bus_applied_db) < 0.01:
		return
	_music_bus_applied_db = db
	AudioServer.set_bus_volume_db(idx, db)


func _tick_music_bus(delta: float) -> void:
	var now: int = Time.get_ticks_msec()
	var duck_target: float = DUCK_MUSIC_DB if now < _duck_until_ms else 0.0
	_duck_cur_db = _approach_db(_duck_cur_db, duck_target, 40.0 * delta, 12.0 * delta)
	var pause_on: bool = _pause_wanted()
	var pause_target: float = PAUSE_MUSIC_DB if pause_on else 0.0
	_pause_cur_db = _approach_db(_pause_cur_db, pause_target, 20.0 * delta, 10.0 * delta)
	_apply_music_bus()
	var cutoff: float = 0.0
	if _bed_lowpass:
		cutoff = DEFEAT_LP_HZ
	if pause_on:
		cutoff = PAUSE_LP_HZ if cutoff <= 0.0 else minf(cutoff, PAUSE_LP_HZ)
	_set_music_lowpass(cutoff)


func _approach_db(cur: float, target: float, down_step: float, up_step: float) -> float:
	if cur > target:
		return maxf(target, cur - down_step)
	return minf(target, cur + up_step)


## cutoff <= 0 switches the Music low-pass off.
func _set_music_lowpass(cutoff: float) -> void:
	if absf(cutoff - _lp_state) < 0.5:
		return
	_lp_state = cutoff
	var bi := AudioServer.get_bus_index("Music")
	if bi == -1:
		return
	var fi := _music_lp_index(bi)
	if fi == -1:
		return
	if cutoff > 0.0:
		var fx: AudioEffect = AudioServer.get_bus_effect(bi, fi)
		if fx is AudioEffectLowPassFilter:
			var lp: AudioEffectLowPassFilter = fx
			lp.cutoff_hz = cutoff
	AudioServer.set_bus_effect_enabled(bi, fi, cutoff > 0.0)


## The tree is paused (pause menu) or the evolution panel holds the sim.
func _pause_wanted() -> bool:
	if not is_inside_tree():
		return false
	if get_tree().paused:
		return true
	if _sim == null or not is_instance_valid(_world):
		return false
	var ev = _world.get("evolution")
	if is_instance_valid(ev):
		var open = ev.get("is_open")
		if open is bool and open:
			return true
	return false


# ---------------------------------------------------------------------------
# SFX

func _build_sfx_pools() -> void:
	for i in range(SFX_POOL_SIZE):
		var p := AudioStreamPlayer.new()
		p.bus = "SFX"
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(p)
		_sfx_pool.append(p)
		_all_voices.append(p)
	for i in range(PROT_POOL_SIZE):
		var pp := AudioStreamPlayer.new()
		pp.bus = "SFX"
		pp.process_mode = Node.PROCESS_MODE_ALWAYS
		add_child(pp)
		_prot_pool.append(pp)
		_all_voices.append(pp)
	for i in range(POS_POOL_SIZE):
		var p2 := AudioStreamPlayer2D.new()
		p2.bus = "SFX"
		p2.process_mode = Node.PROCESS_MODE_ALWAYS
		p2.max_distance = 1800.0
		p2.attenuation = 1.4
		add_child(p2)
		_pos_pool.append(p2)
		_all_voices.append(p2)


func play_sfx(sfx_name: String, pos = null, pitch_mul: float = 1.0) -> void:
	_start(sfx_name, pos, pitch_mul, false, 0.0)


## A one-shot at an exact pitch (countdown, quantised DNA ticks, star chimes): no random spread,
## but the bus, voices and minimum interval still come from the table.
func play_sfx_pitch(sfx_name: String, pitch: float, volume_db: float = 0.0) -> void:
	_start(sfx_name, null, pitch, true, volume_db)


## Milliseconds since the last T3-or-louder sound started. Toasts stay silent below 250.
func ms_since_event() -> int:
	return Time.get_ticks_msec() - _last_event_ms


## Starts one voice. Returns false when the sound was throttled, missing or found no voice.
func _start(sfx_name: String, pos, pitch: float, exact: bool, vol_db: float) -> bool:
	_ensure_buses()
	if sfx_name == "":
		return false
	var cfg: Dictionary = _cfg(sfx_name)
	var now: int = Time.get_ticks_msec()
	var gap: int = int(cfg.get("gap", DEF_GAP_MS))
	var last: int = int(_last_play_ms.get(sfx_name, -1000000))
	if gap > 0 and now - last < gap:
		return false
	if sfx_name == "pathogen_kill" and now < _pk_block_until_ms:
		return false
	if sfx_name == "organ_disconnected" and now - int(_last_play_ms.get("rupture", -1000000)) < 300:
		return false
	var stream: AudioStream = _pick_stream(sfx_name)
	if stream == null:
		return false
	var tier: int = int(cfg.get("tier", DEF_TIER))
	var bus: String = str(cfg.get("bus", DEF_BUS))
	var prot: bool = bool(cfg.get("prot", false))
	_enforce_voice_cap(sfx_name, maxi(1, int(cfg.get("voices", DEF_VOICES))))
	var p: float = pitch
	if not exact:
		var spread: float = float(cfg.get("spread", DEF_SPREAD))
		if spread > 0.0:
			p *= _rng.randf_range(1.0 - spread, 1.0 + spread)
	p = clampf(p, 0.05, 8.0)
	var v: float = vol_db
	if bus == "SFX" and tier <= 2 and now < _duck_until_ms:
		v += DUCK_BATTLE_DB
	var voice: Node = null
	if pos is Vector2 and bus == "SFX" and not prot:
		var p2: AudioStreamPlayer2D = _pick_voice(_pos_pool, tier, true) as AudioStreamPlayer2D
		if p2 == null:
			return false
		var gp: Vector2 = pos
		p2.stop()
		p2.stream = stream
		p2.bus = bus
		p2.pitch_scale = p
		p2.volume_db = v
		p2.global_position = gp
		p2.play()
		voice = p2
	else:
		# A UI press answers the player's own input: it may cut a T0-T3 voice, never a milestone.
		var steal_tier: int = maxi(tier, 3) if bus == "UI" else tier
		var p1: AudioStreamPlayer = _alloc_flat(steal_tier, prot)
		if p1 == null:
			return false
		p1.stop()
		p1.stream = stream
		p1.bus = bus
		p1.pitch_scale = p
		p1.volume_db = v
		p1.play()
		voice = p1
	voice.set_meta("sfx", sfx_name)
	voice.set_meta("tier", tier)
	voice.set_meta("t0", now)
	_last_play_ms[sfx_name] = now
	if tier >= 3:
		_last_event_ms = now
	if tier >= 5:
		var len_s: float = stream.get_length() / p
		_duck_until_ms = maxi(_duck_until_ms, now + int(len_s * 1000.0) + DUCK_TAIL_MS)
	return true


## T4/T5 protected sounds: a free protected voice, then any free voice, then they may cut a
## quieter-tier voice. Everything else only uses the general pool, so it never cuts a milestone.
func _alloc_flat(tier: int, prot: bool) -> AudioStreamPlayer:
	if prot:
		var a: AudioStreamPlayer = _pick_voice(_prot_pool, tier, false) as AudioStreamPlayer
		if a != null:
			return a
		var b: AudioStreamPlayer = _pick_voice(_sfx_pool, tier, false) as AudioStreamPlayer
		if b != null:
			return b
		var c: AudioStreamPlayer = _pick_voice(_prot_pool, tier, true) as AudioStreamPlayer
		if c != null:
			return c
	return _pick_voice(_sfx_pool, tier, true) as AudioStreamPlayer


## A free voice, else (steal) the oldest voice of the lowest tier, but never a louder tier.
func _pick_voice(pool: Array, tier: int, steal: bool) -> Node:
	var victim: Node = null
	var vt := 99
	var vt0 := 0
	for pl in pool:
		if not pl.is_playing():
			return pl
		var t: int = int(pl.get_meta("tier", 0))
		var t0: int = int(pl.get_meta("t0", 0))
		if victim == null or t < vt or (t == vt and t0 < vt0):
			victim = pl
			vt = t
			vt0 = t0
	if steal and victim != null and vt <= tier:
		return victim
	return null


## At the cap, the oldest voice of the same sound stops (a retrigger).
func _enforce_voice_cap(sfx_name: String, cap: int) -> void:
	var count := 0
	var oldest: Node = null
	var oldest_t0 := 0
	for pl in _all_voices:
		if not pl.is_playing():
			continue
		if str(pl.get_meta("sfx", "")) != sfx_name:
			continue
		count += 1
		var t0: int = int(pl.get_meta("t0", 0))
		if oldest == null or t0 < oldest_t0:
			oldest = pl
			oldest_t0 = t0
	if count >= cap and oldest != null:
		oldest.call("stop")


## Round-robin: with name.wav and name_1.wav present, a random name_k, never the same file twice
## in a row. star_1..3 have no star.wav, so they are never treated as variants.
func _pick_stream(sfx_name: String) -> AudioStream:
	var vars: Array = _get_variants(sfx_name)
	if vars.is_empty():
		return _get_sfx_stream(sfx_name)
	var n: int = vars.size()
	var i := 0
	if n > 1:
		var last: int = int(_last_variant.get(sfx_name, -1))
		if last < 0 or last >= n:
			i = _rng.randi_range(0, n - 1)
		else:
			i = _rng.randi_range(0, n - 2)
			if i >= last:
				i += 1
	_last_variant[sfx_name] = i
	var s: AudioStream = vars[i] as AudioStream
	return s


func _get_variants(sfx_name: String) -> Array:
	if _variant_cache.has(sfx_name):
		var cached: Array = _variant_cache[sfx_name]
		return cached
	var out: Array = []
	if ResourceLoader.exists(SFX_DIR + sfx_name + ".wav") and ResourceLoader.exists(SFX_DIR + sfx_name + "_1.wav"):
		for i in range(1, MAX_VARIANTS + 1):
			var path: String = SFX_DIR + sfx_name + "_" + str(i) + ".wav"
			if not ResourceLoader.exists(path):
				break
			var res = load(path)
			if res is AudioStream:
				out.append(res)
	_variant_cache[sfx_name] = out
	return out


func _get_sfx_stream(sfx_name: String) -> AudioStream:
	if _sfx_cache.has(sfx_name):
		var cached = _sfx_cache[sfx_name]
		if cached is AudioStream:
			return cached
		return null
	var path := SFX_DIR + sfx_name + ".wav"
	if not ResourceLoader.exists(path):
		_sfx_cache[sfx_name] = null
		return null
	var res = load(path)
	if res is AudioStream:
		_sfx_cache[sfx_name] = res
		return res
	_sfx_cache[sfx_name] = null
	return null


# ---------------------------------------------------------------------------
# Timed actions (real time, run while paused too)

func _schedule(at_ms: int, kind: String, sfx_name: String = "", victory: bool = false) -> void:
	_sched.append({"at": at_ms, "kind": kind, "name": sfx_name, "victory": victory})


func _tick_sched() -> void:
	if _sched.is_empty():
		return
	var now: int = Time.get_ticks_msec()
	var due: Array = []
	var keep: Array = []
	for item in _sched:
		var d: Dictionary = item
		if int(d.get("at", 0)) <= now:
			due.append(d)
		else:
			keep.append(d)
	_sched = keep
	for item in due:
		var d: Dictionary = item
		var kind: String = str(d.get("kind", ""))
		if kind == "sfx":
			play_sfx(str(d.get("name", "")))
		elif kind == "bed":
			_start_game_over_bed(bool(d.get("victory", false)))


# ---------------------------------------------------------------------------
# Music

func _build_music_players() -> void:
	_music_a = AudioStreamPlayer.new()
	_music_b = AudioStreamPlayer.new()
	for p in [_music_a, _music_b]:
		p.bus = "Music"
		p.process_mode = Node.PROCESS_MODE_ALWAYS
		p.volume_db = -80.0
		add_child(p)
	_music_active = _music_a
	_music_inactive = _music_b


## Public: menus and other scripts. Clears any game-over bed and crossfades to the track at 0 dB.
func play_music(music_name: String) -> void:
	_clear_game_over_bed()
	_switch_music(music_name, CROSSFADE_SEC, 0.0)


func _switch_music(music_name: String, fade_sec: float, target_db: float) -> void:
	_ensure_buses()
	if music_name == "" or _music_active == null or _music_inactive == null:
		return
	if music_name == _music_current and _music_active.playing:
		# Same track: only move its level (e.g. a game-over bed).
		_music_target_db = target_db
		_fade_player(_music_active, _music_active.volume_db, target_db, fade_sec, false)
		return
	var stream: AudioStream = _get_music_stream(music_name)
	if stream == null:
		return
	# A track still fading out on the spare player stops now (its position is kept).
	if _music_inactive.playing:
		_stop_music_player(_music_inactive)
	var old: AudioStreamPlayer = _music_active
	_music_active = _music_inactive
	_music_inactive = old
	_music_current = music_name
	_music_target_db = target_db
	_music_active.stream = stream
	_music_active.set_meta("track", music_name)
	_music_active.volume_db = -80.0
	_music_active.play(_resume_pos(music_name, stream))
	_fade_player(_music_active, -80.0, target_db, fade_sec, false)
	if _music_inactive.playing:
		_fade_player(_music_inactive, _music_inactive.volume_db, -80.0, fade_sec, true)


## Fades the current track out and stops it (its position is kept for a later resume).
func _fade_out_music(fade_sec: float) -> void:
	_music_current = ""
	for p in [_music_active, _music_inactive]:
		var mp: AudioStreamPlayer = p
		if mp != null and mp.playing:
			_fade_player(mp, mp.volume_db, -80.0, fade_sec, true)


func _fade_player(p: AudioStreamPlayer, from_db: float, to_db: float, dur: float, stop_at_end: bool) -> void:
	if p == null:
		return
	if dur <= 0.0:
		p.volume_db = to_db
		_fades.erase(p.get_instance_id())
		if stop_at_end:
			_stop_music_player(p)
		return
	_fades[p.get_instance_id()] = {"from": from_db, "to": to_db, "t": 0.0, "dur": dur, "stop": stop_at_end}


func _tick_music_fade(delta: float) -> void:
	if _fades.is_empty():
		return
	for p in [_music_a, _music_b]:
		var mp: AudioStreamPlayer = p
		if mp == null:
			continue
		var id: int = mp.get_instance_id()
		if not _fades.has(id):
			continue
		var f: Dictionary = _fades[id]
		var t_now: float = float(f.get("t", 0.0)) + delta
		f["t"] = t_now
		var dur: float = maxf(float(f.get("dur", 1.0)), 0.001)
		var t: float = clampf(t_now / dur, 0.0, 1.0)
		var s: float = t * t * (3.0 - 2.0 * t)
		mp.volume_db = lerpf(float(f.get("from", -80.0)), float(f.get("to", 0.0)), s)
		if t >= 1.0:
			_fades.erase(id)
			if bool(f.get("stop", false)):
				_stop_music_player(mp)


func _stop_music_player(p: AudioStreamPlayer) -> void:
	if p == null:
		return
	if p.playing:
		var track: String = str(p.get_meta("track", ""))
		if track != "":
			_music_pos[track] = p.get_playback_position()
	p.stop()
	p.volume_db = -80.0
	_fades.erase(p.get_instance_id())


## Where a track starts: the menu theme from its top, the others where they stopped; the very
## first ambient bed of the session at a random point.
func _resume_pos(music_name: String, stream: AudioStream) -> float:
	if music_name == "music_menu":
		return 0.0
	var length: float = stream.get_length()
	if _music_pos.has(music_name):
		var p: float = float(_music_pos[music_name])
		if length > 1.0:
			p = fmod(p, length)
		return maxf(0.0, p)
	if music_name == "music_ambient" and not _ambient_offset_done and length > 10.0:
		_ambient_offset_done = true
		return _rng.randf_range(0.0, length * 0.8)
	return 0.0


func _get_music_stream(music_name: String) -> AudioStream:
	if _music_cache.has(music_name):
		var cached = _music_cache[music_name]
		if cached is AudioStream:
			return cached
		return null
	# licensed OGG tracks (see CREDITS.md) win over the procedural WAV fallbacks
	var path := MUSIC_DIR + music_name + ".ogg"
	if not ResourceLoader.exists(path):
		path = MUSIC_DIR + music_name + ".wav"
	if not ResourceLoader.exists(path):
		if music_name == "music_menu":
			return _get_music_stream("music_ambient")
		_music_cache[music_name] = null
		return null
	var res = load(path)
	if res is AudioStreamOggVorbis:
		var ogg: AudioStreamOggVorbis = res
		ogg.loop = true
		_music_cache[music_name] = ogg
		return ogg
	if res is AudioStreamWAV:
		var wav: AudioStreamWAV = res
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = int(wav.data.size() / _wav_frame_bytes(wav))
		_music_cache[music_name] = wav
		return wav
	if res is AudioStream:
		_music_cache[music_name] = res
		return res
	_music_cache[music_name] = null
	return null


func _wav_frame_bytes(wav: AudioStreamWAV) -> int:
	var channels := 2 if wav.stereo else 1
	var bytes_per_sample := 1
	match wav.format:
		AudioStreamWAV.FORMAT_8_BITS:
			bytes_per_sample = 1
		AudioStreamWAV.FORMAT_16_BITS:
			bytes_per_sample = 2
		_:
			# IMA ADPCM / others: fall back to 1 to avoid div by zero.
			bytes_per_sample = 2
	return maxi(1, channels * bytes_per_sample)


func _start_game_over_bed(victory: bool) -> void:
	if _mstate != "over":
		return
	if victory:
		_bed_lowpass = false
		_switch_music("music_ambient", CROSSFADE_SEC, VICTORY_BED_DB)
	else:
		_bed_lowpass = true
		_switch_music("music_ambient", CROSSFADE_SEC, DEFEAT_BED_DB)


func _clear_game_over_bed() -> void:
	_bed_lowpass = false
	var keep: Array = []
	for item in _sched:
		var d: Dictionary = item
		if str(d.get("kind", "")) != "bed":
			keep.append(d)
	_sched = keep


# ---------------------------------------------------------------------------
# Sim wiring

func _on_sim_started(sim) -> void:
	_detach_sim()
	if sim == null or not is_instance_valid(sim) or not (sim is Sim):
		return
	_sim = sim
	_world = _sim.get_parent()
	_em = null
	_waves = null
	if is_instance_valid(_world):
		var em = _world.get("enemies")
		if is_instance_valid(em):
			_em = em
		var wv = _world.get("waves")
		if is_instance_valid(wv):
			_waves = wv
	_link(_sim, "beat", _on_sim_beat)
	_link(_sim, "vessel_ruptured", _on_vessel_ruptured)
	_link(_sim, "pathogen_killed", _on_pathogen_killed)
	_link(_sim, "organ_removed", _on_organ_removed)
	_link(_sim, "organ_infected", _on_organ_infected)
	_link(_sim, "organ_upgraded", _on_organ_upgraded)
	_link(_sim, "ability_used", _on_ability_used)
	_link(_sim, "organ_burst", _on_organ_burst)
	_link(_sim, "game_over", _on_game_over)
	_boss_signal = false
	if _em != null and _em.has_signal("boss_spawned"):
		_link(_em, "boss_spawned", _on_boss_spawned)
		_boss_signal = true
	if _waves != null:
		_link(_waves, "wave_started", _on_wave_started)
	# fresh per-run state
	_boss_seen.clear()
	_infect_last.clear()
	_beat_n = 0
	_danger_armed = true
	_danger_last_ms = -1000000
	_fever_was = _sim.ability_active("fever") if _sim.has_method("ability_active") else false
	_clear_pending = false
	_wave_live = false
	_saw_mobile = false
	_clear_t = 0.0
	_scan_acc = 0.0
	_calm_sec = 0.0
	_clear_game_over_bed()
	_mstate = "ambient"
	_mstate_since_ms = Time.get_ticks_msec()
	if _sim.ended:
		_mstate = "over"
	_switch_music("music_ambient", CROSSFADE_SEC, 0.0)


func _detach_sim() -> void:
	if _sim != null and is_instance_valid(_sim):
		_unlink(_sim, "beat", _on_sim_beat)
		_unlink(_sim, "vessel_ruptured", _on_vessel_ruptured)
		_unlink(_sim, "pathogen_killed", _on_pathogen_killed)
		_unlink(_sim, "organ_removed", _on_organ_removed)
		_unlink(_sim, "organ_infected", _on_organ_infected)
		_unlink(_sim, "organ_upgraded", _on_organ_upgraded)
		_unlink(_sim, "ability_used", _on_ability_used)
		_unlink(_sim, "organ_burst", _on_organ_burst)
		_unlink(_sim, "game_over", _on_game_over)
	if is_instance_valid(_em):
		_unlink(_em, "boss_spawned", _on_boss_spawned)
	if is_instance_valid(_waves):
		_unlink(_waves, "wave_started", _on_wave_started)
	_sim = null
	_world = null
	_em = null
	_waves = null
	_boss_signal = false
	_mstate = ""
	_pk_queued = false
	_infect_last.clear()
	_boss_seen.clear()
	_clear_game_over_bed()


## Game.go_to_menu() clears Game.sim and frees the world: drop the sim and go back to the menu
## theme (main_menu.gd asks for it too; the second call is a no-op). No sim = no threat music.
func _check_sim_alive() -> void:
	if _sim == null:
		return
	if not is_instance_valid(_sim) or Game.sim != _sim:
		var to_menu: bool = Game.sim == null
		_detach_sim()
		if to_menu:
			play_music("music_menu")


func _link(obj, sig: String, cb: Callable) -> void:
	if not is_instance_valid(obj):
		return
	if not obj.has_signal(sig):
		return
	if not obj.is_connected(sig, cb):
		obj.connect(sig, cb)


func _unlink(obj, sig: String, cb: Callable) -> void:
	if not is_instance_valid(obj):
		return
	if obj.has_signal(sig) and obj.is_connected(sig, cb):
		obj.disconnect(sig, cb)


func _sim_ok() -> bool:
	return _sim != null and is_instance_valid(_sim) and not _sim.ended


func _on_sim_beat() -> void:
	if not _sim_ok():
		return
	# At x2 / x3 only every 2nd / 3rd beat sounds, so the heard rate stays the heart's real BPM.
	_beat_n += 1
	var spd: int = maxi(1, int(round(float(_sim.speed))))
	if spd >= 2 and _beat_n % spd != 0:
		return
	# Heartbeat volume scales with BPM and starvation.
	var bpm: float = float(_sim.heart_bpm)
	var bpm_t: float = clampf((bpm - 50.0) / 90.0, 0.0, 1.0)
	var vol: float = lerpf(0.25, 0.8, bpm_t)
	if _sim.starving:
		vol = minf(1.0, vol + 0.2)
	_play_heartbeat(vol)


func _play_heartbeat(volume_linear: float) -> void:
	# The table caps it at 3 per second of real time (HEARTBEAT_MIN_MS).
	_start("heartbeat", null, 1.0, false, _linear_to_db_safe(clampf(volume_linear, 0.0, 1.0)))


func _on_vessel_ruptured(cell) -> void:
	if not _sim_ok():
		return
	if cell is Vector2i:
		var c: Vector2i = cell
		play_sfx("rupture", Grid.cell_center(c))
	else:
		play_sfx("rupture")


## The Antibiotic cast emits pathogen_killed for every pathogen BEFORE ability_used, so the ping is
## deferred to the end of the frame; the cast then blocks it.
func _on_pathogen_killed(pos) -> void:
	if not _sim_ok():
		return
	if Time.get_ticks_msec() < _pk_block_until_ms or _pk_queued:
		return
	_pk_queued = true
	_pk_pos = pos
	call_deferred("_flush_pathogen_kill")


func _flush_pathogen_kill() -> void:
	if not _pk_queued:
		return
	_pk_queued = false
	if not _sim_ok():
		return
	if Time.get_ticks_msec() < _pk_block_until_ms:
		return
	play_sfx("pathogen_kill", _pk_pos)


func _on_organ_removed(o, destroyed: bool) -> void:
	# organ ids never come back: drop the organ's infect throttle so the map stays small
	if o != null and is_instance_valid(o) and "id" in o:
		_infect_last.erase(int(o.id))
	if not destroyed or not _sim_ok():
		return
	if o != null and is_instance_valid(o) and o.has_method("is_heart") and o.is_heart():
		return
	play_sfx("organ_lost")


func _on_organ_infected(o) -> void:
	if not _sim_ok():
		return
	var now: int = Time.get_ticks_msec()
	var oid: int = -1
	var pos = null
	if o != null and is_instance_valid(o):
		if "id" in o:
			oid = int(o.id)
		if o.has_method("center"):
			var c: Vector2 = o.center()
			pos = c
	if oid >= 0 and now - int(_infect_last.get(oid, -1000000)) < INFECT_PER_ORGAN_MS:
		return
	if _start("infect", pos, 1.0, false, 0.0) and oid >= 0:
		_infect_last[oid] = now


func _on_organ_upgraded(o) -> void:
	if not _sim_ok():
		return
	play_sfx("organ_level_up")
	if o != null and is_instance_valid(o) and "level" in o and int(o.level) >= 3:
		_schedule(Time.get_ticks_msec() + 150, "sfx", "star_1")


func _on_ability_used(id) -> void:
	if not _sim_ok():
		return
	var aid: String = str(id)
	if aid == "fever":
		play_sfx("fever_on")
		_fever_was = true
	elif aid == "antibiotic":
		_pk_block_until_ms = Time.get_ticks_msec() + ANTIBIOTIC_PK_BLOCK_MS
		_pk_queued = false
		play_sfx("antibiotic")


func _on_organ_burst(_o) -> void:
	if not _sim_ok():
		return
	play_sfx("mould_burst")


## Game over: the music fades out in 0.6 s under the victory / defeat sting, then the ambient bed
## comes back quietly under the result card (low-passed after a defeat).
func _on_game_over(victory: bool) -> void:
	_mstate = "over"
	_clear_pending = false
	_wave_live = false
	_clear_game_over_bed()
	var sting: String = "victory" if victory else "defeat"
	play_sfx(sting)
	_fade_out_music(OVER_FADE_SEC)
	var sting_ms := 3000
	var s: AudioStream = _get_sfx_stream(sting)
	if s != null and s.get_length() > 0.5:
		sting_ms = int(s.get_length() * 1000.0)
	_schedule(Time.get_ticks_msec() + sting_ms, "bed", "", victory)


func _on_boss_spawned(e) -> void:
	if not _sim_ok():
		return
	if e != null and e is Object:
		_boss_seen[int(e.get_instance_id())] = true
	_enter_boss()


func _on_wave_started(_n) -> void:
	if not _sim_ok():
		return
	_clear_pending = true
	_wave_live = true
	_saw_mobile = false
	_clear_t = 0.0
	if _mstate == "ambient":
		_enter_music_state("tension")
	elif _mstate == "tension":
		_calm_sec = 0.0


func _enter_boss() -> void:
	play_sfx("boss_roar")
	if _mstate != "boss":
		_enter_music_state("boss")


func _enter_music_state(state: String) -> void:
	_mstate = state
	_mstate_since_ms = Time.get_ticks_msec()
	_calm_sec = 0.0
	match state:
		"ambient":
			_switch_music("music_ambient", CROSSFADE_SEC, 0.0)
		"tension":
			_clear_pending = true
			_switch_music("music_tension", CROSSFADE_SEC, 0.0)
		"boss":
			_switch_music("music_boss", BOSS_FADE_SEC, 0.0)


func _fire_wave_cleared() -> void:
	_clear_pending = false
	_wave_live = false
	_saw_mobile = false
	_clear_t = 0.0
	# the Spore Mother's shatter already marks the end of a boss wave: no second stinger on its tail
	if Time.get_ticks_msec() - int(_last_play_ms.get("boss_die", -1000000)) < BOSS_DIE_COVER_MS:
		return
	if _sim_ok():
		play_sfx("wave_cleared")


## Heart danger and the end of Fever, polled every frame.
func _tick_vitals() -> void:
	if not _sim_ok():
		return
	var now: int = Time.get_ticks_msec()
	var h: Organ = _sim.heart
	if h != null:
		var ratio: float = float(h.hp) / maxf(float(h.max_hp), 1.0)
		if ratio > DANGER_REARM:
			_danger_armed = true
		elif ratio < DANGER_BELOW and _danger_armed and now - _danger_last_ms >= DANGER_GAP_MS:
			_danger_armed = false
			_danger_last_ms = now
			play_sfx("heart_danger")
	var fever: bool = _sim.ability_active("fever")
	if _fever_was and not fever:
		play_sfx("fever_off")
	_fever_was = fever


## Threat music with hysteresis and wave_cleared. Ignored once the game is over.
func _tick_threat(delta: float) -> void:
	if not _sim_ok() or _mstate == "over" or _mstate == "":
		return
	_scan_acc += delta
	if _scan_acc < THREAT_SCAN_SEC:
		return
	var dt: float = _scan_acc
	_scan_acc = 0.0
	var scan: Dictionary = _scan_enemies()
	var mobile: int = int(scan.get("mobile", 0))
	var boss: bool = bool(scan.get("boss", false))
	# wave_cleared: the wave's last mobile hostile is gone and nothing is left to spawn.
	if _clear_pending and _wave_live:
		if mobile > 0:
			_saw_mobile = true
			_clear_t = 0.0
		elif _saw_mobile and not boss and _waves_spawned_all():
			_clear_t += dt
			if _clear_t >= CLEAR_CONFIRM_SEC:
				_fire_wave_cleared()
		else:
			_clear_t = 0.0
	var since: int = Time.get_ticks_msec() - _mstate_since_ms
	match _mstate:
		"boss":
			if not boss:
				_enter_music_state("tension" if mobile >= TENSION_ENTER_COUNT else "ambient")
		"tension":
			if boss:
				_enter_music_state("boss")
			else:
				if mobile == 0:
					_calm_sec += dt
				else:
					_calm_sec = 0.0
				if _calm_sec >= CALM_EXIT_SEC and since >= MIN_STATE_MS:
					if _clear_pending and _saw_mobile:
						_fire_wave_cleared()
					_clear_pending = false
					_wave_live = false
					_enter_music_state("ambient")
		_:
			if boss:
				_enter_music_state("boss")
			elif mobile >= TENSION_ENTER_COUNT and since >= MIN_STATE_MS:
				_saw_mobile = true
				_enter_music_state("tension")


## mobile = alive enemies that walk (not sacs, tumors or the boss); boss = a Spore Mother is alive.
func _scan_enemies() -> Dictionary:
	var state: Dictionary = {"mobile": 0, "boss": false}
	if not is_instance_valid(_em) or not ("enemies" in _em):
		return state
	var list: Array = _em.enemies
	var mobile := 0
	var boss := false
	for e in list:
		if e == null or not e.alive:
			continue
		var beh: String = str(e.behaviour) if "behaviour" in e else ""
		if beh == "boss" or str(e.def_id) == "spore_mother":
			boss = true
			continue
		if beh == "sac":
			continue
		mobile += 1
	state["mobile"] = mobile
	state["boss"] = boss
	return state


func _waves_spawned_all() -> bool:
	if not is_instance_valid(_waves):
		return true
	var v = _waves.get("_spawned_all")
	if v is bool:
		return v
	return true


## Fallback for an enemy manager without boss_spawned: one roar per mother, checked per frame.
func _tick_boss_watch() -> void:
	if _boss_signal or not _sim_ok():
		return
	if not is_instance_valid(_em) or not ("enemies" in _em):
		return
	var list: Array = _em.enemies
	var current: Dictionary = {}
	var roared := false
	for e in list:
		if e == null or not e.alive:
			continue
		if str(e.def_id) != "spore_mother":
			continue
		var id: int = int(e.get_instance_id())
		current[id] = true
		if not _boss_seen.has(id):
			_boss_seen[id] = true
			roared = true
	# Forget departed bosses so a later wave's mother gets her own entrance.
	for id in _boss_seen.keys():
		if not current.has(id):
			_boss_seen.erase(id)
	if roared:
		_enter_boss()


func _exit_tree() -> void:
	_detach_sim()
