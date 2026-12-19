extends Node
## Trailer footage: on the tutorial map, builds MapGen.TUT_PLAN piece by piece (organs grow in,
## the pulse spreads), the camera slowly pulls back, then a wave hits the fortified base and the
## antibiotic flash cleans the blood. Run with --mode=tutorial --showcase and Godot --write-movie.

var world
var sim: Sim
var _t := 0.0
var _keys: Array = []
var _next := 0
var _phase := "build"
var _wave_t := 0.0

const STEP := 1.1

func setup(w, _args: Dictionary) -> void:
	world = w
	sim = w.sim
	sim.biomass = 99999.0
	if w.tutorial:
		w.tutorial.queue_free()
		w.tutorial = null
	sim.paused = false   # the tutorial paused the sim for its first info card
	if w.hud:
		w.hud.visible = false
	_keys = MapGen.TUT_PLAN.keys()
	w.camera.zoom = Vector2.ONE * 1.6
	w.camera.position = Grid.cell_center(MapGen.TUT_HEART + Vector2i(2, 1))

func _process(delta: float) -> void:
	_t += delta
	var cam: Camera2D = world.camera
	match _phase:
		"build":
			# slow pull back toward the whole base while it grows
			var k := clampf(_t / (STEP * _keys.size()), 0.0, 1.0)
			cam.zoom = Vector2.ONE * lerpf(1.6, 0.95, smoothstep(0.0, 1.0, k))
			cam.position = Grid.cell_center(MapGen.TUT_HEART + Vector2i(2, 1)).lerp(Grid.cell_center(Vector2i(20, 15)), smoothstep(0.0, 1.0, k))
			if _t >= STEP * (_next + 1) and _next < _keys.size():
				MapGen.plan_build(sim, MapGen.TUT_PLAN[_keys[_next]])
				_next += 1
			if _next >= _keys.size() and _t > STEP * (_keys.size() + 2):
				_phase = "wave"
				_wave_t = 0.0
				var b := Grid.cell_center(sim.grid.breaches[0])
				for i in 10:
					world.enemies.spawn("spore_mite", b + Vector2(randf_range(-30, 30), randf_range(-30, 30)))
				world.enemies.spawn("driller", b)
				for i in 3:
					world.enemies.spawn("phage", Grid.cell_center(MapGen.TUT_PHAGE_SPOT) + Vector2(i * 18, 0))
		"wave":
			_wave_t += delta
			cam.zoom = cam.zoom.lerp(Vector2.ONE * 1.25, delta * 0.6)
			cam.position = cam.position.lerp(Grid.cell_center(Vector2i(27, 15)), delta * 0.5)
			if _wave_t > 7.0 and sim.blood.count() > 0 and sim.can_use_ability("antibiotic") == "":
				sim.use_ability("antibiotic")
			if _wave_t > 4.0 and sim.can_use_ability("fever") == "":
				sim.use_ability("fever")
