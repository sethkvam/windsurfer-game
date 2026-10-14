extends "res://tests/test_case.gd"

const SailingDynamicsScript := preload("res://physics/sailing_dynamics.gd")

var failures: Array[String] = []
var telemetry_count := 0
var maneuver_starts: Array[String] = []
var maneuver_completions: Array[String] = []
var wipeout_count := 0
var last_telemetry: Dictionary = {}

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var settings := root.get_node_or_null("GameSettings")
	if settings == null:
		settings = preload("res://core/game_settings.gd").new()
		settings.name = "GameSettings"
		root.add_child(settings)
	var events := root.get_node_or_null("GameEvents")
	if events == null:
		events = preload("res://core/game_events.gd").new()
		events.name = "GameEvents"
		root.add_child(events)
	var field := WindField.new()
	field.name = "TestWindField"
	root.add_child(field)
	var surfer := WindSurfer.new()
	surfer.name = "WindSurferUnderTest"
	surfer.configure(field)
	surfer.position = GameConfig.START_POSITION
	root.add_child(surfer)
	events.telemetry_updated.connect(_on_telemetry)
	events.maneuver_started.connect(_on_maneuver_started)
	events.maneuver_completed.connect(_on_maneuver_completed)
	events.wipeout_started.connect(_on_wipeout_started)
	await process_frame
	await physics_frame
	await physics_frame
	# Script-mode SceneTree runs do not always schedule Node physics callbacks.
	surfer._physics_process(1.0 / GameConfig.PHYSICS_HZ)

	_expect(surfer.wind_field == field, "configure must retain the supplied WindField")
	_expect(surfer.find_child("BoardCollision", true, false) is CollisionShape3D, "player needs a board collision shape")
	_expect(surfer.uses_authored_visuals(), "Blender-authored hero should load when its GLB is present")
	_expect(surfer.find_child("AuthoredWindsurferHero", true, false) is Node3D, "authored hero root is missing")
	_expect(surfer.find_child("Board", true, false) is MeshInstance3D, "board visual is missing")
	_expect(surfer.find_child("RiderHead", true, false) is MeshInstance3D, "rider visual is missing")
	_expect(surfer.find_child("RiderRig", true, false) is Node3D, "authored rider rig is missing")
	_expect(surfer.find_child("SailCanopy", true, false) is MeshInstance3D, "sail visual is missing")
	var windsock: Variant = surfer.find_child("MastWindsock", true, false)
	_expect(windsock != null, "an apparent-wind windsock must be mounted above the masthead")
	var windsock_body := windsock.find_child("WindsockBody", true, false) as MeshInstance3D
	_expect(windsock_body is MeshInstance3D, "windsock fabric visual is missing")
	_expect(windsock_body.has_meta("presentation_effect") and windsock_body.material_override is ShaderMaterial, "windsock signal fabric must keep its dedicated high-contrast material across art styles")
	windsock.update_from_wind(Vector3(3.0, 0.0, 0.0), 0.1, 2.0)
	var light_strength := float(windsock.display_strength)
	var light_extension := windsock_body.scale.z
	windsock.update_from_wind(Vector3(18.0, 0.0, 0.0), 0.9, 2.0)
	_expect(windsock.display_strength > light_strength and windsock_body.scale.z > light_extension, "strong wind must extend the windsock more than light wind")
	_expect(windsock.display_direction.dot(Vector3.RIGHT) > 0.95, "windsock must trail in the supplied world wind direction")
	var direction_pivot := windsock.find_child("WindsockDirectionPivot", true, false) as Node3D
	_expect((-direction_pivot.global_transform.basis.z).normalized().dot(windsock.display_direction) > 0.95, "windsock geometry must preserve the world wind direction under the rotating sail rig")
	windsock.update_from_wind(Vector3.ZERO, 0.0, 2.0)
	_expect(windsock.display_direction.dot(Vector3.DOWN) > 0.95 and float(windsock.get_meta("extension", 1.0)) < light_extension, "calm air must leave the windsock hanging rather than inventing a direction")
	var sail_material := surfer.get_sail_surface_material()
	_expect(sail_material is ShaderMaterial, "wind-reactive sail material is missing")
	_expect(float(sail_material.get_shader_parameter("wind_pressure")) > 0.0, "live apparent wind drives visual sail pressure")
	_expect(surfer.find_child("BoardSpray", true, false) is GPUParticles3D, "speed-reactive board spray is missing")
	_expect(surfer.find_child("WakeTrail", true, false) is MeshInstance3D, "wake trail visual is missing")
	_expect(surfer.find_child("ChaseCamera", true, false) is Camera3D, "spring follow camera is missing")
	_expect(telemetry_count > 0, "player must publish telemetry during physics updates")
	var packets_before := telemetry_count
	for _tick in int(GameConfig.PHYSICS_HZ):
		surfer._physics_process(1.0 / GameConfig.PHYSICS_HZ)
	_expect(telemetry_count - packets_before == int(WindSurfer.TELEMETRY_HZ), "steady sailing publishes telemetry at TELEMETRY_HZ, not every physics tick")
	settings.call("set_kit", Kit.new(BoardTypes.DEFAULT_BOARD, Kit.DEFAULT_SAIL_SIZE, Kit.Realism.ACCESSIBLE))
	surfer._physics_process(1.0 / GameConfig.PHYSICS_HZ)
	var accessible: Dictionary = surfer.sim.tuning
	settings.call("set_kit", Kit.new(BoardTypes.DEFAULT_BOARD, Kit.DEFAULT_SAIL_SIZE, Kit.Realism.SIMULATION))
	surfer._physics_process(1.0 / GameConfig.PHYSICS_HZ)
	var simulation: Dictionary = surfer.sim.tuning
	_expect(float(accessible.auto_trim) > float(simulation.auto_trim), "Accessible mode must add meaningful trim assistance")
	_expect(float(accessible.stability_assist) > float(simulation.stability_assist), "Accessible mode must add meaningful stability assistance")
	settings.call("set_kit", Kit.new())
	_test_lent_board(surfer, settings)
	settings.call("set_reduced_motion", true)
	_expect(float(sail_material.get_shader_parameter("motion_scale")) < 0.3, "reduced motion limits sail deformation")
	_expect(windsock.is_reduced_motion(), "reduced motion must limit windsock flutter")
	settings.call("set_reduced_motion", false)
	_test_real_maneuvers(surfer)
	_test_failed_tack_wipeout(surfer)

	surfer.velocity = Vector3(5.0, 2.0, -8.0)
	surfer.boost_charge = 0.2
	surfer.reset_to_spawn()
	_expect(surfer.velocity.is_zero_approx(), "reset must clear velocity")
	_expect(is_equal_approx(surfer.boost_charge, 1.0), "reset must restore boost")
	_expect(surfer.maneuver == WindSurfer.Maneuver.NONE, "reset must cancel an active maneuver")
	_expect(not surfer.is_wiped_out, "reset must put the rider back on the board")

	if failures.is_empty():
		print("PASS test_wind_surfer: authored hero, physical maneuvers, failed-tack wipeout, VFX, camera, telemetry and reset")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)

func _on_telemetry(data: Dictionary) -> void:
	telemetry_count += 1
	_expect(data.get("schema_version") == 1, "telemetry must use the canonical schema")
	_expect(data.has("speed_mps"), "telemetry must include canonical board speed")
	_expect(data.has("speed_knots"), "telemetry must include board speed")
	_expect(data.has("true_wind_mps"), "telemetry must include canonical true wind")
	_expect(data.has("base_wind_mps"), "telemetry must include canonical base wind")
	_expect(data.has("apparent_wind_mps"), "telemetry must include apparent wind")
	_expect(data.has("planing_factor"), "telemetry must include planing state")
	_expect(data.has("heel_degrees"), "telemetry must include heel")
	_expect(data.has("sail_heel_moment_nm"), "telemetry must include physical sail heel moment")
	_expect(data.has("rider_righting_moment_nm"), "telemetry must include rider counterbalance")
	_expect(data.has("yaw_moment_nm"), "telemetry must include sail, fin, and steering yaw response")
	_expect(data.has("rig_overload_ratio"), "telemetry must include rig overload")
	_expect(data.has("maneuver"), "telemetry must identify the active maneuver or tack")
	_expect(data.has("tack"), "telemetry must identify port or starboard tack")
	_expect(data.has("wiped_out"), "telemetry must identify a wipeout")
	_expect(data.has("recovery_phase"), "telemetry must identify the current recovery phase")
	last_telemetry = data

func _test_real_maneuvers(surfer: WindSurfer) -> void:
	var incoming := Vector3.FORWARD
	var tack_start := incoming.rotated(Vector3.UP, deg_to_rad(50.0))
	var tack_steering := _steering_toward(tack_start, incoming)
	surfer.sim._update_maneuver_state(
		tack_steering,
		-incoming * 12.0,
		tack_start,
		tack_start.cross(Vector3.UP).normalized(),
		7.5,
		true,
		1.0 / 60.0
	)
	_expect(surfer.maneuver == WindSurfer.Maneuver.TACK, "carving up through the wind must begin a tack")
	var sheet_before_luff := absf(surfer.sail_rotation_angle)
	surfer.sim._update_maneuver_state(
		tack_steering,
		-incoming * 12.0,
		incoming,
		incoming.cross(Vector3.UP).normalized(),
		6.0,
		true,
		0.10
	)
	surfer.sim._update_sail_rotation(-incoming * 12.0, incoming.cross(Vector3.UP).normalized(), 0.25)
	_expect(absf(surfer.sail_rotation_angle) < sheet_before_luff, "the sail must luff toward center while crossing the eye of the wind")
	var tack_finish := incoming.rotated(Vector3.UP, deg_to_rad(-50.0))
	surfer.sim._update_maneuver_state(
		tack_steering,
		-incoming * 12.0,
		tack_finish,
		tack_finish.cross(Vector3.UP).normalized(),
		5.0,
		true,
		0.25
	)
	_expect(surfer.maneuver == WindSurfer.Maneuver.NONE, "crossing and exiting the no-go zone must complete the tack")
	_expect(maneuver_starts.has("tack"), "a tack must publish its start event")
	_expect(maneuver_completions.has("tack"), "a tack must publish its completion event")

	var downwind := -incoming
	var gybe_start := downwind.rotated(Vector3.UP, deg_to_rad(46.0))
	var gybe_steering := _steering_away(gybe_start, incoming)
	surfer.sim._update_maneuver_state(
		gybe_steering,
		-incoming * 12.0,
		gybe_start,
		gybe_start.cross(Vector3.UP).normalized(),
		9.0,
		true,
		1.0 / 60.0
	)
	_expect(surfer.maneuver == WindSurfer.Maneuver.GYBE, "bearing away through dead downwind must begin a gybe")
	var gybe_finish := downwind.rotated(Vector3.UP, deg_to_rad(-46.0))
	surfer.sim._update_maneuver_state(
		gybe_steering,
		-incoming * 12.0,
		gybe_finish,
		gybe_finish.cross(Vector3.UP).normalized(),
		7.5,
		true,
		0.25
	)
	_expect(surfer.maneuver == WindSurfer.Maneuver.NONE, "crossing dead downwind must complete the gybe")
	_expect(maneuver_starts.has("gybe"), "a gybe must publish its start event")
	_expect(maneuver_completions.has("gybe"), "a gybe must publish its completion event")
## A board a Skill trial lends reaches the sim, the visuals and the input the
## host simulates; returning it restores the saved kit everywhere.
func _test_lent_board(surfer: WindSurfer, settings: Node) -> void:
	settings.set_kit(Kit.new(BoardTypes.WAVE, 0, Kit.Realism.SIMULATION))
	var source := LocalInputSource.new()
	root.add_child(source)
	source.configure(surfer)
	source.set_active(true)
	var sent: Array[Dictionary] = []
	source.command_ready.connect(func(command: Dictionary) -> void: sent.append(command))
	surfer.lend_board(BoardTypes.FOIL)
	var lent := Kit.new(BoardTypes.FOIL, 0, Kit.Realism.SIMULATION)
	source.call("_emit_movement", 1.0 / 30.0)
	_expect(surfer.sim.kit.equals(lent) and surfer.presentation.kit.equals(lent), "a lent board is sailed and shown with the rest of the saved kit")
	_expect(not sent.is_empty() and Kit.from_dict(sent.back().kit).equals(lent), "network input carries the lent board to the host")
	surfer.return_board()
	source.call("_emit_movement", 1.0 / 30.0)
	_expect(surfer.sim.kit.equals(settings.kit) and surfer.presentation.kit.equals(settings.kit), "returning the board restores the saved kit")
	_expect(Kit.from_dict(sent.back().kit).equals(settings.kit), "network input carries the saved kit again")
	source.queue_free()
	settings.set_kit(Kit.new())

func _steering_toward(forward: Vector3, target: Vector3) -> float:
	return 1.0 if forward.rotated(Vector3.UP, -0.08).angle_to(target) < forward.angle_to(target) else -1.0

func _steering_away(forward: Vector3, target: Vector3) -> float:
	return 1.0 if forward.rotated(Vector3.UP, -0.08).angle_to(target) > forward.angle_to(target) else -1.0

func _on_maneuver_started(kind: String, _from_tack: String) -> void:
	maneuver_starts.append(kind)

func _on_maneuver_completed(kind: String, _to_tack: String) -> void:
	maneuver_completions.append(kind)

func _test_failed_tack_wipeout(surfer: WindSurfer) -> void:
	surfer.reset_to_spawn()
	var incoming := Vector3.FORWARD
	var forward := incoming
	var wind_flow := -incoming * 12.0
	var rider := surfer.find_child("RiderRig", true, false) as Node3D
	var rider_start := rider.transform
	var recovery_start_position := GameConfig.START_POSITION + Vector3(17.0, 0.0, -13.0)
	surfer.global_position = recovery_start_position
	surfer.maneuver = WindSurfer.Maneuver.TACK
	surfer.sim.maneuver_crossed = true
	surfer.sail_sheet_angle = deg_to_rad(12.0)
	surfer.sail_rotation_angle = deg_to_rad(31.0)
	var in_irons := _simulate_failed_tack_risk(forward, wind_flow, 1.8, deg_to_rad(12.0))
	_expect(not in_irons.wipeout_requested, "stalling head to wind luffs the sail and the rider stands up")
	# The board falls off onto the new tack with the sail still on the old side.
	var backwind_flow := -forward.rotated(Vector3.UP, deg_to_rad(-70.0)) * 14.0
	var eased_result := _simulate_failed_tack_risk(forward, backwind_flow, 1.8, deg_to_rad(62.0))
	_expect(not eased_result.wipeout_requested, "easing the sail must depower a backwinded tack")
	var failed_result := _simulate_failed_tack_risk(forward, backwind_flow, 1.8, deg_to_rad(12.0))
	_expect(failed_result.wipeout_requested and failed_result.wipeout_reason == "Fell backward", "a loaded backwinded tack must push the rider over backward")
	surfer.velocity.x = failed_result.horizontal_velocity.x
	surfer.velocity.z = failed_result.horizontal_velocity.z
	surfer.heel_angle = failed_result.heel_angle_rad
	surfer.sim.roll_rate_rps = failed_result.roll_rate_rps
	surfer.sim.yaw_rate_rps = failed_result.yaw_rate_rps
	var transfer_frame := RiderPresentation.Frame.new()
	transfer_frame.maneuver = &"tack"
	transfer_frame.maneuver_progress = 0.55
	transfer_frame.sail_rotation_angle = -0.3
	for pose_tick in 18:
		surfer.sim.stance.advance(transfer_frame, 1.0 / 60.0)
		surfer.presentation.advance(transfer_frame, 1.0 / 60.0)
	var entry_pose := rider.transform
	var entry_arm := rider.find_child("RiderLeftForearm", true, false) as Node3D
	var entry_arm_pose := entry_arm.transform
	surfer.sim.begin_wipeout(
		failed_result.apparent_wind,
		failed_result.wipeout_sail_force_n,
		true,
		failed_result.wipeout_push_world,
		failed_result.wipeout_reason
	)
	_expect(rider.transform.is_equal_approx(entry_pose) and entry_arm.transform.is_equal_approx(entry_arm_pose), "wipeout entry must preserve the in-flight rider and limb pose")
	_expect(surfer.is_wiped_out, "the physical wipeout request must start the player recovery lifecycle")
	_expect(wipeout_count == 1, "the failed tack must publish one wipeout event")
	_expect(surfer.recovery_phase == WindSurfer.RecoveryPhase.CATAPULT, "a failed tack must begin with the catapult phase")
	_expect(surfer.sim.recovery_phase_name() == "catapult", "catapult must have a player-facing phase name")
	_expect("CATAPULT" in surfer.sim.maneuver_status(), "catapult state must tell the player what is happening")

	var field := surfer.wind_field
	_advance_wipeout(surfer, field, 0.40)
	var catapult_pose := rider.transform
	_expect(_rider_pose_changed(rider, rider_start), "sail force must visibly push the rider off the board during the catapult")
	_expect(last_telemetry.get("recovery_phase", "") == "catapult", "catapult telemetry must report its recovery phase")

	_expect(
		_advance_until_recovery_phase(surfer, field, WindSurfer.RecoveryPhase.TREADING, WindSurfer.CATAPULT_DURATION_SECONDS + 0.25),
		"catapult recovery must advance to treading water"
	)
	var treading_pose := rider.transform
	_expect(surfer.sim.recovery_phase_name() == "treading", "treading water must have a player-facing phase name")
	_expect("TREADING WATER" in surfer.sim.maneuver_status(), "treading water state must tell the player what is happening")
	_expect(_rider_pose_changed(rider, catapult_pose), "treading water pose must be distinct from the catapult pose")
	_expect(last_telemetry.get("recovery_phase", "") == "treading", "treading telemetry must report its recovery phase")
	var treading_limb := _first_authored_limb(surfer)
	_expect(treading_limb != null, "the authored rider needs an arm or leg for treading-water motion")
	if treading_limb != null:
		var limb_pose := treading_limb.transform
		_advance_wipeout(surfer, field, 0.30)
		_expect(not treading_limb.transform.is_equal_approx(limb_pose), "treading water must loop a present authored arm or leg")

	_expect(
		_advance_until_recovery_phase(surfer, field, WindSurfer.RecoveryPhase.CLIMBING, WindSurfer.TREADING_DURATION_SECONDS + 0.25),
		"treading-water recovery must advance to climbing aboard"
	)
	var climbing_pose := rider.transform
	_expect(surfer.sim.recovery_phase_name() == "climbing", "climbing aboard must have a player-facing phase name")
	_expect("CLIMBING ABOARD" in surfer.sim.maneuver_status(), "climbing state must tell the player what is happening")
	_expect(_rider_pose_changed(rider, treading_pose), "climbing pose must be distinct from the treading-water pose")
	_expect(last_telemetry.get("recovery_phase", "") == "climbing", "climbing telemetry must report its recovery phase")

	var completion_position := surfer.global_position
	var recovery_completed := false
	var last_climb_pose := rider.transform
	for frame in 120:
		var sample := field.sample_at(surfer.global_position, float(frame) / 60.0)
		var apparent := sample.velocity - surfer.velocity
		var position_before_step := surfer.global_position
		last_climb_pose = rider.transform
		surfer.sim._update_wipeout(1.0 / 60.0, sample, apparent)
		if surfer.recovery_phase == WindSurfer.RecoveryPhase.NONE:
			recovery_completed = true
			completion_position = position_before_step
			break
	_expect(recovery_completed, "climbing aboard must complete without a manual reset")
	_expect(not surfer.is_wiped_out, "automatic recovery must return the rider to sailing-ready")
	_expect(surfer.recovery_phase == WindSurfer.RecoveryPhase.NONE, "completed recovery must clear the recovery phase")
	_expect(surfer.sim.recovery_phase_name() == "riding", "completed recovery must return to riding")
	_expect(surfer.global_position.distance_to(completion_position) < 0.15, "recovery completion must preserve the current world position")
	_expect(surfer.global_position.distance_to(surfer.sim.spawn_transform.origin) > 1.0, "automatic recovery must not teleport the board to spawn")
	_expect(surfer.velocity.length() < 0.25, "completed recovery must leave velocity safe and near zero")
	_expect(rider.transform.is_equal_approx(last_climb_pose), "recovery completion must retain the last climb pose instead of teleporting to the authored rest pose")
	_expect(last_telemetry.get("recovery_phase", "") == "riding", "completed recovery telemetry must return to riding")

func _simulate_failed_tack_risk(
	forward: Vector3,
	true_wind: Vector3,
	speed_mps: float,
	sheet_angle_rad: float
) -> SailingDynamics.StepOutput:
	var input := SailingDynamicsScript.StepInput.new()
	var output := SailingDynamicsScript.StepOutput.new()
	input.delta_seconds = 1.0 / GameConfig.PHYSICS_HZ
	input.board_forward = forward
	input.sail_chord = forward.rotated(Vector3.UP, sheet_angle_rad)
	input.sail_sheet_angle_rad = sheet_angle_rad
	input.sail_rotation_angle_rad = sheet_angle_rad
	input.on_water = true
	input.steering = 1.0
	input.tack_in_progress = true
	input.maneuver_crossed = true
	input.effective_true_wind = true_wind
	# The rider enters the tack upright on the sail's far side and must hold
	# their balance for three seconds stalled in the turn.
	input.rider_side = -1.0
	for _frame in 180:
		input.horizontal_velocity = forward * speed_mps
		SailingDynamicsScript.step(input, output)
		input.rider_lean_rad = output.rider_lean_rad
		input.rider_lean_rate_rps = output.rider_lean_rate_rps
		input.rider_side = output.rider_side
		if output.wipeout_requested:
			break
	return output

func _advance_wipeout(surfer: WindSurfer, field: WindField, duration: float) -> void:
	var steps := int(ceil(duration * 60.0))
	for frame in steps:
		var sample := field.sample_at(surfer.global_position, float(frame) / 60.0)
		var apparent := sample.velocity - surfer.velocity
		surfer.sim._update_wipeout(1.0 / 60.0, sample, apparent)

func _advance_until_recovery_phase(surfer: WindSurfer, field: WindField, target_phase: int, timeout_seconds: float) -> bool:
	var steps := int(ceil(timeout_seconds * 60.0))
	for frame in steps:
		var sample := field.sample_at(surfer.global_position, float(frame) / 60.0)
		var apparent := sample.velocity - surfer.velocity
		surfer.sim._update_wipeout(1.0 / 60.0, sample, apparent)
		if surfer.recovery_phase == target_phase:
			return true
	return surfer.recovery_phase == target_phase

func _first_authored_limb(surfer: WindSurfer) -> Node3D:
	for name in ["RiderLeftUpperArm", "RiderRightUpperArm", "RiderLeftForearm", "RiderRightForearm", "RiderLeftThigh", "RiderRightThigh", "RiderLeftShin", "RiderRightShin"]:
		var limb := surfer.find_child(name, true, false) as Node3D
		if limb != null:
			return limb
	return null

func _rider_pose_changed(rider: Node3D, baseline: Transform3D) -> bool:
	return rider.position.distance_to(baseline.origin) > 0.06 or rider.transform.basis.get_rotation_quaternion().angle_to(baseline.basis.get_rotation_quaternion()) > deg_to_rad(4.0)

func _on_wipeout_started(reason: String, sail_force_n: float) -> void:
	if reason == "Fell backward" and sail_force_n > 0.0:
		wipeout_count += 1

func _expect(condition: bool, message: String) -> void:
	if not condition and not failures.has(message):
		failures.append(message)
