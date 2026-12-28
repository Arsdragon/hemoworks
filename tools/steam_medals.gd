extends SceneTree
## Offscreen export of the actual in-game medals at Steam's 256 px target.
## Use Godot with a rendering driver. Set HEMOWORKS_MEDALS to an absolute path.
const SIZE := 256
var plate: Control
var id := ""
var earned := false
var art

func _initialize() -> void:
	run.call_deferred()

func run() -> void:
	var folder := OS.get_environment("HEMOWORKS_MEDALS")
	if not folder.is_absolute_path() or DisplayServer.get_name() == "headless":
		quit(2)
		return
	DirAccess.make_dir_recursive_absolute(folder)
	art = load("res://scripts/ui/ark_art.gd")
	var achievements = JSON.parse_string(FileAccess.get_file_as_string("res://data/achievements.json")).achievements
	var canvas := SubViewport.new()
	canvas.size = Vector2i(SIZE, SIZE)
	canvas.disable_3d = true
	canvas.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(canvas)
	plate = Control.new()
	plate.size = canvas.size
	canvas.add_child(plate)
	plate.draw.connect(paint)
	for key: String in achievements:
		if not art.MEDALS.has(key):
			printerr("Missing medal ", key)
			quit(1)
			return
		id = key
		for state in [true, false]:
			earned = state
			plate.queue_redraw()
			await process_frame
			await RenderingServer.frame_post_draw
			var img := canvas.get_texture().get_image()
			img.convert(Image.FORMAT_RGB8)
			var file := "%s%s.jpg" % [id, "" if earned else "_locked"]
			if img.save_jpg(folder.path_join(file), 0.97) != OK:
				printerr("Cannot save ", file)
				quit(1)
				return
	print("MEDALS ", achievements.size() * 2)
	canvas.queue_free()
	plate = null
	await process_frame
	await process_frame
	art = null
	load("res://scripts/ui/ark_shutdown.gd").request(self)

func paint() -> void:
	plate.draw_rect(Rect2(0,0,SIZE,SIZE), Color("#091329"))
	art.draw_medal(plate,id,Vector2(128,128),127.0,"star",1.0,earned)
