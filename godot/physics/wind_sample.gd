class_name WindSample
extends RefCounted

var velocity := Vector3.ZERO
var base_velocity := Vector3.ZERO
var gust_velocity := Vector3.ZERO
var turbulence_velocity := Vector3.ZERO
var air_density := GameConfig.AIR_DENSITY
var gust_factor := 0.0
## The wind's swing off its trend line in compass degrees, positive veered (see
## WindField.SHIFT_PATTERNS). The base velocity already includes it.
var shift_degrees := 0.0
## 0..1: how much slower other sails' wind shadows make this air (see
## WindField.cast_shadow). The velocity already includes it; the base, gust
## and turbulence parts do not.
var shadow_deficit := 0.0

func speed() -> float:
	return velocity.length()

func direction() -> Vector3:
	return velocity.normalized() if velocity.length_squared() > 0.0001 else Vector3.FORWARD

func dynamic_pressure() -> float:
	return 0.5 * air_density * velocity.length_squared()

func apparent_for(ground_velocity: Vector3) -> Vector3:
	return velocity - ground_velocity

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
