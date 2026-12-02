extends "res://tests/test_case.gd"

const CourseDirectorScript := preload("res://gameplay/course_director.gd")
## A test-only second course: seven gates in a line whose first two overlap,
## with smaller trigger volumes and a last gate turned 90°.
const STRAIGHT_COURSE := preload("res://tests/fixtures/straight_test_course.tres")
const WINDWARD_CIRCUIT := preload("res://gameplay/courses/windward_circuit.tres")

var _failures: Array[String] = []
var _gate_events: Array[Dictionary] = []
var _lap_events: Array[Dictionary] = []
var _course_packets: Array[Dictionary] = []
var _player: Node3D
var _director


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

	_check_windward_circuit_data()

	_player = Node3D.new()
	_player.name = "CourseTestPlayer"
	_player.position = Vector3(0.0, 0.0, 10.0)
	root.add_child(_player)

	# Configure before _ready to exercise the main composition order.
	_director = CourseDirectorScript.new()
	_director.name = "CourseDirectorUnderTest"
	_director.configure(_player, STRAIGHT_COURSE)
	root.add_child(_director)
	_director.set_physics_process(false)
	_director.set_process(false)
	await process_frame

	_expect(_director.gate_count == 7, "configuration loads exactly the definition's seven gates")
	_expect(_director.course_id == "straight-test-course", "the director reports the configured course's id")
	var route: Array[Dictionary] = _director.get_checkpoint_route()
	_expect(route.size() == 7 and is_equal_approx(float(route[0].radius), 5.0) and (route[2].position as Vector3).is_equal_approx(_gate(2)), "the Gale Run route follows the definition's gates and trigger size")
	_expect(_director.next_gate_index == 0, "a fresh course awaits the zero-based first gate")
	_expect(_director.lap_number == 1 and not _director.lap_active, "a fresh course awaits lap one")
	var beacon := _director.find_child("ActiveGateBeacon", true, false) as Node3D
	_expect(beacon != null, "active-gate guidance has a stable discoverable name")
	_expect(beacon != null and beacon.is_in_group("course_guidance"), "active beacon exposes the course_guidance group")
	_expect(beacon != null and beacon.visible, "the first active gate is visibly guided")
	var beacon_beam := beacon.find_child("ActiveGateBeam", true, false) as MeshInstance3D if beacon != null else null
	_expect(beacon_beam != null and beacon_beam.get_meta("presentation_effect", "") == "course_guidance", "guidance geometry is protected from global scenery restyling")
	_expect(beacon != null and beacon.global_position.is_equal_approx(_gate(0)), "guidance starts at the definition's first gate")

	# Configuration after _ready must also tolerate absent dependencies and then
	# become usable when dependencies arrive.
	var late_director = CourseDirectorScript.new()
	late_director.name = "LateConfiguredCourseDirector"
	root.add_child(late_director)
	late_director.set_physics_process(false)
	late_director.set_process(false)
	await process_frame
	late_director.configure(null, null)
	_expect(late_director.gate_count == 0, "absent player/course configuration is safe")
	late_director.configure(_player, STRAIGHT_COURSE)
	_expect(late_director.gate_count == 7, "configuration after ready loads the course")
	late_director.queue_free()
	await process_frame

	# Gate one starts the clock and counts as the first clear.
	_step(0.25, _gate(0))
	_expect(_director.lap_active, "entering gate one starts the lap")
	_expect(_director.next_gate_index == 1, "gate one advances to gate two")
	_expect(is_zero_approx(_director.elapsed_seconds), "the starting crossing defines time zero")
	_expect(_gate_events.size() == 1 and int(_gate_events[0].gate_index) == 1, "gate one emits one one-based clear event")

	# Gates one and two deliberately overlap. Remaining in the shared volume must
	# not advance a second time; an out-of-order gate also must not clear it.
	_step(0.50, _gate(0))
	_expect(_gate_events.size() == 1 and _director.next_gate_index == 1, "remaining inside cannot clear an overlapping next gate")
	_step(0.40, _gate(2))
	_expect(_gate_events.size() == 1 and _director.next_gate_index == 1, "an out-of-order gate cannot advance the course")
	_step(0.60, _gate(1))
	_expect(_gate_events.size() == 2 and int(_gate_events[1].gate_index) == 2, "exiting and re-entering clears the expected gate")
	_expect(is_equal_approx(_director.elapsed_seconds, 1.50), "lap time accumulates only supplied physics delta")
	_expect(beacon != null and beacon.global_position.is_equal_approx(_gate(2)), "active guidance moves to the next ordered gate")

	for gate_index in range(2, 6):
		_step(0.50, _gate(gate_index))
	# Gate seven is turned 90°, so 4 m along Z is inside its 5 m half-width but
	# outside the 2 m half-depth an unturned gate would have there.
	_step(0.50, _gate(6) + Vector3(0.0, 0.0, 4.0))
	_expect(_gate_events.size() == 7, "all seven ordered gates clear exactly once")
	_expect(_lap_events.size() == 1, "gate seven completes exactly one lap")
	_expect(is_equal_approx(float(_lap_events[0].lap_seconds), 4.0), "first lap reports deterministic split time")
	_expect(bool(_lap_events[0].is_personal_best), "first completion establishes a personal best")
	_expect(is_equal_approx(_director.best_seconds, 4.0), "director retains the first personal best")
	_expect(_director.lap_number == 2 and not _director.lap_active, "completion advances to lap two and awaits gate one")
	_expect(_director.next_gate_index == 0 and is_zero_approx(_director.elapsed_seconds), "completion resets course progress and timer")
	_expect(beacon != null and beacon.global_position.is_equal_approx(_gate(0)), "completion returns active guidance to gate one")

	# A slower second lap completes normally without replacing the session best.
	_step(0.10, _gate(0))
	_step(1.00, _gate(2))
	_step(1.00, _gate(1))
	for gate_index in range(2, 7):
		_step(1.00, _gate(gate_index))
	_expect(_lap_events.size() == 2, "a second ordered traversal completes another lap")
	_expect(is_equal_approx(float(_lap_events[1].lap_seconds), 7.0), "second lap reports its slower deterministic time")
	_expect(not bool(_lap_events[1].is_personal_best), "a slower lap is not marked as a personal best")
	_expect(is_equal_approx(float(_lap_events[1].best_seconds), 4.0) and is_equal_approx(_director.best_seconds, 4.0), "a slower lap preserves the session best")

	# Reset cancels only the current attempt; completed-lap numbering and best are
	# session state and survive.
	_step(0.10, _gate(0))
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

	# Exercise the live completion's comparison, including its existing unchecked
	# input contract. Persistence separately rejects these invalid lap times.
	for time in [4.0, 3.0, 5.0]:
		_director.elapsed_seconds = time
		_director._complete_lap()
		_expect(bool(_lap_events.back().is_personal_best) == (time == 3.0), "only a strict time improvement is marked as a live best")
	_expect(is_equal_approx(_director.best_seconds, 3.0), "tie, improvement and worse lap retain the fastest time")
	_director.best_seconds = 0.0
	_director.elapsed_seconds = 0.0
	_director._complete_lap()
	_expect(bool(_lap_events.back().is_personal_best), "the live clock preserves its unchecked zero-first-lap behavior")

	# Lap numbering is per course and per activity: another course, or the
	# next activity on the same course, starts again from lap one.
	_director.set_course(WINDWARD_CIRCUIT)
	_expect(_director.lap_number == 1, "another course numbers its laps from one")
	_director._complete_lap()
	_director.set_activity_enabled(false)
	_director.set_activity_enabled(true)
	_expect(_director.lap_number == 1, "the next activity on the same course numbers its laps from one")

	_director.queue_free()
	_player.queue_free()
	await process_frame

	if _failures.is_empty():
		print("PASS course_director_test: Windward Circuit data, and a second course drives ordered seven-gate timing, debounce, best, reset, events and guidance")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


## Personal bests and saved ghosts are keyed by course id and only stay fair
## while the layout is unchanged, so the shipped data must match the gates
## WorldBuilder generated before courses became data.
func _check_windward_circuit_data() -> void:
	var course: CourseDefinition = WINDWARD_CIRCUIT
	_expect(course.id == "windward-circuit", "Windward Circuit keeps the id its bests and ghost are saved under")
	_expect(course.gate_count() == 7 and course.gate_positions.size() == course.gate_yaw_degrees.size(), "Windward Circuit defines seven complete gates")
	_expect(course.gate_half_extents.is_equal_approx(Vector3(7.0, 6.5, 3.5)), "Windward Circuit keeps its gate trigger size")
	_expect(course.marker_positions.size() == 20, "Windward Circuit keeps its twenty route buoys")
	var angles := [18.0, 68.0, 117.0, 164.0, 212.0, 260.0, 310.0]
	for index in mini(angles.size(), course.gate_count()):
		var angle := deg_to_rad(angles[index])
		var tangent := Vector3(-sin(angle), 0.0, cos(angle))
		var legacy := Transform3D(Basis.looking_at(-tangent, Vector3.UP), Vector3(cos(angle), 0.0, sin(angle)) * 88.0)
		var gate := course.gate_transform(index)
		_expect(
			gate.origin.is_equal_approx(legacy.origin) and gate.basis.is_equal_approx(legacy.basis),
			"Windward Circuit gate %d keeps its pre-data position and heading" % (index + 1)
		)


func _gate(index: int) -> Vector3:
	return STRAIGHT_COURSE.gate_positions[index]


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
