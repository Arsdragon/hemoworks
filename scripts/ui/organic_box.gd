class_name OrganicBox
extends StyleBox
## Soft, translucent cell wall shared by the dock, evolution and main menu.
## Membranes move independently of their contents and their touch regions.

var tint := Color(1.0, 0.50, 0.62)
var body := Color(0.14, 0.045, 0.14, 0.94)
var radius := 18.0
var seed_value := 0
var highlight := 1.0
var animate := true
var outline_only := false
var menu_key := false


func _draw(ci: RID, rect: Rect2) -> void:
	var short: float = minf(rect.size.x, rect.size.y)
	if short < 10.0:
		return
	var moving := animate and not UIMotion.reduced()
	var phase: float = (float(Time.get_ticks_msec()) * 0.00176 if moving else 0.0) + float(seed_value) * 2.13
	var h: float = clampf(highlight, 0.0, 1.0)
	var pulse := 0.5 + 0.5 * sin(phase * 1.37)
	var roundness := minf(radius + (7.5 if menu_key else 3.0), short * 0.48)
	var wave := minf(short * 0.037, 1.75) * (0.77 + h * 0.26)
	var rim := LivingRim.outline(rect.grow(-1.6), roundness, phase, wave)
	var loop := LivingRim.close_loop(rim)
	if outline_only:
		RenderingServer.canvas_item_add_polyline(ci, loop, PackedColorArray([Color(tint, 0.83)]), 2.2, true)
		return

	var glow: float = 0.06 + h * (0.095 + 0.045 * pulse)
	RenderingServer.canvas_item_add_polyline(ci, loop, PackedColorArray([Color(tint, glow)]), 13.0, true)
	RenderingServer.canvas_item_add_polyline(ci, loop, PackedColorArray([Color(tint, glow)]), 8.0, true)
	var base := body.lerp(Color(0.025, 0.036, 0.104, 0.94), 0.45)
	if menu_key:
		base = Color("#1a0e29eb").lerp(Color("#031f30f5"), h)
	var top := base.lerp(Color(tint, base.a), 0.17 + h * 0.16)
	var bottom := base.lerp(Color(tint, base.a), 0.018 + h * 0.055)
	LivingRim.shade(ci, rect, rim, top, bottom)
	var width := minf(short * 0.111, 4.15 + h * 1.1 + (0.8 if menu_key else 0.0))
	LivingRim.draw(ci, rect, rim, tint, phase, width, h, 5 if menu_key else 3)
	if menu_key:
		# A nucleus and tiny satellites move inside the reserved left margin.
		var dot: Vector2 = rect.position + Vector2(29 + sin(phase) * 1.4, rect.size.y * 0.5 + cos(phase) * 1.6)
		var nucleus := 5.2 + h * 1.68 + pulse * 0.7
		RenderingServer.canvas_item_add_circle(ci, dot, nucleus * 2.05, Color(tint, 0.12 + h * 0.10), true)
		RenderingServer.canvas_item_add_circle(ci, dot, nucleus * 1.52, Color(tint, 0.25), true)
		LivingRim.droplet(ci, dot, nucleus, tint, 0.95)
		LivingRim.droplet(ci, dot + Vector2(-9.0, 6.0 + pulse * 2.4), 2.2, tint, 0.66)
		LivingRim.droplet(ci, dot + Vector2(9.0, -6.5 - pulse * 2.1), 1.8, tint, 0.53)


func _get_draw_rect(rect: Rect2) -> Rect2:
	return rect.grow(9.0)
