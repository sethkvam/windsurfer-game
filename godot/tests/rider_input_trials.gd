extends SceneTree

## Headless, input-driven rider trials. This drives the real WindSurfer and
## WindField on engine physics ticks; no profile or input-remap persistence is
## touched. It writes a compact JSON evidence record for each run.
const DT := 1.0 / 60.0
const TRIAL_TICKS := 480
const MODES := [0, 1, 2]
const WIND_SPEEDS := [5.0, 11.0, 18.0]
const ACTIONS := ["steer_left", "steer_right", "sail_in", "sail_out"]

var started_ms := 0
var rows: Array = []
var maneuver_started: Array = []
var maneuver_completed: Array = []
var wipeout_events := 0
var recovery_events := 0
var invariant_errors: Array[String] = []
var sea_condition := 0
var output_dir := "res://../docs/playtests/rider-motion"
var trial_view := ""
var selected_case := ""

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	started_ms = Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	var label := args[0] if not args.is_empty() else "baseline"
	var realtime := args.size() > 1 and args[1] == "realtime"
	for arg in args:
		if arg.begins_with("--sea="):
			sea_condition = clampi(arg.trim_prefix("--sea=").to_int(), 0, 2)
		elif arg.begins_with("--output-dir="):
			output_dir = arg.trim_prefix("--output-dir=")
		elif arg.begins_with("--view="):
			trial_view = arg.trim_prefix("--view=")
		elif arg.begins_with("--case="):
			selected_case = arg.trim_prefix("--case=")
	Engine.physics_ticks_per_second = 60 if realtime else 600
	Engine.time_scale = 1.0 if realtime else 10.0
	if not realtime and DisplayServer.get_name() == "headless":
		# Keep 1/60 simulation seconds per real engine tick while running the
		# expanded numerical matrix faster without rendering or wall-time waits.
		Engine.physics_ticks_per_second = 2400
		Engine.time_scale = 40.0
		Engine.max_physics_steps_per_frame = 64
	var output_path := output_dir.path_join("input-%s.json" % label)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_dir))

	var settings := root.get_node("GameSettings")
	settings.graphics_quality = 1
	settings.sea_condition = sea_condition
	var game := preload("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	# Explicitly keep the runtime trial out of saved profile/input state.
	game.profile_director._persistence_enabled = false
	game.profile_director.profile._autosave = false
	game.input_director._persistence_enabled = false
	# Profile initialization can replace the settings supplied before _ready.
	settings.sea_condition = sea_condition
	for child in game.get_children():
		_freeze(child)
		if child is CanvasLayer:
			child.visible = false

	var player := game.get_node("WindSurfer") as WindSurfer
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	player.set_physics_process(false)
	player.freestyle_enabled = false
	var field := player.wind_field
	var rendered := DisplayServer.get_name() != "headless"
	var caption := Label.new()
	caption.position = Vector2(24.0, 20.0)
	caption.add_theme_font_size_override("font_size", 18)
	caption.visible = rendered
	root.add_child(caption)
	var events := root.get_node("GameEvents")
	events.maneuver_started.connect(func(kind: String, side: String): maneuver_started.append({"kind": kind, "side": side}))
	events.maneuver_completed.connect(func(kind: String, side: String): maneuver_completed.append({"kind": kind, "side": side}))
	events.recovery_phase_changed.connect(func(phase: String):
		if phase == "riding": recovery_events += 1
	)
	events.wipeout_started.connect(func(_reason: String, _force: float): wipeout_events += 1)

	settings.set_camera_view(1 if trial_view == "first-person" else 0)
	if realtime or "--subset" in args:
		settings.kit.sailing_realism = 1
		for camera_mode in ([trial_view] if not trial_view.is_empty() else ["normal", "close"]):
			for scenario in ["tack_port", "tack_starboard", "gybe_port", "gybe_starboard", "interruption", "reversal"]:
				await _run_case(player, field, settings.kit.sailing_realism, 11.0, 8.0, scenario, camera_mode, label, rendered, caption)
	else:
		for mode in MODES:
			settings.kit.sailing_realism = mode
			for wind_speed in WIND_SPEEDS:
				for initial_speed in [1.0, 8.0]:
					for scenario in ["reach", "tack_port", "tack_starboard", "gybe_port", "gybe_starboard", "interruption", "reversal", "easing"]:
						await _run_case(player, field, mode, wind_speed, initial_speed, scenario, "normal", label, rendered, caption)

	for action in ACTIONS:
		Input.action_release(action)
	if rows.is_empty():
		invariant_errors.append("No trial matched the selected case")
	var file := FileAccess.open(output_path, FileAccess.WRITE)
	var report := {
		"schema": "rider-input-trials/v1",
		"label": label,
		"sea_condition": sea_condition,
		"engine_physics_ticks_per_second": Engine.physics_ticks_per_second,
		"time_scale": Engine.time_scale,
		"rendered": rendered,
		"realtime_subset": realtime,
		"cases": rows,
		"coverage": _coverage(),
		"invariant_errors": invariant_errors,
		"runtime_ms": Time.get_ticks_msec() - started_ms,
		"honest_limits": [
			"Rendered camera evidence is present only when rendered=true; hardware and independent human feedback are not covered.",
			"A forced wipeout is labeled with its reason and is not counted as a naturally triggered wipeout."
		]
	}
	file.store_string(JSON.stringify(report, "\t") + "\n")
	print(JSON.stringify(report))
	game.queue_free()
	caption.queue_free()
	await process_frame
	quit(1 if not invariant_errors.is_empty() else 0)

func _run_case(player: WindSurfer, field: WindField, mode: int, wind_speed: float, initial_speed: float, scenario: String, camera_mode: String, label: String, rendered: bool, caption: Label) -> void:
	if not selected_case.is_empty() and selected_case != "%d,%d,%d,%s" % [mode, int(wind_speed), int(initial_speed), scenario]:
		return
	for action in ACTIONS:
		Input.action_release(action)
	maneuver_started.clear()
	maneuver_completed.clear()
	wipeout_events = 0
	recovery_events = 0
	field._weather_target = {}
	field._has_sample_time = false
	field._latest_sample_time = 0.0
	field.simulation_time_seconds = 1200.0
	field.waves.set_sea_state(sea_condition, 1200.0, true)
	field.waves.set_wind_direction(Vector3.RIGHT, 1200.0, true)
	field.base_speed_mps = wind_speed
	field.prevailing_direction = Vector3.RIGHT
	field.gust_delta_mps = 0.0
	field.turbulence_limit_mps = 0.0
	var start_heading := 30.0
	if scenario in ["tack_port", "tack_starboard", "interruption"]:
		start_heading = 155.0 if scenario == "tack_starboard" else 25.0
	elif scenario in ["gybe_port", "gybe_starboard"]:
		start_heading = -145.0 if scenario == "gybe_starboard" else -45.0
	# Spawn on the trial's heading so the reset sheets to its leeward side.
	var world_spawn := player.sim.spawn_transform
	player.set_spawn_transform(Transform3D(Basis(Vector3.UP, deg_to_rad(start_heading)), world_spawn.origin))
	player.reset_to_spawn()
	player.set_spawn_transform(world_spawn)
	player.simulation_time = 1200.0
	player.rotation.y = deg_to_rad(start_heading)
	# Keep the probe away from authored shore/course collisions.
	player.global_position = Vector3(45.0, WindSurfer.WATER_RIDE_HEIGHT, 30.0)
	player.global_position.y += field.waves.sample_at(player.global_position, player.simulation_time).height
	player.velocity = -player.global_basis.z * initial_speed
	var initial_yaw := player.rotation.y
	var initial_sheet := player.sail_sheet_angle
	var max_speed := 0.0
	var max_planing := 0.0
	var max_heel := 0.0
	var max_input_response := 0.0
	var input_ticks := 0
	var forced_wipeout := false
	var natural_wipeout := false
	var recovered := false
	var reversal_applied := false
	var eased_applied := false
	var started_tick := -1
	var completed_tick := -1
	var recovery_start_tick := -1
	var recovery_end_tick := -1
	var recovery_input_ticks := 0
	var recovery_input_response := false
	var post_recovery_heading := 0.0
	var post_recovery_sheet := 0.0
	var previous_wiped_out := false
	var recovery_phases: Array[String] = []
	var regained_two_foot_support := false
	var contact_metrics := {"supported_foot_drift_m": 0.0, "boom_grip_error_m": 0.0, "limb_frame_travel_m": 0.0, "pitch_degrees": 0.0, "min_clearance_m": INF, "max_clearance_m": -INF, "wave_gain_min": INF, "wave_gain_max": -INF, "contact_frames": 0}
	var previous_contacts: Dictionary = {}
	var camera := player.get_node("SpringFollowCamera") as SpringFollowCamera
	# Allow the interrupted stance to finish its supported return around the mast.
	var trial_ticks := TRIAL_TICKS + (300 if scenario == "interruption" else 0)
	for tick in trial_ticks:
		await physics_frame
		assert(Engine.is_in_physics_frame(), "rider trials must run inside engine physics ticks")
		for action in ACTIONS:
			Input.action_release(action)
		# Queue a fresh sail command while the last recovery tick is still
		# settling; this makes the first normal physics tick an actual response
		# probe rather than a stale held action.
		if previous_wiped_out or (recovery_end_tick >= 0 and recovery_end_tick == tick - 1):
			Input.action_press("sail_out", 1.0)
		var target_heading := initial_yaw
		if scenario in ["tack_port", "tack_starboard"]:
			if scenario == "tack_starboard":
				target_heading = deg_to_rad(155.0 - minf(tick / 200.0, 1.0) * 130.0)
			else:
				target_heading = deg_to_rad(25.0 + minf(tick / 200.0, 1.0) * 130.0)
		elif scenario in ["gybe_port", "gybe_starboard"]:
			if scenario == "gybe_starboard":
				target_heading = deg_to_rad(-145.0 + minf(tick / 180.0, 1.0) * 100.0)
			else:
				target_heading = deg_to_rad(-45.0 - minf(tick / 180.0, 1.0) * 100.0)
		elif scenario == "interruption":
			target_heading = deg_to_rad(70.0) if tick < 150 else initial_yaw
		elif scenario == "reversal":
			target_heading = deg_to_rad(150.0) if tick < 260 else deg_to_rad(-70.0)
		var correction := clampf(wrapf(player.rotation.y - target_heading, -PI, PI) * 3.0 + player.sim.yaw_rate_rps * 0.45, -1.0, 1.0)
		if absf(correction) > 0.03:
			Input.action_press("steer_right" if correction > 0.0 else "steer_left", absf(correction))
			input_ticks += 1
		if scenario in ["tack_port", "tack_starboard", "gybe_port", "gybe_starboard"] and tick > 40 and tick < 220:
			Input.action_press("sail_out", 0.8)
		elif scenario == "easing":
			if tick < 240:
				Input.action_press("sail_out", 1.0)
			elif tick < 480:
				Input.action_press("sail_in", 1.0)
		if scenario == "reversal" and tick == 300:
			field.set_weather({"wind_mps": wind_speed, "wind_from_degrees": 90.0, "gust_delta_mps": 0.0, "turbulence_mps": 0.0})
			reversal_applied = true
		if scenario == "easing" and tick == 240:
			field.set_weather({"wind_mps": wind_speed, "wind_from_degrees": 270.0, "gust_delta_mps": 0.0, "turbulence_mps": 0.0})
			eased_applied = true
		# Ensure the recovery state itself is exercised even when the current
		# physics tuning does not naturally exceed its wipeout threshold.
		if scenario == "interruption" and tick == 180 and not player.is_wiped_out:
			player.sim.begin_wipeout(field.sample_at(player.global_position, player.simulation_time).velocity, 420.0, false, player.global_basis.x)
			forced_wipeout = true
		field._physics_process(DT)
		player._physics_process(DT)
		if tick >= 60:
			_measure_contacts(player, contact_metrics, previous_contacts, tick)
		if rendered:
			_update_trial_camera(camera, player, camera_mode, scenario)
			caption.text = "%s  /  %s  /  %s  /  %s" % [scenario, camera_mode, player.sim.maneuver_status(), player.sim.recovery_phase_name()]
		if not player.global_position.is_finite() or not player.velocity.is_finite() or is_nan(player.sail_sheet_angle):
			invariant_errors.append("non-finite state mode=%d wind=%s speed=%s scenario=%s tick=%d" % [mode, wind_speed, initial_speed, scenario, tick])
		if player.is_wiped_out and not previous_wiped_out:
			recovery_start_tick = tick
		if previous_wiped_out and not player.is_wiped_out and recovery_end_tick < 0:
			recovery_end_tick = tick
			post_recovery_heading = player.rotation.y
			post_recovery_sheet = player.sail_sheet_angle
			recovery_phases.append("riding")
		if recovery_end_tick >= 0 and tick <= recovery_end_tick + 5:
			recovery_input_ticks += 1
			recovery_input_response = recovery_input_response or absf(player.rotation.y - post_recovery_heading) + absf(player.sail_sheet_angle - post_recovery_sheet) > 0.001
		if recovery_end_tick >= 0 and player.presentation.supported_feet() == 2:
			regained_two_foot_support = true
		previous_wiped_out = player.is_wiped_out
		if player.is_wiped_out and recovery_start_tick >= 0:
			var phase := player.sim.recovery_phase_name()
			if recovery_phases.is_empty() or recovery_phases.back() != phase:
				recovery_phases.append(phase)
		if player.maneuver != WindSurfer.Maneuver.NONE and started_tick < 0:
			started_tick = tick
		if started_tick >= 0 and player.maneuver == WindSurfer.Maneuver.NONE and completed_tick < 0 and tick > started_tick:
			completed_tick = tick
		if player.is_wiped_out and not forced_wipeout:
			natural_wipeout = true
		if not player.is_wiped_out and (forced_wipeout or natural_wipeout) and tick > 180:
			recovered = true
		max_speed = maxf(max_speed, Vector2(player.velocity.x, player.velocity.z).length())
		max_planing = maxf(max_planing, player.sim.sailing_output.planing_factor)
		max_heel = maxf(max_heel, absf(rad_to_deg(player.heel_angle)))
		if tick == 90:
			max_input_response = absf(player.rotation.y - initial_yaw) + absf(player.sail_sheet_angle - initial_sheet)
		max_input_response = maxf(max_input_response, absf(player.rotation.y - initial_yaw) + absf(player.sail_sheet_angle - initial_sheet))
		if rendered and (tick in [180, 420] or (scenario == "interruption" and tick == trial_ticks - 1)):
			await RenderingServer.frame_post_draw
			var screenshot_path := ProjectSettings.globalize_path(output_dir.path_join("input-%s-mode%d-wind%s-speed%s-%s-%s-%d.png" % [label, mode, wind_speed, initial_speed, scenario, camera_mode, tick]))
			root.get_texture().get_image().save_png(screenshot_path)
	if scenario == "interruption" and forced_wipeout:
		var stance_ready := regained_two_foot_support and player.rig_contact.stage == 0 and player.rig_contact.body.origin.y > -0.3
		for side in ["Left", "Right"]:
			stance_ready = stance_ready and player.presentation.stance.hand_gripping.get(side, false)
		if not stance_ready:
			invariant_errors.append("recovery failed to return a supported stance and both boom grips mode=%d wind=%s speed=%s" % [mode, wind_speed, initial_speed])
	var recovery_seconds := -1.0
	if forced_wipeout and recovery_start_tick >= 0 and recovery_end_tick >= 0:
		recovery_seconds = float(recovery_end_tick - recovery_start_tick) * DT
		if absf(recovery_seconds - 4.15) > 0.12:
			invariant_errors.append("recovery timing %.3fs outside 4.15s target mode=%d wind=%s speed=%s scenario=%s" % [recovery_seconds, mode, wind_speed, initial_speed, scenario])
		if not recovery_input_response:
			invariant_errors.append("no immediate post-recovery input response mode=%d wind=%s speed=%s scenario=%s" % [mode, wind_speed, initial_speed, scenario])
	var observed_maneuvers := maneuver_completed.duplicate()
	var expected_gain: float = WaveSurface.SEA_GAINS[sea_condition]
	if not is_equal_approx(contact_metrics.wave_gain_min, expected_gain) or not is_equal_approx(contact_metrics.wave_gain_max, expected_gain):
		invariant_errors.append("trial sea gain differs from requested sea condition")
	for metric in ["supported_foot_drift_m", "boom_grip_error_m"]:
		if contact_metrics[metric] > 0.003:
			invariant_errors.append("%s %.6fm mode=%d wind=%s speed=%s scenario=%s" % [metric, contact_metrics[metric], mode, wind_speed, initial_speed, scenario])
	if contact_metrics.limb_frame_travel_m > 0.20:
		invariant_errors.append("limb frame travel %.6fm at %s mode=%d wind=%s speed=%s scenario=%s" % [contact_metrics.limb_frame_travel_m, contact_metrics.get("limb_peak", ""), mode, wind_speed, initial_speed, scenario])
	rows.append({
		"sea_condition": sea_condition,
		"contact": contact_metrics,
		"mode": mode,
		"wind_mps": wind_speed,
		"initial_speed_mps": initial_speed,
		"scenario": scenario,
		"maneuver_started": maneuver_started.duplicate(),
		"maneuver_completed": observed_maneuvers,
		"maneuver_started_tick": started_tick,
		"maneuver_completed_tick": completed_tick,
		"maneuver_completed_authoritative": not observed_maneuvers.is_empty(),
		"wipeout": {"natural": natural_wipeout, "forced": forced_wipeout, "forced_reason": "interruption during actual steering trial" if forced_wipeout else "", "recovered": recovered, "recovery_events": recovery_events, "phases": recovery_phases, "duration_seconds": recovery_seconds, "regained_two_foot_support": regained_two_foot_support},
		"control_response": {"input_ticks": input_ticks, "response_observed": max_input_response > 0.001, "max_heading_or_sheet_delta": max_input_response, "post_recovery_input_ticks": recovery_input_ticks, "post_recovery_response_observed": recovery_input_response},
		"physical": {"max_speed_mps": max_speed, "max_planing_factor": max_planing, "max_heel_degrees": max_heel, "reversal_applied": reversal_applied, "easing_applied": eased_applied}
	})

func _update_trial_camera(camera: SpringFollowCamera, player: WindSurfer, camera_mode: String, scenario: String) -> void:
	if camera_mode in ["normal", "first-person"]:
		camera._process(DT)
		return
	var side_sign := 1.0 if scenario.contains("starboard") else -1.0
	camera.global_position = player.global_position + player.global_basis.x * (3.3 * side_sign) + Vector3.UP * 2.7 + player.global_basis.z * 4.6
	camera.look_at(player.global_position + Vector3.UP * 1.35, Vector3.UP)

# Observe visible mesh endpoints and imported anchors, not just solver targets.
func _mesh_point(visual: RiderPresentation, part_key: String, joint_key: String) -> Vector3:
	var part: Node3D = visual._sailing_parts[part_key]
	var rest: Transform3D = visual._rider_part_base_rig_transforms[part]
	return part.to_global(rest.affine_inverse() * visual._sailing_joints[joint_key])

func _measure_contacts(player: WindSurfer, metrics: Dictionary, previous: Dictionary, tick: int) -> void:
	var visual := player.presentation
	var gain := player.wind_field.waves.gain_at(player.simulation_time).x
	metrics.wave_gain_min = minf(metrics.wave_gain_min, gain)
	metrics.wave_gain_max = maxf(metrics.wave_gain_max, gain)
	metrics.pitch_degrees = maxf(metrics.pitch_degrees, absf(rad_to_deg(player.contact.pitch)))
	var clearance: float = player.position.y - player.wind_field.waves.sample_at(player.position, player.simulation_time).height
	metrics.min_clearance_m = minf(metrics.min_clearance_m, clearance)
	metrics.max_clearance_m = maxf(metrics.max_clearance_m, clearance)
	if not visual.uses_authored_visuals():
		return
	metrics.contact_frames += 1
	for side in ["Left", "Right"]:
		var foot := visual.to_local(_mesh_point(visual, side + "Foot", side + "Foot"))
		var hand := _mesh_point(visual, side + "Hand", side + "Hand")
		var supported: bool = visual.stance.foot_support.get(side, false)
		if supported and previous.get(side + "Supported", false):
			metrics.supported_foot_drift_m = maxf(metrics.supported_foot_drift_m, foot.distance_to(previous[side + "Foot"]))
		if visual.stance.hand_gripping.get(side, false) and not player.is_wiped_out:
			var rail: float = visual.stance.hand_rails[side]
			var grip := ("Front" if side == "Left" else "Back") if rail > 0 else ("Back" if side == "Left" else "Front")
			var anchor := visual.find_child("Boom" + ("Port" if rail > 0 else "Starboard") + grip + "Target", true, false) as Node3D
			metrics.boom_grip_error_m = maxf(metrics.boom_grip_error_m, hand.distance_to(anchor.global_position))
		for part in ["Foot", "Hand", "Shin", "Forearm"]:
			var joint: String = {"Foot": "Foot", "Hand": "Hand", "Shin": "Knee", "Forearm": "Elbow"}[part]
			var point := visual.to_local(_mesh_point(visual, side + part, side + joint))
			var key: String = side + part + "Point"
			if previous.has(key):
				var travel: float = point.distance_to(previous[key])
				if travel > metrics.limb_frame_travel_m:
					metrics.limb_frame_travel_m = travel
					metrics.limb_peak = "%s tick %d %s" % [key, tick, player.sim.recovery_phase_name()]
					metrics.limb_peak_from = str(previous[key])
					metrics.limb_peak_to = str(point)
			previous[key] = point
		previous[side + "Foot"] = foot
		previous[side + "Supported"] = supported

func _coverage() -> Dictionary:
	var started := 0
	var completed := 0
	var recovered := 0
	var responsive := 0
	var post_recovery_responsive := 0
	var completed_by_direction := {"port": [], "starboard": []}
	for row in rows:
		started += int(not (row.maneuver_started as Array).is_empty())
		completed += int(row.maneuver_completed_authoritative)
		recovered += int(row.wipeout.recovered)
		responsive += int(row.control_response.response_observed)
		post_recovery_responsive += int(row.control_response.post_recovery_response_observed)
		for event in row.maneuver_completed:
			var direction := "starboard" if String(event.side).contains("starboard") else "port"
			completed_by_direction[direction].append({"scenario": row.scenario, "kind": event.kind, "mode": row.mode, "wind_mps": row.wind_mps, "initial_speed_mps": row.initial_speed_mps})
	return {"cases": rows.size(), "maneuver_started_cases": started, "maneuver_completed_cases": completed, "completed_by_direction": completed_by_direction, "recovery_cases": recovered, "input_response_cases": responsive, "post_recovery_response_cases": post_recovery_responsive}

func _freeze(node: Node) -> void:
	node.set_process(false)
	node.set_physics_process(false)
	for child in node.get_children():
		_freeze(child)
