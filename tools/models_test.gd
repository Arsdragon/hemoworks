extends "res://tools/touch_test.gd"
## Runs in an isolated profile. The same file can also run with an actual
## GLES renderer for a pixel-level check, including the paused 3D viewport.
const SIZES := [Vector2i(610, 1280), Vector2i(1280, 610)]
var _render := false


func _run() -> void:
	if OS.get_environment("HEMOWORKS_QA") != "1" or not "--touch" in OS.get_cmdline_user_args():
		quit(2)
		return
	_render = DisplayServer.get_name() != "headless"
	game = root.get_node("Game")
	var lab_class = load("res://scripts/ui/model_lab.gd")
	_check(lab_class.ORDER.size() == 28 and not lab_class.available("invalid"), "catalogue")
	for lang in ["ru", "en"]:
		game.set_setting("lang", lang)
		game.set_setting("reduced_motion", lang == "en")
		var menu = load("res://scenes/main.tscn").instantiate()
		root.add_child(menu)
		current_scene = menu
		await _step(3)
		menu._open_codex("heart")
		await _step(4)
		var book = menu._center.get_child(0)
		var lab = book._lab
		_check(lab != null and lab.stage.playing == (lang == "ru"), "initial speed respects motion settings")
		lab._freeze()
		for size in SIZES:
			root.size = size
			await _step(4)
			for i in lab.ORDER.size():
				lab.choose(i)
				await _step(1)
				await _model(lab)
		await _key(KEY_ESCAPE)
		_check(book._lab == null and menu._panel_open, "close just the lab")
		await _key(KEY_M)
		_check(book._lab != null, "model keyboard shortcut")
		if book._lab != null:
			await _button(book._lab._back)
		_check(book._lab == null and menu._panel_open, "back to codex")
		menu.queue_free()
		await _step(4)
	game.set_setting("reduced_motion", false)
	await _load(2)
	await _field()
	current_scene.queue_free()
	await _step(6)
	print("MODELS ", passed, "/", checks, " passed")
	load("res://scripts/ui/ark_shutdown.gd").request(self, 0 if passed == checks else 1)


func _model(lab) -> void:
	var scene = lab.stage
	var id: String = lab.ORDER[lab.current]
	_check(lab.available(id) and lab._cards[3].get_child(0).texture != null, id + " model and preview")
	_check(not lab._title.text.is_empty() and not lab._body.text.is_empty() and not lab._tip.text.begins_with("LAB_"), id + " localized text")
	_check(scene.pivot.get_child_count() == 1 and scene.player != null and scene.player.has_animation("Life"), id + " single animated GLB")
	_check(scene.study_surfaces > 0 and not scene._outer.is_empty() and lab._isolate.visible, id + " separate layer")
	_check(lab._tip_title.get_minimum_size().x < lab._isolate.position.x - lab._tip_title.position.x, id + " study label fits")
	var trace = lab._trace
	_check(trace.samples.size() == roundi(scene.length * 24.0) + 1, id + " trace matches clip")
	if trace.samples.size() > 2:
		_check(trace.samples[0].distance_to(trace.samples[-1]) < .001, id + " trace closure")
		var moved := Vector2.ZERO
		for sample: Vector2 in trace.samples:
			moved = moved.max((sample - trace.samples[0]).abs())
		_check(minf(moved.x, moved.y) > 0.1, id + " both shape tracks vary")
		_check(lab._phase.get_minimum_size().x + 30.0 < trace._chart.position.x and
				lab._time.get_minimum_size().x + 30.0 < trace.size.x - trace._chart.end.x, id + " chart fits labels")
	var sound := load(lab._voice_path) as AudioStreamWAV
	_check(sound != null and sound.loop_mode == AudioStreamWAV.LOOP_FORWARD, id + " Sound loop")
	if sound != null:
		_check(is_equal_approx(sound.get_length(), scene.length) and sound.mix_rate == 24000, id + " synced sound")
		_check(sound.loop_begin == 0 and sound.loop_end == roundi(scene.length * 24000.0) - 1, id + " sample boundaries")
	_check(lab._listen.position.x + lab._listen.size.x <= lab._number.position.x and
			lab._brand.position.x + lab._brand.get_minimum_size().x <= lab._listen.position.x, id + " sound button fits")
	_check(scene.length >= .74 and scene.length <= 3.51, id + " correct clip period")
	_check(not scene.playing and scene.elapsed == 0.0, id + " retain pause across models")
	for pair in [[lab._title, lab._role], [lab._body, lab._tip_title], [lab._tip, lab._phase], [lab._guide, lab._cards[0]]]:
		var label: Label = pair[0]
		_check(label.position.y + label.get_minimum_size().y <= pair[1].position.y, id + " text bounds " + label.text)
	for control in [lab._back, lab._listen, lab._slider, lab._arrows[0], lab._arrows[1], lab._reset, lab._play]:
		_check(root.get_visible_rect().grow(1.0).encloses(control.get_global_rect()), id + " inside " + str(root.size))
	if _render:
		await RenderingServer.frame_post_draw
		var image: Image = scene.port.get_texture().get_image()
		var area := image.get_used_rect()
		_check(area.size.length() > 200.0 and Rect2i(1,1,image.get_width()-2,image.get_height()-2).encloses(area), id + " visible and framed")
		lab._slider.value = .48
		await _step()
		await RenderingServer.frame_post_draw
		var second: Image = scene.port.get_texture().get_image()
		_check(image.get_data() != second.get_data(), id + " moving")
		lab._show_layer()
		await _step()
		await RenderingServer.frame_post_draw
		var focus: Image = scene.port.get_texture().get_image()
		_check(focus.get_data() != second.get_data() and focus.get_used_rect().has_area(), id + " isolated at the same phase")
		lab._show_layer()


func _field() -> void:
	var ambience = hud.get_node_or_null("OrganismSound")
	_check(ambience != null and ambience.bus == &"SFX", "one current on the effects bus")
	if ambience != null:
		game.set_setting("mute_current", false)
		await _step(3)
		_check(ambience.playing and ambience.stream.loop and is_equal_approx(ambience.stream.get_length(), 24.0), "current loops")
		game.set_setting("mute_current", true)
		await _step(15)
		_check(not ambience.playing and not bool(game.settings.get("classic_sprites", false)), "current mutes independently")
		game.set_setting("mute_current", false)
		await _step(4)
		_check(ambience.playing, "current resumes")
	var enemy = w.enemies.spawn("spore_mite", s.heart.center()+Vector2(70,23))
	enemy.elite = "armored"
	for classic in [true, false]:
		game.set_setting("classic_sprites", classic)
		await _step(4)
		var directory := "sprites/" if classic else "sculpt/"
		var heart: Texture2D = w.organ_layer.texture_for("heart")
		if classic:
			_check(heart.resource_path.contains(directory) and enemy.cycle == null, "classic art")
		else:
			_check(heart is AtlasTexture and heart.atlas.resource_path.ends_with("/motion/heart.png"), "heart has a field strip")
			_check(enemy.cycle != null and enemy.cycle.id == "mite_armor", "armored gait after restore")
		_check(enemy.sprite.resource_path.contains(directory+"mite_armor.png") or
			(classic and enemy.sprite.resource_path.contains("/mite_armor.png")), "elite art "+directory)
		_check(enemy.flash_tex != null, "elite silhouette")
	await _cycles(enemy)
	hud.pin_cell(s.heart.cell)
	await _step(4)
	var button = _action(hud._inspector_content, "model:heart")
	_check(button != null, "heart inspector")
	if button == null:
		return
	await _button(button)
	_check(hud._lab != null and paused and hud.is_menu_open(), "pause for study")
	if hud._lab == null:
		return
	var lab = hud._lab
	var stage = lab.stage
	await _key(KEY_SPACE)
	_check(not stage.playing, "toggle")
	_check(not lab._voice.playing and lab._voice.stream == null, "lab sound opt-in")
	await _button(lab._listen)
	_check(lab._voice.playing and stage.playing and lab._voice.bus == &"SFX", "listen to heart")
	_check(lab._voice.stream.resource_path.ends_with("/lab/heart.wav"), "heart audio")
	lab._notification(MainLoop.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(not lab._voice.playing, "silence while backgrounded")
	lab._notification(MainLoop.NOTIFICATION_APPLICATION_FOCUS_IN)
	_check(lab._voice.playing, "resume on focus")
	await _key(KEY_SPACE)
	_check(not lab._voice.playing and not stage.playing, "sound follows pause")
	await _key(KEY_F)
	_check(stage.isolated, "isolate")
	await _key(KEY_LEFT)
	_check(lab.current == 27 and stage.isolated, "wrap left retains isolation")
	_check(lab._listening and lab._voice.stream == null, "release previous clip")
	await _key(KEY_SPACE)
	_check(lab._voice.playing and lab._voice.stream.resource_path.ends_with("/lab/mite_regen.wav"), "audition next sample")
	lab._slider.value = .4
	_check(not lab._voice.playing and not stage.playing, "silent scrub")
	await _key(KEY_S)
	_check(not lab._listening, "keyboard mute")
	await _button(lab._isolate)
	_check(not stage.isolated,"toggle all parts")
	await _button(lab._arrows[1])
	_check(lab.current == 0, "wrap right")
	await _key(KEY_COMMA)
	_check(is_equal_approx(stage.elapsed, stage.length - 1.0 / 24.0) and not stage.playing, "previous native frame")
	await _key(KEY_PERIOD)
	_check(is_zero_approx(stage.elapsed) and is_zero_approx(lab._trace.phase), "frame wrap and live trace")
	var prior: Basis = stage.pivot.basis
	var mid: Vector2 = stage.get_global_rect().get_center()
	var camera: Vector2 = w.camera.position
	_touch(0,mid,true)
	_drag(0,mid+Vector2(87,16))
	_check(not prior.is_equal_approx(stage.pivot.basis), "rotate on one finger")
	_touch(1,mid-Vector2(35,0),true)
	_drag(1,mid-Vector2(135,0))
	_check(stage.zoom > 1.37, "pinch")
	_check(stage.framing.length() > 0.02 and absf(stage.camera.position.x)>0.01, "two-finger framing")
	var pan: Vector2 = stage.framing
	_drag(0,mid+Vector2(87,54))
	_drag(1,mid-Vector2(135,-38))
	_check(stage.framing.y > pan.y and stage.pivot.basis.is_equal_approx(stage._turn), "pan enlarged specimen")
	_touch(0,mid+Vector2(87,16),false)
	_touch(1,mid-Vector2(135,0),false)
	var crop: Vector2 = stage.framing
	var zoom: float = stage.zoom
	var orientation: Basis = stage.pivot.basis
	root.size = SIZES[0]
	await _step(6)
	_check(stage.framing.is_equal_approx(crop) and is_equal_approx(stage.zoom,zoom) and stage.pivot.basis.is_equal_approx(orientation), "preserve detail through orientation")
	root.size = SIZES[1]
	await _step(6)
	await _button(lab._top)
	_check(is_equal_approx(stage.zoom,1.0) and camera == w.camera.position and stage.framing.is_zero_approx(), "field stays still")
	lab._slider.value = .64
	_touch(0,mid,true)
	root.size = SIZES[0]
	await _step(8)
	_check(stage._pointers.is_empty() and is_equal_approx(stage.elapsed,stage.length*.64), "orientation keeps frame and ends drag")
	_touch(0,mid,false)
	await _button(lab._back)
	_check(hud._lab == null and not paused and s.paused and not hud.is_menu_open(), "manual pause survives")
	s.paused = false
	var tapped := false
	for i in s.grid.vessel.size():
		if s.grid.vessel[i] == 0:
			continue
		var cell: Vector2i = s.grid.cell_of(i)
		hud.pin_cell(cell)
		await _step(3)
		var kind := str(s.get_cell_info(cell).vessel_kind)
		var b = _action(hud._inspector_content, "model:" + kind)
		if b == null:
			continue
		await _button(b)
		_check(hud._lab != null and hud._lab.ORDER[hud._lab.current] == kind, "vessel identity")
		var at: float = s.time
		await _step(9)
		_check(s.time == at, "no simulation in viewer")
		await _key(KEY_ESCAPE)
		_check(hud._lab == null and not paused and not s.paused, "resume previously running battle")
		tapped = true
		break
	_check(tapped, "vessel inspector")
	var scope = hud.scope
	scope.open()
	scope._select(6)
	await _step(6)
	var wave: int = scope._selected
	var studies: Array = scope._studies
	_check(scope.is_open and paused and not studies.is_empty(), "wave specimens")
	for study in studies:
		await _button(study)
		_check(hud._lab != null and hud._lab.ORDER[hud._lab.current] == study.get_meta("model"), "enemy model from forecast")
		if hud._lab == null:
			break
		await _key(KEY_ESCAPE)
		_check(scope.is_open and scope._selected == wave and paused, "retain selected wave and pause")
	root.size = SIZES[1]
	await _step(6)
	for study in studies:
		_check(root.get_visible_rect().grow(1.0).encloses(study.get_global_rect()),"landscape wave target")
	await _key(KEY_M)
	_check(hud._lab != null, "enemy model from M")
	await _key(KEY_ESCAPE)
	await _button(scope._back)
	_check(not paused and not s.paused and not hud.is_menu_open(), "resume only after both windows close")


func _cycles(enemy) -> void:
	const Types := preload("res://scripts/ui/model_cycle.gd")
	_check(Types.PERIOD.size() == 24, "coverage for field poses")
	for key in Types.PERIOD:
		var cycle := Types.new(key)
		_check(cycle.frames.size() == 16, key + " baked rig")
		if cycle.frames.size() != 16:
			continue
		var first: AtlasTexture = cycle.frames.front()
		var last: AtlasTexture = cycle.frames.back()
		_check(first.atlas == last.atlas and last.region.end == first.atlas.get_size(), key+" sheet bounds")
		_check(cycle.pose(0.0) == cycle.pose(1.0) and cycle.pose(.25) == cycle.frames[4], key+" pose time")
		_check(first.get_width() >= 128 and first.get_image().get_size().x == first.get_width(), key+" single image for outlets")
		if _render:
			var a := first.get_image()
			var b: Image = cycle.pose(.25).get_image()
			_check(a.get_used_rect().has_area() and a.get_data() != b.get_data(),key+" rendered motion")
	if enemy.cycle != null:
		var rest: Texture2D = enemy.cycle.infection(0,0,0)
		_check(rest == enemy.cycle.infection(9,0,0) and rest != enemy.cycle.infection(0,7,0), "step follows distance")
	var strip = hud._field_models._cycles.get("heart")
	if strip != null:
		var before: Texture2D = w.organ_layer.texture_for("heart")
		await _step(6)
		_check(w.organ_layer.texture_for("heart") == before and s.paused, "paused pose")
		var beat: float = s.beat_clock
		s.beat_clock += .25
		await _step(4)
		_check(w.organ_layer.texture_for("heart") != before, "heart matches pulse")
		s.beat_clock = beat
		await _step(4)
		_check(w.organ_layer.texture_for("heart") == before, "restored pulse phase")
	game.set_setting("reduced_motion",true)
	await _step(4)
	_check(hud._field_models._cycles.is_empty() and enemy.cycle == null, "reduced motion frees field strips")
	_check(w.organ_layer.texture_for("heart").resource_path.ends_with("/sculpt/heart.png"), "rest frame without classic mode")
	game.set_setting("reduced_motion",false)
	await _step(4)
	_check(not hud._field_models._cycles.is_empty() and enemy.cycle != null, "restore motion")


func _key(code: int) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.pressed = down
		event.keycode = code
		root.push_input(event,true)
		await _step()


func _action(n: Node, action: String) -> Button:
	if n.get_meta("act", "") == action:
		return n as Button
	for child in n.get_children():
		var result := _action(child, action)
		if result != null:
			return result
	return null
