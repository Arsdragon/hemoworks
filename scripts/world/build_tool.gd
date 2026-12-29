extends Node2D
## Player building tool: hotkey selection, ghost previews and mouse placement.
## Input goes through _unhandled_input so clicks on UI panels never reach the world.
## Everything is drawn on this (untransformed) Node2D, i.e. in world coordinates.

signal selection_changed(item: String)
signal build_undone
var pinned_vessel := Vector2i(-1, -1)

const VESSEL_KINDS := ["vessel", "artery", "valve"]
const UNDO_LIMIT := 20
const UNDO_WINDOW := 15.0   # seconds of *game* time (frozen while paused)

var sim: Sim
var selected := ""
var hover_cell: Vector2i = Vector2i.ZERO

var _hotkeys := {}          # upper-case key char -> item id
var _drag_kind := ""        # "", "vessel", "remove" or "paint"
var _drag_from := Vector2i.ZERO
var _drag_to := Vector2i.ZERO
var _font: Font = null
## Recent player build actions, oldest first. Each entry is a Dictionary:
## organ: {kind, time, cost, id, cell, def_id}
## vessel: {kind, time, cost, cells: [{cell, old, kind, cost}]}
var _undo: Array = []
## Debug / screenshot hook: when finite, used instead of the real mouse position.
var mouse_override := Vector2.INF
## Debug / screenshot hook: keeps a drag open without a pressed mouse button (see debug_drag).
var _debug_hold_drag := false
## A finger stroke stays a preview until release. A second finger, a menu
## or a cancelled event can discard it without committing even a single cell.
var _finger := Vector2.INF
var _finger_item := ""
var _finger_start := Vector2i.ZERO
var _touch_mode := false
# The touch magnifier reads these after the preview draw. It renders text
# at screen size instead of enlarging tiny glyphs along with the tile.
var touch_labels := PackedStringArray()
var touch_ink := Color.WHITE
## Organ ghost: the real sprite glides after the cursor and settles on the snapped footprint.
var _ghost_pos := Vector2.INF
var _ghost_item := ""
var _ghost_at := Vector2i(-9999, -9999)
var _ghost_reason := ""
var _ghost_tick := -10.0     # real time of the last anchor change (a tiny scale tick)
var _fill_box: StyleBoxFlat = null   # _draw_round_rect: one primitive per rounded rect
var _line_box: StyleBoxFlat = null   # _draw_round_rect_outline

# ------------------------------------------------------------------ setup

func setup(s: Sim) -> void:
	sim = s
	_touch_mode = TouchGestures.enabled()
	_build_hotkeys()

func _ready() -> void:
	_font = ThemeDB.fallback_font

func _build_hotkeys() -> void:
	_hotkeys.clear()
	for id in Defs.organ_order:
		if sim != null and not sim.organ_available(str(id)):
			continue
		var d: Dictionary = Defs.organ(str(id))
		var key: String = str(d.get("hotkey", "")).to_upper()
		if key != "":
			_hotkeys[key] = str(id)
	for kind in VESSEL_KINDS:
		var vd: Dictionary = Defs.vessel(kind)
		var vk: String = str(vd.get("hotkey", "")).to_upper()
		if vk != "":
			_hotkeys[vk] = kind
	_hotkeys["X"] = "remove"

## Moving the camera mid-stroke would change the final cell under the pointer.
func is_drawing() -> bool:
	return _drag_kind != ""

func select(item: String) -> void:
	touch_cancel()
	selected = item
	_drag_kind = ""
	_debug_hold_drag = false
	selection_changed.emit(item)

## Debug / screenshot hook: show a vessel drag preview from `from` to `to` and hold it open
## (nothing is placed until the next real click or selection change).
func debug_drag(from: Vector2i, to: Vector2i) -> void:
	if not (selected in VESSEL_KINDS):
		return
	_drag_kind = "vessel"
	_drag_from = from
	_drag_to = to
	_debug_hold_drag = true

func _mouse_cell() -> Vector2i:
	return Grid.world_to_cell(_mouse_pos())

func _mouse_pos() -> Vector2:
	if _finger.is_finite():
		return _finger
	if mouse_override.is_finite():
		return mouse_override
	return get_global_mouse_position()

func touch_begin(at: Vector2) -> void:
	touch_cancel()
	if selected == "" or sim.ended:
		return
	_finger = at
	_finger_item = selected
	_finger_start = Grid.world_to_cell(at)
	_drag_from = _finger_start
	_drag_to = _finger_start
	if selected in VESSEL_KINDS:
		_drag_kind = "vessel"
	elif selected == "remove":
		_drag_kind = "remove"
	elif _is_wall(Defs.organ(selected)):
		_drag_kind = "paint"
	queue_redraw()

func touch_update(at: Vector2) -> void:
	if not _finger.is_finite():
		return
	_finger = at
	_drag_to = Grid.world_to_cell(at)
	queue_redraw()

func touch_commit(at: Vector2) -> void:
	if not _finger.is_finite() or _finger_item != selected or sim.ended:
		touch_cancel()
		return
	touch_update(at)
	var end := _drag_to
	if _drag_kind.is_empty():
		_press(end, false)
	elif selected == "valve" and end == _finger_start and _try_toggle_valve(end):
		pass
	else:
		_release(end)
	touch_cancel()

func touch_cancel() -> void:
	touch_labels.clear()
	touch_ink = UITheme.TEXT
	if _finger.is_finite():
		_drag_kind = ""
		_finger = Vector2.INF
		_finger_item = ""
		_ghost_item = ""
		_ghost_pos = Vector2.INF
		queue_redraw()

# ------------------------------------------------------------------ input

func _unhandled_input(event: InputEvent) -> void:
	if sim == null or sim.ended or sim.grid == null:
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		if k.pressed and not k.echo:
			_key_pressed(k)
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		var c: Vector2i = _mouse_cell()
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			if mb.pressed:
				select("")
				get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_press(c, mb.shift_pressed)
			else:
				_release(c)
			get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion:
		_drag_to = _mouse_cell()

func _key_pressed(k: InputEventKey) -> void:
	# Ctrl+Z (Cmd+Z on macOS) works even while paused: sim.time simply stops advancing.
	if k.keycode == KEY_Z and (k.ctrl_pressed or k.meta_pressed):
		_undo_last()
		get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_ESCAPE:
		select("")
		return
	if k.ctrl_pressed or k.meta_pressed or k.alt_pressed:
		return
	if k.keycode == KEY_Q:
		_pipette()
		return
	# digits and letters are plain ASCII keycodes; ignore modifiers / special keys
	if k.keycode < 32 or k.keycode > 126:
		return
	var key: String = String.chr(k.keycode).to_upper()
	if _hotkeys.has(key):
		select(str(_hotkeys[key]))
		Audio.play_sfx("click")

## Q: adopt the type under the cursor from an existing organ or vessel.
func _pipette() -> void:
	var c: Vector2i = _mouse_cell()
	var o: Organ = sim.organ_at(c)
	if o != null and not o.is_heart() and Defs.organ_order.has(o.def_id):
		select(o.def_id)
		Audio.play_sfx("click")
		return
	var v: int = sim.grid.get_vessel(c)
	match v:
		Grid.V_ARTERY:
			select("artery")
		Grid.V_VESSEL:
			select("vessel")
		Grid.V_VALVE:
			select("valve")
		_:
			Audio.play_sfx("error")
			return
	Audio.play_sfx("click")

func _press(c: Vector2i, shift: bool) -> void:
	_debug_hold_drag = false
	if selected == "":
		_try_toggle_valve(c)
		return
	if selected == "remove":
		_drag_kind = "remove"
		_drag_from = c
		_drag_to = c
		return
	if selected in VESSEL_KINDS:
		if selected == "valve" and _try_toggle_valve(c):
			return
		_drag_kind = "vessel"
		_drag_from = c
		_drag_to = c
		return
	# organ: walls (membranes) are drawn by dragging like vessels; Shift + drag paints any
	# other 1x1 organ along a straight line
	var d: Dictionary = Defs.organ(selected)
	var size: Array = d.get("size", [1, 1])
	if int(size[0]) == 1 and int(size[1]) == 1 and (shift or _is_wall(d)):
		_drag_kind = "paint"
		_drag_from = c
		_drag_to = c
		return
	_place_organ(selected, _organ_anchor(selected, _mouse_pos()))

func _release(c: Vector2i) -> void:
	_drag_to = c
	match _drag_kind:
		"vessel":
			_commit_vessels()
		"remove":
			_commit_remove()
		"paint":
			_commit_paint()
		_:
			pass
	_drag_kind = ""
	_debug_hold_drag = false

func _try_toggle_valve(c: Vector2i) -> bool:
	if sim.grid.get_vessel(c) != Grid.V_VALVE:
		return false
	if sim.toggle_valve(c):
		# the sound follows the valve's new state
		var closed: bool = sim.grid.valve_closed[sim.grid.idx(c)] == 1
		Audio.play_sfx("valve_close" if closed else "valve_open")
		return true
	return false

# ------------------------------------------------------------------ commits

func _place_organ(def_id: String, at: Vector2i) -> void:
	var before: float = sim.biomass
	var o: Organ = null
	if sim.can_place_organ(def_id, at) == "":
		o = sim.place_organ(def_id, at)
	if o != null:
		_remember_organ(o, at, before - sim.biomass)
		Audio.play_sfx("place")
	else:
		Audio.play_sfx("error")

func _commit_vessels() -> void:
	_place_path(_lshape(_drag_from, _drag_to), selected)

## The tactical screen confirms the entire quote in one input event. Reuse the
## same construction, audio and undo path without switching the player's tool.
func build_plan(cells: Array[Vector2i], kind: String) -> bool:
	if is_drawing() or SupplyPlan.validate(sim, cells, kind) != "":
		return false
	_place_path(cells, kind)
	return true

## An existing capillary only costs the difference. Never replace a valve
## or lay a brand new cell when a pinned segment vanished during a click.
func reinforce(cell: Vector2i) -> bool:
	if is_drawing() or sim.ended or selected != "" or not sim.grid.in_bounds(cell):
		return false
	if sim.grid.get_vessel(cell) != Grid.V_VESSEL or sim.can_place_vessel(cell, "artery") != "":
		return false
	if sim.condition != null and sim.condition.blocks(sim.grid.idx(cell)):
		return false
	_place_path([cell], "artery")
	return sim.grid.get_vessel(cell) == Grid.V_ARTERY


func _place_path(path: Array[Vector2i], kind: String) -> void:
	var before: float = sim.biomass
	var placed_cells: Array = []
	var pts := PackedVector2Array()
	var upgrades := 0
	for c in path:
		var old_type: int = sim.grid.get_vessel(c)
		if sim.place_vessel(c, kind):
			var old_cost: float = 0.0
			if old_type != Grid.V_NONE:
				old_cost = sim.vessel_cost(VesselNetwork.vessel_key(old_type))
				upgrades += 1
			placed_cells.append({
				"cell": c,
				"old": old_type,
				"kind": kind,
				"cost": maxf(0.0, sim.vessel_cost(kind) - old_cost),
			})
			pts.append(Grid.cell_center(c))
	if placed_cells.size() > 0:
		_remember_vessels(placed_cells, kind, before - sim.biomass)
		# arteries sound a fourth lower (0.74915 keeps the D6 ring in key)
		Audio.play_sfx("vessel_place", null, 0.74915 if kind == "artery" else 1.0)
		# blood runs into the new line: a pulse travels along it in drag order
		var fx = _fx()
		if fx != null and fx.has_method("path_pulse"):
			var pc := Color(1.0, 0.85, 0.88, 0.6)
			if upgrades * 2 > placed_cells.size():
				pc = Color(1.0, 0.86, 0.5, 0.65)   # mostly upgrades: amber
			fx.path_pulse(pts, pc)
	else:
		Audio.play_sfx("error")

func _commit_remove() -> void:
	var r: Rect2i = _cell_rect(_drag_from, _drag_to)
	var removed := 0
	var before: float = sim.biomass
	# one total refund popup for the whole drag instead of one per organ
	var ol = _organ_layer()
	if ol != null:
		ol.refund_hold = true
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			if sim.remove_at(Vector2i(x, y)):
				removed += 1
	if ol != null:
		ol.refund_hold = false
	sim.last_refund = 0.0
	if removed > 0:
		Audio.play_sfx("remove")
		_show_refund(Rect2(Vector2(r.position) * Grid.CELL, Vector2(r.size) * Grid.CELL).get_center(), sim.biomass - before)
	else:
		Audio.play_sfx("error")

## "+N" biomass over the spot where something was taken back.
func _show_refund(pos: Vector2, amount: float) -> void:
	var fx = _fx()
	if fx != null and roundi(amount) >= 1:
		fx.float_text(pos, "+%d" % roundi(amount), UITheme.BIOMASS, "bio")

func _fx():
	if not is_inside_tree():
		return null
	var w = get_parent()
	if w != null and "fx" in w and w.fx != null and is_instance_valid(w.fx):
		return w.fx
	return null

func _organ_layer():
	if not is_inside_tree():
		return null
	var w = get_parent()
	if w != null and "organ_layer" in w and w.organ_layer != null and is_instance_valid(w.organ_layer):
		return w.organ_layer
	return null

func _is_wall(d: Dictionary) -> bool:
	return str(d.get("role", "")) == "wall"

## Cells of the current paint drag: walls follow the same L-path as vessels.
func _paint_cells() -> Array[Vector2i]:
	if _is_wall(Defs.organ(selected)):
		return _lshape(_drag_from, _drag_to)
	return _line(_drag_from, _drag_to)

func _commit_paint() -> void:
	var cells: Array[Vector2i] = _paint_cells()
	var placed := 0
	for c in cells:
		var before: float = sim.biomass
		var o: Organ = sim.place_organ(selected, c)
		if o != null:
			_remember_organ(o, c, before - sim.biomass)
			placed += 1
	if placed > 0:
		Audio.play_sfx("membrane_place" if _is_wall(Defs.organ(selected)) else "place")
	else:
		Audio.play_sfx("error")

# ------------------------------------------------------------------ undo

func _push_undo(entry: Dictionary) -> void:
	_undo.append(entry)
	if _undo.size() > UNDO_LIMIT:
		_undo.pop_front()

func _remember_organ(o: Organ, at: Vector2i, cost: float) -> void:
	_push_undo({
		"kind": "organ",
		"time": sim.time,
		"cost": cost,
		"id": o.id,
		"cell": at,
		"def_id": o.def_id,
	})

func _remember_vessels(cells: Array, kind: String, cost: float) -> void:
	_push_undo({
		"kind": "vessel",
		"vkind": kind,
		"time": sim.time,
		"cost": cost,
		"cells": cells,
	})

func _undo_last() -> void:
	if sim == null or sim.grid == null:
		return
	while _undo.size() > 0:
		var act: Dictionary = _undo.pop_back()
		var t: float = float(act.get("time", 0.0))
		if sim.time - t > UNDO_WINDOW:
			# The newest action is already too old, so every older one is too.
			_undo.clear()
			_float_at(_mouse_pos(), Loc.t("B_UNDO_LATE"), UITheme.WARN)
			return
		if _revert_action(act):
			build_undone.emit()
			Audio.play_sfx("remove")
			return
		# The thing was destroyed / replaced by the infection: never undo that.

func _revert_action(act: Dictionary) -> bool:
	if str(act.get("kind", "")) == "organ":
		return _revert_organ(act)
	return _revert_vessels(act)

func _revert_organ(act: Dictionary) -> bool:
	var oid: int = int(act.get("id", -1))
	var at: Vector2i = act.get("cell", Vector2i.ZERO)
	var o: Organ = sim.organ_by_id.get(oid) as Organ
	if o == null or o.is_heart() or o.cell != at:
		return false   # enemy destroyed it, or it is no longer the same organ
	var before: float = sim.biomass
	var center: Vector2 = o.center()
	var ol = _organ_layer()
	if ol != null:
		ol.refund_hold = true
	var ok: bool = sim.remove_at(at)
	if ol != null:
		ol.refund_hold = false
	sim.last_refund = 0.0
	if not ok:
		return false
	# remove_at refunds only 50% (less when wounded): replace that with a full refund.
	sim.biomass = before + float(act.get("cost", 0.0))
	_show_refund(center, float(act.get("cost", 0.0)))
	if sim.stats.has("organs_built"):
		sim.stats["organs_built"] = maxi(0, int(sim.stats.get("organs_built", 0)) - 1)
	return true

func _revert_vessels(act: Dictionary) -> bool:
	var cells: Array = act.get("cells", [])
	if cells.is_empty():
		return false
	var new_kind: String = str(act.get("vkind", "vessel"))
	var want: int = _vessel_type(new_kind)
	var valid: Array = []
	var refund: float = 0.0
	for item in cells:
		var rec: Dictionary = item
		var c: Vector2i = rec.get("cell", Vector2i.ZERO)
		if not sim.grid.in_bounds(c) or sim.grid.get_vessel(c) != want or sim.grid.get_occupant(c) != -1:
			continue   # ruptured by an enemy or built over since: leave it alone
		valid.append(rec)
		refund += float(rec.get("cost", 0.0))
	if valid.is_empty():
		return false
	var before: float = sim.biomass
	for i in range(valid.size() - 1, -1, -1):
		var rec: Dictionary = valid[i]
		var c: Vector2i = rec.get("cell", Vector2i.ZERO)
		var old: int = int(rec.get("old", Grid.V_NONE))
		if old == Grid.V_NONE:
			sim.remove_at(c)
		else:
			sim.place_vessel(c, VesselNetwork.vessel_key(old))
	# Restore the exact biomass spent on the cells we actually reverted.
	sim.biomass = before + refund
	sim.last_refund = 0.0
	var mid: Dictionary = valid[valid.size() >> 1]
	_show_refund(Grid.cell_center(mid.get("cell", Vector2i.ZERO)), refund)
	return true

func _vessel_type(kind: String) -> int:
	match kind:
		"artery":
			return Grid.V_ARTERY
		"valve":
			return Grid.V_VALVE
	return Grid.V_VESSEL

func _float_at(pos: Vector2, text: String, col: Color) -> void:
	var world := get_parent()
	if world == null:
		return
	var fx = world.get("fx")
	if fx != null and fx.has_method("float_text"):
		fx.float_text(pos, text, col)

# ------------------------------------------------------------------ geometry

## Top-left cell of a footprint whose centre sits under the mouse.
## Rounding (not flooring) keeps even-sized footprints centred on the cursor
## instead of drifting to its bottom-right.
func _organ_anchor(def_id: String, world_pos: Vector2) -> Vector2i:
	var d: Dictionary = Defs.organ(def_id)
	var size: Array = d.get("size", [1, 1])
	var sx := float(size[0])
	var sy := float(size[1])
	return Vector2i(
		roundi((world_pos.x - sx * Grid.CELL * 0.5) / Grid.CELL),
		roundi((world_pos.y - sy * Grid.CELL * 0.5) / Grid.CELL))

## L-shaped cell path: first the axis with the bigger delta, then the other.
func _lshape(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var c := a
	out.append(c)
	var d: Vector2i = b - a
	if absi(d.x) >= absi(d.y):
		while c.x != b.x:
			c.x += signi(d.x)
			out.append(c)
		while c.y != b.y:
			c.y += signi(d.y)
			out.append(c)
	else:
		while c.y != b.y:
			c.y += signi(d.y)
			out.append(c)
		while c.x != b.x:
			c.x += signi(d.x)
			out.append(c)
	return out

## Straight, gap-free cell line (used by Shift-painting).
func _line(a: Vector2i, b: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var d: Vector2i = b - a
	var steps: int = maxi(absi(d.x), absi(d.y))
	if steps == 0:
		out.append(a)
		return out
	for i in range(steps + 1):
		var t: float = float(i) / float(steps)
		out.append(a + Vector2i(roundi(float(d.x) * t), roundi(float(d.y) * t)))
	return out

func _cell_rect(a: Vector2i, b: Vector2i) -> Rect2i:
	var lo := Vector2i(mini(a.x, b.x), mini(a.y, b.y))
	var hi := Vector2i(maxi(a.x, b.x), maxi(a.y, b.y))
	return Rect2i(lo, hi - lo + Vector2i.ONE)

# ------------------------------------------------------------------ frame / draw

func _process(_delta: float) -> void:
	if not Sim.PROFILE:
		_prof_process(_delta)
		return
	var __t := Time.get_ticks_usec()
	_prof_process(_delta)
	Sim.prof["  frame:build_tool.gd._process"] = int(Sim.prof.get("  frame:build_tool.gd._process", 0)) + Time.get_ticks_usec() - __t

func _prof_process(_delta: float) -> void:
	if sim == null or sim.grid == null:
		return
	# A release outside the window (or a focus loss) can skip the matching
	# _unhandled_input release, leaving a drag half-open. Finish it here.
	if _drag_kind != "" and not _finger.is_finite() and not _debug_hold_drag and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_release(_drag_to)
	hover_cell = _mouse_cell()
	var world = get_parent()
	if world != null:
		var mv = world.map_view
		if mv != null:
			mv.hover_cell = hover_cell
			mv.show_grid = selected != "" and not sim.ended
	if not _touch_mode or _finger.is_finite() or mouse_override.is_finite():
		_update_ghost(_delta)
	queue_redraw()

## The organ ghost glides toward the snapped footprint and ticks when it settles on a new cell;
## a soft hover sound marks the moment the spot turns valid or invalid.
func _update_ghost(delta: float) -> void:
	var organ_sel: bool = selected != "" and selected != "remove" and not (selected in VESSEL_KINDS) and _drag_kind == ""
	if not organ_sel or Defs.organ(selected).is_empty():
		_ghost_item = ""
		_ghost_pos = Vector2.INF
		return
	var at: Vector2i = _organ_anchor(selected, _mouse_pos())
	var reason: String = sim.can_place_organ(selected, at)
	var size: Array = Defs.organ(selected).get("size", [1, 1])
	var target: Vector2 = (Vector2(at) + Vector2(float(size[0]), float(size[1])) * 0.5) * Grid.CELL
	var now: float = Time.get_ticks_msec() / 1000.0
	if _ghost_item != selected or not _ghost_pos.is_finite() or UIMotion.reduced():
		_ghost_pos = target
	else:
		if at != _ghost_at:
			_ghost_tick = now
			if (reason == "") != (_ghost_reason == ""):
				Audio.play_sfx("hover")
		_ghost_pos = _ghost_pos.lerp(target, clampf(delta * 22.0, 0.0, 1.0))
	_ghost_item = selected
	_ghost_at = at
	_ghost_reason = reason

func _draw() -> void:
	if not Sim.PROFILE:
		_prof_draw()
		return
	var __t := Time.get_ticks_usec()
	_prof_draw()
	Sim.prof["  frame:build_tool.gd._draw"] = int(Sim.prof.get("  frame:build_tool.gd._draw", 0)) + Time.get_ticks_usec() - __t

func _prof_draw() -> void:
	touch_labels.clear()
	touch_ink = UITheme.TEXT
	if selected == "" and sim != null and sim.grid != null and not sim.ended and sim.grid.in_bounds(pinned_vessel) \
			and sim.grid.get_vessel(pinned_vessel) != Grid.V_NONE:
		var center := Grid.cell_center(pinned_vessel)
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				var tip := center + Vector2(sx, sy) * 17.5
				var line := PackedVector2Array([tip - Vector2(sx * 11, 0), tip, tip - Vector2(0, sy * 11)])
				draw_polyline(line, Color(0.02, 0.07, 0.18, 0.83), 4.5, true)
				draw_polyline(line, ArkArt.AQUA, 2.4, true)
	if _touch_mode and not _finger.is_finite() and not mouse_override.is_finite():
		return
	if sim == null or sim.grid == null or sim.ended:
		return
	if _font == null:
		_font = ThemeDB.fallback_font
	var font: Font = _font
	if _drag_kind == "paint":
		_draw_paint_preview(font)
	elif selected == "remove" or _drag_kind == "remove":
		_draw_remove_preview(font)
	elif selected in VESSEL_KINDS or _drag_kind == "vessel":
		_draw_vessel_preview(font)
	elif selected != "":
		_draw_organ_preview(font)

func _draw_organ_preview(font: Font) -> void:
	var d: Dictionary = Defs.organ(selected)
	if d.is_empty():
		return
	var mouse: Vector2 = _mouse_pos()
	var at: Vector2i = _organ_anchor(selected, mouse)
	var reason: String = sim.can_place_organ(selected, at)
	var good: bool = reason == ""
	var col: Color = Defs.color(d)
	var size: Array = d.get("size", [1, 1])
	var sx: int = int(size[0])
	var sy: int = int(size[1])
	var rect := Rect2(Vector2(float(at.x), float(at.y)) * Grid.CELL,
			Vector2(float(sx), float(sy)) * Grid.CELL)
	# Faint circles of the same kind already on the map, so gaps are visible.
	var role: String = str(d.get("role", ""))
	var cure: float = _cure_cells(d)
	if role == "turret_aoe" or role == "turret_ranged":
		_draw_coverage("range", ["turret_aoe", "turret_ranged"])
	elif cure > 0.0:
		# lymph node / spleen: the rings in which existing curers already clean organs
		_draw_coverage("cure_radius", [], "filter_radius")
	elif Defs.num(d, "repair_radius", 0.0) > 0.0:
		_draw_coverage("repair_radius", [])
	# Soft translucent footprint in the organ colour; red-tinted when invalid.
	var fill: Color = col if good else UITheme.BAD
	var outline: Color = UITheme.GOOD if good else UITheme.BAD
	_draw_round_rect(rect.grow(-1.0), 12.0, Color(fill.r, fill.g, fill.b, 0.14))
	_draw_round_rect_outline(rect.grow(-1.0), 12.0, Color(outline.r, outline.g, outline.b, 0.85), 2.0)
	if cure > 0.0:
		_draw_cure_preview(at, rect, cure, good)
	_draw_ghost_sprite(d, rect, good)
	# Range / influence circle in cells (turrets, nerve nodes).
	var cells: float = Defs.num(d, "range", 0.0)
	if cells <= 0.0:
		cells = Defs.num(d, "radius", 0.0)
	if cells > 0.0:
		draw_arc(rect.get_center(), cells * Grid.CELL, 0.0, TAU, 64,
				Color(outline.r, outline.g, outline.b, 0.35), 2.0, true)
	# Blood ports: glowing green dots on every adjacent conducting vessel.
	if Defs.num(d, "flow", 0.0) > 0.0:
		var probe := Organ.new()
		probe.setup(-1, selected, d, at)
		var ports: int = 0
		for c in probe.border_cells():
			if sim.grid.conducts(c):
				ports += 1
				var p: Vector2 = Grid.cell_center(c)
				draw_circle(p, 8.0, Color(UITheme.GOOD.r, UITheme.GOOD.g, UITheme.GOOD.b, 0.16))
				draw_circle(p, 4.0, Color(UITheme.GOOD.r, UITheme.GOOD.g, UITheme.GOOD.b, 0.55))
				draw_circle(p, 2.0, Color(1.0, 1.0, 1.0, 0.9))
		if ports == 0:
			_draw_labels(rect.position + Vector2(4.0, rect.size.y + 8.0),
					[Loc.t("B_NO_CONNECTION")], font, UITheme.AMBER)
	# Neighbour synergy: tell the player when this spot earns a bonus
	var syn: float = sim.synergy_preview(selected, at)
	if syn > 0.0 and good:
		_draw_labels(rect.position + Vector2(4.0, -40.0), [Loc.t("B_SYNERGY", [int(round(syn * 100.0))])], font, UITheme.AMBER)
		for n in sim.neighbours_of(_probe_at(selected, at)):
			draw_line(rect.get_center(), n.center(), Color(1.0, 0.85, 0.4, 0.55), 2.0, true)
	# Cost label with a small biomass dot, plus the reason when invalid.
	_draw_cost(mouse + Vector2(18.0, -14.0), int(sim.organ_cost(selected)), font,
			UITheme.TEXT if good else UITheme.BAD)
	if not good:
		_draw_labels(mouse + Vector2(18.0, 4.0), [Loc.t(reason)], font, UITheme.BAD)

## The organ's real sprite, translucent, gliding after the cursor with a slow breath; pink when
## the spot is invalid. Membranes (no sprite) keep just the footprint.
func _draw_ghost_sprite(d: Dictionary, rect: Rect2, good: bool) -> void:
	var ol = _organ_layer()
	if ol == null:
		return
	var tex: Texture2D = ol.texture_for(selected)
	if tex == null:
		return
	var center: Vector2 = _ghost_pos if _ghost_pos.is_finite() else rect.get_center()
	var s := 1.0
	if not UIMotion.reduced():
		var now: float = Time.get_ticks_msec() / 1000.0
		s = 1.0 + 0.03 * sin(now * 3.0)
		var tk: float = now - _ghost_tick
		if tk < 0.16:
			s *= 1.0 + 0.05 * sin(PI * tk / 0.16)
	var sz: Vector2 = rect.size
	var pad: Vector2 = sz * 0.12
	var mod := Color(1, 1, 1, 0.55) if good else Color(1.0, 0.55, 0.6, 0.45)
	if d.has("tint"):
		mod *= Color.from_string(str(d["tint"]), Color.WHITE)
	draw_set_transform(center, 0.0, Vector2.ONE * s)
	draw_texture_rect(tex, Rect2(-sz * 0.5 - pad, sz + pad * 2.0), false, mod)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

func _probe_at(def_id: String, at: Vector2i) -> Organ:
	var probe := Organ.new()
	probe.setup(-1, def_id, Defs.organ(def_id), at)
	return probe

## Cells within which a lymph node / spleen cleans infected organs: its cure_radius, or its
## filter_radius for a def that has none.
func _cure_cells(d: Dictionary) -> float:
	var r: float = Defs.num(d, "cure_radius", 0.0)
	if r <= 0.0:
		r = Defs.num(d, "filter_radius", 0.0)
	return r

const CURE_MINT := Color(0.56, 1.0, 0.82)

## Placing a lymph node / spleen: its own cure ring (a faint mint disc with a mint edge) and a
## mint ring on every organ the ring reaches, so the player sees which organs it will clean.
func _draw_cure_preview(at: Vector2i, rect: Rect2, cells: float, good: bool) -> void:
	var c: Vector2 = rect.get_center()
	var rad: float = cells * Grid.CELL
	var tint: Color = CURE_MINT if good else UITheme.BAD
	draw_circle(c, rad, Color(tint.r, tint.g, tint.b, 0.07))
	draw_arc(c, rad, 0.0, TAU, 72, Color(tint.r, tint.g, tint.b, 0.6), 2.0, true)
	if not good:
		return
	var probe: Organ = _probe_at(selected, at)
	var blood = sim.blood
	var use_sim: bool = blood != null and blood.has_method("cure_reaches") and Defs.num(probe.def, "organ_cure", 0.0) > 0.0
	for o in sim.organs:
		if o == null or o.has_role("wall") or o.has_role("lymph") or o.has_role("spleen"):
			continue
		var reached: bool
		if use_sim:
			reached = bool(blood.call("cure_reaches", probe, o))
		else:
			var body: Rect2 = o.rect().grow(-Grid.CELL * 0.25)
			var near := Vector2(clampf(c.x, body.position.x, body.end.x), clampf(c.y, body.position.y, body.end.y))
			reached = near.distance_to(c) <= rad
		if not reached:
			continue
		var orad: float = maxf(o.rect().size.x, o.rect().size.y) * 0.56
		var ia: float = 0.85 if o.infection > 0.05 else 0.5
		draw_arc(o.center(), orad, 0.0, TAU, 40, Color(CURE_MINT.r, CURE_MINT.g, CURE_MINT.b, ia), 2.0, true)

## Thin 25%-alpha circles of existing organs matching `key` (or a list of roles). With a
## `fallback` key, organs without `key` use that one instead.
func _draw_coverage(key: String, roles: Array, fallback: String = "") -> void:
	for o in sim.organs:
		var r: float
		if roles.is_empty():
			r = o.num(key, 0.0)
		elif roles.has(str(o.def.get("role", ""))):
			r = o.num(key, 0.0)
		else:
			continue
		if r <= 0.0 and fallback != "":
			r = o.num(fallback, 0.0)
		if r <= 0.0:
			continue
		var c: Color = Defs.color(o.def)
		draw_arc(o.center(), r * Grid.CELL, 0.0, TAU, 48,
				Color(c.r, c.g, c.b, 0.25), 1.5, true)

func _draw_vessel_preview(font: Font) -> void:
	var start: Vector2i = _drag_from if _drag_kind == "vessel" else _mouse_cell()
	var end: Vector2i = _drag_to if _drag_kind == "vessel" else start
	var path: Array[Vector2i] = _lshape(start, end)
	var unit: float = sim.vessel_cost(selected)
	var total: float = 0.0
	var upgrades: int = 0
	for c in path:
		var reason: String = sim.can_place_vessel(c, selected)
		var cur: int = sim.grid.get_vessel(c)
		var part: float = unit
		if cur != Grid.V_NONE:
			part = maxf(0.0, unit - sim.vessel_cost(VesselNetwork.vessel_key(cur)))
		var tint: Color
		if reason == "":
			if part > 0.0 and cur != Grid.V_NONE:
				upgrades += 1
				tint = Color(UITheme.AMBER.r, UITheme.AMBER.g, UITheme.AMBER.b, 0.65)
			else:
				tint = Color(UITheme.PINK.r, UITheme.PINK.g, UITheme.PINK.b, 0.55)
			total += part
		else:
			tint = Color(UITheme.BAD.r, UITheme.BAD.g, UITheme.BAD.b, 0.55)
		var p := Vector2(float(c.x), float(c.y)) * Grid.CELL
		_draw_round_rect(Rect2(p + Vector2(3, 3), Vector2(Grid.CELL - 6, Grid.CELL - 6)), 9.0, tint)
	var mouse: Vector2 = _mouse_pos()
	_draw_cost(mouse + Vector2(18, -14), int(total), font, UITheme.TEXT)
	var labels: Array = [Loc.t("B_CELLS", [path.size()])]
	if upgrades > 0:
		labels.append(Loc.t("B_UPGRADE"))
	_draw_labels(mouse + Vector2(18, 4), labels, font, UITheme.TEXT_DIM)

func _draw_remove_preview(font: Font) -> void:
	var start: Vector2i = _drag_from if _drag_kind == "remove" else _mouse_cell()
	var end: Vector2i = _drag_to if _drag_kind == "remove" else start
	var r: Rect2i = _cell_rect(start, end)
	var px := Rect2(Vector2(float(r.position.x), float(r.position.y)) * Grid.CELL,
			Vector2(float(r.size.x), float(r.size.y)) * Grid.CELL)
	draw_rect(px, Color(UITheme.BAD.r, UITheme.BAD.g, UITheme.BAD.b, 0.22))
	draw_rect(px, Color(UITheme.BAD.r, UITheme.BAD.g, UITheme.BAD.b, 0.9), false, 2.0)
	_draw_labels(px.position + Vector2(4, -20), [Loc.t("B_REMOVE")], font, UITheme.BAD)

func _draw_paint_preview(font: Font) -> void:
	var cells: Array[Vector2i] = _paint_cells()
	var d: Dictionary = Defs.organ(selected)
	var col: Color = Defs.color(d)
	var good_count := 0
	for c in cells:
		var good: bool = sim.can_place_organ(selected, c) == ""
		var tint: Color
		if good:
			tint = Color(col.r, col.g, col.b, 0.5)
			good_count += 1
		else:
			tint = Color(UITheme.BAD.r, UITheme.BAD.g, UITheme.BAD.b, 0.5)
		var p := Vector2(float(c.x), float(c.y)) * Grid.CELL
		_draw_round_rect(Rect2(p + Vector2(3, 3), Vector2(Grid.CELL - 6, Grid.CELL - 6)), 8.0, tint)
	var mouse: Vector2 = _mouse_pos()
	var cost: int = int(sim.organ_cost(selected)) * good_count
	_draw_cost(mouse + Vector2(18, -12), cost, font, UITheme.TEXT)

# ------------------------------------------------------------------ draw helpers

## Filled rounded rectangle as one StyleBoxFlat, so no pixel is covered twice: a translucent
## fill stays even (no darker corner dots or cross where pieces used to overlap).
func _draw_round_rect(r: Rect2, radius: float, color: Color) -> void:
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	var rad: float = clampf(radius, 0.0, minf(r.size.x, r.size.y) * 0.5)
	if _fill_box == null:
		_fill_box = StyleBoxFlat.new()
		_fill_box.anti_aliasing = true
		_fill_box.anti_aliasing_size = 0.75
		_fill_box.corner_detail = 8
	_fill_box.bg_color = color
	_fill_box.set_corner_radius_all(int(round(rad)))
	draw_style_box(_fill_box, r)

## Rounded-rectangle outline centred on the rect's edge, also one StyleBoxFlat (no doubled
## alpha where arcs and straight edges used to meet).
func _draw_round_rect_outline(r: Rect2, radius: float, color: Color, width: float = 2.0) -> void:
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		return
	var rad: float = clampf(radius, 0.0, minf(r.size.x, r.size.y) * 0.5)
	if _line_box == null:
		_line_box = StyleBoxFlat.new()
		_line_box.draw_center = false
		_line_box.anti_aliasing = true
		_line_box.anti_aliasing_size = 0.75
		_line_box.corner_detail = 8
	var bw: int = maxi(1, int(round(width)))
	_line_box.border_color = color
	_line_box.set_border_width_all(bw)
	_line_box.set_corner_radius_all(int(round(rad + float(bw) * 0.5)))
	draw_style_box(_line_box, r.grow(float(bw) * 0.5))

## Cost label: a small biomass-coloured dot followed by the localised cost text.
func _draw_cost(pos: Vector2, amount: int, font: Font, color: Color) -> void:
	if _touch_mode and _finger.is_finite():
		touch_labels.insert(0, Loc.t("B_COST", [amount]))
		if color == UITheme.BAD or amount > sim.biomass:
			touch_ink = UITheme.BAD
		return
	var dot := pos + Vector2(5.0, -4.0)
	draw_circle(dot, 4.0, Color(UITheme.BIOMASS.r, UITheme.BIOMASS.g, UITheme.BIOMASS.b, 0.9))
	draw_arc(dot, 4.0, 0.0, TAU, 16, Color(0.05, 0.03, 0.09, 0.6), 1.0, true)
	_draw_labels(pos + Vector2(14.0, 0.0), [Loc.t("B_COST", [amount])], font, color)

## Small dark shadow under the text keeps it readable on any tissue colour.
func _draw_labels(pos: Vector2, lines: Array, font: Font, color: Color) -> void:
	if _touch_mode and _finger.is_finite():
		touch_labels.append_array(PackedStringArray(lines))
		if color == UITheme.BAD or color == UITheme.AMBER:
			touch_ink = color
		return
	var y: float = 0.0
	for item in lines:
		var txt: String = str(item)
		draw_string(font, pos + Vector2(1, y + 1), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
				Color(0.05, 0.03, 0.09, 0.9))
		draw_string(font, pos + Vector2(0, y), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, color)
		y += 17.0
