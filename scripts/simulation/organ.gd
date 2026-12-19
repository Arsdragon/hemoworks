class_name Organ
extends RefCounted
## Runtime state of one placed organ. Definition data lives in `def` (from data/organs.json).

var id := 0
var def_id := ""
var def := {}
var cell := Vector2i.ZERO      # top-left cell of the footprint
var size := Vector2i.ONE
var hp := 100.0
var max_hp := 100.0

# --- filled by VesselNetwork / Sim every tick ---
var connected := false         # has a blood path to the heart
var dist := -1                 # vessel distance to the heart (-1 = none)
var pressure := 0.0            # 0..1 pressure factor at the best port
var delivery := 0.0            # 0..1 throughput factor (vessel overload throttles it)
var perfusion := 0.0           # 0..1 share of blood the organ actually gets
var efficiency := 0.0          # 0..1+ final work multiplier (perfusion, O2, toxins, boost...)
var boost := 1.0               # nerve node multiplier
var status: Array[String] = [] # problem keys for the inspector: "no_connection", "low_pressure", ...

# --- gameplay ---
var enabled := true            # player can switch an organ off (no upkeep, no output)
var infection := 0.0           # 0..1 blood-borne infection inside the organ
var cooldown := 0.0            # free timer for defense systems
var level := 1                 # in-run upgrade level (1..Sim.max_level): +30% work, +25% HP each
var data := {}                 # free per-system storage (e.g. "target", "spawn_t")

func setup(oid: int, did: String, d: Dictionary, at: Vector2i) -> void:
	id = oid
	def_id = did
	def = d
	cell = at
	var s = d.get("size", [1, 1])
	size = Vector2i(int(s[0]), int(s[1]))
	max_hp = float(d.get("hp", 100))
	hp = max_hp

## Work multiplier from the organ's upgrade level.
func level_mult() -> float:
	return 1.0 + 0.3 * float(level - 1)

func is_heart() -> bool:
	return def_id == "heart"

func has_role(r: String) -> bool:
	return str(def.get("role", "")) == r

func cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for y in size.y:
		for x in size.x:
			out.append(cell + Vector2i(x, y))
	return out

func contains(c: Vector2i) -> bool:
	return c.x >= cell.x and c.y >= cell.y and c.x < cell.x + size.x and c.y < cell.y + size.y

## Pixel center of the organ.
func center() -> Vector2:
	return Vector2(cell.x * Grid.CELL, cell.y * Grid.CELL) + Vector2(size) * Grid.CELL * 0.5

## Pixel rect of the footprint.
func rect() -> Rect2:
	return Rect2(Vector2(cell) * Grid.CELL, Vector2(size) * Grid.CELL)

## Cells orthogonally adjacent to the footprint (where vessels plug in).
func border_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for x in size.x:
		out.append(cell + Vector2i(x, -1))
		out.append(cell + Vector2i(x, size.y))
	for y in size.y:
		out.append(cell + Vector2i(-1, y))
		out.append(cell + Vector2i(size.x, y))
	return out

func num(key: String, default: float = 0.0) -> float:
	return float(def.get(key, default))

static var heart_dmg_log := {}  # DEBUG: caller -> total damage dealt to the heart

func damage(amount: float) -> void:
	if def_id == "heart" and amount > 0.0:
		var st := get_stack()
		if st.size() > 1:
			var k: String = "%s:%s" % [str(st[1]["source"]).get_file(), st[1]["function"]]
			heart_dmg_log[k] = float(heart_dmg_log.get(k, 0.0)) + amount
	hp = maxf(0.0, hp - amount)

func heal(amount: float) -> void:
	hp = minf(max_hp, hp + amount)

func to_save() -> Dictionary:
	return {"id": id, "def": def_id, "x": cell.x, "y": cell.y, "hp": hp, "enabled": enabled, "infection": infection, "data": data, "level": level}
