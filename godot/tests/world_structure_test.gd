extends "res://tests/test_case.gd"

## Headless contract smoke test for the runtime-authored world. This intentionally
## does not duplicate wind math; its stub only proves WorldBuilder consumes the
## shared sample_at(position, time) seam and produces all structural landmarks.

const CourseCatalogScript := preload("res://gameplay/courses/course_catalog.gd")

class StubWindField:
	extends RefCounted
	var sample_count := 0

	func sample_at(_position: Vector3, _simulation_time: float) -> WindSample:
		sample_count += 1
		var sample := WindSample.new()
		sample.velocity = Vector3(9.0, 0.0, -4.0)
		return sample


class CalmWindField:
	extends RefCounted

	func sample_at(_position: Vector3, _simulation_time: float) -> WindSample:
		var sample := WindSample.new()
		sample.velocity = Vector3.ZERO
		return sample


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var wind := StubWindField.new()
	var world := WorldBuilder.new()
	root.add_child(world)
	world.configure(wind)
	# SceneTree.physics_frame is emitted before nodes receive _physics_process().
	# Crossing back to an idle frame guarantees each awaited physics tick has
	# actually run the visualizer before its sample count is inspected.
	for _frame in 3:
		await physics_frame
		await process_frame

	if not _require(world.get_spawn_transform().origin.is_equal_approx(GameConfig.START_POSITION), "spawn transform follows GameConfig"):
		return
	if not _require(world.get_tree().get_nodes_in_group("course_gate").size() == 14, "both courses' seven ordered gates exist"):
		return
	for definition: CourseDefinition in CourseCatalogScript.ALL:
		var course_root := world.find_child("%sCourse" % definition.title.replace(" ", ""), true, false) as Node3D
		for index in definition.gate_count():
			var gate := course_root.get_node_or_null(definition.gate_name(index)) as Node3D if course_root != null else null
			if not _require(gate != null and gate.global_transform.is_equal_approx(definition.gate_transform(index)), "%s gate %d is placed from the course definition" % [definition.title, index + 1]):
				return
	if not _require(_shows_only(world, CourseCatalogScript.WINDWARD_CIRCUIT), "only the Windward Circuit shows and collides at first"):
		return
	world.set_active_course(CourseCatalogScript.DOWNWIND_SLALOM)
	if not _require(_shows_only(world, CourseCatalogScript.DOWNWIND_SLALOM), "activating the Downwind Slalom swaps the gates, buoys and their collision"):
		return
	world.set_active_course(CourseCatalogScript.WINDWARD_CIRCUIT)
	if not _require(world.get_tree().get_nodes_in_group("course_ramp").size() == 2, "two collidable launch ramps exist"):
		return
	if not _require(world.get_tree().get_nodes_in_group("grind_rail").size() == 7, "seven visual-only grind segments form four freestyle lines"):
		return
	if not _require(world.get_tree().get_nodes_in_group("boundary_reef").size() == 1, "boundary reef exists"):
		return
	var shelves := world.get_tree().get_nodes_in_group("sand_shelf")
	if not _require(shelves.size() == GameConfig.ISLANDS.size() + 1, "a sand shelf lies under each island's calm water and the reef's"):
		return
	for shelf: MeshInstance3D in shelves:
		# Rolling Swell troughs reach about 1.4 m: a shelf above that would ring
		# itself with shore foam or poke through the sea.
		if not _require(shelf.get_aabb().end.y <= -2.0 and shelf.get_child_count() == 0 and not shelf.is_in_group("world_collision"), "%s stays deep and visual-only" % shelf.name):
			return
	if not _require(world.get_tree().get_nodes_in_group("world_collision").size() >= 40, "arena has extensive collision coverage"):
		return
	if not _require(world.get_tree().get_nodes_in_group("style_water").size() == 1, "water exposes a style hook"):
		return
	if not _require(world.get_tree().get_nodes_in_group("style_island").size() + world.get_tree().get_nodes_in_group("style_land").size() >= 4, "islands expose style hooks"):
		return
	var batch_stats: Dictionary = world.get_prop_batch_stats()
	if not _require(int(batch_stats.get("logical_instances", 0)) == 74, "all repeated course props enter the batching contract (%d)" % int(batch_stats.get("logical_instances", 0))):
		return
	if not _require(int(batch_stats.get("draw_batches", 999)) < 100, "spatial MultiMesh clustering bounds repeated-prop draw batches"):
		return
	if not _require(int(batch_stats.get("low_batches", 0)) >= 10, "buoys and rocks retain low-detail distance proxies (%d)" % int(batch_stats.get("low_batches", 0))):
		return
	if not _require(world.get_tree().get_nodes_in_group("batched_prop").size() == int(batch_stats.get("draw_batches", -1)), "every reported prop batch is a MultiMesh node"):
		return
	var ranged_high: MultiMeshInstance3D
	for node in world.get_tree().get_nodes_in_group("prop_lod_high"):
		if node is MultiMeshInstance3D and node.visibility_range_end > 0.0:
			ranged_high = node
			break
	if not _require(ranged_high != null, "high-detail prop clusters expose a finite LOD range"):
		return
	var balanced_range := ranged_high.visibility_range_end
	var settings := root.get_node_or_null("GameSettings")
	if settings != null:
		settings.set_graphics_quality(0)
		await process_frame
		if not _require(ranged_high.visibility_range_end < balanced_range, "Performance quality switches to proxy LOD sooner"):
			return
		settings.set_graphics_quality(1)
	if not _require(world.get_tree().get_nodes_in_group("blender_authored_art").size() >= 40, "Blender-authored landmark and course art is batched"):
		return
	if not _require(world.find_child("WindwardBeaconArt", true, false) is Node3D, "authored windward beacon is composed"):
		return
	if not _require(wind.sample_count > 0, "wind visualization samples the supplied WindField"):
		return
	var visualizer := world.find_child("SpatialWindStreaks", true, false) as WindVisualizer
	if not _require(visualizer != null and visualizer.get_visible_streak_count() > 0, "moving wind produces visible speed-scaled streaks"):
		return
	var moving_color := visualizer.multimesh.get_instance_color(0)
	if not _require(moving_color.a > 0.0, "moving wind animates streak brightness"):
		return

	var calm_visualizer := WindVisualizer.new()
	calm_visualizer.name = "CalmWindProbe"
	calm_visualizer.configure(CalmWindField.new())
	root.add_child(calm_visualizer)
	for _frame in 2:
		await physics_frame
		await process_frame
	if not _require(calm_visualizer.get_visible_streak_count() == 0, "calm wind produces no visible world streaks"):
		return
	if not _require(calm_visualizer.multimesh.visible_instance_count == 0, "calm wind removes the streak draw range"):
		return
	calm_visualizer.queue_free()

	print(
		"PASS world_structure_test: %d wind samples; %d repeated props -> %d draw batches" % [
			wind.sample_count,
			int(batch_stats.logical_instances),
			int(batch_stats.draw_batches),
		]
	)
	quit(0)


## Only `active`'s gates and buoys are visible and only its gates process, so
## the other course's pillars are out of the physics space.
func _shows_only(world: WorldBuilder, active: CourseDefinition) -> bool:
	if world.course != active:
		return false
	for gate: Node3D in world.get_tree().get_nodes_in_group("course_gate"):
		var is_active := str(gate.get_meta("course_id")) == active.id
		if gate.is_visible_in_tree() != is_active or gate.can_process() != is_active:
			return false
	var course_batches := 0
	for batch: MultiMeshInstance3D in world.get_tree().get_nodes_in_group("batched_prop"):
		var cluster := str(batch.get_meta("spatial_cluster"))
		for definition: CourseDefinition in CourseCatalogScript.ALL:
			if cluster.begins_with(definition.id):
				course_batches += 1
				if batch.visible != (definition == active):
					return false
	return course_batches > 0


func _require(condition: bool, message: String) -> bool:
	if not condition:
		push_error("World structure test failed: %s" % message)
		quit(1)
		return false
	return true
