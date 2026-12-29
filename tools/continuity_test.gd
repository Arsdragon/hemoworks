extends SceneTree
## Branch one live battle into uninterrupted and serialized timelines. Check
## actual outcomes, not only the schema. Run with tools/qa.py in a fresh profile.

var game
var run_files
var demo
var checks := 0
var failures := 0

func _initialize() -> void:
	begin.call_deferred()


func expect(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("CONTINUITY FAIL ", label)


func begin():
	if OS.get_environment("HEMOWORKS_QA") != "1":
		quit(2)
		return
	game = root.get_node("Game")
	game.set_setting("homeostasis_assist", true)
	run_files = load("res://scripts/world/run_files.gd")
	demo = load("res://scripts/world/debug_shot.gd")
	for ward in root.get_node("Meta").levels:
		await branch(ward.id, 0, 53)
		await branch(ward.id, 125, 240)
	print("CONTINUITY %d/%d passed" % [checks - failures, checks])
	load("res://scripts/ui/ark_shutdown.gd").request(self, 0 if failures == 0 else 1)


func outcome(world) -> Dictionary:
	var s = world.sim
	var enemies: Array = []
	for e in world.enemies.enemies:
		enemies.append([e.def_id, e.elite, e.pos, e.hp, e.atk_t, e.alive])
	var body: Array = []
	for o in s.organs:
		body.append([o.def_id, o.id, o.level, o.hp, o.infection, o.cooldown, o.efficiency])
	return {
		"body": body, "vessels": s.grid.vessel_hp.duplicate(), "pathogens": s.blood.to_save().duplicate(true),
		"infection": s.grid.infection.duplicate(), "enemies": enemies,
		"economy": [s.time, s.biomass, s.glucose, s.oxygen, s.toxins, s.heart_bpm],
		"defense": world.defense.to_save(), "fate": [str(s.rng.state), str(world.enemies._rng.state)],
		"waves": world.waves.to_save(), "stats": s.stats.duplicate(true),
		"condition": world.conditions.to_save(),
	}


# Numbers can take a trip through Godot's full-precision JSON encoder.
func same(a: Variant, b: Variant) -> bool:
	if a is float or a is int:
		return (b is float or b is int) and absf(float(a) - float(b)) < 0.00001
	if a is Array:
		if not b is Array or a.size() != b.size():
			return false
		for i in a.size():
			if not same(a[i], b[i]):
				return false
		return true
	if a is Dictionary:
		if not b is Dictionary or a.size() != b.size():
			return false
		for k in a:
			if not b.has(k) or not same(a[k], b[k]):
				return false
		return true
	return a == b


func advance(s, steps: int) -> void:
	s.paused = false
	for i in steps:
		s._process(0.1)


func branch(lid: String, warmup: int, length: int):
	game.start_level(lid, "normal")
	await game.sim_started
	var w = current_scene
	var s = w.sim
	var seed_id: int = s.seed_value
	w.enemies._rng.seed = seed_id
	demo.build_demo(s)
	s.glucose = 280
	advance(s, 12)
	var path: String
	var wrote := false
	if warmup == 0:
		# Compare the end of the actual wave-start tick with its automatic
		# snapshot. No synthetic manual save is made along this path.
		w.waves.time_to_next = 0.05
		advance(s, 1)
		path = run_files.AUTO
		var point: Dictionary = run_files.resolve(path)
		wrote = not point.is_empty() and point.data.level_id == lid
	else:
		w.waves.call_next_wave()
		advance(s, warmup)
		path = run_files.MANUAL
		wrote = run_files.write(s, path)
	expect(wrote, lid + " write")
	if not wrote:
		return
	var initial := outcome(w)
	advance(s, length)
	var normal := outcome(w)
	game.start_game("campaign", seed_id, path, "normal")
	await game.sim_started
	var resume = current_scene
	var at_load := outcome(resume)
	for key in ["fate", "condition", "defense", "enemies", "waves"]:
		expect(same(initial[key], at_load[key]), lid + " on load " + key)
	advance(resume.sim, length)
	var recovered := outcome(resume)
	for key in normal:
		expect(same(normal[key], recovered[key]), lid + " after %d ticks " % length + key)
