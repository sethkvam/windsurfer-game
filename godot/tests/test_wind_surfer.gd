extends SceneTree

var failures: Array[String] = []
var telemetry_count := 0
var maneuver_starts: Array[String] = []
var maneuver_completions: Array[String] = []
var wipeout_count := 0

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
	var sail_material := surfer.get_sail_surface_material()
	_expect(sail_material is ShaderMaterial, "wind-reactive sail material is missing")
	_expect(float(sail_material.get_shader_parameter("wind_pressure")) > 0.0, "live apparent wind drives visual sail pressure")
	_expect(surfer.find_child("BoardSpray", true, false) is GPUParticles3D, "speed-reactive board spray is missing")
	_expect(surfer.find_child("WakePort", true, false) is MeshInstance3D, "paired wake visual is missing")
	_expect(surfer.find_child("ChaseCamera", true, false) is Camera3D, "spring follow camera is missing")
	_expect(telemetry_count > 0, "player must publish telemetry during physics updates")
	settings.call("set_sailing_realism", 0)
	var accessible: Dictionary = surfer._get_sailing_tuning()
	settings.call("set_sailing_realism", 2)
	var simulation: Dictionary = surfer._get_sailing_tuning()
	_expect(float(accessible.auto_trim) > float(simulation.auto_trim), "Accessible mode must add meaningful trim assistance")
	_expect(float(accessible.stability_assist) > float(simulation.stability_assist), "Accessible mode must add meaningful stability assistance")
	settings.call("set_sailing_realism", 1)
	settings.call("set_reduced_motion", true)
	_expect(float(sail_material.get_shader_parameter("motion_scale")) < 0.3, "reduced motion limits sail deformation")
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
	_expect(data.has("speed_knots"), "telemetry must include board speed")
	_expect(data.has("apparent_wind_mps"), "telemetry must include apparent wind")
	_expect(data.has("planing_factor"), "telemetry must include planing state")
	_expect(data.has("heel_degrees"), "telemetry must include heel")
	_expect(data.has("maneuver"), "telemetry must identify the active maneuver or tack")
	_expect(data.has("tack"), "telemetry must identify port or starboard tack")
	_expect(data.has("wiped_out"), "telemetry must identify a wipeout")

func _test_real_maneuvers(surfer: WindSurfer) -> void:
	var incoming := Vector3.FORWARD
	var tack_start := incoming.rotated(Vector3.UP, deg_to_rad(50.0))
	var tack_steering := _steering_toward(tack_start, incoming)
	surfer._update_maneuver_state(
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
	surfer._update_maneuver_state(
		tack_steering,
		-incoming * 12.0,
		incoming,
		incoming.cross(Vector3.UP).normalized(),
		6.0,
		true,
		0.10
	)
	surfer._update_sail_rotation(-incoming * 12.0, incoming.cross(Vector3.UP).normalized(), 0.25)
	_expect(absf(surfer.sail_rotation_angle) < sheet_before_luff, "the sail must luff toward center while crossing the eye of the wind")
	var tack_finish := incoming.rotated(Vector3.UP, deg_to_rad(-50.0))
	surfer._update_maneuver_state(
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
	surfer._update_maneuver_state(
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
	surfer._update_maneuver_state(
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
	_expect(surfer._turn_authority(9.0, true) > surfer._turn_authority(0.0, true) * 3.0, "rail steering must gain authority with water speed")

func _steering_toward(forward: Vector3, target: Vector3) -> float:
	return 1.0 if forward.rotated(Vector3.UP, -0.08).angle_to(target) < forward.angle_to(target) else -1.0

func _steering_away(forward: Vector3, target: Vector3) -> float:
	return 1.0 if forward.rotated(Vector3.UP, -0.08).angle_to(target) > forward.angle_to(target) else -1.0

func _on_maneuver_started(kind: String, _from_tack: String) -> void:
	maneuver_starts.append(kind)

func _on_maneuver_completed(kind: String, _to_tack: String) -> void:
	maneuver_completions.append(kind)

func _test_failed_tack_wipeout(surfer: WindSurfer) -> void:
	var incoming := Vector3.FORWARD
	var forward := incoming
	var right := forward.cross(Vector3.UP).normalized()
	var wind_flow := -incoming * 12.0
	var rider := surfer.find_child("RiderRig", true, false) as Node3D
	var rider_start := rider.position
	surfer.maneuver = WindSurfer.Maneuver.TACK
	surfer._maneuver_crossed = true
	surfer.sail_sheet_angle = deg_to_rad(12.0)
	surfer.sail_rotation_angle = deg_to_rad(31.0)
	surfer._last_aero = {"force": Vector3(640.0, 0.0, 180.0)}
	for _frame in 45:
		surfer._update_bad_turn_risk(
			1.0,
			wind_flow,
			wind_flow,
			forward,
			right,
			6.5,
			true,
			0.0,
			1.0 / 60.0
		)
	_expect(not surfer.is_wiped_out, "a tack with enough momentum must not wipe out")
	surfer.sail_sheet_angle = deg_to_rad(62.0)
	for _frame in 45:
		surfer._update_bad_turn_risk(
			1.0,
			wind_flow,
			wind_flow,
			forward,
			right,
			1.8,
			true,
			0.0,
			1.0 / 60.0
		)
	_expect(not surfer.is_wiped_out, "easing the sail must depower a low-speed tack")
	surfer.sail_sheet_angle = deg_to_rad(12.0)
	for _frame in 45:
		surfer._update_bad_turn_risk(
			1.0,
			wind_flow,
			wind_flow,
			forward,
			right,
			1.8,
			true,
			0.0,
			1.0 / 60.0
		)
	_expect(surfer.is_wiped_out, "a stalled, loaded tack must catapult the rider")
	_expect(wipeout_count == 1, "the failed tack must publish one wipeout event")
	_expect("WIPEOUT" in surfer._maneuver_status(), "wipeout state must tell the player how to recover")
	surfer._wipeout_elapsed = 0.58
	surfer._update_rider_pose(0.30, wind_flow)
	_expect(rider.position.distance_to(rider_start) > 0.25, "sail force must visibly push the rider off the board")

func _on_wipeout_started(reason: String, sail_force_n: float) -> void:
	if reason == "Backwinded sail" and sail_force_n > 0.0:
		wipeout_count += 1

func _expect(condition: bool, message: String) -> void:
	if not condition and not failures.has(message):
		failures.append(message)
