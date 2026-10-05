extends "res://tests/test_case.gd"

const TEXTURE_MANIFEST_PATH := "res://assets/textures/models/model_texture_manifest.json"
const HERO_MANIFEST_PATH := "res://assets/models/windsurfer_hero.manifest.json"
const COURSE_MANIFEST_PATH := "res://assets/models/course_kit_manifest.json"
const STYLE_SLUGS := ["coastal_ink", "natural_realism", "stormglass"]
const TIER_RESOLUTIONS := {
	"standard": {
		"hero_board": 1024,
		"hero_sail": 1024,
		"hero_rider": 1024,
		"course_trim": 512,
		"reef": 512,
	},
	"high": {
		"hero_board": 2048,
		"hero_sail": 2048,
		"hero_rider": 2048,
		"course_trim": 1024,
		"reef": 1024,
	},
}
const MAP_NAMES := ["basecolor", "normal", "orm", "customization", "condition"]
const EXPECTED_TEXTURE_COUNT_PER_TIER := 75
const STANDARD_BYTE_BUDGET := 16 * 1024 * 1024
const HIGH_BYTE_BUDGET := 64 * 1024 * 1024

var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var manifest := _read_json(TEXTURE_MANIFEST_PATH)
	_check(not manifest.is_empty(), "texture manifest is valid JSON")
	_check(manifest.get("schema") == 2, "texture manifest uses tiered schema 2")
	_check(manifest.get("style_list") == STYLE_SLUGS, "manifest declares the exact style list")
	_check(manifest.get("atlas_list") == (TIER_RESOLUTIONS.standard as Dictionary).keys(), "manifest declares the exact atlas list")
	_check(manifest.get("map_list") == MAP_NAMES, "manifest declares the exact map list")
	_check(manifest.get("tier_list") == TIER_RESOLUTIONS.keys(), "manifest declares Standard then High tiers")
	var manifest_tiers: Dictionary = manifest.get("tier_resolutions", {})
	for tier in TIER_RESOLUTIONS:
		var expected_resolutions: Dictionary = TIER_RESOLUTIONS[tier]
		var declared_resolutions: Dictionary = manifest_tiers.get(tier, {})
		_check(declared_resolutions.size() == expected_resolutions.size(), "manifest declares exactly five %s resolutions" % tier)
		for atlas_name in expected_resolutions:
			_check(int(declared_resolutions.get(atlas_name, 0)) == int(expected_resolutions[atlas_name]), "manifest declares %s resolution for %s" % [tier, atlas_name])

	var entries: Array = manifest.get("textures", [])
	var entries_by_slot := {}
	var observed_bytes_by_tier := {"standard": 0, "high": 0}
	for entry_value in entries:
		var entry: Dictionary = entry_value
		var tier := str(entry.get("tier", ""))
		var slot := "%s/%s/%s/%s" % [tier, entry.get("style", ""), entry.get("atlas", ""), entry.get("map", "")]
		_check(not entries_by_slot.has(slot), "texture slot is unique: %s" % slot)
		entries_by_slot[slot] = entry
		observed_bytes_by_tier[tier] = int(observed_bytes_by_tier.get(tier, 0)) + _validate_texture_entry(entry)

	var expected_total := EXPECTED_TEXTURE_COUNT_PER_TIER * TIER_RESOLUTIONS.size()
	_check(entries.size() == expected_total, "manifest contains exactly 150 tiered texture entries")
	_check(manifest.get("texture_count") == expected_total, "manifest texture count is exactly 150")
	var declared_counts: Dictionary = manifest.get("texture_count_by_tier", {})
	var declared_bytes: Dictionary = manifest.get("total_bytes_by_tier", {})
	for tier in TIER_RESOLUTIONS:
		_check(int(declared_counts.get(tier, -1)) == EXPECTED_TEXTURE_COUNT_PER_TIER, "manifest reports 75 %s maps" % tier)
		_check(int(declared_bytes.get(tier, -1)) == int(observed_bytes_by_tier[tier]), "manifest %s byte count matches source PNG bytes" % tier)
	_check(int(manifest.get("total_bytes", -1)) == int(observed_bytes_by_tier.standard) + int(observed_bytes_by_tier.high), "manifest total bytes match both tiers")
	_check(int(observed_bytes_by_tier.standard) <= STANDARD_BYTE_BUDGET, "Standard stays within the 16 MiB integrated-GPU budget")
	_check(int(observed_bytes_by_tier.high) <= HIGH_BYTE_BUDGET, "optional High stays within its 64 MiB source budget")

	for tier in TIER_RESOLUTIONS:
		var tier_prefix := "" if tier == "standard" else "high/"
		for style_slug in STYLE_SLUGS:
			var style_png_count := 0
			for file_name in DirAccess.get_files_at("res://assets/textures/models/%s%s" % [tier_prefix, style_slug]):
				if file_name.ends_with(".png"):
					style_png_count += 1
			_check(style_png_count == 25, "%s/%s contains exactly 25 PNGs" % [tier, style_slug])
			for atlas_name in TIER_RESOLUTIONS[tier]:
				for map_name in MAP_NAMES:
					var expected_slot := "%s/%s/%s/%s" % [tier, style_slug, atlas_name, map_name]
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
	var tier := str(entry.get("tier", ""))
	var atlas_name := str(entry.get("atlas", ""))
	var map_name := str(entry.get("map", ""))
	var label := "%s/%s/%s/%s" % [tier, style_slug, atlas_name, map_name]
	_check(tier in TIER_RESOLUTIONS and style_slug in STYLE_SLUGS and atlas_name in TIER_RESOLUTIONS.get(tier, {}) and map_name in MAP_NAMES, "entry uses contracted names: %s" % label)
	_check(FileAccess.file_exists(resource_path), "source PNG exists: %s" % label)
	_check(FileAccess.file_exists(resource_path + ".import"), "import sidecar exists: %s" % label)

	var expected_resolution := int((TIER_RESOLUTIONS.get(tier, {}) as Dictionary).get(atlas_name, 0))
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
	for tier in TIER_RESOLUTIONS:
		for atlas_name in TIER_RESOLUTIONS[tier]:
			for map_name in MAP_NAMES:
				var hashes := {}
				for style_slug in STYLE_SLUGS:
					var slot := "%s/%s/%s/%s" % [tier, style_slug, atlas_name, map_name]
					var entry: Dictionary = entries_by_slot.get(slot, {})
					hashes[entry.get("sha256", "")] = true
				_check(hashes.size() == STYLE_SLUGS.size(), "%s styles have distinct authored identity for %s/%s" % [tier, atlas_name, map_name])

func _validate_hero_uv_manifest(manifest: Dictionary) -> void:
	_check(not manifest.is_empty(), "hero model manifest is valid JSON")
	_check(manifest.get("texture_manifest") == "godot/assets/textures/models/model_texture_manifest.json", "hero links the texture manifest")
	var coverage: Dictionary = manifest.get("uv_coverage", {})
	_validate_uv_coverage(coverage, "windsurfer hero")
	var atlas_counts: Dictionary = coverage.get("atlas_mesh_counts", {})
	_check(atlas_counts.size() == 3, "hero UV coverage assigns exactly three hero atlases")
	_check(int(atlas_counts.get("hero_board", 0)) == 31, "hero board atlas covers 31 meshes")
	_check(int(atlas_counts.get("hero_rider", 0)) == 5, "hero rider atlas covers the skinned body, head, hair, eyewear and helmet")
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
