extends SceneTree
## Complete one tutorial with the shipped bot. At every playable checkpoint
## leave the world and reopen its file. The bot may never skip a step.

var _checks := 0
var _errors := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, subject: String) -> bool:
	_checks += 1
	if not ok:
		_errors += 1
		print("LESSON FAIL ", subject)
	return ok


func _run():
	if OS.get_environment("HEMOWORKS_QA") != "1":
		quit(2)
		return
	var game = root.get_node("Game")
	var store = load("res://scripts/world/run_files.gd")
	var library = load("res://scripts/world/run_library.gd")
	var actor = load("res://scripts/world/debug_tutbot.gd").new()
	game.set_setting("reduced_motion", true)
	game.start_game("tutorial", 51017)
	await game.sim_started
	actor.setup(current_scene, {})
	for i in range(1, store.LESSON_STEPS.size()):
		var lesson = current_scene.tutorial
		var previous: int = lesson._step
		var frames := 0
		while lesson._step == previous and frames < 3000:
			actor._process(1.0 / 30.0)
			frames += 1
			if lesson._step != previous:
				break
			await process_frame
		var context := "step " + str(i + 1)
		if not _check(lesson._step == i and actor._stuck.is_empty(), context + " reached without skip"):
			break
		if i == store.LESSON_STEPS.size() - 1:
			break
		var file: Dictionary = library.inspect(store.LESSON)
		if not _check(not file.is_empty() and int(file.data.systems.lesson.step) == i, context + " checkpoint"):
			break
		var genes: int = current_scene.sim.genes
		var enemies: int = current_scene.enemies.count()
		var organs: int = current_scene.sim.organs.size()
		var queue: int = lesson._spawn_queue.size()
		var stage: String = lesson._steps[i].title
		if not _check(library.resume(file), context + " accepted"):
			break
		await game.sim_started
		lesson = current_scene.tutorial
		_check(lesson._step == i and lesson._steps[i].title == stage, context + " stage")
		_check(genes == current_scene.sim.genes, context + " genes")
		_check(enemies == current_scene.enemies.count() and queue == lesson._spawn_queue.size(), context + " threats")
		_check(organs == current_scene.sim.organs.size(), context + " blueprint")
		actor.setup(current_scene, {})
		await process_frame
	_check(current_scene.tutorial._step == 39, "reached final card")
	_check(bool(game.settings.get("tutorial_done", false)), "completion recorded")
	_check(not FileAccess.file_exists(store.LESSON), "checkpoint retired")
	actor.free()
	print("LESSON %d/%d passed" % [_checks - _errors, _checks])
	load("res://scripts/ui/ark_shutdown.gd").request(self, 0 if _errors == 0 else 1)
