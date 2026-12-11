class_name RiderSecondaryMotion
extends RefCounted

## Presentation-only springs layered on the stance, driven by how the board
## moves: the body leans into a carve and swings past upright as it ends, dips
## and rebounds on a landing, the torso lags surges and stops, and the chest
## breathes faster after effort. Nothing here reaches the simulation, and the
## rider presentation keeps hands and feet on their contacts while the body moves.

const RiderStanceScript := preload("res://physics/rider_stance.gd")

## Lean into a carve: fraction of the balance angle atan(a / g), its limit and
## spring (rad/s, damping ratio). Under-damped, so it overshoots on exit.
const CARVE_LEAN_GAIN := 0.55
const CARVE_LEAN_MAX := deg_to_rad(11.0)
## Hard limit, leaving room for the swing past the target.
const LEAN_LIMIT := deg_to_rad(15.0)
const LEAN_OMEGA := 6.5
const LEAN_DAMPING := 0.42
## Landing dip: the board's sudden loss of downward speed (m/s) sends the body
## down at this fraction of it, and the spring brings it back past rest.
const HEAVE_IMPULSE := 0.13
const HEAVE_OMEGA := 10.0
const HEAVE_DAMPING := 0.34
const HEAVE_MIN := -0.12
const HEAVE_MAX := 0.05
## Torso lag at the waist: forward surges tip it back, stops and landings fold
## it forward, sideways jolts swing it out.
const TORSO_OMEGA := 9.0
const TORSO_DAMPING := 0.36
const TORSO_SURGE_GAIN := 1.3
## Forward fold (rad/s) per m/s of landing.
const TORSO_LANDING_IMPULSE := 0.07
const TORSO_SIDE_GAIN := 0.9
const TORSO_MAX := deg_to_rad(10.0)
## Breathing: rate (Hz) at rest and spent, and chest lift (rad).
const BREATH_REST_HZ := 0.26
const BREATH_SPENT_HZ := 0.62
const BREATH_LIFT := deg_to_rad(1.4)
## Accelerations above this are teleports or contact snaps, not motion. A
## landing arrives as a change of speed instead (MAX_IMPULSE).
const MAX_ACCELERATION := 40.0
const MAX_IMPULSE := 8.0
const TELEPORT_METRES := 3.0
## Reduced motion keeps this much of every layer.
const REDUCED_MOTION_SCALE := 0.4

## Scales all secondary motion layers down when reduced motion is enabled.
var reduced_motion := false
## Blend weight in 0..1 for carve lean and torso lag (0 during tricks and recovery).
var weight := 0.0
## Blend weight in 0..1 for the vertical landing dip (0 only during recovery).
var heave_weight := 0.0
## Roll into the turn in radians about the board's forward axis (+ leans to starboard, +X).
var lean := 0.0
## Angular velocity of the carve lean spring in rad/s.
var lean_rate := 0.0
## Vertical body offset in metres.
var heave := 0.0
## Vertical velocity of the landing dip spring in m/s.
var heave_rate := 0.0
## Torso pitch (x, + tips back) and roll (y, + tips to port, -X) in board axes.
var torso := Vector2.ZERO
## Angular velocity of the torso pitch and roll springs in rad/s.
var torso_rate := Vector2.ZERO
## Smoothed effort level in 0..1 that quickens breathing and decays over several seconds.
var exertion := 0.0
## Normalized breathing cycle phase in the 0 to 1 range.
var breath_phase := 0.0
## Smoothed board-local acceleration in m/s^2, excluding gravity.
var acceleration := Vector3.ZERO

# This tick's change of board-local velocity (m/s).
var _impulse := Vector3.ZERO
var _last_position := Vector3.ZERO
var _last_velocity := Vector3.ZERO
var _history := 0


## Forgets tracked board motion and zeroes all spring states after a reset or respawn.
func reset() -> void:
	_history = 0
	acceleration = Vector3.ZERO
	lean = 0.0
	lean_rate = 0.0
	heave = 0.0
	heave_rate = 0.0
	torso = Vector2.ZERO
	torso_rate = Vector2.ZERO


## Advances every spring one tick from the board's transform and the stance frame.
func step(board: Transform3D, frame: RiderStanceScript.Frame, delta: float) -> void:
	if delta <= 0.0:
		return
	_track_board(board, delta)
	var riding := frame.recovery_phase == &"riding"
	var target_weight := 1.0 if riding and not frame.trick_active else 0.0
	weight = move_toward(weight, target_weight, delta / 0.18)
	# The landing dip shows as a trick lands, and only recovery hands it over.
	heave_weight = move_toward(heave_weight, 1.0 if riding else 0.0, delta / 0.18)
	# Lean into the turn: centripetal acceleration points at its centre.
	var lean_target := clampf(atan2(acceleration.x, GameConfig.GRAVITY) * CARVE_LEAN_GAIN, -CARVE_LEAN_MAX, CARVE_LEAN_MAX) if riding else 0.0
	var lean_step := _spring(lean, lean_rate, lean_target, LEAN_OMEGA, LEAN_DAMPING, 0.0, delta)
	lean = clampf(lean_step.x, -LEAN_LIMIT, LEAN_LIMIT)
	lean_rate = lean_step.y
	# The body is a mass on the legs: when the board stops falling, the body
	# keeps going down and the legs fold, then spring it back up.
	var landing := maxf(_impulse.y, 0.0) if riding else 0.0
	heave_rate -= landing * HEAVE_IMPULSE
	torso_rate.x -= landing * TORSO_LANDING_IMPULSE
	var heave_step := _spring(heave, heave_rate, 0.0, HEAVE_OMEGA, HEAVE_DAMPING, 0.0, delta)
	heave = clampf(heave_step.x, HEAVE_MIN, HEAVE_MAX)
	heave_rate = heave_step.y if heave == heave_step.x else 0.0
	var pitch_force := -acceleration.z * TORSO_SURGE_GAIN if riding else 0.0
	# A jolt to starboard leaves the torso behind, to port.
	var roll_force := acceleration.x * TORSO_SIDE_GAIN if riding else 0.0
	var pitch_step := _spring(torso.x, torso_rate.x, 0.0, TORSO_OMEGA, TORSO_DAMPING, pitch_force, delta)
	var roll_step := _spring(torso.y, torso_rate.y, 0.0, TORSO_OMEGA, TORSO_DAMPING, roll_force, delta)
	torso = Vector2(clampf(pitch_step.x, -TORSO_MAX, TORSO_MAX), clampf(roll_step.x, -TORSO_MAX, TORSO_MAX))
	torso_rate = Vector2(pitch_step.y, roll_step.y)
	# Pumping and recovering wind the rider, and planing hard keeps them working.
	var effort := 0.0
	if frame.recovery_phase in [&"treading", &"climbing"]:
		effort = 1.0
	elif absf(frame.pump_stroke) > 0.05:
		effort = 1.0
	else:
		effort = frame.planing_factor * clampf(frame.sail_force_n / 900.0, 0.0, 1.0) * 0.5
	exertion = lerpf(exertion, effort, 1.0 - exp(-delta / (0.8 if effort > exertion else 7.0)))
	breath_phase = fmod(breath_phase + delta * lerpf(BREATH_REST_HZ, BREATH_SPENT_HZ, exertion), 1.0)


## Returns the body offset in board space: a roll about the feet plus heave,
## scaled down by `limit` when the arms cannot follow it.
func body_offset(pivot: Vector3, limit := 1.0) -> Transform3D:
	var scale := _scale() * limit
	var roll := Basis(Vector3.FORWARD, lean * scale * weight)
	var offset := Transform3D(roll, pivot - roll * pivot)
	offset.origin.y += heave * scale * heave_weight
	return offset


## Returns the waist torso rotation in board space.
func torso_rotation() -> Basis:
	var scale := _scale() * weight
	return Basis(Vector3.RIGHT, torso.x * scale) * Basis(Vector3.FORWARD, -torso.y * scale)


## Returns the chest lift angle in radians for this tick. Breathing continues
## through tricks.
func breath() -> float:
	return sin(breath_phase * TAU) * BREATH_LIFT * (1.0 + exertion) * _scale()


func _scale() -> float:
	return REDUCED_MOTION_SCALE if reduced_motion else 1.0


func _track_board(board: Transform3D, delta: float) -> void:
	var position := board.origin
	if _history > 0 and position.distance_to(_last_position) > TELEPORT_METRES:
		reset()
	var velocity := (position - _last_position) / delta if _history > 0 else Vector3.ZERO
	_impulse = Vector3.ZERO
	if _history > 1:
		var change := board.basis.orthonormalized().inverse() * (velocity - _last_velocity)
		_impulse = change.limit_length(MAX_IMPULSE)
		var local := (change / delta).limit_length(MAX_ACCELERATION)
		acceleration = acceleration.lerp(local, 1.0 - exp(-delta / 0.05))
	_last_velocity = velocity
	_last_position = position
	_history = mini(_history + 1, 2)


# One semi-implicit step of a damped spring pulled toward target and pushed by
# force (per unit mass). Returns the new value and rate.
static func _spring(value: float, rate: float, target: float, omega: float, damping: float, force: float, delta: float) -> Vector2:
	var steps := maxi(1, ceili(delta * omega / 0.2))
	var dt := delta / steps
	for step in steps:
		var acceleration_now := -omega * omega * (value - target) - 2.0 * damping * omega * rate + force
		rate += acceleration_now * dt
		value += rate * dt
	return Vector2(value, rate)
