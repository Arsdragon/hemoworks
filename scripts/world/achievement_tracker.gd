extends Node
## Achievement tracker (owner: agent "achievements").
## Watches the simulation for the local achievements. Debug/bot runs (any user args)
## still track in memory but never touch user://achievements.json.
## Unlocks show a soft toast on a CanvasLayer above the evolution button.

const DATA_PATH := "res://data/achievements.json"
const SAVE_PATH := "user://achievements.json"
const CHECK_INTERVAL_MS := 500   # at most two full checks per real second

## The toast medal: the same illustration as the trophy case. `pop` scales
## it for the landing; `burst_age` >= 0 draws the sparkle burst around it.
class AchGlyph extends Control:
	var award_id := ""
	var icon: String = "star"
	var pop := 1.0
	var alpha := 1.0
	var burst_age := -1.0
	var _parts: Array = StarArt.make_burst(10)

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS

	func _draw() -> void:
		var c: Vector2 = size * 0.5
		var r: float = minf(size.x, size.y) * 0.44
		if r <= 0.0 or alpha <= 0.0:
			return
		ArkArt.draw_medal(self, award_id, c, r * pop * 1.15, icon, alpha)
		if burst_age >= 0.0:
			StarArt.draw_burst(self, c, r, _parts, burst_age, 0.8, 2.1)


## One bright band crossing the toast once (clipped to the chamfered screen).
class Shine extends Control:
	var k := -1.0          # 0..1 across the toast; outside = nothing
	var cut := 8.0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if k < 0.0 or k > 1.0 or size.x < 4.0:
			return
		var c: float = minf(cut, minf(size.x, size.y) * 0.3)
		var x0 := 0.0
		var y0 := 0.0
		var x1: float = size.x
		var y1: float = size.y
		var screen := PackedVector2Array([
			Vector2(x0 + c, y0), Vector2(x1 - c, y0), Vector2(x1, y0 + c), Vector2(x1, y1 - c),
			Vector2(x1 - c, y1), Vector2(x0 + c, y1), Vector2(x0, y1 - c), Vector2(x0, y0 + c)])
		var x: float = lerpf(-60.0, size.x + 60.0, k)
		var band := PackedVector2Array([
			Vector2(x - 18.0 + 14.0, -2.0), Vector2(x + 18.0 + 14.0, -2.0),
			Vector2(x + 18.0 - 14.0, size.y + 2.0), Vector2(x - 18.0 - 14.0, size.y + 2.0)])
		for poly in Geometry2D.intersect_polygons(screen, band):
			draw_colored_polygon(poly, Color(1.0, 1.0, 1.0, 0.16))


var sim

var _defs := {}                       # id -> definition dictionary
var _order: Array[String] = []
var _unlocked := {}                   # id -> unix time
var _counters := {"pathogens_caught": 0}
var _debug := false
var _last_check_ms := 0
var _caught_baseline := 0
var _last_tutorial_done := false
var _mother_seen := {}                # enemy object -> true (spore mothers alive last tick)

var _toast_layer: CanvasLayer
var _toast_holder: Control            # slides and fades; holds the card and its shine
var _toast: PanelContainer
var _toast_icon: AchGlyph
var _toast_shine: Shine
var _toast_caption: Label
var _toast_label: Label
var _toast_t := 0.0
var _toast_state := 0                 # 0 idle, 1 shown (in, hold), 3 leaving
var _toast_queue: Array = []
var _toast_id := ""
var _toast_sfx := 0                   # which of the toast sounds already played

## Achievements unlocked in this run, oldest first. The result card shows them as medals (the
## unlocks booked at game over get no corner toast: the player is looking at the card).
var session_unlocked: Array[String] = []

const TOAST_W := 360.0
const TOAST_H := 70.0
const TOAST_TOP := 214.0              # under the vitals strip, the wave banner and the countdown chip
const TOAST_HOLD := 3.6


func setup(s) -> void:
	sim = s
	# A prebuilt practice board must not grant construction medals or write
	# counters. _exit_tree also respects the no-save flag.
	if PracticeBoards.index(sim) != 0:
		_debug = true
		set_process(false)
		return
	# keeps running under the pause menu, only to hide the toast there (the checks run on sim ticks)
	process_mode = Node.PROCESS_MODE_ALWAYS
	_debug = not OS.get_cmdline_user_args().is_empty()
	_load_defs()
	_load_save()
	_last_tutorial_done = bool(Game.settings.get("tutorial_done", false))
	_caught_baseline = maxi(0, int(sim.stats.get("pathogens_caught", 0)))
	if not sim.ticked.is_connected(_on_tick):
		sim.ticked.connect(_on_tick)
	if not sim.game_over.is_connected(_on_game_over):
		sim.game_over.connect(_on_game_over)
	var wv = _system("waves")
	if wv != null and wv.has_signal("wave_started") and not wv.wave_started.is_connected(_on_wave_started):
		wv.wave_started.connect(_on_wave_started)
	_build_toast()
	if not Loc.language_changed.is_connected(_on_language_changed):
		Loc.language_changed.connect(_on_language_changed)


func _exit_tree() -> void:
	_save()


# ------------------------------------------------------------------ persistence

func _load_defs() -> void:
	if not FileAccess.file_exists(DATA_PATH):
		return
	var raw = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if typeof(raw) != TYPE_DICTIONARY:
		return
	var root: Dictionary = raw
	var list = root.get("achievements", {})
	if typeof(list) != TYPE_DICTIONARY:
		return
	var entries: Dictionary = list
	for id in entries:
		var d = entries[id]
		if typeof(d) == TYPE_DICTIONARY:
			_defs[str(id)] = d
			_order.append(str(id))


func _load_save() -> void:
	if not FileAccess.file_exists(SAVE_PATH):
		return
	var raw = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if typeof(raw) != TYPE_DICTIONARY:
		return
	var data: Dictionary = raw
	var u = data.get("unlocked", {})
	if typeof(u) == TYPE_DICTIONARY:
		for id in u:
			_unlocked[str(id)] = int(u[id])
	var c = data.get("counters", {})
	if typeof(c) == TYPE_DICTIONARY:
		for k in c:
			_counters[str(k)] = int(c[k])


func _save() -> void:
	if _debug:   # --demo / --bot / --tutbot / --stress and any other debug run
		return
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({"unlocked": _unlocked, "counters": _counters}))


func _unlock(id: String) -> void:
	if not _defs.has(id) or _unlocked.has(id):
		return
	_unlocked[id] = int(Time.get_unix_time_from_system())
	session_unlocked.append(id)
	_save()
	_queue_toast(id)
	# Steam builds (GodotSteam in the export): mirror the unlock; achievement API names = our ids
	if Engine.has_singleton("Steam") and OS.get_cmdline_user_args().is_empty():
		var steam = Engine.get_singleton("Steam")
		if steam.has_method("setAchievement"):
			steam.call("setAchievement", id)
			steam.call("storeStats")


# ------------------------------------------------------------------ checks

func _on_tick() -> void:
	if sim == null or sim.grid == null:
		return
	_track_mothers()
	# The boss can die between two slow checks; everything else is cheap at 2 Hz.
	var now: int = Time.get_ticks_msec()
	if now - _last_check_ms < CHECK_INTERVAL_MS:
		return
	_last_check_ms = now
	_check_conditions()


func _check_conditions() -> void:
	# Lifetime catch counter: add only the increase of this run's stat.
	var caught: int = maxi(0, int(sim.stats.get("pathogens_caught", 0)))
	if caught < _caught_baseline:
		_caught_baseline = caught   # new run or loaded save
	elif caught > _caught_baseline:
		_counters["pathogens_caught"] = int(_counters.get("pathogens_caught", 0)) + (caught - _caught_baseline)
		_caught_baseline = caught

	if not _unlocked.has("FIRST_PULSE") and sim.network.order.size() > 0:
		_unlock("FIRST_PULSE")

	if not _unlocked.has("ARTERY") and _count_arteries() >= 20:
		_unlock("ARTERY")

	if not _unlocked.has("QUARANTINE") and _has_quarantine():
		_unlock("QUARANTINE")

	if not _unlocked.has("WAVE10") and _wave_number() >= 11:
		_unlock("WAVE10")

	if not _unlocked.has("CHRONIC30") and sim.mode == "endless" and _wave_number() >= 30:
		_unlock("CHRONIC30")

	if not _unlocked.has("EVOLVED") and sim.mutations.size() >= 6:
		_unlock("EVOLVED")

	if not _unlocked.has("TUTORIAL"):
		var done: bool = bool(Game.settings.get("tutorial_done", false))
		var finished: bool = sim.mode == "tutorial" and (sim.ended or (done and not _last_tutorial_done))
		if finished and done:
			_unlock("TUTORIAL")
		_last_tutorial_done = done
	else:
		_last_tutorial_done = bool(Game.settings.get("tutorial_done", false))

	if not _unlocked.has("CLEAN_BLOOD") and int(_counters.get("pathogens_caught", 0)) >= 500:
		_unlock("CLEAN_BLOOD")

	# meta progression (Genome / campaign levels)
	if not _unlocked.has("FIRST_DNA") and int(Meta.profile.get("dna_total", 0)) > 0:
		_unlock("FIRST_DNA")
	var owned: Array = Meta.profile.get("nodes", [])
	if not _unlocked.has("GENOME_10") and owned.size() >= 10:
		_unlock("GENOME_10")
	if not _unlocked.has("NEW_CELL"):
		for id in owned:
			if str(Meta.node(str(id)).get("unlock", "")) != "":
				_unlock("NEW_CELL")
				break
	if not _unlocked.has("MATURITY"):
		for o in sim.organs:
			if o.level >= 3:
				_unlock("MATURITY")
				break
	if not _unlocked.has("ARK_SAVED") and Meta.level_won("ark_heart"):
		_unlock("ARK_SAVED")
	if not _unlocked.has("ALL_STARS") and not Meta.levels.is_empty():
		var all3 := true
		for l in Meta.levels:
			if Meta.level_stars(str(l["id"])) < 3:
				all3 = false
				break
		if all3:
			_unlock("ALL_STARS")


func _count_arteries() -> int:
	var g: Grid = sim.grid
	var n := 0
	for i in g.vessel.size():
		if g.vessel[i] == Grid.V_ARTERY:
			n += 1
	return n


## True when a pathogen sits in a vessel cell next to a closed valve.
func _has_quarantine() -> bool:
	var g: Grid = sim.grid
	var blood = sim.blood
	if blood == null:
		return false
	var closed := {}
	for i in g.vessel.size():
		if g.vessel[i] == Grid.V_VALVE and g.valve_closed[i] == 1:
			closed[i] = true
	if closed.is_empty():
		return false
	for p in blood.pathogens:
		var pd: Dictionary = p
		for key in ["c", "n"]:
			var ci: int = int(pd.get(key, -1))
			if ci < 0 or ci >= g.vessel.size():
				continue
			var c := g.cell_of(ci)
			for d in Grid.DIRS:
				var nc: Vector2i = c + d
				if g.in_bounds(nc) and closed.has(g.idx(nc)):
					return true
	return false


## Boss death is tracked every tick: the enemy manager removes dead units quickly.
func _track_mothers() -> void:
	var em = _system("enemies")
	if em == null:
		return
	var units = em.get("enemies")
	if typeof(units) != TYPE_ARRAY:
		return
	var arr: Array = units
	var live := {}
	for e in arr:
		if not is_instance_valid(e):
			continue
		if str(e.def_id) != "spore_mother":
			continue
		if bool(e.alive):
			live[e] = true
		else:
			_unlock("MOTHER")
	for e in _mother_seen:
		if not live.has(e):
			_unlock("MOTHER")
			break
	_mother_seen = live


func _on_wave_started(n) -> void:
	var w: int = maxi(0, int(n))
	if w >= 11:
		_unlock("WAVE10")
	if sim.mode == "endless" and w >= 30:
		_unlock("CHRONIC30")


func _on_game_over(victory: bool) -> void:
	# "the campaign" = the full 20-wave run: the final ward, or an old free campaign save
	var full_run: bool = sim.mode == "campaign" and (sim.level_id == "" or sim.level_id == "ark_heart")
	if victory:
		if full_run or _wave_number() >= 10:
			_unlock("WAVE10")
		if full_run:
			_unlock("CAMPAIGN")
			if sim.difficulty == "hard":
				_unlock("HARD")
			if int(sim.stats.get("organs_lost", 0)) == 0:
				_unlock("NO_LOSS")
	_save()


func _system(key: String):
	var w := get_parent()
	if w == null:
		return null
	return w.get(key)


func _wave_number() -> int:
	var wv = _system("waves")
	if wv != null:
		var n = wv.get("wave")
		if n != null:
			return maxi(0, int(n))
	return maxi(0, int(sim.stats.get("max_wave", 0)))


# ------------------------------------------------------------------ toast UI

func _queue_toast(id: String) -> void:
	if _debug:   # debug runs are silent: no visual noise in screenshots
		return
	if sim != null and sim.ended:
		return   # celebrated on the result card instead (session_unlocked)
	var d: Dictionary = _defs.get(id, {})
	_toast_queue.append({"id": id, "icon": StarArt.ach_icon(id, str(d.get("icon", "star"))), "name": Loc.field(d, "name")})


func _build_toast() -> void:
	_toast_layer = CanvasLayer.new()
	_toast_layer.name = "AchievementToasts"
	_toast_layer.layer = 7
	_toast_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_toast_layer)

	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.get_theme()
	_toast_layer.add_child(root)

	# top centre, under the vitals strip and the wave banner: never over the cell inspector
	_toast_holder = Control.new()
	_toast_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_holder.anchor_left = 0.5
	_toast_holder.anchor_right = 0.5
	_toast_holder.offset_left = -TOAST_W * 0.5
	_toast_holder.offset_right = TOAST_W * 0.5
	_toast_holder.offset_top = TOAST_TOP
	_toast_holder.offset_bottom = TOAST_TOP + TOAST_H
	root.add_child(_toast_holder)

	_toast = PanelContainer.new()
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := UITheme.monitor_box(UITheme.AMBER, 12)
	box.left_bar = 4.0
	box.bg_color = Color(0.05, 0.045, 0.06, 0.94)
	_toast.add_theme_stylebox_override("panel", box)
	_toast_holder.add_child(_toast)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 14)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.add_child(hb)

	_toast_icon = AchGlyph.new()
	_toast_icon.custom_minimum_size = Vector2(46, 46)
	_toast_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(_toast_icon)

	var vb := VBoxContainer.new()
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 0)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hb.add_child(vb)

	_toast_caption = Label.new()
	_toast_caption.text = Loc.t("ACH_UNLOCKED_TOAST")
	_toast_caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_caption.add_theme_font_override("font", UITheme.font(700))
	_toast_caption.add_theme_font_size_override("font_size", 13)
	_toast_caption.add_theme_color_override("font_color", UITheme.AMBER)
	vb.add_child(_toast_caption)

	_toast_label = Label.new()
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_label.clip_text = true
	_toast_label.add_theme_font_override("font", UITheme.font(800))
	_toast_label.add_theme_font_size_override("font_size", 19)
	_toast_label.add_theme_color_override("font_color", UITheme.TEXT)
	vb.add_child(_toast_label)

	_toast_shine = Shine.new()
	_toast_shine.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_toast_holder.add_child(_toast_shine)
	_toast_holder.visible = false


## The unlock moment: the card slides down with the achievement sound and the medal pops in with a
## sparkle burst, then a light band sweeps across. Reduced motion: a plain 0.2 s fade in and out.
func _process(delta: float) -> void:
	if _toast_holder == null or sim == null:
		return
	# the run is over: the result card shows this run's medals, so no card lies over it
	if bool(sim.ended):
		_toast_queue.clear()
		if _toast_holder.visible:
			_toast_holder.visible = false
			_toast_state = 0
		return
	# a window is up (pause, settings, support, Evolution): the toast waits, hidden and frozen
	var covered: bool = get_tree().paused
	var hud = get_parent().get("hud") if get_parent() != null else null
	if not covered and hud != null and is_instance_valid(hud):
		if hud.has_method("is_menu_open") and bool(hud.call("is_menu_open")):
			covered = true
		elif hud.has_method("_evo_open") and bool(hud.call("_evo_open")):
			covered = true
	if _toast_layer.visible == covered:
		_toast_layer.visible = not covered
	if covered:
		return
	if not _toast_holder.visible:
		if _toast_queue.is_empty():
			return
		var next: Dictionary = _toast_queue.pop_front()
		_toast_id = str(next.get("id", ""))
		_toast_icon.award_id = str(next.get("id", ""))
		_toast_icon.icon = str(next.get("icon", "star"))
		_toast_label.text = str(next.get("name", ""))
		_toast_holder.visible = true
		_toast_state = 1
		_toast_t = 0.0
		_toast_sfx = 0
	_toast_t += delta
	var reduced: bool = UIMotion.reduced()
	var k := 1.0           # how far in the card is (0 = gone)
	match _toast_state:
		1:
			k = clampf(_toast_t / (0.2 if reduced else 0.35), 0.0, 1.0)
			if not reduced:
				k = 1.0 - pow(1.0 - k, 3.0)
			if _toast_t >= TOAST_HOLD:
				_toast_state = 3
				_toast_t = 0.0
		3:
			k = 1.0 - clampf(_toast_t / (0.2 if reduced else 0.3), 0.0, 1.0)
			if k <= 0.0:
				_toast_holder.visible = false
				_toast_state = 0
				return
	_toast_holder.modulate = Color(1.0, 1.0, 1.0, k)
	var dy: float = 0.0 if reduced else -(1.0 - k) * 26.0
	_toast_holder.offset_top = TOAST_TOP + dy
	_toast_holder.offset_bottom = TOAST_TOP + TOAST_H + dy
	# the unlock sound (a D-major bell arpeggio, ~1.2 s) as the card arrives: its rising bells carry
	# the medal landing too. Played here and not in _unlock so it meets its card: an unlock under a
	# window waits with its card, and one booked at game over is a result-card medal instead of a
	# second stinger over victory / defeat.
	if _toast_state == 1 and _toast_sfx == 0:
		_toast_sfx = 1
		Audio.play_sfx("achievement")
	# the medal: pop from 0.10 s over 0.42 s, a burst at 0.30 s; the shine from 0.45 to 0.95 s
	if reduced or _toast_state != 1:
		_toast_icon.pop = 1.0
		_toast_icon.alpha = 1.0
		_toast_icon.burst_age = -1.0
		_toast_shine.k = -1.0
	else:
		var u: float = (_toast_t - 0.10) / 0.42
		_toast_icon.pop = StarArt.ease_back(u, 1.9) if u > 0.0 else 0.0
		_toast_icon.alpha = clampf(u * 3.0, 0.0, 1.0)
		_toast_icon.burst_age = _toast_t - 0.30 if _toast_t >= 0.30 and _toast_t < 1.1 else -1.0
		_toast_shine.k = (_toast_t - 0.45) / 0.5
	_toast_icon.queue_redraw()
	_toast_shine.queue_redraw()


func _on_language_changed() -> void:
	if _toast_caption != null:
		_toast_caption.text = Loc.t("ACH_UNLOCKED_TOAST")
	if _toast_label != null and _toast_id != "":
		var d: Dictionary = _defs.get(_toast_id, {})
		_toast_label.text = Loc.field(d, "name")
