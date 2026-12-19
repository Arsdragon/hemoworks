extends Node2D
## Gameplay scene root. Builds every layer/system in code and wires them to the Sim.
## Order of children = draw order (later = on top).

var sim: Sim
var map_view: MapView
var organ_layer: OrganLayer
var blood_view: BloodView
var enemies          # EnemyManager
var defense          # DefenseSystem
var fx: FxLayer
var build_tool       # BuildTool
var camera: Camera2D
var waves            # WaveManager
var hud              # HUD (CanvasLayer)
var conditions       # Conditions: the campaign level's disease (soot, mucus, plaque...)
var evolution        # Evolution / mutations panel (CanvasLayer)
var tutorial         # Tutorial overlay (CanvasLayer)
var _bad_save := false

func _ready() -> void:
	sim = Sim.new()
	sim.name = "Sim"
	add_child(sim)
	var p: Dictionary = Game.pending.duplicate()
	for a in OS.get_cmdline_user_args():   # debug: --mode=tutorial|campaign|endless|sandbox
		if str(a).begins_with("--mode="):
			p["mode"] = str(a).trim_prefix("--mode=")
		if str(a).begins_with("--seed="):
			p["seed"] = int(str(a).trim_prefix("--seed="))
		if str(a).begins_with("--difficulty="):
			p["difficulty"] = str(a).trim_prefix("--difficulty=")
		if str(a).begins_with("--level="):
			p["level"] = str(a).trim_prefix("--level=")
			p["mode"] = "campaign"
			p["seed"] = int(Meta.level(str(p["level"])).get("seed", 1))
	var save := {}
	if str(p.get("load_path", "")) != "":
		save = Sim.read_save_file(p["load_path"])
		if not save.is_empty() and not Sim.is_valid_save(save):
			push_warning("Save file is damaged, starting a new game: " + str(p["load_path"]))
			save = {}
			_bad_save = true
	if save.is_empty():
		sim.setup_new(int(p.get("seed", 1)), str(p.get("mode", "campaign")), str(p.get("difficulty", "normal")), str(p.get("level", "")))
	else:
		sim.load_save(save)

	map_view = _add(MapView.new(), "MapView")
	conditions = _add(Conditions.new(), "Conditions")   # level disease, drawn under the organs
	organ_layer = _add(OrganLayer.new(), "OrganLayer")
	blood_view = _add(BloodView.new(), "BloodView")
	enemies = _add_script("res://scripts/simulation/enemy_manager.gd", "Enemies")
	defense = _add_script("res://scripts/simulation/defense_system.gd", "Defense")
	fx = _add(FxLayer.new(), "Fx")
	build_tool = _add_script("res://scripts/world/build_tool.gd", "BuildTool")
	camera = _add_script("res://scripts/world/camera_controller.gd", "Camera")
	waves = _add_script("res://scripts/simulation/wave_manager.gd", "Waves")
	hud = _add_script("res://scripts/ui/hud.gd", "HUD")
	evolution = _add_script("res://scripts/ui/evolution_panel.gd", "Evolution")
	# only the tutorial mode teaches: the old 10-step overlay (tutorial.gd) no longer runs over wards
	# and endless games (it froze the first wave timer and drew over the pause and result cards)
	if sim.mode == "tutorial":
		tutorial = _add_script("res://scripts/ui/tutorial_level.gd", "Tutorial")
	_add_script("res://scripts/ui/lore_layer.gd", "Lore")
	if sim.level_id != "" and save.is_empty():
		_add(WardIntro.new(), "WardIntro")   # the ward's title card (its log entry lives on it)
	if ResourceLoader.exists("res://scripts/world/achievement_tracker.gd"):
		_add_script("res://scripts/world/achievement_tracker.gd", "Achievements")
	_add_script("res://scripts/world/quips.gd", "Quips")   # the symbiont's rare jokes

	sim.systems["enemies"] = enemies
	sim.systems["waves"] = waves
	sim.systems["defense"] = defense
	if not save.is_empty():
		sim.load_systems(save)
	Game.register_sim(self.sim)
	if _bad_save:
		sim.notify.emit.call_deferred(Loc.t("N_SAVE_DAMAGED"), "warn")
	if sim.mode != "tutorial" and save.is_empty() and sim.level_id == "":
		var biome := MapView.biome_for(sim)
		sim.notify.emit.call_deferred(Loc.t("BIOME_START", [Loc.t("BIOME_" + biome.to_upper())]), "info")
	sim.game_over.connect(_on_game_over)
	sim.vessel_ruptured.connect(func(_c): _shake(3.0))
	sim.organ_removed.connect(func(o, destroyed): _shake((10.0 if o.is_heart() else 5.0) if destroyed else 0.0))
	if waves != null and waves.has_signal("wave_started"):
		waves.wave_started.connect(_on_wave_started)
	if enemies != null and enemies.has_signal("boss_spawned"):
		enemies.boss_spawned.connect(func(_e): _shake(12.0))
	if OS.get_cmdline_user_args().size() > 0:
		var shot = load("res://scripts/world/debug_shot.gd").new()
		add_child(shot)
		shot.setup(self)

## Endless record (shown in the main menu). Debug/bot runs never write it.
func _on_wave_started(n: int) -> void:
	if sim.mode == "endless" and OS.get_cmdline_user_args().is_empty():
		if n > int(Game.settings.get("best_endless_wave", 0)):
			Game.set_setting("best_endless_wave", n)

func _shake(amount: float) -> void:
	if amount > 0.0 and camera != null and camera.has_method("shake"):
		camera.shake(amount)

## Loads a system script and adds it; a broken script (e.g. mid-edit) is skipped instead of
## aborting the whole world, so the rest of the game still runs.
func _add_script(path: String, n: String) -> Node:
	var sc = load(path)
	if sc == null or not (sc is Script) or not sc.can_instantiate():
		push_error("World: cannot load system %s (%s)" % [n, path])
		return null
	return _add(sc.new(), n)

func _add(node: Node, n: String) -> Node:
	node.name = n
	add_child(node)
	if node.has_method("setup"):
		node.setup(sim)
	return node

## Convenience accessors for other systems: get_tree().current_scene.fx etc.
func world_to_cell(p: Vector2) -> Vector2i:
	return Grid.world_to_cell(p)

func _on_game_over(_victory: bool) -> void:
	pass  # sounds are handled by the Audio autoload, UI by the HUD
