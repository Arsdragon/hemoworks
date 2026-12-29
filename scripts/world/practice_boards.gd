class_name PracticeBoards
extends RefCounted
## Optional, editable Petri Dish starting layouts. The coordinate lists are
## ordinary map inputs, build orders and valve states, never a player profile.

const BOARDS := ["", "reef", "wings", "ring"]
const PATH := "res://data/practice.json"
const MARK := "practice_board"
const FINISHED := "practice_complete"
# Custom seeds in the new game dialog have at most nine digits. Keep practice
# distinct from them for the built-in autosave identity check.
const SEED_BASE := 1000000000
static var _catalog := {}
static var _rehearsals := {}


## The 100-series slots are stable even if the campaign order changes.
## Keep these out of BOARDS, the independent Petri Dish picker.
static func rehearsal(lid: String) -> int:
	if _rehearsals.is_empty():
		var rows: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/rehearsals.json"))
		if rows is Array:
			for row: Dictionary in rows:
				_rehearsals[int(row.slot)] = row
	for n in _rehearsals:
		if _rehearsals[n].id == lid:
			return int(n)
	return 0


static func is_rehearsal(n: int) -> bool:
	if n < 100:
		return false
	if _rehearsals.is_empty():
		rehearsal("")
	return _rehearsals.has(n)


static func task(n: int) -> String:
	var id := str(entry(n).get("objective", ""))
	return Loc.t("DRILL_AIM", [Loc.field(Defs.organ(id), "name")])


static func entry(n: int) -> Dictionary:
	if is_rehearsal(n):
		var ward: Dictionary = _rehearsals[n]
		return {"art": ward.id, "zoom": ward.zoom, "objective": ward.objective, "study": int(ward.study)}
	if n < 1 or n >= BOARDS.size():
		return {}
	if _catalog.is_empty():
		var data = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if data is Dictionary:
			_catalog = data
	return _catalog.get(BOARDS[n], {})

static func index(s) -> int:
	if s == null or s.mode != "sandbox":
		return 0
	var n := int(s.stats.get(MARK, 0))
	if is_rehearsal(n):
		return n if s.level_id == entry(n).art else 0
	return n if n > 0 and n < BOARDS.size() else 0

static func title(n: int) -> String:
	if is_rehearsal(n):
		return Loc.t("DRILL_LAB", [Loc.field(Meta.level(entry(n).art), "name")])
	return Loc.t("LAB_" + str(BOARDS[n]).to_upper()) if n > 0 else Loc.t("LAB_BLANK")

## One private manual slot for each named layout. The normal manual slot
## and the autosave used by Continue never have to double as practice files.
static func slot(n: int) -> String:
	if is_rehearsal(n):
		return "user://practice_ward_%s.json" % entry(n).art
	if n <= 0 or n >= BOARDS.size():
		return ""
	return "user://practice_%s.json" % BOARDS[n]

static func slots() -> Array:
	if _rehearsals.is_empty():
		rehearsal("")
	var ids := range(1, BOARDS.size())
	ids.append_array(_rehearsals.keys())
	return ids

static func lookup(n: int) -> Dictionary:
	var path := slot(n)
	if path.is_empty():
		return {}
	var item := RunFiles.resolve(path, true)
	var d: Dictionary = item.get("data", {})
	if d.get("mode") != "sandbox" or bool(d.get("ended", false)) or not d.get("stats") is Dictionary:
		return {}
	if is_rehearsal(n) and d.get("level_id", "") != entry(n).art:
		return {}
	if int(d.stats.get(MARK, 0)) != n or not Sim.is_valid_save(d):
		return {}
	return item

static func saved(n: int) -> Dictionary:
	return lookup(n).get("data", {})

static func resume(n: int) -> bool:
	if is_rehearsal(n) and not Meta.level_unlocked(entry(n).art):
		return false
	var item := lookup(n)
	if item.is_empty():
		return false
	var d: Dictionary = item.data
	Game.sim_started.connect(_started.bind(null), CONNECT_ONE_SHOT)
	Game.start_game("sandbox", int(d.get("seed", 0)), str(item.path), str(d.get("difficulty", "normal")))
	return true

static func _line(line: Array) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var at := Vector2i(int(line[0]), int(line[1]))
	var end := Vector2i(int(line[2]), int(line[3]))
	while at != end:
		cells.append(at)
		if at.x != end.x:
			at.x += signi(end.x - at.x)
		else:
			at.y += signi(end.y - at.y)
	cells.append(at)
	return cells

static func build(n: int, difficulty: String) -> Sim:
	var d := entry(n)
	if d.is_empty():
		return null
	var s := Sim.new()
	if is_rehearsal(n):
		var ward := Meta.level(d.art)
		if ward.is_empty():
			s.free()
			return null
		s.setup_new(int(ward.seed), "sandbox", difficulty, d.art)
		s.stats[MARK] = n
		s.stats["organs_built"] = 0
		return s
	var seed_id := int(d.seed)
	s.setup_new(SEED_BASE + seed_id, "sandbox", difficulty)
	# A free sandbox uses the player's current genome. Give it the shape of
	# the corresponding ward without campaign conditions, rewards or timers.
	var g := MapGen.generate(seed_id, int(d.breaches), str(d.layout))
	g.occupant = s.grid.occupant.duplicate()
	s.grid = g
	s.set_bpm(float(d.bpm))
	for segment: Array in d.routes:
		var kind := str(segment[4]) if segment.size() > 4 else "vessel"
		for c in _line(segment):
			if g.get_vessel(c) == Grid.V_NONE and not s.place_vessel(c, kind):
				return _invalid(s, kind, c)
	for tile: Array in d.valves:
		var c := Vector2i(int(tile[0]), int(tile[1]))
		if not s.place_vessel(c, "valve"):
			return _invalid(s, "valve", c)
		if tile.size() > 2 and int(tile[2]) == 1:
			s.toggle_valve(c)
	for tile: Array in d.organs:
		var c := Vector2i(int(tile[1]), int(tile[2]))
		if s.place_organ(str(tile[0]), c) == null:
			return _invalid(s, str(tile[0]), c)
	for segment: Array in d.walls:
		for c in _line(segment):
			if s.place_organ("membrane", c) == null:
				return _invalid(s, "membrane", c)
	s.stats[MARK] = n
	s.stats["organs_built"] = 0
	return s

static func _invalid(s: Sim, kind: String, c: Vector2i) -> Sim:
	push_error("Practice layout: invalid %s at %s" % [kind, c])
	s.free()
	return null

static func start(n: int, difficulty: String = "") -> bool:
	if is_rehearsal(n) and not Meta.level_unlocked(entry(n).art):
		return false
	if difficulty == "":
		difficulty = str(Game.settings.get("difficulty", "normal"))
	var s := build(n, difficulty)
	if s == null:
		return false
	var state := s.to_save()
	var seed_id := s.seed_value
	s.free()
	# Use the normal world loader. The temporary file lives only until the
	# one-shot sim_started callback, separate from manual saves and Continue.
	var file := FileAccess.create_temp(FileAccess.READ_WRITE, "hemoworks-lab", "json", false)
	if file == null:
		return false
	file.store_string(JSON.stringify(state))
	file.flush()
	var path := file.get_path_absolute()
	if not Sim.is_valid_save(Sim.read_save_file(path)):
		return false
	Game.sim_started.connect(_started.bind(file), CONNECT_ONE_SHOT)
	Game.start_game("sandbox", seed_id, path, difficulty)
	return true

static func _started(s, _temporary: FileAccess) -> void:
	var n := index(s)
	if n == 0:
		return
	var world = s.get_parent()
	var cam: Camera2D = world.camera
	if not cam.get("restored"):
		cam.zoom = Vector2.ONE * float(entry(n).zoom)
		cam.call("focus_world", s.heart.center())
	var greeting := title(n) if is_rehearsal(n) else Loc.t("LAB_WELCOME", [title(n)])
	s.notify.emit.call_deferred(greeting, "info")

## One small task per layout. After it is complete the Petri Dish stays open.
static func objective(s: Sim) -> String:
	var n := index(s)
	if n == 0 or int(s.stats.get(FINISHED, 0)) != 0:
		return ""
	if s.grid.vessels_dirty or s.network.dist.is_empty():
		return ""
	var done := false
	if is_rehearsal(n):
		var waves = s.systems.get("waves")
		var enemies = s.systems.get("enemies")
		if waves != null and waves.wave > 0 and waves.scheduled_count() == 0 and enemies != null and enemies.count() == 0:
			for o: Organ in s.organs:
				if o.def_id == entry(n).objective and o.enabled and o.connected and o.perfusion > 0:
					done = true
					break
		if not done:
			return "DRILL_AIM"
	match n:
		1:
			for o: Organ in s.organs:
				if o.has_role("harvester") and o.enabled and o.perfusion > 0.0 and not o.status.has("depleted"):
					done = true
					break
		2:
			var point: Array = entry(n).goal
			var repair := s.organ_at(Vector2i(int(point[0]), int(point[1])))
			done = repair != null and repair.has_role("repair") and repair.perfusion > 0.0
		3:
			var tile: Array = entry(n).goal
			var gate := Vector2i(int(tile[0]), int(tile[1]))
			done = s.grid.conducts(gate) and s.network.dist[s.grid.idx(gate)] > 0
	if done:
		s.stats[FINISHED] = 1
		s.notify.emit.call_deferred(Loc.t("LAB_DONE"), "good")
		return ""
	return "LAB_TASK_" + str(BOARDS[n]).to_upper()
