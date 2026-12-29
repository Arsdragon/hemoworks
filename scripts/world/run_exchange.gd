class_name RunExchange
extends RefCounted
## A portable copy contains one simulation and no account, achievements,
## settings, support log or path. Only an explicit play action opens it.

const FORMAT := "HEMOWORKS/run/1"
const LIMIT := 4 * 1024 * 1024


# Build the portable format from the public simulation fields. An extra
# profile or plug-in record in a local slot must stay on the original device.
const FIELDS := [
	"version", "ended", "seed", "mode", "time", "genes", "mods", "mutations", "difficulty", "stats",
	"level_id", "max_level", "abilities", "biomass", "glucose", "toxins", "oxygen", "bpm",
	"w", "h", "tissue", "nutrient", "infection", "vessel", "vessel_hp", "valve_closed",
	"breaches", "organs", "next_organ_id", "pathogens",
]
const SYSTEMS := ["camera", "condition", "defense", "enemies", "lesson", "session", "waves"]


static func _copy(d: Dictionary) -> Dictionary:
	var snapshot := {"systems": {}}
	for key in FIELDS:
		if d.has(key):
			snapshot[key] = d[key]
	for key in SYSTEMS:
		if d.systems.has(key):
			snapshot.systems[key] = d.systems[key]
	return snapshot


static func encode(item: Dictionary) -> PackedByteArray:
	if not item.get("data") is Dictionary or not _allowed(item.data):
		return PackedByteArray()
	# Hash the exact JSON text. A second serialization after decoding
	# would turn large integers into floats and break valid round trips.
	var snapshot := _copy(item.data)
	snapshot.saved_msec = item.get("stamp", item.data.get("saved_msec", 0))
	var text := JSON.stringify(snapshot, "", true, true)
	var file := JSON.stringify({"format": FORMAT, "payload": text, "sha256": text.sha256_text()}).to_utf8_buffer()
	return file if file.size() <= LIMIT else PackedByteArray()


static func _parse(text: String) -> Dictionary:
	var parsed := JSON.new()
	if parsed.parse(text) != OK or not parsed.data is Dictionary:
		return {}
	return parsed.data


static func _allowed(d: Dictionary) -> bool:
	if not RunFiles.valid(d) or d.version != Sim.SAVE_VERSION:
		return false
	if d.mode != "tutorial" and (d.w != MapGen.W or d.h != MapGen.H):
		return false
	if not d.get("systems") is Dictionary or not d.systems.get("waves") is Dictionary or not d.systems.get("enemies") is Array:
		return false
	var marker = d.get("stats", {}).get(PracticeBoards.MARK, 0)
	if not RunFiles._integer(marker) or marker < 0:
		return false
	var n := int(marker)
	var lid := str(d.get("level_id", ""))
	if n:
		if d.mode != "sandbox" or not PracticeBoards.slots().has(n):
			return false
		if PracticeBoards.is_rehearsal(n):
			if lid != PracticeBoards.entry(n).art:
				return false
		elif not lid.is_empty():
			return false
	elif not lid.is_empty() and d.mode != "campaign":
		return false
	return true


static func decode(text: String) -> Dictionary:
	if text.is_empty() or text.length() > LIMIT or text.to_utf8_buffer().size() > LIMIT:
		return {}
	var outer := _parse(text)
	if outer.get("format") != FORMAT or not outer.get("payload") is String or not outer.get("sha256") is String:
		return {}
	var payload: String = outer.payload
	if payload.sha256_text() != outer.sha256:
		return {}
	var d := _parse(payload)
	if not _allowed(d):
		return {}
	var snapshot := _copy(d)
	snapshot.saved_msec = int(d.get("saved_msec", 0))
	return {"path": "", "physical": "", "kind": "RUN_TEMP", "backup": false, "external": true,
		"data": snapshot, "stamp": snapshot.saved_msec, "lab": int(d.get("stats", {}).get(PracticeBoards.MARK, 0))}


static func locked(item: Dictionary) -> bool:
	var lid := str(item.data.get("level_id", ""))
	return not lid.is_empty() and not Meta.level_unlocked(lid)


static func play(item: Dictionary) -> bool:
	if item.is_empty() or not item.get("external", false) or not _allowed(item.data) or locked(item):
		return false
	# The external file is never a scene path. The temporary, validated
	# copy stays alive through loading only. No local slot is overwritten.
	var file := FileAccess.create_temp(FileAccess.READ_WRITE, "hemoworks-run", "json", false)
	if file == null:
		return false
	var payload := JSON.stringify(item.data, "", true, true).to_utf8_buffer()
	if not file.store_buffer(payload):
		return false
	file.flush()
	if file.get_error() != OK or file.get_length() != payload.size():
		return false
	var path := file.get_path_absolute()
	if FileAccess.get_file_as_bytes(path) != payload:
		return false
	var d: Dictionary = item.data
	Game.sim_started.connect(_started.bind(file), CONNECT_ONE_SHOT)
	Game.start_game(d.mode, int(d.get("seed", 1)), path, str(d.get("difficulty", "normal")))
	return true


static func _started(s: Sim, file: FileAccess) -> void:
	if PracticeBoards.index(s):
		PracticeBoards._started(s, file)
	if s.mode != "tutorial":
		s.notify.emit.call_deferred(Loc.t("RUN_KEEP"), "info")
