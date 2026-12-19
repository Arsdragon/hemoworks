extends Node
## Data definitions loaded from res://data/*.json. Balance lives in data, not in code.
## organs.json  : { "order": [ids...], "organs": { id: {...} }, "vessels": { id: {...} } }
## enemies.json : { "enemies": { id: {...} } }
## waves.json   : { "waves": [ {...}, ... ] }
## mutations.json: { "mutations": { id: {...} } }
## infection.json: blood-borne infection balance (doses, decay, breeding) and "flush": {...}

var organs := {}
var organ_order: Array = []
var vessels := {}
var enemies := {}
var waves: Array = []
var mutations := {}
var abilities := {}
var ability_order: Array = []
var infection := {}

func _ready() -> void:
	reload()

func reload() -> void:
	var o := _load("res://data/organs.json")
	organs = o.get("organs", {})
	organ_order = o.get("order", organs.keys())
	vessels = o.get("vessels", {})
	enemies = _load("res://data/enemies.json").get("enemies", {})
	waves = _load("res://data/waves.json").get("waves", [])
	mutations = _load("res://data/mutations.json").get("mutations", {})
	var ab := _load("res://data/abilities.json")
	abilities = ab.get("abilities", {})
	ability_order = ab.get("order", abilities.keys())
	infection = _load("res://data/infection.json")

func _load(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var data = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		push_error("Defs: cannot parse " + path)
		return {}
	return data

func organ(id: String) -> Dictionary:
	return organs.get(id, {})

func vessel(id: String) -> Dictionary:
	return vessels.get(id, {})

func enemy(id: String) -> Dictionary:
	return enemies.get(id, {})

## A number from data/infection.json.
func infection_num(key: String, default: float = 0.0) -> float:
	return num(infection, key, default)

## A number from the "flush" block of data/infection.json (the per-organ "Flush" action).
func flush_num(key: String, default: float = 0.0) -> float:
	var f = infection.get("flush", {})
	if typeof(f) != TYPE_DICTIONARY:
		return default
	return num(f, key, default)

## Number from a def with default.
static func num(d: Dictionary, key: String, default: float = 0.0) -> float:
	return float(d.get(key, default))

## Color from "#rrggbb" string in a def.
static func color(d: Dictionary, key: String = "color", default: Color = Color.WHITE) -> Color:
	var s = d.get(key, "")
	if typeof(s) == TYPE_STRING and s != "":
		return Color.from_string(s, default)
	return default
