class_name ArkShutdown
extends RefCounted
## Close after the last audio mixing buffers have been consumed. Immediate
## SceneTree.quit() while a voice is active can retain the decoder at shutdown.
## No extra node or autoload. Normal transitions between scenes never drain.

static var closing := false
const SCENE_VOICES := &"ark_scene_voices"


static func watch(tree: SceneTree) -> void:
	var close := _window_close.bind(tree)
	if not tree.root.close_requested.is_connected(close):
		tree.root.close_requested.connect(close)
	tree.auto_accept_quit = false
	# Automated captures can quit directly, without a window close event.
	# Audio is an autoload and only exits with the application.
	var mixer := tree.root.get_node_or_null("Audio")
	if not OS.has_feature("web") and mixer != null and not mixer.tree_exiting.is_connected(_direct_exit):
		mixer.tree_exiting.connect(_direct_exit.bind(mixer), CONNECT_ONE_SHOT)


static func _window_close(tree: SceneTree) -> void:
	if closing:
		return
	var hud: Node = tree.current_scene.get_node_or_null("HUD") if tree.current_scene != null else null
	if hud and hud.has_method("_quit_game"):
		hud.call("_quit_game")
	else:
		request(tree)


static func _direct_exit(mixer: Node) -> void:
	if not closing:
		_stop(mixer)
		# Exit via a direct SceneTree.quit() leaves no extra process frames.
		OS.delay_msec(200)


static func _stop(mixer: Node) -> void:
	mixer.set_process(false)
	for voice in mixer.get_children():
		if voice is AudioStreamPlayer or voice is AudioStreamPlayer2D:
			voice.stop()
			voice.stream = null


static func request(tree: SceneTree, status: int = 0) -> void:
	if closing:
		return
	closing = true
	# Finish any game_over callbacks (including progression and autosave) first.
	tree.process_frame.connect(_drain.bind(tree, status), CONNECT_ONE_SHOT)


static func _drain(tree: SceneTree, status: int) -> void:
	tree.paused = true
	tree.root.set_disable_input(true)
	# The result screen animates while paused. Its stars, DNA and medals can
	# otherwise start brand-new sound effects after the last buffer drains.
	if tree.current_scene != null:
		tree.current_scene.propagate_call("set_process", [false])
	# The field current and the optional model sound belong to their scenes,
	# outside the autoload pools. Release them while mixing is still running.
	for voice: Node in tree.get_nodes_in_group(SCENE_VOICES):
		if voice is AudioStreamPlayer:
			voice.stop()
			voice.stream = null
	for animation: Tween in tree.get_processed_tweens():
		animation.kill()
	var mixer := tree.root.get_node_or_null("Audio")
	if mixer:
		_stop(mixer)
	# Fast-forwarded tests can process thousands of frames per real second.
	# The audio driver runs on wall time, independently of speed and pause.
	var deadline := Time.get_ticks_msec() + 130
	# Movie Writer advances the mix once per frame. A single slow render can
	# exceed the wall-time limit before the retiring voices have drained.
	var remaining := 4
	while remaining > 0 or Time.get_ticks_msec() < deadline:
		remaining -= 1
		await tree.process_frame
	tree.quit(status)
