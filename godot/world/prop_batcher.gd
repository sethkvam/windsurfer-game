class_name PropBatcher
extends Node3D

## Converts repeated authored props into spatially clustered MultiMeshes.
## Clusters keep distance LOD local while reducing hundreds of mesh instances
## to a bounded draw-batch count. Physics and course ownership stay elsewhere.

const QUALITY_RANGE_SCALE := [0.78, 1.0, 1.24]

var _asset_batches := {}
var _mesh_batches := {}
var _packed_cache := {}
var _logical_instances := 0
var _built := false

## Queues one authored PackedScene prop placement into its spatial MultiMesh batch.
func queue_asset_instance(
	asset_path: String,
	placement: Transform3D,
	role: String,
	category: String,
	cluster: String,
	high_range_end := 0.0
) -> bool:
	if _built or not ResourceLoader.exists(asset_path):
		return false
	if not _packed_cache.has(asset_path):
		_packed_cache[asset_path] = load(asset_path) as PackedScene
	if _packed_cache[asset_path] == null:
		return false
	var key := "%s|%s|%s|%s|%.3f" % [asset_path, role, category, cluster, high_range_end]
	if not _asset_batches.has(key):
		_asset_batches[key] = {
			"path": asset_path,
			"role": role,
			"category": category,
			"cluster": cluster,
			"range_end": high_range_end,
			"placements": [],
		}
	_asset_batches[key].placements.append(placement)
	_logical_instances += 1
	return true

## Queues one low-detail proxy mesh placement into its spatial MultiMesh batch.
func queue_mesh_instance(
	batch_name: String,
	mesh: Mesh,
	placement: Transform3D,
	role: String,
	cluster: String,
	range_begin := 0.0,
	range_end := 0.0
) -> void:
	if _built or mesh == null:
		return
	var key := "%s|%s|%s|%.3f|%.3f" % [batch_name, role, cluster, range_begin, range_end]
	if not _mesh_batches.has(key):
		_mesh_batches[key] = {
			"name": batch_name,
			"mesh": mesh,
			"role": role,
			"cluster": cluster,
			"range_begin": range_begin,
			"range_end": range_end,
			"placements": [],
		}
	_mesh_batches[key].placements.append(placement)

## Builds all queued MultiMeshInstance3D batches once and locks further queueing.
func build_batches() -> void:
	if _built:
		return
	_built = true
	var asset_keys := _asset_batches.keys()
	asset_keys.sort()
	for key in asset_keys:
		_build_asset_batch(_asset_batches[key])
	var mesh_keys := _mesh_batches.keys()
	mesh_keys.sort()
	for key in mesh_keys:
		var data: Dictionary = _mesh_batches[key]
		_create_batch(
			"%s_%s_Low" % [data.name, data.cluster],
			data.mesh,
			data.placements,
			data.role,
			data.name,
			data.cluster,
			float(data.range_begin),
			float(data.range_end),
			"low"
		)

## Scales batch visibility distances to match the active graphics `quality` preset.
func apply_quality(quality: int) -> void:
	var scale: float = float(QUALITY_RANGE_SCALE[clampi(quality, 0, QUALITY_RANGE_SCALE.size() - 1)])
	for child in get_children():
		if not child is MultiMeshInstance3D:
			continue
		var geometry := child as MultiMeshInstance3D
		var base_begin := float(geometry.get_meta("lod_range_begin", 0.0))
		var base_end := float(geometry.get_meta("lod_range_end", 0.0))
		geometry.visibility_range_begin = base_begin * scale if base_begin > 0.0 else 0.0
		geometry.visibility_range_end = base_end * scale if base_end > 0.0 else 0.0

## Shows or hides every batch whose spatial cluster starts with `prefix`.
func set_clusters_visible(prefix: String, shown: bool) -> void:
	for child in get_children():
		if child is MultiMeshInstance3D and str(child.get_meta("spatial_cluster", "")).begins_with(prefix):
			(child as MultiMeshInstance3D).visible = shown

## Returns counts of queued logical instances, high/low batches, and rendered instances.
func get_stats() -> Dictionary:
	var high_batches := 0
	var low_batches := 0
	var rendered_instances := 0
	for child in get_children():
		if not child is MultiMeshInstance3D:
			continue
		var batch := child as MultiMeshInstance3D
		if batch.is_in_group("prop_lod_low"):
			low_batches += 1
		else:
			high_batches += 1
		if batch.multimesh != null:
			rendered_instances += batch.multimesh.instance_count
	return {
		"logical_instances": _logical_instances,
		"draw_batches": high_batches + low_batches,
		"high_batches": high_batches,
		"low_batches": low_batches,
		"rendered_instances": rendered_instances,
	}

func _build_asset_batch(data: Dictionary) -> void:
	var packed: PackedScene = _packed_cache[data.path]
	var reference := packed.instantiate() as Node3D
	if reference == null:
		return
	for node in reference.find_children("*", "MeshInstance3D", true, false):
		var source := node as MeshInstance3D
		if source.mesh == null:
			continue
		var local_transform := _relative_transform(reference, source)
		var transforms: Array[Transform3D] = []
		for placement in data.placements:
			transforms.append(placement * local_transform)
		_create_batch(
			"%s_%s_%s_High" % [data.category, data.cluster, source.name],
			source.mesh,
			transforms,
			data.role,
			data.category,
			data.cluster,
			0.0,
			float(data.range_end),
			"high"
		)
	reference.free()

func _create_batch(
	batch_name: String,
	mesh: Mesh,
	transforms: Array,
	role: String,
	category: String,
	cluster: String,
	range_begin: float,
	range_end: float,
	tier: String
) -> void:
	if transforms.is_empty():
		return
	var multi_mesh := MultiMesh.new()
	multi_mesh.transform_format = MultiMesh.TRANSFORM_3D
	multi_mesh.mesh = mesh
	multi_mesh.instance_count = transforms.size()
	for index in transforms.size():
		multi_mesh.set_instance_transform(index, transforms[index])

	var instance := MultiMeshInstance3D.new()
	instance.name = batch_name
	instance.multimesh = multi_mesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	instance.visibility_range_begin = range_begin
	instance.visibility_range_end = range_end
	if range_begin > 0.0 or range_end > 0.0:
		instance.visibility_range_begin_margin = 14.0
		instance.visibility_range_end_margin = 14.0
		instance.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	instance.set_meta("style_role", role)
	instance.set_meta("source_category", category)
	instance.set_meta("spatial_cluster", cluster)
	instance.set_meta("lod_range_begin", range_begin)
	instance.set_meta("lod_range_end", range_end)
	instance.add_to_group("style_" + role)
	if tier == "high":
		instance.add_to_group("blender_authored_art")
	instance.add_to_group("batched_prop")
	instance.add_to_group("prop_lod_" + tier)
	add_child(instance)

func _relative_transform(root_node: Node3D, node: Node3D) -> Transform3D:
	var result := node.transform
	var current := node.get_parent()
	while current != null and current != root_node:
		if current is Node3D:
			result = (current as Node3D).transform * result
		current = current.get_parent()
	return result
