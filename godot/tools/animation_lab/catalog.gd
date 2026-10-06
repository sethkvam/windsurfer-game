extends RefCounted

## Supplied-state scenarios, not controller/physics trials. Use the production
## frame contract, trick rates and recovery durations so every pose is real.
const Presentation := preload("res://player/rider_presentation.gd")
const Tricks := preload("res://player/trick_controller.gd")
const Sim := preload("res://player/rider_sim.gd")
const FPS := 60
const DT := 1.0 / FPS
## A grab clip lets go this many ticks before touchdown (2.65 s), and gameplay
## drops the pose when the grab is released: in `trick_trial` the pose ends one
## (port) or two (starboard) ticks before the board lands.
const GRAB_RELEASE_TICKS := 2

static func clips() -> Array[Dictionary]:
	return [
		{"id": "reach", "name": "Easy reach", "group": "SAILING", "kind": "reach", "duration": 4.0},
		{"id": "planing", "name": "Powered planing", "group": "SAILING", "kind": "planing", "duration": 4.0},
		{"id": "waves", "name": "Chop absorption", "group": "SAILING", "kind": "waves", "duration": 4.0},
		{"id": "tack_port", "name": "Tack · port", "group": "TRANSFERS", "kind": "tack", "side": 1.0, "duration": 5.5},
		{"id": "tack_starboard", "name": "Tack · starboard", "group": "TRANSFERS", "kind": "tack", "side": -1.0, "duration": 5.5},
		{"id": "gybe_port", "name": "Gybe · port", "group": "TRANSFERS", "kind": "gybe", "side": 1.0, "duration": 4.5},
		{"id": "gybe_starboard", "name": "Gybe · starboard", "group": "TRANSFERS", "kind": "gybe", "side": -1.0, "duration": 4.5},
		{"id": "reversal", "name": "Cancelled tack", "group": "TRANSFERS", "kind": "reversal", "duration": 5.5},
		{"id": "jump", "name": "Jump + landing", "group": "AIR & TRICKS", "kind": "air", "pose": "Airborne", "duration": 4.2},
		{"id": "spin_180", "name": "180° spin", "group": "AIR & TRICKS", "kind": "air", "spin": 180.0, "pose": "Airborne", "duration": 4.2},
		{"id": "spin_360", "name": "360° spin", "group": "AIR & TRICKS", "kind": "air", "spin": 360.0, "pose": "Airborne", "duration": 4.2},
		{"id": "spin_720", "name": "720° spin", "group": "AIR & TRICKS", "kind": "air", "spin": 720.0, "pose": "Airborne", "duration": 4.2},
		{"id": "front_flip", "name": "Forward loop", "group": "AIR & TRICKS", "kind": "air", "flip": 360.0, "pose": "Airborne", "duration": 4.2},
		{"id": "back_flip", "name": "Backward loop", "group": "AIR & TRICKS", "kind": "air", "flip": -360.0, "pose": "Airborne", "duration": 4.2},
		{"id": "sail_grab", "name": "Sail Grab", "group": "AIR & TRICKS", "kind": "air", "pose": "Sail Grab", "duration": 4.2},
		{"id": "fin_reach", "name": "Fin Reach", "group": "AIR & TRICKS", "kind": "air", "pose": "Fin Reach", "duration": 4.2},
		{"id": "rig_transfer", "name": "Rig Transfer", "group": "AIR & TRICKS", "kind": "air", "pose": "Rig Transfer", "duration": 4.2},
		{"id": "storm_orbit", "name": "Storm Orbit", "group": "AIR & TRICKS", "kind": "air", "pose": "Storm Orbit", "duration": 4.2},
		{"id": "grind", "name": "Centered carve", "group": "RAILS", "kind": "grind", "balance": 0.0, "pose": "Grind", "duration": 4.0},
		{"id": "nose", "name": "Nose balance", "group": "RAILS", "kind": "grind", "balance": 0.7, "pose": "Grind", "duration": 4.0},
		{"id": "tail", "name": "Tail balance", "group": "RAILS", "kind": "grind", "balance": -0.7, "pose": "Grind", "duration": 4.0},
		{"id": "recovery_port", "name": "Wipeout · port", "group": "RECOVERY", "kind": "recovery", "side": -1.0, "duration": 6.3},
		{"id": "recovery_starboard", "name": "Wipeout · starboard", "group": "RECOVERY", "kind": "recovery", "side": 1.0, "duration": 6.3},
		{"id": "pumping", "name": "Pumping", "group": "SAILING", "kind": "pumping", "duration": 4.0},
	]

static func phases(clip: Dictionary) -> Array:
	match clip.kind:
		"air": return [[0.0, "Approach"], [0.65, "Launch"], [0.9, "Express"], [2.65, "Land"], [3.0, "Settle"]]
		"tack", "gybe", "reversal":
			return [[0.0, "Approach"], [0.65, "Turn"], [1.5, "Transfer"], [float(clip.duration) - 1.5, "Settle"]]
		"recovery":
			var tread := 0.65 + Sim.CATAPULT_DURATION_SECONDS
			var climb := tread + Sim.TREADING_DURATION_SECONDS
			return [[0.0, "Sailing"], [0.65, "Catapult"], [tread, "Tread"], [climb, "Climb"], [climb + Sim.CLIMB_DURATION_SECONDS, "Regrip"]]
		"grind": return [[0.0, "Approach"], [0.65, "Acquire"], [1.1, "Balance"], [2.85, "Release"], [3.2, "Settle"]]
		_: return [[0.0, "Settle"], [0.65, "Ride"]]

## One representative tick per phase: its midpoint.
static func phase_ticks(clip: Dictionary) -> Array:
	var list := phases(clip)
	var ticks := []
	for index in list.size():
		var end := float(list[index + 1][0]) if index + 1 < list.size() else float(clip.duration)
		ticks.append(roundi((float(list[index][0]) + end) * 0.5 * FPS))
	return ticks

## Motions without their own direction can be staged on either tack. Port puts
## the sail to +X (positive sail angle), as gameplay does on a port reach.
static func on_tack(clip: Dictionary, side: float) -> Dictionary:
	if clip.has("side"):
		return clip
	var staged := clip.duplicate()
	staged.side = side
	return staged

static func phase_at(clip: Dictionary, seconds: float) -> String:
	var result := ""
	for phase in phases(clip):
		if seconds >= float(phase[0]):
			result = phase[1]
	return result

static func sample(clip: Dictionary, seconds: float) -> Dictionary:
	var t := maxf(seconds, 0.0)
	var f := Presentation.Frame.new()
	var side: float = clip.get("side", 1.0)
	f.sail_rotation_angle = 0.66 * side
	f.true_wind = Vector3.RIGHT * 11.0
	f.apparent_wind = Vector3.RIGHT * 9.0
	f.sail_force_n = 500.0
	f.sail_force_world = Vector3(-side * 500.0, 0.0, -100.0)
	f.sheet_tension = 0.7
	f.rider_hang_rad = side * 0.2
	f.planing_factor = 0.35
	f.heel_angle = -side * 0.04
	var height := 0.0
	match clip.kind:
		"planing":
			f.planing_factor = 1.0
			f.rider_hang_rad = 0.58 * side
			f.sail_force_n = 1050.0
			f.forward_acceleration = sin(t * 1.5) * 2.0
		"pumping":
			# One full pump a second at the sim's light-air speeds: hold to reach
			# the rig out, release to pull it in, then it settles back to trim.
			var reach := Sim.PUMP_REACH_SECONDS
			var pull := Sim.PUMP_PULL_SECONDS
			var cycle := fmod(t - 0.65, 1.0) if t >= 0.65 else -1.0
			var position := 0.0
			if cycle >= 0.0 and cycle < reach:
				position = -cycle / reach
			elif cycle >= reach and cycle < reach + pull:
				position = -1.0 + 2.0 * (cycle - reach) / pull
			elif cycle >= reach + pull:
				position = maxf(1.0 - (cycle - reach - pull) / Sim.PUMP_SETTLE_SECONDS, 0.0)
			f.pump_stroke = maxf(position, 0.0)
			f.pump_tilt_rad = position * Sim.PUMP_TILT_RAD
			f.sail_rotation_angle = side * (0.66 - f.pump_stroke * Sim.PUMP_SWING_RAD)
			f.forward_acceleration = f.pump_stroke * 3.0
		"waves":
			f.water_pitch = sin(t * TAU * 0.65) * 0.18
			f.water_pitch_rate = cos(t * TAU * 0.65) * 0.18 * TAU * 0.65
			f.water_acceleration = maxf(0.0, sin(t * TAU * 0.65)) * 7.0
			height = sin(t * TAU * 0.65) * 0.16
		"tack", "gybe", "reversal":
			var end := float(clip.duration) - 1.5
			var p := clampf(inverse_lerp(0.65, end, t), 0.0, 1.0)
			if clip.kind == "reversal":
				p = sin(p * PI) * 0.75
			f.maneuver_progress = p
			f.maneuver_start_wind_side = -side
			if t >= 0.65 and t < end:
				f.maneuver = &"gybe" if clip.kind == "gybe" else &"tack"
			f.sail_rotation_angle = side * 0.66 * lerpf(1.0, -1.0, smoothstep(0.14, 0.86, p))
			f.steering = side * sin(p * PI) * 0.6
			f.rider_hang_rad = signf(f.sail_rotation_angle) * 0.2 * (1.0 - sin(p * PI))
		"air":
			var airtime := clampf(t - 0.65, 0.0, 2.0)
			var p := airtime / 2.0
			height = 1.7 * 4.0 * p * (1.0 - p)
			f.trick_active = t >= 0.65 and t < 2.65
			if f.trick_active:
				var spin: float = clip.get("spin", 0.0)
				var flip: float = clip.get("flip", 0.0)
				f.trick_rotation = Vector3(
					deg_to_rad(signf(flip) * minf(absf(flip), airtime * Tricks.FLIP_RATE_DEGREES)),
					deg_to_rad(signf(spin) * minf(absf(spin), airtime * Tricks.SPIN_RATE_DEGREES)), 0.0)
				if t >= 0.9:
					if clip.pose == "Storm Orbit":
						f.signature_active = true
						var orbit := clampf((t - 0.9) / Tricks.SIGNATURE_DURATION_SECONDS, 0.0, 1.0)
						f.trick_rotation = Vector3(orbit * TAU, orbit * TAU * 1.25, sin(orbit * PI) * 0.22)
					elif clip.pose != "Airborne" and t < 2.65 - (GRAB_RELEASE_TICKS + 0.5) * DT:
						f.current_grab = clip.pose
			if t >= 2.65:
				f.landing_compression = exp(-(t - 2.65) * 8.0)
		"grind":
			f.trick_active = t >= 0.65 and t < 2.85
			f.grinding = f.trick_active
			f.grind_balance = float(clip.balance) * smoothstep(0.65, 1.1, t)
			height = 0.56 * smoothstep(0.45, 0.65, t) * (1.0 - smoothstep(2.85, 3.15, t))
		"recovery":
			var start := 0.65
			for spec in [[&"catapult", Sim.CATAPULT_DURATION_SECONDS], [&"treading", Sim.TREADING_DURATION_SECONDS], [&"climbing", Sim.CLIMB_DURATION_SECONDS]]:
				var duration: float = spec[1]
				if t >= start and t < start + duration:
					f.recovery_phase = spec[0]
					f.recovery_elapsed_seconds = t - start
					f.recovery_progress = (t - start) / duration
				start += duration
			f.wipeout_push_local = Vector3(side, 0.0, 0.15).normalized()
	return {"frame": f, "height": height}
