extends "res://ui/hud/hud_panel.gd"

## Bottom-centre strip of the controls live in the current activity and phase,
## labelled for the last-used device. It lists what the wind and control map
## does not: the sail and steering keys stay there, lit while held.
##
## In the Fading setting, each control dims once the player has used it, and
## the strip fades when all are used or after FADE_AFTER_SECONDS of play. It
## returns after a pause, a device change, a new attempt or newly live
## controls. Always shown keeps it up; Hidden never shows it.

const InputBindingsScript := preload("res://core/input_bindings.gd")
const ActivityCatalogScript := preload("res://gameplay/activity_catalog.gd")
const PauseScript := preload("res://core/pause.gd")
const GameSettingsScript := preload("res://core/game_settings.gd")

## The strip's controls in display order. `group` says when one is live:
## `sailing` everywhere, `tricks` where the activity is `freestyle`, `weapons`
## while weapons are live. One control may cover a pair of actions (the grabs).
## To list a new action, add a row here.
const CONTROLS: Array[Dictionary] = [
	{"id": "pump", "actions": [&"pump"], "caption": "PUMP", "group": "sailing"},
	{"id": "jump", "actions": [&"jump"], "caption": "JUMP", "group": "sailing"},
	{"id": "boost", "actions": [&"boost"], "caption": "BOOST", "group": "sailing"},
	{"id": "grab", "actions": [&"trick_grab_left", &"trick_grab_right"], "caption": "GRAB", "group": "tricks"},
	{"id": "signature", "actions": [&"trick_signature"], "caption": "SIGNATURE", "group": "tricks"},
	{"id": "fire", "actions": [&"combat_fire"], "caption": "FIRE", "group": "weapons"},
	{"id": "reload", "actions": [&"combat_reload"], "caption": "RELOAD", "group": "weapons"},
	{"id": "cycle_weapon", "actions": [&"cycle_weapon"], "caption": "WEAPON", "group": "weapons"},
]
## Seconds of unpaused play before a fading strip fades on its own.
const FADE_AFTER_SECONDS := 25.0
## Seconds a fade out or back in takes; reduced motion makes it immediate.
const FADE_SECONDS := 0.6
## Strip width at the 1440 x 900 canvas: clear of the trick card and combat
## panel on the right. A long list wraps to a second row and grows upward.
const STRIP_WIDTH := 600.0
const USED_ALPHA := 0.4

var _device := "keyboard_mouse"
var _mode: int = GameSettingsScript.ControlStrip.FADING
var _reduced_motion := false
var _high_readability := true
var _activity_id := ""
var _phase := ""
var _tutorial := false
var _weapons_live := false
var _live: Array[String] = []
var _used: Dictionary = {}
var _shown_seconds := 0.0
var _alpha := 1.0
var _paused := false
var _row: HFlowContainer
var _chips: Dictionary = {}


func _init() -> void:
	super()
	name = "ControlStrip"
	add_theme_stylebox_override("panel", panel_style(Color(0.015, 0.035, 0.06, 0.82), 12, 12.0, 8.0))
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	offset_left = -STRIP_WIDTH * 0.5
	offset_right = STRIP_WIDTH * 0.5
	offset_top = -20.0
	offset_bottom = -20.0
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	_row = HFlowContainer.new()
	_row.name = "ControlStripRow"
	_row.alignment = FlowContainer.ALIGNMENT_CENTER
	_row.add_theme_constant_override("h_separation", 16)
	_row.add_theme_constant_override("v_separation", 6)
	add_child(_row)
	visible = false


## The ids of the CONTROLS live in `activity_id` during `phase`, in display
## order: none outside countdown and play or on the Warboard, sailing controls
## everywhere else, tricks where the activity is `freestyle`, and weapons
## while `weapons_live`.
static func live_controls(activity_id: String, phase: String, weapons_live: bool) -> Array[String]:
	var result: Array[String] = []
	if phase not in ["countdown", "play"] or activity_id == "warboard":
		return result
	var freestyle := bool(ActivityCatalogScript.find(activity_id).get("freestyle", false))
	for control: Dictionary in CONTROLS:
		var group := str(control.group)
		if group == "sailing" or (group == "tricks" and freestyle) or (group == "weapons" and weapons_live):
			result.append(str(control.id))
	return result


## Returns the key label for control `id` on `device`, joining a pair of
## actions such as the grabs as "Q / E".
static func prompt(id: String, device: String) -> String:
	for control: Dictionary in CONTROLS:
		if str(control.id) != id:
			continue
		var labels: Array[String] = []
		for action: StringName in control.actions:
			labels.append(InputBindingsScript.primary_prompt(action, device, "—"))
		return " / ".join(labels)
	return ""


## The ids currently listed, in display order.
func listed_controls() -> Array[String]:
	return _live.duplicate()


## The ids the player has used since the strip last came back.
func used_controls() -> Array[String]:
	var result: Array[String] = []
	for id in _live:
		if _used.has(id):
			result.append(id)
	return result


## The key label shown for control `id`, or empty when it is not listed.
func shown_prompt(id: String) -> String:
	var chip: Control = _chips.get(id)
	return (chip.get_node("Key") as Label).text if chip != null else ""


## Whether the strip is on screen, not faded out or hidden.
func is_showing() -> bool:
	return visible and modulate.a > 0.01


func set_activity_context(activity_id: String, phase: String, tutorial_course_active: bool) -> void:
	var new_attempt := activity_id != _activity_id or (phase in ["countdown", "play"] and _phase not in ["countdown", "play"])
	_activity_id = activity_id
	_phase = phase
	# The first-ride card teaches these controls itself.
	_tutorial = tutorial_course_active
	if phase != "play":
		_weapons_live = false
	_rebuild()
	if new_attempt:
		_bring_back()


func show_telemetry(data: Dictionary) -> void:
	var live := bool(data.get("combat_live", false)) and _phase == "play"
	if live == _weapons_live:
		return
	_weapons_live = live
	var before := _live.duplicate()
	_rebuild()
	if _live.any(func(id: String) -> bool: return id not in before):
		_bring_back()


func refresh_prompts(device: String) -> void:
	var changed := device != _device
	_device = device
	for id in _chips:
		(_chips[id].get_node("Key") as Label).text = prompt(id, _device)
	# A remap relabels in place; a new device brings the strip back.
	if changed:
		_bring_back()


func apply_settings(snapshot: Dictionary) -> void:
	_mode = clampi(int(snapshot.get("control_strip", _mode)), 0, GameSettingsScript.CONTROL_STRIP_NAMES.size() - 1)
	_reduced_motion = bool(snapshot.get("reduced_motion", _reduced_motion))
	var readable := bool(snapshot.get("high_readability", _high_readability))
	if readable != _high_readability:
		_high_readability = readable
		_rebuild(true)
	_apply_visibility()


func _input(event: InputEvent) -> void:
	if _phase != "play" or _paused or PauseScript.input_blocked_for(self):
		return
	for control: Dictionary in CONTROLS:
		var id := str(control.id)
		if id not in _live or _used.has(id):
			continue
		for action: StringName in control.actions:
			if InputMap.has_action(action) and event.is_action_pressed(action):
				_mark_used(id)
				break


func _process(delta: float) -> void:
	advance(delta)


## Steps the fade clock: notices a pause ending, counts play time toward the
## timed fade and moves the strip's opacity toward its target.
func advance(delta: float) -> void:
	var paused_now := PauseScript.held_by_player_for(self) or PauseScript.input_blocked_for(self)
	if _paused and not paused_now:
		_bring_back()
	_paused = paused_now
	if _phase == "play" and not _paused and _mode == GameSettingsScript.ControlStrip.FADING:
		_shown_seconds += delta
	var target := 1.0 if _wants_showing() else 0.0
	_alpha = target if _reduced_motion else move_toward(_alpha, target, delta / FADE_SECONDS)
	_apply_visibility()


func _wants_showing() -> bool:
	if _mode == GameSettingsScript.ControlStrip.HIDDEN:
		return false
	if _mode == GameSettingsScript.ControlStrip.ALWAYS_SHOWN:
		return true
	return _shown_seconds < FADE_AFTER_SECONDS and _used.size() < _live.size()


func _apply_visibility() -> void:
	modulate.a = _alpha
	visible = not _live.is_empty() and not _tutorial and _mode != GameSettingsScript.ControlStrip.HIDDEN and _alpha > 0.0


func _bring_back() -> void:
	_used.clear()
	_shown_seconds = 0.0
	for chip in _chips.values():
		(chip as Control).modulate.a = 1.0
	_apply_visibility()


func _mark_used(id: String) -> void:
	_used[id] = true
	if _mode == GameSettingsScript.ControlStrip.FADING and _chips.has(id):
		(_chips[id] as Control).modulate.a = USED_ALPHA


# Rebuilds the chips when the live list (or, with `restyle`, the type size)
# changes, keeping which controls were already used.
func _rebuild(restyle := false) -> void:
	var live := live_controls(_activity_id, _phase, _weapons_live)
	if live == _live and not restyle:
		_apply_visibility()
		return
	_live = live
	for id in _used.keys():
		if id not in _live:
			_used.erase(id)
	for chip in _chips.values():
		_row.remove_child(chip)
		(chip as Node).queue_free()
	_chips.clear()
	for control: Dictionary in CONTROLS:
		var id := str(control.id)
		if id in _live:
			_chips[id] = _make_chip(id, str(control.caption))
			_row.add_child(_chips[id])
			if _used.has(id) and _mode == GameSettingsScript.ControlStrip.FADING:
				(_chips[id] as Control).modulate.a = USED_ALPHA
	_apply_visibility()


func _make_chip(id: String, caption: String) -> HBoxContainer:
	var chip := HBoxContainer.new()
	chip.name = "Control_%s" % id
	chip.add_theme_constant_override("separation", 6)
	var key_size := 14 if _high_readability else 12
	var key := caption_label(prompt(id, _device), key_size, Color("#f3fbff"))
	key.name = "Key"
	key.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	var style := panel_style(Color(0.06, 0.11, 0.16, 0.96), 6, 7.0, 2.0, 1, Color("#88ecff"))
	key.add_theme_stylebox_override("normal", style)
	chip.add_child(key)
	var label := caption_label(caption, key_size - 1, Color("#d5e7ec") if _high_readability else Color("#b9cbd1"))
	label.name = "Caption"
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	chip.add_child(label)
	return chip
