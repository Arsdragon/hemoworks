extends Node
## QA bot for the tutorial level (lead-owned). Generic over the step dictionaries of
## tutorial_level.gd: "build" steps are built from MapGen.TUT_PLAN through the normal build API,
## "action" steps follow their `bot` hint (camera, close_valve, open_valve, pulse, mutation,
## antibiotic, fever), "info"/"demo" steps wait for the Next button.
## It also checks what the lesson promises: an organ it had built has blood when its build step
## ends (the lymph node goes in while the valve is shut), and the "open the valve" step is not
## done while the valve is still shut. A broken promise prints "TUTBOT ACTION FAILED".
## Every frame it counts enemies standing off the body (void, cartilage); the worst count is
## "offground=N" in the result and must be 0. Each finished step prints a "TUTBOT state" line
## with what it looked like on its last frame (pulse, infection and health of both guts) and its
## peaks (vessel strain, pathogens, lowest vessel health, pathogens the lymph node caught).
## Run: Godot_console --headless --path . --fixed-fps 30 -- --mode=tutorial --tutbot --frames=200000
## Prints "TUTBOT ..." lines and finally "TUTBOT_RESULT ok=N stuck=[...] offground=N".
## Pose mode for screenshots: add --tutidle and the bot plays nothing; it only drops the build
## tool once, so a build step shows the hotkey chip of its blueprint (use with --tutstep=N).

const STUCK_AFTER := 90.0   # game seconds on one step before it counts as stuck
const BUILD_DELAY := 1.0    # a player needs a moment to read before building

var world
var sim: Sim
var tut
var _last_step := -1
var _t := 0.0
var _acted := {}
var _stuck: Array = []
var _passed := 0
var _saved_tutorial_done := false
var _idle := false          # --tutidle: pose for a screenshot, play nothing
var _idle_frames := 0
var _offground_max := 0     # most enemies seen off the body in one frame
var _peak_stress := 0.0     # per step
var _peak_pathogens := 0    # per step
var _low_vessel := 1.0      # per step: lowest vessel health share
var _caught_at_enter := 0   # sim.stats.pathogens_caught when the step began
var _last := {}             # the step's last frame: bpm, gut infection / health, caught

func setup(w, _args: Dictionary) -> void:
	world = w
	sim = w.sim
	tut = w.tutorial
	_saved_tutorial_done = bool(Game.settings.get("tutorial_done", false))
	_idle = _args.has("tutidle")
	if _idle:
		print("TUTBOT idle pose")
		return
	sim.speed = 2.0
	print("TUTBOT start, steps=", tut._steps.size() if tut else -1)

func _process(delta: float) -> void:
	if tut == null or not is_instance_valid(tut):
		_finish("tutorial node gone")
		return
	if _idle:
		# after --tutstep has entered its step (deferred) and picked the tool: drop it once
		_idle_frames += 1
		if _idle_frames == 6 and world.build_tool != null and world.build_tool.has_method("select"):
			world.build_tool.select("")
		return
	var step: int = tut._step
	if step != _last_step:
		if _last_step >= 0:
			print("TUTBOT step %d done in %.1fs" % [_last_step + 1, _t])
			print("TUTBOT state %d bpm=%d peak_stress=%.2f vessel_low=%d%% peak_pathogens=%d caught=%d gut1=%d%% (hp %d%%) gut2=%d%% (hp %d%%)" % [
				_last_step + 1, int(_last.get("bpm", 0)), _peak_stress, int(round(_low_vessel * 100.0)),
				_peak_pathogens, int(_last.get("caught", 0)) - _caught_at_enter,
				int(_last.get("g1", 0)), int(_last.get("h1", 0)), int(_last.get("g2", 0)), int(_last.get("h2", 0))])
			_passed += 1
		_last_step = step
		_t = 0.0
		_acted.clear()
		_peak_stress = 0.0
		_peak_pathogens = 0
		_low_vessel = 1.0
		_caught_at_enter = int(_last.get("caught", 0))
		print("TUTBOT enter %d type=%s plan=%s" % [step + 1, _type(step), tut._steps[step].get("plan", "")])
	_t += delta * maxf(sim.speed, 1.0)
	_watch()
	if step == tut._steps.size() - 1:
		_finish("reached final card")
		return
	var d: Dictionary = tut._steps[step]
	match _type(step):
		"info", "demo":
			if _t > 0.4 and _next_visible():
				tut._on_next_pressed()
		"build":
			if _t > BUILD_DELAY and _once("build"):
				var key := str(d.get("plan", ""))
				if not MapGen.TUT_PLAN.has(key):
					print("TUTBOT ACTION FAILED: unknown plan key '%s'" % key)
				elif not MapGen.plan_build(sim, MapGen.TUT_PLAN[key]):
					print("TUTBOT ACTION FAILED: build %s (biomass=%d)" % [key, sim.biomass])
			if _t > 3.0 and _next_visible():
				_check_fed(str(d.get("plan", "")))
				tut._on_next_pressed()
		"action":
			_action(str(d.get("bot", "")))
			if _t > 3.0 and _next_visible():
				tut._on_next_pressed()
	if _t > STUCK_AFTER and tut._done_time < 0.0:
		print("TUTBOT STUCK at step %d (%s) enemies=%d pathogens=%d" % [step + 1, d.get("title"), tut._enemy_count(), sim.blood.count()])
		_stuck.append(step + 1)
		tut._on_skip_pressed()

func _type(step: int) -> String:
	var d: Dictionary = tut._steps[step]
	if d.has("type"):
		return str(d["type"])
	return "info" if bool(d.get("info", false)) else "action"

func _next_visible() -> bool:
	return "_next_button" in tut and tut._next_button != null and tut._next_button.visible

func _once(key: String) -> bool:
	if _acted.has(key):
		return false
	_acted[key] = true
	return true

func _action(hint: String) -> void:
	if _t < BUILD_DELAY:
		return
	var valve: Vector2i = MapGen.TUT_PLAN["valve"]["at"]
	match hint:
		"camera":
			if _once("cam"):
				world.camera.position += Vector2(320, 0)
		"close_valve":
			if sim.grid.valve_closed[sim.grid.idx(valve)] == 0 and _once("close"):
				sim.toggle_valve(valve)
		"open_valve":
			if sim.grid.valve_closed[sim.grid.idx(valve)] == 1:
				if tut._done_time >= 0.0 and _once("early"):
					print("TUTBOT ACTION FAILED: open_valve step done with the valve still shut")
				if _once("open"):
					print("TUTBOT open_valve pathogens=%d" % sim.blood.count())
					sim.toggle_valve(valve)
		"pulse":
			# the player drags the pace slider back down; the bot sets the pulse the same way
			if _once("pulse"):
				print("TUTBOT pulse was %d, stress by the heart %.2f" % [int(sim.heart_bpm), sim.network.max_stress])
				sim.set_bpm(80.0)
		"mutation":
			if _once("mut"):
				var best := ""
				for id in Defs.mutations:
					if sim.can_mutate(id) == "" and (best == "" or int(Defs.mutations[id].get("cost", 9)) < int(Defs.mutations[best].get("cost", 9))):
						best = id
				if best == "" or not sim.apply_mutation(best):
					print("TUTBOT ACTION FAILED: mutation (genes=%d)" % sim.genes)
		"antibiotic", "fever":
			# the lesson takes the ability off cooldown and tops up glucose on enter
			if _once("ability") and not sim.ability_active(hint) and not sim.use_ability(hint):
				print("TUTBOT ACTION FAILED: %s (%s, glucose=%d)" % [hint, sim.can_use_ability(hint), sim.glucose])
		"":
			pass
		_:
			if _once("unknown"):
				print("TUTBOT ACTION FAILED: unknown bot hint '%s'" % hint)

## The organ a build step just placed must have blood (walls need none). The lymph node is the
## case that matters: it is built while the valve is shut and has to be fed from the trunk side.
func _check_fed(key: String) -> void:
	if not MapGen.TUT_PLAN.has(key):
		return
	var e: Dictionary = MapGen.TUT_PLAN[key]
	if str(e.get("kind", "")) != "organ":
		return
	var o = sim.organ_at(Vector2i(e["at"]))
	if o == null or o.has_role("wall"):
		return
	var valve: Vector2i = MapGen.TUT_PLAN["valve"]["at"]
	var shut: bool = sim.grid.valve_closed[sim.grid.idx(valve)] == 1
	print("TUTBOT fed %s connected=%s eff=%.2f valve_shut=%s pathogens=%d" % [key, o.connected, o.efficiency, shut, sim.blood.count()])
	if not o.connected:
		print("TUTBOT ACTION FAILED: %s has no blood after its build step" % key)

## Per-frame watch: enemies off the body, peak vessel strain, peak pathogens, lowest vessel health.
func _watch() -> void:
	if sim == null or sim.grid == null:
		return
	if sim.network != null:
		_peak_stress = maxf(_peak_stress, sim.network.max_stress)
		for i in sim.network.order:
			var at: int = i
			if at < 0 or at >= sim.grid.vessel_hp.size() or sim.grid.vessel[at] == Grid.V_NONE:
				continue
			var full: float = Defs.num(Defs.vessel(VesselNetwork.vessel_key(sim.grid.vessel[at])), "hp", 60.0)
			_low_vessel = minf(_low_vessel, sim.grid.vessel_hp[at] / maxf(1.0, full))
	if sim.blood != null:
		_peak_pathogens = maxi(_peak_pathogens, sim.blood.count())
	_last = {"bpm": sim.heart_bpm, "caught": int(sim.stats.get("pathogens_caught", 0)),
		"g1": _infection("gut1"), "g2": _infection("gut2"), "h1": _health("gut1"), "h2": _health("gut2")}
	if world == null or world.enemies == null or not ("enemies" in world.enemies):
		return
	var off := 0
	for e in world.enemies.enemies:
		if e == null or not bool(e.alive):
			continue
		var c: Vector2i = Grid.world_to_cell(e.pos)
		if not sim.grid.is_solid_ground(c):
			off += 1
			if _once("off_%s_%s" % [e.def_id, c]):
				print("TUTBOT OFFGROUND %s at cell %s pos %s (step %d)" % [e.def_id, c, e.pos, _last_step + 1])
	_offground_max = maxi(_offground_max, off)

func _infection(key: String) -> int:
	if not MapGen.TUT_PLAN.has(key):
		return 0
	var o = sim.organ_at(Vector2i(MapGen.TUT_PLAN[key]["at"]))
	if o == null:
		return 0
	return int(round(float(o.infection) * 100.0))

func _health(key: String) -> int:
	if not MapGen.TUT_PLAN.has(key):
		return 0
	var o = sim.organ_at(Vector2i(MapGen.TUT_PLAN[key]["at"]))
	if o == null:
		return 0
	return int(round(float(o.hp) / maxf(1.0, float(o.max_hp)) * 100.0))

func _finish(reason: String) -> void:
	print("TUTBOT_RESULT ok=%d stuck=%s offground=%d reason=%s time=%.0f" % [_passed, _stuck, _offground_max, reason, sim.time])
	Game.settings["tutorial_done"] = _saved_tutorial_done
	Game.save_settings()
	set_process(false)
	ArkShutdown.request(get_tree())
