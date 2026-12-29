extends CanvasLayer
## Evolution: mutation tree panel (owner: agent "evolution").
## 4 branches x 3 tiers of sidegrade mutations bought with genes (1 gene per wave).
## Public API: setup(sim), toggle(), open(), close(), var is_open.
## Select a mutation on its horizontal track and review its trade-off before purchase.
## E or the button opens a centered tree panel, Esc closes it. While open the sim pauses.


class Connectors extends Control:
	var redraw_cb: Callable

	func _draw() -> void:
		if redraw_cb.is_valid():
			redraw_cb.call(self)


const DATA_PATH := "res://data/mutations.json"
const CARD_W := 198.0
const CARD_H := 140.0
## Mod keys where a multiplier ABOVE 1.0 helps the player (all others are costs when up).
const GOOD_WHEN_UP := [
	"vessel_capacity", "vessel_hp", "heart_output", "heart_range",
	"o2_out", "glucose_out", "biomass_out", "toxin_filter", "regen", "organ_hp",
	"lymph_rate", "nutrient_drain", "turret_damage", "turret_rate", "turret_range",
]

var sim
var is_open := false

var _branches: Array = []          # Array[Dictionary] straight from mutations.json
var _muts := {}                    # id -> mutation def
var _by_branch := {}               # branch id -> Array[String] of mutation ids by tier
var _branch_color := {}            # branch id -> Color

var _root: Control
var _btn: Button
var _detail: VBoxContainer
var _selected := "elastic_vessels"
var _badge: PanelContainer
var _badge_label: Label
var _dim: ColorRect
var _center: CenterContainer
var _columns: BoxContainer
var _window: PanelContainer
var _genes_label: Label
var _status: Label
var _lines: Connectors
var _grid: GridContainer
var _cards := {}                   # mutation id -> card, cost, colour and highlight state

var _prev_paused := false
var _clock := 0.0
var _last_genes := -1
var _anim_gen := 0
var _fill := {}                    # child mutation id -> 0..1, a connector filling after a purchase
var _status_tw: Tween


func _ready() -> void:
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not Loc.language_changed.is_connected(_on_language_changed):
		Loc.language_changed.connect(_on_language_changed)


func setup(s) -> void:
	sim = s
	_load_data()
	_build()


func _process(delta: float) -> void:
	_clock += delta
	if sim == null or _root == null:
		return
	if _btn != null and not bool(Game.settings.get("reduced_motion", false)):
		_btn.queue_redraw()   # its membrane breathes
	if _btn != null:
		# not over the pause / result card or the support window: those are modal
		_btn.visible = not is_open and not bool(sim.ended) and not _hud_blocking()
	_refresh_badge()
	if is_open and _lines != null:
		_lines.queue_redraw()


## True while the HUD shows a modal screen (pause, settings, result) or the support window.
func _hud_blocking() -> bool:
	if not is_inside_tree():
		return false
	var world = get_tree().current_scene
	if world == null:
		return false
	var hud = world.get("hud")
	if hud == null or not is_instance_valid(hud):
		return false
	if hud.has_method("is_menu_open") and bool(hud.call("is_menu_open")):
		return true
	var r = hud.get("_root")
	if r is Node and is_instance_valid(r) and (r as Node).get_node_or_null("SupportCover") != null:
		return true
	return false


# ------------------------------------------------------------------ public API

func toggle() -> void:
	if is_open:
		close()
	else:
		open()


func open() -> void:
	if is_open or sim == null or _center == null or bool(sim.ended):
		return
	_prev_paused = bool(sim.paused)
	sim.paused = true
	is_open = true
	_anim_gen += 1
	_dim.visible = true
	_center.visible = true
	_center.process_mode = Node.PROCESS_MODE_INHERIT
	_window.scale = Vector2.ONE
	if _status != null:
		_status.text = ""
	_refresh()
	UIMotion.open(_window, _dim)   # plays panel_open


## The pause flips back at once; the window powers down over ~0.14 s.
func close() -> void:
	if not is_open or sim == null:
		return
	is_open = false
	if is_instance_valid(sim):
		sim.paused = _prev_paused
	if _dim == null or _center == null:
		return
	_anim_gen += 1
	var gen := _anim_gen
	# a card clicked while the window fades out must not buy anything (the fade tween still runs)
	_center.process_mode = Node.PROCESS_MODE_DISABLED
	# UIMotion plays panel_close (the E key, the button or Esc alike)
	UIMotion.close(_window, _dim, func() -> void:
		if gen != _anim_gen or not is_instance_valid(_dim) or not is_instance_valid(_center):
			return
		_dim.visible = false
		_center.visible = false)


# ------------------------------------------------------------------ data

func _load_data() -> void:
	_branches = []
	_muts = {}
	_by_branch = {}
	_branch_color = {}
	if not FileAccess.file_exists(DATA_PATH):
		return
	var data = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
	if typeof(data) != TYPE_DICTIONARY:
		return
	var root: Dictionary = data
	var bl = root.get("branches", [])
	if typeof(bl) == TYPE_ARRAY:
		for b in bl:
			if typeof(b) == TYPE_DICTIONARY:
				var bd: Dictionary = b
				_branches.append(bd)
	var ml = root.get("mutations", {})
	if typeof(ml) == TYPE_DICTIONARY:
		_muts = ml
	for b2 in _branches:
		var bd2: Dictionary = b2
		var bid: String = str(bd2.get("id", ""))
		_branch_color[bid] = Defs.color(bd2, "color", UITheme.ACCENT)
		_by_branch[bid] = []
	for id in _muts:
		var d: Dictionary = _mut(str(id))
		var bid2: String = str(d.get("branch", ""))
		if _by_branch.has(bid2):
			var arr: Array = _by_branch[bid2]
			arr.append(str(id))
	for bid3 in _by_branch:
		var ids: Array = _by_branch[bid3]
		ids.sort_custom(_lower_tier_first)


func _lower_tier_first(a, b) -> bool:
	return int(_mut(str(a)).get("tier", 1)) < int(_mut(str(b)).get("tier", 1))


func _mut(id: String) -> Dictionary:
	return _muts.get(id, {})


# ------------------------------------------------------------------ ui build

func _build() -> void:
	_cards = {}
	_fill = {}
	for c in get_children():
		remove_child(c)
		c.queue_free()
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = ArkArt.theme()
	add_child(_root)
	_build_window()
	if TouchGestures.enabled():
		if not get_viewport().size_changed.is_connected(_fit_evolution):
			get_viewport().size_changed.connect(_fit_evolution, CONNECT_DEFERRED)
		_window.resized.connect(_fit_evolution, CONNECT_DEFERRED)
		_fit_evolution()
	_build_button()
	_dim.visible = is_open
	_center.visible = is_open
	_last_genes = -1
	_refresh_badge()
	_refresh()


func _build_button() -> void:
	_btn = Button.new()
	_btn.name = "EvoButton"
	_btn.anchor_left = 1.0
	_btn.anchor_top = 1.0
	_btn.anchor_right = 1.0
	_btn.anchor_bottom = 1.0
	_btn.offset_left = -239.0
	_btn.offset_top = -79.0
	_btn.offset_right = -16.0
	_btn.offset_bottom = -16.0
	_btn.focus_mode = Control.FOCUS_NONE
	_btn.tooltip_text = Loc.t("EVO_TITLE")
	_btn.add_theme_stylebox_override("normal", UITheme.organic_box(Color(0.55, 0.95, 0.85), 8, 26.0, 0.0, 41))
	_btn.add_theme_stylebox_override("hover", UITheme.organic_box(Color(0.6, 1.0, 0.9), 8, 26.0, 1.0, 41))
	_btn.add_theme_stylebox_override("pressed", UITheme.organic_box(UITheme.ACCENT, 8, 26.0, 1.0, 41))
	_btn.add_theme_stylebox_override("focus", UITheme.box(Color(0, 0, 0, 0), 25, Color(0, 0, 0, 0), 0, 8))
	_btn.pressed.connect(toggle)
	_root.add_child(_btn)

	var hb := HBoxContainer.new()
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 10)
	hb.set_anchors_preset(Control.PRESET_FULL_RECT)
	hb.offset_left = 12.0
	hb.offset_right = -12.0
	_btn.add_child(hb)

	hb.add_child(ArkArt.glyph("dna", 38))

	var lbl := Label.new()
	lbl.text = Loc.t("EVO_TITLE" if TouchGestures.enabled() else "EVO_BUTTON")
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_override("font", ArkArt.font(700))
	lbl.add_theme_font_size_override("font_size", 17)
	hb.add_child(lbl)

	_badge = PanelContainer.new()
	_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge.anchor_left = 1.0
	_badge.anchor_right = 1.0
	_badge.offset_left = -36.0
	_badge.offset_top = -10.0
	_badge.offset_right = -6.0
	_badge.offset_bottom = 20.0
	_badge.add_theme_stylebox_override("panel", UITheme.box(UITheme.PINK, 15, Color(1, 1, 1, 0.55), 2, 0))
	_btn.add_child(_badge)

	_badge_label = Label.new()
	_badge_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_badge_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_badge_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_badge_label.add_theme_font_override("font", ArkArt.font(800))
	_badge_label.add_theme_font_size_override("font_size", 14)
	_badge_label.add_theme_color_override("font_color", Color(0.16, 0.07, 0.13))
	_badge.add_child(_badge_label)


func _build_window() -> void:
	_dim = ColorRect.new()
	_dim.color = Color(0.018, 0.026, 0.088, 0.72)
	_dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_dim.visible = false
	_root.add_child(_dim)

	_center = CenterContainer.new()
	_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_center.visible = false
	_root.add_child(_center)

	_window = PanelContainer.new()
	_window.mouse_filter = Control.MOUSE_FILTER_STOP
	_window.add_theme_stylebox_override("panel", UITheme.window_box(20, UITheme.ACCENT))
	MonitorBox.animate(_window)
	_center.add_child(_window)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 12)
	_window.add_child(vb)

	# header: title | spacer | genes | close
	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 12)
	vb.add_child(hb)

	# the shared window title (expands) | genes | the one close key
	hb.add_child(UITheme.window_title(Loc.t("EVO_TITLE"), 34))
	hb.add_child(ArkArt.glyph("mutagen", 39))

	_genes_label = Label.new()
	_genes_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_genes_label.add_theme_font_override("font", ArkArt.font(700))
	_genes_label.add_theme_font_size_override("font_size", 19)
	_genes_label.add_theme_color_override("font_color", UITheme.AMBER)
	hb.add_child(_genes_label)

	hb.add_child(UITheme.close_key(close))

	var sep := ColorRect.new()
	sep.color = UITheme.BORDER
	sep.custom_minimum_size = Vector2(0, 2)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(sep)

	var body := BoxContainer.new()
	_columns = body
	body.add_theme_constant_override("separation", 21)
	vb.add_child(body)
	# Horizontal tracks with links behind the nodes.
	var area := PanelContainer.new()
	area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	area.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	body.add_child(area)

	_lines = Connectors.new()
	_lines.redraw_cb = _draw_connectors
	_lines.mouse_filter = Control.MOUSE_FILTER_IGNORE
	area.add_child(_lines)

	_grid = GridContainer.new()
	_grid.columns = 4
	_grid.add_theme_constant_override("h_separation", 25)
	_grid.add_theme_constant_override("v_separation", 18)
	_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	area.add_child(_grid)
	_build_tree()

	var detail_panel := PanelContainer.new()
	detail_panel.custom_minimum_size = Vector2(425, 0)
	detail_panel.add_theme_stylebox_override("panel", UITheme.card_box(Color(ArkArt.AQUA, 0.58), 18, 14))
	body.add_child(detail_panel)
	_detail = VBoxContainer.new()
	_detail.add_theme_constant_override("separation", 12)
	detail_panel.add_child(_detail)
	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.custom_minimum_size = Vector2(0, 20)
	_status.add_theme_color_override("font_color", UITheme.BAD)
	_status.add_theme_font_size_override("font_size", 15)
	vb.add_child(_status)

	var hint := Label.new()
	hint.text = Loc.t("EVO_HINT") + "    ·    " + TouchGestures.phrase("ARK_EVOLUTION_KEYS")
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_color_override("font_color", UITheme.TEXT_DIM)
	hint.add_theme_font_size_override("font_size", 14)
	vb.add_child(hint)



func _fit_evolution() -> void:
	if not is_inside_tree() or not is_instance_valid(_window):
		return
	_columns.vertical = PhoneLayout.portrait(get_viewport().get_visible_rect().size)
	PhoneLayout.dialog(_center, _window)


func _build_tree() -> void:
	# Each branch occupies one horizontal track. Its nodes keep their data order.
	for raw in _branches:
		var branch: Dictionary = raw
		var bid := str(branch.get("id", ""))
		var bc: Color = _branch_color.get(bid, UITheme.ACCENT)
		var label := Label.new()
		label.text = Loc.field(branch, "name")
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.custom_minimum_size = Vector2(184, 56)
		label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.add_theme_font_override("font", ArkArt.font(700))
		label.add_theme_font_size_override("font_size", 18)
		label.add_theme_color_override("font_color", bc)
		label.add_theme_stylebox_override("normal", UITheme.kbox(Color(bc, 0.09), 13, Color(bc, 0.52), 1, 5))
		_grid.add_child(label)
		var ids: Array = _by_branch.get(bid, [])
		for tier in 3:
			if tier >= ids.size():
				_grid.add_child(Control.new())
				continue
			_grid.add_child(_make_card(str(ids[tier])))


func _make_card(id: String) -> Button:
	var d: Dictionary = _mut(id)
	var bid := str(d.get("branch", ""))
	var bc: Color = _branch_color.get(bid, UITheme.ACCENT)
	var card := Button.new()
	card.custom_minimum_size = Vector2(CARD_W, CARD_H)
	card.focus_mode = Control.FOCUS_NONE
	card.tooltip_text = Loc.field(d, "desc")
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var vb := VBoxContainer.new()
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 3)
	card.add_child(vb)
	vb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	vb.offset_left = 6.0
	vb.offset_right = -6.0
	vb.add_child(ArkArt.glyph(str(ArkArt.MUTATIONS.get(id, "dna")), 62))
	var name_l := _caption(Loc.field(d, "name"), 16, bc.lightened(0.45), 650)
	name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vb.add_child(name_l)
	var cost_l := _caption("", 14, UITheme.AMBER, 650)
	vb.add_child(cost_l)
	card.pressed.connect(_select_mutation.bind(id))
	# one box per card for every state: its colours and halo are set (and tweened) in _paint_card
	var box := UITheme.sbox(Color(UITheme.BG_LIGHT, 0.85), 12, bc, 2, 6)
	for st in ["normal", "hover", "pressed", "disabled"]:
		card.add_theme_stylebox_override(st, box)
	card.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_cards[id] = {"card": card, "cost": cost_l, "color": bc, "box": box,
		"state": "available", "hv": 0.0, "flash": 0.0}
	card.mouse_entered.connect(_on_card_hover.bind(id, true))
	card.mouse_exited.connect(_on_card_hover.bind(id, false))
	card.button_down.connect(func() -> void:
		if UIMotion.reduced() or card.disabled:
			return
		card.pivot_offset = card.size * 0.5
		card.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).tween_property(card, "scale", Vector2(0.97, 0.97), 0.05))
	card.button_up.connect(func() -> void:
		if UIMotion.reduced():
			card.scale = Vector2.ONE
			return
		card.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS).tween_property(card, "scale", Vector2.ONE, 0.16) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT))
	_apply_card_style(id, "available")
	return card


func _apply_card_style(id: String, state: String) -> void:
	if not _cards.has(id):
		return
	var e: Dictionary = _cards[id]
	e["state"] = state
	var card: Button = e["card"]
	card.modulate = Color(1, 1, 1, 0.75) if state == "locked" else Color(1, 1, 1, 1)
	_paint_card(id)


## Colours of a card from its state, its hover blend (hv 0..1) and a purchase flash (extra halo).
func _paint_card(id: String) -> void:
	var e: Dictionary = _cards[id]
	var box: MonitorBox = e["box"]
	var bc: Color = e["color"]
	var hv: float = float(e["hv"])
	var halo := 0.0
	match str(e["state"]):
		"owned":
			box.bg_color = UITheme.BG_LIGHT.lerp(bc, 0.32)
			box.border_color = bc.lightened(0.15)
			box.border_w = 2.0
			halo = 0.9
		"locked":
			box.bg_color = UITheme.BG_LIGHT.darkened(0.4)
			box.border_color = Color(bc, 0.22)
			box.border_w = 1.0
		_:  # available: outlined and clickable, it lights up under the mouse
			box.bg_color = Color(UITheme.BG_LIGHT, 0.85).lerp(UITheme.BG_LIGHT.lightened(0.14), hv)
			box.border_color = bc.lerp(bc.lightened(0.25), hv)
			box.border_w = 2.0
			halo = 0.7 * hv
	if id == _selected:
		box.bg_color = ArkArt.INK.lerp(bc, 0.22)
		box.border_color = bc.lightened(0.44)
		box.border_w = 2.5
		halo = 1.0
	box.accent = Color(box.border_color, clampf(box.border_color.a * 2.2 + 0.15, 0.35, 0.95))
	box.halo = halo + float(e["flash"])
	var card: Button = e["card"]
	if is_instance_valid(card):
		card.queue_redraw()


func _on_card_hover(id: String, on: bool) -> void:
	if not _cards.has(id):
		return
	var e: Dictionary = _cards[id]
	if on and str(e["state"]) == "available":
		Audio.play_sfx("hover")
	var target := 1.0 if on else 0.0
	var set_hv := func(v: float) -> void:
		if _cards.has(id):
			_cards[id]["hv"] = v
			_paint_card(id)
	if UIMotion.reduced():
		set_hv.call(target)
		return
	var card: Button = e["card"]
	card.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS) \
		.tween_method(set_hv, float(e["hv"]), target, 0.12 if on else 0.16)


## A short extra halo on a card (bought, or newly reachable), fading from `from` to 0.
func _flash_card(id: String, from: float, dur: float) -> void:
	if not _cards.has(id):
		return
	var card: Button = _cards[id]["card"]
	var set_flash := func(v: float) -> void:
		if _cards.has(id):
			_cards[id]["flash"] = v
			_paint_card(id)
	card.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS) \
		.tween_method(set_flash, from, 0.0, dur).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


# ------------------------------------------------------------------ refresh

func _refresh() -> void:
	if sim == null:
		return
	for id in _cards:
		var sid: String = str(id)
		var entry: Dictionary = _cards[sid]
		var cost_l: Label = entry["cost"]
		var d: Dictionary = _mut(sid)
		var cost: int = int(d.get("cost", 1))
		var owned: bool = sim.mutations.has(sid)
		var req_ok := true
		for r in d.get("requires", []):
			if not sim.mutations.has(str(r)):
				req_ok = false
				break
		if owned:
			_apply_card_style(sid, "owned")
			cost_l.text = Loc.t("EVO_OWNED")
			cost_l.add_theme_color_override("font_color", UITheme.GOOD)
		elif not req_ok:
			_apply_card_style(sid, "locked")
			cost_l.text = Loc.t("EVO_COST", [cost])
			cost_l.add_theme_color_override("font_color", UITheme.TEXT_DIM)
		else:
			var afford: bool = int(sim.genes) >= cost
			_apply_card_style(sid, "available")
			cost_l.text = Loc.t("EVO_COST", [cost])
			var col: Color = UITheme.AMBER if afford else UITheme.BAD
			cost_l.add_theme_color_override("font_color", col)
	_refresh_detail()
	if _genes_label != null:
		_genes_label.text = Loc.t("EVO_GENES", [int(sim.genes)])
	if _lines != null:
		_lines.queue_redraw()


func _caption(contents: String, fs: int, color: Color, weight: int = 500) -> Label:
	var caption := Label.new()
	caption.text = contents
	caption.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.add_theme_font_override("font", ArkArt.font(weight))
	caption.add_theme_font_size_override("font_size", fs)
	caption.add_theme_color_override("font_color", color)
	return caption


func _select_mutation(id: String) -> void:
	if not is_open or not _cards.has(id):
		return
	_selected = id
	_status.text = ""
	Audio.play_sfx("hover")
	for mid in _cards:
		_paint_card(str(mid))
	_refresh_detail()
	UIMotion.refresh(_detail)


func _refresh_detail() -> void:
	if _detail == null or _cards.is_empty():
		return
	if not _cards.has(_selected):
		_selected = str(_cards.keys()[0])
	for child in _detail.get_children():
		_detail.remove_child(child)
		child.queue_free()
	var data: Dictionary = _mut(_selected)
	var ink: Color = _cards[_selected]["color"]
	var tex := ArkArt.icon(str(ArkArt.MUTATIONS.get(_selected, "dna")))
	var display := ArkArt.Specimen.new(tex, ink, 191)
	_detail.add_child(display)
	var heading := _caption(Loc.field(data, "name"), 25, ArkArt.BRIGHT, 750)
	heading.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.add_child(heading)
	var desc := _caption(Loc.field(data, "desc"), 16, UITheme.TEXT_DIM)
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail.add_child(desc)
	var sep := ColorRect.new()
	sep.color = Color(ink, 0.5)
	sep.custom_minimum_size.y = 1
	_detail.add_child(sep)
	var effects: Dictionary = data.get("effects", {})
	for effect in effects:
		var multiplier := float(effects[effect])
		var txt := _pct(multiplier) + "  " + Loc.t("MK_" + str(effect).to_upper())
		var metric := _caption(txt, 18, _effect_color(str(effect), multiplier), 700)
		metric.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail.add_child(metric)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail.add_child(spacer)
	var reason: String = sim.can_mutate(_selected)
	if reason != "" and reason != "E_OWNED":
		var explain := Loc.t(reason)
		if reason == "E_REQUIRES":
			for req in data.get("requires", []):
				if not sim.mutations.has(req):
					explain = Loc.t("EVO_REQUIRES", [Loc.field(_mut(str(req)), "name")])
					break
		var req_l := _caption(explain, 15, UITheme.WARN, 600)
		req_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_detail.add_child(req_l)
	var apply := Button.new()
	apply.focus_mode = Control.FOCUS_NONE
	apply.disabled = reason != ""
	apply.custom_minimum_size.y = 60
	apply.text = Loc.t("EVO_OWNED") if reason == "E_OWNED" else Loc.t("ARK_APPLY", [int(data.get("cost", 1))])
	if reason != "E_OWNED":
		apply.icon = ArkArt.icon("mutagen")
		apply.icon_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		apply.add_theme_constant_override("icon_max_width", 37)
	apply.pressed.connect(_on_card_pressed.bind(_selected))
	ArkArt.primary(apply, 22)
	_detail.add_child(apply)


func _input(event: InputEvent) -> void:
	if not is_open or _cards.is_empty() or not event is InputEventKey:
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		if sim.can_mutate(_selected) == "":
			_on_card_pressed(_selected)
		else:
			_reject_card(_selected)
	elif key.keycode in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
		var ids := _cards.keys()
		var index := ids.find(_selected)
		var x := index % 3
		var y := floori(index / 3.0)
		x = posmod(x + int(key.keycode == KEY_RIGHT) - int(key.keycode == KEY_LEFT), 3)
		y = posmod(y + int(key.keycode == KEY_DOWN) - int(key.keycode == KEY_UP), _branches.size())
		_select_mutation(str(ids[mini(y * 3 + x, ids.size() - 1)]))
	else:
		return
	get_viewport().set_input_as_handled()


func _refresh_badge() -> void:
	if _badge == null or _badge_label == null:
		return
	var g: int = int(sim.genes)
	# visibility first: the first gene (0 -> 1) makes the badge appear, and that is the one to pop
	_badge.visible = g > 0 and not bool(sim.ended)
	if g != _last_genes:
		var arrived: bool = _last_genes >= 0 and g > _last_genes
		_last_genes = g
		_badge_label.text = str(g)
		if arrived:
			_pop_badge()
		if _genes_label != null and is_open:
			_genes_label.text = Loc.t("EVO_GENES", [g])
	if _can_buy_any():
		var reduced: bool = bool(Game.settings.get("reduced_motion", false))
		var a: float = 1.0 if reduced else 0.72 + 0.28 * sin(_clock * 3.2)
		_badge.modulate = Color(1, 1, 1, a)
	else:
		_badge.modulate = Color(1, 1, 1, 1)


## A new gene arrived: the badge pops (it is not in a container, so it can scale).
func _pop_badge() -> void:
	if UIMotion.reduced() or _badge == null or not _badge.is_visible_in_tree():
		return
	var b := _badge
	b.pivot_offset = b.size * 0.5
	b.scale = Vector2.ONE * 0.3
	var tw := b.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(b, "scale", Vector2.ONE * 1.6, 0.12).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(b, "scale", Vector2.ONE, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _can_buy_any() -> bool:
	if sim == null:
		return false
	for id in _muts:
		var err: String = sim.can_mutate(str(id))
		if err == "":
			return true
	return false


# ------------------------------------------------------------------ drawing

func _draw_connectors(canvas: Control) -> void:
	if sim == null:
		return
	var inv: Transform2D = canvas.get_global_transform().affine_inverse()
	for b in _branches:
		var bd: Dictionary = b
		var bid: String = str(bd.get("id", ""))
		var bc: Color = _branch_color.get(bid, UITheme.ACCENT)
		var ids: Array = _by_branch.get(bid, [])
		for i in range(ids.size() - 1):
			var pa: String = str(ids[i])
			var pb: String = str(ids[i + 1])
			if not _cards.has(pa) or not _cards.has(pb):
				continue
			var ca: Control = _cards[pa]["card"]
			var cb: Control = _cards[pb]["card"]
			if ca == null or cb == null or ca.size.y <= 0.0:
				continue
			var p1: Vector2 = inv * ca.get_global_transform() * Vector2(ca.size.x + 1.0, ca.size.y * 0.5)
			var p2: Vector2 = inv * cb.get_global_transform() * Vector2(-1.0, cb.size.y * 0.5)
			var parent_owned: bool = sim.mutations.has(pa)
			var child_owned: bool = sim.mutations.has(pb)
			var col := Color(bc, 0.2)
			if parent_owned and child_owned:
				col = Color(bc, 0.85)
			elif parent_owned:
				col = Color(bc, 0.45)
			if _fill.has(pb):
				# just bought the parent: the new colour runs down the link, a bright head in front
				var f: float = float(_fill[pb])
				var head: Vector2 = p1.lerp(p2, f)
				canvas.draw_line(p1, p2, Color(bc, 0.2), 3.0, true)
				canvas.draw_line(p1, head, col.lightened(0.2), 3.0, true)
				canvas.draw_circle(p1, 3.0, col)
				canvas.draw_circle(p2, 3.0, Color(bc, 0.2) if f < 1.0 else col)
				if f < 1.0:
					canvas.draw_circle(head, 6.0, Color(bc.lightened(0.4), 0.35))
					canvas.draw_circle(head, 4.0, Color(1, 1, 1, 0.9))
				continue
			canvas.draw_line(p1, p2, col, 3.0, true)
			canvas.draw_circle(p1, 3.0, col)
			canvas.draw_circle(p2, 3.0, col)


# ------------------------------------------------------------------ interaction

func _unhandled_input(event: InputEvent) -> void:
	if sim == null:
		return
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	if key.keycode == KEY_ESCAPE and is_open:
		close()
		get_viewport().set_input_as_handled()
	elif key.keycode == KEY_E and not bool(sim.ended) and (is_open or not _hud_blocking()):
		# E does nothing under the pause / result card or the support window
		toggle()
		get_viewport().set_input_as_handled()


func _on_card_pressed(id: String) -> void:
	if sim == null or not is_open or _selected != id:
		return
	var err: String = sim.can_mutate(id)
	if err != "":
		Audio.play_sfx("error")
		_show_status(Loc.t(err), UITheme.BAD, false)
		_reject_card(id)
		return
	var genes_before: int = int(sim.genes)
	if sim.apply_mutation(id):
		Audio.play_sfx("mutation")
		_refresh()
		_celebrate(id, genes_before - int(sim.genes))
	else:
		Audio.play_sfx("error")
		_reject_card(id)


## In-panel line under the tree: the confirmation (fades after 2 s) or the reason a card refused.
func _show_status(text: String, color: Color, fade: bool) -> void:
	if _status == null:
		return
	if _status_tw != null and _status_tw.is_valid():
		_status_tw.kill()
	_status.text = text
	_status.add_theme_color_override("font_color", color)
	_status.modulate.a = 1.0
	if not fade:
		return
	var st := _status
	_status_tw = st.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	_status_tw.tween_interval(2.0)
	_status_tw.tween_property(st, "modulate:a", 0.0, 0.5)
	_status_tw.tween_callback(func() -> void:
		st.text = ""
		st.modulate.a = 1.0)


## A purchase lands: the card glows and punches, the links to what it opens fill with colour,
## "−N" leaves the gene counter, and the panel itself says what took hold.
func _celebrate(id: String, spent: int) -> void:
	_show_status(Loc.t("N_MUTATION", [Loc.field(_mut(id), "name")]), UITheme.GOOD, true)
	_flash_card(id, 1.3, 0.6)
	_flash_genes_label()
	if UIMotion.reduced() or not _cards.has(id):
		return
	var card: Button = _cards[id]["card"]
	card.pivot_offset = card.size * 0.5
	var tw := card.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_property(card, "scale", Vector2.ONE * 1.07, 0.08)
	tw.tween_property(card, "scale", Vector2.ONE, 0.25).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if spent > 0 and _genes_label != null and _root != null:
		var gp: Vector2 = _genes_label.global_position - _root.global_position
		UIMotion.float_label(_root, gp + Vector2(_genes_label.size.x * 0.5 - 10.0, -6.0), "–%d" % spent, UITheme.AMBER, 20)
	# the links down to the cards this one opens
	for cid in _cards:
		var reqs = _mut(str(cid)).get("requires", [])
		if typeof(reqs) != TYPE_ARRAY or not (reqs as Array).has(id):
			continue
		var child := str(cid)
		_fill[child] = 0.0
		var set_fill := func(v: float) -> void:
			_fill[child] = v
			if _lines != null:
				_lines.queue_redraw()
		var ft := card.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
		ft.tween_method(set_fill, 0.0, 1.0, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		ft.tween_callback(func() -> void:
			_fill.erase(child)
			_flash_card(child, 1.2, 0.4)
			if _lines != null:
				_lines.queue_redraw())


## The gene counter blinks amber → white → amber as genes are spent.
func _flash_genes_label() -> void:
	if _genes_label == null:
		return
	var gl := _genes_label
	var set_c := func(v: float) -> void:
		gl.add_theme_color_override("font_color", UITheme.AMBER.lerp(Color.WHITE, v))
	var tw := gl.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	tw.tween_method(set_c, 0.0, 1.0, 0.1)
	tw.tween_method(set_c, 1.0, 0.0, 0.35)


## A refused card: a short shake and its cost line flashes red.
func _reject_card(id: String) -> void:
	if not _cards.has(id):
		return
	var e: Dictionary = _cards[id]
	var card: Button = e["card"]
	var cost_l: Label = e["cost"]
	# a click while the last rejection still plays: stop it and start again from the card's rest
	# state (otherwise the shake would settle off its slot and the cost line keep a red tint)
	var old_c: Tween = e.get("rej_c")
	if old_c != null and old_c.is_valid():
		old_c.kill()
		cost_l.add_theme_color_override("font_color", e["rej_col"])
	var old_s: Tween = e.get("rej_s")
	if old_s != null and old_s.is_valid():
		old_s.kill()
		card.position.x = float(e["rej_x"])
	var keep: Color = cost_l.get_theme_color("font_color")
	e["rej_col"] = keep
	var set_c := func(v: float) -> void:
		if is_instance_valid(cost_l):
			cost_l.add_theme_color_override("font_color", keep.lerp(UITheme.BAD.lightened(0.3), v))
	var ct := cost_l.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	ct.tween_method(set_c, 1.0, 0.0, 0.5)
	e["rej_c"] = ct
	if UIMotion.reduced():
		return
	var x0: float = card.position.x
	e["rej_x"] = x0
	var tw := card.create_tween().set_pause_mode(Tween.TWEEN_PAUSE_PROCESS)
	for dx in [6.0, -5.0, 3.0, 0.0]:
		tw.tween_property(card, "position:x", x0 + float(dx), 0.06)
	e["rej_s"] = tw


func _on_language_changed() -> void:
	if sim != null:
		_build()


# ------------------------------------------------------------------ helpers

func _pct(m: float) -> String:
	var p: int = int(round((m - 1.0) * 100.0))
	if p >= 0:
		return "+" + str(p) + "%"
	return str(p) + "%"


func _effect_color(key: String, m: float) -> Color:
	if is_zero_approx(m - 1.0):
		return UITheme.TEXT_DIM
	var up_good: bool = GOOD_WHEN_UP.has(key)
	var good: bool = (m > 1.0 and up_good) or (m < 1.0 and not up_good)
	return UITheme.GOOD if good else UITheme.BAD
