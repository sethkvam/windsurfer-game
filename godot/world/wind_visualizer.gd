class_name WindVisualizer
extends MultiMeshInstance3D

## A low-cost, compatibility-renderer-safe view of the real wind field.
## Every visible streak is advanced from the same WindField.sample_at() contract
## used by sailing physics; there is no second decorative wind simulation.

const MAX_STREAKS := 110
const ARENA_RADIUS := 164.0
const MIN_HEIGHT := 1.2
const HEIGHT_SPAN := 6.4

var _wind_field
var _positions: Array[Vector3] = []
var _simulation_time := 0.0
var _active_count := 62


func _ready() -> void:
	add_to_group("style_wind")
	set_meta("style_role", "wind")
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_create_instances()


func configure(wind_field) -> void:
	_wind_field = wind_field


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
	for index in MAX_STREAKS:
		_positions[index] = _seed_position(index)
		instances.set_instance_transform(index, Transform3D(Basis.IDENTITY, _positions[index]))
		var phase := float((index * 37) % MAX_STREAKS) / float(MAX_STREAKS - 1)
		instances.set_instance_color(index, Color(0.78, 0.94, 1.0, lerpf(0.25, 0.86, phase)))


func _physics_process(delta: float) -> void:
	if _wind_field == null or multimesh == null:
		return

	_simulation_time += delta
	for index in _active_count:
		var position := _positions[index]
		var sample = _wind_field.sample_at(position, _simulation_time)
		var velocity: Vector3 = sample.velocity
		var horizontal := Vector3(velocity.x, 0.0, velocity.z)
		if horizontal.length_squared() < 0.0001:
			horizontal = Vector3.FORWARD

		position += horizontal * delta * 0.72
		position.y += sin(_simulation_time * 1.7 + float(index) * 0.83) * delta * 0.08
		if position.length_squared() > ARENA_RADIUS * ARENA_RADIUS:
			position = _wrap_position(position, index)
		_positions[index] = position

		var direction := horizontal.normalized()
		var basis := Basis.looking_at(-direction, Vector3.UP)
		var length_scale := clampf(horizontal.length() * 0.18, 1.1, 3.5)
		basis = basis.scaled(Vector3(1.0, 1.0, length_scale))
		multimesh.set_instance_transform(index, Transform3D(basis, position))


func _seed_position(index: int) -> Vector3:
	# Irrational-looking integer strides make a stable blue-noise-like spread.
	var angle := TAU * float((index * 47) % MAX_STREAKS) / float(MAX_STREAKS)
	var radius := ARENA_RADIUS * sqrt((float(index) + 0.5) / float(MAX_STREAKS))
	var height := MIN_HEIGHT + HEIGHT_SPAN * float((index * 29) % MAX_STREAKS) / float(MAX_STREAKS)
	return Vector3(cos(angle) * radius, height, sin(angle) * radius)


func _wrap_position(position: Vector3, index: int) -> Vector3:
	var opposite := -Vector3(position.x, 0.0, position.z).normalized()
	var inset := float((index * 13) % 11) * 0.35
	return opposite * (ARENA_RADIUS - 3.0 - inset) + Vector3(0.0, position.y, 0.0)
