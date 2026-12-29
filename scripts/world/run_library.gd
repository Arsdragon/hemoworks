class_name RunLibrary
extends RefCounted
## Only known local slots can launch a game. Looking at a run never builds a
## live Sim or fires its rewards. Resolve once more on the actual play action.

const KINDS := {
	RunFiles.RETURN: "RUN_RETURN", RunFiles.MANUAL: "RUN_MANUAL",
	RunFiles.AUTO: "RUN_AUTO", RunFiles.LESSON: "MENU_TUTORIAL",
}


static func inspect(path: String, lab: int = 0) -> Dictionary:
	var item: Dictionary
	if lab > 0:
		if PracticeBoards.slot(lab) != path:
			return {}
		if PracticeBoards.is_rehearsal(lab) and not Meta.level_unlocked(PracticeBoards.entry(lab).art):
			return {}
		item = PracticeBoards.lookup(lab)
	elif KINDS.has(path):
		item = RunFiles.resolve(path, path == RunFiles.MANUAL)
		var data: Dictionary = item.get("data", {})
		if data.is_empty() or int(data.get("stats", {}).get(PracticeBoards.MARK, 0)) != 0:
			return {}
		if (path == RunFiles.LESSON) != (data.mode == "tutorial"):
			return {}
	if item.is_empty():
		return {}
	var d: Dictionary = item.data
	var kind := "RUN_LAB" if lab else str(KINDS[path])
	var stamp := int(d.get("saved_msec", 0))
	if stamp < 1:
		stamp = int(FileAccess.get_modified_time(item.path)) * 1000
	return {"path": path, "physical": item.path, "lab": lab, "kind": kind, "stamp": stamp,
		"backup": item.backup, "data": d}


static func scan() -> Dictionary:
	var all: Array[Dictionary] = []
	var bad := 0
	var slots := {}
	for path in KINDS:
		slots[path] = 0
	for n in PracticeBoards.slots():
		if PracticeBoards.is_rehearsal(n) and not Meta.level_unlocked(PracticeBoards.entry(n).art):
			continue
		slots[PracticeBoards.slot(n)] = n
	for path: String in slots:
		var item := inspect(path, slots[path])
		if not item.is_empty():
			all.append(item)
		elif FileAccess.file_exists(path):
			bad += 1
	all.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.stamp > b.stamp)
	var latest := {}
	var lesson := {}
	for item in all:
		if item.path == RunFiles.LESSON:
			lesson = item
		elif latest.is_empty() and not item.lab and not item.backup:
			latest = item
	return {"all": all, "latest": latest, "lesson": lesson, "bad": bad}


static func resume(row: Dictionary) -> bool:
	if row.is_empty():
		return false
	var item := inspect(row.path, row.lab)
	if item.is_empty() or item.physical != row.physical or item.stamp != row.stamp or item.data != row.data:
		return false
	if item.lab:
		return PracticeBoards.resume(item.lab)
	var d: Dictionary = item.data
	Game.start_game(d.mode, int(d.get("seed", 1)), item.physical, str(d.get("difficulty", "normal")))
	return true


static func title(item: Dictionary) -> String:
	if item.lab:
		return PracticeBoards.title(item.lab)
	var d: Dictionary = item.data
	if d.mode == "tutorial":
		return Loc.t(d.systems.lesson.key)
	var lid := str(d.get("level_id", ""))
	if not lid.is_empty():
		var level := Meta.level(lid)
		if not level.is_empty():
			return Loc.field(level, "name")
	return Loc.t("MENU_" + str(d.mode).to_upper())


static func progress(item: Dictionary) -> String:
	var d: Dictionary = item.data
	if d.mode == "tutorial":
		return Loc.t("TL_STEP_COUNT", [int(d.systems.lesson.step) + 1, RunFiles.LESSON_STEPS.size()])
	var wave := int(d.get("systems", {}).get("waves", {}).get("wave", 0))
	if wave == 0:
		return Loc.t("RUN_BUILD")
	var lid := str(d.get("level_id", ""))
	if not lid.is_empty() and d.mode == "campaign":
		var total: int = Meta.level(lid).get("waves", []).size()
		if total > 0:
			return Loc.t("RUN_OF", [wave, total])
	return Loc.t("RUN_WAVE", [wave])


static func date(item: Dictionary) -> String:
	var bias := int(Time.get_time_zone_from_system().get("bias", 0)) * 60
	var t := Time.get_datetime_dict_from_unix_time(floori(item.stamp / 1000.0) + bias)
	return "%02d.%02d.%04d   %02d:%02d" % [t.day, t.month, t.year, t.hour, t.minute]


static func duration(item: Dictionary) -> String:
	var seconds := maxi(0, int(item.data.get("time", 0)))
	var clock := "%02d:%02d" % [floori(seconds / 60.0) % 60, seconds % 60]
	return "%d:%s" % [floori(seconds / 3600.0), clock] if seconds >= 3600 else clock
