extends Node
## Meta progression between runs (autoload "Meta").
##   DNA        - persistent currency earned by finishing campaign levels (and endless runs).
##   Genome     - a tree of permanent upgrades bought with DNA (data/genome.json): global mods,
##                start bonuses, the max in-run organ level, and unlocks of new organs.
##   Campaign   - an ordered list of levels (data/campaign.json); each one remembers its stars.
## The profile lives in user://profile.json. Debug / bot runs (any user cmdline args) never write it.

signal changed

const PROFILE_PATH := "user://profile.json"

var campaign := {}
var genome := {}
var levels: Array = []          # level dicts in campaign order
var nodes := {}                 # node id -> node dict
var node_order: Array = []      # node ids in file order
var branches: Array = []
var profile := {}

func _ready() -> void:
	reload_data()
	load_profile()

func reload_data() -> void:
	campaign = _load_json("res://data/campaign.json")
	genome = _load_json("res://data/genome.json")
	levels = campaign.get("levels", [])
	branches = genome.get("branches", [])
	nodes.clear()
	node_order.clear()
	for n in genome.get("nodes", []):
		nodes[str(n["id"])] = n
		node_order.append(str(n["id"]))

static func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var d = JSON.parse_string(FileAccess.get_file_as_string(path))
	return d if typeof(d) == TYPE_DICTIONARY else {}

static func _empty_profile() -> Dictionary:
	return {"version": 1, "dna": 0, "dna_total": 0, "nodes": [], "levels": {}, "endless_best": 0}

func load_profile() -> void:
	profile = _empty_profile()
	if FileAccess.file_exists(PROFILE_PATH):
		var d = JSON.parse_string(FileAccess.get_file_as_string(PROFILE_PATH))
		if typeof(d) == TYPE_DICTIONARY:
			for k in d:
				profile[k] = d[k]
	changed.emit()

func save_profile() -> void:
	if not OS.get_cmdline_user_args().is_empty():
		return
	var tmp := PROFILE_PATH + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(profile, "\t"))
	f.close()
	DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(PROFILE_PATH))

func reset_profile() -> void:
	profile = _empty_profile()
	save_profile()
	changed.emit()

# ------------------------------------------------------------------ DNA + genome

func dna() -> int:
	return int(profile.get("dna", 0))

func owns(node_id: String) -> bool:
	return (profile.get("nodes", []) as Array).has(node_id)

func node(node_id: String) -> Dictionary:
	return nodes.get(node_id, {})

## "" when the node can be bought now, else a Loc key.
func can_buy(node_id: String) -> String:
	var n := node(node_id)
	if n.is_empty():
		return "G_UNKNOWN"
	if owns(node_id):
		return "G_OWNED"
	for r in n.get("requires", []):
		if not owns(str(r)):
			return "G_LOCKED"
	if dna() < int(n.get("cost", 0)):
		return "G_NO_DNA"
	return ""

func buy(node_id: String) -> bool:
	if can_buy(node_id) != "":
		return false
	profile["dna"] = dna() - int(node(node_id).get("cost", 0))
	var owned: Array = profile.get("nodes", [])
	owned.append(node_id)
	profile["nodes"] = owned
	save_profile()
	changed.emit()
	return true

## Product of every owned node's "mods" (multiplicative, same keys as Sim.mod()).
func meta_mods() -> Dictionary:
	var out := {}
	for id in profile.get("nodes", []):
		var m: Dictionary = node(str(id)).get("mods", {})
		for k in m:
			out[k] = float(out.get(k, 1.0)) * float(m[k])
	return out

## Sum of every owned node's "start" bonus for `key` ("biomass", "genes").
func start_bonus(key: String) -> float:
	var s := 0.0
	for id in profile.get("nodes", []):
		s += float(node(str(id)).get("start", {}).get(key, 0.0))
	return s

func max_organ_level() -> int:
	var lv := int(genome.get("base_max_level", 2))
	for id in profile.get("nodes", []):
		lv = maxi(lv, int(node(str(id)).get("max_level", 0)))
	return lv

func dna_gain() -> float:
	var g := 1.0
	for id in profile.get("nodes", []):
		g *= float(node(str(id)).get("dna_gain", 1.0))
	return g

## Organs marked "locked" in organs.json need the genome node that unlocks them.
func organ_unlocked(def_id: String) -> bool:
	if not bool(Defs.organ(def_id).get("locked", false)):
		return true
	for id in profile.get("nodes", []):
		if str(node(str(id)).get("unlock", "")) == def_id:
			return true
	return false

## Genome node that unlocks an organ ("" if none).
func unlock_node_for(def_id: String) -> String:
	for id in node_order:
		if str(nodes[id].get("unlock", "")) == def_id:
			return id
	return ""

# ------------------------------------------------------------------ campaign levels

func level(level_id: String) -> Dictionary:
	for l in levels:
		if str(l["id"]) == level_id:
			return l
	return {}

func level_index(level_id: String) -> int:
	for i in levels.size():
		if str(levels[i]["id"]) == level_id:
			return i
	return -1

func level_record(level_id: String) -> Dictionary:
	return (profile.get("levels", {}) as Dictionary).get(level_id, {})

func level_won(level_id: String) -> bool:
	return int(level_record(level_id).get("won", 0)) > 0

func level_stars(level_id: String) -> int:
	return int(level_record(level_id).get("stars", 0))

func level_unlocked(level_id: String) -> bool:
	var l := level(level_id)
	if l.is_empty():
		return false
	for r in l.get("requires", []):
		if not level_won(str(r)):
			return false
	return true

## First level that is unlocked but not yet won (or the last one when everything is won).
func next_level_id() -> String:
	for l in levels:
		var id := str(l["id"])
		if not bool(l.get("side", false)) and level_unlocked(id) and not level_won(id):
			return id
	for l in levels:
		var id2 := str(l["id"])
		if level_unlocked(id2) and not level_won(id2):
			return id2
	return str(levels[levels.size() - 1]["id"]) if not levels.is_empty() else ""

func stars_for(heart_ratio: float) -> int:
	var th: Array = campaign.get("stars_hp", [0.0, 0.5, 0.85])
	var s := 0
	for t in th:
		if heart_ratio >= float(t):
			s += 1
	return s

## Book a finished level. Returns {"dna", "stars", "new_stars", "first", "victory"}.
func record_result(level_id: String, victory: bool, heart_ratio: float, waves_done: int) -> Dictionary:
	var l := level(level_id)
	var rec: Dictionary = level_record(level_id).duplicate()
	var res := {"dna": 0, "stars": 0, "new_stars": 0, "first": false, "victory": victory, "level": level_id}
	var gain := 0.0
	if victory:
		var stars := stars_for(heart_ratio)
		var prev := int(rec.get("stars", 0))
		res["stars"] = stars
		res["new_stars"] = maxi(0, stars - prev)
		res["first"] = int(rec.get("won", 0)) == 0
		gain = float(l.get("reward", 3))
		if res["first"]:
			gain += float(l.get("first_bonus", 0))
		gain += float(res["new_stars"]) * float(campaign.get("star_bonus", 1))
		rec["won"] = int(rec.get("won", 0)) + 1
		rec["stars"] = maxi(prev, stars)
	else:
		gain = floor(float(waves_done) * float(campaign.get("defeat_dna_per_wave", 0.5)))
		rec["lost"] = int(rec.get("lost", 0)) + 1
	rec["best_wave"] = maxi(int(rec.get("best_wave", 0)), waves_done)
	var dna_won := int(round(gain * dna_gain()))
	res["dna"] = dna_won
	var all_levels: Dictionary = profile.get("levels", {})
	all_levels[level_id] = rec
	profile["levels"] = all_levels
	profile["dna"] = dna() + dna_won
	profile["dna_total"] = int(profile.get("dna_total", 0)) + dna_won
	save_profile()
	changed.emit()
	return res

## Endless runs pay a little DNA too: one per three waves survived.
func record_endless(waves_done: int) -> Dictionary:
	var dna_won := int(round(floor(float(waves_done) / 3.0) * dna_gain()))
	profile["dna"] = dna() + dna_won
	profile["dna_total"] = int(profile.get("dna_total", 0)) + dna_won
	profile["endless_best"] = maxi(int(profile.get("endless_best", 0)), waves_done)
	save_profile()
	changed.emit()
	return {"dna": dna_won, "victory": false, "level": "", "stars": 0, "new_stars": 0, "first": false}
