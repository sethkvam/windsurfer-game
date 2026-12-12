extends Node

## Runs the full game with a task panel for the open playtest issues in
## .scratch/playtests/issues/. Approve, deny, score, or comment on the current
## step. Each answer is written to its issue file at once (see playtest_plan.gd)
## so quitting at any point loses nothing. Pass -- --issues-dir=<dir> to read
## another directory of playtest issues.

const PlaytestPlan := preload("res://tools/playtest_studio/playtest_plan.gd")
const GameView := preload("res://tools/playtest_studio/game_view.gd")
const MainScene := preload("res://main.tscn")
const PauseScript := preload("res://core/pause.gd")
const PANEL_WIDTH := 420
const INK := Color("e2eaf1")
const MUTED := Color("95a9ba")
const ACCENT := Color("7cddc7")
const APPROVED := Color("2f7d5b")
const DENIED := Color("9a3b3b")
const SAVE := "save"

## Directory scanned for open playtest markdown issues.
var issues_dir := ProjectSettings.globalize_path("res://").path_join("../.scratch/playtests/issues").simplify_path()
## Loaded open PlaytestPlan instances shown in the issue picker.
var plans: Array = []
## Currently active PlaytestPlan, or null when no open issues exist.
var plan: RefCounted
## Zero-based index of the active step within plan.steps.
var step_index := 0
## Live MainScene instance running inside the embedded game viewport.
var game: Node

var _game_view: Control
var _panel: PanelContainer
var _hidden_hint: Label
var _issue_picker: OptionButton
var _progress: Label
var _step_list: ItemList
var _section_label: Label
var _context_label: Label
var _step_label: Label
var _scores_box: VBoxContainer
var _note: TextEdit
var _typing_hint: Label
var _approve: Button
var _deny: Button
var _save_comment: Button
var _navigation: HBoxContainer
var _status: Label
var _scores := {}


func _ready() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--issues-dir="):
			issues_dir = argument.get_slice("=", 1)
	# The panel and its shortcuts keep working while the game is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_game_view = GameView.new()
	_game_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_game_view.offset_right = -PANEL_WIDTH
	add_child(_game_view)
	game = MainScene.instantiate()
	_game_view.viewport.add_child(game)
	get_window().title = "%s · Playtest Studio" % ProjectSettings.get_setting("application/config/name")
	_build_ui()
	load_plans()


## Scans issues_dir for open playtest issues and populates the issue picker.
func load_plans() -> void:
	plans.clear()
	_issue_picker.clear()
	var files := Array(DirAccess.get_files_at(issues_dir)).filter(func(file: String): return file.ends_with(".md"))
	files.sort()
	for file in files:
		var candidate = PlaytestPlan.load_file(issues_dir.path_join(file))
		if candidate.is_open and not candidate.steps.is_empty():
			plans.append(candidate)
			_issue_picker.add_item("%s · %s" % [file.get_slice("-", 0), candidate.title])
	if plans.is_empty():
		plan = null
		_progress.text = "No open playtest issues in " + issues_dir
		_set_task_visible(false)
		return
	select_plan(0)


## Switches to plans[plan_index] and jumps to its first unanswered step.
func select_plan(plan_index: int) -> void:
	_store_note()
	plan = plans[plan_index]
	_issue_picker.select(plan_index)
	var first_open := 0
	while first_open < plan.steps.size() - 1 and plan.is_answered(plan.steps[first_open].key):
		first_open += 1
	_set_task_visible(true)
	show_step(first_open)


## Displays step index of the active playtest plan and its recorded answer.
func show_step(index: int) -> void:
	if plan == null:
		return
	step_index = clampi(index, 0, plan.steps.size() - 1)
	var step: Dictionary = plan.steps[step_index]
	var answer: Dictionary = plan.response(step.key)
	_section_label.text = PlaytestPlan.display(step.section)
	_context_label.text = PlaytestPlan.display(step.context)
	_context_label.visible = not step.context.is_empty()
	_step_label.text = PlaytestPlan.display(step.text) if step.kind != "note" else "Write your answer to this question below."
	_note.text = answer.note
	_scores = answer.scores.duplicate()
	_rebuild_scores(step)
	var is_check: bool = step.kind == "check"
	_deny.visible = is_check
	_save_comment.visible = is_check
	_approve.text = "Approve  (F2)" if is_check else "Save answer  (F2)"
	_approve.set_pressed_no_signal(is_check and answer.verdict == PlaytestPlan.APPROVE)
	_deny.set_pressed_no_signal(answer.verdict == PlaytestPlan.DENY)
	_refresh_list()


## Answers the current step. Pressing the verdict it already has clears it.
func respond(action: String) -> void:
	if plan == null:
		return
	var step: Dictionary = plan.steps[step_index]
	var verdict: String = plan.response(step.key).verdict
	if action == PlaytestPlan.APPROVE and step.kind != "check":
		action = SAVE
	if action in [PlaytestPlan.APPROVE, PlaytestPlan.DENY]:
		verdict = "" if verdict == action else action
	plan.set_response(step.key, verdict, _note.text, _scores)
	_save()
	if action == SAVE or not verdict.is_empty():
		show_step(step_index + 1)
	else:
		show_step(step_index)


func _store_note() -> void:
	if plan == null:
		return
	var step: Dictionary = plan.steps[step_index]
	var answer: Dictionary = plan.response(step.key)
	if answer.note == _note.text.strip_edges() and answer.scores == _scores:
		return
	plan.set_response(step.key, answer.verdict, _note.text, _scores)
	_save()
	_refresh_list()


func _save() -> void:
	var result: Error = plan.save(Time.get_date_string_from_system())
	if result == OK:
		_status.text = "Saved %s at %s" % [plan.path.get_file(), Time.get_time_string_from_system().substr(0, 5)]
		_status.add_theme_color_override("font_color", MUTED)
	else:
		_status.text = "Could not save %s: %s" % [plan.path, error_string(result)]
		_status.add_theme_color_override("font_color", Color("ff8a80"))
	_progress.text = "%d of %d steps answered" % [plan.answered_count(), plan.steps.size()]


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo:
		match key.physical_keycode:
			KEY_F1:
				_set_panel_visible(not _panel.visible)
			KEY_F2:
				respond(PlaytestPlan.APPROVE)
			KEY_F3:
				if _deny.visible:
					respond(PlaytestPlan.DENY)
			KEY_F4:
				_set_panel_visible(true)
				# With no open issue the note is hidden, so focusing it would pause
				# the game behind an editor nobody can see.
				if _note.visible:
					_note.grab_focus()
			KEY_ESCAPE:
				if not _note.has_focus():
					return
				_note.release_focus()
			_:
				return
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed and _note.has_focus():
		# Clicking the game hands input back to it.
		if _game_view.get_global_rect().has_point(event.position):
			_note.release_focus()


# Hiding the panel gives the game the whole window.
func _set_panel_visible(value: bool) -> void:
	_panel.visible = value
	_hidden_hint.visible = not value
	_game_view.offset_right = -PANEL_WIDTH if value else 0.0
	if not value:
		_note.release_focus()


func _set_task_visible(value: bool) -> void:
	for control in [_step_list, _section_label, _context_label, _step_label, _scores_box, _note, _approve, _deny, _save_comment, _navigation]:
		control.visible = value


func _refresh_list() -> void:
	_step_list.clear()
	var section := ""
	for i in plan.steps.size():
		var step: Dictionary = plan.steps[i]
		if step.section != section:
			section = step.section
			var header := _step_list.add_item(PlaytestPlan.display(section))
			_step_list.set_item_selectable(header, false)
			_step_list.set_item_custom_fg_color(header, ACCENT)
		var answer: Dictionary = plan.response(step.key)
		var mark := "     "
		if answer.verdict == PlaytestPlan.APPROVE:
			mark = "  ✓  "
		elif answer.verdict == PlaytestPlan.DENY:
			mark = "  ✗  "
		elif plan.is_answered(step.key):
			mark = "  •  "
		var label: String = {"score": "Scores", "result": "Result", "note": "Your answer"}.get(step.kind, PlaytestPlan.display(step.text))
		var row := _step_list.add_item(mark + label)
		_step_list.set_item_metadata(row, i)
		_step_list.set_item_tooltip(row, PlaytestPlan.display(step.text))
		if i == step_index:
			_step_list.select(row)
			_step_list.ensure_current_is_visible()
	_progress.text = "%d of %d steps answered" % [plan.answered_count(), plan.steps.size()]


func _rebuild_scores(step: Dictionary) -> void:
	for child in _scores_box.get_children():
		child.queue_free()
	_scores_box.visible = step.kind == "score"
	for label in step.labels:
		var row := HBoxContainer.new()
		_scores_box.add_child(row)
		var name_label := _label(label, 13, INK)
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		row.add_child(name_label)
		for value in range(1, 6):
			var button := _button(row, str(value), func(): _set_score(label, value))
			button.toggle_mode = true
			button.set_pressed_no_signal(int(_scores.get(label, 0)) == value)
			_tint(button, APPROVED)


func _set_score(label: String, value: int) -> void:
	if int(_scores.get(label, 0)) == value:
		_scores.erase(label)
	else:
		_scores[label] = value
	_store_note()
	_rebuild_scores(plan.steps[step_index])


func _on_note_focus(entered: bool) -> void:
	_typing_hint.visible = entered
	_game_view.blocks_keys = entered
	if entered:
		# Gameplay reads held keys directly, so typing would steer the rider.
		PauseScript.hold_for(self, PauseScript.PLAYTEST_NOTE)
	else:
		_store_note()
		PauseScript.release_for(self, PauseScript.PLAYTEST_NOTE)


func _build_ui() -> void:
	var layer := CanvasLayer.new()
	layer.name = "PlaytestStudio"
	# Photos come from the game's own viewport, so they never show the panel.
	layer.layer = 110
	add_child(layer)
	var theme := _build_theme()

	_hidden_hint = _label("F1  Playtest Studio", 13, MUTED)
	_hidden_hint.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_hidden_hint.position += Vector2(-170, 10)
	_hidden_hint.visible = false
	layer.add_child(_hidden_hint)

	_panel = PanelContainer.new()
	_panel.theme = theme
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.anchor_bottom = 1.0
	_panel.offset_left = -PANEL_WIDTH
	_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	layer.add_child(_panel)
	var margin := MarginContainer.new()
	for edge in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 14)
	_panel.add_child(margin)
	var column := VBoxContainer.new()
	margin.add_child(column)

	var header := HBoxContainer.new()
	column.add_child(header)
	var brand := _label("PLAYTEST STUDIO", 18, INK)
	brand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(brand)
	header.add_child(_label("F1 hides", 12, MUTED))
	_issue_picker = OptionButton.new()
	_issue_picker.focus_mode = Control.FOCUS_NONE
	_issue_picker.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_issue_picker.fit_to_longest_item = false
	_issue_picker.item_selected.connect(select_plan)
	column.add_child(_issue_picker)
	_progress = _label("", 12, MUTED)
	column.add_child(_progress)

	_step_list = ItemList.new()
	_step_list.custom_minimum_size.y = 230
	_step_list.focus_mode = Control.FOCUS_NONE
	_step_list.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_step_list.max_text_lines = 1
	_step_list.item_selected.connect(func(row: int):
		_store_note()
		show_step(int(_step_list.get_item_metadata(row))))
	column.add_child(_step_list)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	var task := VBoxContainer.new()
	task.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(task)
	_section_label = _wrapped(14, ACCENT)
	task.add_child(_section_label)
	_context_label = _wrapped(12, MUTED)
	task.add_child(_context_label)
	_step_label = _wrapped(16, INK)
	task.add_child(_step_label)
	_scores_box = VBoxContainer.new()
	task.add_child(_scores_box)

	_note = TextEdit.new()
	_note.custom_minimum_size.y = 84
	_note.placeholder_text = "Comment (F4). Typing pauses the game; Esc or a click on the game resumes it."
	_note.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_note.focus_entered.connect(_on_note_focus.bind(true))
	_note.focus_exited.connect(_on_note_focus.bind(false))
	column.add_child(_note)
	_typing_hint = _label("Game paused while you type", 12, ACCENT)
	_typing_hint.visible = false
	column.add_child(_typing_hint)

	var actions := HBoxContainer.new()
	column.add_child(actions)
	_approve = _button(actions, "Approve  (F2)", func(): respond(PlaytestPlan.APPROVE))
	_approve.toggle_mode = true
	_tint(_approve, APPROVED)
	_deny = _button(actions, "Deny  (F3)", func(): respond(PlaytestPlan.DENY))
	_deny.toggle_mode = true
	_tint(_deny, DENIED)
	_save_comment = _button(actions, "Save comment", _store_note)
	var navigation := HBoxContainer.new()
	navigation.name = "StepNavigation"
	_navigation = navigation
	column.add_child(navigation)
	_button(navigation, "‹ Previous", func():
		_store_note()
		show_step(step_index - 1))
	_button(navigation, "Next ›", func():
		_store_note()
		show_step(step_index + 1))
	_status = _wrapped(12, MUTED)
	_status.text = "Answers save to " + issues_dir
	column.add_child(_status)


func _build_theme() -> Theme:
	var theme := Theme.new()
	theme.default_font_size = 14
	var panel := StyleBoxFlat.new()
	panel.bg_color = Color("101923")
	theme.set_stylebox("panel", "PanelContainer", panel)
	for type in ["Button", "OptionButton"]:
		for state in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			var box := StyleBoxFlat.new()
			box.bg_color = Color("213242") if state == "normal" else Color("36576a")
			box.set_corner_radius_all(5)
			box.content_margin_left = 10
			box.content_margin_right = 10
			box.content_margin_top = 6
			box.content_margin_bottom = 6
			theme.set_stylebox(state, type, box)
		theme.set_color("font_color", type, INK)
	theme.set_constant("separation", "VBoxContainer", 8)
	theme.set_constant("separation", "HBoxContainer", 6)
	return theme


# Applies color to the pressed states of a toggle button.
func _tint(button: Button, color: Color) -> void:
	for state in ["pressed", "hover_pressed"]:
		var box := StyleBoxFlat.new()
		box.bg_color = color
		box.set_corner_radius_all(5)
		box.content_margin_left = 10
		box.content_margin_right = 10
		box.content_margin_top = 6
		box.content_margin_bottom = 6
		button.add_theme_stylebox_override(state, box)


func _label(value: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label


func _wrapped(font_size: int, color: Color) -> Label:
	var label := _label("", font_size, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return label


# Creates a button that never takes keyboard focus so sailing keys keep working.
func _button(parent: Node, value: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = value
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	parent.add_child(button)
	return button
