extends "res://tests/test_case.gd"

const CourseDirectorScript := preload("res://gameplay/course_director.gd")

var _failures: Array[String] = []
var _gate_events: Array[Dictionary] = []
var _lap_events: Array[Dictionary] = []
var _course_packets: Array[Dictionary] = []
var _player: Node3D
var _director
var _ordered_gates: Array[Node3D] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var events := root.get_node_or_null("GameEvents")
	if events == null:
		events = preload("res://core/game_events.gd").new()
		events.name = "GameEvents"
		root.add_child(events)
	events.gate_cleared.connect(_on_gate_cleared)
	events.lap_completed.connect(_on_lap_completed)
	events.course_updated.connect(_on_course_updated)

	var settings := root.get_node_or_null("GameSettings")
	if settings == null:
		settings = preload("res://core/game_settings.gd").new()
		settings.name = "GameSettings"
		root.add_child(settings)
	var original_settings: Dictionary = settings.snapshot()

	var world := _build_fake_world()
	root.add_child(world)
	_player = Node3D.new()
	_player.name = "CourseTestPlayer"
	_player.position = Vector3(0.0, 0.0, 10.0)
	root.add_child(_player)

	# A course gate elsewhere in the tree must never enter discovery.
	var unrelated_gate := Node3D.new()
	unrelated_gate.name = "UnrelatedCourseGate"
	unrelated_gate.set_meta("course_order", -20)
	unrelated_gate.add_to_group("course_gate")
	root.add_child(unrelated_gate)

	# Configure before _ready to exercise the main composition order.
	_director = CourseDirectorScript.new()
	_director.name = "CourseDirectorUnderTest"
	_director.configure(_player, world)
	root.add_child(_director)
	_director.set_physics_process(false)
	_director.set_process(false)
	await process_frame

	_expect(_director.gate_count == 7, "configuration discovers exactly seven descendant gates")
	_expect(_director.next_gate_index == 0, "a fresh course awaits the zero-based first gate")
	_expect(_director.lap_number == 1 and not _director.lap_active, "a fresh course awaits lap one")
	var beacon := _director.find_child("ActiveGateBeacon", true, false) as Node3D
	_expect(beacon != null, "active-gate guidance has a stable discoverable name")
	_expect(beacon != null and beacon.is_in_group("course_guidance"), "active beacon exposes the course_guidance group")
	_expect(beacon != null and beacon.visible, "the first active gate is visibly guided")
	_expect(beacon != null and int(beacon.get_meta("active_gate_index", -1)) == 0, "guidance initially identifies gate one")
	var beacon_beam := beacon.find_child("ActiveGateBeam", true, false) as MeshInstance3D if beacon != null else null
	_expect(beacon_beam != null and beacon_beam.get_meta("presentation_effect", "") == "course_guidance", "guidance geometry is protected from global scenery restyling")
	_expect(beacon != null and beacon.global_position.is_equal_approx(_ordered_gates[0].global_position), "gate sorting follows course_order rather than tree insertion order")

	# Configuration after _ready must also tolerate absent dependencies and then
	# become usable when dependencies arrive.
	var late_director = CourseDirectorScript.new()
	late_director.name = "LateConfiguredCourseDirector"
	root.add_child(late_director)
	late_director.set_physics_process(false)
	late_director.set_process(false)
	await process_frame
	late_director.configure(null, null)
	_expect(late_director.gate_count == 0, "absent player/world configuration is safe")
	late_director.configure(_player, world)
	_expect(late_director.gate_count == 7, "configuration after ready discovers the course")
	late_director.queue_free()
	await process_frame

	# Gate one starts the clock and counts as the first clear.
	_step(0.25, _ordered_gates[0].global_position)
	_expect(_director.lap_active, "entering gate one starts the lap")
	_expect(_director.next_gate_index == 1, "gate one advances to gate two")
	_expect(is_zero_approx(_director.elapsed_seconds), "the starting crossing defines time zero")
	_expect(_gate_events.size() == 1 and int(_gate_events[0].gate_index) == 1, "gate one emits one one-based clear event")

	# Gates one and two deliberately overlap. Remaining in the shared volume must
	# not advance a second time; an out-of-order gate also must not clear it.
	_step(0.50, _ordered_gates[0].global_position)
	_expect(_gate_events.size() == 1 and _director.next_gate_index == 1, "remaining inside cannot clear an overlapping next gate")
	_step(0.40, _ordered_gates[2].global_position)
	_expect(_gate_events.size() == 1 and _director.next_gate_index == 1, "an out-of-order gate cannot advance the course")
	_step(0.60, _ordered_gates[1].global_position)
	_expect(_gate_events.size() == 2 and int(_gate_events[1].gate_index) == 2, "exiting and re-entering clears the expected gate")
	_expect(is_equal_approx(_director.elapsed_seconds, 1.50), "lap time accumulates only supplied physics delta")
	_expect(beacon != null and int(beacon.get_meta("active_gate_index", -1)) == 2, "active guidance switches to the newly expected gate")
	_expect(beacon != null and beacon.global_position.is_equal_approx(_ordered_gates[2].global_position), "active guidance moves to the next ordered gate")

	for gate_index in range(2, 7):
		_step(0.50, _ordered_gates[gate_index].global_position)
	_expect(_gate_events.size() == 7, "all seven ordered gates clear exactly once")
	_expect(_lap_events.size() == 1, "gate seven completes exactly one lap")
	_expect(is_equal_approx(float(_lap_events[0].lap_seconds), 4.0), "first lap reports deterministic split time")
	_expect(bool(_lap_events[0].is_personal_best), "first completion establishes a personal best")
	_expect(is_equal_approx(_director.best_seconds, 4.0), "director retains the first personal best")
	_expect(_director.lap_number == 2 and not _director.lap_active, "completion advances to lap two and awaits gate one")
	_expect(_director.next_gate_index == 0 and is_zero_approx(_director.elapsed_seconds), "completion resets course progress and timer")
	_expect(beacon != null and int(beacon.get_meta("active_gate_index", -1)) == 0, "completion returns active guidance to gate one")

	# A slower second lap completes normally without replacing the session best.
	_step(0.10, _ordered_gates[0].global_position)
	_step(1.00, _ordered_gates[2].global_position)
	_step(1.00, _ordered_gates[1].global_position)
	for gate_index in range(2, 7):
		_step(1.00, _ordered_gates[gate_index].global_position)
	_expect(_lap_events.size() == 2, "a second ordered traversal completes another lap")
	_expect(is_equal_approx(float(_lap_events[1].lap_seconds), 7.0), "second lap reports its slower deterministic time")
	_expect(not bool(_lap_events[1].is_personal_best), "a slower lap is not marked as a personal best")
	_expect(is_equal_approx(float(_lap_events[1].best_seconds), 4.0) and is_equal_approx(_director.best_seconds, 4.0), "a slower lap preserves the session best")

	# Reset cancels only the current attempt; completed-lap numbering and best are
	# session state and survive.
	_step(0.10, _ordered_gates[0].global_position)
	_step(2.00, Vector3(0.0, 0.0, 10.0))
	_expect(_director.lap_active and _director.elapsed_seconds >= 2.0, "third attempt is active before reset")
	events.emit_signal("run_reset")
	_expect(not _director.lap_active and _director.next_gate_index == 0, "run_reset cancels the attempt and returns to gate one")
	_expect(is_zero_approx(_director.elapsed_seconds), "run_reset clears the active timer")
	_expect(is_equal_approx(_director.best_seconds, 4.0), "run_reset preserves the session personal best")
	_expect(_director.lap_number == 3, "run_reset does not erase completed-lap numbering")

	var latest_packet: Dictionary = _course_packets.back() if not _course_packets.is_empty() else {}
	for key in ["gate_count", "next_gate", "lap_number", "lap_active", "elapsed_seconds", "best_seconds", "distance_to_next", "objective", "progress"]:
		_expect(latest_packet.has(key), "course update includes %s" % key)
	_expect(float(latest_packet.get("progress", -1.0)) >= 0.0 and float(latest_packet.get("progress", 2.0)) <= 1.0, "course progress stays normalized")
	_expect(float(latest_packet.get("distance_to_next", -1.0)) >= 0.0, "distance to next gate is non-negative")
	_expect(not String(latest_packet.get("objective", "")).is_empty(), "course update supplies a readable objective")

	settings.set_graphics_quality(0)
	_expect(beacon != null and not beacon.get_node("ActiveGateChevrons").visible, "Performance quality bounds guidance detail")
	settings.set_graphics_quality(1)
	settings.set_reduced_motion(true)
	_director._process(0.35)
	_expect(beacon != null and beacon.scale.is_equal_approx(Vector3.ONE), "reduced motion cancels beacon pulsing")
	settings.set_reduced_motion(false)
	_director._process(0.20)
	_expect(beacon != null and not beacon.scale.is_equal_approx(Vector3.ONE), "standard motion gives the active beacon a restrained pulse")
	settings.set_graphics_quality(int(original_settings.graphics_quality))
	settings.set_reduced_motion(bool(original_settings.reduced_motion))

	_director.queue_free()
	_player.queue_free()
	world.queue_free()
	unrelated_gate.queue_free()
	await process_frame

	if _failures.is_empty():
		print("PASS course_director_test: ordered seven-gate timing, debounce, best, reset, events and guidance")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _build_fake_world() -> Node3D:
	var world := Node3D.new()
	world.name = "FakeCourseWorld"
	var gate_root := Node3D.new()
	gate_root.name = "NestedGateRoot"
	world.add_child(gate_root)
	var positions := [
		Vector3(0.0, 0.0, 0.0),
		Vector3(0.0, 0.0, 0.0),
		Vector3(20.0, 0.0, 0.0),
		Vector3(40.0, 0.0, 0.0),
		Vector3(60.0, 0.0, 0.0),
		Vector3(80.0, 0.0, 0.0),
		Vector3(100.0, 0.0, 0.0),
	]
	_ordered_gates.resize(7)
	for course_order in [4, 0, 6, 2, 1, 5, 3]:
		var gate := Node3D.new()
		gate.name = "Gate%02d" % (course_order + 1)
		gate.position = positions[course_order]
		gate.set_meta("course_order", course_order)
		gate.add_to_group("course_gate")
		gate_root.add_child(gate)
		_ordered_gates[course_order] = gate
	return world


func _step(delta: float, player_position: Vector3) -> void:
	_player.global_position = player_position
	_director._physics_process(delta)


func _on_gate_cleared(gate_index: int, gate_count: int, split_seconds: float) -> void:
	_gate_events.append({
		"gate_index": gate_index,
		"gate_count": gate_count,
		"split_seconds": split_seconds,
	})


func _on_lap_completed(lap: int, lap_seconds: float, best_seconds: float, is_personal_best: bool) -> void:
	_lap_events.append({
		"lap_number": lap,
		"lap_seconds": lap_seconds,
		"best_seconds": best_seconds,
		"is_personal_best": is_personal_best,
	})


func _on_course_updated(data: Dictionary) -> void:
	_course_packets.append(data.duplicate(true))


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures.append("FAIL course_director_test: " + message)
