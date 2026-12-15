extends "res://tests/test_case.gd"

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var game := (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	await process_frame
	await process_frame
	var director := game.get_node("InputDirector")
	var remap_hud := game.get_node("InputRemapHUD")
	var game_hud := game.get_node("GameHUD")
	var activity_hud := game.get_node("ActivityHUD")

	for action_id in [
		"steer_left", "steer_right", "sail_in", "sail_out", "jump", "boost", "pump", "reset_board",
		"toggle_camera", "camera_orbit_left", "camera_orbit_right", "camera_recentre",
		"trick_grab_left", "trick_grab_right", "trick_signature", "combat_fire", "combat_reload",
		"cycle_weapon", "toggle_settings", "toggle_customization", "photo_mode",
	]:
		_expect(_has_gamepad_event(action_id), "%s has a project gamepad binding" % action_id)
	_expect(_has_gamepad_event("ui_accept") and _has_gamepad_event("ui_cancel") and _has_gamepad_event("ui_up") and _has_gamepad_event("ui_down"), "built-in menus retain gamepad accept, cancel, and navigation")
	_expect(is_equal_approx(InputMap.action_get_deadzone("steer_left"), InputMap.action_get_deadzone("steer_right")), "steering pair shares its analog deadzone")
	_expect(is_equal_approx(InputMap.action_get_deadzone("sail_in"), InputMap.action_get_deadzone("sail_out")), "sail pair shares its analog deadzone")
	var focus := get_root().gui_get_focus_owner()
	_expect(focus != null and focus.name == "Activity_freeride_Solo", "startup activity selector establishes controller focus")

	game_hud.controls_requested.emit()
	await process_frame
	_expect(remap_hud.visible and (remap_hud.find_child("Binding_sail_in_Gamepad", true, false) as Label).text.contains("RIGHT STICK"), "settings opens bindings with readable gamepad labels")
	remap_hud.rebind_requested.emit("sail_in")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_K
	key.pressed = true
	director.call("_input", key)
	_expect(_has_physical_key("sail_in", KEY_K) and _has_joy_motion("sail_in", JOY_AXIS_RIGHT_Y, 1.0), "keyboard remap preserves pull-toward analog sail input")
	_expect(String(game_hud.tutorial_snapshot().instruction).contains("K"), "tutorial prompt refreshes to the remapped active-device binding")
	remap_hud.rebind_requested.emit("steer_left")
	var axis := InputEventJoypadMotion.new()
	axis.axis = JOY_AXIS_LEFT_Y
	axis.axis_value = -0.9
	director.call("_input", axis)
	_expect(_has_joy_motion("steer_left", JOY_AXIS_LEFT_Y, -0.9) and not _has_joy_motion("steer_left", JOY_AXIS_LEFT_X, -1.0), "deliberate analog movement remaps the steering controller slot")
	_expect(_has_physical_key("steer_left", KEY_A), "analog remap preserves keyboard steering")

	remap_hud.rebind_requested.emit("steer_left")
	var dpad := InputEventJoypadButton.new()
	dpad.button_index = JOY_BUTTON_DPAD_UP
	dpad.pressed = true
	director.call("_input", dpad)
	Input.parse_input_event(dpad)
	await process_frame
	_expect((remap_hud.find_child("Binding_steer_left_Gamepad", true, false) as Label).text == "DPAD ↑", "remap screen uses canonical D-pad name")
	_expect((game_hud.find_child("WindControl_steer_left_Key", true, false) as Label).text == "DPAD ↑", "active controller control map refreshes with the same D-pad name")
	dpad.pressed = false
	Input.parse_input_event(dpad)

	(remap_hud.find_child("SteeringDeadzone", true, false) as HSlider).value = 0.34
	(remap_hud.find_child("SailDeadzone", true, false) as HSlider).value = 0.29
	_expect(is_equal_approx(InputMap.action_get_deadzone("steer_left"), 0.34) and is_equal_approx(InputMap.action_get_deadzone("steer_right"), 0.34), "steering slider configures both analog directions")
	_expect(is_equal_approx(InputMap.action_get_deadzone("sail_in"), 0.29) and is_equal_approx(InputMap.action_get_deadzone("sail_out"), 0.29), "sail slider configures both analog directions")
	_expect(is_equal_approx((remap_hud.find_child("SteeringDeadzone", true, false) as HSlider).min_value, 0.05) and is_equal_approx((remap_hud.find_child("SteeringDeadzone", true, false) as HSlider).max_value, 0.80), "deadzone UI matches the accepted model range")

	remap_hud.rebind_requested.emit("jump")
	var cancel := InputEventJoypadButton.new()
	cancel.button_index = JOY_BUTTON_B
	cancel.pressed = true
	director.call("_input", cancel)
	_expect(not (remap_hud.find_child("CaptureState", true, false) as Control).visible and _has_joy_button("jump", JOY_BUTTON_A), "controller cancel exits capture without mutating input")

	# Cancelling with the on-screen button must stop the director listening too,
	# or the next key press is bound and saved.
	remap_hud.rebind_requested.emit("jump")
	(remap_hud.find_child("CancelCapture", true, false) as Button).emit_signal("pressed")
	var stray := InputEventKey.new()
	stray.physical_keycode = KEY_SEMICOLON
	stray.keycode = KEY_SEMICOLON
	stray.pressed = true
	director.call("_input", stray)
	_expect(not _has_physical_key("jump", KEY_SEMICOLON), "a key pressed after the Cancel button is not bound")
	# Arming Reset also ends the capture.
	remap_hud.rebind_requested.emit("jump")
	remap_hud.call("_arm_reset")
	director.call("_input", stray)
	_expect(not _has_physical_key("jump", KEY_SEMICOLON), "a key pressed after arming Reset is not bound")
	remap_hud.call("_disarm_reset")
	# Changing a second action restores the first one's button.
	remap_hud.rebind_requested.emit("jump")
	remap_hud.rebind_requested.emit("boost")
	var jump_button := remap_hud.find_child("Rebind_jump", true, false) as Button
	_expect(not jump_button.disabled and jump_button.text == "Change", "switching capture restores the first action's button")
	director.call("_input", cancel)

	remap_hud.reset_requested.emit()
	_expect((game_hud.find_child("WindControl_steer_left_Key", true, false) as Label).text == "LEFT STICK ←", "reset refreshes controller prompts before device switching")
	key.pressed = true
	Input.parse_input_event(key)
	await process_frame
	key.pressed = false
	Input.parse_input_event(key)
	_expect(_has_physical_key("sail_out", KEY_W) and _has_physical_key("sail_in", KEY_S) and not _has_physical_key("sail_in", KEY_K), "reset restores W-away and S-toward keyboard defaults")
	_expect(_has_joy_motion("sail_out", JOY_AXIS_RIGHT_Y, -1.0) and _has_joy_motion("sail_in", JOY_AXIS_RIGHT_Y, 1.0), "reset restores matching analog sail directions")
	_expect(String(game_hud.tutorial_snapshot().instruction).contains("W") and String(game_hud.tutorial_snapshot().instruction).contains("S"), "reset refreshes both physical sail-control glyphs")
	_expect((game_hud.find_child("WindControl_sail_out_Key", true, false) as Label).text == "W" and (game_hud.find_child("WindControl_sail_in_Key", true, false) as Label).text == "S", "live control map refreshes to W-away and S-toward defaults")
	_expect(activity_hud.find_child("Activity_freeride_Solo", true, false) is Button, "keyboard and mouse activity controls remain available")

	paused = false
	game.queue_free()
	await process_frame
	if _failures.is_empty():
		print("PASS input_director_test: gamepad coverage, focus, remap, deadzones, prompts, cancel, and reset")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _has_gamepad_event(action_id: String) -> bool:
	for event in InputMap.action_get_events(action_id):
		if event is InputEventJoypadButton or event is InputEventJoypadMotion:
			return true
	return false


func _has_physical_key(action_id: String, keycode: int) -> bool:
	for event in InputMap.action_get_events(action_id):
		if event is InputEventKey and event.physical_keycode == keycode:
			return true
	return false


func _has_joy_button(action_id: String, button: int) -> bool:
	for event in InputMap.action_get_events(action_id):
		if event is InputEventJoypadButton and event.button_index == button:
			return true
	return false


func _has_joy_motion(action_id: String, axis: int, value: float) -> bool:
	for event in InputMap.action_get_events(action_id):
		if event is InputEventJoypadMotion and event.axis == axis and is_equal_approx(event.axis_value, value):
			return true
	return false


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL input_director_test: " + message)
