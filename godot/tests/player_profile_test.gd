extends "res://tests/test_case.gd"

const TestTemp := preload("res://tests/test_temp.gd")

const GameSettingsScript := preload("res://core/game_settings.gd")
const PlayerProfileScript := preload("res://core/player_profile.gd")

var _failures: Array[String] = []
var _changed_snapshots: Array[Dictionary] = []
var _save_path := TestTemp.path("windfall-player-profile-%d.json") % OS.get_process_id()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_cleanup()
	_test_round_trip_and_detachment()
	_test_monotonic_records_and_challenges()
	_test_recovery_defaults()
	_test_saved_kit()
	_test_saved_choices()
	_cleanup()
	if _failures.is_empty():
		print("PASS player_profile_test: local roundtrip, records, challenges, detachment and recovery")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_round_trip_and_detachment() -> void:
	var store = PlayerProfileScript.new(_save_path, false)
	store.changed.connect(_on_changed)
	var source_settings := {
		"art_style": 2,
		"graphics_quality": 2,
		"sailing_realism": 0,
		"sail_size": 2,
		"board_type": 2,
		"reduced_motion": true,
		"camera_shake": false,
		"high_readability": false,
		"instrumented_hud": true,
		"master_volume": 0.35,
		"outfit_style": 1,
		"helmet_style": 2,
		"skin_tone": 3,
		"board_livery": 1,
		"sail_livery": 2,
	}
	_expect(store.update_settings(source_settings), "all GameSettings and Rider Lab scalar selections update")
	source_settings.art_style = 0
	var first := store.snapshot()
	first.settings.graphics_quality = 0
	first.cosmetic_unlock_ids.append("board:aqua-circuit")
	_expect(int(store.snapshot().settings.art_style) == 2, "settings input is detached from profile state")
	_expect(int(store.snapshot().settings.graphics_quality) == 2, "snapshot returns a deep detached copy")
	_expect(bool(store.snapshot().settings.instrumented_hud), "instrumented HUD preference is retained locally")
	_expect("board:aqua-circuit" not in store.snapshot().cosmetic_unlock_ids, "nested snapshot arrays are detached")
	_expect(not _changed_snapshots.is_empty(), "mutations publish changed snapshots")
	_changed_snapshots[0].settings.art_style = 0
	_expect(int(store.snapshot().settings.art_style) == 2, "changed signal snapshots are detached")
	_expect(store.save(), "profile saves through the injectable path")

	var loaded = PlayerProfileScript.new(_save_path, false)
	_expect(loaded.load(), "schema-versioned profile loads")
	_expect(loaded.snapshot() == store.snapshot(), "profile round-trips without loss")
	_expect(int(loaded.snapshot().settings.sail_size) == 2, "the chosen sail size persists")
	_expect(int(loaded.snapshot().settings.board_type) == 2, "the chosen board persists")
	var serialized := FileAccess.get_file_as_string(_save_path).to_lower()
	for forbidden in ["account", "network", "email", "user_id", "provider"]:
		_expect(forbidden not in serialized, "profile stores no %s facts" % forbidden)


func _test_monotonic_records_and_challenges() -> void:
	var store = PlayerProfileScript.new(_save_path, false)
	store.reset()
	_expect(not store.observe_lap("", 20.0) and not store.observe_lap("windward", -1.0), "invalid laps are ignored")
	store.observe_lap("windward", 62.5)
	store.observe_lap("windward", 70.0)
	store.observe_lap("windward", 58.25)
	var after_laps := store.snapshot()
	_expect(is_equal_approx(float(after_laps.records.course_best_seconds.windward), 58.25), "lower positive course time wins")
	_expect(bool(after_laps.challenges["first-three-laps"].completed), "three completed laps finish the lap challenge")
	_expect("outfit:retro-wave" in after_laps.cosmetic_unlock_ids, "lap challenge unlocks existing Retro Wave outfit")

	store.observe_trick_score(900)
	store.observe_trick_score(400)
	store.observe_trick_score(1500)
	store.observe_trick_score(1200)
	var after_tricks := store.snapshot()
	_expect(int(after_tricks.records.freestyle_high_score) == 1500, "higher freestyle score wins")
	_expect(bool(after_tricks.challenges["freestyle-1500"].completed), "target trick score completes its challenge")
	_expect("board:aqua-circuit" in after_tricks.cosmetic_unlock_ids, "trick challenge unlocks existing Aqua Circuit board")

	store.observe_recovery()
	store.observe_recovery()
	store.observe_recovery()
	store.observe_recovery()
	var complete := store.snapshot()
	_expect(int(complete.challenges["recover-three-times"].progress) == 3, "challenge progress caps at its target")
	_expect(bool(complete.challenges["recover-three-times"].completed), "three recoveries complete the recovery challenge")
	_expect("sail:ultraviolet" in complete.cosmetic_unlock_ids, "recovery challenge unlocks existing Ultraviolet sail")
	for base_id in PlayerProfileScript.BASE_COSMETIC_IDS:
		_expect(base_id in complete.cosmetic_unlock_ids, "default unlocks include base cosmetic %s" % base_id)


func _test_recovery_defaults() -> void:
	_cleanup()
	var store = PlayerProfileScript.new(_save_path, false)
	store.observe_trick_score(99)
	_expect(not store.load(), "missing profile is safe")
	_expect(store.snapshot() == PlayerProfileScript.new(_save_path, false).snapshot(), "missing profile recovers to defaults")

	_write("{ definitely not json")
	store.observe_trick_score(99)
	_expect(not store.load(), "corrupt JSON is safe")
	_expect(int(store.snapshot().records.freestyle_high_score) == 0, "corrupt JSON recovers to defaults")

	_write(JSON.stringify({"schema_version": PlayerProfileScript.SCHEMA_VERSION + 1, "account": "must-not-load"}))
	store.observe_trick_score(99)
	_expect(not store.load(), "future schema is rejected safely")
	_expect(int(store.snapshot().records.freestyle_high_score) == 0, "future schema recovers to defaults")

	# A backup left between the two atomic rename steps remains loadable.
	var backup_source = PlayerProfileScript.new(_save_path, false)
	backup_source.observe_trick_score(777)
	_expect(backup_source.save(), "backup fixture saves")
	var backup_text := FileAccess.get_file_as_string(_save_path)
	_write("broken primary")
	_write_at(_save_path + ".bak", backup_text)
	var recovered = PlayerProfileScript.new(_save_path, false)
	_expect(recovered.load(), "valid backup recovers an interrupted or corrupt primary")
	_expect(int(recovered.snapshot().records.freestyle_high_score) == 777, "backup recovery restores the last valid data")


## Saves written before Kit name its choices with the same keys, so they load
## into the same kit; out-of-range choices are clamped rather than kept.
func _test_saved_kit() -> void:
	_cleanup()
	_write(JSON.stringify({"schema_version": 1, "settings": {"board_type": 4, "sail_size": 0, "sailing_realism": 2}}))
	var store = PlayerProfileScript.new(_save_path, false)
	_expect(store.load(), "a version 1 save with a kit loads")
	_expect(Kit.from_dict(store.snapshot().settings).equals(Kit.new(BoardTypes.FOIL, 0, Kit.Realism.SIMULATION)), "a version 1 save keeps its board, sail size and sailing realism")
	_expect(store.update_settings({"board_type": -5, "sail_size": 9, "sailing_realism": -3}), "out-of-range kit choices still update")
	var clamped: Dictionary = store.snapshot().settings
	_expect(int(clamped.board_type) == 0 and int(clamped.sail_size) == Kit.SAIL_SIZES_M2.size() - 1 and int(clamped.sailing_realism) == 0, "out-of-range kit choices are clamped to the nearest one")


func _test_saved_choices() -> void:
	_cleanup()
	var settings := GameSettingsScript.new()
	var choices := {
		"time_of_day": TimeOfDay.NAMES,
		"art_style": GameSettingsScript.ART_STYLE_NAMES,
		"graphics_quality": GameSettingsScript.GRAPHICS_NAMES,
		"camera_view": GameSettingsScript.CAMERA_NAMES,
		"outfit_style": GameSettingsScript.OUTFIT_NAMES,
		"helmet_style": GameSettingsScript.HELMET_NAMES,
		"skin_tone": GameSettingsScript.SKIN_TONE_NAMES,
		"board_livery": GameSettingsScript.BOARD_LIVERY_NAMES,
		"sail_livery": GameSettingsScript.SAIL_LIVERY_NAMES,
	}
	for key in choices:
		var count: int = choices[key].size()
		for index in range(-1, count + 1):
			var saved := {key: index}
			_write(JSON.stringify({"schema_version": 1, "settings": saved}))
			var store = PlayerProfileScript.new(_save_path, false)
			_expect(store.load(), "%s %d loads from a version 1 save" % [key, index])
			var expected := index
			if index < 0:
				expected = 0
			elif index >= count:
				expected = count - 1
			_expect(int(store.snapshot().settings[key]) == expected, "profile clamps %s %d to %d" % [key, index, expected])
			settings.apply_persisted(saved)
			_expect(int(settings.snapshot()[key]) == expected, "runtime clamps %s %d to %d" % [key, index, expected])
	settings.set_time_of_day(-1)
	_expect(settings.time_of_day == TimeOfDay.NAMES.size() - 1, "UI cycles backward to the last time of day")
	settings.set_time_of_day(TimeOfDay.NAMES.size())
	_expect(settings.time_of_day == 0, "UI cycles forward to the first time of day")
	settings.free()


func _on_changed(snapshot: Dictionary) -> void:
	_changed_snapshots.append(snapshot)


func _write(contents: String) -> void:
	_write_at(_save_path, contents)


func _write_at(path: String, contents: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_failures.append("FAIL player_profile_test: could not write fixture %s" % path)
		return
	file.store_string(contents)
	file.close()


func _cleanup() -> void:
	for path in [_save_path, _save_path + ".tmp", _save_path + ".bak"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures.append("FAIL player_profile_test: " + message)
