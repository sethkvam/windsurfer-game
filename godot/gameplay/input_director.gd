class_name InputDirector
extends Node

## Runtime owner for input remapping. It captures deliberate input events while the
## presentation HUD is listening, delegates validation/persistence to the small
## bindings module, and refreshes device-specific gameplay prompts.

const InputBindingsScript := preload("res://core/input_bindings.gd")

## Active input bindings store backing remaps and analog dead zones.
var bindings: RefCounted

var _hud: Node
var _game_hud: Node
var _capturing_action := ""
var _persistence_enabled := true


## Binds the remap HUD and game HUD, loads saved bindings, and refreshes prompt labels.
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


## Returns a detached snapshot of the current input bindings and dead zones.
func snapshot() -> Dictionary:
	return bindings.snapshot() if bindings != null else {}


## Opens the controls overlay with the current prompt snapshot.
func show_controls() -> void:
	if bindings != null:
		_hud.apply_snapshot(InputBindingsScript.prompt_snapshot())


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
		_refresh_hud()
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
	if not _hud.capture_cancelled.is_connected(_on_capture_cancelled):
		_hud.capture_cancelled.connect(_on_capture_cancelled)


func _on_rebind_requested(action_id: String) -> void:
	if not bindings.is_required_action(action_id):
		return
	_capturing_action = action_id
	_hud.set_capture_state(action_id)


func _on_steering_deadzone_changed(value: float) -> void:
	if bindings.set_steering_deadzone(value):
		_save()


func _on_sail_deadzone_changed(value: float) -> void:
	if bindings.set_sail_deadzone(value):
		_save()


func _on_reset_requested() -> void:
	bindings.reset_to_defaults()
	_save()
	_refresh_hud()


func _refresh_hud() -> void:
	_hud.apply_snapshot(InputBindingsScript.prompt_snapshot())
	_game_hud.refresh_input_labels()


func _on_close_requested() -> void:
	_capturing_action = ""
	_hud.cancel_capture()


# The HUD ended the capture itself (its Cancel button, arming Reset, or a
# re-render), so the next press must not become a binding.
func _on_capture_cancelled(action_id: String) -> void:
	if _capturing_action == action_id:
		_capturing_action = ""


func _save() -> void:
	if _persistence_enabled:
		bindings.save_bindings()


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
