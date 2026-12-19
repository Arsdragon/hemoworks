class_name MapGen
extends RefCounted
## Procedural "Lung Reef" region: a soft blob of living tissue floating in the dark,
## cartilage reefs (walls), air pockets, amber nutrient beds and wounds (breaches) on the rim.
## Layouts (campaign levels pick one): "blob" (default), "lobes" (two lobes and a narrow neck
## around the heart), "ring" (heart island, a void moat and an outer ring joined by 3 bridges),
## "islands" (heart island + 5 satellites on bridges), "corridor" (a long winding body).

const W := 72
const H := 56

const LAYOUTS := ["blob", "lobes", "ring", "islands", "corridor"]

static func generate(seed_value: int, breach_count: int = 3, layout: String = "blob") -> Grid:
	if layout != "blob" and layout in LAYOUTS:
		return _generate_shaped(seed_value, breach_count, layout)
	var g := Grid.new(W, H)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var shape := FastNoiseLite.new()
	shape.seed = seed_value
	shape.frequency = 0.045
	var reef := FastNoiseLite.new()
	reef.seed = seed_value + 11
	reef.frequency = 0.09
	reef.noise_type = FastNoiseLite.TYPE_CELLULAR
	var air := FastNoiseLite.new()
	air.seed = seed_value + 23
	air.frequency = 0.12
	var center := Vector2(W, H) * 0.5
	var a := W * 0.47
	var b := H * 0.46
	for y in H:
		for x in W:
			var p := Vector2(x + 0.5, y + 0.5)
			var e := pow((p.x - center.x) / a, 2) + pow((p.y - center.y) / b, 2)
			var v := 1.0 - e + shape.get_noise_2d(x, y) * 0.45
			var i := y * W + x
			if v < 0.0:
				g.tissue[i] = Grid.T_VOID
				continue
			g.tissue[i] = Grid.T_TISSUE
			var dc := p.distance_to(center)
			if dc > 8.0:
				if reef.get_noise_2d(x, y) > 0.55 and v > 0.12:
					g.tissue[i] = Grid.T_WALL
				elif air.get_noise_2d(x, y) > 0.48 and v > 0.25:
					g.tissue[i] = Grid.T_VOID
	# nutrient beds: two close to the heart, more further away
	var placed := 0
	var tries := 0
	while placed < 9 and tries < 400:
		tries += 1
		var near := placed < 2
		var ang := rng.randf() * TAU
		var r := rng.randf_range(6.0, 11.0) if near else rng.randf_range(11.0, 26.0)
		var c := center + Vector2(cos(ang), sin(ang)) * Vector2(r * 1.25, r)
		var ci := Vector2i(c)
		if not g.in_bounds(ci) or g.get_tissue(ci) != Grid.T_TISSUE:
			continue
		var rad := rng.randf_range(1.6, 2.8) if near else rng.randf_range(1.8, 3.4)
		for y in range(ci.y - 4, ci.y + 5):
			for x in range(ci.x - 4, ci.x + 5):
				var cc := Vector2i(x, y)
				if g.get_tissue(cc) == Grid.T_TISSUE and Vector2(cc).distance_to(Vector2(ci)) <= rad:
					var k := g.idx(cc)
					g.tissue[k] = Grid.T_NUTRIENT
					g.nutrient[k] = rng.randf_range(350.0, 600.0)
		placed += 1
	# breaches on the rim, evenly spread with jitter; carve a corridor to the center
	var base_ang := rng.randf() * TAU
	for k in breach_count:
		var ang := base_ang + TAU * k / breach_count + rng.randf_range(-0.35, 0.35)
		var dir := Vector2(cos(ang), sin(ang))
		var last := Vector2i(center)
		var t := 4.0
		while t < 60.0:
			var c := Vector2i(center + dir * Vector2(t * 1.25, t))
			if not g.in_bounds(c):
				break
			var any_solid := false
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var cc := c + Vector2i(dx, dy)
					if g.in_bounds(cc):
						var tt := g.get_tissue(cc)
						if tt == Grid.T_WALL or (tt == Grid.T_VOID and _inside_body(g, cc, center, a, b, shape)):
							g.tissue[g.idx(cc)] = Grid.T_TISSUE
						if g.is_solid_ground(cc):
							any_solid = true
			if any_solid:
				last = c
			else:
				break
			t += 1.0
		# the walk stops on the rim; make sure the wound itself sits on solid ground
		if not g.is_solid_ground(last):
			var best := last
			var bd := 99.0
			for dy in range(-2, 3):
				for dx in range(-2, 3):
					var cc := last + Vector2i(dx, dy)
					if g.in_bounds(cc) and g.is_solid_ground(cc) and Vector2(dx, dy).length() < bd:
						bd = Vector2(dx, dy).length()
						best = cc
			last = best
		g.breaches.append(last)
		for y in range(last.y - 2, last.y + 3):
			for x in range(last.x - 2, last.x + 3):
				var cc := Vector2i(x, y)
				if g.in_bounds(cc) and g.is_solid_ground(cc) and Vector2(cc).distance_to(Vector2(last)) <= 1.8:
					g.tissue[g.idx(cc)] = Grid.T_NECROTIC
					g.infection[g.idx(cc)] = 1.0
	# clear heart area
	for y in range(int(center.y) - 6, int(center.y) + 7):
		for x in range(int(center.x) - 6, int(center.x) + 7):
			var cc := Vector2i(x, y)
			if Vector2(cc).distance_to(center) <= 6.5 and g.get_tissue(cc) != Grid.T_NUTRIENT:
				g.tissue[g.idx(cc)] = Grid.T_TISSUE
	_ensure_breaches_reachable(g, Vector2i(center))
	return g

## Guarantees a ground path from every wound to the heart: carves a 3-wide corridor if needed.
static func _ensure_breaches_reachable(g: Grid, heart: Vector2i) -> void:
	var seen := {}
	var q: Array[Vector2i] = [heart]
	seen[heart] = true
	while not q.is_empty():
		var c: Vector2i = q.pop_back()
		for d in Grid.DIRS:
			var n := c + d
			if g.in_bounds(n) and not seen.has(n) and g.is_solid_ground(n):
				seen[n] = true
				q.append(n)
	for b in g.breaches:
		if seen.has(b):
			continue
		var steps := int(Vector2(b).distance_to(Vector2(heart))) + 1
		for k in steps:
			var p := Vector2i(Vector2(b).lerp(Vector2(heart), float(k) / steps).round())
			if seen.has(p):
				break
			for dy in range(-1, 2):
				for dx in range(-1, 2):
					var cc := p + Vector2i(dx, dy)
					if g.in_bounds(cc) and not g.is_solid_ground(cc):
						g.tissue[g.idx(cc)] = Grid.T_TISSUE

static func _inside_body(g: Grid, c: Vector2i, center: Vector2, a: float, b: float, shape: FastNoiseLite) -> bool:
	var p := Vector2(c) + Vector2(0.5, 0.5)
	var e := pow((p.x - center.x) / a, 2) + pow((p.y - center.y) / b, 2)
	return 1.0 - e + shape.get_noise_2d(c.x, c.y) * 0.45 >= 0.0

## Body field of a layout at p: > 0 inside the tissue. protect = narrow parts that must stay
## open (bridges, necks), so no reefs or air pockets are placed there.
static func _field(layout: String, p: Vector2, center: Vector2, rot: float) -> Array:
	var a := W * 0.47
	var b := H * 0.46
	var rho := sqrt(pow((p.x - center.x) / a, 2) + pow((p.y - center.y) / b, 2))
	var ang := atan2((p.y - center.y) / b, (p.x - center.x) / a)
	match layout:
		"lobes":
			var lc := center + Vector2(-W * 0.25, 0.0)
			var rc := center + Vector2(W * 0.25, 0.0)
			var la := W * 0.21
			var lb := H * 0.40
			var l := 1.0 - (pow((p.x - lc.x) / la, 2) + pow((p.y - lc.y) / lb, 2))
			var r := 1.0 - (pow((p.x - rc.x) / la, 2) + pow((p.y - rc.y) / lb, 2))
			var neck: float = (1.0 - absf(p.y - center.y) / 3.6) * 0.45 if absf(p.x - center.x) < W * 0.3 else -1.0
			var chamber := (1.0 - p.distance_to(center) / 8.5) * 0.6
			var v: float = maxf(maxf(l, r), maxf(neck, chamber))
			return [v, neck > 0.0 and chamber <= 0.0 and l <= 0.05 and r <= 0.05]
		"ring":
			var island: float = (0.30 - rho) * 3.0
			var ring: float = minf(rho - 0.47, 1.0 - rho) * 3.0
			var bridge := -1.0
			if rho > 0.24 and rho < 0.53:
				for k in 3:
					var ba: float = rot + TAU * float(k) / 3.0
					var dirv := Vector2(cos(ba), sin(ba))
					var rel := (p - center) / Vector2(a, b)
					var along: float = rel.dot(dirv)
					var off: float = absf(rel.dot(dirv.orthogonal())) * a
					if along > 0.0:
						bridge = maxf(bridge, (1.0 - off / 1.8) * 0.4)
			var v2: float = maxf(maxf(island, ring), bridge)
			return [v2, bridge > 0.0 and island <= 0.0 and ring <= 0.0]
		"islands":
			var v3: float = (0.30 - rho) * 3.0
			var prot := false
			for k in 5:
				var ba2: float = rot + TAU * float(k) / 5.0
				var sc := center + Vector2(cos(ba2) * a * 0.68, sin(ba2) * b * 0.68)
				var sat: float = 1.0 - (pow((p.x - sc.x) / (a * 0.24), 2) + pow((p.y - sc.y) / (b * 0.26), 2))
				v3 = maxf(v3, sat)
				# spoke from the heart island to this satellite
				var d := sc - center
				var t: float = clampf((p - center).dot(d) / d.length_squared(), 0.0, 1.0)
				var dist: float = p.distance_to(center + d * t)
				var spoke: float = (1.0 - dist / 1.7) * 0.4
				if spoke > 0.0 and v3 <= 0.0:
					prot = true
				v3 = maxf(v3, spoke)
			return [v3, prot]
		"corridor":
			var yc: float = center.y + H * 0.27 * sin((p.x - center.x) * 0.105)
			var hw: float = 7.0 + 1.8 * sin(p.x * 0.31 + rot)
			var v4: float = 1.0 - absf(p.y - yc) / hw
			v4 -= maxf(0.0, absf(p.x - center.x) - W * 0.45) * 0.35
			v4 = maxf(v4, (1.0 - p.distance_to(center) / 8.0) * 0.6)
			return [v4, false]
	return [1.0 - rho * rho, false]

## Non-blob layouts: shape from _field, features kept off the narrow parts, wounds on the far rim
## (spread by angle), and no carved shortcuts, so bridges and necks stay real chokepoints.
static func _generate_shaped(seed_value: int, breach_count: int, layout: String) -> Grid:
	var g := Grid.new(W, H)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var shape := FastNoiseLite.new()
	shape.seed = seed_value
	shape.frequency = 0.06
	var reef := FastNoiseLite.new()
	reef.seed = seed_value + 11
	reef.frequency = 0.09
	reef.noise_type = FastNoiseLite.TYPE_CELLULAR
	var air := FastNoiseLite.new()
	air.seed = seed_value + 23
	air.frequency = 0.12
	var center := Vector2(W, H) * 0.5
	var rot := rng.randf() * TAU
	for y in H:
		for x in W:
			var p := Vector2(x + 0.5, y + 0.5)
			var f: Array = _field(layout, p, center, rot)
			var protect: bool = f[1]
			var v: float = float(f[0]) + (0.0 if protect else shape.get_noise_2d(x, y) * 0.18)
			var i := y * W + x
			var border := x < 1 or y < 1 or x >= W - 1 or y >= H - 1
			if v < 0.0 or border:
				g.tissue[i] = Grid.T_VOID
				continue
			g.tissue[i] = Grid.T_TISSUE
			if protect or p.distance_to(center) <= 9.0:
				continue
			if reef.get_noise_2d(x, y) > 0.6 and v > 0.2:
				g.tissue[i] = Grid.T_WALL
			elif air.get_noise_2d(x, y) > 0.55 and v > 0.35:
				g.tissue[i] = Grid.T_VOID
	# heart chamber
	for y in range(int(center.y) - 7, int(center.y) + 8):
		for x in range(int(center.x) - 7, int(center.x) + 8):
			var cc := Vector2i(x, y)
			if g.in_bounds(cc) and Vector2(cc).distance_to(center) <= 6.5:
				g.tissue[g.idx(cc)] = Grid.T_TISSUE
	# nutrient beds: two close to the heart, the rest anywhere on open tissue
	var placed := 0
	var tries := 0
	while placed < 9 and tries < 800:
		tries += 1
		var near := placed < 2
		var c: Vector2i
		if near:
			var an := rng.randf() * TAU
			var rr := rng.randf_range(5.5, 9.5)
			c = Vector2i(center + Vector2(cos(an), sin(an)) * rr)
		else:
			c = Vector2i(rng.randi_range(3, W - 4), rng.randi_range(3, H - 4))
		if not g.in_bounds(c) or g.get_tissue(c) != Grid.T_TISSUE:
			continue
		if not near and Vector2(c).distance_to(center) < 10.0:
			continue
		var rad := rng.randf_range(1.6, 2.6) if near else rng.randf_range(1.8, 3.2)
		for y in range(c.y - 4, c.y + 5):
			for x in range(c.x - 4, c.x + 5):
				var cc := Vector2i(x, y)
				if g.get_tissue(cc) == Grid.T_TISSUE and Vector2(cc).distance_to(Vector2(c)) <= rad:
					var k := g.idx(cc)
					g.tissue[k] = Grid.T_NUTRIENT
					g.nutrient[k] = rng.randf_range(350.0, 600.0)
		placed += 1
	# wounds: the farthest solid cell inside each angular sector
	var reach := _reachable(g, Vector2i(center))
	var base_ang := 0.0 if layout == "corridor" else rng.randf() * TAU
	for k in breach_count:
		var target: float = base_ang + TAU * float(k) / float(breach_count)
		var best := Vector2i(-1, -1)
		var bd := -1.0
		for key in reach:
			var c2: Vector2i = key
			var dv := Vector2(c2) - center
			var da: float = absf(angle_difference(atan2(dv.y, dv.x), target))
			if da > PI / float(breach_count):
				continue
			var score: float = dv.length() - da * 6.0
			if score > bd and g.is_solid_ground(c2) and g.get_tissue(c2) != Grid.T_NUTRIENT:
				bd = score
				best = c2
		if best.x < 0:
			continue
		g.breaches.append(best)
		for y in range(best.y - 2, best.y + 3):
			for x in range(best.x - 2, best.x + 3):
				var cc := Vector2i(x, y)
				if g.in_bounds(cc) and g.is_solid_ground(cc) and Vector2(cc).distance_to(Vector2(best)) <= 1.8:
					g.tissue[g.idx(cc)] = Grid.T_NECROTIC
					g.infection[g.idx(cc)] = 1.0
	_ensure_breaches_reachable(g, Vector2i(center))
	return g

static func _reachable(g: Grid, from: Vector2i) -> Dictionary:
	var seen := {}
	var q: Array[Vector2i] = [from]
	seen[from] = true
	while not q.is_empty():
		var c: Vector2i = q.pop_back()
		for d in Grid.DIRS:
			var n := c + d
			if g.in_bounds(n) and not seen.has(n) and g.is_solid_ground(n):
				seen[n] = true
				q.append(n)
	return seen

static func heart_cell() -> Vector2i:
	return Vector2i(W / 2 - 1, H / 2 - 1)

# ------------------------------------------------------------------ tutorial level
## Small hand-made body for the tutorial. Landmarks (cells) the lesson script can use:
const TUT_W := 50
const TUT_H := 30
const TUT_HEART := Vector2i(9, 13)          # 3x3 heart, top-left cell
const TUT_VESSEL_TARGET := Vector2i(17, 14)  # "draw a vessel from the heart to here"
const TUT_LUNG_SPOT := Vector2i(13, 12)      # 2x2 lung touching that vessel from above
const TUT_NUTRIENT := Vector2i(6, 7)         # top-left of a 2x2 spot fully on the near nutrient bed
const TUT_NUTRIENT_FAR := Vector2i(20, 22)   # second bed (for later expansion)
const TUT_DEMO_BRANCH := Vector2i(10, 12)    # overload demo: branch starts above the heart
const TUT_CHOKE := Vector2i(28, 15)          # where to put the first defense (before the cartilage gap)
const TUT_PHAGE_SPOT := Vector2i(24, 21)     # phage lesson: enemy appears here next to the far vessels

## The base the tutorial teaches, piece by piece, in this order. At the end the player owns a
## fortified working base: economy in the west, artery trunk east, a membrane wall closing the
## cartilage gap with a mast cell + antibody gland behind it, a stem cell mending them, a nerve
## node boosting them, and a second branch down to the far bed with a valve and a lymph node.
## The valve sits low on that branch (21,20) and the lymph node beside the branch just above it
## (22..23, 19..20): its ports are (21,19), always fed from the trunk, and the valve cell itself,
## so the node keeps its blood while the valve is shut and never bypasses it (no lymph cell
## touches (21,21), the only vessel cell below the valve). Its filter covers (21,21), where the
## phages dive in, and gut2 is inside its cleansing range.
## kind: "vessel"/"artery" (L-path from..to), "organ" (id at top-left cell), "wall" (membranes
## from..to), "valve" (single cell).
const TUT_PLAN := {
	"trunk": {"kind": "vessel", "from": Vector2i(12, 14), "to": Vector2i(17, 14)},
	"lung1": {"kind": "organ", "id": "lung", "at": Vector2i(13, 12)},
	"west": {"kind": "vessel", "from": Vector2i(8, 14), "to": Vector2i(8, 8)},
	"gut1": {"kind": "organ", "id": "gut", "at": Vector2i(6, 7)},
	"liver": {"kind": "organ", "id": "liver", "at": Vector2i(6, 10)},
	"trunk2": {"kind": "vessel", "from": Vector2i(18, 14), "to": Vector2i(29, 14)},
	"mast": {"kind": "organ", "id": "mast_cell", "at": Vector2i(28, 15)},
	"wall": {"kind": "wall", "from": Vector2i(30, 12), "to": Vector2i(30, 17)},
	"gland": {"kind": "organ", "id": "antibody_gland", "at": Vector2i(28, 12)},
	"stem": {"kind": "organ", "id": "stem_cell", "at": Vector2i(26, 15)},
	"lung2": {"kind": "organ", "id": "lung", "at": Vector2i(15, 15)},
	"nerve": {"kind": "organ", "id": "nerve_node", "at": Vector2i(26, 13)},
	"artery": {"kind": "artery", "from": Vector2i(12, 14), "to": Vector2i(21, 14)},
	"south": {"kind": "vessel", "from": Vector2i(21, 15), "to": Vector2i(21, 21)},
	"gut2": {"kind": "organ", "id": "gut", "at": Vector2i(20, 22)},
	"valve": {"kind": "valve", "at": Vector2i(21, 20)},
	"lymph": {"kind": "organ", "id": "lymph_node", "at": Vector2i(22, 19)},
}

## Cells a plan entry covers (vessel path, wall line, or organ footprint).
static func plan_cells(e: Dictionary) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	match str(e["kind"]):
		"organ":
			var sz = Defs.organ(str(e["id"])).get("size", [1, 1])
			for y in int(sz[1]):
				for x in int(sz[0]):
					out.append(Vector2i(e["at"]) + Vector2i(x, y))
		"valve":
			out.append(Vector2i(e["at"]))
		_:
			var a: Vector2i = e["from"]
			var b: Vector2i = e["to"]
			var c := a
			out.append(c)
			while c.x != b.x:
				c.x += signi(b.x - c.x)
				out.append(c)
			while c.y != b.y:
				c.y += signi(b.y - c.y)
				out.append(c)
	return out

## True when the plan entry is built in the world (any vessel type counts for "vessel").
static func plan_done(sim, e: Dictionary) -> bool:
	var g: Grid = sim.grid
	match str(e["kind"]):
		"organ":
			var o = sim.organ_at(Vector2i(e["at"]))
			return o != null and o.def_id == str(e["id"]) and o.cell == Vector2i(e["at"])
		"wall":
			for c in plan_cells(e):
				var o = sim.organ_at(c)
				if o == null or not o.has_role("wall"):
					return false
			return true
		"valve":
			return g.get_vessel(Vector2i(e["at"])) == Grid.V_VALVE
		"artery":
			for c in plan_cells(e):
				if g.get_vessel(c) != Grid.V_ARTERY:
					return false
			return true
		_:
			for c in plan_cells(e):
				if g.get_vessel(c) == Grid.V_NONE:
					return false
			return true

## Builds one plan entry through the normal build API (used by the QA bot and "show me" help).
static func plan_build(sim, e: Dictionary) -> bool:
	var ok := true
	match str(e["kind"]):
		"organ":
			ok = sim.place_organ(str(e["id"]), Vector2i(e["at"])) != null
		"wall":
			for c in plan_cells(e):
				if sim.organ_at(c) == null:
					ok = sim.place_organ("membrane", c) != null and ok
		"valve":
			ok = sim.place_vessel(Vector2i(e["at"]), "valve")
		_:
			var kind := "artery" if str(e["kind"]) == "artery" else "vessel"
			for c in plan_cells(e):
				if kind == "artery" or sim.grid.get_vessel(c) == Grid.V_NONE:
					sim.place_vessel(c, kind)
	return ok and plan_done(sim, e)

static func tutorial_heart_cell() -> Vector2i:
	return TUT_HEART

static func generate_tutorial() -> Grid:
	var g := Grid.new(TUT_W, TUT_H)
	var noise := FastNoiseLite.new()
	noise.seed = 77
	noise.frequency = 0.09
	var center := Vector2(TUT_W, TUT_H) * 0.5
	for y in TUT_H:
		for x in TUT_W:
			var p := Vector2(x + 0.5, y + 0.5)
			var e := pow((p.x - center.x) / (TUT_W * 0.45), 2) + pow((p.y - center.y) / (TUT_H * 0.43), 2)
			var v := 1.0 - e + noise.get_noise_2d(x, y) * 0.22
			var border := x < 2 or y < 2 or x >= TUT_W - 2 or y >= TUT_H - 2
			g.tissue[y * TUT_W + x] = Grid.T_TISSUE if (v >= 0.0 and not border) else Grid.T_VOID
	# cartilage ridge with a narrow gap (rows 12..17) = natural chokepoint
	for y in TUT_H:
		for x in [31, 32]:
			if (y < 12 or y > 17) and g.get_tissue(Vector2i(x, y)) == Grid.T_TISSUE:
				g.tissue[y * TUT_W + x] = Grid.T_WALL
	for c in [Vector2i(33, 9), Vector2i(33, 20), Vector2i(30, 10), Vector2i(30, 19)]:
		if g.get_tissue(c) == Grid.T_TISSUE:
			g.tissue[g.idx(c)] = Grid.T_WALL
	# nutrient beds
	_tut_bed(g, Vector2(7.0, 8.0), 2.4, 520.0)
	_tut_bed(g, Vector2(21.0, 23.0), 2.2, 480.0)
	_tut_bed(g, Vector2(39.0, 8.0), 1.8, 420.0)
	# a few air pockets for scenery
	for c in [Vector2i(18, 4), Vector2i(19, 4), Vector2i(14, 25), Vector2i(26, 3), Vector2i(38, 24), Vector2i(39, 24)]:
		if g.get_tissue(c) == Grid.T_TISSUE:
			g.tissue[g.idx(c)] = Grid.T_VOID
	# heart clearing
	for y in range(TUT_HEART.y - 3, TUT_HEART.y + 6):
		for x in range(TUT_HEART.x - 3, TUT_HEART.x + 6):
			var c := Vector2i(x, y)
			if g.in_bounds(c) and g.get_tissue(c) != Grid.T_NUTRIENT:
				g.tissue[g.idx(c)] = Grid.T_TISSUE
	# the wound: rightmost solid cell of row 15
	var bx := TUT_W - 1
	while bx > 0 and not g.is_solid_ground(Vector2i(bx, 15)):
		bx -= 1
	var breach := Vector2i(bx, 15)
	g.breaches.append(breach)
	for y in range(breach.y - 2, breach.y + 3):
		for x in range(breach.x - 2, breach.x + 3):
			var c := Vector2i(x, y)
			if g.in_bounds(c) and g.is_solid_ground(c) and Vector2(c).distance_to(Vector2(breach)) <= 1.6:
				g.tissue[g.idx(c)] = Grid.T_NECROTIC
				g.infection[g.idx(c)] = 1.0
	return g

static func _tut_bed(g: Grid, ctr: Vector2, rad: float, amount: float) -> void:
	for y in range(int(ctr.y - rad) - 1, int(ctr.y + rad) + 2):
		for x in range(int(ctr.x - rad) - 1, int(ctr.x + rad) + 2):
			var c := Vector2i(x, y)
			if g.get_tissue(c) == Grid.T_TISSUE and (Vector2(c) + Vector2(0.5, 0.5)).distance_to(ctr) <= rad:
				g.tissue[g.idx(c)] = Grid.T_NUTRIENT
				g.nutrient[g.idx(c)] = amount
