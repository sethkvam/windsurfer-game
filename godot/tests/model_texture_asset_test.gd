extends SceneTree

const TEXTURE_MANIFEST_PATH := "res://assets/textures/models/model_texture_manifest.json"
const HERO_MANIFEST_PATH := "res://assets/models/windsurfer_hero.manifest.json"
const COURSE_MANIFEST_PATH := "res://assets/models/course_kit_manifest.json"
const STYLE_SLUGS := ["coastal_ink", "natural_realism", "stormglass"]
const ATLAS_RESOLUTIONS := {
	"hero_board": 1024,
	"hero_sail": 1024,
	"hero_rider": 1024,
	"course_trim": 512,
	"reef": 512,
}
const MAP_NAMES := ["basecolor", "normal", "orm", "customization", "condition"]
const EXPECTED_TEXTURE_COUNT := 75
const SHIPPING_BYTE_BUDGET := 16 * 1024 * 1024

var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var manifest := _read_json(TEXTURE_MANIFEST_PATH)
	_check(not manifest.is_empty(), "texture manifest is valid JSON")
	_check(manifest.get("schema") == 1, "texture manifest uses schema 1")
	_check(manifest.get("style_list") == STYLE_SLUGS, "manifest declares the exact style list")
	_check(manifest.get("atlas_list") == ATLAS_RESOLUTIONS.keys(), "manifest declares the exact atlas list")
	_check(manifest.get("map_list") == MAP_NAMES, "manifest declares the exact map list")
	var shipping_resolutions: Dictionary = manifest.get("shipping_resolutions", {})
	_check(shipping_resolutions.size() == ATLAS_RESOLUTIONS.size(), "manifest declares exactly five shipping resolutions")
	for atlas_name in ATLAS_RESOLUTIONS:
		_check(int(shipping_resolutions.get(atlas_name, 0)) == int(ATLAS_RESOLUTIONS[atlas_name]), "manifest declares shipping resolution for %s" % atlas_name)

	var entries: Array = manifest.get("textures", [])
	var entries_by_slot := {}
	var observed_bytes := 0
	for entry_value in entries:
		var entry: Dictionary = entry_value
		var slot := "%s/%s/%s" % [entry.get("style", ""), entry.get("atlas", ""), entry.get("map", "")]
		_check(not entries_by_slot.has(slot), "texture slot is unique: %s" % slot)
		entries_by_slot[slot] = entry
		observed_bytes += _validate_texture_entry(entry)

	_check(entries.size() == EXPECTED_TEXTURE_COUNT, "manifest contains exactly 75 texture entries")
	_check(manifest.get("texture_count") == EXPECTED_TEXTURE_COUNT, "manifest texture count is exactly 75")
	_check(observed_bytes == manifest.get("total_shipping_bytes"), "manifest shipping bytes match source PNG bytes")
	_check(observed_bytes <= SHIPPING_BYTE_BUDGET, "source texture pack remains within the 16 MiB integrated-GPU budget")

	for style_slug in STYLE_SLUGS:
		var style_png_count := 0
		for file_name in DirAccess.get_files_at("res://assets/textures/models/%s" % style_slug):
			if file_name.ends_with(".png"):
				style_png_count += 1
		_check(style_png_count == 25, "%s contains exactly 25 PNGs" % style_slug)
		for atlas_name in ATLAS_RESOLUTIONS:
			for map_name in MAP_NAMES:
				var expected_slot := "%s/%s/%s" % [style_slug, atlas_name, map_name]
				_check(entries_by_slot.has(expected_slot), "matrix contains %s" % expected_slot)

	_validate_distinct_style_identity(entries_by_slot)
	_validate_hero_uv_manifest(_read_json(HERO_MANIFEST_PATH))
	_validate_course_uv_manifest(_read_json(COURSE_MANIFEST_PATH))

	if _failures == 0:
		print("PASS model_texture_asset_test")
	quit(_failures)

func _validate_texture_entry(entry: Dictionary) -> int:
	var project_path := str(entry.get("file", "")).trim_prefix("godot/")
	var resource_path := "res://%s" % project_path
	var style_slug := str(entry.get("style", ""))
	var atlas_name := str(entry.get("atlas", ""))
	var map_name := str(entry.get("map", ""))
	var label := "%s/%s/%s" % [style_slug, atlas_name, map_name]
	_check(style_slug in STYLE_SLUGS and atlas_name in ATLAS_RESOLUTIONS and map_name in MAP_NAMES, "entry uses contracted names: %s" % label)
	_check(FileAccess.file_exists(resource_path), "source PNG exists: %s" % label)
	_check(FileAccess.file_exists(resource_path + ".import"), "import sidecar exists: %s" % label)

	var expected_resolution := int(ATLAS_RESOLUTIONS.get(atlas_name, 0))
	var source_dimensions := _png_dimensions(resource_path)
	_check(source_dimensions == Vector2i(expected_resolution, expected_resolution), "source PNG signature and dimensions match contract: %s" % label)
	_check(entry.get("width") == expected_resolution and entry.get("height") == expected_resolution, "manifest dimensions match contract: %s" % label)
	_check(entry.get("channels") == "RGBA8", "manifest records RGBA8: %s" % label)

	var source := FileAccess.open(resource_path, FileAccess.READ)
	var source_bytes := source.get_length() if source != null else -1
	_check(source_bytes == entry.get("bytes"), "manifest byte count matches source: %s" % label)
	_check(FileAccess.get_sha256(resource_path) == entry.get("sha256"), "manifest SHA-256 matches source: %s" % label)

	var import_text := FileAccess.get_file_as_string(resource_path + ".import")
	_check(import_text.contains("\"vram_texture\": true"), "VRAM texture metadata is enabled: %s" % label)
	_check(import_text.contains("compress/mode=2"), "VRAM compression is enabled: %s" % label)
	_check(import_text.contains("compress/high_quality=false"), "integrated-GPU compatible compression is selected: %s" % label)
	_check(import_text.contains("mipmaps/generate=true"), "mipmaps are enabled: %s" % label)
	_check(import_text.contains("compress/normal_map=%d" % (1 if map_name == "normal" else 0)), "normal-map hint matches map role: %s" % label)
	if map_name == "normal":
		_check(import_text.contains("process/normal_map_invert_y=false"), "OpenGL normal Y remains uninverted: %s" % label)
	return maxi(source_bytes, 0)

func _validate_distinct_style_identity(entries_by_slot: Dictionary) -> void:
	for atlas_name in ATLAS_RESOLUTIONS:
		for map_name in MAP_NAMES:
			var hashes := {}
			for style_slug in STYLE_SLUGS:
				var slot := "%s/%s/%s" % [style_slug, atlas_name, map_name]
				var entry: Dictionary = entries_by_slot.get(slot, {})
				hashes[entry.get("sha256", "")] = true
			_check(hashes.size() == STYLE_SLUGS.size(), "styles have distinct authored identity for %s/%s" % [atlas_name, map_name])

func _validate_hero_uv_manifest(manifest: Dictionary) -> void:
	_check(not manifest.is_empty(), "hero model manifest is valid JSON")
	_check(manifest.get("texture_manifest") == "godot/assets/textures/models/model_texture_manifest.json", "hero links the texture manifest")
	var coverage: Dictionary = manifest.get("uv_coverage", {})
	_validate_uv_coverage(coverage, "windsurfer hero")
	var atlas_counts: Dictionary = coverage.get("atlas_mesh_counts", {})
	_check(atlas_counts.size() == 3, "hero UV coverage assigns exactly three hero atlases")
	_check(int(atlas_counts.get("hero_board", 0)) == 44, "hero board atlas covers 44 meshes")
	_check(int(atlas_counts.get("hero_rider", 0)) == 14, "hero rider atlas covers 14 meshes")
	_check(int(atlas_counts.get("hero_sail", 0)) == 11, "hero sail atlas covers 11 meshes")

func _validate_course_uv_manifest(manifest: Dictionary) -> void:
	_check(not manifest.is_empty(), "course model manifest is valid JSON")
	_check(manifest.get("texture_manifest") == "godot/assets/textures/models/model_texture_manifest.json", "course kit links the texture manifest")
	var assets: Dictionary = manifest.get("assets", {})
	_check(assets.size() == 4 and manifest.get("asset_count") == 4, "course kit contains exactly four assets")
	for asset_name in ["WindwardBeacon", "CourseGate", "CourseBuoy", "ReefRock"]:
		var asset: Dictionary = assets.get(asset_name, {})
		_validate_uv_coverage(asset.get("uv_coverage", {}), asset_name)

func _validate_uv_coverage(coverage: Dictionary, label: String) -> void:
	var mesh_count := int(coverage.get("mesh_count", 0))
	_check(mesh_count > 0, "%s reports generated meshes" % label)
	_check(coverage.get("meshes_with_uv0") == mesh_count, "%s has UV0 on every mesh" % label)
	_check(coverage.get("meshes_with_finite_uv0") == mesh_count, "%s has finite UV0 on every mesh" % label)
	_check(coverage.get("meshes_with_nonzero_uv_area") == mesh_count, "%s has non-zero UV area on every mesh" % label)
	_check(float(coverage.get("total_uv_area", 0.0)) > 0.0, "%s has positive aggregate UV area" % label)
	_check(coverage.get("uv_layer") == "UVMap", "%s uses the contracted UV layer" % label)
	_check(coverage.get("tangent_basis") == "MikkTSpace-compatible UV0", "%s records tangent-ready UV geometry" % label)

func _read_json(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}

func _png_dimensions(path: String) -> Vector2i:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return Vector2i.ZERO
	var header := file.get_buffer(24)
	if header.size() != 24 or header.slice(0, 8) != PackedByteArray([137, 80, 78, 71, 13, 10, 26, 10]):
		return Vector2i.ZERO
	var width := (header[16] << 24) | (header[17] << 16) | (header[18] << 8) | header[19]
	var height := (header[20] << 24) | (header[21] << 16) | (header[22] << 8) | header[23]
	return Vector2i(width, height)

func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error("FAIL: " + message)
