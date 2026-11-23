class_name RiderCustomization
extends RefCounted

## Presentation-only rider cosmetics. Board and sail colours are derived here,
## then applied by StyleDirector through their dedicated PBR/shader systems.

const ModelSurfaceMaterialScript := preload("res://styles/model_surface_material.gd")

const OUTFIT_NAMES := ["Ocean Pro", "Sunset Heat", "Storm Tech", "Retro Wave"]
const HELMET_NAMES := ["Solar", "Aqua", "Carbon", "No helmet"]
const SKIN_TONE_NAMES := ["Deep", "Warm", "Tan", "Light"]
const BOARD_LIVERY_NAMES := ["Pearl Current", "Coral Flash", "Aqua Circuit", "Night Voltage"]
const RIDER_DETAIL_MAPS := {
	"normal": "res://assets/textures/models/baked/hero_rider_normal.png",
	"orm": "res://assets/textures/models/baked/hero_rider_orm.png",
}
const SAIL_LIVERY_NAMES := ["Signal Coral", "Pacific Blue", "Solar Gold", "Ultraviolet"]
## The group of a remote rider's presentation. The Rider Lab dresses only the
## local player's rider, so these subtrees keep their own look.
const REMOTE_RIDER_GROUP := "remote_rider"
## The settings the Rider Lab owns.
const RIDER_LAB_SETTINGS := ["outfit_style", "helmet_style", "skin_tone", "board_livery", "sail_livery"]

# Kept outside scene metadata so cosmetics never alter asset metadata, groups,
# ownership, collision, or transforms.
static var _baseline_cache: Dictionary = {}

static func customize_profile(base_profile: Dictionary, snapshot: Dictionary) -> Dictionary:
	var customized: Dictionary = base_profile.duplicate(true)
	var board_base: Color = base_profile.get("board", Color.WHITE)
	var sail_base: Color = base_profile.get("sail", Color.WHITE)
	customized["board"] = _livery_blend(
		board_base,
		_board_livery(_selection(snapshot, "board_livery", BOARD_LIVERY_NAMES.size())),
		0.68
	)
	# Graphic accents (board art, rail inlays) use the pure sail livery so they
	# stay saturated even where an art style mutes the sail itself.
	customized["sail_accent"] = _sail_livery(_selection(snapshot, "sail_livery", SAIL_LIVERY_NAMES.size()))
	customized["sail"] = _livery_blend(
		sail_base,
		_sail_livery(_selection(snapshot, "sail_livery", SAIL_LIVERY_NAMES.size())),
		0.70
	)
	return customized

## Styles the rider meshes under root. The optional provider-neutral condition
## affects only rider materials. Classification remains rider-only and this
## function never mutates transforms, collision nodes, groups, imported
## resources, or non-rider materials.
static func apply_to_root(root: Node, snapshot: Dictionary, condition: Dictionary = {}) -> Dictionary:
	_prune_baseline_cache()
	var detail_pack := _rider_detail_pack()
	var outfit_index := _selection(snapshot, "outfit_style", OUTFIT_NAMES.size())
	var helmet_index := _selection(snapshot, "helmet_style", HELMET_NAMES.size())
	var skin_index := _selection(snapshot, "skin_tone", SKIN_TONE_NAMES.size())
	var outfit := _outfit_palette(outfit_index)
	var helmet_color := _helmet_color(helmet_index)
	var skin_color := _skin_tone(skin_index)
	var board_livery := _board_livery(_selection(snapshot, "board_livery", BOARD_LIVERY_NAMES.size()))
	var sail_livery := _sail_livery(_selection(snapshot, "sail_livery", SAIL_LIVERY_NAMES.size()))
	var rider_meshes_styled := 0
	var helmet_meshes := 0
	if root != null:
		for node in _walk(root):
			if not node is MeshInstance3D:
				continue
			var mesh_instance := node as MeshInstance3D
			# The ghost rider shares the rider's mesh names but keeps its own tint.
			if mesh_instance.has_meta("presentation_effect"):
				continue
			var role := classify_rider_mesh(mesh_instance)
			if role.is_empty():
				continue
			if role == "helmet":
				helmet_meshes += 1
				# Cycling back from No helmet is explicit and reliable.
				mesh_instance.visible = helmet_index != 3
				_apply_role_materials(mesh_instance, role, helmet_color, helmet_index, detail_pack, condition)
			elif role == "skin":
				_apply_role_materials(mesh_instance, role, skin_color, helmet_index, detail_pack, condition, outfit, skin_color)
			else:
				_apply_role_materials(mesh_instance, role, outfit.get(role, outfit.wetsuit_primary), helmet_index, detail_pack, condition, outfit, skin_color)
			rider_meshes_styled += 1
	return {
		"outfit_name": _display_name(snapshot, "outfit_name", OUTFIT_NAMES[outfit_index]),
		"helmet_name": _display_name(snapshot, "helmet_name", HELMET_NAMES[helmet_index]),
		"skin_tone_name": _display_name(snapshot, "skin_tone_name", SKIN_TONE_NAMES[skin_index]),
		"board_livery_name": _display_name(snapshot, "board_livery_name", BOARD_LIVERY_NAMES[_selection(snapshot, "board_livery", BOARD_LIVERY_NAMES.size())]),
		"sail_livery_name": _display_name(snapshot, "sail_livery_name", SAIL_LIVERY_NAMES[_selection(snapshot, "sail_livery", SAIL_LIVERY_NAMES.size())]),
		"rider_meshes_styled": rider_meshes_styled,
		"helmet_meshes": helmet_meshes,
		"colors": {
			"wetsuit_primary": outfit.wetsuit_primary,
			"wetsuit_secondary": outfit.wetsuit_secondary,
			"vest": outfit.vest,
			"glove": outfit.glove,
			"skin": skin_color,
			"helmet": helmet_color,
			"board_livery": board_livery,
			"sail_livery": sail_livery,
		},
	}

static func classify_rider_mesh(mesh_instance: MeshInstance3D) -> String:
	if mesh_instance == null:
		return ""
	var hint := str(mesh_instance.name).to_lower()
	var source := _source_material(mesh_instance, 0)
	if source != null:
		hint += " " + source.resource_name.to_lower()
	# The presentation tree also contains board/sail hardware. Their dedicated
	# systems own those meshes even if an imported name happens to contain a body
	# word such as "head".
	if _contains_any(hint, ["board", "sail", "mast", "boom", "batten", "canopy", "fin"]):
		return ""
	var rider_context := "rider" in hint or _has_rider_context(mesh_instance)
	if not rider_context:
		return ""
	if "riderhelmet" in hint or "helmet" in hint:
		return "helmet"
	if "riderimpactvest" in hint or "impactvest" in hint or "impact_vest" in hint or "lifevest" in hint:
		return "vest"
	if "riderskin" in hint or "skin" in hint or "riderhead" in hint or "head" in hint or "neck" in hint or "hand" in hint:
		return "skin"
	if "glove" in hint:
		return "glove"
	if "riderwetsuit" in hint or "wetsuit" in hint:
		return "wetsuit_secondary" if _contains_any(hint, ["leg", "thigh", "shin", "calf", "boot"]) else "wetsuit_primary"
	if _contains_any(hint, ["torso", "chest", "upperarm", "forearm", "arm"]):
		return "wetsuit_primary"
	if _contains_any(hint, ["leg", "thigh", "shin", "calf", "boot"]):
		return "wetsuit_secondary"
	return ""

static func _apply_role_materials(
	mesh_instance: MeshInstance3D,
	role: String,
	color: Color,
	helmet_index: int,
	detail_pack: Dictionary,
	condition: Dictionary,
	outfit: Dictionary = {},
	skin_color := Color.WHITE
) -> void:
	if mesh_instance.mesh == null:
		return
	var surface_count := mesh_instance.mesh.get_surface_count()
	if surface_count <= 0:
		return
	var baselines := _baseline_materials(mesh_instance, surface_count)
	# Per-surface overrides preserve imported PBR texture identity. Clearing a
	# broad override is intentionally limited to rider meshes classified above.
	mesh_instance.material_override = null
	for surface_index in surface_count:
		var baseline: Material = baselines[surface_index]
		var surface_role := _surface_role(role, baseline)
		var surface_color := color
		if surface_role != role:
			surface_color = _skin_garment_color(surface_role, skin_color) if surface_role in ["skin", "lips"] else outfit.get(surface_role, _fixed_garment_color(surface_role))
		var response := _make_role_material(baseline, surface_role, surface_color, helmet_index)
		var role_condition := condition if _wears(surface_role) else {}
		var styled := ModelSurfaceMaterialScript.create(response, detail_pack, surface_color, role_condition, 0.0)
		# Baked crease occlusion should also read in direct sun, not only ambient.
		styled.ao_light_affect = 0.45
		mesh_instance.set_surface_override_material(surface_index, styled)

## Updates the wear on styled rider gear in place, as apply_to_root would set
## it; skin keeps its tone.
static func update_condition(root: Node, condition: Dictionary) -> void:
	for node in _walk(root):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance == null or mesh_instance.mesh == null or mesh_instance.has_meta("presentation_effect"):
			continue
		var role := classify_rider_mesh(mesh_instance)
		if role.is_empty():
			continue
		var surface_count := mesh_instance.mesh.get_surface_count()
		var baselines := _baseline_materials(mesh_instance, surface_count)
		for surface_index in surface_count:
			if _wears(_surface_role(role, baselines[surface_index])):
				ModelSurfaceMaterialScript.update_condition(mesh_instance.get_surface_override_material(surface_index) as StandardMaterial3D, condition)

## Multi-material garments (shorts over leggings, vest side panels) keep a
## distinct colour role per surface; a helmet is one role throughout.
static func _surface_role(role: String, baseline: Material) -> String:
	var garment := _garment_role(baseline)
	return garment if not garment.is_empty() and role != "helmet" else role

## Weathering represents equipment wear; selected skin tones remain skin tones.
static func _wears(surface_role: String) -> bool:
	return surface_role not in ["skin", "lips"]

## Clothing reads as clean colour blocks: colour stays material-driven, and
## surface detail comes from the rider's baked, UV-mapped normal and occlusion
## maps shared by every art style.
static func _rider_detail_pack() -> Dictionary:
	var textures := {}
	for role in RIDER_DETAIL_MAPS:
		var path: String = RIDER_DETAIL_MAPS[role]
		if ResourceLoader.exists(path):
			textures[role] = load(path)
	return {"textures": textures}

## Garment role named by an authored rider material, or empty for legacy assets.
static func _garment_role(material: Material) -> String:
	if material == null:
		return ""
	match material.resource_name.to_lower():
		"riderskin": return "skin"
		"riderlips": return "lips"
		"riderimpactvest": return "vest"
		"riderrashaccent": return "accent"
		"riderboardshorts": return "shorts"
		"riderharness": return "harness"
		"riderglove": return "glove"
		"riderbootie": return "bootie"
		"riderbootiesole": return "sole"
		"ridereyewear": return "eyewear"
		"riderhair": return "hair"
		"riderwetsuit": return "wetsuit_secondary"
	return ""

## Lips follow the selected skin tone, slightly deeper and warmer.
static func _skin_garment_color(garment: String, skin_color: Color) -> Color:
	if garment == "lips":
		return skin_color.darkened(0.22).lerp(Color("8c3f3a"), 0.28)
	return skin_color

static func _fixed_garment_color(garment: String) -> Color:
	match garment:
		"harness": return Color("1c2129")
		"sole": return Color("3a4046")
		"eyewear": return Color("173a56")
		"hair": return Color("2e1f16")
	return Color("1c2129")

static func _baseline_materials(mesh_instance: MeshInstance3D, surface_count: int) -> Array:
	var cache_key := mesh_instance.get_instance_id()
	var cached = _baseline_cache.get(cache_key)
	if cached is Dictionary:
		var owner_ref: WeakRef = cached.get("owner", null)
		var cached_surfaces: Array = cached.get("surfaces", [])
		if owner_ref != null and owner_ref.get_ref() == mesh_instance and cached_surfaces.size() == surface_count:
			return cached_surfaces
	var baselines: Array = []
	for surface_index in surface_count:
		var source := _source_material(mesh_instance, surface_index)
		baselines.append(source.duplicate(false) if source != null else null)
	_baseline_cache[cache_key] = {"owner": weakref(mesh_instance), "surfaces": baselines}
	return baselines

static func _prune_baseline_cache() -> void:
	for cache_key in _baseline_cache.keys():
		var cached = _baseline_cache[cache_key]
		var owner_ref: WeakRef = cached.get("owner", null) if cached is Dictionary else null
		if owner_ref == null or owner_ref.get_ref() == null:
			_baseline_cache.erase(cache_key)

static func _source_material(mesh_instance: MeshInstance3D, surface_index: int) -> Material:
	if mesh_instance == null or mesh_instance.mesh == null or surface_index >= mesh_instance.mesh.get_surface_count():
		return null
	var source := mesh_instance.get_surface_override_material(surface_index)
	if source == null:
		source = mesh_instance.material_override
	if source == null:
		source = mesh_instance.mesh.surface_get_material(surface_index)
	return source

static func _make_role_material(baseline: Material, role: String, color: Color, helmet_index: int) -> StandardMaterial3D:
	var styled: StandardMaterial3D
	if baseline is StandardMaterial3D:
		styled = (baseline as StandardMaterial3D).duplicate(false) as StandardMaterial3D
	else:
		styled = StandardMaterial3D.new()
	var authored := styled.albedo_color
	var tint_strength := 0.90 if role == "skin" else 0.84
	var tint := Color(authored.r, authored.g, authored.b, 1.0).lerp(Color(color.r, color.g, color.b, 1.0), tint_strength)
	styled.albedo_color = Color(tint.r, tint.g, tint.b, authored.a)
	match role:
		"skin":
			styled.metallic = 0.0
			styled.roughness = clampf(lerpf(styled.roughness, 0.52, 0.72), 0.38, 0.66)
			styled.clearcoat_enabled = false
			styled.emission_enabled = false
		"vest":
			styled.metallic = minf(styled.metallic, 0.08)
			styled.roughness = clampf(lerpf(styled.roughness, 0.44, 0.56), 0.32, 0.62)
			styled.clearcoat_enabled = false
		"glove":
			styled.metallic = 0.0
			styled.roughness = clampf(lerpf(styled.roughness, 0.64, 0.60), 0.48, 0.78)
			styled.clearcoat_enabled = false
		"helmet":
			_apply_helmet_response(styled, helmet_index)
		"eyewear":
			styled.metallic = 0.55
			styled.roughness = 0.06
			styled.clearcoat_enabled = true
			styled.clearcoat = 0.8
			styled.clearcoat_roughness = 0.04
		"harness", "sole", "bootie":
			styled.metallic = 0.0
			styled.roughness = 0.58
			styled.clearcoat_enabled = false
		"hair":
			styled.metallic = 0.0
			styled.roughness = 0.74
			styled.clearcoat_enabled = false
		_:
			styled.metallic = minf(styled.metallic, 0.12)
			styled.roughness = clampf(lerpf(styled.roughness, 0.50, 0.46), 0.34, 0.68)
			styled.clearcoat_enabled = false
	return styled

static func _apply_helmet_response(material: StandardMaterial3D, helmet_index: int) -> void:
	match helmet_index:
		0: # Solar: painted safety shell.
			material.metallic = 0.06
			material.roughness = 0.30
			material.clearcoat_enabled = true
			material.clearcoat = 0.32
			material.clearcoat_roughness = 0.18
		1: # Aqua: satin composite.
			material.metallic = 0.10
			material.roughness = 0.38
			material.clearcoat_enabled = true
			material.clearcoat = 0.18
			material.clearcoat_roughness = 0.28
		_: # Carbon and hidden state retain a restrained carbon response.
			material.metallic = 0.42
			material.roughness = 0.24
			material.clearcoat_enabled = true
			material.clearcoat = 0.26
			material.clearcoat_roughness = 0.16

static func _outfit_palette(index: int) -> Dictionary:
	match index:
		1: # Sunset Heat: coral rash vest, plum shorts, sand accents.
			return {"wetsuit_primary": Color("f06a58"), "wetsuit_secondary": Color("2a1c28"), "vest": Color("ff6f59"), "accent": Color("ffd9a0"), "shorts": Color("5a2a4f"), "glove": Color("2a1c28"), "bootie": Color("2a1c28")}
		2: # Storm Tech: graphite with a violet signal flank.
			return {"wetsuit_primary": Color("273042"), "wetsuit_secondary": Color("141923"), "vest": Color("2c3446"), "accent": Color("9d7bff"), "shorts": Color("1b2130"), "glove": Color("11151d"), "bootie": Color("11151d")}
		3: # Retro Wave: teal and hot pink.
			return {"wetsuit_primary": Color("26a9a8"), "wetsuit_secondary": Color("1b2b45"), "vest": Color("f2f0e6"), "accent": Color("ff4fa3"), "shorts": Color("20b3b0"), "glove": Color("1b2b45"), "bootie": Color("1b2b45")}
		_: # Ocean Pro: white rash vest, aqua flanks, deep-teal shorts.
			return {"wetsuit_primary": Color("165a78"), "wetsuit_secondary": Color("13222f"), "vest": Color("eef3f2"), "accent": Color("2ec4cf"), "shorts": Color("0f5d7a"), "glove": Color("13222f"), "bootie": Color("13222f")}

static func _helmet_color(index: int) -> Color:
	return [Color("ffb33d"), Color("35c9d2"), Color("1d2432"), Color("1d2432")][index]

static func _skin_tone(index: int) -> Color:
	return [Color("5b382b"), Color("87533a"), Color("b87951"), Color("e0b189")][index]

static func _board_livery(index: int) -> Color:
	return [Color("d7f3e9"), Color("ff7567"), Color("37d8e0"), Color("34477b")][index]

static func _sail_livery(index: int) -> Color:
	return [Color("ff6256"), Color("2e9ee3"), Color("f6ba3b"), Color("a36fe5")][index]

static func _livery_blend(base: Color, livery: Color, amount: float) -> Color:
	var blended := Color(base.r, base.g, base.b, 1.0).lerp(Color(livery.r, livery.g, livery.b, 1.0), amount)
	return Color(blended.r, blended.g, blended.b, base.a)

static func _selection(snapshot: Dictionary, key: String, size: int) -> int:
	return posmod(int(snapshot.get(key, 0)), size)

static func _display_name(snapshot: Dictionary, key: String, fallback: String) -> String:
	return str(snapshot.get(key, fallback))

static func _has_rider_context(node: Node) -> bool:
	var current: Node = node
	while current != null:
		if "rider" in str(current.name).to_lower():
			return true
		current = current.get_parent()
	return false

static func _contains_any(hint: String, terms: Array[String]) -> bool:
	for term in terms:
		if term in hint:
			return true
	return false

## root and the nodes below it, leaving out remote riders' presentations.
static func _walk(root: Node) -> Array[Node]:
	var nodes: Array[Node] = [root]
	var cursor := 0
	while cursor < nodes.size():
		for child in nodes[cursor].get_children():
			if not child.is_in_group(REMOTE_RIDER_GROUP):
				nodes.append(child)
		cursor += 1
	return nodes
