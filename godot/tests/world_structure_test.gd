extends "res://tests/test_case.gd"

## Headless contract smoke test for the runtime-authored world. This intentionally
## does not duplicate wind math; its stub only proves WorldBuilder consumes the
## shared sample_at(position, time) seam and produces all structural landmarks.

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
	if not _require(world.get_tree().get_nodes_in_group("course_gate").size() == 7, "seven ordered course gates exist"):
		return
	for index in world.course.gate_count():
		var gate := world.find_child(world.course.gate_name(index), true, false) as Node3D
		if not _require(gate != null and gate.global_transform.is_equal_approx(world.course.gate_transform(index)), "gate %d is placed from the course definition" % (index + 1)):
			return
	if not _require(world.get_tree().get_nodes_in_group("course_ramp").size() == 2, "two collidable launch ramps exist"):
		return
	if not _require(world.get_tree().get_nodes_in_group("grind_rail").size() == 7, "seven visual-only grind segments form four freestyle lines"):
		return
	if not _require(world.get_tree().get_nodes_in_group("boundary_reef").size() == 1, "boundary reef exists"):
		return
	if not _require(world.get_tree().get_nodes_in_group("world_collision").size() >= 40, "arena has extensive collision coverage"):
		return
	if not _require(world.get_tree().get_nodes_in_group("style_water").size() == 1, "water exposes a style hook"):
		return
	if not _require(world.get_tree().get_nodes_in_group("style_island").size() + world.get_tree().get_nodes_in_group("style_land").size() >= 4, "islands expose style hooks"):
		return
	var batch_stats: Dictionary = world.get_prop_batch_stats()
	if not _require(int(batch_stats.get("logical_instances", 0)) == 55, "all repeated course props enter the batching contract (%d)" % int(batch_stats.get("logical_instances", 0))):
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


func _require(condition: bool, message: String) -> bool:
	if not condition:
		push_error("World structure test failed: %s" % message)
		quit(1)
		return false
	return true
