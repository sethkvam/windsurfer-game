extends SceneTree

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
	if not _require(world.get_tree().get_nodes_in_group("course_ramp").size() == 2, "two collidable launch ramps exist"):
		return
	if not _require(world.get_tree().get_nodes_in_group("boundary_reef").size() == 1, "boundary reef exists"):
		return
	if not _require(world.get_tree().get_nodes_in_group("world_collision").size() >= 40, "arena has extensive collision coverage"):
		return
	if not _require(world.get_tree().get_nodes_in_group("style_water").size() == 1, "water exposes a style hook"):
		return
	if not _require(world.get_tree().get_nodes_in_group("style_land").size() >= 4, "islands expose style hooks"):
		return
	if not _require(wind.sample_count > 0, "wind visualization samples the supplied WindField"):
		return

	print("World structure test passed: %d wind samples" % wind.sample_count)
	quit(0)


func _require(condition: bool, message: String) -> bool:
	if not condition:
		push_error("World structure test failed: %s" % message)
		quit(1)
		return false
	return true
