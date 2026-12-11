class_name ModelTextureLibrary
extends RefCounted

## Lazy, process-local cache for style-specific model texture packs.
## High-tier requests fall back map-by-map to Standard when a high-resolution
## map is absent, and missing files or headless imports resolve cleanly to null.

static var _texture_cache: Dictionary = {}

## Returns the cached Texture2D for style, atlas_name, and map_name at the tier
## matching graphics_quality, falling back to Standard or null if unavailable.
static func get_texture(
	style: int,
	atlas_name: String,
	map_name: String,
	graphics_quality := 1
) -> Texture2D:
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
	var requested_tier := ModelTextureContract.tier_for_graphics_quality(graphics_quality)
	var requested_path := ModelTextureContract.texture_path(style, atlas_name, map_name, requested_tier)
	var texture := _load_texture(requested_path)
	if texture != null:
		return {"texture": texture, "path": requested_path, "tier": requested_tier}
	if requested_tier == ModelTextureContract.HIGH_TIER:
		var fallback_path := ModelTextureContract.texture_path(
			style, atlas_name, map_name, ModelTextureContract.STANDARD_TIER
		)
		texture = _load_texture(fallback_path)
		if texture != null:
			return {"texture": texture, "path": fallback_path, "tier": ModelTextureContract.STANDARD_TIER}
	return {"texture": null, "path": requested_path, "tier": "none"}

## Loads and describes the requested map_names for style and atlas_name at the
## tier matching graphics_quality. Callers should pass only maps their shader
## samples so unsampled maps stay unloaded.
static func get_pack(
	style: int,
	atlas_name: String,
	graphics_quality := 1,
	map_names: Array = ModelTextureContract.MAP_NAMES
) -> Dictionary:
	var normalized_style := clampi(style, 0, ModelTextureContract.STYLE_SLUGS.size() - 1)
	var requested_tier := ModelTextureContract.tier_for_graphics_quality(graphics_quality)
	var textures: Dictionary = {}
	var paths: Dictionary = {}
	var resolutions: Dictionary = {}
	var map_tiers: Dictionary = {}
	var available_count := 0
	if atlas_name in ModelTextureContract.ATLAS_NAMES:
		for map_name in map_names:
			var resolved := _resolve_texture(normalized_style, atlas_name, map_name, graphics_quality)
			var texture: Texture2D = resolved.texture
			paths[map_name] = resolved.path
			map_tiers[map_name] = resolved.tier
			textures[map_name] = texture
			if texture != null:
				available_count += 1
				resolutions[map_name] = texture.get_size()
			else:
				resolutions[map_name] = Vector2i.ZERO
	var availability := "none"
	if available_count > 0:
		availability = "complete" if available_count == map_names.size() else "partial"
	return {
		"style": normalized_style,
		"style_slug": ModelTextureContract.style_slug(normalized_style),
		"atlas": atlas_name,
		"availability": availability,
		"requested_tier": requested_tier,
		"effective_tier": _effective_tier(map_tiers, available_count),
		"map_tiers": map_tiers,
		"textures": textures,
		"paths": paths,
		"resolutions": resolutions,
		"expected_resolution": ModelTextureContract.resolution(atlas_name, requested_tier),
	}

## Drops all cached texture lookups so tests or asset refreshes reload from disk.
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
