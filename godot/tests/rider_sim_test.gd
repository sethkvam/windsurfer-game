extends "res://tests/test_case.gd"

## RiderSim runs without the scene tree, Input or autoloads: a FreeBody, an
## unparented WindField and scripted RiderIntents are enough to sail, jump,
## wipe out, recover and reset deterministically.

const RiderSimScript := preload("res://player/rider_sim.gd")
const RiderIntentScript := preload("res://player/rider_intent.gd")
const DT := 1.0 / 60.0

var failures: Array[String] = []
var reach_speed := 0.0
var upwind_speed := 0.0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var field := _make_field()
	_test_reach_and_jump(field)
	_test_deterministic(field)
	_test_upwind_limit(field)
	_test_wipeout_recovery(field)
	_test_reset(field)
	_test_pumping()
	field.free()
	if failures.is_empty():
		print("PASS rider_sim_test: headless reach (%.1f m/s), jump, determinism, no-go limit (%.2f m/s upwind), wipeout recovery and reset" % [reach_speed, upwind_speed])
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)

func _make_field() -> WindField:
	var field := WindField.new()
	field.base_speed_mps = 10.0
	field.prevailing_direction = Vector3.RIGHT
	field.gust_delta_mps = 0.0
	field.turbulence_limit_mps = 0.0
	field.waves.set_sea_state(1, 1200.0, true)
	field.waves.set_wind_direction(Vector3.RIGHT, 1200.0, true)
	return field

## Wind blows toward +X. Heading 0 faces -Z, so a beam reach crosses the wind.
func _make_sim(field: WindField, heading_degrees: float) -> RiderSimScript:
	field.simulation_time_seconds = 1200.0
	var sim := RiderSimScript.new()
	sim.wind_field = field
	var spawn := Transform3D(Basis(Vector3.UP, deg_to_rad(heading_degrees)), Vector3(40.0, 0.0, 30.0))
	sim.spawn_transform = spawn
	sim.reset_to_spawn()
	return sim

func _ride(sim: RiderSimScript, field: WindField, ticks: int, script: Callable) -> void:
	var intent := RiderIntentScript.new()
	for tick in ticks:
		intent.clear()
		script.call(tick, intent)
		field.simulation_time_seconds += DT
		sim.step(DT, intent)

func _speed(sim: RiderSimScript) -> float:
	var velocity: Vector3 = sim.body.velocity
	return Vector2(velocity.x, velocity.z).length()

func _test_reach_and_jump(field: WindField) -> void:
	var sim := _make_sim(field, 0.0)
	var events: Array[StringName] = []
	sim.event_emitted.connect(func(event_name: StringName, _arguments: Array): events.append(event_name))
	_ride(sim, field, 600, func(_tick: int, _intent: RiderIntentScript): pass)
	reach_speed = _speed(sim)
	_expect(reach_speed > 3.0, "a trimmed beam reach must accelerate headlessly (%.2f m/s)" % reach_speed)
	_expect(not sim.is_airborne and not sim.is_wiped_out, "a steady reach must stay on the water")
	_expect(absf(sim.sail_rotation_angle) > 0.1, "a headless reach must hold a trimmed sail rotation")
	_ride(sim, field, 90, func(tick: int, intent: RiderIntentScript): intent.jump = tick == 0)
	_expect(events.has(&"jump_started"), "a scripted jump must emit jump_started")
	_expect(events.has(&"landing_scored") or events.has(&"water_impact"), "a headless jump must land within 1.5 s")
	_expect(not sim.is_airborne, "the rider must be back on the water after landing")

## 7 m/s holds a board below the drag hump on this reach, yet keeps it planing
## once it gets there: rhythmic pumping crosses the hump, spamming does not.
func _test_pumping() -> void:
	var results := {}
	for interval in [0.0, 0.8, 0.1]:
		var field := WindField.new()
		field.base_speed_mps = 7.0
		field.prevailing_direction = Vector3.RIGHT
		field.gust_delta_mps = 0.0
		field.turbulence_limit_mps = 0.0
		field.waves.set_sea_state(0, 1200.0, true)
		field.waves.set_wind_direction(Vector3.RIGHT, 1200.0, true)
		var sim := _make_sim(field, -30.0)
		var best_rhythm := [0.0]
		sim.event_emitted.connect(func(event_name: StringName, arguments: Array):
			if event_name == &"sail_pumped":
				best_rhythm[0] = maxf(best_rhythm[0], float(arguments[0])))
		var stride := roundi(interval / DT)
		# Settle, pump for 10 s, then coast for 5 s.
		_ride(sim, field, 1800, func(tick: int, intent: RiderIntentScript):
			intent.pump = stride > 0 and tick >= 600 and tick < 1200 and (tick - 600) % stride == 0)
		results[interval] = {"planing": sim.sailing_output.planing_factor, "rhythm": best_rhythm[0]}
		field.free()
	_expect(float(results[0.0].planing) < 0.2, "7 m/s alone must not plane this reach (%.2f)" % results[0.0].planing)
	_expect(float(results[0.8].planing) > 0.9, "rhythmic pumping must reach and hold the plane (%.2f)" % results[0.8].planing)
	_expect(float(results[0.1].planing) < 0.2, "spammed pumping must not plane (%.2f)" % results[0.1].planing)
	_expect(is_equal_approx(float(results[0.8].rhythm), 1.0), "well-timed strokes build full rhythm")
	_expect(float(results[0.1].rhythm) <= RiderSimScript.PUMP_START_RHYTHM, "fumbled presses never build rhythm")

func _test_deterministic(field: WindField) -> void:
	var script := func(tick: int, intent: RiderIntentScript) -> void:
		intent.sail = 1.0 if tick < 40 else 0.0
		intent.steer = -0.8 if tick >= 120 and tick < 260 else 0.0
		intent.boost = tick >= 300 and tick < 330
		intent.jump = tick == 400
	var first := _make_sim(field, 30.0)
	_ride(first, field, 600, script)
	var second := _make_sim(field, 30.0)
	_ride(second, field, 600, script)
	_expect(first.body.global_transform == second.body.global_transform, "identical intents must reproduce the same transform")
	_expect(first.body.velocity == second.body.velocity, "identical intents must reproduce the same velocity")
	_expect(first.sail_sheet_angle == second.sail_sheet_angle and first.heel_angle == second.heel_angle, "identical intents must reproduce trim and heel")

func _test_upwind_limit(field: WindField) -> void:
	# Pointed straight into the wind, the sail cannot drive the board upwind.
	var head_to_wind := _make_sim(field, 90.0)
	_ride(head_to_wind, field, 600, func(_tick: int, _intent: RiderIntentScript): pass)
	var velocity: Vector3 = head_to_wind.body.velocity
	upwind_speed = velocity.dot(Vector3.LEFT)
	_expect(upwind_speed < 1.0, "a head-to-wind rider must not sail upwind (%.2f m/s toward the wind)" % upwind_speed)

func _test_wipeout_recovery(field: WindField) -> void:
	var sim := _make_sim(field, 0.0)
	var phases: Array[String] = []
	sim.event_emitted.connect(func(event_name: StringName, arguments: Array):
		if event_name == &"recovery_phase_changed":
			phases.append(String(arguments[0]))
	)
	_ride(sim, field, 180, func(_tick: int, _intent: RiderIntentScript): pass)
	var before: Vector3 = sim.body.global_transform.origin
	sim.begin_wipeout(Vector3(10.0, 0.0, 0.0), 420.0)
	_expect(sim.is_wiped_out and sim.recovery_phase == RiderSimScript.RecoveryPhase.CATAPULT, "a wipeout must start the catapult phase")
	var recovery_seconds := RiderSimScript.CATAPULT_DURATION_SECONDS + RiderSimScript.TREADING_DURATION_SECONDS + RiderSimScript.CLIMB_DURATION_SECONDS
	_ride(sim, field, int(ceil(recovery_seconds * 60.0)) + 2, func(_tick: int, _intent: RiderIntentScript): pass)
	_expect(not sim.is_wiped_out, "recovery must finish automatically")
	_expect(phases == ["catapult", "treading", "climbing", "riding"], "recovery must pass every phase in order: %s" % [phases])
	_expect(sim.body.global_transform.origin.distance_to(sim.spawn_transform.origin) > 1.0 and sim.body.global_transform.origin.distance_to(before) < 30.0, "recovery must happen where the board drifted, not at spawn")

func _test_reset(field: WindField) -> void:
	var sim := _make_sim(field, 0.0)
	var reset_events := [0]
	sim.event_emitted.connect(func(event_name: StringName, _arguments: Array):
		if event_name == &"run_reset":
			reset_events[0] += 1
	)
	_ride(sim, field, 240, func(_tick: int, intent: RiderIntentScript): intent.boost = true)
	_ride(sim, field, 1, func(_tick: int, intent: RiderIntentScript): intent.reset = true)
	var origin: Vector3 = sim.body.global_transform.origin
	_expect(reset_events[0] == 1, "a reset intent must emit run_reset once")
	_expect(Vector2(origin.x, origin.z).distance_to(Vector2(40.0, 30.0)) < 0.001, "reset must return the body to spawn")
	_expect(sim.body.velocity == Vector3.ZERO and is_equal_approx(sim.boost_charge, 1.0), "reset must clear velocity and refill boost")

func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
