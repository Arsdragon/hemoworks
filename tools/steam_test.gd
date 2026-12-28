extends SceneTree
## In-memory GodotSteam API fixture. Does not load an SDK, connect to an
## account or contact a service. Run only via tools/qa.py's disposable profile.
class StandIn extends RefCounted:
	signal user_stats_received(game_id: int, result: int, user: int)
	signal get_ticket_for_web_api(handle: int, result: int, size: int, bytes: PackedByteArray)
	var initialized := 0
	var status := 0
	var app := 101
	var owns := true
	var account := 77
	var saves := 0
	var tracked: Array = []
	var requested := 0
	var handle := 0
	var cancelled: Array = []
	func steamInitEx(id: int, callbacks: bool) -> Dictionary:
		initialized += 1
		return {"status": status if callbacks and id == 101 else 1}
	func getAppID() -> int:
		return app
	func getSteamID() -> int:
		return account
	func isDLCInstalled(id: int) -> bool:
		return id == 102 and owns
	func requestUserStats(id: int) -> void:
		requested = id
	func getAchievement(id: String) -> Dictionary:
		return {"ret":true,"achieved":tracked.has(id)}
	func setAchievement(id: String) -> bool:
		tracked.append(id)
		return true
	func storeStats() -> bool:
		saves += 1
		return true
	func getAuthTicketForWebApi(identity: String) -> int:
		if identity != "hemoworks-support":
			return 0
		handle += 1
		return handle
	func cancelAuthTicket(id: int) -> void:
		cancelled.append(id)

var checks := 0
var errors := 0
var replies := []

func _initialize() -> void:
	run.call_deferred()

func expect(ok: bool, title: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		print("STEAM FAIL ", title)

func reply(ok: bool, _body: Dictionary, reason: String) -> void:
	replies.append("success" if ok else reason)

func run() -> void:
	if OS.get_environment("HEMOWORKS_QA") != "1" or OS.has_feature("steam"):
		quit(2)
		return
	var bridge = load("res://scripts/ui/steam_bridge.gd")
	var client = load("res://scripts/core/support_client.gd")
	var config: Dictionary = client.config()
	var source := config.duplicate(true)
	var fake := StandIn.new()
	bridge.start()
	expect(bridge._client == null and int(config.steam_app_id) == 0 and int(config.supporter_dlc_app_id) == 0, "public exports are offline")
	expect(not bridge._init_client(null,101,102), "missing SDK")
	expect(not bridge._init_client(fake,0,0) and not bridge._init_client(fake,101,101) and fake.initialized==0,"invalid IDs")
	fake.status = 1
	expect(not bridge._init_client(fake,101,102), "Steam stopped")
	fake.status = 0
	fake.app = 555
	expect(not bridge._init_client(fake,101,102), "wrong app")
	fake.app = 101
	config.steam_app_id = 101
	config.supporter_dlc_app_id = 102
	config.endpoint = "https://local.invalid"
	var initial_dir := OS.get_user_data_dir()
	var game = root.get_node("Game")
	var meta = root.get_node("Meta")
	# These files belong to a throwaway OS profile, never the player's saves.
	if FileAccess.file_exists("user://support_id.json") or DirAccess.dir_exists_absolute(initial_dir.path_join("steam")):
		push_error("Steam tests need a fresh QA profile. Run tools/qa.py instead.")
		quit(2)
		return
	var first := FileAccess.open("user://support_id.json", FileAccess.WRITE)
	first.store_string("local fixture")
	first.close()
	expect(bridge._use_saves(77) and OS.get_user_data_dir().ends_with("77"),"select Steam user")
	expect(not client.has_identity(),"standalone support data remains separate")
	meta.profile.dna = 89
	meta.save_profile()
	game.set_setting("tutorial_done",true)
	first = FileAccess.open("user://support_id.json",FileAccess.WRITE)
	first.store_string("first player")
	first.close()
	expect(bridge._use_saves(81) and meta.profile.dna == 0 and not game.settings.tutorial_done and not client.has_identity(), "second account starts fresh")
	meta.profile.dna = 4
	meta.save_profile()
	expect(bridge._use_saves(0) and meta.profile.dna == 0 and OS.get_user_data_dir().ends_with("guest"),"guest isolated")
	expect(bridge._use_saves(77) and meta.profile.dna == 89 and game.settings.tutorial_done and client.has_identity(),"restore original account")
	expect(FileAccess.get_file_as_string(initial_dir.path_join("support_id.json"))=="local fixture","standalone file untouched")
	# A previously earned achievement should appear after stats load.
	var f := FileAccess.open("user://achievements.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({"unlocked":{"FIRST_PULSE":1,"not-a-real-achievement":1}}))
	f.close()
	expect(bridge._init_client(fake,101,102), "manual init")
	bridge._setup_achievements()
	expect(fake.requested==77,"request own statistics")
	bridge.unlock("ARTERY")
	bridge.unlock("UNKNOWN")
	fake.user_stats_received.emit(101,1,98)
	fake.user_stats_received.emit(101,2,77)
	fake.user_stats_received.emit(102,1,77)
	expect(fake.tracked.is_empty() and fake.saves==0,"unrelated stats ignored")
	fake.user_stats_received.emit(101,1,77)
	expect(fake.tracked==["FIRST_PULSE","ARTERY"] and fake.saves==1,"queued achievements stored once")
	bridge.unlock("ARTERY")
	expect(fake.tracked.size()==2 and fake.saves==1,"idempotent")
	fake.owns = false
	expect(bridge.chat_client()==null,"DLC absent")
	fake.owns = true
	fake.account = 81
	expect(bridge.chat_client()==null,"account changed")
	fake.account = 77
	expect(bridge.chat_client()==fake,"entitled chat")
	var transport = load("res://tools/steam_probe.gd").new()
	root.add_child(transport)
	var payload := {"channel":"chat","text":"fixture","meta":{"os":"test"},"supporter":true}
	config.endpoint = "http://local.invalid"
	transport._begin(fake,payload,reply)
	expect(replies.pop_back()=="steam_unavailable" and fake.handle==0,"HTTPS required")
	config.endpoint = "https://local.invalid"
	var bytes := PackedByteArray([12, 34, 56, 78])
	transport._begin(fake,payload,reply)
	fake.get_ticket_for_web_api.emit(9,1,4,bytes)
	expect(transport.posted.is_empty(),"foreign handle ignored")
	fake.get_ticket_for_web_api.emit(1,1,3,bytes)
	fake.get_ticket_for_web_api.emit(1,1,3,bytes)
	expect(transport.posted.size()==1 and transport.posted[0].steam_ticket=="0c2238","bounded one-time payload")
	expect(not transport.posted[0].has("meta") and not transport.posted[0].has("supporter") and not payload.has("steam_ticket"),"no extra disclosure")
	transport._finish(true,{},"")
	expect(replies.pop_back()=="success" and fake.cancelled==[1],"released on success")
	for spec in [[2,4],[1,0],[1,5],[1,2561]]:
		transport._begin(fake,payload,reply)
		fake.get_ticket_for_web_api.emit(fake.handle,spec[0],spec[1],bytes)
		expect(replies.pop_back()=="steam_unavailable" and fake.cancelled.back()==fake.handle and transport.posted.size()==1,"reject invalid ticket")
	transport._begin(fake,payload,reply)
	config.endpoint = "https://another.invalid"
	fake.get_ticket_for_web_api.emit(fake.handle,1,4,bytes)
	expect(replies.pop_back()=="steam_unavailable" and transport.posted.size()==1, "block endpoint change")
	transport._begin(fake,payload,reply)
	transport._timer.timeout.emit()
	expect(replies.pop_back()=="steam_unavailable" and fake.cancelled.back()==fake.handle,"timeout")
	transport._begin(fake,payload,reply)
	transport.queue_free()
	await process_frame
	await process_frame
	expect(fake.cancelled.size()==fake.handle and not fake.get_ticket_for_web_api.has_connections(),"panel closed")
	client._config = source
	fake.user_stats_received.disconnect(bridge._on_stats)
	bridge._client = null
	print("STEAM %d/%d passed" % [checks-errors,checks])
	load("res://scripts/ui/ark_shutdown.gd").request(self, 1 if errors else 0)
