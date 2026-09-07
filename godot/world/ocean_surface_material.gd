class_name OceanSurfaceMaterial
extends RefCounted

## Texture-free ocean shading. WaveSurface exclusively supplies displacement;
## StyleDirector and accessibility settings control only color and decoration.

static func create(reduced_motion := false) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = _shader_code()
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("shallow_color", Color(0.09, 0.52, 0.62, 1.0))
	material.set_shader_parameter("deep_color", Color(0.012, 0.12, 0.24, 1.0))
	material.set_shader_parameter("foam_strength", 0.46)
	material.set_shader_parameter("specular_strength", 0.62)
	material.set_shader_parameter("shore_foam_color", Color(0.86, 0.97, 1.0, 1.0))
	material.set_shader_parameter("shore_foam_width", 2.6)
	material.set_shader_parameter("shore_foam_strength", 0.78)
	material.set_shader_parameter("shore_flow_speed", 0.46)
	material.set_shader_parameter("sun_direction", Vector3(-0.42, 0.78, -0.46).normalized())
	preload("res://physics/wave_surface.gd").new().apply_to(material, 0.0)
	apply_reduced_motion(material, reduced_motion)
	return material

static func apply_reduced_motion(material: ShaderMaterial, reduced_motion: bool) -> void:
	if material == null:
		return
	material.set_shader_parameter("shore_flow_speed", 0.10 if reduced_motion else 0.46)

static func _shader_code() -> String:
	return """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform vec4 shallow_color : source_color = vec4(0.09, 0.52, 0.62, 1.0);
uniform vec4 deep_color : source_color = vec4(0.012, 0.12, 0.24, 1.0);
uniform float wave_time = 0.0;
uniform float wave_gain = 0.0;
uniform vec4 wave_0;
uniform vec4 wave_1;
uniform vec4 wave_2;
uniform float foam_strength : hint_range(0.0, 2.0) = 0.46;
uniform float specular_strength : hint_range(0.0, 2.0) = 0.62;
uniform vec4 shore_foam_color : source_color = vec4(0.86, 0.97, 1.0, 1.0);
uniform float shore_foam_width : hint_range(0.2, 6.0) = 2.6;
uniform float shore_foam_strength : hint_range(0.0, 2.0) = 0.78;
uniform float shore_flow_speed : hint_range(0.0, 2.0) = 0.46;
uniform vec3 sun_direction = vec3(-0.42, 0.78, -0.46);

varying float wave_crest;
varying float flow_pattern;
varying vec3 wave_world_position;

void vertex() {
	vec2 p = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
	vec4 waves[3] = vec4[3](wave_0, wave_1, wave_2);
	float height = 0.0;
	vec2 gradient = vec2(0.0);
	for (int i = 0; i < 3; i++) {
		float phase = dot(p, waves[i].xy) - waves[i].z * wave_time;
		height += sin(phase) * waves[i].w * wave_gain;
		gradient += cos(phase) * waves[i].w * waves[i].xy * wave_gain;
	}
	VERTEX.y += height;
	NORMAL = normalize(vec3(-gradient.x, 1.0, -gradient.y));
	wave_crest = clamp(0.5 + height / 0.46, 0.0, 1.0);
	flow_pattern = 0.5 + 0.5 * sin(dot(p, vec2(1.2, 0.7)) - wave_time);
	wave_world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 normal = normalize(NORMAL);
	vec3 view_dir = normalize(VIEW);
	float fresnel = pow(1.0 - max(dot(normal, view_dir), 0.0), 3.2);
	float depth_mix = clamp(0.18 + fresnel * 0.72 + wave_crest * 0.12, 0.0, 1.0);
	vec3 water = mix(deep_color.rgb, shallow_color.rgb, depth_mix);
	float crest_mask = smoothstep(0.73, 0.98, wave_crest) * smoothstep(0.54, 0.9, flow_pattern);
	float raw_scene_depth = textureLod(depth_texture, SCREEN_UV, 0.0).r;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
		vec3 depth_ndc = vec3(SCREEN_UV, raw_scene_depth) * 2.0 - 1.0;
	#else
		vec3 depth_ndc = vec3(SCREEN_UV * 2.0 - 1.0, raw_scene_depth);
	#endif
	vec4 reconstructed = INV_PROJECTION_MATRIX * vec4(depth_ndc, 1.0);
	vec3 scene_position = reconstructed.xyz / reconstructed.w;
	float water_to_scene = max(0.0, VERTEX.z - scene_position.z);
	float geometry_mask = 1.0 - step(0.9999, raw_scene_depth);
	float shoreline = (1.0 - smoothstep(0.16, shore_foam_width, water_to_scene)) * geometry_mask;
	float shore_breakup = 0.66 + 0.34 * sin((wave_world_position.x + wave_world_position.z) * 2.8 + TIME * shore_flow_speed * 7.0 + flow_pattern * 5.0);
	shoreline *= smoothstep(0.28, 0.82, shore_breakup) * shore_foam_strength;
	vec3 reflected_sun = reflect(-normalize(sun_direction), normal);
	float sun_glint = pow(max(dot(reflected_sun, view_dir), 0.0), 72.0) * specular_strength;
	vec3 foam = mix(water, vec3(0.86, 0.97, 1.0), crest_mask * foam_strength);
	foam = mix(foam, shore_foam_color.rgb, clamp(shoreline, 0.0, 1.0));
	ALBEDO = foam;
	ROUGHNESS = mix(0.28, 0.08, fresnel);
	METALLIC = 0.06;
	SPECULAR = 0.72;
	EMISSION = vec3(1.0, 0.91, 0.72) * sun_glint * 0.22 + vec3(0.12, 0.25, 0.28) * crest_mask * 0.04 + shore_foam_color.rgb * shoreline * 0.025;
}
"""
