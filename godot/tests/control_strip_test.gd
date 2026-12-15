extends "res://tests/test_case.gd"

## The control strip lists the controls live in each activity and phase,
## labels them for the last-used device, fades once they are used or after
## its time, and returns after a pause or a device change.

const ControlStripScript := preload("res://ui/hud/control_strip.gd")
const WindControlPanelScript := preload("res://ui/hud/wind_control_panel.gd")
const GameSettingsScript := preload("res://core/game_settings.gd")
const InputBindingsScript := preload("res://core/input_bindings.gd")
const PauseScript := preload("res://core/pause.gd")

const SAILING: Array[String] = ["pump", "jump", "boost"]
const TRICKS: Array[String] = ["grab", "signature"]
const WEAPONS: Array[String] = ["fire", "reload", "cycle_weapon"]

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_live_controls()
	_test_wind_map_keeps_five_keys()
	await _test_labels_fade_and_return()
	if _failures.is_empty():
		print("PASS control_strip_test: live controls per activity, device labels, fade on use or time, return after pause or device change")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_live_controls() -> void:
	_expect_list("freeride", "play", false, SAILING + TRICKS, "solo Freeride lists sailing and trick controls")
	_expect_list("freeride", "play", true, SAILING + TRICKS + WEAPONS, "online Freeride adds the weapons")
	_expect_list("windward-circuit", "play", false, SAILING, "a time trial lists only sailing controls")
	_expect_list("gale-run", "countdown", false, SAILING, "Gale Run's countdown has no weapons yet")
	_expect_list("gale-run", "play", true, SAILING + WEAPONS, "Gale Run play lists its weapons but no tricks")
	_expect_list("warboard", "play", true, [], "the Warboard lists nothing")
	_expect_list("freeride", "results", false, [], "results list nothing")
	_expect_list("", "selection", false, [], "the selector lists nothing")


func _test_wind_map_keeps_five_keys() -> void:
	var panel := WindControlPanelScript.new()
	var keys := panel.find_child("WindControlKeys", true, false)
	_expect(keys != null and keys.get_child_count() == 5, "the wind and control map keeps its five keys")
	panel.free()


func _test_labels_fade_and_return() -> void:
	var pause := root.get_node(PauseScript.PATH)
	var strip := ControlStripScript.new()
	root.add_child(strip)
	# Driven by hand, one step at a time.
	strip.set_process(false)
	strip.set_process_input(false)
	await process_frame
	strip.apply_settings(_settings(GameSettingsScript.ControlStrip.FADING))
	strip.refresh_prompts("keyboard_mouse")
	strip.set_activity_context("freeride", "play", false)
	strip.advance(0.0)
	_expect(strip.is_showing(), "the strip shows in Freeride play")
	_expect(strip.shown_prompt("jump") == InputBindingsScript.primary_prompt(&"jump", "keyboard_mouse", "?"), "jump shows its keyboard key")
	_expect(strip.shown_prompt("grab") == "Q / E", "the grabs show as one pair")

	# A remap relabels in place.
	var key := InputEventKey.new()
	key.physical_keycode = KEY_K
	InputBindingsScript.new("", false).apply_binding(&"jump", key)
	strip.refresh_prompts("keyboard_mouse")
	_expect(strip.shown_prompt("jump") == "K", "a remap relabels jump")

	# The first-ride card teaches the controls itself.
	strip.set_activity_context("freeride", "play", true)
	_expect(not strip.visible, "the strip stays hidden beside the first-ride card")
	strip.set_activity_context("freeride", "play", false)

	# Weapons going live adds their controls.
	strip.show_telemetry({"combat_live": true})
	_expect(strip.listed_controls() == SAILING + TRICKS + WEAPONS, "live weapons join the strip")
	strip.show_telemetry({"combat_live": false})
	_expect(strip.listed_controls() == SAILING + TRICKS, "weapons leave the strip when no longer live")

	# Presses during the countdown teach nothing yet.
	strip.set_activity_context("freeride", "countdown", false)
	strip._input(_press(&"jump"))
	_expect(strip.used_controls().is_empty(), "a countdown press does not count as use")
	strip.set_activity_context("freeride", "play", false)

	# Fades once each listed control has been used.
	for action: StringName in [&"pump", &"jump", &"boost", &"trick_grab_right", &"trick_signature"]:
		_expect(strip.is_showing(), "the strip stays up until every control is used (%s)" % action)
		strip._input(_press(action))
		strip.advance(0.1)
	_expect(strip.used_controls() == SAILING + TRICKS, "each press marks its control used")
	_expect(not strip.is_showing(), "the strip fades once every control is used")

	# Returns after a pause.
	pause.hold(PauseScript.SETTINGS)
	strip.advance(0.1)
	_expect(not strip.is_showing(), "the strip stays down while paused")
	pause.release(PauseScript.SETTINGS)
	strip.advance(0.1)
	_expect(strip.is_showing() and strip.used_controls().is_empty(), "the strip returns after a pause")

	# Fades after its time even when unused.
	strip.advance(ControlStripScript.FADE_AFTER_SECONDS)
	_expect(not strip.is_showing(), "the strip fades after its set time")

	# Returns after a device change, labelled for the new device.
	strip.refresh_prompts("controller")
	strip.advance(0.1)
	_expect(strip.is_showing(), "the strip returns after a device change")
	_expect(strip.shown_prompt("grab") == "LB / RB", "the grabs relabel for the controller")

	# Always shown ignores use and time.
	strip.apply_settings(_settings(GameSettingsScript.ControlStrip.ALWAYS_SHOWN))
	for action: StringName in [&"pump", &"jump", &"boost", &"trick_grab_left", &"trick_signature"]:
		strip._input(_press(action))
	strip.advance(ControlStripScript.FADE_AFTER_SECONDS * 2.0)
	_expect(strip.is_showing(), "Always shown keeps the strip up")

	# Hidden never shows it, even after a pause.
	strip.apply_settings(_settings(GameSettingsScript.ControlStrip.HIDDEN))
	pause.hold(PauseScript.SETTINGS)
	strip.advance(0.1)
	pause.release(PauseScript.SETTINGS)
	strip.advance(0.1)
	_expect(not strip.visible, "Hidden never shows the strip")
	strip.queue_free()


func _settings(mode: int) -> Dictionary:
	return {"control_strip": mode, "high_readability": true, "reduced_motion": true}


func _press(action: StringName) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


func _expect_list(activity_id: String, phase: String, weapons_live: bool, expected: Array, message: String) -> void:
	var listed := ControlStripScript.live_controls(activity_id, phase, weapons_live)
	_expect(listed == expected, "%s (got %s)" % [message, listed])


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL control_strip_test: %s" % message)
