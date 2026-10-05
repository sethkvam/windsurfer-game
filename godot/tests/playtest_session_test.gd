extends "res://tests/test_case.gd"

const TestTemp := preload("res://tests/test_temp.gd")

const PlaytestSessionScript := preload("res://core/playtest_session.gd")

var _failures: Array[String] = []
var _save_path := TestTemp.path("windfall-playtest-session-%d/nested/evidence.json") % OS.get_process_id()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_cleanup()
	_test_milestone_evidence()
	_test_report_detachment_and_save()
	_cleanup()
	if _failures.is_empty():
		print("PASS playtest_session_test: first-success milestones, failure point, detachment and local save")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_milestone_evidence() -> void:
	var session = PlaytestSessionScript.new(_save_path)
	_expect(session.failure_point() == "accelerate", "the first incomplete milestone is the initial failure point")
	_expect(not session.is_complete(), "a new playtest is incomplete")
	_expect(not session.observe("unknown", 10), "unknown milestones are rejected safely")
	_expect(not session.observe("accelerate", -1), "negative elapsed time is rejected safely")

	# Out-of-order evidence is valid, but does not move the first missing point.
	_expect(session.observe("tack", 1800), "a valid milestone records its first success")
	_expect(session.failure_point() == "accelerate", "out-of-order success does not hide an earlier failure point")
	_expect(not session.observe("tack", 900), "repeat success cannot overwrite the first observation")
	_expect(int(session.first_success_ms("tack")) == 1800, "first-success milliseconds are immutable")

	var observations := {
		"accelerate": 700,
		"recover": 3200,
		"gate": 4800,
		"event_finish": 12000,
		"trick": 14200,
	}
	for milestone in observations:
		_expect(session.observe(milestone, observations[milestone]), "%s success records" % milestone)
	_expect(session.is_complete(), "all six first successes complete the session")
	_expect(session.failure_point().is_empty(), "a complete session has no failure point")

	session.reset()
	_expect(session.failure_point() == "accelerate" and session.first_success_ms("tack") == null, "reset clears all evidence")


func _test_report_detachment_and_save() -> void:
	var session = PlaytestSessionScript.new(_save_path)
	session.observe("accelerate", 650)
	session.observe("tack", 1750)
	session.observe_wipeout("Rig contact")
	session.observe_wipeout("Rig contact")
	session.observe_wipeout("Overpowered")
	var detached := session.report()
	detached.wipeouts["Rig contact"] = 0
	detached.milestones.accelerate.first_success_ms = 1
	detached.milestone_order.clear()
	var fresh := session.report()
	_expect(int(fresh.schema_version) == PlaytestSessionScript.SCHEMA_VERSION, "report declares its schema version")
	_expect(int(fresh.milestones.accelerate.first_success_ms) == 650, "nested report evidence is detached")
	_expect(fresh.milestone_order == PlaytestSessionScript.MILESTONES, "report milestone order is detached")
	_expect(fresh.failure_point == "recover", "report includes the first incomplete milestone")
	_expect(not bool(fresh.complete), "partial report is explicitly incomplete")
	_expect(fresh.wipeouts == {"Rig contact": 2, "Overpowered": 1}, "report counts wipeouts by reason, detached")

	_expect(session.save(), "report saves through an injectable nested local path")
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(_save_path))
	_expect(parsed is Dictionary, "saved report is valid JSON")
	if parsed is Dictionary:
		_expect(int(parsed.schema_version) == PlaytestSessionScript.SCHEMA_VERSION, "saved JSON preserves the schema")
		_expect(int(parsed.milestones.tack.first_success_ms) == 1750, "saved JSON preserves supplied elapsed time")
		_expect(int(parsed.wipeouts["Rig contact"]) == 2, "saved JSON preserves wipeout reasons")
	var serialized := FileAccess.get_file_as_string(_save_path).to_lower()
	for forbidden in ["account", "network", "email", "user_id", "provider", "participant_name"]:
		_expect(forbidden not in serialized, "playtest evidence stores no %s facts" % forbidden)
	_expect(not PlaytestSessionScript.new("").save(), "an empty save path fails safely")


func _cleanup() -> void:
	if FileAccess.file_exists(_save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_save_path))
	var nested_dir := ProjectSettings.globalize_path(_save_path).get_base_dir()
	var session_dir := nested_dir.get_base_dir()
	if DirAccess.dir_exists_absolute(nested_dir):
		DirAccess.remove_absolute(nested_dir)
	if DirAccess.dir_exists_absolute(session_dir):
		DirAccess.remove_absolute(session_dir)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures.append("FAIL playtest_session_test: " + message)
