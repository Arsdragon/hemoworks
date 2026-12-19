class_name GenomePanel
extends PanelContainer
## Genome tree: permanent DNA upgrades (owner: agent "campaign_ui").
## One column per branch, nodes placed by tier, lines between a node and its
## requirements. Selecting a node shows its card; "Learn" calls Meta.buy().
## Opened from the main menu and on top of the Ark map.
## Keyboard: Esc closes, arrows move between genes, Enter buys the selected one.

signal closed

const ORGAN_DIR := "res://assets/sprites/organs/"


## Small DNA helix drawn in code (DNA counter).
class DnaGlyph extends Control:
	var tint: Color = UITheme.ACCENT

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if size.x <= 2.0 or size.y <= 2.0:
			return
		var c: Vector2 = size * 0.5
		var r: float = minf(size.x, size.y) * 0.40
		var pa := PackedVector2Array()
		var pb := PackedVector2Array()
		var n := 16
		for i in n:
			var t: float = float(i) / float(n - 1)
			var s: float = sin(t * TAU * 1.3)
			var y: float = c.y - r + t * r * 2.0
			pa.append(Vector2(c.x + s * r * 0.55, y))
			pb.append(Vector2(c.x - s * r * 0.55, y))
		draw_polyline(pa, tint, 2.0, true)
		draw_polyline(pb, tint.lightened(0.2), 2.0, true)
		for k in 3:
			var t2: float = (float(k) + 0.5) / 3.0
			var s2: float = sin(t2 * TAU * 1.3)
			var y2: float = c.y - r + t2 * r * 2.0
			draw_line(Vector2(c.x + s2 * r * 0.55, y2), Vector2(c.x - s2 * r * 0.55, y2),
				Color(tint, 0.55), 1.4, true)


## The tree: branch columns, requirement links and round gene nodes.
class GenomeTree extends Control:
	const ORGAN_DIR := "res://assets/sprites/organs/"
	const BRANCH_GLYPHS := {
		"heart": "heart",
		"defense": "shield",
		"cells": "cell",
		"blood": "droplet",
	}

	signal node_pressed(node_id: String)
	signal node_hovered(node_id: String)

	var selected_id: String = ""
	var hover_id: String = ""
	var phase: float = 0.0
	var flash: Dictionary = {}
	## child gene id -> 0..1: the link to a gene that just became learnable, filling with colour
	var link_fill: Dictionary = {}

	var _font: Font = null
	var _tex_cache: Dictionary = {}
	## "name|width" -> Vector2(font size, name block height)
	var _fit_cache: Dictionary = {}

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		clip_contents = true
		_font = UITheme.font(700)
		resized.connect(queue_redraw)

	func _process(delta: float) -> void:
		var motion: float = 0.30 if bool(Game.settings.get("reduced_motion", false)) else 1.0
		phase = fmod(phase + delta * motion, 100.0)
		if not flash.is_empty():
			for k in flash.keys():
				var v: float = float(flash[k]) - delta * 1.5
				if v <= 0.0:
					flash.erase(k)
				else:
					flash[k] = v
		queue_redraw()

	func _cols() -> int:
		return maxi(1, Meta.branches.size())

	func _col_width() -> float:
		return size.x / float(_cols())

	func _node_r() -> float:
		return clampf(_col_width() * 0.13, 20.0, 27.0)

	## Genes of the same branch and tier share a row: x = index in that row, y = row size.
	func _slot(id: String) -> Vector2i:
		var nd: Dictionary = Meta.node(id)
		var b := str(nd.get("branch", ""))
		var t := int(nd.get("tier", 0))
		var j := 0
		var k := 0
		for raw in Meta.node_order:
			var o: Dictionary = Meta.node(str(raw))
			if str(o.get("branch", "")) == b and int(o.get("tier", 0)) == t:
				if str(raw) == id:
					j = k
				k += 1
		return Vector2i(j, maxi(1, k))

	func _branch_index(bid: String) -> int:
		for i in Meta.branches.size():
			var bd: Dictionary = Meta.branches[i]
			if str(bd.get("id", "")) == bid:
				return i
		return 0

	func _node_center(id: String) -> Vector2:
		var nd: Dictionary = Meta.node(id)
		var bi: int = _branch_index(str(nd.get("branch", "")))
		var col_w: float = _col_width()
		var sl := _slot(id)
		var x: float = col_w * float(bi) + col_w * (float(sl.x) + 0.5) / float(sl.y)
		var tier: int = int(nd.get("tier", 0))
		var top: float = 56.0
		var usable: float = maxf(120.0, size.y - top - 60.0)
		# three tiers spread over the column, with room between them for the vessels
		var y: float = top + usable * (0.105 + 0.36 * float(tier))
		return Vector2(x, y)

	func _branch_color(bid: String) -> Color:
		for b in Meta.branches:
			var bd: Dictionary = b
			if str(bd.get("id", "")) == bid:
				return Defs.color(bd, "color", UITheme.ACCENT)
		return UITheme.ACCENT

	func _branch_glyph(bid: String) -> String:
		return str(BRANCH_GLYPHS.get(bid, "cell"))

	func _organ_texture(organ_id: String) -> Texture2D:
		if _tex_cache.has(organ_id):
			var cached = _tex_cache[organ_id]
			return cached as Texture2D
		var path := ORGAN_DIR + organ_id + ".png"
		var tex: Texture2D = null
		if ResourceLoader.exists(path):
			var res = load(path)
			if res is Texture2D:
				tex = res as Texture2D
		_tex_cache[organ_id] = tex
		return tex

	func _draw() -> void:
		if size.x < 60.0 or size.y < 60.0:
			return
		# no frame of its own: the window already frames the tree (one set of corners, not three)
		var col_w: float = _col_width()
		var top: float = 56.0
		for i in range(1, _cols()):
			var x: float = col_w * float(i)
			draw_dashed_line(Vector2(x, 46.0), Vector2(x, size.y - 18.0),
				Color(UITheme.BORDER, 0.10), 1.0, 6.0)

		for i in Meta.branches.size():
			var bd: Dictionary = Meta.branches[i]
			var bid := str(bd.get("id", ""))
			var col: Color = _branch_color(bid)
			var cx: float = col_w * (float(i) + 0.5)
			draw_circle(Vector2(col_w * float(i) + 14.0, 26.0), 4.0, col)
			draw_string(_font, Vector2(col_w * float(i) + 24.0, 31.0), Loc.field(bd, "name"),
				HORIZONTAL_ALIGNMENT_LEFT, col_w - 26.0, 13, Color(col, 0.95))
			var band := Rect2(col_w * float(i) + 6.0, 42.0, col_w - 12.0, size.y - 54.0)
			var bs := UITheme.screen_box(Color(col, 0.05), Color(col, 0.16), 0, 0.0, 10.0)
			bs.solid = false   # a faint tint over the window, not a card
			bs.glare = false
			bs.brackets = false
			bs.top_line = 2.0
			bs.accent = Color(col, 0.7)
			draw_style_box(bs, band)

		# requirement links (behind the nodes): living vessels from under the parent's caption
		# down into the child, so they never cross text. Locked ones are drawn first and learned
		# ones last: where two vessels share a root, the brighter one stays on top.
		var buds: Dictionary = {}
		for layer in ["locked", "open", "learned"]:
			for raw_id in Meta.node_order:
				var nid := str(raw_id)
				var nd: Dictionary = Meta.node(nid)
				var reqs: Array = nd.get("requires", [])
				if reqs.is_empty():
					continue
				var col: Color = _branch_color(str(nd.get("branch", "")))
				var child_owned: bool = Meta.owns(nid)
				var idx: int = Meta.node_order.find(nid)
				for raw_req in reqs:
					var rid := str(raw_req)
					if Meta.node(rid).is_empty():
						continue
					var parent_owned: bool = Meta.owns(rid)
					var kind: String = "locked"
					if child_owned and parent_owned:
						kind = "learned"
					elif parent_owned:
						kind = "open"
					if kind != str(layer):
						continue
					var pts: PackedVector2Array = _link_points(rid, nid)
					if pts.size() < 2:
						continue
					if kind == "open" and link_fill.has(nid):
						# just became learnable: the colour runs down the vessel, a bright head in front
						var f: float = clampf(float(link_fill[nid]), 0.0, 1.0)
						_draw_vessel(pts, col, "locked", idx)
						var n: int = maxi(2, int(ceil(float(pts.size() - 1) * f)) + 1)
						var part: PackedVector2Array = pts.slice(0, mini(n, pts.size()))
						if part.size() >= 2:
							_draw_vessel(part, col, "open", idx)
							if f < 1.0:
								var head: Vector2 = part[part.size() - 1]
								draw_circle(head, 6.5, Color(col.lightened(0.4), 0.35))
								draw_circle(head, 3.2, Color(1, 1, 1, 0.95))
					else:
						_draw_vessel(pts, col, kind, idx)
					if not buds.has(rid):
						buds[rid] = [pts[0], col, parent_owned]
		# the round root each parent's vessels grow from
		for rid in buds:
			var bud: Array = buds[rid]
			var bp: Vector2 = bud[0]
			var bcol: Color = bud[1]
			if bool(bud[2]):
				draw_circle(bp, 7.0, Color(bcol, 0.14))
				draw_circle(bp, 4.6, Color(bcol.darkened(0.3), 1.0))
				draw_circle(bp, 2.6, Color(bcol.lightened(0.35), 1.0))
			else:
				draw_circle(bp, 3.4, Color(0.42, 0.39, 0.52, 0.55))
				draw_circle(bp, 1.8, Color(0.14, 0.12, 0.20, 1.0))

		for raw_node in Meta.node_order:
			_draw_node(str(raw_node))

	## The vessel between a parent gene and its child as a smooth curve: it leaves downwards from
	## under the parent's caption and enters the child from above.
	func _link_points(parent_id: String, child_id: String) -> PackedVector2Array:
		var p0: Vector2 = Vector2(_node_center(parent_id).x, _caption_bottom(parent_id) + 7.0)
		var c: Vector2 = _node_center(child_id)
		var p3: Vector2 = c - Vector2(0.0, _node_r() - 3.0)
		if p3.y < p0.y + 12.0:
			p3.y = p0.y + 12.0
		var dy: float = p3.y - p0.y
		var p1: Vector2 = p0 + Vector2(0.0, dy * 0.55)
		var p2: Vector2 = p3 - Vector2(0.0, dy * 0.55)
		if absf(p3.x - p0.x) < 10.0:
			# a vessel straight down still bows a little, like living tissue: outward from the
			# middle of its branch (a lone one: by its place in the list)
			var sl := _slot(child_id)
			var bow: float = 6.0
			if sl.y > 1:
				bow = -6.0 if float(sl.x) < float(sl.y - 1) * 0.5 else 6.0
			elif Meta.node_order.find(child_id) % 2 == 0:
				bow = -6.0
			p1 = p0 + Vector2(bow, dy * 0.33)
			p2 = p3 + Vector2(bow, -dy * 0.33)
		var pts := PackedVector2Array()
		var n: int = 26
		for i in n + 1:
			var t: float = float(i) / float(n)
			var u: float = 1.0 - t
			pts.append(p0 * (u * u * u) + p1 * (3.0 * u * u * t) + p2 * (3.0 * u * t * t) + p3 * (t * t * t))
		return pts

	## kind: "learned" (both genes learned: full colour, a soft glow and blood pulses running from
	## parent to child), "open" (the parent is learned, the child can be learned: calmer, breathing),
	## "locked" (a faint thin trace).
	func _draw_vessel(pts: PackedVector2Array, col: Color, kind: String, idx: int) -> void:
		if pts.size() < 2:
			return
		match kind:
			"learned":
				draw_polyline(pts, Color(col, 0.05), 20.0, true)
				draw_polyline(pts, Color(col, 0.09), 13.0, true)
				draw_polyline(pts, Color(col.darkened(0.38), 0.96), 7.0, true)
				draw_polyline(pts, Color(col.lightened(0.10), 0.96), 3.8, true)
				draw_polyline(_offset_line(pts, -1.2), Color(1.0, 0.97, 0.99, 0.30), 1.0, true)
				# blood pulses: two soft waves run from the parent to the child, swelling the wall
				# as they pass (reduced motion: they stand still)
				var reduced: bool = bool(Game.settings.get("reduced_motion", false))
				for k in 2:
					var t: float = fmod(phase * 0.36 + float(k) * 0.5 + float(idx) * 0.137, 1.0)
					if reduced:
						t = 0.3 + 0.4 * float(k)
					_draw_pulse(pts, t, 0.17, col.lightened(0.30), 10.0, 0.34)
					_draw_pulse(pts, t, 0.10, col.lightened(0.62), 4.6, 0.95)
			"open":
				var breath: float = 0.5 + 0.5 * sin(phase * 1.5 + float(idx) * 1.1)
				draw_polyline(pts, Color(col, 0.05 + 0.04 * breath), 11.0, true)
				draw_polyline(pts, Color(col.darkened(0.4), 0.70), 5.0, true)
				draw_polyline(pts, Color(col, 0.50 + 0.18 * breath), 2.0, true)
			_:
				draw_polyline(pts, Color(0.36, 0.33, 0.46, 0.30), 3.6, true)
				draw_polyline(pts, Color(0.62, 0.58, 0.72, 0.20), 1.2, true)

	## One blood pulse: a short stretch of the vessel around fraction `t`, brightest in the middle
	## and fading to nothing at both ends. It grows out of the parent's root and sinks into the child.
	func _draw_pulse(pts: PackedVector2Array, t: float, half: float, col: Color, width: float, alpha: float) -> void:
		if pts.size() < 2:
			return
		var seg := PackedVector2Array()
		var cols := PackedColorArray()
		var n: int = 10
		for i in n + 1:
			var s: float = float(i) / float(n)
			var tt: float = t - half + 2.0 * half * s
			if tt < 0.0 or tt > 1.0:
				continue
			var w: float = sin(PI * s)
			seg.append(_sample(pts, tt))
			cols.append(Color(col, alpha * w * w))
		if seg.size() >= 2:
			draw_polyline_colors(seg, cols, width, true)

	## A point at fraction t (0..1) along a polyline of evenly spread samples.
	func _sample(pts: PackedVector2Array, t: float) -> Vector2:
		var f: float = clampf(t, 0.0, 1.0) * float(pts.size() - 1)
		var i: int = mini(int(f), pts.size() - 2)
		return pts[i].lerp(pts[i + 1], f - float(i))

	## The same line shifted sideways by `d` px (a glossy highlight along one side of the vessel).
	func _offset_line(pts: PackedVector2Array, d: float) -> PackedVector2Array:
		var out := PackedVector2Array()
		var n: int = pts.size()
		for i in n:
			var a: Vector2 = pts[maxi(i - 1, 0)]
			var b: Vector2 = pts[mini(i + 1, n - 1)]
			var tg: Vector2 = (b - a).normalized()
			out.append(pts[i] + Vector2(-tg.y, tg.x) * d)
		return out

	## Width of one gene's caption slot: its share of the branch column, kept clear of the
	## column's frame and of the caption next to it.
	func _slot_width(id: String) -> float:
		return maxf(40.0, _col_width() / float(_slot(id).y) - 18.0)

	## The caption's font size (x) and the name block's height (y): the largest size, 13 down to 11,
	## at which the name fits its slot in two lines without splitting a word. A name that still does
	## not fit gets a third line at size 11; captions are never cut.
	func _caption_fit(label: String, width: float) -> Vector2:
		var key := label + "|" + str(int(width))
		if _fit_cache.has(key):
			return _fit_cache[key]
		var res := Vector2.ZERO
		for raw_fs in [13, 12, 11]:
			var fs: int = int(raw_fs)
			var widest: float = 0.0
			for word in label.split(" ", false):
				widest = maxf(widest, _font.get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
			var h: float = _font.get_multiline_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, width, fs).y
			if widest <= width and h <= _font.get_height(fs) * 2.0 + 0.5:
				res = Vector2(float(fs), h)
				break
		if res == Vector2.ZERO:
			res = Vector2(11.0, _font.get_multiline_string_size(label, HORIZONTAL_ALIGNMENT_CENTER, width, 11).y)
		_fit_cache[key] = res
		return res

	## First baseline of a gene's name under its disc.
	func _caption_top(id: String) -> float:
		return _node_center(id).y + _node_r() + 25.0

	## The y where a gene's caption (name and cost) ends.
	func _caption_bottom(id: String) -> float:
		var nd: Dictionary = Meta.node(id)
		var fit: Vector2 = _caption_fit(Loc.field(nd, "name"), _slot_width(id))
		return _caption_top(id) + fit.y + 6.0

	func _draw_node(id: String) -> void:
		var nd: Dictionary = Meta.node(id)
		if nd.is_empty():
			return
		var bid := str(nd.get("branch", ""))
		var col: Color = _branch_color(bid)
		var state: String = Meta.can_buy(id)
		var owned: bool = state == "G_OWNED"
		var locked: bool = state == "G_LOCKED" or state == "G_UNKNOWN"
		var no_dna: bool = state == "G_NO_DNA"
		var avail: bool = state == ""
		var c: Vector2 = _node_center(id)
		var r: float = _node_r()
		var hov: bool = id == hover_id
		if hov:
			r += 2.0
		var idx: int = Meta.node_order.find(id)

		if owned:
			draw_circle(c, r + 6.0, Color(col, 0.18))
			draw_circle(c, r, Color(col, 0.85))
			draw_circle(c, r * 0.82, Color(col.darkened(0.45), 1.0))
			draw_arc(c, r, 0.0, TAU, 44, Color(col.lightened(0.25), 0.95), 2.0, true)
		elif avail:
			var pulse: float = 0.5 + 0.5 * sin(phase * 2.0 + float(idx) * 1.3)
			draw_circle(c, r + 12.0, Color(col, 0.08 + 0.05 * pulse))
			draw_circle(c, r, Color(0.13, 0.10, 0.19, 1.0))
			draw_arc(c, r, 0.0, TAU, 44, col, 3.0, true)
			draw_arc(c, r + 5.0 + pulse * 6.0, 0.0, TAU, 44,
				Color(col, 0.45 * (1.0 - pulse)), 2.0, true)
		else:
			draw_circle(c, r, Color(0.115, 0.095, 0.165, 1.0))
			var border: Color = Color(col, 0.55) if no_dna else Color(0.55, 0.50, 0.64, 0.38)
			draw_arc(c, r, 0.0, TAU, 44, border, 2.0, true)

		var unlock := str(nd.get("unlock", ""))
		var glyph_alpha: float = 1.0
		if locked:
			glyph_alpha = 0.42
		elif no_dna:
			glyph_alpha = 0.80
		var tex: Texture2D = _organ_texture(unlock) if unlock != "" else null
		if tex != null:
			var side: float = r * 1.30
			draw_texture_rect(tex, Rect2(c - Vector2.ONE * side * 0.5, Vector2.ONE * side),
				false, Color(1.0, 1.0, 1.0, glyph_alpha))
		else:
			var gcol: Color = Color(1.0, 0.96, 0.98, 0.95) if owned else Color(col, glyph_alpha)
			if not _draw_icon(str(nd.get("icon", "")), c, r * 0.52, gcol):
				_draw_glyph(_branch_glyph(bid), c, r * 0.52, gcol)

		if owned:
			var bc := c + Vector2(r * 0.68, -r * 0.68)
			draw_circle(bc, 9.0, Color(0.12, 0.09, 0.18, 1.0))
			draw_circle(bc, 7.5, UITheme.GOOD)
			draw_polyline(PackedVector2Array([
				bc + Vector2(-3.2, 0.4), bc + Vector2(-0.8, 2.8), bc + Vector2(3.6, -2.6),
			]), Color(0.10, 0.18, 0.12, 0.90), 2.0, true)

		if id == selected_id:
			draw_arc(c, r + 9.0, 0.0, TAU, 48, Color(UITheme.AMBER, 0.95), 2.5, true)
		elif hov:
			draw_arc(c, r + 7.0, 0.0, TAU, 48, Color(1.0, 0.92, 0.96, 0.45), 1.5, true)

		var cost: int = int(nd.get("cost", 0))
		var cost_col: Color = UITheme.AMBER
		if owned:
			cost_col = Color(UITheme.GOOD, 0.85)
		elif locked:
			cost_col = Color(UITheme.TEXT_DIM, 0.55)
		elif no_dna:
			cost_col = UITheme.BAD
		var slot_w: float = _slot_width(id)
		var name_col: Color = Color(UITheme.TEXT, 0.95)
		if locked:
			name_col = Color(UITheme.TEXT_DIM, 0.62)
		var label := Loc.field(nd, "name")
		# the caption does not move when the disc swells on hover, and it is never cut
		var ly: float = _caption_top(id)
		var fit: Vector2 = _caption_fit(label, slot_w)
		draw_multiline_string(_font, Vector2(c.x - slot_w * 0.5, ly), label,
			HORIZONTAL_ALIGNMENT_CENTER, slot_w, int(fit.x), -1, name_col)
		var lh: float = fit.y
		var cost_text: String = "✓" if owned else Loc.t("GN_COST", [cost])
		draw_string(_font, Vector2(c.x - slot_w * 0.5, ly + lh + 2.0), cost_text,
			HORIZONTAL_ALIGNMENT_CENTER, slot_w, 13, cost_col)

		if flash.has(id):
			var f: float = float(flash[id])
			draw_circle(c, r + 10.0, Color(1.0, 1.0, 1.0, 0.45 * f))
			if not bool(Game.settings.get("reduced_motion", false)):
				# a ring spreading out from the gene that was just learned
				draw_arc(c, r + 10.0 + 34.0 * (1.0 - f), 0.0, TAU, 48, Color(col, 0.7 * f), 3.0, true)

	## Per-gene icons (genome.json "icon"), all drawn in code: soft fill + 2 px outline.
	func _draw_icon(kind: String, c: Vector2, r: float, col: Color) -> bool:
		var fill := Color(col, 0.28)
		match kind:
			"heart_plus":
				_draw_glyph("heart", c + Vector2(-r * 0.15, r * 0.05), r * 0.85, col)
				var p := c + Vector2(r * 0.62, -r * 0.55)
				draw_circle(p, r * 0.42, Color(0.10, 0.08, 0.16, 1.0))
				draw_line(p - Vector2(r * 0.24, 0), p + Vector2(r * 0.24, 0), col, 2.4, true)
				draw_line(p - Vector2(0, r * 0.24), p + Vector2(0, r * 0.24), col, 2.4, true)
			"vessel_wide":
				var a := c + Vector2(-r, r * 0.45)
				var b := c + Vector2(r, -r * 0.45)
				draw_line(a, b, Color(col, 0.35), r * 0.95, true)
				draw_line(a, b, col, 2.0, true)
				var n := (b - a).normalized().orthogonal() * r * 0.48
				draw_line(a + n, b + n, col, 2.0, true)
				draw_line(a - n, b - n, col, 2.0, true)
				for t in [0.3, 0.7]:
					draw_line(a.lerp(b, t) + n * 1.35, a.lerp(b, t) + n * 0.7, col, 2.0, true)
					draw_line(a.lerp(b, t) - n * 1.35, a.lerp(b, t) - n * 0.7, col, 2.0, true)
			"reserves":
				for q in [Vector2(-0.45, 0.35), Vector2(0.45, 0.35), Vector2(0.0, -0.35)]:
					var pc: Vector2 = c + q * r
					draw_circle(pc, r * 0.42, fill)
					draw_arc(pc, r * 0.42, 0.0, TAU, 24, col, 2.0, true)
					draw_circle(pc + Vector2(-r * 0.12, -r * 0.12), r * 0.1, col)
			"pulse":
				var pts := PackedVector2Array([c + Vector2(-r, 0), c + Vector2(-r * 0.45, 0), c + Vector2(-r * 0.25, -r * 0.8),
					c + Vector2(0.05 * r, r * 0.75), c + Vector2(r * 0.3, -r * 0.35), c + Vector2(r * 0.5, 0), c + Vector2(r, 0)])
				draw_polyline(pts, Color(col, 0.3), 6.0, true)
				draw_polyline(pts, col, 2.4, true)
			"dna_up":
				for i in 9:
					var t: float = float(i) / 8.0
					var y: float = lerpf(r, -r, t)
					var x: float = sin(t * TAU * 0.9) * r * 0.42
					draw_circle(c + Vector2(x - r * 0.25, y), 2.0, col)
					draw_circle(c + Vector2(-x - r * 0.25, y), 2.0, Color(col, 0.6))
					if i % 2 == 0:
						draw_line(c + Vector2(x - r * 0.25, y), c + Vector2(-x - r * 0.25, y), Color(col, 0.45), 1.4, true)
				var tip := c + Vector2(r * 0.7, -r * 0.7)
				draw_line(tip + Vector2(0, r * 1.1), tip, col, 2.4, true)
				draw_line(tip, tip + Vector2(-r * 0.3, r * 0.3), col, 2.4, true)
				draw_line(tip, tip + Vector2(r * 0.3, r * 0.3), col, 2.4, true)
			"spike":
				var sp := PackedVector2Array()
				for k in 16:
					var ang: float = -PI * 0.5 + TAU * float(k) / 16.0
					var rad: float = r if k % 2 == 0 else r * 0.45
					sp.append(c + Vector2(cos(ang), sin(ang)) * rad)
				draw_colored_polygon(sp, fill)
				sp.append(sp[0])
				draw_polyline(sp, col, 2.0, true)
				draw_circle(c, r * 0.18, col)
			"wall":
				var bw: float = r * 0.78
				var bh: float = r * 0.46
				for q in [Vector2(-0.42, -0.55), Vector2(0.42, -0.55), Vector2(0.0, 0.0), Vector2(-0.84, 0.0), Vector2(0.84, 0.0), Vector2(-0.42, 0.55), Vector2(0.42, 0.55)]:
					var w: float = bw * (0.5 if absf(q.x) > 0.8 else 1.0)
					var ctr: Vector2 = c + Vector2(q.x * r - (signf(q.x) * bw * 0.25 if absf(q.x) > 0.8 else 0.0), q.y * r)
					draw_style_box(UITheme.box(fill, 5, col, 2, 0), Rect2(ctr - Vector2(w, bh) * 0.5, Vector2(w, bh)))
			"bolt":
				var bp := PackedVector2Array([c + Vector2(r * 0.15, -r), c + Vector2(-r * 0.55, r * 0.12), c + Vector2(-r * 0.02, r * 0.12),
					c + Vector2(-r * 0.2, r), c + Vector2(r * 0.6, -r * 0.18), c + Vector2(r * 0.06, -r * 0.18)])
				draw_colored_polygon(bp, fill)
				bp.append(bp[0])
				draw_polyline(bp, col, 2.0, true)
			"target":
				draw_arc(c, r * 0.85, 0.0, TAU, 32, col, 2.0, true)
				draw_arc(c, r * 0.45, 0.0, TAU, 24, col, 2.0, true)
				draw_circle(c, r * 0.14, col)
				for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
					draw_line(c + d * r * 0.62, c + d * r * 1.1, col, 2.0, true)
			"chevrons":
				for k in 3:
					var y: float = c.y + r * 0.55 - float(k) * r * 0.5
					var ch := PackedVector2Array([Vector2(c.x - r * 0.7, y), Vector2(c.x, y - r * 0.42), Vector2(c.x + r * 0.7, y)])
					draw_polyline(ch, Color(col, 0.3), 6.0, true)
					draw_polyline(ch, col, 2.4, true)
			"sugar":
				var cube := PackedVector2Array([c + Vector2(0, -r * 0.9), c + Vector2(r * 0.85, -r * 0.42), c + Vector2(r * 0.85, r * 0.5),
					c + Vector2(0, r * 0.95), c + Vector2(-r * 0.85, r * 0.5), c + Vector2(-r * 0.85, -r * 0.42)])
				draw_colored_polygon(cube, fill)
				cube.append(cube[0])
				draw_polyline(cube, col, 2.0, true)
				draw_line(c + Vector2(0, r * 0.05), c + Vector2(0, r * 0.95), col, 2.0, true)
				draw_line(c + Vector2(0, r * 0.05), c + Vector2(-r * 0.85, -r * 0.42), col, 2.0, true)
				draw_line(c + Vector2(0, r * 0.05), c + Vector2(r * 0.85, -r * 0.42), col, 2.0, true)
			"recycle":
				for k in 3:
					var a0: float = -PI * 0.5 + TAU * float(k) / 3.0 + 0.25
					draw_arc(c, r * 0.72, a0, a0 + TAU / 3.0 - 0.55, 14, col, 2.4, true)
					var e: float = a0 + TAU / 3.0 - 0.55
					var tip := c + Vector2(cos(e), sin(e)) * r * 0.72
					var tg := Vector2(-sin(e), cos(e))
					draw_line(tip, tip - tg * r * 0.32 + Vector2(cos(e), sin(e)) * r * 0.2, col, 2.4, true)
					draw_line(tip, tip - tg * r * 0.32 - Vector2(cos(e), sin(e)) * r * 0.2, col, 2.4, true)
			"filter":
				var fp := PackedVector2Array([c + Vector2(-r, -r * 0.75), c + Vector2(r, -r * 0.75), c + Vector2(r * 0.2, r * 0.15),
					c + Vector2(r * 0.2, r * 0.9), c + Vector2(-r * 0.2, r * 0.9), c + Vector2(-r * 0.2, r * 0.15)])
				draw_colored_polygon(fp, fill)
				fp.append(fp[0])
				draw_polyline(fp, col, 2.0, true)
				for k in 3:
					draw_circle(c + Vector2(-r * 0.45 + float(k) * r * 0.45, -r * 0.42), 2.2, col)
			"sprout":
				draw_line(c + Vector2(0, r * 0.95), c + Vector2(0, -r * 0.1), col, 2.4, true)
				var lf := PackedVector2Array([c + Vector2(0, -r * 0.05), c + Vector2(-r * 0.55, -r * 0.6), c + Vector2(-r * 0.95, -r * 0.25),
					c + Vector2(-r * 0.4, r * 0.1)])
				draw_colored_polygon(lf, fill)
				lf.append(lf[0])
				draw_polyline(lf, col, 2.0, true)
				var rf := PackedVector2Array([c + Vector2(0, -r * 0.25), c + Vector2(r * 0.45, -r * 0.95), c + Vector2(r * 0.95, -r * 0.7),
					c + Vector2(r * 0.5, -r * 0.15)])
				draw_colored_polygon(rf, fill)
				rf.append(rf[0])
				draw_polyline(rf, col, 2.0, true)
				draw_arc(c + Vector2(0, r * 1.05), r * 0.55, PI, TAU, 12, col, 2.0, true)
			"flame":
				var shape: Array = [Vector2(0.0, 0.95), Vector2(-0.5, 0.72), Vector2(-0.72, 0.22), Vector2(-0.5, -0.25),
					Vector2(-0.18, -0.48), Vector2(0.02, -1.0), Vector2(0.36, -0.46), Vector2(0.64, -0.04),
					Vector2(0.68, 0.44), Vector2(0.42, 0.8)]
				var fl := PackedVector2Array()
				for q in shape:
					fl.append(c + q * r)
				draw_colored_polygon(fl, fill)
				fl.append(fl[0])
				draw_polyline(fl, col, 2.0, true)
				var inner := PackedVector2Array()
				for q in shape:
					inner.append(c + Vector2(q.x * 0.45, q.y * 0.5 + 0.38) * r)
				draw_colored_polygon(inner, Color(col, 0.75))
			_:
				return false
		return true

	func _draw_glyph(kind: String, c: Vector2, r: float, col: Color) -> void:
		match kind:
			"heart":
				var pts := PackedVector2Array()
				var steps := 30
				for i in steps + 1:
					var t: float = TAU * float(i) / float(steps)
					var x: float = 16.0 * pow(sin(t), 3.0)
					var y: float = -(13.0 * cos(t) - 5.0 * cos(2.0 * t) - 2.0 * cos(3.0 * t) - cos(4.0 * t))
					pts.append(c + Vector2(x, y) * (r / 17.0))
				draw_colored_polygon(pts, Color(col, 0.30))
				draw_polyline(pts, col, 2.0, true)
			"shield":
				var pts2 := PackedVector2Array([
					c + Vector2(0.0, -r),
					c + Vector2(r * 0.88, -r * 0.55),
					c + Vector2(r * 0.72, r * 0.45),
					c + Vector2(0.0, r),
					c + Vector2(-r * 0.72, r * 0.45),
					c + Vector2(-r * 0.88, -r * 0.55),
				])
				draw_colored_polygon(pts2, Color(col, 0.24))
				draw_polyline(pts2, col, 2.0, true)
				draw_line(c + Vector2(-r * 0.28, 0.0), c + Vector2(-r * 0.05, r * 0.28), col, 2.2, true)
				draw_line(c + Vector2(-r * 0.05, r * 0.28), c + Vector2(r * 0.35, -r * 0.25), col, 2.2, true)
			"droplet":
				var pts3 := PackedVector2Array([
					c + Vector2(0.0, -r * 1.15),
					c + Vector2(r * 0.82, r * 0.10),
					c + Vector2(r * 0.46, r * 0.82),
					c + Vector2(-r * 0.46, r * 0.82),
					c + Vector2(-r * 0.82, r * 0.10),
				])
				draw_colored_polygon(pts3, Color(col, 0.28))
				draw_polyline(pts3, col, 2.0, true)
				draw_circle(c + Vector2(0.0, r * 0.2), maxf(1.5, r * 0.16), col)
			_:
				draw_circle(c, r * 0.86, Color(col, 0.22))
				draw_arc(c, r * 0.86, 0.0, TAU, 30, col, 2.0, true)
				draw_circle(c + Vector2(-r * 0.16, -r * 0.16), r * 0.32, Color(col, 0.6))

	func _hit(pos: Vector2) -> String:
		var r: float = _node_r() + 10.0
		for raw_id in Meta.node_order:
			var nid := str(raw_id)
			if pos.distance_to(_node_center(nid)) <= r:
				return nid
		return ""

	func _gui_input(event: InputEvent) -> void:
		var mb := event as InputEventMouseButton
		if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			var hit := _hit(mb.position)
			if hit != "":
				selected_id = hit
				queue_redraw()
				node_pressed.emit(hit)
				accept_event()
			return
		var mm := event as InputEventMouseMotion
		if mm != null:
			var h := _hit(mm.position)
			if h != hover_id:
				hover_id = h
				if h != "":
					var nd: Dictionary = Meta.node(h)
					tooltip_text = Loc.field(nd, "name")
					node_hovered.emit(h)
				else:
					tooltip_text = ""
				queue_redraw()


## One gene drawn large (the detail card's picture when the gene unlocks no organ): the same disc
## and code-drawn icon as its node in the tree.
class GeneIcon extends GenomeTree:
	var gene_id: String = ""

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_font = UITheme.font(700)

	func _process(_delta: float) -> void:
		pass

	func _gui_input(_event: InputEvent) -> void:
		pass

	func _draw() -> void:
		var nd: Dictionary = Meta.node(gene_id)
		if nd.is_empty() or size.x < 8.0:
			return
		var bid := str(nd.get("branch", ""))
		var col: Color = _branch_color(bid)
		var state: String = Meta.can_buy(gene_id)
		var owned: bool = state == "G_OWNED"
		var c: Vector2 = size * 0.5
		var r: float = minf(size.x, size.y) * 0.5 - 6.0
		draw_circle(c, r + 5.0, Color(col, 0.14))
		if owned:
			draw_circle(c, r, Color(col, 0.85))
			draw_circle(c, r * 0.86, Color(col.darkened(0.45), 1.0))
		else:
			draw_circle(c, r, Color(0.13, 0.10, 0.19, 1.0))
		draw_arc(c, r, 0.0, TAU, 56, Color(col.lightened(0.2), 0.95), 2.5, true)
		var gcol: Color = Color(1.0, 0.96, 0.98, 0.95) if owned else col
		if not _draw_icon(str(nd.get("icon", "")), c, r * 0.52, gcol):
			_draw_glyph(_branch_glyph(bid), c, r * 0.52, gcol)


var _tree: GenomeTree
var _detail_box: VBoxContainer
var _detail_scroll: ScrollContainer
var _title: Label
var _dna_label: Label
var _hint: Label
var _back_btn: Button
var _last_hover_ms: int = 0


func _ready() -> void:
	theme = UITheme.get_theme()
	mouse_filter = Control.MOUSE_FILTER_STOP
	focus_mode = Control.FOCUS_ALL
	_build()
	_select_initial()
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
		clampf(vp.x * 0.755, 900.0, 1200.0),
		clampf(vp.y * 0.845, 560.0, 760.0))

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 22)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 18)
	margin.add_theme_constant_override("margin_bottom", 14)
	add_child(margin)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 8)
	margin.add_child(root)

	root.add_child(_build_header())

	_hint = Label.new()
	_hint.add_theme_font_size_override("font_size", 13)
	_hint.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_hint)

	var sep := ColorRect.new()
	sep.color = Color(UITheme.BORDER, 0.55)
	sep.custom_minimum_size = Vector2(0, 2)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(sep)

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 14)
	root.add_child(body)

	_tree = GenomeTree.new()
	_tree.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.custom_minimum_size = Vector2(520, 0)
	_tree.node_pressed.connect(_on_node_pressed)
	_tree.node_hovered.connect(_on_node_hovered)
	body.add_child(_tree)

	body.add_child(_build_detail())

	_rebuild_texts()


func _build_header() -> HBoxContainer:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)

	_title = UITheme.window_title("")
	header.add_child(_title)

	var chip := PanelContainer.new()
	chip.add_theme_stylebox_override("panel",
		UITheme.sbox(Color(0.06, 0.05, 0.03, 0.92), 10, Color(UITheme.AMBER, 0.5), 1, 6))
	header.add_child(chip)

	var chip_row := HBoxContainer.new()
	chip_row.add_theme_constant_override("separation", 6)
	chip.add_child(chip_row)

	var glyph := DnaGlyph.new()
	glyph.tint = UITheme.AMBER
	glyph.custom_minimum_size = Vector2(20, 24)
	glyph.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip_row.add_child(glyph)

	_dna_label = Label.new()
	_dna_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_dna_label.add_theme_font_override("font", UITheme.font(700))
	_dna_label.add_theme_font_size_override("font_size", 17)
	_dna_label.add_theme_color_override("font_color", UITheme.AMBER)
	chip_row.add_child(_dna_label)

	# the one close key every window has
	_back_btn = UITheme.close_key(_on_close)
	header.add_child(_back_btn)

	return header


func _build_detail() -> PanelContainer:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(356, 0)
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# opaque: nothing of the window shows through the gene's description
	card.add_theme_stylebox_override("panel", UITheme.card_box(Color(UITheme.BORDER, 0.5), 0, 14.0))

	var card_margin := MarginContainer.new()
	card_margin.add_theme_constant_override("margin_left", 16)
	card_margin.add_theme_constant_override("margin_right", 14)
	card_margin.add_theme_constant_override("margin_top", 16)
	card_margin.add_theme_constant_override("margin_bottom", 14)
	card.add_child(card_margin)

	_detail_scroll = ScrollContainer.new()
	_detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card_margin.add_child(_detail_scroll)

	_detail_box = VBoxContainer.new()
	_detail_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# fills the card's height, so the Learn key can sit at its bottom
	_detail_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_box.add_theme_constant_override("separation", 10)
	_detail_scroll.add_child(_detail_box)
	return card


# ------------------------------------------------------------------ selection + detail

func _select_initial() -> void:
	var pick := ""
	for raw_id in Meta.node_order:
		var nid := str(raw_id)
		if Meta.can_buy(nid) == "":
			pick = nid
			break
	if pick == "" and not Meta.node_order.is_empty():
		pick = str(Meta.node_order[0])
	if pick != "":
		_tree.selected_id = pick
	_tree.queue_redraw()
	_rebuild_detail()


func _select_node(node_id: String, sound: bool) -> void:
	if Meta.node(node_id).is_empty():
		return
	_tree.selected_id = node_id
	_tree.queue_redraw()
	_rebuild_detail()
	if sound:
		Audio.play_sfx("click")


func _on_node_pressed(node_id: String) -> void:
	_select_node(node_id, true)


func _on_node_hovered(_node_id: String) -> void:
	_hover_sfx()


func _rebuild_detail() -> void:
	if _detail_box == null:
		return
	for c in _detail_box.get_children():
		_detail_box.remove_child(c)
		c.queue_free()
	if _detail_scroll != null:
		_detail_scroll.scroll_vertical = 0

	var node_id: String = _tree.selected_id
	if node_id == "":
		var empty := Label.new()
		empty.text = Loc.t("GN_SELECT")
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		_detail_box.add_child(empty)
		return

	var nd: Dictionary = Meta.node(node_id)
	var bid := str(nd.get("branch", ""))
	var col: Color = _branch_color(bid)
	var state: String = Meta.can_buy(node_id)
	var owned: bool = state == "G_OWNED"

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 12)
	_detail_box.add_child(head)

	var unlock := str(nd.get("unlock", ""))
	var tex: Texture2D = _organ_texture(unlock) if unlock != "" else null
	if tex != null:
		var icon := TextureRect.new()
		icon.texture = tex
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.custom_minimum_size = Vector2(66, 66)
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		head.add_child(icon)
	else:
		# no organ to show: the gene's own icon, large
		var gi := GeneIcon.new()
		gi.gene_id = node_id
		gi.custom_minimum_size = Vector2(80, 80)
		gi.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		head.add_child(gi)

	var head_col := VBoxContainer.new()
	head_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head_col.add_theme_constant_override("separation", 3)
	head.add_child(head_col)

	var name_l := Label.new()
	name_l.text = Loc.field(nd, "name")
	name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_l.add_theme_font_override("font", UITheme.font(800))
	name_l.add_theme_font_size_override("font_size", 23)
	name_l.add_theme_color_override("font_color", UITheme.TEXT)
	head_col.add_child(name_l)

	var branch_l := Label.new()
	branch_l.text = _branch_name(bid)
	branch_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	branch_l.add_theme_font_size_override("font_size", 13)
	branch_l.add_theme_color_override("font_color", Color(col, 0.95))
	head_col.add_child(branch_l)

	var desc := Label.new()
	desc.text = Loc.field(nd, "desc")
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 14)
	desc.add_theme_color_override("font_color", UITheme.TEXT)
	_detail_box.add_child(desc)

	if unlock != "":
		var organ_def: Dictionary = Defs.organ(unlock)
		if not organ_def.is_empty():
			var unlocks := Label.new()
			unlocks.text = Loc.t("GN_UNLOCKS", [Loc.field(organ_def, "name")])
			unlocks.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			unlocks.add_theme_font_size_override("font_size", 13)
			unlocks.add_theme_color_override("font_color", UITheme.ACCENT)
			_detail_box.add_child(unlocks)

	# what learning it does to the heart, as numbers
	var hp_mult: float = float((nd.get("mods", {}) as Dictionary).get("heart_hp", 1.0))
	if absf(hp_mult - 1.0) > 0.001:
		var base_hp: float = Defs.num(Defs.organ("heart"), "hp", 2000.0)
		for raw_own in Meta.profile.get("nodes", []):
			var oid := str(raw_own)
			if oid != node_id:
				base_hp *= float((Meta.node(oid).get("mods", {}) as Dictionary).get("heart_hp", 1.0))
		var hp_l := Label.new()
		hp_l.text = Loc.t("UIP_GN_HEART_HP", [int(round(base_hp)), int(round(base_hp * hp_mult))])
		hp_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hp_l.add_theme_font_size_override("font_size", 13)
		hp_l.add_theme_color_override("font_color", UITheme.GOOD)
		_detail_box.add_child(hp_l)

	# the genes this one opens the way to
	var opens := PackedStringArray()
	for raw_child in Meta.node_order:
		var cid := str(raw_child)
		var creqs: Array = Meta.node(cid).get("requires", [])
		if creqs.has(node_id):
			opens.append(Loc.field(Meta.node(cid), "name"))
	if not opens.is_empty():
		var opens_l := Label.new()
		opens_l.text = Loc.t("UIP_GN_OPENS", [", ".join(opens)])
		opens_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		opens_l.add_theme_font_size_override("font_size", 13)
		opens_l.add_theme_color_override("font_color", Color(col.lightened(0.25), 0.95))
		_detail_box.add_child(opens_l)

	_detail_box.add_child(_divider())

	var cost: int = int(nd.get("cost", 0))
	_add_row(Loc.t("GN_PRICE"), Loc.t("GN_COST", [cost]),
		UITheme.GOOD if owned else UITheme.AMBER)

	var reqs: Array = nd.get("requires", [])
	if not reqs.is_empty():
		var names := PackedStringArray()
		for raw_req in reqs:
			var req_id := str(raw_req)
			names.append(Loc.field(Meta.node(req_id), "name"))
		var req_l := Label.new()
		req_l.text = Loc.t("GN_REQUIRES", [", ".join(names)])
		req_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		req_l.add_theme_font_size_override("font_size", 13)
		req_l.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		_detail_box.add_child(req_l)

	if state != "":
		var state_l := Label.new()
		state_l.text = Loc.t(state)
		state_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		state_l.add_theme_font_size_override("font_size", 14)
		var state_col: Color = UITheme.WARN
		if state == "G_OWNED":
			state_col = UITheme.GOOD
		elif state == "G_NO_DNA":
			state_col = UITheme.BAD
		state_l.add_theme_color_override("font_color", state_col)
		_detail_box.add_child(state_l)

	# the Learn key sits at the bottom of the card
	var push := Control.new()
	push.size_flags_vertical = Control.SIZE_EXPAND_FILL
	push.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_box.add_child(push)
	_detail_box.add_child(_divider())

	var buy := Button.new()
	buy.text = Loc.t("GN_OWNED") if owned else Loc.t("GN_BUY", [cost])
	buy.custom_minimum_size = Vector2(0, 48)
	buy.disabled = state != ""
	buy.focus_mode = Control.FOCUS_NONE
	buy.add_theme_font_override("font", UITheme.font(800))
	buy.add_theme_font_size_override("font_size", 18)
	buy.mouse_entered.connect(_hover_sfx)
	buy.pressed.connect(_on_buy.bind(node_id))
	_style_primary(buy)
	_detail_box.add_child(buy)
	# the new card fades in instead of snapping (alpha only: it lives in a container)
	UIMotion.refresh(_detail_box)


func _add_row(key: String, value: String, value_color: Color) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	_detail_box.add_child(row)

	var k := Label.new()
	k.text = key
	k.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	k.add_theme_font_size_override("font_size", 14)
	k.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	row.add_child(k)

	var v := Label.new()
	v.text = value
	v.custom_minimum_size = Vector2(80, 0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.add_theme_font_override("font", UITheme.font(700))
	v.add_theme_font_size_override("font_size", 14)
	v.add_theme_color_override("font_color", value_color)
	row.add_child(v)


func _divider() -> ColorRect:
	var sep := ColorRect.new()
	sep.color = Color(UITheme.BORDER, 0.35)
	sep.custom_minimum_size = Vector2(0, 1)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return sep


func _branch_name(bid: String) -> String:
	for b in Meta.branches:
		var bd: Dictionary = b
		if str(bd.get("id", "")) == bid:
			return Loc.field(bd, "name")
	return bid


func _branch_color(bid: String) -> Color:
	for b in Meta.branches:
		var bd: Dictionary = b
		if str(bd.get("id", "")) == bid:
			return Defs.color(bd, "color", UITheme.ACCENT)
	return UITheme.ACCENT


func _organ_texture(organ_id: String) -> Texture2D:
	var path := ORGAN_DIR + organ_id + ".png"
	if not ResourceLoader.exists(path):
		return null
	var res = load(path)
	if res is Texture2D:
		return res as Texture2D
	return null


# ------------------------------------------------------------------ actions

func _on_buy(node_id: String) -> void:
	if Meta.can_buy(node_id) != "":
		Audio.play_sfx("error")
		return
	var dna_before: int = Meta.dna()
	if Meta.buy(node_id):
		if _tree != null:
			_tree.flash[node_id] = 1.0
			_tree.queue_redraw()
		Audio.play_sfx("genome_unlock")
		_refresh_all()
		_count_dna(dna_before, Meta.dna())
		_grow_links_from(node_id)
	else:
		Audio.play_sfx("error")


## The DNA chip counts down to what is left instead of jumping (reduced motion: at once).
func _count_dna(from: int, to: int) -> void:
	if _dna_label == null or from == to or UIMotion.reduced():
		return
	var lbl := _dna_label
	var set_n := func(v: float) -> void:
		if is_instance_valid(lbl):
			lbl.text = Loc.t("CM_DNA", [int(round(v))])
	var tw := lbl.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_method(set_n, float(from), float(to), 0.4).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## The links down to the genes that this purchase made learnable fill with colour.
func _grow_links_from(node_id: String) -> void:
	if _tree == null or UIMotion.reduced():
		return
	var tree := _tree
	for raw_child in Meta.node_order:
		var cid := str(raw_child)
		var creqs: Array = Meta.node(cid).get("requires", [])
		if not creqs.has(node_id) or Meta.owns(cid):
			continue
		tree.link_fill[cid] = 0.0
		var set_f := func(v: float) -> void:
			if is_instance_valid(tree):
				tree.link_fill[cid] = v
		var done := func() -> void:
			if is_instance_valid(tree):
				tree.link_fill.erase(cid)
		var tw := tree.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		tw.tween_interval(0.15)
		tw.tween_method(set_f, 0.0, 1.0, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_callback(done)


## No sound here: whoever closes the window (main menu, Host map) does it with UIMotion.close,
## which plays panel_close once (× and Esc alike).
func _on_close() -> void:
	closed.emit()


func _refresh_all() -> void:
	_refresh_header()
	if _tree != null:
		_tree.queue_redraw()
	_rebuild_detail()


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
	_title.text = Loc.t("GN_TITLE")
	_back_btn.tooltip_text = Loc.t("UIP_CLOSE_ESC")
	_hint.text = Loc.t("GN_HINT")
	_refresh_header()


# ------------------------------------------------------------------ input + helpers

func _input(event: InputEvent) -> void:
	if not is_visible_in_tree():
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match key.keycode:
		KEY_ESCAPE:
			# mark the key handled first: closing removes this panel from the tree, and after that
			# get_viewport() is null (a hard crash in release builds)
			get_viewport().set_input_as_handled()
			_on_close()
		KEY_TAB, KEY_RIGHT, KEY_DOWN:
			_step_selection(1)
		KEY_LEFT, KEY_UP:
			_step_selection(-1)
		KEY_ENTER, KEY_KP_ENTER:
			get_viewport().set_input_as_handled()
			_on_buy(_tree.selected_id)


func _step_selection(step: int) -> void:
	if Meta.node_order.is_empty():
		return
	var n: int = Meta.node_order.size()
	var cur: int = Meta.node_order.find(_tree.selected_id)
	if cur < 0:
		cur = 0
	var next: int = posmod(cur + step, n)
	_select_node(str(Meta.node_order[next]), true)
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


func _style_primary(b: Button) -> void:
	b.add_theme_stylebox_override("normal", UITheme.kbox(UITheme.ACCENT.darkened(0.58), 14,
		Color(UITheme.ACCENT, 0.85), 2, 10))
	b.add_theme_stylebox_override("hover", UITheme.kbox(UITheme.ACCENT.darkened(0.46), 14,
		UITheme.ACCENT, 2, 10))
	b.add_theme_stylebox_override("pressed", UITheme.kbox(UITheme.ACCENT.darkened(0.66), 14,
		Color.WHITE, 2, 10))
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.add_theme_stylebox_override("disabled", UITheme.kbox(Color(0.16, 0.13, 0.21, 0.6), 14,
		Color(UITheme.BORDER, 0.22), 1, 10))
	b.add_theme_color_override("font_color", Color(0.92, 1.0, 0.98))
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", Color(UITheme.TEXT_DIM, 0.55))
	UITheme.animate_key(b, 0.9, true)
