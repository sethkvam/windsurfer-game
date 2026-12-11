class_name BoardContact
extends RefCounted

## Four waterline probes that solve board heave and pitch against the wave surface.
## Rail slope is forwarded to the SailingDynamics roll spring, which remains the sole roll owner.

## Board-local waterline probe positions (bow, stern, port rail, starboard rail) in metres.
const POINTS := [Vector3(0, 0, -1.35), Vector3(0, 0, 1.35), Vector3(-0.43, 0, 0), Vector3(0.43, 0, 0)]

## Current board pitch angle in radians.
var pitch := 0.0
## Current board pitch angular rate in radians per second.
var pitch_rate := 0.0
## Net vertical acceleration from water support minus gravity in m/s^2.
var acceleration := 0.0
## Sampled lateral wave slope angle across the rails in radians.
var surface_roll := 0.0
## Rate of change of the sampled lateral wave slope in radians per second.
var surface_roll_rate := 0.0
## Whether at least one probe is within the water contact margin.
var touching := true
## Fastest inward normal closing speed across touching probes in m/s.
var closing_speed := 0.0
## Average water surface height across the four probes in metres.
var mean_height := 0.0
## Average orbital water velocity across the four probes in m/s.
var water_velocity := Vector3.ZERO
## Average downhill horizontal acceleration from wave face slope in m/s^2.
var slope_acceleration := Vector3.ZERO

var _pitch_target := 0.0
var _pitch_surface_rate := 0.0


## Samples the wave surface at all four waterline probes and updates support,
## slope, and pitch targets. `touch_margin` is how far above its ride height a
## probe still counts as in the water, so a flying foil board keeps contact
## through the troughs of chop.
func sample(waves, time: float, transform: Transform3D, velocity: Vector3, heel: float, roll_rate: float, ride_height: float, yaw_rate := 0.0, touch_margin := 0.18) -> void:
	var heights: Array[float] = []
	var speeds: Array[float] = []
	var attitude := Basis.from_euler(Vector3(pitch, 0, heel))
	# Godot's YXZ attitude applies pitch before the local roll axis. Include
	# yaw so turning probes feel their own velocity relative to the water.
	var angular_velocity := Vector3.UP * yaw_rate + transform.basis * (Vector3.RIGHT * pitch_rate + Basis(Vector3.RIGHT, pitch) * Vector3.BACK * roll_rate)
	var support := 0.0
	mean_height = 0.0
	water_velocity = Vector3.ZERO
	slope_acceleration = Vector3.ZERO
	touching = false
	closing_speed = 0.0
	for point: Vector3 in POINTS:
		var offset := transform.basis * (attitude * point)
		var location := transform.origin + offset
		var water: Dictionary = waves.sample_at(location, time)
		var point_velocity := velocity + angular_velocity.cross(offset)
		var relative: Vector3 = point_velocity - Vector3(water.velocity)
		var error: float = water.height + ride_height - location.y
		# Gravity preload gives exact equilibrium at the authored waterline.
		# Only submerged support points exert forces, with no attractive water spring.
		if error > -touch_margin:
			support += clampf(GameConfig.GRAVITY + 54.0 * error - 10.0 * relative.dot(water.normal), 0.0, 55.0)
			touching = true
			closing_speed = maxf(closing_speed, -relative.dot(water.normal))
		heights.append(water.height)
		var gradient: Vector2 = water.gradient
		speeds.append(float(water.get("elevation_rate", water.velocity.y)) + gradient.dot(Vector2(point_velocity.x, point_velocity.z)))
		mean_height += water.height / 4.0
		water_velocity += Vector3(water.velocity) / 4.0
		# Gravity projected onto the surface gives a downhill push on wave faces.
		var downhill := -GameConfig.GRAVITY * gradient / (1.0 + gradient.length_squared())
		slope_acceleration += Vector3(downhill.x, 0.0, downhill.y) / 4.0
	acceleration = support / 4.0 - GameConfig.GRAVITY
	surface_roll = atan2(heights[3] - heights[2], 0.86)
	surface_roll_rate = (speeds[3] - speeds[2]) * 0.86 / (0.86 * 0.86 + pow(heights[3] - heights[2], 2))
	# Damped restoring moment around the sampled bow/stern waterline.
	_pitch_target = atan2(heights[0] - heights[1], 2.7)
	_pitch_surface_rate = (speeds[0] - speeds[1]) * 2.7 / (2.7 * 2.7 + pow(heights[0] - heights[1], 2))


## Integrates board pitch and pitch rate over `delta` seconds.
func advance(delta: float) -> void:
	if touching:
		pitch_rate += clampf(32.0 * (_pitch_target - pitch) + 8.0 * (_pitch_surface_rate - pitch_rate), -8.0, 8.0) * delta
	else:
		pitch_rate *= exp(-2.0 * delta)
	pitch_rate = clampf(pitch_rate, -1.0, 1.0)
	pitch = clampf(pitch + pitch_rate * delta, -0.42, 0.42)


## Resets pitch angle and angular rate to level water.
func reset() -> void:
	pitch = 0.0
	pitch_rate = 0.0
