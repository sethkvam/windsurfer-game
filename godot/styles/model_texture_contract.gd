class_name ModelTextureContract
extends RefCounted

## Shared naming, path, and resolution contract for deterministic model texture
## packs. Runtime callers fall back to authored materials when a map is absent.

const STYLE_SLUGS := ["coastal_ink", "natural_realism", "stormglass"]
const ATLAS_NAMES := ["hero_board", "hero_sail", "hero_rider", "course_trim", "reef"]
const MAP_NAMES := ["basecolor", "normal", "orm", "customization", "condition"]
const TEXTURE_ROOT := "res://assets/textures/models"
const STANDARD_TIER := "standard"
const HIGH_TIER := "high"
const TIER_NAMES := [STANDARD_TIER, HIGH_TIER]

# Standard maps target integrated GPUs. High is opt-in through the Graphics
# quality setting and doubles the linear texture resolution.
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

## Returns the clamped directory slug for an art style index.
static func style_slug(style: int) -> String:
	return STYLE_SLUGS[clampi(style, 0, STYLE_SLUGS.size() - 1)]

## Maps a GraphicsQuality index to the texture tier name (High for quality >= 2).
static func tier_for_graphics_quality(graphics_quality: int) -> String:
	return HIGH_TIER if graphics_quality >= 2 else STANDARD_TIER

## Returns tier if it is a known tier name, otherwise STANDARD_TIER.
static func normalize_tier(tier: String) -> String:
	return tier if tier in TIER_NAMES else STANDARD_TIER

## Returns the resource path for a style, atlas, map, and tier, or empty string if invalid.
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

## Returns the expected square texture dimension in pixels for atlas_name and tier.
static func resolution(atlas_name: String, tier := STANDARD_TIER) -> int:
	var resolutions := HIGH_RESOLUTIONS if normalize_tier(tier) == HIGH_TIER else STANDARD_RESOLUTIONS
	return int(resolutions.get(atlas_name, 0))
