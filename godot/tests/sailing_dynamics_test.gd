extends SceneTree

const SailingDynamicsScript := preload("res://physics/sailing_dynamics.gd")

var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_force_chain_and_apparent_wind()
	_test_rider_and_board_moments()
	_test_yaw_and_fin_response()
	_test_input_immutability_and_determinism()
	if failures.is_empty():
		print("PASS sailing_dynamics_test: deterministic sail, board, fin, and rider moments")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _test_force_chain_and_apparent_wind() -> void:
	var sample := _sample(Vector3(14.0, 0.0, 0.0))
	var state := _state()
	var result: Dictionary = SailingDynamicsScript.evaluate(state, {}, sample, {})
	_expect(Vector3(result.effective_true_wind).is_equal_approx(sample.velocity), "default gust response preserves true wind")
	_expect(Vector3(result.apparent_wind).is_equal_approx(sample.velocity - Vector3(state.velocity)), "apparent wind subtracts board velocity")
	_expect(float(result.sail_force_n) > 0.0, "loaded sail produces force")
	_expect(Vector3(result.net_force).is_equal_approx(Vector3(result.aerodynamic.force) + Vector3(result.hydrodynamic.force)), "net force closes the sail-to-board force chain")


func _test_rider_and_board_moments() -> void:
	var state := _state()
	state.heel_angle = deg_to_rad(12.0)
	state.roll_rate_rps = 0.2
	var result: Dictionary = SailingDynamicsScript.evaluate(state, {}, _sample(Vector3(14.0, 0.0, 0.0)), {"stability_assist": 0.5})
	_expect(signf(float(result.rider_righting_moment_nm)) == -signf(float(result.sail_heel_moment_nm)), "automatic rider stance opposes sail heel")
	_expect(float(result.board_restoring_moment_nm) < 0.0, "board buoyancy and damping oppose positive heel")
	var explicit: Dictionary = SailingDynamicsScript.evaluate(state, {"rider_lean": 1.0}, _sample(Vector3(14.0, 0.0, 0.0)), {})
	_expect(float(explicit.rider_righting_moment_nm) > 0.0, "explicit rider lean controls righting direction")


func _test_yaw_and_fin_response() -> void:
	var state := _state()
	state.yaw_rate_rps = 0.7
	var neutral: Dictionary = SailingDynamicsScript.evaluate(state, {}, _sample(Vector3.ZERO), {})
	_expect(float(neutral.fin_yaw_moment_nm) < 0.0, "fin damping opposes positive yaw rate")
	var right: Dictionary = SailingDynamicsScript.evaluate(state, {"steering": 1.0}, _sample(Vector3.ZERO), {})
	var left: Dictionary = SailingDynamicsScript.evaluate(state, {"steering": -1.0}, _sample(Vector3.ZERO), {})
	_expect(float(right.steering_yaw_moment_nm) < 0.0 and float(left.steering_yaw_moment_nm) > 0.0, "rail steering produces opposite yaw moments")
	_expect(float(neutral.fin_load_n) >= 0.0, "fin load is a bounded magnitude")


func _test_input_immutability_and_determinism() -> void:
	var state := _state()
	var controls := {"steering": 0.35}
	var tuning := {"gust_response": 0.72, "stability_assist": 0.74}
	var sample := _sample(Vector3(11.0, 0.0, 4.0))
	sample.base_velocity = Vector3(8.0, 0.0, 3.0)
	sample.gust_velocity = Vector3(2.0, 0.0, 0.7)
	var state_before := state.duplicate(true)
	var first: Dictionary = SailingDynamicsScript.evaluate(state, controls, sample, tuning)
	var second: Dictionary = SailingDynamicsScript.evaluate(state, controls, sample, tuning)
	_expect(state == state_before, "evaluation does not mutate caller state")
	_expect(first == second, "identical snapshots produce identical dynamics")


func _state() -> Dictionary:
	return {
		"velocity": Vector3(1.0, 0.0, -5.0),
		"board_forward": Vector3.FORWARD,
		"sail_chord": Vector3(-0.94, 0.0, -0.34),
		"heel_angle": 0.0,
		"roll_rate_rps": 0.0,
		"yaw_rate_rps": 0.0,
		"on_water": true,
	}


func _sample(velocity: Vector3) -> WindSample:
	var sample := WindSample.new()
	sample.velocity = velocity
	sample.base_velocity = velocity
	return sample


func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append("FAIL sailing_dynamics_test: " + message)
