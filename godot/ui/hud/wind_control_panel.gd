extends "res://ui/hud/hud_panel.gd"

## Top-right wind compass and control map: where the wind comes from, what the
## sail is doing with it, and which keys (lit while held) change that.

const InputBindingsScript := preload("res://core/input_bindings.gd")
const WindCompassControl := preload("res://ui/wind_compass.gd")

const CONTROL_FALLBACKS := {
	"keyboard_mouse": {
		"sail_out": "W",
		"sail_in": "S",
		"steer_left": "A",
		"steer_right": "D",
		"toggle_camera": "V",
	},
	"controller": {
		"sail_out": "RIGHT STICK ↑",
		"sail_in": "RIGHT STICK ↓",
		"steer_left": "LEFT STICK ←",
		"steer_right": "LEFT STICK →",
		"toggle_camera": "RS",
	},
}

## Another sail's wind shadow this much slower names the air dirty.
const DIRTY_AIR_NOTICE := 0.06

## Embedded player-up wind compass control.
var compass: WindCompass
var _wind_label: Label
var _effect_label: Label
var _shift_label: Label
var _device := "keyboard_mouse"
var _key_labels: Dictionary = {}
var _key_states: Dictionary = {}

func _init() -> void:
	super()
	name = "WindCompassPanel"
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	position = Vector2(-328.0, 20.0)
	custom_minimum_size = Vector2(308.0, 0.0)
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 5)
	add_child(box)
	var title := caption_label("WIND + CONTROL MAP", 13, Color("#88ecff"))
	title.name = "WindControlMapTitle"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	_wind_label = Label.new()
	_wind_label.name = "WindStateLabel"
	_wind_label.text = "CALM  /  NO WIND"
	_wind_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_wind_label.add_theme_font_size_override("font_size", 12)
	box.add_child(_wind_label)
	compass = WindCompassControl.new()
	compass.name = "WindCompass"
	compass.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	box.add_child(compass)
	_shift_label = caption_label("", 13, WindCompass.LIFT_COLOR)
	_shift_label.name = "WindShiftLabel"
	_shift_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_shift_label.visible = false
	box.add_child(_shift_label)
	var legend := caption_label("CYAN WIND  •  MAGENTA APPARENT  •  GOLD RESULT", 10, Color("#a8bdc7"))
	legend.name = "WindControlLegend"
	legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(legend)
	_effect_label = caption_label("NO WIND → NO SAIL DRIVE", 12, Color("#f7e9a6"))
	_effect_label.name = "WindControlEffect"
	_effect_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_effect_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_effect_label)
	var controls := VBoxContainer.new()
	controls.name = "WindControlKeys"
	controls.add_theme_constant_override("separation", 3)
	box.add_child(controls)
	_add_control_hint(controls, "sail_out", "W", "PUSH SAIL AWAY")
	_add_control_hint(controls, "sail_in", "S", "PULL SAIL TOWARD YOU")
	_add_control_hint(controls, "steer_left", "A", "PIVOT BOARD LEFT")
	_add_control_hint(controls, "steer_right", "D", "PIVOT BOARD RIGHT")
	_add_control_hint(controls, "toggle_camera", "V", "CHASE / FIRST PERSON")

func _process(_delta: float) -> void:
	for action_id in _key_labels:
		var active := Input.is_action_pressed(action_id)
		if bool(_key_states.get(action_id, false)) == active:
			continue
		_key_states[action_id] = active
		var key := _key_labels[action_id] as Label
		key.add_theme_stylebox_override("normal", _key_style(active))
		key.add_theme_color_override("font_color", Color("#071116") if active else Color("#f3fbff"))

## Updates wind state, compass vectors, shift cues, and drive coaching from telemetry.
func show_telemetry(data: Dictionary) -> void:
	var wind := float(data.get("true_wind_mps", 0.0))
	var drive := float(data.get("drive_force_n", 0.0))
	var gust := float(data.get("gust_factor", 0.0))
	var yaw_moment := float(data.get("yaw_moment_nm", 0.0))
	var true_vector: Vector3 = data.get("true_wind_vector", Vector3.ZERO)
	var apparent_vector: Vector3 = data.get("apparent_wind_vector", Vector3.ZERO)
	_update_wind_state(wind, float(data.get("true_wind_knots", 0.0)), true_vector, gust, float(data.get("wind_shadow", 0.0)))
	compass.set_wind(true_vector, apparent_vector, float(data.get("heading_radians", 0.0)), gust)
	compass.set_control_state(float(data.get("sail_rotation_degrees", 0.0)), drive, yaw_moment)
	compass.set_shift(float(data.get("wind_shift_degrees", 0.0)), not str(data.get("wind_shift_pattern", "")).is_empty())
	_update_control_effect(wind, drive, yaw_moment, float(data.get("sail_spill", 0.0)))
	if bool(data.get("foil_board", false)):
		_coach_foil(bool(data.get("foiling", false)), float(data.get("foil_height", 0.0)), float(data.get("speed_mps", 0.0)))
	_update_shift_label(str(data.get("wind_shift_pattern", "")))

## Applies high-readability styling to the embedded wind compass.
func apply_settings(snapshot: Dictionary) -> void:
	compass.set_high_readability(bool(snapshot.get("high_readability", true)))

# Coaches ride height on a foil board in place of the drive line.
func _coach_foil(flying: bool, height: float, speed_mps: float) -> void:
	var lift := InputBindingsScript.primary_prompt("trick_grab_left", _device, "Q" if _device == "keyboard_mouse" else "LB")
	var press := InputBindingsScript.primary_prompt("trick_grab_right", _device, "E" if _device == "keyboard_mouse" else "RB")
	if not flying:
		if speed_mps > 3.0:
			_effect_label.text = "FOIL • HOLD %s TO LIFT THE NOSE AND FLY" % lift
		return
	if height > Hydrofoil.BREACH_HEIGHT_M * 0.8:
		_effect_label.text = "TOO HIGH • %s PRESSES THE NOSE DOWN" % press
	elif height < Hydrofoil.CRUISE_HEIGHT_M * 0.4:
		_effect_label.text = "SINKING • %s LIFTS THE NOSE" % lift
	else:
		_effect_label.text = "FLYING %.2f m • %s LIFT  •  %s PRESS" % [height, lift, press]

## Updates control hint badges for the active input device.
func refresh_prompts(device: String) -> void:
	_device = device
	var fallbacks: Dictionary = CONTROL_FALLBACKS[device]
	for action_id in _key_labels:
		(_key_labels[action_id] as Label).text = InputBindingsScript.primary_prompt(action_id, device, str(fallbacks[action_id]))

## Shows the wind panel during active sailing phases outside Warboard.
func set_activity_context(activity_id: String, phase: String, _tutorial_course_active: bool) -> void:
	visible = phase in ["countdown", "play"] and activity_id != "warboard"

func _add_control_hint(parent: VBoxContainer, action_id: String, fallback: String, description: String) -> void:
	var row := HBoxContainer.new()
	row.name = "WindControl_%s" % action_id
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var key := Label.new()
	key.name = "WindControl_%s_Key" % action_id
	key.text = fallback
	key.custom_minimum_size.x = 108.0
	key.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	key.add_theme_font_size_override("font_size", 11)
	key.add_theme_stylebox_override("normal", _key_style(false))
	row.add_child(key)
	var action := caption_label(description, 11, Color("#d5e7ec"))
	action.name = "WindControl_%s_Action" % action_id
	action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(action)
	_key_labels[action_id] = key
	_key_states[action_id] = false

func _key_style(active: bool) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color("#88ecff") if active else Color(0.06, 0.11, 0.16, 0.96)
	style.border_color = Color("#88ecff")
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.content_margin_left = 7.0
	style.content_margin_right = 7.0
	style.content_margin_top = 3.0
	style.content_margin_bottom = 3.0
	return style

func _update_wind_state(speed_mps: float, speed_knots: float, wind_vector: Vector3, gust: float, shadow: float) -> void:
	if speed_mps < WindCompass.CALM_THRESHOLD_MPS:
		_wind_label.text = "CALM  /  NO WIND"
		_wind_label.add_theme_color_override("font_color", Color("#8da3aa"))
		return
	if shadow >= DIRTY_AIR_NOTICE:
		_wind_label.text = "DIRTY AIR −%d%%  •  %.1f kn  •  FROM %s" % [roundi(shadow * 100.0), speed_knots, _wind_from_cardinal(wind_vector)]
		_wind_label.add_theme_color_override("font_color", Color("#ffc46b"))
		return
	var state := "GUST" if gust >= 0.65 else "WIND"
	_wind_label.text = "%s  %.1f kn  •  FROM %s" % [state, speed_knots, _wind_from_cardinal(wind_vector)]
	_wind_label.add_theme_color_override("font_color", Color("#a7f4ff") if state == "GUST" else Color("#d5f8ff"))

func _update_control_effect(wind_mps: float, drive_n: float, yaw_nm: float, spill := 0.0) -> void:
	if wind_mps < WindCompass.CALM_THRESHOLD_MPS:
		_effect_label.text = "NO WIND → NO SAIL DRIVE"
		return
	if spill >= 0.1:
		# The sail is too big for the wind: the rider eases it and loses drive.
		_effect_label.text = "OVERPOWERED → EASING SAIL\n−%d%% DRIVE  •  TRY A SMALLER SAIL" % roundi(spill * 100.0)
		return
	if drive_n < 35.0:
		_effect_label.text = "WIND → SAIL LUFFING → LOW DRIVE"
		return
	var turn := "HOLDING COURSE"
	if yaw_nm > 55.0:
		turn = "TURNING LEFT"
	elif yaw_nm < -55.0:
		turn = "TURNING RIGHT"
	_effect_label.text = "WIND → SAIL → %d N DRIVE\n%s" % [roundi(drive_n), turn]

func _update_shift_label(pattern: String) -> void:
	var advice := compass.shift_advice()
	_shift_label.visible = not advice.is_empty()
	if advice.is_empty():
		return
	var lift := compass.lift_degrees()
	var steady := absf(lift) < WindCompass.SHIFT_NOTICE_DEGREES
	_shift_label.text = "%s  •  %s" % [advice, pattern.to_upper()] if steady else advice
	_shift_label.add_theme_color_override("font_color", Color("#d5f8ff") if steady else (WindCompass.LIFT_COLOR if lift > 0.0 else WindCompass.HEADER_COLOR))

func _wind_from_cardinal(wind_vector: Vector3) -> String:
	var source := -Vector2(wind_vector.x, wind_vector.z)
	if source.length_squared() < 0.001:
		return "—"
	var angle := wrapf(atan2(source.x, -source.y), 0.0, TAU)
	var names: Array[String] = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	return names[wrapi(roundi(angle / (TAU / 8.0)), 0, names.size())]

## Maps the wind round `rider` on the compass, sampled from the field the rider
## sails in (on an online client, the field it follows from the host) with the
## rider's own wind shadow left out.
func bind_wind_map(rider: WindSurfer) -> void:
	var map := WindFieldMap.new()
	map.dirty_air_notice = DIRTY_AIR_NOTICE
	map.bind(rider.wind_field, rider, rider.sim.get_instance_id())
	compass.field_map = map
