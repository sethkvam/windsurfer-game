class_name WindField
extends Node

## Deterministic wind volume. All frequencies are analytic, so sampling is
## independent of frame rate and remains continuous in both space and time.

## Standalone base wind speed in m/s used when no weather snapshot is active.
@export_range(1.0, 30.0, 0.1) var base_speed_mps := GameConfig.BASE_WIND_MPS
## Standalone peak gust speed added above base wind in m/s.
@export_range(0.0, 12.0, 0.1) var gust_delta_mps := GameConfig.GUST_DELTA_MPS
## Standalone period of the travelling gust band in seconds.
@export_range(2.0, 30.0, 0.1) var gust_period_seconds := GameConfig.GUST_PERIOD_SECONDS
## Spatial wavelength scale of low-frequency wind turbulence in metres.
@export_range(10.0, 100.0, 1.0) var turbulence_scale_m := GameConfig.TURBULENCE_SCALE_METERS
## Standalone maximum turbulence velocity magnitude in m/s.
@export_range(0.0, 4.0, 0.05) var turbulence_limit_mps := 1.85
## Standalone horizontal wind travel direction used when no weather snapshot is active.
@export var prevailing_direction := Vector3(0.91, 0.0, 0.42)

const WeatherContractScript := preload("res://world/weather_contract.gd")
const WEATHER_RESPONSE_TAU_SECONDS := 4.0
const DEFAULT_DIRECTION_VARIATION_DEGREES := 4.573921
const GUST_WAVELENGTH_M := 128.0
## Gust strength at which the water reaches its darkest gust shade.
const GUST_SHADE_FULL_MPS := 6.0
## A client clock this far from the host's jumps to it. When closer, it slews by
## at most CLOCK_SLEW_SECONDS per host update so it never runs backward.
const CLOCK_SNAP_SECONDS := 0.5
const CLOCK_SLEW_SECONDS := 0.005
const PARAMETER_KEYS: Array[String] = ["speed_mps", "direction", "gust_delta_mps", "gust_period_seconds", "direction_variation_degrees", "turbulence_mps"]
## Slow back-and-forth shifts in the wind's direction, sailed on courses so that
## choosing when to tack is a tactic. Each pattern rides an optional persistent
## trend (`trend_degrees` over `trend_seconds`) with a few sine swings
## ([degrees, period seconds, phase radians]). Degrees are compass degrees:
## positive veers (the wind comes from further clockwise). Lifts and headers
## are measured from the trend line, so a persistent shift moves the line and
## the swings about it read as lifts and headers.
const SHIFT_NONE := 0
const SHIFT_OSCILLATING := 1
const SHIFT_PATTERNS: Array[Dictionary] = [
	{"id": "steady", "title": "Steady", "trend_degrees": 0.0, "trend_seconds": 1.0, "swings": []},
	{"id": "oscillating", "title": "Oscillating", "trend_degrees": 0.0, "trend_seconds": 1.0, "swings": [[11.0, 80.0, 0.0], [3.0, 23.0, 1.1]]},
	{"id": "long-swings", "title": "Slow swings", "trend_degrees": 0.0, "trend_seconds": 1.0, "swings": [[15.0, 140.0, 0.0], [4.0, 37.0, 2.3]]},
	{"id": "shifty", "title": "Shifty", "trend_degrees": 0.0, "trend_seconds": 1.0, "swings": [[8.0, 55.0, 0.0], [6.0, 29.0, 0.9], [3.0, 13.0, 2.6]]},
	{"id": "veering", "title": "Veering", "trend_degrees": 18.0, "trend_seconds": 240.0, "swings": [[7.0, 70.0, 0.0], [3.0, 26.0, 1.7]]},
	{"id": "backing", "title": "Backing", "trend_degrees": -18.0, "trend_seconds": 240.0, "swings": [[7.0, 70.0, 0.0], [3.0, 26.0, 1.7]]},
]
## A pattern's swings grow in over this long from its start, so starting one
## never jumps the wind.
const SHIFT_RAMP_SECONDS := 12.0
## Wind shadow: every sail leaves a wake of slowed, disturbed air downwind of
## it, along the apparent wind it sails in, so clean air is worth finding and
## a rival can be blanketed. Right behind a reference (6.2 m²) sail the air is
## SHADOW_DEFICIT slower. The wake widens by SHADOW_SPREAD per metre and fades
## out over SHADOW_LENGTH_M (about seven mast lengths). Length and width scale
## with the sail's linear size. Overlapping wakes compound up to
## SHADOW_MAX_DEFICIT, and part of the lost speed returns as sideways flutter.
const SHADOW_LENGTH_M := 34.0
const SHADOW_DEFICIT := 0.32
const SHADOW_CORE_HALF_WIDTH_M := 2.5
const SHADOW_SPREAD := 0.22
const SHADOW_MAX_DEFICIT := 0.5
const SHADOW_FLUTTER := 0.25
## A sail not cast again within this long (its rider left, fell or stopped
## being simulated) no longer shades the air.
const SHADOW_STALE_SECONDS := 0.5
## Wakes the ocean shader draws: the first this many casters, which covers a
## full room.
const MAX_DRAWN_SHADOWS := 8

## Shared wave surface driven by this field's wind direction, sea state, and clock.
var waves := preload("res://physics/wave_surface.gd").new()
## Optional ocean shader material updated each physics tick with waves, gusts, and shadows.
var ocean_material: ShaderMaterial
## Authoritative simulation clock in seconds shared by wind, waves, and streaks.
var simulation_time_seconds := 0.0
## True on an online client: the host's state (apply_host_state) decides the
## wind and sea, so local weather and sea-condition choices wait until offline.
var follows_host := false
## Sea condition held by a Daily Circuit or Skill trial regardless of the
## player's setting (GameSettings.SEA_NAMES order), or -1 to follow the setting.
var sea_override := -1
## Weather snapshot behind the current wind. Online clients present the host's snapshot.
var weather: Dictionary = WeatherContractScript.default_weather()
var _weather_target: Dictionary = {}
var _transition_from: Dictionary = {}
var _transition_start_time := 0.0
var _latest_sample_time := 0.0
var _has_sample_time := false
var _transition_gust_cycles := 0.0
## Index into SHIFT_PATTERNS. SHIFT_NONE keeps the wind direction steady.
var shift_pattern := SHIFT_NONE
## Simulation time the shift pattern started from.
var shift_start_time := 0.0
# caster id -> [x, z, flow x, flow z, length m, strength, cast time] for each
# sail casting a wind shadow (see cast_shadow).
var _shadow_casters: Dictionary = {}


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
		apply_shadows_to(ocean_material, simulation_time_seconds)


## Smoothly transitions the macro wind regime and swell direction toward `snapshot`.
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
	# The regime alone: _parameters_at adds the shift on every sample, so
	# capturing the shifted direction here would add it again on each update.
	_transition_from = _regime_parameters_at(clock_time)
	_weather_target = target
	_transition_start_time = clock_time


## Restarts the clock at `time` with `weather_snapshot` and `sea_condition`
## already fully in place, with no transition from the previous wind, swell
## direction or sea. Given the same later weather updates, every attempt at a
## Daily Circuit or Skill trial then samples the same wind and sea. The sea
## stays fixed until stop_fixed_conditions(). A negative `sea_condition`
## leaves the sea to the player's setting, as Freeride's fixed wind does.
func start_fixed_conditions(weather_snapshot: Dictionary, sea_condition: int, time := 0.0) -> void:
	simulation_time_seconds = time
	_latest_sample_time = time
	_has_sample_time = false
	# Wakes are stamped with the old clock. Kept, one would count as fresh
	# again when the new clock reaches its stamp. Sails up re-cast next tick.
	_shadow_casters.clear()
	weather = WeatherContractScript.sanitize_weather(weather_snapshot)
	_weather_target = _wind_parameters_from_weather(weather)
	_transition_from = _weather_target.duplicate()
	_transition_start_time = time
	_transition_gust_cycles = 0.0
	waves.set_wind_direction(Vector3(_weather_target.direction), time, true)
	if sea_condition >= 0:
		sea_override = clampi(sea_condition, 0, WaveSurface.SEA_GAINS.size() - 1)
		waves.set_sea_state(sea_override, time, true)
	if ocean_material != null:
		waves.apply_to(ocean_material, time)
		apply_gusts_to(ocean_material, time)


## Returns the sea to the player's setting so the wind follows the next weather update.
func stop_fixed_conditions() -> void:
	sea_override = -1


## Starts a shift pattern (an index into SHIFT_PATTERNS) from `start_time`, by
## default now. Every rider sampling this field sails the same shifts, and
## clients follow the host's through host_state.
func set_shift_pattern(pattern: int, start_time := NAN) -> void:
	if follows_host:
		return
	shift_pattern = clampi(pattern, 0, SHIFT_PATTERNS.size() - 1)
	shift_start_time = simulation_time_seconds if is_nan(start_time) else start_time


## Returns the display title for a shift `pattern` index in SHIFT_PATTERNS.
static func shift_pattern_title(pattern: int) -> String:
	return str(SHIFT_PATTERNS[clampi(pattern, 0, SHIFT_PATTERNS.size() - 1)].title)


## The wind's direction shift at `time`, in compass degrees (positive veers):
## x is the persistent trend, y the swing about it, so x + y is the full shift
## and y is the lift or header against the trend line.
func shift_degrees_at(time: float) -> Vector2:
	if shift_pattern <= SHIFT_NONE:
		return Vector2.ZERO
	var pattern: Dictionary = SHIFT_PATTERNS[mini(shift_pattern, SHIFT_PATTERNS.size() - 1)]
	var elapsed := maxf(time - shift_start_time, 0.0)
	var trend := float(pattern.trend_degrees) * smoothstep(0.0, float(pattern.trend_seconds), elapsed)
	var swing := 0.0
	for component in pattern.swings:
		swing += float(component[0]) * sin(TAU * elapsed / float(component[1]) + float(component[2]))
	return Vector2(trend, swing * smoothstep(0.0, SHIFT_RAMP_SECONDS, elapsed))


## Everything that decides the wind and sea at a given time: the clock, the
## weather transition, the sea state, and the weather they came from. The host
## sends it when it changes and in keyframes, and the clock alone in between,
## so clients sample the same wind and waves.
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
		"shift_pattern": shift_pattern,
		"shift_start": shift_start_time,
	}


## Adopts a host_state and starts following the host. The clock jumps on the
## first update and then slews toward the host's, run `lead_seconds` ahead of
## the state's time. Between changes the host sends only its clock, which is
## followed once a whole state has arrived. Malformed state is ignored.
func apply_host_state(state: Dictionary, lead_seconds := 0.0) -> bool:
	if not is_finite(lead_seconds):
		return false
	if state.size() == 1 and state.has("time"):
		if not follows_host or not _is_finite_number(state.time):
			return false
		_follow_host_clock(float(state.time) + lead_seconds)
		return true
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
	var shift_start: Variant = state.get("shift_start", 0.0)
	shift_pattern = clampi(int(state.get("shift_pattern", SHIFT_NONE)), 0, SHIFT_PATTERNS.size() - 1)
	shift_start_time = float(shift_start) if _is_finite_number(shift_start) else 0.0
	_follow_host_clock(float(host_time) + lead_seconds)
	return true


## Offline again: local weather and sea choices apply, carrying on from the
## host's clock and wind.
func stop_following_host() -> void:
	follows_host = false


func _follow_host_clock(host_time: float) -> void:
	var clock_error := host_time - simulation_time_seconds
	if not follows_host or absf(clock_error) > CLOCK_SNAP_SECONDS:
		simulation_time_seconds = host_time
		# Samples from the clock before the snap no longer say where time is.
		# Kept, they would start later weather transitions in the future.
		_latest_sample_time = host_time
		_has_sample_time = false
		# Wakes stamped with the old clock would read as fresh or stale wrongly.
		_shadow_casters.clear()
	else:
		simulation_time_seconds += clampf(clock_error, -CLOCK_SLEW_SECONDS, CLOCK_SLEW_SECONDS)
	follows_host = true


## Publishes the travelling gust band to the ocean shader, which darkens the
## water with the same phase and envelope that sample_at applies to riders.
func apply_gusts_to(material: ShaderMaterial, simulation_time: float) -> void:
	var parameters := _parameters_at(simulation_time)
	var along := _horizontal_direction(Vector3(parameters.direction))
	# Only the fractional cycle matters, and it keeps shader floats precise in long sessions.
	material.set_shader_parameter("gust_cycles", fposmod(_gust_cycles_at(simulation_time), 1.0))
	material.set_shader_parameter("gust_along", along)
	material.set_shader_parameter("gust_wavelength", GUST_WAVELENGTH_M)
	material.set_shader_parameter("gust_strength", clampf(float(parameters.gust_delta_mps) / GUST_SHADE_FULL_MPS, 0.0, 1.0))


## Publishes a sail's wind shadow for this tick: the rider at `position` sails
## in `apparent_wind` with `sail_area_m2` rigged. `caster_id` keeps one wake
## per sail and lets that rider's own samples ignore it. Riders cast every
## tick their sail is up, and a wake not refreshed for SHADOW_STALE_SECONDS fades.
func cast_shadow(caster_id: int, position: Vector3, apparent_wind: Vector3, sail_area_m2: float) -> void:
	var flow := Vector2(apparent_wind.x, apparent_wind.z)
	var speed := flow.length()
	if speed < 0.5 or sail_area_m2 <= 0.0:
		_shadow_casters.erase(caster_id)
		return
	if _shadow_casters.size() > MAX_DRAWN_SHADOWS * 2:
		_forget_stale_shadows()
	var scale := sqrt(sail_area_m2 / GameConfig.SAIL_AREA_M2)
	# A sail in barely moving air sheds barely any wake.
	var strength := smoothstep(1.5, 6.0, speed)
	_shadow_casters[caster_id] = PackedFloat32Array([
		position.x, position.z, flow.x / speed, flow.y / speed,
		SHADOW_LENGTH_M * scale, strength, simulation_time_seconds,
	])


## Removes any active wind shadow published by `caster_id`.
func clear_shadow(caster_id: int) -> void:
	_shadow_casters.erase(caster_id)


func _forget_stale_shadows() -> void:
	for caster_id in _shadow_casters.keys():
		if absf(simulation_time_seconds - float(_shadow_casters[caster_id][6])) > SHADOW_STALE_SECONDS:
			_shadow_casters.erase(caster_id)


## How much slower the air is at `world_position` for the wakes of every sail
## but `exclude_caster`'s, 0..SHADOW_MAX_DEFICIT.
func shadow_deficit_at(world_position: Vector3, simulation_time: float, exclude_caster := 0) -> float:
	var clear := 1.0
	for caster_id in _shadow_casters:
		if caster_id == exclude_caster:
			continue
		var wake: PackedFloat32Array = _shadow_casters[caster_id]
		if absf(simulation_time - wake[6]) > SHADOW_STALE_SECONDS:
			continue
		var dx := world_position.x - wake[0]
		var dz := world_position.z - wake[1]
		var along := dx * wake[2] + dz * wake[3]
		if along <= 0.0 or along >= wake[4]:
			continue
		var scale := wake[4] / SHADOW_LENGTH_M
		var across := dz * wake[2] - dx * wake[3]
		var half_width := SHADOW_CORE_HALF_WIDTH_M * scale + SHADOW_SPREAD * along
		var lateral := exp(-(across * across) / (half_width * half_width))
		# Full strength a board length behind the sail, fading to nothing.
		var fade := pow(1.0 - along / wake[4], 1.5) * smoothstep(0.0, 2.5 * scale, along)
		clear *= 1.0 - SHADOW_DEFICIT * wake[5] * fade * lateral
	return minf(1.0 - clear, SHADOW_MAX_DEFICIT)


## Publishes up to MAX_DRAWN_SHADOWS fresh wakes to the ocean shader, which
## glazes the shadowed water smooth and pale.
func apply_shadows_to(material: ShaderMaterial, simulation_time: float) -> void:
	var casters := PackedVector4Array()
	var shapes := PackedVector4Array()
	for caster_id in _shadow_casters:
		var wake: PackedFloat32Array = _shadow_casters[caster_id]
		if casters.size() >= MAX_DRAWN_SHADOWS or absf(simulation_time - wake[6]) > SHADOW_STALE_SECONDS:
			continue
		casters.append(Vector4(wake[0], wake[1], wake[2], wake[3]))
		shapes.append(Vector4(wake[4], wake[5] * SHADOW_DEFICIT, SHADOW_CORE_HALF_WIDTH_M * wake[4] / SHADOW_LENGTH_M, 0.0))
	material.set_shader_parameter("shadow_count", casters.size())
	casters.resize(MAX_DRAWN_SHADOWS)
	shapes.resize(MAX_DRAWN_SHADOWS)
	material.set_shader_parameter("shadow_casters", casters)
	material.set_shader_parameter("shadow_shapes", shapes)


## The wind at a point and time. `exclude_caster` leaves that rider's own wind
## shadow out of their own wind.
func sample_at(world_position: Vector3, simulation_time: float, exclude_caster := 0) -> WindSample:
	var bounded_time := simulation_time
	if not is_finite(bounded_time):
		bounded_time = 0.0
	if not _has_sample_time or bounded_time > _latest_sample_time:
		_latest_sample_time = bounded_time
		_has_sample_time = true
	var parameters := _parameters_at(bounded_time)
	var sample := WindSample.new()
	var along := _horizontal_direction(Vector3(parameters.direction))
	var across := Vector2(-along.y, along.x)

	# Open-water logarithmic shear, clamped near the surface for stable play.
	var height_m := maxf(world_position.y + 2.0, 0.5)
	var shear := clampf(0.88 + 0.075 * log(height_m + 1.0), 0.82, 1.13)
	var base_2d := along * float(parameters.speed_mps) * shear
	sample.base_velocity = Vector3(base_2d.x, 0.0, base_2d.y)

	# A wide travelling pressure band provides a periodic, spatially coherent gust.
	var distance_along := Vector2(world_position.x, world_position.z).dot(along)
	var gust_phase := TAU * (_gust_cycles_at(bounded_time) - distance_along / GUST_WAVELENGTH_M)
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
	sample.shift_degrees = float(parameters.shift_degrees)
	if not _shadow_casters.is_empty():
		var deficit := shadow_deficit_at(world_position, bounded_time, exclude_caster)
		if deficit > 0.0:
			# Disturbed air: slower, and part of what it lost flutters across it.
			var flutter := sin(TAU * (bounded_time * 0.9 + distance_along / 6.0)) * deficit * SHADOW_FLUTTER
			var across_3d := Vector3(across.x, 0.0, across.y)
			sample.velocity = sample.velocity * (1.0 - deficit) + across_3d * flutter * sample.velocity.length()
			sample.gust_factor *= 1.0 - deficit
			sample.shadow_deficit = deficit
	return sample


static func _horizontal_direction(direction_3d: Vector3) -> Vector2:
	var along := Vector2(direction_3d.x, direction_3d.z).normalized()
	return along if along.length_squared() >= 0.5 else Vector2.RIGHT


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
	var parameters := _regime_parameters_at(simulation_time)
	var shift := shift_degrees_at(simulation_time)
	parameters.shift_degrees = shift.y
	if not shift.is_zero_approx():
		# The travel direction's atan2(x, z) is minus the FROM bearing, so a
		# veer (a higher bearing) lowers it.
		parameters.direction = Vector3(parameters.direction).rotated(Vector3.UP, -deg_to_rad(shift.x + shift.y))
	return parameters


func _regime_parameters_at(simulation_time: float) -> Dictionary:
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


func _wind_parameters_from_weather(snapshot: Dictionary) -> Dictionary:
	var from_angle := deg_to_rad(float(snapshot.wind_from_degrees))
	var source_direction := Vector3(sin(from_angle), 0.0, -cos(from_angle))
	return {
		"speed_mps": float(snapshot.wind_mps),
		"direction": -source_direction,
		"gust_delta_mps": float(snapshot.gust_delta_mps),
		"gust_period_seconds": float(snapshot.gust_period_seconds),
		"direction_variation_degrees": float(snapshot.direction_variation_degrees),
		"turbulence_mps": float(snapshot.turbulence_mps),
	}


# A copy of a host's wind parameters, or empty when absent or malformed.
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
