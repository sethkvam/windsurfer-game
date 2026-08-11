class_name GameHUD
extends CanvasLayer

## Responsive telemetry and settings shell. The simulation only publishes data;
## this layer formats it and owns no gameplay state.

const WindCompassControl := preload("res://ui/wind_compass.gd")

var _player: Node
var _world: Node
var _style_director: Node
var _telemetry_labels: Dictionary = {}
var _settings_panel: PanelContainer
var _settings_title: Label
var _art_button: Button
var _graphics_button: Button
var _realism_button: Button
var _reduced_motion_button: Button
var _readability_button: Button
var _realism_help: Label
var _style_chip: Label
var _compass: WindCompass
var _compass_label: Label
var _high_readability := true
var _latest_telemetry: Dictionary = {}
var _interface_theme: Theme
var _settings_owns_pause := false

func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_interface()
	var events := _events()
	if events != null and not events.telemetry_updated.is_connected(_on_telemetry):
		events.telemetry_updated.connect(_on_telemetry)
	if events != null and not events.style_applied.is_connected(_on_style_applied):
		events.style_applied.connect(_on_style_applied)
	var settings := _settings()
	if settings != null and not settings.settings_changed.is_connected(_on_settings_changed):
		settings.settings_changed.connect(_on_settings_changed)
	if settings != null:
		_on_settings_changed(settings.snapshot())

func configure(player: Node, world: Node, style_director: Node) -> void:
	_player = player
	_world = world
	_style_director = style_director
	if is_instance_valid(_style_director) and is_instance_valid(_player) and _style_director.has_method("register_presentation_root"):
		_style_director.call("register_presentation_root", _player)

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_settings"):
		_set_settings_visible(not _settings_panel.visible)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("cycle_art_style"):
		_cycle_art()
	elif event.is_action_pressed("cycle_graphics"):
		_cycle_graphics()
	elif event.is_action_pressed("cycle_realism"):
		_cycle_realism()

func _build_interface() -> void:
	_interface_theme = _make_theme()
	var safe_area := Control.new()
	safe_area.name = "SafeArea"
	safe_area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	safe_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe_area.theme = _interface_theme
	add_child(safe_area)

	var telemetry_panel := _make_panel()
	telemetry_panel.name = "TelemetryPanel"
	telemetry_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	telemetry_panel.position = Vector2(20.0, 20.0)
	telemetry_panel.custom_minimum_size = Vector2(318.0, 0.0)
	safe_area.add_child(telemetry_panel)
	var telemetry_box := VBoxContainer.new()
	telemetry_box.add_theme_constant_override("separation", 4)
	telemetry_panel.add_child(telemetry_box)
	var title := Label.new()
	title.text = "WINDFALL  /  LIVE"
	title.add_theme_color_override("font_color", Color("#88ecff"))
	title.add_theme_font_size_override("font_size", 14)
	telemetry_box.add_child(title)
	for item in [
		["speed", "BOARD SPEED", "0.0 kn"],
		["wind", "TRUE WIND", "0.0 kn"],
		["apparent", "APPARENT WIND", "0.0 kn"],
		["trim", "SAIL TRIM", "0 %"],
		["drive", "SAIL DRIVE", "0 N"],
		["heel", "HEEL", "0.0 deg"],
		["flow", "FLOW / PLANING", "displacement"],
		["point", "POINT OF SAIL", "—"],
		["maneuver", "TACK / MANEUVER", "—"],
	]:
		_add_telemetry_row(telemetry_box, item[0], item[1], item[2])

	var compass_panel := _make_panel()
	compass_panel.name = "WindCompassPanel"
	compass_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	compass_panel.position = Vector2(-244.0, 20.0)
	compass_panel.custom_minimum_size = Vector2(224.0, 206.0)
	safe_area.add_child(compass_panel)
	var compass_box := VBoxContainer.new()
	compass_box.alignment = BoxContainer.ALIGNMENT_CENTER
	compass_panel.add_child(compass_box)
	_compass_label = Label.new()
	_compass_label.name = "WindStateLabel"
	_compass_label.text = "CALM  /  NO WIND"
	_compass_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_compass_label.add_theme_font_size_override("font_size", 12)
	compass_box.add_child(_compass_label)
	_compass = WindCompassControl.new()
	_compass.name = "WindCompass"
	_compass.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	compass_box.add_child(_compass)

	_style_chip = Label.new()
	_style_chip.name = "StyleChip"
	_style_chip.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_style_chip.position = Vector2(-180.0, 20.0)
	_style_chip.size = Vector2(360.0, 38.0)
	_style_chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_chip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_style_chip.add_theme_stylebox_override("normal", _panel_style(Color(0.02, 0.04, 0.07, 0.82), 14))
	safe_area.add_child(_style_chip)

	var onboarding := _make_panel()
	onboarding.name = "Onboarding"
	onboarding.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	onboarding.position = Vector2(20.0, -132.0)
	onboarding.custom_minimum_size = Vector2(700.0, 112.0)
	safe_area.add_child(onboarding)
	var onboarding_box := VBoxContainer.new()
	onboarding.add_child(onboarding_box)
	var control_line := Label.new()
	control_line.text = "A / D  rail pressure     W / S  sheet in / ease     SPACE  jump     SHIFT  boost"
	onboarding_box.add_child(control_line)
	var option_line := Label.new()
	option_line.text = "Carve through the wind to tack; bear away through dead downwind to gybe.  R  reset"
	option_line.add_theme_color_override("font_color", Color("#93dce8"))
	onboarding_box.add_child(option_line)
	var settings_line := Label.new()
	settings_line.text = "1  art style     2  graphics     3  sailing realism     ESC  settings"
	settings_line.add_theme_color_override("font_color", Color("#93dce8"))
	onboarding_box.add_child(settings_line)

	_build_settings_panel(safe_area)

func _build_settings_panel(parent: Control) -> void:
	_settings_panel = _make_panel()
	_settings_panel.name = "SettingsPanel"
	_settings_panel.set_anchors_preset(Control.PRESET_CENTER)
	_settings_panel.position = Vector2(-275.0, -294.0)
	_settings_panel.custom_minimum_size = Vector2(550.0, 588.0)
	_settings_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_settings_panel.visible = false
	parent.add_child(_settings_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	_settings_panel.add_child(column)
	_settings_title = Label.new()
	_settings_title.text = "SETTINGS  /  ESC TO CLOSE"
	_settings_title.add_theme_font_size_override("font_size", 22)
	_settings_title.add_theme_color_override("font_color", Color("#8eeaff"))
	column.add_child(_settings_title)
	var rule := HSeparator.new()
	column.add_child(rule)
	_art_button = _option_button(column, "Art style", _cycle_art)
	var art_help := _help_label("Coastal Ink is graphic and calligraphic; Natural Realism is restrained and atmospheric; Stormglass is cinematic, violet, and high contrast.")
	column.add_child(art_help)
	_graphics_button = _option_button(column, "Graphics", _cycle_graphics)
	var graphics_help := _help_label("Changes particles, shadows, and presentation effects only. It never changes wind or board physics.")
	column.add_child(graphics_help)
	_realism_button = _option_button(column, "Sailing realism", _cycle_realism)
	_realism_help = _help_label("")
	column.add_child(_realism_help)
	_reduced_motion_button = _option_button(column, "Reduced motion", _toggle_reduced_motion)
	var motion_help := _help_label("Reduces camera and interface motion while preserving readable wind feedback.")
	column.add_child(motion_help)
	_readability_button = _option_button(column, "High readability", _toggle_readability)
	var readability_help := _help_label("Larger type, opaque telemetry backing, and redundant labels keep information legible without relying on color alone.")
	column.add_child(readability_help)
	var close := Button.new()
	close.text = "Resume sailing"
	close.pressed.connect(func() -> void: _set_settings_visible(false))
	column.add_child(close)

func _make_theme() -> Theme:
	var result := Theme.new()
	result.default_font_size = 17
	result.set_color("font_color", "Label", Color("#f3fbff"))
	result.set_color("font_color", "Button", Color("#f3fbff"))
	result.set_stylebox("normal", "Button", _panel_style(Color(0.06, 0.11, 0.16, 0.96), 9))
	result.set_stylebox("hover", "Button", _panel_style(Color(0.09, 0.25, 0.31, 1.0), 9))
	result.set_stylebox("pressed", "Button", _panel_style(Color(0.12, 0.38, 0.43, 1.0), 9))
	return result

func _make_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style(Color(0.015, 0.035, 0.06, 0.88), 14))
	return panel

func _panel_style(color: Color, radius: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = Color(0.34, 0.75, 0.82, 0.34)
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.content_margin_left = 16.0
	style.content_margin_right = 16.0
	style.content_margin_top = 12.0
	style.content_margin_bottom = 12.0
	return style

func _add_telemetry_row(parent: VBoxContainer, key: String, caption: String, initial: String) -> void:
	var row := HBoxContainer.new()
	parent.add_child(row)
	var name_label := Label.new()
	name_label.text = caption
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.add_theme_font_size_override("font_size", 13)
	name_label.add_theme_color_override("font_color", Color("#a7bdc5"))
	row.add_child(name_label)
	var value_label := Label.new()
	value_label.text = initial
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.custom_minimum_size.x = 130.0
	row.add_child(value_label)
	_telemetry_labels[key] = value_label

func _option_button(parent: VBoxContainer, caption: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

func _help_label(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Color("#b9cbd1"))
	return label

func _on_telemetry(data: Dictionary) -> void:
	_latest_telemetry = data
	var speed := _number(data, ["speed_mps", "board_speed_mps", "speed"])
	var wind := _number(data, ["true_wind_mps", "wind_speed_mps", "wind_speed"])
	var apparent := _number(data, ["apparent_wind_mps", "apparent_wind_speed_mps", "apparent_wind_speed"])
	var trim := _number(data, ["sail_trim", "trim", "trim_ratio"])
	var trim_degrees := _number(data, ["sail_trim_degrees"])
	var drive := _number(data, ["drive_force_n", "sail_drive_n", "drive"])
	var heel := _number(data, ["heel_degrees", "heel_deg", "heel"])
	var flow := _number(data, ["flow", "planing_factor", "planing_ratio", "flow_ratio"])
	var gust := _number(data, ["gust_factor", "gust", "gust_strength"])
	_set_telemetry("speed", "%.1f kn" % (speed * 1.94384))
	_set_telemetry("wind", "calm" if wind < WindCompass.CALM_THRESHOLD_MPS else "%.1f kn" % (wind * 1.94384))
	_set_telemetry("apparent", "%.1f kn" % (apparent * 1.94384))
	if data.has("sail_trim_degrees"):
		_set_telemetry("trim", "%.0f deg" % trim_degrees)
	else:
		_set_telemetry("trim", "%d %%" % roundi(clampf(trim, 0.0, 1.0) * 100.0))
	_set_telemetry("drive", "%d N" % roundi(drive))
	_set_telemetry("heel", "%.1f deg" % heel)
	var flow_text := "planing  %d %%" % roundi(clampf(flow, 0.0, 1.0) * 100.0) if flow >= 0.5 else "displacement"
	_set_telemetry("flow", flow_text)
	_set_telemetry("maneuver", str(data.get("maneuver", data.get("tack", "—"))))
	var point_of_sail := str(_first(data, ["point_of_sail", "sailing_point", "point"], ""))
	var true_vector: Variant = _first(data, ["true_wind_vector", "wind_vector", "wind_velocity"], Vector3.ZERO)
	var apparent_vector: Variant = _first(data, ["apparent_wind_vector", "apparent_wind_velocity"], Vector3.ZERO)
	var heading := _number(data, ["heading_radians", "heading", "yaw"])
	if data.has("heading_degrees"):
		heading = deg_to_rad(float(data.heading_degrees))
	var board_forward := Vector3(-sin(heading), 0.0, -cos(heading))
	if apparent_vector is Vector3 and (apparent_vector as Vector3).length_squared() < 0.001 and true_vector is Vector3:
		apparent_vector = (true_vector as Vector3) - board_forward * speed
	if point_of_sail.is_empty() and true_vector is Vector3:
		point_of_sail = _derive_point_of_sail(board_forward, true_vector as Vector3)
	_set_telemetry("point", point_of_sail if not point_of_sail.is_empty() else "—")
	_update_wind_state(wind, true_vector, gust)
	_compass.set_wind(true_vector, apparent_vector, heading, gust)

func _update_wind_state(speed_mps: float, wind_vector: Variant, gust: float) -> void:
	if _compass_label == null:
		return
	if speed_mps < WindCompass.CALM_THRESHOLD_MPS:
		_compass_label.text = "CALM  /  NO WIND"
		_compass_label.add_theme_color_override("font_color", Color("#8da3aa"))
		return
	var state := "GUST" if gust >= 0.65 else "WIND"
	_compass_label.text = "%s  %.1f kn  •  FROM %s" % [
		state,
		speed_mps * 1.94384,
		_wind_from_cardinal(wind_vector),
	]
	_compass_label.add_theme_color_override("font_color", Color("#a7f4ff") if state == "GUST" else Color("#d5f8ff"))

func _wind_from_cardinal(wind_vector: Variant) -> String:
	if not (wind_vector is Vector3):
		return "—"
	var velocity := wind_vector as Vector3
	var source := -Vector2(velocity.x, velocity.z)
	if source.length_squared() < 0.001:
		return "—"
	var angle := wrapf(atan2(source.x, -source.y), 0.0, TAU)
	var names: Array[String] = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	return names[wrapi(roundi(angle / (TAU / 8.0)), 0, names.size())]

func _derive_point_of_sail(board_forward: Vector3, wind_velocity: Vector3) -> String:
	if wind_velocity.length_squared() < 0.001:
		return "—"
	var incoming := -wind_velocity.normalized()
	var angle := rad_to_deg(absf(board_forward.signed_angle_to(incoming, Vector3.UP)))
	if angle < 35.0:
		return "no-go / luffing"
	if angle < 60.0:
		return "close-hauled"
	if angle < 112.0:
		return "beam reach"
	if angle < 155.0:
		return "broad reach"
	return "running"

func _number(data: Dictionary, keys: Array[String]) -> float:
	var value: Variant = _first(data, keys, 0.0)
	if value is float or value is int:
		return float(value)
	return 0.0

func _first(data: Dictionary, keys: Array[String], fallback: Variant) -> Variant:
	for key in keys:
		if data.has(key):
			return data[key]
	return fallback

func _set_telemetry(key: String, value: String) -> void:
	if _telemetry_labels.has(key):
		(_telemetry_labels[key] as Label).text = value

func _on_settings_changed(snapshot: Dictionary) -> void:
	if _art_button == null:
		return
	_art_button.text = "Art style                                      %s   [1]" % snapshot.art_style_name
	_graphics_button.text = "Graphics                                    %s   [2]" % snapshot.graphics_quality_name
	_realism_button.text = "Sailing realism                         %s   [3]" % snapshot.sailing_realism_name
	_reduced_motion_button.text = "Reduced motion                                %s" % ("ON" if snapshot.reduced_motion else "OFF")
	_readability_button.text = "High readability                               %s" % ("ON" if _high_readability else "OFF")
	_style_chip.text = "%s  •  %s  •  %s sailing" % [snapshot.art_style_name, snapshot.graphics_quality_name, snapshot.sailing_realism_name]
	var explanations := [
		"Accessible: strong auto-trim and stability help, softer no-go response, gentler gusts.",
		"Balanced: moderate trim and stability help with credible apparent-wind handling.",
		"Simulation: manual trim, minimal stability help, full gust response and strict no-go behavior.",
	]
	_realism_help.text = explanations[clampi(int(snapshot.sailing_realism), 0, 2)]

func _on_style_applied(snapshot: Dictionary) -> void:
	_on_settings_changed(snapshot)

func _cycle_art() -> void:
	var settings := _settings()
	if settings != null:
		settings.set_art_style(int(settings.art_style) + 1)

func _cycle_graphics() -> void:
	var settings := _settings()
	if settings != null:
		settings.set_graphics_quality(int(settings.graphics_quality) + 1)

func _cycle_realism() -> void:
	var settings := _settings()
	if settings != null:
		settings.set_sailing_realism(int(settings.sailing_realism) + 1)

func _toggle_reduced_motion() -> void:
	var settings := _settings()
	if settings != null:
		settings.set_reduced_motion(not bool(settings.reduced_motion))

func _toggle_readability() -> void:
	_high_readability = not _high_readability
	_interface_theme.default_font_size = 17 if _high_readability else 15
	_compass.set_high_readability(_high_readability)
	var settings := _settings()
	if settings != null:
		_on_settings_changed(settings.snapshot())

func _set_settings_visible(enabled: bool) -> void:
	_settings_panel.visible = enabled
	_settings_owns_pause = enabled
	get_tree().paused = enabled
	if enabled:
		_art_button.grab_focus()
	else:
		_art_button.release_focus()

func _exit_tree() -> void:
	if _settings_owns_pause and get_tree() != null:
		get_tree().paused = false
		_settings_owns_pause = false

func _settings() -> Node:
	return get_node_or_null("/root/GameSettings")

func _events() -> Node:
	return get_node_or_null("/root/GameEvents")
