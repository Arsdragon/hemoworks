extends Camera2D
## World camera: WASD / arrows pan, middle-mouse drag pans, the wheel zooms toward the cursor.
## Starts centered on the heart. The view stays inside the map rect plus a small margin.
## Keyboard panning is ignored while a Control owns keyboard focus (e.g. a text field).

const ZOOM_MIN := 0.35
const ZOOM_MAX := 2.5
const ZOOM_STEP := 1.12
const ZOOM_SMOOTH := 14.0          # how fast the wheel zoom is approached
const PAN_SPEED := 900.0           # pixels per second at zoom 1
const EDGE_BAND := 22.0            # px from the window edge that triggers edge scrolling
const EDGE_SPEED := 640.0
const MAP_MARGIN_CELLS := 6        # how far the camera centre may leave the map

var sim: Sim

var restored := false
var _drag := false
var _shake := 0.0                 # current shake strength in px, decays quickly
var _zoom_target := 1.0
var _zoom_shown := 1.0             # last zoom value we know about (detects external sets)
var _zoom_anchor_world := Vector2.ZERO
var _zoom_anchor_screen := Vector2.ZERO
var _zoom_anchored := false

func setup(s: Sim) -> void:
	sim = s
	s.systems["camera"] = self
	# Leave the shoreline and nearby nutrition in view on a fresh ward.
	# Practice boards, saves and lesson staging each own their own framing.
	var opening := 1.0
	if s.mode in ["campaign", "endless", "sandbox"]:
		var size := get_viewport_rect().size
		opening = clampf(size.x / (float(s.grid.w) * Grid.CELL) * 0.94, 0.64, 0.79)
		if TouchGestures.enabled():
			opening = maxf(opening, 0.72)
	zoom = Vector2.ONE * opening
	_zoom_target = opening
	_zoom_shown = opening
	position = _start_position()
	make_current()

func to_save() -> Dictionary:
	return {"position": [position.x, position.y], "zoom": zoom.x}


func from_save(d: Variant) -> void:
	if not d is Dictionary or not RunFiles.vector(d.get("position"), 2) or not RunFiles.number(d.get("zoom")):
		return
	zoom = Vector2.ONE * clampf(float(d.zoom), ZOOM_MIN, ZOOM_MAX)
	focus_world(Vector2(d.position[0], d.position[1]))
	restored = true


## A radar jump cancels any old wheel anchor or middle drag. Otherwise the
## remaining zoom interpolation would move us back to the old cursor position.
func focus_world(point: Vector2) -> void:
	_drag = false
	_zoom_anchored = false
	_zoom_shown = zoom.x
	_zoom_target = zoom.x
	position = point
	_clamp_to_map()
	force_update_scroll()

## Pinch and translate about the fingers' midpoint in the same step. The
## tissue under the old midpoint stays under the new midpoint even at a limit.
func touch_transform(from: Vector2, to: Vector2, ratio: float) -> void:
	if sim == null or sim.grid == null or zoom.x <= 0.0:
		return
	var center := get_viewport_rect().size * 0.5
	var anchor := position + (from - center) / zoom.x
	var factor := clampf(zoom.x * ratio, ZOOM_MIN, ZOOM_MAX)
	zoom = Vector2.ONE * factor
	focus_world(anchor - (to - center) / factor)

func _start_position() -> Vector2:
	if sim != null and sim.heart != null:
		return sim.heart.center()
	if sim != null and sim.grid != null:
		return Vector2(sim.grid.w, sim.grid.h) * Grid.CELL * 0.5
	return Vector2.ZERO

## Small screen shake (pixels). Ignored with reduced motion.
func shake(amount: float) -> void:
	if Game.settings.get("reduced_motion", false):
		return
	_shake = minf(18.0, maxf(_shake, amount))

func _process(delta: float) -> void:
	if _shake > 0.05:
		_shake = move_toward(_shake, 0.0, delta * 30.0)
		offset = Vector2(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)) * _shake
	elif offset != Vector2.ZERO:
		offset = Vector2.ZERO
	if sim == null or sim.grid == null:
		return
	# a mouse release outside the window would otherwise keep us panning
	if _drag and not Input.is_mouse_button_pressed(MOUSE_BUTTON_MIDDLE):
		_drag = false
	_adopt_external_zoom()
	_pan(delta)
	_edge_scroll(delta)
	_animate_zoom(delta)
	_clamp_to_map()

## Screenshot / debug tools may assign `zoom` directly: treat that as the new target.
func _adopt_external_zoom() -> void:
	var z := zoom.x
	if not is_equal_approx(z, _zoom_shown):
		_zoom_shown = z
		_zoom_target = clampf(z, ZOOM_MIN, ZOOM_MAX)
		_zoom_anchored = false

func _pan(delta: float) -> void:
	var v := Vector2.ZERO
	if not _keys_blocked():
		# physical keys so WASD works on any keyboard layout
		if Input.is_physical_key_pressed(KEY_W):
			v.y -= 1.0
		if Input.is_physical_key_pressed(KEY_S):
			v.y += 1.0
		if Input.is_physical_key_pressed(KEY_A):
			v.x -= 1.0
		if Input.is_physical_key_pressed(KEY_D):
			v.x += 1.0
		v.x += Input.get_axis("ui_left", "ui_right")
		v.y += Input.get_axis("ui_up", "ui_down")
	if v.length_squared() > 1.0:
		v = v.normalized()
	position += v * PAN_SPEED * delta / zoom.x

## Optional convenience: scrolling when the mouse sits near a window edge.
func _edge_scroll(delta: float) -> void:
	if _drag or TouchGestures.enabled() or not bool(Game.settings.get("edge_scroll", false)):
		return
	if get_viewport() == null or get_viewport().gui_get_hovered_control() != null:
		return
	var vp := get_viewport_rect().size
	var m := get_viewport().get_mouse_position()
	if not Rect2(Vector2.ZERO, vp).has_point(m):
		return
	var e := Vector2.ZERO
	if m.x < EDGE_BAND:
		e.x -= 1.0
	elif m.x > vp.x - EDGE_BAND:
		e.x += 1.0
	if m.y < EDGE_BAND:
		e.y -= 1.0
	elif m.y > vp.y - EDGE_BAND:
		e.y += 1.0
	position += e * EDGE_SPEED * delta / zoom.x

func _animate_zoom(delta: float) -> void:
	if is_equal_approx(zoom.x, _zoom_target):
		return
	var z := lerpf(zoom.x, _zoom_target, 1.0 - exp(-delta * ZOOM_SMOOTH))
	if absf(z - _zoom_target) < 0.001:
		z = _zoom_target
	zoom = Vector2(z, z)
	_zoom_shown = z
	# keep the world point that was under the cursor pinned there while we zoom
	if _zoom_anchored:
		var vp := get_viewport_rect().size
		position = _zoom_anchor_world - (_zoom_anchor_screen - vp * 0.5) / z

func _clamp_to_map() -> void:
	var g: Grid = sim.grid
	var m := float(MAP_MARGIN_CELLS * Grid.CELL)
	var lo := Vector2(-m, -m)
	var hi := Vector2(g.w * Grid.CELL + m, g.h * Grid.CELL + m)
	position = position.clamp(lo, hi)

func _keys_blocked() -> bool:
	return get_viewport() != null and get_viewport().gui_get_focus_owner() != null

func _unhandled_input(event: InputEvent) -> void:
	if sim == null:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if mb.pressed:
				var factor := ZOOM_STEP if mb.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / ZOOM_STEP
				_zoom_at(mb.position, factor)
				get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_MIDDLE:
			_drag = mb.pressed
			if mb.pressed:
				get_viewport().set_input_as_handled()
	elif event is InputEventMouseMotion and _drag:
		var mm := event as InputEventMouseMotion
		position -= mm.relative / zoom.x
		get_viewport().set_input_as_handled()

## Zoom one step, keeping the world point under `screen_pos` fixed.
func _zoom_at(screen_pos: Vector2, factor: float) -> void:
	var vp := get_viewport_rect().size
	_zoom_anchor_screen = screen_pos
	_zoom_anchor_world = position + (screen_pos - vp * 0.5) / zoom.x
	_zoom_target = clampf(_zoom_target * factor, ZOOM_MIN, ZOOM_MAX)
	_zoom_anchored = true
