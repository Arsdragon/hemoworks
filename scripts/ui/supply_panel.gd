extends Panel
## A quote is inspected while the time-frozen chart is visible. Switching
## materials rebuilds only the projection. Confirm revalidates the whole job.

signal cancelled
signal placed(point: Vector2)

const SEA := Color("#61f7e2")
const DIM := Color("#b4cfdf")
const PINK := Color("#ff829c")
const GOLD := Color("#ffcf79")
const WHITE := Color("#f4f8ff")
const MATERIALS := ["vessel", "artery"]

var target: Organ
var cells: Array[Vector2i] = []
var kind := "vessel"
var before: SupplyPlan
var after: SupplyPlan
var _host
var _sim: Sim
var _tool
var _materials: Array[Button] = []
var _old: Array[Label] = []
var _new: Array[Label] = []
var _name: Label
var _subtitle: Label
var _organ: TextureRect
var _advice: Label
var _confirm: Button

func setup(owner_map, sim: Sim, build_tool) -> void:
	_host = owner_map
	_tool = build_tool
	_sim = sim
	name = "SupplyPanel"
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_force_pass_scroll_events = false
	add_theme_stylebox_override("panel", UITheme.sbox(Color("#0b162b"), 12, Color(SEA, 0.48), 1, 0))
	_host._label(self, Rect2(20, 9, 447, 29), 16, SEA, 680).text = Loc.t("PLAN_TITLE")
	_organ = _host._image(self, "", Rect2(15, 43, 65, 65))
	_name = _host._label(self, Rect2(94, 38, 372, 43), 26, WHITE, 740)
	_subtitle = _host._label(self, Rect2(95, 79, 355, 26), 17, DIM)
	for i in MATERIALS.size():
		var id: String = MATERIALS[i]
		var title := Loc.field(Defs.vessel(id), "name") + ("" if TouchGestures.enabled() else ("   V" if i == 0 else "   R"))
		var b: Button = _host._key(self, Rect2(18 + 233 * i, 122, 218, 53), title, quote.bind(id))
		b.icon = ArkArt.icon(id)
		b.add_theme_constant_override("icon_max_width", 40)
		_materials.append(b)
	_host._label(self, Rect2(224, 182, 104, 28), 15, DIM, 510, HORIZONTAL_ALIGNMENT_RIGHT).text = Loc.t("PLAN_BEFORE")
	_host._label(self, Rect2(354, 182, 113, 28), 15, SEA, 590, HORIZONTAL_ALIGNMENT_RIGHT).text = Loc.t("PLAN_AFTER")
	for i in 3:
		var y := 211 + i * 43
		var row := ColorRect.new()
		row.color = Color(SEA, 0.055 if i % 2 == 0 else 0.016)
		_host._slot(self, row, Rect2(12, y, 463, 41))
		_host._image(self, ["biomass", "rbc", "vessel"][i], Rect2(20, y+7, 27, 27))
		_host._label(self, Rect2(57, y, 192, 41), 17, WHITE).text = Loc.t(["PLAN_MASS", "PLAN_FLOW", "PLAN_MAX"][i])
		_old.append(_host._label(self, Rect2(235, y, 93, 41), 19, DIM, 640, HORIZONTAL_ALIGNMENT_RIGHT))
		_new.append(_host._label(self, Rect2(352, y, 115, 41), 19, SEA, 730, HORIZONTAL_ALIGNMENT_RIGHT))
	_advice = _host._label(self, Rect2(22, 343, 445, 83), 17, WHITE)
	_advice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_confirm = _host._key(self, Rect2(18, 433, 452, 55), "", confirm, SEA, 20)
	_confirm.icon = ArkArt.icon("biomass")
	_confirm.add_theme_constant_override("icon_max_width", 28)
	_host._paint_key(_confirm, SEA, true)
	_host._key(self, Rect2(18, 498, 452, 44), TouchGestures.phrase("PLAN_BACK"), cancelled.emit, DIM, 16)
	hide()

func start(o: Organ) -> void:
	target = o
	before = SupplyPlan.new(_sim)
	cells = before.connect_to(o.id)
	_name.text = Loc.field(o.def, "name")
	_organ.texture = ArkArt.icon(o.def_id)
	_subtitle.text = Loc.t("PLAN_CELLS", [cells.size()])
	show()
	quote("vessel", false)

func clear() -> void:
	hide()
	target = null
	before = null
	after = null
	cells = []
	_host.chart.display_plan(Vector2.INF, cells, null)

func quote(material: String, sound: bool = true) -> void:
	if not visible or target == null:
		return
	if sound:
		Audio.play_sfx("click")
	kind = material
	after = SupplyPlan.new(_sim, cells, kind)
	var proposed: Organ = after.by_id[target.id]
	var previous: Organ = before.by_id[target.id]
	var why := SupplyPlan.validate(_sim, cells, kind)
	if previous.connected:
		why = "PLAN_HEALTHY"
	elif not proposed.connected:
		why = "PLAN_NO_PATH"
	var cost := cells.size() * _sim.vessel_cost(kind)
	for i in 2:
		_host._paint_key(_materials[i], SEA, kind == MATERIALS[i])
		_materials[i].disabled = cells.is_empty()
	_show_row(0, UITheme.trim_num(_sim.biomass, 2), UITheme.trim_num(_sim.biomass - cost, 2),
			PINK if cost > _sim.biomass else GOLD)
	_show_row(1, _pct(previous.perfusion), _pct(proposed.perfusion), SEA if proposed.perfusion >= 0.99 else GOLD)
	_show_row(2, _pct(before.network.max_stress), _pct(after.network.max_stress),
			PINK if after.network.max_stress > 1.0 else SEA)
	_advice.text = Loc.t(why if why != "" else _warning())
	_advice.add_theme_color_override("font_color", PINK if why != "" else GOLD if _warning() != "PLAN_TRACK" else WHITE)
	_confirm.disabled = why != ""
	_confirm.text = TouchGestures.phrase("PLAN_CONFIRM", [UITheme.trim_num(cost, 2)]) if not cells.is_empty() else Loc.t("PLAN_TITLE")
	_host.chart.display_plan(target.center(), cells, after)
	_host.chart.tick(_host._clock)

func _warning() -> String:
	if after.network.max_stress > 1.0:
		return "PLAN_ALERT"
	if target.infection > 0.0 or _sim.blood.count() > 0:
		return "PLAN_SICK"
	if _sim.grid.valve_closed.has(1):
		return "PLAN_GATE"
	for cell in cells:
		if _sim.grid.get_tissue(cell) == Grid.T_NUTRIENT and _sim.grid.nutrient[_sim.grid.idx(cell)] > 0.0:
			return "PLAN_THROUGH"
	return "PLAN_TRACK"

func _pct(number: float) -> String:
	return "%d%%" % roundi(100.0 * number)

func _show_row(i: int, old: String, next: String, hue: Color) -> void:
	_old[i].text = old
	_new[i].text = next
	_new[i].add_theme_color_override("font_color", hue)

func confirm() -> void:
	if not visible or target == null or _confirm.disabled:
		return
	if not _sim.organ_by_id.has(target.id) or not _tool.build_plan(cells, kind):
		_advice.text = Loc.t("PLAN_CHANGED")
		_advice.add_theme_color_override("font_color", PINK)
		_confirm.disabled = true
		Audio.play_sfx("error")
		return
	_sim.notify.emit(TouchGestures.phrase("PLAN_OK", [Loc.field(target.def, "name")]), "good")
	placed.emit(target.center())
