extends "res://tests/test_case.gd"

const InputRemapHUDScript := preload("res://ui/input_remap_hud.gd")

const CURATED_ACTIONS := [
	"steer_left", "steer_right", "sail_in", "sail_out", "jump", "boost", "reset_board",
	"trick_grab_left", "trick_grab_right", "trick_signature",
	"combat_fire", "combat_reload", "cycle_weapon", "interact",
	"toggle_settings", "toggle_customization", "photo_mode",
]

var _failures: Array[String] = []
var _rebinds: Array[String] = []
var _steering_values: Array[float] = []
var _sail_values: Array[float] = []
var _resets := 0
var _closes := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	root.size = Vector2i(1280, 800)
	var input_map_before := _input_map_signature()
	var hud := InputRemapHUDScript.new()
	hud.rebind_requested.connect(func(action_id: String) -> void: _rebinds.append(action_id))
	hud.steering_deadzone_changed.connect(func(value: float) -> void: _steering_values.append(value))
	hud.sail_deadzone_changed.connect(func(value: float) -> void: _sail_values.append(value))
	hud.reset_requested.connect(func() -> void: _resets += 1)
	hud.close_requested.connect(func() -> void: _closes += 1)
	root.add_child(hud)
	await process_frame
	_expect(not hud.visible, "overlay starts hidden")

	var snapshot := {
		"bindings": {
			"steer_left": {"keyboard_mouse": ["A", "Left"], "gamepad": "Left Stick Left"},
			"steer_right": {"bindings": {"keyboard": "D / Right", "controller": "Left Stick Right"}},
			"sail_in": {"keyboard/mouse": "S / Down", "joypad": "Right Stick Down"},
			"combat_fire": {"keyboard_mouse": {"label": "Mouse 1"}, "gamepad": ["Right Shoulder", "X"]},
		},
		"deadzones": {"steering": 0.24, "sail_trim": 0.31},
	}
	hud.apply_snapshot(snapshot)
	await process_frame
	_expect(hud.visible, "apply_snapshot opens the overlay")
	_expect((hud.find_child("Binding_steer_left_KeyboardMouse", true, false) as Label).text == "A / Left", "keyboard list renders")
	_expect((hud.find_child("Binding_steer_left_Gamepad", true, false) as Label).text == "Left Stick Left", "gamepad label renders")
	_expect((hud.find_child("Binding_steer_right_KeyboardMouse", true, false) as Label).text == "D / Right", "nested binding dictionary renders")
	_expect((hud.find_child("Binding_sail_in_Gamepad", true, false) as Label).text == "Right Stick Down", "joypad alias renders the pull-toward direction")
	_expect((hud.find_child("Binding_combat_fire_Gamepad", true, false) as Label).text == "Right Shoulder / X", "gamepad list renders")
	_expect((hud.find_child("Binding_jump_KeyboardMouse", true, false) as Label).text == "—", "missing binding has an honest empty label")

	for action_value in CURATED_ACTIONS:
		var action_id := str(action_value)
		var key := action_id.replace("-", "_").replace(" ", "_")
		_expect(hud.find_child("Binding_%s_Row" % key, true, false) is PanelContainer, "%s has a binding row" % action_id)
		var change := hud.find_child("Rebind_%s" % key, true, false) as Button
		_expect(change != null and change.focus_mode == Control.FOCUS_ALL, "%s rebind is focusable" % action_id)

	var scroll := hud.find_child("InputRemapScroll", true, false) as ScrollContainer
	var steering := hud.find_child("SteeringDeadzone", true, false) as HSlider
	var sail := hud.find_child("SailDeadzone", true, false) as HSlider
	var close := hud.find_child("InputRemapClose", true, false) as Button
	var reset := hud.find_child("ResetBindings", true, false) as Button
	_expect(scroll.focus_mode == Control.FOCUS_ALL, "scrolling body is keyboard/controller focusable")
	_expect(steering.focus_mode == Control.FOCUS_ALL and sail.focus_mode == Control.FOCUS_ALL, "deadzone sliders are keyboard/controller focusable")
	_expect(is_equal_approx(steering.min_value, 0.05) and is_equal_approx(steering.max_value, 0.80), "deadzone sliders expose the complete accepted range")
	_expect(close.focus_mode == Control.FOCUS_ALL and reset.focus_mode == Control.FOCUS_ALL, "footer actions are keyboard/controller focusable")
	_expect(close.focus_neighbor_bottom == (hud.find_child("Rebind_steer_left", true, false) as Button).get_path(), "controller focus enters the first remappable action")
	_expect((hud.find_child("Rebind_photo_mode", true, false) as Button).focus_neighbor_bottom == steering.get_path(), "controller focus traverses every binding into deadzone controls")
	_expect(sail.focus_neighbor_bottom == reset.get_path(), "controller focus reaches reset without a mouse")
	_expect(is_equal_approx(steering.value, 0.24) and is_equal_approx(sail.value, 0.31), "deadzone snapshot renders without emitting intent")
	_expect(_steering_values.is_empty() and _sail_values.is_empty(), "snapshot application is presentation-only")
	var viewport_size := hud.get_viewport().get_visible_rect().size
	var panel_size := (hud.find_child("InputRemapPanel", true, false) as Control).size
	_expect(panel_size.x <= viewport_size.x - 63.9 and panel_size.y <= viewport_size.y - 63.9, "panel respects 1280x800 safe margins")

	(hud.find_child("Rebind_trick_signature", true, false) as Button).emit_signal("pressed")
	_expect(_rebinds == ["trick_signature"], "rebind control emits only an action id")
	hud.set_capture_state("trick_signature")
	var capture := hud.find_child("CaptureState", true, false) as PanelContainer
	var capture_prompt := hud.find_child("CapturePrompt", true, false) as Label
	var capture_cancel := hud.find_child("CancelCapture", true, false) as Button
	_expect(capture.visible and capture_prompt.text.contains("stick, or trigger"), "capture state displays every supported input kind")
	_expect(capture_cancel.focus_mode == Control.FOCUS_ALL, "capture cancel is focusable")
	_expect((hud.find_child("Rebind_trick_signature", true, false) as Button).disabled, "capturing action cannot be requested twice")
	capture_cancel.emit_signal("pressed")
	_expect(not capture.visible and not (hud.find_child("Rebind_trick_signature", true, false) as Button).disabled, "capture can be cancelled without changing a binding")
	hud.show_capture("combat_fire")
	_expect(capture.visible and capture_prompt.text.contains("Fire"), "show_capture alias enters capture state")
	hud.set_capture_state()
	_expect(not capture.visible, "empty capture state exits capture mode")

	steering.value = 0.37
	sail.value = 0.42
	_expect(_steering_values.size() == 1 and is_equal_approx(_steering_values[0], 0.37), "steering slider emits user intent")
	_expect(_sail_values.size() == 1 and is_equal_approx(_sail_values[0], 0.42), "sail slider emits user intent")
	_expect((hud.find_child("SteeringDeadzone_Value", true, false) as Label).text == "37%", "steering percentage stays readable")

	reset.emit_signal("pressed")
	var confirmation := hud.find_child("ResetBindingsConfirmation", true, false) as HBoxContainer
	var confirm := hud.find_child("ConfirmBindingsReset", true, false) as Button
	var cancel_reset := hud.find_child("CancelBindingsReset", true, false) as Button
	_expect(_resets == 0 and confirmation.visible and not reset.visible, "reset requires confirmation")
	_expect(confirm.focus_mode == Control.FOCUS_ALL and cancel_reset.focus_mode == Control.FOCUS_ALL, "reset confirmation is focusable")
	cancel_reset.emit_signal("pressed")
	_expect(_resets == 0 and reset.visible and not confirmation.visible, "reset cancellation keeps bindings")
	reset.emit_signal("pressed")
	confirm.emit_signal("pressed")
	_expect(_resets == 1 and not confirmation.visible, "confirmed reset emits one intent")
	confirm.emit_signal("pressed")
	_expect(_resets == 1, "hidden confirmation cannot emit another reset")

	snapshot.bindings.steer_left.keyboard_mouse[0] = "MUTATED"
	snapshot.deadzones.steering = 0.7
	_expect((hud.find_child("Binding_steer_left_KeyboardMouse", true, false) as Label).text == "A / Left", "binding presentation is detached from caller mutation")
	_expect(is_equal_approx(steering.value, 0.37), "deadzone presentation is detached from caller mutation")
	_expect(_input_map_signature() == input_map_before, "HUD never mutates InputMap")

	close.emit_signal("pressed")
	_expect(_closes == 1 and not hud.visible, "close hides the overlay and emits intent")

	if _failures.is_empty():
		print("PASS input_remap_hud_test: detached binding presentation, capture, focus, dead zones, and confirmed reset intent")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _input_map_signature() -> String:
	var lines: Array[String] = []
	for action_value in CURATED_ACTIONS:
		var action_id := str(action_value)
		if not InputMap.has_action(action_id):
			lines.append("%s:MISSING" % action_id)
			continue
		var events: Array[String] = []
		for event in InputMap.action_get_events(action_id):
			events.append((event as InputEvent).as_text())
		lines.append("%s:%.4f:%s" % [action_id, InputMap.action_get_deadzone(action_id), ",".join(events)])
	return "\n".join(lines)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL input_remap_hud_test: " + message)
