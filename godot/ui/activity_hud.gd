class_name ActivityHUD
extends CanvasLayer

## Presentation-only shell for selecting an activity and showing its match flow.
## The activity director owns authority, timing, and state transitions. This HUD
## receives detached snapshots and emits the player's intent.

## Emitted when the player starts an activity in solo mode.
signal solo_requested(activity_id: String)
## Emitted when the player opens multiplayer setup for an activity.
signal multiplayer_requested(activity_id: String)
## Emitted when the player asks for a rematch or retry from results.
signal rematch_requested()
## Emitted when the player returns to the activity selector.
signal exit_requested()
## Emitted when the player ends a local Freeride session.
signal finish_requested()
## Emitted when the player asks to replay the first-ride tutorial.
signal tutorial_requested()
## Emitted when the player opens the local progress and challenges screen.
signal profile_requested()
## Emitted when the player starts a local first-session playtest recording.
signal playtest_requested()
## Emitted when the player ends and saves the active playtest recording.
signal playtest_finish_requested()

const HudPanelScript := preload("res://ui/hud/hud_panel.gd")

var _selection_panel: PanelContainer
var _selection_scroll: ScrollContainer
var _catalog_box: VBoxContainer
var _countdown_panel: PanelContainer
var _countdown_title: Label
var _countdown_text: Label
var _countdown_progress: ProgressBar
var _play_strip: PanelContainer
var _play_title: Label
var _play_action: Button
var _results_panel: PanelContainer
var _results_title: Label
var _results_summary: Label
var _results_stats: Label
var _rematch_button: Button
var _exit_button: Button
var _start_playtest_button: Button
var _playtest_result: Label
var _playtest_strip: PanelContainer
var _playtest_status: Label
# The catalog currently displayed by the selector rows.
var _catalog: Array = []
var _connection_labels: Dictionary = {}
var _connection_messages: Dictionary = {}
var _notes: Dictionary = {}
var _note_labels: Dictionary = {}
var _daily_label := "Daily"
# Freeride's wind picker toggles by FreerideWind choice.
var _wind_buttons: Dictionary = {}


func _ready() -> void:
	layer = 30
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_interface()
	apply_snapshot({"phase": "selection", "catalog": []})
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null and not settings.settings_changed.is_connected(_on_settings_changed):
		settings.settings_changed.connect(_on_settings_changed)


## Snapshot values are copied before rendering so callers may safely reuse or
## mutate their dictionaries immediately after this call.
func apply_snapshot(snapshot: Dictionary) -> void:
	var detached: Dictionary = snapshot.duplicate(true)
	var phase := str(detached.get("phase", "selection"))
	if phase not in ["selection", "countdown", "play", "results"]:
		phase = "selection"
	var catalog_value: Variant = detached.get("catalog", [])
	var catalog: Array = catalog_value if catalog_value is Array else []
	# Every snapshot carries the catalog, including each countdown frame. The
	# rows are rebuilt only when it differs from the one they show.
	if catalog != _catalog:
		_catalog = catalog
		_rebuild_catalog(catalog)
	var selected_value: Variant = detached.get("selected_activity", detached.get("selected", {}))
	var selected: Dictionary = selected_value if selected_value is Dictionary else {}
	_apply_countdown(selected, int(detached.get("countdown_remaining_ms", 0)), float(detached.get("countdown_ratio", 0.0)))
	_apply_play(selected, str(detached.get("play_mode", "")))
	var result_value: Variant = detached.get("result", {})
	var result: Dictionary = result_value if result_value is Dictionary else {}
	_apply_results(selected, result, bool(detached.get("can_rematch", false)), bool(detached.get("can_exit", true)))
	_selection_panel.visible = phase == "selection"
	_place_playtest_strip(phase)
	_countdown_panel.visible = phase == "countdown"
	_play_strip.visible = phase == "play"
	_results_panel.visible = phase == "results"
	# Only menus claim focus automatically because jumping also uses ui_accept in play.
	if is_inside_tree():
		if phase == "selection":
			call_deferred("_focus_selection")
			if _playtest_result.visible:
				call_deferred("_scroll_to_playtest_result")
		elif phase == "results":
			(_rematch_button if _rematch_button.visible else _exit_button).call_deferred("grab_focus")


## Shows or clears a connection status line beneath an activity card.
func set_connection_message(activity_id: String, message: String) -> void:
	var key := _node_key(activity_id)
	if message.is_empty():
		_connection_messages.erase(key)
	else:
		_connection_messages[key] = message
	_update_optional_label(_connection_labels, _connection_messages, key)


## Sets a short record line for an activity, such as today's Daily Circuit best.
## Passing an empty note hides it. A daily note shows on the card that starts it.
func set_activity_note(activity_id: String, note: String) -> void:
	var key := _node_key(activity_id)
	if note.is_empty():
		_notes.erase(key)
	else:
		_notes[key] = note
	_update_optional_label(_note_labels, _notes, key)


## Updates the caption of the Daily button on the Windward Circuit card.
func set_daily_label(label: String) -> void:
	_daily_label = label
	if _catalog_box == null:
		return
	for button in _catalog_box.find_children("Activity_*_Daily", "Button", true, false):
		(button as Button).text = label


# Positions the playtest recording strip above the tutorial card during play
# and along the left margin on menus so it stays clear of centered panels.
func _place_playtest_strip(phase: String) -> void:
	var in_play := phase in ["countdown", "play"]
	_playtest_strip.offset_right = 590.0 if in_play else 336.0
	_playtest_strip.offset_bottom = -252.0 if in_play else -24.0
	_playtest_strip.offset_top = _playtest_strip.offset_bottom - 58.0


## Updates the anonymous local playtest recording strip from report.
func set_playtest_status(active: bool, report: Dictionary = {}) -> void:
	if _playtest_strip == null:
		return
	if active:
		clear_playtest_result()
	var completed := 0
	var milestones: Variant = report.get("milestones", {})
	if milestones is Dictionary:
		for evidence in milestones.values():
			if evidence is Dictionary and bool(evidence.get("succeeded", false)):
				completed += 1
	_playtest_status.text = "PLAYTEST RECORDING LOCALLY  ·  %d / 6 OBSERVED" % completed
	_playtest_strip.visible = active
	if _start_playtest_button != null:
		_start_playtest_button.disabled = active


## Shows a compact receipt for the last anonymous first-session playtest. The
## report is converted to text immediately and is never retained by the HUD.
func show_playtest_result(report: Dictionary, saved: bool) -> void:
	if _playtest_result == null:
		return
	var detached: Dictionary = report.duplicate(true)
	var outcome: String
	if bool(detached.get("complete", false)):
		outcome = "Playtest complete — all 6 milestones observed."
	else:
		var milestone := _first_incomplete_milestone(detached)
		outcome = "Playtest ended — first incomplete: %s." % _milestone_label(milestone)
	var persistence := "Saved locally." if saved else "Persistence unavailable — this result was not saved."
	_playtest_result.text = "%s %s" % [outcome, persistence]
	_playtest_result.visible = true
	if is_inside_tree() and _selection_panel.visible:
		call_deferred("_scroll_to_playtest_result")


## Hides the playtest receipt and resets the selector scroll position.
func clear_playtest_result() -> void:
	if _playtest_result == null:
		return
	_playtest_result.text = ""
	_playtest_result.visible = false
	if _selection_scroll != null:
		_selection_scroll.scroll_vertical = 0


func _build_interface() -> void:
	var hud_theme := HudPanelScript.make_theme(16)
	var safe_area := Control.new()
	safe_area.name = "ActivitySafeArea"
	safe_area.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	safe_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe_area.theme = hud_theme
	add_child(safe_area)

	var selection_center := CenterContainer.new()
	selection_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	selection_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe_area.add_child(selection_center)
	_selection_panel = _make_panel()
	_selection_panel.name = "ActivitySelection"
	_selection_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_selection_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	selection_center.add_child(_selection_panel)
	_fit_selection_panel()
	get_viewport().size_changed.connect(_fit_selection_panel)
	# A plain Control boundary prevents the long catalog's minimum height from
	# expanding the centered panel beyond the viewport. The ScrollContainer
	# owns overflow inside that fixed, safe-area-sized panel instead.
	var selection_viewport := Control.new()
	selection_viewport.name = "ActivitySelectionViewport"
	selection_viewport.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_selection_panel.add_child(selection_viewport)
	_selection_scroll = ScrollContainer.new()
	_selection_scroll.name = "ActivitySelectionScroll"
	_selection_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_selection_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_selection_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_selection_scroll.follow_focus = true
	selection_viewport.add_child(_selection_scroll)
	var selection_column := VBoxContainer.new()
	selection_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	selection_column.add_theme_constant_override("separation", 10)
	_selection_scroll.add_child(selection_column)
	var title := Label.new()
	title.name = "ActivitySelectionTitle"
	title.text = "CHOOSE YOUR WATER"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	title.add_theme_color_override("font_color", Color("#88ecff"))
	selection_column.add_child(title)
	var help := Label.new()
	help.text = "Pick an activity first. Connection setup happens only after you choose multiplayer."
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_color_override("font_color", Color("#b9cbd1"))
	selection_column.add_child(help)
	_catalog_box = VBoxContainer.new()
	_catalog_box.name = "ActivityCatalog"
	_catalog_box.add_theme_constant_override("separation", 7)
	selection_column.add_child(_catalog_box)
	var tutorial_button := Button.new()
	tutorial_button.name = "ReplayTutorial"
	tutorial_button.text = "Replay tutorial"
	tutorial_button.focus_mode = Control.FOCUS_ALL
	tutorial_button.pressed.connect(tutorial_requested.emit)
	selection_column.add_child(tutorial_button)
	var progress_button := Button.new()
	progress_button.name = "OpenProgress"
	progress_button.text = "Progress and challenges"
	progress_button.focus_mode = Control.FOCUS_ALL
	progress_button.pressed.connect(profile_requested.emit)
	selection_column.add_child(progress_button)
	_start_playtest_button = Button.new()
	_start_playtest_button.name = "StartPlaytest"
	_start_playtest_button.text = "Record a first-session playtest locally"
	_start_playtest_button.focus_mode = Control.FOCUS_ALL
	_start_playtest_button.pressed.connect(func() -> void:
		clear_playtest_result()
		playtest_requested.emit()
	)
	selection_column.add_child(_start_playtest_button)
	_playtest_result = Label.new()
	_playtest_result.name = "PlaytestResult"
	_playtest_result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_playtest_result.focus_mode = Control.FOCUS_NONE
	_playtest_result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_playtest_result.add_theme_font_size_override("font_size", 13)
	_playtest_result.add_theme_color_override("font_color", Color("#b9cbd1"))
	_playtest_result.visible = false
	selection_column.add_child(_playtest_result)

	_playtest_strip = _make_panel()
	_playtest_strip.name = "PlaytestRecording"
	_playtest_strip.anchor_top = 1.0
	_playtest_strip.anchor_bottom = 1.0
	_playtest_strip.offset_left = 24.0
	_playtest_strip.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_place_playtest_strip("selection")
	_playtest_strip.mouse_filter = Control.MOUSE_FILTER_STOP
	_playtest_strip.visible = false
	safe_area.add_child(_playtest_strip)
	var playtest_row := HBoxContainer.new()
	playtest_row.add_theme_constant_override("separation", 12)
	_playtest_strip.add_child(playtest_row)
	_playtest_status = Label.new()
	_playtest_status.name = "PlaytestRecordingStatus"
	_playtest_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_playtest_status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_playtest_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_playtest_status.add_theme_color_override("font_color", Color("#88ecff"))
	playtest_row.add_child(_playtest_status)
	var finish_playtest := Button.new()
	finish_playtest.name = "FinishPlaytest"
	finish_playtest.text = "End and save"
	finish_playtest.focus_mode = Control.FOCUS_ALL
	finish_playtest.pressed.connect(playtest_finish_requested.emit)
	playtest_row.add_child(finish_playtest)

	var countdown_center := CenterContainer.new()
	countdown_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	countdown_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe_area.add_child(countdown_center)
	_countdown_panel = _make_panel()
	_countdown_panel.name = "ActivityCountdown"
	_countdown_panel.custom_minimum_size = Vector2(460.0, 0.0)
	_countdown_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	countdown_center.add_child(_countdown_panel)
	var countdown_column := VBoxContainer.new()
	countdown_column.alignment = BoxContainer.ALIGNMENT_CENTER
	countdown_column.add_theme_constant_override("separation", 8)
	_countdown_panel.add_child(countdown_column)
	_countdown_title = Label.new()
	_countdown_title.name = "ActivityCountdownTitle"
	_countdown_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_title.add_theme_font_size_override("font_size", 23)
	countdown_column.add_child(_countdown_title)
	_countdown_text = Label.new()
	_countdown_text.name = "ActivityCountdownText"
	_countdown_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_text.add_theme_font_size_override("font_size", 42)
	_countdown_text.add_theme_color_override("font_color", Color("#88ecff"))
	countdown_column.add_child(_countdown_text)
	_countdown_progress = ProgressBar.new()
	_countdown_progress.name = "ActivityCountdownProgress"
	_countdown_progress.min_value = 0.0
	_countdown_progress.max_value = 1.0
	_countdown_progress.show_percentage = false
	_countdown_progress.custom_minimum_size = Vector2(280.0, 10.0)
	countdown_column.add_child(_countdown_progress)

	_play_strip = _make_panel()
	_play_strip.name = "ActivityInPlay"
	_play_strip.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_play_strip.position = Vector2(-230.0, 18.0)
	_play_strip.custom_minimum_size = Vector2(460.0, 0.0)
	_play_strip.mouse_filter = Control.MOUSE_FILTER_STOP
	safe_area.add_child(_play_strip)
	var play_row := HBoxContainer.new()
	play_row.add_theme_constant_override("separation", 14)
	_play_strip.add_child(play_row)
	_play_title = Label.new()
	_play_title.name = "ActivityInPlayTitle"
	_play_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_play_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_play_title.add_theme_font_size_override("font_size", 16)
	play_row.add_child(_play_title)
	_play_action = Button.new()
	_play_action.name = "ActivityPlayExit"
	_play_action.focus_mode = Control.FOCUS_ALL
	_play_action.pressed.connect(_on_play_action)
	play_row.add_child(_play_action)

	var results_center := CenterContainer.new()
	results_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	results_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	safe_area.add_child(results_center)
	_results_panel = _make_panel()
	_results_panel.name = "ActivityResults"
	_results_panel.custom_minimum_size = Vector2(560.0, 0.0)
	_results_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	results_center.add_child(_results_panel)
	var results_column := VBoxContainer.new()
	results_column.add_theme_constant_override("separation", 10)
	_results_panel.add_child(results_column)
	_results_title = Label.new()
	_results_title.name = "ActivityResultsTitle"
	_results_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_results_title.add_theme_font_size_override("font_size", 26)
	_results_title.add_theme_color_override("font_color", Color("#88ecff"))
	results_column.add_child(_results_title)
	_results_summary = Label.new()
	_results_summary.name = "ActivityResultsSummary"
	_results_summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_results_summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_results_summary.add_theme_font_size_override("font_size", 18)
	results_column.add_child(_results_summary)
	_results_stats = Label.new()
	_results_stats.name = "ActivityResultsStats"
	_results_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_results_stats.add_theme_font_size_override("font_size", 17)
	_results_stats.add_theme_color_override("font_color", Color("#d8f8ff"))
	_results_stats.visible = false
	results_column.add_child(_results_stats)
	var results_actions := HBoxContainer.new()
	results_actions.alignment = BoxContainer.ALIGNMENT_CENTER
	results_actions.add_theme_constant_override("separation", 8)
	results_column.add_child(results_actions)
	_rematch_button = Button.new()
	_rematch_button.name = "ActivityRematch"
	_rematch_button.text = "Rematch"
	_rematch_button.focus_mode = Control.FOCUS_ALL
	_rematch_button.pressed.connect(rematch_requested.emit)
	results_actions.add_child(_rematch_button)
	_exit_button = Button.new()
	_exit_button.name = "ActivityResultsExit"
	_exit_button.text = "Activities"
	_exit_button.focus_mode = Control.FOCUS_ALL
	_exit_button.pressed.connect(exit_requested.emit)
	results_actions.add_child(_exit_button)


func _rebuild_catalog(catalog: Array) -> void:
	for child in _catalog_box.get_children():
		_catalog_box.remove_child(child)
		child.queue_free()
	_connection_labels.clear()
	_note_labels.clear()
	var group := ""
	for value in catalog:
		if not value is Dictionary:
			continue
		var activity: Dictionary = (value as Dictionary).duplicate(true)
		var activity_id := str(activity.get("id", ""))
		if activity_id.is_empty() or not bool(activity.get("listed", true)):
			continue
		if str(activity.get("group", "")) == "skill-trial" and group != "skill-trial":
			_add_skill_trials_heading()
		group = str(activity.get("group", ""))
		var key := _node_key(activity_id)
		var row := _make_panel()
		row.name = "Activity_%s_Row" % key
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		_catalog_box.add_child(row)
		var content := HBoxContainer.new()
		content.add_theme_constant_override("separation", 12)
		row.add_child(content)
		var copy := VBoxContainer.new()
		copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		content.add_child(copy)
		var heading := Label.new()
		heading.name = "Activity_%s_Title" % key
		heading.text = str(activity.get("title", activity_id))
		heading.add_theme_font_size_override("font_size", 18)
		heading.add_theme_color_override("font_color", Color("#d8f8ff"))
		copy.add_child(heading)
		var objective := Label.new()
		objective.name = "Activity_%s_Objective" % key
		objective.text = str(activity.get("short_objective", activity.get("objective", "")))
		objective.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		objective.add_theme_color_override("font_color", Color("#b9cbd1"))
		copy.add_child(objective)
		var players := Label.new()
		players.name = "Activity_%s_Players" % key
		players.text = str(activity.get("player_requirement_label", activity.get("players", "")))
		players.add_theme_font_size_override("font_size", 13)
		players.add_theme_color_override("font_color", Color("#88ecff"))
		copy.add_child(players)
		if bool(activity.get("wind_choice", false)):
			copy.add_child(_make_wind_picker(key))
		var connection := Label.new()
		connection.name = "Activity_%s_Connection" % key
		connection.visible = false
		connection.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		connection.add_theme_font_size_override("font_size", 12)
		connection.add_theme_color_override("font_color", Color("#f6ce73"))
		copy.add_child(connection)
		# A card that starts a daily variant shows the daily's record.
		var note_id := str(activity.get("daily_activity_id", activity_id))
		var note := Label.new()
		note.name = "Activity_%s_Note" % _node_key(note_id)
		note.visible = false
		note.add_theme_font_size_override("font_size", 13)
		note.add_theme_color_override("font_color", Color("#f7e9a6"))
		copy.add_child(note)
		_note_labels[_node_key(note_id)] = note
		var actions := VBoxContainer.new()
		actions.alignment = BoxContainer.ALIGNMENT_CENTER
		actions.add_theme_constant_override("separation", 5)
		content.add_child(actions)
		if bool(activity.get("solo_supported", false)):
			var solo := Button.new()
			solo.name = "Activity_%s_Solo" % key
			solo.text = str(activity.get("start_label", "Solo"))
			solo.focus_mode = Control.FOCUS_ALL
			solo.pressed.connect(solo_requested.emit.bind(activity_id))
			actions.add_child(solo)
		if bool(activity.get("multiplayer_supported", false)):
			var multiplayer_button := Button.new()
			multiplayer_button.name = "Activity_%s_Multiplayer" % key
			multiplayer_button.text = "Multiplayer"
			multiplayer_button.focus_mode = Control.FOCUS_ALL
			multiplayer_button.pressed.connect(multiplayer_requested.emit.bind(activity_id))
			actions.add_child(multiplayer_button)
		if activity.has("daily_activity_id"):
			var daily_id := str(activity.daily_activity_id)
			var daily := Button.new()
			daily.name = "Activity_%s_Daily" % key
			daily.text = _daily_label
			daily.focus_mode = Control.FOCUS_ALL
			daily.pressed.connect(solo_requested.emit.bind(daily_id))
			actions.add_child(daily)
		_connection_labels[key] = connection
		_update_optional_label(_connection_labels, _connection_messages, key)
		_update_optional_label(_note_labels, _notes, _node_key(note_id))


# Freeride's wind picker: one toggle per FreerideWind choice, fixed strengths
# first, each naming its wind in knots and the sail that suits it. It writes
# GameSettings, as Settings' Freeride wind does, and follows that setting.
func _make_wind_picker(key: String) -> Control:
	var picker := VBoxContainer.new()
	picker.name = "Activity_%s_Wind" % key
	picker.add_theme_constant_override("separation", 4)
	var caption := Label.new()
	caption.text = "Wind · online, everyone sails the host's choice"
	caption.add_theme_font_size_override("font_size", 12)
	caption.add_theme_color_override("font_color", Color("#b9cbd1"))
	picker.add_child(caption)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	picker.add_child(row)
	var group := ButtonGroup.new()
	_wind_buttons.clear()
	for choice in [FreerideWind.LIGHT, FreerideWind.STEADY, FreerideWind.STRONG, FreerideWind.CHANGING]:
		var button := Button.new()
		button.name = "Activity_%s_Wind_%s" % [key, FreerideWind.NAMES[choice].split(" ")[0]]
		button.text = "%s\n%s\n%s" % [FreerideWind.NAMES[choice], FreerideWind.knots_label(choice), FreerideWind.sail_label(choice)]
		button.tooltip_text = FreerideWind.describe(choice)
		button.toggle_mode = true
		button.button_group = group
		button.focus_mode = Control.FOCUS_ALL
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.add_theme_font_size_override("font_size", 13)
		button.pressed.connect(_on_wind_chosen.bind(choice))
		row.add_child(button)
		_wind_buttons[choice] = button
	var settings := get_node_or_null("/root/GameSettings") if is_inside_tree() else null
	_show_wind_choice(int(settings.freeride_wind) if settings != null else FreerideWind.CHANGING)
	return picker


func _on_wind_chosen(choice: int) -> void:
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null:
		settings.set_freeride_wind(choice)


func _on_settings_changed(snapshot: Dictionary) -> void:
	_show_wind_choice(int(snapshot.get("freeride_wind", FreerideWind.CHANGING)))


func _show_wind_choice(choice: int) -> void:
	var selected := FreerideWind.clamp_choice(choice)
	for value: int in _wind_buttons:
		var button := _wind_buttons[value] as Button
		if is_instance_valid(button):
			button.set_pressed_no_signal(value == selected)


func _add_skill_trials_heading() -> void:
	var heading := Label.new()
	heading.name = "SkillTrialsHeading"
	heading.text = "SKILL TRIALS"
	heading.add_theme_font_size_override("font_size", 20)
	heading.add_theme_color_override("font_color", Color("#88ecff"))
	_catalog_box.add_child(heading)
	var help := Label.new()
	help.text = "Short objectives in fixed wind and sea. Reset the board to restart an attempt."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_font_size_override("font_size", 13)
	help.add_theme_color_override("font_color", Color("#b9cbd1"))
	_catalog_box.add_child(help)


func _apply_countdown(selected: Dictionary, remaining_ms: int, ratio: float) -> void:
	_countdown_title.text = str(selected.get("title", "Activity"))
	var seconds := maxi(0, ceili(float(remaining_ms) / 1000.0))
	_countdown_text.text = "STARTING IN %d" % seconds
	_countdown_progress.value = clampf(ratio, 0.0, 1.0)


func _apply_play(selected: Dictionary, play_mode: String) -> void:
	_play_title.text = str(selected.get("title", "Activity"))
	var local_freeride := bool(selected.get("freestyle", false)) and play_mode == "solo"
	_play_action.name = "ActivityPlayFinish" if local_freeride else "ActivityPlayExit"
	_play_action.text = "End session" if local_freeride else "Activities"
	_play_action.set_meta("finishes_activity", local_freeride)


func _apply_results(selected: Dictionary, result: Dictionary, can_rematch: bool, can_exit: bool) -> void:
	var fallback_title := "%s complete" % str(selected.get("title", "Activity"))
	_results_title.text = str(result.get("title", fallback_title))
	_results_summary.text = str(result.get("summary", ""))
	# A Freeride session's figures, one per line, each new best called out.
	var stat_lines: Array[String] = []
	var stats_value: Variant = result.get("stats", [])
	for stat: Variant in (stats_value if stats_value is Array else []):
		if stat is Dictionary:
			stat_lines.append("%s   %s%s" % [str(stat.get("label", "")), str(stat.get("value", "")), "   NEW BEST!" if bool(stat.get("new_best", false)) else ""])
	_results_stats.text = "\n".join(stat_lines)
	_results_stats.visible = not stat_lines.is_empty()
	_rematch_button.text = "Retry" if str(selected.get("group", "")) == "skill-trial" else "Rematch"
	_rematch_button.visible = can_rematch
	_exit_button.visible = can_exit


func _update_optional_label(labels: Dictionary, messages: Dictionary, key: String) -> void:
	var label := labels.get(key) as Label
	if label == null:
		return
	label.text = str(messages.get(key, ""))
	label.visible = not label.text.is_empty()


func _on_play_action() -> void:
	if bool(_play_action.get_meta("finishes_activity", false)):
		finish_requested.emit()
	else:
		exit_requested.emit()


func _focus_selection() -> void:
	if not visible or not _selection_panel.visible or get_viewport().gui_get_focus_owner() != null:
		return
	var first := find_child("Activity_freeride_Solo", true, false) as Button
	if first != null:
		first.grab_focus()


func _scroll_to_playtest_result() -> void:
	# Visibility changes are laid out on the following frame. Wait for the
	# ScrollContainer to publish its new range before moving to the receipt.
	await get_tree().process_frame
	if _selection_scroll == null or _playtest_result == null or not _playtest_result.visible:
		return
	# The receipt is the final child, so the scrollbar maximum is deterministic.
	_selection_scroll.scroll_vertical = int(_selection_scroll.get_v_scroll_bar().max_value)


func _fit_selection_panel() -> void:
	if _selection_panel == null:
		return
	var viewport_height := get_viewport().get_visible_rect().size.y
	var safe_height := maxf(320.0, minf(840.0, viewport_height - 64.0))
	_selection_panel.custom_minimum_size = Vector2(720.0, safe_height)


func _node_key(activity_id: String) -> String:
	return activity_id.replace("-", "_").replace(" ", "_")


func _first_incomplete_milestone(report: Dictionary) -> String:
	var order_value: Variant = report.get("milestone_order", [])
	var order: Array = order_value if order_value is Array else []
	if order.is_empty():
		order = ["accelerate", "tack", "recover", "gate", "event_finish", "trick"]
	var milestones_value: Variant = report.get("milestones", {})
	var milestones: Dictionary = milestones_value if milestones_value is Dictionary else {}
	for value in order:
		var milestone := str(value)
		var evidence: Variant = milestones.get(milestone, {})
		if not evidence is Dictionary or not bool((evidence as Dictionary).get("succeeded", false)):
			return milestone
	var reported_failure := str(report.get("failure_point", ""))
	return reported_failure if not reported_failure.is_empty() else "unknown"


func _milestone_label(milestone: String) -> String:
	match milestone:
		"accelerate":
			return "get moving"
		"tack":
			return "complete a tack"
		"recover":
			return "recover from a wipeout"
		"gate":
			return "find and clear the next gate"
		"event_finish":
			return "finish the event"
		"trick":
			return "land a trick"
		_:
			return "finish the remaining milestone"


func _make_panel() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", HudPanelScript.panel_style(Color(0.015, 0.035, 0.06, 0.92), 14, 16.0, 12.0, 1, Color(0.34, 0.75, 0.82, 0.42)))
	return panel
