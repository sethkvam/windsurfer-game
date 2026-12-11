class_name IslandSurfaceMaterial
extends RefCounted

## Sculpted island terrain shader. The baked mask places grass (R), wet sand
## (G), and tonal detail (B), while StyleDirector supplies the sand and foliage
## colours so every art style recolours the islands without new textures.

const MASK_PATH := "res://assets/textures/models/baked/islands_mask.png"
const ORM_PATH := "res://assets/textures/models/baked/islands_orm.png"

## Creates an island terrain shader material with baked mask and occlusion textures.
static func create() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = _shader_code()
	var material := ShaderMaterial.new()
	material.shader = shader
	if ResourceLoader.exists(MASK_PATH):
		material.set_shader_parameter("terrain_mask", load(MASK_PATH))
	if ResourceLoader.exists(ORM_PATH):
		material.set_shader_parameter("terrain_orm", load(ORM_PATH))
	apply_colors(material, Color("d9bb78"), Color("2f7663"))
	return material

## Updates the sand and foliage palette colours on an island terrain material.
static func apply_colors(material: ShaderMaterial, sand: Color, foliage: Color) -> void:
	if material == null:
		return
	material.set_shader_parameter("sand_color", sand)
	material.set_shader_parameter("grass_color", foliage)

static func _shader_code() -> String:
	return """
shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D terrain_mask : hint_default_black, filter_linear_mipmap_anisotropic;
uniform sampler2D terrain_orm : hint_default_white, filter_linear_mipmap_anisotropic;
uniform vec4 sand_color : source_color = vec4(0.85, 0.73, 0.47, 1.0);
uniform vec4 grass_color : source_color = vec4(0.18, 0.46, 0.39, 1.0);

void fragment() {
	vec3 mask = texture(terrain_mask, UV).rgb;
	float occlusion = texture(terrain_orm, UV).r;
	vec3 sand = sand_color.rgb * mix(1.0, 0.62, mask.g);
	vec3 color = mix(sand, grass_color.rgb, mask.r) * (mask.b * 1.08);
	ALBEDO = color;
	ROUGHNESS = mix(0.92, 0.55, mask.g * (1.0 - mask.r));
	SPECULAR = 0.3;
	AO = occlusion;
	AO_LIGHT_AFFECT = 0.5;
}
"""
