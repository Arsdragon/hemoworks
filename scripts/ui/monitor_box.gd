class_name MonitorBox
extends StyleBox
## The "medical monitor" look for read-outs and windows: a chamfered dark-glass screen with
## ECG-paper grid, a hairline bezel, bright corner brackets and a glass glare. With `flesh` the screen
## sits in a living membrane rim (the ark grew its own monitors): a glossy coral rim beaded with lipid
## heads, and a heartbeat blip in the bottom bezel. Flesh windows breathe when their owner redraws every
## frame: call MonitorBox.animate(control) once.

@export var bg_color := Color(0.025, 0.05, 0.075, 0.92)
@export var border_color := Color(0.36, 0.92, 0.95, 0.32)
@export var border_w := 1.0
@export var accent := Color(0.25, 0.96, 0.86)        # corner brackets, the top line, the heartbeat
@export var cut := 14.0                               # chamfer size, px
@export var grid := 26.0                              # ECG-paper cell, 0 = no grid
@export var grid_alpha := 0.05
@export var brackets := true
@export var bracket_len := 22.0
@export var glare := true
@export var top_line := 0.0                           # >0: a brighter top edge of this width (channel tiles)
@export var left_bar := 0.0                           # >0: a solid alarm bar on the left
@export var halo := 0.0                               # 0..1 outer glow in the border colour (hover, alarms)
@export var flesh := false
@export var flesh_tint := Color(1.0, 0.42, 0.56)
@export var flesh_w := 8.0
@export var heartbeat := false                        # the ECG blip in the bottom bezel (on by default with flesh)
@export var seed_value := 0
@export var flatline := false                      # defeat card: the bezel heartbeat flattens to a red line
## A surface that holds text (windows, cards, tooltips, read-outs): the screen is fully opaque, so
## nothing behind it shows through the words, and no grid, glare or refresh sweep is drawn under them.
## A translucent bg_color is laid over a solid dark base, so tinted cards keep their tint.
@export var solid := false

const SOLID_BASE := Color(0.012, 0.03, 0.045, 1.0)

## Keep a control redrawing every frame while it is visible, so a flesh rim breathes.
static func animate(c: CanvasItem) -> void:
	var b := Breather.new()
	b.name = "MonitorBreath"
	c.add_child(b)

class Breather extends Node:
	func _process(_delta: float) -> void:
		var p := get_parent() as CanvasItem
		if p != null and p.is_visible_in_tree():
			p.queue_redraw()


func _get_draw_rect(rect: Rect2) -> Rect2:
	var g: float = flesh_w + 6.0 if flesh else 4.0
	return rect.grow(g)


func _draw(ci: RID, rect: Rect2) -> void:
	if rect.size.x < 8.0 or rect.size.y < 8.0:
		return
	var t: float = float(Time.get_ticks_msec()) / 1000.0
	var c: float = minf(cut, minf(rect.size.x, rect.size.y) * 0.3)
	if flesh:
		_draw_flesh(ci, rect, c, t)
	elif halo > 0.0:
		var hp := _octagon(rect.grow(3.0), c + 1.5)
		RenderingServer.canvas_item_add_polygon(ci, hp, PackedColorArray([Color(border_color, 0.16 * halo)]))
		var hp2 := _octagon(rect.grow(1.5), c + 0.7)
		RenderingServer.canvas_item_add_polygon(ci, hp2, PackedColorArray([Color(border_color, 0.22 * halo)]))

	# the screen: a vertical gradient, a touch lighter at the top like lit glass
	var oct := _octagon(rect, c)
	if solid:
		RenderingServer.canvas_item_add_polygon(ci, oct, PackedColorArray([SOLID_BASE]))
	var top_c := Color(bg_color.lightened(0.07), bg_color.a)
	var bot_c := Color(bg_color.darkened(0.25), bg_color.a)
	var cols := PackedColorArray()
	for p in oct:
		var k: float = clampf((p.y - rect.position.y) / rect.size.y, 0.0, 1.0)
		cols.append(top_c.lerp(bot_c, k))
	RenderingServer.canvas_item_add_polygon(ci, oct, cols)

	if grid > 0.0 and not solid and rect.size.x > grid * 2.0 and rect.size.y > grid * 2.0:
		_draw_grid(ci, rect, c)
	if flesh and not solid:
		# a slow refresh sweep travelling down the screen
		var period := 7.0
		var y: float = rect.position.y + fmod(t + float(seed_value % 7), period) / period * (rect.size.y + 80.0) - 40.0
		var band := Rect2(rect.position.x + 2.0, clampf(y, rect.position.y + c, rect.end.y - c - 1.0), rect.size.x - 4.0, 0.0)
		band.size.y = minf(40.0, rect.end.y - c - band.position.y)
		if band.size.y > 2.0:
			var bp := PackedVector2Array([band.position, Vector2(band.end.x, band.position.y), band.end, Vector2(band.position.x, band.end.y)])
			var bc := PackedColorArray([Color(accent, 0.0), Color(accent, 0.0), Color(accent, 0.035), Color(accent, 0.035)])
			RenderingServer.canvas_item_add_polygon(ci, bp, bc)

	if glare and not solid:
		var gw: float = minf(rect.size.x * 0.42, 360.0)
		var gh: float = minf(rect.size.y * 0.55, 300.0)
		var gp := PackedVector2Array([
			rect.position + Vector2(c, 0.0), rect.position + Vector2(gw, 0.0),
			rect.position + Vector2(0.0, gh), rect.position + Vector2(0.0, c)])
		var gc := PackedColorArray([Color(1, 1, 1, 0.045), Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.0), Color(1, 1, 1, 0.045)])
		RenderingServer.canvas_item_add_polygon(ci, gp, gc)

	if left_bar > 0.0:
		var lb := PackedVector2Array([
			rect.position + Vector2(0.0, c), rect.position + Vector2(left_bar, c - left_bar * 0.6),
			rect.position + Vector2(left_bar, rect.size.y - c + left_bar * 0.6), rect.position + Vector2(0.0, rect.size.y - c)])
		RenderingServer.canvas_item_add_polygon(ci, lb, PackedColorArray([Color(border_color, 1.0)]))

	# bezel hairline, with the heartbeat blip in the bottom edge
	var line := _octagon(rect, c)
	line.append(line[0])
	var beat_on: bool = (flesh or heartbeat) and rect.size.x > 220.0 and not flatline
	if beat_on:
		line = _with_heartbeat(line, rect, c)
	RenderingServer.canvas_item_add_polyline(ci, line, PackedColorArray([border_color]), border_w, true)
	if beat_on:
		_draw_blip_glow(ci, rect, t)
	elif flatline:
		# the window's own heartbeat has stopped: a flat red trace along the bottom bezel
		var flat := PackedVector2Array([Vector2(rect.position.x + c, rect.end.y), Vector2(rect.end.x - c, rect.end.y)])
		RenderingServer.canvas_item_add_polyline(ci, flat, PackedColorArray([Color(UITheme.BAD, 0.22)]), 4.0, true)
		RenderingServer.canvas_item_add_polyline(ci, flat, PackedColorArray([Color(UITheme.BAD, 0.85)]), 1.6, true)

	if top_line > 0.0:
		var tl := PackedVector2Array([rect.position + Vector2(c, 0.5), Vector2(rect.end.x - c, rect.position.y + 0.5)])
		RenderingServer.canvas_item_add_polyline(ci, tl, PackedColorArray([Color(accent, 0.9)]), top_line, true)

	if brackets:
		_draw_brackets(ci, rect, c)


## Eight-sided screen outline: a rectangle with its corners cut at 45 degrees.
func _octagon(r: Rect2, c: float) -> PackedVector2Array:
	var x0 := r.position.x
	var y0 := r.position.y
	var x1 := r.end.x
	var y1 := r.end.y
	return PackedVector2Array([
		Vector2(x0 + c, y0), Vector2(x1 - c, y0), Vector2(x1, y0 + c), Vector2(x1, y1 - c),
		Vector2(x1 - c, y1), Vector2(x0 + c, y1), Vector2(x0, y1 - c), Vector2(x0, y0 + c)])


func _draw_grid(ci: RID, r: Rect2, c: float) -> void:
	var minor := PackedVector2Array()
	var major := PackedVector2Array()
	var n := 0
	var x: float = r.position.x + grid
	while x < r.end.x - 2.0:
		var inset: float = maxf(0.0, maxf(c - (x - r.position.x), c - (r.end.x - x)))
		n += 1
		if n % 5 == 0:
			major.append(Vector2(x, r.position.y + inset + 1.0))
			major.append(Vector2(x, r.end.y - inset - 1.0))
		else:
			minor.append(Vector2(x, r.position.y + inset + 1.0))
			minor.append(Vector2(x, r.end.y - inset - 1.0))
		x += grid
	n = 0
	var y: float = r.position.y + grid
	while y < r.end.y - 2.0:
		var inset: float = maxf(0.0, maxf(c - (y - r.position.y), c - (r.end.y - y)))
		n += 1
		if n % 5 == 0:
			major.append(Vector2(r.position.x + inset + 1.0, y))
			major.append(Vector2(r.end.x - inset - 1.0, y))
		else:
			minor.append(Vector2(r.position.x + inset + 1.0, y))
			minor.append(Vector2(r.end.x - inset - 1.0, y))
		y += grid
	if minor.size() >= 2:
		RenderingServer.canvas_item_add_multiline(ci, minor, PackedColorArray([Color(accent, grid_alpha)]), 1.0)
	if major.size() >= 2:
		RenderingServer.canvas_item_add_multiline(ci, major, PackedColorArray([Color(accent, grid_alpha * 1.9)]), 1.0)


func _draw_brackets(ci: RID, r: Rect2, c: float) -> void:
	var L: float = minf(bracket_len, minf(r.size.x, r.size.y) * 0.22)
	var col := Color(accent, 0.9)
	var x0 := r.position.x
	var y0 := r.position.y
	var x1 := r.end.x
	var y1 := r.end.y
	var sets := [
		[Vector2(x0 + c + L, y0), Vector2(x0 + c, y0), Vector2(x0, y0 + c), Vector2(x0, y0 + c + L)],
		[Vector2(x1 - c - L, y0), Vector2(x1 - c, y0), Vector2(x1, y0 + c), Vector2(x1, y0 + c + L)],
		[Vector2(x1, y1 - c - L), Vector2(x1, y1 - c), Vector2(x1 - c, y1), Vector2(x1 - c - L, y1)],
		[Vector2(x0, y1 - c - L), Vector2(x0, y1 - c), Vector2(x0 + c, y1), Vector2(x0 + c + L, y1)],
	]
	for s in sets:
		var pts := PackedVector2Array(s)
		RenderingServer.canvas_item_add_polyline(ci, pts, PackedColorArray([Color(col, 0.22)]), 5.0, true)
		RenderingServer.canvas_item_add_polyline(ci, pts, PackedColorArray([col]), 2.0, true)


## Where the heartbeat sits on the bottom edge and its P-QRS-T shape (x offset, y offset).
func _beat_shape(r: Rect2) -> PackedVector2Array:
	var bx: float = r.position.x + r.size.x * 0.5
	var by: float = r.end.y
	var s := PackedVector2Array()
	for p in [[-34.0, 0.0], [-26.0, 0.0], [-22.0, -2.5], [-18.0, 0.0], [-10.0, 0.0], [-7.0, 2.5], [-3.0, -8.0],
			[1.0, 8.0], [4.0, 0.0], [11.0, 0.0], [16.0, -3.5], [22.0, 0.0], [30.0, 0.0]]:
		s.append(Vector2(bx + float(p[0]), by + float(p[1])))
	return s


func _with_heartbeat(line: PackedVector2Array, r: Rect2, c: float) -> PackedVector2Array:
	# the bottom edge runs from (x1 - c, y1) to (x0 + c, y1): indices 4 -> 5 in the octagon
	var beat := _beat_shape(r)
	var out := PackedVector2Array()
	for i in line.size():
		out.append(line[i])
		if i == 4:
			for k in range(beat.size() - 1, -1, -1):
				out.append(beat[k])
	return out


func _draw_blip_glow(ci: RID, r: Rect2, t: float) -> void:
	# the blip lights up once a second, like the monitor drawing the beat
	var ph: float = fmod(t * 1.15 + float(seed_value) * 0.37, 1.0)
	var glow: float = pow(1.0 - ph, 3.0)
	var beat := _beat_shape(r)
	RenderingServer.canvas_item_add_polyline(ci, beat, PackedColorArray([Color(accent, 0.18 + 0.35 * glow)]), 4.0, true)
	RenderingServer.canvas_item_add_polyline(ci, beat, PackedColorArray([Color(accent.lightened(0.4), 0.55 + 0.45 * glow)]), 1.6, true)


## The living rim: a soft, slowly breathing membrane around the screen.
func _draw_flesh(ci: RID, r: Rect2, c: float, t: float) -> void:
	var w := flesh_w
	var glow := _blob(r.grow(w + 5.0), c + w + 6.0, t, 0.3, 2.2)
	RenderingServer.canvas_item_add_polygon(ci, glow, PackedColorArray([Color(flesh_tint, 0.07)]))
	var outer := _blob(r.grow(w), c + w, t, 0.0, 1.6)
	# rim: darker at the bottom, glossy at the top
	var cols := PackedColorArray()
	var top_c := Color(flesh_tint.lightened(0.05), 0.62)
	var bot_c := Color(flesh_tint.darkened(0.45), 0.66)
	for p in outer:
		var k: float = clampf((p.y - r.position.y) / maxf(1.0, r.size.y), 0.0, 1.0)
		cols.append(top_c.lerp(bot_c, k))
	RenderingServer.canvas_item_add_polygon(ci, outer, cols)
	# inner shadow where the screen is set into the tissue
	var seat := _octagon(r.grow(2.5), c + 1.0)
	RenderingServer.canvas_item_add_polygon(ci, seat, PackedColorArray([Color(0.10, 0.02, 0.06, 0.75)]))
	# a glossy highlight along the top-left of the rim
	var hl := PackedVector2Array()
	var cnt := outer.size()
	for i in cnt:
		var p := outer[i]
		if p.y < r.position.y + r.size.y * 0.25 and p.x < r.position.x + r.size.x * 0.55:
			hl.append(p + (r.get_center() - p).normalized() * (w * 0.45))
	if hl.size() >= 2:
		RenderingServer.canvas_item_add_polyline(ci, hl, PackedColorArray([Color(1, 0.92, 0.95, 0.28)]), 1.6, true)
	# lipid heads: pearly beads along the outer leaflet
	var step := 3
	for i in range(0, cnt, step):
		var p := outer[i]
		var inward := (r.get_center() - p).normalized()
		var bead := p + inward * 2.2
		var a: float = 0.28 + 0.14 * sin(t * 1.3 + float(i) * 0.7)
		RenderingServer.canvas_item_add_circle(ci, bead, 1.7, Color(1.0, 0.86, 0.90, a))


## A rounded rectangle whose outline breathes (amplitude `amp` px), dense enough for beads.
func _blob(r: Rect2, rad: float, t: float, phase: float, amp: float) -> PackedVector2Array:
	rad = minf(rad, minf(r.size.x, r.size.y) * 0.5)
	var pts := PackedVector2Array()
	var corners := [
		[r.position + Vector2(r.size.x - rad, rad), -PI * 0.5],
		[r.position + Vector2(r.size.x - rad, r.size.y - rad), 0.0],
		[r.position + Vector2(rad, r.size.y - rad), PI * 0.5],
		[r.position + Vector2(rad, rad), PI],
	]
	var idx := 0
	for ci_ in corners.size():
		var cc: Vector2 = corners[ci_][0]
		var a0: float = corners[ci_][1]
		for i in 7:
			var a: float = a0 + PI * 0.5 * float(i) / 6.0
			pts.append(cc + Vector2(cos(a), sin(a)) * (rad + _wob(idx, t, phase, amp)))
			idx += 1
		# the straight edge to the next corner, sampled every ~22 px so it breathes too
		var nxt: Vector2 = corners[(ci_ + 1) % 4][0]
		var a1: float = a0 + PI * 0.5
		var dir := Vector2(cos(a1), sin(a1))
		var from: Vector2 = cc + dir * rad
		var to: Vector2 = nxt + dir * rad
		var seg: float = from.distance_to(to)
		var steps := int(seg / 22.0)
		for s in range(1, steps):
			var p: Vector2 = from.lerp(to, float(s) / float(steps))
			pts.append(p + dir * _wob(idx, t, phase, amp))
			idx += 1
	return pts


func _wob(i: int, t: float, phase: float, amp: float) -> float:
	return amp * (0.7 * sin(t * 1.4 + float(i) * 0.55 + phase + float(seed_value)) + 0.3 * sin(t * 2.3 + float(i) * 1.3))
