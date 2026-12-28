extends RefCounted
## Metadata only. Reference numbers are persistent IDs in the offline collection.
## They are deliberately not array indices (179 and 180 are not assigned).
static var _chapters: Array = []
static var _lookup := {}

static func chapters() -> Array:
	if _chapters.is_empty():
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/atlas.json"))
		if data is Array:
			_chapters = data
			for i in _chapters.size():
				var plates: Array = _chapters[i].plates
				for j in plates.size():
					_lookup[int(plates[j].id)] = Vector2i(i, j)
	return _chapters

static func count() -> int:
	chapters()
	return _lookup.size()

static func address(id: int) -> Vector2i:
	chapters()
	return _lookup.get(id, Vector2i(-1, -1))

static func plate(id: int) -> Dictionary:
	var p := address(id)
	return {} if p.x < 0 else _chapters[p.x].plates[p.y]

static func image(id: int, tiny: bool = false) -> Texture2D:
	var item := plate(id)
	var path := str(item.get("mini" if tiny else "path", ""))
	return load(path) if not path.is_empty() and ResourceLoader.exists(path) else null

static func caption(p: Dictionary) -> String:
	return "%s   ·   %03d" % [Loc.t("PLATES_" + str(p.get("kind", "picture")).to_upper()), int(p.get("id", 0))]

static func normalized(text: String) -> String:
	return text.strip_edges().to_lower().replace("ё", "е").replace("№", "").replace("#", "").replace("’", "'")

static func search(q: String, section: int = -1) -> Array[int]:
	var found: Array[int] = []
	chapters()
	var query := normalized(q)
	var terms := query.split(" ", false)
	for k in _lookup:
		var addr: Vector2i = _lookup[k]
		if section != -1 and addr.x != section:
			continue
		if query.is_valid_int():
			if int(query) == k:
				found.append(k)
			continue
		var c: Dictionary = _chapters[addr.x]
		var p: Dictionary = c.plates[addr.y]
		var title := normalized("%s %s %s %s %03d" % [p.name_ru, p.name_en, c.name_ru, c.name_en, k])
		var ok := true
		for term in terms:
			if not title.contains(term):
				ok = false
				break
		if ok:
			found.append(k)
	if section == -1:
		found.sort()
	return found
