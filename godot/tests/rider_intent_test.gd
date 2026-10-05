extends "res://tests/test_case.gd"

## RiderIntent is the only control seam into WindSurfer: local bindings sample
## into it, and an owner-filled intent reproduces the same ride without Input.

const RiderIntentScript := preload("res://player/rider_intent.gd")
const DT := 1.0 / 60.0
const TICKS := 360
const JUMP_TICK := 200
const ACTIONS := ["steer_left", "steer_right", "sail_in", "sail_out", "boost", "jump", "trick_grab_left", "trick_grab_right", "trick_signature", "reset_board"]

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_test_local_sampling()
	_test_edges()
	var via_input := await _ride(true)
	var via_intent := await _ride(false)
	_expect(via_input.turned_degrees > 5.0, "scripted steering must turn the board (turned %.2f deg)" % via_input.turned_degrees)
	_expect(via_input.jumped, "scripted jump must lift the board off the water")
	_expect(via_intent.jumped, "owner-filled jump must lift the board off the water")
	_expect(via_input.position.distance_to(via_intent.position) < 1e-4, "intent ride must match input ride position: %s vs %s" % [via_input.position, via_intent.position])
	_expect(via_input.velocity.distance_to(via_intent.velocity) < 1e-4, "intent ride must match input ride velocity")
	_expect(absf(angle_difference(via_input.yaw, via_intent.yaw)) < 1e-5, "intent ride must match input ride heading")
	_expect(is_equal_approx(via_input.sheet, via_intent.sheet), "intent ride must match input ride sail trim")
	_expect(is_equal_approx(via_input.boost, via_intent.boost), "intent ride must match input ride boost charge")

	for action in ACTIONS:
		Input.action_release(action)
	if failures.is_empty():
		print("PASS rider_intent_test: local sampling, one-shot edges, and owner-filled intent reproduce the input-driven ride while ignoring Input")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)

func _test_local_sampling() -> void:
	var intent := RiderIntentScript.new()
	Input.action_press("steer_right")
	Input.action_press("sail_out")
	Input.action_press("boost")
	Input.action_press("trick_grab_left")
	intent.sample_local_input()
	_expect(intent.steer > 0.99, "steer_right must sample as a positive board pivot")
	_expect(intent.sail > 0.99, "sail_out must sample as pushing the sail away (+1)")
	_expect(intent.boost and intent.grab_left and not intent.grab_right, "held buttons must sample as held")
	for action in ACTIONS:
		Input.action_release(action)
	Input.action_press("steer_left")
	Input.action_press("sail_in")
	intent.sample_local_input()
	_expect(intent.steer < -0.99, "steer_left must sample as a negative board pivot")
	_expect(intent.sail < -0.99, "sail_in must sample as pulling the sail in (-1)")
	for action in ACTIONS:
		Input.action_release(action)
	intent.sample_local_input()
	_expect(is_zero_approx(intent.steer) and is_zero_approx(intent.sail) and not intent.boost, "released controls must sample as neutral")

func _test_edges() -> void:
	var intent := RiderIntentScript.new()
	intent.steer = 0.4
	intent.sail = -0.2
	intent.boost = true
	intent.jump = true
	intent.signature = true
	intent.reset = true
	var copy := RiderIntentScript.new()
	copy.copy_from(intent)
	_expect(is_equal_approx(copy.steer, 0.4) and is_equal_approx(copy.sail, -0.2) and copy.boost and copy.jump and copy.signature and copy.reset, "copy_from must carry every control")
	intent.clear_edges()
	_expect(not intent.jump and not intent.signature and not intent.reset, "clear_edges must drop one-shot presses")
	_expect(is_equal_approx(intent.steer, 0.4) and intent.boost, "clear_edges must keep held axes and buttons")
	intent.clear()
	_expect(is_zero_approx(intent.steer) and is_zero_approx(intent.sail) and not intent.boost, "clear must neutralize every control")

## Rides one fresh rider through a fixed control script, either by pressing the
## bound actions (local input) or by filling the intent directly. The intent
## ride also holds contradictory Input to prove the rider ignores it.
func _ride(use_local_input: bool) -> Dictionary:
	var field := WindField.new()
	field.name = "IntentTestWindField"
	root.add_child(field)
	field.set_physics_process(false)
	field._weather_target = {}
	field.simulation_time_seconds = 1200.0
	field.base_speed_mps = 10.0
	field.prevailing_direction = Vector3.RIGHT
	field.gust_delta_mps = 0.0
	field.turbulence_limit_mps = 0.0
	field.waves.set_wind_direction(Vector3.RIGHT, 1200.0, true)
	var surfer := WindSurfer.new()
	surfer.name = "IntentTestRider"
	surfer.configure(field)
	root.add_child(surfer)
	surfer.set_physics_process(false)
	surfer.reads_local_input = use_local_input
	surfer.rotation.y = deg_to_rad(30.0)
	surfer.global_position = Vector3(45.0, WindSurfer.WATER_RIDE_HEIGHT, 30.0)
	surfer.global_position.y += field.waves.sample_at(surfer.global_position, 1200.0).height
	surfer.velocity = -surfer.global_basis.z * 7.0
	var start_yaw := surfer.rotation.y
	var jumped := false
	for action in ACTIONS:
		Input.action_release(action)
	if not use_local_input:
		Input.action_press("steer_left")
		Input.action_press("sail_in")
		Input.action_press("reset_board")
	for tick in TICKS:
		await physics_frame
		var steer := 1.0 if tick >= 40 and tick < 120 else 0.0
		var sail_out := tick >= 20 and tick < 60
		var boost := tick >= 140 and tick < 170
		var jump := tick == JUMP_TICK
		if use_local_input:
			# A scripted action_press inside a physics tick is reported as
			# just-pressed on the following tick, so press one tick early.
			jump = tick == JUMP_TICK - 1
			for action in ["steer_right", "sail_out", "boost", "jump"]:
				Input.action_release(action)
			if steer > 0.0:
				Input.action_press("steer_right", steer)
			if sail_out:
				Input.action_press("sail_out")
			if boost:
				Input.action_press("boost")
			if jump:
				Input.action_press("jump")
		else:
			surfer.intent.steer = steer
			surfer.intent.sail = 1.0 if sail_out else 0.0
			surfer.intent.boost = boost
			surfer.intent.jump = jump
		field._physics_process(DT)
		surfer._physics_process(DT)
		if not use_local_input:
			_expect(not surfer.intent.jump, "a consumed jump must not repeat on the next tick")
		if tick >= JUMP_TICK and tick < JUMP_TICK + 10 and surfer.velocity.y > 1.0:
			jumped = true
	var result := {
		"position": surfer.global_position,
		"velocity": surfer.velocity,
		"yaw": surfer.rotation.y,
		"turned_degrees": absf(rad_to_deg(angle_difference(start_yaw, surfer.rotation.y))),
		"sheet": surfer.sail_sheet_angle,
		"boost": surfer.boost_charge,
		"jumped": jumped,
	}
	for action in ACTIONS:
		Input.action_release(action)
	surfer.queue_free()
	field.queue_free()
	await process_frame
	return result

func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
