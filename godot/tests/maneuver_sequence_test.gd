extends "res://tests/test_case.gd"

## ADR 0001: every change of sides runs one declared sequence, depower → carry
## → sheet in, and the sequence alone decides what the sail and the rider's
## hands carry. In a tack or gybe the rig flags while the rider walks in front
## of the mast, and they sheet in on the new boom only as far as they can
## hold. On main a 20 m/s tack sailed on through the carry with nobody on the
## boom and threw the rider over it once they took the full pull upright.

const RiderSimScript := preload("res://player/rider_sim.gd")
const RiderIntentScript := preload("res://player/rider_intent.gd")
const ManeuverSequenceScript := preload("res://physics/maneuver_sequence.gd")
const DT := 1.0 / 60.0

var failures: Array[String] = []
var _fields: Array[WindField] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_test_phase_order()
	_test_strong_wind_tack_exit()
	for field in _fields:
		field.queue_free()
	if failures.is_empty():
		print("PASS maneuver_sequence_test: a tack and a gybe run depower, carry and sheet in on both sides with the rig flagging and no boom load in the carry; 20 m/s tacks sheet in and sail away without a catapult")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)

func _test_phase_order() -> void:
	# [kind, degrees off the wind before, after]
	for turn in [["tack", 50.0, 60.0], ["gybe", 135.0, 80.0]]:
		for side in [1.0, -1.0]:
			# Its own wind, clear of earlier riders' wind shadows.
			var field := _steady_field(13.0)
			var sim := _sail_turn(field, turn, 1, side, 1.0, 8)
			var phases: Array[String] = []
			var carry_sheeting := 1.0
			var carry_hold := 1.0
			var kind := ""
			for tick in 10 * 60:
				sim.step(DT, _steer(sim, deg_to_rad(90.0 + side * float(turn[2])), 1.0))
				var name: String = ManeuverSequenceScript.PHASE_NAMES[sim.sequence.phase]
				if phases.is_empty() or phases[-1] != name:
					phases.append(name)
				if sim.sequence.phase == ManeuverSequenceScript.Phase.CARRY:
					carry_sheeting = minf(carry_sheeting, sim.sail_sheeting)
					carry_hold = minf(carry_hold, sim.boom_hold)
					kind = ManeuverSequenceScript.KIND_NAMES[sim.sequence.kind]
			_expect(phases == ["depower", "carry", "sheet in", "sailing"] and kind == turn[0], "a %s (side %+.0f) must run depower, carry, sheet in and sail on as a %s (phases %s, kind %s)" % [turn[0], side, turn[0], str(phases), kind])
			_expect(carry_sheeting < 0.05 and carry_hold < 0.05, "a %s (side %+.0f) must flag the rig with no boom load in the carry (sheeting %.2f, hold %.2f)" % [turn[0], side, carry_sheeting, carry_hold])

func _test_strong_wind_tack_exit() -> void:
	for realism in [0, 1]:
		for side in [1.0, -1.0]:
			for limit in [0.7, 1.0]:
				# Each rider gets its own wind: these steps never advance the
				# field's clock, so earlier riders' wind shadows would never fade
				# and the next rider would sail through their dirty air.
				var field := _steady_field(20.0)
				var sim := _sail_turn(field, ["tack", 50.0, 60.0], realism, side, limit, 8)
				var reasons: Array[String] = []
				sim.event_emitted.connect(func(event_name: StringName, arguments: Array) -> void:
					if event_name == &"wipeout_started":
						reasons.append("%s at route stage %d" % [arguments[0], sim.rig_contact.stage]))
				for tick in 10 * 60:
					sim.step(DT, _steer(sim, deg_to_rad(90.0 + side * 60.0), limit))
				var forward: float = (sim.body.velocity as Vector3).dot(-sim.body.global_transform.basis.z)
				_expect(reasons.is_empty() and sim.rig_contact.stage == 0 and forward > 6.0, "a 20 m/s tack (realism %d, side %+.0f, steer %.1f) must sheet in and sail away: wipeouts %s, route stage %d, %.1f m/s after 10 s" % [realism, side, limit, str(reasons), sim.rig_contact.stage, forward])

## A rider sailing `turn[1]`° off the wind for `seconds`, ready to turn.
func _sail_turn(field: WindField, turn: Array, realism: int, side: float, limit: float, seconds: int) -> RiderSim:
	var sim := RiderSimScript.new()
	sim.wind_field = field
	sim.kit = Kit.new(BoardTypes.DEFAULT_BOARD, Kit.DEFAULT_SAIL_SIZE, realism)
	# Prevailing wind +X: yaw 90° is head to wind.
	var start := deg_to_rad(90.0 - side * float(turn[1]))
	sim.spawn_transform = Transform3D(Basis(Vector3.UP, start), Vector3(45.0, WindSurfer.WATER_RIDE_HEIGHT, 30.0))
	sim.reset_to_spawn()
	sim.body.velocity = -sim.body.global_transform.basis.z * 6.0
	for tick in seconds * 60:
		sim.step(DT, _steer(sim, start, limit))
	return sim

## Steers the way a player does: held over until near the heading.
func _steer(sim: RiderSim, heading: float, limit: float) -> RiderIntent:
	var intent := RiderIntentScript.new()
	var yaw: float = sim.body.global_transform.basis.get_euler().y
	intent.steer = clampf(wrapf(yaw - heading, -PI, PI) * 3.0 + sim.yaw_rate_rps * 0.45, -limit, limit)
	return intent

func _steady_field(speed_mps: float) -> WindField:
	var field := WindField.new()
	root.add_child(field)
	_fields.append(field)
	field.set_physics_process(false)
	field._weather_target = {}
	field.simulation_time_seconds = 1200.0
	field.base_speed_mps = speed_mps
	field.prevailing_direction = Vector3.RIGHT
	field.gust_delta_mps = 0.0
	field.turbulence_limit_mps = 0.0
	field.waves.set_sea_state(1, 1200.0, true)
	field.waves.set_wind_direction(Vector3.RIGHT, 1200.0, true)
	return field

func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
