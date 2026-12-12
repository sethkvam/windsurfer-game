class_name CourseFeatureMaterial
extends RefCounted

## Painted finishes for freestyle features. Rails carry their difficulty
## colour with navy banding, and launch ramps get a planked slate deck with
## ivory uphill chevrons and an accent lip. Patterns are computed in model
## space, so they stay metric on any rail length without UV-mapped art.

const INK := Color("1b2f3d")
const TRIM := Color("efeae0")

static var _rail_shader: Shader
static var _ramp_shader: Shader


## Creates a model-space banded rail material tinted with `accent` for `rail_length` metres.
static func rail(accent: Color, rail_length: float) -> ShaderMaterial:
	if _rail_shader == null:
		_rail_shader = Shader.new()
		_rail_shader.code = _rail_code()
	var material := ShaderMaterial.new()
	material.shader = _rail_shader
	material.set_shader_parameter("rail_length", rail_length)
	material.set_shader_parameter("ink_color", INK)
	material.set_shader_parameter("trim_color", TRIM)
	apply_accent(material, accent)
	return material


## Creates a planked launch-ramp material sized to `size` with `accent` edge and lip trim.
static func ramp(accent: Color, size: Vector3) -> ShaderMaterial:
	if _ramp_shader == null:
		_ramp_shader = Shader.new()
		_ramp_shader.code = _ramp_code()
	var material := ShaderMaterial.new()
	material.shader = _ramp_shader
	material.set_shader_parameter("ramp_size", size)
	material.set_shader_parameter("ink_color", INK)
	material.set_shader_parameter("deck_color", TRIM)
	apply_accent(material, accent)
	return material


## Updates the accent colour on an existing rail or ramp material.
static func apply_accent(material: ShaderMaterial, accent: Color) -> void:
	if material != null:
		material.set_shader_parameter("accent_color", accent)


static func _rail_code() -> String:
	return """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 accent_color : source_color = vec4(1.0, 0.46, 0.37, 1.0);
uniform vec4 ink_color : source_color = vec4(0.1, 0.18, 0.24, 1.0);
uniform vec4 trim_color : source_color = vec4(0.94, 0.92, 0.88, 1.0);
uniform float rail_length = 10.0;
uniform float band_period = 1.7;

varying float along;

void vertex() {
	along = VERTEX.y + rail_length * 0.5;
}

void fragment() {
	float aa = max(fwidth(along), 0.002);
	float period = rail_length / max(floor(rail_length / band_period), 1.0);
	float band_distance = abs(fract(along / period + 0.5) - 0.5) * period;
	float end_distance = min(along, rail_length - along);
	float ink = max(
		1.0 - smoothstep(0.11 - aa, 0.11 + aa, band_distance),
		1.0 - smoothstep(0.30 - aa, 0.30 + aa, end_distance)
	);
	float pin = smoothstep(0.14 - aa, 0.14 + aa, band_distance)
		* (1.0 - smoothstep(0.175 - aa, 0.175 + aa, band_distance))
		* (1.0 - ink);
	vec3 color = mix(accent_color.rgb * 0.86, ink_color.rgb, ink);
	ALBEDO = mix(color, trim_color.rgb, pin);
	ROUGHNESS = mix(0.38, 0.5, ink);
	SPECULAR = 0.35;
}
"""


static func _ramp_code() -> String:
	return """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform vec4 accent_color : source_color = vec4(0.91, 0.31, 0.39, 1.0);
uniform vec4 ink_color : source_color = vec4(0.1, 0.18, 0.24, 1.0);
uniform vec4 deck_color : source_color = vec4(0.94, 0.92, 0.88, 1.0);
uniform vec4 slate_color : source_color = vec4(0.17, 0.25, 0.31, 1.0);
uniform vec3 ramp_size = vec3(9.5, 0.7, 13.0);

varying vec3 local_position;
varying vec3 local_normal;

float band(float x, float lo, float hi, float aa) {
	return smoothstep(lo - aa, lo + aa, x) * (1.0 - smoothstep(hi - aa, hi + aa, x));
}

float hash(float n) {
	return fract(sin(n * 12.9898) * 43758.5453);
}

void vertex() {
	local_position = VERTEX;
	local_normal = NORMAL;
}

void fragment() {
	vec3 p = local_position;
	vec3 n = normalize(local_normal);
	vec3 half_size = ramp_size * 0.5;
	vec3 color = ink_color.rgb;
	float roughness = 0.62;
	if (n.y > 0.5) {
		// Planks run up the slope, with seams and per-plank tone readable at a distance.
		float plank = (p.x + half_size.x) / 0.475;
		float plank_aa = fwidth(plank);
		float seam_distance = min(fract(plank), 1.0 - fract(plank));
		float seam = 1.0 - smoothstep(0.03, 0.03 + plank_aa * 1.5, seam_distance);
		color = slate_color.rgb * (0.9 + 0.2 * hash(floor(plank))) * (1.0 - 0.4 * seam);
		float aa = max(fwidth(p.z), 0.004);
		// Ivory chevrons point uphill toward the lip.
		float chevron_v = (p.z + abs(p.x) * 0.8) / 2.4;
		float chevron = band(fract(chevron_v), 0.0, 0.3, aa / 2.4)
			* (1.0 - smoothstep(2.3, 2.3 + aa, abs(p.x)))
			* (1.0 - smoothstep(half_size.z - 1.3, half_size.z - 1.3 + aa, p.z));
		color = mix(color, deck_color.rgb * 0.82, chevron);
		float edge = smoothstep(half_size.x - 0.6 - aa, half_size.x - 0.6 + aa, abs(p.x));
		float lip = smoothstep(half_size.z - 0.8 - aa, half_size.z - 0.8 + aa, p.z);
		float lip_line = band(p.z, half_size.z - 1.02, half_size.z - 0.9, aa);
		color = mix(color, accent_color.rgb, max(edge, lip));
		color = mix(color, ink_color.rgb, lip_line * (1.0 - edge));
		roughness = mix(0.7, 0.42, max(edge, lip));
	} else if (abs(n.x) > 0.5) {
		float aa = max(fwidth(p.y), 0.004);
		float lower = 1.0 - smoothstep(-0.02 - aa, -0.02 + aa, p.y);
		float pin = band(p.y, 0.0, 0.05, aa);
		color = mix(accent_color.rgb, ink_color.rgb, lower);
		color = mix(color, deck_color.rgb, pin);
		roughness = 0.45;
	}
	ALBEDO = color;
	ROUGHNESS = roughness;
	SPECULAR = 0.45;
}
"""
