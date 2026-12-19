class_name OrganLayer
extends Node2D
## Draws every organ. Uses res://assets/sprites/organs/<def_id>.png when present
## (top-down render, transparent background, square), otherwise a procedural soft blob.

var sim: Sim
var _tex := {}
var _font: Font
var _shadow_tex: GradientTexture2D
var _wall_out: StyleBoxFlat
var _wall_in: StyleBoxFlat
var _static: Node2D
var _wall_hurt := 0
var _born := {}   # organ id -> time it appeared (for the grow-in animation)
var _last_hp := {}  # organ id -> hp seen last frame (hit flash detection)
## organ id -> time of the last hit (Time.get_ticks_msec() / 1000.0). Public for the HUD
## (off-screen hit indicators); entries are erased when the organ is removed.
var _hit_t := {}
var _dying: Array = []  # removed organs still playing their exit: {def_id, rect, rot, t0, destroyed, wall, level, tint}
var _was_conn := {}     # organ id -> connected last frame (flow organs)
var _conn_t := {}       # organ id -> [time the connection changed, connected now]
var _conn_sfx_ms := -100000    # real ms of the last organ_connected sound
var _disc_sfx_ms := -100000    # real ms of the last organ_disconnected sound
var _rupture_ms := -100000     # real ms of the last vessel rupture (its own sound covers the cut)
var _act := {}          # organ id -> 0..1 smoothed "working" look (idle desaturation fades)
var _upg := {}          # organ id -> [time of the upgrade, previous level]
var _hp_lag := {}       # organ id -> lagging hp fraction (white "just lost" chunk of the bar)
var _clock := 0.0       # idle-animation clock: runs 1.4x faster while Fever is active
var _fever := false
var _now := 0.0
var _dt := 0.016
var _reduced := false
## BuildTool sets this while it removes things itself and shows one total refund instead.
var refund_hold := false
static var _sil := {}   # key -> white silhouette texture (hit / upgrade flashes, enemy hit flash)
const SIL_MAX := 192    # longest side of a silhouette texture
## Upgrade look: a thin warm-gold rim that hugs the sprite's own outline (baked once per organ
## type, drawn behind the sprite so it never covers it), gold pips at the bottom edge (one per
## level from II up) and, at level III, a slow soft gold aura.
static var _rims := {}  # def_id -> [rim texture, padding as a fraction of the sprite size] or []
var _rim_tasks := {}    # def_id -> [WorkerThreadPool task id, job dict] while a rim is baking
const RIM_RES := 160    # longest side of the baked rim texture (without its padding)
const RIM_GOLD_W := 1.7 # world px of the bright gold band
const RIM_EDGE_W := 0.9 # world px of the deeper amber edge outside it
const RIM_GOLD := Color(1.0, 0.85, 0.46)
const RIM_EDGE := Color(0.86, 0.55, 0.24)
const FLUSH_MINT := Color(0.56, 1.0, 0.82)
var _aura_tex: GradientTexture2D
var _cap_box: StyleBoxFlat   # HP-bar capsules: one primitive per capsule, no doubled alpha
var _wall_gold: StyleBoxFlat # gold band along the outline of upgraded membranes (static layer)
var _zoom := 1.0             # camera zoom this frame (keeps pips readable from 0.6 to 3)
## Organic outlets: where a vessel meets an organ, a short sleeve of the organ's own tissue
## grows out of the sprite and tapers into the vessel. organ id -> Array of sleeve dicts.
var _sprouts := {}
var _sprouts_dirty := true
var _img := {}      # def_id -> Image of the sprite (for edge depth + colour sampling)
var _aim := {}      # organ id -> current (smoothed) facing angle of a ranged organ
var _fx_parts: Array = []  # [world pos, radius, colour] overlay particles collected per frame

const VESSEL_WALL := Color(0.92, 0.46, 0.56)
const ARTERY_WALL := Color(0.78, 0.28, 0.44)

const WALL_BASE := Color(1.0, 0.86, 0.80)
const WALL_EDGE := Color(0.86, 0.62, 0.60)
const WALL_LIGHT := Color(1.0, 0.95, 0.91)

func setup(s: Sim) -> void:
	sim = s
	_font = ThemeDB.fallback_font
	# soft radial shadow used under every organ so it sits "in" the tissue
	var gr := Gradient.new()
	gr.set_color(0, Color(0.20, 0.06, 0.20, 0.42))
	gr.set_color(1, Color(0.20, 0.06, 0.20, 0.0))
	gr.add_point(0.55, Color(0.20, 0.06, 0.20, 0.22))
	_shadow_tex = GradientTexture2D.new()
	_shadow_tex.gradient = gr
	_shadow_tex.fill = GradientTexture2D.FILL_RADIAL
	_shadow_tex.fill_from = Vector2(0.5, 0.5)
	_shadow_tex.fill_to = Vector2(1.0, 0.5)
	_shadow_tex.width = 64
	_shadow_tex.height = 64
	# level III aura: transparent in the middle (hidden by the sprite anyway), a warm glow
	# around the organ's edge that fades out
	var ag := Gradient.new()
	ag.set_color(0, Color(RIM_GOLD, 0.0))
	ag.set_color(1, Color(RIM_GOLD, 0.0))
	ag.add_point(0.40, Color(RIM_GOLD, 0.0))
	ag.add_point(0.60, Color(RIM_GOLD, 0.55))
	ag.add_point(0.80, Color(RIM_GOLD, 0.2))
	_aura_tex = GradientTexture2D.new()
	_aura_tex.gradient = ag
	_aura_tex.fill = GradientTexture2D.FILL_RADIAL
	_aura_tex.fill_from = Vector2(0.5, 0.5)
	_aura_tex.fill_to = Vector2(1.0, 0.5)
	_aura_tex.width = 128
	_aura_tex.height = 128
	_cap_box = StyleBoxFlat.new()
	_cap_box.anti_aliasing = true
	_cap_box.anti_aliasing_size = 0.6
	_cap_box.corner_detail = 6
	sim.organ_added.connect(_on_organ_added)
	# shadows + membrane walls change only when organs change: draw them on their own canvas item
	_static = Node2D.new()
	_static.show_behind_parent = true
	add_child(_static)
	_static.draw.connect(_draw_static)
	sim.organ_added.connect(func(_o): _static.queue_redraw())
	sim.organ_removed.connect(func(_o, _d): _static.queue_redraw())
	sim.ticked.connect(_check_wall_damage)
	sim.vessels_changed.connect(func(): _sprouts_dirty = true)
	sim.organ_added.connect(func(_o): _sprouts_dirty = true)
	sim.organ_removed.connect(func(_o, _d): _sprouts_dirty = true)
	sim.organ_removed.connect(_on_organ_removed)
	sim.organ_upgraded.connect(_on_upgraded)
	sim.vessel_ruptured.connect(_on_vessel_ruptured)
	_wall_out = _rounded(WALL_EDGE, 10)
	_wall_gold = _rounded(RIM_GOLD, 9)
	_wall_in = _rounded(WALL_BASE, 8)
	# an upgraded membrane changes its cushion (gold band, gold nucleus): redraw the static layer
	sim.organ_upgraded.connect(func(o):
		if o != null and o.has_role("wall") and is_instance_valid(_static):
			_static.queue_redraw())
	# organs that already exist (the heart, a loaded save): their flash silhouettes up front
	for o in sim.organs:
		if not o.has_role("wall"):
			silhouette("organ:" + o.def_id, texture_for(o.def_id))

func _on_organ_added(o) -> void:
	# build the hit-flash silhouette now (once per type), not in the middle of a fight
	if not o.has_role("wall"):
		silhouette("organ:" + o.def_id, texture_for(o.def_id))
	if sim.time < 0.5 and o.is_heart():
		return
	_born[o.id] = Time.get_ticks_msec() / 1000.0
	var fx = _fx()
	if fx != null:
		fx.burst(o.center(), Defs.color(o.def, "color", Color(1, 0.8, 0.85)), 8 + o.size.x * 3)
		fx.ring(o.center(), Color(1, 1, 1, 0.6), o.size.x * Grid.CELL * 0.7, 0.4)

## The world's FxLayer, or null (e.g. while the scene is being torn down).
func _fx():
	if not is_inside_tree():
		return null
	var w = get_parent()
	if w != null and "fx" in w and w.fx != null and is_instance_valid(w.fx):
		return w.fx
	return null

## An organ leaves: keep drawing it for a moment (burst-and-deflate when destroyed, a quick
## shrink when the player removed it), forget its per-organ state, show the refund.
func _on_organ_removed(o, destroyed: bool) -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var tint := Color.WHITE
	if o.def.has("tint"):
		tint = Color.from_string(str(o.def["tint"]), Color.WHITE)
	_dying.append({
		"def_id": o.def_id,
		"rect": o.rect(),
		"rot": float(_aim.get(o.id, 0.0)) if (o.has_role("turret_ranged") or o.has_role("turret_sniper")) else 0.0,
		"t0": now,
		"destroyed": destroyed,
		"wall": o.has_role("wall"),
		"level": o.level,
		"tint": tint,
	})
	for d in [_last_hp, _hit_t, _aim, _born, _was_conn, _conn_t, _act, _upg, _hp_lag]:
		d.erase(o.id)
	if not destroyed and sim != null:
		var amt: float = sim.last_refund
		sim.last_refund = 0.0
		var fx = _fx()
		if not refund_hold and fx != null and amt >= 1.0:
			fx.float_text(o.center(), "+%d" % int(round(amt)), UITheme.BIOMASS, "bio")

## Every upgrade path (HUD button, hotkeys, scripts) gets the same level-up moment.
func _on_upgraded(o) -> void:
	_upg[o.id] = [Time.get_ticks_msec() / 1000.0, maxi(1, o.level - 1)]
	var fx = _fx()
	if fx == null:
		return
	var c: Vector2 = o.center()
	fx.ring(c, Color(1.0, 0.86, 0.5, 0.8), o.size.x * Grid.CELL * 0.9, 0.5, 3.0)
	fx.burst(c, Color(1.0, 0.86, 0.5), 12, 0.8, Vector2(0, -70))
	fx.float_text(c + Vector2(0, -18), Loc.t("HUD_LEVEL_N", [_roman(o.level)]), Color(1.0, 0.9, 0.6))

func _on_vessel_ruptured(_c: Vector2i) -> void:
	_rupture_ms = Time.get_ticks_msec()

## The mint / grey ring's sound: organ_connected at most every 250 ms, organ_disconnected at
## most every 1 s and never within 300 ms of a rupture (the tear already tells that story).
func _conn_sfx(connected: bool) -> void:
	if sim == null or sim.ended:
		return
	var ms: int = Time.get_ticks_msec()
	if connected:
		if ms - _conn_sfx_ms >= 250:
			_conn_sfx_ms = ms
			Audio.play_sfx("organ_connected")
	elif ms - _disc_sfx_ms >= 1000 and ms - _rupture_ms >= 300:
		_disc_sfx_ms = ms
		Audio.play_sfx("organ_disconnected")

static func _roman(n: int) -> String:
	return ["", "I", "II", "III", "IV", "V"][clampi(n, 0, 5)]

## White silhouette of a sprite, built once per key (never inside _draw for a new key twice).
## Shared by organ hit / upgrade flashes and the enemy hit flash.
static func silhouette(key: String, src: Texture2D) -> Texture2D:
	if src == null:
		return null
	if _sil.has(key):
		return _sil[key] as Texture2D
	var orig: Image = src.get_image()
	if orig == null:
		_sil[key] = null
		return null
	var img: Image = orig.duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	# a flash lasts a fraction of a second: a smaller copy is plenty and far cheaper to build
	var longest: int = maxi(img.get_width(), img.get_height())
	if longest > SIL_MAX:
		var f: float = float(SIL_MAX) / float(longest)
		img.resize(maxi(1, roundi(img.get_width() * f)), maxi(1, roundi(img.get_height() * f)), Image.INTERPOLATE_BILINEAR)
	# every colour to pure white, alpha kept (native, no per-pixel GDScript loop: no hitch on the
	# first hit of a new organ / enemy type): brightness 0 gives black, contrast -10 pushes it
	# far past white and the 8-bit write clamps it to 1.0
	img.adjust_bcs(0.0, -10.0, 1.0)
	var tex := ImageTexture.create_from_image(img)
	_sil[key] = tex
	return tex

## 0 -> 1 with a soft overshoot (easeOutBack).
static func _grow(t: float) -> float:
	if t >= 1.0:
		return 1.0
	var c1 := 1.70158
	var c3 := c1 + 1.0
	var x := t - 1.0
	return 1.0 + c3 * x * x * x + c1 * x * x

func _rounded(c: Color, r: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(r)
	sb.anti_aliasing = true
	sb.corner_detail = 6
	return sb

func texture_for(def_id: String) -> Texture2D:
	if _tex.has(def_id):
		return _tex[def_id]
	var spr := str(Defs.organ(def_id).get("sprite", def_id))
	var path := "res://assets/sprites/organs/%s.png" % spr
	var t: Texture2D = load(path) if ResourceLoader.exists(path) else null
	_tex[def_id] = t
	return t

func _process(d: float) -> void:
	_fever = sim != null and sim.ability_active("fever")
	_clock += d * (1.4 if _fever else 1.0)
	queue_redraw()

func _draw() -> void:
	if not Sim.PROFILE:
		_prof_draw()
		return
	var __t := Time.get_ticks_usec()
	_prof_draw()
	Sim.prof["  frame:organ_layer.gd._draw"] = int(Sim.prof.get("  frame:organ_layer.gd._draw", 0)) + Time.get_ticks_usec() - __t

func _prof_draw() -> void:
	if sim == null:
		return
	if _sprouts_dirty:
		_rebuild_sprouts()
	var now := Time.get_ticks_msec() / 1000.0
	_now = now
	_dt = clampf(get_process_delta_time(), 0.0, 0.1)
	_reduced = bool(Game.settings.get("reduced_motion", false))
	_zoom = clampf(get_canvas_transform().get_scale().x, 0.05, 20.0)
	var motion := 0.3 if _reduced else 1.0
	var clk := _clock
	var beat_x := fmod(sim.beat_clock, 1.0)
	# (shadows and walls are drawn by _draw_static on the child canvas item)
	# organ sprites
	for o in sim.organs:
		# hit detection for every organ (membranes included): a drop in hp since the last frame
		var prev: float = _last_hp.get(o.id, o.hp)
		if o.hp < prev - 0.5:
			_hit_t[o.id] = now
		_last_hp[o.id] = o.hp
		var since: float = now - float(_hit_t.get(o.id, -10.0))
		var hk: float = 1.0 - since / 0.18 if since < 0.18 else 0.0
		if o.has_role("wall"):
			if hk > 0.0:
				# a quick soft "dent" of the membrane cushion
				var dent: Rect2 = o.rect().grow(-3.0)
				if not _reduced and hk > 0.5:
					dent.position.y += 1.0
				_round_rect(dent, 7.0, Color(1.0, 0.9, 0.93, 0.55 * hk))
			if _upg.has(o.id):
				var wk: float = (now - float(_upg[o.id][0])) / 0.55
				if wk >= 1.0:
					_upg.erase(o.id)
				else:
					_draw_wall_levelup(o, wk)
			_draw_indicators(o, o.rect(), now)
			continue
		var r: Rect2 = o.rect()
		var ctr: Vector2 = r.get_center()
		var phase := float(o.id) * 1.37
		var anim: Array = _animate(o, ctr, clk, beat_x, motion, phase)
		var scl: Vector2 = anim[0]
		var rot: float = anim[1]
		ctr += anim[2]
		var breathe := 1.0 + 0.04 * float(o.level - 1)   # upgraded organs grow a little
		# level up: ease from the old size to the new one with a springy bounce and a gold flash
		var upk := 0.0
		var up_k := 1.0
		if _upg.has(o.id):
			var u: Array = _upg[o.id]
			up_k = (now - float(u[0])) / 0.55
			if up_k >= 1.0:
				_upg.erase(o.id)
				up_k = 1.0
			else:
				if not _reduced:   # reduced motion: the new size snaps in, only the gold flash fades
					var from_b: float = 1.0 + 0.04 * float(int(u[1]) - 1)
					var e: float = 1.0 - (1.0 - up_k) * (1.0 - up_k)
					breathe = lerpf(from_b, breathe, e)
					breathe *= 1.0 + 0.2 * sin(PI * up_k) * (1.0 - up_k)
				upk = 1.0 - up_k
		var role := str(o.def.get("role", ""))
		if _fever and role.begins_with("turret"):
			# Fever: defenders run hot, a warm rim glows behind them
			draw_circle(ctr, r.size.x * 0.56, Color(1.0, 0.55, 0.3, 0.07 + 0.05 * sin(now * 5.0)))
		# connection changes: a mint ring and a first breath when blood arrives, grey when it is cut
		if o.num("flow") > 0.0 and not o.is_heart():
			var was = _was_conn.get(o.id, null)
			if was != null and bool(was) != o.connected and o.enabled:
				_conn_t[o.id] = [now, o.connected]
				_conn_sfx(o.connected)
				var fx = _fx()
				if fx != null:
					if o.connected:
						fx.ring(o.center(), Color(0.66, 1.0, 0.86, 0.8), o.size.x * Grid.CELL * 0.8, 0.5, 3.0)
					else:
						fx.ring(o.center(), Color(0.72, 0.68, 0.8, 0.6), o.size.x * Grid.CELL * 0.7, 0.45)
			_was_conn[o.id] = o.connected
		if _conn_t.has(o.id):
			var ct: Array = _conn_t[o.id]
			var ck: float = (now - float(ct[0])) / 0.35
			if ck >= 1.0:
				_conn_t.erase(o.id)
			elif bool(ct[1]) and not _reduced:
				breathe *= 1.0 + 0.1 * sin(PI * ck)
		var active: bool = o.is_heart() or o.efficiency > 0.05 or o.num("flow") <= 0.0
		# idle organs fade and desaturate instead of turning muddy-dark (eased both ways)
		var ak: float = move_toward(float(_act.get(o.id, 1.0 if active else 0.0)), 1.0 if active else 0.0, _dt / 0.4)
		_act[o.id] = ak
		var mod := Color(0.92, 0.9, 0.98, 0.62).lerp(Color.WHITE, ak)
		if not o.enabled:
			mod = Color(0.85, 0.85, 0.9, 0.45)
		# wounded organs take on a light coral blush (never a blood red)
		var ratio: float = o.hp / maxf(o.max_hp, 1.0)
		if ratio < 0.6:
			mod = mod.lerp(Color(1.0, 0.72, 0.74, mod.a), (0.6 - ratio) / 0.6 * 0.3)
		# a fresh hit: a short squash and shiver (the pink-white flash is drawn over the sprite)
		if hk > 0.0 and not _reduced:
			scl *= Vector2(1.0 + 0.07 * hk, 1.0 - 0.06 * hk)
			ctr += Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * 2.0 * hk * motion
		if _born.has(o.id):
			var age: float = now - float(_born[o.id])
			if age >= 0.45:
				_born.erase(o.id)
			else:
				breathe *= maxf(0.05, _grow(age / 0.45))
		draw_set_transform(ctr, rot, scl * breathe)
		var tex := texture_for(o.def_id)
		var sz: Vector2 = r.size
		if o.level >= 2:
			_draw_level_back(o, sz, mod.a, up_k, phase, now)
		if tex != null:
			var pad := sz * 0.12
			if o.def.has("tint"):
				mod *= Color.from_string(str(o.def["tint"]), Color.WHITE)
			var srect := Rect2(-sz * 0.5 - pad, sz + pad * 2.0)
			draw_texture_rect(tex, srect, false, mod)
			if hk > 0.0 or upk > 0.0:
				var sil := silhouette("organ:" + o.def_id, tex)
				if sil != null:
					if upk > 0.0:
						draw_texture_rect(sil, srect, false, Color(1.0, 0.88, 0.5, 0.8 * upk))
					if hk > 0.0:
						draw_texture_rect(sil, srect, false, Color(1.0, 0.86, 0.9, 0.75 * hk))
		else:
			_draw_blob(o, sz, mod, now)
		draw_set_transform(Vector2.ZERO)
		_draw_sprouts(o, mod)
		draw_set_transform(ctr, 0.0, scl * breathe)
		var flush_t: float = float(o.data.get("flush_t", 0.0)) if o.data is Dictionary else 0.0
		if o.infection > 0.02:
			var ic := Color(0.55, 0.3, 0.8, 0.25 + 0.45 * o.infection)
			for k in 6:
				var a := clk * 0.7 + k * TAU / 6.0 + phase
				draw_circle(Vector2(cos(a), sin(a)) * sz.x * 0.28, 2.5 + 3.0 * o.infection, ic)
			if o.infection > 0.4 and flush_t <= 0.0:
				# heavily infected: a pulsing violet rim, readable at a glance
				draw_arc(Vector2.ZERO, sz.x * 0.5, 0.0, TAU, 32, Color(0.6, 0.35, 0.85, 0.25 + 0.2 * sin(now * 3.0)), 2.5, true)
		if flush_t > 0.0:
			_draw_flush_rim(sz, flush_t, now)
		draw_set_transform(Vector2.ZERO)
		if o.has_role("repair") and bool(o.data.get("healing", false)):
			# soft green mending halo
			var hr: float = o.num("repair_radius", 4.0) * Grid.CELL
			var k := fmod(clk * 0.6 + float(o.id) * 0.3, 1.0)
			draw_arc(ctr, hr * (0.35 + 0.65 * k), 0, TAU, 48, Color(0.6, 1.0, 0.7, 0.35 * (1.0 - k)), 3.0, true)
		if o.is_heart() and _fever and not _reduced:
			# heat shimmering off the heart while Fever runs
			var hsz: float = r.size.x
			for k in 3:
				var cyc: float = clk * 0.5 + float(k) / 3.0
				var t: float = fmod(cyc, 1.0)
				var x: float = sin(float(k) * 2.1 + floor(cyc) * 1.7) * hsz * 0.3
				_fx_parts.append([ctr + Vector2(x + sin(t * 5.0 + k) * 3.0, -hsz * 0.2 - t * hsz * 0.9),
						2.2 + 1.5 * t, Color(1.0, 0.72, 0.45, 0.55 * sin(t * PI))])
		_draw_indicators(o, r, now, up_k)
	for part in _fx_parts:
		draw_circle(part[0], part[1], part[2])
	_fx_parts.clear()
	_draw_dying(now)
	_draw_synergy_links(clk)

## Redraw the static layer when the number of badly hurt membranes changes (their tint).
func _check_wall_damage() -> void:
	var n := 0
	for o in sim.organs:
		if o.has_role("wall") and o.hp < o.max_hp * 0.5:
			n += 1
	if n != _wall_hurt:
		_wall_hurt = n
		_static.queue_redraw()

func _draw_static() -> void:
	if sim == null:
		return
	# contact shadows (slightly offset down-right, light comes from the top-left)
	for o in sim.organs:
		if o.has_role("wall"):
			continue
		var rs: Rect2 = o.rect()
		var ext: Vector2 = rs.size * 1.15
		_static.draw_texture_rect(_shadow_tex, Rect2(rs.get_center() - ext * 0.5 + Vector2(3, 6), ext), false)
	_draw_walls(_static)

## Membranes: rounded cushions; neighbouring membranes are bridged so they read as one wall.
func _draw_walls(ci_node: CanvasItem) -> void:
	var walls := {}
	for o in sim.organs:
		if o.has_role("wall"):
			walls[o.cell] = o
	if walls.is_empty():
		return
	var ci := ci_node.get_canvas_item()
	var cs := float(Grid.CELL)
	# layer 0: the rose edge, 1: a gold band (upgraded membranes only; the base covers all of it
	# but a thin line along the wall's outer outline), 2: the cushion base
	for layer in 3:
		var inset: float = [1.0, 1.9, 3.5][layer]
		var sb: StyleBoxFlat = [_wall_out, _wall_gold, _wall_in][layer]
		var base_col: Color = [WALL_EDGE, RIM_GOLD, WALL_BASE][layer]
		for c in walls:
			var o = walls[c]
			if layer == 1 and int(o.level) < 2:
				continue
			var p := Vector2(c) * cs
			var col := Color.WHITE
			if o.hp < o.max_hp * 0.5:
				col = Color(1.0, 0.82, 0.82)
			sb.bg_color = base_col * col
			sb.draw(ci, Rect2(p + Vector2(inset, inset), Vector2(cs, cs) - Vector2(inset, inset) * 2.0))
			var fill: Color = base_col * col
			var right = walls.get(c + Vector2i(1, 0), null)
			var down = walls.get(c + Vector2i(0, 1), null)
			if right != null and (layer != 1 or int(right.level) >= 2):
				ci_node.draw_rect(Rect2(p + Vector2(cs * 0.5, inset), Vector2(cs, cs - inset * 2.0)), fill)
			if down != null and (layer != 1 or int(down.level) >= 2):
				ci_node.draw_rect(Rect2(p + Vector2(inset, cs * 0.5), Vector2(cs - inset * 2.0, cs)), fill)
			if layer == 2 and right != null and down != null and walls.has(c + Vector2i(1, 1)):
				ci_node.draw_rect(Rect2(p + Vector2(cs * 0.5, cs * 0.5), Vector2(cs, cs)), fill)
	# faint seams between cells so single membranes can still be told apart
	var seam := Color(WALL_EDGE, 0.28)
	for c in walls:
		var p := Vector2(c) * cs
		if walls.has(c + Vector2i(1, 0)):
			ci_node.draw_line(p + Vector2(cs, 7), p + Vector2(cs, cs - 7), seam, 1.5, true)
		if walls.has(c + Vector2i(0, 1)):
			ci_node.draw_line(p + Vector2(7, cs), p + Vector2(cs - 7, cs), seam, 1.5, true)
	# soft highlights and a cell nucleus dimple so the wall still reads as living cells; an
	# upgraded membrane's nucleus is a gold bead (level III: with a warm halo)
	for c in walls:
		var ctr := Vector2(c) * cs + Vector2(cs, cs) * 0.5
		ci_node.draw_circle(ctr + Vector2(-5, -6), 5.0, Color(WALL_LIGHT, 0.75))
		var lv: int = int(walls[c].level)
		if lv < 2:
			ci_node.draw_circle(ctr + Vector2(2, 2), 3.2, Color(WALL_EDGE, 0.35))
			continue
		_wall_bead(ci_node, ctr + Vector2(2, 2), lv, 1.0)

## The gold nucleus of an upgraded membrane, at scale `s` (the level-up pop draws it growing).
func _wall_bead(ci_node: CanvasItem, p: Vector2, lv: int, s: float, a: float = 1.0) -> void:
	if lv >= 3:
		ci_node.draw_circle(p, 7.5 * s, Color(RIM_GOLD, 0.18 * a), true, -1.0, true)
		ci_node.draw_circle(p, 5.6 * s, Color(RIM_GOLD, 0.3 * a), true, -1.0, true)
	ci_node.draw_circle(p, 3.6 * s, Color(RIM_EDGE, 0.95 * a), true, -1.0, true)
	ci_node.draw_circle(p, 2.7 * s, Color(RIM_GOLD, a), true, -1.0, true)
	ci_node.draw_circle(p + Vector2(-0.9, -1.0) * s, 1.1 * s, Color(1.0, 0.98, 0.88, 0.9 * a), true, -1.0, true)

func _draw_blob(o, sz: Vector2, mod: Color, now: float) -> void:
	var c: Color = Defs.color(o.def, "color", Color(0.9, 0.7, 0.8)) * mod
	var rad := minf(sz.x, sz.y) * 0.46
	var dark := c.darkened(0.25)
	var light := c.lightened(0.35)
	draw_circle(Vector2(2, 3), rad, Color(0, 0, 0, 0.18))
	if o.has_role("wall"):
		var rr := Rect2(-sz * 0.5 + Vector2(1, 1), sz - Vector2(2, 2))
		draw_rect(rr, dark)
		draw_rect(rr.grow(-3), c)
		draw_circle(Vector2(-4, -4), 4, light)
		return
	var lobes := 5
	match str(o.def.get("role", "")):
		"heart":
			lobes = 3
		"lung":
			lobes = 6
		"harvester":
			lobes = 7
		"turret_aoe":
			lobes = 8
		"turret_ranged":
			lobes = 4
	draw_circle(Vector2.ZERO, rad, dark)
	for k in lobes:
		var a := TAU * k / lobes + float(o.id)
		draw_circle(Vector2(cos(a), sin(a)) * rad * 0.42, rad * 0.5, c)
	draw_circle(Vector2.ZERO, rad * 0.55, c.lightened(0.1))
	draw_circle(Vector2(-rad * 0.22, -rad * 0.25), rad * 0.22, light)
	if o.has_role("turret_ranged") or o.has_role("turret_aoe"):
		draw_circle(Vector2.ZERO, rad * 0.2, Color(1, 1, 1, 0.8))

func _draw_indicators(o, r: Rect2, now: float, up_k: float = 1.0) -> void:
	# membranes show their level in the cushion itself (_draw_walls): pips on every cell of a long
	# wall would turn it into polka dots
	if o.level > 1 and not o.has_role("wall"):
		_draw_pips(o, r, up_k)
	_draw_hp_bar(o, r, now)
	if not o.enabled:
		_badge(r, Color(0.55, 0.55, 0.6), "II")
	elif o.num("flow") > 0.0 and not o.connected and not o.is_heart():
		var blink := 0.6 + 0.4 * sin(now * 5.0)
		var bs := 1.0
		if _conn_t.has(o.id) and not _reduced:
			var bk: float = clampf((now - float(_conn_t[o.id][0])) / 0.25, 0.0, 1.0)
			bs = lerpf(1.6, 1.0, 1.0 - (1.0 - bk) * (1.0 - bk))
		_badge(r, Color(1.0, 0.45, 0.45, blink), "!", bs)
	elif o.status.size() > 0 and o.efficiency < 0.6 and not o.is_heart():
		_badge(r, Color(1.0, 0.75, 0.35, 0.9), "~")

const HP_MINT := Color(0.45, 0.9, 0.6)
const HP_CORAL := Color(1.0, 0.45, 0.5)

## Organ health: a small capsule just above the sprite, shown only while wounded (< 95%) or for
## 3 s after a hit. A white chunk shows what the last bites took and drains after a short hold.
## The heart has none here: the HUD heart monitor shows it.
func _draw_hp_bar(o, r: Rect2, now: float) -> void:
	if o.is_heart():
		return
	var frac: float = clampf(o.hp / maxf(o.max_hp, 1.0), 0.0, 1.0)
	var since: float = now - float(_hit_t.get(o.id, -100.0))
	var lag: float = float(_hp_lag.get(o.id, frac))
	if lag < frac:
		lag = frac
	elif since > 0.25:
		lag = move_toward(lag, frac, _dt * 0.8)
	_hp_lag[o.id] = lag
	var show: float = 1.0 if frac < 0.95 else 1.0 - clampf((since - 3.0) / 0.5, 0.0, 1.0)
	if lag > frac + 0.002:
		show = 1.0
	if show <= 0.0:
		return
	var w: float = clampf(r.size.x * 0.8, 20.0, 60.0)
	var h := 4.0
	var p := Vector2(r.get_center().x - w * 0.5, r.position.y - 7.0)
	_capsule(Rect2(p - Vector2(1, 1), Vector2(w + 2.0, h + 2.0)), Color(0.1, 0.05, 0.15, 0.75 * show))
	_capsule(Rect2(p, Vector2(w, h)), Color(0.26, 0.18, 0.36, 0.6 * show))
	if lag > frac + 0.002:
		_capsule(Rect2(p, Vector2(w * lag, h)), Color(1, 1, 1, 0.75 * show))
	var hc: Color
	if frac >= 0.5:
		hc = UITheme.AMBER.lerp(HP_MINT, (frac - 0.5) / 0.5)
	else:
		hc = HP_CORAL.lerp(UITheme.AMBER, frac / 0.5)
	hc.a = show
	if frac < 0.3:
		hc.a *= 0.65 + 0.35 * sin(now * 8.0)
	if frac > 0.0:
		_capsule(Rect2(p, Vector2(w * frac, h)), hc)

## A pill with fully rounded ends, drawn as one rounded box so no pixel is covered twice
## (a translucent bar stays even, no darker half-moons at its ends).
func _capsule(rc: Rect2, col: Color) -> void:
	if _cap_box == null or rc.size.x < 0.5 or rc.size.y <= 0.0:
		return
	_cap_box.bg_color = col
	_cap_box.set_corner_radius_all(maxi(1, int(ceil(minf(rc.size.x, rc.size.y) * 0.5))))
	draw_style_box(_cap_box, rc)

## Behind the sprite, in the organ's own transform: the level III aura, then the gold rim.
## Both fade in during the level-up that brings them.
func _draw_level_back(o, sz: Vector2, alpha: float, up_k: float, phase: float, now: float) -> void:
	var prev: int = o.level
	if up_k < 1.0 and _upg.has(o.id):
		prev = int(_upg[o.id][1])
	var e: float = up_k * up_k * (3.0 - 2.0 * up_k)
	var a: float = clampf(alpha * 1.25, 0.5, 1.0)
	if o.level >= 3 and _aura_tex != null:
		var ak: float = 1.0 if prev >= 3 else e
		var gk: float = 0.5 if _reduced else 0.5 + 0.5 * sin(now * 1.7 + phase)
		var ext: Vector2 = sz * (1.8 + 0.08 * gk)
		draw_texture_rect(_aura_tex, Rect2(-ext * 0.5, ext), false, Color(1, 1, 1, a * ak * (0.6 + 0.4 * gk)))
	var rk: float = 1.0 if prev >= 2 else e
	if rk <= 0.0:
		return
	if texture_for(str(o.def_id)) == null:
		# no sprite (procedural blob): a plain gold ring
		draw_arc(Vector2.ZERO, sz.x * 0.5, 0.0, TAU, 48, Color(RIM_GOLD, 0.9 * a * rk), 2.0, true)
		return
	var rim: Array = _rim_for(o)
	if rim.size() < 2:
		return   # still baking on a worker thread (a few frames), the pips already show the level
	var pad: Vector2 = sz * 0.12
	var srect := Rect2(-sz * 0.5 - pad, sz + pad * 2.0)
	var g: Vector2 = srect.size * float(rim[1])
	draw_texture_rect(rim[0], Rect2(srect.position - g, srect.size + g * 2.0), false, Color(1, 1, 1, a * rk))

## The gold rim of an organ type as [texture, padding fraction]; [] while it is being baked or
## when the type has no sprite. The pixel work (50-120 ms per type) runs on a worker thread so
## the first upgrade of a type never stalls a frame; the texture is made here on the main thread.
func _rim_for(o) -> Array:
	var key: String = str(o.def_id)
	if _rims.has(key):
		return _rims[key]
	if _rim_tasks.has(key):
		var t: Array = _rim_tasks[key]
		if not WorkerThreadPool.is_task_completed(int(t[0])):
			return []
		WorkerThreadPool.wait_for_task_completion(int(t[0]))
		_rim_tasks.erase(key)
		var job: Dictionary = t[1]
		var done: Array = []
		var baked = job.get("out", null)
		if baked is Image:
			done.append(ImageTexture.create_from_image(baked as Image))
			done.append(float(job.get("pad", 0.0)))
		_rims[key] = done
		return done
	var src := texture_for(key)
	var orig: Image = src.get_image() if src != null else null
	if orig == null:
		_rims[key] = []
		return []
	var cells: int = maxi(1, int(o.size.x)) if "size" in o else 1
	var job := {"src": orig, "cells": cells}
	var id: int = WorkerThreadPool.add_task(Callable(OrganLayer, "_bake_rim").bind(job), false, "organ rim")
	_rim_tasks[key] = [id, job]
	return []

## Never leave a rim bake running when the layer goes away (a worker task must be waited for).
func _exit_tree() -> void:
	for key in _rim_tasks:
		var t: Array = _rim_tasks[key]
		WorkerThreadPool.wait_for_task_completion(int(t[0]))
	_rim_tasks.clear()

## Worker thread: the sprite's outline grown by a gold band and a thin amber edge, with the body
## cut out (so it never tints a faded sprite). Native image ops plus one pass over the bytes.
## Reads job.src (Image) and job.cells (footprint width), writes job.out (Image) and job.pad.
static func _bake_rim(job: Dictionary) -> void:
	var orig = job.get("src", null)
	if not (orig is Image) or (orig as Image).is_empty():
		return
	var img: Image = (orig as Image).duplicate() as Image
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var longest: int = maxi(img.get_width(), img.get_height())
	if longest > RIM_RES:
		var f: float = float(RIM_RES) / float(longest)
		img.resize(maxi(1, roundi(img.get_width() * f)), maxi(1, roundi(img.get_height() * f)), Image.INTERPOLATE_BILINEAR)
	var w: int = img.get_width()
	var h: int = img.get_height()
	# world px per texel: the sprite is drawn into its footprint grown by 12% on each side
	var tw: float = float(maxi(1, int(job.get("cells", 1)))) * Grid.CELL * 1.24 / float(w)
	var r_in: int = maxi(1, roundi(RIM_GOLD_W / tw))
	var r_out: int = r_in + maxi(1, roundi(RIM_EDGE_W / tw))
	var pad: int = r_out + 2
	var bw: int = w + pad * 2
	var bh: int = h + pad * 2
	var inner := Image.create(bw, bh, false, Image.FORMAT_RGBA8)
	var outer := Image.create(bw, bh, false, Image.FORMAT_RGBA8)
	var body := Image.create(bw, bh, false, Image.FORMAT_RGBA8)
	var full := Rect2i(0, 0, w, h)
	var at := Vector2i(pad, pad)
	body.blit_rect(img, full, at)
	# grow the outline natively: the sprite blended at 16 offsets around a circle
	for k in 16:
		var ang: float = TAU * float(k) / 16.0
		var dir := Vector2(cos(ang), sin(ang))
		inner.blend_rect(img, full, at + Vector2i((dir * float(r_in)).round()))
		outer.blend_rect(img, full, at + Vector2i((dir * float(r_out)).round()))
	var di: PackedByteArray = inner.get_data()
	var dout: PackedByteArray = outer.get_data()
	var db: PackedByteArray = body.get_data()
	# transparent texels keep the rim colour so linear filtering never pulls in a dark fringe
	var base := Image.create(bw, bh, false, Image.FORMAT_RGBA8)
	base.fill(Color(RIM_EDGE, 0.0))
	var px: PackedByteArray = base.get_data()
	var er: float = RIM_EDGE.r * 255.0
	var eg: float = RIM_EDGE.g * 255.0
	var eb: float = RIM_EDGE.b * 255.0
	var gr: float = RIM_GOLD.r * 255.0
	var gg: float = RIM_GOLD.g * 255.0
	var gb: float = RIM_GOLD.b * 255.0
	# only the outside gets a rim, not holes inside the body (the lung's airway gap): flood the
	# see-through texels from the border
	var n: int = bw * bh
	var outside := PackedByteArray()
	outside.resize(n)
	var stack := PackedInt32Array()
	for x in bw:
		stack.append(x)
		stack.append(n - bw + x)
	for y in bh:
		stack.append(y * bw)
		stack.append(y * bw + bw - 1)
	while not stack.is_empty():
		var j: int = stack[stack.size() - 1]
		stack.remove_at(stack.size() - 1)
		if outside[j] != 0 or db[j * 4 + 3] >= 128:
			continue
		outside[j] = 1
		var jx: int = j % bw
		if jx > 0:
			stack.append(j - 1)
		if jx < bw - 1:
			stack.append(j + 1)
		if j >= bw:
			stack.append(j - bw)
		if j < n - bw:
			stack.append(j + bw)
	for i in range(3, n * 4, 4):
		var ao: int = dout[i]
		if ao == 0:
			continue
		var ab: int = db[i]
		if ab >= 250:
			continue
		var q: int = i >> 2
		if ab < 128:
			if outside[q] == 0:
				continue
		elif not ((q % bw > 0 and outside[q - 1] != 0) or (q % bw < bw - 1 and outside[q + 1] != 0)
				or (q >= bw and outside[q - bw] != 0) or (q < n - bw and outside[q + bw] != 0)):
			continue
		var t: float = float(di[i]) / 255.0
		var al: float = float(ao) * clampf(float(255 - ab) / 127.0, 0.0, 1.0)
		px[i - 3] = int(lerpf(er, gr, t))
		px[i - 2] = int(lerpf(eg, gg, t))
		px[i - 1] = int(lerpf(eb, gb, t))
		px[i] = clampi(int(al), 0, 255)
	job["pad"] = float(pad) / float(w)
	job["out"] = Image.create_from_data(bw, bh, false, Image.FORMAT_RGBA8, px)

## Gold pips on the organ's bottom edge, one per level from level II up. The new ones pop in
## during a level-up. Sized in screen pixels so they read from zoom 0.6 to 3.
func _draw_pips(o, r: Rect2, up_k: float) -> void:
	var n: int = o.level
	if n < 2:
		return
	var prev: int = n
	if up_k < 1.0 and _upg.has(o.id):
		prev = int(_upg[o.id][1])
	var first_new: int = prev if prev >= 2 else 0
	var pr: float = clampf(4.5 * _zoom, 3.2, 7.5) / _zoom
	pr = minf(pr, r.size.x / (float(n) * 2.9))
	var row: Array = _pip_row(o, r, n, pr)
	var gap: float = float(row[1])
	var y: float = r.end.y - pr * 0.8
	var x0: float = float(row[0]) - float(n - 1) * 0.5 * gap
	var edge: float = maxf(0.8 / _zoom, pr * 0.26)
	for k in n:
		var s := 1.0
		var a := 1.0
		var oy := 0.0
		if k >= first_new and up_k < 1.0:
			var t: float = clampf((up_k - 0.12 * float(k - first_new)) / 0.7, 0.0, 1.0)
			a = clampf(t * 2.5, 0.0, 1.0)
			if not _reduced:
				s = _grow(t)
				oy = -pr * 3.0 * (1.0 - t) * (1.0 - t)
		if s <= 0.02 or a <= 0.0:
			continue
		var p := Vector2(x0 + float(k) * gap, y + oy)
		draw_circle(p, pr * s, Color(RIM_EDGE, a), true, -1.0, true)
		draw_circle(p, maxf(0.5, pr - edge) * s, Color(RIM_GOLD, a), true, -1.0, true)
		draw_circle(p + Vector2(-0.28, -0.3) * pr * s, pr * 0.34 * s, Color(1.0, 0.98, 0.88, 0.85 * a), true, -1.0, true)

## Where the pip row sits on the bottom edge, as [centre x, gap]. Centred by default; when a
## vessel enters the organ from below, the row slides to the nearest free stretch of the edge
## (a little tighter if it must) so the pips never sit on the vessel's sleeve.
func _pip_row(o, r: Rect2, n: int, pr: float) -> Array:
	var cx: float = r.get_center().x
	var gap: float = pr * 2.6
	var list = _sprouts.get(o.id, null)
	if not (list is Array):
		return [cx, gap]
	var blocked: Array = []   # [x0, x1] spans of the bottom edge taken by vessel sleeves
	for s in list:
		if not (s is Dictionary):
			continue
		var d = s.get("dir", null)
		var tip = s.get("tip", null)
		if not (d is Vector2) or not (tip is Vector2) or (d as Vector2).y < 0.5:
			continue
		var w: float = float(s.get("hw", 5.0)) * 1.7 + pr * 0.35   # 1.7: how far a sleeve flares
		blocked.append([(tip as Vector2).x - w, (tip as Vector2).x + w])
	if blocked.is_empty():
		return [cx, gap]
	for g in [gap, pr * 2.15]:
		var half: float = float(n - 1) * 0.5 * float(g) + pr
		var cands: Array = [cx]
		for b in blocked:
			cands.append(float(b[0]) - half)
			cands.append(float(b[1]) + half)
		var best: float = INF
		for c in cands:
			var x: float = float(c)
			if x - half < r.position.x - 0.5 or x + half > r.end.x + 0.5:
				continue
			var free := true
			for b in blocked:
				if x + half > float(b[0]) + 0.01 and x - half < float(b[1]) - 0.01:
					free = false
					break
			if free and absf(x - cx) < absf(best - cx):
				best = x
		if best != INF:
			return [best, float(g)]
	return [cx, gap]

## A membrane levels up: a warm flash over the cushion, the gold nucleus pops in and sends out
## a thin gold ring. `k` runs 0 -> 1 over the level-up.
func _draw_wall_levelup(o, k: float) -> void:
	var r: Rect2 = o.rect()
	var f: float = 1.0 - k
	_round_rect(r.grow(-2.0), 9.0, Color(RIM_GOLD, 0.45 * f * f))
	var p: Vector2 = r.get_center() + Vector2(2, 2)
	var s: float = 1.0 if _reduced else _grow(clampf(k / 0.6, 0.0, 1.0))
	_wall_bead(self, p, int(o.level), maxf(0.05, s))
	if not _reduced:
		draw_arc(p, 3.0 + 12.0 * k, 0.0, TAU, 24, Color(RIM_GOLD, 0.8 * f), 1.5, true)

## Being flushed ("Промыть"): a mint ring whose bright arc fills as the wash runs, with small
## mint drops drifting out. Replaces the violet infection rim while it lasts.
func _draw_flush_rim(sz: Vector2, flush_t: float, now: float) -> void:
	var done: float = clampf(1.0 - flush_t / _flush_duration(), 0.0, 1.0)
	var rad: float = sz.x * 0.5
	var w: float = maxf(2.5, 1.8 / _zoom)
	var pulse: float = 0.5 if _reduced else 0.5 + 0.5 * sin(now * 4.0)
	draw_arc(Vector2.ZERO, rad, 0.0, TAU, 48, Color(FLUSH_MINT, 0.32 + 0.14 * pulse), w, true)
	if done > 0.01:
		var a0 := -PI * 0.5
		draw_arc(Vector2.ZERO, rad, a0, a0 + TAU * done, maxi(4, int(48.0 * done)), Color(FLUSH_MINT, 0.95), w, true)
	if not _reduced:
		for k in 5:
			var t: float = fmod(now * 0.7 + float(k) / 5.0, 1.0)
			var ang: float = float(k) * TAU / 5.0 + now * 0.4
			draw_circle(Vector2(cos(ang), sin(ang)) * rad * (0.6 + 0.55 * t), 1.4 + 1.4 * (1.0 - t),
					Color(FLUSH_MINT, 0.75 * sin(t * PI)), true, -1.0, true)

## How long a flush lasts (Sim.flush_duration(), from data/infection.json; else 6 s).
func _flush_duration() -> float:
	if sim != null and sim.has_method("flush_duration"):
		return maxf(0.5, float(sim.call("flush_duration")))
	return 6.0

## Filled rounded rectangle (translucent overlays such as the membrane hit flash).
func _round_rect(rc: Rect2, radius: float, col: Color) -> void:
	var rad: float = clampf(radius, 0.0, minf(rc.size.x, rc.size.y) * 0.5)
	draw_rect(Rect2(rc.position + Vector2(rad, 0), Vector2(rc.size.x - rad * 2.0, rc.size.y)), col)
	draw_rect(Rect2(rc.position + Vector2(0, rad), Vector2(rad, rc.size.y - rad * 2.0)), col)
	draw_rect(Rect2(Vector2(rc.end.x - rad, rc.position.y + rad), Vector2(rad, rc.size.y - rad * 2.0)), col)
	for c in [rc.position + Vector2(rad, rad), Vector2(rc.end.x - rad, rc.position.y + rad),
			Vector2(rc.position.x + rad, rc.end.y - rad), rc.end - Vector2(rad, rad)]:
		var q: Vector2 = c
		var a0 := 0.0
		if q.x < rc.get_center().x:
			a0 = PI * 0.5 if q.y > rc.get_center().y else PI
		else:
			a0 = 0.0 if q.y > rc.get_center().y else PI * 1.5
		var pts := PackedVector2Array([q])
		for i in 7:
			var a: float = a0 + PI * 0.5 * float(i) / 6.0
			pts.append(q + Vector2(cos(a), sin(a)) * rad)
		draw_colored_polygon(pts, col)

## Organs that just left the map: destroyed ones swell, deflate and fade to lilac-grey;
## ones the player removed shrink away quickly. Alpha only under reduced motion.
func _draw_dying(now: float) -> void:
	if _dying.is_empty():
		return
	var keep: Array = []
	for d in _dying:
		var destroyed: bool = d["destroyed"]
		var life: float = 0.55 if destroyed else 0.22
		var age: float = now - float(d["t0"])
		if age >= life:
			continue
		keep.append(d)
		var k: float = age / life
		var s := 1.0
		var col := Color.WHITE
		if destroyed:
			if not _reduced:
				if age < 0.08:
					s = lerpf(1.0, 1.12, age / 0.08)
				else:
					var x: float = (age - 0.08) / (life - 0.08)
					s = lerpf(1.12, 0.5, x * x)
			col = Color.WHITE.lerp(Color(0.72, 0.64, 0.82), k)
			col.a = 1.0 - k * k
		else:
			if not _reduced:
				var c1 := 1.70158
				s = lerpf(1.0, 0.1, (c1 + 1.0) * k * k * k - c1 * k * k)
			col.a = 1.0 - k
		var r: Rect2 = d["rect"]
		var sz: Vector2 = r.size
		var lv := 1.0 + 0.04 * float(int(d["level"]) - 1)
		draw_set_transform(r.get_center(), float(d["rot"]), Vector2.ONE * s * lv)
		if bool(d["wall"]):
			_round_rect(Rect2(-sz * 0.5 + Vector2(3.5, 3.5), sz - Vector2(7, 7)), 7.0, Color(WALL_BASE, col.a) * Color(col.r, col.g, col.b, 1.0))
		else:
			var tex := texture_for(str(d["def_id"]))
			if tex != null:
				var pad := sz * 0.12
				draw_texture_rect(tex, Rect2(-sz * 0.5 - pad, sz + pad * 2.0), false, col * Color(d["tint"]))
		draw_set_transform(Vector2.ZERO)
	_dying = keep

func _badge(r: Rect2, col: Color, txt: String, s: float = 1.0) -> void:
	var p := Vector2(r.end.x - 6, r.position.y + 6)
	if s != 1.0:
		draw_set_transform(p, 0.0, Vector2.ONE * s)
		p = Vector2.ZERO
	draw_circle(p, 8, Color(0.1, 0.06, 0.16, 0.85))
	draw_circle(p, 6.5, col)
	draw_string(_font, p + Vector2(-4 if txt.length() > 1 else -2.5, 4.5), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.1, 0.05, 0.12))
	if s != 1.0:
		draw_set_transform(Vector2.ZERO)


# ------------------------------------------------------------------ organic outlets

func _sprite_image(def_id: String) -> Image:
	if _img.has(def_id):
		return _img[def_id]
	var img: Image = null
	var tex := texture_for(def_id)
	if tex != null:
		img = tex.get_image()
		if img != null and img.is_compressed():
			img.decompress()
	_img[def_id] = img
	return img

## Sprite colour at a world point, given the rect the sprite is drawn into.
func _sample(img: Image, rect: Rect2, p: Vector2) -> Color:
	var uv := (p - rect.position) / rect.size
	if uv.x < 0.0 or uv.y < 0.0 or uv.x >= 1.0 or uv.y >= 1.0:
		return Color(0, 0, 0, 0)
	return img.get_pixel(int(uv.x * img.get_width()), int(uv.y * img.get_height()))

## Port cells that get a sleeve: [organ cell, direction]. A vessel running along an organ's
## side touches it in several cells; only the middle one of each contiguous run sprouts.
static func sprout_ports(o, g: Grid) -> Array:
	var runs := {}  # direction -> {along coordinate: organ cell}
	for oc in o.cells():
		for d in Grid.DIRS:
			var pc: Vector2i = oc + d
			if o.contains(pc) or not g.in_bounds(pc) or g.get_vessel(pc) == Grid.V_NONE:
				continue
			if not runs.has(d):
				runs[d] = {}
			var along: int = oc.y if d.x != 0 else oc.x
			runs[d][along] = oc
	var out: Array = []
	for d in runs:
		var keys: Array = runs[d].keys()
		keys.sort()
		var start := 0
		for i in range(1, keys.size() + 1):
			if i == keys.size() or int(keys[i]) != int(keys[i - 1]) + 1:
				var mid: int = keys[(start + i - 1) / 2]
				out.append([runs[d][mid], d])
				start = i
	return out

## Shape of a vessel root (see _build_root). Columns run across the root (-1 and 1 are its
## edges); rows run from the vessel end (0) to the organ's rim (1), then a few more rows lie
## inside the organ's body, where the root fades out.
const ROOT_U := [-1.0, -0.7, -0.38, 0.0, 0.38, 0.7, 1.0]
const ROOT_V := [0.0, 0.06, 0.14, 0.26, 0.4, 0.54, 0.68, 0.8, 0.9, 1.0]
const ROOT_IN := [0.3, 0.62, 1.0]
const ROOT_START := 0.24     # the root begins this many cells before the organ's cell edge (the
                             # map shader ends the vessel just after: ROOT_ARM_END in map.gdshader)
const ROOT_RAMP := 2.5       # pixels over which the root fades in on top of the vessel's end
const ROOT_FLARE := 0.7      # extra half-width at the rim, in vessel half-widths ...
const ROOT_FLARE_PX := 1.5   # ... plus this many pixels (so an artery's root is wider in proportion)
const ROOT_GREY := Color(0.64, 0.60, 0.74)   # a bloodless vessel, as in the map shader
const ROOT_SIDE_MAX := 8.0   # a flank may meet the body at most this many pixels behind the middle
const ROOT_PULSE_LAG := 1.5  # the pulse reaches the organ end of a root this many cells "later"
var _sprout_cache := {}      # joint key -> sprout dict: only new joints are measured and meshed
var _root_view := Rect2()    # world rect on screen this frame (roots outside it are skipped)
var _root_view_t := -1.0

func _rebuild_sprouts() -> void:
	_sprouts_dirty = false
	_sprouts.clear()
	var g: Grid = sim.grid if sim != null else null
	if g == null:
		_sprout_cache.clear()
		return
	var keep := {}
	for o in sim.organs:
		if o == null or o.has_role("wall") or (not o.is_heart() and o.num("flow") <= 0.0):
			continue
		var list: Array = []
		for pair in sprout_ports(o, g):
			var oc: Vector2i = pair[0]
			var d: Vector2i = pair[1]
			var vt: int = g.get_vessel(oc + d)
			var key: String = "%s:%s:%d:%d:%d:%d" % [str(o.id), str(o.def_id), g.idx(oc), d.x, d.y, vt]
			var sp = _sprout_cache.get(key, null)
			if not (sp is Dictionary):
				sp = _build_root(o, g, oc, d, vt)
			keep[key] = sp
			list.append(sp)
		if not list.is_empty():
			_sprouts[o.id] = list
	_sprout_cache = keep

## Length of the stretch before the rim in which a root widens and takes the organ's colour.
## A root longer than this (an organ that sits far from the vessel) stays a plain vessel first.
static func _root_zone(vw: float, length: float) -> float:
	return minf(maxf(length, 1.0), clampf(vw * 2.4, 11.0, 20.0))

## Half-width of a root `t` pixels from its vessel end: the vessel's own width at first, then
## over the last stretch it widens faster and faster (a concave outline, like the foot of a
## tree trunk) up to `flare` extra at the rim (t = length) and spreads a little inside the organ.
static func _root_w(t: float, vw: float, flare: float, length: float) -> float:
	var x: float = 1.0 + (t - length) / _root_zone(vw, length)
	if x <= 1.0:
		return vw + flare * pow(maxf(x, 0.0), 2.5)
	return vw + flare * minf(1.0 + 2.5 * (x - 1.0), 1.45)

## Sideways lean of a root's middle line `t` pixels from its vessel end, as a fraction of its
## full bend: a root that meets a round organ off-centre curves towards the body near the rim.
static func _root_lean(t: float, vw: float, length: float) -> float:
	var t0: float = _root_lean_start(vw, length)
	return smoothstep(0.0, 1.0, clampf((t - t0) / maxf(length - t0, 0.5), 0.0, 1.0))

## A root stays straight while it still lies on top of the vessel's own end, then leans.
static func _root_lean_start(vw: float, length: float) -> float:
	return minf(maxf(ROOT_RAMP + 2.0, length - _root_zone(vw, length) * 1.3), length)

## True where the sprite is solid body at p: opaque there, a few pixels further in and a few
## pixels to one side. Thin parts (rays, spikes, antibodies) do not count: a root joins the
## body itself and simply covers a thin part that lies in its way.
func _root_solid(img: Image, srect: Rect2, p: Vector2, into: Vector2, across: Vector2) -> bool:
	if _sample(img, srect, p).a <= 0.55 or _sample(img, srect, p + into * 4.0).a <= 0.55:
		return false
	return _sample(img, srect, p + across * 4.0).a > 0.55 or _sample(img, srect, p - across * 4.0).a > 0.55

## How far along one column of a root the sprite's body begins (-1: not within reach).
## `u` = the column's position across the root (-1..1), `bend` = the root's lean in pixels.
func _root_rim(img: Image, srect: Rect2, s0: Vector2, into: Vector2, across: Vector2, u: float, bend: float, vw: float, flare: float, length: float) -> float:
	var t := 0.0
	var reach: float = length + 12.0
	while t <= reach:
		var p: Vector2 = s0 + into * t + across * (u * _root_w(t, vw, flare, length) + bend * _root_lean(t, vw, length))
		if _root_solid(img, srect, p, into, across):
			return t
		t += 1.0
	return -1.0

static func _root_mesh(verts: PackedVector2Array, cols: PackedColorArray, idx: PackedInt32Array) -> ArrayMesh:
	var arr: Array = []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_COLOR] = cols
	arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

## One joint between a vessel and an organ: the vessel widens into a soft root that follows the
## sprite's real outline, takes on the organ's own colour on the way and fades out inside the
## body, so there is no seam, collar or plug. Built once per joint as small vertex-coloured
## meshes: the root with and without blood, two glow bands for the pulse and a tint mask.
func _build_root(o, g: Grid, oc: Vector2i, d: Vector2i, vt: int) -> Dictionary:
	var cs := float(Grid.CELL)
	var pc: Vector2i = oc + d
	var dir := Vector2(d)
	var into: Vector2 = -dir
	var n := Vector2(-dir.y, dir.x)
	var artery: bool = vt == Grid.V_ARTERY
	var vw: float = (0.24 if artery else (0.17 if vt == Grid.V_VALVE else 0.15)) * cs
	var edge: Vector2 = (Grid.cell_center(oc) + Grid.cell_center(pc)) * 0.5
	var img := _sprite_image(o.def_id)
	var r: Rect2 = o.rect()
	var pad: Vector2 = r.size * 0.12
	var srect := Rect2(r.position - pad, r.size + pad * 2.0)
	var organ_col: Color = Defs.color(o.def, "color", Color(1.0, 0.7, 0.75))
	# 1. where the body begins on the vessel's axis, marching in from a point out in the vessel's cell
	var out_d: float = cs * 0.42
	var far: Vector2 = edge + dir * out_d
	var rim_d: float = out_d + 3.0
	if img != null:
		var hit := -1.0
		for lane in [0.0, -0.7, 0.7]:
			var off: Vector2 = n * vw * float(lane)
			var t := 0.0
			while t <= out_d + cs * 1.1 and (hit < 0.0 or t < hit):
				if _root_solid(img, srect, far + off + into * t, into, n):
					hit = t
					break
				t += 1.0
		rim_d = hit if hit >= 0.0 else out_d + cs * 0.3
	# 2. the root starts in the vessel's cell and is always a few pixels long
	var start_d: float = maxf(minf(out_d - cs * ROOT_START, rim_d - 6.0), 0.0)
	var s0: Vector2 = far + into * start_d
	var len0: float = maxf(rim_d - start_d, 3.0)
	var zone: float = _root_zone(vw, len0)
	var flare_full: float = minf(vw * ROOT_FLARE + ROOT_FLARE_PX, zone * 0.75)
	# 3. the body's outline under every column. A root whose flank would hang past the body's
	# side (a round organ met off-centre, a rounded corner, a small body) leans towards the
	# organ's middle and flares less until it fits; for a body narrower than the vessel it
	# even narrows to a stem (a negative flare).
	var nu: int = ROOT_U.size()
	var rt := PackedFloat32Array()
	rt.resize(nu)
	var found := PackedByteArray()
	found.resize(nu)
	var flare: float = flare_full
	var bend := 0.0
	var to_mid: float = (r.get_center() - edge).dot(n)
	var bend_unit: float = vw * 0.6 * (1.0 if to_mid > 1.0 else (-1.0 if to_mid < -1.0 else 0.0))
	if img == null:
		rt.fill(len0)
		found.fill(1)
	else:
		var bend_max: float = (len0 - _root_lean_start(vw, len0)) * 0.9
		for combo in [[1.0, 0.0], [1.0, 1.0], [0.6, 0.0], [0.6, 1.0], [1.0, 2.0], [0.6, 2.0], [0.25, 0.0],
				[0.25, 1.0], [0.6, 3.0], [0.25, 2.0], [0.25, 3.0], [0.0, 0.0], [0.0, 1.0], [-0.3, 0.0],
				[-0.3, 1.0], [-0.3, 2.0], [-0.55, 0.0], [-0.55, 1.0], [-0.55, 2.0], [-0.55, 3.0]]:
			if float(combo[1]) > 0.0 and (bend_unit == 0.0 or bend_max < 1.0):
				continue
			flare = (flare_full if float(combo[0]) > 0.0 else vw) * float(combo[0])
			bend = clampf(bend_unit * float(combo[1]), -bend_max, bend_max)
			var miss_outer := 0
			for i in nu:
				rt[i] = _root_rim(img, srect, s0, into, n, float(ROOT_U[i]), bend, vw, flare, len0)
			# a flank that finds the body only far behind the middle of the root would run up
			# the organ's side as a flat slab: that counts as hanging in the air too
			var mid: float = rt[nu / 2] if rt[nu / 2] >= 0.0 else len0
			for i in nu:
				if (i < 2 or i >= nu - 2) and (rt[i] < 0.0 or rt[i] > mid + ROOT_SIDE_MAX):
					rt[i] = -1.0
					miss_outer += 1
			if miss_outer == 0:
				break
		var raw := rt.duplicate()
		var any := false
		for i in nu:
			if raw[i] >= 0.0:
				any = true
		for i in nu:
			# a gap in the middle of the sprite is simply bridged; a missing flank tapers away
			found[i] = 1 if (raw[i] >= 0.0 or (any and i >= 2 and i < nu - 2)) else 0
			if raw[i] >= 0.0:
				continue
			var near := -1.0
			for step in range(1, nu):
				for j in [i - step, i + step]:
					if near < 0.0 and int(j) >= 0 and int(j) < nu and raw[int(j)] >= 0.0:
						near = raw[int(j)]
				if near >= 0.0:
					break
			rt[i] = near + 2.0 if near >= 0.0 else len0
	var lo: float = maxf(2.0, len0 * 0.5)
	for i in nu:
		rt[i] = clampf(rt[i], lo, len0 + 12.0)
	var sm := rt.duplicate()
	for i in nu:
		sm[i] = (rt[maxi(i - 1, 0)] + rt[i] * 2.0 + rt[mini(i + 1, nu - 1)]) * 0.25
	rt = sm
	# 4. the organ's own colour just inside its rim, per column (evened out so that sprite
	# details such as highlights do not streak down the root)
	var fade_in: float = clampf(4.0 + vw * 0.5, 6.0, 9.0)
	var ocol := PackedColorArray()
	ocol.resize(nu)
	var mean := Color(0, 0, 0, 0)
	var have := 0
	for i in nu:
		ocol[i] = Color(0, 0, 0, 0)
		if img == null:
			continue
		var ar := 0.0
		var ag := 0.0
		var ab := 0.0
		var aa := 0.0
		for k in 4:
			var t: float = rt[i] + 2.5 + float(k) * 2.2
			var s: Color = _sample(img, srect, s0 + into * t + n * (float(ROOT_U[i]) * _root_w(t, vw, flare, len0) + bend * _root_lean(t, vw, len0)))
			ar += s.r * s.a
			ag += s.g * s.a
			ab += s.b * s.a
			aa += s.a
		if aa > 1.2:
			ocol[i] = Color(ar / aa, ag / aa, ab / aa, 1.0)
			mean.r += ar / aa
			mean.g += ag / aa
			mean.b += ab / aa
			have += 1
	if have > 0:
		mean = Color(mean.r / float(have), mean.g / float(have), mean.b / float(have), 1.0)
	else:
		mean = Color(organ_col.r, organ_col.g, organ_col.b, 1.0)
	for i in nu:
		ocol[i] = mean if ocol[i].a < 0.5 else ocol[i].lerp(mean, 0.3)
	var blur := ocol.duplicate()
	for i in nu:
		blur[i] = ocol[i].lerp((ocol[maxi(i - 1, 0)] + ocol[mini(i + 1, nu - 1)]) * 0.5, 0.5)
		blur[i].a = 1.0
	ocol = blur
	# 5. the meshes: 2 fringe columns (soft edge + ground shadow) on each side of the root
	var wall: Color = ARTERY_WALL if artery else VESSEL_WALL
	var lumen: Color = Color(0.97, 0.52, 0.60) if artery else Color(1.0, 0.68, 0.72)
	var nv: int = ROOT_V.size()
	var nrow: int = nv + ROOT_IN.size()
	var ncol: int = nu + 4
	var sh_w: float = cs * 0.16
	var k_rim: float = lerpf(0.62, 0.9, smoothstep(6.0, 16.0, len0))
	var verts := PackedVector2Array()
	var c_on := PackedColorArray()
	var c_off := PackedColorArray()
	var c_ga := PackedColorArray()
	var c_gb := PackedColorArray()
	var c_tint := PackedColorArray()
	var c_son := PackedColorArray()   # "solid" copies: the vessel end stays opaque on a faded organ
	var c_soff := PackedColorArray()
	for j in nrow:
		var inside: bool = j >= nv
		var v: float = 1.0 if inside else float(ROOT_V[j])
		var q: float = float(ROOT_IN[j - nv]) if inside else 0.0
		for ci in ncol:
			var i: int = clampi(ci - 2, 0, nu - 1)
			var u: float = float(ROOT_U[i])
			var t: float = rt[i] * v + fade_in * q
			var w: float = _root_w(t, vw, flare, len0)
			var p: Vector2 = s0 + into * t + n * (u * w + bend * _root_lean(t, vw, len0))
			var depth: float = 1.0 - absf(u)
			# the vessel end is shaded exactly like the map shader's vessels
			var edge_dark: float = 0.72 + 0.28 * smoothstep(0.0, 0.06 * cs, depth * w)
			var tube: Color = wall.lerp(lumen, smoothstep(0.1, 0.9, depth))
			var dry: Color = tube.lerp(ROOT_GREY, 0.72)
			# the organ end is the organ's own colour, a little darker along the flanks (it is
			# round) and exactly the sprite's colour where it sinks into the body
			var shade: float = lerpf(0.76 + 0.24 * smoothstep(0.0, 0.55, depth), 1.0, smoothstep(0.0, 0.7, q))
			var org := Color(ocol[i].r * shade, ocol[i].g * shade, ocol[i].b * shade, 1.0)
			org = org.lerp(Color.WHITE, 0.12 * smoothstep(0.45, 1.0, depth) * smoothstep(0.0, zone * 0.45, rt[i] * (1.0 - v)))
			# (a short root is not yet all organ at the rim: the last of the vessel's colour
			# fades out inside the body together with the root itself)
			var k: float = lerpf((1.0 - smoothstep(0.5, zone * 0.95, rt[i] * (1.0 - v))) * k_rim, 1.0, q)
			var a: float = pow(1.0 - q, 1.5) if inside else smoothstep(0.0, ROOT_RAMP, t)
			if found[i] == 0:
				a *= 1.0 - smoothstep(0.4, 0.95, v)
			var on_c: Color = Color(tube.r * edge_dark, tube.g * edge_dark, tube.b * edge_dark, 1.0).lerp(org, k)
			var off_c: Color = Color(dry.r * edge_dark, dry.g * edge_dark, dry.b * edge_dark, 1.0).lerp(org, k)
			if ci >= 2 and ci < nu + 2:
				verts.append(p)
				c_on.append(Color(on_c.r, on_c.g, on_c.b, a))
				c_off.append(Color(off_c.r, off_c.g, off_c.b, a))
				var z: float = smoothstep(0.15, 0.85, clampf(t / maxf(rt[i] + fade_in, 1.0), 0.0, 1.0))
				var gw: float = (0.32 + 0.68 * depth) * a * (1.0 - 0.5 * k) * smoothstep(0.0, 5.0, t)
				c_ga.append(Color(1.0, 0.97, 0.92, gw * (1.0 - z)))
				c_gb.append(Color(1.0, 0.97, 0.92, gw * z))
				c_tint.append(Color(1.0, 1.0, 1.0, a * (1.0 - k)))
				c_son.append(Color(on_c.r, on_c.g, on_c.b, a * (1.0 - k)))
				c_soff.append(Color(off_c.r, off_c.g, off_c.b, a * (1.0 - k)))
				continue
			# fringe: a thin soft edge, then the same ground shadow the shader gives vessels.
			# It takes over where the vessel's own end (and its shadow) stops; none near the
			# organ, which has its own shadow.
			var sgn: float = -1.0 if ci < 2 else 1.0
			var outer: bool = ci == 0 or ci == ncol - 1
			var sh: float = 0.25 * smoothstep(2.0, 7.0, t) * (1.0 - smoothstep(0.6, 1.0, v)) * a
			if inside:
				sh = 0.0
			verts.append(p + n * sgn * (0.75 + (sh_w if outer else 0.0)))
			var fk: float = clampf(sh / 0.25, 0.0, 1.0)
			var f_on: Color = on_c.lerp(Color.BLACK, fk)
			var f_off: Color = off_c.lerp(Color.BLACK, fk)
			c_on.append(Color(0.0, 0.0, 0.0, 0.0) if outer else Color(f_on.r, f_on.g, f_on.b, sh))
			c_off.append(Color(0.0, 0.0, 0.0, 0.0) if outer else Color(f_off.r, f_off.g, f_off.b, sh))
			c_ga.append(Color(1.0, 0.97, 0.92, 0.0))
			c_gb.append(Color(1.0, 0.97, 0.92, 0.0))
			c_tint.append(Color(1.0, 1.0, 1.0, 0.0))
			c_son.append(Color(f_on.r, f_on.g, f_on.b, 0.0))
			c_soff.append(Color(f_off.r, f_off.g, f_off.b, 0.0))
	var idx := PackedInt32Array()
	for j in nrow - 1:
		for ci in ncol - 1:
			var a0: int = j * ncol + ci
			var b0: int = a0 + 1
			var c0: int = a0 + ncol + 1
			var d0: int = a0 + ncol
			if ci * 2 < ncol - 1:
				idx.append_array(PackedInt32Array([a0, b0, c0, a0, c0, d0]))
			else:
				idx.append_array(PackedInt32Array([a0, b0, d0, b0, c0, d0]))
	var w_rim: float = vw + flare
	return {
		"rim": s0 + into * len0,
		"tip": edge + dir * 4.0,
		"dir": dir,
		"n": n,
		"hw": w_rim / 1.7,   # _pip_row reads hw * 1.7 as the half-width of the outlet
		"vw": vw,
		"artery": artery,
		"cell": g.idx(pc),
		"col": mean,
		"box": Rect2(s0, Vector2.ZERO).expand(s0 + into * (len0 + 24.0)).grow(w_rim * 1.5 + absf(bend) + 8.0),
		"mesh_on": _root_mesh(verts, c_on, idx),
		"mesh_off": _root_mesh(verts, c_off, idx),
		"solid_on": _root_mesh(verts, c_son, idx),
		"solid_off": _root_mesh(verts, c_soff, idx),
		"glow_a": _root_mesh(verts, c_ga, idx),
		"glow_b": _root_mesh(verts, c_gb, idx),
		"tint": _root_mesh(verts, c_tint, idx),
	}

## Organic outlets: every vessel grows into its organ through a soft root (see _build_root).
## The heartbeat pulse runs on through the root into the organ, and the root shows the same
## overload orange and antibiotic mint as the vessel it grows from.
func _draw_sprouts(o, mod: Color) -> void:
	if o == null or sim == null:
		return
	var list: Array = _sprouts.get(o.id, [])
	if list.is_empty():
		return
	var net: VesselNetwork = sim.network
	var sg: Grid = sim.grid
	if net == null or sg == null:
		return
	if _root_view_t != _now:
		_root_view_t = _now
		_root_view = get_canvas_transform().affine_inverse() * Rect2(Vector2.ZERO, get_viewport_rect().size)
	var mv = null
	var par := get_parent()
	if par != null:
		mv = par.get("map_view")
	if mv != null and not (is_instance_valid(mv) and mv.has_method("shown_stress") and mv.has_method("wash_look")):
		mv = null
	var wash := Vector2(-1.0, 0.0)
	if mv != null:
		wash = mv.wash_look()
	var ident := Transform2D.IDENTITY
	for sp in list:
		if not (sp is Dictionary):
			continue
		var box: Rect2 = sp.get("box", Rect2())
		if not _root_view.intersects(box):
			continue
		var dir: Vector2 = sp["dir"]
		var ci: int = sp["cell"]
		var on: bool = ci >= 0 and ci < net.dist.size() and net.dist[ci] >= 0
		var pdist: int = net.dist[ci] if on else 0
		if not on and ci >= 0 and ci < sg.vessel.size() and ci < net.dist.size() \
				and sg.vessel[ci] == Grid.V_VALVE and sg.valve_closed[ci] == 1:
			# a closed valve has no network distance of its own: this outlet has blood when
			# the organ behind it does (the heart always, a fed organ that passes blood on)
			var oc: Vector2i = sg.cell_of(ci) - Vector2i(dir)
			var od: int = 0 if o.is_heart() else (net.dist[sg.idx(oc)] if sg.in_bounds(oc) else -1)
			if od >= 0:
				on = true
				pdist = od + 1
		var base = sp.get("mesh_on" if on else "mesh_off", null)
		if not (base is ArrayMesh):
			continue
		draw_mesh(base, null, ident, mod)
		if mod.a < 0.99 or mod.r < 0.99 or mod.g < 0.99 or mod.b < 0.99:
			# a resting, switched-off, tinted or wounded organ fades or tints the organ end of
			# its root with it; the vessel end stays as it is, it belongs to the vessel
			var solid = sp.get("solid_on" if on else "solid_off", null)
			if solid is ArrayMesh:
				draw_mesh(solid, null, ident, Color.WHITE)
		if not on:
			continue
		# the same travelling pulse the map shader draws inside vessels; the band at the organ
		# end lights up a moment later, so the beat visibly runs into the organ
		var glow_a = sp.get("glow_a", null)
		var glow_b = sp.get("glow_b", null)
		for band in 2:
			var gm = glow_a if band == 0 else glow_b
			if not (gm is ArrayMesh):
				continue
			var x: float = fposmod(sim.beat_clock - (float(pdist) + ROOT_PULSE_LAG * float(band)) * 0.11, 1.0)
			var pulse: float = smoothstep(0.0, 0.05, x) * (1.0 - smoothstep(0.05, 0.42, x))
			if pulse > 0.02:
				draw_mesh(gm, null, ident, Color(1.0, 1.0, 1.0, 0.95 * pulse * mod.a))
		var tint = sp.get("tint", null)
		if not (tint is ArrayMesh):
			continue
		var st: float = 0.0
		if mv != null:
			st = mv.shown_stress(ci)
		elif ci >= 0 and ci < net.stress.size():
			st = net.stress[ci]
		var hot: float = smoothstep(0.85, 1.2, st)
		if hot > 0.01:
			draw_mesh(tint, null, ident, Color(1.0, 0.45, 0.16, hot * mod.a))
		var flick: float = smoothstep(1.0, 1.6, st) * (0.5 + 0.5 * sin(_now * 18.0))
		if flick > 0.01:
			draw_mesh(tint, null, ident, Color(1.0, 0.62, 0.2, 0.35 * flick * mod.a))
		if wash.x >= 0.0:
			var wave: float = exp(-absf(float(pdist) + 0.3 - wash.x * 30.0) * 0.5) * 0.85 * (1.0 - smoothstep(2.0, 2.6, wash.x))
			if wave > 0.01:
				draw_mesh(tint, null, ident, Color(0.62, 1.0, 0.86, wave * mod.a))
		if wash.y > 0.01:
			draw_mesh(tint, null, ident, Color(0.62, 1.0, 0.86, wash.y * mod.a))


# ------------------------------------------------------------------ organ animations

## Per-role idle / work animation: returns [scale: Vector2, rotation: float, offset: Vector2].
## Busy organs move more, idle ones barely; everything scales down with "reduced motion".
## Small overlay particles go to _fx_parts and are drawn after all organs.
func _animate(o, ctr: Vector2, now: float, beat_x: float, motion: float, phase: float) -> Array:
	var eff: float = clampf(o.efficiency, 0.0, 1.0)
	var live: float = motion * (0.25 + 0.75 * eff)
	var sz: float = o.size.x * Grid.CELL
	var scl := Vector2.ONE
	var rot := 0.0
	var off := Vector2.ZERO
	var role := str(o.def.get("role", ""))
	if o.is_heart():
		role = "heart"
	match role:
		"heart", "pump":
			# lub-dub: a strong beat and a softer echo, squashing wide then tall
			var bx: float = fmod(beat_x + (0.12 if role == "pump" else 0.0), 1.0)
			var lub: float = _pulse(bx, 0.0, 0.22)
			var dub: float = _pulse(bx, 0.2, 0.2) * 0.55
			var p: float = (lub + dub) * motion * (1.0 if role == "heart" else 0.7)
			scl = Vector2(1.0 + 0.085 * p, 1.0 + 0.05 * p - 0.02 * lub * motion)
			if lub > 0.05 and role == "heart":
				var k: float = clampf(bx / 0.4, 0.0, 1.0)
				var lub_col := Color(1.0, 0.6, 0.35) if _fever else Color(1.0, 0.62, 0.7)
				draw_arc(ctr, sz * (0.42 + 0.45 * k), 0.0, TAU, 48, Color(lub_col, 0.32 * (1.0 - k) * motion), 3.0, true)
		"lung":
			# inhale / exhale with oxygen bubbles rising while it works
			var b: float = sin(now * 1.25 + phase)
			scl = Vector2(1.0 + 0.06 * b * live, 1.0 + 0.035 * b * live)
			if eff > 0.1:
				for k in 3:
					var t: float = fmod(now * 0.32 + float(k) / 3.0 + phase, 1.0)
					var x: float = sin(float(k) * 2.3 + phase) * sz * 0.28
					_fx_parts.append([ctr + Vector2(x + sin(t * 6.0 + k) * 3.0, -sz * 0.15 - t * sz * 0.55),
							2.0 + 2.2 * t, Color(0.86, 0.96, 1.0, 0.55 * (1.0 - t) * eff * motion)])
		"harvester":
			# peristaltic churn: a slow twist and squeeze, glucose sparks drifting out
			var w: float = sin(now * 2.2 + phase)
			rot = 0.05 * w * live
			scl = Vector2(1.0 + 0.035 * w * live, 1.0 - 0.03 * w * live)
			if eff > 0.1:
				for k in 4:
					var t: float = fmod(now * 0.45 + float(k) / 4.0 + phase, 1.0)
					var a: float = float(k) * TAU / 4.0 + now * 0.6 + phase
					_fx_parts.append([ctr + Vector2(cos(a), sin(a)) * sz * (0.25 + 0.4 * t),
							1.6 + 1.2 * (1.0 - t), Color(1.0, 0.82, 0.38, 0.7 * (1.0 - t) * eff * motion)])
		"slow_aura":
			# a slowly turning flower of proteins that breathes in and out
			rot = now * 0.18 * motion + phase
			var b2: float = sin(now * 1.1 + phase)
			scl = Vector2.ONE * (1.0 + 0.04 * b2 * live)
		"spleen":
			var w2: float = sin(now * 1.3 + phase)
			scl = Vector2(1.0 + 0.035 * w2 * live, 1.0 - 0.02 * w2 * live)
		"liver":
			# slow kneading; toxin droplets get pulled in while it filters
			var w: float = sin(now * 1.5 + phase)
			scl = Vector2(1.0 + 0.04 * w * live, 1.0 - 0.025 * w * live)
			if eff > 0.1 and sim.toxins > 1.0:
				for k in 4:
					var t: float = fmod(now * 0.5 + float(k) / 4.0 + phase, 1.0)
					var a: float = float(k) * TAU / 4.0 + phase * 2.0
					_fx_parts.append([ctr + Vector2(cos(a), sin(a)) * sz * (0.75 - 0.5 * t),
							2.4 * (1.0 - t * 0.5), Color(0.62, 0.92, 0.42, 0.65 * t * eff * motion)])
		"turret_aoe", "turret_melee":
			# swells while recharging, pops when it releases a histamine burst / takes a bite
			var cd_max: float = maxf(0.05, o.num("cooldown", 0.9))
			var charge: float = 1.0 - clampf(float(o.cooldown) / cd_max, 0.0, 1.0)
			var since: float = float(Time.get_ticks_msec() - int(o.data.get("fired_ms", -100000))) / 1000.0
			var pop: float = 1.0 - clampf(since / 0.22, 0.0, 1.0)
			var s: float = 1.0 + (0.045 * charge * charge - 0.06 * pop + 0.02 * sin(now * 2.0 + phase)) * motion
			scl = Vector2(s, s)
			rot = now * 0.25 * motion + phase
			if pop > 0.0:
				draw_arc(ctr, sz * (0.5 + 0.6 * (1.0 - pop)), 0.0, TAU, 40, Color(1.0, 0.7, 0.8, 0.5 * pop), 3.0, true)
		"turret_ranged", "turret_sniper":
			# turns to face its target (idle: slow drift), recoils on every shot
			var want: float = float(_aim.get(o.id, phase))
			var tgt = null
			var w = get_parent()
			if w != null and "defense" in w and w.defense != null and w.defense.has_method("aim_of"):
				tgt = w.defense.aim_of(o)
			if tgt != null:
				want = (Vector2(tgt) - ctr).angle() + PI * 0.5
			else:
				want += 0.15 * get_process_delta_time() * motion
			var cur: float = float(_aim.get(o.id, want))
			cur = lerp_angle(cur, want, clampf(get_process_delta_time() * 8.0, 0.0, 1.0))
			_aim[o.id] = cur
			rot = cur
			var since: float = float(Time.get_ticks_msec() - int(o.data.get("fired_ms", -100000))) / 1000.0
			var kick: float = (1.0 - clampf(since / 0.15, 0.0, 1.0)) * motion
			off = -Vector2.UP.rotated(cur) * 3.5 * kick
			scl = Vector2(1.0 - 0.05 * kick, 1.0 + 0.04 * kick)
		"lymph":
			# slow turn with lymphocytes circling it
			rot = sin(now * 0.4 + phase) * 0.12 * motion
			var b: float = sin(now * 1.6 + phase)
			scl = Vector2(1.0 + 0.025 * b * live, 1.0 + 0.025 * b * live)
			for k in 4:
				var a: float = now * 0.9 * motion + float(k) * TAU / 4.0 + phase
				_fx_parts.append([ctr + Vector2(cos(a), sin(a) * 0.8) * sz * 0.58, 2.6,
						Color(1.0, 1.0, 1.0, 0.75 * (0.35 + 0.65 * eff))])
		"nerve":
			# nervous flicker and small sparks jumping to the organs it boosts
			var f: float = sin(now * 9.0 + phase) * sin(now * 5.3 + phase * 2.0)
			scl = Vector2.ONE * (1.0 + 0.025 * f * live)
			rot = sin(now * 0.7 + phase) * 0.08 * motion
			if eff > 0.1:
				var r: float = o.num("radius", 6) * Grid.CELL
				var cyc: float = now * 0.8 + phase
				var slot: int = int(floor(cyc))
				var k: float = cyc - float(slot)
				if k < 0.18:
					var near: Array = []
					for x in sim.organs:
						if x != o and not x.is_heart() and not x.has_role("wall") and x.center().distance_to(o.center()) <= r:
							near.append(x)
					if not near.is_empty():
						var tgt_o = near[(slot * 7 + o.id) % near.size()]
						_draw_spark(ctr, tgt_o.center(), slot, 1.0 - k / 0.18)
		"repair":
			# floats gently, mending sparkles around it
			off = Vector2(0.0, sin(now * 1.4 + phase) * 2.5 * motion)
			rot = sin(now * 0.9 + phase) * 0.06 * motion
			for k in 3:
				var t: float = fmod(now * 0.4 + float(k) / 3.0 + phase, 1.0)
				var a: float = float(k) * 2.1 + phase
				_fx_parts.append([ctr + Vector2(cos(a), sin(a)) * sz * 0.45 + Vector2(0, -t * 10.0),
						1.8, Color(0.7, 1.0, 0.78, 0.7 * sin(t * PI) * (0.3 + 0.7 * eff) * motion)])
		_:
			var b: float = sin(now * 1.8 + phase)
			scl = Vector2.ONE * (1.0 + 0.025 * b * live)
	return [scl, rot, off]

## Smooth 0..1..0 bump starting at `at`, lasting `len` (in beat fractions).
static func _pulse(x: float, at: float, length: float) -> float:
	var t: float = (x - at) / length
	if t < 0.0 or t > 1.0:
		return 0.0
	return sin(t * PI) * (1.0 - t * 0.35)

## A short jagged electric arc between two points (deterministic per slot so it does not jitter).
func _draw_spark(a: Vector2, b: Vector2, slot: int, alpha: float) -> void:
	var pts := PackedVector2Array()
	var n := (b - a).orthogonal().normalized()
	var rng := RandomNumberGenerator.new()
	rng.seed = slot * 977 + int(a.x) * 13 + int(b.y)
	for i in 7:
		var t: float = float(i) / 6.0
		var j: float = 0.0 if i == 0 or i == 6 else rng.randf_range(-7.0, 7.0)
		pts.append(a.lerp(b, t) + n * j)
	draw_polyline(pts, Color(1.0, 0.95, 0.55, 0.25 * alpha), 5.0, true)
	draw_polyline(pts, Color(1.0, 0.98, 0.8, 0.85 * alpha), 1.6, true)

## Synergy partners are joined by a faint golden thread with a spark travelling along it.
## The thread runs between the sprites' edges, never across their faces.
func _draw_synergy_links(now: float) -> void:
	for oid in sim.synergy:
		var o = sim.organ_by_id.get(oid)
		if o == null:
			continue
		var entry: Array = sim.synergy[oid]
		for pid in entry[1]:
			var p = sim.organ_by_id.get(pid)
			if p == null:
				continue
			var ca: Vector2 = o.center()
			var cb: Vector2 = p.center()
			var dist: float = ca.distance_to(cb)
			if dist < 1.0:
				continue
			var dir: Vector2 = (cb - ca) / dist
			var ra: float = float(o.size.x) * Grid.CELL * 0.42
			var rb: float = float(p.size.x) * Grid.CELL * 0.42
			var a: Vector2 = ca + dir * ra
			var b: Vector2 = cb - dir * rb
			if dist - ra - rb < 4.0:
				# touching sprites: a small golden knot where they meet
				var m: Vector2 = ca + dir * (dist * ra / maxf(ra + rb, 1.0))
				var gk: float = 0.5 + 0.5 * sin(now * 2.0 + float(oid))
				draw_circle(m, 4.0 + gk, Color(1.0, 0.86, 0.45, 0.22))
				draw_circle(m, 2.0, Color(1.0, 0.95, 0.7, 0.7 + 0.25 * gk))
				continue
			draw_line(a, b, Color(1.0, 0.86, 0.45, 0.18), 5.0, true)
			draw_line(a, b, Color(1.0, 0.9, 0.55, 0.45), 1.5, true)
			var t: float = fmod(now * 0.6 + float(oid) * 0.37, 1.0)
			draw_circle(a.lerp(b, t), 2.6, Color(1.0, 0.95, 0.7, 0.85))
