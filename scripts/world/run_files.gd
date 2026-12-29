class_name RunFiles
extends RefCounted
## The paths below and PracticeBoards.slot() are the only playable slots.
## A save can carry a future version, a partial grid, or a stale reference.
## Check it before requesting a scene change, while the old scene is still safe.

const MANUAL := "user://save_manual.json"
const AUTO := "user://autosave.json"
const RETURN := "user://save_return.json"
const LESSON := "user://save_lesson.json"
# Stable instruction keys distinguish an old lesson from a reordered one.
const LESSON_STEPS := [
	"TL_S1_TITLE", "TL_S2_TITLE", "TL_S3_TITLE", "TL_S4_TITLE", "TL_S5_TITLE",
	"TL_S6_TITLE", "TL_S7_TITLE", "TL_S8_TITLE", "TL_S9_TITLE", "TL_S10_TITLE",
	"TL_S11_TITLE", "TL_S12_TITLE", "TL_S13_TITLE", "TL_S14_TITLE", "TL_S15_TITLE",
	"TL_S16_TITLE", "TL_S17_TITLE", "TL_S18_TITLE", "TL_S19_TITLE", "TL_S20_TITLE",
	"TL_S20A_TITLE", "TL_S20B_TITLE", "TL_S21_TITLE", "TL_S22_TITLE", "TL_S23_TITLE",
	"TL_S24_TITLE", "TL_S25_TITLE", "TL_S26_TITLE", "TL_S27_TITLE", "TL_S28_TITLE",
	"TL_S29_TITLE", "TL_S30_TITLE", "TL_S31_TITLE", "TL_S32_TITLE", "TL_S32A_TITLE",
	"TL_S33_TITLE", "TL_S33B_TITLE", "TL_S34A_TITLE", "TL_S34_TITLE", "TL_S35_TITLE",
]
const SAMPLE_BYTES := {
	"tissue": 1, "vessel": 1, "valve_closed": 1,
	"nutrient": 4, "infection": 4, "vessel_hp": 4
}


static func number(v: Variant) -> bool:
	return (v is int or v is float) and is_finite(float(v))


static func _integer(v: Variant) -> bool:
	return number(v) and float(v) == floorf(float(v))


static func _numbers(d: Dictionary, keys: Array) -> bool:
	for k in keys:
		if d.has(k) and not number(d[k]):
			return false
	return true


static func vector(a: Variant, n: int) -> bool:
	if not a is Array or a.size() != n:
		return false
	for x in a:
		if not number(x):
			return false
	return true


static func _grid_ok(d: Dictionary, w: int, h: int) -> bool:
	var n := w * h
	for key: String in SAMPLE_BYTES:
		if not d.get(key) is String:
			return false
		var length: int = n * int(SAMPLE_BYTES[key])
		var encoded: String = d[key]
		if encoded.length() != 4 * ceili(float(length) / 3.0):
			return false
		var raw := Marshalls.base64_to_raw(encoded)
		if raw.size() != length:
			return false
		if SAMPLE_BYTES[key] == 4:
			for value in raw.to_float32_array():
				if not is_finite(value):
					return false
		else:
			var allowed: int = Grid.T_WALL if key == "tissue" else (Grid.V_VALVE if key == "vessel" else 1)
			for value in raw:
				if value > allowed:
					return false
	for b in d.get("breaches", []):
		if not vector(b, 2) or not _integer(b[0]) or not _integer(b[1]) or b[0] < 0 or b[0] >= w or b[1] < 0 or b[1] >= h:
			return false
	for p in d.get("pathogens", []):
		if not p is Dictionary or not _numbers(p, ["c", "n", "t", "age", "src"]):
			return false
		for k in ["c", "n"]:
			if not _integer(p.get(k)) or p[k] < 0 or p[k] >= n:
				return false
	return true


static func _organs_ok(d: Dictionary, w: int, h: int) -> bool:
	var ids := {}
	var places := {}
	var heart := false
	if d.organs.is_empty() or d.organs.size() > w * h:
		return false
	for o in d.organs:
		if not o is Dictionary or not o.get("def") is String or not Defs.organs.has(o.def):
			return false
		if not number(o.get("hp")) or not _numbers(o, ["infection", "level"]):
			return false
		if not o.get("enabled", true) is bool or not o.get("data", {}) is Dictionary:
			return false
		if not _numbers(o.get("data", {}), ["flush_t", "flush_from", "breed_t", "scan_t", "cleanse_t", "aura_t", "fired_ms", "cure_rate"]):
			return false
		if not _integer(o.get("level", 1)) or o.get("level", 1) < 1:
			return false
		if not _integer(o.get("id")) or not _integer(o.get("x")) or not _integer(o.get("y")):
			return false
		if o.id < 1 or o.id >= d.get("next_organ_id", d.organs.size() + 1) or ids.has(int(o.id)):
			return false
		ids[int(o.id)] = true
		if o.def == "heart":
			if heart or o.hp <= 0.0:
				return false
			heart = true
		var footprint: Array = Defs.organ(o.def).get("size", [1, 1])
		if o.x < 0 or o.y < 0 or o.x + footprint[0] > w or o.y + footprint[1] > h:
			return false
		for y in range(int(o.y), int(o.y) + int(footprint[1])):
			for x in range(int(o.x), int(o.x) + int(footprint[0])):
				var cell: int = y * w + x
				if places.has(cell):
					return false
				places[cell] = true
	return heart


static func _systems_ok(sys: Dictionary, n: int) -> bool:
	var waves = sys.get("waves", {})
	if not waves is Dictionary or not _numbers(waves, ["wave", "time_to_next"]) or not waves.get("pending", []) is Array:
		return false
	if not waves.get("spawned_all", true) is bool or not _integer(waves.get("wave", 0)) or waves.get("wave", 0) < 0:
		return false
	for group in waves.get("pending", []):
		if not group is Dictionary or not _numbers(group, ["left", "interval", "timer", "breach", "hp_mult", "warn_t", "warn_x", "warn_y"]):
			return false
		if not group.get("enemy") is String or not Defs.enemies.has(group.enemy) or not group.get("spawn", "") is String:
			return false
	var enemies = sys.get("enemies", [])
	if not enemies is Array:
		return false
	for e in enemies:
		if not e is Dictionary or not e.get("id") is String or not Defs.enemies.has(e.id):
			return false
		if not e.get("elite", "") is String or not number(e.get("x")) or not number(e.get("y")):
			return false
		if not _numbers(e, ["max", "hp", "parent", "attack_in", "spawn_t", "creep_t"]):
			return false
		for field in ["slow", "vulnerable"]:
			if e.has(field) and not vector(e[field], 2):
				return false
	var c = sys.get("condition", {})
	if not c is Dictionary or not _numbers(c, ["t", "event_t", "stutter", "slow_t"]):
		return false
	if not vector(c.get("rogue", [-1, 0]), 2):
		return false
	var dimensions := {"soot": 4, "clouds": 5, "mucus": 4, "plaque": 2, "clots": 2}
	for key in dimensions:
		if not c.get(key, []) is Array:
			return false
		for a in c.get(key, []):
			if not vector(a, dimensions[key]) or (dimensions[key] == 2 and (a[0] < 0 or a[0] >= n)):
				return false
	return true


static func _lesson_ok(record: Variant) -> bool:
	if not record is Dictionary or not _integer(record.get("step")):
		return false
	var i := int(record.step)
	if i < 0 or i >= LESSON_STEPS.size() - 1 or record.get("key") != LESSON_STEPS[i]:
		return false
	if not _numbers(record, ["elapsed", "done", "clock", "count", "pathogen", "zoom"]):
		return false
	if not vector(record.get("origin"), 2) or not record.get("pending") is Array:
		return false
	for spawn in record.pending:
		if not spawn is Dictionary or not Defs.enemies.has(spawn.get("id")):
			return false
		if not number(spawn.get("t")) or not vector(spawn.get("at"), 2):
			return false
	return true


static func valid(d: Dictionary) -> bool:
	if not _integer(d.get("version")) or d.version > Sim.SAVE_VERSION or d.version < 0 or d.get("ended", false):
		return false
	if not _integer(d.get("w")) or not _integer(d.get("h")):
		return false
	var w := int(d.w)
	var h := int(d.h)
	if w < 1 or h < 1 or w > 512 or h > 512:
		return false
	if d.get("mode") not in ["campaign", "endless", "sandbox", "tutorial"]:
		return false
	if not d.get("ended", false) is bool or d.get("difficulty", "normal") not in ["easy", "normal", "hard"]:
		return false
	var level = d.get("level_id", "")
	if not level is String or (level != "" and Meta.level(level).is_empty()):
		return false
	if d.mode == "tutorial" and (w != MapGen.TUT_W or h != MapGen.TUT_H or level != ""):
		return false
	if not d.get("organs") is Array or not number(d.get("biomass")) or not number(d.get("glucose")) or not number(d.get("toxins")):
		return false
	if not _numbers(d, ["seed", "time", "genes", "max_level", "next_organ_id", "oxygen", "bpm", "saved_msec"]):
		return false
	if not _integer(d.get("next_organ_id", 1)) or not _integer(d.get("seed", 1)) or d.get("time", 0) < 0.0:
		return false
	if d.get("saved_msec", 0) > 253402300799999 or d.get("oxygen", 1.0) < 0.0:
		return false
	for key in ["systems", "stats", "abilities", "mods"]:
		if not d.get(key, {}) is Dictionary:
			return false
	for key in ["breaches", "pathogens", "mutations"]:
		if not d.get(key, []) is Array:
			return false
	if d.mode == "tutorial" and not _lesson_ok(d.get("systems", {}).get("lesson")):
		return false
	for key in ["stats", "mods"]:
		for value in d.get(key, {}).values():
			if not number(value):
				return false
	for id in d.get("mutations", []):
		if not id is String:
			return false
	for entry in d.get("abilities", {}).values():
		if not entry is Dictionary or not _numbers(entry, ["active", "cd"]):
			return false
	return _organs_ok(d, w, h) and _grid_ok(d, w, h) and _systems_ok(d.get("systems", {}), w * h)


static func _raw(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var input := FileAccess.open(path, FileAccess.READ)
	# Keep corrupt or non-save files from exhausting a phone's memory.
	if input == null or input.get_length() > 32 * 1024 * 1024:
		return {}
	var data := JSON.new()
	if data.parse(input.get_as_text()) != OK or not data.data is Dictionary:
		return {}
	return data.data


static func _future(d: Dictionary) -> bool:
	return number(d.get("version")) and d.version > Sim.SAVE_VERSION


static func resolve(path: String, backup: bool = false) -> Dictionary:
	if path.is_empty():
		return {}
	var d := _raw(path)
	if valid(d):
		return {"path": path, "data": d, "backup": false}
	if backup and not _future(d) and not d.get("ended", false):
		var other := _raw(path + ".bak")
		if valid(other):
			return {"path": path + ".bak", "data": other, "backup": true}
	return {}


static func write(s: Sim, path: String, extra: Dictionary = {}, backup: bool = false) -> bool:
	if s == null or s.ended or path.is_empty():
		return false
	var state := s.to_save()
	state.merge(extra)
	state.saved_msec = int(Time.get_unix_time_from_system() * 1000)
	if not valid(state):
		return false
	var prior := _raw(path)
	if _future(prior):
		return false
	var temp := path + ".part"
	var file := FileAccess.open(temp, FileAccess.WRITE)
	if file == null:
		return false
	var payload := JSON.stringify(state, "", true, true).to_utf8_buffer()
	var ok := file.store_buffer(payload)
	file.flush()
	ok = ok and file.get_error() == OK and file.get_length() == payload.size()
	file.close()
	if not ok or FileAccess.get_file_as_bytes(temp) != payload:
		return false
	var real := ProjectSettings.globalize_path(path)
	# A broken primary file must never replace a good local recovery copy.
	if backup and valid(prior):
		var copy := real + ".bak.part"
		if DirAccess.copy_absolute(real, copy) != OK or DirAccess.rename_absolute(copy, real + ".bak") != OK:
			return false
	# Do not explicitly unlink the live file before the replacement is ready.
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(temp), real) == OK


static func clear_matching(path: String, s: Sim) -> void:
	var d := _raw(path)
	if d.is_empty() or _future(d):
		return
	if d.get("mode") == s.mode and d.get("seed") == s.seed_value and d.get("level_id", "") == s.level_id:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
