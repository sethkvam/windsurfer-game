extends "res://ui/hud/hud_panel.gd"

## Pause-menu settings panel. Writes choices straight to GameSettings and
## reflects each settings snapshot. GameHUD owns opening, closing, and pausing.

## Emitted when the player closes Settings to resume sailing.
signal close_requested()
## Emitted when the player opens the Controls remap overlay.
signal controls_requested()
## Emitted when the player switches to the Rider Lab overlay.
signal rider_lab_requested()
## Emitted when the player asks to restart the first-ride tutorial.
signal tutorial_restart_requested()
## Emitted when the player toggles Instrumented HUD diagnostics.
signal instrumented_hud_toggled()

const InputBindingsScript := preload("res://core/input_bindings.gd")

const REALISM_EXPLANATIONS: Array[String] = [
	"Accessible: strong auto-trim and stability help, softer no-go response, gentler gusts.",
	"Balanced: moderate trim and stability help with credible apparent-wind handling.",
	"Simulation: manual trim, minimal stability help, full gust response and strict no-go behavior.",
]

var _device := "keyboard_mouse"
var _art_button: Button
var _graphics_button: Button
var _sea_button: Button
var _freeride_wind_button: Button
var _time_of_day_button: Button
var _camera_button: Button
var _realism_button: Button
var _sail_size_button: Button
var _board_button: Button
var _board_help: Label
var _reduced_motion_button: Button
var _camera_shake_button: Button
var _rumble_button: Button
var _readability_button: Button
var _instrumented_hud_button: Button
var _coaching_hints_button: Button
var _rider_lab_button: Button
var _volume_slider: HSlider
var _volume_value: Label
var _realism_help: Label
var _control_strip_button: Button

func _init() -> void:
	super()
	name = "SettingsPanel"
	set_anchors_preset(Control.PRESET_CENTER)
	position = Vector2(-295.0, -370.0)
	custom_minimum_size = Vector2(590.0, 740.0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var scroll := ScrollContainer.new()
	scroll.name = "SettingsScroll"
	scroll.custom_minimum_size = Vector2(550.0, 680.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	scroll.add_child(column)
	column.add_child(caption_label("SETTINGS  /  ESC TO CLOSE", 22, Color("#8eeaff")))
	column.add_child(HSeparator.new())
	_art_button = option_button(column, "Art style", cycle_art)
	column.add_child(help_label("Coastal Ink is graphic and calligraphic; Natural Realism is restrained and atmospheric; Stormglass is cinematic, violet, and high contrast."))
	_graphics_button = option_button(column, "Graphics", cycle_graphics)
	column.add_child(help_label("Changes particles, shadows, and presentation effects only. High also loads the optional 2× model textures. It never changes wind or board physics."))
	_realism_button = option_button(column, "Sailing realism", cycle_realism)
	_realism_help = help_label("")
	column.add_child(_realism_help)
	_sail_size_button = option_button(column, "Sail size", cycle_sail_size)
	_sail_size_button.name = "SailSize"
	column.add_child(help_label("4.7 m² stays controllable in strong wind and squalls but struggles to plane in light air. 6.2 m² is the all-round sail. 7.8 m² planes early in light wind; once it overpowers you, you have to ease it and it slows you down, and it catapults more in gusts. Online, the host sails your chosen size."))
	_board_button = option_button(column, "Board", cycle_board)
	_board_button.name = "BoardType"
	_board_help = help_label("")
	column.add_child(_board_help)
	_sea_button = option_button(column, "Sea condition", _cycle_setting.bind("sea_condition", "set_sea_condition"))
	column.add_child(help_label("Big Wave Sets brings long, steep swells. Watch the bright crests, choose a line across the face, and ease the sail when overpowered. Sets build over 12 seconds. Online, everyone sails the host's sea condition."))
	_freeride_wind_button = option_button(column, "Freeride wind", _cycle_setting.bind("freeride_wind", "set_freeride_wind"))
	_freeride_wind_button.name = "FreerideWind"
	column.add_child(help_label(_freeride_wind_help()))
	_time_of_day_button = option_button(column, "Time of day", _cycle_setting.bind("time_of_day", "set_time_of_day"))
	_time_of_day_button.name = "TimeOfDay"
	column.add_child(help_label("Midday, dawn, golden hour or dusk light for your own sessions. The Daily Circuit sails in the day's own light."))
	_camera_button = option_button(column, "View", _cycle_setting.bind("camera_view", "set_camera_view"))
	_reduced_motion_button = option_button(column, "Reduced motion", _toggle_setting.bind("reduced_motion", "set_reduced_motion"))
	column.add_child(help_label("Reduces camera and interface motion while preserving readable wind feedback."))
	_camera_shake_button = option_button(column, "Camera impact feedback", _toggle_setting.bind("camera_shake", "set_camera_shake"))
	_camera_shake_button.name = "CameraImpactFeedback"
	column.add_child(help_label("Adds restrained landing, gate, and wipeout impulses. Reduced motion always limits this feedback."))
	_rumble_button = option_button(column, "Controller rumble", _toggle_setting.bind("controller_rumble", "set_controller_rumble"))
	column.add_child(help_label("Pulses a connected controller on gusts, getting onto the plane, landings, and wipeouts."))
	_build_volume_control(column)
	_readability_button = option_button(column, "High readability", _toggle_setting.bind("high_readability", "set_high_readability"))
	column.add_child(help_label("Larger type, opaque telemetry backing, and redundant labels keep information legible without relying on color alone."))
	_coaching_hints_button = option_button(column, "Coaching hints", _toggle_setting.bind("coaching_hints", "set_coaching_hints"))
	_coaching_hints_button.name = "CoachingHints"
	column.add_child(help_label("The light-wind pumping hint, and in Freeride a prompt naming each freestyle move and its keys when you meet its entry, until you have landed it."))
	_instrumented_hud_button = option_button(column, "Instrumented HUD", instrumented_hud_toggled.emit)
	_instrumented_hud_button.name = "InstrumentedHud"
	show_instrumented_hud(false)
	_control_strip_button = option_button(column, "Control strip", _cycle_setting.bind("control_strip", "set_control_strip"))
	_control_strip_button.name = "ControlStripMode"
	column.add_child(help_label("Lists the pump, jump, trick and weapon controls live in the activity along the bottom of the view. Fading dims each one you use and hides the strip once they are all used or after a while; it comes back after a pause or a change of controller."))
	var controls_button := option_button(column, "Remap controls and analog dead zones", controls_requested.emit)
	controls_button.name = "OpenInputRemapping"
	_rider_lab_button = option_button(column, "Open Rider Lab                                      [C]", rider_lab_requested.emit)
	var replay_tutorial := option_button(column, "Restart first-ride tutorial", tutorial_restart_requested.emit)
	replay_tutorial.name = "ReplayTutorial"
	var close := Button.new()
	close.text = "Resume sailing"
	close.pressed.connect(close_requested.emit)
	column.add_child(close)

## Shows or hides the Settings panel and updates keyboard/gamepad focus.
func set_open(enabled: bool) -> void:
	visible = enabled
	if enabled:
		_art_button.grab_focus()
	else:
		_art_button.release_focus()

## Updates the Instrumented HUD button label to match enabled.
func show_instrumented_hud(enabled: bool) -> void:
	_instrumented_hud_button.text = "Instrumented HUD                            %s" % ("ON" if enabled else "OFF")

## Stores the active input device so shortcut hints stay accurate.
func refresh_prompts(device: String) -> void:
	_device = device

## Refreshes every settings control from the active GameSettings snapshot.
func apply_settings(snapshot: Dictionary) -> void:
	var keyboard_hints := _device == "keyboard_mouse"
	_art_button.text = "Art style                                      %s%s" % [snapshot.art_style_name, "   [1]" if keyboard_hints else ""]
	_graphics_button.text = "Graphics                                    %s%s" % [snapshot.graphics_quality_name, "   [2]" if keyboard_hints else ""]
	_sea_button.text = "Sea condition                            %s" % snapshot.get("sea_condition_name", "Flat Water")
	_freeride_wind_button.text = "Freeride wind     %s" % FreerideWind.describe(int(snapshot.get("freeride_wind", FreerideWind.CHANGING)))
	_time_of_day_button.text = "Time of day                                %s" % snapshot.get("time_of_day_name", "Midday")
	_camera_button.text = "View                                      %s" % snapshot.get("camera_view_name", "Chase")
	_realism_button.text = "Sailing realism                         %s%s" % [snapshot.sailing_realism_name, "   [3]" if keyboard_hints else ""]
	_sail_size_button.text = "Sail size                                       %s" % snapshot.get("sail_size_name", "6.2 m²")
	_board_button.text = "Board                                            %s" % snapshot.get("board_type_name", "Freeride")
	_board_help.text = "%s. Online, the host sails your chosen board." % snapshot.get("board_type_summary", "")
	_reduced_motion_button.text = "Reduced motion                               %s" % ("ON" if snapshot.reduced_motion else "OFF")
	_camera_shake_button.text = "Camera impact feedback                  %s" % ("ON" if snapshot.camera_shake else "OFF")
	_rumble_button.text = "Controller rumble                            %s" % ("ON" if snapshot.get("controller_rumble", true) else "OFF")
	_readability_button.text = "High readability                               %s" % ("ON" if bool(snapshot.get("high_readability", true)) else "OFF")
	_coaching_hints_button.text = "Coaching hints                                %s" % ("ON" if bool(snapshot.get("coaching_hints", true)) else "OFF")
	var volume_percent := roundi(clampf(float(snapshot.master_volume), 0.0, 1.0) * 100.0)
	_volume_slider.set_value_no_signal(volume_percent)
	_volume_value.text = "%d %%" % volume_percent
	_rider_lab_button.text = "Open Rider Lab                                      [%s]" % InputBindingsScript.primary_prompt("toggle_customization", _device, "C" if keyboard_hints else "BACK")
	_realism_help.text = REALISM_EXPLANATIONS[clampi(int(snapshot.sailing_realism), 0, 2)]
	_control_strip_button.text = "Control strip                                   %s" % snapshot.get("control_strip_name", "Fading")

## Advances to the next art style preset in GameSettings.
func cycle_art() -> void:
	_cycle_setting(&"art_style", &"set_art_style")

## Advances to the next graphics quality preset in GameSettings.
func cycle_graphics() -> void:
	_cycle_setting(&"graphics_quality", &"set_graphics_quality")

## Advances the kit's sailing realism level in GameSettings.
func cycle_realism() -> void:
	_change_kit(func(kit: Kit) -> void: kit.sailing_realism = wrapi(kit.sailing_realism + 1, 0, Kit.REALISM_TUNING.size()))

## Advances the kit's sail size in GameSettings.
func cycle_sail_size() -> void:
	_change_kit(func(kit: Kit) -> void: kit.sail_size = wrapi(kit.sail_size + 1, 0, Kit.SAIL_SIZES_M2.size()))

## Advances the kit's board type in GameSettings.
func cycle_board() -> void:
	_change_kit(func(kit: Kit) -> void: kit.board_type = wrapi(kit.board_type + 1, 0, BoardTypes.BOARDS.size()))

func _freeride_wind_help() -> String:
	var lines: Array[String] = []
	for choice in [FreerideWind.LIGHT, FreerideWind.STEADY, FreerideWind.STRONG, FreerideWind.CHANGING]:
		lines.append(FreerideWind.describe(choice))
	return "%s. A change eases in over a few seconds. Online, everyone sails the host's wind; trials, courses and matches keep their own." % ". ".join(lines)

func _change_kit(change: Callable) -> void:
	var settings := _settings()
	if settings != null:
		var kit: Kit = settings.kit.copy()
		change.call(kit)
		settings.set_kit(kit)

func _cycle_setting(property: StringName, setter: StringName) -> void:
	var settings := _settings()
	if settings != null:
		settings.call(setter, int(settings.get(property)) + 1)

func _toggle_setting(property: StringName, setter: StringName) -> void:
	var settings := _settings()
	if settings != null:
		settings.call(setter, not bool(settings.get(property)))

func _build_volume_control(parent: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	parent.add_child(row)
	var caption := Label.new()
	caption.text = "Master volume"
	caption.custom_minimum_size.x = 150.0
	row.add_child(caption)
	_volume_slider = HSlider.new()
	_volume_slider.name = "MasterVolume"
	_volume_slider.min_value = 0.0
	_volume_slider.max_value = 100.0
	_volume_slider.step = 5.0
	_volume_slider.value = 80.0
	_volume_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_volume_slider.value_changed.connect(_set_master_volume_percent)
	row.add_child(_volume_slider)
	_volume_value = Label.new()
	_volume_value.text = "80 %"
	_volume_value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_volume_value.custom_minimum_size.x = 62.0
	row.add_child(_volume_value)

func _set_master_volume_percent(value: float) -> void:
	_volume_value.text = "%d %%" % roundi(value)
	var settings := _settings()
	if settings != null:
		settings.set_master_volume(value / 100.0)
