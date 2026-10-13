extends "res://tests/test_case.gd"

## The rider's secondary springs answer the board's motion: a carve leans the
## body into the turn and swings it past upright as the carve ends, a landing
## dips the body and rebounds, and tricks and recovery hand the body back to
## their own poses.

const SecondaryMotion := preload("res://player/rider_secondary_motion.gd")
const Stance := preload("res://physics/rider_stance.gd")
const DT := 1.0 / 60.0

var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_carve()
	_test_landing()
	_test_tricks_and_recovery()
	if _failures == 0:
		print("PASS rider_secondary_motion_test")
		quit(0)
	else:
		quit(1)


## Sails a 10 m/s circle turning to starboard for two seconds, then straight.
func _test_carve() -> void:
	var motion := SecondaryMotion.new()
	var frame := Stance.Frame.new()
	var heading := 0.0
	var position := Vector3.ZERO
	var deepest := 0.0
	for tick in 120:
		heading -= 1.0 * DT
		position += Vector3(-sin(heading), 0.0, -cos(heading)) * 10.0 * DT
		motion.step(Transform3D(Basis(Vector3.UP, heading), position), frame, DT)
		deepest = maxf(deepest, motion.lean)
	_check(deepest > deg_to_rad(6.0) and deepest <= SecondaryMotion.LEAN_LIMIT + 0.001, "a starboard carve leans the body into the turn (%.1f deg)" % rad_to_deg(deepest))
	var overshoot := 0.0
	for tick in 90:
		position += Vector3(-sin(heading), 0.0, -cos(heading)) * 10.0 * DT
		motion.step(Transform3D(Basis(Vector3.UP, heading), position), frame, DT)
		overshoot = minf(overshoot, motion.lean)
	_check(overshoot < -deg_to_rad(0.5), "leaving the carve swings the body past upright (%.1f deg)" % rad_to_deg(overshoot))
	for tick in 240:
		position += Vector3(0.0, 0.0, -10.0 * DT)
		motion.step(Transform3D(Basis(Vector3.UP, heading), position), frame, DT)
	_check(absf(motion.lean) < deg_to_rad(0.3), "sailing straight settles the lean")


## Falls at 5 m/s onto the water and stops within a tenth of a second.
func _test_landing() -> void:
	var motion := SecondaryMotion.new()
	var frame := Stance.Frame.new()
	var position := Vector3(0.0, 2.0, 0.0)
	for tick in 20:
		position.y -= 5.0 * DT
		motion.step(Transform3D(Basis.IDENTITY, position), frame, DT)
	var lowest := 0.0
	var highest := 0.0
	for tick in 90:
		motion.step(Transform3D(Basis.IDENTITY, position), frame, DT)
		lowest = minf(lowest, motion.heave)
		if lowest < -0.02:
			highest = maxf(highest, motion.heave)
	_check(lowest < -0.03 and lowest >= SecondaryMotion.HEAVE_MIN, "a landing dips the body (%.3f m)" % lowest)
	_check(highest > 0.004, "the body rebounds past rest after the dip (%.3f m)" % highest)


func _test_tricks_and_recovery() -> void:
	var motion := SecondaryMotion.new()
	var frame := Stance.Frame.new()
	for tick in 30:
		motion.step(Transform3D.IDENTITY, frame, DT)
	_check(is_equal_approx(motion.weight, 1.0), "riding shows the body springs")
	frame.trick_active = true
	for tick in 30:
		motion.step(Transform3D.IDENTITY, frame, DT)
	_check(is_zero_approx(motion.weight) and motion.body_offset(Vector3.ZERO).is_equal_approx(Transform3D.IDENTITY), "a trick owns the body")
	frame.trick_active = false
	frame.recovery_phase = &"treading"
	for tick in 120:
		motion.step(Transform3D.IDENTITY, frame, DT)
	_check(is_zero_approx(motion.weight) and motion.exertion > 0.5, "treading water hands the body over and winds the rider")


func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures += 1
		push_error("FAIL rider_secondary_motion_test: " + message)
