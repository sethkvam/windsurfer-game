extends SceneTree

## Manual visual-regression capture.
## Usage: Godot --path godot --script res://tests/capture_visual.gd -- /tmp/frame.png 0 [ride|shore|course|catapult|treading|climbing|board]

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
	if capture_mode in ["catapult", "treading", "climbing"]:
		_prepare_recovery_capture(player, capture_mode)
	elif capture_mode == "course":
		_prepare_course_capture(game, player)
	elif capture_mode == "board":
		_prepare_board_capture(player)
	elif capture_mode == "shore":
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

func _prepare_recovery_capture(player: WindSurfer, capture_mode: String) -> void:
	# Advance the real deterministic recovery controller instead of setting a
	# presentation-only pose, so these frames also exercise phase integration.
	player.set_physics_process(false)
	player._last_aero = {"force": Vector3(720.0, 0.0, 210.0)}
	player._begin_wipeout(Vector3(12.0, 0.0, 2.0), 750.0)
	var target_seconds := 0.58
	if capture_mode == "treading":
		target_seconds = WindSurfer.CATAPULT_DURATION_SECONDS + 0.72
	elif capture_mode == "climbing":
		target_seconds = (
			WindSurfer.CATAPULT_DURATION_SECONDS
			+ WindSurfer.TREADING_DURATION_SECONDS
			+ 0.64
		)
	var fixed_delta := 1.0 / GameConfig.PHYSICS_HZ
	for _frame in ceili(target_seconds / fixed_delta):
		var sample := player.wind_field.sample_at(player.global_position, player.simulation_time)
		var apparent := sample.velocity - player.velocity
		player.simulation_time += fixed_delta
		player._update_wipeout(fixed_delta, sample, apparent)

func _prepare_course_capture(game: Node, player: WindSurfer) -> void:
	var beacon := game.find_child("ActiveGateBeacon", true, false) as Node3D
	if beacon == null:
		return
	player.global_transform = Transform3D(
		beacon.global_transform.basis,
		beacon.global_position + beacon.global_transform.basis.z * 28.0
	)
	player.velocity = -player.global_transform.basis.z * 7.0
	var camera_rig := player.find_child("SpringFollowCamera", true, false)
	if camera_rig != null and camera_rig.has_method("_snap_to_target"):
		camera_rig.call("_snap_to_target")

func _prepare_board_capture(player: WindSurfer) -> void:
	# This remains the real main-scene player and authored GLB. Freeze only the
	# manual capture pose so the close-up cannot drift between runs.
	var hud := player.get_parent().get_node_or_null("GameHUD") as CanvasLayer
	if hud != null:
		hud.visible = false
	player.set_physics_process(false)
	player.velocity = Vector3.ZERO
	player.global_position += Vector3.UP * 0.82
	player.rotation.y = deg_to_rad(-28.0)
	var camera_rig := player.find_child("SpringFollowCamera", true, false) as Node3D
	if camera_rig == null:
		return
	var camera := camera_rig.get_node_or_null("ChaseCamera") as Camera3D
	if camera == null:
		return
	var forward := -player.global_transform.basis.z.normalized()
	var right := player.global_transform.basis.x.normalized()
	camera_rig.set_process(false)
	camera_rig.global_position = player.global_position + right * 3.05 + forward * 3.25 + Vector3.UP * 2.35
	camera_rig.look_at(player.global_position + forward * 0.12 - Vector3.UP * 0.12, Vector3.UP)
	camera.fov = 46.0
	camera.current = true
