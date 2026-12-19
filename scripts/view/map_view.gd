class_name MapView
extends Node2D
## Draws the whole map with one shader (shaders/map.gdshader) fed by three small data textures.

const MARGIN := 16

var sim: Sim
var show_grid := false
var hover_cell := Vector2i(-100, -100)

var _rect: ColorRect
var _mat: ShaderMaterial
var _color_tex: ImageTexture
var _mask_tex: ImageTexture
var _cell_tex: ImageTexture
var _cell_bytes := PackedByteArray()
var _tint := PackedFloat32Array()
var _grid_fade := 0.0
var _cells_dirty := true
var _tick_n := 0

## Cell data (vessels, stress, occupancy) is refreshed on changes and otherwise 5x per second.
func _on_tick() -> void:
	_tick_n += 1
	if _cells_dirty or _tick_n % 2 == 0:
		_cells_dirty = false
		refresh_cells()

const PEACH := Color(0.99, 0.82, 0.79)
const LAVENDER := Color(0.88, 0.80, 0.95)
const ROSE := Color(0.98, 0.72, 0.78)
const MINT := Color(0.82, 0.93, 0.90)
const WALL := Color(0.97, 0.93, 0.87)
const NECRO := Color(0.34, 0.22, 0.46)
const AMBER := Color(1.0, 0.84, 0.56)
const VOIDC := Color(0.06, 0.05, 0.12)

func setup(s: Sim) -> void:
	sim = s
	var g := sim.grid
	_rect = ColorRect.new()
	_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rect.position = -Vector2(MARGIN, MARGIN) * Grid.CELL
	_rect.size = Vector2(g.w + MARGIN * 2, g.h + MARGIN * 2) * Grid.CELL
	_mat = ShaderMaterial.new()
	_mat.shader = load("res://shaders/map.gdshader")
	_mat.set_shader_parameter("grid_size", Vector2(g.w, g.h))
	_mat.set_shader_parameter("margin", float(MARGIN))
	var tiles := {"tex_detail": "tissue_detail", "tex_nutrient": "nutrient", "tex_mould": "mould"}
	var have := true
	for uname in tiles:
		var path := "res://assets/textures/%s.png" % tiles[uname]
		if ResourceLoader.exists(path):
			_mat.set_shader_parameter(uname, load(path))
		else:
			have = false
	_mat.set_shader_parameter("use_tiles", 1.0 if have else 0.0)
	_rect.material = _mat
	add_child(_rect)
	var n := FastNoiseLite.new()
	n.seed = sim.seed_value + 5
	n.frequency = 0.06
	_tint.resize(g.w * g.h * 2)
	for y in g.h:
		for x in g.w:
			var i := y * g.w + x
			_tint[i * 2] = n.get_noise_2d(x, y) * 0.5 + 0.5
			_tint[i * 2 + 1] = n.get_noise_2d(x + 300, y - 200) * 0.5 + 0.5
	_cell_bytes.resize(g.w * g.h * 4)
	sim.tissue_changed.connect(refresh_tissue)
	sim.ticked.connect(_on_tick)
	sim.vessels_changed.connect(func(): _cells_dirty = true)
	sim.organ_added.connect(func(_o): _cells_dirty = true)
	sim.organ_removed.connect(func(_o, _d): _cells_dirty = true)
	sim.ability_used.connect(_on_ability_used)
	refresh_tissue()
	refresh_cells()

## Antibiotic: a mint front sweeps out from the heart through the whole vessel tree.
const WASH_LEN := 2.6
var _wash_t0 := -100.0

func _on_ability_used(id: String) -> void:
	if id == "antibiotic":
		_wash_t0 = Time.get_ticks_msec() / 1000.0

## The antibiotic wash as the shader gets it: x = seconds since use (-1 = none), y = flat mint
## tint 0..1 (reduced motion: no travelling front, the whole tree just tints and fades back).
## OrganLayer reads it too, so the vessel roots on organs wash together with their vessels.
func wash_look() -> Vector2:
	var ws: float = Time.get_ticks_msec() / 1000.0 - _wash_t0
	var washing: bool = ws >= 0.0 and ws < WASH_LEN
	if bool(Game.settings.get("reduced_motion", false)):
		return Vector2(-1.0, (1.0 - ws / WASH_LEN) * 0.6 if washing else 0.0)
	return Vector2(ws if washing else -1.0, 0.0)

## Stress of vessel cell i exactly as the shader shows it (load, or wear of a chewed vessel).
## OrganLayer tints a vessel root with it, so the root matches the vessel it grows from.
func shown_stress(i: int) -> float:
	var k: int = i * 4 + 3
	if i < 0 or k >= _cell_bytes.size():
		return 0.0
	return float(_cell_bytes[k]) / 100.0

func _process(delta: float) -> void:
	if sim == null:
		return
	_grid_fade = move_toward(_grid_fade, 1.0 if show_grid else 0.0, delta * 4.0)
	var motion := 0.25 if Game.settings.get("reduced_motion", false) else 1.0
	_mat.set_shader_parameter("time_s", Time.get_ticks_msec() / 1000.0)
	_mat.set_shader_parameter("beat_clock", sim.beat_clock)
	_mat.set_shader_parameter("show_grid", _grid_fade)
	_mat.set_shader_parameter("hover", Vector2(hover_cell))
	_mat.set_shader_parameter("motion", motion)
	_mat.set_shader_parameter("high_contrast", 1.0 if Game.settings.get("high_contrast", false) else 0.0)
	var wl: Vector2 = wash_look()
	_mat.set_shader_parameter("wash", wl.x)
	_mat.set_shader_parameter("wash_flat", wl.y)
	_preview_paused_edits()

## While the game is paused the sim does not tick, so nothing would redraw a vessel the player
## just built or a valve they just shut. Show the edit at once, with a scratch network for the
## blood distances; the sim rebuilds its own network on the first tick after the pause.
var _preview_net: VesselNetwork
var _paused_sig := 0

func _preview_paused_edits() -> void:
	var g: Grid = sim.grid
	if g == null or not sim.paused or sim.ended:
		_paused_sig = 0
		return
	if not (g.vessels_dirty or _cells_dirty):
		return
	var sig: int = hash(g.vessel) ^ (hash(g.valve_closed) * 31) ^ (hash(g.occupant) * 131)
	for o in sim.organs:
		if o != null and not o.enabled:
			sig = sig * 33 + int(o.id) + 1
	if sig == _paused_sig:
		return
	_paused_sig = sig
	if _preview_net == null:
		_preview_net = VesselNetwork.new()
	var was_dirty: bool = g.vessels_dirty
	_preview_net.rebuild(sim)
	g.vessels_dirty = was_dirty   # rebuild() clears the flag, but the sim has not rebuilt yet
	_refresh_cells_impl(_preview_net)

## Biome palettes: [main, second, accent, highlight]. Picked from the seed (tutorial = reef).
const BIOMES := {
	"reef": [Color(0.99, 0.82, 0.79), Color(0.88, 0.80, 0.95), Color(0.98, 0.72, 0.78), Color(0.82, 0.93, 0.90)],
	"lagoon": [Color(0.80, 0.94, 0.90), Color(0.78, 0.86, 0.97), Color(0.88, 0.82, 0.96), Color(0.94, 0.97, 0.88)],
	"dunes": [Color(1.0, 0.86, 0.74), Color(0.99, 0.80, 0.80), Color(0.96, 0.90, 0.80), Color(0.88, 0.86, 0.97)],
	# campaign-only palettes: a smoker's greyed tissue and a diabetic's candy-pale one
	"ash": [Color(0.86, 0.80, 0.82), Color(0.78, 0.76, 0.84), Color(0.85, 0.75, 0.77), Color(0.80, 0.82, 0.80)],
	"candy": [Color(1.0, 0.87, 0.93), Color(0.94, 0.88, 1.0), Color(1.0, 0.94, 0.87), Color(0.91, 0.97, 0.98)],
}
const BIOME_ORDER := ["reef", "lagoon", "dunes"]

static func biome_for(s: Sim) -> String:
	if s.mode == "tutorial":
		return "reef"
	var lb := str(s.level.get("biome", ""))
	if BIOMES.has(lb):
		return lb
	return BIOME_ORDER[s.seed_value % BIOME_ORDER.size()]

func _tissue_color(i: int, t: int) -> Color:
	var a := _tint[i * 2]
	var b := _tint[i * 2 + 1]
	var pal: Array = BIOMES[biome_for(sim)]
	var base: Color = pal[0].lerp(pal[1], smoothstep(0.3, 0.75, a)).lerp(pal[2], smoothstep(0.55, 0.9, b) * 0.6)
	base = base.lerp(pal[3], smoothstep(0.75, 0.95, a) * 0.5)
	match t:
		Grid.T_VOID:
			return VOIDC
		Grid.T_WALL:
			return WALL
		Grid.T_NECROTIC:
			return NECRO
		Grid.T_NUTRIENT:
			var amt := clampf(sim.grid.nutrient[i] / 400.0, 0.0, 1.0)
			return base.lerp(Color(0.85, 0.72, 0.62), 0.5).lerp(AMBER, amt)
	return base

func refresh_tissue() -> void:
	var _t0 := Time.get_ticks_usec()
	_refresh_tissue_impl()
	if Sim.PROFILE:
		Sim.prof["  map.refresh_tissue"] = int(Sim.prof.get("  map.refresh_tissue", 0)) + Time.get_ticks_usec() - _t0

var _last_tissue := PackedByteArray()
var _mask_bytes := PackedByteArray()

func _refresh_tissue_impl() -> void:
	var g := sim.grid
	# fast path: tissue types unchanged -> only infection / nutrient channels of the mask change
	if _mask_tex != null and g.tissue == _last_tissue and _mask_bytes.size() == g.w * g.h * 4:
		var mb := _mask_bytes
		for i in g.w * g.h:
			mb[i * 4 + 1] = int(clampf(g.infection[i], 0.0, 1.0) * 255.0)
			if g.tissue[i] == Grid.T_NUTRIENT:
				mb[i * 4 + 2] = int(clampf(g.nutrient[i] / 400.0, 0.0, 1.0) * 255.0)
		_mask_tex.update(Image.create_from_data(g.w, g.h, false, Image.FORMAT_RGBA8, mb))
		return
	_last_tissue = g.tissue.duplicate()
	var n := g.w * g.h
	var cb := PackedByteArray()
	cb.resize(n * 4)
	var mb := PackedByteArray()
	mb.resize(n * 4)
	var outside := _outer_void(g)
	for i in n:
		var t := g.tissue[i]
		var c := _tissue_color(i, t)
		cb[i * 4] = int(c.r * 255.0)
		cb[i * 4 + 1] = int(c.g * 255.0)
		cb[i * 4 + 2] = int(c.b * 255.0)
		# alpha 0 = air pocket enclosed by the body (drawn as a soft bubble, not as space)
		cb[i * 4 + 3] = 0 if (t == Grid.T_VOID and outside[i] == 0) else 255
		mb[i * 4] = 255 if t == Grid.T_WALL else 0
		mb[i * 4 + 1] = int(clampf(g.infection[i], 0.0, 1.0) * 255.0)
		mb[i * 4 + 2] = int(clampf(g.nutrient[i] / 400.0, 0.0, 1.0) * 255.0) if t == Grid.T_NUTRIENT else 0
		mb[i * 4 + 3] = 0 if t == Grid.T_VOID else 255
	_mask_bytes = mb
	var ci := Image.create_from_data(g.w, g.h, false, Image.FORMAT_RGBA8, cb)
	var mi := Image.create_from_data(g.w, g.h, false, Image.FORMAT_RGBA8, mb)
	if _color_tex == null:
		_color_tex = ImageTexture.create_from_image(ci)
		_mask_tex = ImageTexture.create_from_image(mi)
		_mat.set_shader_parameter("tex_color", _color_tex)
		_mat.set_shader_parameter("tex_mask", _mask_tex)
	else:
		_color_tex.update(ci)
		_mask_tex.update(mi)

## 1 for void cells connected to the map border (open space), 0 otherwise.
func _outer_void(g: Grid) -> PackedByteArray:
	var out := PackedByteArray()
	out.resize(g.w * g.h)
	var q := PackedInt32Array()
	for x in g.w:
		q.append(x)
		q.append((g.h - 1) * g.w + x)
	for y in g.h:
		q.append(y * g.w)
		q.append(y * g.w + g.w - 1)
	var head := 0
	while head < q.size():
		var i := q[head]
		head += 1
		if out[i] == 1 or g.tissue[i] != Grid.T_VOID:
			continue
		out[i] = 1
		var x := i % g.w
		var y := i / g.w
		if x > 0: q.append(i - 1)
		if x < g.w - 1: q.append(i + 1)
		if y > 0: q.append(i - g.w)
		if y < g.h - 1: q.append(i + g.w)
	return out

func refresh_cells() -> void:
	var _t0 := Time.get_ticks_usec()
	_refresh_cells_impl()
	if Sim.PROFILE:
		Sim.prof["  map.refresh_cells"] = int(Sim.prof.get("  map.refresh_cells", 0)) + Time.get_ticks_usec() - _t0

## net = the network to read blood distances from (default: the sim's own).
func _refresh_cells_impl(net: VesselNetwork = null) -> void:
	var g := sim.grid
	if net == null:
		net = sim.network
	if g == null or net == null:
		return
	var n := g.w * g.h
	var has_net := net.dist.size() == n
	var b := _cell_bytes
	# worn vessels warn before they burst: wear is written into the stress channel, so a
	# chewed / corroded vessel turns orange and flickers like an overloaded one
	var maxhp := {}   # vessel type -> max hp (looked up once per refresh)
	var vmod: float = sim.mod("vessel_hp")
	# sleeve ports (see OrganLayer.sprout_ports): bit 16 << k marks the direction k
	# (+x, -x, +y, -y) in which a vessel and an organ cell are joined by a visible sleeve
	var pb := {}
	for o in sim.organs:
		if o.has_role("wall") or (not o.is_heart() and o.num("flow") <= 0.0):
			continue
		for pair in OrganLayer.sprout_ports(o, g):
			var oc: Vector2i = pair[0]
			var d: Vector2i = pair[1]
			var oi := g.idx(oc)
			var vi := g.idx(oc + d)
			pb[oi] = int(pb.get(oi, 0)) | (16 << _dir_k(d))
			pb[vi] = int(pb.get(vi, 0)) | (16 << _dir_k(-d))
	var heart_id: int = sim.heart.id if sim.heart != null else -2
	var seen_valves := {}
	for i in n:
		var r := g.tissue[i] | int(pb.get(i, 0))
		var oid := g.occupant[i]
		if oid != -1:
			var o = sim.organ_by_id.get(oid)
			if o != null and (o.is_heart() or o.num("flow") > 0.0):
				r |= 8
		var v := g.vessel[i]
		var k := i * 4
		b[k] = r
		var gb: int = v | (g.valve_closed[i] << 2)
		if v != Grid.V_NONE and has_net:
			var d := net.dist[i]
			b[k + 2] = 255 if d < 0 else mini(d, 254)
			var st: float = net.stress[i]
			if v == Grid.V_VALVE:
				seen_valves[i] = true
				var vi: Array = _valve_info(g, net, i, heart_id)
				gb |= int(vi[1]) << 7
				if g.valve_closed[i] == 1:
					# a closed valve has no network distance: mark which arms still have blood
					# (G bits 3-6) and give it a virtual distance so the pulse runs up to the gate
					gb |= int(vi[0]) << 3
					b[k + 2] = mini(int(vi[2]) + 1, 254) if int(vi[0]) != 0 else 255
					st = 0.0
			if not maxhp.has(v):
				maxhp[v] = maxf(1.0, Defs.num(Defs.vessel(VesselNetwork.vessel_key(v)), "hp", 60.0) * vmod)
			var dmg: float = 1.0 - g.vessel_hp[i] / float(maxhp[v])
			if dmg > 0.35:
				st = maxf(st, 0.9 + 0.7 * dmg)
			b[k + 3] = clampi(int(st * 100.0), 0, 255)
		elif has_net and (r & 8) != 0:
			# organ cell with blood: its network distance lets the pulse run on into the organ
			var od: int = 0 if oid == heart_id else net.dist[i]
			b[k + 2] = 255 if od < 0 else mini(od, 254)
			b[k + 3] = 0
		else:
			b[k + 2] = 255
			b[k + 3] = 0
		b[k + 1] = gb
	for vk in _valve_up.keys():
		if not seen_valves.has(vk):
			_valve_up.erase(vk)
	_sync_valves(g, seen_valves)
	var img := Image.create_from_data(g.w, g.h, false, Image.FORMAT_RGBA8, b)
	if _cell_tex == null:
		_cell_tex = ImageTexture.create_from_image(img)
		_mat.set_shader_parameter("tex_cell", _cell_tex)
	else:
		_cell_tex.update(img)

## Valve flow axis: idx -> 1 when the upstream arm is -x / -y (bit 7 of G), remembered so a valve
## cut off from the heart keeps the direction it had.
var _valve_up := {}

## For valve cell i: [wet mask (closed valve: arms with blood, bit k = Grid.DIRS[k]),
## upstream-is-negative bit, smallest network distance among the wet neighbours].
func _valve_info(g: Grid, net: VesselNetwork, i: int, heart_id: int) -> Array:
	var c := g.cell_of(i)
	var my: int = net.dist[i]
	var wm := 0
	var up := 0
	var best := 1 << 20
	for kk in 4:
		var nc: Vector2i = c + Grid.DIRS[kk]
		if not g.in_bounds(nc):
			continue
		var ni := g.idx(nc)
		var nd: int = net.dist[ni]
		if g.vessel[ni] == Grid.V_NONE and g.occupant[ni] != -1 and g.occupant[ni] == heart_id:
			nd = 0
		if nd < 0:
			continue
		wm |= 1 << kk
		best = mini(best, nd)
		if my >= 0 and nd == my - 1:
			up |= 1 << kk
	if my < 0:
		up = wm
	# straight axis: the upstream end is the one arm of the pair that is upstream / wet
	var neg := -1
	if (up & 3) == 1 or (up & 12) == 4:
		neg = 0
	elif (up & 3) == 2 or (up & 12) == 8:
		neg = 1
	if neg < 0:
		neg = int(_valve_up.get(i, 0))
	_valve_up[i] = neg
	return [wm, neg, best]

# ---------------------------------------------------------------- valve open / close animation
## idx -> openness (1 = open, 0 = closed) eased toward the valve's state; the shader reads it from
## tex_valve, which is only re-uploaded while a valve is moving.
var _valve_open := {}
var _valve_bytes := PackedByteArray()
var _valve_tex: ImageTexture
const VALVE_TIME := 0.32

func _sync_valves(g: Grid, valves: Dictionary) -> void:
	var changed := false
	for vk in _valve_open.keys():
		if not valves.has(vk):
			_valve_open.erase(vk)
			changed = true
	for vk in valves:
		if not _valve_open.has(vk):
			# a new valve appears in its state, no animation
			_valve_open[vk] = 0.0 if g.valve_closed[int(vk)] == 1 else 1.0
			changed = true
	if changed or _valve_tex == null:
		_upload_valves(g)

func _animate_valves(g: Grid, delta: float) -> void:
	if _valve_open.is_empty():
		return
	var moved := false
	for vk in _valve_open.keys():
		var i := int(vk)
		if i < 0 or i >= g.valve_closed.size():
			continue
		var target: float = 0.0 if g.valve_closed[i] == 1 else 1.0
		var cur: float = float(_valve_open[vk])
		if cur != target:
			_valve_open[vk] = move_toward(cur, target, delta / VALVE_TIME)
			moved = true
	if moved:
		_upload_valves(g)

func _upload_valves(g: Grid) -> void:
	var n := g.w * g.h
	if _valve_bytes.size() != n:
		_valve_bytes.resize(n)
	_valve_bytes.fill(255)
	for vk in _valve_open:
		var i := int(vk)
		if i >= 0 and i < n:
			# eased so the leaflets settle softly at both ends
			var x: float = float(_valve_open[vk])
			_valve_bytes[i] = int(round(smoothstep(0.0, 1.0, x) * 255.0))
	var img := Image.create_from_data(g.w, g.h, false, Image.FORMAT_R8, _valve_bytes)
	if _valve_tex == null:
		_valve_tex = ImageTexture.create_from_image(img)
		_mat.set_shader_parameter("tex_valve", _valve_tex)
	else:
		_valve_tex.update(img)

static func _dir_k(d: Vector2i) -> int:
	if d.x > 0:
		return 0
	if d.x < 0:
		return 1
	return 2 if d.y > 0 else 3
