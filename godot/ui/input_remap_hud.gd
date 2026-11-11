class_name InputRemapHUD
extends CanvasLayer

## Presentation-only input settings overlay. The input owner supplies detached
## labels and applies every emitted intent; this HUD never reads or writes InputMap.

signal rebind_requested(action_id: String)
signal steering_deadzone_changed(value: float)
signal sail_deadzone_changed(value: float)
signal reset_requested()
signal close_requested()
## The shown capture ended without a binding (Cancel, Reset, Close or a new
## snapshot). The input owner stops listening for that action.
signal capture_cancelled(action_id: String)

const PauseScript := preload("res://core/pause.gd")
const InputBindingsScript := preload("res://core/input_bindings.gd")
const MODAL_ID := &"controls"
const ACTION_GROUPS := [
	{
		"title": "SAILING",
		"actions": [
			["steer_left", "Pivot board left"],
			["steer_right", "Pivot board right"],
			["sail_out", "Push sail away"],
			["sail_in", "Pull sail toward you"],
			["jump", "Jump / pop"],
			["boost", "Boost"],
			["pump", "Pump sail"],
			["reset_board", "Reset board"],
			["toggle_camera", "Chase / First Person"],
		],
	},
	{
		"title": "TRICKS",
		"actions": [
			["trick_grab_left", "Left grab"],
			["trick_grab_right", "Right grab"],
			["trick_signature", "Signature trick"],
		],
	},
	{
		"title": "COMBAT",
		"actions": [
			["combat_fire", "Fire"],
			["combat_reload", "Reload"],
			["cycle_weapon", "Cycle weapon"],
			["interact", "Interact"],
		],
	},
	{
		"title": "MENUS",
		"actions": [
			["toggle_settings", "Settings"],
			["toggle_customization", "Rider Lab"],
			["photo_mode", "Photo mode"],
		],
	},
]

var _root: Control
var _scroll: ScrollContainer
var _bindings_list: VBoxContainer
var _steering_deadzone: HSlider
var _sail_deadzone: HSlider
var _capture_panel: PanelContainer
var _capture_label: Label
var _cancel_capture_button: Button
var _reset_button: Button
var _reset_confirmation: HBoxContainer
var _confirm_reset_button: Button
var _cancel_reset_button: Button
var _close_button: Button
var _rebind_buttons: Dictionary = {}
var _binding_buttons: Array[Button] = []
var _interface_built := false
var _has_snapshot := false
var _rendering_snapshot := false
var _capturing_action_id := ""


func _ready() -> void:
	layer = 45
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_interface()
	visible = _has_snapshot


## Both entry points intentionally accept the same detached presentation model.
func apply_snapshot(snapshot: Dictionary) -> void:
	show_bindings(snapshot)


func show_bindings(snapshot: Dictionary) -> void:
	var detached: Dictionary = snapshot.duplicate(true)
	_ensure_interface()
	_render_snapshot(detached)
	cancel_capture()
	_disarm_reset()
	_has_snapshot = true
	var pause := PauseScript.of(self)
	if pause != null:
		pause.open_modal(MODAL_ID, _on_close_pressed)
	visible = true
	if is_inside_tree():
		_close_button.call_deferred("grab_focus")


## Marks an action as waiting for external capture. Input collection remains the
## caller's responsibility; passing an empty id exits capture state.
func set_capture_state(action_id: String = "") -> void:
	if action_id.is_empty():
		cancel_capture()
		return
	_ensure_interface()
	if _capturing_action_id != action_id:
		_restore_rebind_button(_capturing_action_id)
	_capturing_action_id = action_id
	_capture_label.text = "press a key, button, stick, or trigger · %s · Esc / B cancels" % _action_title(action_id)
	_capture_panel.visible = true
	var button := _rebind_buttons.get(action_id) as Button
	if button != null:
		button.text = "Listening…"
		button.disabled = true
	# Nothing keeps focus while listening: the next key or button press is the
	# binding, so a focused Cancel would be bound rather than pressed.
	var focused := _capture_panel.get_viewport().gui_get_focus_owner() if is_inside_tree() else null
	if focused != null and is_ancestor_of(focused):
		focused.release_focus()


func show_capture_error(action_id: String, message: String) -> void:
	set_capture_state(action_id)
	_capture_label.text = "%s · %s" % [message, _action_title(action_id)]


func cancel_capture() -> void:
	var cancelled := _capturing_action_id
	_capturing_action_id = ""
	if _interface_built:
		_restore_rebind_button(cancelled)
		_capture_panel.visible = false
		# Keyboard and pad users carry on from the row they were changing.
		var button := _rebind_buttons.get(cancelled) as Button
		if button != null and is_inside_tree():
			_focus_if_shown.call_deferred(button)
	if not cancelled.is_empty():
		capture_cancelled.emit(cancelled)


func _focus_if_shown(control: Control) -> void:
	if is_instance_valid(control) and control.is_visible_in_tree() and control.get_viewport().gui_get_focus_owner() == null:
		control.grab_focus()


func _restore_rebind_button(action_id: String) -> void:
	var button := _rebind_buttons.get(action_id) as Button
	if button != null:
		button.text = "Change"
		button.disabled = false


func _ensure_interface() -> void:
	if _interface_built:
		return
	_interface_built = true
	_build_interface()


func _build_interface() -> void:
	_root = Control.new()
	_root.name = "InputRemapHUDRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var dimmer := ColorRect.new()
	dimmer.name = "InputRemapDimmer"
	dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dimmer.color = Color(0.008, 0.02, 0.035, 0.9)
	dimmer.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(dimmer)

	var safe_margin := MarginContainer.new()
	safe_margin.name = "InputRemapSafeMargin"
	safe_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		safe_margin.add_theme_constant_override(side, 32)
	_root.add_child(safe_margin)

	var panel := PanelContainer.new()
	panel.name = "InputRemapPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", _panel_style(Color("173044"), 0.99, 14, 20))
	safe_margin.add_child(panel)

	var layout := VBoxContainer.new()
	layout.name = "InputRemapLayout"
	layout.add_theme_constant_override("separation", 12)
	panel.add_child(layout)

	var header := HBoxContainer.new()
	header.name = "InputRemapHeader"
	header.add_theme_constant_override("separation", 18)
	layout.add_child(header)
	var header_copy := VBoxContainer.new()
	header_copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(header_copy)
	var title := Label.new()
	title.name = "InputRemapTitle"
	title.text = "CONTROLS"
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color("88ecff"))
	header_copy.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "Keyboard / mouse and gamepad bindings"
	subtitle.add_theme_color_override("font_color", Color("b9cbd1"))
	header_copy.add_child(subtitle)
	_close_button = Button.new()
	_close_button.name = "InputRemapClose"
	_close_button.text = "Close"
	_close_button.custom_minimum_size = Vector2(110.0, 44.0)
	_close_button.focus_mode = Control.FOCUS_ALL
	_close_button.pressed.connect(_on_close_pressed)
	header.add_child(_close_button)

	_capture_panel = PanelContainer.new()
	_capture_panel.name = "CaptureState"
	_capture_panel.visible = false
	_capture_panel.add_theme_stylebox_override("panel", _panel_style(Color("1b4352"), 1.0, 8, 10))
	layout.add_child(_capture_panel)
	var capture_row := HBoxContainer.new()
	capture_row.add_theme_constant_override("separation", 12)
	_capture_panel.add_child(capture_row)
	_capture_label = Label.new()
	_capture_label.name = "CapturePrompt"
	_capture_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_capture_label.add_theme_font_size_override("font_size", 18)
	_capture_label.add_theme_color_override("font_color", Color("f6ce73"))
	capture_row.add_child(_capture_label)
	_cancel_capture_button = Button.new()
	_cancel_capture_button.name = "CancelCapture"
	_cancel_capture_button.text = "Cancel"
	_cancel_capture_button.focus_mode = Control.FOCUS_ALL
	_cancel_capture_button.pressed.connect(cancel_capture)
	capture_row.add_child(_cancel_capture_button)

	_scroll = ScrollContainer.new()
	_scroll.name = "InputRemapScroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.focus_mode = Control.FOCUS_ALL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.custom_minimum_size = Vector2(0.0, 390.0)
	layout.add_child(_scroll)
	var body_margin := MarginContainer.new()
	body_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_margin.add_theme_constant_override("margin_right", 12)
	_scroll.add_child(body_margin)
	_bindings_list = VBoxContainer.new()
	_bindings_list.name = "InputBindingsList"
	_bindings_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bindings_list.add_theme_constant_override("separation", 8)
	body_margin.add_child(_bindings_list)
	_build_binding_rows()
	_build_deadzone_controls()

	var footer := HBoxContainer.new()
	footer.name = "InputRemapActions"
	footer.alignment = BoxContainer.ALIGNMENT_END
	footer.add_theme_constant_override("separation", 10)
	layout.add_child(footer)
	_reset_button = Button.new()
	_reset_button.name = "ResetBindings"
	_reset_button.text = "Reset to defaults"
	_reset_button.custom_minimum_size = Vector2(170.0, 44.0)
	_reset_button.focus_mode = Control.FOCUS_ALL
	_reset_button.pressed.connect(_arm_reset)
	footer.add_child(_reset_button)

	_reset_confirmation = HBoxContainer.new()
	_reset_confirmation.name = "ResetBindingsConfirmation"
	_reset_confirmation.visible = false
	_reset_confirmation.alignment = BoxContainer.ALIGNMENT_END
	_reset_confirmation.add_theme_constant_override("separation", 10)
	layout.add_child(_reset_confirmation)
	var reset_warning := Label.new()
	reset_warning.name = "ResetBindingsWarning"
	reset_warning.text = "Restore every binding and dead zone to its default?"
	reset_warning.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	reset_warning.add_theme_color_override("font_color", Color("f6ce73"))
	_reset_confirmation.add_child(reset_warning)
	_cancel_reset_button = Button.new()
	_cancel_reset_button.name = "CancelBindingsReset"
	_cancel_reset_button.text = "Keep changes"
	_cancel_reset_button.focus_mode = Control.FOCUS_ALL
	_cancel_reset_button.pressed.connect(_disarm_reset)
	_reset_confirmation.add_child(_cancel_reset_button)
	_confirm_reset_button = Button.new()
	_confirm_reset_button.name = "ConfirmBindingsReset"
	_confirm_reset_button.text = "Confirm reset"
	_confirm_reset_button.focus_mode = Control.FOCUS_ALL
	_confirm_reset_button.pressed.connect(_confirm_reset)
	_reset_confirmation.add_child(_confirm_reset_button)

	_close_button.focus_neighbor_bottom = _scroll.get_path()
	_scroll.focus_neighbor_top = _close_button.get_path()
	_scroll.focus_neighbor_bottom = _reset_button.get_path()
	_reset_button.focus_neighbor_top = _scroll.get_path()
	_wire_focus_navigation()


func _build_binding_rows() -> void:
	for group_value in ACTION_GROUPS:
		var group := group_value as Dictionary
		var group_title := Label.new()
		group_title.name = "Group_%s" % _node_key(str(group.title))
		group_title.text = str(group.title)
		group_title.add_theme_font_size_override("font_size", 15)
		group_title.add_theme_color_override("font_color", Color("88ecff"))
		_bindings_list.add_child(group_title)
		for action_value in group.actions:
			var action := action_value as Array
			_build_binding_row(str(action[0]), str(action[1]))


func _build_binding_row(action_id: String, title: String) -> void:
	var key := _node_key(action_id)
	var row := PanelContainer.new()
	row.name = "Binding_%s_Row" % key
	row.add_theme_stylebox_override("panel", _panel_style(Color("102536"), 0.96, 7, 9))
	_bindings_list.add_child(row)
	var columns := GridContainer.new()
	columns.columns = 4
	columns.add_theme_constant_override("h_separation", 14)
	row.add_child(columns)
	var action_label := Label.new()
	action_label.name = "Binding_%s_Action" % key
	action_label.text = title
	action_label.custom_minimum_size = Vector2(210.0, 0.0)
	action_label.add_theme_color_override("font_color", Color("d8f8ff"))
	columns.add_child(action_label)
	var keyboard := Label.new()
	keyboard.name = "Binding_%s_KeyboardMouse" % key
	keyboard.text = "—"
	keyboard.custom_minimum_size = Vector2(300.0, 0.0)
	keyboard.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	keyboard.tooltip_text = "Keyboard / mouse"
	columns.add_child(keyboard)
	var gamepad := Label.new()
	gamepad.name = "Binding_%s_Gamepad" % key
	gamepad.text = "—"
	gamepad.custom_minimum_size = Vector2(260.0, 0.0)
	gamepad.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	gamepad.tooltip_text = "Gamepad"
	columns.add_child(gamepad)
	var change := Button.new()
	change.name = "Rebind_%s" % key
	change.text = "Change"
	change.custom_minimum_size = Vector2(110.0, 38.0)
	change.focus_mode = Control.FOCUS_ALL
	change.pressed.connect(_on_rebind_pressed.bind(action_id))
	columns.add_child(change)
	_rebind_buttons[action_id] = change
	_binding_buttons.append(change)


func _build_deadzone_controls() -> void:
	var heading := Label.new()
	heading.name = "DeadzonesTitle"
	heading.text = "ANALOG DEAD ZONES"
	heading.add_theme_font_size_override("font_size", 15)
	heading.add_theme_color_override("font_color", Color("88ecff"))
	_bindings_list.add_child(heading)
	_steering_deadzone = _make_deadzone_row("SteeringDeadzone", "Steering", _on_steering_deadzone_changed)
	_sail_deadzone = _make_deadzone_row("SailDeadzone", "Sail trim", _on_sail_deadzone_changed)


func _make_deadzone_row(node_name: String, title: String, callback: Callable) -> HSlider:
	var row := HBoxContainer.new()
	row.name = "%s_Row" % node_name
	row.add_theme_constant_override("separation", 14)
	_bindings_list.add_child(row)
	var label := Label.new()
	label.text = title
	label.custom_minimum_size = Vector2(210.0, 0.0)
	row.add_child(label)
	var slider := HSlider.new()
	slider.name = node_name
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size = Vector2(320.0, 38.0)
	slider.min_value = 0.05
	slider.max_value = 0.80
	slider.step = 0.01
	slider.value = 0.2
	slider.focus_mode = Control.FOCUS_ALL
	slider.value_changed.connect(callback)
	row.add_child(slider)
	var value_label := Label.new()
	value_label.name = "%s_Value" % node_name
	value_label.custom_minimum_size = Vector2(54.0, 0.0)
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.text = "20%"
	row.add_child(value_label)
	return slider


func _wire_focus_navigation() -> void:
	var chain: Array[Control] = [_close_button]
	for button in _binding_buttons:
		chain.append(button)
	chain.append(_steering_deadzone)
	chain.append(_sail_deadzone)
	chain.append(_reset_button)
	for index in chain.size():
		if index > 0:
			chain[index].focus_neighbor_top = chain[index - 1].get_path()
		if index + 1 < chain.size():
			chain[index].focus_neighbor_bottom = chain[index + 1].get_path()


func _render_snapshot(snapshot: Dictionary) -> void:
	_rendering_snapshot = true
	for group_value in ACTION_GROUPS:
		var group := group_value as Dictionary
		for action_value in group.actions:
			var action := action_value as Array
			var action_id := str(action[0])
			var entry: Variant = _action_entry(snapshot, action_id)
			var keyboard_text := _binding_from_entry(entry, ["keyboard_mouse", "keyboard/mouse", "keyboard", "kbm", "mouse"])
			var gamepad_text := _binding_from_entry(entry, ["gamepad", "controller", "joypad"])
			var key := _node_key(action_id)
			(_root.find_child("Binding_%s_KeyboardMouse" % key, true, false) as Label).text = keyboard_text
			(_root.find_child("Binding_%s_Gamepad" % key, true, false) as Label).text = gamepad_text
	_steering_deadzone.value = _deadzone(snapshot, ["steering_deadzone", "steer_deadzone", "steering"], 0.2)
	_sail_deadzone.value = _deadzone(snapshot, ["sail_deadzone", "sail_trim_deadzone", "sail_trim", "sail"], 0.2)
	_update_deadzone_label(_steering_deadzone)
	_update_deadzone_label(_sail_deadzone)
	_scroll.scroll_vertical = 0
	_rendering_snapshot = false


func _action_entry(snapshot: Dictionary, action_id: String) -> Variant:
	for container_key in ["bindings", "actions"]:
		var container: Variant = snapshot.get(container_key, null)
		if container is Dictionary and (container as Dictionary).has(action_id):
			return (container as Dictionary).get(action_id)
		if container is Array:
			for value in container:
				if value is Dictionary:
					var candidate := value as Dictionary
					if str(candidate.get("action_id", candidate.get("id", candidate.get("action", "")))) == action_id:
						return candidate
	return snapshot.get(action_id, {})


func _binding_from_entry(entry: Variant, keys: Array) -> String:
	if entry is Dictionary:
		var data := entry as Dictionary
		var nested: Variant = data.get("bindings", data)
		if nested is Dictionary:
			for key in keys:
				if (nested as Dictionary).has(key):
					return _binding_text((nested as Dictionary).get(key))
		if keys.has("keyboard_mouse") and data.has("label"):
			return _binding_text(data.get("label"))
	elif keys.has("keyboard_mouse"):
		return _binding_text(entry)
	return "—"


func _binding_text(value: Variant) -> String:
	if value == null:
		return "—"
	if value is Array:
		var labels: Array[String] = []
		for item in value:
			var label := _binding_text(item)
			if label != "—" and not label.is_empty():
				labels.append(label)
		return "—" if labels.is_empty() else " / ".join(labels)
	if value is Dictionary:
		var data := value as Dictionary
		for key in ["label", "display", "text", "name"]:
			if data.has(key):
				return _binding_text(data.get(key))
		if data.has("events"):
			return _binding_text(data.get("events"))
		return "—"
	if value is Object and (value as Object).has_method("as_text"):
		return str((value as Object).call("as_text"))
	var text := str(value).strip_edges()
	return "—" if text.is_empty() else text


func _deadzone(snapshot: Dictionary, keys: Array, fallback: float) -> float:
	var sources: Array[Dictionary] = [snapshot]
	for container_key in ["deadzones", "dead_zones"]:
		var nested: Variant = snapshot.get(container_key, null)
		if nested is Dictionary:
			sources.append(nested as Dictionary)
	for source in sources:
		for key in keys:
			var value: Variant = source.get(key, null)
			if value is int or value is float:
				return clampf(float(value), InputBindingsScript.MIN_DEADZONE, InputBindingsScript.MAX_DEADZONE)
	return fallback


func _on_rebind_pressed(action_id: String) -> void:
	rebind_requested.emit(action_id)


func _on_steering_deadzone_changed(value: float) -> void:
	_update_deadzone_label(_steering_deadzone)
	if not _rendering_snapshot:
		steering_deadzone_changed.emit(value)


func _on_sail_deadzone_changed(value: float) -> void:
	_update_deadzone_label(_sail_deadzone)
	if not _rendering_snapshot:
		sail_deadzone_changed.emit(value)


func _update_deadzone_label(slider: HSlider) -> void:
	if slider == null:
		return
	var label := slider.get_parent().get_node_or_null("%s_Value" % slider.name) as Label
	if label != null:
		label.text = "%d%%" % roundi(slider.value * 100.0)


func _arm_reset() -> void:
	cancel_capture()
	_reset_button.visible = false
	_reset_confirmation.visible = true
	if is_inside_tree():
		_confirm_reset_button.call_deferred("grab_focus")


func _disarm_reset() -> void:
	if not _interface_built:
		return
	_reset_button.visible = true
	_reset_confirmation.visible = false
	if is_inside_tree() and visible:
		_reset_button.call_deferred("grab_focus")


func _confirm_reset() -> void:
	if not _reset_confirmation.visible:
		return
	_disarm_reset()
	reset_requested.emit()


func _on_close_pressed() -> void:
	cancel_capture()
	_disarm_reset()
	visible = false
	var pause := PauseScript.of(self)
	if pause != null:
		pause.close_modal(MODAL_ID)
	close_requested.emit()


func _action_title(action_id: String) -> String:
	for group_value in ACTION_GROUPS:
		var group := group_value as Dictionary
		for action_value in group.actions:
			var action := action_value as Array
			if str(action[0]) == action_id:
				return str(action[1])
	return action_id.replace("_", " ").capitalize()


func _node_key(value: String) -> String:
	return value.to_lower().replace("-", "_").replace(" ", "_")


func _panel_style(color: Color, alpha: float, radius: int, margin: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(color.r, color.g, color.b, alpha)
	style.corner_radius_top_left = radius
	style.corner_radius_top_right = radius
	style.corner_radius_bottom_left = radius
	style.corner_radius_bottom_right = radius
	style.content_margin_left = margin
	style.content_margin_top = margin
	style.content_margin_right = margin
	style.content_margin_bottom = margin
	return style
