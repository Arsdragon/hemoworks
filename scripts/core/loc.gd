extends Node
## Localization. Every *.json file in res://locale/ is merged at startup.
## File format: { "KEY": { "ru": "Текст", "en": "Text" }, ... }
## Use: Loc.t("KEY") or Loc.t("KEY_WITH_ARGS", [a, b]) -> "%s" placeholders.

signal language_changed

const LANGS := ["ru", "en"]
var lang := "ru"
var _table := {}

func _ready() -> void:
	_load_all()

func _load_all() -> void:
	_table.clear()
	var dir := DirAccess.open("res://locale")
	if dir == null:
		return
	for f in dir.get_files():
		if not f.ends_with(".json"):
			continue
		var txt := FileAccess.get_file_as_string("res://locale/" + f)
		var data = JSON.parse_string(txt)
		if typeof(data) != TYPE_DICTIONARY:
			push_error("Loc: bad json in " + f)
			continue
		for k in data:
			_table[k] = data[k]

func set_language(l: String) -> void:
	if l in LANGS and l != lang:
		lang = l
		language_changed.emit()

func t(key: String, args: Array = []) -> String:
	var e = _table.get(key)
	var s := key
	if typeof(e) == TYPE_DICTIONARY:
		s = str(e.get(lang, e.get("en", key)))
	if args.size() > 0:
		s = s % args
	return s

## Pick a localized field from a data dictionary: field "name" -> "name_ru"/"name_en".
func field(d: Dictionary, f: String) -> String:
	return str(d.get(f + "_" + lang, d.get(f + "_en", d.get(f, ""))))
