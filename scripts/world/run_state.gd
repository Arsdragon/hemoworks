class_name RunState
extends RefCounted
## State shared by multiple systems. JSON numbers are doubles. Keep both
## generator states as decimal strings to preserve every bit in a round trip.
const READINGS := ["o2_supply", "o2_demand", "glucose_income", "glucose_upkeep", "biomass_income", "toxin_rate"]
var sim: Sim

func _init(s: Sim) -> void:
	sim = s


func _player_pause() -> bool:
	# Presentation-only pauses do not survive loading a world without
	# that overlay. A real time-control pause must survive it.
	var world := sim.get_parent()
	if world != null:
		var intro := world.get_node_or_null("WardIntro")
		if intro and not intro.is_queued_for_deletion():
			return bool(intro.get("_was_paused"))
		var evo := world.get_node_or_null("Evolution")
		if evo and evo.get("is_open"):
			return bool(evo.get("_prev_paused"))
	return sim.paused


func to_save() -> Dictionary:
	var record := {
		"rng": str(sim.rng.state),
		"beat": sim.beat_clock,
		"tick": sim._acc,
		"creep": sim._creep_acc,
		"speed": sim.speed,
		"assist": sim._assist_t, "starving": sim.starving,
		"warnings": sim._warned.duplicate(),
		"paused": _player_pause(),
	}
	# Nerve nodes use the PREVIOUS tick's efficiency. Starting it at
	# zero changes the next harvest and eventually tissue infection.
	var previous := {}
	for o: Organ in sim.organs:
		previous[str(o.id)] = [o.efficiency, o.perfusion, o.boost, o.status.duplicate()]
	record.previous = previous
	var readings := {}
	for key in READINGS:
		readings[key] = sim.get(key)
	record.readings = readings
	var enemies = sim.systems.get("enemies")
	if enemies != null and "_rng" in enemies:
		# A wave checkpoint often has no living enemies. In that case the
		# old enemy array cannot carry the state for the next elite roll.
		record.enemy_rng = str(enemies._rng.state)
	return record


func from_save(raw: Variant) -> void:
	if not raw is Dictionary:
		return
	var d: Dictionary = raw
	var state := str(d.get("rng", ""))
	if state.is_valid_int():
		sim.rng.state = int(state)
	var ai := str(d.get("enemy_rng", ""))
	var enemies = sim.systems.get("enemies")
	if ai.is_valid_int() and enemies != null and "_rng" in enemies:
		enemies._rng.state = int(ai)
	if RunFiles.number(d.get("beat")):
		sim.beat_clock = maxf(0.0, d.beat)
	if RunFiles.number(d.get("tick")):
		sim._acc = clampf(d.tick, 0.0, 4.0 / Sim.TICK_RATE)
	if RunFiles.number(d.get("creep")):
		sim._creep_acc = clampf(d.creep, 0.0, 1.0)
	if RunFiles.number(d.get("assist")):
		sim._assist_t = clampf(d.assist, 0.0, 1.5)
	if d.get("starving") is bool:
		sim.starving = d.starving
	if d.get("warnings") is Dictionary:
		for key in d.warnings:
			if RunFiles.number(d.warnings[key]):
				sim._warned[key] = d.warnings[key]
	if d.get("readings") is Dictionary:
		for key in READINGS:
			if RunFiles.number(d.readings.get(key)):
				sim.set(key, d.readings[key])
	for o: Organ in sim.organs:
		# Wall-clock animation markers have no meaning in a new process.
		o.data.erase("fired_ms")
		var detail = d.previous.get(str(o.id)) if d.get("previous") is Dictionary else null
		if not detail is Array or detail.size() != 4 or not RunFiles.vector(detail.slice(0, 3), 3):
			continue
		o.efficiency = maxf(detail[0], 0.0)
		o.perfusion = clampf(detail[1], 0.0, 1.0)
		o.boost = maxf(detail[2], 0.0)
		if detail[3] is Array:
			o.status.clear()
			for flag in detail[3]:
				if flag is String:
					o.status.append(flag)
	if sim.mode != "tutorial":
		if d.get("speed") in [1.0, 2.0, 3.0]:
			sim.speed = float(d.speed)
		if d.get("paused") is bool:
			sim.paused = d.paused
	# Read-only arrows and the inspector must work even before the first
	# tick of a paused save. Recompute the graph without running production.
	if sim.paused:
		sim.network.rebuild(sim)
		sim.network.compute(sim)
		sim.vessels_changed.emit()
