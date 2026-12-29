class_name FxLayer
extends Node2D
## Lightweight effects: expanding rings, sparks, floating text, crystal shards, a viral dive,
## a pulse running along freshly drawn vessels, vessel tears, soft stains and drifting reef motes.
## Any system may call:
##   ring(pos, color, radius, life, width, delay)      burst(pos, color, count, speed, bias)
##   float_text(pos, text, color, tag, icon)            shards(pos, color, count, size)
##   dive(pos, color, dots, radius, life)               path_pulse(points, color, cells_per_s)
##   stain(pos, color, radius, life)                    tear(cell, dirs)
## Movement and scale are dropped under "reduced motion" (alpha only).

const MINT := Color(0.62, 1.0, 0.86)
const VESSEL_WALL := Color(0.92, 0.46, 0.56)
const VESSEL_LUMEN := Color(1.0, 0.68, 0.72)
const TEXT_OUTLINE := Color(0.12, 0.05, 0.16, 0.85)
const TEXT_SIZE := 16
const MOTES := 50
const MOTES_REDUCED := 15
const MOTE_MARGIN := 64.0
const MOTE_GLOW := [Color(0.55, 1.0, 0.88), Color(1.0, 0.6, 0.82), Color(1.0, 0.86, 0.55), Color(0.72, 0.7, 1.0)]

var sim: Sim
var _items: Array = []   # {"kind", "pos", "col", "t", "life", ...}
var _font: Font
var _soft: GradientTexture2D        # white radial blob: stains, mote halos
var _motes: Array = []              # [pos, radius, alpha, phase, speed, heading]
var _motes_reduced := false
var _infect_t := {}                 # organ id -> last dive time (throttle)

func setup(s: Sim) -> void:
	sim = s
	var view := get_parent().get_node_or_null("MapView") as MapView
	if view != null:
		var stage := preload("res://scripts/view/reef_stage.gd").new()
		add_child(stage)
		stage.setup(view, s)
	_font = UITheme.font(700)
	var gr := Gradient.new()
	gr.set_color(0, Color(1, 1, 1, 1))
	gr.set_color(1, Color(1, 1, 1, 0))
	gr.add_point(0.5, Color(1, 1, 1, 0.55))
	_soft = GradientTexture2D.new()
	_soft.gradient = gr
	_soft.fill = GradientTexture2D.FILL_RADIAL
	_soft.fill_from = Vector2(0.5, 0.5)
	_soft.fill_to = Vector2(1.0, 0.5)
	_soft.width = 64
	_soft.height = 64
	sim.vessel_ruptured.connect(_on_vessel_ruptured)
	sim.pathogen_killed.connect(func(p): ring(p, Color(0.7, 1.0, 0.75), 12.0))
	sim.organ_removed.connect(_on_organ_removed)
	sim.organ_infected.connect(_on_organ_infected)
	sim.ability_used.connect(_on_ability_used)

static func _reduced() -> bool:
	return UIMotion.reduced()

# ------------------------------------------------------------------ sim events

## A destroyed organ shatters into crystals and leaves a fading violet mark on the tissue;
## one removed by the player just closes with a small white ring.
func _on_organ_removed(o, destroyed: bool) -> void:
	_infect_t.erase(o.id)
	var c: Vector2 = o.center()
	var px: float = float(o.size.x) * Grid.CELL
	var col: Color = Defs.color(o.def, "color", Color(1.0, 0.7, 0.8))
	if destroyed:
		shards(c, col.lightened(0.2), 10 + 4 * o.size.x, px)
		ring(c, col, px * 0.9, 0.6, 3.0)
		ring(c, Color(1, 1, 1, 0.5), px * 0.6, 0.4)
		stain(c, Color(0.35, 0.2, 0.45, 0.25), px * 0.62, 4.0)
	else:
		ring(c, Color(1, 1, 1, 0.55), px * 0.55, 0.3)

## A vessel bursts: the torn ends pull back into the neighbours, coral droplets drift out
## and a soft leak mark stays for a moment (pastel, never gore).
func _on_vessel_ruptured(cell: Vector2i) -> void:
	var dirs: Array = []
	if sim != null and sim.grid != null:
		for d in Grid.DIRS:
			if sim.grid.get_vessel(cell + d) != Grid.V_NONE:
				dirs.append(Vector2(d))
	tear(cell, dirs)
	var p: Vector2 = Grid.cell_center(cell)
	burst(p, Color(1.0, 0.62, 0.68), 6, 0.4)
	stain(p, Color(0.95, 0.55, 0.62, 0.22), Grid.CELL * 0.7, 2.0)

## Germs sinking into an organ: the spiral dive, at most once per organ per second.
func _on_organ_infected(o) -> void:
	if o == null:
		return
	var now := Time.get_ticks_msec() / 1000.0
	if now - float(_infect_t.get(o.id, -10.0)) < 1.0:
		return
	_infect_t[o.id] = now
	dive(o.center(), Color(0.6, 0.35, 0.88), 8, float(o.size.x) * Grid.CELL * 0.45, 0.5)

func _on_ability_used(id: String) -> void:
	if sim == null or sim.heart == null:
		return
	var hc: Vector2 = sim.heart.center()
	if id == "antibiotic":
		ring(hc, Color(MINT, 0.8), 10.0 * Grid.CELL, 0.9, 5.0)
		for oid in sim.last_cured:
			var o = sim.organ_by_id.get(oid)
			if o != null:
				burst(o.center(), MINT, 6)
	elif id == "fever":
		ring(hc, Color(1.0, 0.6, 0.4, 0.6), 12.0 * Grid.CELL, 0.8, 5.0)
		ring(hc, Color(1.0, 0.78, 0.55, 0.45), 7.0 * Grid.CELL, 0.6, 3.0, 0.12)

# ------------------------------------------------------------------ public helpers

func ring(pos: Vector2, col: Color, radius: float = 24.0, life: float = 0.45, width: float = 2.5, delay: float = 0.0) -> void:
	_items.append({"kind": "ring", "pos": pos, "col": col, "t": -maxf(0.0, delay), "life": life, "r": radius, "w": width})

## Sparks flying out. speed scales their velocity, bias is added to it (e.g. Vector2(0, -60) = upward).
func burst(pos: Vector2, col: Color, count: int = 8, speed: float = 1.0, bias: Vector2 = Vector2.ZERO) -> void:
	for i in count:
		var a := randf() * TAU
		var v := Vector2(cos(a), sin(a)) * randf_range(40.0, 120.0) * speed + bias
		_items.append({"kind": "spark", "pos": pos, "col": col, "t": 0.0, "life": randf_range(0.35, 0.7), "vel": v, "r": randf_range(2.0, 4.0)})

## Floating text centred on `pos`: pops in, rises and fades. Items with the same non-empty `tag`
## close together merge their "+N" values instead of stacking. `icon` (alpha > 0) draws a small
## coloured dot before the text, like the build cost label.
func float_text(pos: Vector2, text: String, col: Color = Color.WHITE, tag: String = "", icon: Color = Color(0, 0, 0, 0)) -> void:
	var num := _plus_value(text)
	for it in _items:
		if it["kind"] != "text" or float(it["t"]) > 0.35 or Vector2(it["origin"]).distance_to(pos) > 40.0:
			continue
		if tag != "" and str(it.get("tag", "")) == tag and num > 0 and int(it.get("val", 0)) > 0:
			it["val"] = int(it["val"]) + num
			it["text"] = "+%d" % int(it["val"])
			it["t"] = minf(float(it["t"]), 0.05)
			return
		# the same message twice at once (two systems reporting one event): show it once
		if tag == "" and str(it["text"]) == text and float(it["t"]) < 0.12 and Vector2(it["origin"]).distance_to(pos) < 24.0:
			return
	_items.append({"kind": "text", "origin": pos, "pos": pos, "col": col, "t": 0.0, "life": 1.15,
			"text": text, "tag": tag, "val": num, "icon": icon})

static func _plus_value(text: String) -> int:
	if text.begins_with("+") and text.substr(1).is_valid_int():
		return int(text.substr(1))
	return 0

## Crystalline death shatter: small triangular fragments flying out and fading.
func shards(pos: Vector2, col: Color, count: int = 10, size: float = 26.0) -> void:
	var s: float = clampf(size / 26.0, 0.65, 2.2)
	for i in maxi(1, count):
		var a: float = randf() * TAU
		var spd: float = randf_range(55.0, 145.0) * (0.85 + 0.25 * s)
		_items.append({
			"kind": "shard",
			"pos": pos,
			"col": col,
			"t": 0.0,
			"life": randf_range(0.45, 0.8),
			"vel": Vector2(cos(a), sin(a)) * spd,
			"r": randf_range(2.6, 5.4) * s,
			"rot": randf() * TAU,
			"spin": randf_range(-7.0, 7.0),
		})

## A phage diving into a vessel: dots spiral inward and shrink to nothing.
func dive(pos: Vector2, col: Color, dots: int = 10, radius: float = 18.0, life: float = 0.45) -> void:
	_items.append({
		"kind": "dive",
		"pos": pos,
		"col": col,
		"t": 0.0,
		"life": life,
		"r": maxf(8.0, radius),
		"n": maxi(5, dots),
		"ang": randf() * TAU,
	})

## Blood running into a freshly drawn vessel: each cell blooms in turn (drag order) while a
## bright head travels along the new line.
func path_pulse(points: PackedVector2Array, col: Color = Color(1.0, 0.85, 0.88, 0.6), cells_per_s: float = 45.0) -> void:
	if points.is_empty():
		return
	var cps: float = maxf(1.0, cells_per_s)
	_items.append({"kind": "path", "pts": points, "col": col, "t": 0.0,
			"life": float(points.size()) / cps + 0.5, "cps": cps, "pos": points[0]})

## A soft round mark on the tissue that fades out (death spot, leak).
func stain(pos: Vector2, col: Color, radius: float, life: float = 4.0) -> void:
	_items.append({"kind": "stain", "pos": pos, "col": col, "t": 0.0, "life": life, "r": radius})

## A ruptured vessel cell: rounded stubs pull back from the hole toward each neighbouring vessel.
func tear(cell: Vector2i, dirs: Array) -> void:
	_items.append({"kind": "tear", "pos": Grid.cell_center(cell), "col": VESSEL_WALL, "t": 0.0, "life": 0.6, "dirs": dirs})

# ------------------------------------------------------------------ frame

func _process(delta: float) -> void:
	if not Sim.PROFILE:
		_prof_process(delta)
		return
	var __t := Time.get_ticks_usec()
	_prof_process(delta)
	Sim.prof["  frame:fx_layer.gd._process"] = int(Sim.prof.get("  frame:fx_layer.gd._process", 0)) + Time.get_ticks_usec() - __t

func _prof_process(delta: float) -> void:
	var reduced := _reduced()
	var keep: Array = []
	for it in _items:
		it["t"] += delta
		if it["t"] < it["life"]:
			if it["kind"] == "spark":
				if not reduced:
					it["pos"] += it["vel"] * delta
				it["vel"] *= 0.9
			elif it["kind"] == "shard":
				if not reduced:
					it["pos"] += it["vel"] * delta
					it["rot"] += it["spin"] * delta
				it["vel"] *= 0.86
				it["spin"] *= 0.88
			keep.append(it)
	_items = keep
	_update_motes(delta, reduced)
	queue_redraw()

## The part of the world the camera shows, plus a margin.
func _view_rect() -> Rect2:
	var vp := get_viewport()
	if vp == null:
		return Rect2()
	var r: Rect2 = get_canvas_transform().affine_inverse() * vp.get_visible_rect()
	return r.grow(MOTE_MARGIN)

## Faint plankton drifting over the reef: persistent, wrapped inside the visible area.
func _update_motes(delta: float, reduced: bool) -> void:
	var vr := _view_rect()
	if vr.size.x <= 1.0 or vr.size.y <= 1.0:
		return
	var want: int = MOTES_REDUCED if reduced else MOTES
	if _motes.size() != want or _motes_reduced != reduced:
		_motes_reduced = reduced
		_motes.clear()
		for i in want:
			_motes.append([
				vr.position + Vector2(randf() * vr.size.x, randf() * vr.size.y),
				randf_range(1.2, 2.8),
				randf_range(0.18, 0.32),
				randf() * TAU,
				randf_range(4.0, 8.0),
				randf() * TAU,
			])
	var now := Time.get_ticks_msec() / 1000.0
	for m in _motes:
		var p: Vector2 = m[0]
		if not reduced:
			var head: float = float(m[5]) + sin(now * 0.3 + float(m[3])) * 0.9
			p += Vector2(cos(head), sin(head)) * float(m[4]) * delta
		p.x = vr.position.x + fposmod(p.x - vr.position.x, vr.size.x)
		p.y = vr.position.y + fposmod(p.y - vr.position.y, vr.size.y)
		m[0] = p

func _draw() -> void:
	if not Sim.PROFILE:
		_prof_draw()
		return
	var __t := Time.get_ticks_usec()
	_prof_draw()
	Sim.prof["  frame:fx_layer.gd._draw"] = int(Sim.prof.get("  frame:fx_layer.gd._draw", 0)) + Time.get_ticks_usec() - __t

func _prof_draw() -> void:
	var reduced := _reduced()
	var now := Time.get_ticks_msec() / 1000.0
	# stains lie on the tissue: under everything else this layer draws
	for it in _items:
		if it["kind"] == "stain":
			_draw_stain(it)
	_draw_motes(now)
	for it in _items:
		var t: float = it["t"]
		if t < 0.0:
			continue
		var k: float = t / it["life"]
		var col: Color = it["col"]
		match it["kind"]:
			"ring":
				col.a *= 1.0 - k
				# reduced motion: the ring stays put at its middle size and only fades
				var e: float = 0.55 if reduced else 1.0 - (1.0 - k) * (1.0 - k)
				draw_arc(it["pos"], it["r"] * (0.3 + e), 0, TAU, 48 if float(it["r"]) > 60.0 else 24, col, float(it.get("w", 2.5)), true)
			"spark":
				col.a *= 1.0 - k
				draw_circle(it["pos"], it["r"] * (1.0 - k * 0.5), col)
			"shard":
				col.a *= 1.0 - k
				var sp: Vector2 = it["pos"]
				var rot: float = it["rot"]
				var sr: float = float(it["r"]) * (1.0 - k * 0.7)
				var pts := PackedVector2Array([
					sp + Vector2(cos(rot), sin(rot)) * sr,
					sp + Vector2(cos(rot + 2.45), sin(rot + 2.45)) * sr * 0.55,
					sp + Vector2(cos(rot - 2.45), sin(rot - 2.45)) * sr * 0.55,
				])
				draw_colored_polygon(pts, col)
			"dive":
				col.a *= 1.0 - k
				_draw_dive(it, k, col, reduced)
			"path":
				_draw_path(it, reduced)
			"tear":
				_draw_tear(it, k, reduced)
			"text":
				_draw_text(it, k, reduced)

func _draw_stain(it: Dictionary) -> void:
	var t: float = it["t"]
	var k: float = t / float(it["life"])
	var a: float = smoothstep(0.0, 0.15, t) * (1.0 - smoothstep(0.35, 1.0, k))
	if a <= 0.0:
		return
	var col: Color = it["col"]
	col.a *= a
	var r: float = float(it["r"]) * 1.35
	var p: Vector2 = it["pos"]
	draw_texture_rect(_soft, Rect2(p - Vector2(r, r), Vector2(r, r) * 2.0), false, col)

func _draw_motes(now: float) -> void:
	# on pale pastel tissue a faint white dot vanishes: each mote gets a tinted glow
	# (mint / pink / warm, like reef plankton) under a bright core
	for i in _motes.size():
		var m: Array = _motes[i]
		var tw: float = 0.6 + 0.4 * sin(now * 0.9 + float(m[3]) * 3.0)
		var a: float = float(m[2]) * tw
		var r: float = m[1]
		var p: Vector2 = m[0]
		var glow: Color = MOTE_GLOW[i % MOTE_GLOW.size()]
		draw_texture_rect(_soft, Rect2(p - Vector2(r, r) * 4.0, Vector2(r, r) * 8.0), false, Color(glow, a * 1.4))
		draw_circle(p, r, Color(1.0, 0.98, 0.95, minf(1.0, a * 2.4)))

func _draw_dive(it: Dictionary, k: float, col: Color, reduced: bool = false) -> void:
	var p: Vector2 = it["pos"]
	var n: int = int(it["n"])
	var a0: float = float(it["ang"])
	var r: float = float(it["r"])
	var shrink: float = 1.0 - k
	if reduced:
		# reduced motion: the dots hold a fixed ring and only fade (no spiral, no shrink)
		for i in n:
			var fi: float = float(i) / float(maxi(n - 1, 1))
			var a: float = a0 + fi * TAU * 0.85
			var dot_col: Color = col
			dot_col.a *= (0.35 + 0.65 * fi)
			draw_circle(p + Vector2(cos(a), sin(a)) * r * 0.6, 2.0, dot_col)
		return
	for i in n:
		var fi: float = float(i) / float(maxi(n - 1, 1))
		var a: float = a0 + fi * TAU * 0.85 + k * 6.5
		var rr: float = r * shrink * (0.5 + 0.5 * fi)
		var dot_col: Color = col
		dot_col.a *= (1.0 - k) * (0.35 + 0.65 * fi)
		draw_circle(p + Vector2(cos(a), sin(a)) * rr, 0.6 + 2.4 * shrink, dot_col)

## 0 -> 1 with a soft overshoot (easeOutBack).
static func _back(x: float, c1: float = 1.70158) -> float:
	if x >= 1.0:
		return 1.0
	var c3 := c1 + 1.0
	var y := x - 1.0
	return 1.0 + c3 * y * y * y + c1 * y * y

func _draw_path(it: Dictionary, reduced: bool) -> void:
	var pts: PackedVector2Array = it["pts"]
	var cps: float = it["cps"]
	var t: float = it["t"]
	var col: Color = it["col"]
	var n := pts.size()
	for i in n:
		var local: float = t - float(i) / cps
		if local < 0.0:
			break
		if local > 0.5:
			continue
		var a: float = col.a * (1.0 - smoothstep(0.18, 0.5, local))
		var r: float = 8.0
		if not reduced:
			var x: float = clampf(local / 0.18, 0.0, 1.0)
			r = 7.0 * maxf(0.0, _back(x, 4.5))   # 0 -> ~11 -> 7
		draw_circle(pts[i], r * 1.7, Color(col.r, col.g, col.b, a * 0.35))
		draw_circle(pts[i], r, Color(col.r, col.g, col.b, a))
	if reduced or n < 2:
		return
	var head: float = t * cps
	if head >= float(n - 1):
		return
	var i0: int = int(floor(head))
	var hp: Vector2 = pts[i0].lerp(pts[mini(i0 + 1, n - 1)], head - float(i0))
	draw_circle(hp, 10.0, Color(1, 1, 1, 0.25))
	draw_circle(hp, 5.0, Color(1, 1, 1, 0.9))

func _draw_tear(it: Dictionary, k: float, reduced: bool) -> void:
	var p: Vector2 = it["pos"]
	var kk: float = clampf(float(it["t"]) / 0.5, 0.0, 1.0)
	var fade: float = 1.0 - smoothstep(0.55, 1.0, k)
	var length: float = Grid.CELL * 0.5 * (0.6 if reduced else (1.0 - kk) * (1.0 - kk))
	for d in it["dirs"]:
		var dir: Vector2 = d
		var edge: Vector2 = p + dir * Grid.CELL * 0.5
		var tip: Vector2 = edge - dir * length
		if length > 0.5:
			draw_line(edge, tip, Color(VESSEL_WALL, fade), 9.0, true)
			draw_circle(tip, 4.5, Color(VESSEL_WALL, fade))
			draw_line(edge, tip, Color(VESSEL_LUMEN, fade), 4.5, true)
			draw_circle(tip, 2.2, Color(VESSEL_LUMEN, fade))
	var gr: float = Grid.CELL * (0.25 + (0.0 if reduced else 0.45 * kk))
	draw_arc(p, gr, 0.0, TAU, 28, Color(1.0, 0.88, 0.92, 0.65 * (1.0 - kk)), 3.0, true)

func _draw_text(it: Dictionary, k: float, reduced: bool) -> void:
	var txt: String = it["text"]
	var t: float = it["t"]
	var fs: int = TEXT_SIZE
	var s := 1.0
	var off := Vector2.ZERO
	if not reduced:
		# pop: 0.6 -> 1.2 -> 1.0 over the first 0.15 s, then rise with an ease-out
		var x: float = clampf(t / 0.15, 0.0, 1.0)
		if x < 0.45:
			var u: float = x / 0.45
			s = lerpf(0.6, 1.2, 1.0 - (1.0 - u) * (1.0 - u))
		else:
			var v: float = (x - 0.45) / 0.55
			s = lerpf(1.2, 1.0, v * v * (3.0 - 2.0 * v))
		off.y = -36.0 * (1.0 - (1.0 - k) * (1.0 - k))
	var a: float = 1.0 - smoothstep(0.55, 1.0, k)
	if a <= 0.0:
		return
	var col: Color = it["col"]
	col.a *= a
	var w: float = _font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var icon: Color = it.get("icon", Color(0, 0, 0, 0))
	var lead: float = 11.0 if icon.a > 0.0 else 0.0
	var total: float = w + lead
	var base := Vector2(-total * 0.5 + lead, fs * 0.35)
	draw_set_transform(Vector2(it["origin"]) + off, 0.0, Vector2.ONE * s)
	if lead > 0.0:
		var dp := Vector2(-total * 0.5 + 4.0, -fs * 0.05)
		draw_circle(dp, 5.0, Color(TEXT_OUTLINE, TEXT_OUTLINE.a * a))
		draw_circle(dp, 4.0, Color(icon, icon.a * a))
	draw_string_outline(_font, base, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, 5, Color(TEXT_OUTLINE, TEXT_OUTLINE.a * a))
	draw_string(_font, base, txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
