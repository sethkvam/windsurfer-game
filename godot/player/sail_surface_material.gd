class_name SailSurfaceMaterial
extends RefCounted

## Presentation-only sail camber and flutter. Runtime force calculations remain
## authoritative; this shader only visualizes already-computed wind state.

const ModelTextureLibraryScript := preload("res://styles/model_texture_library.gd")
const WeatherContractScript := preload("res://world/weather_contract.gd")

const NORMAL_MOTION_SCALE := 1.0
const REDUCED_MOTION_SCALE := 0.24
const FABRIC_NORMAL_STRENGTH := 0.18

static func create(
	reduced_motion := false,
	texture_pack: Dictionary = {},
	condition: Dictionary = {}
) -> ShaderMaterial:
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
	material.set_shader_parameter("surface_alpha", 0.98)
	material.set_shader_parameter("normal_strength", FABRIC_NORMAL_STRENGTH)
	material.set_shader_parameter("has_basecolor_texture", false)
	material.set_shader_parameter("has_normal_texture", false)
	material.set_shader_parameter("has_orm_texture", false)
	material.set_shader_parameter("has_customization_texture", false)
	material.set_shader_parameter("has_condition_texture", false)
	material.set_shader_parameter("equipment_condition", Vector4.ZERO)
	apply_texture_pack(material, texture_pack)
	apply_equipment_condition(material, condition)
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

## Applies a nullable hero_sail pack after material creation. Missing maps turn
## off only their own shader branch, retaining the procedural sail fallback.
static func apply_texture_pack(material: ShaderMaterial, texture_pack: Dictionary) -> void:
	if material == null:
		return
	var textures: Dictionary = texture_pack.get("textures", {})
	_set_texture_role(material, "basecolor_texture", "has_basecolor_texture", textures.get("basecolor") as Texture2D)
	_set_texture_role(material, "normal_texture", "has_normal_texture", textures.get("normal") as Texture2D)
	_set_texture_role(material, "orm_texture", "has_orm_texture", textures.get("orm") as Texture2D)
	_set_texture_role(material, "customization_texture", "has_customization_texture", textures.get("customization") as Texture2D)
	_set_texture_role(material, "condition_texture", "has_condition_texture", textures.get("condition") as Texture2D)

## Convenience seam used by a presentation director selecting art and quality.
static func apply_style_texture_pack(
	material: ShaderMaterial,
	art_style: int,
	graphics_quality := 1
) -> Dictionary:
	var pack := ModelTextureLibraryScript.get_pack(art_style, "hero_sail", graphics_quality)
	apply_texture_pack(material, pack)
	return pack

## Provider-neutral pristine-to-weathered update. This is presentation-only and
## intentionally has no WeatherDirector or scene-tree dependency.
static func apply_equipment_condition(material: ShaderMaterial, condition: Dictionary) -> void:
	if material == null:
		return
	var state := WeatherContractScript.sanitize_condition(condition)
	material.set_shader_parameter(
		"equipment_condition",
		Vector4(state.wetness, state.salt, state.sun_fade, state.abrasion)
	)

static func _set_texture_role(
	material: ShaderMaterial,
	texture_parameter: String,
	presence_parameter: String,
	texture: Texture2D
) -> void:
	material.set_shader_parameter(presence_parameter, texture != null)
	if texture != null:
		material.set_shader_parameter(texture_parameter, texture)

static func _shader_code() -> String:
	return """
shader_type spatial;
render_mode blend_mix, depth_prepass_alpha, cull_disabled, diffuse_burley, specular_schlick_ggx, shadows_disabled;

uniform float preview_time = -1.0;
uniform vec4 sail_color : source_color = vec4(0.95, 0.27, 0.16, 1.0);
uniform vec4 accent_color : source_color = vec4(1.0, 0.72, 0.30, 1.0);
uniform sampler2D basecolor_texture : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic;
uniform sampler2D orm_texture : filter_linear_mipmap_anisotropic;
uniform sampler2D customization_texture : filter_linear_mipmap_anisotropic;
uniform sampler2D condition_texture : filter_linear_mipmap_anisotropic;
uniform bool has_basecolor_texture = false;
uniform bool has_normal_texture = false;
uniform bool has_orm_texture = false;
uniform bool has_customization_texture = false;
uniform bool has_condition_texture = false;
uniform float camber_side = 1.0;
uniform float airflow_strength = 0.0;
uniform float wind_pressure : hint_range(0.0, 1.0) = 0.25;
uniform float gust_strength : hint_range(0.0, 1.0) = 0.0;
uniform float sheet_tension : hint_range(0.0, 1.0) = 0.55;
uniform float motion_scale : hint_range(0.0, 1.0) = 1.0;
uniform float surface_roughness : hint_range(0.0, 1.0) = 0.46;
uniform float surface_metallic : hint_range(0.0, 1.0) = 0.02;
uniform float surface_alpha : hint_range(0.0, 1.0) = 0.93;
uniform float normal_strength : hint_range(0.0, 1.0) = 0.18;
uniform vec4 equipment_condition = vec4(0.0);
uniform int sail_number = 27;

varying float visual_strain;
varying vec2 sail_position;

void vertex() {
	// Local metres keep the clear viewing panel independent of texture UVs,
	// livery, camera mode, and pressure deformation on both sides of the sail.
	sail_position = VERTEX.zy;
	// Both authored and fallback sails use +Y height, +Z aft chord, and force-signed camber.
	float height = clamp((VERTEX.y - 0.18) / 4.08, 0.0, 1.0);
	float chord = clamp((VERTEX.z - 0.02) / 2.18, 0.0, 1.0);
	float anchored = chord * sin(height * 3.14159265);
	float camber = wind_pressure * 0.145 * anchored * camber_side;
	float loose_leech = mix(0.72, 0.14, sheet_tension);
	float clock = preview_time >= 0.0 ? preview_time : TIME;
	float flutter = sin(clock * (5.2 + gust_strength * 3.4) + height * 18.0 + chord * 11.0);
	flutter *= airflow_strength * (0.006 + (1.0 - wind_pressure) * 0.035 + gust_strength * 0.016) * loose_leech * anchored;
	VERTEX.x += (camber + flutter) * motion_scale;
	visual_strain = clamp(wind_pressure * anchored + abs(flutter) * 7.0, 0.0, 1.0);
}

// Panel layout radiates from the clew like a real laminated sail: the angle
// from the clew runs 0 at the foot to 1 at the head.
vec3 sail_design(vec2 p, out float panel_seam) {
	vec2 from_clew = vec2(2.2 - p.x, p.y - 0.76);
	float s = clamp((atan(from_clew.y, from_clew.x) + 0.25) / 1.26, 0.0, 1.0);
	vec3 ink = vec3(0.075, 0.095, 0.125);
	vec3 film = vec3(0.93, 0.94, 0.92);
	float aa = fwidth(s) * 1.5;
	float lower = 1.0 - smoothstep(0.34 - aa, 0.34 + aa, s);
	float pinstripe = smoothstep(0.345 - aa, 0.345 + aa, s) * (1.0 - smoothstep(0.375 - aa, 0.375 + aa, s));
	float upper = smoothstep(0.66 - aa, 0.66 + aa, s);
	float head_stripe = smoothstep(0.66 - aa, 0.66 + aa, s) * (1.0 - smoothstep(0.705 - aa, 0.705 + aa, s));
	vec3 color = film;
	color = mix(color, sail_color.rgb, lower);
	color = mix(color, ink, pinstripe);
	color = mix(color, ink, upper);
	color = mix(color, sail_color.rgb, head_stripe);
	// Fine radial seams between laminated panels.
	float seam_coord = s * 11.0;
	float seam_width = fwidth(seam_coord) * 0.9;
	panel_seam = 1.0 - smoothstep(0.0, seam_width, abs(fract(seam_coord + 0.5) - 0.5));
	return color;
}

float box_distance(vec2 q, vec2 center, vec2 half_size) {
	vec2 d = abs(q - center) - half_size;
	return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0);
}

// Signed distance to a blocky seven-segment digit in a 1 x 2 cell.
float digit_distance(vec2 q, int digit) {
	int masks[10] = int[](0x3F, 0x06, 0x5B, 0x4F, 0x66, 0x6D, 0x7D, 0x07, 0x7F, 0x6F);
	int mask = masks[clamp(digit, 0, 9)];
	float t = 0.14;
	float d = 1.0e3;
	if ((mask & 1) != 0) d = min(d, box_distance(q, vec2(0.5, 1.86), vec2(0.36, t)));
	if ((mask & 2) != 0) d = min(d, box_distance(q, vec2(0.86, 1.43), vec2(t, 0.43)));
	if ((mask & 4) != 0) d = min(d, box_distance(q, vec2(0.86, 0.57), vec2(t, 0.43)));
	if ((mask & 8) != 0) d = min(d, box_distance(q, vec2(0.5, 0.14), vec2(0.36, t)));
	if ((mask & 16) != 0) d = min(d, box_distance(q, vec2(0.14, 0.57), vec2(t, 0.43)));
	if ((mask & 32) != 0) d = min(d, box_distance(q, vec2(0.14, 1.43), vec2(t, 0.43)));
	if ((mask & 64) != 0) d = min(d, box_distance(q, vec2(0.5, 1.0), vec2(0.36, t)));
	return d;
}

// Sail number and wave-disc logo on the upper ink panel, mirrored on the
// back face so both read correctly from either side of the rig.
void sail_graphics(vec2 p, bool front, out float number, out float logo) {
	vec2 q = (p - vec2(0.16, 2.47)) / 0.2;
	if (front) {
		q.x = 2.7 - q.x;
	}
	q.x -= q.y * 0.18;
	float d = min(
		digit_distance(q, (sail_number / 10) % 10),
		digit_distance(q - vec2(1.35, 0.0), sail_number % 10)
	);
	float aa = fwidth(q.y) * 0.8;
	number = 1.0 - smoothstep(-aa, aa, d);

	vec2 l = (p - vec2(0.36, 3.3)) / 0.16;
	if (front) {
		l.x = -l.x;
	}
	float laa = fwidth(l.y) * 0.8;
	float radius = length(l);
	float ring = 1.0 - smoothstep(0.12 - laa, 0.12 + laa, abs(radius - 0.92));
	float wave_line = 0.16 * sin(l.x * 5.2 + 0.6) - 0.08;
	float fill = (1.0 - smoothstep(0.78 - laa, 0.78 + laa, radius))
		* (1.0 - smoothstep(-laa, laa, l.y - wave_line));
	logo = max(ring, fill);
}

void fragment() {
	vec4 base_sample = vec4(1.0);
	float panel_seam = 0.0;
	vec3 surface_color = sail_design(sail_position, panel_seam);
	surface_color *= 1.0 - panel_seam * 0.16;
	float number_mask = 0.0;
	float logo_mask = 0.0;
	sail_graphics(sail_position, FRONT_FACING, number_mask, logo_mask);
	surface_color = mix(surface_color, vec3(0.93, 0.94, 0.92), number_mask);
	surface_color = mix(surface_color, sail_color.rgb, logo_mask);
	vec3 orm = vec3(1.0, surface_roughness, surface_metallic);
	vec4 coverage = vec4(1.0);
	if (has_condition_texture) {
		coverage = texture(condition_texture, UV);
	}
	float wetness = clamp(equipment_condition.x * coverage.r, 0.0, 1.0);
	float salt = clamp(equipment_condition.y * coverage.g, 0.0, 1.0);
	// The authored condition contract is R wetness, G salt/dirt, B abrasion.
	// Sun fade is a slow whole-equipment exposure and therefore stays global.
	float sun_fade = clamp(equipment_condition.z, 0.0, 1.0);
	float abrasion = clamp(equipment_condition.w * coverage.b, 0.0, 1.0);
	surface_color *= mix(1.0, 0.82, wetness);
	surface_color = mix(surface_color, vec3(0.91, 0.93, 0.88), salt * 0.16);
	float luminance = dot(surface_color, vec3(0.2126, 0.7152, 0.0722));
	surface_color = mix(surface_color, vec3(luminance), sun_fade * 0.30);
	surface_color = mix(surface_color, vec3(1.0), sun_fade * 0.12);
	float seam = smoothstep(0.72, 1.0, visual_strain);
	ALBEDO = mix(surface_color, accent_color.rgb, seam * 0.24);
	// Monofilm is smooth and a little glossy; the sun glows through it.
	ROUGHNESS = clamp(orm.g - wetness * 0.16 + salt * 0.15 + abrasion * 0.10, 0.08, 0.96);
	METALLIC = clamp(orm.b, 0.0, 0.85);
	BACKLIGHT = ALBEDO * 0.45;
	SPECULAR = 0.5;
	EMISSION = accent_color.rgb * seam * 0.035;
	// Clear monofilm between the boom and upper panels. A narrow fabric border
	// retains the sail outline; mast, battens and boom remain separate geometry.
	float window = smoothstep(0.12, 0.18, sail_position.x) * (1.0 - smoothstep(1.60, 1.70, sail_position.x));
	window *= smoothstep(1.02, 1.10, sail_position.y) * (1.0 - smoothstep(2.26, 2.34, sail_position.y));
	ALPHA = clamp(mix(surface_alpha * base_sample.a, 0.16, window), 0.0, 1.0);
}
"""
