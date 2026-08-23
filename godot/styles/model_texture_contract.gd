class_name ModelTextureContract
extends RefCounted

## Shared naming and budget contract for deterministic model texture packs.
## Runtime code may fall back to authored flat materials when a map is absent.

const STYLE_SLUGS := ["coastal_ink", "natural_realism", "stormglass"]
const ATLAS_NAMES := ["hero_board", "hero_sail", "hero_rider", "course_trim", "reef"]
const MAP_NAMES := ["basecolor", "normal", "orm", "customization", "condition"]
const TEXTURE_ROOT := "res://assets/textures/models"
const MANIFEST_PATH := TEXTURE_ROOT + "/model_texture_manifest.json"
const STANDARD_TIER := "standard"
const HIGH_TIER := "high"
const TIER_NAMES := [STANDARD_TIER, HIGH_TIER]

# Standard maps target integrated GPUs. High is opt-in through the existing
# Graphics setting and uses twice the linear texture resolution.
const STANDARD_RESOLUTIONS := {
	"hero_board": 1024,
	"hero_sail": 1024,
	"hero_rider": 1024,
	"course_trim": 512,
	"reef": 512,
}
const HIGH_RESOLUTIONS := {
	"hero_board": 2048,
	"hero_sail": 2048,
	"hero_rider": 2048,
	"course_trim": 1024,
	"reef": 1024,
}

static func style_slug(style: int) -> String:
	return STYLE_SLUGS[clampi(style, 0, STYLE_SLUGS.size() - 1)]

static func tier_for_graphics_quality(graphics_quality: int) -> String:
	return HIGH_TIER if graphics_quality >= 2 else STANDARD_TIER

static func normalize_tier(tier: String) -> String:
	return tier if tier in TIER_NAMES else STANDARD_TIER

static func texture_path(
	style: int,
	atlas_name: String,
	map_name: String,
	tier := STANDARD_TIER
) -> String:
	if atlas_name not in ATLAS_NAMES or map_name not in MAP_NAMES:
		return ""
	var normalized_tier := normalize_tier(tier)
	var tier_root := TEXTURE_ROOT if normalized_tier == STANDARD_TIER else TEXTURE_ROOT + "/high"
	return "%s/%s/%s_%s.png" % [tier_root, style_slug(style), atlas_name, map_name]

static func resolution(atlas_name: String, tier := STANDARD_TIER) -> int:
	var resolutions := HIGH_RESOLUTIONS if normalize_tier(tier) == HIGH_TIER else STANDARD_RESOLUTIONS
	return int(resolutions.get(atlas_name, 0))

static func standard_resolution(atlas_name: String) -> int:
	return resolution(atlas_name, STANDARD_TIER)

static func high_resolution(atlas_name: String) -> int:
	return resolution(atlas_name, HIGH_TIER)

static func atlas_for(role: String, hint := "") -> String:
	var normalized_role := role.to_lower()
	var normalized_hint := hint.to_lower()
	if normalized_role == "board":
		return "hero_board"
	if normalized_role == "sail":
		return "hero_sail"
	if normalized_role == "rider":
		return "hero_rider"
	if normalized_role == "land":
		return "reef" if "rock" in normalized_hint or "reef" in normalized_hint else "course_trim"
	if normalized_role == "landmark":
		return "course_trim"
	return ""
