class_name WindSample
extends RefCounted

## Snapshot of the local wind field at a single world position and time.

## Total true wind velocity vector in m/s, including gusts, turbulence, shifts, and wind shadows.
var velocity := Vector3.ZERO
## Sustained base wind velocity vector in m/s after height shear and shifts.
var base_velocity := Vector3.ZERO
## Travelling gust band contribution to wind velocity in m/s.
var gust_velocity := Vector3.ZERO
## Low-frequency spatial turbulence contribution to wind velocity in m/s.
var turbulence_velocity := Vector3.ZERO
## Local air density in kg/m^3.
var air_density := GameConfig.AIR_DENSITY
## Normalized gust activity in 0..1, reduced when sheltered by a wind shadow.
var gust_factor := 0.0
## The wind's swing off its trend line in compass degrees, positive veered (see
## WindField.SHIFT_PATTERNS). The base velocity already includes it.
var shift_degrees := 0.0
## 0..1: how much slower other sails' wind shadows make this air (see
## WindField.cast_shadow). The velocity already includes it, while the base,
## gust, and turbulence parts do not.
var shadow_deficit := 0.0


## Returns the total true wind speed in m/s.
func speed() -> float:
	return velocity.length()


## Returns the unit wind travel direction, falling back to Vector3.FORWARD in calm air.
func direction() -> Vector3:
	return velocity.normalized() if velocity.length_squared() > 0.0001 else Vector3.FORWARD


## Returns the wind dynamic pressure in pascals.
func dynamic_pressure() -> float:
	return 0.5 * air_density * velocity.length_squared()


## Packs this wind sample into the telemetry dictionary schema.
func as_telemetry() -> Dictionary:
	return {
		"true_wind_vector": velocity,
		"true_wind_mps": speed(),
		"base_wind_vector": base_velocity,
		"base_wind_mps": base_velocity.length(),
		"gust_velocity": gust_velocity,
		"turbulence_velocity": turbulence_velocity,
		"gust_factor": gust_factor,
		"dynamic_pressure_pa": dynamic_pressure(),
		"wind_shift_degrees": shift_degrees,
		"wind_shadow": shadow_deficit,
	}
