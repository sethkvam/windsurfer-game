class_name WindVisualizer
extends MultiMeshInstance3D

## A low-cost, compatibility-renderer-safe view of the wind field. Every
## visible streak advances from the same WindField.sample_at() call used by
## sailing physics, with no second decorative wind simulation.

const MAX_STREAKS := 110
const ARENA_RADIUS := 164.0
const MIN_HEIGHT := 1.2
const HEIGHT_SPAN := 6.4
const CALM_THRESHOLD_MPS := 0.35
const STRONG_WIND_MPS := 22.0

var _wind_field
var _positions: Array[Vector3] = []
var _directions: Array[Vector3] = []
# Each streak's pulse phase, advanced by the local wind's pulse rate.
var _pulse_phases := PackedFloat32Array()
var _simulation_time := 0.0
var _active_count := 62
var _visible_streak_count := 0


func _ready() -> void:
	add_to_group("style_wind")
	set_meta("style_role", "wind")
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_create_instances()


## Binds the `wind_field` sampled each physics tick to drive streak motion and visibility.
func configure(wind_field) -> void:
	_wind_field = wind_field


## Sets the active wind-streak instance budget, clamped to `[0, MAX_STREAKS]`.
func set_streak_budget(count: int) -> void:
	_active_count = clampi(count, 0, MAX_STREAKS)
	if multimesh != null:
		multimesh.visible_instance_count = _active_count


func _create_instances() -> void:
	var streak_mesh := BoxMesh.new()
	streak_mesh.size = Vector3(0.045, 0.028, 1.0)

	var streak_material := StandardMaterial3D.new()
	streak_material.albedo_color = Color(0.78, 0.94, 1.0, 0.62)
	streak_material.emission_enabled = true
	streak_material.emission = Color(0.2, 0.68, 0.94)
	streak_material.emission_energy_multiplier = 0.72
	streak_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	streak_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	streak_mesh.material = streak_material

	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.use_colors = true
	instances.instance_count = MAX_STREAKS
	instances.visible_instance_count = _active_count
	instances.mesh = streak_mesh
	multimesh = instances

	_positions.resize(MAX_STREAKS)
	_directions.resize(MAX_STREAKS)
	_pulse_phases.resize(MAX_STREAKS)
	for index in MAX_STREAKS:
		_positions[index] = _seed_position(index)
		_directions[index] = Vector3.ZERO
		instances.set_instance_transform(index, Transform3D(Basis.IDENTITY, _positions[index]))
		instances.set_instance_color(index, Color(0.78, 0.94, 1.0, 0.0))


func _physics_process(delta: float) -> void:
	if _wind_field == null or multimesh == null:
		return

	_simulation_time = _wind_field.simulation_time_seconds if _wind_field is WindField else _simulation_time + delta
	_visible_streak_count = 0
	for index in _active_count:
		var streak_pos := _positions[index]
		var sample = _wind_field.sample_at(streak_pos, _simulation_time)
		var velocity: Vector3 = sample.velocity
		var horizontal := Vector3(velocity.x, 0.0, velocity.z)
		var speed := horizontal.length()
		if speed < CALM_THRESHOLD_MPS:
			_hide_streak(index, streak_pos)
			continue
		_visible_streak_count += 1

		var gust: float = clampf(float(sample.gust_factor), 0.0, 1.0)
		var speed_ratio := clampf(inverse_lerp(CALM_THRESHOLD_MPS, STRONG_WIND_MPS, speed), 0.0, 1.0)
		# The rate follows the wind, so the phase is integrated: multiplying
		# session time by a changing rate would flicker faster as time grows.
		_pulse_phases[index] = fmod(_pulse_phases[index] + delta * (2.0 + speed * 0.045), TAU)
		var pulse := 0.5 + 0.5 * sin(_pulse_phases[index] + float(index) * 0.83)
		streak_pos += horizontal * delta * lerpf(0.76, 0.94, speed_ratio)
		streak_pos.y += sin(_simulation_time * 1.9 + float(index) * 0.83) * delta * lerpf(0.06, 0.15, gust)
		if streak_pos.length_squared() > ARENA_RADIUS * ARENA_RADIUS:
			streak_pos = _wrap_position(streak_pos, index)
		_positions[index] = streak_pos

		var target_direction := horizontal.normalized()
		var direction_response := 1.0 - exp(-lerpf(4.0, 8.0, speed_ratio) * delta)
		var direction: Vector3 = target_direction
		if _directions[index].length_squared() > 0.5:
			# Angle interpolation avoids the ill-conditioned rotation axis of
			# vector slerp when two horizontal winds are almost parallel.
			var yaw := lerp_angle(atan2(_directions[index].x, _directions[index].z), atan2(target_direction.x, target_direction.z), direction_response)
			direction = Vector3(sin(yaw), 0.0, cos(yaw))
		_directions[index] = direction
		var basis := Basis.looking_at(-direction, Vector3.UP)
		var length_scale := lerpf(0.65, 5.0, speed_ratio) * lerpf(1.0, 1.28, gust) * lerpf(0.96, 1.04, pulse)
		var width_scale := lerpf(0.82, 1.38, speed_ratio)
		basis = basis.scaled(Vector3(width_scale, width_scale, length_scale))
		multimesh.set_instance_transform(index, Transform3D(basis, streak_pos))
		var alpha := lerpf(0.12, 0.88, speed_ratio) * lerpf(0.80, 1.0, pulse) * lerpf(0.92, 1.18, gust)
		multimesh.set_instance_color(index, Color(0.78, 0.94, 1.0, clampf(alpha, 0.0, 1.0)))
	# When the sampled field is entirely calm, remove the draw range as well as
	# hiding individual transforms. This makes the zero-wind behavior explicit.
	multimesh.visible_instance_count = _active_count if _visible_streak_count > 0 else 0


## Returns the number of wind streaks visible after the most recent physics tick.
func get_visible_streak_count() -> int:
	return _visible_streak_count


func _hide_streak(index: int, pos: Vector3) -> void:
	# A zero transform plus transparent instance color prevents a calm sample
	# from inventing a decorative fallback direction.
	var hidden_basis := Basis.IDENTITY.scaled(Vector3.ZERO)
	multimesh.set_instance_transform(index, Transform3D(hidden_basis, pos))
	multimesh.set_instance_color(index, Color(0.78, 0.94, 1.0, 0.0))


func _seed_position(index: int) -> Vector3:
	# Irrational-looking integer strides make a stable blue-noise-like spread.
	var angle := TAU * float((index * 47) % MAX_STREAKS) / float(MAX_STREAKS)
	var radius := ARENA_RADIUS * sqrt((float(index) + 0.5) / float(MAX_STREAKS))
	var height := MIN_HEIGHT + HEIGHT_SPAN * float((index * 29) % MAX_STREAKS) / float(MAX_STREAKS)
	return Vector3(cos(angle) * radius, height, sin(angle) * radius)


func _wrap_position(pos: Vector3, index: int) -> Vector3:
	var opposite := -Vector3(pos.x, 0.0, pos.z).normalized()
	var inset := float((index * 13) % 11) * 0.35
	return opposite * (ARENA_RADIUS - 3.0 - inset) + Vector3(0.0, pos.y, 0.0)
