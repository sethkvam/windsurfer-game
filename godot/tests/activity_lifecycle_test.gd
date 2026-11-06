extends "res://tests/test_case.gd"

## The activity lifecycle's declared owners: the first ride (its card and its
## gate practice) belongs to the director, and R restarts a local attempt from
## the same pinned conditions as a rematch.

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var game: Node = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	await process_frame
	var director := game.get_node("ActivityDirector")
	var hud := game.get_node("GameHUD")
	var course := game.get_node("CourseDirector")
	var player: WindSurfer = game.get_node("WindSurfer")
	var card := hud.find_child("TutorialPanel", true, false) as Control

	# Plain Freeride shows no lesson it cannot finish.
	_play(director, "freeride")
	await process_frame
	_expect(not card.is_visible_in_tree(), "plain Freeride shows no first-ride card")
	_expect(not bool(course.activity_enabled), "plain Freeride runs no gate practice")
	director.call("_on_exit_requested")

	# A first ride shows the card with its gate practice, and dismissing the
	# card ends both.
	director.start_first_ride()
	director.controller.tick(Time.get_ticks_msec() + 4000)
	await process_frame
	_expect(card.is_visible_in_tree() and bool(course.activity_enabled), "a first ride shows the card and its gate practice")
	hud.skip_tutorial()
	await process_frame
	_expect(not card.is_visible_in_tree() and not bool(course.activity_enabled), "skipping the tutorial ends its gate practice too")
	_expect(director.snapshot().phase == "play", "the rider keeps sailing Freeride")

	# Restarting the tutorial from Settings, mid-activity, starts a first ride.
	director.call("_on_exit_requested")
	_play(director, "windward-circuit")
	hud.emit_signal("first_ride_requested")
	director.controller.tick(Time.get_ticks_msec() + 4000)
	await process_frame
	_expect(str(director.snapshot().selected_activity_id) == "freeride" and card.is_visible_in_tree() and bool(course.activity_enabled), "Settings' tutorial restart starts a first ride with gate practice")
	director.call("_on_exit_requested")

	# R in the Daily Circuit restarts the attempt from the pinned conditions, as
	# a rematch does: the wind clock and the shift pattern start again.
	_play(director, "daily-circuit")
	var field: WindField = player.wind_field
	# Today's Daily may sail flat water; pin a rough sea so placing the rider
	# on the old clock's wave would show.
	(director.get("_session").conditions as Dictionary).sea_condition = 2
	field.simulation_time_seconds = 75.0
	player.reset_to_spawn()
	_expect(field.simulation_time_seconds < 1.0, "R restarts the Daily's pinned wind and sea (clock %.1f s)" % field.simulation_time_seconds)
	_expect(is_equal_approx(field.shift_start_time, field.simulation_time_seconds), "R restarts the Daily's shift pattern from its start")
	var water: float = field.waves.sample_at(player.global_position, field.simulation_time_seconds).height
	_expect(absf(player.global_position.y - (water + WindSurfer.WATER_RIDE_HEIGHT)) < 0.01, "R places the rider on the restarted sea, not the old one (%.2f m off)" % (player.global_position.y - water - WindSurfer.WATER_RIDE_HEIGHT))
	director.call("_on_exit_requested")

	# A course without fixed conditions restarts only its shift pattern.
	_play(director, "windward-circuit")
	field.simulation_time_seconds += 40.0
	var clock := field.simulation_time_seconds
	player.reset_to_spawn()
	_expect(is_equal_approx(field.shift_start_time, clock), "R restarts the course's shift pattern")
	director.call("_on_exit_requested")

	game.queue_free()
	await process_frame
	if _failures.is_empty():
		print("PASS activity_lifecycle_test: first ride owned by the director, R restarts attempts like a rematch")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _play(director: Node, activity_id: String) -> void:
	director.call("_on_solo_requested", activity_id)
	director.controller.tick(Time.get_ticks_msec() + 4000)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL activity_lifecycle_test: " + message)
