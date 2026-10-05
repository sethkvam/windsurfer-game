extends "res://tests/test_case.gd"

const ModelTextureContractScript := preload("res://styles/model_texture_contract.gd")
const ModelTextureLibraryScript := preload("res://styles/model_texture_library.gd")
const ModelSurfaceMaterialScript := preload("res://styles/model_surface_material.gd")

var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	ModelTextureLibraryScript.clear_cache()
	var missing := ModelTextureLibraryScript.get_pack(0, "not_an_atlas")
	_check(missing.availability == "none" and missing.textures.is_empty(), "invalid atlases return an empty fallback pack")
	_check(ModelTextureLibraryScript.get_texture(0, "hero_board", "not_a_map") == null, "invalid map names never attempt a load")
	_check(ModelTextureContractScript.tier_for_graphics_quality(0) == "standard" and ModelTextureContractScript.tier_for_graphics_quality(1) == "standard" and ModelTextureContractScript.tier_for_graphics_quality(2) == "high", "only High graphics opts into the larger texture tier")
	_check(ModelTextureContractScript.texture_path(0, "hero_board", "basecolor", "invalid").contains("/coastal_ink/"), "invalid tier input is bounded to Standard")

	var available_by_map: Dictionary = {}
	for map_name in ModelTextureContractScript.MAP_NAMES:
		available_by_map[map_name] = []
	for graphics_quality in [1, 2]:
		var tier := ModelTextureContractScript.tier_for_graphics_quality(graphics_quality)
		for style in ModelTextureContractScript.STYLE_SLUGS.size():
			for atlas_name in ModelTextureContractScript.ATLAS_NAMES:
				var pack := ModelTextureLibraryScript.get_pack(style, atlas_name, graphics_quality)
				var all_maps_imported := true
				for map_name in ModelTextureContractScript.MAP_NAMES:
					all_maps_imported = all_maps_imported and FileAccess.file_exists(ModelTextureContractScript.texture_path(style, atlas_name, map_name, tier) + ".import")
				_check(pack.style_slug == ModelTextureContractScript.style_slug(style), "pack reports style %s" % pack.style_slug)
				_check(pack.atlas == atlas_name, "pack reports atlas %s" % atlas_name)
				_check(pack.requested_tier == tier, "pack reports requested %s tier" % tier)
				_check(pack.expected_resolution == ModelTextureContractScript.resolution(atlas_name, tier), "%s pack reports its resolution for %s" % [tier, atlas_name])
				_check(pack.standard_resolution == ModelTextureContractScript.standard_resolution(atlas_name) and pack.high_resolution == ModelTextureContractScript.high_resolution(atlas_name), "pack exposes both resolution budgets for %s" % atlas_name)
				_check(pack.availability in ["none", "partial", "complete"], "pack reports bounded availability")
				if all_maps_imported:
					_check(pack.availability == "complete" and pack.effective_tier == tier, "fully imported %s/%s pack reports complete tier availability" % [tier, atlas_name])
				for map_name in ModelTextureContractScript.MAP_NAMES:
					var expected_path := ModelTextureContractScript.texture_path(style, atlas_name, map_name, tier)
					_check(pack.requested_paths[map_name] == expected_path, "pack reports deterministic requested path for %s/%s/%s" % [tier, atlas_name, map_name])
					var texture: Texture2D = pack.textures.get(map_name)
					if FileAccess.file_exists(expected_path + ".import"):
						_check(texture != null and pack.paths[map_name] == expected_path and pack.map_tiers[map_name] == tier, "an imported %s/%s/%s map wins over fallback" % [tier, atlas_name, map_name])
					if texture != null:
						_check(texture.resource_path == pack.paths[map_name], "loaded texture retains its selected resource path")
						_check(pack.resolutions[map_name] == texture.get_size(), "pack reports the loaded map resolution")
						if pack.map_tiers[map_name] == tier:
							_check(texture.get_width() == pack.expected_resolution and texture.get_height() == pack.expected_resolution, "loaded map matches the requested tier resolution")
						_check(ModelTextureLibraryScript.get_texture(style, atlas_name, map_name, graphics_quality) == texture, "lazy cache reuses texture identity")
						available_by_map[map_name].append(texture)
					else:
						_check(pack.resolutions[map_name] == Vector2i.ZERO, "missing maps report zero loaded resolution")

	# When concurrently generated assets are present, no two style paths may
	# alias the same imported texture. With no assets, the same test still proves
	# the procedural fallback contract above.
	for map_name in available_by_map:
		var textures: Array = available_by_map[map_name]
		for first in textures.size():
			for second in range(first + 1, textures.size()):
				if textures[first].resource_path == textures[second].resource_path:
					continue # Same map path can occur across different atlases only in malformed input.
				_check(textures[first] != textures[second], "distinct %s paths load distinct texture resources" % map_name)

	_test_surface_material_seam()

	if _failures == 0:
		print("PASS model_texture_runtime_test")
	quit(_failures)

func _test_surface_material_seam() -> void:
	var source := StandardMaterial3D.new()
	source.albedo_color = Color(0.34, 0.48, 0.67, 0.63)
	source.roughness = 0.54
	source.metallic = 0.12
	source.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	source.cull_mode = BaseMaterial3D.CULL_DISABLED
	source.emission_enabled = true
	source.emission = Color(0.1, 0.2, 0.3)
	source.emission_energy_multiplier = 1.4
	var authored_albedo := GradientTexture2D.new()
	source.albedo_texture = authored_albedo
	var basecolor := GradientTexture2D.new()
	var normal := GradientTexture2D.new()
	var orm := GradientTexture2D.new()
	var customization := GradientTexture2D.new()
	var condition_map := GradientTexture2D.new()
	var pack := {
		"textures": {
			"basecolor": basecolor,
			"normal": normal,
			"orm": orm,
			"customization": customization,
			"condition": condition_map,
		},
		"availability": "complete",
	}
	var pristine := ModelSurfaceMaterialScript.create(source, pack, Color("e35b6f"), {}, 0.36)
	_check(pristine != source and source.albedo_texture == authored_albedo, "surface seam shallow-copies without mutating its source")
	_check(pristine.albedo_texture == basecolor and pristine.normal_texture == normal and pristine.normal_enabled, "surface seam applies basecolor and normal maps")
	_check(pristine.ao_texture == orm and pristine.roughness_texture == orm and pristine.metallic_texture == orm, "surface seam shares the ORM texture")
	_check(pristine.ao_texture_channel == BaseMaterial3D.TEXTURE_CHANNEL_RED and pristine.roughness_texture_channel == BaseMaterial3D.TEXTURE_CHANNEL_GREEN and pristine.metallic_texture_channel == BaseMaterial3D.TEXTURE_CHANNEL_BLUE, "surface seam selects R AO, G roughness, and B metallic")
	_check(pristine.ao_enabled and pristine.detail_enabled and pristine.detail_mask == customization, "surface seam enables AO and the customization mask")
	_check(pristine.get_meta("model_condition_texture") == condition_map, "surface seam exposes the authored condition mask")
	_check(pristine.transparency == source.transparency and pristine.cull_mode == source.cull_mode and pristine.emission_enabled and pristine.emission.is_equal_approx(source.emission) and is_equal_approx(pristine.emission_energy_multiplier, 1.4), "surface seam preserves transparency, culling, and emission")

	var wet := ModelSurfaceMaterialScript.create(source, pack, Color("e35b6f"), {"wetness": 1.0}, 0.36)
	var salty := ModelSurfaceMaterialScript.create(source, pack, Color("e35b6f"), {"salt": 1.0}, 0.36)
	var faded := ModelSurfaceMaterialScript.create(source, pack, Color("e35b6f"), {"sun_fade": 1.0}, 0.36)
	var abraded := ModelSurfaceMaterialScript.create(source, pack, Color("e35b6f"), {"abrasion": 1.0}, 0.36)
	_check(wet.albedo_color.get_luminance() < pristine.albedo_color.get_luminance() and wet.roughness < pristine.roughness, "wetness monotonically darkens and smooths")
	_check(salty.albedo_color.get_luminance() > pristine.albedo_color.get_luminance() and salty.roughness > pristine.roughness, "salt monotonically adds pale rough residue")
	_check(faded.albedo_color.get_luminance() > pristine.albedo_color.get_luminance() and _saturation(faded.albedo_color) < _saturation(pristine.albedo_color), "sun fade lightens and desaturates")
	_check(abraded.roughness > pristine.roughness and abraded.roughness <= pristine.roughness + 0.16, "abrasion adds only modest roughness")
	var fallback := ModelSurfaceMaterialScript.create(null, {}, Color("50768c"), {}, 0.5)
	_check(fallback != null and fallback.albedo_texture == null and fallback.roughness >= 0.08 and fallback.roughness <= 0.96, "missing maps and authored materials construct a bounded procedural fallback")
	var course_source := StandardMaterial3D.new()
	course_source.albedo_texture = GradientTexture2D.new()
	var course_surface := ModelSurfaceMaterialScript.create_for_style(course_source, 0, "course_trim", Color("d36c47"), {"salt": 0.3})
	var course_basecolor := ModelTextureLibraryScript.get_texture(0, "course_trim", "basecolor")
	var expected_course_texture: Texture2D = course_basecolor if course_basecolor != null else course_source.albedo_texture
	_check(course_surface.albedo_texture == expected_course_texture, "generic course and reef API selects style maps or authored fallback")
	_check(course_surface.get_meta("model_texture_availability") in ["none", "partial", "complete"], "generic surface API exposes pack availability")
	var high_course_surface := ModelSurfaceMaterialScript.create_for_style(course_source, 0, "course_trim", Color("d36c47"), {}, 0.64, 2)
	var high_course_texture := ModelTextureLibraryScript.get_texture(0, "course_trim", "basecolor", 2)
	_check(high_course_surface.albedo_texture == high_course_texture and high_course_surface.get_meta("model_texture_tier") in ["high", "standard", "mixed"], "generic surface API selects High with a safe Standard fallback")

func _saturation(color: Color) -> float:
	return maxf(color.r, maxf(color.g, color.b)) - minf(color.r, minf(color.g, color.b))

func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures += 1
		push_error("FAIL: " + message)
