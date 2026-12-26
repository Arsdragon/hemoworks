extends SceneTree
## Generate notices from the same Godot version used to export the game.
func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("Expected a destination for engine notices.")
		quit(1)
		return
	var out := FileAccess.open(args[0], FileAccess.WRITE)
	if out == null:
		printerr("Cannot write the requested notices file.")
		quit(1)
		return
	out.store_line(Engine.get_license_text())
	out.store_line("\nThird-party components of Godot Engine")
	for component: Dictionary in Engine.get_copyright_info():
		out.store_line("\n" + str(component["name"]))
		for part: Dictionary in component["parts"]:
			for credit in part["copyright"]:
				out.store_line("  " + str(credit))
			out.store_line("  " + str(part["license"]))
	var license_data := Engine.get_license_info()
	for id in license_data:
		out.store_line("\n" + str(id) + "\n")
		out.store_line(str(license_data[id]))
	out.close()
	quit()
