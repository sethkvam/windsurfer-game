class_name GameHUD
extends CanvasLayer

## Responsive in-play HUD shell. The simulation only publishes data, and this
## layer owns no gameplay state. Each concern lives in its own panel under
## ui/hud/, and the shell feeds every panel the same telemetry snapshot,
## settings snapshot, input device, and activity context.
##
## To add a panel, extend res://ui/hud/hud_panel.gd, override the hooks it needs
## and add it in _build_interface(). The HUD is one CanvasLayer, so setting
## visible = false hides all of it at once.

## Emitted when Settings opens the Controls remap overlay.
signal controls_requested()
## Emitted when Settings asks to restart the first-ride tutorial so the activity
## director starts Freeride with gate practice.
signal first_ride_requested()
## Emitted when the player skips or dismisses the first-ride tutorial.
signal first_ride_dismissed()

const HudPanelScript := preload("res://ui/hud/hud_panel.gd")
const SailingTelemetryPanel := preload("res://ui/hud/sailing_telemetry_panel.gd")
const WindControlPanel := preload("res://ui/hud/wind_control_panel.gd")
const CoursePanel := preload("res://ui/hud/course_panel.gd")
const SkillTrialPanel := preload("res://ui/hud/skill_trial_panel.gd")
const TrickPanel := preload("res://ui/hud/trick_panel.gd")
const EventToast := preload("res://ui/hud/event_toast.gd")
const TutorialCard := preload("res://ui/hud/tutorial_card.gd")
const SettingsPanel := preload("res://ui/hud/settings_panel.gd")
const RiderLabPanel := preload("res://ui/hud/rider_lab_panel.gd")
const ControlStrip := preload("res://ui/hud/control_strip.gd")
const PauseScript := preload("res://core/pause.gd")
const MoveCoachScript := preload("res://ui/move_coach.gd")
## The HUD's layer, under the activity screens (30) and progress (40).
const HUD_LAYER := 20
## While Settings or the Rider Lab is open: above the activity selector and
## progress, below Controls (45), which Settings opens on top of itself.
const OVERLAY_LAYER := 42

var _panels: Array[HudPanelScript] = []
var _telemetry: SailingTelemetryPanel
var _tutorial: TutorialCard
var _settings_panel: SettingsPanel
var _rider_lab: RiderLabPanel
var _event_toast: EventToast
var _style_chip: Label
var _interface_theme: Theme
var _device := "keyboard_mouse"
var _instrumented_hud := false

func _ready() -> void:
	layer = HUD_LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_interface()
	var events := get_node_or_null("/root/GameEvents")
	if events != null and not events.telemetry_updated.is_connected(_on_telemetry):
		events.telemetry_updated.connect(_on_telemetry)
	if events != null and not events.style_applied.is_connected(_on_settings_changed):
		events.style_applied.connect(_on_settings_changed)
	var settings := _settings()
	if settings != null and not settings.settings_changed.is_connected(_on_settings_changed):
		settings.settings_changed.connect(_on_settings_changed)
	if settings != null:
		_on_settings_changed(settings.snapshot())
	_tutorial.reset()
	refresh_input_labels()

func _input(event: InputEvent) -> void:
	var next_device := _device
	if event is InputEventJoypadButton and event.pressed:
		next_device = "controller"
	elif event is InputEventJoypadMotion and absf(event.axis_value) >= 0.35:
		next_device = "controller"
	elif event is InputEventKey and event.pressed:
		next_device = "keyboard_mouse"
	elif event is InputEventMouseButton and event.pressed:
		next_device = "keyboard_mouse"
	if next_device != _device:
		_device = next_device
		refresh_input_labels()

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_settings"):
		var pause := PauseScript.of(self)
		if pause != null and pause.has_modal():
			# Esc closes only the top overlay (Controls over Settings, say).
			pause.close_top()
		elif _rider_lab.visible:
			_set_customization_visible(false)
		else:
			_set_settings_visible(not _settings_panel.visible)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("toggle_customization"):
		# Controls or Progress on top owns the keys, or the Rider Lab would open
		# underneath it.
		var pause := PauseScript.of(self)
		if pause == null or pause.top_modal() in [&"", PauseScript.SETTINGS, PauseScript.RIDER_LAB]:
			_set_customization_visible(not _rider_lab.visible)
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("cycle_art_style"):
		_settings_panel.cycle_art()
	elif event.is_action_pressed("cycle_graphics"):
		_settings_panel.cycle_graphics()
	elif event.is_action_pressed("cycle_realism"):
		_settings_panel.cycle_realism()

## Connects the Rider Lab panel to profile_director so cosmetic choices persist.
func set_profile_director(profile_director: Node) -> void:
	_rider_lab.profile_director = profile_director

## Points the named-move prompts at the local `rider` (a WindSurfer) and the
## moves `profile_director` records as landed.
func set_move_prompt_sources(rider: Node, profile_director: Node) -> void:
	_event_toast.set_move_prompt_sources(
		func() -> Dictionary: return MoveCoachScript.rider_facts(rider) if is_instance_valid(rider) else {},
		func() -> Array: return profile_director.landed_moves() if is_instance_valid(profile_director) else []
	)

## Shows or hides diagnostic telemetry rows and updates the Settings toggle label.
func set_instrumented_hud(enabled: bool) -> void:
	_instrumented_hud = enabled
	_telemetry.set_instrumented(enabled)
	_settings_panel.show_instrumented_hud(enabled)

## Returns true when Instrumented HUD diagnostic rows are currently shown.
func is_instrumented_hud_enabled() -> bool:
	return _instrumented_hud

## Broadcasts the active activity, phase, and first-ride state to every HUD panel.
func set_activity_context(activity_id: String, phase: String, tutorial_course_active: bool = false) -> void:
	# The activity strip owns the top-center landmark during play. Style and
	# quality remain inspectable in Settings without duplicating that space.
	_style_chip.visible = false
	for panel in _panels:
		panel.set_activity_context(activity_id, phase, tutorial_course_active)

## Resets the first-ride tutorial and closes Settings if it is open.
func restart_tutorial() -> void:
	_tutorial.reset()
	if _settings_panel.visible:
		_set_settings_visible(false)

## Skips the first-ride tutorial card and notifies listeners.
func skip_tutorial() -> void:
	_tutorial.skip()

## Returns a detached snapshot of the current first-ride tutorial state.
func tutorial_snapshot() -> Dictionary:
	return _tutorial.snapshot()

## Re-reads input bindings for the active device. Call after a remap.
func refresh_input_labels() -> void:
	for panel in _panels:
		panel.refresh_prompts(_device)
	var settings := _settings()
	if settings != null:
		_on_settings_changed(settings.snapshot())

func _build_interface() -> void:
	_interface_theme = HudPanelScript.make_theme()
	var safe_area := Control.new()
	safe_area.name = "SafeArea"
	safe_area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	safe_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe_area.theme = _interface_theme
	add_child(safe_area)

	_telemetry = SailingTelemetryPanel.new()
	_tutorial = TutorialCard.new()
	_tutorial.dismissed.connect(first_ride_dismissed.emit)
	_settings_panel = SettingsPanel.new()
	_rider_lab = RiderLabPanel.new()
	_add_panel(safe_area, _telemetry)
	_add_panel(safe_area, WindControlPanel.new())

	_style_chip = Label.new()
	_style_chip.name = "StyleChip"
	_style_chip.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_style_chip.position = Vector2(-180.0, 20.0)
	_style_chip.size = Vector2(360.0, 38.0)
	_style_chip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_style_chip.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_style_chip.add_theme_stylebox_override("normal", HudPanelScript.panel_style(Color(0.02, 0.04, 0.07, 0.82), 14))
	safe_area.add_child(_style_chip)

	_add_panel(safe_area, CoursePanel.new())
	_add_panel(safe_area, SkillTrialPanel.new())
	_event_toast = EventToast.new()
	_add_panel(safe_area, _event_toast)
	_add_panel(safe_area, TrickPanel.new())
	_add_panel(safe_area, ControlStrip.new())
	_add_panel(safe_area, _tutorial)

	_add_panel(safe_area, _settings_panel)
	_settings_panel.close_requested.connect(_set_settings_visible.bind(false))
	_settings_panel.controls_requested.connect(controls_requested.emit)
	_settings_panel.rider_lab_requested.connect(_set_customization_visible.bind(true))
	_settings_panel.tutorial_restart_requested.connect(func() -> void:
		restart_tutorial()
		first_ride_requested.emit())
	_settings_panel.instrumented_hud_toggled.connect(_toggle_instrumented_hud)
	_add_panel(safe_area, _rider_lab)
	_rider_lab.close_requested.connect(_set_customization_visible.bind(false))
	set_instrumented_hud(_instrumented_hud)

func _add_panel(parent: Control, panel: HudPanelScript) -> void:
	parent.add_child(panel)
	_panels.append(panel)

func _on_telemetry(data: Dictionary) -> void:
	for panel in _panels:
		panel.show_telemetry(data)

func _on_settings_changed(snapshot: Dictionary) -> void:
	_interface_theme.default_font_size = 17 if bool(snapshot.get("high_readability", true)) else 15
	_style_chip.text = "%s  •  %s  •  %s sailing" % [snapshot.art_style_name, snapshot.graphics_quality_name, snapshot.sailing_realism_name]
	for panel in _panels:
		panel.apply_settings(snapshot)
	set_instrumented_hud(bool(snapshot.get("instrumented_hud", false)))

func _toggle_instrumented_hud() -> void:
	var next := not _instrumented_hud
	var settings := _settings()
	if settings != null:
		settings.set_instrumented_hud(next)
	else:
		set_instrumented_hud(next)

func _set_settings_visible(enabled: bool) -> void:
	if enabled and _rider_lab.visible:
		_set_customization_visible(false)
	_settings_panel.set_open(enabled)
	_set_overlay(PauseScript.SETTINGS, enabled, _set_settings_visible.bind(false))

func _set_customization_visible(enabled: bool) -> void:
	if enabled and _settings_panel.visible:
		_set_settings_visible(false)
	_rider_lab.set_open(enabled)
	_set_overlay(PauseScript.RIDER_LAB, enabled, _set_customization_visible.bind(false))

# Settings and the Rider Lab are overlays: they pause the game where the room
# can pause (solo), open over the live game online, and sit above the activity
# selector and progress screens so they are never hidden under them.
func _set_overlay(reason: StringName, open: bool, close: Callable) -> void:
	var pause := PauseScript.of(self)
	if pause == null:
		if open:
			PauseScript.hold_for(self, reason)
		else:
			PauseScript.release_for(self, reason)
	elif open:
		pause.open_modal(reason, close)
		if pause.can_pause_room():
			pause.hold(reason)
	else:
		pause.release(reason)
		pause.close_modal(reason)
	layer = OVERLAY_LAYER if (_settings_panel.visible or _rider_lab.visible) else HUD_LAYER

func _exit_tree() -> void:
	var pause := PauseScript.of(self)
	if pause != null:
		for reason in [PauseScript.SETTINGS, PauseScript.RIDER_LAB]:
			pause.release(reason)
			pause.close_modal(reason)

func _settings() -> Node:
	return get_node_or_null("/root/GameSettings")

## Draws the wind field round `rider` on the wind and control map.
func bind_wind_map(rider: WindSurfer) -> void:
	var panel := find_child("WindCompassPanel", true, false)
	if panel != null:
		panel.bind_wind_map(rider)
