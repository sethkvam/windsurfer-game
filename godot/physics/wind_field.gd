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
const WeatherContractScript := preload("res://world/weather_contract.gd")
const WEATHER_RESPONSE_TAU_SECONDS := 4.0
const DEFAULT_DIRECTION_VARIATION_DEGREES := 4.573921
const GUST_WAVELENGTH_M := 128.0
## Gust strength at which the water reaches its darkest gust shade.
const GUST_SHADE_FULL_MPS := 6.0
## A client clock this far from the host's jumps to it; closer, it slews by at
## most CLOCK_SLEW_SECONDS per host update, so it never runs backward.
const CLOCK_SNAP_SECONDS := 0.5
const CLOCK_SLEW_SECONDS := 0.005
const PARAMETER_KEYS: Array[String] = ["speed_mps", "direction", "gust_delta_mps", "gust_period_seconds", "direction_variation_degrees", "turbulence_mps"]

var waves := preload("res://physics/wave_surface.gd").new()
var ocean_material: ShaderMaterial
var simulation_time_seconds := 0.0
## True on an online client: the host's state (apply_host_state) decides the
## wind and sea, so local weather and sea-condition choices wait until offline.
var follows_host := false
## The sea a Daily Circuit or Skill trial holds regardless of the player's
## setting (GameSettings.SEA_NAMES order); -1 follows the setting.
var sea_override := -1
## The weather snapshot behind the current wind; clients present the host's.
var weather: Dictionary = WeatherContractScript.default_weather()
var _weather_target: Dictionary = {}
var _transition_from: Dictionary = {}
var _transition_start_time := 0.0
var _latest_sample_time := 0.0
var _has_sample_time := false
var _transition_gust_cycles := 0.0


func _physics_process(delta: float) -> void:
	simulation_time_seconds += maxf(delta, 0.0)
	var settings := get_node_or_null("/root/GameSettings")
	if sea_override >= 0 and not follows_host:
		waves.set_sea_state(sea_override, simulation_time_seconds)
	elif settings != null and not follows_host:
		waves.set_sea_state(settings.sea_condition, simulation_time_seconds)
	if ocean_material != null:
		waves.apply_to(ocean_material, simulation_time_seconds)
		apply_gusts_to(ocean_material, simulation_time_seconds)


func set_weather(snapshot: Dictionary) -> void:
	if follows_host:
		return
	var sanitized := WeatherContractScript.sanitize_weather(snapshot)
	weather = sanitized
	var target := _wind_parameters_from_weather(sanitized)
	if not _weather_target.is_empty() and _parameters_match(target, _weather_target):
		return
	var clock_time := maxf(simulation_time_seconds, _latest_sample_time if _has_sample_time else 0.0)
	waves.set_wind_direction(Vector3(target.direction), clock_time)
	_transition_gust_cycles = _gust_cycles_at(clock_time)
	_transition_from = _parameters_at(clock_time)
	_weather_target = target
	_transition_start_time = clock_time


## Restarts the clock at `time` with `weather_snapshot` and `sea_condition`
## already fully in place, with no transition from the previous wind, swell
## direction or sea. Given the same later weather updates, every attempt at a
## Daily Circuit or Skill trial then samples the same wind and sea. The sea
## stays fixed until stop_fixed_conditions().
func start_fixed_conditions(weather_snapshot: Dictionary, sea_condition: int, time := 0.0) -> void:
	simulation_time_seconds = time
	_latest_sample_time = time
	_has_sample_time = false
	weather = WeatherContractScript.sanitize_weather(weather_snapshot)
	_weather_target = _wind_parameters_from_weather(weather)
	_transition_from = _weather_target.duplicate()
	_transition_start_time = time
	_transition_gust_cycles = 0.0
	sea_override = clampi(sea_condition, 0, WaveSurface.SEA_GAINS.size() - 1)
	waves.set_wind_direction(Vector3(_weather_target.direction), time, true)
	waves.set_sea_state(sea_override, time, true)
	if ocean_material != null:
		waves.apply_to(ocean_material, time)
		apply_gusts_to(ocean_material, time)


## Returns the sea to the player's setting; the wind follows the next weather.
func stop_fixed_conditions() -> void:
	sea_override = -1


## Everything that decides the wind and sea at a given time: the clock, the
## weather transition, the sea state, and the weather they came from. The host
## sends it in every snapshot so clients sample the same wind and waves.
func host_state() -> Dictionary:
	return {
		"time": simulation_time_seconds,
		"weather": weather.duplicate(),
		"target": _weather_target.duplicate(),
		"from": _transition_from.duplicate(),
		"start": _transition_start_time,
		"gust_cycles": _transition_gust_cycles,
		"sea_condition": waves.sea_condition,
		"sea": waves.export_state(),
	}


## Adopts a host_state and starts following the host. The clock jumps on the
## first update and then slews toward the host's. Malformed state is ignored.
func apply_host_state(state: Dictionary) -> bool:
	var target := _valid_parameters(state.get("target", null))
	var from := _valid_parameters(state.get("from", null))
	var host_time: Variant = state.get("time", null)
	var start: Variant = state.get("start", null)
	var gust_cycles: Variant = state.get("gust_cycles", null)
	if (
		target.size() != from.size()
		or not state.get("weather", null) is Dictionary
		or not _is_finite_number(host_time)
		or not _is_finite_number(start)
		or not _is_finite_number(gust_cycles)
		or not waves.import_state(state.get("sea", null))
	):
		return false
	weather = WeatherContractScript.sanitize_weather(state.weather as Dictionary)
	_weather_target = target
	_transition_from = from
	_transition_start_time = float(start)
	_transition_gust_cycles = float(gust_cycles)
	waves.sea_condition = clampi(int(state.get("sea_condition", 0)), 0, WaveSurface.SEA_GAINS.size() - 1)
	var clock_error := float(host_time) - simulation_time_seconds
	if not follows_host or absf(clock_error) > CLOCK_SNAP_SECONDS:
		simulation_time_seconds = float(host_time)
	else:
		simulation_time_seconds += clampf(clock_error, -CLOCK_SLEW_SECONDS, CLOCK_SLEW_SECONDS)
	follows_host = true
	return true


## Publishes the travelling gust band to the ocean shader, which darkens the
## water with the same phase and envelope that sample_at applies to riders.
func apply_gusts_to(material: ShaderMaterial, simulation_time: float) -> void:
	var parameters := _parameters_at(simulation_time)
	var direction_3d := Vector3(parameters.direction)
	var along := Vector2(direction_3d.x, direction_3d.z).normalized()
	if along.length_squared() < 0.5:
		along = Vector2.RIGHT
	# Only the fractional cycle matters, and it keeps shader floats precise in long sessions.
	material.set_shader_parameter("gust_cycles", fposmod(_gust_cycles_at(simulation_time), 1.0))
	material.set_shader_parameter("gust_along", along)
	material.set_shader_parameter("gust_wavelength", GUST_WAVELENGTH_M)
	material.set_shader_parameter("gust_strength", clampf(float(parameters.gust_delta_mps) / GUST_SHADE_FULL_MPS, 0.0, 1.0))


func sample_at(world_position: Vector3, simulation_time: float) -> WindSample:
	var bounded_time := simulation_time
	if is_nan(bounded_time) or is_inf(bounded_time):
		bounded_time = 0.0
	if not _has_sample_time or bounded_time > _latest_sample_time:
		_latest_sample_time = bounded_time
		_has_sample_time = true
	var parameters := _parameters_at(bounded_time)
	var sample := WindSample.new()
	var direction_3d := Vector3(parameters.direction)
	var along := Vector2(direction_3d.x, direction_3d.z).normalized()
	if along.length_squared() < 0.5:
		along = Vector2.RIGHT
	var across := Vector2(-along.y, along.x)

	# Open-water logarithmic shear, clamped near the surface for stable play.
	var height_m := maxf(world_position.y + 2.0, 0.5)
	var shear := clampf(0.88 + 0.075 * log(height_m + 1.0), 0.82, 1.13)
	var base_2d := along * float(parameters.speed_mps) * shear
	sample.base_velocity = Vector3(base_2d.x, 0.0, base_2d.y)

	# A wide travelling pressure band provides a periodic, spatially coherent gust.
	var distance_along := Vector2(world_position.x, world_position.z).dot(along)
	var gust_phase := TAU_F * (_gust_cycles_at(bounded_time) - distance_along / GUST_WAVELENGTH_M)
	var gust_wave := 0.5 + 0.5 * sin(gust_phase)
	# Smooth peaked gusts, while retaining a small coherent lull/veer component.
	var gust_envelope := gust_wave * gust_wave * (3.0 - 2.0 * gust_wave)
	var gust_speed := float(parameters.gust_delta_mps) * gust_envelope
	var gust_veer_limit := tan(deg_to_rad(float(parameters.direction_variation_degrees)))
	var gust_veer := gust_veer_limit * sin(gust_phase - 0.7)
	var gust_2d := (along + across * gust_veer).normalized() * gust_speed
	sample.gust_velocity = Vector3(gust_2d.x, 0.0, gust_2d.y)
	# A gustless regime must not publish decorative gust activity.
	sample.gust_factor = gust_envelope * clampf(float(parameters.gust_delta_mps), 0.0, 1.0)

	# Bounded low-frequency Fourier noise: deterministic, smooth and coherent.
	var scale := maxf(turbulence_scale_m, 1.0)
	var px := world_position.x / scale
	var pz := world_position.z / scale
	var t := bounded_time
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
	var current_turbulence_limit := float(parameters.turbulence_mps)
	var turbulence_2d := (along * longitudinal + across * lateral) * current_turbulence_limit
	if turbulence_2d.length() > current_turbulence_limit:
		turbulence_2d = turbulence_2d.normalized() * current_turbulence_limit
	sample.turbulence_velocity = Vector3(turbulence_2d.x, 0.0, turbulence_2d.y)
	sample.velocity = sample.base_velocity + sample.gust_velocity + sample.turbulence_velocity
	return sample


func _gust_cycles_at(time: float) -> float:
	if _weather_target.is_empty():
		return time / maxf(gust_period_seconds, 2.0)
	# Integrate frequency through the exponential period transition. Dividing
	# absolute session time by a changing period creates rapid gusts in old sessions.
	var elapsed := maxf(time - _transition_start_time, 0.0)
	var initial_period := float(_transition_from.gust_period_seconds)
	var target_period := float(_weather_target.gust_period_seconds)
	var period := target_period + (initial_period - target_period) * exp(-elapsed / WEATHER_RESPONSE_TAU_SECONDS)
	return _transition_gust_cycles + elapsed / target_period + WEATHER_RESPONSE_TAU_SECONDS / target_period * log(period / initial_period)


func _parameters_at(simulation_time: float) -> Dictionary:
	if _weather_target.is_empty():
		return _standalone_parameters()
	var elapsed := maxf(simulation_time - _transition_start_time, 0.0)
	var blend := 1.0 - exp(-elapsed / WEATHER_RESPONSE_TAU_SECONDS)
	var from_direction := Vector3(_transition_from.direction).normalized()
	var target_direction := Vector3(_weather_target.direction).normalized()
	var from_angle := atan2(from_direction.x, from_direction.z)
	var target_angle := atan2(target_direction.x, target_direction.z)
	var direction_angle := lerp_angle(from_angle, target_angle, blend)
	return {
		"speed_mps": lerpf(float(_transition_from.speed_mps), float(_weather_target.speed_mps), blend),
		"direction": Vector3(sin(direction_angle), 0.0, cos(direction_angle)),
		"gust_delta_mps": lerpf(float(_transition_from.gust_delta_mps), float(_weather_target.gust_delta_mps), blend),
		"gust_period_seconds": lerpf(float(_transition_from.gust_period_seconds), float(_weather_target.gust_period_seconds), blend),
		"direction_variation_degrees": lerpf(float(_transition_from.direction_variation_degrees), float(_weather_target.direction_variation_degrees), blend),
		"turbulence_mps": lerpf(float(_transition_from.turbulence_mps), float(_weather_target.turbulence_mps), blend),
	}


func _standalone_parameters() -> Dictionary:
	var direction := prevailing_direction
	if direction.length_squared() < 0.5:
		direction = Vector3.RIGHT
	return {
		"speed_mps": clampf(base_speed_mps, 0.0, 45.0),
		"direction": Vector3(direction.x, 0.0, direction.z).normalized(),
		"gust_delta_mps": clampf(gust_delta_mps, 0.0, 20.0),
		"gust_period_seconds": clampf(gust_period_seconds, 2.0, 60.0),
		"direction_variation_degrees": DEFAULT_DIRECTION_VARIATION_DEGREES,
		"turbulence_mps": clampf(turbulence_limit_mps, 0.0, 8.0),
	}


func _wind_parameters_from_weather(weather: Dictionary) -> Dictionary:
	var from_angle := deg_to_rad(float(weather.wind_from_degrees))
	var source_direction := Vector3(sin(from_angle), 0.0, -cos(from_angle))
	return {
		"speed_mps": float(weather.wind_mps),
		"direction": -source_direction,
		"gust_delta_mps": float(weather.gust_delta_mps),
		"gust_period_seconds": float(weather.gust_period_seconds),
		"direction_variation_degrees": float(weather.direction_variation_degrees),
		"turbulence_mps": float(weather.turbulence_mps),
	}


## A copy of a host's wind parameters, or empty when absent or malformed.
static func _valid_parameters(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {}
	var source := value as Dictionary
	var result := {}
	for key in PARAMETER_KEYS:
		var item: Variant = source.get(key, null)
		var valid := item is Vector3 and (item as Vector3).is_finite() if key == "direction" else _is_finite_number(item)
		if not valid:
			return {}
		result[key] = item
	return result


static func _is_finite_number(value: Variant) -> bool:
	return (value is float or value is int) and is_finite(float(value))


func _parameters_match(first: Dictionary, second: Dictionary) -> bool:
	return (
		is_equal_approx(float(first.speed_mps), float(second.speed_mps))
		and Vector3(first.direction).is_equal_approx(Vector3(second.direction))
		and is_equal_approx(float(first.gust_delta_mps), float(second.gust_delta_mps))
		and is_equal_approx(float(first.gust_period_seconds), float(second.gust_period_seconds))
		and is_equal_approx(float(first.direction_variation_degrees), float(second.direction_variation_degrees))
		and is_equal_approx(float(first.turbulence_mps), float(second.turbulence_mps))
	)
