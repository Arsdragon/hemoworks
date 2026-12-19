extends Node
## The symbiont's rare quips: a light joke now and then, only in a calm moment (no enemies on the
## field, not the tutorial). The first one comes after ~5 minutes of play, then one every 7-11
## minutes, never the same one twice in a game. Texts: locale/quips.json (QUIP_1..QUIP_n).

const COUNT := 12
const FIRST_MIN := 270.0
const FIRST_MAX := 360.0
const GAP_MIN := 420.0
const GAP_MAX := 660.0

var sim
var _next := 0.0
var _left: Array = []

func setup(s) -> void:
	sim = s
	_next = float(s.time) + randf_range(FIRST_MIN, FIRST_MAX)
	for i in COUNT:
		_left.append(i + 1)
	_left.shuffle()

func _process(_delta: float) -> void:
	if sim == null or bool(sim.ended) or bool(sim.paused) or str(sim.mode) == "tutorial" or _left.is_empty():
		return
	if float(sim.time) < _next:
		return
	var world = get_parent()
	if world != null and world.get("enemies") != null and int(world.enemies.count()) > 0:
		_next = float(sim.time) + 15.0   # wait for a lull
		return
	var n: int = int(_left.pop_back())
	sim.notify.emit(Loc.t("QUIP_%d" % n), "info")
	_next = float(sim.time) + randf_range(GAP_MIN, GAP_MAX)
