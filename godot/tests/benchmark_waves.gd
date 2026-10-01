extends SceneTree

const TestTemp := preload("res://tests/test_temp.gd")
## Fixed scene/camera, 120 warm-up + 600 measured frames, vsync disabled.
## This file also runs unmodified on the pre-wave checkout.
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	DirAccess.make_dir_recursive_absolute(TestTemp.path("windfall-realism"))
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var game := preload("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.profile_director._persistence_enabled = false
	game.profile_director.profile._autosave = false
	var settings := root.get_node("GameSettings")
	settings.set_graphics_quality(1)
	settings.set_art_style(1)
	settings.set_reduced_motion(false)
	if "camera_view" in settings:
		settings.set_camera_view(0)
	var args := OS.get_cmdline_user_args()
	if "sea_condition" in settings:
		settings.sea_condition = int(args[0]) if args.size() else 1
	for child in game.get_children():
		freeze(child)
		if child is CanvasLayer:
			child.visible = false
	var player: WindSurfer = game.player
	player.position = Vector3(30,0.1,40)
	var camera_rig: Node3D = player.get_node("SpringFollowCamera")
	camera_rig.global_position = Vector3(36,4,48)
	camera_rig.look_at(player.position+Vector3.UP*1.8)
	var camera: Camera3D = camera_rig.get_node("ChaseCamera")
	camera.fov = 67.0
	camera.set_cull_mask_value(20, true)
	var times: Array[int] = []
	var previous := Time.get_ticks_usec()
	for frame in 720:
		game.wind_field._physics_process(1.0/60.0)
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		if frame >= 120:
			times.append(now-previous)
		previous = now
	var total := 0.0
	for value in times:
		total += value
	times.sort()
	var report := {"mean_frame_ms":total/times.size()/1000.0,"median_frame_ms":times[300]/1000.0,"p95_frame_ms":times[570]/1000.0,"draw_calls":Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),"primitives":Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)}
	print(JSON.stringify(report))
	var label := args[1] if args.size()>1 else "benchmark"
	var file := FileAccess.open(TestTemp.path("windfall-realism/")+label+".json",FileAccess.WRITE)
	file.store_string(JSON.stringify(report,"\t"))
	quit()
func freeze(node:Node) -> void:
	node.set_process(false)
	node.set_physics_process(false)
	for child in node.get_children():
		freeze(child)
