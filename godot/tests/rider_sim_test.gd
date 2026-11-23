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
var board_table := ""

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var field := _make_field()
	_test_reach_and_jump(field)
	_test_deterministic(field)
	_test_upwind_limit(field)
	_test_wipeout_recovery(field)
	_test_touchdown_resolves_before_a_pop(field)
	_test_rail_is_off_the_water(field)
	_test_rail_exits(field)
	_test_reset(field)
	_test_pumping()
	_test_overpowered_pumping()
	_test_sail_sizes()
	_test_board_quiver()
	field.free()
	if failures.is_empty():
		print("PASS rider_sim_test: headless reach (%.1f m/s), jump, determinism, no-go limit (%.2f m/s upwind), wipeout recovery, reset, sail sizes 4.7/6.2/7.8 m² (%s) and boards (%s)" % [reach_speed, upwind_speed, sail_table, board_table])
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
## Records what the sim tells its presentation each tick.
class StepRecorder:
	extends RefCounted
	var off_water: Array[bool] = []
	func present_rider(_frame: Variant, _delta: float) -> void: pass
	func clear_trick_pose(_heel: float, _preserve: bool) -> void: pass
	func smooth_snap(_offset: Vector3, _yaw: float) -> void: pass
	func reset_presentation() -> void: pass
	func publish_rider_step(_delta: float, _wind: WindSample, _apparent: Vector3, _planing: float, _boost: bool, is_off_water: bool) -> void:
		off_water.append(is_off_water)


## Touchdown resolves the air first: holding jump into the water cannot pop
## again over an under-rotated spin's bail.
func _test_touchdown_resolves_before_a_pop(field: WindField) -> void:
	var sim := _make_sim(field, 90.0)
	_ride(sim, field, 120, func(_tick: int, _intent: RiderIntentScript): pass)
	var wipeouts: Array[String] = []
	sim.event_emitted.connect(func(event_name: StringName, arguments: Array):
		if event_name == &"wipeout_started":
			wipeouts.append(String(arguments[0])))
	_ride(sim, field, 240, func(_tick: int, intent: RiderIntentScript):
		intent.jump = true
		if sim.trick_controller.opportunity_active:
			sim.trick_controller.spin_degrees = 90.0)
	_expect(not wipeouts.is_empty() and wipeouts[0] == "Bailed landing", "a jump held into the water cannot skip an under-rotated landing's bail (%s)" % [wipeouts])


## On a rail the board is off the water, so nothing presents it as planing on
## the sea below.
func _test_rail_is_off_the_water(field: WindField) -> void:
	var sim := _make_sim(field, 90.0)
	var recorder := StepRecorder.new()
	sim.presenter = recorder
	var rail := Node3D.new()
	rail.set_meta("rail_start", Vector3(-20.0, 0.0, 0.0))
	rail.set_meta("rail_end", Vector3(80.0, 0.0, 0.0))
	rail.set_meta("rail_label", "Probe Rail")
	root.add_child(rail)
	rail.global_position = sim.body.global_transform.origin + Vector3(0.0, 1.5, 0.0)
	var acquired: Dictionary = sim.trick_controller.try_begin_grind(rail.global_position + Vector3(0.0, 0.5, 0.0), Vector3(8.0, 0.0, 0.0), [rail], true)
	_expect(bool(acquired.get("acquired", false)), "the probe rider locks onto the rail")
	recorder.off_water.clear()
	_ride(sim, field, 10, func(_tick: int, _intent: RiderIntentScript): pass)
	_expect(sim.contact_phase == RiderSimScript.Contact.RAIL and not recorder.off_water.is_empty() and not recorder.off_water.has(false), "a grinding board is presented off the water")
	rail.queue_free()


## Losing balance on a rail is a fall: no trick opens and no rail takes the
## board back before the water, and the splash scores no clean landing. A
## clean pop off the same rail carries the air and banks the grind.
func _test_rail_exits(field: WindField) -> void:
	var fall := _rail_exit(field, false)
	_expect(fall.left_rail and fall.touched_water, "a rider who loses balance leaves the rail and reaches the water (%s)" % [fall])
	_expect(fall.airs_opened == 0 and is_zero_approx(fall.spin), "a rail fall opens no air or trick before the water (%d opened, spin %.0f deg)" % [fall.airs_opened, fall.spin])
	_expect(fall.grinds == 1, "a falling rider is not taken back by the rail (%d grinds)" % fall.grinds)
	_expect(fall.clean_landings == 0 and fall.score == 0, "a rail fall's splash scores nothing (%d clean landings, score %d)" % [fall.clean_landings, fall.score])
	var pop := _rail_exit(field, true)
	_expect(pop.left_rail and pop.touched_water, "a rider who pops off the rail reaches the water (%s)" % [pop])
	_expect(pop.airs_opened == 1 and pop.takeoff == "rail", "a clean pop carries the air on (%d opened, takeoff %s)" % [pop.airs_opened, pop.takeoff])
	_expect(pop.clean_landings == 1 and pop.score > 0, "a clean pop lands clean and banks the grind (%d clean landings, score %d)" % [pop.clean_landings, pop.score])

## Rides a rail 1.4 m above the water, then leaves it by a pop near its end
## or by holding the balance key until the rail is lost (and through the fall).
func _rail_exit(field: WindField, pop: bool) -> Dictionary:
	var sim := _make_sim(field, 90.0)
	var rail := Node3D.new()
	rail.set_meta("rail_start", Vector3(-20.0, 0.0, 0.0))
	rail.set_meta("rail_end", Vector3(20.0, 0.0, 0.0))
	rail.set_meta("rail_label", "Probe Rail")
	root.add_child(rail)
	rail.global_position = sim.body.global_transform.origin + Vector3(0.0, 0.84, 0.0)
	var rail_end_x := rail.global_position.x + 20.0
	sim.rail_source = func() -> Array: return [rail]
	var seen := {"left_rail": false, "touched_water": false, "airs_opened": 0, "spin": 0.0, "takeoff": "", "grinds": 0, "clean_landings": 0, "score": 0}
	sim.event_emitted.connect(func(event_name: StringName, _arguments: Array):
		if event_name == &"grind_started":
			seen.grinds += 1
		elif event_name == &"landing_scored":
			seen.clean_landings += 1)
	# A hop onto the rail, as in play: the air before it has run its dry time.
	_ride(sim, field, 30, func(_tick: int, _intent: RiderIntentScript): pass)
	sim.body.velocity = Vector3(8.0, 0.0, 0.0)
	_ride(sim, field, 60, func(tick: int, intent: RiderIntentScript): intent.jump = tick == 0)
	_expect(sim.contact_phase == RiderSimScript.Contact.RAIL, "the probe rider hops onto the rail")
	var tricks = sim.trick_controller
	var was_open := [false]
	# Each call sees the state the previous tick left.
	_ride(sim, field, 300, func(_tick: int, intent: RiderIntentScript):
		if pop:
			# Near the end, so the air clears the rail instead of landing back on it.
			intent.jump = not seen.left_rail and sim.body.global_transform.origin.x > rail_end_x - 3.0
		else:
			intent.steer = 1.0
		if seen.touched_water or sim.contact_phase == RiderSimScript.Contact.RAIL and not seen.left_rail:
			return
		seen.left_rail = true
		if sim.contact_phase == RiderSimScript.Contact.WATER:
			seen.touched_water = true
			return
		if tricks.opportunity_active and not was_open[0]:
			seen.airs_opened += 1
			seen.takeoff = String(tricks.takeoff.get("source", ""))
		was_open[0] = tricks.opportunity_active
		seen.spin = maxf(seen.spin, absf(tricks.spin_degrees)))
	seen.score = tricks.total_score
	rail.queue_free()
	return seen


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

## 7.5 m/s holds a board below the drag hump on a held beam reach, yet keeps it
## planing once it gets there. Full pumps (hold 0.45 s to reach the rig out,
## release to pull it in, once every 0.9 s) cross the hump and swing the rig
## well over; quick taps barely reach it out and do not.
func _test_pumping() -> void:
	var results := {}
	for style in ["none", "full", "taps"]:
		var field := WindField.new()
		field.base_speed_mps = 7.5
		field.prevailing_direction = Vector3.RIGHT
		field.gust_delta_mps = 0.0
		field.turbulence_limit_mps = 0.0
		field.waves.set_sea_state(0, 1200.0, true)
		field.waves.set_wind_direction(Vector3.RIGHT, 1200.0, true)
		var sim := _make_sim(field, 0.0)
		var tilt := [0.0, 0.0]
		# Settle, pump for 10 s, then coast for 10 s, holding the heading.
		_ride(sim, field, 1800, func(tick: int, intent: RiderIntentScript):
			var yaw: float = sim.body.global_transform.basis.get_euler().y
			intent.steer = clampf(wrapf(yaw, -PI, PI) * 1.5, -1.0, 1.0)
			var pumping := tick >= 600 and tick < 1200
			if style == "full":
				intent.pump = pumping and (tick - 600) % 54 < 27
			elif style == "taps":
				intent.pump = pumping and (tick - 600) % 12 < 2
			tilt[0] = minf(tilt[0], sim.stance.pump_tilt)
			tilt[1] = maxf(tilt[1], sim.stance.pump_tilt))
		results[style] = {"planing": sim.sailing_output.planing_factor, "travel": tilt[1] - tilt[0]}
		field.free()
	# WindSurfer counts the rider as planing from 0.6.
	_expect(float(results.none.planing) < 0.4, "7.5 m/s alone must not plane this reach (%.2f)" % results.none.planing)
	_expect(float(results.full.planing) > 0.9, "full pumps must reach and hold the plane (%.2f)" % results.full.planing)
	_expect(float(results.taps.planing) < 0.4, "quick taps must not plane (%.2f)" % results.taps.planing)
	_expect(float(results.full.travel) > deg_to_rad(25.0), "a full pump must swing the rig out and back over (%.0f°)" % rad_to_deg(results.full.travel))

## A 7.8 m² sail planing on a held beam reach in a steady 14 m/s is a handful
## but holdable. Pumping it loads the boom past what the rider's arms can pull
## against mid-stroke and catapults them.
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
		sim.kit = Kit.new(BoardTypes.DEFAULT_BOARD, 2)
		var wipeouts: Array[String] = []
		sim.event_emitted.connect(func(event_name: StringName, arguments: Array):
			if event_name == &"wipeout_started":
				wipeouts.append(String(arguments[0])))
		# Settle onto the plane for 10 s, then pump (or not) for 10 s.
		_ride(sim, field, 1200, func(tick: int, intent: RiderIntentScript):
			var yaw: float = sim.body.global_transform.basis.get_euler().y
			intent.steer = clampf(wrapf(yaw, -PI, PI) * 1.5, -1.0, 1.0)
			intent.pump = pumping and tick >= 600 and (tick - 600) % 54 < 27)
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
	var completed := [0]
	sim.event_emitted.connect(func(event_name: StringName, arguments: Array):
		if event_name == &"recovery_phase_changed":
			phases.append(String(arguments[0]))
		elif event_name == &"recovery_completed":
			completed[0] += 1
	)
	_ride(sim, field, 180, func(_tick: int, _intent: RiderIntentScript): pass)
	var before: Vector3 = sim.body.global_transform.origin
	# A rig-contact fall leaves its overload at the hold; the rider who climbs
	# back aboard must not start the next ride already strained.
	sim.rig_contact.overload_seconds = 0.4
	sim.rig_contact.fall_requested = true
	sim.begin_wipeout(Vector3(10.0, 0.0, 0.0), 420.0)
	_expect(sim.is_wiped_out and sim.recovery_phase == RiderSimScript.RecoveryPhase.CATAPULT, "a wipeout must start the catapult phase")
	_expect(sim.rig_contact.overload_seconds == 0.0 and not sim.rig_contact.fall_requested, "a wipeout releases the rig-contact overload")
	var recovery_seconds := RiderSimScript.CATAPULT_DURATION_SECONDS + RiderSimScript.TREADING_DURATION_SECONDS + RiderSimScript.CLIMB_DURATION_SECONDS
	_ride(sim, field, int(ceil(recovery_seconds * 60.0)) + 2, func(_tick: int, _intent: RiderIntentScript): pass)
	_expect(not sim.is_wiped_out, "recovery must finish automatically")
	_expect(phases == ["catapult", "treading", "climbing", "riding"], "recovery must pass every phase in order: %s" % [phases])
	_expect(completed[0] == 1, "a finished Recovery is announced as completed once")
	_expect(sim.body.global_transform.origin.distance_to(sim.spawn_transform.origin) > 1.0 and sim.body.global_transform.origin.distance_to(before) < 30.0, "recovery must happen where the board drifted, not at spawn")
	sim.begin_wipeout(Vector3(10.0, 0.0, 0.0), 420.0)
	sim.reset_to_spawn()
	_expect(completed[0] == 1 and not sim.is_wiped_out, "a reset during a wipeout aborts the Recovery rather than completing it")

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
	var strong: Array[Dictionary] = []
	var squall: Array[Dictionary] = []
	for area in Kit.SAIL_SIZES_M2:
		light.append(_sail_trial(area, 7.0, false, 0.0, 2400))
		strong.append(_sail_trial(area, 16.0, false, 0.0, 2400))
		squall.append(_sail_trial(area, 20.0, true, -40.0, 2400))
	sail_table = "7 m/s %.1f/%.1f/%.1f m/s, steady 16 m/s %.1f/%.1f/%.1f m/s, 20 m/s squall %d/%d/%d wipeouts" % [
		light[0].speed, light[1].speed, light[2].speed,
		strong[0].speed, strong[1].speed, strong[2].speed,
		squall[0].wipeouts, squall[1].wipeouts, squall[2].wipeouts,
	]
	# A32: overpowered, the rider eases the 7.8 and it gives up speed.
	_expect(maxf(strong[0].speed, strong[1].speed) >= strong[2].speed and strong[2].wipeouts == 0, "in a steady 16 m/s the 4.7 or 6.2 must be at least as fast as the overpowered 7.8, which stays holdable (%s)" % sail_table)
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
	sim.kit = Kit.new(BoardTypes.DEFAULT_BOARD, Kit.SAIL_SIZES_M2.find(area))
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

## Each board sails differently: the slalom is fastest flat out and planes
## earliest but turns widest and pops lowest; the wave board turns tightest;
## the freestyle board pops highest and spins fastest; the freeride sits in
## between.
func _test_board_quiver() -> void:
	var rows := {}
	for board in BoardTypes.BOARDS.size():
		var field := WindField.new()
		field.base_speed_mps = 11.0
		field.prevailing_direction = Vector3.RIGHT
		field.gust_delta_mps = 0.0
		field.turbulence_limit_mps = 0.0
		field.waves.set_sea_state(0, 1200.0, true)
		var sim := _make_sim(field, 0.0)
		sim.kit = Kit.new(board)
		var row := {"speed": 0.0, "yaw_rate": 0.0, "apex": 0.0}
		var base_height := 0.0
		# Jump once planed at 10 s, then reach on to a steady top speed at 30 s.
		_ride(sim, field, 1800, func(tick: int, intent: RiderIntentScript):
			var yaw: float = sim.body.global_transform.basis.get_euler().y
			intent.steer = clampf(wrapf(yaw, -PI, PI) * 1.5, -1.0, 1.0)
			if tick == 599:
				base_height = sim.body.global_transform.origin.y
			intent.jump = tick == 600
			if tick > 600 and tick < 780:
				row.apex = maxf(row.apex, sim.body.global_transform.origin.y - base_height))
		row.speed = _speed(sim)
		# Then a 2 s full-lock turn.
		_ride(sim, field, 120, func(_tick: int, intent: RiderIntentScript):
			intent.steer = 1.0
			row.yaw_rate = maxf(row.yaw_rate, absf(sim.yaw_rate_rps)))
		rows[board] = row
		field.free()
	var free: Dictionary = rows[BoardTypes.FREERIDE]
	var slalom: Dictionary = rows[BoardTypes.SLALOM]
	var wave: Dictionary = rows[BoardTypes.WAVE]
	var freestyle: Dictionary = rows[BoardTypes.FREESTYLE]
	board_table = "slalom/freeride/wave/freestyle %.1f/%.1f/%.1f/%.1f m/s, turn %.2f/%.2f/%.2f/%.2f rad/s, jump %.1f/%.1f/%.1f/%.1f m" % [
		slalom.speed, free.speed, wave.speed, freestyle.speed,
		slalom.yaw_rate, free.yaw_rate, wave.yaw_rate, freestyle.yaw_rate,
		slalom.apex, free.apex, wave.apex, freestyle.apex,
	]
	_expect(slalom.speed > free.speed * 1.05 and free.speed > wave.speed and wave.speed > freestyle.speed, "the slalom is fastest and the freestyle slowest flat out (%s)" % board_table)
	_expect(wave.yaw_rate > free.yaw_rate and free.yaw_rate > slalom.yaw_rate, "the wave board turns tightest and the slalom widest (%s)" % board_table)
	_expect(freestyle.apex > free.apex and wave.apex > free.apex and free.apex > slalom.apex, "freestyle and wave boards pop higher than the freeride, the slalom lower (%s)" % board_table)
	var freestyle_sim := RiderSimScript.new()
	freestyle_sim.kit = Kit.new(BoardTypes.FREESTYLE)
	_expect(freestyle_sim.trick_controller.rotation_scale > 1.2, "a freestyle board spins faster in the air")

func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
