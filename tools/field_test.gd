extends SceneTree
## Integration checks, run only in the temporary Godot profile supplied by tools/qa.py.

var failures := 0
var checks := 0
var touch := "--touch" in OS.get_cmdline_user_args()
var game
var loc
func _initialize() -> void:
	call_deferred("setup_test")

func setup_test():
	if OS.get_environment("HEMOWORKS_QA") != "1":
		quit(2)
		return
	game = root.get_node("Game")
	loc = root.get_node("Loc")
	game.set_setting("lang", "en" if touch else "ru")
	loc.set_language("en" if touch else "ru")
	await run()
	print("FIELD %d/%d passed" % [checks - failures, checks])
	load("res://scripts/ui/ark_shutdown.gd").request(self, 0 if failures == 0 else 1)

func expect(ok: bool, title: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		print("FIELD FAIL ", title)

func step(n: int):
	for frame in n:
		await process_frame

func key(code: int):
	for pressed in [true, false]:
		var k := InputEventKey.new()
		k.pressed = pressed
		k.keycode = code
		Input.parse_input_event(k)
		await step(2)

func tap(b:Control):
	var pos := b.get_global_rect().get_center()
	var move := InputEventMouseMotion.new()
	move.position = pos
	move.global_position = pos
	root.push_input(move, true)
	for pressed in [true,false]:
		var event := InputEventMouseButton.new()
		event.position = pos
		event.global_position = pos
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event,true)
		await step(2)

func run():
	await _gallery()
	await _scope()
	await _recover()
	await _pipe()
	await _all_wards()
	await _cycles()
	await _lessons()

func _gallery():
	game.settings.tutorial_done=true
	game.go_to_menu()
	await step(9)
	loc.set_language("en" if touch else "ru")
	var menu=current_scene
	menu._open_codex()
	await step(6)
	var c=menu._center.get_child(0)
	c.open_atlas(0,0)
	await step(9)
	var catalog=load("res://scripts/ui/art_catalogue.gd")
	expect(catalog.count()==236,"all plates")
	var known := {}
	for chapter in catalog.chapters():
		for art in chapter.plates:
			var k = int(art.id)
			expect(not known.has(k) and k>0 and not art.name_ru.is_empty() and not art.name_en.is_empty(), "ID %d" % k)
			known[k]=true
			expect(ResourceLoader.exists(art.path) and ResourceLoader.exists(art.mini), "both images %d" % k)
	expect(catalog.search("  легкое ").has(182),"ru search")
	expect(catalog.search("#235")==[235],"number")
	expect(catalog.search("SPoRe mother").has(199),"cross-language search")
	await step(5)
	await tap(c._reader._browse)
	await step(5)
	var sheet=c._gallery
	expect(sheet!=null and sheet.hits.size()==236,"open all")
	if sheet==null:
		return
	await key(KEY_END)
	expect(sheet.selection==235 and sheet.page_start==228,"last 8")
	await step(5)
	await tap(sheet._prev)
	expect(sheet.page_start==216,"prev button")
	sheet.query.text="споровая"
	sheet.query.text_changed.emit(sheet.query.text)
	await step(5)
	expect(sheet.hits.has(199) and sheet.hits.size()<6,"filter")
	await tap(sheet._thumbs[sheet.hits.find(199)].card)
	expect(c._gallery==null and int(c._reader._plates[c._reader._index].id)==199,"jump from filter")
	await step(5)
	await key(KEY_ENTER)
	expect(c._reader._zoom!=null,"open zoom")
	await key(KEY_RIGHT)
	expect(int(c._reader._plates[c._reader._index].id)==200,"turn to neighbour")
	await key(KEY_ESCAPE)
	await key(KEY_ESCAPE)
	await step(3)

func _scope():
	game.start_game("campaign", 7788)
	await step(10)
	var w=current_scene
	var s=w.sim
	var h=w.hud
	var m=w.waves
	var panel=h.scope
	load("res://scripts/world/debug_shot.gd").build_demo(s)
	s.paused=true
	m.wave=16
	m.time_to_next=21.2
	h._update_wave_panel()
	h._update_vitals()
	h._update_goal()
	await step(5)
	expect(h._wave_stack.get_global_rect().end.x<=282,"HUD still fits")
	expect(not h._wave_stack.get_global_rect().intersects(h.tactical.radar.get_global_rect()),"panels separate")
	var start: float = s.time
	await tap(panel.strip)
	expect(panel.is_open and paused,"strip opens a paused plan")
	await step(5)
	if not panel.is_open:
		return
	await tap(panel._cards[3])
	expect(panel._selected==20,"select wave")
	await step(5)
	await key(KEY_ESCAPE)
	expect(not paused and s.paused and s.time==start,"restore pause")
	s.paused=false
	await key(KEY_F2)
	expect(paused and panel.is_open,"F2 shortcut")
	await key(KEY_F2)
	expect(not paused and not s.paused,"keyboard resume")
	s.paused=true
	m.wave=19
	m.time_to_next=5
	h._update_wave_panel()
	await step(5)
	expect(panel.warning() and panel.target.visible and not h._countdown_chip.visible,"no overlap")
	m.call_next_wave()
	m._update_pending(0.1)
	h._hide_wave_banner()
	h._update_wave_panel()
	await step(5)
	expect(panel._boss!=null and panel.target.visible,"boss health")
	if panel._boss!=null:
		await tap(panel.target)
		expect(h.tactical._beacon_at==panel._boss.pos,"jump to boss")
		w.enemies.damage_enemy(panel._boss,8000)
		h._update_wave_panel()
		expect(panel._boss==null and not panel.target.visible,"boss defeated")

func _recover() -> void:
	game.start_game("campaign", 17)
	await step(10)
	var w = current_scene
	w.sim.paused = true
	var em = w.enemies
	var m = w.waves
	m.wave = m.total_waves
	m.time_to_next = 0
	m._pending.clear()
	var scope = w.hud.scope
	var pos: Vector2 = w.sim.heart.center() + Vector2(184, 0)
	var sac = em.spawn("spore_sac", pos)
	sac.spawn_t = 0.0
	em._tick_sac(sac, 0.1)
	expect(sac.live_kids == 1, "sac has a child")
	var child = em.enemies.back()
	em.apply_slow(child, 0.65, 0.6)
	em.apply_vuln(child, 1.3, 0.4)
	var boss = em.spawn("spore_mother", pos)
	boss.spawn_t = 1.5
	var mob = em.spawn("driller", pos)
	mob.elite = "armored"
	mob.hp = 0.5
	mob.max_hp = 123.5
	mob.atk_t = 0.75
	var state: int = em._rng.state
	var saved = JSON.parse_string(JSON.stringify(em.to_save()))
	em.from_save(saved)
	expect(em._rng.state == state, "enemy random stream survives JSON")
	sac = em.enemies[0]
	child = em.enemies[1]
	boss = em.enemies[2]
	mob = em.enemies[3]
	expect(sac.live_kids == 1 and child.parent_sac == sac, "sac child link")
	expect(is_equal_approx(child.slow_mult,0.65) and is_equal_approx(child.vuln_mult,1.3), "aura modifiers")
	expect(is_equal_approx(child.slow_t,0.6) and is_equal_approx(child.vuln_t,0.4), "aura timers")
	expect(is_equal_approx(boss.spawn_t,1.5), "mother timer")
	expect(mob.elite=="armored" and is_equal_approx(mob.hp,0.5) and is_equal_approx(mob.max_hp,123.5) and is_equal_approx(mob.atk_t,0.75), "elite health and attack cooldown")
	var speed: float = mob.speed
	em.from_save(JSON.parse_string(JSON.stringify(em.to_save())))
	expect(is_equal_approx(em.enemies[3].speed,speed), "no stacking after reload")
	sac = em.enemies[0]
	em.damage_enemy(em.enemies[1],10000)
	expect(sac.live_kids == 0, "child death reopens spawn slot")
	w.hud._hide_wave_banner()
	scope.refresh()
	expect(scope._boss!=null and scope._remnant==null,"mother has priority")
	em.damage_enemy(em.enemies[2],10000)
	scope.refresh()
	expect(scope._boss==null and scope._remnant==sac and scope.target.visible, "spot stationary infection")
	await tap(scope.target)
	expect(w.hud.tactical._beacon_at==sac.pos, "jump to hidden sac")
	em.from_save([{"id":"spore_sac","x":pos.x,"y":pos.y,"live_kids":2}, {"id":"driller","x":pos.x,"y":pos.y}])
	scope.refresh()
	expect(em.enemies[0].live_kids==0 and em.enemies[1].elite=="", "legacy enemy save does not reroll elites")
	em.damage_enemy(em.enemies[0],10000)
	scope.refresh()
	expect(scope._remnant==em.enemies[1], "locate last roaming enemy")

func action_of(node: Node, label: String):
	for n in node.find_children("*","Button",true,false):
		if n.get_meta("act","")==label:
			return n
	return null

func _pipe():
	var boards=load("res://scripts/world/practice_boards.gd")
	boards.start(2)
	await step(12)
	var w=current_scene
	var h=w.hud
	var s=w.sim
	s.paused=true
	var tool=w.build_tool
	var g=s.grid
	var best=-1
	var high=-1.0
	for i in g.vessel.size():
		if g.vessel[i]==1 and s.network.stress.size()>i and s.network.stress[i]>high:
			high=s.network.stress[i]
			best=i
	var c=g.cell_of(best)
	var unit=s.vessel_cost("artery")-s.vessel_cost("vessel")
	if not touch:
		await key(KEY_N)
		expect(tool.selected=="nk_cell" and not h.scope.is_open,"NK Cell keeps its hotkey")
	tool.select("")
	h.pin_cell(c)
	await step(5)
	var b=action_of(h._inspector_content,"reinforce")
	expect(b!=null and not b.disabled and tool.pinned_vessel==c,"upgrade shown")
	var prev=s.biomass
	await tap(b)
	await step(5)
	expect(is_equal_approx(s.biomass,prev-unit) and g.get_vessel(c)==2 and tool._undo.size()==1,"cost is difference")
	expect(s.grid.vessels_dirty,"preview did not touch network")
	expect(action_of(h._inspector_content,"reinforce")==null,"direct action hidden")
	tool._undo_last()
	await step(4)
	expect(g.get_vessel(c)==1 and is_equal_approx(prev,s.biomass) and action_of(h._inspector_content,"reinforce")!=null,"undo exact")
	s.biomass=unit-0.01
	h._update_inspector()
	expect(action_of(h._inspector_content,"reinforce").disabled,"reject insufficient funds")
	expect(not tool.reinforce(c),"no back door")
	s.biomass=unit
	h._update_inspector()
	expect(not action_of(h._inspector_content,"reinforce").disabled,"exact price")
	s.remove_at(c)
	var saved=s.biomass
	h._reinforce(c)
	await step(4)
	expect(is_equal_approx(saved,s.biomass) and g.get_vessel(c)==0 and not h.has_pin(),"clicked after break")
	for i in g.vessel.size():
		if g.vessel[i]==3:
			h.pin_cell(g.cell_of(i))
			expect(action_of(h._inspector_content,"reinforce")==null and not tool.reinforce(g.cell_of(i)),"no valve replacements")
			break
	tool.select("vessel")
	expect(not h.has_pin(),"pin clears for tool")

func _contents(path: String) -> String:
	return FileAccess.get_file_as_string(path) if FileAccess.file_exists(path) else ""


func _all_wards() -> void:
	var boards = load("res://scripts/world/practice_boards.gd")
	var meta = root.get_node("Meta")
	var original: Dictionary = meta.profile.duplicate(true)
	var slots := {}
	var before := {}
	for name in ["autosave", "save_manual", "achievements"]:
		before[name] = _contents("user://%s.json" % name)
	# Exercise lock guards before opening all wards in the in-memory test profile.
	for level in meta.levels:
		if not meta.level_unlocked(level.id):
			expect(not boards.start(boards.rehearsal(level.id)), "locked %s" % level.id)
	for level in meta.levels:
		meta.profile.levels[level.id] = {"won": 1, "stars": 1}
	var starting: Dictionary = meta.profile.duplicate(true)
	for level in meta.levels:
		var id: String = level.id
		var n: int = boards.rehearsal(id)
		expect(n >= 100 and not slots.has(boards.slot(n)), "dedicated save " + id)
		slots[boards.slot(n)] = id
		for difficulty in ["easy", "normal", "hard"]:
			var sim = boards.build(n, difficulty)
			var model = load("res://scripts/simulation/sim.gd").new()
			model.setup_new(int(level.seed), "campaign", difficulty, id)
			expect(sim.mode == "sandbox" and sim.level_id == id and sim.difficulty == difficulty, "mode " + id)
			expect(model.grid.tissue == sim.grid.tissue and model.grid.breaches == sim.grid.breaches and model.grid.nutrient == sim.grid.nutrient, "ward geometry " + id)
			var wd = load("res://scripts/simulation/wave_manager.gd")
			var trial = wd.new()
			trial.setup(sim)
			var live = wd.new()
			live.setup(model)
			var saved_state: int = sim.rng.state
			for i in level.waves.size():
				expect(live.forecast(i + 1) == trial.forecast(i + 1) and not trial.forecast(i + 1).is_empty(), "wave %s %s %d" % [difficulty, id, i + 1])
			expect(live.forecast(level.waves.size()+1).is_empty() and trial.forecast(level.waves.size()+1)==live.forecast(1), "campaign cap and manual loop " + id)
			expect(sim.rng.state == saved_state and trial.wave == 0 and trial.scheduled_count() == 0, "read-only " + id)
			live.free()
			trial.free()
			model.free()
			sim.free()
		if not boards.start(n, "hard"):
			expect(false, "start " + id)
			continue
		await step(12)
		var w = current_scene
		var s = w.sim
		expect(s.mode == "sandbox" and boards.index(s) == n and s.condition.id == level.condition.id, "condition " + id)
		expect(w.get_node("Achievements")._debug and w.waves.time_to_next == 0, "practice isolation " + id)
		expect(boards.objective(s) == "DRILL_AIM", "objective " + id)
		var forecast: Array = w.waves.forecast(1)
		w.waves.call_next_wave()
		expect(w.waves._pending == forecast, "preview matches spawn queue " + id)
		if not forecast.is_empty():
			forecast[0].left = 0
			expect(w.waves._pending[0].left > 0, "queue copy " + id)
		await step(8)
		w.hud._save_game()
		var previous: int = s.condition._tumors().size()
		expect(not boards.saved(n).is_empty() and boards.resume(n), "resume " + id)
		await step(14)
		w = current_scene
		expect(w.waves.wave == 1 and w.sim.level_id == id and boards.index(w.sim) == n, "saved wave " + id)
		expect(w.sim.condition._tumors().size() == previous, "no duplicate tumour " + id)
		expect(starting == meta.profile, "campaign still intact " + id)
		for key in before:
			expect(_contents("user://%s.json" % key) == before[key], "%s unchanged in %s" % [key,id])
	meta.profile = original


func _cycles() -> void:
	for mode in ["sandbox", "endless"]:
		game.start_game(mode, 451)
		await step(12)
		var w = current_scene
		var m = w.waves
		w.sim.paused = true
		var size: int = root.get_node("Defs").waves.size()
		m.wave = size
		for i in 14:
			var actual: Array = m.forecast(m.wave + 1)
			expect(not actual.is_empty(), "%s loop %d" % [mode, i])
			m._pending = []
			m.call_next_wave()
			expect(m._pending == actual, "loop queue %s %d" % [mode, i])
			if mode == "endless":
				expect(actual[0].hp_mult > 1.0 and actual[0].left <= 40, "endless growth and limit")


func _lessons():
	game.start_game("tutorial")
	await step(13)
	var w=current_scene
	var t=w.tutorial
	expect(t._steps.size() == 40, "forty lesson steps")

	await step(3)
	await tap(t._book)
	expect(paused and t.manual!=null,"open")
	if t.manual==null: return
	var m=t.manual

	await step(3)
	await tap(m.tabs[4])

	await step(3)
	expect(t._step==0 and m.chapter==4,"browse without advancing")
	for i in t._steps.size():
		m.show_step(i)
		await step(1)
		expect(m._preview.texture!=null and m._body.position.y + m._body.get_combined_minimum_size().y < 847,"text height "+str(i))
		expect(m._head.size.x<=535,"header width")
		for b in m.steps:
			if b.visible:
				expect(b.size.x<=532 and b.size.y<=58,"button fit "+str(i))
	await key(KEY_ESCAPE)
	expect(not paused and t.manual==null and w.sim.paused,"info kept paused")
	t._enter_step(3)
	await step(6)

	await step(3)
	var tool=w.build_tool.selected
	await key(KEY_F2)
	var moment=t._step_time
	await step(100)
	expect(not root.is_input_disabled(), "interactive touch preview outlives the timed screenshot helper")
	await key(KEY_8)
	expect(paused and t._step_time==moment and t.manual.chapter==7 and w.build_tool.selected==tool,"do not advance on hotkeys")
	await tap(t.manual.close_button)
	expect(t.manual==null and not paused and not w.sim.paused and w.build_tool.selected==tool,"resume build")
