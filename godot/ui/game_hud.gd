class_name GameHUD
extends CanvasLayer

## Responsive telemetry and settings shell. The simulation only publishes data;
## this layer formats it and owns no gameplay state.

signal controls_requested()
signal instrumented_hud_changed(enabled: bool)

const InputBindingsScript := preload("res://core/input_bindings.gd")
const WindCompassControl := preload("res://ui/wind_compass.gd")
const TutorialControllerScript := preload("res://ui/tutorial_controller.gd")

var _player: Node
var _world: Node
var _style_director: Node
var _profile_director: Node
var _telemetry_labels: Dictionary = {}
var _telemetry_rows: Dictionary = {}
var _telemetry_panel: PanelContainer
var _compass_panel: PanelContainer
var _settings_panel: PanelContainer
var _settings_title: Label
var _art_button: Button
var _graphics_button: Button
var _sea_button: Button
var _camera_button: Button
var _realism_button: Button
var _reduced_motion_button: Button
var _camera_shake_button: Button
var _rumble_button: Button
var _readability_button: Button
var _instrumented_hud_button: Button
var _rider_lab_button: Button
var _volume_slider: HSlider
var _volume_value: Label
var _realism_help: Label
var _style_chip: Label
var _compass: WindCompass
var _compass_label: Label
var _control_effect_label: Label
var _control_key_labels: Dictionary = {}
var _control_key_states: Dictionary = {}
var _course_panel: PanelContainer
var _course_title: Label
var _course_objective: Label
var _course_timer: Label
var _course_best: Label
var _course_progress: ProgressBar
var _toast_panel: PanelContainer
var _toast_label: Label
var _toast_remaining := 0.0
## Light-wind pumping hint: shown once per session after a sustained stall
## below planing.
const PUMP_HINT_DELAY_SECONDS := 8.0
const PUMP_HINT_MAX_PLANING := 0.35
const PUMP_HINT_MIN_SPEED_MPS := 2.0
const PUMP_HINT_MAX_WIND_MPS := 9.0
var _pump_hint_seconds := 0.0
var _pump_hint_shown := false
var _trick_panel: PanelContainer
var _trick_label: Label
var _trick_score: Label
var _trick_combo: Label
var _flow_label: Label
var _flow_progress: ProgressBar
var _grind_balance: ProgressBar
var _customization_panel: PanelContainer
var _outfit_button: Button
var _helmet_button: Button
var _skin_button: Button
var _board_livery_button: Button
var _sail_livery_button: Button
var _onboarding: PanelContainer
var _tutorial_title: Label
var _tutorial_progress: ProgressBar
var _tutorial_instruction: Label
var _tutorial_detail: Label
var _tutorial_advanced_button: Button
var _tutorial_skip_button: Button
var _tutorial: RefCounted
var _tutorial_device := "keyboard_mouse"
var _activity_id := "freeride"
var _activity_phase := "play"
var _tutorial_course_active := false
var _high_readability := true
var _instrumented_hud := false
var _latest_telemetry: Dictionary = {}
var _interface_theme: Theme
var _settings_owns_pause := false

func _ready() -> void:
	layer = 20
	process_mode = Node.PROCESS_MODE_ALWAYS
	_tutorial = TutorialControllerScript.new()
	_tutorial.changed.connect(_on_tutorial_changed)
	_build_interface()
	var events := _events()
	if events != null and not events.telemetry_updated.is_connected(_on_telemetry):
		events.telemetry_updated.connect(_on_telemetry)
	if events != null and not events.style_applied.is_connected(_on_style_applied):
		events.style_applied.connect(_on_style_applied)
	if events != null and not events.course_updated.is_connected(_on_course_updated):
		events.course_updated.connect(_on_course_updated)
	if events != null and not events.gate_cleared.is_connected(_on_gate_cleared):
		events.gate_cleared.connect(_on_gate_cleared)
	if events != null and not events.lap_completed.is_connected(_on_lap_completed):
		events.lap_completed.connect(_on_lap_completed)
	if events != null and not events.trick_state_updated.is_connected(_on_trick_state_updated):
		events.trick_state_updated.connect(_on_trick_state_updated)
	if events != null and not events.trick_landed.is_connected(_on_trick_landed):
		events.trick_landed.connect(_on_trick_landed)
	if events != null and not events.trick_bailed.is_connected(_on_trick_bailed):
		events.trick_bailed.connect(_on_trick_bailed)
	if events != null and not events.grind_started.is_connected(_on_grind_started):
		events.grind_started.connect(_on_grind_started)
	if events != null and not events.grind_ended.is_connected(_on_grind_ended):
		events.grind_ended.connect(_on_grind_ended)
	if events != null and not events.signature_trick_started.is_connected(_on_signature_trick_started):
		events.signature_trick_started.connect(_on_signature_trick_started)
	if events != null and not events.maneuver_completed.is_connected(_on_tutorial_maneuver_completed):
		events.maneuver_completed.connect(_on_tutorial_maneuver_completed)
	if events != null and not events.wipeout_started.is_connected(_on_tutorial_wipeout_started):
		events.wipeout_started.connect(_on_tutorial_wipeout_started)
	if events != null and not events.recovery_phase_changed.is_connected(_on_tutorial_recovery_phase_changed):
		events.recovery_phase_changed.connect(_on_tutorial_recovery_phase_changed)
	var settings := _settings()
	if settings != null and not settings.settings_changed.is_connected(_on_settings_changed):
		settings.settings_changed.connect(_on_settings_changed)
	if settings != null:
		_on_settings_changed(settings.snapshot())
	_tutorial.reset()
	refresh_input_labels()

func _process(delta: float) -> void:
	_update_toast(delta)
	_update_control_key_highlights()

func _input(event: InputEvent) -> void:
	var next_device := _tutorial_device
	if event is InputEventJoypadButton and event.pressed:
		next_device = "controller"
	elif event is InputEventJoypadMotion and absf(event.axis_value) >= 0.35:
		next_device = "controller"
	elif event is InputEventKey and event.pressed:
		next_device = "keyboard_mouse"
	elif event is InputEventMouseButton and event.pressed:
		next_device = "keyboard_mouse"
	if next_device != _tutorial_device:
		_tutorial_device = next_device
		if _tutorial != null:
			refresh_input_labels()
			_tutorial.set_device(_tutorial_device)
		_refresh_input_hints()

func configure(player: Node, world: Node, style_director: Node) -> void:
	_player = player
	_world = world
	_style_director = style_director
	if is_instance_valid(_style_director) and is_instance_valid(_player) and _style_director.has_method("register_presentation_root"):
		_style_director.call("register_presentation_root", _player)

func set_profile_director(profile_director: Node) -> void:
	_profile_director = profile_director

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_settings"):
		if _customization_panel.visible:
			_set_customization_visible(false)
		else:
			_set_settings_visible(not _settings_panel.visible)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("toggle_customization"):
		_set_customization_visible(not _customization_panel.visible)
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

	_telemetry_panel = _make_panel()
	_telemetry_panel.name = "TelemetryPanel"
	_telemetry_panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_telemetry_panel.position = Vector2(20.0, 20.0)
	_telemetry_panel.custom_minimum_size = Vector2(318.0, 0.0)
	safe_area.add_child(_telemetry_panel)
	var telemetry_box := VBoxContainer.new()
	telemetry_box.add_theme_constant_override("separation", 4)
	_telemetry_panel.add_child(telemetry_box)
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

	_compass_panel = _make_panel()
	_compass_panel.name = "WindCompassPanel"
	_compass_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_compass_panel.position = Vector2(-328.0, 20.0)
	_compass_panel.custom_minimum_size = Vector2(308.0, 0.0)
	safe_area.add_child(_compass_panel)
	var compass_box := VBoxContainer.new()
	compass_box.alignment = BoxContainer.ALIGNMENT_CENTER
	compass_box.add_theme_constant_override("separation", 5)
	_compass_panel.add_child(compass_box)
	var control_title := Label.new()
	control_title.name = "WindControlMapTitle"
	control_title.text = "WIND + CONTROL MAP"
	control_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	control_title.add_theme_font_size_override("font_size", 13)
	control_title.add_theme_color_override("font_color", Color("#88ecff"))
	compass_box.add_child(control_title)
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
	var legend := Label.new()
	legend.name = "WindControlLegend"
	legend.text = "CYAN WIND  •  MAGENTA APPARENT  •  GOLD RESULT"
	legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	legend.add_theme_font_size_override("font_size", 10)
	legend.add_theme_color_override("font_color", Color("#a8bdc7"))
	compass_box.add_child(legend)
	_control_effect_label = Label.new()
	_control_effect_label.name = "WindControlEffect"
	_control_effect_label.text = "NO WIND → NO SAIL DRIVE"
	_control_effect_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_control_effect_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_control_effect_label.add_theme_font_size_override("font_size", 12)
	_control_effect_label.add_theme_color_override("font_color", Color("#f7e9a6"))
	compass_box.add_child(_control_effect_label)
	var controls := VBoxContainer.new()
	controls.name = "WindControlKeys"
	controls.add_theme_constant_override("separation", 3)
	compass_box.add_child(controls)
	_add_control_hint(controls, "sail_out", "W", "PUSH SAIL AWAY")
	_add_control_hint(controls, "sail_in", "S", "PULL SAIL TOWARD YOU")
	_add_control_hint(controls, "steer_left", "A", "PIVOT BOARD LEFT")
	_add_control_hint(controls, "steer_right", "D", "PIVOT BOARD RIGHT")
	_add_control_hint(controls, "toggle_camera", "V", "CHASE / FIRST PERSON")

	_style_chip = Label.new()
	_style_chip.name = "StyleChip"
	_style_chip.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_style_chip.position = Vector2(-180.0, 20.0)
	_style_chip.size = Vector2(360.0, 38.0)
	_style_chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_chip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_style_chip.add_theme_stylebox_override("normal", _panel_style(Color(0.02, 0.04, 0.07, 0.82), 14))
	safe_area.add_child(_style_chip)

	_build_course_panel(safe_area)
	_build_trick_panel(safe_area)

	_build_tutorial_panel(safe_area)

	_build_settings_panel(safe_area)
	_build_customization_panel(safe_area)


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
	key.add_theme_stylebox_override("normal", _control_key_style(false))
	row.add_child(key)
	var action := Label.new()
	action.name = "WindControl_%s_Action" % action_id
	action.text = description
	action.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	action.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	action.add_theme_font_size_override("font_size", 11)
	action.add_theme_color_override("font_color", Color("#d5e7ec"))
	row.add_child(action)
	_control_key_labels[action_id] = key
	_control_key_states[action_id] = false


func _build_tutorial_panel(parent: Control) -> void:
	_onboarding = _make_panel()
	_onboarding.name = "TutorialPanel"
	_onboarding.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_onboarding.position = Vector2(20.0, -226.0)
	_onboarding.custom_minimum_size = Vector2(650.0, 206.0)
	parent.add_child(_onboarding)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	_onboarding.add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	_tutorial_title = Label.new()
	_tutorial_title.name = "TutorialTitle"
	_tutorial_title.text = "LEARN TO RIDE"
	_tutorial_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tutorial_title.add_theme_font_size_override("font_size", 13)
	_tutorial_title.add_theme_color_override("font_color", Color("#88ecff"))
	header.add_child(_tutorial_title)
	var replay_hint := Label.new()
	replay_hint.text = "FIRST RIDE"
	replay_hint.add_theme_font_size_override("font_size", 11)
	replay_hint.add_theme_color_override("font_color", Color("#a8bdc7"))
	header.add_child(replay_hint)
	_tutorial_instruction = Label.new()
	_tutorial_instruction.name = "TutorialInstruction"
	_tutorial_instruction.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tutorial_instruction.add_theme_font_size_override("font_size", 20)
	column.add_child(_tutorial_instruction)
	_tutorial_detail = Label.new()
	_tutorial_detail.name = "TutorialDetail"
	_tutorial_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tutorial_detail.add_theme_font_size_override("font_size", 13)
	_tutorial_detail.add_theme_color_override("font_color", Color("#b9cbd1"))
	column.add_child(_tutorial_detail)
	_tutorial_progress = ProgressBar.new()
	_tutorial_progress.name = "TutorialProgress"
	_tutorial_progress.min_value = 0.0
	_tutorial_progress.max_value = 100.0
	_tutorial_progress.show_percentage = false
	_tutorial_progress.custom_minimum_size.y = 8.0
	column.add_child(_tutorial_progress)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	column.add_child(actions)
	_tutorial_advanced_button = Button.new()
	_tutorial_advanced_button.name = "TutorialTechnique"
	_tutorial_advanced_button.text = "Show technique"
	_tutorial_advanced_button.pressed.connect(_toggle_tutorial_advanced)
	actions.add_child(_tutorial_advanced_button)
	_tutorial_skip_button = Button.new()
	_tutorial_skip_button.name = "TutorialSkip"
	_tutorial_skip_button.text = "Skip tutorial"
	_tutorial_skip_button.pressed.connect(skip_tutorial)
	actions.add_child(_tutorial_skip_button)

func _build_course_panel(parent: Control) -> void:
	_course_panel = _make_panel()
	_course_panel.name = "CoursePanel"
	_course_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	# Bias the objective card slightly right so long recovery telemetry remains
	# readable at the 1280 px reference resolution without covering the goal.
	_course_panel.position = Vector2(-160.0, 105.0)
	_course_panel.custom_minimum_size = Vector2(440.0, 112.0)
	parent.add_child(_course_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	_course_panel.add_child(column)
	_course_title = Label.new()
	_course_title.name = "CourseTitle"
	_course_title.text = "WINDWARD CIRCUIT  /  LAP 01"
	_course_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_course_title.add_theme_font_size_override("font_size", 12)
	_course_title.add_theme_color_override("font_color", Color("#88ecff"))
	column.add_child(_course_title)
	_course_objective = Label.new()
	_course_objective.name = "CourseObjective"
	_course_objective.text = "GATE 1 / 7  •  CROSS TO START"
	_course_objective.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_course_objective.add_theme_font_size_override("font_size", 19)
	column.add_child(_course_objective)
	var timing_row := HBoxContainer.new()
	column.add_child(timing_row)
	_course_timer = Label.new()
	_course_timer.name = "CourseTimer"
	_course_timer.text = "TIME  --:--.--"
	_course_timer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_course_timer.add_theme_color_override("font_color", Color("#f7e9a6"))
	timing_row.add_child(_course_timer)
	_course_best = Label.new()
	_course_best.name = "CourseBest"
	_course_best.text = "BEST  --:--.--"
	_course_best.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_course_best.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_course_best.add_theme_color_override("font_color", Color("#a8bdc7"))
	timing_row.add_child(_course_best)
	_course_progress = ProgressBar.new()
	_course_progress.name = "CourseProgress"
	_course_progress.min_value = 0.0
	_course_progress.max_value = 100.0
	_course_progress.value = 0.0
	_course_progress.show_percentage = false
	_course_progress.custom_minimum_size.y = 7.0
	column.add_child(_course_progress)

	_toast_panel = _make_panel()
	_toast_panel.name = "EventToast"
	_toast_panel.set_anchors_preset(Control.PRESET_CENTER)
	_toast_panel.position = Vector2(-280.0, -118.0)
	_toast_panel.custom_minimum_size = Vector2(560.0, 56.0)
	_toast_panel.modulate.a = 0.0
	_toast_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(_toast_panel)
	_toast_label = Label.new()
	_toast_label.name = "EventToastLabel"
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast_label.add_theme_font_size_override("font_size", 20)
	_toast_panel.add_child(_toast_label)

func _build_trick_panel(parent: Control) -> void:
	_trick_panel = _make_panel()
	_trick_panel.name = "TrickPanel"
	_trick_panel.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_trick_panel.position = Vector2(-360.0, -190.0)
	_trick_panel.custom_minimum_size = Vector2(340.0, 170.0)
	parent.add_child(_trick_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	_trick_panel.add_child(column)
	var title := Label.new()
	title.text = "FLOW  /  FREESTYLE"
	title.add_theme_font_size_override("font_size", 12)
	title.add_theme_color_override("font_color", Color("#88ecff"))
	column.add_child(title)
	_trick_label = Label.new()
	_trick_label.name = "TrickLabel"
	_trick_label.text = "READY"
	_trick_label.add_theme_font_size_override("font_size", 20)
	column.add_child(_trick_label)
	var score_row := HBoxContainer.new()
	column.add_child(score_row)
	_trick_score = Label.new()
	_trick_score.name = "TrickScore"
	_trick_score.text = "SCORE  000000"
	_trick_score.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	score_row.add_child(_trick_score)
	_trick_combo = Label.new()
	_trick_combo.name = "TrickCombo"
	_trick_combo.text = "COMBO  x0"
	_trick_combo.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	score_row.add_child(_trick_combo)
	_flow_label = Label.new()
	_flow_label.name = "FlowStatus"
	_flow_label.text = "FLOW  0 %"
	_flow_label.add_theme_font_size_override("font_size", 12)
	_flow_label.add_theme_color_override("font_color", Color("#a8bdc7"))
	column.add_child(_flow_label)
	_flow_progress = ProgressBar.new()
	_flow_progress.name = "FlowMeter"
	_flow_progress.min_value = 0.0
	_flow_progress.max_value = 100.0
	_flow_progress.value = 0.0
	_flow_progress.show_percentage = false
	_flow_progress.custom_minimum_size.y = 10.0
	column.add_child(_flow_progress)
	_grind_balance = ProgressBar.new()
	_grind_balance.name = "GrindBalance"
	_grind_balance.min_value = -100.0
	_grind_balance.max_value = 100.0
	_grind_balance.value = 0.0
	_grind_balance.show_percentage = false
	_grind_balance.custom_minimum_size.y = 8.0
	_grind_balance.visible = false
	column.add_child(_grind_balance)

func _build_settings_panel(parent: Control) -> void:
	_settings_panel = _make_panel()
	_settings_panel.name = "SettingsPanel"
	_settings_panel.set_anchors_preset(Control.PRESET_CENTER)
	_settings_panel.position = Vector2(-295.0, -370.0)
	_settings_panel.custom_minimum_size = Vector2(590.0, 740.0)
	_settings_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_settings_panel.visible = false
	parent.add_child(_settings_panel)
	var scroll := ScrollContainer.new()
	scroll.name = "SettingsScroll"
	scroll.custom_minimum_size = Vector2(550.0, 680.0)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_settings_panel.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 10)
	scroll.add_child(column)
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
	var graphics_help := _help_label("Changes particles, shadows, and presentation effects only. High also loads the optional 2× model textures. It never changes wind or board physics.")
	column.add_child(graphics_help)
	_realism_button = _option_button(column, "Sailing realism", _cycle_realism)
	_sea_button = _option_button(column, "Sea condition", func():
		var settings := get_node("/root/GameSettings")
		settings.set_sea_condition(settings.sea_condition + 1))
	column.add_child(_help_label("Big Wave Sets brings long, steep swells to offline sailing. Watch the bright crests, choose a line across the face, and ease the sail when overpowered. Sets build over 12 seconds. Online and bot events use Flat Water."))
	_camera_button = _option_button(column, "View", func():
		var settings := get_node("/root/GameSettings")
		settings.set_camera_view(settings.camera_view + 1))
	_realism_help = _help_label("")
	column.add_child(_realism_help)
	_reduced_motion_button = _option_button(column, "Reduced motion", _toggle_reduced_motion)
	var motion_help := _help_label("Reduces camera and interface motion while preserving readable wind feedback.")
	column.add_child(motion_help)
	_camera_shake_button = _option_button(column, "Camera impact feedback", _toggle_camera_shake)
	var shake_help := _help_label("Adds restrained landing, gate, and wipeout impulses. Reduced motion always limits this feedback.")
	column.add_child(shake_help)
	_rumble_button = _option_button(column, "Controller rumble", _toggle_controller_rumble)
	column.add_child(_help_label("Pulses a connected controller on gusts, getting onto the plane, landings, and wipeouts."))
	_build_volume_control(column)
	_readability_button = _option_button(column, "High readability", _toggle_readability)
	var readability_help := _help_label("Larger type, opaque telemetry backing, and redundant labels keep information legible without relying on color alone.")
	column.add_child(readability_help)
	_instrumented_hud_button = _option_button(column, "Instrumented HUD", _toggle_instrumented_hud)
	_instrumented_hud_button.name = "InstrumentedHud"
	_refresh_instrumented_hud()
	var controls_button := Button.new()
	controls_button.name = "OpenInputRemapping"
	controls_button.text = "Remap controls and analog dead zones"
	controls_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	controls_button.pressed.connect(func() -> void: controls_requested.emit())
	column.add_child(controls_button)
	_rider_lab_button = Button.new()
	_rider_lab_button.text = "Open Rider Lab                                      [C]"
	_rider_lab_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_rider_lab_button.pressed.connect(func() -> void: _set_customization_visible(true))
	column.add_child(_rider_lab_button)
	var replay_tutorial := Button.new()
	replay_tutorial.name = "ReplayTutorial"
	replay_tutorial.text = "Restart first-ride tutorial"
	replay_tutorial.alignment = HORIZONTAL_ALIGNMENT_LEFT
	replay_tutorial.pressed.connect(restart_tutorial)
	column.add_child(replay_tutorial)
	var close := Button.new()
	close.text = "Resume sailing"
	close.pressed.connect(func() -> void: _set_settings_visible(false))
	column.add_child(close)

func _build_customization_panel(parent: Control) -> void:
	_customization_panel = _make_panel()
	_customization_panel.name = "RiderLab"
	_customization_panel.set_anchors_preset(Control.PRESET_CENTER)
	_customization_panel.position = Vector2(-310.0, -300.0)
	_customization_panel.custom_minimum_size = Vector2(620.0, 600.0)
	_customization_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_customization_panel.visible = false
	parent.add_child(_customization_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	_customization_panel.add_child(column)
	var title := Label.new()
	title.text = "RIDER LAB  /  LIVE LOADOUT"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color("#8eeaff"))
	column.add_child(title)
	column.add_child(_help_label("Build a distinct rider without changing speed, wind, balance, scoring, or collision. Every choice updates the real character and equipment behind this panel."))
	column.add_child(HSeparator.new())
	_outfit_button = _option_button(column, "Outfit", _cycle_outfit)
	column.add_child(_help_label("Changes wetsuit panels and impact-vest colors while retaining authored fabric finishes."))
	_helmet_button = _option_button(column, "Helmet", _cycle_helmet)
	column.add_child(_help_label("Choose a colorway or ride without the helmet visual; this is cosmetic only."))
	_skin_button = _option_button(column, "Skin tone", _cycle_skin_tone)
	_board_livery_button = _option_button(column, "Board livery", _cycle_board_livery)
	column.add_child(_help_label("Retints the composite shell and graphics without flattening EVA, carbon, or hardware."))
	_sail_livery_button = _option_button(column, "Sail livery", _cycle_sail_livery)
	column.add_child(_help_label("Changes the reactive sail palette; pressure, camber, gust response, and trim remain live."))
	var close := Button.new()
	close.text = "Apply loadout and return to sailing"
	close.pressed.connect(func() -> void: _set_customization_visible(false))
	column.add_child(close)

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


func _control_key_style(active: bool) -> StyleBoxFlat:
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

func _add_telemetry_row(parent: VBoxContainer, key: String, caption: String, initial: String) -> void:
	var row := HBoxContainer.new()
	row.name = "Telemetry%s" % key.capitalize().replace(" ", "")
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
	_telemetry_rows[key] = row

func set_instrumented_hud(enabled: bool) -> void:
	_instrumented_hud = enabled
	_refresh_instrumented_hud()

func is_instrumented_hud_enabled() -> bool:
	return _instrumented_hud

func _toggle_instrumented_hud() -> void:
	var next := not _instrumented_hud
	var settings := _settings()
	if settings != null and settings.has_method("set_instrumented_hud"):
		settings.set_instrumented_hud(next)
	else:
		set_instrumented_hud(next)
	instrumented_hud_changed.emit(next)

func _refresh_instrumented_hud() -> void:
	# The focused view keeps the information needed to sail and follow the next
	# objective. Diagnostic forces and duplicate wind/flow readouts stay opt-in;
	# wind direction remains available on the compass and flow in the trick card.
	for key in ["wind", "apparent", "drive", "heel", "flow"]:
		if _telemetry_rows.has(key):
			(_telemetry_rows[key] as Control).visible = _instrumented_hud
	if _instrumented_hud_button != null:
		_instrumented_hud_button.text = "Instrumented HUD                            %s" % ("ON" if _instrumented_hud else "OFF")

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
	if _tutorial != null:
		_tutorial.observe_telemetry(data)
	var speed := float(data.get("speed_mps", 0.0))
	var speed_knots := float(data.get("speed_knots", 0.0))
	var wind := float(data.get("true_wind_mps", 0.0))
	var wind_knots := float(data.get("true_wind_knots", 0.0))
	var apparent_knots := float(data.get("apparent_wind_knots", 0.0))
	var trim_degrees := float(data.get("sail_trim_degrees", 0.0))
	var drive := float(data.get("drive_force_n", 0.0))
	var heel := float(data.get("heel_degrees", 0.0))
	var flow := float(data.get("planing_factor", 0.0))
	var gust := float(data.get("gust_factor", 0.0))
	var sail_rotation := float(data.get("sail_rotation_degrees", 0.0))
	var yaw_moment := float(data.get("yaw_moment_nm", 0.0))
	var true_vector: Vector3 = data.get("true_wind_vector", Vector3.ZERO)
	var apparent_vector: Vector3 = data.get("apparent_wind_vector", Vector3.ZERO)
	var heading := float(data.get("heading_radians", 0.0))
	_set_telemetry("speed", "%.1f kn" % speed_knots)
	_set_telemetry("wind", "calm" if wind < WindCompass.CALM_THRESHOLD_MPS else "%.1f kn" % wind_knots)
	_set_telemetry("apparent", "%.1f kn" % apparent_knots)
	_set_telemetry("trim", "%.0f deg" % trim_degrees)
	_set_telemetry("drive", "%d N" % roundi(drive))
	_set_telemetry("heel", "%.1f deg" % heel)
	var flow_text := "planing  %d %%" % roundi(clampf(flow, 0.0, 1.0) * 100.0) if flow >= 0.5 else "displacement"
	_set_telemetry("flow", flow_text)
	_set_telemetry("maneuver", str(data.get("maneuver", "—")))
	_set_telemetry("point", str(data.get("point_of_sail", "—")))
	_update_wind_state(wind, wind_knots, true_vector, gust)
	_compass.set_wind(true_vector, apparent_vector, heading, gust)
	_compass.set_control_state(sail_rotation, drive, yaw_moment)
	_update_control_effect(wind, drive, yaw_moment)
	_update_pump_hint(data)

## Shows one session hint when the rider is stuck just short of planing in light
## wind, where pumping is the skill that gets them going.
func _update_pump_hint(data: Dictionary) -> void:
	if _pump_hint_shown:
		return
	var marginal := (
		float(data.get("planing_factor", 0.0)) < PUMP_HINT_MAX_PLANING
		and float(data.get("speed_mps", 0.0)) > PUMP_HINT_MIN_SPEED_MPS
		and float(data.get("true_wind_mps", 0.0)) <= PUMP_HINT_MAX_WIND_MPS
		and not bool(data.get("airborne", false))
		and not bool(data.get("wiped_out", false))
	)
	_pump_hint_seconds = _pump_hint_seconds + 1.0 / GameConfig.PHYSICS_HZ if marginal else 0.0
	if _pump_hint_seconds < PUMP_HINT_DELAY_SECONDS:
		return
	_pump_hint_shown = true
	var pump_label := InputBindingsScript.primary_prompt(&"pump", _tutorial_device, "P" if _tutorial_device == "keyboard_mouse" else "LS")
	_show_toast("LIGHT WIND   •   TAP %s IN A STEADY RHYTHM TO PUMP ONTO THE PLANE" % pump_label, 5.0, Color("#d9f6ff"))

func _on_course_updated(data: Dictionary) -> void:
	if _course_panel == null:
		return
	var gate_count := maxi(1, int(data.get("gate_count", 7)))
	var next_gate := clampi(int(data.get("next_gate", 1)), 1, gate_count)
	var lap := maxi(1, int(data.get("lap_number", 1)))
	var active := bool(data.get("lap_active", false))
	var elapsed := maxf(0.0, float(data.get("elapsed_seconds", 0.0)))
	var best := maxf(0.0, float(data.get("best_seconds", 0.0)))
	var distance := maxf(0.0, float(data.get("distance_to_next", 0.0)))
	var progress := clampf(float(data.get("progress", 0.0)), 0.0, 1.0)
	_course_title.text = "FIRST RIDE  /  GATE PRACTICE" if _tutorial_course_active else "WINDWARD CIRCUIT  /  LAP %02d" % lap
	var objective := str(data.get("objective", "GATE %d / %d" % [next_gate, gate_count])).to_upper()
	_course_objective.text = "%s  •  %.0f m" % [objective, distance]
	_course_timer.text = "TIME  %s" % (_format_course_time(elapsed) if active else "--:--.--")
	_course_best.text = "BEST  %s" % (_format_course_time(best) if best > 0.0 else "--:--.--")
	_course_progress.value = progress * 100.0

func _on_gate_cleared(gate_index: int, gate_count: int, split_seconds: float) -> void:
	if _tutorial != null:
		_tutorial.observe_gate_cleared()
	_show_toast(
		"GATE %d / %d   •   %s" % [gate_index, gate_count, _format_course_time(split_seconds)],
		1.25,
		Color("#a7f4ff")
	)

func _on_lap_completed(_lap_number: int, lap_seconds: float, _best_seconds: float, is_personal_best: bool) -> void:
	_show_toast(
		("NEW PERSONAL BEST" if is_personal_best else "LAP COMPLETE") + "   •   " + _format_course_time(lap_seconds),
		3.0,
		Color("#ffe985") if is_personal_best else Color("#d9f6ff")
	)

func _on_trick_state_updated(data: Dictionary) -> void:
	if _trick_panel == null:
		return
	var total := maxi(0, int(data.get("total_score", data.get("score", 0))))
	var pending := maxi(0, int(data.get("pending_score", data.get("pending", 0))))
	var combo := maxi(0, int(data.get("combo_count", data.get("combo", 0))))
	var flow := clampf(float(data.get("flow", 0.0)), 0.0, 1.0)
	var label := str(data.get("current_label", data.get("label", "READY"))).to_upper()
	if label.strip_edges().is_empty():
		label = "READY"
	var grinding := bool(data.get("grinding", false))
	_trick_label.text = label if pending <= 0 else "%s  +%d" % [label, pending]
	_trick_score.text = "SCORE  %06d" % total
	_trick_combo.text = "COMBO  x%d" % combo
	var signature_label := InputBindingsScript.primary_prompt("trick_signature", _tutorial_device, "F" if _tutorial_device == "keyboard_mouse" else "X")
	_flow_label.text = "FULL FLOW  •  %s SIGNATURE" % signature_label if flow >= 0.999 else "FLOW  %d %%" % roundi(flow * 100.0)
	_flow_label.add_theme_color_override("font_color", Color("#ff9bef") if flow >= 0.999 else Color("#a8bdc7"))
	_flow_progress.value = flow * 100.0
	_grind_balance.visible = grinding
	_grind_balance.value = clampf(float(data.get("grind_balance", 0.0)), -1.0, 1.0) * 100.0

func _on_trick_landed(label: String, score: int, combo_count: int, _total_score: int) -> void:
	if _tutorial != null:
		_tutorial.observe_trick_landed()
	_show_toast("%s   •   +%d   •   COMBO x%d" % [label.to_upper(), score, combo_count], 2.0, Color("#a7f4ff"))

func _on_trick_bailed(reason: String, lost_score: int) -> void:
	_show_toast("BAIL   •   %s   •   -%d" % [reason.to_upper(), lost_score], 1.8, Color("#ff9c8f"))

func _on_grind_started(label: String) -> void:
	_show_toast("RAIL LOCK   •   %s" % label.to_upper(), 1.0, Color("#b8f7ff"))

func _on_grind_ended(label: String, score: int) -> void:
	if score <= 0:
		return
	_show_toast("%s CLEARED   •   +%d" % [label.to_upper(), score], 1.4, Color("#ffe985"))

func _on_signature_trick_started(label: String) -> void:
	_show_toast("FULL FLOW   •   %s" % label.to_upper(), 2.2, Color("#ff8df2"))

func _show_toast(message: String, duration: float, color: Color) -> void:
	if _toast_panel == null or _toast_label == null:
		return
	_toast_label.text = message
	_toast_label.add_theme_color_override("font_color", color)
	_toast_remaining = maxf(duration, 0.1)
	_toast_panel.modulate.a = 1.0

func _update_toast(delta: float) -> void:
	if _toast_panel == null:
		return
	if _toast_remaining > 0.0:
		_toast_remaining = maxf(0.0, _toast_remaining - delta)
		_toast_panel.modulate.a = move_toward(_toast_panel.modulate.a, 1.0, delta * 8.0)
	else:
		_toast_panel.modulate.a = move_toward(_toast_panel.modulate.a, 0.0, delta * 2.8)

func _on_tutorial_maneuver_completed(kind: String, _to_tack: String) -> void:
	if _tutorial != null:
		_tutorial.observe_maneuver_completed(kind)

func _on_tutorial_wipeout_started(_reason: String, _sail_force_n: float) -> void:
	if _tutorial != null:
		_tutorial.observe_wipeout_started()

func _on_tutorial_recovery_phase_changed(phase: String) -> void:
	if _tutorial != null:
		_tutorial.observe_recovery_phase(phase)

func _on_tutorial_changed(snapshot: Dictionary) -> void:
	if _onboarding == null:
		return
	_onboarding.visible = bool(snapshot.get("visible", true)) and _activity_id == "freeride" and _activity_phase == "play"
	if not _onboarding.visible:
		return
	var complete := bool(snapshot.get("complete", false))
	_tutorial_title.text = "FIRST RIDE COMPLETE" if complete else "LEARN TO RIDE  •  %s" % str(snapshot.get("title", "FIRST RIDE")).to_upper()
	_tutorial_instruction.text = str(snapshot.get("instruction", ""))
	var detail := str(snapshot.get("detail", ""))
	var advanced_detail := str(snapshot.get("advanced_detail", ""))
	if bool(snapshot.get("advanced", false)) and not advanced_detail.is_empty():
		detail += "\n" + advanced_detail
	_tutorial_detail.text = detail
	_tutorial_detail.visible = not detail.is_empty()
	_tutorial_progress.value = clampf(float(snapshot.get("progress_ratio", 0.0)), 0.0, 1.0) * 100.0
	_tutorial_advanced_button.visible = not complete and not advanced_detail.is_empty()
	_tutorial_advanced_button.text = "Hide technique" if bool(snapshot.get("advanced", false)) else "Show technique"
	_tutorial_skip_button.text = "Dismiss" if complete else "Skip tutorial"

func _toggle_tutorial_advanced() -> void:
	if _tutorial == null:
		return
	var current: Dictionary = _tutorial.snapshot()
	_tutorial.set_advanced(not bool(current.get("advanced", false)))

func restart_tutorial() -> void:
	if _tutorial == null:
		return
	_tutorial.reset()
	if _settings_panel != null and _settings_panel.visible:
		_set_settings_visible(false)

func skip_tutorial() -> void:
	if _tutorial != null:
		_tutorial.skip()

func tutorial_snapshot() -> Dictionary:
	return _tutorial.snapshot() if _tutorial != null else {}

func refresh_input_labels() -> void:
	if _tutorial == null:
		return
	_tutorial.set_control_labels("keyboard_mouse", {
		"sail_away": InputBindingsScript.primary_prompt("sail_out", "keyboard_mouse", "W"),
		"sail_toward": InputBindingsScript.primary_prompt("sail_in", "keyboard_mouse", "S"),
		"trim": "%s / %s" % [InputBindingsScript.primary_prompt("sail_out", "keyboard_mouse", "W"), InputBindingsScript.primary_prompt("sail_in", "keyboard_mouse", "S")],
		"pivot_left": InputBindingsScript.primary_prompt("steer_left", "keyboard_mouse", "A"),
		"pivot_right": InputBindingsScript.primary_prompt("steer_right", "keyboard_mouse", "D"),
		"steer": "%s / %s" % [InputBindingsScript.primary_prompt("steer_left", "keyboard_mouse", "A"), InputBindingsScript.primary_prompt("steer_right", "keyboard_mouse", "D")],
		"jump": InputBindingsScript.primary_prompt("jump", "keyboard_mouse", "SPACE"),
	})
	_tutorial.set_control_labels("controller", {
		"sail_away": InputBindingsScript.primary_prompt("sail_out", "controller", "RIGHT STICK ↑"),
		"sail_toward": InputBindingsScript.primary_prompt("sail_in", "controller", "RIGHT STICK ↓"),
		"trim": "%s / %s" % [InputBindingsScript.primary_prompt("sail_out", "controller", "RIGHT STICK ↑"), InputBindingsScript.primary_prompt("sail_in", "controller", "RIGHT STICK ↓")],
		"pivot_left": InputBindingsScript.primary_prompt("steer_left", "controller", "LEFT STICK ←"),
		"pivot_right": InputBindingsScript.primary_prompt("steer_right", "controller", "LEFT STICK →"),
		"steer": "%s / %s" % [InputBindingsScript.primary_prompt("steer_left", "controller", "LEFT STICK ←"), InputBindingsScript.primary_prompt("steer_right", "controller", "LEFT STICK →")],
		"jump": InputBindingsScript.primary_prompt("jump", "controller", "A"),
	})
	_refresh_control_key_labels()
	_refresh_input_hints()


func _refresh_control_key_labels() -> void:
	if _control_key_labels.is_empty():
		return
	var fallbacks := {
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
	var active_fallbacks: Dictionary = fallbacks[_tutorial_device]
	for action_id in _control_key_labels:
		var key := _control_key_labels[action_id] as Label
		key.text = InputBindingsScript.primary_prompt(action_id, _tutorial_device, str(active_fallbacks[action_id]))


func _update_control_key_highlights() -> void:
	for action_id in _control_key_labels:
		var active := Input.is_action_pressed(action_id)
		if bool(_control_key_states.get(action_id, false)) == active:
			continue
		_control_key_states[action_id] = active
		var key := _control_key_labels[action_id] as Label
		key.add_theme_stylebox_override("normal", _control_key_style(active))
		key.add_theme_color_override("font_color", Color("#071116") if active else Color("#f3fbff"))

func set_activity_context(activity_id: String, phase: String, tutorial_course_active: bool = false) -> void:
	_activity_id = activity_id
	_activity_phase = phase
	_tutorial_course_active = tutorial_course_active
	var gameplay_visible := phase in ["countdown", "play"]
	var sailing_visible := gameplay_visible and activity_id != "warboard"
	if _telemetry_panel != null:
		_telemetry_panel.visible = sailing_visible
	if _compass_panel != null:
		_compass_panel.visible = sailing_visible
	if _style_chip != null:
		# The activity strip owns the top-center landmark during play. Style and
		# quality remain inspectable in Settings without duplicating that space.
		_style_chip.visible = false
	if _course_panel != null:
		_course_panel.visible = gameplay_visible and (activity_id == "windward-circuit" or tutorial_course_active)
		_course_title.text = "FIRST RIDE  /  GATE PRACTICE" if tutorial_course_active else "WINDWARD CIRCUIT  /  LAP 01"
		_course_timer.visible = not tutorial_course_active
		_course_best.visible = not tutorial_course_active
	if _trick_panel != null:
		_trick_panel.visible = gameplay_visible and activity_id == "freeride"
	if _onboarding != null and _tutorial != null:
		_on_tutorial_changed(_tutorial.snapshot())

func _refresh_input_hints() -> void:
	var settings := _settings()
	if settings != null and _art_button != null:
		_on_settings_changed(settings.snapshot())

func _format_course_time(seconds: float) -> String:
	var safe_seconds := maxf(0.0, seconds)
	var minutes := int(safe_seconds / 60.0)
	var remainder := fmod(safe_seconds, 60.0)
	return "%02d:%05.2f" % [minutes, remainder]

func _update_wind_state(speed_mps: float, speed_knots: float, wind_vector: Vector3, gust: float) -> void:
	if _compass_label == null:
		return
	if speed_mps < WindCompass.CALM_THRESHOLD_MPS:
		_compass_label.text = "CALM  /  NO WIND"
		_compass_label.add_theme_color_override("font_color", Color("#8da3aa"))
		return
	var state := "GUST" if gust >= 0.65 else "WIND"
	_compass_label.text = "%s  %.1f kn  •  FROM %s" % [
		state,
		speed_knots,
		_wind_from_cardinal(wind_vector),
	]
	_compass_label.add_theme_color_override("font_color", Color("#a7f4ff") if state == "GUST" else Color("#d5f8ff"))


func _update_control_effect(wind_mps: float, drive_n: float, yaw_nm: float) -> void:
	if _control_effect_label == null:
		return
	if wind_mps < WindCompass.CALM_THRESHOLD_MPS:
		_control_effect_label.text = "NO WIND → NO SAIL DRIVE"
		return
	if drive_n < 35.0:
		_control_effect_label.text = "WIND → SAIL LUFFING → LOW DRIVE"
		return
	var turn := "HOLDING COURSE"
	if yaw_nm > 55.0:
		turn = "TURNING LEFT"
	elif yaw_nm < -55.0:
		turn = "TURNING RIGHT"
	_control_effect_label.text = "WIND → SAIL → %d N DRIVE\n%s" % [roundi(drive_n), turn]

func _wind_from_cardinal(wind_vector: Vector3) -> String:
	var source := -Vector2(wind_vector.x, wind_vector.z)
	if source.length_squared() < 0.001:
		return "—"
	var angle := wrapf(atan2(source.x, -source.y), 0.0, TAU)
	var names: Array[String] = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
	return names[wrapi(roundi(angle / (TAU / 8.0)), 0, names.size())]

func _set_telemetry(key: String, value: String) -> void:
	if _telemetry_labels.has(key):
		(_telemetry_labels[key] as Label).text = value

func _on_settings_changed(snapshot: Dictionary) -> void:
	if _art_button == null:
		return
	var keyboard_hints := _tutorial_device == "keyboard_mouse"
	_art_button.text = "Art style                                      %s%s" % [snapshot.art_style_name, "   [1]" if keyboard_hints else ""]
	_graphics_button.text = "Graphics                                    %s%s" % [snapshot.graphics_quality_name, "   [2]" if keyboard_hints else ""]
	_sea_button.text = "Sea condition                            %s" % snapshot.get("sea_condition_name", "Flat Water")
	_camera_button.text = "View                                      %s" % snapshot.get("camera_view_name", "Chase")
	_realism_button.text = "Sailing realism                         %s%s" % [snapshot.sailing_realism_name, "   [3]" if keyboard_hints else ""]
	_reduced_motion_button.text = "Reduced motion                                %s" % ("ON" if snapshot.reduced_motion else "OFF")
	_camera_shake_button.text = "Camera impact feedback                  %s" % ("ON" if snapshot.camera_shake else "OFF")
	_rumble_button.text = "Controller rumble                            %s" % ("ON" if snapshot.get("controller_rumble", true) else "OFF")
	_high_readability = bool(snapshot.get("high_readability", true))
	_interface_theme.default_font_size = 17 if _high_readability else 15
	_compass.set_high_readability(_high_readability)
	_readability_button.text = "High readability                               %s" % ("ON" if _high_readability else "OFF")
	set_instrumented_hud(bool(snapshot.get("instrumented_hud", false)))
	var volume_percent := roundi(clampf(float(snapshot.master_volume), 0.0, 1.0) * 100.0)
	_volume_slider.set_value_no_signal(volume_percent)
	_volume_value.text = "%d %%" % volume_percent
	_style_chip.text = "%s  •  %s  •  %s sailing" % [snapshot.art_style_name, snapshot.graphics_quality_name, snapshot.sailing_realism_name]
	if _outfit_button != null:
		_rider_lab_button.text = "Open Rider Lab                                      [%s]" % InputBindingsScript.primary_prompt("toggle_customization", _tutorial_device, "C" if keyboard_hints else "BACK")
		_outfit_button.text = "Outfit                                      %s" % str(snapshot.get("outfit_name", "Ocean Pro"))
		_helmet_button.text = "Helmet                                     %s" % str(snapshot.get("helmet_name", "Solar"))
		_skin_button.text = "Skin tone                                  %s" % str(snapshot.get("skin_tone_name", "Warm"))
		_board_livery_button.text = "Board livery                               %s" % str(snapshot.get("board_livery_name", "Pearl Current"))
		_sail_livery_button.text = "Sail livery                                %s" % str(snapshot.get("sail_livery_name", "Signal Coral"))
	var explanations := [
		"Accessible: strong auto-trim and stability help, softer no-go response, gentler gusts.",
		"Balanced: moderate trim and stability help with credible apparent-wind handling.",
		"Simulation: manual trim, minimal stability help, full gust response and strict no-go behavior.",
	]
	_realism_help.text = explanations[clampi(int(snapshot.sailing_realism), 0, 2)]
	if _tutorial != null:
		_tutorial.set_realism(str(snapshot.sailing_realism_name))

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

func _toggle_camera_shake() -> void:
	var settings := _settings()
	if settings != null:
		settings.set_camera_shake(not bool(settings.camera_shake))

func _toggle_controller_rumble() -> void:
	var settings := _settings()
	if settings != null:
		settings.set_controller_rumble(not bool(settings.controller_rumble))

func _set_master_volume_percent(value: float) -> void:
	if _volume_value != null:
		_volume_value.text = "%d %%" % roundi(value)
	var settings := _settings()
	if settings != null:
		settings.set_master_volume(value / 100.0)

func _toggle_readability() -> void:
	var settings := _settings()
	if settings != null:
		settings.set_high_readability(not bool(settings.high_readability))

func _cycle_outfit() -> void:
	if _profile_director != null and is_instance_valid(_profile_director):
		_profile_director.call("cycle_cosmetic", "outfit")
		return
	var settings := _settings()
	if settings != null:
		settings.set_outfit_style(int(settings.outfit_style) + 1)

func _cycle_helmet() -> void:
	var settings := _settings()
	if settings != null:
		settings.set_helmet_style(int(settings.helmet_style) + 1)

func _cycle_skin_tone() -> void:
	var settings := _settings()
	if settings != null:
		settings.set_skin_tone(int(settings.skin_tone) + 1)

func _cycle_board_livery() -> void:
	if _profile_director != null and is_instance_valid(_profile_director):
		_profile_director.call("cycle_cosmetic", "board")
		return
	var settings := _settings()
	if settings != null:
		settings.set_board_livery(int(settings.board_livery) + 1)

func _cycle_sail_livery() -> void:
	if _profile_director != null and is_instance_valid(_profile_director):
		_profile_director.call("cycle_cosmetic", "sail")
		return
	var settings := _settings()
	if settings != null:
		settings.set_sail_livery(int(settings.sail_livery) + 1)

func _set_settings_visible(enabled: bool) -> void:
	if enabled and _customization_panel != null:
		_customization_panel.visible = false
	_settings_panel.visible = enabled
	_settings_owns_pause = enabled
	get_tree().paused = enabled
	if enabled:
		_art_button.grab_focus()
	else:
		_art_button.release_focus()

func _set_customization_visible(enabled: bool) -> void:
	if enabled and _settings_panel != null:
		_settings_panel.visible = false
	_customization_panel.visible = enabled
	_settings_owns_pause = enabled
	get_tree().paused = enabled
	if enabled:
		_outfit_button.grab_focus()
	else:
		_outfit_button.release_focus()

func _exit_tree() -> void:
	if _settings_owns_pause and get_tree() != null:
		get_tree().paused = false
		_settings_owns_pause = false

func _settings() -> Node:
	return get_node_or_null("/root/GameSettings")

func _events() -> Node:
	return get_node_or_null("/root/GameEvents")
