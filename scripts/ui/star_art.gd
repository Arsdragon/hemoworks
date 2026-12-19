class_name StarArt
extends RefCounted
## Shared star drawing for ratings: a plump five-point star with rounded tips, a gold gradient,
## faceted bevels lit from the top-left (a cut-gem look), a dark rim, a soft halo and a glint.
## An unearned star is an engraved, slightly sunken slot. Used by the result card (Widgets.Stars),
## the Host map ward nodes and the ward card (CampaignMap.StarRow).

const GOLD_TOP := Color(1.0, 0.96, 0.66)
const GOLD_MID := Color(1.0, 0.80, 0.28)
const GOLD_DEEP := Color(0.93, 0.50, 0.13)
const RIM := Color(0.50, 0.22, 0.04, 0.9)
const LIGHT := Vector2(-0.55, -0.83)   # light comes from the top-left

static var _glow_tex: GradientTexture2D

## A soft warm bloom behind an earned star. Draw every glow of a row first, then the bodies, so a
## glow never lies over its neighbour. `step` = distance between star centres (limits the bloom).
static func draw_glow(ci: CanvasItem, c: Vector2, r: float, step: float = 1000.0, alpha: float = 1.0) -> void:
	if alpha <= 0.0:
		return
	if _glow_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1.0, 0.90, 0.58, 0.55))
		g.set_color(1, Color(1.0, 0.80, 0.35, 0.0))
		g.add_point(0.42, Color(1.0, 0.84, 0.42, 0.20))
		_glow_tex = GradientTexture2D.new()
		_glow_tex.gradient = g
		_glow_tex.fill = GradientTexture2D.FILL_RADIAL
		_glow_tex.fill_from = Vector2(0.5, 0.5)
		_glow_tex.fill_to = Vector2(1.0, 0.5)
		_glow_tex.width = 64
		_glow_tex.height = 64
	var gr: float = minf(r * 1.7, step * 0.62)
	ci.draw_texture_rect(_glow_tex, Rect2(c - Vector2(gr, gr), Vector2(gr, gr) * 2.0), false, Color(1, 1, 1, alpha))

## Shine position for star i of a row at time t: a light band crosses the row for 0.5 s every 3.2 s.
static func shine_at(t: float, i: int) -> float:
	return fposmod(t, 3.2) / 0.5 - 0.12 * float(i)

## The star outline: 10 points, then two rounds of corner cutting for soft tips.
static func outline(c: Vector2, r: float, inner: float = 0.5) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for k in 10:
		var a: float = -PI * 0.5 + TAU * float(k) / 10.0
		var rr: float = r * 1.07 if k % 2 == 0 else r * inner * 1.04
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	for _i in 2:
		var cut := PackedVector2Array()
		var n := pts.size()
		for k in n:
			var p: Vector2 = pts[k]
			var q: Vector2 = pts[(k + 1) % n]
			cut.append(p.lerp(q, 0.2))
			cut.append(p.lerp(q, 0.8))
		pts = cut
	return pts

## lit: earned (gold) or empty (engraved). shine: 0..1 position of a diagonal light band sweeping
## across the star (outside 0..1 = none; see shine_at). pop: scale for appear animations. alpha: fade.
## The bloom is NOT drawn here: call draw_glow for the whole row first.
static func draw(ci: CanvasItem, c: Vector2, r: float, lit: bool, shine: float = -1.0, pop: float = 1.0, alpha: float = 1.0) -> void:
	if r * pop < 0.5 or alpha <= 0.0:
		return
	var rr: float = r * pop
	if not lit:
		_draw_slot(ci, c, rr, alpha)
		return
	# drop shadow
	var shadow := outline(c + Vector2(0.0, rr * 0.12), rr)
	ci.draw_colored_polygon(shadow, Color(0.12, 0.04, 0.02, 0.35 * alpha))
	# body: a vertical gold gradient
	var body := outline(c, rr)
	var cols := PackedColorArray()
	for p in body:
		var k: float = clampf((p.y - (c.y - rr)) / (rr * 2.0), 0.0, 1.0)
		var col: Color = GOLD_TOP.lerp(GOLD_MID, k * 1.6) if k < 0.62 else GOLD_MID.lerp(GOLD_DEEP, (k - 0.62) / 0.38)
		cols.append(Color(col, alpha))
	ci.draw_polygon(body, cols)
	# facets: ten triangles from the centre, each lit by how much it faces the light
	var tips := PackedVector2Array()
	for k in 10:
		var a: float = -PI * 0.5 + TAU * float(k) / 10.0
		var tr: float = rr * 0.98 if k % 2 == 0 else rr * 0.5
		tips.append(c + Vector2(cos(a), sin(a)) * tr)
	var core: Vector2 = c + Vector2(0.0, -rr * 0.04)
	for k in 10:
		var p1: Vector2 = tips[k]
		var p2: Vector2 = tips[(k + 1) % 10]
		var mid: Vector2 = ((p1 + p2) * 0.5 - c).normalized()
		var lum: float = mid.dot(LIGHT)                       # -1..1
		var shade: Color
		if lum > 0.0:
			shade = Color(1.0, 0.98, 0.85, 0.30 * lum)
		else:
			shade = Color(0.55, 0.22, 0.0, 0.26 * -lum)
		shade.a *= alpha
		ci.draw_colored_polygon(PackedVector2Array([core, p1, p2]), shade)
	# shine: a diagonal light band clipped to the star
	if shine >= 0.0 and shine <= 1.0:
		var d := Vector2(0.7071, 0.7071)
		var n := Vector2(-0.7071, 0.7071)
		var off: float = lerpf(-1.4 * rr, 1.4 * rr, shine)
		var band := PackedVector2Array([
			c + d * (off - 0.18 * rr) + n * 2.0 * rr, c + d * (off + 0.18 * rr) + n * 2.0 * rr,
			c + d * (off + 0.18 * rr) - n * 2.0 * rr, c + d * (off - 0.18 * rr) - n * 2.0 * rr])
		for poly in Geometry2D.intersect_polygons(body, band):
			ci.draw_colored_polygon(poly, Color(1.0, 1.0, 0.95, 0.45 * alpha))
	# rim and an inner bright edge
	var ring := body.duplicate()
	ring.append(body[0])
	ci.draw_polyline(ring, Color(RIM, RIM.a * alpha), maxf(1.0, rr * 0.075), true)
	var inner := outline(c, rr * 0.86)
	inner.append(inner[0])
	ci.draw_polyline(inner, Color(1.0, 0.97, 0.80, 0.30 * alpha), maxf(1.0, rr * 0.05), true)
	# glint: a four-point sparkle on the upper-left arm
	sparkle(ci, c + Vector2(-rr * 0.30, -rr * 0.38), rr * 0.32, Color(1.0, 1.0, 0.96, 0.9 * alpha))

static func _draw_slot(ci: CanvasItem, c: Vector2, r: float, alpha: float) -> void:
	var body := outline(c, r)
	ci.draw_colored_polygon(body, Color(0.07, 0.04, 0.10, 0.62 * alpha))
	# sunken: the top edge in shadow, the bottom edge catching light
	var n := body.size()
	for k in n:
		var p: Vector2 = body[k]
		var q: Vector2 = body[(k + 1) % n]
		var down: float = (((p + q) * 0.5) - c).normalized().y
		var col := Color(0.78, 0.72, 0.90, 0.38 * maxf(0.0, down) * alpha) if down > 0.0 \
			else Color(0.0, 0.0, 0.0, 0.45 * -down * alpha)
		ci.draw_line(p, q, col, maxf(1.0, r * 0.08), true)
	var ring := body.duplicate()
	ring.append(body[0])
	ci.draw_polyline(ring, Color(0.62, 0.57, 0.72, 0.32 * alpha), 1.0, true)

## A four-point twinkle (glints, sparkle bursts).
static func sparkle(ci: CanvasItem, c: Vector2, s: float, col: Color, rot: float = 0.0) -> void:
	if s < 0.4:
		return
	var pts := PackedVector2Array()
	for k in 8:
		var a: float = rot + TAU * float(k) / 8.0
		var rr: float = s if k % 2 == 0 else s * 0.22
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	ci.draw_colored_polygon(pts, col)
	ci.draw_circle(c, s * 0.18, Color(1, 1, 1, col.a))


## The particles of one sparkle burst (angle, speed, size). Make once, then draw_burst each frame.
static func make_burst(n: int) -> Array:
	var parts: Array = []
	for k in n:
		parts.append({"a": TAU * float(k) / float(maxi(1, n)) + randf_range(-0.2, 0.2),
			"v": randf_range(0.9, 1.5), "s": randf_range(0.5, 1.0)})
	return parts

## Sparkles flying out of c plus a quick ring flash: a star landing, a medal popping.
## age/life in seconds; ring_to = how far the ring grows, in multiples of r.
static func draw_burst(ci: CanvasItem, c: Vector2, r: float, parts: Array, age: float, life: float = 0.9,
		ring_to: float = 2.05, col: Color = Color(1.0, 0.92, 0.6)) -> void:
	if age < 0.0 or age >= life:
		return
	var k: float = age / life
	var fade: float = 1.0 - k
	for prt in parts:
		var d: float = r * (0.9 + 1.6 * float(prt["v"]) * (1.0 - pow(1.0 - k, 2.0)))
		var pos: Vector2 = c + Vector2(cos(float(prt["a"])), sin(float(prt["a"]))) * d
		sparkle(ci, pos, r * 0.22 * float(prt["s"]) * fade, Color(col, col.a * fade), age * 3.0)
	var ring_life: float = minf(0.35, life * 0.45)
	if age < ring_life:
		var u: float = age / ring_life
		ci.draw_arc(c, r * lerpf(1.0, ring_to, 1.0 - pow(1.0 - u, 2.0)), 0.0, TAU, 40,
			Color(1.0, 0.9, 0.55, 0.5 * (1.0 - u)), 2.0, true)

## Ease-out-back (0..1 -> overshoots to ~1.1, settles at 1): pops and lands.
static func ease_back(u: float, c1: float = 1.9) -> float:
	u = clampf(u, 0.0, 1.0)
	return 1.0 + (c1 + 1.0) * pow(u - 1.0, 3.0) + c1 * pow(u - 1.0, 2.0)

## A round gold medal (achievements): a warm bloom, a deep-gold edge, a gradient face with a bevel,
## a highlight on the top-left and a dark rim. Engrave the icon on top in ENGRAVE.
const ENGRAVE := Color(0.36, 0.15, 0.03, 0.9)

static func draw_medal(ci: CanvasItem, c: Vector2, r: float, alpha: float = 1.0, glow: bool = true) -> void:
	if r < 0.5 or alpha <= 0.0:
		return
	if glow:
		draw_glow(ci, c, r * 1.3, 1000.0, alpha)          # bloom out to ~2.2 r
	ci.draw_circle(c + Vector2(0.0, r * 0.12), r * 1.02, Color(0.12, 0.04, 0.02, 0.35 * alpha))
	ci.draw_circle(c, r, Color(GOLD_DEEP, alpha))
	# the face: a vertical gold gradient, lifted a touch so the deep edge shows at the bottom
	var face := PackedVector2Array()
	var cols := PackedColorArray()
	var fc: Vector2 = c - Vector2(0.0, r * 0.06)
	var fr: float = r * 0.9
	for i in 32:
		var a: float = TAU * float(i) / 32.0
		var p: Vector2 = fc + Vector2(cos(a), sin(a)) * fr
		face.append(p)
		var k: float = clampf((p.y - (fc.y - fr)) / (fr * 2.0), 0.0, 1.0)
		var col: Color = GOLD_TOP.lerp(GOLD_MID, k * 1.7) if k < 0.6 else GOLD_MID.lerp(GOLD_DEEP, (k - 0.6) / 0.4 * 0.7)
		cols.append(Color(col, alpha))
	ci.draw_polygon(face, cols)
	# a stamped inner ring: shadow on top, light below (the face is slightly raised)
	ci.draw_arc(fc, r * 0.74, PI, TAU, 24, Color(0.55, 0.24, 0.02, 0.35 * alpha), maxf(1.0, r * 0.06), true)
	ci.draw_arc(fc, r * 0.74, 0.0, PI, 24, Color(1.0, 0.97, 0.80, 0.35 * alpha), maxf(1.0, r * 0.06), true)
	ci.draw_arc(c, r * 0.78, PI * 1.1, PI * 1.75, 16, Color(1.0, 1.0, 0.9, 0.6 * alpha), maxf(1.0, r * 0.12), true)
	ci.draw_arc(c, r, 0.0, TAU, 40, Color(RIM, RIM.a * alpha), 2.0, true)

## An empty, sunken medal socket (locked achievements): top edge in shadow, bottom edge lit.
static func draw_socket(ci: CanvasItem, c: Vector2, r: float, alpha: float = 1.0) -> void:
	if r < 0.5 or alpha <= 0.0:
		return
	ci.draw_circle(c, r, Color(0.07, 0.04, 0.10, 0.62 * alpha))
	ci.draw_arc(c, r - 1.0, PI, TAU, 24, Color(0.0, 0.0, 0.0, 0.45 * alpha), maxf(1.0, r * 0.09), true)
	ci.draw_arc(c, r - 1.0, 0.0, PI, 24, Color(0.78, 0.72, 0.90, 0.30 * alpha), maxf(1.0, r * 0.07), true)
	ci.draw_arc(c, r, 0.0, TAU, 40, Color(0.62, 0.57, 0.72, 0.32 * alpha), 1.0, true)

## A small padlock (locked medals).
static func draw_lock(ci: CanvasItem, c: Vector2, s: float, col: Color) -> void:
	ci.draw_arc(c + Vector2(0.0, -s * 0.25), s * 0.42, PI, TAU, 12, col, maxf(1.2, s * 0.16), true)
	ci.draw_rect(Rect2(c + Vector2(-s * 0.6, -s * 0.25), Vector2(s * 1.2, s * 0.95)), col)
	ci.draw_circle(c + Vector2(0.0, s * 0.18), s * 0.14, Color(0.07, 0.04, 0.10, col.a))


# ------------------------------------------------------------------ achievement glyphs

## Every achievement gets its own glyph (data/achievements.json only knows six kinds, so several
## medals used to look the same). Unknown ids fall back to the data's "icon".
const ACH_ICONS := {
	"FIRST_PULSE": "pulse", "TUTORIAL": "cell", "ARTERY": "artery", "QUARANTINE": "valve",
	"WAVE10": "shield", "MOTHER": "mother", "CAMPAIGN": "heart", "HARD": "crown",
	"NO_LOSS": "heart_shield", "EVOLVED": "branch", "CHRONIC30": "thermo", "CLEAN_BLOOD": "drop",
	"FIRST_DNA": "dna", "NEW_CELL": "sprout", "MATURITY": "chevrons", "GENOME_10": "genome",
	"ARK_SAVED": "ark", "ALL_STARS": "stars3",
}

static func ach_icon(id: String, fallback: String = "star") -> String:
	return str(ACH_ICONS.get(id, fallback))

## A gold medal with the achievement glyph stamped into it (a light edge under a dark cut).
static func draw_ach_medal(ci: CanvasItem, c: Vector2, r: float, kind: String, alpha: float = 1.0, glow: bool = true) -> void:
	draw_medal(ci, c, r, alpha, glow)
	if r < 3.0 or alpha <= 0.0:
		return
	var ic: Vector2 = c - Vector2(0.0, r * 0.06)
	draw_ach_icon(ci, kind, ic + Vector2(0.0, maxf(1.0, r * 0.045)), r * 0.5, Color(1.0, 0.97, 0.80, 0.55 * alpha))
	draw_ach_icon(ci, kind, ic, r * 0.5, Color(ENGRAVE, ENGRAVE.a * alpha))

## A locked medal: the sunken socket, the glyph faintly pressed in and a small padlock.
static func draw_ach_locked(ci: CanvasItem, c: Vector2, r: float, kind: String, alpha: float = 1.0) -> void:
	draw_socket(ci, c, r, alpha)
	if r < 3.0 or alpha <= 0.0:
		return
	draw_ach_icon(ci, kind, c, r * 0.5, Color(0.58, 0.76, 0.82, 0.35 * alpha))
	draw_lock(ci, c + Vector2(r * 0.68, r * 0.62), r * 0.34, Color(0.78, 0.74, 0.88, 0.85 * alpha))

static func _u(c: Vector2, r: float, pts: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(c + Vector2(float(p[0]), float(p[1])) * r)
	return out

static func _star_pts(c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 10:
		var a: float = -PI * 0.5 + PI * float(i) / 5.0
		var rr: float = r if i % 2 == 0 else r * 0.46
		pts.append(c + Vector2(cos(a), sin(a)) * rr)
	return pts

static func _heart_pts(c: Vector2, r: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 36:
		var t: float = TAU * float(i) / 36.0
		var x: float = 16.0 * pow(sin(t), 3)
		var y: float = -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
		pts.append(c + Vector2(x, y + 1.5) * (r / 16.5))
	return pts

static func _shield_pts(c: Vector2, r: float) -> PackedVector2Array:
	return _u(c, r, [[0.0, -0.95], [0.82, -0.6], [0.72, 0.3], [0.0, 0.95], [-0.72, 0.3], [-0.82, -0.6], [0.0, -0.95]])

## One glyph, about 2r across, in a single colour (engraved on medals, dimmed on locked ones).
static func draw_ach_icon(ci: CanvasItem, kind: String, c: Vector2, r: float, col: Color) -> void:
	if r <= 0.5:
		return
	var w: float = maxf(1.3, r * 0.17)
	match kind:
		"pulse":
			ci.draw_polyline(_u(c, r, [[-1.0, 0.15], [-0.52, 0.15], [-0.36, -0.12], [-0.2, 0.15], [-0.06, 0.15],
				[0.1, -0.85], [0.28, 0.8], [0.44, 0.15], [1.0, 0.15]]), col, w, true)
		"cell":
			ci.draw_arc(c, r * 0.86, 0.0, TAU, 32, col, w, true)
			ci.draw_circle(c + Vector2(0.12, -0.06) * r, r * 0.34, col)
			ci.draw_circle(c + Vector2(-0.46, 0.36) * r, r * 0.13, col)
			ci.draw_circle(c + Vector2(0.42, 0.46) * r, r * 0.1, col)
		"artery":
			var a: Vector2 = c + Vector2(-0.88, 0.55) * r
			var b: Vector2 = c + Vector2(0.88, -0.55) * r
			ci.draw_line(a, b, col, r * 0.42, true)
			ci.draw_circle(a, r * 0.21, col)
			ci.draw_circle(b, r * 0.21, col)
			var m: Vector2 = c + Vector2(0.05, -0.03) * r
			var e: Vector2 = c + Vector2(0.42, 0.82) * r
			ci.draw_line(m, e, col, r * 0.24, true)
			ci.draw_circle(e, r * 0.12, col)
		"valve":
			var l: Vector2 = c + Vector2(-0.95, 0.12) * r
			var rt: Vector2 = c + Vector2(0.95, 0.12) * r
			ci.draw_line(l, rt, col, r * 0.34, true)
			ci.draw_circle(l, r * 0.17, col)
			ci.draw_circle(rt, r * 0.17, col)
			ci.draw_line(c + Vector2(0.15, -0.62) * r, c + Vector2(0.15, 0.82) * r, col, r * 0.24, true)
			var v: Vector2 = c + Vector2(-0.5, -0.5) * r
			ci.draw_circle(v, r * 0.17, col)
			for k in 6:
				var ang: float = TAU * float(k) / 6.0
				ci.draw_line(v, v + Vector2(cos(ang), sin(ang)) * r * 0.3, col, maxf(1.0, w * 0.6), true)
		"shield":
			ci.draw_polyline(_shield_pts(c, r), col, w, true)
			ci.draw_polyline(_u(c, r, [[-0.36, 0.0], [-0.08, 0.3], [0.4, -0.3]]), col, w * 1.25, true)
		"heart_shield":
			ci.draw_polyline(_shield_pts(c, r), col, w, true)
			ci.draw_colored_polygon(_heart_pts(c + Vector2(0.0, -0.02) * r, r * 0.46), col)
		"mother":
			ci.draw_circle(c, r * 0.44, col)
			for k in 7:
				var ang2: float = TAU * float(k) / 7.0 + 0.3
				var d := Vector2(cos(ang2), sin(ang2))
				ci.draw_line(c + d * r * 0.4, c + d * r * 0.68, col, maxf(1.0, w * 0.8), true)
				ci.draw_circle(c + d * r * 0.72, r * 0.1, col)
			for ang3 in [-0.6, 1.9, 3.7]:
				ci.draw_circle(c + Vector2(cos(float(ang3)), sin(float(ang3))) * r * 1.0, r * 0.13, col)
		"heart":
			ci.draw_colored_polygon(_heart_pts(c, r * 0.92), col)
		"crown":
			ci.draw_colored_polygon(_u(c, r, [[-0.86, 0.5], [-0.86, -0.32], [-0.44, 0.06], [0.0, -0.6],
				[0.44, 0.06], [0.86, -0.32], [0.86, 0.5]]), col)
			ci.draw_line(c + Vector2(-0.86, 0.74) * r, c + Vector2(0.86, 0.74) * r, col, w, true)
			for p in [[-0.86, -0.46], [0.0, -0.76], [0.86, -0.46]]:
				ci.draw_circle(c + Vector2(float(p[0]), float(p[1])) * r, r * 0.13, col)
		"branch":
			var root: Vector2 = c + Vector2(0.0, 0.82) * r
			var fork: Vector2 = c + Vector2(0.0, 0.12) * r
			ci.draw_line(root, fork, col, w, true)
			for p2 in [[-0.62, -0.5], [0.0, -0.78], [0.62, -0.5]]:
				var tip: Vector2 = c + Vector2(float(p2[0]), float(p2[1])) * r
				ci.draw_line(fork, tip, col, w, true)
				ci.draw_circle(tip, r * 0.18, col)
			ci.draw_circle(fork, r * 0.12, col)
			ci.draw_circle(root, r * 0.14, col)
		"thermo":
			ci.draw_line(c + Vector2(-0.17, -0.62) * r, c + Vector2(-0.17, 0.34) * r, col, w * 0.8, true)
			ci.draw_line(c + Vector2(0.17, -0.62) * r, c + Vector2(0.17, 0.34) * r, col, w * 0.8, true)
			ci.draw_arc(c + Vector2(0.0, -0.62) * r, r * 0.17, PI, TAU, 10, col, w * 0.8, true)
			ci.draw_circle(c + Vector2(0.0, 0.56) * r, r * 0.32, col)
			ci.draw_line(c + Vector2(0.0, 0.4) * r, c + Vector2(0.0, -0.22) * r, col, r * 0.13, true)
			for ty in [-0.42, -0.16, 0.1]:
				ci.draw_line(c + Vector2(0.32, float(ty)) * r, c + Vector2(0.52, float(ty)) * r, col, maxf(1.0, w * 0.6), true)
		"drop":
			var pts := PackedVector2Array([c + Vector2(0.0, -0.95) * r])
			var bc: Vector2 = c + Vector2(0.0, 0.26) * r
			for k in 15:
				var ang4: float = deg_to_rad(-25.0) + deg_to_rad(230.0) * float(k) / 14.0
				pts.append(bc + Vector2(cos(ang4), sin(ang4)) * r * 0.6)
			ci.draw_colored_polygon(pts, col)
			sparkle(ci, c + Vector2(0.62, -0.58) * r, r * 0.3, col)
		"dna":
			var pa := PackedVector2Array()
			var pb := PackedVector2Array()
			for i in 18:
				var t: float = float(i) / 17.0
				var s: float = sin(t * TAU * 1.35)
				var y: float = c.y - r + t * r * 2.0
				pa.append(Vector2(c.x + s * r * 0.55, y))
				pb.append(Vector2(c.x - s * r * 0.55, y))
			ci.draw_polyline(pa, col, w, true)
			ci.draw_polyline(pb, col, w, true)
			for k in 3:
				var t2: float = (float(k) + 0.5) / 3.0
				var s2: float = sin(t2 * TAU * 1.35)
				var y2: float = c.y - r + t2 * r * 2.0
				ci.draw_line(Vector2(c.x + s2 * r * 0.55, y2), Vector2(c.x - s2 * r * 0.55, y2), col, maxf(1.0, w * 0.6), true)
		"sprout":
			var cc: Vector2 = c + Vector2(-0.2, 0.18) * r
			ci.draw_arc(cc, r * 0.62, 0.0, TAU, 28, col, w, true)
			ci.draw_circle(cc, r * 0.2, col)
			ci.draw_circle(c + Vector2(0.56, -0.5) * r, r * 0.33, col)
		"chevrons":
			for k in 3:
				var y3: float = 0.62 - float(k) * 0.52
				ci.draw_polyline(_u(c, r, [[-0.7, y3 + 0.22], [0.0, y3 - 0.22], [0.7, y3 + 0.22]]), col, r * 0.2, true)
		"genome":
			for k in 10:
				var ang5: float = -PI * 0.5 + TAU * float(k) / 10.0
				ci.draw_circle(c + Vector2(cos(ang5), sin(ang5)) * r * 0.78, r * 0.13, col)
			ci.draw_colored_polygon(_star_pts(c, r * 0.36), col)
		"ark":
			var hull := PackedVector2Array()
			for k in 20:
				var ang6: float = TAU * float(k) / 20.0
				hull.append(c + Vector2(cos(ang6) * 0.8 + 0.12, sin(ang6) * 0.42) * r)
			hull.append(hull[0])
			ci.draw_polyline(hull, col, w, true)
			ci.draw_colored_polygon(_u(c, r, [[-0.62, 0.0], [-1.0, -0.42], [-0.92, 0.0], [-1.0, 0.42]]), col)
			ci.draw_colored_polygon(_heart_pts(c + Vector2(0.18, -0.02) * r, r * 0.3), col)
		"stars3":
			ci.draw_colored_polygon(_star_pts(c + Vector2(0.0, -0.28) * r, r * 0.5), col)
			ci.draw_colored_polygon(_star_pts(c + Vector2(-0.62, 0.42) * r, r * 0.34), col)
			ci.draw_colored_polygon(_star_pts(c + Vector2(0.62, 0.42) * r, r * 0.34), col)
		"virus":
			ci.draw_circle(c, r * 0.55, col)
			for k in 8:
				var ang7: float = TAU * float(k) / 8.0
				var d2 := Vector2(cos(ang7), sin(ang7))
				ci.draw_line(c + d2 * r * 0.5, c + d2 * r * 0.88, col, maxf(1.0, w * 0.8), true)
				ci.draw_circle(c + d2 * r * 0.9, r * 0.12, col)
		_:
			ci.draw_colored_polygon(_star_pts(c, r * 0.95), col)
