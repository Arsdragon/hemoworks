extends Node
## Debug / CI helper. Activated by user args after "--":
##   --demo            build a small demo base (heart, lungs, gut, liver, vessels)
##   --infect          also inject pathogens into the network
##   --enemies         spawn a few enemies near the heart (if EnemyManager implements spawn)
##   --sim=SECONDS     fast-forward the simulation this many seconds before the shot
##   --shot=PATH       save a screenshot (PNG, absolute path) after --frames frames and quit
##   --frames=N        frames to wait before the shot / quit (default 90)
##   --zoom=Z          camera zoom for the shot
##   --report          print vitals to stdout before quitting
##   --closevalve      close the demo valve (north branch, heart cell + (1,-3));
##                     --closevalve=X,Y closes the valve in that cell, placing one there if
##                     needed (also after --planupto)
##   --pauseclose=N    at frame N pause the game, then close the --closevalve cell (default: the
##                     demo valve): shows what a toggle looks like while time stands still
##   --valverig        closed valves in every joint shape around the heart (use without --demo)
##   --jointrig        with --demo: every other organ type that takes blood is placed against a
##                     vessel that carries blood (all vessel-organ joints in one base); prints
##                     JOINTRIG lines with the cells
##   --camcell=X,Y     centre the camera on that cell
## Example:
##   Godot_console.exe --path . -- --demo --sim=30 --shot=C:/tmp/a.png --report

var world
var args := {}
var _frames := 0

func setup(w) -> void:
	world = w
	process_mode = Node.PROCESS_MODE_ALWAYS   # keep counting frames while the game is paused
	for a in OS.get_cmdline_user_args():
		var s := str(a).trim_prefix("--")
		var kv := s.split("=", true, 1)
		args[kv[0]] = kv[1] if kv.size() > 1 else "1"
	if args.has("lang"):
		Loc.set_language(str(args["lang"]))
	if args.has("demo"):
		build_demo(world.sim)
	if args.has("closevalve") and not args.has("planupto") and not args.has("pauseclose"):
		_close_valve()
	if args.has("valverig"):
		build_valve_rig(world.sim)
	if args.has("jointrig"):
		build_joint_rig(world.sim)
	if args.has("infect"):
		var net: VesselNetwork = world.sim.network
		world.sim.network.rebuild(world.sim)
		if net.order.size() > 5:
			world.sim.blood.inject(world.sim.grid.cell_of(net.order[3]), 12)
	if args.has("enemies") and world.enemies.has_method("spawn"):
		var hc: Vector2 = world.sim.heart.center()
		for i in 6:
			world.enemies.spawn(["spore_mite", "driller", "phage"][i % 3], hc + Vector2(260, 0).rotated(i * 1.0))
	if args.has("sim"):
		var secs := float(args["sim"])
		var steps := int(secs * Sim.TICK_RATE)
		for i in steps:
			world.sim.time += 1.0 / Sim.TICK_RATE
			world.sim.beat_clock += (1.0 / Sim.TICK_RATE) * world.sim.heart_bpm / 60.0
			world.sim._tick(1.0 / Sim.TICK_RATE)
	if args.has("bot") and ResourceLoader.exists("res://scripts/world/debug_bot.gd"):
		var bot = load("res://scripts/world/debug_bot.gd").new()
		bot.name = "Bot"
		world.add_child(bot)
		bot.setup(world, args)
	if args.has("tutcheck"):
		var sm: Sim = world.sim
		print("TUTCHECK lung@", MapGen.TUT_LUNG_SPOT, "=", sm.can_place_organ("lung", MapGen.TUT_LUNG_SPOT),
			" gut@", MapGen.TUT_NUTRIENT, "=", sm.can_place_organ("gut", MapGen.TUT_NUTRIENT),
			" gut_far@", MapGen.TUT_NUTRIENT_FAR, "=", sm.can_place_organ("gut", MapGen.TUT_NUTRIENT_FAR),
			" mast@", MapGen.TUT_CHOKE, "=", sm.can_place_organ("mast_cell", MapGen.TUT_CHOKE),
			" vessel_target=", sm.can_place_vessel(MapGen.TUT_VESSEL_TARGET, "vessel"),
			" phage_spot_ground=", sm.grid.is_walkable(MapGen.TUT_PHAGE_SPOT),
			" breach=", sm.grid.breaches)
	if args.has("saveload"):
		# round trip: serialize, load into a fresh Sim, compare the essentials
		var a_sim: Sim = world.sim
		var data := a_sim.to_save()
		var json_text := JSON.stringify(data)
		var back = JSON.parse_string(json_text)
		var b_sim := Sim.new()
		b_sim.load_save(back)
		var vc_a := 0
		var vc_b := 0
		for v in a_sim.grid.vessel:
			if v != 0: vc_a += 1
		for v in b_sim.grid.vessel:
			if v != 0: vc_b += 1
		var ok := a_sim.organs.size() == b_sim.organs.size() and vc_a == vc_b and absf(a_sim.biomass - b_sim.biomass) < 0.01 			and a_sim.grid.w == b_sim.grid.w and a_sim.mode == b_sim.mode and a_sim.difficulty == b_sim.difficulty
		print("SAVELOAD ok=%s organs=%d/%d vessels=%d/%d bytes=%d" % [ok, a_sim.organs.size(), b_sim.organs.size(), vc_a, vc_b, json_text.length()])
		b_sim.free()
	if args.has("mapcheck"):
		var bad := 0
		for sd in range(1, int(args["mapcheck"]) + 1):
			var lay: String = str(args.get("layout", "blob"))
			var nb: int = 2 if lay == "corridor" else 3
			var g := MapGen.generate(sd, nb, lay)
			var hc := MapGen.heart_cell() + Vector2i(1, 1)
			# BFS over enemy-walkable ground from the heart
			var seen := {}
			var q: Array[Vector2i] = [hc]
			seen[hc] = true
			while not q.is_empty():
				var c: Vector2i = q.pop_back()
				for d in Grid.DIRS:
					var n := c + d
					if g.in_bounds(n) and not seen.has(n) and g.is_solid_ground(n):
						seen[n] = true
						q.append(n)
			var unreachable := 0
			for b in g.breaches:
				if not seen.has(b):
					unreachable += 1
			var near_beds := 0
			var buildable := 0
			for i in g.w * g.h:
				var c := g.cell_of(i)
				if g.is_buildable_ground(c) and seen.has(c):
					buildable += 1
				if g.tissue[i] == Grid.T_NUTRIENT and Vector2(c).distance_to(Vector2(hc)) <= 13.0:
					near_beds += 1
			var ok := unreachable == 0 and near_beds >= 6 and buildable >= 700 and g.breaches.size() == nb
			if not ok:
				bad += 1
				print("MAPCHECK seed=%d BAD unreachable=%d near_nutrient_cells=%d buildable=%d breaches=%d" % [sd, unreachable, near_beds, buildable, g.breaches.size()])
		print("MAPCHECK done bad=%d of %d" % [bad, int(args["mapcheck"])])
	if args.has("savefile"):
		# file round trip through save_to_file + read_save_file + is_valid_save, plus a damaged file
		var path := "user://qa_save.json"
		var ok1: bool = world.sim.save_to_file(path)
		var d := Sim.read_save_file(path)
		var ok2 := Sim.is_valid_save(d)
		var bad := FileAccess.open("user://qa_bad.json", FileAccess.WRITE)
		bad.store_string("{\"version\": 1, \"w\": 3}")
		bad.close()
		var ok3 := not Sim.is_valid_save(Sim.read_save_file("user://qa_bad.json"))
		print("SAVEFILE write=%s valid=%s rejects_damaged=%s" % [ok1, ok2, ok3])
	if args.has("plancheck"):
		var sm: Sim = world.sim
		sm.biomass = 99999.0
		for k in MapGen.TUT_PLAN:
			var ok := MapGen.plan_build(sm, MapGen.TUT_PLAN[k])
			sm.network.rebuild(sm)
			sm.network.compute(sm)
			print("PLAN %-7s ok=%s max_stress=%.2f" % [k, ok, sm.network.max_stress])
		for o in sm.organs:
			print("  %s at %s connected=%s" % [o.def_id, o.cell, o.connected])
	if args.has("showcase"):
		var sc = load("res://scripts/world/debug_showcase.gd").new()
		sc.name = "Showcase"
		world.add_child(sc)
		sc.setup(world, args)
	if args.has("tutbot"):
		var tb = load("res://scripts/world/debug_tutbot.gd").new()
		tb.name = "TutBot"
		world.add_child(tb)
		tb.setup(world, args)
	if args.has("planupto"):
		# build the tutorial plan up to (excluding) the given key, or everything with "all"
		world.sim.biomass = 99999.0
		for k in MapGen.TUT_PLAN:
			if k == str(args["planupto"]):
				break
			MapGen.plan_build(world.sim, MapGen.TUT_PLAN[k])
		if args.has("closevalve"):
			_close_valve()
	if args.has("tutstep") and world.tutorial and world.tutorial.has_method("_enter_step"):
		world.tutorial.call_deferred("_enter_step", int(args["tutstep"]) - 1)
	if args.has("stress"):
		# heavy scene: big vessel grid + many organs + N enemies, then measure frame times
		var sm: Sim = world.sim
		sm.biomass = 1e9
		var hc := sm.heart.cell
		for row in range(-12, 15, 3):
			route(sm, hc + Vector2i(-25, row), hc + Vector2i(25, row), "vessel")
		var ids := ["lung", "gut", "liver", "mast_cell", "antibody_gland", "lymph_node", "nerve_node"]
		var k := 0
		for y in range(-11, 14, 3):
			for x in range(-24, 24, 3):
				var c := hc + Vector2i(x, y)
				if sm.place_organ(ids[k % ids.size()], c) != null:
					k += 1
		var n := int(args["stress"])
		for i in n:
			var b: Vector2i = sm.grid.breaches[i % sm.grid.breaches.size()]
			world.enemies.spawn(["spore_mite", "driller", "phage"][i % 3], Grid.cell_center(b) + Vector2(randf_range(-40, 40), randf_range(-40, 40)))
		print("STRESS organs=%d enemies=%d" % [sm.organs.size(), world.enemies.count()])
		_stress_t0 = Time.get_ticks_usec()
		Sim.PROFILE = true
	if args.has("callwave") and world.waves.has_method("call_next_wave"):
		world.waves.call_deferred("call_next_wave")
	if args.has("endgame"):
		world.sim.stats["kills"] = 137
		world.sim.call_deferred("end_game", str(args["endgame"]) == "win")
	if args.has("select"):
		# --select=lung --mousecell=dx,dy (cell offset from the heart) : show the build ghost
		world.build_tool.select(str(args["select"]))
		_mouse_cell = world.sim.heart.cell
		if args.has("mousecell"):
			var parts := str(args["mousecell"]).split(",")
			_mouse_cell += Vector2i(int(parts[0]), int(parts[1]))
		else:
			_mouse_cell += Vector2i(5, -5)   # open tissue beside the heart, clear of the HUD panels
		# drive the ghost directly: a warped OS cursor can land under a HUD panel or miss the window
		world.build_tool.mouse_override = Grid.cell_center(_mouse_cell)
	if args.has("pausesettings") and world.hud.has_method("_open_pause_menu"):
		world.hud.call_deferred("_open_pause_menu")
		world.hud.call_deferred("_show_settings")
	if args.has("spawn"):
		# --spawn=enemy_id@dx,dy (cells from the heart)
		var spec := str(args["spawn"]).split("@")
		var off := Vector2i(6, 0)
		if spec.size() > 1:
			var xy := spec[1].split(",")
			off = Vector2i(int(xy[0]), int(xy[1]))
		world.enemies.spawn(spec[0], Grid.cell_center(world.sim.heart.cell + off))
	if args.has("evo"):
		world.sim.genes = int(args["evo"])
		world.sim.apply_mutation("elastic_vessels", true)
		world.sim.apply_mutation("fever_control", true)
		if world.evolution and world.evolution.has_method("open"):
			world.evolution.call_deferred("open")
	if args.has("ability"):
		var sm: Sim = world.sim
		sm.blood.inject(sm.grid.cell_of(sm.network.order[2]) if sm.network.order.size() > 2 else sm.heart.cell, 20)
		print("ABILITY before: pathogens=%d glucose=%.0f rate_mod=%.2f" % [sm.blood.count(), sm.glucose, sm.mod("turret_rate")])
		print("ABILITY use fever=%s antibiotic=%s" % [sm.use_ability("fever"), sm.use_ability("antibiotic")])
		print("ABILITY after: pathogens=%d glucose=%.0f rate_mod=%.2f fever=%s again=%s" % [sm.blood.count(), sm.glucose, sm.mod("turret_rate"), sm.ability_active("fever"), sm.can_use_ability("fever")])
	if args.has("pumptest"):
		var sm: Sim = world.sim
		sm.biomass = 1e6
		var hc := sm.heart.cell
		var y := hc.y + 1
		var x_end := hc.x + 3
		while x_end < sm.grid.w - 6 and sm.grid.is_buildable_ground(Vector2i(x_end + 1, y)):
			x_end += 1
		route(sm, Vector2i(hc.x + 3, y), Vector2i(x_end, y), "artery")
		var lung := sm.place_organ("lung", Vector2i(x_end - 1, y - 2))
		sm.network.rebuild(sm); sm.network.compute(sm)
		var before: float = lung.pressure if lung else -1.0
		var dist_lung: int = lung.dist if lung else -1
		var mid := hc.x + 3 + (x_end - hc.x - 3) / 2
		var pump := sm.place_organ("pump", Vector2i(mid, y + 1))
		sm.network.rebuild(sm); sm.network.compute(sm)
		print("PUMPTEST line_len=%d lung_dist=%d pressure_before=%.2f after=%.2f pump_ok=%s" % [x_end - hc.x - 3, dist_lung, before, lung.pressure if lung else -1.0, pump != null])
	if args.has("passtest"):
		# tutorial map: heart -> vessel -> lung A -> vessel out of A's far side -> lung B
		var sm: Sim = world.sim
		sm.biomass = 1e6
		for c in [Vector2i(12, 14), Vector2i(13, 14)]:
			sm.place_vessel(c, "vessel")
		var a := sm.place_organ("lung", Vector2i(14, 13))
		for x in range(16, 21):
			sm.place_vessel(Vector2i(x, 14), "vessel")
		var b := sm.place_organ("lung", Vector2i(21, 13))
		# a vessel that only touches a membrane must stay dry
		sm.place_organ("membrane", Vector2i(12, 18))
		sm.place_vessel(Vector2i(12, 17), "vessel")
		sm.place_vessel(Vector2i(13, 18), "vessel")
		sm.network.rebuild(sm); sm.network.compute(sm)
		var g := sm.grid
		var d_out: int = sm.network.dist[g.idx(Vector2i(16, 14))]
		print("PASSTEST a=%s(dist %d) out_vessel_dist=%d b=%s(dist %d) membrane_side=%d" % [
			a != null and a.connected, a.dist if a else -1, d_out, b != null and b.connected, b.dist if b else -1,
			sm.network.dist[g.idx(Vector2i(13, 18))]])
		a.enabled = false
		g.vessels_dirty = true
		sm.network.rebuild(sm); sm.network.compute(sm)
		print("PASSTEST disabled_a -> b=%s load_in=%.2f" % [b.connected, sm.network.load[g.idx(Vector2i(12, 14))]])
	if args.has("metatest"):
		# meta progression end to end, on an in-memory profile (debug runs never save it)
		var sm: Sim = world.sim
		Meta.profile = Meta._empty_profile()
		var locked_before: bool = sm.organ_available("macrophage")
		Meta.profile["dna"] = 20
		var b1: bool = Meta.buy("macrophage")
		var b2: bool = Meta.buy("complement")          # requires macrophage -> ok now
		var b3: bool = Meta.buy("nk_cell")             # requires complement, but too expensive left?
		var mods_ok: bool = Meta.meta_mods().is_empty()
		Meta.buy("sharp_granules")
		var dmg_mod: float = float(Meta.meta_mods().get("turret_damage", 1.0))
		sm.biomass = 5000.0
		var hc: Vector2i = sm.heart.cell
		var placed := false
		var mac: Organ = null
		for dy in range(-6, 7):
			for dx in range(-6, 7):
				if mac == null:
					var at: Vector2i = hc + Vector2i(dx, dy)
					if sm.can_place_organ("macrophage", at) == "":
						mac = sm.place_organ("macrophage", at)
		placed = mac != null
		var hp1: float = mac.max_hp if mac else 0.0
		var up1: bool = sm.upgrade_organ(mac) if mac else false
		var up2_reason: String = sm.can_upgrade(mac) if mac else "none"
		var hp2: float = mac.max_hp if mac else 0.0
		var res: Dictionary = Meta.record_result("airlock", true, 0.9, 6)
		var res2: Dictionary = Meta.record_result("airlock", true, 0.4, 6)
		print("METATEST locked_before=%s buy=%s/%s/%s mods_empty=%s dmg_mod=%.2f placed=%s hp=%.0f->%.0f up1=%s up2=%s win1=%s win2=%s dna_left=%d next=%s lagoon_unlocked=%s" % [
			str(not locked_before), b1, b2, b3, mods_ok, dmg_mod, placed, hp1, hp2, up1, up2_reason,
			str(res), str(res2.get("dna")), Meta.dna(), Meta.next_level_id(), Meta.level_unlocked("lymph_lagoon")])
	if args.has("syntest"):
		var sm: Sim = world.sim
		sm.biomass = 1e5
		var hc: Vector2i = sm.heart.cell
		var lung: Organ = null
		for off in [Vector2i(3, 0), Vector2i(3, 1), Vector2i(-2, 0), Vector2i(0, 3), Vector2i(0, -2)]:
			if lung == null and sm.can_place_organ("lung", hc + off) == "":
				lung = sm.place_organ("lung", hc + off)
		var far: Organ = null
		for dy in range(-12, 13, 3):
			if far == null and sm.can_place_organ("lung", hc + Vector2i(12, dy)) == "":
				far = sm.place_organ("lung", hc + Vector2i(12, dy))
		print("SYNTEST lung_by_heart=%.2f lung_far=%.2f preview_by_heart=%.2f" % [
			sm.synergy_mult(lung) if lung else -1.0, sm.synergy_mult(far) if far else -1.0,
			sm.synergy_preview("lung", hc + Vector2i(-2, 1))])
	if args.has("elitetest"):
		var types := ["armored", "swift", "splitter", "regen"]
		for k in types.size():
			var en = world.enemies.spawn("spore_mite", Grid.cell_center(world.sim.heart.cell + Vector2i(-6 + k * 4, 6)))
			if en != null:
				en.elite = types[k]
	if args.has("musiccheck"):
		for m in ["music_menu", "music_ambient", "music_tension", "music_boss"]:
			var st: AudioStream = Audio._get_music_stream(m)
			var info := "missing"
			if st != null:
				info = "%s len=%.1fs loop=%s" % [st.get_class(), st.get_length(), str(st.get("loop")) if "loop" in st else "wav"]
			print("MUSIC %s -> %s" % [m, info])
	if args.has("orglevel") or args.has("orghurt") or args.has("orgflush") or args.has("orgdrag"):
		# organ overlay shots (after --demo / --sim / --select):
		#   --orglevel=N   every organ at level N (add --orgupfx to play the real level-up instead)
		#   --orghurt=F    every organ left at F of its HP (HP bars)
		#   --orgflush     every organ 70% infected, every other one being flushed
		#   --orgdrag=dx,dy  with --select=vessel: hold a vessel drag from the mouse cell - (dx,dy)
		var osm: Sim = world.sim
		var olv: int = int(args.get("orglevel", "0"))
		if olv > 0:
			osm.max_level = maxi(osm.max_level, olv)
		var oi := 0
		for o in osm.organs:
			if o == null or o.is_heart():
				continue
			if olv > 0:
				if args.has("orgupfx"):
					osm.biomass = maxf(osm.biomass, 1e6)
					while o.level < olv and osm.upgrade_organ(o):
						pass
				else:
					o.level = olv
					o.max_hp = osm.base_max_hp(o)
					o.hp = o.max_hp
			if args.has("orghurt"):
				o.hp = o.max_hp * clampf(float(args["orghurt"]), 0.01, 1.0)
			if args.has("orgflush") and not o.has_role("wall"):
				o.infection = 0.7
				if oi % 2 == 0:
					o.data["flush_t"] = 5.0
				oi += 1
		if args.has("orgdrag") and world.build_tool != null and world.build_tool.has_method("debug_drag"):
			var dxy: PackedStringArray = str(args["orgdrag"]).split(",")
			var mc: Vector2i = _mouse_cell if _mouse_cell.x > -999 else osm.heart.cell + Vector2i(5, -5)
			world.build_tool.debug_drag(mc - Vector2i(int(dxy[0]), int(dxy[1]) if dxy.size() > 1 else 0), mc)
	if args.has("hide"):
		for n in str(args["hide"]).split(","):
			var node = world.get_node_or_null(n)
			if node:
				node.visible = false
	if args.has("zoom") and world.camera:
		world.camera.zoom = Vector2.ONE * float(args["zoom"])
	if args.has("camcell") and world.camera:
		# --camcell=X,Y centres the camera on that cell (after --zoom)
		var xy: PackedStringArray = str(args["camcell"]).split(",")
		world.camera.position = Grid.cell_center(Vector2i(int(xy[0]), int(xy[1])))

## --jointrig: every organ type that takes blood and is not on the map yet is placed against
## a vessel that already carries blood, so each kind of vessel-organ joint (OrganLayer's roots)
## can be looked at in one base.
static func build_joint_rig(sim: Sim) -> void:
	if sim == null or sim.grid == null or sim.network == null:
		return
	sim.biomass = 9000.0
	sim.network.rebuild(sim)
	var g: Grid = sim.grid
	var have := {}
	for o in sim.organs:
		if o != null:
			have[o.def_id] = true
	for id in Defs.organ_order:
		var def: Dictionary = Defs.organ(str(id))
		if have.has(id) or Defs.num(def, "flow", 0.0) <= 0.0:
			continue
		var placed := false
		for i in g.vessel.size():
			if placed:
				break
			if g.vessel[i] == Grid.V_NONE or i >= sim.network.dist.size() or sim.network.dist[i] < 0:
				continue
			var vc: Vector2i = g.cell_of(i)
			for c in [vc + Vector2i(0, 1), vc + Vector2i(-1, 1), vc + Vector2i(0, -2), vc + Vector2i(-1, -2),
					vc + Vector2i(1, 0), vc + Vector2i(1, -1), vc + Vector2i(-2, 0), vc + Vector2i(-2, -1)]:
				# (placed for free and without the unlock check: this is a look test)
				var fits := true
				var sz = def.get("size", [1, 1])
				for y in int(sz[1]):
					for x in int(sz[0]):
						var cc: Vector2i = c + Vector2i(x, y)
						if not g.in_bounds(cc) or not g.is_buildable_ground(cc) 								or g.occupant[g.idx(cc)] != -1 or g.vessel[g.idx(cc)] != Grid.V_NONE:
							fits = false
				if fits and sim.place_organ(str(id), c, true) != null:
					print("JOINTRIG %s at %s (vessel %s)" % [str(id), str(c), str(vc)])
					placed = true
					break
		if not placed:
			print("JOINTRIG %s: no free spot" % str(id))

## --valverig: closed valves around the heart, one per case of the wet / dry split:
## east top: right next to the heart, and a second one further down the dry vessel (dry on
## both sides); east bottom: behind a fed lung (wet through the organ); north right: a corner;
## north left: inside a loop (blood on both sides); west: a T joint; south left: a crossing;
## south right: a dead end.
static func build_valve_rig(sim: Sim) -> void:
	if sim == null or sim.heart == null:
		return
	sim.biomass = 99999.0
	var hc: Vector2i = sim.heart.cell
	var valves: Array[Vector2i] = []
	route(sim, hc + Vector2i(3, 0), hc + Vector2i(8, 0), "vessel")
	valves.append(hc + Vector2i(3, 0))
	valves.append(hc + Vector2i(6, 0))
	route(sim, hc + Vector2i(3, 2), hc + Vector2i(4, 2), "vessel")
	sim.place_organ("lung", hc + Vector2i(5, 2))
	route(sim, hc + Vector2i(7, 2), hc + Vector2i(9, 2), "vessel")
	valves.append(hc + Vector2i(7, 2))
	route(sim, hc + Vector2i(2, -1), hc + Vector2i(2, -3), "vessel")
	route(sim, hc + Vector2i(2, -3), hc + Vector2i(5, -3), "vessel")
	valves.append(hc + Vector2i(2, -3))
	route(sim, hc + Vector2i(0, -1), hc + Vector2i(0, -4), "vessel")
	route(sim, hc + Vector2i(0, -4), hc + Vector2i(-2, -4), "vessel")
	route(sim, hc + Vector2i(-2, -4), hc + Vector2i(-2, -2), "vessel")
	route(sim, hc + Vector2i(-2, -2), hc + Vector2i(-1, -2), "vessel")
	valves.append(hc + Vector2i(-2, -3))
	route(sim, hc + Vector2i(-1, 1), hc + Vector2i(-7, 1), "vessel")
	route(sim, hc + Vector2i(-4, 0), hc + Vector2i(-4, -2), "vessel")
	valves.append(hc + Vector2i(-4, 1))
	route(sim, hc + Vector2i(0, 3), hc + Vector2i(0, 7), "vessel")
	route(sim, hc + Vector2i(-2, 5), hc + Vector2i(1, 5), "vessel")
	valves.append(hc + Vector2i(0, 5))
	route(sim, hc + Vector2i(2, 3), hc + Vector2i(2, 4), "vessel")
	valves.append(hc + Vector2i(2, 4))
	for c in valves:
		sim.place_vessel(c, "valve")
		var g: Grid = sim.grid
		if g.in_bounds(c) and g.vessel[g.idx(c)] == Grid.V_VALVE and g.valve_closed[g.idx(c)] == 0:
			sim.toggle_valve(c)
	print("VALVERIG heart=%s valves=%s" % [hc, valves])

## --closevalve[=X,Y]: shut the valve in that cell (default: the demo valve on the north branch).
## A cell without a valve gets one first (over a vessel or on free ground).
func _close_valve() -> void:
	if world == null or world.sim == null or world.sim.heart == null:
		return
	var sm: Sim = world.sim
	var cell: Vector2i = sm.heart.cell + Vector2i(1, -3)
	var xy: PackedStringArray = str(args.get("closevalve", "1")).split(",")
	if xy.size() >= 2:
		cell = Vector2i(int(xy[0]), int(xy[1]))
	var g: Grid = sm.grid
	if g.in_bounds(cell) and g.vessel[g.idx(cell)] != Grid.V_VALVE:
		sm.biomass = maxf(sm.biomass, 1000.0)
		sm.place_vessel(cell, "valve")
	if not g.in_bounds(cell) or g.vessel[g.idx(cell)] != Grid.V_VALVE:
		print("CLOSEVALVE no valve at ", cell)
		return
	if g.valve_closed[g.idx(cell)] == 0:
		sm.toggle_valve(cell)
	print("CLOSEVALVE cell=%s closed=%s heart=%s" % [cell, g.valve_closed[g.idx(cell)] == 1, sm.heart.cell])

var _mouse_cell := Vector2i(-999, -999)
var _stress_t0 := 0
var _worst := 0.0
var _last_us := 0

## --fxtest=N (with --demo): at frame N fire the in-world feedback effects at once (level up,
## wound + hit flash, destroyed and removed organs, floating "+N", wave-start rings, an emerging
## enemy, a vessel pulse and a rupture) so one --shot a few frames later shows them all.
## --fxability=N: at frame N use Antibiotic and Fever (mint wash, warm rings).
func _fx_test() -> void:
	var sm: Sim = world.sim
	var hc: Vector2i = sm.heart.cell
	for o in sm.organs.duplicate():
		match str(o.def_id):
			"lung":
				if o.level == 1:
					sm.upgrade_organ(o)
			"liver":
				o.damage(o.max_hp * 0.45)
			"mast_cell":
				sm.remove_organ(o, true)
			"lymph_node":
				sm.remove_at(o.cell)
	var fx = world.fx
	if fx != null:
		fx.float_text(Grid.cell_center(hc + Vector2i(-4, -3)), "+12", UITheme.BIOMASS, "bio")
		var pts := PackedVector2Array()
		for x in range(3, 13):
			pts.append(Grid.cell_center(hc + Vector2i(x, 1)))
		fx.path_pulse(pts)
	if world.waves != null and world.waves.has_method("_wave_start_fx"):
		world.waves._wave_start_fx()
	if world.enemies != null:
		world.enemies.spawn("spore_mite", Grid.cell_center(hc + Vector2i(6, 5)))
	sm.damage_vessel(hc + Vector2i(-6, 1), 1e6)

func _process(_d: float) -> void:
	_frames += 1
	if args.has("fxtest") and _frames == int(args["fxtest"]):
		_fx_test()
	if args.has("siltest") and _frames == 2:
		# white hit-flash silhouettes: alpha kept, every visible pixel pure white, built fast
		for id in ["lung", "heart"]:
			var src: Texture2D = world.organ_layer.texture_for(id)
			var t0 := Time.get_ticks_usec()
			var sil: Texture2D = OrganLayer.silhouette("siltest:" + id, src)
			var us := Time.get_ticks_usec() - t0
			var img: Image = sil.get_image()
			var orig: Image = src.get_image().duplicate()
			if orig.is_compressed():
				orig.decompress()
			orig.convert(Image.FORMAT_RGBA8)
			orig.resize(img.get_width(), img.get_height(), Image.INTERPOLATE_BILINEAR)
			var bad := 0
			for y in range(0, img.get_height(), 5):
				for x in range(0, img.get_width(), 5):
					var c: Color = img.get_pixel(x, y)
					var o: Color = orig.get_pixel(x, y)
					if absf(c.a - o.a) > 0.02 or (c.a > 0.0 and minf(c.r, minf(c.g, c.b)) < 0.99):
						bad += 1
			print("SILTEST %s %dx%d build_us=%d bad=%d" % [id, img.get_width(), img.get_height(), us, bad])
	if args.has("pauseclose") and _frames == int(args["pauseclose"]) and world != null and world.sim != null:
		world.sim.paused = true
		_close_valve()
	if args.has("fxability") and _frames == int(args["fxability"]):
		world.sim.glucose = 300.0
		world.sim.use_ability("antibiotic")
		world.sim.use_ability("fever")
	if _mouse_cell.x > -999 and _frames > 5 and is_inside_tree():
		var screen: Vector2 = get_viewport().get_canvas_transform() * Grid.cell_center(_mouse_cell)
		get_viewport().warp_mouse(screen)
	if _stress_t0 > 0:
		var now := Time.get_ticks_usec()
		if _last_us > 0 and _frames > 30:
			_worst = maxf(_worst, (now - _last_us) / 1000.0)
		_last_us = now
		if _frames == int(args.get("frames", "90")) - 1:
			var avg := (now - _stress_t0) / 1000.0 / float(_frames)
			var keys := Sim.prof.keys()
			keys.sort_custom(func(x, y): return Sim.prof[x] > Sim.prof[y])
			for kk in keys:
				print("PROF %-26s %8.1f ms total" % [kk, Sim.prof[kk] / 1000.0])
			print("STRESS process_ms=%.2f (Godot TIME_PROCESS, CPU script time of the last frame)" % (Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0))
			print("STRESS avg_frame_ms=%.2f worst_ms=%.2f fps=%.0f enemies=%d organs=%d" % [avg, _worst, Engine.get_frames_per_second(), world.enemies.count(), world.sim.organs.size()])
	if _frames < int(args.get("frames", "90")):
		return
	if args.has("report"):
		print("HEART_DMG ", Organ.heart_dmg_log)
		var s: Sim = world.sim
		print("REPORT t=%.1f biomass=%.1f glucose=%.1f (+%.2f/-%.2f) O2=%.2f toxins=%.1f perf=%.2f out=%.1f demand=%.1f maxstress=%.2f pathogens=%d organs=%d" % [
			s.time, s.biomass, s.glucose, s.glucose_income, s.glucose_upkeep, s.oxygen, s.toxins,
			s.network.global_perfusion, s.network.heart_output, s.network.total_demand, s.network.max_stress,
			s.blood.count(), s.organs.size()])
		for o in s.organs:
			print("  %s hp=%d conn=%s dist=%d perf=%.2f eff=%.2f status=%s inf=%.2f" % [o.def_id, o.hp, o.connected, o.dist, o.perfusion, o.efficiency, o.status, o.infection])
	if args.has("shot"):
		var img := get_viewport().get_texture().get_image()
		img.save_png(args["shot"])
		print("SHOT saved ", args["shot"])
	get_tree().quit()

## Small demo base used for screenshots and smoke tests.
static func build_demo(sim: Sim) -> void:
	sim.biomass = 5000.0
	var h: Organ = sim.heart
	var hc := h.cell
	# trunk artery east and west of the heart
	route(sim, hc + Vector2i(3, 1), hc + Vector2i(12, 1), "artery")
	route(sim, hc + Vector2i(-1, 1), hc + Vector2i(-9, 1), "vessel")
	route(sim, hc + Vector2i(1, -1), hc + Vector2i(1, -7), "vessel")
	sim.place_organ("lung", hc + Vector2i(5, -1))
	sim.place_organ("lung", hc + Vector2i(8, 2))
	sim.place_organ("liver", hc + Vector2i(-5, 2))
	sim.place_organ("lymph_node", hc + Vector2i(-8, -1))
	sim.place_organ("nerve_node", hc + Vector2i(2, -5))
	sim.place_organ("mast_cell", hc + Vector2i(11, -1))
	sim.place_organ("antibody_gland", hc + Vector2i(-1, -7))
	# valve on the north branch
	sim.place_vessel(hc + Vector2i(1, -3), "valve")
	# find a nutrient bed and connect a gut to it
	var g := sim.grid
	var best := Vector2i(-1, -1)
	var bd := 1e9
	for y in g.h - 1:
		for x in g.w - 1:
			var c := Vector2i(x, y)
			if sim.can_place_organ("gut", c) == "":
				var d := Vector2(c).distance_to(Vector2(hc))
				if d < bd:
					bd = d
					best = c
	if best.x >= 0:
		sim.place_organ("gut", best)
		var start := hc + Vector2i(1, 3)
		var target := best + Vector2i(0, -1) if best.y > hc.y else best + Vector2i(0, 2)
		route(sim, start, target, "vessel")
	for i in 20:
		var c := hc + Vector2i(-3 + i % 10, 6 + i / 10)
		sim.place_organ("membrane", c)
	sim.place_organ("stem_cell", hc + Vector2i(-6, -4))

## L-shaped vessel route (x first, then y). Skips cells that cannot hold a vessel.
static func route(sim: Sim, a: Vector2i, b: Vector2i, kind: String) -> void:
	var c := a
	var sx := signi(b.x - a.x)
	var sy := signi(b.y - a.y)
	sim.place_vessel(c, kind)
	while c.x != b.x:
		c.x += sx
		sim.place_vessel(c, kind)
	while c.y != b.y:
		c.y += sy
		sim.place_vessel(c, kind)
