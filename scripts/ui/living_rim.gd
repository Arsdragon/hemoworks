class_name LivingRim
extends RefCounted
## A cell membrane drawn in control coordinates. No hit boxes, label
## positions or camera transforms move with the edge. The game RNG is never used.

# Each corner starts at a cardinal point and proceeds clockwise.
const DIRECTIONS := [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]


static func outline(r: Rect2, radius: float, phase: float, strength: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var rad: float = clampf(radius, 1.0, minf(r.size.x, r.size.y) * 0.486)
	var centers := PackedVector2Array([
		Vector2(r.end.x - rad, r.position.y + rad), r.end - Vector2(rad, rad),
		Vector2(r.position.x + rad, r.end.y - rad), r.position + Vector2(rad, rad)])
	var shape: int = 6 if rad > 12.0 else 4
	var index := 0
	for k in 4:
		var start: Vector2 = DIRECTIONS[k]
		var normal: Vector2 = DIRECTIONS[(k + 1) % 4]
		var corner: Vector2 = centers[k]
		var delta: Vector2 = centers[(k + 1) % 4] - corner
		var count: int = clampi(ceili(delta.length() / 25.0), 1, 52)
		for j in shape:
			var dir := start.rotated(PI * 0.5 * float(j) / float(shape))
			pts.append(corner + dir * (rad + _wave(index, phase) * strength))
			index += 1
		for j in count:
			var f: float = float(j) / float(count)
			pts.append(corner + delta * f + normal * (rad + _wave(index, phase) * strength))
			index += 1
	return pts


static func _wave(i: int, t: float) -> float:
	return 0.72 * sin(t + i * 0.79) + 0.28 * sin(i * 1.42 - t * 1.47)


static func close_loop(pts: PackedVector2Array) -> PackedVector2Array:
	var ring := pts.duplicate()
	ring.append(pts[0])
	return ring


static func shade(ci: RID, rect: Rect2, points: PackedVector2Array, top: Color, bottom: Color) -> void:
	var colors := PackedColorArray()
	for p in points:
		colors.append(top.lerp(bottom, clampf((p.y - rect.position.y) / rect.size.y, 0.0, 1.0)))
	RenderingServer.canvas_item_add_polygon(ci, points, colors)


## A darker lip on the underside, a pool of light along the upper edge,
## and a moving cluster of refractive vesicles nestled in the membrane.
static func draw(ci: RID, r: Rect2, points: PackedVector2Array, tint: Color, phase: float,
		width: float, strength: float, beads: int = 3) -> void:
	var ring := close_loop(points)
	var edge := PackedColorArray()
	var gleam := PackedColorArray()
	var pearl := tint.lightened(0.65)
	var count := points.size()
	var depth := tint.darkened(0.68).lerp(Color("#30143c"), 0.32)
	var pulse := 0.5 + 0.5 * sin(phase * 1.5)
	var w: float = width * (0.95 + 0.05 * pulse)
	var gloss_at := 0
	var nearest := INF
	var corner := r.position
	for i in count:
		var p := points[i]
		var dx: Vector2 = points[(i + 1) % count] - points[(i + count - 1) % count]
		var normal := dx.normalized().orthogonal()
		var angle := normal.dot(Vector2(-0.49, -0.87))
		var flow: float = 0.5 + 0.5 * sin(phase * 1.38 + i * 0.57)
		var sheen: float = clampf(0.37 + angle * 0.25 + 0.21 * flow + strength * 0.24, 0.0, 1.0)
		edge.append(Color(depth.lerp(tint, sheen), 0.98))
		gleam.append(Color(pearl, clampf(0.14 + maxf(0.0, angle) * 0.52 + flow * 0.14 + strength * 0.15, 0.0, 0.98)))
		# Lock the cluster to the corner instead of switching between
		# moving highlights along a long straight edge.
		var gap := p.distance_squared_to(corner)
		if gap < nearest:
			nearest = gap
			gloss_at = i
	edge.append(edge[0])
	gleam.append(gleam[0])
	RenderingServer.canvas_item_add_polyline(ci, ring, PackedColorArray([Color("#09071ec9")]), w + 3.2, true)
	RenderingServer.canvas_item_add_polyline(ci, ring, edge, w, true)
	RenderingServer.canvas_item_add_polyline(ci, ring, gleam, maxf(0.95, w * 0.23), true)
	for j in beads:
		var idx: int = posmod(gloss_at + [0, -1, 2, 1, -3, 3][j % 6], count)
		var pos := points[idx]
		var radius: float = w * (0.65 if j == 0 else 0.33 + 0.09 * sin(phase + j))
		if j > 0 and points[idx].distance_to(points[gloss_at]) < radius + w * 0.68:
			continue
		droplet(ci, pos, radius, tint, 0.68 + strength * 0.26)
	if count > 26:
		var idx: int = posmod(gloss_at + floori(count * 0.5), count)
		var bead := points[idx].lerp(points[(idx + 1) % count], pulse * 0.35)
		droplet(ci, bead, w * 0.50, tint, 0.54 + 0.23 * pulse)


static func droplet(ci: RID, p: Vector2, radius: float, tint: Color, alpha: float) -> void:
	RenderingServer.canvas_item_add_circle(ci, p, radius + 1.15, Color(tint.darkened(0.44), alpha * 0.9), true)
	RenderingServer.canvas_item_add_circle(ci, p, radius, Color(tint.lightened(0.19), alpha), true)
	RenderingServer.canvas_item_add_circle(ci, p - Vector2(0.27, 0.37) * radius,
		maxf(radius * 0.45, 0.85), Color(Color.WHITE, alpha), true)

## Short, inset keys share the panel's palette without stacking another
## moving membrane inside it. Padding never changes with focus or press.
static func inset(b: Button, tone: Color, pad: int = 3, lower: int = 0) -> void:
	var ink := Color("#071026")
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var active := state == "pressed" or state == "hover_pressed"
		var over := state == "hover" or state == "hover_pressed"
		var dim := state == "disabled"
		var strength := 0.02 if dim else (0.25 if active else (0.16 if over else 0.054))
		var color := ink.lerp(tone, strength)
		var border := 0.17 if dim else (0.97 if active or over else 0.42)
		var cap := UITheme.box(color, 12, Color(tone, border), 2 if active or over else 1, pad)
		cap.content_margin_bottom = pad + lower
		if active or over:
			cap.shadow_color = Color(tone, 0.16)
			cap.shadow_size = 4
		b.add_theme_stylebox_override(state, cap)
	b.add_theme_color_override("font_pressed_color", tone.lightened(0.55))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
