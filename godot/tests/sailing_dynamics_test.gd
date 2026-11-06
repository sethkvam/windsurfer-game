extends "res://tests/test_case.gd"

const SailingDynamicsScript := preload("res://physics/sailing_dynamics.gd")
const FIXED_DELTA := 1.0 / 60.0

var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_force_chain_and_complete_state_transition()
	_test_physical_choices_require_wind_for_drive()
	_test_rider_board_and_moment_driven_steering()
	_test_air_attitude_damping()
	_test_boost_gating_and_charge()
	_test_wipeout_ordering_suppresses_boost_and_preserves_caps()
	_test_speed_cap()
	_test_pumping_swing_meets_the_wind()
	_test_input_immutability_and_determinism()
	if failures.is_empty():
		print("PASS sailing_dynamics_test: deterministic complete horizontal and attitude step")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _test_force_chain_and_complete_state_transition() -> void:
	var sample := _sample(Vector3(14.0, 0.0, 0.0))
	var input := _step_input()
	input.heel_angle_rad = deg_to_rad(6.0)
	input.roll_rate_rps = 0.12
	input.yaw_rate_rps = 0.08
	input.effective_true_wind = SailingDynamicsScript.resolve_true_wind(sample)
	var output := _step(input)

	_expect(output.effective_true_wind.is_equal_approx(sample.velocity), "default gust response must preserve true wind")
	_expect(output.apparent_wind.is_equal_approx(sample.velocity - input.horizontal_velocity), "apparent wind must subtract board velocity")
	_expect(output.sail_force_n > 0.0, "loaded sail must produce force")
	_expect(is_equal_approx(output.sail_force_n, output.sail_force.length()), "sail load diagnostics must describe the applied force")
	_expect(not output.horizontal_velocity.is_equal_approx(input.horizontal_velocity), "the module must return next horizontal velocity")
	_expect(not is_equal_approx(output.heel_angle_rad, input.heel_angle_rad), "the module must return next heel")
	_expect(not is_equal_approx(output.roll_rate_rps, input.roll_rate_rps), "the module must return next roll rate")
	_expect(not is_equal_approx(output.yaw_rate_rps, input.yaw_rate_rps), "the module must return next yaw rate")
	_expect(is_equal_approx(output.yaw_delta_rad, output.yaw_rate_rps * FIXED_DELTA), "yaw delta must carry the integrated yaw transition")


func _test_physical_choices_require_wind_for_drive() -> void:
	var calm := SailingDynamicsScript.StepInput.new()
	calm.delta_seconds = FIXED_DELTA
	calm.board_forward = Vector3.FORWARD
	calm.sail_chord = Vector3.LEFT.rotated(Vector3.UP, deg_to_rad(19.0))
	calm.steering = 1.0
	calm.effective_true_wind = Vector3.ZERO
	var calm_output := _step(calm)
	_expect(calm_output.sail_force_n <= 0.0001 and calm_output.horizontal_velocity.length() <= 0.0001, "board pivot and sail position must not create translational drive without wind")

	var powered := SailingDynamicsScript.StepInput.new()
	powered.delta_seconds = FIXED_DELTA
	powered.board_forward = calm.board_forward
	powered.sail_chord = calm.sail_chord
	powered.steering = calm.steering
	powered.effective_true_wind = Vector3.RIGHT * 12.0
	var powered_output := _step(powered)
	_expect(powered_output.sail_force_n > 0.0 and powered_output.horizontal_velocity.length() > 0.0, "the same physical choices must produce drive only after live wind loads the sail")
	_expect(not is_zero_approx(powered_output.yaw_moment_nm), "board pivot, sail load, and water response must resolve into a physical turn moment")


func _test_rider_board_and_moment_driven_steering() -> void:
	var loaded := _step_input()
	loaded.heel_angle_rad = deg_to_rad(12.0)
	loaded.roll_rate_rps = 0.2
	loaded.stability_assist = 0.5
	loaded.effective_true_wind = Vector3(14.0, 0.0, 0.0)
	var loaded_output := _step(loaded)
	_expect(signf(loaded_output.rider_righting_moment_nm) == -signf(loaded_output.sail_heel_moment_nm), "automatic rider stance must oppose sail heel")
	_expect(loaded_output.board_restoring_moment_nm < 0.0, "board buoyancy and damping must oppose positive heel")

	var neutral := _step_input()
	neutral.yaw_rate_rps = 0.7
	neutral.effective_true_wind = Vector3.ZERO
	var neutral_output := _step(neutral)
	_expect(neutral_output.yaw_rate_rps < neutral.yaw_rate_rps, "fin damping must reduce the next positive yaw rate")

	var right := _step_input()
	right.steering = 1.0
	right.effective_true_wind = Vector3.ZERO
	var right_output := _step(right)
	var left := _step_input()
	left.steering = -1.0
	left.effective_true_wind = Vector3.ZERO
	var left_output := _step(left)
	_expect(right_output.yaw_rate_rps < 0.0 and left_output.yaw_rate_rps > 0.0, "steering must change heading only through integrated yaw rate")
	_expect(right_output.yaw_delta_rad < 0.0 and left_output.yaw_delta_rad > 0.0, "moment-driven steering must return opposite yaw transitions")


func _test_air_attitude_damping() -> void:
	var input := _step_input()
	input.on_water = false
	input.roll_rate_rps = 1.0
	input.yaw_rate_rps = -0.8
	input.heel_angle_rad = deg_to_rad(12.0)
	input.air_balance = -0.5
	var output := _step(input)
	var target_heel := -0.5 * deg_to_rad(9.0)
	_expect(absf(output.roll_rate_rps) < absf(input.roll_rate_rps), "air step must damp roll rate")
	_expect(absf(output.yaw_rate_rps) < absf(input.yaw_rate_rps), "air step must damp yaw rate")
	_expect(absf(output.heel_angle_rad - target_heel) < absf(input.heel_angle_rad - target_heel), "air balance must settle heel toward its target")
	_expect(is_zero_approx(output.yaw_delta_rad), "air attitude must not rotate the physical board heading")
	_expect(is_zero_approx(output.planing_factor), "air step must not create hydrodynamic planing")


func _test_boost_gating_and_charge() -> void:
	var reach := _boost_input(Vector3.FORWARD, false, 0.8)
	var reach_output := _step(reach)
	_expect(reach_output.boost_active, "charged boost must activate on a valid reach")
	_expect(reach_output.boost_charge < reach.boost_charge, "active boost must consume charge")

	var tack := _boost_input(Vector3.FORWARD, true, 0.8)
	var tack_output := _step(tack)
	_expect(not tack_output.boost_active, "boost must not replace tack momentum")
	_expect(tack_output.boost_charge > tack.boost_charge, "blocked boost must regenerate charge")

	var no_go := _boost_input(Vector3.LEFT, false, 0.8)
	var no_go_output := _step(no_go)
	_expect(no_go_output.no_go_efficiency <= 0.28, "direct-upwind setup must remain inside boost's no-go gate")
	_expect(not no_go_output.boost_active, "boost must not motor through the no-go zone")

	var empty := _boost_input(Vector3.FORWARD, false, 0.0)
	var empty_output := _step(empty)
	_expect(not empty_output.boost_active, "empty charge must block boost")
	_expect(empty_output.boost_charge > 0.0, "empty inactive boost must begin regenerating")

	# Held from full to empty and beyond, boost stays off until the charge
	# refills to its restart level instead of pulsing on every other tick.
	var held := _boost_input(Vector3.FORWARD, false, 0.003)
	var held_output := _step(held)
	_expect(held_output.boost_active and held_output.boost_exhausted, "a boost that empties the charge is exhausted")
	var pulses := 0
	var ticks := 0
	while ticks < 600:
		held.boost_charge = held_output.boost_charge
		held.boost_exhausted = held_output.boost_exhausted
		held_output = _step(held)
		if held_output.boost_active:
			pulses += 1
			break
		ticks += 1
	_expect(pulses == 1 and held.boost_charge >= SailingDynamics.BOOST_RESTART_CHARGE - 0.01, "held boost waits to refill before firing again (%d ticks, charge %.2f)" % [ticks, held.boost_charge])


func _test_speed_cap() -> void:
	var input := _step_input()
	input.delta_seconds = 0.0
	input.horizontal_velocity = Vector3(80.0, 0.0, -60.0)
	input.effective_true_wind = Vector3.ZERO
	var output := _step(input)
	_expect(is_equal_approx(output.horizontal_velocity.length(), GameConfig.MAX_SAFE_SPEED_MPS), "complete horizontal step must enforce the safe speed cap")


func _test_wipeout_ordering_suppresses_boost_and_preserves_caps() -> void:
	var input := _step_input()
	input.horizontal_velocity = Vector3.FORWARD * 31.0
	input.sail_chord = Vector3.LEFT.rotated(Vector3.UP, deg_to_rad(19.0))
	input.sail_sheet_angle_rad = deg_to_rad(12.0)
	input.sail_rotation_angle_rad = deg_to_rad(31.0)
	input.effective_true_wind = Vector3.RIGHT * 35.0
	# Already hanging past the fall angle on the rider's side of the sail.
	input.rider_lean_rad = deg_to_rad(85.0)
	input.rider_side = -1.0
	input.boost_requested = true
	input.boost_charge = 0.8
	var output := _step(input)
	_expect(output.wipeout_requested, "a rider past the fall angle must request a physical wipeout")
	_expect(not output.boost_active, "a wipeout onset frame must suppress boost before force integration")
	_expect(output.boost_charge > input.boost_charge, "suppressed wipeout boost must regenerate rather than drain charge")
	_expect(output.horizontal_velocity.length() <= GameConfig.MAX_SAFE_SPEED_MPS + 0.0001, "wipeout shove and forces must stay inside the horizontal speed cap")
	_expect(absf(output.heel_angle_rad) <= deg_to_rad(31.0) + 0.0001, "wipeout heel impulse must stay inside the attitude clamp")


## A pumping stroke is only the sail swinging through the air, so the wind
## decides what it does: pulled in, a drawing sail loads up and drives harder;
## a backwinded one shoves the rider over backward.
func _test_pumping_swing_meets_the_wind() -> void:
	var held := _pump_trial(7.5, 1.0, false)
	var pumped := _pump_trial(7.5, 1.0, true)
	_expect(pumped.peak_drive > held.peak_drive * 1.3, "pulling a drawing sail in must load it up (peak drive %.0f vs %.0f N)" % [pumped.peak_drive, held.peak_drive])
	_expect(pumped.peak_pull > held.peak_pull * 1.5, "the stroke's load must reach the rider through the boom (%.0f vs %.0f N)" % [pumped.peak_pull, held.peak_pull])
	var backed_held := _pump_trial(12.0, -1.0, false)
	var backed_pumped := _pump_trial(12.0, -1.0, true)
	_expect(backed_held.wipeout.is_empty(), "a rider can hold a backwinded sail still (%s)" % backed_held.wipeout)
	_expect(backed_pumped.wipeout == "Fell backward", "pumping a backwinded sail must throw the rider backward (%s)" % backed_pumped.wipeout)
	_expect(backed_pumped.drive < 0.0, "a backwinded sail must not drive the board however it is pumped (%.0f N·s)" % backed_pumped.drive)


## Two seconds on a beam reach at 4 m/s with the sail at 40° on the leeward
## (side 1) or windward (side -1) side, the rider's balance carried between
## steps. Pumping pulls the rig 24° toward the rider and sheets it 15° in over
## 0.15 s, then lets both go over 0.3 s, every 0.7 s.
func _pump_trial(wind_mps: float, side: float, pumping: bool) -> Dictionary:
	var input := _step_input()
	input.horizontal_velocity = Vector3.FORWARD * 4.0
	input.effective_true_wind = Vector3.RIGHT * wind_mps
	var sheet := deg_to_rad(40.0)
	var angle := side * sheet
	var tilt := 0.0
	var result := {"drive": 0.0, "peak_drive": 0.0, "peak_pull": 0.0, "wipeout": ""}
	for tick in 120:
		var t := fmod(tick * FIXED_DELTA, 0.7)
		var stroke := smoothstep(0.0, 0.15, t) if t < 0.15 else 1.0 - smoothstep(0.15, 0.45, t)
		if not pumping:
			stroke = 0.0
		var next := side * (sheet - stroke * deg_to_rad(15.0))
		input.sail_swing_rate_rps = (next - angle) / FIXED_DELTA
		angle = next
		var next_tilt := stroke * deg_to_rad(24.0)
		input.rig_pump_rate_rps = (next_tilt - tilt) / FIXED_DELTA
		tilt = next_tilt
		input.sail_rotation_angle_rad = angle
		input.sail_chord = Vector3.FORWARD.rotated(Vector3.UP, angle)
		var output := _step(input)
		var drive := output.sail_force.dot(Vector3.FORWARD)
		result.drive += drive * FIXED_DELTA
		result.peak_drive = maxf(result.peak_drive, drive)
		result.peak_pull = maxf(result.peak_pull, absf(output.rider_boom_pull_n))
		input.rider_lean_rad = output.rider_lean_rad
		input.rider_lean_rate_rps = output.rider_lean_rate_rps
		if output.wipeout_requested:
			result.wipeout = output.wipeout_reason
			break
	return result


func _test_input_immutability_and_determinism() -> void:
	var sample := _sample(Vector3(11.0, 0.0, 4.0))
	sample.base_velocity = Vector3(8.0, 0.0, 3.0)
	sample.gust_velocity = Vector3(2.0, 0.0, 0.7)
	var input := _step_input()
	input.steering = 0.35
	input.stability_assist = 0.74
	input.effective_true_wind = SailingDynamicsScript.resolve_true_wind(sample)
	var velocity_before := input.horizontal_velocity
	var heel_before := input.heel_angle_rad
	var first := _step(input)
	var second := _step(input)
	_expect(input.horizontal_velocity == velocity_before and input.heel_angle_rad == heel_before, "step must not mutate caller input")
	_expect(first.horizontal_velocity == second.horizontal_velocity, "identical input must produce identical next velocity")
	_expect(first.heel_angle_rad == second.heel_angle_rad, "identical input must produce identical next heel")
	_expect(first.roll_rate_rps == second.roll_rate_rps, "identical input must produce identical next roll rate")
	_expect(first.yaw_rate_rps == second.yaw_rate_rps and first.yaw_delta_rad == second.yaw_delta_rad, "identical input must produce identical yaw transition")
	_expect(first.sail_force == second.sail_force and first.sail_force_n == second.sail_force_n, "identical input must produce identical observable loads")


func _step_input() -> SailingDynamics.StepInput:
	var input := SailingDynamicsScript.StepInput.new()
	input.delta_seconds = FIXED_DELTA
	input.horizontal_velocity = Vector3(1.0, 0.0, -5.0)
	input.board_forward = Vector3.FORWARD
	input.sail_chord = Vector3(-0.94, 0.0, -0.34)
	input.on_water = true
	return input


func _boost_input(
	board_forward: Vector3,
	tack_in_progress: bool,
	charge: float
) -> SailingDynamics.StepInput:
	var input := _step_input()
	input.horizontal_velocity = Vector3.ZERO
	input.board_forward = board_forward
	input.sail_chord = Vector3.LEFT.rotated(Vector3.UP, deg_to_rad(19.0))
	input.effective_true_wind = Vector3.RIGHT * 12.0
	input.boost_requested = true
	input.boost_charge = charge
	input.tack_in_progress = tack_in_progress
	return input


func _step(input: SailingDynamics.StepInput) -> SailingDynamics.StepOutput:
	var output := SailingDynamicsScript.StepOutput.new()
	SailingDynamicsScript.step(input, output)
	return output


func _sample(velocity: Vector3) -> WindSample:
	var sample := WindSample.new()
	sample.velocity = velocity
	sample.base_velocity = velocity
	return sample


func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append("FAIL sailing_dynamics_test: " + message)
