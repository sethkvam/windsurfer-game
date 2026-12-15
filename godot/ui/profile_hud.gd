class_name ProfileHUD
extends CanvasLayer

## Presentation-only local progress overlay. Callers provide detached profile
## snapshots and remain solely responsible for persistence and reset behavior.

## Emitted when the player closes the progress overlay.
signal close_requested()
## Emitted after the player confirms resetting all local progress.
signal reset_requested()

const HudPanelScript := preload("res://ui/hud/hud_panel.gd")
const PersonalRecordsScript := preload("res://core/personal_records.gd")
const PauseScript := preload("res://core/pause.gd")
const MODAL_ID := &"progress"

var _root: Control
var _course_personal_best: Label
var _highest_freestyle_score: Label
var _freeride_bests: Label
var _challenge_list: VBoxContainer
var _cosmetics_list: VBoxContainer
var _scroll: ScrollContainer
var _close_button: Button
var _reset_button: Button
var _reset_confirmation: VBoxContainer
var _confirm_reset_button: Button
var _interface_built := false


func _init() -> void:
	visible = false


func _ready() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS
	_ensure_interface()


## Opens the overlay and renders a deep copy of snapshot so later caller
## mutations cannot alter what is shown.
func show_progress(snapshot: Dictionary) -> void:
	var detached: Dictionary = snapshot.duplicate(true)
	_ensure_interface()
	_render_progress(detached)
	_disarm_reset()
	var pause := PauseScript.of(self)
	if pause != null:
		pause.open_modal(MODAL_ID, _on_close_pressed)
	visible = true
	if is_inside_tree():
		_close_button.call_deferred("grab_focus")


func _ensure_interface() -> void:
	if _interface_built:
		return
	_interface_built = true
	_build_interface()


func _build_interface() -> void:
	_root = Control.new()
	_root.name = "ProfileHUDRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var dimmer := ColorRect.new()
	dimmer.name = "ProfileDimmer"
	dimmer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dimmer.color = Color(0.01, 0.025, 0.045, 0.88)
	dimmer.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(dimmer)

	var safe_margin := MarginContainer.new()
	safe_margin.name = "ProfileSafeMargin"
	safe_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["margin_left", "margin_top", "margin_right", "margin_bottom"]:
		safe_margin.add_theme_constant_override(side, 40)
	_root.add_child(safe_margin)

	var panel := PanelContainer.new()
	panel.name = "ProfilePanel"
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_theme_stylebox_override("panel", HudPanelScript.panel_style(Color(Color("173044"), 0.98), 14, 22.0, 22.0, 0))
	safe_margin.add_child(panel)

	var layout := VBoxContainer.new()
	layout.name = "ProfileLayout"
	layout.add_theme_constant_override("separation", 14)
	panel.add_child(layout)

	var header := HBoxContainer.new()
	header.name = "ProfileHeader"
	header.add_theme_constant_override("separation", 18)
	layout.add_child(header)
	var heading_copy := VBoxContainer.new()
	heading_copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading_copy)
	var title := Label.new()
	title.name = "ProfileTitle"
	title.text = "LOCAL RIDER PROGRESS"
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color("88ecff"))
	heading_copy.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "Personal bests, challenges, and cosmetic rewards"
	subtitle.add_theme_font_size_override("font_size", 15)
	subtitle.add_theme_color_override("font_color", Color("b9cbd1"))
	heading_copy.add_child(subtitle)
	_close_button = Button.new()
	_close_button.name = "ProfileClose"
	_close_button.text = "Close"
	_close_button.custom_minimum_size = Vector2(110.0, 44.0)
	_close_button.focus_mode = Control.FOCUS_ALL
	_close_button.pressed.connect(_on_close_pressed)
	header.add_child(_close_button)

	var divider := HSeparator.new()
	layout.add_child(divider)

	_scroll = ScrollContainer.new()
	_scroll.name = "ProfileScroll"
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.focus_mode = Control.FOCUS_ALL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.custom_minimum_size = Vector2(0.0, 360.0)
	layout.add_child(_scroll)
	var body_margin := MarginContainer.new()
	body_margin.name = "ProfileBodyMargin"
	body_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_margin.add_theme_constant_override("margin_right", 12)
	_scroll.add_child(body_margin)
	var body := VBoxContainer.new()
	body.name = "ProfileBody"
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 18)
	body_margin.add_child(body)

	var summary := HBoxContainer.new()
	summary.name = "ProfileSummary"
	summary.add_theme_constant_override("separation", 12)
	body.add_child(summary)
	var course_card := _make_card("CourseBestCard")
	course_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.add_child(course_card)
	var course_box := course_card.get_child(0) as VBoxContainer
	course_box.add_child(_section_title("COURSE PERSONAL BEST", "CourseBestTitle"))
	_course_personal_best = Label.new()
	_course_personal_best.name = "CoursePersonalBest"
	_course_personal_best.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_course_personal_best.add_theme_font_size_override("font_size", 20)
	course_box.add_child(_course_personal_best)

	var freestyle_card := _make_card("FreestyleBestCard")
	freestyle_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary.add_child(freestyle_card)
	var freestyle_box := freestyle_card.get_child(0) as VBoxContainer
	freestyle_box.add_child(_section_title("HIGH FREESTYLE SCORE", "FreestyleBestTitle"))
	_highest_freestyle_score = Label.new()
	_highest_freestyle_score.name = "HighestFreestyleScore"
	_highest_freestyle_score.add_theme_font_size_override("font_size", 24)
	freestyle_box.add_child(_highest_freestyle_score)

	var freeride_card := _make_card("FreerideBestCard")
	freeride_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(freeride_card)
	var freeride_box := freeride_card.get_child(0) as VBoxContainer
	freeride_box.add_child(_section_title("FREERIDE BESTS", "FreerideBestTitle"))
	_freeride_bests = Label.new()
	_freeride_bests.name = "FreerideBests"
	_freeride_bests.add_theme_font_size_override("font_size", 20)
	freeride_box.add_child(_freeride_bests)

	body.add_child(_section_title("CHALLENGES", "ChallengesTitle"))
	_challenge_list = VBoxContainer.new()
	_challenge_list.name = "ChallengeList"
	_challenge_list.add_theme_constant_override("separation", 10)
	body.add_child(_challenge_list)

	body.add_child(_section_title("UNLOCKED COSMETICS", "CosmeticsTitle"))
	_cosmetics_list = VBoxContainer.new()
	_cosmetics_list.name = "UnlockedCosmetics"
	_cosmetics_list.add_theme_constant_override("separation", 5)
	body.add_child(_cosmetics_list)

	var local_note := Label.new()
	local_note.name = "LocalOnlyNote"
	local_note.text = "LOCAL ONLY · Progress stays on this device. No account or cloud service is used."
	local_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	local_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	local_note.add_theme_font_size_override("font_size", 14)
	local_note.add_theme_color_override("font_color", Color("88ecff"))
	layout.add_child(local_note)

	var actions := HBoxContainer.new()
	actions.name = "ProfileActions"
	actions.alignment = BoxContainer.ALIGNMENT_END
	actions.add_theme_constant_override("separation", 10)
	layout.add_child(actions)
	_reset_button = Button.new()
	_reset_button.name = "ResetProgress"
	_reset_button.text = "Reset local progress"
	_reset_button.custom_minimum_size = Vector2(190.0, 44.0)
	_reset_button.focus_mode = Control.FOCUS_ALL
	_reset_button.pressed.connect(_arm_reset)
	actions.add_child(_reset_button)

	_reset_confirmation = VBoxContainer.new()
	_reset_confirmation.name = "ResetConfirmation"
	_reset_confirmation.visible = false
	_reset_confirmation.add_theme_constant_override("separation", 7)
	layout.add_child(_reset_confirmation)
	var warning := Label.new()
	warning.name = "ResetWarning"
	warning.text = "Reset all local bests, challenges, unlocks, settings, and Rider Lab choices? This cannot be undone."
	warning.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	warning.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	warning.add_theme_color_override("font_color", Color("f6ce73"))
	_reset_confirmation.add_child(warning)
	var confirmation_actions := HBoxContainer.new()
	confirmation_actions.alignment = BoxContainer.ALIGNMENT_END
	confirmation_actions.add_theme_constant_override("separation", 10)
	_reset_confirmation.add_child(confirmation_actions)
	var cancel_reset_button := Button.new()
	cancel_reset_button.name = "CancelReset"
	cancel_reset_button.text = "Keep progress"
	cancel_reset_button.focus_mode = Control.FOCUS_ALL
	cancel_reset_button.pressed.connect(_disarm_reset)
	confirmation_actions.add_child(cancel_reset_button)
	_confirm_reset_button = Button.new()
	_confirm_reset_button.name = "ConfirmReset"
	_confirm_reset_button.text = "Confirm permanent reset"
	_confirm_reset_button.focus_mode = Control.FOCUS_ALL
	_confirm_reset_button.pressed.connect(_confirm_reset)
	confirmation_actions.add_child(_confirm_reset_button)

	_close_button.focus_neighbor_bottom = _scroll.get_path()
	_scroll.focus_neighbor_top = _close_button.get_path()
	_scroll.focus_neighbor_bottom = _reset_button.get_path()
	_reset_button.focus_neighbor_top = _scroll.get_path()


func _render_progress(snapshot: Dictionary) -> void:
	_render_course_bests(snapshot.get("course_personal_bests", snapshot.get("course_bests", {})))
	var freestyle := _numeric(snapshot.get("highest_freestyle_score", snapshot.get("freestyle_high_score", 0)), 0.0)
	_highest_freestyle_score.text = "%d points" % maxi(0, roundi(freestyle))
	var top_speed := _numeric(snapshot.get("freeride_top_speed_mps", 0.0), 0.0)
	var longest_plane := _numeric(snapshot.get("freeride_longest_plane_seconds", 0.0), 0.0)
	_freeride_bests.text = "Top speed · %s\nLongest plane · %s" % [
		PersonalRecordsScript.format_knots(top_speed) if top_speed > 0.0 else "—",
		PersonalRecordsScript.format_duration(longest_plane) if longest_plane > 0.0 else "—",
	]
	var challenges_value: Variant = snapshot.get("challenges", [])
	_render_challenges(challenges_value if challenges_value is Array else [])
	var cosmetics_value: Variant = snapshot.get("unlocked_cosmetics", [])
	_render_cosmetics(cosmetics_value if cosmetics_value is Array else [])
	_scroll.scroll_vertical = 0


func _render_course_bests(value: Variant) -> void:
	var lines: Array[String] = []
	if value is Dictionary:
		var keys := (value as Dictionary).keys()
		keys.sort()
		for raw_key in keys:
			var seconds := _numeric((value as Dictionary).get(raw_key), -1.0)
			if seconds >= 0.0:
				lines.append("%s · %s" % [_display_key(str(raw_key)), PersonalRecordsScript.format_lap_time(seconds)])
	else:
		var seconds := _numeric(value, -1.0)
		if seconds >= 0.0:
			lines.append("Windward Circuit · %s" % PersonalRecordsScript.format_lap_time(seconds))
	_course_personal_best.text = "No course time recorded yet." if lines.is_empty() else "\n".join(lines)


func _render_challenges(challenges: Array) -> void:
	_clear_children(_challenge_list)
	var rendered := 0
	for value in challenges:
		if not value is Dictionary:
			continue
		var challenge: Dictionary = (value as Dictionary).duplicate(true)
		var challenge_title := str(challenge.get("name", challenge.get("title", "Challenge")))
		var key := _node_key(str(challenge.get("id", challenge_title)))
		var card := _make_card("Challenge_%s_Card" % key)
		_challenge_list.add_child(card)
		var content := card.get_child(0) as VBoxContainer
		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 12)
		content.add_child(top)
		var challenge_name := Label.new()
		challenge_name.name = "Challenge_%s_Name" % key
		challenge_name.text = challenge_title
		challenge_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		challenge_name.add_theme_font_size_override("font_size", 18)
		challenge_name.add_theme_color_override("font_color", Color("d8f8ff"))
		top.add_child(challenge_name)
		var completed := bool(challenge.get("completed", false))
		var status := Label.new()
		status.name = "Challenge_%s_Status" % key
		status.text = "COMPLETE" if completed else "IN PROGRESS"
		status.add_theme_color_override("font_color", Color("8de3a4") if completed else Color("f6ce73"))
		top.add_child(status)
		var objective := Label.new()
		objective.name = "Challenge_%s_Objective" % key
		objective.text = str(challenge.get("objective", ""))
		objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		objective.add_theme_color_override("font_color", Color("b9cbd1"))
		content.add_child(objective)
		var progress := maxf(0.0, _numeric(challenge.get("progress", 0), 0.0))
		var target := maxf(0.0, _numeric(challenge.get("target", 1), 1.0))
		var progress_row := HBoxContainer.new()
		progress_row.add_theme_constant_override("separation", 10)
		content.add_child(progress_row)
		var progress_bar := ProgressBar.new()
		progress_bar.name = "Challenge_%s_ProgressBar" % key
		progress_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		progress_bar.custom_minimum_size = Vector2(0.0, 13.0)
		progress_bar.show_percentage = false
		progress_bar.min_value = 0.0
		progress_bar.max_value = maxf(1.0, target)
		progress_bar.value = progress_bar.max_value if completed and target <= 0.0 else minf(progress, progress_bar.max_value)
		progress_row.add_child(progress_bar)
		var progress_label := Label.new()
		progress_label.name = "Challenge_%s_Progress" % key
		progress_label.text = "%s / %s" % [_format_number(progress), _format_number(target)]
		progress_label.custom_minimum_size = Vector2(90.0, 0.0)
		progress_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		progress_row.add_child(progress_label)
		var reward_value: Variant = challenge.get("reward_label", challenge.get("reward", "—"))
		var reward := Label.new()
		reward.name = "Challenge_%s_Reward" % key
		reward.text = "Reward: %s%s" % [_display_value(reward_value), " · UNLOCKED" if completed else ""]
		reward.add_theme_color_override("font_color", Color("88ecff"))
		content.add_child(reward)
		rendered += 1
	if rendered == 0:
		var empty := Label.new()
		empty.name = "NoChallenges"
		empty.text = "No challenges available yet."
		empty.add_theme_color_override("font_color", Color("b9cbd1"))
		_challenge_list.add_child(empty)


func _render_cosmetics(cosmetics: Array) -> void:
	_clear_children(_cosmetics_list)
	var rendered := 0
	for value in cosmetics:
		var cosmetic_name := _display_value(value)
		if cosmetic_name.is_empty():
			continue
		var cosmetic := Label.new()
		cosmetic.name = "Cosmetic_%s" % _node_key(cosmetic_name)
		cosmetic.text = "• %s" % cosmetic_name
		cosmetic.add_theme_font_size_override("font_size", 16)
		cosmetic.add_theme_color_override("font_color", Color("d8f8ff"))
		_cosmetics_list.add_child(cosmetic)
		rendered += 1
	if rendered == 0:
		var empty := Label.new()
		empty.name = "NoUnlockedCosmetics"
		empty.text = "None yet — complete challenges to earn cosmetic rewards."
		empty.add_theme_color_override("font_color", Color("b9cbd1"))
		_cosmetics_list.add_child(empty)


func _on_close_pressed() -> void:
	_disarm_reset()
	visible = false
	var pause := PauseScript.of(self)
	if pause != null:
		pause.close_modal(MODAL_ID)
	close_requested.emit()


func _arm_reset() -> void:
	_reset_button.visible = false
	_reset_confirmation.visible = true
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


func _make_card(node_name: String) -> PanelContainer:
	var card := PanelContainer.new()
	card.name = node_name
	card.add_theme_stylebox_override("panel", HudPanelScript.panel_style(Color(Color("102536"), 0.96), 9, 13.0, 13.0, 0))
	var content := VBoxContainer.new()
	content.add_theme_constant_override("separation", 7)
	card.add_child(content)
	return card


func _section_title(text: String, node_name: String) -> Label:
	var title := Label.new()
	title.name = node_name
	title.text = text
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color("88ecff"))
	return title


func _clear_children(parent: Node) -> void:
	for child in parent.get_children():
		parent.remove_child(child)
		child.queue_free()


func _display_value(value: Variant) -> String:
	if value is Dictionary:
		var data := value as Dictionary
		return str(data.get("label", data.get("name", data.get("title", data.get("id", "")))))
	return str(value)


func _display_key(value: String) -> String:
	return value.replace("-", " ").replace("_", " ").capitalize()


func _node_key(value: String) -> String:
	var key := value.to_lower().strip_edges()
	for character in [" ", "-", ".", "/", ":"]:
		key = key.replace(character, "_")
	return "item" if key.is_empty() else key


func _numeric(value: Variant, fallback: float) -> float:
	if value is int or value is float:
		return float(value)
	if value is String and (value as String).is_valid_float():
		return (value as String).to_float()
	return fallback


func _format_number(value: float) -> String:
	return "%d" % roundi(value) if is_equal_approx(value, roundf(value)) else "%.1f" % value
