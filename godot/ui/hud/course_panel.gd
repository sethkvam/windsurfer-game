extends "res://ui/hud/hud_panel.gd"

## Goal-first course card: next gate, distance, lap timing and progress for the
## course time trials, the Daily Circuit and first-ride gate practice.

const COURSE_TITLES := {
	"windward-circuit": "WINDWARD CIRCUIT",
	"downwind-slalom": "DOWNWIND SLALOM",
	"daily-circuit": "DAILY CIRCUIT",
}

var _tutorial_course_active := false
var _course_title := "WINDWARD CIRCUIT"
var _title: Label
var _objective: Label
var _timer: Label
var _best: Label
var _progress: ProgressBar

func _init() -> void:
	super()
	name = "CoursePanel"
	set_anchors_preset(Control.PRESET_CENTER_TOP)
	# Bias the objective card slightly right so long recovery telemetry remains
	# readable at the 1280 px reference resolution without covering the goal.
	position = Vector2(-160.0, 105.0)
	custom_minimum_size = Vector2(440.0, 112.0)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 3)
	add_child(column)
	_title = caption_label("WINDWARD CIRCUIT  /  LAP 01", 12, Color("#88ecff"))
	_title.name = "CourseTitle"
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_title)
	_objective = Label.new()
	_objective.name = "CourseObjective"
	_objective.text = "GATE 1 / 7  •  CROSS TO START"
	_objective.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_objective.add_theme_font_size_override("font_size", 19)
	column.add_child(_objective)
	var timing_row := HBoxContainer.new()
	column.add_child(timing_row)
	_timer = Label.new()
	_timer.name = "CourseTimer"
	_timer.text = "TIME  --:--.--"
	_timer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_timer.add_theme_color_override("font_color", Color("#f7e9a6"))
	timing_row.add_child(_timer)
	_best = Label.new()
	_best.name = "CourseBest"
	_best.text = "BEST  --:--.--"
	_best.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_best.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_best.add_theme_color_override("font_color", Color("#a8bdc7"))
	timing_row.add_child(_best)
	_progress = meter("CourseProgress", 0.0, 7.0)
	column.add_child(_progress)

func _ready() -> void:
	_listen(&"course_updated", _on_course_updated)

func set_activity_context(activity_id: String, phase: String, tutorial_course_active: bool) -> void:
	_tutorial_course_active = tutorial_course_active
	_course_title = str(COURSE_TITLES.get(activity_id, "WINDWARD CIRCUIT"))
	visible = phase in ["countdown", "play"] and (activity_id in COURSE_TITLES or tutorial_course_active)
	_title.text = "FIRST RIDE  /  GATE PRACTICE" if tutorial_course_active else "%s  /  LAP 01" % _course_title
	_timer.visible = not tutorial_course_active
	_best.visible = not tutorial_course_active

static func format_time(seconds: float) -> String:
	var safe_seconds := maxf(0.0, seconds)
	var minutes := int(safe_seconds / 60.0)
	var remainder := fmod(safe_seconds, 60.0)
	return "%02d:%05.2f" % [minutes, remainder]

func _on_course_updated(data: Dictionary) -> void:
	var gate_count := maxi(1, int(data.get("gate_count", 7)))
	var next_gate := clampi(int(data.get("next_gate", 1)), 1, gate_count)
	var lap := maxi(1, int(data.get("lap_number", 1)))
	var active := bool(data.get("lap_active", false))
	var elapsed := maxf(0.0, float(data.get("elapsed_seconds", 0.0)))
	var best := maxf(0.0, float(data.get("best_seconds", 0.0)))
	var distance := maxf(0.0, float(data.get("distance_to_next", 0.0)))
	var progress := clampf(float(data.get("progress", 0.0)), 0.0, 1.0)
	_title.text = "FIRST RIDE  /  GATE PRACTICE" if _tutorial_course_active else "%s  /  LAP %02d" % [_course_title, lap]
	var objective := str(data.get("objective", "GATE %d / %d" % [next_gate, gate_count])).to_upper()
	_objective.text = "%s  •  %.0f m" % [objective, distance]
	_timer.text = "TIME  %s" % (format_time(elapsed) if active else "--:--.--")
	_best.text = "BEST  %s" % (format_time(best) if best > 0.0 else "--:--.--")
	_progress.value = progress * 100.0
