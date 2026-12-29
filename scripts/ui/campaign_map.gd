class_name CampaignMap
extends PanelContainer
## "Ark map": campaign ward selection (owner: agent "campaign_ui").
## A stylised cross-section of the living Ark with one node per ward, joined by
## glowing vessel paths, plus a detail card (waves, conditions, reward, stars,
## difficulty) on the right. The Genome is opened on top of this panel.
## Keyboard: Esc closes, arrows/Tab move between wards, Enter starts the selected one.

signal closed
signal tutorial_requested

const Survey = preload("res://scripts/ui/ward_plan.gd")
var survey: Survey
var _inspect: Button

## Ward coordinates belong to the painting only. The campaign graph and rules come from Meta.
const DIFFS := ["easy", "normal", "hard"]
const MOD_LABELS := {
	"toxin_out": "CM_MOD_TOXIN",
	"o2_out": "CM_MOD_O2",
	"pathogen_speed": "CM_MOD_PATHOGEN",
	"glucose_out": "CM_MOD_GLUCOSE",
	"vessel_capacity": "CM_MOD_VESSEL",
}
## Modifiers where a value above 1 helps the player (everything else: above 1 hurts).
const MOD_GOOD_UP := ["o2_out", "glucose_out", "vessel_capacity"]
const MAP_IMAGE := "res://assets/branding/ark_map.png"


## Row of 0..3 stars.
class StarRow extends Control:
	var stars: int = 0
	var max_stars: int = 3
	var star_radius: float = 8.0
	var gap: float = 8.0
	var dim: bool = false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		# tall enough for the glow, so it never bleeds into the lines above and below
		custom_minimum_size = Vector2(
			float(max_stars) * (star_radius * 2.0 + gap),
			star_radius * 3.4)

	func set_stars(n: int, is_dim: bool = false) -> void:
		stars = n
		dim = is_dim
		queue_redraw()

	func _process(_delta: float) -> void:
		if stars > 0 and not dim and not bool(Game.settings.get("reduced_motion", false)):
			queue_redraw()   # the glint runs round the earned stars

	func _draw() -> void:
		var r: float = star_radius
		var step: float = r * 2.0 + gap
		var total: float = step * float(max_stars) - gap
		var x0: float = (size.x - total) * 0.5 + r
		var y: float = size.y * 0.5
		var t: float = float(Time.get_ticks_msec()) / 1000.0
		for i in max_stars:
			if i < stars and not dim:
				StarArt.draw_glow(self, Vector2(x0 + step * float(i), y), r, step)
		for i in max_stars:
			var c := Vector2(x0 + step * float(i), y)
			var lit: bool = i < stars and not dim
			StarArt.draw(self, c, r, lit, StarArt.shine_at(t, i) if lit else -1.0)


## The Ark cross-section: hull, chambers, vessel paths between wards and the ward nodes.
class ArkMapView extends Control:
	const STOPS := {
		"airlock": Vector2(0.137, 0.555), "lymph_lagoon": Vector2(0.270, 0.439),
		"chem_works": Vector2(0.391, 0.577), "thin_air": Vector2(0.508, 0.427),
		"phage_nest": Vector2(0.622, 0.562), "drill_core": Vector2(0.753, 0.402),
		"ark_heart": Vector2(0.872, 0.531), "allergy": Vector2(0.295, 0.155),
		"thrombosis": Vector2(0.416, 0.795), "tumor": Vector2(0.655, 0.144),
		"autoimmune": Vector2(0.750, 0.790),
	}
	const EMBLEMS := {
		"airlock": "mucus", "lymph_lagoon": "lymph_node", "chem_works": "toxin",
		"thin_air": "lung", "phage_nest": "sugar", "drill_core": "plaque",
		"ark_heart": "heart", "allergy": "pollen", "thrombosis": "clot",
		"tumor": "tumor", "autoimmune": "antibody",
	}
	signal node_pressed(index: int)
	signal node_hovered(index: int)

	var levels: Array = []
	var selected_index: int = -1
	var hover_index: int = -1
	var phase: float = 0.0
	## 0..1 since the last selection: the amber ring locks on like a reticle
	var sel_t: float = 1.0
	## ward id -> 0..1: a newly opened ward being revealed (the path grows, the lock melts)
	var reveal := {}
	## ward id -> 0..1: reduced-motion version of the reveal, a ring that flashes and fades
	var flash := {}
	var _image: Texture2D = null
	var _vignette: GradientTexture2D = null
	var _font: Font = null
	var _plate: StyleBox = null
	var _plate3: StyleBox = null
	var _pill: StyleBox = null

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		clip_contents = true
		resized.connect(queue_redraw)
		_font = ArkArt.font(700)
		_plate = UITheme.box(Color(0.06, 0.04, 0.10, 0.80), 10, Color(UITheme.AMBER, 0.10), 1, 0)
		_plate3 = UITheme.box(Color(0.06, 0.04, 0.10, 0.80), 10, Color(UITheme.AMBER, 0.28), 1, 0)
		# ward names sit on near-solid pills, so the map art does not show through the letters
		_pill = UITheme.box(Color(0.06, 0.04, 0.10, 0.92), 10, Color(1, 1, 1, 0.08), 1, 0)
		if ResourceLoader.exists(MAP_IMAGE):
			var res = load(MAP_IMAGE)
			if res is Texture2D:
				_image = res as Texture2D
		var gr := Gradient.new()
		gr.set_color(0, Color(0.05, 0.03, 0.09, 0.0))
		gr.set_color(1, Color(0.012, 0.024, 0.085, 0.33))
		gr.add_point(0.62, Color(0.05, 0.03, 0.09, 0.0))
		_vignette = GradientTexture2D.new()
		_vignette.gradient = gr
		_vignette.fill = GradientTexture2D.FILL_RADIAL
		_vignette.fill_from = Vector2(0.5, 0.5)
		_vignette.fill_to = Vector2(1.05, 0.5)
		_vignette.width = 256
		_vignette.height = 256

	## The silhouette spans the map. The upper and lower margins can bleed into the frame.
	func image_rect() -> Rect2:
		var aspect := 4.0 / 3.0
		var w: float = size.x
		var h: float = w / aspect
		if h < size.y:
			h = size.y
			w = h * aspect
		return Rect2((size - Vector2(w, h)) * 0.5, Vector2(w, h))

	func _process(delta: float) -> void:
		var reduced: bool = bool(Game.settings.get("reduced_motion", false))
		var motion: float = 0.0 if reduced else 1.0
		phase = fmod(phase + delta * motion, 100.0)
		sel_t = 1.0 if reduced else minf(1.0, sel_t + delta * 4.0)
		queue_redraw()

	func node_center(i: int) -> Vector2:
		if i < 0 or i >= levels.size():
			return Vector2.ZERO
		var lv: Dictionary = levels[i]
		var fx: float = float(lv.get("x", 0.5))
		var fy: float = float(lv.get("y", 0.5))
		if _image != null:
			var ir := image_rect()
			var uv: Vector2 = STOPS.get(str(lv.get("id", "")), Vector2(fx, fy))
			if bool(lv.get("side", false)):
				return uv * size
			return ir.position + uv * ir.size
		return Vector2(fx * size.x, fy * size.y)

	func _node_radius() -> float:
		return clampf(minf(size.x, size.y) * 0.042, 18.0, 30.0)

	func _draw() -> void:
		if size.x < 40.0 or size.y < 40.0:
			return
		var full := Rect2(Vector2.ZERO, size)
		draw_style_box(UITheme.screen_box(Color(0.03, 0.04, 0.07, 1.0), Color(UITheme.BORDER, 0.3), 0, 0.0, 14.0), full)
		if _image != null:
			var ir := image_rect()
			draw_texture_rect(_image, ir, false)
			draw_texture_rect(_vignette, ir, false)
			# slow drifting motes over the painting
			var rng := RandomNumberGenerator.new()
			rng.seed = 4242
			for i in 26:
				var base := Vector2(rng.randf(), rng.randf())
				var sp: float = rng.randf_range(0.004, 0.012)
				var p := Vector2(fposmod(base.x + phase * sp, 1.0), fposmod(base.y - phase * sp * 0.5, 1.0))
				var a: float = 0.10 + 0.10 * sin(phase * 1.3 + float(i))
				draw_circle(ir.position + p * ir.size, rng.randf_range(1.2, 2.8), Color(1.0, 0.88, 0.94, a))
		else:
			var hull := Rect2(size * Vector2(0.035, 0.055), size * Vector2(0.93, 0.89))
			draw_style_box(UITheme.box(Color(0.15, 0.10, 0.23, 0.96), int(hull.size.y * 0.14),
				Color(UITheme.PINK, 0.26), 2, 0), hull)
			_draw_chambers(hull)
			_draw_hull_dots(hull)
		_draw_paths()
		_draw_nodes()
		_draw_star_rows()   # above the selection / hover rings, under the names
		_draw_labels()

	func _draw_chambers(hull: Rect2) -> void:
		var specs := [
			Rect2(0.04, 0.10, 0.25, 0.66),
			Rect2(0.33, 0.08, 0.21, 0.32),
			Rect2(0.32, 0.52, 0.27, 0.38),
			Rect2(0.61, 0.24, 0.17, 0.52),
			Rect2(0.79, 0.10, 0.16, 0.30),
			Rect2(0.78, 0.56, 0.17, 0.30),
		]
		var tints := [
			Color(0.96, 0.53, 0.62, 0.10),
			Color(0.72, 0.62, 0.98, 0.10),
			Color(0.62, 0.85, 0.98, 0.07),
			Color(0.98, 0.72, 0.78, 0.07),
			Color(0.80, 0.70, 1.00, 0.08),
			Color(0.55, 0.92, 0.62, 0.05),
		]
		for i in specs.size():
			var f: Rect2 = specs[i]
			var rc := Rect2(hull.position + f.position * hull.size, f.size * hull.size)
			var tint: Color = tints[i % tints.size()]
			draw_style_box(UITheme.box(tint, int(minf(rc.size.x, rc.size.y) * 0.4),
				Color(tint.lightened(0.25), 0.32), 1, 0), rc)

	func _draw_hull_dots(hull: Rect2) -> void:
		var rng := RandomNumberGenerator.new()
		rng.seed = 7717
		for i in 46:
			var p := Vector2(rng.randf(), rng.randf())
			var px := hull.position + p * hull.size
			var rr: float = rng.randf_range(1.5, 4.5)
			draw_circle(px, rr, Color(1.0, 0.85, 0.90, rng.randf_range(0.04, 0.14)))

	func _draw_paths() -> void:
		# one path from every required ward to the ward it opens (the main line plus side branches)
		var pairs: Array = []
		for j in levels.size():
			var lvj: Dictionary = levels[j]
			for req in lvj.get("requires", []):
				var ri: int = -1
				for q in levels.size():
					if str(levels[q].get("id", "")) == str(req):
						ri = q
				if ri >= 0:
					pairs.append([ri, j])
		var trim: float = _node_radius() + 6.0
		for pr in pairs:
			var i: int = int(pr[0])
			var lv: Dictionary = levels[int(pr[1])]
			var nid := str(lv.get("id", ""))
			var open: bool = Meta.level_unlocked(nid)
			var a: Vector2 = node_center(i)
			var b: Vector2 = node_center(int(pr[1]))
			# the link starts and ends at the node rims, not under them
			var span: float = maxf(1.0, a.distance_to(b))
			var t0: float = clampf(trim / span, 0.0, 0.45)
			var pts := _curve(a, b, 28, t0, 1.0 - t0)
			var rv: float = float(reveal.get(nid, 1.0))
			if not open or rv < 1.0:
				# a locked link is a faint dotted capillary (no road-like under-stroke)
				_draw_dotted(a, b, t0, 1.0 - t0)
				if not open or rv <= 0.0:
					continue
				# a newly opened ward: the vessel grows along the capillary towards it
				var grow: float = clampf(rv / 0.6, 0.0, 1.0)
				var part := pts.slice(0, 1 + int(grow * float(pts.size() - 1)))
				if part.size() >= 2:
					draw_polyline(part, Color(0.02, 0.01, 0.04, 0.35), 8.0, true)
					draw_polyline(part, Color(UITheme.PINK, 0.14), 11.0, true)
					draw_polyline(part, Color(UITheme.PINK, 0.75), 3.0, true)
				if grow < 1.0:
					var head: Vector2 = part[part.size() - 1]
					draw_circle(head, 9.0, Color(UITheme.PINK, 0.30))
					draw_circle(head, 4.0, Color(1.0, 0.95, 0.97, 0.95))
				continue
			draw_polyline(pts, Color(0.02, 0.01, 0.04, 0.35), 8.0, true)
			draw_polyline(pts, Color(UITheme.PINK, 0.14), 11.0, true)
			draw_polyline(pts, Color(UITheme.PINK, 0.75), 3.0, true)
			var t: float = lerpf(t0, 1.0 - t0, fmod(phase * 0.22 + float(i) * 0.29, 1.0))
			var p: Vector2 = _curve_at(a, b, t)
			draw_circle(p, 8.0, Color(UITheme.PINK, 0.20))
			draw_circle(p, 3.2, Color(1.0, 0.92, 0.96, 0.95))

	## Small dots about every 10 px along the link between t0 and t1.
	func _draw_dotted(a: Vector2, b: Vector2, t0: float, t1: float) -> void:
		var n: int = clampi(int(a.distance_to(b) * (t1 - t0) / 10.0), 2, 200)
		for k in n + 1:
			var p: Vector2 = _curve_at(a, b, lerpf(t0, t1, float(k) / float(n)))
			draw_circle(p, 1.6, Color(0.85, 0.80, 1.0, 0.64))

	## Level names under the nodes, on a soft dark pill so they read over the painting.
	func _draw_labels() -> void:
		var r: float = _node_radius()
		for i in levels.size():
			var lv: Dictionary = levels[i]
			var nid := str(lv.get("id", ""))
			var c: Vector2 = node_center(i)
			var text := Loc.field(lv, "name")
			var won: bool = Meta.level_won(nid)
			var unlocked: bool = Meta.level_unlocked(nid)
			var fs := 15 if unlocked or i == selected_index else 14
			var tw: float = _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
			# under the star plate of a won ward
			var y: float = c.y + r + (36.0 if won else 14.0)
			var pill := Rect2(Vector2(c.x - tw * 0.5 - 9.0, y), Vector2(tw + 18.0, 21.0))
			pill.position.x = clampf(pill.position.x, 3.0, size.x - pill.size.x - 3.0)
			pill.position.y = minf(pill.position.y, size.y - 24.0)
			draw_style_box(_pill, pill)
			var col: Color = Color(1.0, 0.93, 0.96) if unlocked else Color(0.80, 0.82, 0.96, 0.87)
			draw_string(_font, Vector2(pill.position.x + 9.0, pill.position.y + 15.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)

	func _curve(a: Vector2, b: Vector2, n: int = 28, t0: float = 0.0, t1: float = 1.0) -> PackedVector2Array:
		var pts := PackedVector2Array()
		for i in n + 1:
			var t: float = lerpf(t0, t1, float(i) / float(n))
			pts.append(_curve_at(a, b, t))
		return pts

	func _curve_at(a: Vector2, b: Vector2, t: float) -> Vector2:
		var dir: Vector2 = b - a
		var bend: float = maxf(22.0, absf(dir.x) * 0.18)
		var c1: Vector2 = a + dir * 0.35 + Vector2(0.0, -bend)
		var c2: Vector2 = a + dir * 0.65 + Vector2(0.0, bend)
		var u: float = 1.0 - t
		return a * u * u * u + c1 * 3.0 * u * u * t + c2 * 3.0 * u * t * t + b * t * t * t

	func _draw_nodes() -> void:
		var r: float = _node_radius()
		for i in levels.size():
			var lv: Dictionary = levels[i]
			var nid := str(lv.get("id", ""))
			var c: Vector2 = node_center(i)
			var won: bool = Meta.level_won(nid)
			var unlocked: bool = Meta.level_unlocked(nid)
			var sel: bool = i == selected_index
			var hov: bool = i == hover_index
			var rr: float = r + (2.0 if hov else 0.0)
			var rv: float = float(reveal.get(nid, 1.0))
			if won:
				draw_circle(c, rr + 14.0, Color(ArkArt.AQUA, 0.13))
				draw_circle(c, rr + 1, Color("#09213a"), true, -1.0, true)
				draw_arc(c, rr, 0, TAU, 48, ArkArt.AQUA, 2.6, true)
				var emblem: Texture2D = ArkArt.icon(str(EMBLEMS.get(nid, "heart")))
				if emblem != null:
					var icon_box := Vector2.ONE * rr * 1.48
					draw_texture_rect(emblem, Rect2(c - icon_box * 0.5, icon_box), false)
				if Meta.level_stars(nid) >= 3:
					# a perfect ward: a gold rim with a spark orbiting it
					draw_arc(c, rr + 3.0, 0.0, TAU, 44, StarArt.GOLD_MID, 2.5, true)
					# (reduced motion: the spark rests at the top right of the rim instead of orbiting)
					var still: bool = UIMotion.reduced()
					var ang: float = -PI * 0.25 if still else phase * 0.8 + float(i) * 1.3
					StarArt.sparkle(self, c + Vector2(cos(ang), sin(ang)) * (rr + 3.0), 4.0, Color(1.0, 0.95, 0.7, 0.95), 0.0 if still else phase * 2.0)
				else:
					draw_arc(c, rr + 3.0, 0.0, TAU, 40, Color(UITheme.AMBER, 0.70), 2.0, true)
			elif unlocked and rv < 0.8:
				# being revealed: still the locked node, its lock melting away from 0.6 to 0.8
				draw_circle(c, rr, Color(0.18, 0.15, 0.24, 0.95))
				draw_arc(c, rr, 0.0, TAU, 40, Color(0.58, 0.54, 0.66, 0.45), 2.0, true)
				var ls: float = 1.0 - smoothstep(0.6, 0.8, rv)
				if ls > 0.03:
					_draw_lock(c, rr * 0.52 * ls)
			elif unlocked:
				var pulse: float = 0.5 + 0.5 * sin(phase * 2.4 + float(i) * 1.7)
				# the reveal's last fifth: the play mark and the halo pop in (0 -> 1.2 -> 1)
				var pop := 1.0
				if rv < 1.0:
					var u: float = clampf((rv - 0.8) / 0.2, 0.0, 1.0)
					pop = lerpf(0.0, 1.2, u / 0.6) if u < 0.6 else lerpf(1.2, 1.0, (u - 0.6) / 0.4)
				draw_circle(c, rr + 18.0 * pop, Color(UITheme.PINK, 0.08 + 0.05 * pulse))
				draw_circle(c, rr, Color(0.19, 0.13, 0.26, 1.0))
				draw_arc(c, rr, 0.0, TAU, 40, Color(UITheme.PINK, 0.95), 2.5, true)
				draw_arc(c, rr + (5.0 + pulse * 7.0) * pop, 0.0, TAU, 40,
					Color(UITheme.PINK, 0.42 * (1.0 - pulse)), 2.0, true)
				if pop > 0.03:
					_draw_play(c, rr * 0.42 * pop)
			else:
				draw_circle(c, rr, Color(0.18, 0.15, 0.24, 0.95))
				draw_arc(c, rr, 0.0, TAU, 40, Color(0.58, 0.54, 0.66, 0.45), 2.0, true)
				_draw_lock(c, rr * 0.52)
			var fl: float = float(flash.get(nid, 0.0))
			if fl > 0.0:
				draw_arc(c, rr + 8.0, 0.0, TAU, 44, Color(1.0, 0.85, 0.92, fl), 3.0, true)
			if sel:
				# the selection locks on: the ring closes in from further out, four ticks turn into place
				var e: float = 1.0 - pow(1.0 - sel_t, 3.0)
				var rad: float = rr + 10.0 + 18.0 * (1.0 - e)
				var ring := Color(UITheme.AMBER, 0.95 * e)
				draw_arc(c, rad, 0.0, TAU, 44, ring, 2.5, true)
				var rot: float = deg_to_rad(30.0) * (1.0 - e)
				for k in 4:
					var a: float = PI * 0.25 + PI * 0.5 * float(k) + rot
					var d := Vector2(cos(a), sin(a))
					draw_line(c + d * (rad + 3.0), c + d * (rad + 9.0), ring, 2.5, true)
			elif hov:
				draw_arc(c, rr + 8.0, 0.0, TAU, 44, Color(UITheme.PINK, 0.50), 1.5, true)

	## The earned stars of every won ward, on a small dark plate under the node. Drawn after all the
	## nodes and rings, so no ring crosses them; the glint runs only on the hovered or selected ward.
	func _draw_star_rows() -> void:
		var r: float = _node_radius()
		var sr := 6.5
		var step := 18.0
		for i in levels.size():
			var nid := str(levels[i].get("id", ""))
			if not Meta.level_won(nid):
				continue
			var hov: bool = i == hover_index
			var rr: float = r + (2.0 if hov else 0.0)
			var c: Vector2 = node_center(i)
			var y: float = c.y + rr + 22.0
			var earned: int = mini(Meta.level_stars(nid), 3)
			draw_style_box(_plate3 if earned >= 3 else _plate, Rect2(c.x - 29.0, y - 10.0, 58.0, 20.0))
			var glint: bool = hov or i == selected_index
			for k in earned:
				var breathe: float = 0.85 + 0.15 * sin(phase * 2.0 + float(k))
				StarArt.draw_glow(self, Vector2(c.x + (float(k) - 1.0) * step, y), sr, step, breathe)
			for k in 3:
				var cc := Vector2(c.x + (float(k) - 1.0) * step, y)
				var lit: bool = k < earned
				StarArt.draw(self, cc, sr, lit, StarArt.shine_at(phase, k) if lit and glint else -1.0)

	func _draw_play(c: Vector2, r: float) -> void:
		var pts := PackedVector2Array([
			c + Vector2(-r * 0.45, -r * 0.60),
			c + Vector2(r * 0.70, 0.0),
			c + Vector2(-r * 0.45, r * 0.60),
		])
		draw_colored_polygon(pts, Color(1.0, 0.90, 0.94, 0.95))

	func _draw_lock(c: Vector2, r: float) -> void:
		draw_arc(c + Vector2(0.0, -r * 0.25), r * 0.62, PI, TAU, 20,
			Color(0.62, 0.58, 0.70, 0.85), 2.4, true)
		var body := Rect2(c + Vector2(-r * 0.80, -r * 0.08), Vector2(r * 1.60, r * 1.25))
		draw_style_box(UITheme.box(Color(0.62, 0.58, 0.70, 0.28), int(r * 0.30),
			Color(0.68, 0.64, 0.76, 0.80), 2, 0), body)
		draw_circle(c + Vector2(0.0, r * 0.38), maxf(1.5, r * 0.12), Color(0.85, 0.82, 0.90, 0.90))

	func _hit(pos: Vector2) -> int:
		var r: float = _node_radius() + 10.0
		for i in levels.size():
			if pos.distance_to(node_center(i)) <= r:
				return i
		return -1

	func _gui_input(event: InputEvent) -> void:
		var mb := event as InputEventMouseButton
		if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			var idx := _hit(mb.position)
			if idx >= 0:
				selected_index = idx
				queue_redraw()
				node_pressed.emit(idx)
				accept_event()
			return
		var mm := event as InputEventMouseMotion
		if mm != null:
			var h := _hit(mm.position)
			if h != hover_index:
				hover_index = h
				if h >= 0:
					var lv: Dictionary = levels[h]
					tooltip_text = Loc.field(lv, "name")
					node_hovered.emit(h)
				else:
					tooltip_text = ""
				queue_redraw()


var _view: ArkMapView
var _card_box: VBoxContainer
var _actions: VBoxContainer
var _card_scroll: ScrollContainer
var _columns: BoxContainer
var _title: Label
var _dna_label: Label
var _genome_btn: Button
var _back_btn: Button
var _hint: Label
var _genome_layer: Control
var _genome_center: CenterContainer
var _genome_dim: ColorRect
## The Genome is logically open (its layer may still be fading out after it closed).
var _genome_open := false
var _genome_gen := 0

var _selected_id: String = ""
var _difficulty: String = "normal"
var _last_hover_ms: int = 0


func _ready() -> void:
	theme = UITheme.get_theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	_difficulty = str(Game.settings.get("difficulty", "normal"))
	if not DIFFS.has(_difficulty):
		_difficulty = "normal"
	_build()
	if TouchGestures.enabled():
		get_viewport().size_changed.connect(_fit_map, CONNECT_DEFERRED)
	_select_initial()
	_reveal_new_wards()
	if not Loc.language_changed.is_connected(_on_language_changed):
		Loc.language_changed.connect(_on_language_changed)
	if not Meta.changed.is_connected(_on_meta_changed):
		Meta.changed.connect(_on_meta_changed)


func _exit_tree() -> void:
	if Loc.language_changed.is_connected(_on_language_changed):
		Loc.language_changed.disconnect(_on_language_changed)
	if Meta.changed.is_connected(_on_meta_changed):
		Meta.changed.disconnect(_on_meta_changed)


func focus_first() -> void:
	grab_focus()


# ------------------------------------------------------------------ build

func _build() -> void:
	for c in get_children():
		remove_child(c)
		c.queue_free()

	add_theme_stylebox_override("panel", UITheme.window_box(0, UITheme.ACCENT))
	if get_node_or_null("MonitorBreath") == null:
		MonitorBox.animate(self)
	var vp: Vector2 = get_viewport_rect().size
	custom_minimum_size = Vector2(
		clampf(vp.x * 0.947, 1060.0, 1536.0),
		clampf(vp.y * 0.927, 700.0, 896.0))

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	margin.add_child(root)

	root.add_child(_build_header())

	var sep := ColorRect.new()
	sep.color = Color(UITheme.BORDER, 0.55)
	sep.custom_minimum_size = Vector2(0, 2)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(sep)

	var body := BoxContainer.new()
	_columns = body
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	root.add_child(body)

	_view = ArkMapView.new()
	_view.levels = Meta.levels
	_view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_view.custom_minimum_size = Vector2(540, 0)
	_view.node_pressed.connect(_on_node_pressed)
	_view.node_hovered.connect(_on_node_hovered)
	body.add_child(_view)

	body.add_child(_build_card())
	if TouchGestures.enabled():
		_fit_map()

	_hint = Label.new()
	_hint.text = TouchGestures.phrase("CM_HINT")
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint.add_theme_font_size_override("font_size", 13)
	_hint.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	root.add_child(_hint)

	_build_genome_layer()
	_rebuild_texts()


func _fit_map() -> void:
	var vp := get_viewport_rect().size
	var tall := PhoneLayout.portrait(vp)
	_columns.vertical = tall
	custom_minimum_size = Vector2(942, 1560) if tall else Vector2(
		clampf(vp.x * 0.947, 1060.0, 1536.0),
		clampf(vp.y * 0.927, 700.0, 896.0))
	_view.size_flags_stretch_ratio = 0.85 if tall else 1.0
	_back_btn.custom_minimum_size = Vector2(63, 63) if tall else Vector2(44, 44)


func _build_header() -> HBoxContainer:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)

	_title = UITheme.window_title("", 36)
	_title.add_theme_font_override("font", ArkArt.font(740))
	_title.add_theme_color_override("font_color", ArkArt.CORAL)
	header.add_child(_title)

	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel",
		UITheme.sbox(Color(0.06, 0.05, 0.03, 0.92), 10, Color(UITheme.AMBER, 0.5), 1, 6))
	header.add_child(chip)

	var chip_row := HBoxContainer.new()
	chip_row.add_theme_constant_override("separation", 6)
	chip.add_child(chip_row)

	chip_row.add_child(ArkArt.glyph("dna", 32))

	_dna_label = Label.new()
	_dna_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_dna_label.add_theme_font_override("font", ArkArt.font(700))
	_dna_label.add_theme_font_size_override("font_size", 17)
	_dna_label.add_theme_color_override("font_color", UITheme.AMBER)
	chip_row.add_child(_dna_label)

	_genome_btn = Button.new()
	_genome_btn.custom_minimum_size = Vector2(120, 42)
	_genome_btn.add_theme_font_override("font", ArkArt.font(700))
	_genome_btn.add_theme_font_size_override("font_size", 17)
	_genome_btn.focus_mode = Control.FOCUS_NONE
	_genome_btn.mouse_entered.connect(_hover_sfx)
	_genome_btn.pressed.connect(_open_genome)
	_style_button(_genome_btn, UITheme.ACCENT)
	header.add_child(_genome_btn)

	# the one close key every window has
	_back_btn = UITheme.close_key(_on_close)
	header.add_child(_back_btn)

	return header


func _build_card() -> PanelContainer:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(405, 0)
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# opaque: nothing of the window shows through the ward's description
	card.add_theme_stylebox_override("panel", UITheme.card_box(Color(UITheme.BORDER, 0.5), 0, 14.0))

	var card_margin := MarginContainer.new()
	card_margin.add_theme_constant_override("margin_left", 16)
	card_margin.add_theme_constant_override("margin_right", 14)
	card_margin.add_theme_constant_override("margin_top", 16)
	card_margin.add_theme_constant_override("margin_bottom", 14)
	card.add_child(card_margin)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	card_margin.add_child(column)
	_card_scroll = ScrollContainer.new()
	_card_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_card_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	column.add_child(_card_scroll)

	_card_box = VBoxContainer.new()
	_card_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Keep navigation and Start visible even on the longest mission description.
	_card_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_box.add_theme_constant_override("separation", 9)
	_card_scroll.add_child(_card_box)
	_actions = VBoxContainer.new()
	_actions.add_theme_constant_override("separation", 9)
	column.add_child(_actions)
	return card


func _build_genome_layer() -> void:
	_genome_layer = Control.new()
	_genome_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_genome_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	_genome_layer.visible = false
	add_child(_genome_layer)

	_genome_dim = ColorRect.new()
	_genome_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_genome_dim.color = Color(0.03, 0.02, 0.07, 0.62)
	_genome_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_genome_layer.add_child(_genome_dim)

	_genome_center = CenterContainer.new()
	_genome_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_genome_layer.add_child(_genome_center)


# ------------------------------------------------------------------ selection + card

func _select_initial() -> void:
	var nid: String = Meta.next_level_id()
	var idx: int = Meta.level_index(nid)
	if idx < 0 and not Meta.levels.is_empty():
		idx = 0
	_select_level(idx, false)


## Wards opened since the player last saw the map (usually by the win that brought them here):
## the vessel grows to each one and its lock melts. The seen set lives in the settings.
func _reveal_new_wards() -> void:
	var open_ids: Array = []
	for lv in Meta.levels:
		var lid := str((lv as Dictionary).get("id", ""))
		if Meta.level_unlocked(lid):
			open_ids.append(lid)
	var seen_raw = Game.settings.get("map_seen_open", null)
	var fresh: Array = []
	if typeof(seen_raw) == TYPE_ARRAY:
		for lid in open_ids:
			if not (seen_raw as Array).has(lid):
				fresh.append(lid)
	if OS.get_cmdline_user_args().has("--mapreveal"):   # debug: replay the reveal of the next ward
		fresh = [Meta.next_level_id()]
	if typeof(seen_raw) != TYPE_ARRAY or not fresh.is_empty():
		Game.set_setting("map_seen_open", open_ids)
	if fresh.is_empty() or _view == null:
		return
	var view := _view
	var reduced := UIMotion.reduced()
	for lid in fresh:
		if reduced:
			view.flash[str(lid)] = 1.0
		else:
			view.reveal[str(lid)] = 0.0
	# start counting only after the map is on screen: the frames that built it are long, and their
	# delta would eat the delay and half of the reveal. The tree is taken once: a ward started in
	# between takes the map out of the tree, and get_tree() is then null (a release-build crash)
	var tree := get_tree()
	for k in 2:
		await tree.process_frame
	if not is_instance_valid(view) or not is_inside_tree():
		return
	var tw := create_tween().set_parallel().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	for lid in fresh:
		var id := str(lid)
		var setter := func(v: float) -> void:
			if is_instance_valid(view):
				if reduced:
					view.flash[id] = v
				else:
					view.reveal[id] = v
		if reduced:
			# no growth: the final look, with a short flash ring
			tw.tween_method(setter, 1.0, 0.0, 0.4).set_delay(0.3)
		else:
			tw.tween_method(setter, 0.0, 1.0, 0.9).set_delay(0.5)
	var chime := func() -> void: Audio.play_sfx("notify_good")
	tw.tween_callback(chime).set_delay(0.3 if reduced else 1.22)
	var done := func() -> void:
		if is_instance_valid(view):
			view.reveal.clear()
			view.flash.clear()
	tw.chain().tween_callback(done)


func _select_level(idx: int, sound: bool) -> void:
	if idx < 0 or idx >= Meta.levels.size():
		return
	if idx != _view.selected_index:
		_view.sel_t = 0.0
	_view.selected_index = idx
	_view.queue_redraw()
	var lv: Dictionary = Meta.levels[idx]
	_selected_id = str(lv.get("id", ""))
	_rebuild_card()
	if sound:
		Audio.play_sfx("click")


func _on_node_pressed(idx: int) -> void:
	_select_level(idx, true)


func _on_node_hovered(_idx: int) -> void:
	_hover_sfx()


func _rebuild_card() -> void:
	if _card_box == null:
		return
	for box: VBoxContainer in [_card_box, _actions]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	if _card_scroll != null:
		_card_scroll.scroll_vertical = 0

	var idx: int = _view.selected_index
	if idx < 0 or idx >= Meta.levels.size():
		var empty := Label.new()
		empty.text = Loc.t("CM_EMPTY")
		empty.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		_card_box.add_child(empty)
		return

	var lv: Dictionary = Meta.levels[idx]
	var lid := str(lv.get("id", ""))
	var unlocked: bool = Meta.level_unlocked(lid)
	var won: bool = Meta.level_won(lid)
	var stars: int = Meta.level_stars(lid)

	var title := Label.new()
	title.text = Loc.field(lv, "name")
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_theme_font_override("font", ArkArt.font(800))
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", UITheme.TEXT)
	_card_box.add_child(title)
	var vista_path := ArkArt.WARDS % lid
	if ResourceLoader.exists(vista_path):
		var vista := ArkArt.picture(load(vista_path), Vector2(0, 166), true)
		vista.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_card_box.add_child(vista)
	_inspect = Button.new()
	_inspect.text = Loc.t("DRILL_LAUNCH") + ("" if TouchGestures.enabled() else "   ·   M")
	_inspect.custom_minimum_size.y = 60 if TouchGestures.enabled() else 44
	_inspect.focus_mode = Control.FOCUS_NONE
	_inspect.icon = ArkArt.icon("breach")
	_inspect.add_theme_constant_override("icon_max_width", 31)
	_inspect.pressed.connect(_survey)
	_style_button(_inspect, UITheme.ACCENT)
	_card_box.add_child(_inspect)

	var ward := Label.new()
	var main_n := 0
	var main_i := 0
	for q in Meta.levels.size():
		if not bool(Meta.levels[q].get("side", false)):
			main_n += 1
			if q <= idx:
				main_i += 1
	if bool(lv.get("side", false)):
		ward.text = Loc.t("CM_SIDE_WARD")
	else:
		ward.text = Loc.t("CM_WARD", [main_i, main_n])
	ward.add_theme_font_size_override("font_size", 16)
	ward.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	_card_box.add_child(ward)

	# "Ward 1 of 7" on the left, the earned stars on the right of the same line
	var ward_row := HBoxContainer.new()
	ward_row.add_theme_constant_override("separation", 8)
	_card_box.add_child(ward_row)
	ward.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ward.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_card_box.remove_child(ward)
	ward_row.add_child(ward)
	var star_row := StarRow.new()
	star_row.star_radius = 12.0
	star_row.gap = 7.0
	star_row.size_flags_horizontal = Control.SIZE_SHRINK_END
	ward_row.add_child(star_row)
	star_row.set_stars(stars, not won)

	var desc := Label.new()
	desc.text = Loc.field(lv, "desc")
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 15)
	desc.add_theme_color_override("font_color", UITheme.TEXT)
	_card_box.add_child(desc)

	_card_box.add_child(_divider())

	_card_row(Loc.t("CM_WAVES"), str(int((lv.get("waves", []) as Array).size())), UITheme.TEXT)
	var hp: float = float(lv.get("hp", 1.0))
	if absf(hp - 1.0) > 0.001:
		_card_row(Loc.t("CM_HP"), _fmt_mult(hp), UITheme.GOOD if hp < 1.0 else UITheme.WARN)
	var count: float = float(lv.get("count", 1.0))
	if absf(count - 1.0) > 0.001:
		_card_row(Loc.t("CM_COUNT"), _fmt_mult(count), UITheme.GOOD if count < 1.0 else UITheme.WARN)

	var mods: Dictionary = lv.get("mods", {})
	if not mods.is_empty():
		var mod_title := Label.new()
		mod_title.text = Loc.t("CM_MODS_TITLE")
		mod_title.uppercase = true
		mod_title.add_theme_font_override("font", ArkArt.font(800))
		mod_title.add_theme_font_size_override("font_size", 12)
		mod_title.add_theme_color_override("font_color", Color(UITheme.TEXT_DIM, 0.9))
		_card_box.add_child(mod_title)
		for raw_key in mods:
			var key := str(raw_key)
			var label_key := str(MOD_LABELS.get(key, ""))
			var text := key.capitalize()
			if label_key != "":
				text = Loc.t(label_key)
			var mv: float = float(mods[raw_key])
			var helps: bool = (mv > 1.0) == (key in MOD_GOOD_UP)
			_card_row(text, _fmt_mult(mv), UITheme.GOOD if helps else _mod_color(key))

	_card_box.add_child(_divider())

	var reward := Label.new()
	reward.text = Loc.t("CM_REWARD", [int(lv.get("reward", 0))])
	reward.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	reward.add_theme_font_override("font", ArkArt.font(700))
	reward.add_theme_font_size_override("font_size", 15)
	reward.add_theme_color_override("font_color", UITheme.AMBER)
	_card_box.add_child(reward)

	var bonus := int(lv.get("first_bonus", 0))
	if bonus > 0 and not won:
		var bonus_l := Label.new()
		bonus_l.text = Loc.t("CM_FIRST_REWARD", [bonus])
		bonus_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		bonus_l.add_theme_font_size_override("font_size", 14)
		bonus_l.add_theme_color_override("font_color", Color(UITheme.AMBER, 0.85))
		_card_box.add_child(bonus_l)

	_card_box.add_child(_divider())
	_add_star_criteria(stars)

	_actions.add_child(_divider())

	var diff_title := Label.new()
	diff_title.text = Loc.t("CM_DIFFICULTY")
	diff_title.add_theme_font_size_override("font_size", 13)
	diff_title.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	_actions.add_child(diff_title)

	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 6)
	_actions.add_child(diff_row)
	var group := ButtonGroup.new()
	for did in DIFFS:
		var b := Button.new()
		b.text = Loc.t("MENU_DIFF_" + did.to_upper())
		b.toggle_mode = true
		b.button_group = group
		b.set_pressed_no_signal(did == _difficulty)
		b.custom_minimum_size = Vector2(0, 40)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.focus_mode = Control.FOCUS_NONE
		b.add_theme_font_size_override("font_size", 15)
		b.mouse_entered.connect(_hover_sfx)
		b.pressed.connect(_on_difficulty.bind(did))
		UITheme.animate_key(b)
		diff_row.add_child(b)

	if not unlocked:
		var lock_hint := Label.new()
		lock_hint.text = Loc.t("CM_LOCKED_HINT")
		lock_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lock_hint.add_theme_font_size_override("font_size", 14)
		lock_hint.add_theme_color_override("font_color", UITheme.WARN)
		_actions.add_child(lock_hint)

	if lid == "airlock" and not bool(Game.settings.get("tutorial_done", false)):
		var first := Label.new()
		first.text = Loc.t("UIP_FIRST_TIME")
		first.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		first.add_theme_font_size_override("font_size", 14)
		first.add_theme_color_override("font_color", UITheme.ACCENT)
		_card_box.add_child(first)
		var tut := Button.new()
		tut.text = Loc.t("UIP_PLAY_TUTORIAL")
		tut.custom_minimum_size = Vector2(0, 38)
		tut.focus_mode = Control.FOCUS_NONE
		tut.mouse_entered.connect(_hover_sfx)
		tut.pressed.connect(tutorial_requested.emit)
		_style_button(tut, UITheme.ACCENT)
		_card_box.add_child(tut)

	var start := Button.new()
	start.text = Loc.t("CM_START")
	start.custom_minimum_size = Vector2(0, 62)
	start.disabled = not unlocked
	start.focus_mode = Control.FOCUS_NONE
	start.add_theme_font_override("font", ArkArt.font(800))
	start.add_theme_font_size_override("font_size", 20)
	start.mouse_entered.connect(_hover_sfx)
	start.pressed.connect(_start_selected)
	ArkArt.primary(start, 26)
	_actions.add_child(start)
	# the new card fades in instead of snapping (alpha only: it lives in a container)
	UIMotion.refresh(_card_box, 0.0)


## How the three stars are earned, one line each: a small star (lit when earned), what it takes
## (heal the ward; the heart's health at the end) and, while not earned yet, the DNA it pays.
func _add_star_criteria(earned: int) -> void:
	var head := Label.new()
	head.text = Loc.t("UIP_STARS_TITLE")
	head.uppercase = true
	head.add_theme_font_override("font", ArkArt.font(800))
	head.add_theme_font_size_override("font_size", 12)
	head.add_theme_color_override("font_color", Color(UITheme.TEXT_DIM, 0.9))
	_card_box.add_child(head)
	var th: Array = Meta.campaign.get("stars_hp", [0.0, 0.5, 0.85])
	var bonus: int = int(Meta.campaign.get("star_bonus", 1))
	for k in 3:
		var got: bool = earned > k
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		_card_box.add_child(row)
		var sr := StarRow.new()
		sr.max_stars = 1
		sr.star_radius = 7.0
		sr.gap = 4.0
		sr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(sr)
		sr.set_stars(1 if got else 0)
		var l := Label.new()
		if k == 0:
			l.text = Loc.t("UIP_STAR_1")
		else:
			var pct: int = int(round(float(th[k]) * 100.0)) if k < th.size() else 0
			l.text = Loc.t("UIP_STAR_2", [pct])
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.add_theme_font_size_override("font_size", 13)
		l.add_theme_color_override("font_color", UITheme.TEXT if got else UITheme.TEXT_DIM)
		row.add_child(l)
		if not got and bonus > 0:
			var dna := Label.new()
			dna.text = Loc.t("UIP_STAR_DNA", [bonus])
			dna.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			dna.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			dna.add_theme_font_override("font", ArkArt.font(700))
			dna.add_theme_font_size_override("font_size", 13)
			dna.add_theme_color_override("font_color", UITheme.AMBER)
			row.add_child(dna)


func _card_row(key: String, value: String, value_color: Color) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_card_box.add_child(row)

	var k := Label.new()
	k.text = key
	k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	k.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	k.add_theme_font_size_override("font_size", 14)
	k.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	row.add_child(k)

	var v := Label.new()
	v.text = value
	v.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	v.custom_minimum_size = Vector2(84, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_theme_font_override("font", ArkArt.font(700))
	v.add_theme_font_size_override("font_size", 14)
	v.add_theme_color_override("font_color", value_color)
	row.add_child(v)


func _divider() -> ColorRect:
	var sep := ColorRect.new()
	sep.color = Color(UITheme.BORDER, 0.35)
	sep.custom_minimum_size = Vector2(0, 1)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return sep


func _mod_color(key: String) -> Color:
	match key:
		"toxin_out":
			return UITheme.TOXIN
		"o2_out":
			return UITheme.O2
		"pathogen_speed":
			return Color(0.78, 0.62, 0.98)
	return UITheme.WARN


func _fmt_mult(v: float) -> String:
	if v < 0.999:
		return "–%d%%" % int(round((1.0 - v) * 100.0))
	if v > 1.001:
		return "×" + _trim_num(v)
	return "×1"


func _trim_num(v: float) -> String:
	var s: String = String.num(v, 2)
	while s.ends_with("0"):
		s = s.substr(0, s.length() - 1)
	if s.ends_with("."):
		s = s.substr(0, s.length() - 1)
	return s


# ------------------------------------------------------------------ actions

func _on_difficulty(id: String) -> void:
	_difficulty = id
	Game.set_setting("difficulty", id)
	Audio.play_sfx("click")


func _survey() -> void:
	if survey != null or _genome_open or _view.selected_index < 0:
		return
	survey = Survey.new()
	add_child(survey)
	survey.setup(Meta.levels[_view.selected_index], _difficulty)
	survey.dismissed.connect(func(): survey = null)


func _start_selected() -> void:
	var idx: int = _view.selected_index
	if idx < 0 or idx >= Meta.levels.size():
		return
	var lv: Dictionary = Meta.levels[idx]
	var lid := str(lv.get("id", ""))
	if not Meta.level_unlocked(lid):
		Audio.play_sfx("error")
		return
	Audio.play_sfx("click")
	Game.set_setting("difficulty", _difficulty)
	Game.start_level(lid, _difficulty)


func _open_genome() -> void:
	if _genome_layer == null or _genome_open:
		return
	_genome_open = true
	_genome_gen += 1
	# no click: UIMotion.open plays panel_open (and UIMotion.close panel_close on the way out)
	for c in _genome_center.get_children():
		_genome_center.remove_child(c)
		c.queue_free()
	var p: GenomePanel = GenomePanel.new()
	p.closed.connect(_close_genome)
	_genome_center.add_child(p)
	_genome_layer.visible = true
	_open_genome_motion(p, _genome_gen)
	if p.has_method("focus_first"):
		p.call("focus_first")


## Powers on one frame late: the frame that built the Genome is long, and its delta would swallow
## the whole animation. Hidden until then.
func _open_genome_motion(p: Control, gen: int) -> void:
	p.modulate.a = 0.0
	_genome_dim.modulate.a = 0.0
	await get_tree().process_frame
	if not is_instance_valid(p) or not p.is_inside_tree() or gen != _genome_gen:
		return
	UIMotion.open(p, _genome_dim)


## Closed at once logically (Esc goes back to the map), the window powers down over ~0.14 s.
func _close_genome() -> void:
	if _genome_layer == null or not _genome_open:
		return
	_genome_open = false
	_genome_gen += 1
	var gen := _genome_gen
	var p: Control = null
	if _genome_center.get_child_count() > 0:
		p = _genome_center.get_child(0) as Control
	if p != null:
		p.process_mode = Node.PROCESS_MODE_DISABLED   # no keys or clicks while it fades out
	UIMotion.close(p, _genome_dim, func() -> void:
		if gen != _genome_gen or not is_instance_valid(_genome_layer):
			return
		_genome_layer.visible = false
		for c in _genome_center.get_children():
			_genome_center.remove_child(c)
			c.queue_free())
	_refresh_all()


## No sound here: the main menu closes the window with UIMotion.close (panel_close, × and Esc alike).
func _on_close() -> void:
	closed.emit()


func _refresh_all() -> void:
	_refresh_header()
	if _view != null:
		_view.queue_redraw()
	_rebuild_card()


func _refresh_header() -> void:
	if _dna_label != null:
		_dna_label.text = Loc.t("CM_DNA", [Meta.dna()])


func _on_meta_changed() -> void:
	if is_inside_tree():
		_refresh_all()


func _on_language_changed() -> void:
	if not is_inside_tree():
		return
	_rebuild_texts()
	_refresh_all()


func _rebuild_texts() -> void:
	if _title == null:
		return
	_title.text = Loc.t("CM_TITLE")
	_genome_btn.text = Loc.t("CM_GENOME")
	_back_btn.tooltip_text = Loc.t("UIP_CLOSE_ESC")
	_hint.text = TouchGestures.phrase("CM_HINT")
	_refresh_header()


# ------------------------------------------------------------------ input + helpers

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	if _genome_open:
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if survey != null:
		get_viewport().set_input_as_handled()
		survey.handle_key(key.keycode)
		return
	match key.keycode:
		KEY_M:
			get_viewport().set_input_as_handled()
			_survey()
		KEY_ESCAPE:
			# handled first: closing removes this panel, then get_viewport() is null (release crash)
			get_viewport().set_input_as_handled()
			_on_close()
		KEY_TAB, KEY_RIGHT, KEY_DOWN:
			_step_selection(1)
		KEY_LEFT, KEY_UP:
			_step_selection(-1)
		KEY_ENTER, KEY_KP_ENTER:
			get_viewport().set_input_as_handled()
			_start_selected()


func _step_selection(step: int) -> void:
	if Meta.levels.is_empty():
		return
	var n: int = Meta.levels.size()
	var idx: int = _view.selected_index
	idx = posmod(idx + step, n)
	_select_level(idx, true)
	Audio.play_sfx("hover")
	get_viewport().set_input_as_handled()


func _hover_sfx() -> void:
	var now := Time.get_ticks_msec()
	if now - _last_hover_ms >= 60:
		_last_hover_ms = now
		Audio.play_sfx("hover")


func _style_button(b: Button, accent: Color) -> void:
	b.add_theme_stylebox_override("normal", UITheme.kbox(Color(accent, 0.16), 12, Color(accent, 0.60), 1, 8))
	b.add_theme_stylebox_override("hover", UITheme.kbox(Color(accent, 0.26), 12, accent, 1, 8))
	b.add_theme_stylebox_override("pressed", UITheme.kbox(Color(accent, 0.34), 12, accent, 2, 8))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("disabled", UITheme.kbox(Color(0.16, 0.13, 0.21, 0.6), 12,
		Color(UITheme.BORDER, 0.22), 1, 8))
	b.add_theme_color_override("font_color", UITheme.TEXT)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(UITheme.TEXT_DIM, 0.55))
	UITheme.animate_key(b)
