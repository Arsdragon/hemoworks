class_name MonitorBox
extends StyleBox
## Instruments and dialogs are wrapped in a living rim. Inner screens,
## graphs and tooltips keep still, opaque surfaces for clear text.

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

const SOLID_BASE := Color(0.018, 0.033, 0.087, 1.0)

## Only the ECG and the outer edge of an open dialog need animation.
static func animate(c: CanvasItem) -> void:
	var b := Breather.new()
	b.name = "MonitorBreath"
	c.add_child(b)

class Breather extends Node:
	var _remaining := 0.0
	func _process(delta: float) -> void:
		_remaining -= delta
		if _remaining > 0.0 or UIMotion.reduced():
			return
		_remaining = 1.0 / 24.0
		var p := get_parent() as CanvasItem
		if p != null and p.is_visible_in_tree():
			p.queue_redraw()


func _get_draw_rect(rect: Rect2) -> Rect2:
	var g: float = flesh_w + 15.0 if flesh else (9.0 if top_line > 0 else 4.0)
	return rect.grow(g)


func _draw(ci: RID, rect: Rect2) -> void:
	if rect.size.x < 8.0 or rect.size.y < 8.0:
		return
	var t: float = 0.0 if UIMotion.reduced() else float(Time.get_ticks_msec()) * 0.001
	var c: float = minf(cut, minf(rect.size.x, rect.size.y) * 0.3)
	if flesh or (solid and top_line > 0.0):
		_draw_membrane(ci, rect, t)
		return
	if halo > 0.0:
		var hp := _octagon(rect.grow(3.0), c + 1.5)
		RenderingServer.canvas_item_add_polygon(ci, hp, PackedColorArray([Color(border_color, 0.16 * halo)]))
		var hp2 := _octagon(rect.grow(1.5), c + 0.7)
		RenderingServer.canvas_item_add_polygon(ci, hp2, PackedColorArray([Color(border_color, 0.22 * halo)]))

	# the screen: a vertical gradient, a touch lighter at the top like lit glass
	var oct := _octagon(rect, c)
	if solid:
		RenderingServer.canvas_item_add_polygon(ci, oct, PackedColorArray([SOLID_BASE]))
	var base := bg_color
	# Keep intentionally transparent focus rings and solid status colours intact.
	if base.a > 0.55 and base.v < 0.38:
		base = base.lerp(Color(0.027, 0.059, 0.144, base.a), 0.56)
	var top_c := Color(base.lightened(0.044), base.a)
	var bot_c := Color(base.darkened(0.22), base.a)
	if not solid and base.a > 0.6 and base.v > 0.42:
		top_c = Color(base.lightened(0.18), base.a)
		bot_c = Color(base.darkened(0.37), base.a)
	var cols := PackedColorArray()
	for p in oct:
		var k: float = clampf((p.y - rect.position.y) / rect.size.y, 0.0, 1.0)
		cols.append(top_c.lerp(bot_c, k))
	RenderingServer.canvas_item_add_polygon(ci, oct, cols)

	if grid > 0.0 and not solid and rect.size.x > grid * 2.0 and rect.size.y > grid * 2.0:
		_draw_grid(ci, rect, c)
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
	var beat_on: bool = heartbeat and rect.size.x > 220.0 and not flatline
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
	var col := Color(accent, minf(0.84, accent.a))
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
		RenderingServer.canvas_item_add_polyline(ci, pts, PackedColorArray([Color(col, 0.12 * col.a)]), 5.0, true)
		RenderingServer.canvas_item_add_polyline(ci, pts, PackedColorArray([col]), 1.45, true)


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


## Two layers on large windows. Preserve the ECG and the defeat flatline,
## leaving the inner field opaque even against a bright map.
func _draw_membrane(ci: RID, rect: Rect2, t: float) -> void:
	var size_min := minf(rect.size.x, rect.size.y)
	var phase := t * 1.55 + float(seed_value) * 1.67 + accent.h * 8.3
	var width := minf(flesh_w if flesh else 4.1, size_min * 0.095)
	var radius := minf(38.0 if flesh else 18.0, size_min * 0.35)
	var wave := minf(size_min * 0.032, 2.45 if flesh else 1.25)
	var r := rect.grow(4.0 if flesh else -1.6)
	var rim := LivingRim.outline(r, radius, phase, wave)
	var loop := LivingRim.close_loop(rim)
	var tint := flesh_tint.lerp(accent, 0.20) if flesh else accent
	var glare_alpha := 0.075 + halo * 0.082 + 0.026 * sin(phase)
	if flesh:
		var shadow := LivingRim.outline(Rect2(r.position + Vector2(0, 7), r.size).grow(4.0), radius, phase, wave)
		RenderingServer.canvas_item_add_polygon(ci, shadow, PackedColorArray([Color("#05042699")]))
	RenderingServer.canvas_item_add_polyline(ci, loop, PackedColorArray([Color(tint, glare_alpha)]), width * 3.25, true)
	var ink := SOLID_BASE.blend(bg_color)
	var top := Color("#0c1a36") if flesh else ink.lerp(Color(accent, 1.0), 0.225)
	var bottom := Color("#080d21") if flesh else ink.lerp(Color(accent, 1.0), 0.052)
	LivingRim.shade(ci, r, rim, top, bottom)
	LivingRim.draw(ci, r, rim, tint, phase, width, 0.48 if flesh else 0.16, 5 if flesh else 3)
	if not flesh:
		return
	var inner := LivingRim.outline(rect.grow(-2.0), radius - 7.0, phase + 0.42, wave * 0.62)
	RenderingServer.canvas_item_add_polyline(ci, LivingRim.close_loop(inner), PackedColorArray([Color(accent, 0.82)]), 1.5, true)
	if flatline:
		var line := PackedVector2Array([Vector2(rect.position.x + radius, rect.end.y), Vector2(rect.end.x - radius, rect.end.y)])
		RenderingServer.canvas_item_add_polyline(ci, line, PackedColorArray([Color(UITheme.BAD, 0.97)]), 2.2, true)
	elif rect.size.x > 220.0:
		RenderingServer.canvas_item_add_polyline(ci, _beat_shape(rect), PackedColorArray([Color("#160d27")]), 6.2, true)
		_draw_blip_glow(ci, rect, t)
