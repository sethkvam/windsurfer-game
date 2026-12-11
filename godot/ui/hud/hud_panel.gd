extends PanelContainer

## Base class for GameHUD panels. GameHUD builds each panel and feeds it the
## same telemetry snapshot, settings snapshot, input device, and activity
## context. Subclasses override only the hooks they need and own their layout,
## formatting, and event subscriptions. Static helpers keep every panel on the
## shared HUD look.

func _init() -> void:
	add_theme_stylebox_override("panel", panel_style(Color(0.015, 0.035, 0.06, 0.88), 14))

## Called with each canonical GameEvents telemetry observation.
func show_telemetry(_data: Dictionary) -> void:
	pass

## Called with each GameSettings or StyleDirector snapshot.
func apply_settings(_snapshot: Dictionary) -> void:
	pass

## Called when the active input device changes or bindings are remapped.
func refresh_prompts(_device: String) -> void:
	pass

## Called when the active activity, phase, or first-ride gate course changes.
func set_activity_context(_activity_id: String, _phase: String, _tutorial_course_active: bool) -> void:
	pass

## Builds the shared UI theme for HUD panels and overlays.
static func make_theme(font_size: int = 17) -> Theme:
	var result := Theme.new()
	result.default_font_size = font_size
	result.set_color("font_color", "Label", Color("#f3fbff"))
	result.set_color("font_color", "Button", Color("#f3fbff"))
	result.set_stylebox("normal", "Button", panel_style(Color(0.06, 0.11, 0.16, 0.96), 9))
	result.set_stylebox("hover", "Button", panel_style(Color(0.09, 0.25, 0.31, 1.0), 9))
	result.set_stylebox("pressed", "Button", panel_style(Color(0.12, 0.38, 0.43, 1.0), 9))
	return result

## Builds a rounded StyleBoxFlat with configurable padding and optional border.
static func panel_style(
	color: Color,
	radius: int,
	margin_x: float = 16.0,
	margin_y: float = 12.0,
	border_width: int = 1,
	border_color: Color = Color(0.34, 0.75, 0.82, 0.34)
) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border_color
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(radius)
	style.content_margin_left = margin_x
	style.content_margin_right = margin_x
	style.content_margin_top = margin_y
	style.content_margin_bottom = margin_y
	return style

## Creates a left-aligned button wired to callback and appends it to parent.
static func option_button(parent: VBoxContainer, caption: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = caption
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.pressed.connect(callback)
	parent.add_child(button)
	return button

## Creates a muted, word-wrapped helper label.
static func help_label(value: String) -> Label:
	var label := Label.new()
	label.text = value
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Color("#b9cbd1"))
	return label

## Creates a styled label with the given font size and text color.
static func caption_label(text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label

## Creates a compact percentage-free ProgressBar spanning min_value to 100.
static func meter(node_name: String, min_value: float, height: float) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.name = node_name
	bar.min_value = min_value
	bar.max_value = 100.0
	bar.value = 0.0
	bar.show_percentage = false
	bar.custom_minimum_size.y = height
	return bar

# Subscribes once to a GameEvents signal when GameEvents is present.
func _listen(signal_name: StringName, callback: Callable) -> void:
	var events := get_node_or_null("/root/GameEvents")
	if events != null and not events.is_connected(signal_name, callback):
		events.connect(signal_name, callback)

func _settings() -> Node:
	return get_node_or_null("/root/GameSettings")
