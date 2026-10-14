extends "res://tests/test_case.gd"

const Records := preload("res://core/personal_records.gd")
const Trials := preload("res://gameplay/skill_trial_director.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	for trial_id in ["trial-pump-to-plane", "trial-carve-gybe"]:
		var speed: bool = trial_id == "trial-carve-gybe"
		_expect(Trials.is_better(trial_id, 8.0, 0.0), "the first %s result establishes a record" % trial_id)
		_expect(Trials.is_better(trial_id, 9.0 if speed else 7.0, 8.0), "the metric's improvement wins")
		_expect(not Trials.is_better(trial_id, 8.0, 8.0), "an exact tie keeps the previous result")
		_expect(not Trials.is_better(trial_id, 7.0 if speed else 9.0, 8.0), "a worse result keeps the previous result")
		_expect(Trials.is_better(trial_id, 8.000001 if speed else 7.999999, 8.0), "comparison uses strict values without an approximate tie tolerance")

	for invalid in [0.0, -1.0, NAN, INF, -INF]:
		_expect(not Records.is_valid_result(invalid), "persistence rejects %s" % invalid)
		_expect(Trials.is_better("trial-pump-to-plane", invalid, 0.0), "unchecked live comparison preserves first-result behavior for %s" % invalid)
	_expect(not Records.is_better(NAN, 8.0), "NaN cannot beat an existing positive time")
	_expect(Records.is_better(-1.0, 8.0), "unchecked live time comparison preserves negative-result behavior")
	_expect(Records.is_better(INF, 8.0, true), "unchecked live speed comparison preserves infinity behavior")

	_expect(Records.format_seconds(64.25) == "64.25 s", "activity results retain seconds and two decimals")
	_expect(Trials.format_score("trial-pump-to-plane", 64.25) == "64.25 s", "time trials retain seconds and two decimals")
	_expect(Trials.format_score("trial-carve-gybe", 10.0) == "19.4 kn", "exit speed retains knots and one decimal")
	_expect(Records.format_lap_time(92.34) == "01:32.34", "lap clocks retain minutes and hundredths")
	_expect(Records.format_lap_time(59.999) == "00:60.00", "course clocks and Daily notes preserve remainder rounding")
	_expect(Records.format_lap_time(59.999, true) == "01:00.00", "profile progress preserves centisecond carry")
	_expect(Records.format_lap_time(-1.0) == "00:00.00" and Records.format_lap_time(0.0, true) == "00:00.00", "lap clocks preserve nonnegative display")

	if _failures.is_empty():
		print("PASS personal_records_test: metric comparisons, legacy invalid behavior and screen formatting policies")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL personal_records_test: " + message)
