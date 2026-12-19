class_name OrganicBox
extends StyleBox
## A living-membrane panel: a softly wobbling cell outline with a translucent body, a brighter
## membrane rim, a glossy highlight and a few organelles. Used for the parts of the UI the player
## *acts* with (build tray, abilities, evolution, menu buttons); the read-outs use the monitor look.
## The wobble follows real time, so the owner should queue_redraw() every frame (or let it rest).

var tint := Color(1.0, 0.50, 0.62)     # membrane colour
var body := Color(0.20, 0.06, 0.14, 0.86)
var wobble := 1.6                       # px
var radius := 18.0
var organelles := 3
var seed_value := 0
var highlight := 1.0                    # 0..1, hover / pressed boost
var animate := true
## Only the glow and the rim (no body, gloss or organelles): a focus ring drawn over the normal cell.
var outline_only := false

func _draw(to_canvas_item: RID, rect: Rect2) -> void:
	if rect.size.x < 12.0 or rect.size.y < 12.0:
		return
	var t: float = float(Time.get_ticks_msec()) / 1000.0 if animate else 0.0
	var r: float = minf(radius, minf(rect.size.x, rect.size.y) * 0.5)
	var outer := _outline(rect, r, t, 0.0)
	var inner := _outline(rect.grow(-3.0), maxf(2.0, r - 3.0), t, 0.7)
	# soft outer glow
	var glow := _outline(rect.grow(4.0), r + 4.0, t, 0.3)
	RenderingServer.canvas_item_add_polygon(to_canvas_item, glow, PackedColorArray([Color(tint, 0.10 * (0.6 + 0.4 * highlight))]))
	if outline_only:
		# a closed rim line around the cell (the normal box underneath supplies the body)
		var ring := outer.duplicate()
		ring.append(outer[0])
		RenderingServer.canvas_item_add_polyline(to_canvas_item, ring, PackedColorArray([Color(tint, 0.35 + 0.5 * highlight)]), 2.5, true)
		return
	# membrane rim, then the cytoplasm
	RenderingServer.canvas_item_add_polygon(to_canvas_item, outer, PackedColorArray([Color(tint, 0.55 + 0.25 * highlight)]))
	var b := body.lerp(Color(tint.darkened(0.55), body.a), 0.18 * highlight)
	RenderingServer.canvas_item_add_polygon(to_canvas_item, inner, PackedColorArray([b]))
	# glossy highlight along the top-left
	var hl := PackedVector2Array()
	var n := 10
	for i in n + 1:
		var a: float = PI * 1.05 + PI * 0.4 * float(i) / float(n)
		hl.append(rect.position + Vector2(r, r) + Vector2(cos(a), sin(a)) * (r - 5.0))
	if rect.size.x > r * 2.0 + 20.0:
		hl.append(rect.position + Vector2(minf(rect.size.x * 0.45, rect.size.x - r), 5.0))
	RenderingServer.canvas_item_add_polyline(to_canvas_item, hl, PackedColorArray([Color(1, 1, 1, 0.22)]), 2.0, true)
	# organelles drifting near the rim: only in the side bands, never under centred text
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value + int(rect.size.x * 7.0 + rect.size.y)
	for k in organelles:
		var fx: float = rng.randf_range(0.04, 0.14)
		if k % 2 == 1:
			fx = 1.0 - fx
		var p := rect.position + Vector2(fx * rect.size.x, rng.randf_range(0.3, 0.72) * rect.size.y)
		p += Vector2(sin(t * 0.7 + float(k) * 2.1), cos(t * 0.6 + float(k))) * 2.0
		var rad: float = rng.randf_range(1.6, 3.2)
		RenderingServer.canvas_item_add_circle(to_canvas_item, p, rad + 1.2, Color(tint, 0.18))
		RenderingServer.canvas_item_add_circle(to_canvas_item, p, rad, Color(tint.lightened(0.3), 0.32))

## Rounded-rect outline with a slow travelling wobble (amplitude `wobble`).
func _outline(rect: Rect2, r: float, t: float, phase: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var corners := [
		[rect.position + Vector2(rect.size.x - r, r), -PI * 0.5],
		[rect.position + Vector2(rect.size.x - r, rect.size.y - r), 0.0],
		[rect.position + Vector2(r, rect.size.y - r), PI * 0.5],
		[rect.position + Vector2(r, r), PI],
	]
	var per := 7
	var idx := 0
	for c in corners:
		var ctr: Vector2 = c[0]
		var a0: float = c[1]
		for i in per + 1:
			var a: float = a0 + PI * 0.5 * float(i) / float(per)
			var dir := Vector2(cos(a), sin(a))
			var w: float = wobble * sin(t * 1.6 + float(idx) * 0.9 + phase + float(seed_value)) * 0.7 \
				+ wobble * 0.3 * sin(t * 2.7 + float(idx) * 1.7)
			pts.append(ctr + dir * (r + w))
			idx += 1
	# long straight edges get a few wobble points too, so they breathe
	var out := PackedVector2Array()
	for i in pts.size():
		var a := pts[i]
		var b := pts[(i + 1) % pts.size()]
		out.append(a)
		var seg := a.distance_to(b)
		if seg > 40.0:
			var steps := int(seg / 28.0)
			var nrm := (b - a).normalized().orthogonal()
			for k in range(1, steps):
				var f := float(k) / float(steps)
				var w2: float = wobble * sin(t * 1.3 + f * 6.0 + float(i) + phase + float(seed_value))
				out.append(a.lerp(b, f) - nrm * w2)
	return out

func _get_draw_rect(rect: Rect2) -> Rect2:
	return rect.grow(6.0)
