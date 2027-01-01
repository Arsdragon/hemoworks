extends TextureRect
## A single isolated, on-demand 3D viewport. No 3D resources stay in the battle.
const SHELL := preload("res://shaders/specimen_shell.gdshader")
const DYE := preload("res://shaders/specimen.gdshader")
const PATH := "res://assets/models/%s.glb"
const MIN_ZOOM := 0.72
const MAX_ZOOM := 2.65
var port: SubViewport
var camera: Camera3D
var pivot: Node3D
var specimen: Node3D
var player: AnimationPlayer
var zoom := 1.0
var length := 1.0
var elapsed := 0.0
var playing := false
var _turn := Basis.IDENTITY
var _pointers: Dictionary = {}
var _mouse := false
var framing := Vector2.ZERO
var _enemy := false
var _acc := 0.0
var _shell := ShaderMaterial.new()
var _outer: Array[Dictionary] = []
var study_surfaces := 0
var isolated := false

func _ready() -> void:
	_shell.shader = SHELL
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_DRAG
	mouse_force_pass_scroll_events = false
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	port = SubViewport.new()
	port.own_world_3d = true
	port.transparent_bg = true
	port.gui_disable_input = true
	port.render_target_update_mode = SubViewport.UPDATE_DISABLED
	port.size = Vector2i(640,640) if TouchGestures.enabled() else Vector2i(800,800)
	if not TouchGestures.enabled() and not OS.has_feature("web"):
		port.msaa_3d = Viewport.MSAA_2X
	add_child(port)
	camera = Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.position = Vector3(0.0,0.0,4.0)
	camera.near = 0.05
	camera.far = 12.0
	port.add_child(camera)
	camera.current = true
	pivot = Node3D.new()
	port.add_child(pivot)
	focus_exited.connect(cancel_drag)
	get_viewport().size_changed.connect(cancel_drag)

func show_specimen(id: String, foe: bool, play: bool) -> bool:
	cancel_drag()
	_outer.clear()
	study_surfaces = 0
	if is_instance_valid(specimen):
		pivot.remove_child(specimen)
		specimen.free()
	_enemy = foe
	player = null
	elapsed = 0.0
	length = 1.0
	playing = false
	_acc = 0.0
	var path: String = PATH % id
	var source := load(path) as PackedScene if ResourceLoader.exists(path) else null
	if source == null:
		texture = ArkArt.icon(id)
		return false
	specimen = source.instantiate() as Node3D
	pivot.add_child(specimen)
	for child in specimen.find_children("*","MeshInstance3D",true,false):
		var obj := child as MeshInstance3D
		obj.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for slot in obj.mesh.get_surface_count():
			var src := obj.mesh.surface_get_material(slot) as BaseMaterial3D
			if src == null:
				continue
			# Explicitly read COLOR_0 on every surface, including material index zero.
			var mat := ShaderMaterial.new()
			mat.shader = DYE
			var glow := src.emission.srgb_to_linear() * src.emission_energy_multiplier if src.emission_enabled else Color.BLACK
			mat.set_shader_parameter("light_tint", Vector3(glow.r,glow.g,glow.b))
			mat.set_shader_parameter("gloss",clampf(1.28-2.0*src.roughness,0.15,1.0))
			mat.set_shader_parameter("metal",src.metallic)
			obj.set_surface_override_material(slot,mat)
			if src.resource_name.ends_with("_study"):
				study_surfaces += 1
			else:
				_outer.append({"obj":obj, "slot":slot, "paint":mat})
	set_isolated(isolated)
	var animations := specimen.find_children("*","AnimationPlayer",true,false)
	if not animations.is_empty():
		player = animations[0] as AnimationPlayer
		if player.has_animation("Life"):
			length = maxf(0.01,player.get_animation("Life").length)
			player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
			player.play("Life")
			player.seek(0.0,true)
			playing = play
	texture = port.get_texture()
	reset_pose()
	return true

func set_isolated(on: bool) -> void:
	isolated = on and study_surfaces > 0
	for entry in _outer:
		var obj: MeshInstance3D = entry.obj
		obj.set_surface_override_material(entry.slot,_shell if isolated else entry.paint)
	redraw_model()

func _process(delta: float) -> void:
	if playing and is_visible_in_tree() and player != null:
		_acc += delta
		if _acc >= 1.0 / 30.0:
			seek_seconds(fposmod(elapsed + _acc,length))
			_acc = 0.0

func seek_seconds(t: float) -> void:
	elapsed = clampf(t,0.0,length)
	if player != null:
		player.seek(elapsed,true)
	redraw_model()

func reset_pose(top: bool = false) -> void:
	_turn = Basis(Vector3.RIGHT, PI*0.5)
	if not top:
		_turn = Basis(Vector3.UP, -0.46 if _enemy else -0.31) * Basis(Vector3.RIGHT, -0.66 if _enemy else -0.44) * _turn
	pivot.basis = _turn
	magnify(1.0)

func _local_point(p: Vector2) -> Vector2:
	# The viewport is square and centred inside a wider TextureRect.
	return (p-size*.5) * (2.0/maxf(1.0,minf(size.x,size.y)))

func magnify(amount: float, old_point := Vector2.ZERO, new_point := Vector2.ZERO) -> void:
	var before: float = zoom
	zoom = clampf(amount,MIN_ZOOM,MAX_ZOOM)
	camera.size = 2.78 / zoom
	# Keep the point between the fingers fixed on the object as they move.
	# Clamp travel to the cropped area and recenter on zooming out.
	var extent := Vector2.ONE*maxf(0.0,zoom-1.0)*.82
	framing = (new_point+(framing-old_point)*(zoom/before)).clamp(-extent,extent)
	camera.position = Vector3(-framing.x*camera.size*.5,framing.y*camera.size*.5,4.0)
	redraw_model()

func redraw_model() -> void:
	if port != null:
		port.render_target_update_mode = SubViewport.UPDATE_ONCE

func rotate_by(delta: Vector2) -> void:
	var factor := TAU/maxf(200.0,minf(size.x,size.y)*1.46)
	_turn = (Basis(Vector3.UP,delta.x*factor)*Basis(Vector3.RIGHT,delta.y*factor)*_turn).orthonormalized()
	pivot.basis = _turn
	redraw_model()

func cancel_drag() -> void:
	_pointers.clear()
	_mouse = false

func _span() -> float:
	var fingers: Array = _pointers.values()
	return maxf(0.1,Vector2(fingers[0]).distance_to(fingers[1]))

func _midpoint() -> Vector2:
	var fingers: Array = _pointers.values()
	return _local_point((Vector2(fingers[0])+Vector2(fingers[1]))*.5)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var finger := event as InputEventScreenTouch
		if finger.pressed:
			if _pointers.size() < 2:
				_pointers[finger.index] = finger.position
		else:
			_pointers.erase(finger.index)
	elif event is InputEventScreenDrag:
		var drag := event as InputEventScreenDrag
		if not _pointers.has(drag.index):
			return
		var distance := _span() if _pointers.size()>1 else 0.0
		var old_point := _midpoint() if distance > 0 else Vector2.ZERO
		var from: Vector2 = _pointers[drag.index]
		_pointers[drag.index] = drag.position
		if distance > 0.0:
			magnify(zoom*_span()/distance,old_point,_midpoint())
		else:
			rotate_by(drag.position-from)
	elif event is InputEventMouseButton and event.device != InputEvent.DEVICE_ID_EMULATION:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_mouse = mb.pressed
		elif mb.pressed:
			var at := _local_point(mb.position)
			if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
				magnify(zoom*1.115,at,at)
			elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				magnify(zoom/1.115,at,at)
	elif event is InputEventMouseMotion and event.device != InputEvent.DEVICE_ID_EMULATION and _mouse:
		var mm := event as InputEventMouseMotion
		if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
			if mm.shift_pressed and zoom > 1.0:
				magnify(zoom,_local_point(mm.position-mm.relative),_local_point(mm.position))
			else:
				rotate_by(mm.relative)
		else:
			_mouse = false
	elif event is InputEventMagnifyGesture:
		var gesture := event as InputEventMagnifyGesture
		var point := _local_point(gesture.position)
		magnify(zoom*gesture.factor,point,point)
	accept_event()
