class_name TouchGestures
extends Node
## Native touches are only claimed on unhandled starts, after every Godot
## Control has had its chance. Buttons and scroll containers keep native input.

const SLOP := 12.0
var _hud
var _world
var _tool
var _touches: Dictionary[int, Vector2] = {}
var _start := Vector2.ZERO
var _multi := false
var _moving := false
var lens := preload("res://scripts/ui/inspection_lens.gd").new()

static func enabled() -> bool:
	return OS.has_feature("mobile") or DisplayServer.is_touchscreen_available() \
			or "--touch" in OS.get_cmdline_user_args()

## Keep desktop strings and their key hints intact. Only instructions that
## have a different gesture need a separate translation.
static func phrase(key: String, args: Array = []) -> String:
	if enabled():
		var variant := "TOUCH_" + key
		if Loc.t(variant) != variant:
			return Loc.t(variant, args)
	return Loc.t(key, args)

static func back() -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.keycode = KEY_ESCAPE
		event.physical_keycode = KEY_ESCAPE
		event.pressed = down
		Input.parse_input_event(event)

func setup(hud, world) -> void:
	_hud = hud
	_world = world
	_tool = world.build_tool
	hud._root.add_child(lens)
	hud._root.move_child(lens, 0)
	lens.setup(hud, _tool)
	# A release sent in the old screen coordinates must never complete a
	# stroke after a rotation. Leave the selected tool and real grid intact.
	world.get_viewport().size_changed.connect(cancel)
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Standalone --touch opens the regular menu. The world adds its timed
	# capture helper for every command line flag, even interactive previews.
	if OS.get_cmdline_user_args() == PackedStringArray(["--touch"]):
		_keep_preview_open.call_deferred()

func _keep_preview_open() -> void:
	for child: Node in _world.get_children():
		if child.get_script() != null and child.get_script().resource_path == "res://scripts/world/debug_shot.gd":
			child.set_process(false)
			return

func _blocked() -> bool:
	return _hud == null or get_tree().paused or _hud.sim.ended or _hud.is_menu_open() \
			or _hud._controls_open or _hud._evo_open() or _world.has_node("WardIntro")

func cancel() -> void:
	if is_instance_valid(lens):
		lens.dismiss()
	if _tool != null:
		_tool.touch_cancel()
	_touches.clear()
	_multi = false
	_moving = false

func _process(delta: float) -> void:
	if not _touches.is_empty() and _blocked():
		cancel()
	elif not _multi and _touches.size() == 1:
		lens.update_stroke(delta)

func _notification(what: int) -> void:
	if what in [NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED]:
		cancel()

func _world_at(pos: Vector2) -> Vector2:
	return get_viewport().get_canvas_transform().affine_inverse() * pos

func _unhandled_input(event: InputEvent) -> void:
	# Let controls use emulated mouse, then discard the duplicate field
	# event. Physical mice on an Android tablet can still use the game.
	if event is InputEventMouse and event.device == InputEvent.DEVICE_ID_EMULATION:
		get_viewport().set_input_as_handled()
		return
	if not event is InputEventScreenTouch or not event.pressed or event.canceled or _blocked():
		return
	var i: int = event.index
	var pos: Vector2 = event.position
	if _touches.is_empty():
		_start = pos
		_multi = false
		_moving = false
		_tool.touch_begin(_world_at(pos))
	else:
		_tool.touch_cancel()
		lens.dismiss()
		_multi = true
	_touches[i] = pos
	get_viewport().set_input_as_handled()

func _input(event: InputEvent) -> void:
	if _touches.is_empty() or not (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return
	if _blocked():
		cancel()
		return
	var i: int = event.index
	if not _touches.has(i):
		return
	if event is InputEventScreenDrag:
		_move(i, event.position)
	elif not event.pressed:
		_finish(i, event.position, event.canceled)
	get_viewport().set_input_as_handled()

func _move(i: int, pos: Vector2) -> void:
	var old := _touches[i]
	_touches[i] = pos
	if _multi:
		if _touches.size() == 2:
			var ids := _touches.keys()
			var pivot := _touches[ids[1] if ids[0] == i else ids[0]]
			var ratio := maxf(32.0, pos.distance_to(pivot)) / maxf(32.0, old.distance_to(pivot))
			_world.camera.touch_transform((old + pivot) * 0.5, (pos + pivot) * 0.5, ratio)
		return
	if not _moving and pos.distance_to(_start) >= SLOP:
		_moving = true
		old = _start
	if _tool.selected != "":
		_tool.touch_update(_world_at(pos))
	elif _moving:
		_world.camera.touch_transform(old, pos, 1.0)

func _finish(i: int, pos: Vector2, cancelled: bool) -> void:
	_touches.erase(i)
	if cancelled or _multi or not get_viewport().get_visible_rect().has_point(pos) or _hud.touch.over_ui(pos):
		_tool.touch_cancel()
	elif _tool.selected != "":
		_tool.touch_commit(_world_at(pos))
		_hud.touch.refresh_paused_goal()
	elif not _moving and pos.distance_to(_start) < SLOP:
		if not _hud._jump_to_chevron(pos):
			var c := Grid.world_to_cell(_world_at(pos))
			_tool.hover_cell = c
			if _tool._try_toggle_valve(c):
				_hud.touch.refresh_paused_goal()
			_hud.pin_cell(c)
	if _touches.is_empty():
		cancel()
