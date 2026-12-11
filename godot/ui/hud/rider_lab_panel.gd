extends "res://ui/hud/hud_panel.gd"

## Rider Lab panel for cosmetic appearance cycling. Choices go through the
## ProfileDirector when one is present so they persist, otherwise straight to
## GameSettings.

## Emitted when the player finishes editing cosmetics and closes the panel.
signal close_requested()

## Optional ProfileDirector used to persist profile-tracked cosmetic choices.
var profile_director: Node
var _outfit_button: Button
var _helmet_button: Button
var _skin_button: Button
var _board_livery_button: Button
var _sail_livery_button: Button

func _init() -> void:
	super()
	name = "RiderLab"
	set_anchors_preset(Control.PRESET_CENTER)
	position = Vector2(-310.0, -300.0)
	custom_minimum_size = Vector2(620.0, 600.0)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	add_child(column)
	column.add_child(caption_label("RIDER LAB  /  LIVE LOADOUT", 24, Color("#8eeaff")))
	column.add_child(help_label("Build a distinct rider without changing speed, wind, balance, scoring, or collision. Every choice updates the real character and equipment behind this panel."))
	column.add_child(HSeparator.new())
	_outfit_button = option_button(column, "Outfit", _cycle.bind("outfit", "outfit_style", "set_outfit_style"))
	_outfit_button.name = "Outfit"
	column.add_child(help_label("Changes wetsuit panels and impact-vest colors while retaining authored fabric finishes."))
	_helmet_button = option_button(column, "Helmet", _cycle.bind("", "helmet_style", "set_helmet_style"))
	column.add_child(help_label("Choose a colorway or ride without the helmet visual; this is cosmetic only."))
	_skin_button = option_button(column, "Skin tone", _cycle.bind("", "skin_tone", "set_skin_tone"))
	_board_livery_button = option_button(column, "Board livery", _cycle.bind("board", "board_livery", "set_board_livery"))
	_board_livery_button.name = "BoardLivery"
	column.add_child(help_label("Retints the composite shell and graphics without flattening EVA, carbon, or hardware."))
	_sail_livery_button = option_button(column, "Sail livery", _cycle.bind("sail", "sail_livery", "set_sail_livery"))
	column.add_child(help_label("Changes the reactive sail palette; pressure, camber, gust response, and trim remain live."))
	var close := Button.new()
	close.text = "Apply loadout and return to sailing"
	close.pressed.connect(close_requested.emit)
	column.add_child(close)

## Shows or hides the Rider Lab panel and updates keyboard/gamepad focus.
func set_open(enabled: bool) -> void:
	visible = enabled
	if enabled:
		_outfit_button.grab_focus()
	else:
		_outfit_button.release_focus()

## Refreshes cosmetic button labels from the active settings snapshot.
func apply_settings(snapshot: Dictionary) -> void:
	_outfit_button.text = "Outfit                                      %s" % str(snapshot.get("outfit_name", "Ocean Pro"))
	_helmet_button.text = "Helmet                                     %s" % str(snapshot.get("helmet_name", "Solar"))
	_skin_button.text = "Skin tone                                  %s" % str(snapshot.get("skin_tone_name", "Warm"))
	_board_livery_button.text = "Board livery                               %s" % str(snapshot.get("board_livery_name", "Pearl Current"))
	_sail_livery_button.text = "Sail livery                                %s" % str(snapshot.get("sail_livery_name", "Signal Coral"))

# Profile-tracked cosmetics (outfit, board, sail) cycle through the profile.
# The rest cycle the GameSettings value directly.
func _cycle(profile_slot: String, property: StringName, setter: StringName) -> void:
	if not profile_slot.is_empty() and is_instance_valid(profile_director):
		profile_director.call("cycle_cosmetic", profile_slot)
		return
	var settings := _settings()
	if settings != null:
		settings.call(setter, int(settings.get(property)) + 1)
