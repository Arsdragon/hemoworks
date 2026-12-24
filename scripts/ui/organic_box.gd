class_name OrganicBox
extends StyleBox
## Cut glass keys. One outline is shared by the build dock, evolution panel and main menu.
## A dedicated pulse light marks a menu entry, while small icon slots keep a clear centre.

var tint := Color(1.0, 0.50, 0.62)
var body := Color(0.14, 0.045, 0.14, 0.94)
var radius := 18.0
var seed_value := 0
var highlight := 1.0
var animate := true
var outline_only := false
var menu_key := false


func _draw(ci: RID, rect: Rect2) -> void:
	if minf(rect.size.x, rect.size.y) < 8.0:
		return
	var time: float = float(Time.get_ticks_msec()) * 0.001 if animate and not UIMotion.reduced() else 0.0
	var h: float = clampf(highlight, 0.0, 1.0)
	var light: float = 0.75 + 0.25 * sin(time * 2.1 + float(seed_value))
	var cut := minf(radius * 0.53, minf(rect.size.x, rect.size.y) * 0.23)
	var rim := _corners(rect.grow(-0.8), cut)
	var loop := rim.duplicate()
	loop.append(rim[0])
	if outline_only:
		RenderingServer.canvas_item_add_polyline(ci, loop, PackedColorArray([Color(tint, 0.83)]), 1.9, true)
		return
	var glow: float = 0.10 + h * 0.32
	RenderingServer.canvas_item_add_polyline(ci, loop, PackedColorArray([Color(tint, glow * 0.28)]), 10.0, true)
	RenderingServer.canvas_item_add_polyline(ci, loop, PackedColorArray([Color(tint, glow * 0.56)]), 4.0, true)
	var base := body.lerp(Color(0.025, 0.036, 0.104, 0.94), 0.56)
	if menu_key:
		base = Color(0.06, 0.037, 0.115, 0.84).lerp(Color(0.02, 0.115, 0.17, 0.96), h)
	var top := base.lerp(Color(tint, base.a), 0.095 + h * 0.18)
	var bottom := base.lerp(Color(tint, base.a), 0.015 + h * 0.045)
	var colors := PackedColorArray()
	for v in rim:
		colors.append(top.lerp(bottom, (v.y - rect.position.y) / rect.size.y))
	RenderingServer.canvas_item_add_polygon(ci, rim, colors)
	var edge := Color(tint, 0.62 + 0.32 * h)
	RenderingServer.canvas_item_add_polyline(ci, loop, PackedColorArray([edge]), 1.35 + 0.45 * h, true)
	RenderingServer.canvas_item_add_line(ci, rim[0], rim[1], Color(tint.lightened(0.6), 0.26 + h * 0.38), 1.0, true)
	if menu_key:
		var dot: Vector2 = rect.position + Vector2(29.0, rect.size.y * 0.5)
		RenderingServer.canvas_item_add_circle(ci, dot, 9.0 + h * 3.0, Color(tint, 0.04 + 0.07 * h), true)
		RenderingServer.canvas_item_add_circle(ci, dot, 6.0 + h * 1.9, Color(tint, 0.12 + 0.13 * h * light), true)
		RenderingServer.canvas_item_add_circle(ci, dot, 4.1 + 0.8 * h, tint, true)
		RenderingServer.canvas_item_add_circle(ci, dot - Vector2(1.1, 1.4), 1.45, Color(Color.WHITE, 0.6), true)
		if h > 0.05:
			var flare: Vector2 = rim[1] - Vector2(12.0, 0)
			RenderingServer.canvas_item_add_line(ci, flare - Vector2(14, 0), flare + Vector2(9, 0), Color(Color.WHITE, h * light), 1.6, true)
			RenderingServer.canvas_item_add_circle(ci, flare, 4.8, Color(tint, h * light * 0.5), true)
			RenderingServer.canvas_item_add_circle(ci, flare, 2.0, Color(Color.WHITE, h), true)


func _corners(r: Rect2, c: float) -> PackedVector2Array:
	var x := r.position.x
	var y := r.position.y
	var u := r.end.x
	var v := r.end.y
	return PackedVector2Array([
		Vector2(x + c, y), Vector2(u - c, y), Vector2(u, y + c), Vector2(u, v - c),
		Vector2(u - c, v), Vector2(x + c, v), Vector2(x, v - c), Vector2(x, y + c)])


func _get_draw_rect(rect: Rect2) -> Rect2:
	return rect.grow(6.0)
