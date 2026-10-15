extends "res://tests/test_case.gd"

const ProfileHUDScript := preload("res://ui/profile_hud.gd")

var _failures: Array[String] = []
var _closes := 0
var _resets := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	root.size = Vector2i(1280, 800)
	var hud := ProfileHUDScript.new()
	hud.close_requested.connect(func() -> void: _closes += 1)
	hud.reset_requested.connect(func() -> void: _resets += 1)
	root.add_child(hud)
	await process_frame
	_expect(not hud.visible, "overlay starts hidden")

	var snapshot := {
		"course_personal_bests": {"windward-circuit": 92.34},
		"highest_freestyle_score": 18450,
		"challenges": [
			{
				"id": "gate-runner",
				"name": "Gate Runner",
				"objective": "Clear 7 course gates.",
				"progress": 4,
				"target": 7,
				"completed": false,
				"reward_label": "Aqua Circuit board livery",
			},
			{
				"id": "storm-stylist",
				"title": "Storm Stylist",
				"objective": "Bank 10,000 freestyle points.",
				"progress": 10000,
				"target": 10000,
				"completed": true,
				"reward": {"name": "Storm Tech outfit"},
			},
		],
		"unlocked_cosmetics": ["Pearl Current", {"label": "Storm Tech outfit"}],
	}
	hud.show_progress(snapshot)
	await process_frame
	_expect(hud.visible, "show_progress opens the overlay")
	_expect((hud.find_child("CoursePersonalBest", true, false) as Label).text == "Windward Circuit · 01:32.34", "course personal best renders")
	_expect((hud.find_child("HighestFreestyleScore", true, false) as Label).text == "18450 points", "highest freestyle score renders")
	_expect((hud.find_child("Challenge_gate_runner_Name", true, false) as Label).text == "Gate Runner", "challenge name renders")
	_expect((hud.find_child("Challenge_gate_runner_Objective", true, false) as Label).text == "Clear 7 course gates.", "challenge objective renders")
	_expect((hud.find_child("Challenge_gate_runner_Progress", true, false) as Label).text == "4 / 7", "challenge progress renders")
	_expect((hud.find_child("Challenge_gate_runner_Status", true, false) as Label).text == "IN PROGRESS", "incomplete challenge state renders")
	_expect((hud.find_child("Challenge_gate_runner_Reward", true, false) as Label).text == "Reward: Aqua Circuit board livery", "challenge reward renders")
	_expect((hud.find_child("Challenge_storm_stylist_Status", true, false) as Label).text == "COMPLETE", "completed challenge state renders")
	_expect((hud.find_child("Challenge_storm_stylist_Reward", true, false) as Label).text == "Reward: Storm Tech outfit · UNLOCKED", "dictionary reward renders")
	_expect((hud.find_child("Cosmetic_pearl_current", true, false) as Label).text == "• Pearl Current", "string cosmetic renders")
	_expect((hud.find_child("Cosmetic_storm_tech_outfit", true, false) as Label).text == "• Storm Tech outfit", "dictionary cosmetic renders")
	var local_note := hud.find_child("LocalOnlyNote", true, false) as Label
	_expect(local_note.text.contains("LOCAL ONLY") and local_note.text.contains("No account"), "local-only no-account boundary is explicit")

	var close_button := hud.find_child("ProfileClose", true, false) as Button
	var scroll := hud.find_child("ProfileScroll", true, false) as ScrollContainer
	var reset_button := hud.find_child("ResetProgress", true, false) as Button
	_expect(close_button.focus_mode == Control.FOCUS_ALL, "close action is keyboard/controller focusable")
	_expect(scroll.focus_mode == Control.FOCUS_ALL, "progress body is keyboard/controller focusable for scrolling")
	_expect(reset_button.focus_mode == Control.FOCUS_ALL, "reset action is keyboard/controller focusable")
	var viewport_size := hud.get_viewport().get_visible_rect().size
	var panel_size := (hud.find_child("ProfilePanel", true, false) as Control).size
	_expect(panel_size.x <= viewport_size.x - 79.9 and panel_size.y <= viewport_size.y - 79.9, "panel respects safe margins under the configured 1280x800 stretch")

	reset_button.emit_signal("pressed")
	var confirmation := hud.find_child("ResetConfirmation", true, false) as VBoxContainer
	var confirm_button := hud.find_child("ConfirmReset", true, false) as Button
	var cancel_button := hud.find_child("CancelReset", true, false) as Button
	_expect(_resets == 0, "first reset action does not emit reset intent")
	_expect(confirmation.visible and not reset_button.visible, "first reset action reveals deliberate confirmation")
	_expect(confirm_button.focus_mode == Control.FOCUS_ALL and cancel_button.focus_mode == Control.FOCUS_ALL, "confirmation actions are keyboard/controller focusable")
	cancel_button.emit_signal("pressed")
	_expect(_resets == 0 and reset_button.visible and not confirmation.visible, "cancel keeps progress and disarms confirmation")
	reset_button.emit_signal("pressed")
	confirm_button.emit_signal("pressed")
	_expect(_resets == 1, "reset intent emits only after the separate confirmation action")
	confirm_button.emit_signal("pressed")
	_expect(_resets == 1, "hidden confirmation cannot accidentally emit a second reset")

	snapshot.course_personal_bests["windward-circuit"] = 1.0
	snapshot.challenges[0].name = "MUTATED"
	snapshot.unlocked_cosmetics[0] = "MUTATED"
	_expect((hud.find_child("CoursePersonalBest", true, false) as Label).text == "Windward Circuit · 01:32.34", "rendered best is detached from caller mutation")
	_expect((hud.find_child("Challenge_gate_runner_Name", true, false) as Label).text == "Gate Runner", "rendered challenge is detached from caller mutation")
	_expect((hud.find_child("Cosmetic_pearl_current", true, false) as Label).text == "• Pearl Current", "rendered cosmetic is detached from caller mutation")

	close_button.emit_signal("pressed")
	_expect(_closes == 1 and not hud.visible, "close action hides the overlay and emits intent")

	hud.show_progress({"course_personal_bests": {"windward-circuit": 59.999}})
	_expect((hud.find_child("CoursePersonalBest", true, false) as Label).text == "Windward Circuit · 01:00.00", "progress carries rounded hundredths into the next minute")
	hud.show_progress({"course_personal_bests": {}})
	_expect((hud.find_child("CoursePersonalBest", true, false) as Label).text == "No course time recorded yet.", "empty progress retains its existing text")

	if _failures.is_empty():
		print("PASS profile_hud_test: detached progress, focusable overlay, and confirmed reset intent")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL profile_hud_test: " + message)
