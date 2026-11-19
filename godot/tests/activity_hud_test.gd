extends "res://tests/test_case.gd"

const ActivityHUDScript := preload("res://ui/activity_hud.gd")

var _failures: Array[String] = []
var _solo: Array[String] = []
var _multiplayer: Array[String] = []
var _tutorials := 0
var _finishes := 0
var _rematches := 0
var _exits := 0
var _profiles := 0
var _playtests := 0
var _playtest_finishes := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	root.size = Vector2i(1280, 800)
	var hud := ActivityHUDScript.new()
	hud.solo_requested.connect(func(activity_id: String) -> void: _solo.append(activity_id))
	hud.multiplayer_requested.connect(func(activity_id: String) -> void: _multiplayer.append(activity_id))
	hud.tutorial_requested.connect(func() -> void: _tutorials += 1)
	hud.finish_requested.connect(func() -> void: _finishes += 1)
	hud.rematch_requested.connect(func() -> void: _rematches += 1)
	hud.exit_requested.connect(func() -> void: _exits += 1)
	hud.profile_requested.connect(func() -> void: _profiles += 1)
	hud.playtest_requested.connect(func() -> void: _playtests += 1)
	hud.playtest_finish_requested.connect(func() -> void: _playtest_finishes += 1)
	root.add_child(hud)
	await process_frame

	var catalog := _catalog()
	hud.apply_snapshot({"phase": "selection", "catalog": catalog})
	_expect((hud.find_child("ActivitySelection", true, false) as Control).visible, "selection phase is visible")
	_expect(not (hud.find_child("ActivityCountdown", true, false) as Control).visible, "selection hides countdown")
	_expect(not (hud.find_child("ActivityInPlay", true, false) as Control).visible, "selection hides play strip")
	_expect(not (hud.find_child("ActivityResults", true, false) as Control).visible, "selection hides results")
	for activity in catalog:
		var data := activity as Dictionary
		var key := str(data.id).replace("-", "_")
		_expect(hud.find_child("Activity_%s_Row" % key, true, false) is PanelContainer, "%s has a card" % data.id)
		_expect((hud.find_child("Activity_%s_Title" % key, true, false) as Label).text == data.title, "%s title renders" % data.id)
		_expect((hud.find_child("Activity_%s_Objective" % key, true, false) as Label).text == data.objective, "%s objective renders" % data.id)
		_expect((hud.find_child("Activity_%s_Players" % key, true, false) as Label).text == data.players, "%s player requirement renders" % data.id)
		_expect((hud.find_child("Activity_%s_Solo" % key, true, false) != null) == bool(data.solo_supported), "%s solo support is respected" % data.id)
		_expect((hud.find_child("Activity_%s_Multiplayer" % key, true, false) != null) == bool(data.multiplayer_supported), "%s multiplayer support is respected" % data.id)
	(hud.find_child("Activity_freeride_Solo", true, false) as Button).emit_signal("pressed")
	(hud.find_child("Activity_warboard_Multiplayer", true, false) as Button).emit_signal("pressed")
	(hud.find_child("ReplayTutorial", true, false) as Button).emit_signal("pressed")
	(hud.find_child("OpenProgress", true, false) as Button).emit_signal("pressed")
	(hud.find_child("StartPlaytest", true, false) as Button).emit_signal("pressed")
	_expect(_solo == ["freeride"], "solo card emits detached activity intent")
	_expect(_multiplayer == ["warboard"], "multiplayer card emits detached activity intent")
	_expect(_tutorials == 1, "tutorial action emits intent")
	_expect(_profiles == 1, "progress action emits intent")
	_expect(_playtests == 1, "local playtest recording action emits intent")
	var result_label := hud.find_child("PlaytestResult", true, false) as Label
	var start_playtest := hud.find_child("StartPlaytest", true, false) as Button
	var selection_scroll := hud.find_child("ActivitySelectionScroll", true, false) as ScrollContainer
	_expect(result_label != null, "selection includes a compact playtest result receipt")
	_expect(selection_scroll != null and selection_scroll.follow_focus, "activity selector scrolls and follows controller focus")
	_expect(result_label.focus_mode == Control.FOCUS_NONE and result_label.mouse_filter == Control.MOUSE_FILTER_IGNORE, "playtest receipt is detached from input")
	_expect(result_label.autowrap_mode == TextServer.AUTOWRAP_WORD_SMART, "playtest receipt wraps within the selector")
	var complete_report := _playtest_report("")
	start_playtest.grab_focus()
	hud.show_playtest_result(complete_report, true)
	await process_frame
	await process_frame
	await process_frame
	var complete_text := result_label.text
	_expect(result_label.visible and complete_text.contains("complete") and complete_text.contains("Saved locally"), "complete playtest receipt confirms completion and local persistence")
	_expect(root.gui_get_focus_owner() == start_playtest, "showing a playtest receipt preserves controller focus")
	var start_rect := start_playtest.get_global_rect()
	var receipt_rect := result_label.get_global_rect()
	_expect(receipt_rect.position.y >= start_rect.end.y - 1.0 and receipt_rect.position.y - start_rect.end.y < 32.0, "playtest receipt appears directly under the start action")
	var selection_panel := hud.find_child("ActivitySelection", true, false) as PanelContainer
	_expect(result_label.size.x <= selection_panel.size.x, "playtest receipt stays within the 1280x800 selector width")
	_expect(selection_panel.size.y <= hud.get_viewport().get_visible_rect().size.y - 64.0, "activity selector leaves safe vertical margins in the logical viewport")
	_expect(result_label.get_global_rect().end.y <= selection_scroll.get_global_rect().end.y + 1.0, "playtest receipt is automatically revealed at 1280x800")
	root.size = Vector2i(1440, 900)
	await process_frame
	await process_frame
	_expect(result_label.size.x <= selection_panel.size.x, "playtest receipt stays within the 1440x900 selector width")
	_expect(selection_panel.size.y <= hud.get_viewport().get_visible_rect().size.y - 64.0, "activity selector keeps safe margins after a host-window resize")
	complete_report.complete = false
	complete_report.milestones.accelerate.succeeded = false
	_expect(result_label.text == complete_text, "playtest receipt does not retain mutable report input")
	hud.clear_playtest_result()
	_expect(not result_label.visible and result_label.text.is_empty(), "playtest receipt can be cleared explicitly")
	var partial_report := _playtest_report("tack")
	hud.show_playtest_result(partial_report, true)
	_expect(result_label.visible and result_label.text.contains("complete a tack") and result_label.text.contains("Saved locally"), "partial receipt names the first incomplete milestone in readable words")
	(hud.find_child("StartPlaytest", true, false) as Button).emit_signal("pressed")
	_expect(not result_label.visible and _playtests == 2, "starting a new playtest clears the prior receipt before emitting intent")
	hud.show_playtest_result(partial_report, false)
	_expect(result_label.visible and result_label.text.contains("Persistence unavailable") and result_label.text.contains("not saved"), "unsaved receipt reports unavailable persistence without claiming a save")
	hud.set_playtest_status(true, {"milestones": {"accelerate": {"succeeded": true}, "tack": {"succeeded": false}}})
	_expect((hud.find_child("PlaytestRecording", true, false) as Control).visible, "active playtest exposes a compact local-recording strip")
	_expect((hud.find_child("PlaytestRecordingStatus", true, false) as Label).text.contains("1 / 6"), "playtest strip shows bounded milestone progress")
	_expect(not result_label.visible, "an active recording clears any prior playtest receipt")
	(hud.find_child("FinishPlaytest", true, false) as Button).emit_signal("pressed")
	_expect(_playtest_finishes == 1, "playtest finish emits intent")
	hud.set_playtest_status(false)

	hud.set_connection_message("warboard", "Waiting for riders")
	var connection := hud.find_child("Activity_warboard_Connection", true, false) as Label
	_expect(connection.visible and connection.text == "Waiting for riders", "connection context appears on selected activity card")
	catalog[4].title = "MUTATED"
	_expect((hud.find_child("Activity_warboard_Title", true, false) as Label).text == "Warboard", "HUD does not retain mutable catalog input")

	var selected := {"id": "gale-run", "title": "Gale Run"}
	hud.apply_snapshot({"phase": "countdown", "catalog": catalog, "selected": selected, "countdown_remaining_ms": 2400, "countdown_ratio": 0.8})
	_expect((hud.find_child("ActivityCountdown", true, false) as Control).visible, "countdown phase is visible")
	_expect((hud.find_child("ActivityCountdownText", true, false) as Label).text == "STARTING IN 3", "countdown text is readable and rounded up")
	_expect(not (hud.find_child("ActivitySelection", true, false) as Control).visible, "countdown hides selection")

	hud.apply_snapshot({"phase": "play", "catalog": catalog, "selected": {"id": "freeride", "title": "Freeride", "freestyle": true}, "play_mode": "solo"})
	_expect((hud.find_child("ActivityInPlay", true, false) as Control).visible, "play phase exposes compact strip")
	_expect((hud.find_child("ActivityPlayFinish", true, false) as Button).text == "End session", "local Freeride offers End session")
	(hud.find_child("ActivityPlayFinish", true, false) as Button).emit_signal("pressed")
	_expect(_finishes == 1, "End session emits finish intent")
	hud.apply_snapshot({"phase": "play", "catalog": catalog, "selected": {"id": "storm-crown", "title": "Storm Crown"}, "play_mode": "multiplayer"})
	_expect((hud.find_child("ActivityPlayExit", true, false) as Button).text == "Activities", "non-local play exposes Activities exit")
	(hud.find_child("ActivityPlayExit", true, false) as Button).emit_signal("pressed")
	_expect(_exits == 1, "play Activities emits exit intent")

	hud.apply_snapshot({"phase": "results", "catalog": catalog, "result": {"title": "Gale Run complete", "summary": "1st place · 02:14"}, "can_rematch": true, "can_exit": true})
	_expect((hud.find_child("ActivityResults", true, false) as Control).visible, "results phase is visible")
	_expect((hud.find_child("ActivityResultsTitle", true, false) as Label).text == "Gale Run complete", "results title renders")
	_expect((hud.find_child("ActivityResultsSummary", true, false) as Label).text == "1st place · 02:14", "results summary renders")
	(hud.find_child("ActivityRematch", true, false) as Button).emit_signal("pressed")
	(hud.find_child("ActivityResultsExit", true, false) as Button).emit_signal("pressed")
	_expect(_rematches == 1, "rematch emits intent")
	_expect(_exits == 2, "results Activities emits exit intent")

	if _failures.is_empty():
		print("PASS activity_hud_test: detached activity presentation, phases, and emitted intents")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _catalog() -> Array:
	return [
		{"id": "freeride", "title": "Freeride", "objective": "Ride and explore at your pace.", "players": "1 rider", "solo_supported": true, "multiplayer_supported": true},
		{"id": "windward-circuit", "title": "Windward Circuit", "objective": "Clear gates and finish the course.", "players": "1–4 riders", "solo_supported": true, "multiplayer_supported": true},
		{"id": "gale-run", "title": "Gale Run", "objective": "Race through the storm front.", "players": "1–4 riders", "solo_supported": true, "multiplayer_supported": true},
		{"id": "storm-crown", "title": "Storm Crown", "objective": "Claim the crown in a live contest.", "players": "2–4 riders", "solo_supported": false, "multiplayer_supported": true},
		{"id": "warboard", "title": "Warboard", "objective": "Win the tactical duel.", "players": "2 riders", "solo_supported": false, "multiplayer_supported": true},
	]


func _playtest_report(first_incomplete: String) -> Dictionary:
	var order := ["accelerate", "tack", "recover", "gate", "event_finish", "trick"]
	var milestones := {}
	var incomplete_found := false
	for milestone in order:
		if milestone == first_incomplete:
			incomplete_found = true
		milestones[milestone] = {"succeeded": not incomplete_found}
	return {
		"complete": first_incomplete.is_empty(),
		"failure_point": first_incomplete,
		"milestone_order": order,
		"milestones": milestones,
	}


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL activity_hud_test: " + message)
