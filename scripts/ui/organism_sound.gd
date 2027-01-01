extends AudioStreamPlayer
## One soft stereo current per active level. The SFX bus owns the user's
## volume and the master limiter. This node follows the lifetime of the HUD.
const CURRENT := "res://assets/audio/current.ogg"
var sim: Sim
var _focused := true
var _gain := 0.0


func _ready() -> void:
	name = "OrganismSound"
	add_to_group(ArkShutdown.SCENE_VOICES)
	process_mode = Node.PROCESS_MODE_ALWAYS
	bus = &"SFX"
	volume_db = -80.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED:
		_focused = false
		_gain = 0.0
		volume_db = -80.0
		stop()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		_focused = true


func _process(delta: float) -> void:
	var enabled := _focused and is_instance_valid(sim) and not sim.ended
	enabled = enabled and not bool(Game.settings.get("mute_current", false))
	enabled = enabled and float(Game.settings.get("vol_sfx", .8)) > 0.0 and float(Game.settings.get("vol_master", .8)) > 0.0
	var target := 0.0
	if enabled and not get_tree().paused:
		target = .071 if sim.paused else .242
	if target == _gain:
		return
	if target > 0.0 and not playing:
		if stream == null:
			if not ResourceLoader.exists(CURRENT):
				set_process(false)
				return
			stream = load(CURRENT)
		play(fposmod(sim.time, stream.get_length()))
	_gain = move_toward(_gain, target, delta * (.75 if target < _gain else .22))
	volume_db = linear_to_db(maxf(.0001, _gain))
	if is_zero_approx(_gain):
		stop()

# A direct SceneTree.quit() skips ArkShutdown's usual drain. Release the
# level decoder here while the audio thread can still retire the playback.
func _exit_tree() -> void:
	stop()
	stream = null
	_gain = 0.0
