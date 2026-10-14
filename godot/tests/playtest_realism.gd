extends SceneTree

const TestTemp := preload("res://tests/test_temp.gd")

## Reproducible, rendered main-scene sailing trials. Runs real input actions,
## controller, collision, rig and camera; optional screenshots require graphics.
const DT := 1.0 / 60.0
var observations: Array = []
var started_ms := Time.get_ticks_msec()
var physics_usec: Array[int] = []
var last_telemetry: Dictionary = {}
var maneuvers: Array = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var label := args[0] if not args.is_empty() else "after"
	DirAccess.make_dir_recursive_absolute(TestTemp.path("windfall-realism"))
	var realtime := args.size() > 2 and args[2] == "realtime"
	var rendered := DisplayServer.get_name() != "headless"
	if not realtime:
		Engine.physics_ticks_per_second = 600
		Engine.time_scale = 10.0
	var settings := root.get_node("GameSettings")
	# Direct values keep scripted trials out of the player's saved preferences.
	settings.kit.sailing_realism = int(args[1]) if args.size() > 1 else 1
	settings.graphics_quality = 1
	settings.sea_condition = int(args[3]) if args.size() > 3 else 0
	var game := preload("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.profile_director._persistence_enabled = false
	game.profile_director.profile._autosave = false
	settings.sea_condition = int(args[3]) if args.size() > 3 else 0
	settings.kit.sailing_realism = int(args[1]) if args.size() > 1 else 1
	for child in game.get_children():
		_freeze(child)
		if child is CanvasLayer:
			child.visible = false
	var player := game.get_node("WindSurfer") as WindSurfer
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	player.set_physics_process(false)
	player.freestyle_enabled = false
	var field := player.wind_field
	var streaks := game.get_node("World")._wind_visualizer as WindVisualizer
	root.get_node("GameEvents").telemetry_updated.connect(func(data: Dictionary): last_telemetry = data)
	root.get_node("GameEvents").maneuver_completed.connect(func(kind: String, _side: String): maneuvers.append(kind))
	var cases := [
		["calm", 0.0, 0.0, 0.0], ["light_reach", 5.0, 0.0, 0.0],
		["beam_reach", 11.0, 0.0, 0.0], ["strong_reach", 18.0, 0.0, 0.0],
		["close_hauled", 11.0, 40.0, 0.0], ["broad_reach", 11.0, -40.0, 0.0],
		["downwind", 11.0, -90.0, 0.0], ["upwind", 11.0, 90.0, 0.0],
		["tack", 11.0, 25.0, 6.0], ["gybe", 11.0, -45.0, 8.0],
		["gust_transition", 9.0, 0.0, 4.0], ["port_reach", 11.0, 180.0, 0.0],
		["strong_eased", 18.0, 0.0, 0.0], ["wind_dies", 11.0, 0.0, 8.0],
	]
	for trial in cases:
		if realtime and trial[0] not in ["beam_reach", "tack", "gybe", "gust_transition"]:
			continue
		maneuvers.clear()
		field._weather_target = {}
		field._has_sample_time = false
		field._latest_sample_time = 0.0
		field.simulation_time_seconds = 1200.0
		field.waves.set_sea_state(settings.sea_condition, 1200.0, true)
		field.waves.set_wind_direction(Vector3(0.3, 0, 0.1), 1200.0, true)
		field.base_speed_mps = trial[1]
		field.prevailing_direction = Vector3.RIGHT
		field.gust_delta_mps = 0.0
		field.turbulence_limit_mps = 0.0
		player.reset_to_spawn()
		player.simulation_time = 1200.0
		player.rotation.y = deg_to_rad(trial[2])
		player.global_position = player.global_basis.z * 45.0 + player.global_basis.x * 30.0 + Vector3.UP * WindSurfer.WATER_RIDE_HEIGHT
		player.position.y = field.waves.sample_at(player.position,field.simulation_time_seconds).height + WindSurfer.WATER_RIDE_HEIGHT
		player.velocity = -player.global_basis.z * trial[3]
		var target_heading := player.rotation.y
		var max_speed := 0.0
		var max_heel := 0.0
		var max_pitch := 0.0
		var min_clearance := 100.0
		var max_clearance := -100.0
		var airborne_ticks := 0
		var max_arm_stretch := 1.0
		var collisions := 0
		var collision_names: Dictionary = {}
		var recovery_frames := 0
		var speed_at_five := 0.0
		for tick in 720:
			await physics_frame
			assert(Engine.is_in_physics_frame(), "Movement trials must run inside engine physics ticks")
			for action in ["steer_left", "steer_right", "sail_in", "sail_out"]:
				Input.action_release(action)
			# Modest closed-loop A/D correction holds the requested point of sail.
			# Maneuvers use the same action path with a smooth heading target.
			if trial[0] == "tack" and tick < 250:
				target_heading = deg_to_rad(25.0 + minf(tick / 200.0, 1.0) * 130.0)
			if trial[0] == "gybe" and tick < 250:
				target_heading = deg_to_rad(-45.0 - minf(tick / 180.0, 1.0) * 100.0)
			var correction := clampf(wrapf(player.rotation.y - target_heading, -PI, PI) * 3.0 + player.sim.yaw_rate_rps * 0.45, -1.0, 1.0)
			Input.action_press("steer_right" if correction > 0.0 else "steer_left", absf(correction))
			if trial[0] in ["tack", "gybe"] and tick > 40 and tick < 160:
				Input.action_press("sail_out")
			if trial[0] == "gust_transition" and tick == 300:
				field.set_weather({"wind_mps": 18.0, "wind_from_degrees": 250.0, "gust_delta_mps": 4.0, "gust_period_seconds": 5.0, "turbulence_mps": 0.5})
			if trial[0] == "strong_eased":
				var apparent := field.sample_at(player.position, player.simulation_time).velocity - player.velocity
				var angle := absf((-player.global_basis.z).signed_angle_to(-Vector3(apparent.x, 0.0, apparent.z).normalized(), Vector3.UP))
				var wanted := clampf(angle - deg_to_rad(7.0), WindSurfer.MIN_SHEET_RAD, WindSurfer.MAX_SHEET_RAD)
				var sheet_error := wanted - player.sail_sheet_angle
				Input.action_press("sail_out" if sheet_error > 0.0 else "sail_in", clampf(absf(sheet_error) * 8.0, 0.0, 1.0))
			if trial[0] == "wind_dies" and tick == 300:
				field.set_weather({"wind_mps": 0.0, "wind_from_degrees": 270.0, "gust_delta_mps": 0.0, "turbulence_mps": 0.0})
			field._physics_process(DT)
			var before := Time.get_ticks_usec()
			player._physics_process(DT)
			physics_usec.append(Time.get_ticks_usec() - before)
			max_pitch = maxf(max_pitch, absf(rad_to_deg(player.contact.pitch)))
			var clearance: float = player.position.y - field.waves.sample_at(player.position, field.simulation_time_seconds).height
			min_clearance = minf(min_clearance, clearance)
			max_clearance = maxf(max_clearance, clearance)
			airborne_ticks += int(player.is_airborne)
			streaks._physics_process(DT)
			for side_name in ["Left", "Right"]:
				var visual := player.presentation
				if visual._sailing_joints.size() == 12:
					var part: Node3D = visual._sailing_parts[side_name + "Forearm"]
					var base: Transform3D = visual._rider_part_base_rig_transforms[part]
					var mapping := visual._rider_rig.global_transform.affine_inverse() * part.global_transform * base.affine_inverse()
					var axis: Vector3 = (visual._sailing_joints[side_name + "Hand"] - visual._sailing_joints[side_name + "Elbow"]).normalized()
					if not player.is_wiped_out:
						max_arm_stretch = maxf(max_arm_stretch, (mapping.basis * axis).length())
			collisions += player.get_slide_collision_count()
			for collision_index in player.get_slide_collision_count():
				var hit := player.get_slide_collision(collision_index)
				collision_names[str(hit.get_collider().name)] = true
			max_speed = maxf(max_speed, Vector2(player.velocity.x, player.velocity.z).length())
			max_heel = maxf(max_heel, absf(rad_to_deg(player.heel_angle)))
			recovery_frames += int(player.is_wiped_out)
			if tick == 299:
				speed_at_five = Vector2(player.velocity.x, player.velocity.z).length()
			if rendered and (realtime or tick in [299, 719]):
				var camera_rig := player.get_node("SpringFollowCamera") as Node3D
				var camera := camera_rig.get_node("ChaseCamera") as Camera3D
				var forward := -player.global_basis.z
				var side := player.global_basis.x
				camera_rig.global_position = player.global_position + side * (-5.0 if player.sail_rotation_angle >= 0.0 else 5.0) - forward * 7.2 + Vector3.UP * 3.0
				camera_rig.look_at(player.global_position + Vector3.UP * 1.85)
				camera.fov = 45.0
				if tick in [299, 719]:
					await RenderingServer.frame_post_draw
					root.get_texture().get_image().save_png(TestTemp.path("windfall-realism/%s-%s-%d.png") % [label, trial[0], tick])
		observations.append({"max_pitch": max_pitch, "min_clearance": min_clearance, "max_clearance": max_clearance, "airborne_ticks": airborne_ticks, "sea": settings.sea_condition, "case": trial[0], "realism": int(settings.kit.sailing_realism), "wind_mps": trial[1], "speed_5s": speed_at_five, "speed_12s": Vector2(player.velocity.x, player.velocity.z).length(), "max_speed": max_speed, "max_heel_degrees": max_heel, "max_arm_stretch": max_arm_stretch, "collision_frames": collisions, "colliders": collision_names.keys(), "end_position": str(player.position), "recovery_frames": recovery_frames, "maneuvers": maneuvers.duplicate(), "planing": player.sim.sailing_output.planing_factor, "drive_n": last_telemetry.get("drive_force_n", 0.0), "height": player.position.y})
		print(JSON.stringify(observations.back()))
	for action in ["steer_left", "steer_right", "sail_in", "sail_out"]:
		Input.action_release(action)
	var file := FileAccess.open(TestTemp.path("windfall-realism/%s.json") % label, FileAccess.WRITE)
	file.store_string(JSON.stringify(observations, "\t") + "\n")
	physics_usec.sort()
	print("PERFORMANCE wall_seconds=%s physics_median_us=%s physics_p95_us=%s" % [(Time.get_ticks_msec() - started_ms) / 1000.0, physics_usec[physics_usec.size()/2], physics_usec[int(physics_usec.size()*0.95)]])
	game.queue_free()
	await process_frame
	quit()

func _freeze(node: Node) -> void:
	node.set_process(false)
	node.set_physics_process(false)
	for child in node.get_children():
		_freeze(child)
