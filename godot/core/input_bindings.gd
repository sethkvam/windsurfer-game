extends RefCounted

## Runtime manager for remappable gameplay input.
## InputMap remains authoritative while this class curates, validates, and persists bindings.


const SCHEMA_VERSION := 1
const DEFAULT_SAVE_PATH := "user://input_bindings.json"
const MIN_DEADZONE := 0.05
const MAX_DEADZONE := 0.80

const ACTION_CATALOG := [
	{"action": &"steer_left", "label": "Pivot Board Left", "group": "Sailing"},
	{"action": &"steer_right", "label": "Pivot Board Right", "group": "Sailing"},
	{"action": &"sail_out", "label": "Push Sail Away", "group": "Sailing"},
	{"action": &"sail_in", "label": "Pull Sail Toward You", "group": "Sailing"},
	{"action": &"jump", "label": "Jump / Rail Pop", "group": "Sailing"},
	{"action": &"boost", "label": "Boost", "group": "Sailing"},
	{"action": &"pump", "label": "Pump Sail", "group": "Sailing"},
	{"action": &"reset_board", "label": "Reset Board", "group": "Sailing"},
	{"action": &"toggle_camera", "label": "Change View", "group": "Sailing"},
	{"action": &"camera_orbit_drag", "label": "Orbit View (Hold + Drag)", "group": "View"},
	{"action": &"camera_orbit_left", "label": "Orbit View Left", "group": "View"},
	{"action": &"camera_orbit_right", "label": "Orbit View Right", "group": "View"},
	{"action": &"camera_recentre", "label": "Recentre View", "group": "View"},
	{"action": &"trick_grab_left", "label": "Left Grab", "group": "Tricks"},
	{"action": &"trick_grab_right", "label": "Right Grab", "group": "Tricks"},
	{"action": &"trick_signature", "label": "Signature Trick", "group": "Tricks"},
	{"action": &"combat_fire", "label": "Fire", "group": "Combat"},
	{"action": &"combat_reload", "label": "Reload", "group": "Combat"},
	{"action": &"cycle_weapon", "label": "Cycle Weapon", "group": "Combat"},
	{"action": &"toggle_settings", "label": "Settings", "group": "Menus"},
	{"action": &"toggle_customization", "label": "Rider Lab", "group": "Menus"},
	{"action": &"photo_mode", "label": "Photo Mode", "group": "Menus"},
]

const STEERING_ACTIONS := [&"steer_left", &"steer_right"]
const SAIL_ACTIONS := [&"sail_in", &"sail_out"]

## File path where user input overrides are saved and loaded.
var save_path: String


func _init(path: String = DEFAULT_SAVE_PATH, auto_load: bool = true) -> void:
	save_path = path if not path.is_empty() else DEFAULT_SAVE_PATH
	if auto_load:
		load_bindings()


## Returns a fresh copy of the curated action catalog so callers cannot mutate it.
func get_action_catalog() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item in ACTION_CATALOG:
		result.append(item.duplicate(true))
	return result


## Returns true if action belongs to the curated remappable action catalog.
func is_required_action(action: StringName) -> bool:
	for item in ACTION_CATALOG:
		if item.action == action:
			return true
	return false


## Returns live InputMap state as a detached Dictionary suitable for UI display.
func snapshot() -> Dictionary:
	var actions := {}
	for item in ACTION_CATALOG:
		var action: StringName = item.action
		var events: Array[Dictionary] = []
		if InputMap.has_action(action):
			for event in InputMap.action_get_events(action):
				var encoded := _event_to_dictionary(event)
				if not encoded.is_empty():
					events.append(encoded)
		actions[String(action)] = {
			"label": String(item.label),
			"group": String(item.group),
			"required": true,
			"deadzone": InputMap.action_get_deadzone(action) if InputMap.has_action(action) else 0.0,
			"events": events,
		}
	return {
		"schema_version": SCHEMA_VERSION,
		"steering_deadzone": get_steering_deadzone(),
		"sail_deadzone": get_sail_deadzone(),
		"actions": actions,
	}


## Returns detached prompt labels read directly from InputMap in binding order.
## Controls screens display every label while gameplay uses the first for its active device.
static func prompt_snapshot() -> Dictionary:
	var actions := {}
	for item in ACTION_CATALOG:
		actions[String(item.action)] = _prompt_labels(item.action)
	return {
		"actions": actions,
		"steering_deadzone": _paired_deadzone(STEERING_ACTIONS),
		"sail_deadzone": _paired_deadzone(SAIL_ACTIONS),
	}


## Returns the primary display label for action on device, or fallback if unbound.
static func primary_prompt(action: StringName, device: String, fallback: String) -> String:
	var labels := _prompt_labels(action)
	var device_key := "gamepad" if device == "controller" else device
	var choices: Array = labels.get(device_key, [])
	return String(choices[0]) if not choices.is_empty() else fallback


static func _prompt_labels(action: StringName) -> Dictionary:
	var labels := {"keyboard_mouse": [], "gamepad": []}
	if not InputMap.has_action(action):
		return labels
	for event in InputMap.action_get_events(action):
		var label := _event_label(event)
		if label.is_empty():
			continue
		var device := "gamepad" if event is InputEventJoypadButton or event is InputEventJoypadMotion else "keyboard_mouse"
		labels[device].append(label)
	return labels


static func _event_label(event: InputEvent) -> String:
	if event is InputEventKey:
		var key := event as InputEventKey
		var code := key.physical_keycode if key.physical_keycode != 0 else key.keycode
		return OS.get_keycode_string(code).to_upper()
	if event is InputEventMouseButton:
		var mouse := int((event as InputEventMouseButton).button_index)
		return str({1: "LMB", 2: "RMB", 3: "MMB"}.get(mouse, "MOUSE %d" % mouse))
	if event is InputEventJoypadButton:
		var button := int((event as InputEventJoypadButton).button_index)
		return str({0: "A", 1: "B", 2: "X", 3: "Y", 4: "BACK", 5: "GUIDE", 6: "START", 7: "LS", 8: "RS", 9: "LB", 10: "RB", 11: "DPAD ↑", 12: "DPAD ↓", 13: "DPAD ←", 14: "DPAD →"}.get(button, "BUTTON %d" % button))
	if event is InputEventJoypadMotion:
		var motion := event as InputEventJoypadMotion
		var axis := int(motion.axis)
		var value := motion.axis_value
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


## Returns the active deadzone shared by the steering actions.
func get_steering_deadzone() -> float:
	return _paired_deadzone(STEERING_ACTIONS)


## Returns the active deadzone shared by the sail trim actions.
func get_sail_deadzone() -> float:
	return _paired_deadzone(SAIL_ACTIONS)


## Sets the deadzone for both steering actions when value is within bounds.
func set_steering_deadzone(value: float) -> bool:
	return _set_paired_deadzone(STEERING_ACTIONS, value)


## Sets the deadzone for both sail trim actions when value is within bounds.
func set_sail_deadzone(value: float) -> bool:
	return _set_paired_deadzone(SAIL_ACTIONS, value)


## Replaces one keyboard/mouse slot or one controller slot for action.
## A deliberate stick or trigger movement may replace the authored controller axis.
func apply_binding(action: StringName, event: InputEvent) -> bool:
	if not is_required_action(action) or not _is_capture_event_valid(event):
		return false
	if _is_duplicate_binding(action, event):
		return false

	var detached := _event_from_dictionary(_event_to_dictionary(event))
	if detached == null:
		return false
	var controller_slot := event is InputEventJoypadButton or event is InputEventJoypadMotion
	for existing in InputMap.action_get_events(action):
		var same_slot := (existing is InputEventJoypadButton or existing is InputEventJoypadMotion) if controller_slot else (existing is InputEventKey or existing is InputEventMouseButton)
		if same_slot:
			InputMap.action_erase_event(action, existing)
	InputMap.action_add_event(action, detached)
	return true


## Alias for apply_binding() used by callers handling an interactive capture prompt.
func capture_binding(action: StringName, event: InputEvent) -> bool:
	return apply_binding(action, event)


## Restores only this curated catalog to project defaults without touching ui_* actions.
func reset_to_defaults() -> void:
	for item in ACTION_CATALOG:
		var action: StringName = item.action
		var project_record := _project_action_record(action)
		var deadzone := float(project_record.get("deadzone", 0.2))
		if not InputMap.has_action(action):
			InputMap.add_action(action, deadzone)
		else:
			InputMap.action_set_deadzone(action, deadzone)
		InputMap.action_erase_events(action)
		for event in project_record.get("events", []):
			var detached := _event_from_dictionary(_event_to_dictionary(event))
			if detached != null:
				InputMap.action_add_event(action, detached)


## Writes the current curated bindings and paired deadzones to save_path.
func save_bindings() -> bool:
	var bindings := {}
	for item in ACTION_CATALOG:
		var action: StringName = item.action
		var events: Array[Dictionary] = []
		if InputMap.has_action(action):
			for event in InputMap.action_get_events(action):
				var encoded := _event_to_dictionary(event)
				if not encoded.is_empty():
					events.append(encoded)
		bindings[String(action)] = events
	var document := {
		"schema_version": SCHEMA_VERSION,
		"steering_deadzone": get_steering_deadzone(),
		"sail_deadzone": get_sail_deadzone(),
		"bindings": bindings,
	}
	var absolute_path := ProjectSettings.globalize_path(save_path)
	var directory_error := DirAccess.make_dir_recursive_absolute(absolute_path.get_base_dir())
	if directory_error != OK and directory_error != ERR_ALREADY_EXISTS:
		return false
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(document, "  "))
	file.close()
	return true


## Loads saved bindings from save_path into InputMap. Invalid files never
## partially mutate InputMap and instead restore project defaults.
func load_bindings() -> bool:
	if not FileAccess.file_exists(save_path):
		reset_to_defaults()
		return false
	var parser := JSON.new()
	if parser.parse(FileAccess.get_file_as_string(save_path)) != OK:
		_reject_bindings_file()
		return false
	var parsed = parser.data
	if not parsed is Dictionary or not _is_number(parsed.get("schema_version")) or int(parsed.schema_version) != SCHEMA_VERSION:
		_reject_bindings_file()
		return false
	var steering = parsed.get("steering_deadzone", null)
	var sail = parsed.get("sail_deadzone", null)
	var bindings = parsed.get("bindings", null)
	if not _is_deadzone_value(steering) or not _is_deadzone_value(sail) or not bindings is Dictionary:
		_reject_bindings_file()
		return false

	var plan := {}
	var missing: Array[StringName] = []
	var stored_signatures := {}
	for item in ACTION_CATALOG:
		var action: StringName = item.action
		var action_key := String(action)
		# A file saved before an action joined the catalog keeps every remap it
		# has, and the new action starts from its project defaults below.
		if not bindings.has(action_key):
			missing.append(action)
			continue
		var encoded_events = bindings.get(action_key, null)
		if not encoded_events is Array or encoded_events.is_empty():
			_reject_bindings_file()
			return false
		var decoded: Array[InputEvent] = []
		var action_signatures := {}
		for encoded in encoded_events:
			if not encoded is Dictionary:
				_reject_bindings_file()
				return false
			var event := _event_from_dictionary(encoded)
			if event == null:
				_reject_bindings_file()
				return false
			var signature := _event_signature(event)
			if not signature.is_empty():
				if action_signatures.has(signature):
					_reject_bindings_file()
					return false
				action_signatures[signature] = true
				stored_signatures[signature] = true
			decoded.append(event)
		plan[action_key] = decoded
	for action in missing:
		# A default the player has since given to another action stays theirs,
		# unless that would leave this action unbound: a file saved with an
		# empty action is rejected on the next load.
		var defaults: Array[InputEvent] = []
		var all_defaults: Array[InputEvent] = []
		for event in _project_action_record(action).get("events", []):
			var detached := _event_from_dictionary(_event_to_dictionary(event))
			if detached == null:
				continue
			all_defaults.append(detached)
			if not stored_signatures.has(_event_signature(detached)):
				defaults.append(detached)
		plan[String(action)] = defaults if not defaults.is_empty() else all_defaults

	for item in ACTION_CATALOG:
		var action: StringName = item.action
		if not InputMap.has_action(action):
			InputMap.add_action(action, 0.2)
		InputMap.action_erase_events(action)
		for event in plan[String(action)]:
			InputMap.action_add_event(action, event)
	_set_paired_deadzone(STEERING_ACTIONS, float(steering))
	_set_paired_deadzone(SAIL_ACTIONS, float(sail))
	return true


## Returns the path a rejected bindings file is copied to before defaults apply,
## preventing a subsequent save from overwriting remaps this build could not read.
func rejected_path() -> String:
	return save_path + ".rejected"


func _reject_bindings_file() -> void:
	DirAccess.copy_absolute(ProjectSettings.globalize_path(save_path), ProjectSettings.globalize_path(rejected_path()))
	reset_to_defaults()


func _set_paired_deadzone(actions: Array, value: float) -> bool:
	if not _is_deadzone_value(value):
		return false
	for action in actions:
		if not InputMap.has_action(action):
			InputMap.add_action(action, value)
		InputMap.action_set_deadzone(action, value)
	return true


static func _paired_deadzone(actions: Array) -> float:
	for action in actions:
		if InputMap.has_action(action):
			return InputMap.action_get_deadzone(action)
	return 0.2


# Returns whether a value read from the bindings file is a number (JSON numbers
# parse as floats), so converting it cannot raise a script error.
static func _is_number(value: Variant) -> bool:
	return value is int or value is float


func _is_deadzone_value(value: Variant) -> bool:
	if not _is_number(value):
		return false
	var number := float(value)
	return is_finite(number) and number >= MIN_DEADZONE and number <= MAX_DEADZONE


func _is_capture_event_valid(event: InputEvent) -> bool:
	if event is InputEventKey:
		return event.physical_keycode != 0 or event.keycode != 0
	if event is InputEventMouseButton:
		return event.button_index > MOUSE_BUTTON_NONE
	if event is InputEventJoypadButton:
		return event.button_index >= 0
	if event is InputEventJoypadMotion:
		return event.axis >= 0 and absf(event.axis_value) >= 0.65
	return false


func _is_duplicate_binding(action: StringName, candidate: InputEvent) -> bool:
	var signature := _event_signature(candidate)
	if signature.is_empty():
		return true
	for item in ACTION_CATALOG:
		var other_action: StringName = item.action
		if other_action == action or not InputMap.has_action(other_action):
			continue
		for existing in InputMap.action_get_events(other_action):
			if _event_signature(existing) == signature:
				return true
	return false


func _event_signature(event: InputEvent) -> String:
	if event is InputEventKey:
		if event.physical_keycode != 0:
			return "key:physical:%d:%d" % [event.physical_keycode, event.location]
		return "key:logical:%d:%d" % [event.keycode, event.location]
	if event is InputEventMouseButton:
		return "mouse:%d" % event.button_index
	if event is InputEventJoypadButton:
		return "joy_button:%d" % event.button_index
	if event is InputEventJoypadMotion:
		return "joy_axis:%d:%d" % [event.axis, signf(event.axis_value)]
	return ""


static func _event_to_dictionary(event: InputEvent) -> Dictionary:
	if event is InputEventKey:
		return {
			"type": "key",
			"physical_keycode": int(event.physical_keycode),
			"keycode": int(event.keycode),
			"location": int(event.location),
		}
	if event is InputEventMouseButton:
		return {"type": "mouse_button", "button_index": int(event.button_index)}
	if event is InputEventJoypadButton:
		return {"type": "joypad_button", "button_index": int(event.button_index)}
	if event is InputEventJoypadMotion:
		return {
			"type": "joypad_motion",
			"axis": int(event.axis),
			"axis_value": float(event.axis_value),
		}
	return {}


func _event_from_dictionary(encoded: Dictionary) -> InputEvent:
	for field in ["physical_keycode", "keycode", "location", "button_index", "axis", "axis_value"]:
		if encoded.has(field) and not _is_number(encoded[field]):
			return null
	match str(encoded.get("type", "")):
		"key":
			var physical := int(encoded.get("physical_keycode", 0))
			var logical := int(encoded.get("keycode", 0))
			if physical == 0 and logical == 0:
				return null
			var key := InputEventKey.new()
			key.physical_keycode = physical
			key.keycode = logical
			key.location = int(encoded.get("location", 0))
			return key
		"mouse_button":
			var mouse_index := int(encoded.get("button_index", 0))
			if mouse_index <= MOUSE_BUTTON_NONE:
				return null
			var mouse := InputEventMouseButton.new()
			mouse.button_index = mouse_index
			return mouse
		"joypad_button":
			var button_index := int(encoded.get("button_index", -1))
			if button_index < 0:
				return null
			var button := InputEventJoypadButton.new()
			button.button_index = button_index
			return button
		"joypad_motion":
			var axis_index := int(encoded.get("axis", -1))
			var axis_value := float(encoded.get("axis_value", 0.0))
			if axis_index < 0 or not is_finite(axis_value) or is_zero_approx(axis_value):
				return null
			var motion := InputEventJoypadMotion.new()
			motion.axis = axis_index
			motion.axis_value = clampf(axis_value, -1.0, 1.0)
			return motion
	return null


func _project_action_record(action: StringName) -> Dictionary:
	var record = ProjectSettings.get_setting("input/%s" % String(action), {})
	return record if record is Dictionary else {}
