class_name WindField
extends Node

## Deterministic wind volume. All frequencies are analytic, so sampling is
## independent of frame rate and remains continuous in both space and time.

@export_range(1.0, 30.0, 0.1) var base_speed_mps := GameConfig.BASE_WIND_MPS
@export_range(0.0, 12.0, 0.1) var gust_delta_mps := GameConfig.GUST_DELTA_MPS
@export_range(2.0, 30.0, 0.1) var gust_period_seconds := GameConfig.GUST_PERIOD_SECONDS
@export_range(10.0, 100.0, 1.0) var turbulence_scale_m := GameConfig.TURBULENCE_SCALE_METERS
@export_range(0.0, 4.0, 0.05) var turbulence_limit_mps := 1.85
@export var prevailing_direction := Vector3(0.91, 0.0, 0.42)

const TAU_F := TAU

func sample_at(world_position: Vector3, simulation_time: float) -> WindSample:
	var sample := WindSample.new()
	var along := Vector2(prevailing_direction.x, prevailing_direction.z).normalized()
	if along.length_squared() < 0.5:
		along = Vector2.RIGHT
	var across := Vector2(-along.y, along.x)

	# Open-water logarithmic shear, clamped near the surface for stable play.
	var height_m := maxf(world_position.y + 2.0, 0.5)
	var shear := clampf(0.88 + 0.075 * log(height_m + 1.0), 0.82, 1.13)
	var base_2d := along * base_speed_mps * shear
	sample.base_velocity = Vector3(base_2d.x, 0.0, base_2d.y)

	# A wide travelling pressure band provides a periodic, spatially coherent gust.
	var distance_along := Vector2(world_position.x, world_position.z).dot(along)
	var gust_phase := TAU_F * (simulation_time / maxf(gust_period_seconds, 0.1) - distance_along / 128.0)
	var gust_wave := 0.5 + 0.5 * sin(gust_phase)
	# Smooth peaked gusts, while retaining a small coherent lull/veer component.
	var gust_envelope := gust_wave * gust_wave * (3.0 - 2.0 * gust_wave)
	var gust_speed := gust_delta_mps * gust_envelope
	var gust_veer := 0.08 * sin(gust_phase - 0.7)
	var gust_2d := (along + across * gust_veer).normalized() * gust_speed
	sample.gust_velocity = Vector3(gust_2d.x, 0.0, gust_2d.y)
	sample.gust_factor = gust_envelope

	# Bounded low-frequency Fourier noise: deterministic, smooth and coherent.
	var scale := maxf(turbulence_scale_m, 1.0)
	var px := world_position.x / scale
	var pz := world_position.z / scale
	var t := simulation_time
	var longitudinal := (
		0.58 * sin(1.37 * px + 0.71 * pz + 0.43 * t + 0.8)
		+ 0.27 * sin(-0.83 * px + 1.61 * pz - 0.79 * t + 2.4)
		+ 0.15 * sin(2.11 * px - 1.17 * pz + 1.09 * t + 4.7)
	)
	var lateral := (
		0.55 * sin(-1.03 * px + 1.29 * pz + 0.61 * t + 3.1)
		+ 0.30 * sin(1.74 * px + 0.47 * pz - 0.91 * t + 5.0)
		+ 0.15 * sin(-2.23 * px - 0.88 * pz + 1.23 * t + 1.2)
	)
	var turbulence_2d := (along * longitudinal + across * lateral) * turbulence_limit_mps
	if turbulence_2d.length() > turbulence_limit_mps:
		turbulence_2d = turbulence_2d.normalized() * turbulence_limit_mps
	sample.turbulence_velocity = Vector3(turbulence_2d.x, 0.0, turbulence_2d.y)
	sample.velocity = sample.base_velocity + sample.gust_velocity + sample.turbulence_velocity
	return sample
