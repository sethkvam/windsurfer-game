extends SceneTree

const TestTemp := preload("res://tests/test_temp.gd")

## Art-direction showcase capture: a frozen, UI-free rider on the live ocean.
## Usage: Godot --path godot --script res://tests/capture_showcase.gd -- /abs/out.png [style 0-2] [hero|chase|wide|back|rider|rider-zoom|board|island|gate|wake]

func _initialize() -> void:
	call_deferred("_capture")

func _capture() -> void:
	var arguments := OS.get_cmdline_user_args()
	var output_path := arguments[0] if not arguments.is_empty() else TestTemp.path("windfall-showcase.png")
	var art_style := int(arguments[1]) if arguments.size() > 1 else 0
	var shot := arguments[2] if arguments.size() > 2 else "hero"

	var game := preload("res://main.tscn").instantiate()
	root.add_child(game)
	for _frame in 12:
		await physics_frame
		await process_frame
	# The saved profile applies during startup; set the requested style after it.
	var settings := root.get_node_or_null("GameSettings")
	if settings != null:
		settings.set_art_style(art_style)
		settings.set_graphics_quality(2)
		settings.set_sea_condition(2)
	for child in game.get_children():
		if child is CanvasLayer:
			(child as CanvasLayer).visible = false

	var player := game.get_node("WindSurfer") as WindSurfer
	# Swell ramps in over several seconds of play; show the settled sea state.
	var field := player.wind_field
	field.waves.set_sea_state(2, player.simulation_time, true)
	if field.ocean_material != null:
		field.waves.apply_to(field.ocean_material, player.simulation_time)
	player.set_physics_process(false)
	player.velocity = -player.global_transform.basis.z * 9.0
	player.rotation.y = deg_to_rad(24.0)
	var wind := player.wind_field.sample_at(player.global_position, player.simulation_time)
	for _step in 30:
		player.sim._advance_stance(1.0 / 60.0, wind.velocity - player.velocity, wind.velocity, wind.gust_factor)
	var effects := player.get_node_or_null("BoardVFX")
	if effects != null:
		effects.update_from_state(9.0, 1.0, true, false, 1.0)

	if shot == "wake" and effects != null:
		# Carve a gentle arc so the world-space trail has a real path to follow.
		var step := 1.0 / 60.0
		for _frame in 150:
			player.rotation.y += deg_to_rad(10.0) * step
			player.global_position += -player.global_transform.basis.z * 9.0 * step
			effects.update_from_state(9.0, 1.0, false, false, step)
			await process_frame
	var original_helmet := -1
	var camera_rig := player.find_child("SpringFollowCamera", true, false) as Node3D
	var camera := camera_rig.get_node("ChaseCamera") as Camera3D
	camera_rig.set_process(false)
	var forward := -player.global_transform.basis.z.normalized()
	var right := player.global_transform.basis.x.normalized()
	var base := player.global_position
	match shot:
		"chase":
			camera_rig.global_position = base - forward * 7.5 + right * 1.6 + Vector3.UP * 2.6
			camera_rig.look_at(base + forward * 6.0 + Vector3.UP * 1.2, Vector3.UP)
			camera.fov = 62.0
		"wide":
			camera_rig.global_position = base + right * 11.0 + forward * 5.0 + Vector3.UP * 2.2
			camera_rig.look_at(base + Vector3.UP * 1.6 - right * 6.0, Vector3.UP)
			camera.fov = 55.0
		"rider":
			var rider := player.find_child("PoseLeftShoulder", true, false) as Node3D
			var chest := rider.global_position if rider != null else base + Vector3.UP * 1.2
			camera_rig.global_position = chest - right * 2.4 + forward * 1.2 + Vector3.UP * 0.45
			camera_rig.look_at(chest + Vector3.UP * 0.05, Vector3.UP)
			camera.fov = 40.0
		"rider-zoom":
			var torso := player.find_child("PoseLeftShoulder", true, false) as Node3D
			var focus := torso.global_position if torso != null else base + Vector3.UP * 1.2
			camera_rig.global_position = focus - right * 2.4 + forward * 1.2 + Vector3.UP * 0.45
			camera_rig.look_at(focus - Vector3.UP * 0.15, Vector3.UP)
			camera.fov = 18.0
		"face", "face-bare", "face-front":
			if shot != "face" and settings != null:
				original_helmet = settings.helmet_style
				settings.set_helmet_style(3)
				await process_frame
			var skeleton := player.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
			var head := skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("head"))
			var face := head.origin + head.basis.y.normalized() * 0.1
			if shot == "face-front":
				# The side-on rider looks toward the board's right bow.
				camera_rig.global_position = face + (right * 0.84 + forward * 0.54) * 0.5 + Vector3.UP * 0.05
				camera.fov = 45.0
			else:
				camera_rig.global_position = face + forward * 1.1 - right * 0.7 + Vector3.UP * 0.12
				camera.fov = 22.0
			camera_rig.look_at(face, Vector3.UP)
		"wake":
			camera_rig.global_position = base + forward * 3.0 + right * 5.0 + Vector3.UP * 7.0
			camera_rig.look_at(base - forward * 6.0 + Vector3.UP * 0.5, Vector3.UP)
			camera.fov = 58.0
		"gate":
			var gate := get_nodes_in_group("course_gate")[1] as Node3D
			var gate_basis := gate.global_transform.basis
			camera_rig.global_position = gate.global_position + gate_basis.z * 13.0 + gate_basis.x * 5.0 + Vector3.UP * 2.6
			camera_rig.look_at(gate.global_position + Vector3.UP * 2.2, Vector3.UP)
			camera.fov = 55.0
		"island":
			var island := Vector3(-68.0, 0.0, -20.0)
			camera_rig.global_position = island + Vector3(44.0, 9.0, 34.0)
			camera_rig.look_at(island + Vector3(0.0, 3.0, 0.0), Vector3.UP)
			camera.fov = 50.0
		"sail", "sail-lee":
			var sail_normal := right
			for node in player.find_children("*", "MeshInstance3D", true, false):
				if node.has_meta("wind_deformed_sail") and node.is_visible_in_tree():
					sail_normal = (node as Node3D).global_transform.basis.x.normalized()
					break
			var side := 1.0 if shot == "sail" else -1.0
			camera_rig.global_position = base + sail_normal * 6.5 * side + Vector3.UP * 2.8
			camera_rig.look_at(base + Vector3.UP * 2.6, Vector3.UP)
			camera.fov = 46.0
		"beacon":
			var beacon := Vector3(-68.0, 6.1, -20.0)
			camera_rig.global_position = beacon + Vector3(18.0, 4.0, 14.0)
			camera_rig.look_at(beacon + Vector3(0.0, 7.0, 0.0), Vector3.UP)
			camera.fov = 48.0
		"board":
			camera_rig.global_position = base + right * 2.2 + forward * 3.6 + Vector3.UP * 3.4
			camera_rig.look_at(base + forward * 0.6 + Vector3.UP * 0.2, Vector3.UP)
			camera.fov = 44.0
		"back":
			camera_rig.global_position = base - right * 3.2 + forward * 2.6 + Vector3.UP * 2.1
			camera_rig.look_at(base + Vector3.UP * 1.1, Vector3.UP)
			camera.fov = 44.0
		_:
			camera_rig.global_position = base + right * 3.0 + forward * 2.9 + Vector3.UP * 1.9
			camera_rig.look_at(base + Vector3.UP * 1.15, Vector3.UP)
			camera.fov = 42.0
	camera.current = true
	for _frame in 8:
		await process_frame
	await RenderingServer.frame_post_draw

	var image := root.get_texture().get_image()
	var error := image.save_png(output_path)
	if error != OK:
		push_error("Showcase capture failed with error %d" % error)
		quit(1)
		return
	print("Saved showcase: %s" % output_path)
	# The rider profile persists Rider Lab choices; leave it as found.
	if original_helmet >= 0:
		settings.set_helmet_style(original_helmet)
	game.queue_free()
	for _frame in 4:
		await process_frame
	quit(0)
