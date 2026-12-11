class_name ModelSurfaceMaterial
extends RefCounted

## Builds and updates runtime-owned StandardMaterial3D instances for textured
## boards, riders, course props, landmarks, and reefs. Authored source materials
## are shallow-copied so Texture resources stay shared while scalar and color
## writes stay runtime-local.
##
## create() constructs a conditioned material, while update_condition() and
## update_mesh_condition() update existing runtime materials in place without
## accumulating color or roughness drift.

const PRISTINE_COLOR_META := &"_model_pristine_albedo_v1"
const PRISTINE_ROUGHNESS_META := &"_model_pristine_roughness_v1"
const TEXTURE_AVAILABILITY_META := &"model_texture_availability"
const TEXTURE_TIER_META := &"model_texture_tier"
## Texture maps sampled by StandardMaterial3D. Equipment condition shifts color
## and roughness uniformly, so the condition mask stays unloaded here.
const DRAWN_MAPS := ["basecolor", "normal", "orm", "customization"]

static var _solid_tint_cache: Dictionary = {}

## Convenience helper for StyleDirector and PropBatcher callers that loads the
## style texture pack for atlas_name and builds a conditioned StandardMaterial3D.
static func create_for_style(
	source: Material,
	art_style: int,
	atlas_name: String,
	tint: Color,
	condition: Dictionary = {},
	tint_strength := 0.64,
	graphics_quality := 1
) -> StandardMaterial3D:
	return create(
		source,
		ModelTextureLibrary.get_pack(art_style, atlas_name, graphics_quality, DRAWN_MAPS),
		tint,
		condition,
		tint_strength
	)

## Builds a runtime-owned StandardMaterial3D from source, applies maps from
## texture_pack and livery tinting, records pristine color/roughness metadata,
## and applies the initial equipment condition.
static func create(
	source: Material,
	texture_pack: Dictionary,
	tint: Color,
	condition: Dictionary = {},
	tint_strength := 0.64,
	detail_opacity := 0.78
) -> StandardMaterial3D:
	var material: StandardMaterial3D
	if source is StandardMaterial3D:
		# Shallow duplication preserves importer settings and texture identity
		# while keeping all scalar and color writes runtime-local.
		material = (source as StandardMaterial3D).duplicate(false) as StandardMaterial3D
	else:
		material = _fallback_material()

	var textures: Dictionary = texture_pack.get("textures", {})
	var basecolor := textures.get("basecolor") as Texture2D
	var normal := textures.get("normal") as Texture2D
	var orm := textures.get("orm") as Texture2D
	var customization := textures.get("customization") as Texture2D
	if basecolor != null:
		material.albedo_texture = basecolor
	if normal != null:
		material.normal_enabled = true
		material.normal_texture = normal
	if orm != null:
		material.ao_enabled = true
		material.ao_texture = orm
		material.ao_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		material.roughness_texture = orm
		material.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
		material.metallic_texture = orm
		material.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE
	if customization != null:
		# White mask texels receive the caller's livery tint while black texels
		# retain the style-specific base color art.
		material.detail_enabled = true
		material.detail_mask = customization
		material.detail_blend_mode = BaseMaterial3D.BLEND_MODE_MIX
		material.detail_albedo = _solid_tint_texture(tint, detail_opacity)
	material.set_meta(TEXTURE_AVAILABILITY_META, str(texture_pack.get("availability", "none")))
	material.set_meta(TEXTURE_TIER_META, str(texture_pack.get("effective_tier", "none")))

	var authored := material.albedo_color
	var target := Color(tint.r, tint.g, tint.b, authored.a)
	var tinted := authored.lerp(target, clampf(tint_strength, 0.0, 1.0))
	material.albedo_color = Color(
		clampf(tinted.r, 0.025, 0.97),
		clampf(tinted.g, 0.025, 0.97),
		clampf(tinted.b, 0.025, 0.97),
		authored.a
	)
	material.roughness = clampf(material.roughness, 0.08, 0.96)
	material.metallic = clampf(material.metallic, 0.0, 0.85)
	material.set_meta(PRISTINE_COLOR_META, material.albedo_color)
	material.set_meta(PRISTINE_ROUGHNESS_META, material.roughness)
	update_condition(material, condition)
	return material

## Updates a material created by create() in place from its stored pristine base.
## Materials without pristine metadata are left untouched.
static func update_condition(material: StandardMaterial3D, condition: Dictionary) -> void:
	if material == null or not material.has_meta(PRISTINE_COLOR_META):
		return
	var pristine_color: Color = material.get_meta(PRISTINE_COLOR_META)
	var pristine_roughness := float(material.get_meta(PRISTINE_ROUGHNESS_META))
	var state := WeatherContract.sanitize_condition(condition)
	var color := pristine_color
	# Wet laminate and fabric are slightly darker and optically smoother.
	color = color.darkened(0.18 * float(state.wetness))
	var roughness := pristine_roughness - 0.16 * float(state.wetness)
	# Salt adds a restrained pale film rather than opaque white paint.
	var residue := Color(0.91, 0.93, 0.88, color.a)
	color = color.lerp(residue, 0.16 * float(state.salt))
	roughness += 0.15 * float(state.salt)
	# UV exposure removes chroma before lifting brightness.
	var luminance := color.get_luminance()
	var neutral := Color(luminance, luminance, luminance, color.a)
	color = color.lerp(neutral, 0.30 * float(state.sun_fade))
	color = color.lightened(0.12 * float(state.sun_fade))
	# Abrasion stays modest so worn surfaces do not read as chalk.
	roughness += 0.10 * float(state.abrasion)
	material.albedo_color = Color(
		clampf(color.r, 0.018, 0.98),
		clampf(color.g, 0.018, 0.98),
		clampf(color.b, 0.018, 0.98),
		pristine_color.a
	)
	material.roughness = clampf(roughness, 0.08, 0.96)
	material.set_meta("equipment_condition", state)

## Updates every material created by create() on mesh_instance, covering both
## material_override and per-surface override slots.
static func update_mesh_condition(mesh_instance: MeshInstance3D, condition: Dictionary) -> void:
	update_condition(mesh_instance.material_override as StandardMaterial3D, condition)
	for surface_index in mesh_instance.get_surface_override_material_count():
		update_condition(mesh_instance.get_surface_override_material(surface_index) as StandardMaterial3D, condition)

static func _fallback_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.64, 0.67, 0.68, 1.0)
	material.roughness = 0.58
	material.metallic = 0.02
	material.metallic_specular = 0.42
	return material

static func _solid_tint_texture(tint: Color, opacity := 0.78) -> Texture2D:
	var bounded := Color(
		clampf(tint.r, 0.0, 1.0),
		clampf(tint.g, 0.0, 1.0),
		clampf(tint.b, 0.0, 1.0),
		clampf(opacity, 0.0, 1.0)
	)
	var key := bounded.to_html(true)
	if _solid_tint_cache.has(key):
		return _solid_tint_cache[key] as Texture2D
	var image := Image.create(1, 1, false, Image.FORMAT_RGBA8)
	image.fill(bounded)
	var texture := ImageTexture.create_from_image(image)
	_solid_tint_cache[key] = texture
	return texture
