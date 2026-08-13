class_name ModelTextureLibrary
extends RefCounted

## Lazy, process-local access to style-specific model texture packs.
##
## Public API for presentation directors and material helpers:
## - get_pack(style, atlas) returns paths, nullable Texture2D maps, availability,
##   and the current/future resolution budgets.
## - get_texture(style, atlas, map) returns a cached Texture2D or null.
## - is_available(...) allows a caller to select an authored fallback cheaply.
## - clear_cache() is intended for editor/test asset refreshes.
## Missing files and missing headless imports are normal fallback states.

const ModelTextureContractScript := preload("res://styles/model_texture_contract.gd")

static var _texture_cache: Dictionary = {}

static func get_texture(style: int, atlas_name: String, map_name: String) -> Texture2D:
	if atlas_name not in ModelTextureContractScript.ATLAS_NAMES or map_name not in ModelTextureContractScript.MAP_NAMES:
		return null
	var path := ModelTextureContractScript.texture_path(style, atlas_name, map_name)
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

static func get_pack(style: int, atlas_name: String) -> Dictionary:
	var normalized_style := clampi(style, 0, ModelTextureContractScript.STYLE_SLUGS.size() - 1)
	if atlas_name not in ModelTextureContractScript.ATLAS_NAMES:
		return _empty_pack(normalized_style, atlas_name)
	var textures: Dictionary = {}
	var paths: Dictionary = {}
	var resolutions: Dictionary = {}
	var available_maps: Array[String] = []
	var missing_maps: Array[String] = []
	var loaded_resolution := Vector2i.ZERO
	for map_name in ModelTextureContractScript.MAP_NAMES:
		var path := ModelTextureContractScript.texture_path(normalized_style, atlas_name, map_name)
		var texture := get_texture(normalized_style, atlas_name, map_name)
		paths[map_name] = path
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
	return {
		"style": normalized_style,
		"style_slug": ModelTextureContractScript.style_slug(normalized_style),
		"atlas": atlas_name,
		"availability": availability,
		"available_maps": available_maps,
		"missing_maps": missing_maps,
		"textures": textures,
		"paths": paths,
		"resolutions": resolutions,
		"expected_resolution": ModelTextureContractScript.shipping_resolution(atlas_name),
		"future_high_resolution": ModelTextureContractScript.future_high_resolution(atlas_name),
		"loaded_resolution": loaded_resolution,
	}

static func is_available(style: int, atlas_name: String, map_name := "") -> bool:
	if map_name.is_empty():
		return get_pack(style, atlas_name).availability != "none"
	return get_texture(style, atlas_name, map_name) != null

static func clear_cache() -> void:
	_texture_cache.clear()

static func _empty_pack(style: int, atlas_name: String) -> Dictionary:
	return {
		"style": style,
		"style_slug": ModelTextureContractScript.style_slug(style),
		"atlas": atlas_name,
		"availability": "none",
		"available_maps": [] as Array[String],
		"missing_maps": [] as Array[String],
		"textures": {},
		"paths": {},
		"resolutions": {},
		"expected_resolution": 0,
		"future_high_resolution": 0,
		"loaded_resolution": Vector2i.ZERO,
	}
