extends CanvasLayer
## Modal 3D atlas, shared by the codex and the live inspector.
signal dismissed
const Stage := preload("res://scripts/ui/model_stage.gd")
const ORDER := [
	"heart", "lung", "gut", "liver", "membrane", "mast_cell", "antibody_gland",
	"lymph_node", "nerve_node", "stem_cell", "pump", "macrophage", "complement",
	"spleen", "nk_cell", "vessel", "artery", "valve", "spore_mite", "driller",
	"phage", "spore_mother", "spore_sac", "tumor", "mite_armor", "mite_fast",
	"mite_split", "mite_regen"
]
const INK := Color("#071323")
const WHITE := Color("#f7f8ff")
const LIGHT := Color("#cddcec")
const DIM := Color("#9ebacd")
const MINT := Color("#73fee2")
const PINK := Color("#ff8faa")
const ICE := Color("#91daff")
const MAUVE := Color("#d4afff")
const NUMBER := 7
var stage: Stage
var _trace := preload("res://scripts/ui/model_trace.gd").new()
var current := 0
var _panel: Control
var _field: TextureRect
var _back: Button
var _listen: Button
var _voice := AudioStreamPlayer.new()
var _listening := false
var _in_focus := true
var _voice_path := ""
var _brand: Label
var _number: Label
var _caption: Label
var _title: Label
var _role: Label
var _body: Label
var _tip: Label
var _tip_title: Label
var _isolate: Button
var _guide: Label
var _phase: Label
var _time: Label
var _slider: HSlider
var _play: Button
var _reset: Button
var _top: Button
var _add_zoom: Button
var _sub_zoom: Button
var _arrows: Array[Button] = []
var _cards: Array[Button] = []
var _closing := false
var _touch := false
var _tall := false
var _running := false
var _accent := MINT
var _ring := Rect2()
var _info := Rect2()
var _prev_time := ""
var _shade: ColorRect

static func available(id: String) -> bool:
	return id in ORDER and ResourceLoader.exists(Stage.PATH % id)

static func _definition(id: String) -> Dictionary:
	if id.begins_with("mite_"):
		return {}
	if id in ["vessel","artery","valve"]:
		return Defs.vessel(id)
	return Defs.enemy(id) if Defs.enemies.has(id) else Defs.organ(id)

static func label_for(id: String) -> String:
	if id.begins_with("mite_"):
		return Loc.t("LAB_"+id.to_upper())
	return Loc.field(_definition(id),"name")

func _attach(n: Control) -> void:
	n.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(n)

func _label(text: String, size: int, color: Color, weight: int = 550, wraps: bool = false) -> Label:
	var l := Label.new()
	_attach(l)
	l.text = text
	l.add_theme_font_override("font",ArkArt.font(weight))
	l.add_theme_font_size_override("font_size",size)
	l.add_theme_color_override("font_color",color)
	l.add_theme_constant_override("line_spacing",3)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if wraps:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	return l

func _key(text: String, callback: Callable, size: int = 19, fg: Color = WHITE) -> Button:
	var b := Button.new()
	_panel.add_child(b)
	b.text = text
	b.add_theme_font_size_override("font_size",size)
	b.add_theme_font_override("font",ArkArt.font(675))
	b.add_theme_color_override("font_color",fg)
	b.add_theme_stylebox_override("normal",UITheme.key_box(Color("#0c1c31ed"),Color(fg,.37),1,6))
	b.add_theme_stylebox_override("hover",UITheme.key_box(INK.lerp(fg,.13),fg,2,6))
	b.add_theme_stylebox_override("pressed",UITheme.key_box(INK.lerp(fg,.23),fg,2,6))
	b.focus_mode = Control.FOCUS_NONE
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.pressed.connect(callback)
	return b

func setup(first: String) -> void:
	name = "ModelLab"
	layer = 31
	process_mode = PROCESS_MODE_ALWAYS
	_touch = TouchGestures.enabled()
	_running = not UIMotion.reduced()
	_shade = ColorRect.new()
	_shade.theme = ArkArt.theme()
	_shade.color = Color("#071020")
	_shade.mouse_force_pass_scroll_events = false
	add_child(_shade)
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_field = TextureRect.new()
	_field.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_field.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_field.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_field.modulate = Color(0.82,0.86,1.0,0.60)
	_shade.add_child(_field)
	_field.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_panel = Control.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shade.add_child(_panel)
	_panel.draw.connect(_draw_dish)
	_attach(_trace)
	stage = Stage.new()
	_panel.add_child(stage)
	_voice.bus = &"SFX"
	_voice.volume_db = -2.0
	add_child(_voice)
	_voice.add_to_group(ArkShutdown.SCENE_VOICES)
	_listen = _key("", _toggle_listen, 17, MINT)
	_brand = _label(Loc.t("LAB_HEADING"),31,WHITE,785)
	_number = _label("",19,MINT,650)
	_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_back = _key(Loc.t("LAB_BACK"),dismiss,20,PINK)
	_caption = _label("",17,MINT,730)
	_title = _label("",43,WHITE,830,true)
	_role = _label(Loc.t("LAB_ROLE"),17,MINT,730)
	_body = _label("",20,LIGHT,495,true)
	_tip_title = _label("",17,MINT,730)
	_isolate = _key("",_show_layer,17,MINT)
	_tip = _label("",20,WHITE,510,true)
	_guide = _label(Loc.t("LAB_TOUCH" if _touch else "LAB_MOUSE"),16,LIGHT,510,true)
	_guide.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_guide.add_theme_color_override("font_shadow_color",Color("#020718"))
	_guide.add_theme_constant_override("shadow_outline_size",4)
	_phase = _label(Loc.t("LAB_ANIMATION"),17,DIM)
	_time = _label("",17,WHITE,610)
	_time.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_slider = HSlider.new()
	_slider.min_value = 0.0
	_slider.max_value = 1.0
	_slider.step = .0005
	_slider.focus_mode = Control.FOCUS_NONE
	_slider.scrollable = false
	_slider.accessibility_name = Loc.t("LAB_ANIMATION")
	_slider.value_changed.connect(_scrub)
	_slider.drag_started.connect(_freeze)
	_panel.add_child(_slider)
	_play = _key("",_toggle,20,MINT)
	_reset = _key(Loc.t("LAB_RESET"),_reset_pose)
	_top = _key(Loc.t("LAB_TOP"),_top_pose)
	_sub_zoom = _key(Loc.t("LAB_SMALLER"),_scale.bind(1.0/1.26),27)
	_add_zoom = _key(Loc.t("LAB_LARGER"),_scale.bind(1.26),27)
	_sub_zoom.accessibility_name = Loc.t("LAB_MINUS")
	_add_zoom.accessibility_name = Loc.t("LAB_PLUS")
	for sign in [-1,1]:
		var b := _key(Loc.t("LAB_PREV_SIGN" if sign<0 else "LAB_NEXT_SIGN"),_step.bind(int(sign)),31,MINT)
		b.accessibility_name = Loc.t("LAB_PREV" if sign<0 else "LAB_NEXT")
		_arrows.append(b)
	for i in NUMBER:
		var card := _key("",_step.bind(i-3))
		var image := ArkArt.picture(null,Vector2.ZERO)
		card.add_child(image)
		image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		image.offset_left = 5
		image.offset_top = 5
		image.offset_right = -5
		image.offset_bottom = -5
		_cards.append(card)
	get_viewport().size_changed.connect(_layout)
	choose(maxi(0,ORDER.find(first)))
	_layout()
	Audio.play_sfx("lab_open")

func _rect(c: Control, x: float,y: float,w: float,h: float) -> void:
	c.position = Vector2(x,y)
	c.size = Vector2(w,h)

func _layout() -> void:
	var safe := PhoneLayout.usable(get_viewport())
	_tall = safe.size.y>safe.size.x
	if _touch:
		PhoneLayout.type_scale(get_viewport(),_tall)
	var bounds := Vector2(684,1250) if _tall else Vector2(1460,828)
	var scale_factor := minf(safe.size.x/bounds.x,safe.size.y/bounds.y)
	_panel.scale = Vector2.ONE*scale_factor
	_panel.size = bounds
	_panel.position = safe.get_center()-bounds*scale_factor*.5
	_brand.add_theme_font_size_override("font_size",28 if _tall else 31)
	_rect(_brand,30,17,242 if _tall else 384,56)
	_rect(_listen,bounds.x-398,17,119,56)
	_rect(_number,bounds.x-273,18,112,54)
	_rect(_back,bounds.x-150,17,124,56)
	_ring = Rect2(54,73,576,514) if _tall else Rect2(66,52,686,608)
	stage.position = _ring.position
	stage.size = _ring.size
	var low := 600.0 if _tall else 672.0
	var mid := _ring.get_center().x
	_rect(_guide,mid-314,low,628,30)
	var pitch := 68 if _tall else 79
	var row := 638 if _tall else 712
	for i in NUMBER:
		_rect(_cards[i],mid+(i-3)*pitch-pitch/2.0,row,pitch-5,pitch-5)
	_rect(_arrows[0],mid-pitch*4.5-2,row,pitch-6,pitch-5)
	_rect(_arrows[1],mid+pitch*3.5+2,row,pitch-6,pitch-5)
	_rect(_sub_zoom,25 if _tall else 28,_ring.end.y-84,58,56)
	_rect(_add_zoom,bounds.x-83 if _tall else 738,_ring.end.y-84,58,56)
	_info = Rect2(24,724,636,506) if _tall else Rect2(841,99,588,695)
	_trace.position = _info.position
	_trace.size = _info.size
	_trace.arrange(_tall)
	var x := _info.position.x+30
	var y := _info.position.y
	var w := _info.size.x-60
	_rect(_caption,x,y+(16 if _tall else 29),w,30)
	_title.add_theme_font_size_override("font_size",34 if _tall else 42)
	_rect(_title,x,y+(49 if _tall else 70),w,54 if _tall else 116)
	_rect(_role,x,y+(110 if _tall else 208),w,25)
	_rect(_body,x,y+(138 if _tall else 241),w,100 if _tall else 134)
	var layer_y := y+(232 if _tall else 374)
	_rect(_tip_title,x,layer_y,w-175,38)
	_rect(_isolate,x+w-166,layer_y,166,38)
	_rect(_tip,x,y+(275 if _tall else 421),w,93 if _tall else 110)
	var bar := _info.end.y-(136 if _tall else 158)
	_rect(_phase,x,bar,267,28)
	_rect(_time,x+w-191,bar,191,28)
	_rect(_slider,x,bar+21,w,43)
	var key_y := _info.end.y-(72 if _tall else 94)
	var width := floorf((w-22)/3.0)
	_rect(_play,x,key_y,width,54)
	_rect(_top,x+width+11,key_y,width,54)
	_rect(_reset,x+2*width+22,key_y,width,54)
	_panel.queue_redraw()
	stage.redraw_model()

func _draw_dish() -> void:
	var c := _ring.get_center()
	var r := minf(_ring.size.x,_ring.size.y)*.482
	# Soft suspended dish, a clean resting area for bright or dark specimens.
	_panel.draw_circle(c,r+6,Color("#08132bbd"),true,-1.0,true)
	for i in 28:
		_panel.draw_circle(c,r*(1.0-i*.031),Color(_accent,.007+.00026*i),true,-1.0,true)
	for k in 4:
		var a := PI*.5*k
		_panel.draw_arc(c,r,a+.084,a+1.482,72,Color(_accent,.44),1.6,true)
		_panel.draw_arc(c,r+5,a+.556,a+1.016,28,Color(_accent,.68),2.6,true)
	for k in 96:
		var unit := Vector2.from_angle(k*TAU/96.0)
		var major: bool = k%8==0
		_panel.draw_line(c+unit*(r-5),c+unit*(r-(16 if major else 10)),
			Color(_accent,.65 if major else .25),2.0 if major else 1.25,true)

func choose(index: int) -> void:
	current = posmod(index,ORDER.size())
	var id: String = ORDER[current]
	var elite := id.begins_with("mite_")
	var enemy := elite or Defs.enemies.has(id)
	var vessel := id in ["vessel","artery","valve"]
	var bg := "mirror" if enemy else ("artery" if vessel else "reef")
	_field.texture = load("res://assets/depth/%s.webp" % bg) as Texture2D
	_accent = MAUVE if enemy else (PINK if vessel else MINT)
	_caption.text = Loc.t("LAB_ELITE" if elite else ("LAB_INFECTION" if enemy else ("LAB_BLOOD" if vessel else "LAB_BODY"))).to_upper()
	_title.text = label_for(id)
	_tip.text = Loc.t("LAB_HINT_"+id.to_upper())
	_tip_title.text = Loc.t("LAB_LAYER_"+id.to_upper())
	_body.text = Loc.t("LAB_ROLE_"+id.to_upper()) if elite or id in ["spleen", "macrophage"] else Loc.field(_definition(id),"desc")
	for lab in [_caption,_number,_tip_title,_role]:
		lab.add_theme_color_override("font_color",_accent)
	_number.text = Loc.t("LAB_NTH",[current+1,ORDER.size()])
	for i in NUMBER:
		var key: String = ORDER[posmod(current+i-3,ORDER.size())]
		var card := _cards[i]
		(card.get_child(0) as TextureRect).texture = ArkArt.sculpt(key)
		card.accessibility_name = Loc.t("LAB_PICK",[label_for(key)])
		card.add_theme_stylebox_override("normal",UITheme.key_box(INK.lerp(_accent,.19 if i==3 else .028),
				Color(_accent,1.0 if i==3 else .24),3 if i==3 else 1,7))
	var success := stage.show_specimen(id,enemy,_running)
	_trace.read_clip(stage.player, _accent)
	_voice.stop()
	_voice.stream = null
	_voice_path = "res://assets/audio/lab/%s.wav" % id
	_listen.disabled = not (success and ResourceLoader.exists(_voice_path))
	_refresh_listen()
	_isolate.visible = success and stage.study_surfaces > 0
	_sync_layer()
	_play.disabled = not success
	_slider.editable = success
	if not success:
		_tip.text = Loc.t("LAB_LOST")
	_sync_play()
	_panel.queue_redraw()
	_sync_phase()

func _show_layer() -> void:
	if _isolate.visible:
		stage.set_isolated(not stage.isolated)
		Audio.play_sfx("lab_isolate" if stage.isolated else "lab_whole")
		_sync_layer()

func _sync_layer() -> void:
	_isolate.text = Loc.t("LAB_WHOLE" if stage.isolated else "LAB_ISOLATE")
	_isolate.accessibility_name = _isolate.text if stage.isolated else Loc.t("LAB_ONLY",[_tip_title.text])

func _step(change: int) -> void:
	if change == 0:
		stage.reset_pose()
		return
	choose(current+change)
	Audio.play_sfx("lab_select")

func _scale(factor: float) -> void:
	stage.magnify(stage.zoom*factor)

func _reset_pose() -> void:
	stage.reset_pose()

func _top_pose() -> void:
	stage.reset_pose(true)

func _freeze() -> void:
	stage.playing = false
	_running = false
	_sync_play()

func _toggle() -> void:
	if _play.disabled:
		return
	_running = not stage.playing
	stage.playing = _running
	Audio.play_sfx("lab_resume" if _running else "lab_freeze")
	_sync_play()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_in_focus = false
		_voice.stop()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		_in_focus = true
		if stage != null and _listen != null:
			_sync_voice()


func _toggle_listen() -> void:
	if _listen.disabled:
		return
	_listening = not _listening
	if _listening:
		_running = true
		stage.playing = true
	_refresh_listen()
	_sync_play()


func _refresh_listen() -> void:
	_listen.text = Loc.t("LAB_SILENCE" if _listening else "LAB_LISTEN")
	_listen.tooltip_text = Loc.t("LAB_STOP_AUDIO" if _listening else "LAB_START_AUDIO")
	_listen.accessibility_name = _listen.tooltip_text
	var fill := INK.lerp(_accent, .24 if _listening else .044)
	_listen.add_theme_stylebox_override("normal",UITheme.key_box(fill,Color(_accent,1.0 if _listening else .44),2,8))


func _sync_voice() -> void:
	if _closing or not _in_focus or not _listening or _listen.disabled or not stage.playing:
		_voice.stop()
		return
	if _voice.stream == null:
		_voice.stream = load(_voice_path)
	_voice.play(fposmod(stage.elapsed, stage.length))


func _sync_play() -> void:
	_sync_voice()
	_play.text = Loc.t("LAB_PAUSE" if stage.playing else "LAB_PLAY")

func _scrub(value: float) -> void:
	_freeze()
	stage.seek_seconds(value*stage.length)
	_sync_phase()

func _sync_phase() -> void:
	_trace.scrub(stage.elapsed/stage.length)
	_slider.set_value_no_signal(stage.elapsed/stage.length)
	var phrase := Loc.t("LAB_TIME",[stage.elapsed,stage.length])
	if phrase != _prev_time:
		_prev_time = phrase
		_time.text = phrase

func _process(_delta: float) -> void:
	if stage != null and stage.playing and not _closing:
		_sync_phase()

func _frame_step(direction: int) -> void:
	if _play.disabled:
		return
	_freeze()
	var frames := maxi(1, roundi(stage.length * 24.0))
	var at := roundi(stage.elapsed * 24.0)
	stage.seek_seconds(float(posmod(at + direction, frames)) / 24.0)
	_sync_phase()

func _input(event: InputEvent) -> void:
	if _closing or stage == null:
		return
	if event is InputEventKey:
		var k := event as InputEventKey
		get_viewport().set_input_as_handled()
		if not k.pressed or k.echo:
			return
		match k.keycode:
			KEY_ESCAPE: dismiss()
			KEY_LEFT,KEY_PAGEUP: _step(-1)
			KEY_RIGHT,KEY_PAGEDOWN: _step(1)
			KEY_SPACE,KEY_ENTER,KEY_KP_ENTER: _toggle()
			KEY_0,KEY_KP_0: stage.reset_pose()
			KEY_T: stage.reset_pose(true)
			KEY_F: _show_layer()
			KEY_S: _toggle_listen()
			KEY_COMMA: _frame_step(-1)
			KEY_PERIOD: _frame_step(1)
			KEY_UP,KEY_PLUS,KEY_EQUAL,KEY_KP_ADD: _scale(1.14)
			KEY_DOWN,KEY_MINUS,KEY_KP_SUBTRACT: _scale(1.0/1.14)

func dismiss() -> void:
	if _closing:
		return
	_closing = true
	stage.cancel_drag()
	stage.playing = false
	_voice.stop()
	Audio.play_sfx("lab_close")
	dismissed.emit()
	hide()
	queue_free()
