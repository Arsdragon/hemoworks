class_name CodexPanel
extends PanelContainer
## In-game encyclopedia (owner: agent "codex").
## Five tabs (organs / enemies / mutations / mechanics / art), a scrollable list on
## the left and a rich detail view on the right. Opened from the main menu.
## Keyboard: Esc closes, Tab switches between the tab bar and the list,
## arrows move the selection, Enter confirms, PgUp/PgDn jump through the list.

signal closed

const MUT_DATA := "res://data/mutations.json"
const ORGAN_DIR := "res://assets/sprites/organs/"
const ENEMY_DIR := "res://assets/sprites/enemies/"

const GOOD_WHEN_UP := [
	"vessel_capacity", "vessel_hp", "heart_output", "heart_range",
	"o2_out", "glucose_out", "biomass_out", "toxin_filter", "regen", "organ_hp",
	"lymph_rate", "nutrient_drain", "turret_damage", "turret_rate", "turret_range",
]

const MECHANICS := ["vessels", "pressure", "oxygen", "glucose", "toxins", "infection", "mould", "abilities", "genes",
	"diseases", "synergy", "upgrades", "genome", "elites"]

const STAT_ORDER := [
	"cost", "size", "hp", "flow", "flow_out", "capacity",
	"o2_use", "o2_out", "glucose_use", "glucose_out", "biomass_out",
	"toxin_out", "toxin_filter", "range", "damage", "cooldown",
	"pulse_damage", "pulse_range", "falloff", "radius", "boost",
	"repair_radius", "repair_rate", "filter_radius", "cleanse_radius",
	"kill_rate", "heal", "regen", "drain", "shot_glucose",
	"projectile_speed", "glucose_per_hp", "hotkey",
]

const ENEMY_STATS := ["hp", "speed", "damage", "attack_rate", "biomass_drop"]

const CELL_STATS := ["range", "radius", "repair_radius", "filter_radius", "cleanse_radius", "falloff", "pulse_range"]
const BLOOD_STATS := ["flow", "flow_out", "capacity"]
const PER_S_STATS := [
	"o2_use", "o2_out", "glucose_use", "glucose_out", "biomass_out",
	"toxin_out", "toxin_filter", "drain", "heal", "regen",
	"repair_rate", "kill_rate", "attack_rate",
]
const INT_STATS := ["hp", "damage", "pulse_damage", "cost", "biomass_drop"]

const TABS := ["CX_TAB_ORGANS", "CX_TAB_ENEMIES", "CX_TAB_MUTATIONS", "CX_TAB_MECHANICS", "ARK_TAB"]
const Reader := preload("res://scripts/ui/atlas_reader.gd")
const ATLAS_TAB := 4
const MECH_ICON := {
	"vessels": "vessel", "pressure": "pump", "oxygen": "oxygen", "glucose": "glucose",
	"toxins": "toxin", "infection": "pathogen", "mould": "mould", "abilities": "antibiotic",
	"genes": "mutagen", "diseases": "plaque", "synergy": "heart_seal", "upgrades": "stem_cell",
	"genome": "dna", "elites": "mite_armor",
}
const ENTITY_CHAPTER := {
	"heart": 0, "lung": 1, "gut": 2, "liver": 3, "membrane": 4, "mast_cell": 5,
	"antibody_gland": 6, "lymph_node": 7, "nerve_node": 8, "stem_cell": 9,
	"pump": 10, "macrophage": 11, "complement": 12, "spleen": 13, "nk_cell": 14,
}
const FOE_CHAPTER := {"spore_mite": 0, "driller": 1, "phage": 2, "spore_mother": 3, "spore_sac": 4, "tumor": 5}
const VESSEL_CHAPTER := {"vessel": 0, "artery": 1, "valve": 2}
const Catalog = preload("res://scripts/ui/art_catalogue.gd")
const ModelLab := preload("res://scripts/ui/model_lab.gd")
var _lab: ModelLab
const Gallery = preload("res://scripts/ui/art_gallery.gd")
var _gallery: Gallery
var _gallery_state: Dictionary = {}
var _reader: Reader
var _atlas: Array = []
var _start_page := 0
var _hint: Label


## Small code-drawn pictogram used for list rows and detail headers.
## Either paints a Texture2D (real sprite) or one of the procedural glyphs.
class Glyph extends Control:
	var kind: String = "organ"
	var tint: Color = UITheme.ACCENT
	var texture: Texture2D = null

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if size.x <= 1.0 or size.y <= 1.0:
			return
		var c: Vector2 = size * 0.5
		var r: float = minf(size.x, size.y) * 0.34
		if texture != null:
			var side: float = minf(size.x, size.y) * 0.92
			var rect := Rect2(c - Vector2.ONE * side * 0.5, Vector2.ONE * side)
			draw_texture_rect(texture, rect, false, Color.WHITE)
			return
		match kind:
			"heart":
				_draw_heart(c, r, tint)
			"vessel":
				_draw_tube(c, r, tint, 3.0, false)
			"artery":
				_draw_tube(c, r, tint, 6.0, true)
			"valve":
				_draw_tube(c, r, tint, 3.0, false)
				draw_line(c + Vector2(-r * 0.34, -r * 0.64), c, tint.lightened(0.25), 2.0, true)
				draw_line(c, c + Vector2(r * 0.34, -r * 0.64), tint.lightened(0.25), 2.0, true)
			"enemy":
				_draw_virus(c, r, tint)
			"gene":
				_draw_helix(c, r, tint)
			"vessels":
				_draw_branch(c, r, tint)
			"pressure":
				_draw_pressure(c, r, tint)
			"oxygen":
				_draw_bubbles(c, r, tint)
			"glucose":
				_draw_hex(c, r, tint)
			"toxins":
				_draw_drop(c, r, tint)
			"infection":
				_draw_virus(c, r, tint)
			"mould":
				_draw_mould(c, r, tint)
			"abilities":
				_draw_flame(c, r, tint)
			"genes", "genome":
				_draw_helix(c, r, tint)
			"diseases":
				_draw_mould(c, r, tint)
			"elites":
				_draw_virus(c, r, tint)
			"synergy":
				_draw_bubbles(c, r, tint)
			"upgrades":
				_draw_pressure(c, r, tint)
			_:
				_draw_blob(c, r, tint)

	func _draw_tube(c: Vector2, r: float, col: Color, width: float, shiny: bool) -> void:
		draw_circle(c, r * 1.16, Color(col, 0.12))
		var a: Vector2 = c + Vector2(-r, 0.0)
		var b: Vector2 = c + Vector2(r, 0.0)
		draw_line(a, b, col, width, true)
		draw_circle(a, width * 0.6, col)
		draw_circle(b, width * 0.6, col)
		draw_line(c + Vector2(-r * 0.55, -width * 0.22), c + Vector2(r * 0.55, -width * 0.22),
			Color(1.0, 1.0, 1.0, 0.42), maxf(1.0, width * 0.18), true)
		if shiny:
			draw_circle(c, r * 0.34, Color(col, 0.24))

	func _draw_heart(c: Vector2, r: float, col: Color) -> void:
		var pts := PackedVector2Array()
		var steps := 40
		for i in steps + 1:
			var t: float = TAU * float(i) / float(steps)
			var x: float = 16.0 * pow(sin(t), 3.0)
			var y: float = -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
			pts.append(c + Vector2(x, y) * (r / 17.0))
		draw_colored_polygon(pts, Color(col, 0.30))
		draw_polyline(pts, col, 2.0, true)

	func _draw_virus(c: Vector2, r: float, col: Color) -> void:
		draw_circle(c, r * 0.72, Color(col, 0.26))
		draw_arc(c, r * 0.72, 0.0, TAU, 28, col, 1.8, true)
		for i in 8:
			var a: float = TAU * float(i) / 8.0
			var dir := Vector2(cos(a), sin(a))
			draw_line(c + dir * r * 0.7, c + dir * r * 1.08, col, 1.8, true)
			draw_circle(c + dir * r * 1.08, r * 0.1, col)
		draw_circle(c + Vector2(-r * 0.2, -r * 0.2), r * 0.13, col.lightened(0.3))

	func _draw_helix(c: Vector2, r: float, col: Color) -> void:
		var pa := PackedVector2Array()
		var pb := PackedVector2Array()
		var n := 18
		for i in n:
			var t: float = float(i) / float(n - 1)
			var s: float = sin(t * TAU * 1.35)
			var y: float = c.y - r + t * r * 2.0
			pa.append(Vector2(c.x + s * r * 0.5, y))
			pb.append(Vector2(c.x - s * r * 0.5, y))
		draw_polyline(pa, col, 2.0, true)
		draw_polyline(pb, col.lightened(0.2), 2.0, true)
		for k in 3:
			var t2: float = (float(k) + 0.5) / 3.0
			var s2: float = sin(t2 * TAU * 1.35)
			var y2: float = c.y - r + t2 * r * 2.0
			draw_line(Vector2(c.x + s2 * r * 0.5, y2), Vector2(c.x - s2 * r * 0.5, y2),
				Color(col, 0.55), 1.4, true)

	func _draw_branch(c: Vector2, r: float, col: Color) -> void:
		var trunk_a: Vector2 = c + Vector2(-r * 1.1, r * 0.35)
		var trunk_b: Vector2 = c + Vector2(r * 1.1, r * 0.35)
		draw_line(trunk_a, trunk_b, col, 4.0, true)
		draw_circle(trunk_a, 3.0, col)
		draw_circle(trunk_b, 3.0, col)
		var up: Vector2 = c + Vector2(0.0, -r * 1.05)
		var left: Vector2 = c + Vector2(-r * 0.55, -r * 0.2)
		var right: Vector2 = c + Vector2(r * 0.55, -r * 0.2)
		draw_line(c, up, col, 3.4, true)
		draw_line(c, left, Color(col, 0.8), 3.0, true)
		draw_line(c, right, Color(col, 0.8), 3.0, true)
		draw_circle(up, 3.4, col)
		draw_circle(left, 2.8, Color(col, 0.85))
		draw_circle(right, 2.8, Color(col, 0.85))
		draw_circle(c, 3.2, col.lightened(0.3))

	func _draw_pressure(c: Vector2, r: float, col: Color) -> void:
		_draw_tube(c, r, col, 6.0, true)
		for i in 2:
			var rr: float = r * (1.25 + 0.42 * float(i))
			draw_arc(c, rr, -PI * 0.35, PI * 0.35, 14, Color(col, 0.5 - 0.16 * float(i)), 1.8, true)

	func _draw_bubbles(c: Vector2, r: float, col: Color) -> void:
		draw_circle(c + Vector2(-r * 0.4, r * 0.25), r * 0.58, Color(col, 0.22))
		draw_arc(c + Vector2(-r * 0.4, r * 0.25), r * 0.58, 0.0, TAU, 28, col, 1.8, true)
		draw_circle(c + Vector2(r * 0.55, -r * 0.35), r * 0.3, Color(col, 0.3))
		draw_arc(c + Vector2(r * 0.55, -r * 0.35), r * 0.3, 0.0, TAU, 20, col, 1.6, true)
		draw_circle(c + Vector2(r * 0.62, r * 0.62), r * 0.17, col)
		draw_circle(c + Vector2(-r * 0.9, -r * 0.55), r * 0.12, Color(col, 0.8))

	func _draw_hex(c: Vector2, r: float, col: Color) -> void:
		var pts := PackedVector2Array()
		for i in 6:
			var a: float = -PI * 0.5 + TAU * float(i) / 6.0
			pts.append(c + Vector2(cos(a), sin(a)) * r)
		draw_colored_polygon(pts, Color(col, 0.26))
		draw_polyline(pts, col, 2.0, true)
		draw_circle(c, r * 0.25, col.lightened(0.25))

	func _draw_drop(c: Vector2, r: float, col: Color) -> void:
		var pts := PackedVector2Array([
			c + Vector2(0.0, -r * 1.15),
			c + Vector2(r * 0.82, r * 0.1),
			c + Vector2(r * 0.46, r * 0.82),
			c + Vector2(-r * 0.46, r * 0.82),
			c + Vector2(-r * 0.82, r * 0.1),
			c + Vector2(0.0, -r * 1.15),
		])
		draw_colored_polygon(pts, Color(col, 0.28))
		draw_polyline(pts, col, 2.0, true)
		draw_circle(c + Vector2(0.0, r * 0.2), r * 0.16, col)

	func _draw_mould(c: Vector2, r: float, col: Color) -> void:
		draw_circle(c + Vector2(-r * 0.38, r * 0.2), r * 0.55, Color(col, 0.3))
		draw_circle(c + Vector2(r * 0.42, r * 0.05), r * 0.45, Color(col, 0.34))
		draw_circle(c + Vector2(0.0, -r * 0.45), r * 0.4, Color(col, 0.3))
		draw_arc(c + Vector2(-r * 0.38, r * 0.2), r * 0.55, 0.0, TAU, 24, col, 1.4, true)
		draw_arc(c + Vector2(r * 0.42, r * 0.05), r * 0.45, 0.0, TAU, 24, col, 1.4, true)
		draw_circle(c + Vector2(-r * 0.2, -r * 0.7), r * 0.1, col)
		draw_circle(c + Vector2(r * 0.75, r * 0.5), r * 0.09, col)

	func _draw_flame(c: Vector2, r: float, col: Color) -> void:
		var pts := PackedVector2Array([
			c + Vector2(0.0, -r * 1.2),
			c + Vector2(r * 0.62, -r * 0.22),
			c + Vector2(r * 0.46, r * 0.62),
			c + Vector2(0.0, r * 0.95),
			c + Vector2(-r * 0.46, r * 0.62),
			c + Vector2(-r * 0.62, -r * 0.22),
		])
		draw_colored_polygon(pts, Color(col, 0.35))
		draw_polyline(pts, col, 2.0, true)
		var core := PackedVector2Array([
			c + Vector2(0.06 * r, -r * 0.42),
			c + Vector2(r * 0.3, r * 0.18),
			c + Vector2(0.0, r * 0.55),
			c + Vector2(-r * 0.26, r * 0.12),
		])
		draw_colored_polygon(core, Color(1.0, 0.95, 0.76, 0.85))

	func _draw_blob(c: Vector2, r: float, col: Color) -> void:
		draw_circle(c, r * 1.05, Color(col, 0.18))
		draw_circle(c, r * 0.78, Color(col, 0.75))
		draw_circle(c + Vector2(-r * 0.22, -r * 0.24), r * 0.24, Color(1.0, 1.0, 1.0, 0.5))


## The tab bar: an accent bar with a soft glow under the active tab, sliding between tabs.
class TabRow extends HBoxContainer:
	var ind_x := 0.0
	var ind_w := 0.0
	var active := 0
	var _tw: Tween

	func _ready() -> void:
		sort_children.connect(_snap)

	func _tab_rect(i: int) -> Rect2:
		var kids := get_children()
		if i < 0 or i >= kids.size():
			return Rect2()
		var c := kids[i] as Control
		return Rect2(c.position, c.size) if c != null else Rect2()

	## After layout (resize, language): the bar sits under the active tab at once.
	func _snap() -> void:
		if _tw != null and _tw.is_valid():
			return
		var r := _tab_rect(active)
		ind_x = r.position.x
		ind_w = r.size.x
		queue_redraw()

	func slide_to(i: int) -> void:
		active = i
		var r := _tab_rect(i)
		if _tw != null and _tw.is_valid():
			_tw.kill()
		if UIMotion.reduced() or ind_w <= 0.0:
			_tw = null
			ind_x = r.position.x
			ind_w = r.size.x
			queue_redraw()
			return
		var set_ind := func(v: Vector2) -> void:
			ind_x = v.x
			ind_w = v.y
			queue_redraw()
		_tw = create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		_tw.tween_method(set_ind, Vector2(ind_x, ind_w), Vector2(r.position.x, r.size.x), 0.2) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	func _draw() -> void:
		if ind_w <= 0.0:
			return
		# in the gap under the tabs (the buttons cover the row itself)
		var y: float = size.y + 4.0
		var r := Rect2(ind_x + 6.0, y, maxf(0.0, ind_w - 12.0), 3.0)
		draw_rect(r.grow_individual(4.0, 4.5, 4.0, 4.5), Color(UITheme.ACCENT, 0.07))
		draw_rect(r.grow_individual(2.0, 2.5, 2.0, 2.5), Color(UITheme.ACCENT, 0.14))
		draw_rect(r, UITheme.ACCENT)


var _tab := 0
var _zone := "tabs"            # "tabs" | "list"
var _sel_index := 0
var _tab_memory := {}          # tab index -> last selected entry id

var _organs: Array = []        # [{id, def, vessel}]
var _enemies: Array = []       # [{id, def}]
var _branches: Array = []      # branch dicts from mutations.json
var _muts: Dictionary = {}
var _mut_by_branch := {}
var _mech_ids: Array = []
var _items: Array = []         # current tab: [{type:"header"|"entry", ...}]

var _tab_buttons: Array = []
var _tab_row: TabRow
var _entry_buttons: Array = []
var _list_box: VBoxContainer
var _list_scroll: ScrollContainer
var _detail_box: VBoxContainer
var _detail_scroll: ScrollContainer

var _ui_scale := 1.0
var _last_hover_ms := 0


func _ready() -> void:
	theme = UITheme.get_theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	_load_data()
	_build()
	if not Loc.language_changed.is_connected(_on_language_changed):
		Loc.language_changed.connect(_on_language_changed)


func _exit_tree() -> void:
	if Loc.language_changed.is_connected(_on_language_changed):
		Loc.language_changed.disconnect(_on_language_changed)


func focus_first() -> void:
	_zone = "tabs"
	_refresh_styles()
	grab_focus()


# ------------------------------------------------------------------ data

func _load_data() -> void:
	_atlas = Catalog.chapters()
	_organs = []
	_enemies = []
	_branches = []
	_muts = {}
	_mut_by_branch = {}
	_mech_ids = MECHANICS.duplicate()

	var heart: Dictionary = Defs.organ("heart")
	if not heart.is_empty():
		_organs.append({"id": "heart", "def": heart, "vessel": false})
	var order: Array = Defs.organ_order
	for raw_id in order:
		var oid := str(raw_id)
		if oid == "heart":
			continue
		var od: Dictionary = Defs.organ(oid)
		if od.is_empty():
			continue
		_organs.append({"id": oid, "def": od, "vessel": false})
	for vid in ["vessel", "artery", "valve"]:
		var vd: Dictionary = Defs.vessel(str(vid))
		if vd.is_empty():
			continue
		_organs.append({"id": str(vid), "def": vd, "vessel": true})

	var eids: Array = Defs.enemies.keys()
	for raw_eid in eids:
		var eid := str(raw_eid)
		var ed: Dictionary = Defs.enemy(eid)
		if ed.is_empty():
			continue
		_enemies.append({"id": eid, "def": ed})

	_muts = Defs.mutations.duplicate(true)
	if FileAccess.file_exists(MUT_DATA):
		var raw = JSON.parse_string(FileAccess.get_file_as_string(MUT_DATA))
		if typeof(raw) == TYPE_DICTIONARY:
			var root: Dictionary = raw
			var branch_list = root.get("branches", [])
			if typeof(branch_list) == TYPE_ARRAY:
				for b in branch_list:
					if typeof(b) == TYPE_DICTIONARY:
						var bd: Dictionary = b
						_branches.append(bd)
			var mut_list = root.get("mutations", {})
			if _muts.is_empty() and typeof(mut_list) == TYPE_DICTIONARY:
				_muts = (mut_list as Dictionary).duplicate(true)

	if _branches.is_empty():
		var seen := {}
		for raw_mid in _muts:
			var md: Dictionary = _mut(str(raw_mid))
			var bid := str(md.get("branch", "other"))
			if seen.has(bid):
				continue
			seen[bid] = true
			_branches.append({
				"id": bid,
				"name_ru": bid,
				"name_en": bid,
				"color": "#7fe3c8",
			})

	for b in _branches:
		var bd2: Dictionary = b
		var bid2 := str(bd2.get("id", ""))
		var ids: Array = []
		for raw_mid2 in _muts:
			var md2: Dictionary = _mut(str(raw_mid2))
			if str(md2.get("branch", "")) == bid2:
				ids.append(str(raw_mid2))
		ids.sort_custom(_tier_first)
		_mut_by_branch[bid2] = ids


func _tier_first(a, b) -> bool:
	return int(_mut(str(a)).get("tier", 1)) < int(_mut(str(b)).get("tier", 1))


func _mut(id: String) -> Dictionary:
	var raw = _muts.get(id, {})
	if typeof(raw) == TYPE_DICTIONARY:
		return raw
	return {}


func _branch_color(bid: String) -> Color:
	for b in _branches:
		var bd: Dictionary = b
		if str(bd.get("id", "")) == bid:
			return Defs.color(bd, "color", UITheme.ACCENT)
	return UITheme.ACCENT


func _branch_name(bid: String) -> String:
	for b in _branches:
		var bd: Dictionary = b
		if str(bd.get("id", "")) == bid:
			return Loc.field(bd, "name")
	return bid


func _organ_texture(id: String, d: Dictionary) -> Texture2D:
	var spr := str(d.get("sprite", id))
	if not ArkArt.classic() and ArkArt.sculpt(spr) != null:
		return ArkArt.sculpt(spr)
	var path := ORGAN_DIR + spr + ".png"
	if not ResourceLoader.exists(path):
		return null
	var res = load(path)
	if res is Texture2D:
		return res as Texture2D
	return null


func _enemy_texture(id: String) -> Texture2D:
	if not ArkArt.classic() and ArkArt.sculpt(id) != null:
		return ArkArt.sculpt(id)
	var path := ENEMY_DIR + id + ".png"
	if not ResourceLoader.exists(path):
		return null
	var res = load(path)
	if res is Texture2D:
		return res as Texture2D
	return null


func _mech_tint(id: String) -> Color:
	match id:
		"vessels", "pressure":
			return UITheme.PINK
		"oxygen":
			return UITheme.O2
		"glucose":
			return UITheme.GLUCOSE
		"toxins":
			return UITheme.TOXIN
		"infection":
			return Color(0.78, 0.6, 0.98)
		"mould":
			return Color(0.62, 0.46, 0.84)
		"abilities":
			return Color(1.0, 0.62, 0.5)
		"genes", "genome":
			return UITheme.ACCENT
		"diseases":
			return Color(1.0, 0.5, 0.62)
		"elites":
			return Color(0.82, 0.86, 0.95)
		"synergy":
			return UITheme.AMBER
		"upgrades":
			return UITheme.GOOD
	return UITheme.ACCENT


# ------------------------------------------------------------------ ui build

func _px(v: float) -> float:
	return v * _ui_scale


func _fs(base: int) -> int:
	return maxi(11, int(round(float(base) * _ui_scale)))


func _build() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_tab_buttons = []
	_entry_buttons = []

	var vp: Vector2 = get_viewport_rect().size
	_ui_scale = clampf(vp.x / 1600.0, 0.78, 1.2)
	custom_minimum_size = Vector2(
		clampf(vp.x * 0.914, 1070.0, 1510.0),
		clampf(vp.y * 0.925, 720.0, 916.0))

	add_theme_stylebox_override("panel", UITheme.window_box(int(_px(20)), UITheme.ACCENT))
	if get_node_or_null("MonitorBreath") == null:
		MonitorBox.animate(self)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", int(_px(20)))
	margin.add_theme_constant_override("margin_right", int(_px(20)))
	margin.add_theme_constant_override("margin_top", int(_px(16)))
	margin.add_theme_constant_override("margin_bottom", int(_px(14)))
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", int(_px(10)))
	margin.add_child(root)

	# Header: title + close
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", int(_px(12)))
	root.add_child(header)

	# the shared window title and the one close key
	header.add_child(UITheme.window_title(Loc.t("CX_TITLE"), _fs(28)))
	header.add_child(UITheme.close_key(_on_close))

	# Tab bar
	var tab_row := TabRow.new()
	tab_row.active = _tab
	tab_row.add_theme_constant_override("separation", int(_px(8)))
	root.add_child(tab_row)
	_tab_row = tab_row
	for i in TABS.size():
		var b := Button.new()
		b.text = Loc.t(TABS[i])
		b.custom_minimum_size = Vector2(0, _px(44))
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_override("font", ArkArt.font(700))
		b.add_theme_font_size_override("font_size", _fs(18))
		b.pressed.connect(_on_tab_pressed.bind(i))
		b.mouse_entered.connect(_hover_sfx)
		tab_row.add_child(b)
		_tab_buttons.append(b)

	var sep := ColorRect.new()
	sep.color = Color(UITheme.BORDER, 0.6)
	sep.custom_minimum_size = Vector2(0, 2)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(sep)

	# Body: list + detail
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", int(_px(14)))
	root.add_child(body)

	var left_panel := PanelContainer.new()
	left_panel.custom_minimum_size = Vector2(_px(360), 0)
	left_panel.size_flags_horizontal = Control.SIZE_FILL
	left_panel.add_theme_stylebox_override("panel",
		UITheme.sbox(Color(UITheme.BG_LIGHT, 0.5), 14, Color(UITheme.BORDER, 0.4), 1, int(_px(8))))
	body.add_child(left_panel)

	_list_scroll = ScrollContainer.new()
	_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_panel.add_child(_list_scroll)

	_list_box = VBoxContainer.new()
	_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_box.add_theme_constant_override("separation", int(_px(3)))
	_list_scroll.add_child(_list_box)

	var right_panel := PanelContainer.new()
	right_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.add_theme_stylebox_override("panel",
		UITheme.sbox(Color(UITheme.BG_LIGHT, 0.72), 14, Color(UITheme.BORDER, 0.45), 1, int(_px(14))))
	body.add_child(right_panel)

	_detail_scroll = ScrollContainer.new()
	_detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_panel.add_child(_detail_scroll)

	_detail_box = VBoxContainer.new()
	_detail_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_box.add_theme_constant_override("separation", int(_px(12)))
	_detail_scroll.add_child(_detail_box)

	var hint := Label.new()
	_hint = hint
	hint.text = TouchGestures.phrase("CX_HINT")
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", _fs(13))
	hint.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	root.add_child(hint)

	_build_list()
	_build_detail()
	_refresh_styles()


func _build_list() -> void:
	if _list_box == null:
		return
	for c in _list_box.get_children():
		_list_box.remove_child(c)
		c.queue_free()
	_entry_buttons = []
	_build_items()

	var wanted := str(_tab_memory.get(_tab, ""))
	var first := -1
	for i in _items.size():
		var item: Dictionary = _items[i]
		if str(item.get("type", "")) == "header":
			var h := Label.new()
			h.text = str(item.get("name", "")).to_upper()
			h.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			h.custom_minimum_size = Vector2(0, _px(26))
			h.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
			h.mouse_filter = Control.MOUSE_FILTER_IGNORE
			h.add_theme_font_override("font", ArkArt.font(800))
			h.add_theme_font_size_override("font_size", _fs(13))
			h.add_theme_color_override("font_color", Color(item.get("color", UITheme.TEXT_DIM), 0.92))
			_list_box.add_child(h)
			continue
		var b := _make_entry_button(i, item)
		_list_box.add_child(b)
		_entry_buttons.append({"index": i, "button": b})
		if first < 0:
			first = i

	var sel: int = first
	if wanted != "":
		for e in _entry_buttons:
			var idx: int = int(e["index"])
			if str(_items[idx].get("id", "")) == wanted:
				sel = idx
				break
	if _entry_buttons.is_empty():
		sel = -1
	_sel_index = sel
	_refresh_styles()
	_scroll_to_selected.call_deferred()


func _make_entry_button(index: int, item: Dictionary) -> Button:
	var b := Button.new()
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(0, _px(46))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pressed.connect(_on_entry_pressed.bind(index))
	b.mouse_entered.connect(_hover_sfx)

	var hb := HBoxContainer.new()
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_theme_constant_override("separation", int(_px(9)))
	b.add_child(hb)
	hb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = _px(8)
	hb.offset_right = -_px(8)
	hb.offset_top = _px(4)
	hb.offset_bottom = -_px(4)

	var icon := Glyph.new()
	icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	icon.kind = str(item.get("glyph", "organ"))
	icon.tint = item.get("tint", UITheme.ACCENT)
	var tex = item.get("texture", null)
	if tex is Texture2D:
		icon.texture = tex as Texture2D
	icon.custom_minimum_size = Vector2(_px(36), _px(36))
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(icon)

	var name_l := Label.new()
	name_l.text = str(item.get("name", ""))
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_l.add_theme_font_override("font", ArkArt.font(600))
	name_l.add_theme_font_size_override("font_size", _fs(15))
	name_l.add_theme_color_override("font_color", UITheme.TEXT)
	hb.add_child(name_l)

	var chevron := Label.new()
	chevron.text = "›"
	chevron.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	chevron.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chevron.add_theme_font_size_override("font_size", _fs(17))
	chevron.add_theme_color_override("font_color", Color(UITheme.TEXT_DIM, 0.55))
	hb.add_child(chevron)
	return b


func _build_items() -> void:
	_items = []
	match _tab:
		0:
			_items.append({"type": "header", "name": Loc.t("CX_SECTION_ORGANS"), "color": UITheme.ACCENT})
			for raw in _organs:
				var o: Dictionary = raw
				if bool(o.get("vessel", false)):
					continue
				_items.append(_organ_item(o))
			_items.append({"type": "header", "name": Loc.t("CX_SECTION_VESSELS"), "color": UITheme.PINK})
			for raw2 in _organs:
				var o2: Dictionary = raw2
				if not bool(o2.get("vessel", false)):
					continue
				_items.append(_organ_item(o2))
		1:
			for raw3 in _enemies:
				var e: Dictionary = raw3
				var eid := str(e.get("id", ""))
				var ed: Dictionary = e.get("def", {})
				_items.append({
					"type": "entry",
					"id": eid,
					"kind": "enemy",
					"glyph": "enemy",
					"name": Loc.field(ed, "name"),
					"tint": Defs.color(ed, "color", Color(0.72, 0.56, 0.96)),
					"texture": _enemy_texture(eid),
					"def": ed,
				})
		2:
			for raw_b in _branches:
				var bd: Dictionary = raw_b
				var bid := str(bd.get("id", ""))
				var bc := _branch_color(bid)
				_items.append({"type": "header", "name": Loc.field(bd, "name"), "color": bc})
				var ids: Array = _mut_by_branch.get(bid, [])
				for raw_mid in ids:
					var mid := str(raw_mid)
					var md: Dictionary = _mut(mid)
					_items.append({
						"type": "entry",
						"id": mid,
						"kind": "gene",
						"glyph": "gene",
						"name": Loc.field(md, "name"),
						"tint": bc,
						"texture": ArkArt.icon(str(ArkArt.MUTATIONS.get(mid, "mutagen"))),
						"branch": bid,
						"def": md,
					})
		3:
			for raw_a in _mech_ids:
				var aid := str(raw_a)
				_items.append({
					"type": "entry",
					"id": aid,
					"kind": "article",
					"glyph": aid,
					"name": Loc.t("CX_ART_" + aid.to_upper() + "_TITLE"),
					"tint": _mech_tint(aid),
					"texture": ArkArt.icon(str(MECH_ICON.get(aid, ""))),
				})
		ATLAS_TAB:
			for i in _atlas.size():
				var group: Dictionary = _atlas[i]
				_items.append({
					"type": "entry", "id": "chapter_%d" % i, "kind": "plates",
					"glyph": "gene", "name": Loc.field(group, "name"),
					"tint": ArkArt.AQUA, "texture": ArkArt.icon(str(group.get("icon", "dna"))),
					"plates": group.get("plates", []),
				})


func _organ_item(o: Dictionary) -> Dictionary:
	var oid := str(o.get("id", ""))
	var d: Dictionary = o.get("def", {})
	var vessel := bool(o.get("vessel", false))
	return {
		"type": "entry",
		"id": oid,
		"kind": "vessel" if vessel else "organ",
		"glyph": oid if vessel else "organ",
		"name": Loc.field(d, "name"),
		"tint": Defs.color(d, "color", UITheme.PINK),
		"texture": (ArkArt.icon(oid) if ArkArt.classic() else ArkArt.sculpt(oid)) if vessel else _organ_texture(oid, d),
		"vessel": vessel,
		"def": d,
	}


# ------------------------------------------------------------------ detail

func _current_item() -> Dictionary:
	if _sel_index < 0 or _sel_index >= _items.size():
		return {}
	var item: Dictionary = _items[_sel_index]
	if str(item.get("type", "")) != "entry":
		return {}
	return item


func _build_detail() -> void:
	if _detail_box == null:
		return
	_reader = null
	_hint.text = TouchGestures.phrase("ARK_ATLAS_HINT" if _tab == ATLAS_TAB else "CX_HINT")
	for c in _detail_box.get_children():
		_detail_box.remove_child(c)
		c.queue_free()
	if _detail_scroll != null:
		_detail_scroll.scroll_vertical = 0

	var item := _current_item()
	if item.is_empty():
		var empty := Label.new()
		empty.text = Loc.t("CX_EMPTY")
		empty.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		_detail_box.add_child(empty)
		return

	var kind := str(item.get("kind", "organ"))
	if kind == "organ" or kind == "vessel":
		_build_organ_detail(item)
	elif kind == "enemy":
		_build_enemy_detail(item)
	elif kind == "gene":
		_build_mutation_detail(item)
	elif kind == "article":
		_build_article_detail(item)
	elif kind == "plates":
		_reader = Reader.new()
		_detail_box.add_child(_reader)
		_reader.setup(item["plates"], _start_page, 443.0 if TouchGestures.enabled() else 453.0)
		_reader.browse.connect(_open_gallery)
		_start_page = 0
	# the new page fades in instead of snapping (alpha only: it lives in a ScrollContainer)
	UIMotion.refresh(_detail_box)


func _build_organ_detail(item: Dictionary) -> void:
	var d: Dictionary = item.get("def", {})
	var vessel := str(item.get("kind", "")) == "vessel"
	var sub := Loc.t("CX_KIND_VESSEL") if vessel else Loc.t("CX_KIND_ORGAN")
	_add_header(item, sub, str(d.get("hotkey", "")))
	_add_description(Loc.field(d, "desc"))
	_add_stats(d, STAT_ORDER)


func _build_enemy_detail(item: Dictionary) -> void:
	var d: Dictionary = item.get("def", {})
	_add_header(item, Loc.t("CX_KIND_ENEMY"), "")
	_add_description(Loc.field(d, "desc"))
	_add_stats(d, ENEMY_STATS)
	var behav := str(d.get("behaviour", "walker"))
	_add_text_panel(Loc.t("CX_BEHAV_TITLE"), Loc.t("CX_BEHAV_" + behav.to_upper()), item.get("tint", UITheme.PINK))


func _build_mutation_detail(item: Dictionary) -> void:
	var mid := str(item.get("id", ""))
	var d: Dictionary = _mut(mid)
	var bid := str(d.get("branch", ""))
	var bc := _branch_color(bid)
	var tier := int(d.get("tier", 1))
	var cost := int(d.get("cost", 1))
	_add_header(item, Loc.t("CX_MUT_SUB", [_branch_name(bid), tier]), "")
	_add_description(Loc.field(d, "desc"))
	_add_simple_line(Loc.t("CX_MUT_COST", [cost]), UITheme.GLUCOSE)
	_add_effects(d, bc)
	var reqs = d.get("requires", [])
	if typeof(reqs) == TYPE_ARRAY and (reqs as Array).size() > 0:
		var names := PackedStringArray()
		for raw in reqs:
			names.append(Loc.field(_mut(str(raw)), "name"))
		_add_simple_line(Loc.t("CX_MUT_REQUIRES", [", ".join(names)]), UITheme.TEXT_DIM)
	else:
		_add_simple_line(Loc.t("CX_MUT_REQUIRES_NONE"), UITheme.TEXT_DIM)


func _build_article_detail(item: Dictionary) -> void:
	var aid := str(item.get("id", ""))
	_add_header(item, Loc.t("CX_KIND_ARTICLE"), "")
	_add_description(TouchGestures.phrase("CX_ART_" + aid.to_upper()))


func _add_header(item: Dictionary, sub: String, hotkey: String) -> void:
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", int(_px(16)))
	_detail_box.add_child(hb)

	var icon := Glyph.new()
	icon.kind = str(item.get("glyph", "organ"))
	icon.tint = item.get("tint", UITheme.ACCENT)
	var tex = item.get("texture", null)
	if tex is Texture2D:
		icon.texture = tex as Texture2D
	icon.custom_minimum_size = Vector2(_px(142), _px(142))
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hb.add_child(icon)

	var vb := VBoxContainer.new()
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", int(_px(4)))
	hb.add_child(vb)

	var name_l := Label.new()
	name_l.text = str(item.get("name", ""))
	name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_l.add_theme_font_override("font", ArkArt.font(800))
	name_l.add_theme_font_size_override("font_size", _fs(25))
	name_l.add_theme_color_override("font_color", UITheme.TEXT)
	vb.add_child(name_l)

	var sub_text := sub
	if hotkey != "" and not TouchGestures.enabled():
		sub_text += "  ·  " + Loc.t("CX_HOTKEY_CHIP", [hotkey])
	var sub_l := Label.new()
	sub_l.text = sub_text
	sub_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub_l.add_theme_font_size_override("font_size", _fs(14))
	sub_l.add_theme_color_override("font_color", Color(item.get("tint", UITheme.ACCENT), 0.95))
	vb.add_child(sub_l)


	var id := str(item.get("id", ""))
	var chapter := 3 if ENTITY_CHAPTER.has(id) else (4 if FOE_CHAPTER.has(id) else (5 if VESSEL_CHAPTER.has(id) else -1))
	if chapter >= 0:
		var page := int(ENTITY_CHAPTER.get(id, FOE_CHAPTER.get(id, VESSEL_CHAPTER.get(id, 0))))
		var link := Button.new()
		link.text = Loc.t("ARK_ATLAS_OPEN")
		link.focus_mode = Control.FOCUS_NONE
		link.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		link.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		link.add_theme_font_size_override("font_size", 16)
		link.pressed.connect(open_atlas.bind(chapter, page))
		UITheme.animate_key(link)
		var links := VBoxContainer.new()
		links.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		links.add_theme_constant_override("separation", 9)
		hb.add_child(links)
		if ModelLab.available(id):
			var view := Button.new()
			view.name = "OpenModel"
			view.text = Loc.t("LAB_OPEN")
			view.focus_mode = Control.FOCUS_NONE
			view.add_theme_font_size_override("font_size", 17)
			view.custom_minimum_size = Vector2(158, 53)
			view.pressed.connect(open_model.bind(id))
			UITheme.animate_key(view)
			links.add_child(view)
		link.size_flags_horizontal = Control.SIZE_FILL
		link.custom_minimum_size.y = 48
		links.add_child(link)


func open_model(id: String) -> void:
	if _lab != null or not ModelLab.available(id):
		return
	_lab = ModelLab.new()
	add_child(_lab)
	_lab.dismissed.connect(func() -> void: _lab = null)
	_lab.setup(id)


func _open_gallery(number: int) -> void:
	if _gallery != null:
		return
	_gallery = Gallery.new()
	add_child(_gallery)
	_gallery.setup(number, _gallery_state)
	_gallery.picked.connect(_choose_plate)
	_gallery.dismissed.connect(_remember_gallery)


func _remember_gallery() -> void:
	_gallery_state = _gallery.state()
	_gallery = null


func _choose_plate(group: int, pos: int) -> void:
	_remember_gallery()
	open_atlas(group, pos)


func open_atlas(chapter: int = 0, page: int = 0, full: bool = false) -> void:
	if _atlas.is_empty():
		return
	var group := clampi(chapter, 0, _atlas.size() - 1)
	_tab_memory[ATLAS_TAB] = "chapter_%d" % group
	_start_page = page
	if _tab == ATLAS_TAB:
		_select_index(group)
	else:
		_on_tab_pressed(ATLAS_TAB)
	_zone = "list"
	_refresh_styles()
	_scroll_to_selected.call_deferred()
	if full and _reader != null:
		_reader.enlarge()


func _add_description(text: String) -> void:
	if text == "":
		return
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", _fs(16))
	l.add_theme_color_override("font_color", UITheme.TEXT)
	l.add_theme_constant_override("line_spacing", int(_px(4)))
	_detail_box.add_child(l)


func _add_stats(d: Dictionary, keys: Array) -> void:
	var present: Array = []
	for raw in keys:
		var key := str(raw)
		if d.has(key) and not (typeof(d[key]) in [TYPE_INT, TYPE_FLOAT] and float(d[key]) == 0.0 and key != "cost"):
			present.append(key)
	if present.is_empty():
		return

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel",
		UITheme.sbox(Color(UITheme.BG, 0.5), 12, Color(UITheme.BORDER, 0.35), 1, int(_px(12))))
	_detail_box.add_child(panel)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", int(_px(26)))
	grid.add_theme_constant_override("v_separation", int(_px(5)))
	panel.add_child(grid)

	for raw_key in present:
		var key := str(raw_key)
		var k := Label.new()
		k.text = Loc.t("CX_STAT_HEART_RANGE") if (key == "range" and str(d.get("role", "")) == "heart") else _stat_label(key)
		k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		k.add_theme_font_size_override("font_size", _fs(15))
		k.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		grid.add_child(k)

		var v := Label.new()
		v.text = _stat_value(key, d[key])
		v.custom_minimum_size = Vector2(_px(96), 0)
		v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		v.add_theme_font_override("font", ArkArt.font(700))
		v.add_theme_font_size_override("font_size", _fs(15))
		v.add_theme_color_override("font_color", UITheme.TEXT)
		grid.add_child(v)


func _add_text_panel(title: String, text: String, tint: Color) -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel",
		UITheme.sbox(Color(tint, 0.12), 12, Color(tint, 0.45), 1, int(_px(12))))
	_detail_box.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", int(_px(4)))
	panel.add_child(vb)

	var t := Label.new()
	t.text = title.to_upper()
	t.add_theme_font_override("font", ArkArt.font(800))
	t.add_theme_font_size_override("font_size", _fs(13))
	t.add_theme_color_override("font_color", tint)
	vb.add_child(t)

	var body := Label.new()
	body.text = text
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", _fs(15))
	body.add_theme_color_override("font_color", UITheme.TEXT)
	vb.add_child(body)


func _add_simple_line(text: String, color: Color) -> void:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", _fs(14))
	l.add_theme_color_override("font_color", color)
	_detail_box.add_child(l)


func _add_effects(d: Dictionary, bc: Color) -> void:
	var eff = d.get("effects", {})
	if typeof(eff) != TYPE_DICTIONARY:
		return
	var effects: Dictionary = eff
	if effects.is_empty():
		return

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel",
		UITheme.sbox(Color(bc, 0.08), 12, Color(bc, 0.32), 1, int(_px(12))))
	_detail_box.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", int(_px(4)))
	panel.add_child(vb)

	var title := Label.new()
	title.text = Loc.t("CX_EFFECTS_TITLE").to_upper()
	title.add_theme_font_override("font", ArkArt.font(800))
	title.add_theme_font_size_override("font_size", _fs(13))
	title.add_theme_color_override("font_color", bc.lightened(0.2))
	vb.add_child(title)

	for raw_key in effects:
		var key := str(raw_key)
		var mod := float(effects[raw_key])
		var row := Label.new()
		row.text = _mod_label(key) + "   " + _pct(mod)
		row.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_theme_font_size_override("font_size", _fs(14))
		row.add_theme_color_override("font_color", _effect_color(key, mod))
		vb.add_child(row)


# ------------------------------------------------------------------ formatting

func _stat_label(key: String) -> String:
	return Loc.t("CX_STAT_" + key.to_upper())


func _stat_value(key: String, raw) -> String:
	if key == "size":
		if typeof(raw) == TYPE_ARRAY:
			var arr: Array = raw
			if arr.size() >= 2:
				return "%d × %d" % [int(arr[0]), int(arr[1])]
		return str(raw)
	if key == "hotkey":
		return str(raw)
	if key == "boost":
		return "+%d%%" % int(round(float(raw) * 100.0))
	if key == "speed" or key == "projectile_speed":
		return "%d %s" % [int(round(float(raw))), Loc.t("CX_UNIT_PX_S")]
	# numbers for people: no trailing ".0", and the unit is not the stat's own noun again
	if key == "cost" and float(raw) <= 0.0:
		return Loc.t("UIP_COST_FREE")
	if CELL_STATS.has(key):
		return "%s %s" % [UITheme.trim_num(float(raw), 1), Loc.t("CX_UNIT_CELLS")]
	if key == "cooldown":
		return "%s %s" % [UITheme.trim_num(float(raw), 2), Loc.t("CX_UNIT_SEC")]
	if BLOOD_STATS.has(key):
		return "%s %s" % [UITheme.trim_num(float(raw), 1), Loc.t("CX_UNIT_BLOOD")]
	if key == "shot_glucose":
		return UITheme.trim_num(float(raw), 2)
	if key == "glucose_per_hp":
		return UITheme.trim_num(float(raw), 3)
	if PER_S_STATS.has(key):
		return "%s %s" % [UITheme.trim_num(float(raw), 2), Loc.t("CX_UNIT_PER_S")]
	if INT_STATS.has(key):
		return str(int(round(float(raw))))
	if typeof(raw) == TYPE_FLOAT:
		return UITheme.trim_num(float(raw), 2)
	return str(raw)


func _mod_label(key: String) -> String:
	var wanted := "MK_" + key.to_upper()
	var text := Loc.t(wanted)
	if text == wanted:
		return key.capitalize()
	return text


func _pct(m: float) -> String:
	var p: int = int(round((m - 1.0) * 100.0))
	if p >= 0:
		return "+" + str(p) + "%"
	return str(p) + "%"


func _effect_color(key: String, m: float) -> Color:
	if is_zero_approx(m - 1.0):
		return UITheme.TEXT_DIM
	var up_good: bool = GOOD_WHEN_UP.has(key)
	var good: bool = (m > 1.0 and up_good) or (m < 1.0 and not up_good)
	return UITheme.GOOD if good else UITheme.BAD


# ------------------------------------------------------------------ styles

func _apply_tab_style(i: int) -> void:
	if i < 0 or i >= _tab_buttons.size():
		return
	var b: Button = _tab_buttons[i]
	var active: bool = i == _tab
	var focused: bool = _zone == "tabs" and active
	var bg: Color = UITheme.ACCENT.darkened(0.58) if active else UITheme.BG_LIGHT
	var border: Color = UITheme.ACCENT if active else Color(UITheme.BORDER, 0.5)
	var width: int = 2 if active else 1
	if focused:
		border = UITheme.PINK
		width = 2
	b.add_theme_stylebox_override("normal", UITheme.kbox(bg, 12, border, width, 8))
	b.add_theme_stylebox_override("hover",
		UITheme.kbox(bg.lightened(0.10), 12, border.lightened(0.12), width, 8))
	b.add_theme_stylebox_override("pressed",
		UITheme.kbox(UITheme.ACCENT.darkened(0.5), 12, UITheme.ACCENT, 2, 8))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_color_override("font_color", UITheme.TEXT if active else UITheme.TEXT_DIM)
	b.add_theme_color_override("font_hover_color", UITheme.TEXT)
	b.add_theme_color_override("font_pressed_color", UITheme.TEXT)


func _apply_entry_style(entry: Dictionary) -> void:
	var b: Button = entry["button"]
	if not is_instance_valid(b):
		return
	var idx: int = int(entry["index"])
	var selected: bool = idx == _sel_index
	var focused: bool = _zone == "list" and selected
	var bg := Color(0.0, 0.0, 0.0, 0.0)
	var border := Color(0.0, 0.0, 0.0, 0.0)
	var width := 0
	if selected:
		bg = Color(UITheme.ACCENT, 0.14)
		border = Color(UITheme.ACCENT, 0.62)
		width = 1
	if focused:
		border = UITheme.PINK
		width = 2
	b.add_theme_stylebox_override("normal", UITheme.kbox(bg, 10, border, width, 5))
	b.add_theme_stylebox_override("hover",
		UITheme.kbox(Color(UITheme.ACCENT, 0.10), 10, Color(UITheme.ACCENT, 0.4), 1, 5))
	b.add_theme_stylebox_override("pressed",
		UITheme.kbox(Color(UITheme.ACCENT, 0.2), 10, UITheme.ACCENT, 1, 5))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())


func _refresh_styles() -> void:
	for i in _tab_buttons.size():
		_apply_tab_style(i)
	for entry in _entry_buttons:
		_apply_entry_style(entry)


# ------------------------------------------------------------------ interaction

func _on_tab_pressed(index: int) -> void:
	if index < 0 or index >= _tab_buttons.size():
		return
	if index == _tab:
		_zone = "tabs"
		_refresh_styles()
		return
	_tab = index
	_zone = "tabs"
	Audio.play_sfx("click")
	if _tab_row != null:
		_tab_row.slide_to(index)
	_build_list()
	_build_detail()
	_stagger_list()


## The rows of a newly opened tab fade in one after another (the first 12; alpha only).
func _stagger_list() -> void:
	if _list_box == null or UIMotion.reduced():
		return
	var tw := create_tween().set_parallel().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	var n := 0
	for c in _list_box.get_children():
		if n >= 12:
			break
		var ci := c as CanvasItem
		if ci == null:
			continue
		ci.modulate.a = 0.0
		tw.tween_property(ci, "modulate:a", 1.0, 0.16).set_delay(0.02 * float(n))
		n += 1
	if n == 0:
		tw.kill()


func _on_entry_pressed(index: int) -> void:
	if index < 0 or index >= _items.size():
		return
	var item: Dictionary = _items[index]
	if str(item.get("type", "")) != "entry":
		return
	_zone = "list"
	_select_index(index)
	Audio.play_sfx("click")


func _select_index(index: int) -> void:
	if index < 0 or index >= _items.size():
		return
	_sel_index = index
	var item: Dictionary = _items[index]
	_tab_memory[_tab] = str(item.get("id", ""))
	_refresh_styles()
	_build_detail()
	_scroll_to_selected()


func _scroll_to_selected() -> void:
	if _sel_index < 0 or _list_scroll == null:
		return
	for entry in _entry_buttons:
		if int(entry["index"]) == _sel_index:
			var b: Button = entry["button"]
			if is_instance_valid(b):
				_list_scroll.ensure_control_visible(b)
			return


func _move_selection(step: int) -> void:
	if _items.is_empty():
		return
	var i := _sel_index
	var guard := 0
	while guard < _items.size() + 2:
		guard += 1
		i += step
		if i < 0 or i >= _items.size():
			return
		if str(_items[i].get("type", "")) == "entry":
			_select_index(i)
			Audio.play_sfx("hover")
			return


func _first_entry_index() -> int:
	for i in _items.size():
		if str(_items[i].get("type", "")) == "entry":
			return i
	return -1


func _last_entry_index() -> int:
	for i in range(_items.size() - 1, -1, -1):
		if str(_items[i].get("type", "")) == "entry":
			return i
	return -1


func _step_tab(delta: int) -> void:
	if _tab_buttons.is_empty():
		return
	var next: int = clampi(_tab + delta, 0, _tab_buttons.size() - 1)
	if next != _tab:
		_on_tab_pressed(next)


## No sound here: the main menu closes the window with UIMotion.close (panel_close, × and Esc alike).
func _on_close() -> void:
	closed.emit()


func _hover_sfx() -> void:
	var now := Time.get_ticks_msec()
	if now - _last_hover_ms >= 60:
		_last_hover_ms = now
		Audio.play_sfx("hover")


func _handled() -> void:
	# the panel may already be out of the tree (Esc closes it): get_viewport() is null then
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if _lab != null:
		return
	if key.keycode == KEY_M and _tab in [0, 1]:
		open_model(str(_current_item().get("id", "")))
		_handled()
		return
	if _gallery != null:
		if _gallery.handle_key(key):
			_handled()
		return
	if _reader != null:
		if key.keycode == KEY_F and (key.ctrl_pressed or key.meta_pressed) and _reader._zoom == null:
			_reader.open_gallery()
			if _gallery != null:
				_gallery.query.grab_focus()
				_gallery.query.select_all()
			_handled()
			return
		if _reader.handle_key(key.keycode):
			_handled()
			return
		if key.keycode in [KEY_ENTER, KEY_SPACE, KEY_KP_ENTER]:
			_reader.enlarge()
			_handled()
			return
	match key.keycode:
		KEY_ESCAPE:
			_handled()
			_on_close()
		KEY_TAB:
			_zone = "list" if _zone == "tabs" else "tabs"
			Audio.play_sfx("hover")
			_refresh_styles()
			if _zone == "list":
				_scroll_to_selected.call_deferred()
			_handled()
		KEY_UP:
			if _zone == "list":
				_move_selection(-1)
				_handled()
		KEY_DOWN:
			if _zone == "list":
				_move_selection(1)
			else:
				_zone = "list"
				_refresh_styles()
				_scroll_to_selected.call_deferred()
			_handled()
		KEY_LEFT:
			_step_tab(-1)
			_handled()
		KEY_RIGHT:
			_step_tab(1)
			_handled()
		KEY_HOME:
			if _zone == "list":
				var first := _first_entry_index()
				if first >= 0:
					_select_index(first)
			_handled()
		KEY_END:
			if _zone == "list":
				var last := _last_entry_index()
				if last >= 0:
					_select_index(last)
			_handled()
		KEY_PAGEUP:
			if _zone == "list":
				_move_selection(-5)
			_handled()
		KEY_PAGEDOWN:
			if _zone == "list":
				_move_selection(5)
			_handled()
		KEY_ENTER, KEY_KP_ENTER, KEY_SPACE:
			if _zone == "tabs":
				_zone = "list"
				_refresh_styles()
				_scroll_to_selected.call_deferred()
			_handled()


func _on_language_changed() -> void:
	if is_inside_tree():
		_build()
