class_name WeatherPresentation
extends Node3D

## Camera-local precipitation effects. The weather provider owns state, and
## this node turns its bounded snapshot into quality-aware visual feedback.
## Performance draws the rain as one shader-scattered mesh instead of particles.

const ShaderScatterScript := preload("res://world/shader_scatter.gd")
const RAIN_AMOUNTS := [150, 300, 520]
const PERFORMANCE := 0

var _rain: GPUParticles3D
var _rain_scatter: MeshInstance3D
var _precipitation := 0.0
var _quality := 1
var _reduced_motion := false


func _ready() -> void:
	add_to_group("weather_presentation")
	set_meta("presentation_effect", true)
	_ensure_rain()


## Updates rain particles and shader-scattered streaks from `weather`, `profile`, `quality`, and `reduced_motion`.
func apply_weather(weather: Dictionary, profile: Dictionary, quality: int, reduced_motion: bool) -> void:
	_ensure_rain()
	_quality = clampi(quality, 0, RAIN_AMOUNTS.size() - 1)
	_reduced_motion = reduced_motion
	_precipitation = clampf(float(weather.get("precipitation", 0.0)), 0.0, 1.0)
	var density := int(round(float(RAIN_AMOUNTS[_quality]) * _precipitation))
	if _reduced_motion:
		density = mini(density, 180)
	var scattered := _quality == PERFORMANCE
	_rain.amount = maxi(1, density)
	_rain.emitting = density > 4 and not scattered
	_rain.visibility_aabb = AABB(Vector3(-18.0, -13.0, -18.0), Vector3(36.0, 24.0, 36.0))
	var rain_color: Color = profile.get("wind", Color("dceff0"))
	rain_color.a = lerpf(0.18, 0.62, _precipitation)
	var streak_length := 0.34 if _reduced_motion else lerpf(0.48, 0.92, _precipitation)
	var rain_material := _rain.draw_pass_1.surface_get_material(0) as StandardMaterial3D
	if rain_material != null:
		rain_material.albedo_color = rain_color
		var quad := _rain.draw_pass_1 as QuadMesh
		quad.size.y = streak_length
	_rain_scatter.visible = scattered and density > 4
	var scatter := _rain_scatter.material_override as ShaderMaterial
	# A squall uses every streak, while reduced motion keeps a lighter cap.
	scatter.set_shader_parameter("amount", _precipitation * (0.5 if _reduced_motion else 1.0))
	scatter.set_shader_parameter("tint", rain_color)
	scatter.set_shader_parameter("streak_length", streak_length)
	scatter.set_shader_parameter("fall_speed", 12.0 if _reduced_motion else 19.0)
	var from_angle := deg_to_rad(float(weather.get("wind_from_degrees", 0.0)))
	var downwind := -Vector3(sin(from_angle), 0.0, -cos(from_angle))
	scatter.set_shader_parameter("wind", downwind * float(weather.get("wind_mps", 0.0)) * 0.3)


## Returns a summary of the current precipitation presentation state.
func get_state() -> Dictionary:
	return {
		"precipitation": _precipitation,
		"quality": _quality,
		"reduced_motion": _reduced_motion,
		"amount": _rain.amount if _rain != null else 0,
		"emitting": _rain.emitting if _rain != null else false,
		"scattered": _rain_scatter.visible if _rain_scatter != null else false,
	}


func _ensure_rain() -> void:
	if is_instance_valid(_rain):
		return
	_rain_scatter = ShaderScatterScript.rain_sheet()
	_rain_scatter.visible = false
	add_child(_rain_scatter)
	_rain = GPUParticles3D.new()
	_rain.name = "WeatherRain"
	_rain.position.y = 9.0
	_rain.local_coords = true
	_rain.lifetime = 1.15
	_rain.randomness = 0.34
	_rain.amount = RAIN_AMOUNTS[1]
	_rain.emitting = false
	_rain.set_meta("presentation_effect", true)
	_rain.set_meta("presentation_base_amount", RAIN_AMOUNTS[1])

	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(16.0, 1.6, 16.0)
	process.direction = Vector3(0.08, -1.0, 0.03).normalized()
	process.spread = 5.0
	process.initial_velocity_min = 17.0
	process.initial_velocity_max = 24.0
	process.gravity = Vector3(0.0, -9.0, 0.0)
	_rain.process_material = process

	var quad := QuadMesh.new()
	quad.size = Vector2(0.018, 0.72)
	quad.orientation = PlaneMesh.FACE_Z
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.vertex_color_use_as_albedo = true
	material.albedo_color = Color(0.78, 0.92, 1.0, 0.45)
	quad.material = material
	_rain.draw_pass_1 = quad
	add_child(_rain)
