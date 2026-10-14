extends "res://tests/test_case.gd"

## Harness lines: a planing rider hooks in, the lines carry the load so they
## hold more power, a gust is harder to escape hooked in, and hanging from the
## lines bends the arms so the skinned palms stay on the boom (A30).

const RiderSimScript := preload("res://player/rider_sim.gd")
const RiderIntentScript := preload("res://player/rider_intent.gd")
const DT := 1.0 / 60.0

var _failures: Array[String] = []
var _summary: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_hooks_in_and_out()
	_test_squall_trade_off()
	await _test_palms_stay_on_the_boom()
	if _failures.is_empty():
		print("PASS harness_test: %s" % "; ".join(_summary))
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


## Settled on the plane the rider hooks in and the lines take the load; a tack,
## a pump or dropping off the plane unhooks them.
func _test_hooks_in_and_out() -> void:
	var field := _field(12.0, false)
	var sim := _sim(field, 6.2, true)
	var events: Array[bool] = []
	var hooked_at := {"seconds": -1.0}
	sim.event_emitted.connect(func(event_name: StringName, arguments: Array) -> void:
		if event_name == &"harness_hooked":
			events.append(bool(arguments[0]))
			if bool(arguments[0]) and hooked_at.seconds < 0.0:
				hooked_at.seconds = field.simulation_time_seconds - 1200.0)
	_ride(sim, field, 900, func(_tick: int, intent: RiderIntentScript) -> void:
		_hold_heading(sim, intent, 0.0))
	_expect(sim.hooked_in and is_equal_approx(sim.harness_load, 1.0) and events == [true], "a planing rider hooks in and the lines take the load (%s)" % [events])
	_summary.append("hooks in %.1f s after starting from rest" % hooked_at.seconds)
	# Reaching out for a pump needs the arms: unhook.
	_ride(sim, field, 30, func(_tick: int, intent: RiderIntentScript) -> void:
		_hold_heading(sim, intent, 0.0)
		intent.pump = true)
	_expect(not sim.hooked_in and events.back() == false, "pumping unhooks the rider")
	_ride(sim, field, 300, func(_tick: int, intent: RiderIntentScript) -> void:
		_hold_heading(sim, intent, 0.0))
	_expect(sim.hooked_in, "the rider hooks back in once settled again")
	# Heading up into a tack unhooks before the turn.
	var turn := {"ticks": 0, "hooked": 0}
	_ride(sim, field, 240, func(_tick: int, intent: RiderIntentScript) -> void:
		intent.steer = -1.0
		if sim.maneuver != RiderSimScript.Maneuver.NONE:
			turn.ticks += 1
			turn.hooked += int(sim.hooked_in))
	_expect(turn.ticks > 0 and turn.hooked == 0, "a tack is sailed unhooked (%d tacking ticks, %d hooked)" % [turn.ticks, turn.hooked])
	field.free()


## In a squall the harness lets a rider on the right sail hold more power and
## cover more water without more wipeouts; on an overpowered sail the gusts
## catapult a hooked-in rider more often.
func _test_squall_trade_off() -> void:
	var right := {}
	var over := {}
	for harness in [false, true]:
		right[harness] = _squall_run(6.2, harness)
		over[harness] = _squall_run(7.8, harness)
	_summary.append("16 m/s squall 6.2 m² %.1f→%.1f m/s (wipeouts %d→%d), 7.8 m² catapults %d→%d" % [right[false].progress, right[true].progress, right[false].wipeouts, right[true].wipeouts, over[false].wipeouts, over[true].wipeouts])
	_expect(right[true].progress > right[false].progress * 1.05 and right[true].wipeouts <= right[false].wipeouts, "the harness lets a rider on the right sail go faster without more wipeouts (%s)" % _summary.back())
	_expect(over[true].wipeouts > over[false].wipeouts, "hooked into an overpowered sail, gusts catapult the rider more often (%s)" % _summary.back())


func _squall_run(area: float, harness: bool) -> Dictionary:
	var field := _field(16.0, true)
	var sim := _sim(field, area, harness)
	var result := {"wipeouts": 0, "progress": 0.0}
	sim.event_emitted.connect(func(event_name: StringName, _arguments: Array) -> void:
		if event_name == &"wipeout_started":
			result.wipeouts += 1)
	var start: Vector3 = sim.body.global_transform.origin
	var ticks := 5400
	_ride(sim, field, ticks, func(_tick: int, intent: RiderIntentScript) -> void:
		_hold_heading(sim, intent, 0.0))
	var travelled: Vector3 = sim.body.global_transform.origin - start
	result.progress = Vector2(travelled.x, travelled.z).length() / (ticks * DT)
	field.free()
	return result


## A30: the skinned arm is about 0.15 m shorter than the stance's arm, so a
## rider hanging at full reach in strong wind holds the boom with palms
## several centimetres off it. Hooked in, the arms bend and the palms meet it.
func _test_palms_stay_on_the_boom() -> void:
	var gaps := {}
	for hooked in [false, true]:
		gaps[hooked] = await _palm_gap(hooked)
	_summary.append("16 m/s palm gap %.1f cm unhooked, %.1f cm hooked" % [gaps[false] * 100.0, gaps[true] * 100.0])
	_expect(gaps[true] < 0.03 and gaps[true] < gaps[false] * 0.5, "hooked-in palms sit on the boom (%s)" % _summary.back())


func _palm_gap(hooked: bool) -> float:
	var field := _field(16.0, false)
	root.add_child(field)
	field.set_physics_process(false)
	var surfer := WindSurfer.new()
	surfer.configure(field)
	surfer.reads_local_input = false
	root.add_child(surfer)
	surfer.set_physics_process(false)
	await process_frame
	surfer.sim.harness_enabled = hooked
	surfer.sim.spawn_transform = Transform3D(Basis.IDENTITY, Vector3(40.0, 0.0, 30.0))
	surfer.sim.reset_to_spawn()
	var intent := RiderIntentScript.new()
	var total := 0.0
	var count := 0
	for tick in 900:
		intent.clear()
		_hold_heading(surfer.sim, intent, 0.0)
		field.simulation_time_seconds += DT
		surfer.sim.step(DT, intent)
		if tick < 600:
			continue
		for side in ["Left", "Right"]:
			if surfer.sim.stance.hand_gripping.get(side, false):
				total += _skinned_palm_gap(surfer.presentation, side)
				count += 1
	surfer.queue_free()
	field.queue_free()
	await process_frame
	return total / maxf(count, 1.0)


## Distance from the skinned hand's palm (its bone plus the grip offset the
## presentation solves to) to the grip the stance holds.
func _skinned_palm_gap(presentation: RiderPresentation, side: String) -> float:
	var skeleton: Skeleton3D = presentation.get("_skeleton")
	for limb in presentation.get("_skeleton_limbs"):
		if limb.key == side + "Elbow":
			var hand := skeleton.global_transform * skeleton.get_bone_global_pose(int(limb.bones[2]))
			return (hand * (limb.grip_local as Vector3)).distance_to(presentation.to_global(presentation.stance.hand_positions[side]))
	return 0.0


func _field(wind: float, squall: bool) -> WindField:
	var field := WindField.new()
	field.base_speed_mps = wind
	field.prevailing_direction = Vector3.RIGHT
	field.gust_delta_mps = wind * 0.6 if squall else 0.0
	field.gust_period_seconds = 4.5
	field.turbulence_limit_mps = 4.0 if squall else 0.0
	field.waves.set_sea_state(1, 1200.0, true)
	field.waves.set_wind_direction(Vector3.RIGHT, 1200.0, true)
	field.simulation_time_seconds = 1200.0
	return field


## A rider on a beam reach (wind toward +X, heading -Z).
func _sim(field: WindField, area: float, harness: bool) -> RiderSimScript:
	var sim := RiderSimScript.new()
	sim.wind_field = field
	sim.kit = Kit.new(BoardTypes.DEFAULT_BOARD, Kit.SAIL_SIZES_M2.find(area))
	sim.harness_enabled = harness
	sim.spawn_transform = Transform3D(Basis.IDENTITY, Vector3(40.0, 0.0, 30.0))
	sim.reset_to_spawn()
	return sim


func _hold_heading(sim: RiderSimScript, intent: RiderIntentScript, heading: float) -> void:
	var yaw: float = sim.body.global_transform.basis.get_euler().y
	intent.steer = clampf(-wrapf(heading - yaw, -PI, PI) * 1.5, -1.0, 1.0)


func _ride(sim: RiderSimScript, field: WindField, ticks: int, script: Callable) -> void:
	var intent := RiderIntentScript.new()
	for tick in ticks:
		intent.clear()
		script.call(tick, intent)
		field.simulation_time_seconds += DT
		sim.step(DT, intent)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
