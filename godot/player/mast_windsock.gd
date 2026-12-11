class_name MastWindsock
extends Node3D

## World-space apparent-wind cue mounted above the masthead. WindSurfer supplies
## the same apparent airflow used by sailing physics, and this node is presentation-only.

# Like an aviation sock: limp below ~3 kt, standing straight out by ~15 kt.
const CALM_THRESHOLD_MPS := 1.5
const STRONG_WIND_MPS := 7.7
const LIMP_DROOP_RADIANS := deg_to_rad(88.0)
const TAUT_DROOP_RADIANS := deg_to_rad(3.0)
const SOCK_LENGTH_METERS := 1.35

## Smoothed world-space unit direction in which the windsock trails.
var display_direction := Vector3.DOWN
## Smoothed extension strength in the 0 to 1 range derived from wind speed.
var display_strength := 0.0
## Smoothed gust factor in the 0 to 1 range driving shader flutter.
var display_gust := 0.0

var _direction_pivot: Node3D
var _sock_body: MeshInstance3D
var _sock_material: ShaderMaterial
var _reduced_motion := false


func _ready() -> void:
	_build_visuals()


## Updates the windsock orientation, inflation, and shader flutter from the
## world-space apparent wind velocity and gust factor.
func update_from_wind(wind_velocity: Vector3, gust_factor: float, delta: float) -> void:
	if _direction_pivot == null:
		return
	var flat_wind := Vector3(wind_velocity.x, 0.0, wind_velocity.z)
	var speed := flat_wind.length()
	var target_strength := smoothstep(CALM_THRESHOLD_MPS, STRONG_WIND_MPS, speed)
	var target_direction := Vector3.DOWN
	if speed >= CALM_THRESHOLD_MPS:
		var droop := lerpf(LIMP_DROOP_RADIANS, TAUT_DROOP_RADIANS, target_strength)
		target_direction = (flat_wind / speed) * cos(droop) + Vector3.DOWN * sin(droop)
	var response := 1.0 - exp(-6.5 * maxf(delta, 0.0))
	display_strength = lerpf(display_strength, target_strength, response)
	display_gust = lerpf(display_gust, clampf(gust_factor, 0.0, 1.0), response)
	var yaw := atan2(display_direction.x, display_direction.z)
	if speed >= CALM_THRESHOLD_MPS:
		yaw = lerp_angle(yaw, atan2(flat_wind.x, flat_wind.z), response)
	var pitch := lerpf(asin(clampf(display_direction.y, -1.0, 1.0)), asin(clampf(target_direction.y, -1.0, 1.0)), response)
	display_direction = Vector3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))

	# Convert the truthful world-space trail direction into the rotating sail
	# rig's local space so the sock remains independent of sail trim and heel.
	var local_direction := (global_transform.basis.inverse() * display_direction).normalized()
	var local_up := (global_transform.basis.inverse() * Vector3.UP).normalized()
	if absf(local_direction.dot(local_up)) > 0.92:
		local_up = (global_transform.basis.inverse() * Vector3.FORWARD).normalized()
	_direction_pivot.basis = Basis.looking_at(local_direction, local_up)
	# A limp sock hangs near full length but collapses flat, and wind fills it out.
	var extension := lerpf(0.78, 1.0, display_strength)
	var inflation := lerpf(0.28, 1.0, display_strength)
	_sock_body.scale = Vector3(inflation, inflation, extension)
	_sock_material.set_shader_parameter("wind_strength", display_strength)
	_sock_material.set_shader_parameter("gust_strength", display_gust)


## Scales sock flutter motion down when reduced motion is enabled.
func set_reduced_motion(enabled: bool) -> void:
	_reduced_motion = enabled
	if _sock_material != null:
		_sock_material.set_shader_parameter("motion_scale", 0.18 if enabled else 1.0)


## Returns whether reduced motion is currently applied to the windsock.
func is_reduced_motion() -> bool:
	return _reduced_motion


## Freezes shader flutter at `seconds` for authoring previews, or restores live
## time when negative.
func set_preview_time(seconds: float) -> void:
	if _sock_material != null:
		_sock_material.set_shader_parameter("preview_time", seconds)


## Resets the displayed direction, strength, and gust state for a fresh preview.
func reset_preview() -> void:
	display_direction = Vector3.DOWN
	display_strength = 0.0
	display_gust = 0.0


func _build_visuals() -> void:
	if _direction_pivot != null:
		return
	var masthead := MeshInstance3D.new()
	masthead.name = "WindsockMasthead"
	var masthead_mesh := CylinderMesh.new()
	masthead_mesh.top_radius = 0.025
	masthead_mesh.bottom_radius = 0.032
	masthead_mesh.height = 0.28
	masthead_mesh.radial_segments = 10
	masthead.mesh = masthead_mesh
	masthead.position.y = -0.14
	masthead.material_override = _standard_material(Color("242b32"), 0.38)
	_mark_sail_geometry(masthead)
	add_child(masthead)

	_direction_pivot = Node3D.new()
	_direction_pivot.name = "WindsockDirectionPivot"
	add_child(_direction_pivot)

	var collar := MeshInstance3D.new()
	collar.name = "WindsockCollar"
	var collar_mesh := CylinderMesh.new()
	collar_mesh.top_radius = 0.135
	collar_mesh.bottom_radius = 0.135
	collar_mesh.height = 0.045
	collar_mesh.radial_segments = 16
	collar.mesh = collar_mesh
	collar.rotation.x = PI * 0.5
	collar.position.z = -0.025
	collar.material_override = _standard_material(Color("eef7f2"), 0.46)
	_mark_sail_geometry(collar)
	_direction_pivot.add_child(collar)

	_sock_body = MeshInstance3D.new()
	_sock_body.name = "WindsockBody"
	_sock_body.mesh = _make_sock_mesh()
	_sock_material = _make_sock_material()
	_sock_body.material_override = _sock_material
	_mark_sail_geometry(_sock_body)
	_direction_pivot.add_child(_sock_body)
	set_reduced_motion(_reduced_motion)


func _make_sock_mesh() -> ArrayMesh:
	const RINGS := 7
	const SIDES := 12
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for ring in range(RINGS + 1):
		var progress := float(ring) / float(RINGS)
		var radius := lerpf(0.125, 0.040, progress)
		for side in range(SIDES + 1):
			var angle := TAU * float(side) / float(SIDES)
			var radial := Vector3(cos(angle), sin(angle), 0.0)
			vertices.append(Vector3(radial.x * radius, radial.y * radius, -SOCK_LENGTH_METERS * progress))
			normals.append(radial)
			uvs.append(Vector2(float(side) / float(SIDES), progress))
	var stride := SIDES + 1
	for ring in range(RINGS):
		for side in range(SIDES):
			var a := ring * stride + side
			var b := a + 1
			var c := a + stride
			var d := c + 1
			indices.append_array(PackedInt32Array([a, c, b, b, c, d]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func _make_sock_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode cull_disabled;

uniform vec4 signal_orange : source_color = vec4(1.0, 0.20, 0.07, 1.0);
uniform vec4 signal_white : source_color = vec4(1.0, 0.92, 0.70, 1.0);
uniform float wind_strength : hint_range(0.0, 1.0) = 0.0;
uniform float gust_strength : hint_range(0.0, 1.0) = 0.0;
uniform float motion_scale : hint_range(0.0, 1.0) = 1.0;
uniform float preview_time = -1.0;

void vertex() {
	float tail = UV.y;
	float frequency = mix(2.2, 7.4, wind_strength);
	float amplitude = (mix(0.105, 0.035, wind_strength) + gust_strength * 0.045) * smoothstep(0.0, 0.12, wind_strength);
	float clock = preview_time >= 0.0 ? preview_time : TIME;
	float wave = clock * frequency + tail * 10.5;
	VERTEX.x += sin(wave) * amplitude * tail * motion_scale;
	VERTEX.y += cos(wave * 0.73 + 0.8) * amplitude * tail * 0.52 * motion_scale;
}

void fragment() {
	float band = step(0.5, fract(UV.y * 6.0));
	ALBEDO = mix(signal_orange.rgb, signal_white.rgb, band);
	ROUGHNESS = 0.48;
	SPECULAR = 0.24;
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	return material


func _standard_material(color: Color, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	return material


func _mark_sail_geometry(instance: GeometryInstance3D) -> void:
	# Safety orange/white remains a stable readable instrument color instead of
	# inheriting the much larger sail's style outline or livery treatment.
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.set_meta("presentation_effect", true)
