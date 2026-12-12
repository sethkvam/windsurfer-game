extends "res://tests/test_case.gd"

## Stands in for the network bridge when a local activity cannot start.
class FailingBridge extends Node:
	signal match_updated(match: Dictionary, snapshot: Dictionary)
	signal activity_status_changed(status: String, detail: String)

	func start_solo_activity(_activity_id: String, _options: Dictionary = {}) -> bool:
		return false

	func go_offline() -> void:
		activity_status_changed.emit("offline", "Offline")


var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var scene := load("res://main.tscn") as PackedScene
	var game := scene.instantiate()
	root.add_child(game)
	await process_frame
	var director := game.get_node("ActivityDirector")
	var activity_hud := game.get_node("ActivityHUD")
	var multiplayer_hud := game.get_node("MultiplayerHUD")
	var bridge := game.get_node("NetworkGameplayBridge")
	var player := game.get_node("WindSurfer")
	var course := game.get_node("CourseDirector")

	_expect(paused and director.snapshot().phase == "selection", "runtime opens in paused activity selection")

	var now_ms := Time.get_ticks_msec()
	director.call("_on_solo_requested", "windward-circuit")
	_expect(director.snapshot().phase == "countdown" and paused, "Windward Circuit starts with a paused countdown")
	director.controller.tick(now_ms + 4000)
	await process_frame
	_expect(director.snapshot().phase == "play" and not paused, "local countdown enters play")
	_expect(bool(course.activity_enabled) and not bool(player.freestyle_enabled), "Windward activates only course rules")
	var events := root.get_node("GameEvents")
	events.lap_completed.emit(1, 62.5, 62.5, true)
	_expect(director.snapshot().phase == "results" and paused, "local lap enters results and pauses gameplay")
	director.call("_on_rematch_requested")
	_expect(director.snapshot().phase == "countdown", "local result rematches through countdown")
	director.call("_on_exit_requested")
	_expect(director.snapshot().phase == "selection" and (activity_hud.find_child("ActivitySelection", true, false) as Control).visible, "exit returns to the selector")
	_expect(_connection_label(activity_hud, "windward-circuit").is_empty(), "after Exit the course card shows no connection label")

	var slalom: CourseDefinition = preload("res://gameplay/courses/downwind_slalom.tres")
	var home_spawn: Transform3D = player.sim.spawn_transform
	director.call("_on_solo_requested", "downwind-slalom")
	_expect(course.course == slalom and game.get_node("World").course == slalom, "the Downwind Slalom times and shows its own gates")
	_expect(course.course_id == "downwind-slalom" and is_zero_approx(course.best_seconds), "the slalom keeps its own record")
	_expect(player.global_position.distance_to(slalom.spawn_transform(home_spawn).origin) < 1.0, "the countdown holds the rider at the slalom start")
	director.controller.tick(Time.get_ticks_msec() + 4000)
	await process_frame
	_expect(bool(course.activity_enabled) and (game.hud.find_child("CourseTitle", true, false) as Label).text.begins_with("DOWNWIND SLALOM"), "the slalom runs under its own title")
	director.call("_on_exit_requested")
	_expect(course.course_id == "windward-circuit" and player.sim.spawn_transform.is_equal_approx(home_spawn), "leaving returns the Windward Circuit and the home spawn")

	var keyboard_jump := InputEventKey.new()
	keyboard_jump.keycode = KEY_SPACE
	keyboard_jump.physical_keycode = KEY_SPACE
	var gamepad_jump := InputEventJoypadButton.new()
	gamepad_jump.button_index = JOY_BUTTON_A
	for jump_event in [keyboard_jump, gamepad_jump]:
		var freeride_now := Time.get_ticks_msec()
		director.call("_on_solo_requested", "freeride")
		director.controller.tick(freeride_now + 4000)
		await process_frame
		await process_frame
		director.controller.tick(freeride_now + 24 * 60 * 60 * 1000)
		_expect(director.snapshot().phase == "play" and not paused, "Freeride has no time limit after 24 hours of activity time")
		jump_event.pressed = true
		Input.parse_input_event(jump_event)
		await process_frame
		jump_event.pressed = false
		Input.parse_input_event(jump_event)
		await process_frame
		_expect(director.snapshot().phase == "play" and not paused, "%s jump keeps Freeride active instead of showing results" % jump_event.get_class())
		var finish := activity_hud.find_child("ActivityPlayFinish", true, false) as Button
		finish.grab_focus()
		jump_event.pressed = true
		Input.parse_input_event(jump_event)
		await process_frame
		jump_event.pressed = false
		Input.parse_input_event(jump_event)
		await process_frame
		_expect(director.snapshot().phase == "results" and paused, "deliberately focusing and activating End session still finishes Freeride")
		director.call("_on_exit_requested")

	var tutorial_now := Time.get_ticks_msec()
	director.start_first_ride()
	director.controller.tick(tutorial_now + 4000)
	await process_frame
	_expect(bool(course.activity_enabled) and bool(player.freestyle_enabled), "first ride enables both the contextual gate and Freeride trick rules")
	_expect((game.get_node("GameHUD").find_child("CoursePanel", true, false) as Control).visible, "first ride shows the active gate objective in Freeride")
	_expect((game.get_node("GameHUD").find_child("CourseTitle", true, false) as Label).text == "FIRST RIDE  /  GATE PRACTICE", "tutorial gate practice is not mislabeled as another activity")
	director.call("_on_exit_requested")

	var published := {}
	bridge.match_updated.connect(func(match_state: Dictionary, _snapshot: Dictionary) -> void: published.match = match_state)
	for activity_id in ["gale-run", "storm-crown", "warboard"]:
		published.clear()
		director.call("_on_solo_requested", activity_id)
		var match_state: Dictionary = published.get("match", {})
		_expect(bridge.call("is_solo_activity") and str(match_state.mode) == activity_id and str(match_state.phase) == "countdown", "%s starts locally with bot authority and countdown" % activity_id)
		_expect(not bool(course.activity_enabled) and not bool(player.freestyle_enabled), "%s leaves unrelated local rules inactive" % activity_id)
		director.call("_on_exit_requested")
		_expect(_connection_label(activity_hud, activity_id).is_empty(), "after Exit the %s card shows no connection label (%s)" % [activity_id, _connection_label(activity_hud, activity_id)])

	director.call("_on_multiplayer_requested", "freeride")
	_expect(not activity_hud.visible and (multiplayer_hud.find_child("MultiplayerLobby", true, false) as Control).visible, "multiplayer choice opens connection setup only after activity selection")
	bridge.call("go_offline")
	_expect(activity_hud.visible and director.snapshot().phase == "selection" and _connection_label(activity_hud, "freeride").is_empty(), "canceling connection setup returns to activities with no connection label")
	director.call("_on_multiplayer_requested", "freeride")
	bridge.activity_status_changed.emit("offline", "Connection refused")
	_expect(director.snapshot().phase == "selection" and _connection_label(activity_hud, "freeride") == "Connection refused", "a refused connection returns to activities with its reason on the card")

	# A local activity that cannot start says so on its card until the next
	# activity starts.
	var failing := FailingBridge.new()
	game.add_child(failing)
	director.configure(player, course, game.hud, activity_hud, failing)
	director.call("_on_solo_requested", "gale-run")
	_expect(_connection_label(activity_hud, "gale-run") == "Could not start the local activity.", "a failed local start says so on its card")
	director.call("_on_solo_requested", "windward-circuit")
	_expect(_connection_label(activity_hud, "gale-run").is_empty(), "the failed start's message clears when the next activity starts")
	director.call("_on_exit_requested")

	paused = false
	game.queue_free()
	await process_frame
	if _failures.is_empty():
		print("PASS activity_director_test: selector, countdown, exclusive rules, results, rematch, bots, connection setup, and exit")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


# The connection message an activity's selector card shows, or empty when none.
func _connection_label(activity_hud: Node, activity_id: String) -> String:
	var label := activity_hud.find_child("Activity_%s_Connection" % activity_id.replace("-", "_"), true, false) as Label
	return label.text if label != null and label.visible else ""


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL activity_director_test: " + message)
