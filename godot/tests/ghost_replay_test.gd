extends "res://tests/test_case.gd"

## The personal-best Windward Circuit lap is recorded, saved, and replayed as
## a ghost on the lap clock; slower, abandoned or stale laps never replace it.

const TestTemp := preload("res://tests/test_temp.gd")
const GhostDirectorScript := preload("res://gameplay/ghost_director.gd")
const GhostLapScript := preload("res://gameplay/ghost_lap.gd")
const PersonalRecordsScript := preload("res://core/personal_records.gd")

var _failures := 0
var _save_path := TestTemp.path("windfall-ghost-%d.ghost") % OS.get_process_id()


class FakeCourse:
	extends Node
	signal record_changed(record_id: String)
	var course_id := "windward-circuit"
	var lap_active := false
	var elapsed_seconds := 0.0
	var best_seconds := 0.0
	var lap_number := 1


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(_save_path))
	var course := FakeCourse.new()
	root.add_child(course)
	var player := Node3D.new()
	root.add_child(player)
	var director := GhostDirectorScript.new()
	director.configure(player, course, _save_path)
	root.add_child(director)
	director.set_physics_process(false)
	await process_frame
	var ghost := director.get_node("GhostRider") as Node3D

	# Lap 1 runs east at 10 m/s for 4 s and sets the first best.
	_sail_lap(course, director, player, 4.0, Vector3.RIGHT * 10.0)
	_check(director.best_lap != null and is_equal_approx(director.best_lap.lap_seconds, 4.0), "the first completed lap becomes the ghost")
	_check(director.best_lap.duration() == 4.0, "the final pose is recorded at the lap time")
	var loaded := GhostLapScript.load_file(_save_path)
	_check(loaded != null and loaded.samples == director.best_lap.samples, "the ghost round-trips through its save file")
	_check(loaded != null and loaded.course_id == "windward-circuit", "the ghost is keyed by the course's id")
	_check(GhostDirectorScript.save_path_for("windward-circuit") == "user://ghosts/windward-circuit.ghost", "the Windward Circuit ghost keeps its saved path")

	# Lap 2 runs north; the ghost replays lap 1 on the same clock.
	_start_lap(course, director)
	player.global_position = Vector3(0.0, 0.0, -50.0)
	course.elapsed_seconds = 2.0
	director._physics_process(0.0)
	_check(ghost.visible, "the ghost shows during the next lap")
	_check(ghost.global_position.distance_to(Vector3(20.0, 0.0, 0.0)) < 0.01, "the ghost is where the best lap was at the same time")
	player.global_position = ghost.global_position + Vector3(1.0, 0.0, 0.0)
	director._physics_process(0.0)
	_check(not ghost.visible, "the ghost fades out when the player is right beside it")

	# A slower lap keeps the old ghost.
	_finish_lap(course, director, 5.0, 4.0)
	_check(is_equal_approx(director.best_lap.lap_seconds, 4.0), "a slower lap does not replace the ghost")
	_check(not ghost.visible, "the ghost hides between laps")

	var first_samples := director.best_lap.samples.duplicate()
	_sail_lap(course, director, player, 4.0, Vector3.BACK * 10.0)
	_check(director.best_lap.samples == first_samples, "a tied lap keeps the poses associated with the existing best")

	# A reset mid-lap discards the recording even if its time would be faster.
	_start_lap(course, director)
	course.elapsed_seconds = 1.0
	director._physics_process(0.0)
	course.lap_active = false
	course.elapsed_seconds = 0.0
	director._physics_process(0.0)
	_check(director.recording == null and is_equal_approx(director.best_lap.lap_seconds, 4.0), "an abandoned lap is discarded")

	# A faster lap replaces it.
	_sail_lap(course, director, player, 3.0, Vector3.BACK * 10.0)
	_check(is_equal_approx(director.best_lap.lap_seconds, 3.0), "a faster lap replaces the ghost")
	_check(director.best_lap.pose_at(1.5).rig.origin.distance_to(Vector3(0.0, 0.0, 15.0)) < 0.01, "poses interpolate between samples")

	# Results pause the game the moment the lap completes, and leaving them for
	# another course emits record_changed before this director runs again.
	# The new best must already be saved at the finish gate.
	_start_lap(course, director)
	var time := 0.0
	while time < 2.5:
		player.global_position = Vector3.LEFT * 10.0 * time
		course.elapsed_seconds = time
		director._physics_process(1.0 / 60.0)
		time += 1.0 / 60.0
	player.global_position = Vector3.LEFT * 25.0
	course.best_seconds = 2.5
	root.get_node("GameEvents").lap_completed.emit(course.lap_number, 2.5, 2.5, true)
	course.record_changed.emit(course.course_id)
	var saved_through_pause := GhostLapScript.load_file(_save_path)
	_check(saved_through_pause != null and is_equal_approx(saved_through_pause.lap_seconds, 2.5), "a best lap is saved at the finish, before results or a course change")
	_check(saved_through_pause != null and saved_through_pause.pose_at(2.5).rig.origin.distance_to(Vector3.LEFT * 25.0) < 0.01, "its last pose is at the finish gate, not where the rider is reset to")
	course.lap_active = false
	course.lap_number += 1

	# Clearing the profile's best makes a saved ghost stale.
	course.best_seconds = 0.0
	_check(director.playable_lap() == null, "a ghost without a matching course best is not played")

	# Tampered files load as no ghost.
	var file := FileAccess.open(_save_path, FileAccess.WRITE)
	file.store_var({"version": 1, "course_id": "windward-circuit", "lap_seconds": 3.0, "samples": PackedFloat32Array([0.0, 1.0])}, false)
	file.close()
	_check(GhostLapScript.load_file(_save_path) == null, "a malformed ghost file is rejected")

	DirAccess.remove_absolute(ProjectSettings.globalize_path(_save_path))
	await _test_daily_ghosts(player)
	if _failures == 0:
		print("PASS ghost_replay_test")
	quit(1 if _failures > 0 else 0)


## Each Daily Circuit day races its own ghost beside the course's, and only the
## latest day's ghost file is kept.
func _test_daily_ghosts(player: Node3D) -> void:
	var directory := TestTemp.path("windfall-ghosts-%d" % OS.get_process_id())
	DirAccess.make_dir_recursive_absolute(directory)
	var course := FakeCourse.new()
	root.add_child(course)
	var director := GhostDirectorScript.new()
	director.configure(player, course, directory.path_join("windward-circuit.ghost"))
	root.add_child(director)
	director.set_physics_process(false)
	await process_frame
	_sail_lap(course, director, player, 4.0, Vector3.RIGHT * 10.0)
	# The daily course changes from day to day.
	for record: String in ["downwind-slalom@2026-10-03", "windward-circuit@2026-10-04", "windward-circuit@2026-10-05"]:
		var day := record.get_slice("@", 1)
		course.course_id = record
		course.best_seconds = 0.0
		course.record_changed.emit(course.course_id)
		_check(director.best_lap == null, "%s starts without a ghost" % day)
		_sail_lap(course, director, player, 5.0, Vector3.BACK * 10.0)
		_check(director.best_lap != null and director.best_lap.course_id == course.course_id, "%s records its own ghost" % day)
	var files := DirAccess.get_files_at(directory)
	_check(files.has("windward-circuit@2026-10-05.ghost") and not files.has("windward-circuit@2026-10-04.ghost") and not files.has("downwind-slalom@2026-10-03.ghost"), "only today's daily ghost is kept, whatever course earlier days used (%s)" % [files])
	_check(files.has("windward-circuit.ghost"), "the course's own ghost is untouched by daily runs")
	course.course_id = "windward-circuit"
	course.best_seconds = 4.0
	course.record_changed.emit(course.course_id)
	_check(director.best_lap != null and is_equal_approx(director.best_lap.lap_seconds, 4.0), "leaving the daily returns to the course's ghost")
	for file in DirAccess.get_files_at(directory):
		DirAccess.remove_absolute(directory.path_join(file))
	DirAccess.remove_absolute(directory)
	director.queue_free()
	course.queue_free()


func _sail_lap(course: FakeCourse, director: Node, player: Node3D, seconds: float, velocity: Vector3) -> void:
	_start_lap(course, director)
	var time := 0.0
	while time < seconds:
		player.global_position = velocity * time
		course.elapsed_seconds = time
		director._physics_process(1.0 / 60.0)
		time += 1.0 / 60.0
	player.global_position = velocity * seconds
	var best := seconds if course.best_seconds <= 0.0 else minf(course.best_seconds, seconds)
	_finish_lap(course, director, seconds, best)


func _start_lap(course: FakeCourse, director: Node) -> void:
	course.lap_active = true
	course.elapsed_seconds = 0.0
	director._physics_process(0.0)


## Finishes a lap as CourseDirector does: it records the best, emits
## lap_completed while the lap is still active, then resets its clock.
func _finish_lap(course: FakeCourse, director: Node, seconds: float, best: float) -> void:
	var personal_best := PersonalRecordsScript.is_better(seconds, course.best_seconds)
	course.best_seconds = best
	course.elapsed_seconds = seconds
	root.get_node("GameEvents").lap_completed.emit(course.lap_number, seconds, best, personal_best)
	course.lap_active = false
	course.elapsed_seconds = 0.0
	course.lap_number += 1
	director._physics_process(0.0)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error("FAIL: %s" % message)
