extends "res://tests/test_case.gd"

## Wind shadow: every sail leaves slowed, disturbed air downwind of it, so a
## rider sailing in another's wake goes slower than in clean air.

const RiderSimScript := preload("res://player/rider_sim.gd")
const RiderIntentScript := preload("res://player/rider_intent.gd")
const DT := 1.0 / 60.0

var _failures: Array[String] = []
var _summary := ""


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_wake_profile()
	_test_blanketed_rider_is_slower()
	if _failures.is_empty():
		print("PASS wind_shadow_test: wake profile, own sail ignored, stale wakes fade, bigger sails cast longer wakes; %s" % _summary)
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_wake_profile() -> void:
	var field := _field()
	var flow := Vector3(0.0, 0.0, -12.0)
	field.cast_shadow(1, Vector3.ZERO, flow, 6.2)
	var behind := func(metres: float, across := 0.0) -> float:
		return field.shadow_deficit_at(Vector3(across, 1.0, -metres), field.simulation_time_seconds)
	_expect(behind.call(3.0) > 0.25 and behind.call(3.0) <= WindField.SHADOW_DEFICIT, "right behind a sail the air is ~30%% slower (%.2f)" % behind.call(3.0))
	_expect(behind.call(10.0) > 0.12 and behind.call(10.0) < behind.call(3.0), "two board lengths back it is still clearly slower (%.2f)" % behind.call(10.0))
	_expect(behind.call(20.0) > 0.03 and behind.call(20.0) < behind.call(10.0), "the wake fades downwind (%.2f at 20 m)" % behind.call(20.0))
	_expect(is_zero_approx(behind.call(WindField.SHADOW_LENGTH_M + 1.0)), "past its length the wake is gone")
	_expect(is_zero_approx(behind.call(-5.0)), "upwind of the sail the air is clean")
	_expect(behind.call(10.0, 12.0) < 0.01, "well to the side of the wake the air is clean (%.3f)" % behind.call(10.0, 12.0))
	var sample := field.sample_at(Vector3(0.0, 1.0, -6.0), field.simulation_time_seconds)
	var clean := field.sample_at(Vector3(0.0, 1.0, -6.0), field.simulation_time_seconds, 1)
	_expect(sample.shadow_deficit > 0.2 and sample.speed() < clean.speed() * 0.85, "the sampled wind in the wake is slower (%.1f vs %.1f m/s)" % [sample.speed(), clean.speed()])
	_expect(is_zero_approx(clean.shadow_deficit), "a rider's own wake is left out of their wind")
	# A second sail's wake compounds, up to the cap.
	field.cast_shadow(2, Vector3(0.0, 0.0, -2.0), flow, 6.2)
	_expect(behind.call(6.0) > sample.shadow_deficit and behind.call(6.0) <= WindField.SHADOW_MAX_DEFICIT, "overlapping wakes compound (%.2f)" % behind.call(6.0))
	field.clear_shadow(2)
	# A bigger sail casts a longer wake.
	field.cast_shadow(3, Vector3(50.0, 0.0, 0.0), flow, 7.8)
	_expect(field.shadow_deficit_at(Vector3(50.0, 1.0, -36.0), field.simulation_time_seconds) > 0.0 and is_zero_approx(behind.call(36.0)), "a 7.8 m² wake reaches further than a 6.2")
	# A sail that stops casting (its rider fell or left) stops shading the air.
	field.simulation_time_seconds += WindField.SHADOW_STALE_SECONDS + 0.1
	_expect(is_zero_approx(behind.call(3.0)), "a wake that is not refreshed fades")
	field.free()


## Two riders on the same beam reach: B starts in A's wake, at A's speed. Over
## the next seconds B, sailing in dirty air, falls behind the same rider sailing
## alone, and A, upwind of B's wake, is unaffected.
func _test_blanketed_rider_is_slower() -> void:
	var field := _field()
	var leader := _sim(field, Vector3(40.0, 0.0, 30.0))
	_ride([leader], field, 600)
	var flow := leader.sailing_output.apparent_wind
	flow = Vector3(flow.x, 0.0, flow.z).normalized()
	var start: Vector3 = leader.body.global_transform.origin + flow * 7.0
	var start_velocity: Vector3 = leader.body.velocity
	var start_time := field.simulation_time_seconds
	var trailer := _sim(field, start)
	trailer.body.velocity = start_velocity
	var leader_from: Vector3 = leader.body.global_transform.origin
	_ride([leader, trailer], field, 360)
	var trailer_run: float = (trailer.body.global_transform.origin - start).dot(start_velocity.normalized())
	var leader_run: float = (leader.body.global_transform.origin - leader_from).dot(start_velocity.normalized())

	var clean_field := _field()
	clean_field.simulation_time_seconds = start_time
	var alone := _sim(clean_field, start)
	alone.body.velocity = start_velocity
	_ride([alone], clean_field, 360)
	var alone_run: float = (alone.body.global_transform.origin - start).dot(start_velocity.normalized())
	_summary = "in a wake a rider covers %.1f m in 6 s against %.1f m in clean air" % [trailer_run, alone_run]
	_expect(trailer_run < alone_run * 0.95, "a blanketed rider falls behind the same rider in clean air (%.1f vs %.1f m)" % [trailer_run, alone_run])
	_expect(leader_run > alone_run * 0.97, "the leader sails on in clean air (%.1f m)" % leader_run)
	field.free()
	clean_field.free()


func _field() -> WindField:
	var field := WindField.new()
	field.base_speed_mps = 11.0
	field.prevailing_direction = Vector3.RIGHT
	field.gust_delta_mps = 0.0
	field.turbulence_limit_mps = 0.0
	field.waves.set_sea_state(0, 1200.0, true)
	field.simulation_time_seconds = 1200.0
	return field


## A rider on a beam reach (wind toward +X, heading -Z) at `position`.
func _sim(field: WindField, position: Vector3) -> RiderSimScript:
	var sim := RiderSimScript.new()
	sim.wind_field = field
	sim.spawn_transform = Transform3D(Basis.IDENTITY, Vector3(position.x, 0.0, position.z))
	sim.reset_to_spawn()
	return sim


func _ride(sims: Array, field: WindField, ticks: int) -> void:
	var intent := RiderIntentScript.new()
	for tick in ticks:
		field.simulation_time_seconds += DT
		for sim in sims:
			sim.step(DT, intent)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
