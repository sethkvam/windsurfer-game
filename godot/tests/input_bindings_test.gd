extends "res://tests/test_case.gd"

const TestTemp := preload("res://tests/test_temp.gd")

const InputBindingsScript := preload("res://core/input_bindings.gd")

var _failures: Array[String] = []
var _save_path := TestTemp.path("windfall-input-bindings-%d.json") % OS.get_process_id()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_cleanup()
	var bindings = InputBindingsScript.new(_save_path, false)
	bindings.reset_to_defaults()
	var project_defaults := bindings.snapshot()
	_expect(_has_key(InputMap.action_get_events("sail_out"), KEY_W) and _has_key(InputMap.action_get_events("sail_in"), KEY_S), "default W pushes the sail away and S pulls it toward the rider")
	_expect(_has_joy_axis(InputMap.action_get_events("sail_out"), JOY_AXIS_RIGHT_Y, -1.0) and _has_joy_axis(InputMap.action_get_events("sail_in"), JOY_AXIS_RIGHT_Y, 1.0), "right-stick sail direction matches the embodied keyboard model")
	_test_catalog_and_detachment(bindings)
	_test_deadzones(bindings)
	_test_capture_and_duplicate_rejection(bindings)
	_test_persistence_and_recovery(bindings, project_defaults)
	_test_prompt_facts(bindings)
	bindings.reset_to_defaults()
	_cleanup()
	if _failures.is_empty():
		print("PASS input_bindings_test: curated remapping, paired deadzones, persistence and safe recovery")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_catalog_and_detachment(bindings) -> void:
	var catalog: Array[Dictionary] = bindings.get_action_catalog()
	var names := catalog.map(func(item: Dictionary) -> String: return String(item.action))
	for required in ["steer_left", "sail_out", "trick_signature", "combat_fire"]:
		_expect(required in names and bindings.is_required_action(required), "catalog includes required gameplay action %s" % required)
	_expect("ui_accept" not in names and "toggle_settings" in names and "toggle_customization" in names, "catalog leaves built-in UI navigation alone while owning gameplay menu shortcuts")
	catalog[0].label = "mutated"
	_expect(bindings.get_action_catalog()[0].label != "mutated", "catalog results are detached")
	var state: Dictionary = bindings.snapshot()
	state.actions.steer_left.events.clear()
	_expect(not bindings.snapshot().actions.steer_left.events.is_empty(), "runtime snapshot is deeply detached")


func _test_deadzones(bindings) -> void:
	_expect(bindings.set_steering_deadzone(0.31), "steering deadzone accepts a reasonable value")
	_expect(is_equal_approx(InputMap.action_get_deadzone("steer_left"), 0.31) and is_equal_approx(InputMap.action_get_deadzone("steer_right"), 0.31), "steering deadzone applies to both paired actions")
	_expect(bindings.set_sail_deadzone(0.42), "sail deadzone accepts a reasonable value")
	_expect(is_equal_approx(InputMap.action_get_deadzone("sail_in"), 0.42) and is_equal_approx(InputMap.action_get_deadzone("sail_out"), 0.42), "sail deadzone applies to both paired actions")
	_expect(not bindings.set_steering_deadzone(0.0) and not bindings.set_sail_deadzone(0.95), "out-of-range deadzones are rejected without mutation")


func _test_capture_and_duplicate_rejection(bindings) -> void:
	var controller := InputEventJoypadButton.new()
	controller.button_index = JOY_BUTTON_A
	_expect(bindings.apply_binding("jump", controller), "controller button can be captured")
	var replacement := InputEventKey.new()
	replacement.physical_keycode = KEY_K
	_expect(bindings.capture_binding("jump", replacement), "keyboard key can be captured")
	var jump_events := InputMap.action_get_events("jump")
	_expect(_has_key(jump_events, KEY_K) and _has_joy_button(jump_events, JOY_BUTTON_A), "keyboard remap preserves the controller counterpart")

	var duplicate := InputEventKey.new()
	duplicate.physical_keycode = KEY_K
	_expect(not bindings.apply_binding("boost", duplicate), "duplicate binding on another gameplay action is rejected")
	_expect(not _has_key(InputMap.action_get_events("boost"), KEY_K), "duplicate rejection leaves the target action unchanged")
	var unsupported := InputEventJoypadMotion.new()
	unsupported.axis = JOY_AXIS_LEFT_X
	unsupported.axis_value = 0.2
	_expect(not bindings.apply_binding("jump", unsupported), "small analog noise is not accepted by the capture API")
	var remapped_axis := InputEventJoypadMotion.new()
	remapped_axis.axis = JOY_AXIS_LEFT_Y
	remapped_axis.axis_value = -1.0
	_expect(bindings.apply_binding("steer_left", remapped_axis), "a deliberate analog axis can be remapped")
	_expect(_has_joy_axis(InputMap.action_get_events("steer_left"), JOY_AXIS_LEFT_Y, -1.0) and not _has_joy_axis(InputMap.action_get_events("steer_left"), JOY_AXIS_LEFT_X, -1.0), "analog remap replaces only the controller slot")
	_expect(_has_key(InputMap.action_get_events("steer_left"), KEY_A), "analog remap preserves keyboard steering")
	_expect(not bindings.apply_binding("ui_accept", replacement), "actions outside the curated catalog are rejected")


func _test_persistence_and_recovery(bindings, project_defaults: Dictionary) -> void:
	var axis := InputEventJoypadMotion.new()
	axis.axis = JOY_AXIS_LEFT_X
	axis.axis_value = -1.0
	InputMap.action_add_event("steer_left", axis)
	_expect(bindings.save_bindings(), "schema-versioned bindings save to the injected path")
	bindings.reset_to_defaults()
	_expect(bindings.load_bindings(), "saved bindings load")
	_expect(_has_key(InputMap.action_get_events("jump"), KEY_K), "captured key round-trips")
	_expect(_has_joy_axis(InputMap.action_get_events("steer_left"), JOY_AXIS_LEFT_X, -1.0), "project analog bindings round-trip as event dictionaries")
	_expect(is_equal_approx(bindings.get_steering_deadzone(), 0.31) and is_equal_approx(bindings.get_sail_deadzone(), 0.42), "paired deadzones round-trip")

	# A file saved before Pump and Photo mode joined the catalog keeps every
	# remap; the new actions take their defaults, minus keys the player has
	# since given to another action.
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_save_path))
	saved.bindings.erase("pump")
	saved.bindings.erase("photo_mode")
	var pump_default: InputEvent = null
	for event in InputMap.action_get_events("pump"):
		if event is InputEventKey:
			pump_default = event
	(saved.bindings.boost as Array).append({"type": "key", "physical_keycode": (pump_default as InputEventKey).physical_keycode})
	_write(JSON.stringify(saved))
	bindings.reset_to_defaults()
	_expect(bindings.load_bindings(), "a file from before newer actions still loads")
	_expect(_has_key(InputMap.action_get_events("jump"), KEY_K), "older files keep their remaps")
	_expect(not InputMap.action_get_events("photo_mode").is_empty(), "an action missing from an older file takes its defaults")
	_expect(not _has_key(InputMap.action_get_events("pump"), (pump_default as InputEventKey).physical_keycode) and not InputMap.action_get_events("pump").is_empty(), "a default the player gave another action stays theirs")
	# With every default taken, the new action still gets bindings, so the next
	# save stays loadable.
	for event in InputMap.action_get_events("pump"):
		if event is InputEventJoypadButton:
			(saved.bindings.jump as Array).append({"type": "joypad_button", "button_index": (event as InputEventJoypadButton).button_index})
	_write(JSON.stringify(saved))
	bindings.reset_to_defaults()
	_expect(bindings.load_bindings() and not InputMap.action_get_events("pump").is_empty(), "an action whose defaults are all taken is not left unbound")
	_expect(bindings.save_bindings() and bindings.load_bindings(), "a file saved after that migration loads again")
	# A file saved while the unread Interact action existed (G, pad B) still
	# loads with its remaps, and the next save drops Interact.
	var with_interact: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(_save_path))
	with_interact.bindings.interact = [{"type": "key", "physical_keycode": KEY_G, "keycode": 0, "location": 0}, {"type": "joypad_button", "button_index": JOY_BUTTON_B}]
	_write(JSON.stringify(with_interact))
	bindings.reset_to_defaults()
	_expect(bindings.load_bindings() and _has_key(InputMap.action_get_events("jump"), KEY_K), "a file that still names Interact loads with its remaps")
	_expect(bindings.save_bindings() and not (JSON.parse_string(FileAccess.get_file_as_string(_save_path)).bindings as Dictionary).has("interact"), "the next save drops Interact")

	_write("{ definitely not json")
	_expect(not bindings.load_bindings(), "corrupt JSON is rejected safely")
	_expect(bindings.snapshot().actions == project_defaults.actions, "corrupt JSON restores curated project defaults")
	_expect(FileAccess.get_file_as_string(bindings.rejected_path()) == "{ definitely not json", "a rejected file is kept aside before defaults can overwrite it")
	_write(JSON.stringify({"schema_version": InputBindingsScript.SCHEMA_VERSION + 1, "bindings": {}}))
	_expect(not bindings.load_bindings(), "future schema is rejected safely")
	_expect(bindings.snapshot().actions == project_defaults.actions, "future schema keeps curated project defaults")
	# A wrong-typed value is rejected like any unreadable file, with no script error.
	var remapped_jump := InputEventKey.new()
	remapped_jump.physical_keycode = KEY_K
	for wrong: Variant in [[1], {"value": 1}, "1", null]:
		var documents := {
			"schema_version": {"schema_version": wrong, "steering_deadzone": 0.2, "sail_deadzone": 0.2, "bindings": {}},
			"event type": {"schema_version": 1, "steering_deadzone": 0.2, "sail_deadzone": 0.2, "bindings": {"jump": [{"type": wrong, "physical_keycode": KEY_K}]}},
			"key code": {"schema_version": 1, "steering_deadzone": 0.2, "sail_deadzone": 0.2, "bindings": {"jump": [{"type": "key", "physical_keycode": wrong}]}},
		}
		for field: String in documents:
			bindings.apply_binding("jump", remapped_jump)
			_write(JSON.stringify(documents[field]))
			_expect(not bindings.load_bindings() and bindings.snapshot().actions == project_defaults.actions, "a bindings file with its %s as %s recovers to the defaults" % [field, type_string(typeof(wrong))])
	_cleanup()
	var remap := InputEventKey.new()
	remap.physical_keycode = KEY_K
	bindings.apply_binding("jump", remap)
	_expect(not bindings.load_bindings(), "missing file is safe")
	_expect(bindings.snapshot().actions == project_defaults.actions, "missing file restores curated project defaults")


func _test_prompt_facts(bindings) -> void:
	bindings.reset_to_defaults()
	for pair in [[JOY_BUTTON_DPAD_UP, "DPAD ↑"], [JOY_BUTTON_DPAD_DOWN, "DPAD ↓"], [JOY_BUTTON_GUIDE, "GUIDE"]]:
		var button := InputEventJoypadButton.new()
		button.button_index = int(pair[0])
		_expect(bindings.apply_binding("jump", button), "accept prompt test button")
		var prompts := InputBindingsScript.prompt_snapshot()
		_expect(prompts.actions.jump.gamepad == [pair[1]], "Controls recognizes controller button")
		_expect(InputBindingsScript.primary_prompt("jump", "controller", "missing") == pair[1], "gameplay shares controller naming")
		prompts.actions.jump.gamepad.clear()
		_expect(InputBindingsScript.primary_prompt("jump", "controller", "missing") == pair[1], "prompt facts are detached")
	var logical := InputEventKey.new()
	logical.keycode = KEY_K
	_expect(bindings.apply_binding("jump", logical), "accept a logical-only key")
	_expect(InputBindingsScript.prompt_snapshot().actions.jump.keyboard_mouse == ["K"], "zero physical key falls back to logical key")
	_expect(InputBindingsScript.primary_prompt("jump", "keyboard_mouse", "missing") == "K", "gameplay shares logical key fallback")
	var second := InputEventKey.new()
	second.physical_keycode = KEY_L
	InputMap.action_add_event("jump", second)
	_expect(InputBindingsScript.prompt_snapshot().actions.jump.keyboard_mouse == ["K", "L"], "Controls retains all bindings in runtime order")
	_expect(InputBindingsScript.primary_prompt("jump", "keyboard_mouse", "missing") == "K", "gameplay uses the first binding")
	_expect(InputBindingsScript.primary_prompt("missing_action", "controller", "fallback") == "fallback", "missing binding uses caller fallback")
	var axis := InputEventJoypadMotion.new()
	axis.axis = JOY_AXIS_LEFT_Y
	axis.axis_value = -1.0
	_expect(bindings.apply_binding("steer_left", axis), "accept an axis prompt")
	_expect(InputBindingsScript.primary_prompt("steer_left", "controller", "missing") == "LEFT STICK ↑", "axis direction has the shared readable name")
	# The right stick's sideways axis orbits the view, so no other action can take it.
	var orbit_axis := InputEventJoypadMotion.new()
	orbit_axis.axis = JOY_AXIS_RIGHT_X
	orbit_axis.axis_value = 1.0
	_expect(not bindings.apply_binding("steer_right", orbit_axis) and InputBindingsScript.primary_prompt("camera_orbit_right", "controller", "missing") == "RIGHT STICK →", "the right stick's sideways axis belongs to the view orbit")
	_expect(InputBindingsScript.primary_prompt("camera_orbit_drag", "keyboard_mouse", "missing") == "RMB" and InputBindingsScript.primary_prompt("combat_fire", "keyboard_mouse", "missing") == "LMB", "orbit drags with the right mouse button and leaves the left to firing")
	bindings.reset_to_defaults()
	_expect(InputBindingsScript.primary_prompt("jump", "keyboard_mouse", "missing") == "SPACE", "reset prompts read current InputMap")


func _has_key(events: Array[InputEvent], physical_keycode: int) -> bool:
	for event in events:
		if event is InputEventKey and event.physical_keycode == physical_keycode:
			return true
	return false


func _has_joy_button(events: Array[InputEvent], button_index: int) -> bool:
	for event in events:
		if event is InputEventJoypadButton and event.button_index == button_index:
			return true
	return false


func _has_joy_axis(events: Array[InputEvent], axis: int, value: float) -> bool:
	for event in events:
		if event is InputEventJoypadMotion and event.axis == axis and is_equal_approx(event.axis_value, value):
			return true
	return false


func _write(contents: String) -> void:
	var file := FileAccess.open(_save_path, FileAccess.WRITE)
	if file == null:
		_failures.append("FAIL input_bindings_test: could not write fixture")
		return
	file.store_string(contents)
	file.close()


func _cleanup() -> void:
	for path in [_save_path, _save_path + ".rejected"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures.append("FAIL input_bindings_test: " + message)
