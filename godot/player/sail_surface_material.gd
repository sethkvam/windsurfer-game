class_name SailSurfaceMaterial
extends RefCounted

## Presentation-only sail camber and flutter. Runtime force calculations remain
## authoritative; this shader only visualizes already-computed wind state.

const NORMAL_MOTION_SCALE := 1.0
const REDUCED_MOTION_SCALE := 0.24

static func create(reduced_motion := false) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = _shader_code()
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter("sail_color", Color(0.95, 0.27, 0.16, 1.0))
	material.set_shader_parameter("accent_color", Color(1.0, 0.72, 0.30, 1.0))
	material.set_shader_parameter("wind_pressure", 0.25)
	material.set_shader_parameter("gust_strength", 0.0)
	material.set_shader_parameter("sheet_tension", 0.55)
	material.set_shader_parameter("motion_scale", REDUCED_MOTION_SCALE if reduced_motion else NORMAL_MOTION_SCALE)
	material.set_shader_parameter("surface_roughness", 0.46)
	material.set_shader_parameter("surface_metallic", 0.02)
	return material

static func update_state(
	material: ShaderMaterial,
	wind_pressure: float,
	gust_strength: float,
	sheet_tension: float
) -> void:
	if material == null:
		return
	material.set_shader_parameter("wind_pressure", clampf(wind_pressure, 0.0, 1.0))
	material.set_shader_parameter("gust_strength", clampf(gust_strength, 0.0, 1.0))
	material.set_shader_parameter("sheet_tension", clampf(sheet_tension, 0.0, 1.0))

static func apply_style(material: ShaderMaterial, sail_color: Color, roughness: float, metallic: float) -> void:
	if material == null:
		return
	var styled := sail_color
	styled.a = 1.0
	material.set_shader_parameter("sail_color", styled)
	material.set_shader_parameter("accent_color", sail_color.lightened(0.34))
	material.set_shader_parameter("surface_roughness", clampf(roughness, 0.12, 0.92))
	material.set_shader_parameter("surface_metallic", clampf(metallic, 0.0, 0.35))

static func apply_reduced_motion(material: ShaderMaterial, reduced_motion: bool) -> void:
	if material != null:
		material.set_shader_parameter("motion_scale", REDUCED_MOTION_SCALE if reduced_motion else NORMAL_MOTION_SCALE)

static func _shader_code() -> String:
	return """
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec4 sail_color : source_color = vec4(0.95, 0.27, 0.16, 1.0);
uniform vec4 accent_color : source_color = vec4(1.0, 0.72, 0.30, 1.0);
uniform float wind_pressure : hint_range(0.0, 1.0) = 0.25;
uniform float gust_strength : hint_range(0.0, 1.0) = 0.0;
uniform float sheet_tension : hint_range(0.0, 1.0) = 0.55;
uniform float motion_scale : hint_range(0.0, 1.0) = 1.0;
uniform float surface_roughness : hint_range(0.0, 1.0) = 0.46;
uniform float surface_metallic : hint_range(0.0, 1.0) = 0.02;

varying float visual_strain;

void vertex() {
	// Both authored and fallback sails use +Y height, -Z chord, and +X camber.
	float height = clamp((VERTEX.y - 0.18) / 4.08, 0.0, 1.0);
	float chord = clamp((-VERTEX.z - 0.02) / 2.18, 0.0, 1.0);
	float anchored = chord * sin(height * 3.14159265);
	float camber = (0.025 + wind_pressure * 0.145) * anchored;
	float loose_leech = mix(0.72, 0.14, sheet_tension);
	float flutter = sin(TIME * (5.2 + gust_strength * 3.4) + height * 18.0 + chord * 11.0);
	flutter *= (0.006 + gust_strength * 0.026) * loose_leech * anchored;
	VERTEX.x += (camber + flutter) * motion_scale;
	visual_strain = clamp(wind_pressure * anchored + abs(flutter) * 7.0, 0.0, 1.0);
}

void fragment() {
	float seam = smoothstep(0.72, 1.0, visual_strain);
	ALBEDO = mix(sail_color.rgb, accent_color.rgb, seam * 0.24);
	ROUGHNESS = surface_roughness;
	METALLIC = surface_metallic;
	SPECULAR = 0.42;
	EMISSION = accent_color.rgb * seam * 0.035;
}
"""
