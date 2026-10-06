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
var sail_table := ""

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
	_test_overpowered_pumping()
	_test_sail_sizes()
	field.free()
	if failures.is_empty():
		print("PASS rider_sim_test: headless reach (%.1f m/s), jump, determinism, no-go limit (%.2f m/s upwind), wipeout recovery, reset and sail sizes 4.7/6.2/7.8 m² (%s)" % [reach_speed, upwind_speed, sail_table])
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
	# A spawn on the other tack starts with the sail to leeward, not backwinded.
	var other_tack := _make_sim(field, 180.0)
	var other_start_sail := other_tack.sail_rotation_angle
	_ride(other_tack, field, 600, func(_tick: int, _intent: RiderIntentScript): pass)
	_expect(signf(other_start_sail) == -signf(sim.sail_rotation_angle) and _speed(other_tack) > 3.0, "a spawn on the other tack must sheet to leeward and sail away (sail %.2f rad, %.2f m/s)" % [other_start_sail, _speed(other_tack)])
	_ride(sim, field, 90, func(tick: int, intent: RiderIntentScript): intent.jump = tick == 0)
	_expect(events.has(&"jump_started"), "a scripted jump must emit jump_started")
	_expect(events.has(&"landing_scored") or events.has(&"water_impact"), "a headless jump must land within 1.5 s")
	_expect(not sim.is_airborne, "the rider must be back on the water after landing")

## 7 m/s holds a board below the drag hump on a held beam reach, yet keeps it
## planing once it gets there: rhythmic pumping crosses the hump, spamming does
## not. Each stroke visibly swings the rig in toward the centreline.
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
		var sim := _make_sim(field, 0.0)
		var best_rhythm := [0.0]
		sim.event_emitted.connect(func(event_name: StringName, arguments: Array):
			if event_name == &"sail_pumped":
				best_rhythm[0] = maxf(best_rhythm[0], float(arguments[0])))
		var stride := roundi(interval / DT)
		var swing := {"rest": 0.0, "least": INF}
		# Settle, pump for 10 s, then coast for 10 s, holding the heading.
		_ride(sim, field, 1800, func(tick: int, intent: RiderIntentScript):
			var yaw: float = sim.body.global_transform.basis.get_euler().y
			intent.steer = clampf(wrapf(yaw, -PI, PI) * 1.5, -1.0, 1.0)
			intent.pump = stride > 0 and tick >= 600 and tick < 1200 and (tick - 600) % stride == 0
			if tick == 599:
				swing.rest = absf(sim.sail_rotation_angle)
			elif tick >= 600 and tick < 1200:
				swing.least = minf(swing.least, absf(sim.sail_rotation_angle)))
		results[interval] = {"planing": sim.sailing_output.planing_factor, "rhythm": best_rhythm[0], "swing": swing.rest - swing.least}
		field.free()
	_expect(float(results[0.0].planing) < 0.2, "7 m/s alone must not plane this reach (%.2f)" % results[0.0].planing)
	_expect(float(results[0.8].planing) > 0.9, "rhythmic pumping must reach and hold the plane (%.2f)" % results[0.8].planing)
	_expect(float(results[0.1].planing) < 0.2, "spammed pumping must not plane (%.2f)" % results[0.1].planing)
	_expect(float(results[0.8].swing) > deg_to_rad(15.0), "each stroke must swing the rig in (%.0f°)" % rad_to_deg(results[0.8].swing))
	_expect(is_equal_approx(float(results[0.8].rhythm), 1.0), "well-timed strokes build full rhythm")
	_expect(float(results[0.1].rhythm) <= RiderSimScript.PUMP_START_RHYTHM, "fumbled presses never build rhythm")

## A 7.8 m² sail planing on a held beam reach in a steady 14 m/s is a handful
## but holdable. Pumping it loads the boom past what the rider can hold
## mid-stroke and catapults them.
func _test_overpowered_pumping() -> void:
	var reasons := {}
	for pumping in [false, true]:
		var field := WindField.new()
		field.base_speed_mps = 14.0
		field.prevailing_direction = Vector3.RIGHT
		field.gust_delta_mps = 0.0
		field.turbulence_limit_mps = 0.0
		field.waves.set_sea_state(0, 1200.0, true)
		field.waves.set_wind_direction(Vector3.RIGHT, 1200.0, true)
		var sim := _make_sim(field, 0.0)
		sim.sail_area_m2 = 7.8
		var wipeouts: Array[String] = []
		sim.event_emitted.connect(func(event_name: StringName, arguments: Array):
			if event_name == &"wipeout_started":
				wipeouts.append(String(arguments[0])))
		# Settle onto the plane for 10 s, then pump (or not) for 10 s.
		_ride(sim, field, 1200, func(tick: int, intent: RiderIntentScript):
			var yaw: float = sim.body.global_transform.basis.get_euler().y
			intent.steer = clampf(wrapf(yaw, -PI, PI) * 1.5, -1.0, 1.0)
			intent.pump = pumping and tick >= 600 and (tick - 600) % 42 == 0)
		reasons[pumping] = wipeouts
		field.free()
	_expect(reasons[false].is_empty(), "a planing 7.8 m² in 14 m/s must be holdable (%s)" % [reasons[false]])
	_expect(reasons[true].has("Catapulted"), "pumping an overpowered sail must catapult the rider (%s)" % [reasons[true]])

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

## Sail size trades light-wind power for squall control. In a steady 7 m/s
## the 7.8 m² planes on a held beam reach and the smaller sails cannot; in a
## 20 m/s squall (±60 % gusts every 4.5 s) on a broad reach the 4.7 m² is
## catapulted least and so covers the most water.
func _test_sail_sizes() -> void:
	var light: Array[Dictionary] = []
	var squall: Array[Dictionary] = []
	for area in RiderSimScript.SAIL_SIZES_M2:
		light.append(_sail_trial(area, 7.0, false, 0.0, 2400))
		squall.append(_sail_trial(area, 20.0, true, -40.0, 2400))
	sail_table = "7 m/s %.1f/%.1f/%.1f m/s, 20 m/s squall %d/%d/%d wipeouts" % [
		light[0].speed, light[1].speed, light[2].speed,
		squall[0].wipeouts, squall[1].wipeouts, squall[2].wipeouts,
	]
	_expect(light[0].speed < light[1].speed and light[1].speed < light[2].speed, "a bigger sail must be faster in light wind (%s)" % sail_table)
	_expect(light[2].planed and not light[1].planed and not light[0].planed, "only the 7.8 m² sail must plane in a steady 7 m/s")
	_expect(squall[0].wipeouts < squall[2].wipeouts, "a squall must catapult the 7.8 m² sail more often than the 4.7 (%s)" % sail_table)
	_expect(squall[0].progress > squall[2].progress, "the 4.7 m² sail must cover more water in a squall (%.1f vs %.1f m/s)" % [squall[0].progress, squall[2].progress])

## Rides a heading-held course from rest; reports the mean speed over the last
## 20 s, whether it planed, wipeouts, and the mean progress over the whole run.
func _sail_trial(area: float, wind_mps: float, squall: bool, heading_degrees: float, ticks: int) -> Dictionary:
	var field := WindField.new()
	field.base_speed_mps = wind_mps
	field.prevailing_direction = Vector3.RIGHT
	field.gust_delta_mps = wind_mps * 0.6 if squall else 0.0
	field.gust_period_seconds = 4.5
	field.turbulence_limit_mps = 4.0 if squall else 0.0
	field.waves.set_sea_state(1, 1200.0, true)
	field.waves.set_wind_direction(Vector3.RIGHT, 1200.0, true)
	var sim := _make_sim(field, heading_degrees)
	sim.sail_area_m2 = area
	var start: Vector3 = sim.body.global_transform.origin
	var target_yaw := deg_to_rad(heading_degrees)
	var result := {"speed": 0.0, "planed": false, "wipeouts": 0, "progress": 0.0}
	sim.event_emitted.connect(func(event_name: StringName, _arguments: Array):
		if event_name == &"wipeout_started":
			result.wipeouts += 1)
	var tail_ticks := 1200
	_ride(sim, field, ticks, func(tick: int, intent: RiderIntentScript):
		var yaw: float = sim.body.global_transform.basis.get_euler().y
		intent.steer = clampf(-wrapf(target_yaw - yaw, -PI, PI) * 1.5, -1.0, 1.0)
		result.planed = result.planed or sim.sailing_output.planing_factor >= 0.6
		if tick >= ticks - tail_ticks:
			result.speed += _speed(sim) / tail_ticks)
	var travelled: Vector3 = sim.body.global_transform.origin - start
	result.progress = Vector2(travelled.x, travelled.z).length() / (ticks * DT)
	field.free()
	return result

func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
