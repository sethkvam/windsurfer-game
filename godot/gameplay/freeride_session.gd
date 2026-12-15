class_name FreerideSession
extends RefCounted

## One Freeride session's figures, kept the way a GPS watch keeps them:
## distance sailed, top speed, the longest unbroken time on the plane and
## session time. The owner feeds each telemetry observation, advances the clock
## by each frame's delta with whether the game is paused, and reports every
## reset of the rider. Paused time, Recovery and the jump a reset makes count
## towards none of the figures.
##
## Distance is speed over sailing time rather than the change in position, so
## a reset's teleport adds nothing. A wipeout or reset ends a run on the plane;
## a pause only stops its clock. Planing uses the rider presentation's
## hysteresis, and a jump holds the planing state until touchdown.

## Metres sailed while riding.
var distance_m := 0.0
## Fastest board speed observed while riding, in m/s.
var top_speed_mps := 0.0
## Longest unbroken time on the plane, in seconds.
var longest_plane_seconds := 0.0
## Riding time, in seconds.
var session_seconds := 0.0

var _speed_mps := 0.0
var _planing := false
var _plane_seconds := 0.0
var _recovering := false


## Starts a fresh session with every figure at zero.
func reset() -> void:
	distance_m = 0.0
	top_speed_mps = 0.0
	longest_plane_seconds = 0.0
	session_seconds = 0.0
	observe_reset()


## Takes the rider's latest canonical telemetry observation.
func observe_telemetry(sample: Dictionary) -> void:
	var speed := float(sample.get("speed_mps", 0.0))
	_speed_mps = speed if is_finite(speed) and speed > 0.0 else 0.0
	var recovery_phase := str(sample.get("recovery_phase", ""))
	_recovering = bool(sample.get("wiped_out", false)) or recovery_phase not in ["", "riding"]
	if _recovering:
		_end_plane_run()
		return
	if not bool(sample.get("airborne", false)):
		var planing_factor := float(sample.get("planing_factor", 0.0))
		if planing_factor >= WindSurfer.PLANING_ENTER_FACTOR:
			_planing = true
		elif planing_factor <= WindSurfer.PLANING_EXIT_FACTOR:
			_end_plane_run()
	top_speed_mps = maxf(top_speed_mps, _speed_mps)


## Advances the session clock by delta seconds at the last observed speed.
## Nothing counts while paused or during Recovery.
func advance(delta: float, paused: bool = false) -> void:
	if paused or _recovering or not is_finite(delta) or delta <= 0.0:
		return
	session_seconds += delta
	distance_m += _speed_mps * delta
	if _planing:
		_plane_seconds += delta
		longest_plane_seconds = maxf(longest_plane_seconds, _plane_seconds)


## The rider was put back at the start (R, or an activity restart): the jump
## adds no distance and ends any run on the plane.
func observe_reset() -> void:
	_speed_mps = 0.0
	_recovering = false
	_end_plane_run()


## Returns the four figures in base units.
func summary() -> Dictionary:
	return {
		"distance_m": distance_m,
		"top_speed_mps": top_speed_mps,
		"longest_plane_seconds": longest_plane_seconds,
		"session_seconds": session_seconds,
	}


func _end_plane_run() -> void:
	_planing = false
	_plane_seconds = 0.0
