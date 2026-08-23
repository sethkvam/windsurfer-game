class_name ModelTextureLibrary
extends RefCounted

## Lazy, process-local access to style-specific model texture packs.
##
## Public API for presentation directors and material helpers:
## - get_pack(style, atlas, graphics_quality) returns paths, nullable Texture2D
##   maps, availability, selected tier, and both resolution budgets.
## - get_texture(style, atlas, map, graphics_quality) returns a cached Texture2D
##   or null. High falls back map-by-map to Standard when an optional asset is
##   absent, so an incomplete add-on can never break model presentation.
## - is_available(...) allows a caller to select an authored fallback cheaply.
## - clear_cache() is intended for editor/test asset refreshes.
## Missing files and missing headless imports are normal fallback states.

const ModelTextureContractScript := preload("res://styles/model_texture_contract.gd")

static var _texture_cache: Dictionary = {}

static func get_texture(
	style: int,
	atlas_name: String,
	map_name: String,
	graphics_quality := 1
) -> Texture2D:
	if atlas_name not in ModelTextureContractScript.ATLAS_NAMES or map_name not in ModelTextureContractScript.MAP_NAMES:
		return null
	return _resolve_texture(style, atlas_name, map_name, graphics_quality).texture

static func _load_texture(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if _texture_cache.has(path):
		return _texture_cache[path] as Texture2D
	var texture: Texture2D = null
	# ResourceLoader.exists is safe when source PNGs have not arrived or the
	# headless importer has no generated cache yet. A failed typed load remains a
	# nullable fallback and is cached so a large prop batch does not retry it.
	if ResourceLoader.exists(path, "Texture2D"):
		var resource := ResourceLoader.load(path, "Texture2D", ResourceLoader.CACHE_MODE_REUSE)
		if resource is Texture2D:
			texture = resource as Texture2D
	_texture_cache[path] = texture
	return texture

static func _resolve_texture(
	style: int,
	atlas_name: String,
	map_name: String,
	graphics_quality: int
) -> Dictionary:
	var requested_tier := ModelTextureContractScript.tier_for_graphics_quality(graphics_quality)
	var requested_path := ModelTextureContractScript.texture_path(style, atlas_name, map_name, requested_tier)
	var texture := _load_texture(requested_path)
	if texture != null:
		return {"texture": texture, "path": requested_path, "tier": requested_tier}
	if requested_tier == ModelTextureContractScript.HIGH_TIER:
		var fallback_path := ModelTextureContractScript.texture_path(
			style, atlas_name, map_name, ModelTextureContractScript.STANDARD_TIER
		)
		texture = _load_texture(fallback_path)
		if texture != null:
			return {"texture": texture, "path": fallback_path, "tier": ModelTextureContractScript.STANDARD_TIER}
	return {"texture": null, "path": requested_path, "tier": "none"}

static func get_pack(style: int, atlas_name: String, graphics_quality := 1) -> Dictionary:
	var normalized_style := clampi(style, 0, ModelTextureContractScript.STYLE_SLUGS.size() - 1)
	if atlas_name not in ModelTextureContractScript.ATLAS_NAMES:
		return _empty_pack(normalized_style, atlas_name, graphics_quality)
	var requested_tier := ModelTextureContractScript.tier_for_graphics_quality(graphics_quality)
	var textures: Dictionary = {}
	var paths: Dictionary = {}
	var requested_paths: Dictionary = {}
	var resolutions: Dictionary = {}
	var map_tiers: Dictionary = {}
	var available_maps: Array[String] = []
	var missing_maps: Array[String] = []
	var loaded_resolution := Vector2i.ZERO
	for map_name in ModelTextureContractScript.MAP_NAMES:
		var resolved := _resolve_texture(normalized_style, atlas_name, map_name, graphics_quality)
		var texture: Texture2D = resolved.texture
		paths[map_name] = resolved.path
		requested_paths[map_name] = ModelTextureContractScript.texture_path(
			normalized_style, atlas_name, map_name, requested_tier
		)
		map_tiers[map_name] = resolved.tier
		textures[map_name] = texture
		if texture != null:
			available_maps.append(map_name)
			resolutions[map_name] = texture.get_size()
			if loaded_resolution == Vector2i.ZERO:
				loaded_resolution = texture.get_size()
		else:
			missing_maps.append(map_name)
			resolutions[map_name] = Vector2i.ZERO
	var availability := "none"
	if available_maps.size() == ModelTextureContractScript.MAP_NAMES.size():
		availability = "complete"
	elif not available_maps.is_empty():
		availability = "partial"
	var effective_tier := _effective_tier(map_tiers, available_maps.size())
	return {
		"style": normalized_style,
		"style_slug": ModelTextureContractScript.style_slug(normalized_style),
		"atlas": atlas_name,
		"availability": availability,
		"requested_tier": requested_tier,
		"effective_tier": effective_tier,
		"map_tiers": map_tiers,
		"available_maps": available_maps,
		"missing_maps": missing_maps,
		"textures": textures,
		"paths": paths,
		"requested_paths": requested_paths,
		"resolutions": resolutions,
		"expected_resolution": ModelTextureContractScript.resolution(atlas_name, requested_tier),
		"standard_resolution": ModelTextureContractScript.standard_resolution(atlas_name),
		"high_resolution": ModelTextureContractScript.high_resolution(atlas_name),
		"loaded_resolution": loaded_resolution,
	}

static func is_available(style: int, atlas_name: String, map_name := "", graphics_quality := 1) -> bool:
	if map_name.is_empty():
		return get_pack(style, atlas_name, graphics_quality).availability != "none"
	return get_texture(style, atlas_name, map_name, graphics_quality) != null

static func clear_cache() -> void:
	_texture_cache.clear()

static func _effective_tier(map_tiers: Dictionary, available_count: int) -> String:
	if available_count <= 0:
		return "none"
	var observed := {}
	for tier in map_tiers.values():
		if tier != "none":
			observed[tier] = true
	return str(observed.keys()[0]) if observed.size() == 1 else "mixed"

static func _empty_pack(style: int, atlas_name: String, graphics_quality: int) -> Dictionary:
	var requested_tier := ModelTextureContractScript.tier_for_graphics_quality(graphics_quality)
	return {
		"style": style,
		"style_slug": ModelTextureContractScript.style_slug(style),
		"atlas": atlas_name,
		"availability": "none",
		"requested_tier": requested_tier,
		"effective_tier": "none",
		"map_tiers": {},
		"available_maps": [] as Array[String],
		"missing_maps": [] as Array[String],
		"textures": {},
		"paths": {},
		"requested_paths": {},
		"resolutions": {},
		"expected_resolution": 0,
		"standard_resolution": 0,
		"high_resolution": 0,
		"loaded_resolution": Vector2i.ZERO,
	}
