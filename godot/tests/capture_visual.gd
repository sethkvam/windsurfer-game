extends SceneTree

## Manual visual-regression capture.
## Usage: Godot --path godot --script res://tests/capture_visual.gd -- /tmp/frame.png 0 [ride|shore]

func _initialize() -> void:
	call_deferred("_capture")

func _capture() -> void:
	var arguments := OS.get_cmdline_user_args()
	var output_path := arguments[0] if not arguments.is_empty() else "/tmp/windfall-capture.png"
	var art_style := int(arguments[1]) if arguments.size() > 1 else 0
	var capture_mode := arguments[2] if arguments.size() > 2 else "ride"
	var settings := root.get_node_or_null("GameSettings")
	if settings != null:
		settings.set_art_style(art_style)
		settings.set_graphics_quality(2)

	var game := preload("res://main.tscn").instantiate()
	root.add_child(game)
	for _frame in 12:
		await physics_frame
		await process_frame

	var player := game.get_node("WindSurfer") as WindSurfer
	if capture_mode == "shore":
		player.global_position = Vector3(-34.0, GameConfig.WATER_LEVEL + 0.52, -20.0)
		player.rotation.y = PI * 0.5
		player.velocity = Vector3.ZERO
	else:
		player.velocity = -player.global_transform.basis.z * 11.0
		var effects := player.get_node_or_null("BoardVFX")
		if effects != null:
			effects.update_from_state(11.0, 1.0, true, false, 1.0)
	var settle_frames := 18 if capture_mode == "shore" else 4
	for _frame in settle_frames:
		await process_frame

	var image := root.get_texture().get_image()
	if image == null:
		push_error("Visual capture requires a real rendering driver; do not use --headless")
		quit(1)
		return
	var error := image.save_png(output_path)
	if error != OK:
		push_error("Visual capture failed with error %d" % error)
		quit(1)
		return
	print("Saved Windfall visual capture: %s" % output_path)
	game.queue_free()
	# Give the real audio mixer time to retire synthesized WAV playbacks after
	# AudioDirector stops and detaches its streams during tree exit.
	for _frame in 4:
		await process_frame
	quit(0)
