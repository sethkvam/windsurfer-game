extends "res://ui/hud/hud_panel.gd"

## First-ride tutorial card. Feeds observed gameplay to the pure
## TutorialController and renders its snapshots with the active device's
## control prompts. Shown only during a first ride.

## The player skipped or dismissed the tutorial.
signal dismissed()

const InputBindingsScript := preload("res://core/input_bindings.gd")
const TutorialControllerScript := preload("res://ui/tutorial_controller.gd")

var _tutorial: TutorialController
var _activity_id := "freeride"
var _activity_phase := "play"
# True while a first ride is running, and by default until the activity
# director says otherwise so tests and captures keep the card visible.
var _first_ride := true
var _title: Label
var _progress: ProgressBar
var _instruction: Label
var _detail: Label
var _advanced_button: Button
var _skip_button: Button

func _init() -> void:
	super()
	name = "TutorialPanel"
	set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	position = Vector2(20.0, -226.0)
	custom_minimum_size = Vector2(650.0, 206.0)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	add_child(column)
	var header := HBoxContainer.new()
	column.add_child(header)
	_title = caption_label("LEARN TO RIDE", 13, Color("#88ecff"))
	_title.name = "TutorialTitle"
	_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title)
	header.add_child(caption_label("FIRST RIDE", 11, Color("#a8bdc7")))
	_instruction = Label.new()
	_instruction.name = "TutorialInstruction"
	_instruction.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_instruction.add_theme_font_size_override("font_size", 20)
	column.add_child(_instruction)
	_detail = help_label("")
	_detail.name = "TutorialDetail"
	column.add_child(_detail)
	_progress = meter("TutorialProgress", 0.0, 8.0)
	column.add_child(_progress)
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	column.add_child(actions)
	_advanced_button = Button.new()
	_advanced_button.name = "TutorialTechnique"
	_advanced_button.text = "Show technique"
	_advanced_button.pressed.connect(_toggle_advanced)
	actions.add_child(_advanced_button)
	_skip_button = Button.new()
	_skip_button.name = "TutorialSkip"
	_skip_button.text = "Skip tutorial"
	_skip_button.pressed.connect(skip)
	actions.add_child(_skip_button)
	_tutorial = TutorialControllerScript.new()
	_tutorial.changed.connect(_render)

func _ready() -> void:
	_listen(&"maneuver_completed", _on_maneuver_completed)
	_listen(&"recovery_completed", _tutorial.observe_recovery_completed)
	_listen(&"gate_cleared", _on_gate_cleared)
	_listen(&"trick_landed", _on_trick_landed)

## Returns a detached copy of the current tutorial state snapshot.
func snapshot() -> Dictionary:
	return _tutorial.snapshot()

## Resets tutorial progress back to the opening lesson.
func reset() -> void:
	_tutorial.reset()

## Hides the tutorial card and notifies the owner to end gate practice too.
func skip() -> void:
	_tutorial.skip()
	dismissed.emit()

## Forwards live sailing telemetry to the tutorial progression controller.
func show_telemetry(data: Dictionary) -> void:
	_tutorial.observe_telemetry(data)

## Updates tack coaching copy when sailing realism changes.
func apply_settings(snapshot: Dictionary) -> void:
	_tutorial.set_realism(str(snapshot.sailing_realism_name))

## Refreshes keyboard/mouse and controller prompt labels for the active device.
func refresh_prompts(device: String) -> void:
	_tutorial.set_control_labels("keyboard_mouse", _device_labels("keyboard_mouse", {
		"sail_out": "W",
		"sail_in": "S",
		"steer_left": "A",
		"steer_right": "D",
		"jump": "SPACE",
	}))
	_tutorial.set_control_labels("controller", _device_labels("controller", {
		"sail_out": "RIGHT STICK ↑",
		"sail_in": "RIGHT STICK ↓",
		"steer_left": "LEFT STICK ←",
		"steer_right": "LEFT STICK →",
		"jump": "A",
	}))
	_tutorial.set_device(device)

## Shows the card only during a first ride, which the activity director owns
## together with its gate practice course. Plain Freeride shows no lesson it
## cannot finish.
func set_activity_context(activity_id: String, phase: String, tutorial_course_active: bool) -> void:
	_activity_id = activity_id
	_activity_phase = phase
	_first_ride = tutorial_course_active
	_render(_tutorial.snapshot())

func _device_labels(device: String, defaults: Dictionary) -> Dictionary:
	var sail_away := InputBindingsScript.primary_prompt("sail_out", device, str(defaults.sail_out))
	var sail_toward := InputBindingsScript.primary_prompt("sail_in", device, str(defaults.sail_in))
	var pivot_left := InputBindingsScript.primary_prompt("steer_left", device, str(defaults.steer_left))
	var pivot_right := InputBindingsScript.primary_prompt("steer_right", device, str(defaults.steer_right))
	return {
		"sail_away": sail_away,
		"sail_toward": sail_toward,
		"trim": "%s / %s" % [sail_away, sail_toward],
		"pivot_left": pivot_left,
		"pivot_right": pivot_right,
		"steer": "%s / %s" % [pivot_left, pivot_right],
		"jump": InputBindingsScript.primary_prompt("jump", device, str(defaults.jump)),
	}

func _on_maneuver_completed(kind: String, _to_tack: String) -> void:
	_tutorial.observe_maneuver_completed(kind)

func _on_gate_cleared(_gate_index: int, _gate_count: int, _split_seconds: float) -> void:
	_tutorial.observe_gate_cleared()

func _on_trick_landed(_label: String, _score: int, _combo_count: int, _total_score: int) -> void:
	_tutorial.observe_trick_landed()

func _toggle_advanced() -> void:
	_tutorial.set_advanced(not bool(_tutorial.snapshot().get("advanced", false)))

func _render(snapshot: Dictionary) -> void:
	visible = bool(snapshot.get("visible", true)) and _first_ride and _activity_id == "freeride" and _activity_phase == "play"
	if not visible:
		return
	var complete := bool(snapshot.get("complete", false))
	_title.text = "FIRST RIDE COMPLETE" if complete else "LEARN TO RIDE  •  %s" % str(snapshot.get("title", "FIRST RIDE")).to_upper()
	_instruction.text = str(snapshot.get("instruction", ""))
	var detail := str(snapshot.get("detail", ""))
	var advanced_detail := str(snapshot.get("advanced_detail", ""))
	if bool(snapshot.get("advanced", false)) and not advanced_detail.is_empty():
		detail += "\n" + advanced_detail
	_detail.text = detail
	_detail.visible = not detail.is_empty()
	_progress.value = clampf(float(snapshot.get("progress_ratio", 0.0)), 0.0, 1.0) * 100.0
	_advanced_button.visible = not complete and not advanced_detail.is_empty()
	_advanced_button.text = "Hide technique" if bool(snapshot.get("advanced", false)) else "Show technique"
	_skip_button.text = "Dismiss" if complete else "Skip tutorial"
