extends "res://tests/test_case.gd"

const Dynamics := preload("res://physics/sailing_dynamics.gd")
const Presentation := preload("res://player/rider_presentation.gd")
const DT := 1.0 / 60.0
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_test_signed_sail_and_energy()
	_test_planing_and_heel()
	_test_old_session_weather_transition()
	await _test_live_clock_and_rig()
	if failures.is_empty():
		print("PASS sailing_realism_test: signed loads, passive drag, forward planing, shared clock, gust continuity and rig contacts")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)

func _step(input: Dynamics.StepInput) -> Dynamics.StepOutput:
	var output := Dynamics.StepOutput.new()
	Dynamics.step(input, output)
	return output

func _test_signed_sail_and_energy() -> void:
	var input := Dynamics.StepInput.new()
	input.effective_true_wind = Vector3.RIGHT * 12.0
	input.sail_chord = Vector3.LEFT.rotated(Vector3.UP, deg_to_rad(-15.0))
	var working := _step(input)
	input.sail_chord = Vector3.LEFT.rotated(Vector3.UP, deg_to_rad(15.0))
	var backed := _step(input)
	_expect(working.sail_force.z < -30.0 and backed.sail_force.z > 30.0, "crossing through feathered incidence must reverse lift instead of selecting favorable drive")
	input.sail_chord = Vector3.LEFT
	var feathered := _step(input)
	_expect(feathered.sail_force_n < working.sail_force_n * 0.15, "feathering must unload the sail")
	for heading in range(0, 360, 30):
		for trim in range(-75, 76, 15):
			input.horizontal_velocity = Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(heading)) * 8.0
			input.effective_true_wind = Vector3.ZERO
			input.sail_chord = Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(trim))
			var output := _step(input)
			_expect(output.horizontal_velocity.length() <= 8.0 + 0.0001, "windless coasting must lose energy for every heading and trim")

func _test_planing_and_heel() -> void:
	var input := Dynamics.StepInput.new()
	input.horizontal_velocity = Vector3.RIGHT * 10.0
	_expect(_step(input).planing_factor == 0.0, "sideways drift cannot plane")
	input.horizontal_velocity = Vector3.BACK * 10.0
	_expect(_step(input).planing_factor == 0.0, "stern-first motion cannot plane")
	input.horizontal_velocity = Vector3.FORWARD * 10.0
	_expect(_step(input).planing_factor > 0.99, "forward speed must lift the planing surface")
	input.horizontal_velocity = Vector3.ZERO
	input.effective_true_wind = Vector3.RIGHT * 12.0
	input.sail_chord = Vector3.LEFT.rotated(Vector3.UP, deg_to_rad(-15.0))
	var output := _step(input)
	_expect(output.lateral_sail_force_n > 0.0 and output.heel_angle_rad < 0.0, "leeward force must lower the leeward rail")
	_expect(output.rider_lean_ratio < 0.0 and output.rider_righting_moment_nm > 0.0, "rider must shift windward and oppose the roll moment")

func _test_old_session_weather_transition() -> void:
	var field := WindField.new()
	field.base_speed_mps = 10.0
	field.gust_delta_mps = 6.0
	field.gust_period_seconds = 12.0
	field.turbulence_limit_mps = 0.0
	field.prevailing_direction = Vector3.RIGHT
	var point := Vector3(3.0, 1.0, 7.0)
	var before := field.sample_at(point, 3600.0)
	field.set_weather({"wind_mps": 10.0, "wind_from_degrees": 270.0, "gust_delta_mps": 6.0, "gust_period_seconds": 3.0, "turbulence_mps": 0.0, "direction_variation_degrees": 4.573921})
	_expect(before.velocity.is_equal_approx(field.sample_at(point, 3600.0).velocity), "period updates must preserve immediate wind in an hour-old session")
	var previous := before.velocity
	for tick in 600:
		var sample := field.sample_at(point, 3600.0 + (tick + 1) * DT)
		_expect(sample.velocity.distance_to(previous) < 0.35, "gust frequency must transition without session-age-induced impulses")
		previous = sample.velocity
	var snapshot := field.sample_at(point, 3610.0)
	field.set_weather({"wind_mps": 4.0, "wind_from_degrees": 80.0, "gust_delta_mps": 1.0, "gust_period_seconds": 9.0})
	_expect(snapshot.velocity.is_equal_approx(field.sample_at(point, 3610.0).velocity), "a second update must retain accumulated gust phase")
	field.free()

func _test_live_clock_and_rig() -> void:
	# This fixture isolates rig/contact transfer from the sea-state playtests.
	root.get_node("GameSettings").set_sea_condition(0)
	var field := WindField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field._physics_process(45.0) # Time spent selecting an activity.
	var surfer := WindSurfer.new()
	surfer.configure(field)
	surfer.position.y = WindSurfer.WATER_RIDE_HEIGHT
	root.add_child(surfer)
	surfer.set_physics_process(false)
	await process_frame
	surfer._physics_process(DT)
	_expect(is_equal_approx(surfer.simulation_time, field.simulation_time_seconds), "a newly active rider must sample the current world clock")
	var streaks := WindVisualizer.new()
	streaks.configure(field)
	root.add_child(streaks)
	streaks.set_physics_process(false)
	streaks._physics_process(DT)
	_expect(is_equal_approx(streaks._simulation_time, surfer.simulation_time), "streaks and player must use one gust phase after menus")
	var visual := surfer.presentation
	_expect(visual._sailing_joints.size() == 12, "Blender joint anchors must survive GLB import")
	var frame := Presentation.Frame.new()
	frame.true_wind = Vector3.RIGHT * 8.0
	frame.apparent_wind = Vector3.LEFT * 6.0
	frame.sail_force_world = Vector3.LEFT * 450.0
	frame.sail_force_n = 450.0
	frame.rider_lean_ratio = -0.7
	for sheet in [-1.32, -0.66, 0.0, 0.66, 1.32]:
		frame.sail_rotation_angle = sheet
		frame.steering = signf(sheet) * 0.8
		# Give released contacts time to step and regrip before inspecting a steady stance.
		for tick in 480:
			visual.advance(frame, DT)
		_expect(visual.stance.transfer_hand.is_empty(), "steady wide-angle rig must finish transferring sheet=%s hand=%s stage=%s" % [sheet, visual.stance.transfer_hand, visual.stance.transfer_stage])
		for side in ["Left", "Right"]:
			# Inspect actual mesh endpoints after posing, not just target metadata.
			_expect(visual.stance.hand_gripping.get(side, false), "settled wide-angle stance must regrip both hands (sheet=%s side=%s)" % [sheet, side])
			var shin: Node3D = visual._sailing_parts[side + "Shin"]
			var foot: Vector3 = visual._sailing_joints[side + "Foot"]
			var shin_base: Transform3D = visual._rider_part_base_rig_transforms[shin]
			var posed_foot := shin.to_global(shin_base.affine_inverse() * foot)
			_expect(bool(visual.stance.foot_support[side]) and posed_foot.distance_to(visual.to_global(visual.stance.foot_targets[side])) < 0.002, "settled shin must reach its supported deck contact")
			var hand: Node3D = visual._sailing_parts[side + "Hand"]
			var hand_base: Transform3D = visual._rider_part_base_rig_transforms[hand]
			var hand_joint: Vector3 = visual._sailing_joints[side + "Hand"]
			var posed_hand := hand.to_global(hand_base.affine_inverse() * hand_joint)
			if visual.stance.hand_gripping.get(side, false):
				_expect(posed_hand.distance_to(visual._rail_target(side, visual.stance.hand_rails[side])) < 0.002, "gripping hand mesh must follow its actual boom anchor (sheet=%s side=%s error=%s target_error=%s transfer=%s)" % [sheet, side, posed_hand.distance_to(visual._rail_target(side, visual.stance.hand_rails[side])), posed_hand.distance_to(visual._grip_target(side, frame)), visual.stance.transfer_hand])
	var sock := visual.find_child("MastWindsock", true, false) as MastWindsock
	_expect(sock.display_direction.dot(Vector3.LEFT) > 0.80, "moving masthead sock must trail apparent wind even when it opposes true wind")
	var material := visual.get_sail_surface_material()
	var loaded_pressure := float(material.get_shader_parameter("wind_pressure"))
	frame.sail_force_n = 0.0
	visual.advance(frame, 2.0)
	_expect(float(material.get_shader_parameter("wind_pressure")) < loaded_pressure * 0.05, "eased sail must lose camber despite unchanged apparent wind speed")
	_expect(float(material.get_shader_parameter("airflow_strength")) > 0.0, "eased sail may still luff in moving air")
	frame.apparent_wind = Vector3.ZERO
	visual.advance(frame, 2.0)
	_expect(sock.display_direction.dot(Vector3.DOWN) > 0.98, "calm apparent air must leave the sock hanging")
	_expect(float(material.get_shader_parameter("airflow_strength")) == 0.0, "calm air must stop sail flutter")
	surfer.queue_free()
	field.queue_free()
	streaks.queue_free()
	await process_frame

func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append("FAIL sailing_realism_test: " + message)
