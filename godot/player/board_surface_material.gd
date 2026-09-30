class_name BoardSurfaceMaterial
extends RefCounted

## Applies profile colour to the board without erasing authored surface detail.
## The baseline is deliberately stored on each MeshInstance3D, rather than on
## the imported Mesh resource, so shared imported meshes remain untouched.

const ModelTextureLibraryScript := preload("res://styles/model_texture_library.gd")
const ModelSurfaceMaterialScript := preload("res://styles/model_surface_material.gd")

const BASELINE_META := "_board_surface_material_baseline_v1"
const SHELL_GRAPHICS_MAPS := {
	"basecolor": "res://assets/textures/models/baked/hero_board_basecolor.png",
	"customization": "res://assets/textures/models/baked/hero_board_customization.png",
	"orm": "res://assets/textures/models/baked/hero_board_orm.png",
}

## Compatible style entry point. snapshot may provide art_style; condition is a
## provider-neutral WeatherContract condition dictionary. Both are optional so
## existing callers retain procedural/authored behavior.
static func apply_style(
	mesh_instance: MeshInstance3D,
	profile: Dictionary,
	snapshot: Dictionary = {},
	condition: Dictionary = {}
) -> bool:
	var art_style := int(snapshot.get("art_style", 0))
	var graphics_quality := int(snapshot.get("graphics_quality", 1))
	var texture_pack := ModelTextureLibraryScript.get_pack(art_style, "hero_board", graphics_quality)
	return apply_texture_pack(mesh_instance, profile, texture_pack, condition)

## Explicit pack seam for graphics tiers and deterministic tests. The
## pack augments missing authored maps and replaces only maps it actually has.
static func apply_texture_pack(
	mesh_instance: MeshInstance3D,
	profile: Dictionary,
	texture_pack: Dictionary,
	condition: Dictionary = {}
) -> bool:
	if mesh_instance == null or mesh_instance.mesh == null:
		return false
	var mesh := mesh_instance.mesh
	var surface_count := mesh.get_surface_count()
	if surface_count <= 0:
		return false
	var baselines := _baseline_materials(mesh_instance, surface_count)
	# A broad override flattens every imported surface. Surface overrides retain
	# the shell, grip, fin, and hardware distinctions in one mesh instance.
	mesh_instance.material_override = null
	var surface_pack := ModelSurfaceMaterialScript.condition_only_pack(texture_pack)
	# The shell carries baked, UV-mapped deck and bottom graphics: grayscale art
	# multiplies the livery, and the accent mask takes the sail colour.
	var accent_tint: Color = profile.get("sail_accent", profile.get("sail", profile.get("board", Color("d6d1c4"))))
	var is_shell := mesh_instance.name == "Board"
	if is_shell:
		surface_pack = _shell_graphics_pack(surface_pack)
	for surface_index in surface_count:
		var baseline: Material = baselines[surface_index]
		var subtype := classify_surface(mesh_instance, baseline)
		var response := _make_styled_material(baseline, subtype, profile)
		mesh_instance.set_surface_override_material(
			surface_index,
			ModelSurfaceMaterialScript.create(
				response,
				surface_pack,
				accent_tint if is_shell else profile.get("board", Color("d6d1c4")),
				condition,
				0.0,
				1.0 if is_shell else 0.78
			)
		)
	return true

## Named condition update seam for callers that do not otherwise reapply style.
static func update_condition(
	mesh_instance: MeshInstance3D,
	profile: Dictionary,
	snapshot: Dictionary,
	condition: Dictionary
) -> bool:
	return apply_style(mesh_instance, profile, snapshot, condition)

static func _shell_graphics_pack(base_pack: Dictionary) -> Dictionary:
	var pack := base_pack.duplicate()
	var textures: Dictionary = (pack.get("textures", {}) as Dictionary).duplicate()
	for role in SHELL_GRAPHICS_MAPS:
		var path: String = SHELL_GRAPHICS_MAPS[role]
		if ResourceLoader.exists(path):
			textures[role] = load(path)
	pack["textures"] = textures
	return pack

static func classify_surface(mesh_instance: MeshInstance3D, source: Material = null) -> String:
	var hint := mesh_instance.name.to_lower()
	if source != null:
		hint += " " + source.resource_name.to_lower()
	if _contains_any(hint, ["deckpad", "deck_pad", "deckgrip", "deck_grip", "deckgroove", "eva", "grip", "recess"]):
		return "eva_deck_pad"
	if _contains_any(hint, ["footstrap", "foot_strap", "strap"]):
		return "padded_strap"
	if _contains_any(hint, ["fin", "carbon"]):
		return "carbon_fin"
	if _contains_any(hint, ["bolt", "screw", "hardware", "track", "joint", "handle", "mastbase", "mast_base"]):
		return "metal_hardware"
	if _contains_any(hint, ["rail", "accent", "decal", "logo", "graphic", "stripe"]):
		return "accent_decal"
	return "composite_shell"

static func _baseline_materials(mesh_instance: MeshInstance3D, surface_count: int) -> Array:
	var cached: Variant = mesh_instance.get_meta(BASELINE_META) if mesh_instance.has_meta(BASELINE_META) else null
	if cached is Array and cached.size() == surface_count:
		return cached
	var baselines: Array = []
	for surface_index in surface_count:
		# Per-surface authored overrides take precedence over the imported mesh
		# material. We intentionally ignore material_override: it may be a prior
		# presentation pass and is never an authored surface baseline.
		var source: Material = mesh_instance.get_surface_override_material(surface_index)
		if source == null:
			source = mesh_instance.mesh.surface_get_material(surface_index)
		baselines.append(source.duplicate(false) if source != null else null)
	mesh_instance.set_meta(BASELINE_META, baselines)
	return baselines

static func _make_styled_material(baseline: Material, subtype: String, profile: Dictionary) -> StandardMaterial3D:
	var styled: StandardMaterial3D
	if baseline is StandardMaterial3D:
		# A shallow duplicate retains texture resource identity, transparency,
		# culling, UV settings, and useful importer PBR flags without mutating the
		# imported resource or recursively copying its maps.
		styled = (baseline as StandardMaterial3D).duplicate(false) as StandardMaterial3D
	else:
		styled = StandardMaterial3D.new()
	var authored_color := styled.albedo_color
	var board_color: Color = profile.get("board", Color("d6d1c4"))
	var profile_roughness := clampf(float(profile.get("roughness", 0.52)), 0.08, 0.96)
	var profile_metallic := clampf(float(profile.get("metallic", 0.04)), 0.0, 0.85)
	var tint := _profile_tint(authored_color, board_color, subtype, profile.get("sail_accent", profile.get("sail", board_color)))
	styled.albedo_color = Color(tint.r, tint.g, tint.b, authored_color.a)

	match subtype:
		"eva_deck_pad":
			styled.roughness = maxf(0.76, minf(0.94, maxf(styled.roughness, profile_roughness + 0.22)))
			styled.metallic = 0.0
			styled.clearcoat_enabled = false
			styled.metallic_specular = 0.28
		"carbon_fin":
			styled.roughness = clampf(lerpf(styled.roughness, 0.36 + profile_roughness * 0.18, 0.60), 0.24, 0.54)
			styled.metallic = minf(0.10, maxf(styled.metallic, profile_metallic * 0.30))
			styled.clearcoat_enabled = true
			styled.clearcoat = 0.28
			styled.clearcoat_roughness = 0.22
			styled.metallic_specular = 0.58
		"padded_strap":
			styled.roughness = maxf(0.70, minf(0.92, maxf(styled.roughness, profile_roughness + 0.16)))
			styled.metallic = 0.0
			styled.clearcoat_enabled = false
			styled.metallic_specular = 0.30
		"metal_hardware":
			styled.roughness = clampf(lerpf(styled.roughness, 0.28 + profile_roughness * 0.16, 0.70), 0.18, 0.46)
			styled.metallic = maxf(0.68, profile_metallic)
			styled.clearcoat_enabled = false
			styled.metallic_specular = 0.72
		"accent_decal":
			styled.roughness = clampf(lerpf(styled.roughness, 0.30 + profile_roughness * 0.12, 0.58), 0.18, 0.48)
			styled.metallic = minf(0.18, maxf(styled.metallic, profile_metallic * 0.50))
			styled.clearcoat_enabled = true
			styled.clearcoat = 0.18
			styled.clearcoat_roughness = 0.20
			styled.metallic_specular = 0.50
		_:
			# Composite shells stay smooth enough to read as a finished laminate,
			# with a restrained clear coat rather than synthetic mirror gloss.
			styled.roughness = clampf(lerpf(styled.roughness, 0.32 + profile_roughness * 0.22, 0.58), 0.22, 0.56)
			styled.metallic = minf(0.16, maxf(styled.metallic, profile_metallic * 0.38))
			styled.clearcoat_enabled = true
			styled.clearcoat = 0.34
			styled.clearcoat_roughness = 0.18
			styled.metallic_specular = 0.56
	# No emission is introduced: imported emission settings remain untouched,
	# and profile tinting cannot turn board parts into glowing effects.
	return styled

static func _profile_tint(authored_color: Color, board_color: Color, subtype: String, accent_color := Color.WHITE) -> Color:
	var base := Color(authored_color.r, authored_color.g, authored_color.b, 1.0)
	var target := Color(board_color.r, board_color.g, board_color.b, 1.0)
	# Dark contact surfaces frame a clean shell; the accent inlays pick up the
	# sail livery so board and rig read as one design.
	var charcoal := Color("1b2228")
	match subtype:
		"eva_deck_pad":
			return _bounded_color(charcoal.lerp(target, 0.10))
		"carbon_fin":
			return _bounded_color(Color(0.045, 0.060, 0.075, 1.0))
		"padded_strap":
			return _bounded_color(charcoal.darkened(0.2).lerp(Color(accent_color.r, accent_color.g, accent_color.b), 0.12))
		"metal_hardware":
			return _bounded_color(Color(0.34, 0.37, 0.40, 1.0))
		"accent_decal":
			return _bounded_color(Color(accent_color.r, accent_color.g, accent_color.b, 1.0))
		_:
			return _bounded_color(base.lerp(target, 0.90))

static func _bounded_color(color: Color) -> Color:
	return Color(
		clampf(color.r, 0.035, 0.94),
		clampf(color.g, 0.035, 0.94),
		clampf(color.b, 0.035, 0.94),
		1.0
	)

static func _contains_any(hint: String, terms: Array[String]) -> bool:
	for term in terms:
		if term in hint:
			return true
	return false
