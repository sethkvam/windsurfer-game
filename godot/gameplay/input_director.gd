class_name InputDirector
extends Node

## Runtime owner for input remapping. It captures deliberate input events while the
## presentation HUD is listening, delegates validation/persistence to the small
## bindings module, and refreshes device-specific gameplay prompts.

const InputBindingsScript := preload("res://core/input_bindings.gd")

var bindings: RefCounted

var _hud: Node
var _game_hud: Node
var _capturing_action := ""
var _persistence_enabled := true


func configure(
	hud: Node,
	game_hud: Node,
	save_path: String = InputBindingsScript.DEFAULT_SAVE_PATH,
	persistence_enabled: bool = true
) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_hud = hud
	_game_hud = game_hud
	_persistence_enabled = persistence_enabled and not save_path.is_empty()
	bindings = InputBindingsScript.new(save_path, _persistence_enabled)
	if not _persistence_enabled:
		bindings.reset_to_defaults()
	_connect_runtime()
	_game_hud.refresh_input_labels()


func snapshot() -> Dictionary:
	return bindings.snapshot() if bindings != null else {}


func show_controls() -> void:
	if bindings != null:
		_hud.apply_snapshot(_presentation_snapshot(bindings.snapshot()))


func _input(event: InputEvent) -> void:
	if _capturing_action.is_empty() or not _is_pressed_capture_event(event):
		return
	if event is InputEventMouseButton:
		var hovered := get_viewport().gui_get_hovered_control()
		if hovered is Button and _hud.is_ancestor_of(hovered):
			return
	if _is_capture_cancel(event):
		_capturing_action = ""
		_hud.cancel_capture()
		get_viewport().set_input_as_handled()
		return
	var action := _capturing_action
	if bindings.capture_binding(action, event):
		_capturing_action = ""
		_save()
		_hud.apply_snapshot(_presentation_snapshot(bindings.snapshot()))
		_game_hud.refresh_input_labels()
	else:
		_hud.show_capture_error(action, "Binding unavailable")
	get_viewport().set_input_as_handled()


func _connect_runtime() -> void:
	if not _game_hud.controls_requested.is_connected(show_controls):
		_game_hud.controls_requested.connect(show_controls)
	if not _hud.rebind_requested.is_connected(_on_rebind_requested):
		_hud.rebind_requested.connect(_on_rebind_requested)
	if not _hud.steering_deadzone_changed.is_connected(_on_steering_deadzone_changed):
		_hud.steering_deadzone_changed.connect(_on_steering_deadzone_changed)
	if not _hud.sail_deadzone_changed.is_connected(_on_sail_deadzone_changed):
		_hud.sail_deadzone_changed.connect(_on_sail_deadzone_changed)
	if not _hud.reset_requested.is_connected(_on_reset_requested):
		_hud.reset_requested.connect(_on_reset_requested)
	if not _hud.close_requested.is_connected(_on_close_requested):
		_hud.close_requested.connect(_on_close_requested)


func _on_rebind_requested(action_id: String) -> void:
	if bindings == null or not bindings.is_required_action(action_id):
		return
	_capturing_action = action_id
	_hud.set_capture_state(action_id)


func _on_steering_deadzone_changed(value: float) -> void:
	if bindings != null and bindings.set_steering_deadzone(value):
		_save()


func _on_sail_deadzone_changed(value: float) -> void:
	if bindings != null and bindings.set_sail_deadzone(value):
		_save()


func _on_reset_requested() -> void:
	if bindings == null:
		return
	bindings.reset_to_defaults()
	_save()
	_hud.apply_snapshot(_presentation_snapshot(bindings.snapshot()))
	_game_hud.refresh_input_labels()


func _on_close_requested() -> void:
	_capturing_action = ""
	_hud.cancel_capture()


func _save() -> void:
	if _persistence_enabled:
		bindings.save_bindings()


func _presentation_snapshot(source: Dictionary) -> Dictionary:
	var presentation_actions := {}
	var actions: Dictionary = source.get("actions", {}) as Dictionary
	for action_id in actions:
		var entry: Dictionary = actions[action_id] as Dictionary
		var keyboard_labels: Array[String] = []
		var gamepad_labels: Array[String] = []
		for event_value in entry.get("events", []):
			if not event_value is Dictionary:
				continue
			var event: Dictionary = event_value as Dictionary
			var label := _event_label(event)
			if label.is_empty():
				continue
			if str(event.get("type", "")).begins_with("joypad"):
				gamepad_labels.append(label)
			else:
				keyboard_labels.append(label)
		presentation_actions[action_id] = {
			"keyboard_mouse": keyboard_labels,
			"gamepad": gamepad_labels,
		}
	return {
		"actions": presentation_actions,
		"steering_deadzone": float(source.get("steering_deadzone", 0.2)),
		"sail_deadzone": float(source.get("sail_deadzone", 0.2)),
	}


func _event_label(event: Dictionary) -> String:
	match str(event.get("type", "")):
		"key":
			var code := int(event.get("physical_keycode", event.get("keycode", 0)))
			return OS.get_keycode_string(code).to_upper()
		"mouse_button":
			var mouse := int(event.get("button_index", 0))
			return str({1: "LMB", 2: "RMB", 3: "MMB"}.get(mouse, "MOUSE %d" % mouse))
		"joypad_button":
			var button := int(event.get("button_index", -1))
			return str({0: "A", 1: "B", 2: "X", 3: "Y", 4: "BACK", 5: "GUIDE", 6: "START", 7: "LS", 8: "RS", 9: "LB", 10: "RB", 11: "DPAD ↑", 12: "DPAD ↓", 13: "DPAD ←", 14: "DPAD →"}.get(button, "BUTTON %d" % button))
		"joypad_motion":
			var axis := int(event.get("axis", -1))
			var value := float(event.get("axis_value", 0.0))
			var labels := {
				0: "LEFT STICK %s" % ("←" if value < 0.0 else "→"),
				1: "LEFT STICK %s" % ("↑" if value < 0.0 else "↓"),
				2: "RIGHT STICK %s" % ("←" if value < 0.0 else "→"),
				3: "RIGHT STICK %s" % ("↑" if value < 0.0 else "↓"),
				4: "LT",
				5: "RT",
			}
			return str(labels.get(axis, "AXIS %d" % axis))
	return ""


func _is_pressed_capture_event(event: InputEvent) -> bool:
	if event is InputEventKey:
		return event.pressed and not event.echo
	if event is InputEventMouseButton:
		return event.pressed
	if event is InputEventJoypadButton:
		return event.pressed
	if event is InputEventJoypadMotion:
		return absf(event.axis_value) >= 0.65
	return false


func _is_capture_cancel(event: InputEvent) -> bool:
	return (event is InputEventKey and (event.keycode == KEY_ESCAPE or event.physical_keycode == KEY_ESCAPE)) or (event is InputEventJoypadButton and event.button_index == JOY_BUTTON_B)
