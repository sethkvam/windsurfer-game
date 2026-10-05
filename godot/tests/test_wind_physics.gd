extends "res://tests/test_case.gd"

const SailingDynamicsScript := preload("res://physics/sailing_dynamics.gd")

var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_determinism_and_continuity()
	_test_gust_periodicity_and_turbulence_bound()
	_test_aerodynamic_behavior_through_step()
	_test_no_go_and_hydrodynamics_through_step()
	if failures.is_empty():
		print("PASS test_wind_physics: deterministic wind and observable sailing behavior")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)


func _test_determinism_and_continuity() -> void:
	var field := WindField.new()
	var point := Vector3(12.3, 1.1, -8.7)
	var a := field.sample_at(point, 4.25)
	var b := field.sample_at(point, 4.25)
	_expect(a.velocity.is_equal_approx(b.velocity), "identical wind queries must match exactly")
	var nearby := field.sample_at(point + Vector3(0.01, 0.0, -0.01), 4.251)
	_expect(a.velocity.distance_to(nearby.velocity) < 0.03, "wind must be spatially and temporally continuous")
	_expect(a.speed() > 4.0 and a.speed() < 24.0, "default wind should remain in a playable physical range")
	field.free()


func _test_gust_periodicity_and_turbulence_bound() -> void:
	var field := WindField.new()
	var point := Vector3(-31.0, 2.0, 47.0)
	var first := field.sample_at(point, 2.75)
	var repeated := field.sample_at(point, 2.75 + field.gust_period_seconds)
	_expect(first.gust_velocity.distance_to(repeated.gust_velocity) < 0.0001, "coherent gust must repeat at its configured period")
	for index in range(160):
		var position := Vector3(index * 2.17 - 90.0, 1.0, index * -1.31 + 50.0)
		var sample := field.sample_at(position, index * 0.19)
		_expect(sample.turbulence_velocity.length() <= field.turbulence_limit_mps + 0.0001, "turbulence exceeded configured bound")
	field.free()


func _test_aerodynamic_behavior_through_step() -> void:
	var true_wind := Vector3(12.0, 0.0, 0.0)
	var incoming := Vector3.LEFT
	var attached := _step(Vector3.ZERO, Vector3.FORWARD, incoming.rotated(Vector3.UP, deg_to_rad(15.0)), true_wind)
	var near_stall := _step(Vector3.ZERO, Vector3.FORWARD, incoming.rotated(Vector3.UP, deg_to_rad(19.0)), true_wind)
	var deep_stall := _step(Vector3.ZERO, Vector3.FORWARD, incoming.rotated(Vector3.UP, deg_to_rad(60.0)), true_wind)

	_expect(near_stall.lift_coefficient > attached.lift_coefficient, "lift should build toward stall")
	_expect(deep_stall.lift_coefficient < near_stall.lift_coefficient, "lift should fall after stall")
	_expect(deep_stall.drag_coefficient > attached.drag_coefficient * 3.0, "separated sail flow should add substantial drag")
	_expect(not attached.stalled and deep_stall.stalled, "observable stalled state must follow sail angle")
	_expect(attached.sail_force_n > 0.0, "attached flow must produce observable sail force")
	_expect(attached.horizontal_velocity.length() > 0.0, "sail force must advance the horizontal step")


func _test_no_go_and_hydrodynamics_through_step() -> void:
	var true_wind := Vector3(10.0, 0.0, 0.0)
	var chord := Vector3.LEFT.rotated(Vector3.UP, deg_to_rad(19.0))
	var no_go := _step(Vector3.ZERO, Vector3.LEFT, chord, true_wind)
	var reach := _step(Vector3.ZERO, Vector3.FORWARD, chord, true_wind)
	var assisted := _step(Vector3.ZERO, Vector3.LEFT, chord, true_wind, 0.5)
	_expect(no_go.no_go_efficiency < 0.02, "simulation no-go zone should suppress direct upwind drive")
	_expect(reach.no_go_efficiency > 0.95, "beam reach should retain sail drive")
	_expect(assisted.no_go_efficiency > no_go.no_go_efficiency and assisted.no_go_efficiency < 0.25, "accessible no-go assist should help without erasing the zone")

	var displacement := _step(Vector3(0.0, 0.0, -3.0), Vector3.FORWARD, Vector3.FORWARD, Vector3.ZERO)
	var planing := _step(Vector3(0.0, 0.0, -11.0), Vector3.FORWARD, Vector3.FORWARD, Vector3.ZERO)
	var leeway_velocity := Vector3(2.0, 0.0, -7.0)
	var leeway := _step(leeway_velocity, Vector3.FORWARD, Vector3.FORWARD, Vector3.ZERO)
	_expect(displacement.planing_factor < 0.05, "slow board should be in displacement mode")
	_expect(planing.planing_factor > 0.95, "fast board should plane")
	_expect(absf(leeway.leeway_angle_rad) > 0.1, "lateral velocity should report leeway")
	_expect(absf(leeway.horizontal_velocity.x) < absf(leeway_velocity.x), "lateral resistance must reduce leeway in the returned state")


func _step(
	horizontal_velocity: Vector3,
	board_forward: Vector3,
	sail_chord: Vector3,
	effective_true_wind: Vector3,
	no_go_softening: float = 0.0
) -> SailingDynamics.StepOutput:
	var input := SailingDynamicsScript.StepInput.new()
	input.horizontal_velocity = horizontal_velocity
	input.board_forward = board_forward
	input.sail_chord = sail_chord
	input.effective_true_wind = effective_true_wind
	input.no_go_softening = no_go_softening
	var output := SailingDynamicsScript.StepOutput.new()
	SailingDynamicsScript.step(input, output)
	return output


func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append("FAIL test_wind_physics: " + message)
