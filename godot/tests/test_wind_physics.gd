extends SceneTree

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_test_determinism_and_continuity()
	_test_gust_periodicity_and_turbulence_bound()
	_test_aerodynamic_curves()
	_test_no_go_and_hydrodynamics()
	if failures.is_empty():
		print("PASS test_wind_physics: deterministic wind and sailing forces")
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

func _test_aerodynamic_curves() -> void:
	var attached := SailingPhysics.coefficient_curve(deg_to_rad(15.0))
	var at_stall := SailingPhysics.coefficient_curve(SailingPhysics.STALL_ANGLE_RAD)
	var deep_stall := SailingPhysics.coefficient_curve(deg_to_rad(60.0))
	_expect(float(at_stall.lift) > float(attached.lift), "lift should build toward stall")
	_expect(float(deep_stall.lift) < float(at_stall.lift), "lift should fall after stall")
	_expect(float(deep_stall.drag) > float(attached.drag) * 3.0, "separated sail flow should add substantial drag")
	var result := SailingPhysics.aerodynamic_forces(
		Vector3(12.0, 0.0, 2.0),
		Vector3(11.0, 0.0, 2.0),
		Vector3.FORWARD,
		Vector3(-0.45, 0.0, -0.89)
	)
	_expect(float(result.dynamic_pressure_pa) > 80.0, "apparent wind dynamic pressure should use air density and speed squared")
	_expect(float(result.projected_area_m2) > 0.0 and float(result.projected_area_m2) <= GameConfig.SAIL_AREA_M2, "projected sail area must be physical")

func _test_no_go_and_hydrodynamics() -> void:
	var true_wind := Vector3(10.0, 0.0, 0.0)
	var into_wind := Vector3.LEFT
	var beam_reach := Vector3.FORWARD
	var no_go := SailingPhysics.no_go_efficiency(true_wind, into_wind, 0.0)
	var reach := SailingPhysics.no_go_efficiency(true_wind, beam_reach, 0.0)
	var assisted := SailingPhysics.no_go_efficiency(true_wind, into_wind, 0.5)
	_expect(no_go < 0.02, "simulation no-go zone should suppress direct upwind drive")
	_expect(reach > 0.95, "beam reach should retain sail drive")
	_expect(assisted > no_go and assisted < 0.25, "accessible no-go assist should help without erasing the zone")
	var displacement := SailingPhysics.hydrodynamic_forces(Vector3(0.0, 0.0, -3.0), Vector3.FORWARD)
	var planing := SailingPhysics.hydrodynamic_forces(Vector3(0.0, 0.0, -11.0), Vector3.FORWARD)
	var leeway := SailingPhysics.hydrodynamic_forces(Vector3(2.0, 0.0, -7.0), Vector3.FORWARD)
	_expect(float(displacement.planing_factor) < 0.05, "slow board should be in displacement mode")
	_expect(float(planing.planing_factor) > 0.95, "fast board should plane")
	_expect(absf(float(leeway.leeway_angle_rad)) > 0.1, "lateral velocity should report leeway")
	_expect(Vector3(leeway.force).x < 0.0, "lateral resistance must oppose leeway")

func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
