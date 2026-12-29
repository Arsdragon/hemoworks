extends CanvasLayer
## Dedicated 40-step tutorial level (owner: agent "tutorial_level").
## Teaches by doing: a blueprint ghost shows WHAT to build and WHERE, then a live demo
## shows WHY it matters. Everything the player builds comes from MapGen.TUT_PLAN through
## the normal build API — the lesson never stages a fake base.
## The card and the marks on HUD parts draw above the HUD and Evolution panel; the marks on the
## map (blueprint, rings, organ boxes) draw under the HUD, so they never cover its panels.
## Never blocks building.
## Optional step keys besides the ones _make_step sets: highlight_cell / highlight_rect /
## highlight_ui, wait_cap (demo), top_up (keep pathogens in the valve branch while the step
## runs), keep_spawns (do not clear the previous step's spawn queue on enter), hold_vessels
## (strained vessels never burst while the step runs), hold_organs (the infected guts never die
## while the step runs), focus_info (an info card that moves the camera to its focus cell).

const CARD_LEFT := 24.0
const CARD_RIGHT := 456.0
const CARD_TOP := -506.0
const CARD_BOTTOM := -118.0
const EDGE_MARGIN := 30.0
const HELP_AFTER := 20.0
const SKIP_AFTER := 28.0
const DEMO_GRACE := 24.0       # extra real seconds after min_time before a demo releases Next
const PLAN_ORDER := [
	"trunk", "lung1", "west", "gut1", "liver", "trunk2", "mast", "wall", "gland", "stem",
	"lung2", "nerve", "artery", "south", "gut2", "valve", "lymph",
]
const OVERLOAD_BPM := 140.0    # S23: the busy trunk at a fast pulse goes over capacity (~1.1)
const REST_BPM := 80.0         # S25: the calm pulse the lesson asks the player to return to
const CALM_BPM := 90.0         # S25: "back to 80" counts from here down (a slider is not exact)
const VESSEL_HP_FLOOR := 0.4   # S23 / S24: share of its health a strained vessel never drops below
const ORGAN_HP_FLOOR := 0.35   # S29..S32A: share of its health an infected gut never drops below
const WOUND_MAST := 0.65       # S20A: hp share the mast cell is left with before the stem cell
const WOUND_GLAND := 0.7
const HEALED_SHARE := 0.9      # S20B: "healthy again" threshold
const GUT_INFECTION := 0.6     # S32A: how infected the second gut (by the lymph node) is
const FAR_GUT_INFECTION := 0.45  # S32A: the first gut, out of the lymph node's reach (below breeding)
const ANTIBIOTIC_VIEW := Vector2i(14, 15)  # S32A: between the two guts, so both are on screen

var sim
var _steps: Array = []
var _step := 0
var _step_time := 0.0
var _pulse_time := 0.0
var _done_time := -1.0
var _prev_info_step := 0
var _last_info_step := -1
var _camera_start := Vector2.ZERO
var _zoom_start := Vector2.ONE

var _spawn_queue: Array = []
var _spawn_clock := 0.0
var _spawned_count := 0
var _pathogen_clock := 0.0

var _overlay: Control            # marks on HUD parts and the edge arrow: above the HUD
var _plan_layer: CanvasLayer     # holds _plan_overlay: above the map, under the HUD
var _plan_overlay: Control       # marks on the map: blueprint, cell rings, organ boxes
var _canvas: Control             # the overlay the draw helpers paint on right now
var _card: PanelContainer
const LESSON_ART := {
	"TL_CH1": "host", "TL_CH2": "lung", "TL_CH3": "gut", "TL_CH4": "liver",
	"TL_CH5": "mast_cell", "TL_CH6": "artery", "TL_CH7": "pathogen",
	"TL_CH8": "mutagen", "TL_CH9": "heart_seal",
}
const Manual = preload("res://scripts/ui/lesson_manual.gd")
var manual: Manual
var _book: Button
var _emblem: TextureRect
var _progress: ProgressBar
var _chapter_label: Label
var _counter_label: Label
var _title_label: Label
var _body_label: Label
var _goal_label: Label
var _live_label: Label
var _done_label: Label
var _back_button: Button
var _skip_button: Button
var _next_button: Button
var _help_button: Button
var _exit_link: Button
var _final_box: HBoxContainer
var _campaign_button: Button
var _menu_button: Button
var _confirm: Control
var _question: Label
var _was_paused := false
var _saving_failed := false
var _sprite_cache := {}


func _init() -> void:
	layer = 6
	process_mode = Node.PROCESS_MODE_ALWAYS


func setup(s) -> void:
	if s == null or str(s.get("mode")) != "tutorial":
		queue_free()
		return
	sim = s
	s.systems["lesson"] = self
	_steps = _build_steps()
	_build_ui()
	if not sim.ticked.is_connected(_on_sim_tick):
		sim.ticked.connect(_on_sim_tick)
	if not Loc.language_changed.is_connected(_refresh_text):
		Loc.language_changed.connect(_refresh_text)
	_enter_step(0)


func _exit_tree() -> void:
	if sim != null and is_instance_valid(sim) and sim.ticked.is_connected(_on_sim_tick):
		sim.ticked.disconnect(_on_sim_tick)
	if Loc.language_changed.is_connected(_refresh_text):
		Loc.language_changed.disconnect(_refresh_text)


func _input(event: InputEvent) -> void:
	if _confirm != null and _confirm.visible and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		_on_exit_cancel()
		get_viewport().set_input_as_handled()
		return
	if manual == null and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F2:
		_open_book()
		if manual != null:
			get_viewport().set_input_as_handled()


func _open_book() -> void:
	var w = _world()
	if manual != null or w == null or sim.ended or get_tree().paused or _confirm.visible or w.hud.is_menu_open() \
			or w.hud._controls_open or w.hud._evo_open() or w.build_tool.is_drawing():
		return
	if w.hud.touch != null:
		w.hud.touch.gestures.cancel()
	manual = Manual.new()
	add_child(manual)
	manual.setup(self, w.hud)


func _process(delta: float) -> void:
	if sim == null or not is_instance_valid(sim):
		return
	# The pause / settings menu lives on the HUD layer below us: hide the lesson (and its
	# highlight boxes) while it is open so nothing is drawn on top of the menu.
	var w = _world()
	var menu_open: bool = w != null and w.hud != null and w.hud.has_method("is_menu_open") and bool(w.hud.is_menu_open())
	visible = not menu_open
	if _plan_layer != null:
		_plan_layer.visible = not menu_open   # its own canvas layer: it does not follow `visible`
	if menu_open and manual != null:
		manual.close(false)
	if menu_open or manual != null or _confirm.visible:
		return
	_pulse_time += delta
	_step_time += delta
	# Silent safety net: a stuck build must never end the lesson.
	if sim.biomass < 300.0:
		sim.biomass = 300.0
	_run_spawn_queue(delta)
	_top_up_pathogens(delta)
	_check_step(delta)
	_refresh_buttons()
	_refresh_live()
	_redraw_marks()


func _redraw_marks() -> void:
	if _overlay != null:
		_overlay.queue_redraw()
	if _plan_overlay != null:
		_plan_overlay.queue_redraw()


func _on_sim_tick() -> void:
	_hold_vessels()
	_hold_organs()
	_check_step(0.0)
	_refresh_live()


func _world():
	var tree := get_tree()
	if tree == null:
		return null
	return tree.current_scene


func _invoke(cb: Variant) -> void:
	if cb is Callable:
		var call_me: Callable = cb
		if call_me.is_valid():
			call_me.call()


func _predicate(cb: Variant, default: bool = false) -> bool:
	if cb is Callable:
		var test: Callable = cb
		if test.is_valid():
			return bool(test.call())
	return default


func _make_step(type: String, chapter: String, title: String, text: String,
		goal_text: String, plan: String, focus, live, until, min_time: float,
		on_enter, bot: String, extra: Dictionary = {}) -> Dictionary:
	var d: Dictionary = {
		"type": type,
		"chapter": chapter,
		"title": title,
		"text": text,
		"goal_text": goal_text,
		"plan": plan,
		"focus": focus,
		"live": live,
		"until": until,
		"min_time": min_time,
		"on_enter": on_enter,
		"bot": bot,
	}
	for k in extra:
		d[k] = extra[k]
	return d


func _plan_goal(key: String) -> Callable:
	return Callable(self, "_goal_plan").bind(key)


## The cell rect an organ plan entry covers (for highlight boxes).
func _plan_rect(key: String) -> Rect2i:
	if not MapGen.TUT_PLAN.has(key):
		return Rect2i()
	var entry: Dictionary = MapGen.TUT_PLAN[key]
	if str(entry.get("kind", "")) != "organ":
		return Rect2i(Vector2i(entry.get("at", entry.get("from", Vector2i.ZERO))), Vector2i.ONE)
	var sz: Array = Defs.organ(str(entry["id"])).get("size", [1, 1])
	return Rect2i(Vector2i(entry["at"]), Vector2i(int(sz[0]), int(sz[1])))


## S20B: the two wounded defenders the stem cell mends.
func _defense_rects() -> Array:
	return [_plan_rect("mast"), _plan_rect("gland")]


func _build_steps() -> Array:
	var breach: Vector2i = sim.grid.breaches[0] if sim.grid != null and not sim.grid.breaches.is_empty() else MapGen.TUT_CHOKE
	return [
		# ------------------------------------------------ Ch1: the ark
		_make_step("info", "TL_CH1", "TL_S1_TITLE", "TL_S1_TEXT",
				"", "", null, Callable(), Callable(), 0.0, Callable(), "",
				{"highlight_rect": Rect2i(MapGen.TUT_HEART, Vector2i(3, 3))}),
		_make_step("action", "TL_CH1", "TL_S2_TITLE", "TL_S2_TEXT",
				"TL_G2", "", null, Callable(), Callable(self, "_goal_camera"), 0.0,
				Callable(self, "_enter_camera"), "camera"),
		_make_step("info", "TL_CH1", "TL_S3_TITLE", "TL_S3_TEXT",
				"", "", null, Callable(), Callable(), 0.0, Callable(), "",
				{"highlight_ui": ["_pulse_box", "_vitals"]}),
		# ------------------------------------------------ Ch2: vessels and oxygen
		_make_step("build", "TL_CH2", "TL_S4_TITLE", "TL_S4_TEXT",
				"TL_G4", "trunk", null, Callable(), _plan_goal("trunk"), 0.0, Callable(), ""),
		_make_step("demo", "TL_CH2", "TL_S5_TITLE", "TL_S5_TEXT",
				"TL_G5", "trunk", MapGen.TUT_VESSEL_TARGET, Callable(self, "_live_trunk"),
				Callable(self, "_goal_trunk_flow"), 4.0, Callable(), ""),
		_make_step("build", "TL_CH2", "TL_S6_TITLE", "TL_S6_TEXT",
				"TL_G6", "lung1", null, Callable(), _plan_goal("lung1"), 0.0, Callable(), ""),
		_make_step("demo", "TL_CH2", "TL_S7_TITLE", "TL_S7_TEXT",
				"TL_G7", "lung1", MapGen.TUT_LUNG_SPOT, Callable(self, "_live_lung"),
				Callable(self, "_goal_lung_flow"), 4.0, Callable(), "",
				{"highlight_ui": ["_inspector_content_parent"]}),
		# ------------------------------------------------ Ch3: food
		_make_step("build", "TL_CH3", "TL_S8_TITLE", "TL_S8_TEXT",
				"TL_G8", "west", null, Callable(), _plan_goal("west"), 0.0, Callable(), ""),
		_make_step("build", "TL_CH3", "TL_S9_TITLE", "TL_S9_TEXT",
				"TL_G9", "gut1", null, Callable(), _plan_goal("gut1"), 0.0, Callable(), ""),
		_make_step("demo", "TL_CH3", "TL_S10_TITLE", "TL_S10_TEXT",
				"TL_G10", "gut1", MapGen.TUT_NUTRIENT, Callable(self, "_live_gut"),
				Callable(self, "_goal_economy"), 6.0, Callable(), ""),
		# ------------------------------------------------ Ch4: toxins
		_make_step("build", "TL_CH4", "TL_S11_TITLE", "TL_S11_TEXT",
				"TL_G11", "liver", null, Callable(), _plan_goal("liver"), 0.0,
				Callable(self, "_enter_liver"), ""),
		_make_step("demo", "TL_CH4", "TL_S12_TITLE", "TL_S12_TEXT",
				"TL_G12", "liver", MapGen.TUT_PLAN["liver"]["at"], Callable(self, "_live_toxins"),
				Callable(self, "_goal_toxins"), 5.0, Callable(), "",
				{"wait_cap": 26.0}),
		# ------------------------------------------------ Ch5: defense
		_make_step("info", "TL_CH5", "TL_S13_TITLE", "TL_S13_TEXT",
				"", "", _breach_view(breach), Callable(), Callable(), 0.0, Callable(), "",
				{"highlight_cell": Callable(self, "_hl_breach"), "focus_info": true}),
		_make_step("build", "TL_CH5", "TL_S14_TITLE", "TL_S14_TEXT",
				"TL_G14", "trunk2", null, Callable(), _plan_goal("trunk2"), 0.0, Callable(), ""),
		_make_step("build", "TL_CH5", "TL_S15_TITLE", "TL_S15_TEXT",
				"TL_G15", "mast", null, Callable(), _plan_goal("mast"), 0.0, Callable(), ""),
		_make_step("demo", "TL_CH5", "TL_S16_TITLE", "TL_S16_TEXT",
				"TL_G16", "mast", MapGen.TUT_CHOKE, Callable(self, "_live_enemies"),
				Callable(self, "_goal_field_clear"), 3.0,
				Callable(self, "_enter_mites"), "", {"wait_cap": 26.0}),
		_make_step("build", "TL_CH5", "TL_S17_TITLE", "TL_S17_TEXT",
				"TL_G17", "wall", null, Callable(), _plan_goal("wall"), 0.0, Callable(), ""),
		_make_step("demo", "TL_CH5", "TL_S18_TITLE", "TL_S18_TEXT",
				"TL_G18", "wall", Vector2i(30, 14), Callable(self, "_live_wall"),
				Callable(self, "_goal_field_clear"), 4.0,
				Callable(self, "_enter_wall_attack"), "", {"wait_cap": 28.0}),
		_make_step("build", "TL_CH5", "TL_S19_TITLE", "TL_S19_TEXT",
				"TL_G19", "gland", null, Callable(), _plan_goal("gland"), 0.0, Callable(), ""),
		_make_step("demo", "TL_CH5", "TL_S20_TITLE", "TL_S20_TEXT",
				"TL_G20", "gland", MapGen.TUT_PLAN["gland"]["at"], Callable(self, "_live_enemies"),
				Callable(self, "_goal_field_clear"), 4.0,
				Callable(self, "_enter_gland_attack"), "", {"wait_cap": 32.0}),
		_make_step("build", "TL_CH5", "TL_S20A_TITLE", "TL_S20A_TEXT",
				"TL_G20A", "stem", null, Callable(self, "_live_repair"), _plan_goal("stem"), 0.0,
				Callable(self, "_enter_wounded"), ""),
		_make_step("demo", "TL_CH5", "TL_S20B_TITLE", "TL_S20B_TEXT",
				"TL_G20B", "", MapGen.TUT_PLAN["stem"]["at"], Callable(self, "_live_repair"),
				Callable(self, "_goal_repaired"), 4.0, Callable(), "",
				{"wait_cap": 26.0, "highlight_rect": _defense_rects()}),
		# ------------------------------------------------ Ch6: load
		_make_step("build", "TL_CH6", "TL_S21_TITLE", "TL_S21_TEXT",
				"TL_G21", "lung2", null, Callable(), _plan_goal("lung2"), 0.0, Callable(), ""),
		_make_step("build", "TL_CH6", "TL_S22_TITLE", "TL_S22_TEXT",
				"TL_G22", "nerve", null, Callable(), _plan_goal("nerve"), 0.0, Callable(), ""),
		_make_step("demo", "TL_CH6", "TL_S23_TITLE", "TL_S23_TEXT",
				"TL_G23", "", Vector2i(13, 14), Callable(self, "_live_load"),
				Callable(self, "_goal_stress"), 4.0, Callable(self, "_enter_overload"), "",
				{"highlight_cell": Callable(self, "_hl_stressed"), "wait_cap": 10.0,
				"hold_vessels": true}),
		_make_step("build", "TL_CH6", "TL_S24_TITLE", "TL_S24_TEXT",
				"TL_G24", "artery", null, Callable(self, "_live_load"), _plan_goal("artery"), 0.0,
				Callable(), "", {"hold_vessels": true}),
		# the pulse stays at 140 here: the artery carries it, and the player brings it back down
		_make_step("action", "TL_CH6", "TL_S25_TITLE", "TL_S25_TEXT",
				"TL_G25", "", Vector2i(13, 14), Callable(self, "_live_load"),
				Callable(self, "_goal_calm"), 0.0, Callable(), "pulse",
				{"highlight_ui": ["_bpm_slider"]}),
		# ------------------------------------------------ Ch7: blood is their highway
		_make_step("build", "TL_CH7", "TL_S26_TITLE", "TL_S26_TEXT",
				"TL_G26", "south", null, Callable(), _plan_goal("south"), 0.0,
				Callable(self, "_enter_calm"), ""),
		_make_step("build", "TL_CH7", "TL_S27_TITLE", "TL_S27_TEXT",
				"TL_G27", "gut2", null, Callable(), _plan_goal("gut2"), 0.0, Callable(), ""),
		_make_step("build", "TL_CH7", "TL_S28_TITLE", "TL_S28_TEXT",
				"TL_G28", "valve", null, Callable(), _plan_goal("valve"), 0.0, Callable(), ""),
		_make_step("demo", "TL_CH7", "TL_S29_TITLE", "TL_S29_TEXT",
				"TL_G29", "", MapGen.TUT_PHAGE_SPOT, Callable(self, "_live_branch"),
				Callable(self, "_goal_phages"), 2.0, Callable(self, "_enter_phages"), "",
				{"wait_cap": 8.0, "hold_organs": true}),
		_make_step("action", "TL_CH7", "TL_S30_TITLE", "TL_S30_TEXT",
				"TL_G30", "", MapGen.TUT_PLAN["valve"]["at"], Callable(self, "_live_branch"),
				Callable(self, "_goal_valve_closed"), 0.0, Callable(), "close_valve",
				{"highlight_cell": Callable(self, "_hl_valve"), "hold_organs": true}),
		_make_step("build", "TL_CH7", "TL_S31_TITLE", "TL_S31_TEXT",
				"TL_G31", "lymph", null, Callable(self, "_live_branch"), _plan_goal("lymph"), 0.0,
				Callable(), "", {"top_up": true, "hold_organs": true}),
		_make_step("action", "TL_CH7", "TL_S32_TITLE", "TL_S32_TEXT",
				"TL_G32", "", MapGen.TUT_PLAN["valve"]["at"], Callable(self, "_live_branch"),
				Callable(self, "_goal_valve_clean"), 0.0, Callable(), "open_valve",
				{"highlight_cell": Callable(self, "_hl_valve"), "hold_organs": true}),
		_make_step("action", "TL_CH7", "TL_S32A_TITLE", "TL_S32A_TEXT",
				"TL_G32A", "", ANTIBIOTIC_VIEW, Callable(self, "_live_gut_infection"),
				Callable(self, "_goal_antibiotic"), 0.0, Callable(self, "_enter_antibiotic"), "antibiotic",
				{"highlight_ui": ["_ability_buttons/antibiotic"],
				"highlight_rect": [_plan_rect("gut2"), _plan_rect("gut1")], "hold_organs": true}),
		# ------------------------------------------------ Ch8: evolution
		_make_step("action", "TL_CH8", "TL_S33_TITLE", "TL_S33_TEXT",
				"TL_G33", "", null, Callable(), Callable(self, "_goal_mutation"), 0.0,
				Callable(self, "_enter_evolution"), "mutation",
				{"highlight_ui": ["evolution._btn"]}),
		_make_step("info", "TL_CH8", "TL_S33B_TITLE", "TL_S33B_TEXT",
				"", "", null, Callable(), Callable(), 0.0, Callable(), ""),
		# ------------------------------------------------ Ch9: exam and finale
		_make_step("action", "TL_CH9", "TL_S34A_TITLE", "TL_S34A_TEXT",
				"TL_G34A", "", MapGen.TUT_CHOKE, Callable(self, "_live_exam"),
				Callable(self, "_goal_fever"), 0.0, Callable(self, "_enter_fever_exam"), "fever",
				{"highlight_ui": ["_ability_buttons/fever"]}),
		_make_step("demo", "TL_CH9", "TL_S34_TITLE", "TL_S34_TEXT",
				"TL_G34", "", MapGen.TUT_CHOKE, Callable(self, "_live_exam"),
				Callable(self, "_goal_exam"), 8.0, Callable(), "",
				{"wait_cap": 34.0, "keep_spawns": true}),
		_make_step("info", "TL_CH9", "TL_S35_TITLE", "TL_S35_TEXT",
				"", "", null, Callable(), Callable(), 0.0,
				Callable(self, "_enter_final"), ""),
	]


# ------------------------------------------------------------------ card UI

func _build_ui() -> void:
	_overlay = Control.new()
	_overlay.name = "LessonOverlay"
	_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay.draw.connect(_draw_highlight)
	add_child(_overlay)

	# Marks on the map go on a canvas layer of their own, between the world (layer 0, drawn first)
	# and the HUD (layer 1): a blueprint cell or a ring under a HUD panel is hidden by the panel
	# instead of showing through its text. It is the second child on purpose: canvas layers with
	# the same number stack by child index, and index 1 puts it above the world's own canvas.
	_plan_layer = CanvasLayer.new()
	_plan_layer.name = "LessonMapLayer"
	_plan_layer.layer = 0
	add_child(_plan_layer)
	_plan_overlay = Control.new()
	_plan_overlay.name = "LessonMapOverlay"
	_plan_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_plan_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_plan_overlay.draw.connect(_draw_map_marks)
	_plan_layer.add_child(_plan_overlay)

	_card = PanelContainer.new()
	_card.name = "LessonCard"
	_card.anchor_left = 0.0
	_card.anchor_top = 1.0
	_card.anchor_right = 0.0
	_card.anchor_bottom = 1.0
	# fits its text: no fixed height (minimum 0), it grows upwards from the bottom edge
	_card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_card.offset_left = CARD_LEFT
	_card.offset_top = CARD_BOTTOM
	_card.offset_right = CARD_RIGHT
	_card.offset_bottom = CARD_BOTTOM
	_card.custom_minimum_size = Vector2(350.0, 0.0)
	_card.theme = ArkArt.theme()
	_card.add_theme_stylebox_override("panel", UITheme.window_box(14, UITheme.ACCENT))
	MonitorBox.animate(_card)
	_card.resized.connect(func() -> void:
		_card.pivot_offset = Vector2(0, _card.size.y))
	add_child(_card)

	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 7)
	_card.add_child(content)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	content.add_child(top)
	_emblem = ArkArt.glyph("host", 40)
	top.add_child(_emblem)
	_chapter_label = _make_label(13, UITheme.ACCENT)
	_chapter_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_chapter_label)
	_counter_label = _make_label(13, UITheme.ACCENT)
	_counter_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	top.add_child(_counter_label)
	_book = _make_button("BOOK_OPEN", 76)
	_book.custom_minimum_size.y = 54 if TouchGestures.enabled() else 40
	_book.add_theme_color_override("font_color", ArkArt.AQUA)
	_book.pressed.connect(_open_book)
	top.add_child(_book)
	_progress = ProgressBar.new()
	_progress.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_progress.custom_minimum_size.y = 4.0
	_progress.show_percentage = false
	_progress.add_theme_stylebox_override("fill", UITheme.box(ArkArt.AQUA, 2, Color.TRANSPARENT, 0, 0))
	content.add_child(_progress)

	_title_label = _make_label(22, UITheme.TEXT)
	_title_label.add_theme_font_override("font", ArkArt.font(700))
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_title_label)

	_body_label = _make_label(16, Color("#c9dcec"))
	_body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_body_label)

	_goal_label = _make_label(14, UITheme.ACCENT)
	_goal_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(_goal_label)
	_live_label = _make_label(13, UITheme.GOOD)
	_live_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_live_label.visible = false
	content.add_child(_live_label)
	_done_label = _make_label(14, UITheme.GOOD)
	_done_label.add_theme_font_override("font", ArkArt.font(700))
	_done_label.visible = false
	content.add_child(_done_label)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	content.add_child(actions)
	_back_button = _make_button("TL_BACK", 84.0)
	_back_button.pressed.connect(_on_back_pressed)
	actions.add_child(_back_button)
	_skip_button = _make_button("TL_SKIP_STEP", 122.0)
	_skip_button.flat = true
	_skip_button.pressed.connect(_on_skip_pressed)
	actions.add_child(_skip_button)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_child(spacer)
	_next_button = _make_button("TL_NEXT", 92.0)
	ArkArt.primary(_next_button, 16)
	_next_button.pressed.connect(_on_next_pressed)
	actions.add_child(_next_button)

	# a second row of small keys: leave the tutorial on the left, "build it for me" on the right
	var meta_row := HBoxContainer.new()
	meta_row.add_theme_constant_override("separation", 8)
	content.add_child(meta_row)
	_exit_link = _make_button("TL_EXIT", 0.0)
	_exit_link.custom_minimum_size = Vector2(0.0, 28.0)
	_exit_link.add_theme_font_size_override("font_size", 12)
	_exit_link.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	_exit_link.add_theme_stylebox_override("normal", UITheme.kbox(Color(0.03, 0.07, 0.10, 0.55), 8, Color(UITheme.BORDER, 0.3), 1, 6))
	_exit_link.add_theme_stylebox_override("hover", UITheme.kbox(Color(0.10, 0.05, 0.09, 0.9), 8, Color(UITheme.PINK, 0.7), 1, 6))
	_exit_link.add_theme_stylebox_override("pressed", UITheme.kbox(Color(0.16, 0.06, 0.10, 1.0), 8, UITheme.PINK, 1, 6))
	_exit_link.pressed.connect(_on_exit_pressed)
	UITheme.animate_key(_exit_link, 0.5)
	meta_row.add_child(_exit_link)
	var meta_gap := Control.new()
	meta_gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta_gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	meta_row.add_child(meta_gap)
	_help_button = _make_button("TL_BUILD_FOR_ME", 0.0)
	_help_button.custom_minimum_size = Vector2(0.0, 28.0)
	_help_button.flat = true
	_help_button.visible = false
	_help_button.pressed.connect(_on_help_pressed)
	meta_row.add_child(_help_button)

	_final_box = HBoxContainer.new()
	_final_box.add_theme_constant_override("separation", 10)
	content.add_child(_final_box)
	_campaign_button = _make_button("TL_START_CAMPAIGN", 160.0)
	_campaign_button.pressed.connect(_on_campaign_pressed)
	_final_box.add_child(_campaign_button)
	_menu_button = _make_button("TL_TO_MENU", 120.0)
	_menu_button.pressed.connect(_on_exit_confirm)
	_final_box.add_child(_menu_button)

	_build_confirm()


func _make_label(size: int, color: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _make_button(key: String, width: float) -> Button:
	var button := Button.new()
	button.text = Loc.t(key)
	button.custom_minimum_size = Vector2(width, 32.0)
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_size_override("font_size", 13)
	button.mouse_entered.connect(func() -> void: Audio.play_sfx("hover"))
	return button


func _build_confirm() -> void:
	_confirm = Control.new()
	_confirm.name = "ExitConfirm"
	_confirm.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_confirm.mouse_filter = Control.MOUSE_FILTER_STOP
	_confirm.visible = false
	add_child(_confirm)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.04, 0.02, 0.08, 0.66)
	_confirm.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_confirm.add_child(center)
	var panel := PanelContainer.new()
	panel.theme = UITheme.get_theme()
	panel.add_theme_stylebox_override("panel", UITheme.sbox(UITheme.BG, 16, UITheme.BORDER, 1, 16))
	center.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	panel.add_child(col)
	var question := _make_label(17, UITheme.TEXT)
	_question = question
	question.text = Loc.t("TL_EXIT_CONFIRM")
	question.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	question.custom_minimum_size = Vector2(320.0, 0.0)
	col.add_child(question)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 10)
	col.add_child(row)
	var yes := _make_button("TL_YES", 104.0)
	yes.pressed.connect(_on_exit_confirm)
	row.add_child(yes)
	var no := _make_button("TL_NO", 104.0)
	no.pressed.connect(_on_exit_cancel)
	row.add_child(no)


# ------------------------------------------------------------------ step flow

func _enter_step(index: int) -> void:
	if index < 0 or index >= _steps.size():
		return
	if sim == null or not is_instance_valid(sim):
		return
	_step = index
	_step_time = 0.0
	_done_time = -1.0
	var data: Dictionary = _steps[_step]
	# a wave queued by the previous step (the exam: S34A starts it, S34 watches it) carries over
	if not bool(data.get("keep_spawns", false)):
		_spawn_queue.clear()
		_spawn_clock = 0.0
		_spawned_count = 0
	_pathogen_clock = 0.0
	var type := str(data.get("type", "info"))
	sim.paused = (type == "info")
	if type == "build":
		_select_tool(_tool_for_plan(str(data.get("plan", ""))))
	else:
		# demos / info cards: drop the build tool, otherwise its ghost keeps following the
		# cursor and looks like the lesson wants something placed there
		_clear_tool()
	# demos and action steps (close the valve, use an ability) bring the camera to the place
	# they talk about; build and info steps leave it where the player has it, except an info
	# card that points at a place ("focus_info": the wound)
	var wants_focus: bool = type == "demo" or type == "action" or bool(data.get("focus_info", false))
	if wants_focus and data.get("focus") != null:
		_focus_camera(data["focus"])
	_invoke(data.get("on_enter", Callable()))
	if type == "info":
		_last_info_step = _step
	_refresh_text()
	_refresh_buttons()
	_refresh_live()
	_redraw_marks()
	if index > 0 and index < _steps.size() - 1:
		_save_progress()


func _save_progress() -> bool:
	if not is_inside_tree() or _step == 0 or _step >= _steps.size() - 1 or not OS.get_cmdline_user_args().is_empty():
		return true
	var ok := RunFiles.write(sim, RunFiles.LESSON)
	if not ok and not _saving_failed:
		sim.notify.emit(Loc.t("RUN_LESSON_FAILED"), "warn")
	_saving_failed = not ok
	return ok


func to_save() -> Dictionary:
	var queue := []
	for e: Dictionary in _spawn_queue:
		queue.append({"id": e.id, "t": e.t, "at": [e.pos.x, e.pos.y]})
	return {"step": _step, "key": _steps[_step].title, "elapsed": _step_time, "done": _done_time,
		"clock": _spawn_clock, "count": _spawned_count, "pending": queue, "pathogen": _pathogen_clock,
		"origin": [_camera_start.x, _camera_start.y], "zoom": _zoom_start.x}


func from_save(record: Variant) -> void:
	if not RunFiles._lesson_ok(record):
		return
	# Do not replay entrance callbacks. That could repeat a wave, grant
	# genes a second time, or wound a cell that the player just healed.
	_step = int(record.step)
	_step_time = maxf(0.0, record.get("elapsed", 0.0))
	_done_time = float(record.get("done", -1.0))
	_spawn_clock = float(record.get("clock", 0.0))
	_spawned_count = int(record.get("count", 0))
	_pathogen_clock = float(record.get("pathogen", 0.0))
	_camera_start = Vector2(record.origin[0], record.origin[1])
	_zoom_start = Vector2.ONE * float(record.get("zoom", 1.0))
	_spawn_queue.clear()
	for e: Dictionary in record.pending:
		_queue_spawn(float(e.t), str(e.id), Vector2(e.at[0], e.at[1]))
	var data: Dictionary = _steps[_step]
	sim.paused = data.type == "info"
	if data.type == "build" and _done_time < 0.0:
		_select_tool(_tool_for_plan(str(data.plan)))
	else:
		_clear_tool()
	_refresh_text()
	_refresh_buttons()
	_refresh_live()
	_redraw_marks()


func _check_step(_delta: float) -> void:
	if _done_time >= 0.0 or _steps.is_empty():
		return
	var data: Dictionary = _steps[_step]
	var type := str(data.get("type", "info"))
	var until: Variant = data.get("until", Callable())
	if type == "info":
		return
	if type == "demo":
		var min_time := float(data.get("min_time", 0.0))
		if _step_time < min_time:
			return
		if _predicate(until, true) or _step_time >= min_time + float(data.get("wait_cap", DEMO_GRACE)):
			_complete_step()
		return
	if _predicate(until, false):
		_complete_step()


func _complete_step() -> void:
	_done_time = _step_time
	_save_progress.call_deferred()
	if str(_steps[_step].get("type", "")) == "build":
		_clear_tool()
	Audio.play_sfx("notify_good")
	_refresh_text()
	var w = _world()
	if w != null and "evolution" in w:
		var ev = w.get("evolution")
		if ev != null and ev.has_method("close") and "is_open" in ev and bool(ev.get("is_open")):
			ev.call("close")


func _advance() -> void:
	if _step >= _steps.size() - 1:
		_finish()
	else:
		_enter_step(_step + 1)


## The tutorial is done (the Finish key, or "Start the campaign" below): the achievement sound
## (Audio is an autoload, so it rings on over the scene change).
func _finish() -> void:
	Game.set_setting("tutorial_done", true)
	Audio.play_sfx("achievement")
	Game.go_to_menu()


func _on_next_pressed() -> void:
	if _step < _steps.size() - 1:
		Audio.play_sfx("click")   # the last key finishes with the achievement sound instead
	_advance()


func _on_skip_pressed() -> void:
	Audio.play_sfx("click")
	_advance()


func _on_help_pressed() -> void:
	var data: Dictionary = _steps[_step]
	var key := str(data.get("plan", ""))
	if not MapGen.TUT_PLAN.has(key):
		return
	Audio.play_sfx("click")
	if MapGen.plan_build(sim, MapGen.TUT_PLAN[key]):
		_refresh_network()
	_refresh_text()
	_refresh_buttons()


func _refresh_network() -> void:
	if sim != null and sim.network != null and sim.grid != null:
		sim.network.rebuild(sim)
		sim.network.compute(sim)


func _on_back_pressed() -> void:
	var target := 0
	for i in range(_step - 1, -1, -1):
		if str(_steps[i].get("type", "info")) == "info":
			target = i
			break
	Audio.play_sfx("click")
	_enter_step(target)


func _on_exit_pressed() -> void:
	Audio.play_sfx("click")
	if _confirm != null and not _confirm.visible:
		_was_paused = sim.paused
		sim.paused = true
		_question.text = Loc.t("TL_EXIT_CONFIRM")
		_confirm.visible = true


func _on_exit_cancel() -> void:
	Audio.play_sfx("click")
	if _confirm != null and _confirm.visible:
		sim.paused = _was_paused
		_confirm.visible = false


func _on_exit_confirm() -> void:
	var warned := _question.text == Loc.t("RUN_LEAVE_FAILED")
	if not warned and not _save_progress():
		_question.text = Loc.t("RUN_LEAVE_FAILED")
		return
	Game.go_to_menu()


func _on_campaign_pressed() -> void:
	Game.set_setting("tutorial_done", true)
	Audio.play_sfx("achievement")   # the other way to finish the tutorial
	Game.go_to_campaign_map()


func _refresh_buttons() -> void:
	if _back_button == null or _steps.is_empty():
		return
	var data: Dictionary = _steps[_step]
	var type := str(data.get("type", "info"))
	var last := _step == _steps.size() - 1
	_back_button.visible = type == "info" and _step > 0
	_next_button.visible = type == "info" or _done_time >= 0.0
	_next_button.text = Loc.t("TL_FINISH") if last else Loc.t("TL_NEXT")
	_skip_button.visible = type != "info" and _done_time < 0.0 and _step_time >= SKIP_AFTER and not last
	_help_button.visible = type == "build" and _done_time < 0.0 and _step_time >= HELP_AFTER
	_exit_link.visible = not last
	_final_box.visible = last


func _refresh_text() -> void:
	if _chapter_label == null or _steps.is_empty():
		return
	var data: Dictionary = _steps[_step]
	var chapter := str(data.get("chapter", ""))
	_emblem.texture = ArkArt.icon(str(LESSON_ART.get(chapter, "symbiont")))
	_progress.max_value = _steps.size()
	_progress.value = _step + 1
	_chapter_label.text = Loc.t(chapter)
	_chapter_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_book.text = Loc.t("BOOK_OPEN") + ("" if TouchGestures.enabled() else "  F2")
	_counter_label.text = Loc.t("TL_STEP_COUNT", [_step + 1, _steps.size()])
	_title_label.text = Loc.t(str(data.get("title", "")))
	_body_label.text = TouchGestures.phrase(str(data.get("text", "")))
	var goal_key := str(data.get("goal_text", ""))
	_goal_label.visible = goal_key != "" or _wrong_place(data)
	if goal_key != "":
		_goal_label.text = ("☑ " if _done_time >= 0.0 else "☐ ") + TouchGestures.phrase(goal_key)
	if _wrong_place(data) and _done_time < 0.0:
		_goal_label.text = "! " + Loc.t("TL_WRONG_PLACE")
	_done_label.text = Loc.t("TL_DONE")
	_done_label.visible = _done_time >= 0.0
	_back_button.text = Loc.t("TL_BACK")
	_skip_button.text = Loc.t("TL_SKIP_STEP")
	_next_button.text = Loc.t("TL_FINISH") if _step == _steps.size() - 1 else Loc.t("TL_NEXT")
	_help_button.text = Loc.t("TL_BUILD_FOR_ME")
	_exit_link.text = Loc.t("TL_EXIT")
	_campaign_button.text = Loc.t("TL_START_CAMPAIGN")
	_menu_button.text = Loc.t("TL_TO_MENU")


func _refresh_live() -> void:
	if _live_label == null or _steps.is_empty():
		return
	var cb: Callable = _steps[_step].get("live", Callable())
	if not cb.is_valid():
		_live_label.visible = false
		return
	var line: String = str(cb.call())
	_live_label.text = line
	_live_label.visible = line != ""


## True when the organ this build step asks for stands somewhere off the plan. An organ of the
## same kind on ANOTHER plan entry is fine: the first lung does not make the second lung's step
## say "not there".
func _wrong_place(data: Dictionary) -> bool:
	if sim == null or str(data.get("type", "")) != "build":
		return false
	var key := str(data.get("plan", ""))
	if not MapGen.TUT_PLAN.has(key):
		return false
	var entry: Dictionary = MapGen.TUT_PLAN[key]
	if str(entry.get("kind", "")) != "organ":
		return false
	var wanted := str(entry["id"])
	var planned: Array[Vector2i] = []
	for k in MapGen.TUT_PLAN:
		var other: Dictionary = MapGen.TUT_PLAN[k]
		if str(other.get("kind", "")) == "organ" and str(other.get("id", "")) == wanted:
			planned.append(Vector2i(other["at"]))
	for o in sim.organs:
		var organ: Organ = o
		if organ != null and organ.def_id == wanted and not planned.has(organ.cell):
			return true
	return false


func _tool_for_plan(key: String) -> String:
	if not MapGen.TUT_PLAN.has(key):
		return ""
	var entry: Dictionary = MapGen.TUT_PLAN[key]
	return _tool_for_entry(entry)


## The build tool id (BuildTool.select) that builds this plan entry.
func _tool_for_entry(entry: Dictionary) -> String:
	match str(entry.get("kind", "")):
		"organ":
			return str(entry["id"])
		"artery":
			return "artery"
		"valve":
			return "valve"
		"wall":
			return "membrane"
		_:
			return "vessel"


func _select_tool(item: String) -> void:
	if item == "":
		return
	var w = _world()
	if w == null or not ("build_tool" in w):
		return
	var tool = w.get("build_tool")
	if tool != null and tool.has_method("select"):
		tool.call("select", item)


func _clear_tool() -> void:
	var w = _world()
	if w == null or not ("build_tool" in w):
		return
	var tool = w.get("build_tool")
	if tool != null and is_instance_valid(tool) and tool.has_method("select") and str(tool.get("selected")) != "":
		tool.call("select", "")


## The build tool the player holds right now ("" when none or no build tool).
func _selected_tool() -> String:
	var w = _world()
	if w == null or not ("build_tool" in w):
		return ""
	var tool = w.get("build_tool")
	if tool == null or not is_instance_valid(tool) or not ("selected" in tool):
		return ""
	return str(tool.get("selected"))


func _focus_camera(cell) -> void:
	var w = _world()
	if w == null or not ("camera" in w) or w.get("camera") == null:
		return
	var cam = w.get("camera")
	if not is_instance_valid(cam) or not (cell is Vector2i):
		return
	var target: Vector2 = Grid.cell_center(cell)
	var tween := create_tween()
	tween.tween_property(cam, "position", target, 0.8).set_ease(Tween.EASE_IN_OUT)


# ------------------------------------------------------------------ step entrances

func _enter_camera() -> void:
	var w = _world()
	if w == null or not ("camera" in w) or w.get("camera") == null:
		return
	var cam = w.get("camera")
	_camera_start = cam.position
	_zoom_start = cam.zoom


func _enter_liver() -> void:
	if sim != null:
		sim.toxins = 50.0


func _enter_mites() -> void:
	_clear_enemies()
	_queue_breach_spawn(0.0, "spore_mite", Vector2.ZERO)
	_queue_breach_spawn(1.4, "spore_mite", Vector2(0.0, 12.0))
	_queue_breach_spawn(2.8, "spore_mite", Vector2(0.0, -12.0))


func _enter_wall_attack() -> void:
	_clear_enemies()
	for i in 5:
		_queue_breach_spawn(float(i) * 1.2, "spore_mite", Vector2(0.0, float(i % 3 - 1) * 12.0))


func _enter_gland_attack() -> void:
	_clear_enemies()
	for i in 4:
		_queue_breach_spawn(float(i) * 1.1, "spore_mite", Vector2(0.0, float(i % 2) * 12.0))
	_queue_breach_spawn(2.0, "driller", Vector2(-24.0, 0.0))


func _enter_overload() -> void:
	# More organs on the same thin vessel: a fast pulse pushes the trunk over its capacity, so
	# the orange strain shows. This uses the real simulation, not staged organs or vessels.
	if sim != null:
		sim.set_bpm(OVERLOAD_BPM)
	_refresh_network()


## S26: the pulse lesson is over. A player who skipped "bring the pulse back down" must not keep
## 140 for the rest of the level (the heart burns glucose much faster); a pulse they picked
## themselves stays.
func _enter_calm() -> void:
	if sim != null and is_instance_valid(sim) and float(sim.heart_bpm) > CALM_BPM:
		sim.set_bpm(REST_BPM)
		_refresh_network()


## S23 / S24 ("hold_vessels"): the lesson itself drives the pulse to 140 to show the overload, so
## it must not burst the player's vessel while they read the card or look for the artery key.
## Strained vessels still lose health, but never below VESSEL_HP_FLOOR of their full health.
func _hold_vessels() -> void:
	if _steps.is_empty() or sim == null or not is_instance_valid(sim):
		return
	if not bool(_steps[_step].get("hold_vessels", false)):
		return
	if sim.grid == null or sim.network == null or float(sim.network.max_stress) <= 1.0:
		return
	var g: Grid = sim.grid
	for i in sim.network.order:
		var at: int = i
		if at < 0 or at >= g.vessel_hp.size() or g.vessel[at] == Grid.V_NONE:
			continue
		var full: float = Defs.num(Defs.vessel(VesselNetwork.vessel_key(g.vessel[at])), "hp", 60.0)
		if g.vessel_hp[at] < full * VESSEL_HP_FLOOR:
			g.vessel_hp[at] = full * VESSEL_HP_FLOOR


## S29..S32A ("hold_organs"): the lesson infects the guts on purpose and then waits for the
## player to read, close the valve and build the lymph node. A slow reader must not lose a gut to
## that: an infected gut still loses health, but never below ORGAN_HP_FLOOR of its full health.
func _hold_organs() -> void:
	if _steps.is_empty() or sim == null or not is_instance_valid(sim):
		return
	if not bool(_steps[_step].get("hold_organs", false)):
		return
	for key in ["gut1", "gut2"]:
		var o = _plan_organ(key)
		if o == null:
			continue
		var floor_hp: float = float(o.max_hp) * ORGAN_HP_FLOOR
		if float(o.hp) < floor_hp:
			o.hp = floor_hp


## S13: a camera spot between the cartilage gap and the wound, so the card's ring is on screen.
func _breach_view(breach: Vector2i) -> Vector2i:
	var gap: Vector2i = MapGen.TUT_CHOKE
	return Vector2i((gap.x + breach.x) / 2, (gap.y + breach.y) / 2)


func _enter_phages() -> void:
	_queue_spawn(0.0, "phage", Grid.cell_center(MapGen.TUT_PHAGE_SPOT))
	_queue_spawn(0.9, "phage", Grid.cell_center(MapGen.TUT_PHAGE_SPOT) + Vector2(0.0, 12.0))


func _enter_evolution() -> void:
	if sim != null:
		sim.genes += 2


func _enter_exam() -> void:
	_clear_enemies()
	if sim != null and sim.blood != null:
		sim.blood.pathogens = []
	for i in 8:
		_queue_breach_spawn(float(i) * 1.3, "spore_mite", Vector2(0.0, float(i % 3 - 1) * 12.0))
	_queue_breach_spawn(3.5, "driller", Vector2(-24.0, 8.0))
	_queue_breach_spawn(9.0, "driller", Vector2(-40.0, -8.0))
	_queue_spawn(5.0, "phage", Grid.cell_center(MapGen.TUT_PHAGE_SPOT))
	_queue_spawn(10.0, "phage", Grid.cell_center(MapGen.TUT_PHAGE_SPOT))
	_queue_spawn(14.0, "phage", Grid.cell_center(MapGen.TUT_PHAGE_SPOT))


## S20A: after the fight the defenders are hurt, and organs do not heal on their own, so the
## stem cell has real work to show. Membranes are left alone: they regrow by themselves.
func _enter_wounded() -> void:
	_wound_plan_organ("mast", WOUND_MAST)
	_wound_plan_organ("gland", WOUND_GLAND)


func _wound_plan_organ(key: String, share: float) -> void:
	var o = _plan_organ(key)
	if o == null:
		return
	var target: float = float(o.max_hp) * share
	if float(o.hp) > target:
		o.damage(float(o.hp) - target)


## S32A: the phages got into both guts. Make that certain (a quick player may have kept them
## clean): the second gut sits by the lymph node, which cleans it slowly; the first one is out of
## its reach. Give the antibiotic its glucose and take it off cooldown.
func _enter_antibiotic() -> void:
	if sim == null or not is_instance_valid(sim):
		return
	_ready_ability("antibiotic")
	var cost: float = Defs.num(Defs.abilities.get("antibiotic", {}), "glucose_cost", 60.0)
	sim.glucose = minf(Sim.GLUCOSE_CAP, maxf(float(sim.glucose), cost + 30.0))
	_infect_plan_organ("gut2", GUT_INFECTION)
	_infect_plan_organ("gut1", FAR_GUT_INFECTION)


func _infect_plan_organ(key: String, level: float) -> void:
	var o = _plan_organ(key)
	if o == null or float(o.infection) >= level:
		return
	o.infection = level
	sim.organ_infected.emit(o)


## S34A: the exam wave starts now, and the fever is ready for it.
func _enter_fever_exam() -> void:
	_enter_exam()
	_ready_ability("fever")


## Takes an ability off cooldown for its lesson. An active one is never touched: its multipliers
## are refreshed only by the sim (_update_abilities / use_ability).
func _ready_ability(id: String) -> void:
	if sim == null or not sim.ability_state.has(id):
		return
	var st: Dictionary = sim.ability_state[id]
	if float(st.get("active", 0.0)) <= 0.0:
		st["cd"] = 0.0


func _enter_final() -> void:
	if OS.get_cmdline_user_args().is_empty():
		RunFiles.clear_matching(RunFiles.LESSON, sim)
	Game.set_setting("tutorial_done", true)
	var w = _world()
	if w == null or not ("camera" in w) or w.get("camera") == null or sim == null:
		return
	var cam = w.get("camera")
	var a: Vector2 = sim.heart.center() if sim.heart != null else Vector2.ZERO
	var b: Vector2 = Grid.cell_center(MapGen.TUT_CHOKE)
	var tween := create_tween()
	tween.tween_property(cam, "position", (a + b) * 0.5, 1.2).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(cam, "zoom", Vector2(0.7, 0.7), 1.2).set_ease(Tween.EASE_IN_OUT)


# ------------------------------------------------------------------ enemies / pathogens

func _enemy_manager():
	var w = _world()
	if w == null or not ("enemies" in w):
		return null
	return w.get("enemies")


func _clear_enemies() -> void:
	var manager = _enemy_manager()
	if manager == null or not ("enemies" in manager):
		return
	for e in manager.get("enemies"):
		if e != null and "alive" in e:
			e.set("alive", false)


func _enemy_count() -> int:
	var manager = _enemy_manager()
	if manager == null or not manager.has_method("count"):
		return 0
	return int(manager.call("count"))


## Where the lesson's enemies crawl out: inside the wound, never in the void beyond it. The wound
## is the rightmost solid cell of its row, so the cell one step inward is used when it is ground.
func _breach_position() -> Vector2:
	if sim == null or sim.grid == null or sim.grid.breaches.is_empty():
		return Vector2(640.0, 320.0)
	var breach: Vector2i = sim.grid.breaches[0]
	var inner := breach + Vector2i(-1, 0)
	if sim.grid.is_solid_ground(inner):
		return Grid.cell_center(inner)
	return Grid.cell_center(breach)


## Queues an enemy at the wound plus an offset; an offset that would land off the body (void,
## cartilage) falls back to the wound itself.
func _queue_breach_spawn(at_time: float, enemy_id: String, offset: Vector2) -> void:
	var base := _breach_position()
	var pos := base + offset
	if sim != null and sim.grid != null and not sim.grid.is_solid_ground(Grid.world_to_cell(pos)):
		pos = base
	_queue_spawn(at_time, enemy_id, pos)


func _queue_spawn(at_time: float, enemy_id: String, pos: Vector2) -> void:
	# kept sorted by time: _run_spawn_queue only ever looks at the front
	var at := _spawn_queue.size()
	while at > 0 and float(_spawn_queue[at - 1]["t"]) > at_time:
		at -= 1
	_spawn_queue.insert(at, {"t": at_time, "id": enemy_id, "pos": pos})


func _run_spawn_queue(_delta: float) -> void:
	if _spawn_queue.is_empty():
		return
	_spawn_clock += _delta
	while not _spawn_queue.is_empty() and float(_spawn_queue[0]["t"]) <= _spawn_clock:
		var item: Dictionary = _spawn_queue.pop_front()
		var manager = _enemy_manager()
		if manager != null and manager.has_method("spawn"):
			manager.call("spawn", str(item["id"]), item["pos"])
			_spawned_count += 1


func _top_up_pathogens(delta: float) -> void:
	# The lymph build step ("top_up"): once the node stands and has blood, a couple of pathogens
	# keep turning up in the shut branch below the valve, inside its filter, so the player sees
	# it catch them. Without a working node they would only re-infect the gut or spill as mold,
	# so nothing is added before that. It goes on after the step is done, until the player moves on.
	if _steps.is_empty() or sim == null or sim.blood == null or sim.grid == null:
		return
	if not bool(_steps[_step].get("top_up", false)) or not _has_connected("lymph_node"):
		return
	_pathogen_clock += delta
	if _pathogen_clock < 0.8 or sim.blood.count() >= 2:
		return
	_pathogen_clock = 0.0
	var cell := _valve_infection_cell()
	if sim.grid.conducts(cell):
		sim.blood.inject(cell, 2)


func _valve_infection_cell() -> Vector2i:
	# The branch-side neighbour of the valve (where the phages came from).
	var valve: Vector2i = MapGen.TUT_PLAN["valve"]["at"]
	return valve + Vector2i(0, 1)


# ------------------------------------------------------------------ goals / live lines

func _goal_plan(key: String) -> bool:
	if sim == null or not MapGen.TUT_PLAN.has(key):
		return false
	return MapGen.plan_done(sim, MapGen.TUT_PLAN[key])


func _goal_camera() -> bool:
	var w = _world()
	if w == null or not ("camera" in w) or w.get("camera") == null:
		return false
	var cam = w.get("camera")
	return cam.position.distance_to(_camera_start) > 160.0 or absf(cam.zoom.x - _zoom_start.x) > 0.03


func _goal_trunk_flow() -> bool:
	if sim == null or sim.network == null:
		return false
	var target: Vector2i = MapGen.TUT_VESSEL_TARGET
	if not sim.grid.in_bounds(target):
		return false
	var i: int = sim.grid.idx(target)
	return i < sim.network.dist.size() and sim.network.dist[i] >= 1


func _goal_lung_flow() -> bool:
	return sim != null and sim.oxygen > 0.05 and _has_connected("lung")


func _goal_economy() -> bool:
	return sim != null and sim.glucose_income > 0.0 and sim.biomass_income > 0.0


func _goal_toxins() -> bool:
	return sim != null and sim.toxins < 35.0


func _goal_stress() -> bool:
	return sim != null and sim.network != null and sim.network.max_stress > 1.0


## S25: the player brought the pulse back down (to about 80).
func _goal_calm() -> bool:
	return sim != null and float(sim.heart_bpm) <= CALM_BPM


func _goal_field_clear() -> bool:
	return _spawn_queue.is_empty() and _enemy_count() == 0


func _goal_phages() -> bool:
	return sim != null and sim.blood != null and sim.blood.count() > 0


func _goal_valve_closed() -> bool:
	if sim == null or sim.grid == null:
		return false
	var valve: Vector2i = MapGen.TUT_PLAN["valve"]["at"]
	return sim.grid.valve_closed[sim.grid.idx(valve)] == 1


## S32: the valve is OPEN again (blood back to the gut) and the lymph node has caught the rest.
func _goal_valve_clean() -> bool:
	if sim == null or sim.grid == null or _goal_valve_closed():
		return false
	return sim.blood != null and sim.blood.count() == 0


func _goal_mutation() -> bool:
	return sim != null and not sim.mutations.is_empty()


func _goal_exam() -> bool:
	return _goal_field_clear() and sim != null and sim.blood != null and sim.blood.count() == 0


## S20B: the stem cell has blood and the mast cell and the gland are healthy again (a defender
## that is gone counts as healed).
func _goal_repaired() -> bool:
	if not _has_connected("stem_cell"):
		return false
	for key in ["mast", "gland"]:
		var o = _plan_organ(key)
		if o != null and float(o.hp) < float(o.max_hp) * HEALED_SHARE:
			return false
	return true


func _goal_antibiotic() -> bool:
	return _ability_used("antibiotic")


func _goal_fever() -> bool:
	if sim == null:
		return false
	return sim.ability_active("fever") or _ability_used("fever")


## True once the ability was used and is now recharging.
func _ability_used(id: String) -> bool:
	if sim == null:
		return false
	var st: Dictionary = sim.ability_state.get(id, {})
	return float(st.get("cd", 0.0)) > 0.0


## The organ standing on a plan entry (right kind, right cell), or null.
func _plan_organ(key: String):
	if sim == null or not MapGen.TUT_PLAN.has(key):
		return null
	var entry: Dictionary = MapGen.TUT_PLAN[key]
	if str(entry.get("kind", "")) != "organ":
		return null
	var o = sim.organ_at(Vector2i(entry["at"]))
	if o == null or not is_instance_valid(o) or str(o.def_id) != str(entry["id"]):
		return null
	return o


func _hp_percent(key: String) -> int:
	var o = _plan_organ(key)
	if o == null:
		return 100
	return int(round(float(o.hp) / maxf(1.0, float(o.max_hp)) * 100.0))


func _has_connected(def_id: String) -> bool:
	if sim == null:
		return false
	for o in sim.organs:
		var organ: Organ = o
		if organ.def_id == def_id and organ.connected:
			return true
	return false


## S5: how many cells of the first vessel carry blood.
func _live_trunk() -> String:
	var fed := 0
	var cells: Array[Vector2i] = MapGen.plan_cells(MapGen.TUT_PLAN["trunk"])
	if sim != null and sim.grid != null and sim.network != null:
		for c in cells:
			if not sim.grid.in_bounds(c):
				continue
			var i: int = sim.grid.idx(c)
			if i < sim.network.dist.size() and sim.network.dist[i] >= 1:
				fed += 1
	return Loc.t("TL_LIVE_TRUNK", [fed, cells.size()])


func _live_lung() -> String:
	if sim == null:
		return ""
	return Loc.t("TL_LIVE_LUNG", [UITheme.trim_num(sim.o2_supply, 1), UITheme.trim_num(sim.o2_demand, 1)])


func _live_gut() -> String:
	if sim == null or sim.grid == null:
		return ""
	var left := 0.0
	for c in MapGen.plan_cells(MapGen.TUT_PLAN["gut1"]):
		if sim.grid.in_bounds(c):
			left += sim.grid.nutrient[sim.grid.idx(c)]
	return Loc.t("TL_LIVE_GUT", [UITheme.trim_num(sim.glucose_income, 1), UITheme.trim_num(sim.biomass_income, 1), int(left)])


func _live_toxins() -> String:
	if sim == null:
		return ""
	return Loc.t("TL_LIVE_TOXINS", [int(sim.toxins), UITheme.trim_num(sim.toxin_rate, 2)])


func _live_enemies() -> String:
	return Loc.t("TL_LIVE_ENEMIES", [_enemy_count()])


func _live_wall() -> String:
	var hp := 0
	if sim != null:
		var total := 0.0
		var n := 0
		for c in MapGen.plan_cells(MapGen.TUT_PLAN["wall"]):
			var o = sim.organ_at(c)
			if o != null and o.has_role("wall"):
				total += float(o.hp) / maxf(1.0, float(o.max_hp))
				n += 1
		if n > 0:
			hp = int(total / float(n) * 100.0)
	return Loc.t("TL_LIVE_WALL", [_enemy_count(), hp])


## S23..S25: the pulse and how full the trunk is by the heart. The percent is the vessel's
## strain (blood through it against what it holds, at this pulse): over 100 is the overload.
func _live_load() -> String:
	if sim == null:
		return ""
	return Loc.t("TL_LIVE_LOAD", [int(round(float(sim.heart_bpm))),
			int(round(_network_stress_at(Vector2i(13, 14)) * 100.0))])


func _network_stress_at(cell: Vector2i) -> float:
	if sim == null or sim.grid == null or sim.network == null or not sim.grid.in_bounds(cell):
		return 0.0
	var i: int = sim.grid.idx(cell)
	if i >= sim.network.stress.size():
		return 0.0
	return sim.network.stress[i]


## S29..S32: pathogens in the blood and how infected the second gut is (the organ the phages
## reach, and the one the lymph node then cleans).
func _live_branch() -> String:
	var n := 0
	if sim != null and sim.blood != null:
		n = sim.blood.count()
	return Loc.t("TL_LIVE_BLOOD", [n, _infection_percent("gut2")])


func _live_exam() -> String:
	var blood := 0
	if sim != null and sim.blood != null:
		blood = sim.blood.count()
	return Loc.t("TL_LIVE_EXAM", [_enemy_count(), blood])


func _live_repair() -> String:
	return Loc.t("TL_LIVE_REPAIR", [_hp_percent("mast"), _hp_percent("gland")])


func _live_gut_infection() -> String:
	return Loc.t("TL_LIVE_ANTIBIOTIC", [_infection_percent("gut1"), _infection_percent("gut2")])


func _infection_percent(key: String) -> int:
	var o = _plan_organ(key)
	if o == null:
		return 0
	return int(round(float(o.infection) * 100.0))


# ------------------------------------------------------------------ highlights

func _hl_breach() -> Array:
	if sim != null and sim.grid != null and not sim.grid.breaches.is_empty():
		return [sim.grid.breaches[0]]
	return []


func _hl_valve() -> Array:
	return [MapGen.TUT_PLAN["valve"]["at"]]


func _hl_stressed() -> Array:
	var cells: Array = []
	if sim != null and sim.network != null and sim.grid != null:
		for i in sim.network.order:
			if i < sim.network.stress.size() and sim.network.stress[i] > 1.0:
				cells.append(sim.grid.cell_of(i))
	if cells.is_empty():
		cells = [Vector2i(12, 14), Vector2i(13, 14), Vector2i(14, 14)]
	return cells


# ------------------------------------------------------------------ drawing

## Marks on the map, drawn under the HUD (see _build_ui): the blueprint of the current plan, a
## ring on each highlighted cell, a box around each highlighted organ.
func _draw_map_marks() -> void:
	if sim == null or sim.grid == null or _steps.is_empty() or _plan_overlay == null:
		return
	_canvas = _plan_overlay
	var data: Dictionary = _steps[_step]
	var pulse := 0.5 + 0.5 * sin(_pulse_time * 3.2)
	var tf: Transform2D = _plan_overlay.get_viewport().get_canvas_transform()
	_draw_blueprint(data, tf, pulse)
	for cell in _resolve_cells(data.get("highlight_cell", null)):
		if not (cell is Vector2i) or not sim.grid.in_bounds(cell):
			continue
		_draw_ring(tf * Grid.cell_center(cell), 21.0 + pulse * 4.0, pulse)
	for rect in _resolve_rects(data.get("highlight_rect", null)):
		if not (rect is Rect2i):
			continue
		_draw_box(_rect_on_screen(rect, tf).grow(4.0 + pulse * 2.0), pulse)


## Marks above the HUD: a box around each highlighted HUD part, and the edge arrow that points
## at the first map mark when it is off screen.
func _draw_highlight() -> void:
	if sim == null or sim.grid == null or _steps.is_empty() or _overlay == null:
		return
	_canvas = _overlay
	var data: Dictionary = _steps[_step]
	var pulse := 0.5 + 0.5 * sin(_pulse_time * 3.2)
	var tf: Transform2D = _overlay.get_viewport().get_canvas_transform()
	for ui_rect in _ui_rects(data.get("highlight_ui", null)):
		_draw_box(ui_rect.grow(5.0 + pulse * 2.0), pulse)
	var primary := _first_map_mark(data, tf)
	if primary.x < 0.0:
		return
	var viewport_size := _overlay.get_viewport_rect().size
	var safe_rect := Rect2(EDGE_MARGIN, EDGE_MARGIN,
			viewport_size.x - EDGE_MARGIN * 2.0, viewport_size.y - EDGE_MARGIN * 2.0)
	if not safe_rect.has_point(primary):
		_draw_edge_arrow(primary, safe_rect, pulse)


## Screen position of the step's first map mark (a highlighted cell, else the centre of a
## highlighted organ box), or (-1, -1) when it has none.
func _first_map_mark(data: Dictionary, tf: Transform2D) -> Vector2:
	for cell in _resolve_cells(data.get("highlight_cell", null)):
		if cell is Vector2i and sim.grid.in_bounds(cell):
			return tf * Grid.cell_center(cell)
	for rect in _resolve_rects(data.get("highlight_rect", null)):
		if rect is Rect2i:
			return _rect_on_screen(rect, tf).get_center()
	return Vector2(-1.0, -1.0)


## A rect of cells as a screen rect.
func _rect_on_screen(rect: Rect2i, tf: Transform2D) -> Rect2:
	var world_rect := Rect2(Vector2(rect.position) * float(Grid.CELL), Vector2(rect.size) * float(Grid.CELL))
	return _transform_rect(world_rect, tf)


func _draw_blueprint(data: Dictionary, tf: Transform2D, pulse: float) -> void:
	var key := str(data.get("plan", ""))
	if key == "" or not MapGen.TUT_PLAN.has(key):
		return
	_draw_plan_entry(MapGen.TUT_PLAN[key], 0.45, tf, pulse, true)
	if Input.is_key_pressed(KEY_TAB):
		var at := PLAN_ORDER.find(key)
		for i in range(at + 1, PLAN_ORDER.size()):
			var later: String = PLAN_ORDER[i]
			if MapGen.TUT_PLAN.has(later):
				_draw_plan_entry(MapGen.TUT_PLAN[later], 0.12, tf, pulse, false)


func _draw_plan_entry(e: Dictionary, alpha: float, tf: Transform2D, pulse: float, badge: bool) -> void:
	var kind := str(e.get("kind", ""))
	var cells: Array[Vector2i] = MapGen.plan_cells(e)
	var remaining: Array[Vector2i] = []
	for c in cells:
		if not _plan_cell_built(e, c):
			remaining.append(c)
	if remaining.is_empty():
		return
	var accent := Color(UITheme.ACCENT.r, UITheme.ACCENT.g, UITheme.ACCENT.b, 0.45 + pulse * 0.45)
	# the hotkey chip only while the player does not hold that tool yet (build steps pick it for
	# them, so it shows after a right-click / Esc, when the key is what they need to know)
	var show_badge: bool = badge and not TouchGestures.enabled() and _selected_tool() != _tool_for_entry(e)
	match kind:
		"organ":
			var tex := _organ_texture(str(e["id"]))
			var at: Vector2i = e["at"]
			var d: Dictionary = Defs.organ(str(e["id"]))
			var sz: Array = d.get("size", [1, 1])
			var footprint := Rect2(Vector2(at) * float(Grid.CELL),
					Vector2(float(sz[0]), float(sz[1])) * float(Grid.CELL))
			if tex != null:
				_canvas.draw_texture_rect(tex, _transform_rect(footprint.grow(-3.0), tf), false,
						Color(1.0, 1.0, 1.0, alpha))
			for c in remaining:
				var rect := _cell_screen_rect(c, tf).grow(-2.0)
				_draw_round_rect_outline(rect, 11.0, accent, 2.4)
			if show_badge:
				_draw_badge(_transform_rect(footprint, tf), false, _hotkey_for(kind, e), tf)
		"valve":
			for c in remaining:
				var center := _cell_center_screen(c, tf)
				_canvas.draw_circle(center, 12.0 * _zoom_scale(tf),
						Color(UITheme.PINK.r, UITheme.PINK.g, UITheme.PINK.b, alpha * 0.28))
				_canvas.draw_arc(center, 11.0 * _zoom_scale(tf), 0.0, TAU, 32, accent, 3.0, true)
				_canvas.draw_arc(center, 6.0 * _zoom_scale(tf), 0.0, TAU, 32,
						Color(UITheme.PINK.r, UITheme.PINK.g, UITheme.PINK.b, alpha), 2.0, true)
			if show_badge:
				# beside the branch, not on the vessel cells above / below it
				var vc: Vector2i = remaining[0]
				var on_column: bool = sim.grid.get_vessel(vc + Vector2i(0, -1)) != Grid.V_NONE \
						or sim.grid.get_vessel(vc + Vector2i(0, 1)) != Grid.V_NONE
				_draw_badge(_cell_screen_rect(vc, tf), on_column, _hotkey_for(kind, e), tf)
		_:
			var tint := Color(UITheme.PINK.r, UITheme.PINK.g, UITheme.PINK.b, alpha * 0.5)
			if kind == "artery":
				tint = Color(1.0, 0.34, 0.52, alpha * 0.55)
			elif kind == "wall":
				tint = Color(1.0, 0.72, 0.56, alpha * 0.55)
			for c in remaining:
				var rect := _cell_screen_rect(c, tf).grow(-3.0)
				_draw_round_rect(rect, 9.0 * _zoom_scale(tf), tint, accent, 1.8)
			if kind == "vessel" or kind == "artery" or kind == "wall":
				for i in range(cells.size() - 1):
					if not remaining.has(cells[i]) or not remaining.has(cells[i + 1]):
						continue
					var a := _cell_center_screen(cells[i], tf)
					var b := _cell_center_screen(cells[i + 1], tf)
					_draw_arrow((a + b) * 0.5, b - a,
							Color(UITheme.ACCENT.r, UITheme.ACCENT.g, UITheme.ACCENT.b, alpha))
			if show_badge:
				# outside the path, on the side it does not run to: above a horizontal start,
				# left of a vertical one, so the chip never sits on a cell still to be drawn
				var first: Vector2i = remaining[0]
				var k: int = cells.find(first)
				var step := Vector2i.ZERO
				if k >= 0 and k + 1 < cells.size():
					step = cells[k + 1] - first
				elif k > 0:
					step = first - cells[k - 1]
				_draw_badge(_cell_screen_rect(first, tf), step.y != 0, _hotkey_for(kind, e), tf)


func _plan_cell_built(e: Dictionary, c: Vector2i) -> bool:
	if sim == null or sim.grid == null:
		return false
	var kind := str(e.get("kind", ""))
	match kind:
		"organ":
			var o = sim.organ_at(c)
			return o != null and o.def_id == str(e["id"]) and o.cell == Vector2i(e["at"])
		"valve":
			return sim.grid.get_vessel(c) == Grid.V_VALVE
		"wall":
			var w = sim.organ_at(c)
			return w != null and w.has_role("wall")
		"artery":
			return sim.grid.get_vessel(c) == Grid.V_ARTERY
		_:
			return sim.grid.get_vessel(c) != Grid.V_NONE


func _hotkey_for(kind: String, e: Dictionary) -> String:
	match kind:
		"organ":
			return str(Defs.organ(str(e["id"])).get("hotkey", ""))
		"wall":
			return str(Defs.organ("membrane").get("hotkey", ""))
		"artery", "valve", "vessel":
			return str(Defs.vessel(kind).get("hotkey", ""))
	return ""


func _organ_texture(id: String) -> Texture2D:
	if _sprite_cache.has(id):
		return _sprite_cache[id]
	var path := "res://assets/sprites/organs/%s.png" % id
	if ResourceLoader.exists(path):
		var loaded: Resource = load(path)
		if loaded is Texture2D:
			_sprite_cache[id] = loaded
			return loaded
	return null


func _cell_screen_rect(c: Vector2i, tf: Transform2D) -> Rect2:
	var world := Rect2(Vector2(c) * float(Grid.CELL), Vector2(Grid.CELL, Grid.CELL))
	return _transform_rect(world, tf)


func _cell_center_screen(c: Vector2i, tf: Transform2D) -> Vector2:
	return tf * Grid.cell_center(c)


func _zoom_scale(tf: Transform2D) -> float:
	return clampf(tf.get_scale().x, 0.4, 2.0)


var _shape_box: StyleBoxFlat
var _badge_box: StyleBoxFlat
var _badge_font: Font

## A rounded rect as ONE primitive (a StyleBoxFlat), so no pixel of a translucent fill is blended
## twice: the old strips-plus-corner-circles build stacked alpha into dark lobes and a cross.
## A transparent `fill` draws only the border; `border_w` <= 0 draws only the fill.
func _draw_round_rect(rect: Rect2, radius: float, fill: Color,
		border: Color = Color(0, 0, 0, 0), border_w: float = 0.0) -> void:
	if _canvas == null or rect.size.x <= 0.5 or rect.size.y <= 0.5:
		return
	if _shape_box == null:
		_shape_box = StyleBoxFlat.new()
		_shape_box.anti_aliasing = true
	var rad: float = clampf(radius, 0.0, minf(rect.size.x, rect.size.y) * 0.5)
	_shape_box.set_corner_radius_all(int(floor(rad)))
	_shape_box.draw_center = fill.a > 0.0
	_shape_box.bg_color = fill
	var bw: int = int(round(border_w)) if border.a > 0.0 else 0
	_shape_box.set_border_width_all(bw)
	_shape_box.border_color = border
	if not _shape_box.draw_center and bw <= 0:
		return
	_canvas.draw_style_box(_shape_box, rect)


func _draw_round_rect_outline(rect: Rect2, radius: float, color: Color, width: float) -> void:
	_draw_round_rect(rect, radius, Color(0, 0, 0, 0), color, maxf(1.0, width))


## The hotkey chip of the current plan entry: a small dark key like the build bar's, with a
## capped size, placed just OUTSIDE `target` (the screen rect of what it labels): left of it when
## `beside` is true (a vertical path or a valve on a column), otherwise above it.
func _draw_badge(target: Rect2, beside: bool, hotkey: String, tf: Transform2D) -> void:
	if hotkey == "" or _canvas == null:
		return
	var zs: float = _zoom_scale(tf)
	var hs: float = clampf(9.0 * zs, 8.0, 12.0)   # half the chip's side: 16..24 px
	var gap: float = 2.0 + 2.0 * zs
	var center := Vector2(target.get_center().x, target.position.y - gap - hs)
	if beside:
		center = Vector2(target.position.x - gap - hs, target.get_center().y)
	var view := _canvas.get_viewport_rect()
	if not view.grow(hs * 2.0).has_point(center):
		return   # the plan is off screen: the card and the edge arrow lead there instead
	center = center.clamp(view.position + Vector2(hs + 2.0, hs + 2.0), view.end - Vector2(hs + 2.0, hs + 2.0))
	var rect := Rect2(center - Vector2(hs, hs), Vector2(hs, hs) * 2.0)
	if _badge_box == null:
		_badge_box = StyleBoxFlat.new()
		_badge_box.anti_aliasing = true
		_badge_box.draw_center = true
		_badge_box.bg_color = Color(UITheme.BG.r, UITheme.BG.g, UITheme.BG.b, 0.92)
		_badge_box.border_color = Color(UITheme.ACCENT.r, UITheme.ACCENT.g, UITheme.ACCENT.b, 0.85)
	_badge_box.set_corner_radius_all(int(round(hs * 0.5)))
	_badge_box.set_border_width_all(2 if hs >= 10.0 else 1)
	_canvas.draw_style_box(_badge_box, rect)
	if _badge_font == null:
		_badge_font = ArkArt.font(700)
	if _badge_font == null:
		_badge_font = ThemeDB.fallback_font
	if _badge_font == null:
		return
	var fs: int = maxi(9, int(round(hs * 1.15)))
	# draw_string takes the baseline: centre the glyph box (ascent above, descent below) in the chip
	var baseline: float = rect.position.y + (rect.size.y + _badge_font.get_ascent(fs) - _badge_font.get_descent(fs)) * 0.5
	_canvas.draw_string(_badge_font, Vector2(rect.position.x, baseline), hotkey,
			HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, fs, UITheme.TEXT)


func _draw_arrow(at: Vector2, delta: Vector2, color: Color) -> void:
	if _canvas == null or delta.length_squared() < 0.01:
		return
	var dir := delta.normalized()
	var side := Vector2(-dir.y, dir.x)
	var size := 7.0
	var points := PackedVector2Array([
		at + dir * size,
		at - dir * size * 0.5 + side * size * 0.7,
		at - dir * size * 0.5 - side * size * 0.7,
	])
	_canvas.draw_colored_polygon(points, color)


func _resolve_cells(value: Variant) -> Array:
	if value is Callable:
		var dynamic: Callable = value
		return dynamic.call() if dynamic.is_valid() else []
	if value is Vector2i:
		return [value]
	if value is Array:
		return value
	return []


func _resolve_rects(value: Variant) -> Array:
	if value is Callable:
		var dynamic: Callable = value
		return dynamic.call() if dynamic.is_valid() else []
	if value is Rect2i:
		return [value]
	if value is Array:
		return value
	return []


func _transform_rect(rect: Rect2, tf: Transform2D) -> Rect2:
	var a := tf * rect.position
	var b := tf * (rect.position + Vector2(rect.size.x, 0.0))
	var c := tf * (rect.position + Vector2(0.0, rect.size.y))
	var d := tf * (rect.position + rect.size)
	var low := Vector2(minf(minf(a.x, b.x), minf(c.x, d.x)), minf(minf(a.y, b.y), minf(c.y, d.y)))
	var high := Vector2(maxf(maxf(a.x, b.x), maxf(c.x, d.x)), maxf(maxf(a.y, b.y), maxf(c.y, d.y)))
	return Rect2(low, high - low)


func _ui_rects(value: Variant) -> Array:
	var out: Array = []
	if not (value is Array):
		return out
	var w = _world()
	if w == null or not ("hud" in w) or w.get("hud") == null:
		return out
	var hud = w.get("hud")
	for name in value:
		var key := str(name)
		if key == "_vitals":
			if "_vitals" in hud:
				var vitals: Dictionary = hud.get("_vitals")
				for entry in vitals.values():
					_add_control_rect(out, _dict_control(entry, "box"))
		elif key.begins_with("_vitals/"):
			if "_vitals" in hud:
				var vitals2: Dictionary = hud.get("_vitals")
				_add_control_rect(out, _dict_control(vitals2.get(key.trim_prefix("_vitals/"), {}), "box"))
		elif key.begins_with("_build_buttons/"):
			if "_build_buttons" in hud:
				var buttons: Dictionary = hud.get("_build_buttons")
				var target = buttons.get(key.trim_prefix("_build_buttons/"), null)
				if target == null and hud.touch != null:
					target = hud.touch.catalog
				_add_control_rect(out, target)
		elif key.begins_with("_ability_buttons/"):
			# one ability key (B, F); the whole ability panel when the key is not there
			var found := false
			if "_ability_buttons" in hud:
				var abilities: Dictionary = hud.get("_ability_buttons")
				var button = abilities.get(key.trim_prefix("_ability_buttons/"), null)
				if is_instance_valid(button) and button is Control:
					_add_control_rect(out, button)
					found = true
			if not found and "_ability_box" in hud:
				_add_control_rect(out, hud.get("_ability_box"))
		elif key == "_inspector_content_parent":
			if "_inspector_content" in hud:
				var content = hud.get("_inspector_content")
				if content != null and is_instance_valid(content) and content.get_parent() is Control:
					_add_control_rect(out, content.get_parent())
		elif key.begins_with("evolution."):
			if "evolution" in w and w.get("evolution") != null:
				var ev = w.get("evolution")
				if "_btn" in ev:
					_add_control_rect(out, ev.get("_btn"))
		elif key in hud:
			_add_control_rect(out, hud.get(key))
	return out


func _dict_control(entry: Variant, key: String):
	if entry is Dictionary:
		var d: Dictionary = entry
		return d.get(key, null)
	return null


func _add_control_rect(out: Array, control: Variant) -> void:
	if not is_instance_valid(control) or not (control is Control):
		return
	var c: Control = control
	if not c.visible or not c.is_inside_tree():
		return
	out.append(c.get_global_rect())


func _draw_ring(center: Vector2, radius: float, pulse: float) -> void:
	if _canvas == null:
		return
	var glow := Color(UITheme.ACCENT.r, UITheme.ACCENT.g, UITheme.ACCENT.b, 0.10 + pulse * 0.08)
	var ring := Color(UITheme.ACCENT.r, UITheme.ACCENT.g, UITheme.ACCENT.b, 0.62 + pulse * 0.32)
	_canvas.draw_circle(center, radius + 9.0, glow)
	_canvas.draw_arc(center, radius, 0.0, TAU, 48, ring, 3.0, true)
	_canvas.draw_arc(center, radius - 6.0, 0.0, TAU, 48, Color(ring.r, ring.g, ring.b, ring.a * 0.55), 1.5, true)


var _glow_box: StyleBoxFlat

## A target, not a selection: a soft rounded glow around it and four corner brackets.
func _draw_box(rect: Rect2, pulse: float) -> void:
	if _canvas == null:
		return
	var ring := Color(UITheme.ACCENT.r, UITheme.ACCENT.g, UITheme.ACCENT.b, 0.62 + pulse * 0.32)
	if _glow_box == null:
		_glow_box = StyleBoxFlat.new()
		_glow_box.bg_color = Color(0, 0, 0, 0)
		_glow_box.draw_center = false
		_glow_box.set_corner_radius_all(14)
		_glow_box.shadow_size = 10
		_glow_box.anti_aliasing = true
	_glow_box.shadow_color = Color(UITheme.ACCENT.r, UITheme.ACCENT.g, UITheme.ACCENT.b, 0.16 + pulse * 0.12)
	var r := rect.grow(6.0 + (0.0 if UIMotion.reduced() else pulse * 2.0))
	_canvas.draw_style_box(_glow_box, r)
	var arm: float = minf(14.0, minf(r.size.x, r.size.y) * 0.4)
	var corners := [
		[r.position, Vector2(1, 0), Vector2(0, 1)],
		[Vector2(r.end.x, r.position.y), Vector2(-1, 0), Vector2(0, 1)],
		[Vector2(r.position.x, r.end.y), Vector2(1, 0), Vector2(0, -1)],
		[r.end, Vector2(-1, 0), Vector2(0, -1)],
	]
	for k in corners:
		var p: Vector2 = k[0]
		var dx: Vector2 = k[1]
		var dy: Vector2 = k[2]
		_canvas.draw_polyline(PackedVector2Array([p + dx * arm, p, p + dy * arm]), ring, 3.0, true)


func _draw_edge_arrow(target: Vector2, safe_rect: Rect2, pulse: float) -> void:
	if _canvas == null:
		return
	var viewport_center := _canvas.get_viewport_rect().size * 0.5
	var direction := target - viewport_center
	if direction.length_squared() < 0.001:
		direction = Vector2.RIGHT
	direction = direction.normalized()
	var edge := target.clamp(safe_rect.position, safe_rect.end)
	var side := Vector2(-direction.y, direction.x)
	var size := 14.0 + pulse * 2.0
	_canvas.draw_circle(edge, size + 7.0, Color(UITheme.ACCENT.r, UITheme.ACCENT.g, UITheme.ACCENT.b, 0.16))
	var points := PackedVector2Array([
		edge + direction * size,
		edge - direction * size * 0.75 + side * size * 0.72,
		edge - direction * size * 0.75 - side * size * 0.72,
	])
	_canvas.draw_colored_polygon(points, Color(UITheme.ACCENT.r, UITheme.ACCENT.g, UITheme.ACCENT.b, 0.92))
