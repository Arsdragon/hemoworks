extends Button
## Fit just the playable tissue, leaving the controls around the camera's
## view. This is a live zoom, not a second map or pause. Moving or zooming
## by hand always takes control back, including mid-transition.

const DURATION := 0.30
var _hud
var _cam
var _sim: Sim
var _saved := Vector3.ZERO
var _active := false
var _last := Vector3.ZERO
var _start := Vector3.ZERO
var _end := Vector3.ZERO
var _elapsed := DURATION


func setup(hud, world, offset: Vector2, dimensions: Vector2) -> void:
	name = "FitWard"
	_hud = hud
	_cam = world.camera
	_sim = world.sim
	position = offset
	size = dimensions
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	mouse_force_pass_scroll_events = false
	focus_mode = Control.FOCUS_NONE
	pressed.connect(toggle_view)
	Loc.language_changed.connect(_label)
	get_viewport().size_changed.connect(_resize, CONNECT_DEFERRED)
	_label()
	set_process(false)


func _label() -> void:
	var hint := Loc.t("SCAN_RESTORE_VIEW" if _active else "SCAN_OVERVIEW")
	tooltip_text = hint + ("" if _hud.touch != null else "  ·  End")
	accessibility_name = hint
	LivingRim.inset(self, UITheme.AMBER if _active else UITheme.ACCENT)
	queue_redraw()


func _draw() -> void:
	var mid := size * 0.5
	var radius := minf(mid.x, mid.y) * 0.51
	var tone := UITheme.AMBER if _active else UITheme.ACCENT
	var ink := tone.lightened(0.35 if is_hovered() else 0.09)
	var weight := maxf(2.0, radius * 0.17)
	for d in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		var outer: Vector2 = d * radius
		var point := mid + outer * (0.50 if _active else 1.0)
		var length := outer * (0.60 if _active else -0.57)
		var points := PackedVector2Array([point + Vector2(length.x, 0), point, point + Vector2(0, length.y)])
		draw_polyline(points, ink, weight, true)
	if not _active:
		draw_circle(mid, radius * 0.31, ink, true, -1.0, true)


func _view() -> Vector3:
	return Vector3(_cam.position.x, _cam.position.y, _cam.zoom.x)


func _fit() -> Vector3:
	var g := _sim.grid
	var field := Rect2(_sim.heart.center(), Vector2.ZERO)
	for i in g.tissue.size():
		if g.tissue[i] != Grid.T_VOID:
			field = field.expand(Grid.cell_center(g.cell_of(i)))
	field = field.grow(1.43 * Grid.CELL)
	var screen := get_viewport().get_visible_rect()
	var area := PhoneLayout.usable(get_viewport())
	var tall := _hud.touch != null and PhoneLayout.portrait(screen.size)
	var from := area.position + Vector2(18, 135)
	var to := area.end - Vector2(18, 119)
	var radar: Rect2 = get_parent_control().get_global_rect()
	if tall:
		from.y = maxf(area.position.y + 35.0, _hud._target_top + 18.0)
		to.y = radar.position.y - 20.0
	else:
		from.x = radar.end.x + 14.0
		if _hud._inspector_panel.visible or _hud.touch == null:
			to.x -= _hud._inspector_panel.size.x + 13.0
		if _hud._goal_panel.visible:
			from.y = maxf(from.y, _hud._goal_panel.get_global_rect().end.y + 12.0)
	var extent := (to - from).max(Vector2(150, 150))
	var z := clampf(minf(extent.x / field.size.x, extent.y / field.size.y), _cam.ZOOM_MIN, _cam.ZOOM_MAX)
	var center := field.get_center() + (screen.get_center() - (from + to) * 0.5) / z
	return Vector3(center.x, center.y, z)


func toggle_view() -> void:
	if _sim.ended or not is_visible_in_tree() or _hud.is_menu_open() or _hud._evo_open():
		return
	if not _active:
		_saved = _view()
	_active = not _active
	_label()
	_move(_fit() if _active else _saved)
	Audio.play_sfx("click")


func _move(view: Vector3) -> void:
	_start = _view()
	_end = view
	_elapsed = DURATION if UIMotion.reduced() else 0.0
	_apply(_end if _elapsed >= DURATION else _start)
	set_process(_active or _elapsed < DURATION)


func _apply(view: Vector3) -> void:
	_cam.zoom = Vector2.ONE * view.z
	_cam.focus_world(Vector2(view.x, view.y))
	_last = _view()


func _resize() -> void:
	if not _active:
		return
	# Let the portrait controls settle first.
	await get_tree().process_frame
	if _active and is_inside_tree() and is_instance_valid(_cam) and _view().is_equal_approx(_last):
		_elapsed = DURATION
		_apply(_fit())


func _process(delta: float) -> void:
	if not _view().is_equal_approx(_last):
		_active = false
		_label()
		set_process(false)
		return
	if _elapsed < DURATION:
		_elapsed = minf(_elapsed + delta, DURATION)
		if UIMotion.reduced():
			_elapsed = DURATION
		_apply(_start.lerp(_end, smoothstep(0.0, DURATION, _elapsed)))
		if _elapsed >= DURATION and not _active:
			set_process(false)
