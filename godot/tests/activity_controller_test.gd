extends "res://tests/test_case.gd"

const ActivityControllerScript := preload("res://ui/activity_controller.gd")

var _failures := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_catalog_and_selection_guards()
	_test_local_countdown_and_results()
	_test_authority_lifecycle_and_rematch()
	_test_detached_snapshots_and_changed_signal()
	if _failures == 0:
		print("PASS activity_controller_test: detached activity metadata and complete local/authority lifecycle")
	quit(_failures)


func _test_catalog_and_selection_guards() -> void:
	var controller := ActivityControllerScript.new()
	var catalog := controller.catalog()
	_check(catalog.size() == 11, "catalog exposes the six activities, the Daily Circuit and four Skill trials")
	var ids: Array[String] = []
	for entry: Dictionary in catalog:
		ids.append(str(entry.get("id", "")))
		_check(not str(entry.get("title", "")).is_empty() and not str(entry.get("short_objective", "")).is_empty(), "catalog entry has readable title and objective")
		_check(not str(entry.get("player_requirement_label", "")).is_empty(), "catalog entry has player requirement label")
		_check(entry.has("solo_supported") and entry.has("multiplayer_supported") and entry.has("authority_backed"), "catalog entry exposes support and authority facts")
	_check(ids == ["freeride", "windward-circuit", "downwind-slalom", "daily-circuit", "gale-run", "storm-crown", "warboard", "trial-carve-gybe", "trial-gust-gates", "trial-pump-to-plane", "trial-foil-flight"], "catalog activity IDs are stable")
	_check(not controller.select("not-an-activity"), "unknown activity is rejected")
	_check(controller.snapshot().selected_activity_id.is_empty(), "invalid selection does not mutate state")
	_check(controller.select("freeride"), "valid local activity can be selected")
	_check(not controller.start_selected("networked", 100), "unknown play mode is rejected")
	_check(controller.start_selected("multiplayer", 100), "Freeride preserves explicit multiplayer support")
	controller.observe_match({"mode": "open-world", "phase": "active"}, 101)
	_check(controller.snapshot().phase == "play", "multiplayer Freeride maps the open-world authority snapshot")


func _test_local_countdown_and_results() -> void:
	var controller := ActivityControllerScript.new()
	controller.select("windward-circuit")
	_check(controller.start_selected("solo", 1000), "local time trial starts solo")
	var initial := controller.snapshot()
	_check(initial.phase == "countdown" and initial.countdown_remaining_ms == 3000 and is_equal_approx(float(initial.countdown_ratio), 1.0), "local start begins a 3000 ms countdown")
	controller.tick(3999)
	_check(controller.snapshot().phase == "countdown" and controller.snapshot().countdown_remaining_ms == 1, "local countdown remains active just before threshold")
	controller.tick(4000)
	_check(controller.snapshot().phase == "play" and controller.snapshot().countdown_remaining_ms == 0, "local countdown enters play at threshold")
	controller.observe_local_lap(64.25, 64.25, true)
	var result := controller.snapshot()
	_check(result.phase == "results" and result.can_rematch and result.can_exit, "windward lap creates a rematchable result")
	_check(result.result.personal_best and String(result.result.summary).contains("64.25 s") and String(result.result.summary).contains("personal best"), "windward result includes readable time and best data")
	_check(controller.rematch(8000), "local results restart through rematch")
	_check(controller.snapshot().phase == "countdown" and controller.snapshot().result.is_empty(), "local rematch resets result into countdown")

	var freeride := ActivityControllerScript.new()
	freeride.select("freeride")
	freeride.start_selected("solo", 0)
	freeride.tick(3000)
	freeride.finish_local("Sunset session complete.")
	_check(freeride.snapshot().phase == "results" and freeride.snapshot().result.summary == "Sunset session complete.", "Freeride finishes with supplied readable summary")


func _test_authority_lifecycle_and_rematch() -> void:
	var controller := ActivityControllerScript.new()
	controller.select("gale-run")
	_check(controller.start_selected("solo", 500), "authority-backed Gale Run accepts a bot-supported solo start")
	_check(controller.snapshot().phase == "countdown" and controller.snapshot().authority_pending, "authority start stays pending until a matching match snapshot arrives")
	var before_mismatch := controller.snapshot()
	controller.observe_match({"mode": "storm-crown", "phase": "active", "started_at_ms": 1000}, 1000)
	_check(controller.snapshot() == before_mismatch, "mismatched authority snapshot is ignored")
	controller.observe_match({"mode": "gale-run", "phase": "countdown", "started_at_ms": 3500, "scores": {}}, 1500)
	_check(controller.snapshot().phase == "countdown" and not controller.snapshot().authority_pending and controller.snapshot().countdown_remaining_ms == 2000, "matching countdown snapshot maps and supplies server-time remaining")
	controller.observe_match({"mode": "gale-run", "phase": "active", "started_at_ms": 3500, "scores": {"rider": 3}}, 3600)
	_check(controller.snapshot().phase == "play", "authority active phase maps to play")
	controller.observe_match({"mode": "gale-run", "phase": "results", "winner_id": "rider", "scores": {"rider": 9}}, 5000)
	_check(controller.snapshot().phase == "results" and controller.snapshot().result.summary == "Winner: rider", "authority results map into a readable result")
	_check(controller.rematch(6000), "authority results create a rematch request for the runtime")
	_check(controller.snapshot().phase == "results" and controller.snapshot().rematch_requested and controller.snapshot().authority_pending and not controller.snapshot().can_rematch, "authority rematch remains pending without locally changing match phase")
	_check(not controller.rematch(6001), "duplicate authority rematch requests are rejected")
	controller.exit_to_selection()
	var exited := controller.snapshot()
	_check(exited.phase == "selection" and exited.selected_activity_id.is_empty() and exited.play_mode.is_empty() and exited.result.is_empty() and not exited.can_exit, "exit clears activity, mode, results, and lifecycle facts")


func _test_detached_snapshots_and_changed_signal() -> void:
	var controller := ActivityControllerScript.new()
	var emissions: Array[Dictionary] = []
	controller.changed.connect(func(snapshot: Dictionary) -> void: emissions.append(snapshot))
	var catalog := controller.catalog()
	catalog[0].title = "mutated"
	_check(controller.catalog()[0].title == "Freeride", "catalog copies are detached")
	var first := controller.snapshot()
	first.catalog[0].title = "mutated"
	_check(controller.snapshot().catalog[0].title == "Freeride", "snapshot catalog is detached")
	controller.select("storm-crown")
	_check(emissions.size() == 1, "observable selection emits changed once")
	emissions[0].selected_activity.title = "mutated"
	_check(controller.snapshot().selected_activity.title == "Storm Crown", "changed signal snapshots are detached")
	controller.select("storm-crown")
	_check(emissions.size() == 1, "same selection does not emit a duplicate change")
	controller.start_selected("multiplayer", 0)
	_check(emissions.size() == 2, "supported multiplayer selection emits start change")
	controller.observe_match({"mode": "storm-crown", "phase": "idle"}, 1)
	_check(emissions.size() == 2, "unmapped authority phase emits no observable change")


func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures += 1
		push_error("FAIL activity_controller_test: " + message)
