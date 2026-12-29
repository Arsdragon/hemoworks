extends SceneTree
## A real-time reel for --write-movie, with real builds and combat replay
## saves from steam_replay.gd. No edits to player data or combat rules.
## CUT markers in stdout identify gameplay. Scene loads are trimmed.
var game
var mixer
var labs
var source := ""
var w
var first_frame := 0
var current_clip := ""
var short := false
var failed := false

func _initialize() -> void:
	run.call_deferred()

func step(count: int) -> void:
	for _i in count:
		await process_frame

func focus(point: Vector2, zoom: float) -> void:
	w.camera.zoom = Vector2.ONE * zoom
	w.camera.focus_world(point)

func frame(from: Vector2, to: Vector2, z1: float, z2: float, t: float) -> void:
	var ease := smoothstep(0.0,1.0,t)
	focus(from.lerp(to,ease),lerpf(z1,z2,ease))

func clip(title: String) -> void:
	current_clip = title
	first_frame = Engine.get_frames_drawn()

func end_clip() -> void:
	print("CUT ",current_clip," ",first_frame," ",Engine.get_frames_drawn())

func fail(title: String) -> void:
	printerr("REEL ERROR ",title)
	failed = true

func ready_scene(point: Vector2, z: float) -> void:
	await scene_changed
	w = current_scene
	focus(point,z)
	await step(7)
	root.warp_mouse(Vector2(1592,253))
	await step(3)

func replay(slot: String, point: Vector2, z: float) -> void:
	game.start_game("campaign",1,source.path_join(slot+".json"))
	await ready_scene(point,z)

func run() -> void:
	source = OS.get_environment("HEMOWORKS_REPLAYS")
	if OS.get_environment("HEMOWORKS_QA") != "1" or not source.is_absolute_path() or (DisplayServer.get_name() == "headless" and not "--dry-run" in OS.get_cmdline_user_args()):
		quit(2)
		return
	for slot in ["airlock-02","allergy-01","ark_heart-03","tumor-04","thrombosis-02"]:
		if not FileAccess.file_exists(source.path_join(slot+".json")):
			fail("Missing "+slot)
			quit(2)
			return
	var lang := "en" if "--en" in OS.get_cmdline_user_args() else "ru"
	short = "--sample" in OS.get_cmdline_user_args()
	root.content_scale_size = Vector2i(1600,900)
	game = root.get_node("Game")
	mixer = root.get_node("Audio")
	labs = load("res://scripts/world/practice_boards.gd")
	game.settings.tutorial_done = true
	game.settings.edge_scroll = false
	game.settings.vol_music = 0.0
	game.settings.lang = lang
	mixer.apply_volumes()
	root.get_node("Loc").set_language(lang)
	Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	await opening()
	await grow()
	if not short:
		await connect_wings()
		await raid()
		await defence()
		await clot()
		await finale()
	print("REEL DONE ",lang," ",not failed)
	load("res://scripts/ui/ark_shutdown.gd").request(self, 1 if failed else 0)

func opening() -> void:
	await replay("airlock-02",Vector2(1184,884),0.445)
	clip("pulse")
	for i in (45 if short else 108):
		frame(Vector2(1184,884),Vector2(936,919),0.445,1.62,i/103.0)
		if i == 35:
			w.sim.use_ability("fever")
		await process_frame
	end_clip()

func grow() -> void:
	var data = labs.entry(1)
	game.start_game("sandbox",int(data.seed))
	var heart := Vector2(1168,912)
	await ready_scene(heart,2.48)
	var todo: Array = []
	# Reveal each branch from the inside out while the camera pulls back.
	for j in data.routes.size():
		for cell in labs._line(data.routes[j]):
			todo.append(["vessel",cell])
		if j<2:
			var organ: Array = data.organs[j]
			todo.append([organ[0],Vector2i(organ[1],organ[2])])
	for j in range(2,data.organs.size()):
		var organ: Array = data.organs[j]
		todo.append([organ[0],Vector2i(organ[1],organ[2])])
	var t := 0
	var next := 6
	clip("branch")
	for i in (36 if short else 174):
		frame(heart,heart+Vector2(-38,-36),2.48,0.94,i/158.0)
		if t<todo.size() and i >= next:
			var job: Array = todo[t]
			var cell: Vector2i = job[1]
			if job[0] == "vessel":
				if w.sim.grid.get_vessel(cell)==0:
					if not w.sim.place_vessel(cell,"vessel"):
						fail("vessel "+str(cell))
					if t%4==0:
						mixer.play_sfx("place")
				next = i+2
			else:
				if w.sim.place_organ(job[0],cell)==null:
					fail(str(job))
				mixer.play_sfx("place")
				next = i+7
			t += 1
		await process_frame
	end_clip()
	if t!=todo.size() and not short:
		fail("short branch sequence")

func connect_wings() -> void:
	if not labs.start(2,"normal"):
		fail("practice unavailable")
		return
	await ready_scene(Vector2(1198,849),0.434)
	var m = w.hud.tactical
	clip("plan")
	await step(15)
	m.lens = m.FLOW
	m.open()
	await step(27)
	m._open_first_plan()
	await step(35)
	m._planner.quote("artery")
	await step(32)
	m._planner.confirm()
	await step(9)
	if m.is_open:
		fail("planner did not confirm")
	var pos: Vector2 = w.camera.position
	var z: float = w.camera.zoom.x
	for i in 53:
		frame(pos,pos+Vector2(-25,13),z,maxf(1.53,z),i/52.0)
		await process_frame
	end_clip()

func raid() -> void:
	await replay("allergy-01",Vector2(1358,691),2.1)
	clip("allergy")
	for i in 96:
		frame(Vector2(1358,691),Vector2(1124,864),2.1,0.59,i/95.0)
		await process_frame
	end_clip()

func defence() -> void:
	await replay("ark_heart-03",Vector2(1152,874),1.38)
	clip("scan")
	await step(16)
	var h = w.hud
	h.scope.open()
	await step(34)
	h.scope._select(14)
	await step(41)
	h.scope.close()
	await step(10)
	h.tactical.lens = h.tactical.DANGER
	h.tactical.open()
	await step(35)
	h.tactical._focus(1)
	await step(31)
	h.tactical.close()
	await step(5)
	end_clip()

func clot() -> void:
	await replay("thrombosis-02",Vector2(956,873),1.51)
	clip("clear")
	for i in 111:
		frame(Vector2(956,873),Vector2(1144,892),1.51,1.85,i/109.0)
		if i==38:
			w.sim.use_ability("antibiotic")
		await process_frame
	end_clip()

func finale() -> void:
	await replay("tumor-04",Vector2(1307,706),1.81)
	clip("tumor")
	for i in 168:
		frame(Vector2(1307,706),Vector2(1168,872),1.81,0.44,i/154.0)
		if i==69:
			w.sim.use_ability("fever")
		await process_frame
	end_clip()
