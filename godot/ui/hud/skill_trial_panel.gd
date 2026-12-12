extends "res://ui/hud/hud_panel.gd"

## Objective card for a running Skill trial: what to do, its live status, the
## clock against the time limit and the best result so far.

const PersonalRecordsScript := preload("res://core/personal_records.gd")
const SkillTrialDirectorScript := preload("res://gameplay/skill_trial_director.gd")

var _title: Label
var _objective: Label
var _status: Label
var _timer: Label
var _best: Label
var _limit: ProgressBar

func _init() -> void:
	super()
	name = "SkillTrialPanel"
	visible = false
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	position = Vector2(-160.0, 105.0)
	custom_minimum_size = Vector2(440.0, 0.0)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	add_child(column)
	_title = caption_label("SKILL TRIAL", 12, Color("#88ecff"))
	_title.name = "SkillTrialTitle"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_title)
	_objective = help_label("")
	_objective.name = "SkillTrialObjective"
	_objective.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_objective)
	_status = Label.new()
	_status.name = "SkillTrialStatus"
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.add_theme_font_size_override("font_size", 19)
	column.add_child(_status)
	var timing_row := HBoxContainer.new()
	column.add_child(timing_row)
	_timer = Label.new()
	_timer.name = "SkillTrialTimer"
	_timer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_timer.add_theme_color_override("font_color", Color("#f7e9a6"))
	timing_row.add_child(_timer)
	_best = Label.new()
	_best.name = "SkillTrialBest"
	_best.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_best.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_best.add_theme_color_override("font_color", Color("#a8bdc7"))
	timing_row.add_child(_best)
	_limit = meter("SkillTrialLimit", 0.0, 7.0)
	column.add_child(_limit)

func _ready() -> void:
	_listen(&"skill_trial_updated", _on_skill_trial_updated)

## Shows the card and initializes its labels when a Skill trial is active.
func set_activity_context(activity_id: String, phase: String, _tutorial_course_active: bool) -> void:
	var trial := SkillTrialDirectorScript.trial(activity_id)
	visible = phase in ["countdown", "play"] and not trial.is_empty()
	if trial.is_empty():
		return
	_title.text = "SKILL TRIAL  /  %s" % str(trial.title).to_upper()
	_objective.text = str(trial.objective)
	_status.text = "GET READY"
	# Until the attempt reports this trial's best, show none.
	_best.text = ""
	_timer.text = "TIME  %s  /  %s" % [PersonalRecordsScript.format_lap_time(0.0), PersonalRecordsScript.format_lap_time(float(trial.limit_seconds))]
	_limit.value = 0.0

func _on_skill_trial_updated(data: Dictionary) -> void:
	if not bool(data.get("active", false)):
		return
	var elapsed := float(data.get("elapsed_seconds", 0.0))
	var limit := maxf(float(data.get("limit_seconds", 1.0)), 0.001)
	_status.text = str(data.get("status", ""))
	_timer.text = "TIME  %s  /  %s" % [PersonalRecordsScript.format_lap_time(elapsed), PersonalRecordsScript.format_lap_time(limit)]
	_best.text = "BEST  %s" % str(data.get("best_label", "")).to_upper()
	_limit.value = clampf(elapsed / limit, 0.0, 1.0) * 100.0
