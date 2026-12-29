extends SceneTree
## Produce real combat saves for local screenshots. Never unlock wards, edit
## health, place free units or share this replay profile with a player.
const LEVELS := {"airlock":4, "allergy":5, "tumor":4, "thrombosis":5, "ark_heart":8}
# Side wards for the in-game art gallery. The default trailer workflow
# still needs only the five levels above.
const EXTRA := {"lymph_lagoon":4, "chem_works":4, "thin_air":5, "phage_nest":5, "drill_core":5, "autoimmune":5}
var failed := false

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var folder := OS.get_environment("HEMOWORKS_REPLAYS")
	if OS.get_environment("HEMOWORKS_QA") != "1" or not folder.is_absolute_path() or DisplayServer.get_name() != "headless":
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(folder)
	var game = root.get_node("Game")
	var requested := LEVELS.duplicate()
	if "--gallery" in OS.get_cmdline_user_args():
		requested.merge(EXTRA)
	for id: String in requested:
		if not OS.get_environment("WARD").is_empty() and OS.get_environment("WARD") != id:
			continue
		game.start_level(id, "normal")
		await scene_changed
		var w = current_scene
		var bot = load("res://scripts/world/debug_bot.gd").new()
		w.add_child(bot)
		bot.setup(w, {"enemy-seed":w.sim.seed_value})
		var captured := 0
		var last := 0.0
		for frame in 18000:
			await process_frame
			if w.sim.ended:
				break
			if w.waves.wave < requested[id] or w.enemies.count() < 3 or w.sim.time - last < 4.0:
				continue
			var nearby := 0
			for unit in w.enemies.enemies:
				if unit.alive and unit.pos.distance_to(w.sim.heart.center()) <= 640:
					nearby += 1
			if nearby < 2:
				continue
			last = w.sim.time
			var path := folder.path_join("%s-%02d.json" % [id, captured])
			if not w.sim.save_to_file(path):
				printerr("Cannot save ", path)
				quit(1)
				return
			print("REPLAY ", path, " ", int(last), "s, ", nearby, " threats, ", w.sim.organs.size(), " organs")
			captured += 1
			if captured >= 5:
				break
		if captured == 0:
			failed = true
	load("res://scripts/ui/ark_shutdown.gd").request(self, 1 if failed else 0)
