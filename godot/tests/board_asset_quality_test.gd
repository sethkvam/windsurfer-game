extends SceneTree

## Contract-level guard for the authored windsurfer board. This intentionally
## validates presentation data only: WindSurfer owns the runtime collision.

const HERO_PATH := "res://assets/models/windsurfer_hero.glb"
const MANIFEST_PATH := "res://assets/models/windsurfer_hero.manifest.json"
const MIN_TRIANGLES := 4500
const MAX_TRIANGLES := 20000
const REQUIRED_NODES := [
	"Board",
	"BoardDeckPad",
	"BoardFin",
	"BoardFootStrapPort",
	"BoardFootStrapStarboard",
	"SailRig",
	"SailCanopy",
	"Mast",
	"RiderHead",
]
const DETAIL_CATEGORIES := {
	"rail/accent": ["rail", "accent", "sidewall", "stripe", "pinline"],
	"deck/pad": ["deck", "pad", "grip", "groove", "traction"],
	"fin/carbon": ["fin", "carbon"],
	"straps": ["strap"],
	"hardware/track/joint": ["track", "mastfoot", "mast_foot", "mast-foot", "universal", "joint", "hardware"],
}

var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var manifest := _load_manifest()
	_check(not manifest.is_empty(), "windsurfer manifest parses")
	if manifest.is_empty():
		quit(1)
		return

	var declared_triangles := int(manifest.get("triangle_count", 0))
	print("Board asset manifest diagnostics: triangles=%d budget=%d materials=%s" % [
		declared_triangles,
		int(manifest.get("triangle_budget", 0)),
		str(manifest.get("materials", [])),
	])
	_check(declared_triangles >= MIN_TRIANGLES, "manifest triangle count (%d) clears the authored-board quality floor (%d)" % [declared_triangles, MIN_TRIANGLES])
	_check(declared_triangles <= MAX_TRIANGLES, "manifest triangle count (%d) remains under the hard %d triangle ceiling" % [declared_triangles, MAX_TRIANGLES])

	_check(ResourceLoader.exists(HERO_PATH), "windsurfer hero GLB exists")
	var packed := load(HERO_PATH) as PackedScene
	_check(packed != null, "windsurfer hero GLB imports as a PackedScene")
	if packed == null:
		quit(_failures)
		return

	var hero := packed.instantiate()
	root.add_child(hero)
	var nodes := _walk(hero)
	for required_name in REQUIRED_NODES:
		_check(_find_named(hero, required_name) != null, "hero retains stable semantic node %s" % required_name)
	for node in nodes:
		_check(not node is CollisionObject3D and not node is CollisionShape3D, "authored hero contains no authoritative collision (%s)" % node.name)

	var board_shell := _find_named(hero, "Board") as MeshInstance3D
	_check(board_shell != null, "Board is an imported mesh")
	if board_shell != null:
		_check_board_bounds(board_shell)

	_check_detail_coverage(nodes)
	_check_materials(nodes)
	print("Board asset import diagnostics: meshes=%d imported_triangles=%d" % [_mesh_count(nodes), _imported_triangle_count(nodes)])
	hero.queue_free()
	await process_frame
	if _failures == 0:
		print("PASS board_asset_quality_test: authored board contract")
	quit(_failures)

func _load_manifest() -> Dictionary:
	if not FileAccess.file_exists(MANIFEST_PATH):
		push_error("FAIL: windsurfer manifest exists")
		_failures += 1
		return {}
	var file := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if file == null:
		push_error("FAIL: windsurfer manifest is readable")
		_failures += 1
		return {}
	var parser := JSON.new()
	var parse_error := parser.parse(file.get_as_text())
	if parse_error != OK or not parser.data is Dictionary:
		push_error("FAIL: windsurfer manifest is valid JSON")
		_failures += 1
		return {}
	return parser.data as Dictionary

func _check_board_bounds(board_shell: MeshInstance3D) -> void:
	# The manifest declares Godot +Y up and -Z forward, so transform the mesh
	# bounds into imported Godot axes before measuring width, thickness, length.
	var local_bounds := board_shell.get_aabb()
	var lower := board_shell.global_transform * local_bounds.get_endpoint(0)
	var upper := lower
	for endpoint in range(1, 8):
		var transformed_point := board_shell.global_transform * local_bounds.get_endpoint(endpoint)
		lower = lower.min(transformed_point)
		upper = upper.max(transformed_point)
	var dimensions: Vector3 = (upper - lower).abs()
	print("Board shell bounds (Godot axes): width=%.3fm thickness=%.3fm length=%.3fm" % [
		dimensions.x,
		dimensions.y,
		dimensions.z,
	])
	_check(dimensions.z >= 3.5 and dimensions.z <= 4.1, "Board shell length %.3fm stays compatible with runtime board collision" % dimensions.z)
	_check(dimensions.x >= 0.9 and dimensions.x <= 1.3, "Board shell width %.3fm stays compatible with runtime board collision" % dimensions.x)
	_check(dimensions.y >= 0.06 and dimensions.y <= 0.55, "Board shell thickness %.3fm is physically plausible" % dimensions.y)

func _check_detail_coverage(nodes: Array[Node]) -> void:
	for category in DETAIL_CATEGORIES:
		var match := _find_token_match(nodes, DETAIL_CATEGORIES[category] as Array)
		_check(not match.is_empty(), "board detail category %s is represented%s" % [category, (" by " + match) if not match.is_empty() else ""])

func _check_materials(nodes: Array[Node]) -> void:
	var material_names: Dictionary = {}
	var metallic_values: Array[float] = []
	var roughness_values: Array[float] = []
	for node in nodes:
		if not node is MeshInstance3D:
			continue
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		for surface_index in mesh_instance.mesh.get_surface_count():
			var material := mesh_instance.get_active_material(surface_index)
			if material == null:
				continue
			var material_name := _material_name(material)
			if not _is_board_related(str(node.name).to_lower()):
				continue
			material_names[material_name] = true
			if material is BaseMaterial3D:
				var base_material := material as BaseMaterial3D
				metallic_values.append(base_material.metallic)
				roughness_values.append(base_material.roughness)
	print("Board material diagnostics: families=%s metallic=%s roughness=%s" % [material_names.keys(), metallic_values, roughness_values])
	_check(material_names.size() >= 3, "at least three distinct board material families survive GLB import")
	_check(_has_diversity(metallic_values, 0.08), "board materials retain meaningful metallic diversity")
	_check(_has_diversity(roughness_values, 0.08), "board materials retain meaningful roughness diversity")

func _find_token_match(nodes: Array[Node], tokens: Array) -> String:
	for node in nodes:
		var node_name := str(node.name).to_lower()
		for token_variant in tokens:
			if node_name.contains(str(token_variant)):
				return str(node.name)
	return ""

func _is_board_related(node_name: String) -> bool:
	for token in ["board", "deck", "pad", "groove", "rail", "accent", "fin", "strap", "track", "mastfoot", "joint", "hardware"]:
		if node_name.contains(token):
			return true
	return false

func _material_name(material: Material) -> String:
	if not material.resource_name.is_empty():
		return material.resource_name
	if not material.resource_path.is_empty():
		return material.resource_path.get_file()
	return "material-%d" % material.get_instance_id()

func _has_diversity(values: Array[float], minimum_delta: float) -> bool:
	if values.size() < 2:
		return false
	var low := values[0]
	var high := values[0]
	for value in values:
		low = minf(low, value)
		high = maxf(high, value)
	return high - low >= minimum_delta

func _mesh_count(nodes: Array[Node]) -> int:
	var count := 0
	for node in nodes:
		if node is MeshInstance3D:
			count += 1
	return count

func _imported_triangle_count(nodes: Array[Node]) -> int:
	var triangle_count := 0
	for node in nodes:
		if not node is MeshInstance3D:
			continue
		var mesh := (node as MeshInstance3D).mesh
		if mesh == null:
			continue
		for surface_index in mesh.get_surface_count():
			if mesh.surface_get_primitive_type(surface_index) != Mesh.PRIMITIVE_TRIANGLES:
				continue
			var index_count: int = mesh.surface_get_array_index_len(surface_index)
			var vertex_count: int = mesh.surface_get_array_len(surface_index)
			triangle_count += (index_count if index_count > 0 else vertex_count) / 3
	return triangle_count

func _find_named(root_node: Node, expected_name: String) -> Node:
	if root_node.name == expected_name:
		return root_node
	return root_node.find_child(expected_name, true, false)

func _walk(root_node: Node) -> Array[Node]:
	var result: Array[Node] = [root_node]
	var cursor := 0
	while cursor < result.size():
		for child in result[cursor].get_children():
			result.append(child)
		cursor += 1
	return result

func _check(condition: bool, message: String) -> void:
	if condition:
		return
	_failures += 1
	push_error("FAIL: " + message)
