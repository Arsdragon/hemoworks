extends CanvasLayer
## Story cards for the campaign: intro, logs on key waves (data/lore.json) and the epilogue.
## A soft card on the left with a typewriter reveal; click to finish / dismiss.

const CHARS_PER_SEC := 45.0
const HOLD_AFTER := 8.0

var sim
var _lore := {}
var _panel: PanelContainer
var _title: Label
var _body: Label
var _full := ""
var _shown := 0.0
var _hold := 0.0
var _active := false
var _queue: Array = []

func setup(s) -> void:
	sim = s
	layer = 8
	process_mode = Node.PROCESS_MODE_ALWAYS
	if FileAccess.file_exists("res://data/lore.json"):
		var d = JSON.parse_string(FileAccess.get_file_as_string("res://data/lore.json"))
		if typeof(d) == TYPE_DICTIONARY:
			_lore = d
	_build()
	var args := OS.get_cmdline_user_args()
	if sim.mode != "campaign" or (not args.is_empty() and not ("--lore" in args)):
		return
	# campaign levels open with their own log entry; the wave-by-wave story and the ending belong
	# to the full 20-wave run (the final level, or an old free campaign save)
	var full_story: bool = sim.level_id == "" or sim.level_id == "ark_heart"
	var w = get_tree().current_scene
	if full_story and w != null and "waves" in w and w.waves != null and w.waves.has_signal("wave_started"):
		w.waves.wave_started.connect(_on_wave)
	if full_story:
		sim.game_over.connect(_on_game_over)
	if sim.time < 1.0 and sim.level_id == "":
		var intro: Dictionary = _lore.get("intro", {})
		get_tree().create_timer(1.5).timeout.connect(func(): _show(intro))

func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.theme = UITheme.get_theme()
	add_child(root)
	_panel = PanelContainer.new()
	_panel.anchor_top = 1.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = 20
	_panel.offset_right = 420
	_panel.offset_top = -130
	_panel.offset_bottom = -130
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN   # grows upward to fit the text
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.add_theme_stylebox_override("panel", UITheme.sbox(Color(0.09, 0.06, 0.15, 0.94), 16, Color(UITheme.ACCENT, 0.45), 1, 14))
	_panel.gui_input.connect(_on_click)
	_panel.visible = false
	root.add_child(_panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	_panel.add_child(col)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 14)
	_title.add_theme_color_override("font_color", UITheme.ACCENT)
	col.add_child(_title)
	_body = Label.new()
	_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_body.custom_minimum_size = Vector2(370, 0)
	_body.add_theme_font_size_override("font_size", 16)
	_body.add_theme_color_override("font_color", UITheme.TEXT)
	col.add_child(_body)

func _on_wave(n: int) -> void:
	var waves: Dictionary = _lore.get("waves", {})
	if waves.has(str(n)):
		_show(waves[str(n)])

func _on_game_over(victory: bool) -> void:
	_queue.clear()
	_active = false
	# silent: the victory / defeat stinger is the sound of this moment
	_show(_lore.get("victory" if victory else "defeat", {}), false)

func _show(entry: Dictionary, sound: bool = true) -> void:
	if entry.is_empty():
		return
	if _active:
		_queue.append(entry)
		return
	_active = true
	_title.text = Loc.field(entry, "title")
	_full = Loc.field(entry, "text")
	_shown = float(_full.length()) if Game.settings.get("reduced_motion", false) else 0.0
	_hold = 0.0
	_body.text = _full
	_body.visible_characters = int(_shown)
	_panel.visible = true
	_panel.modulate.a = 0.0
	create_tween().tween_property(_panel, "modulate:a", 1.0, 0.35)
	# a wave log arrives with wave_start: no card chime over a bigger sound of the last 250 ms
	if sound and _ms_since_audio_event() > 250:
		Audio.play_sfx("panel_open")

## Milliseconds since the last T3-or-louder sound started; "long ago" without the Audio counter.
func _ms_since_audio_event() -> int:
	if Audio.has_method("ms_since_event"):
		return int(Audio.call("ms_since_event"))
	return 1 << 30

func _process(delta: float) -> void:
	if not _active:
		return
	if _shown < _full.length():
		_shown += delta * CHARS_PER_SEC
		_body.visible_characters = int(_shown)
		return
	_body.visible_characters = -1
	if sim != null and sim.ended:
		return  # the epilogue stays until the player leaves
	_hold += delta
	if _hold >= HOLD_AFTER:
		_dismiss()

func _on_click(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if _shown < _full.length():
			_shown = float(_full.length())
		else:
			_dismiss(true)

## `sound`: the player clicked the card away (panel_close); the timed fade-out stays quiet.
func _dismiss(sound: bool = false) -> void:
	_active = false
	if sound:
		Audio.play_sfx("panel_close")
	var tw := create_tween()
	tw.tween_property(_panel, "modulate:a", 0.0, 0.3)
	tw.tween_callback(func():
		_panel.visible = false
		if not _queue.is_empty():
			_show(_queue.pop_front()))
