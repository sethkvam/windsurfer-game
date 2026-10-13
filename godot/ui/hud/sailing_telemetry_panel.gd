extends "res://ui/hud/hud_panel.gd"

## Top-left sailing gauges. The focused view keeps the information needed to
## sail and follow the next objective; diagnostic forces and duplicate wind/flow
## readouts appear only with the Instrumented HUD setting.

const INSTRUMENTED_ROWS: Array[String] = ["wind", "apparent", "sail", "board", "drive", "heel", "flow"]

## Row containers and value labels keyed by gauge id ("speed", "wind", ...).
var rows: Dictionary = {}
var values: Dictionary = {}

func _init() -> void:
	super()
	name = "TelemetryPanel"
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	position = Vector2(20.0, 20.0)
	custom_minimum_size = Vector2(318.0, 0.0)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	add_child(box)
	box.add_child(caption_label("WINDFALL  /  LIVE", 14, Color("#88ecff")))
	for item in [
		["speed", "BOARD SPEED", "0.0 kn"],
		["wind", "TRUE WIND", "0.0 kn"],
		["apparent", "APPARENT WIND", "0.0 kn"],
		["sail", "SAIL SIZE", "—"],
		["board", "BOARD", "—"],
		["trim", "SAIL TRIM", "0 %"],
		["drive", "SAIL DRIVE", "0 N"],
		["heel", "HEEL", "0.0 deg"],
		["flow", "FLOW / PLANING", "displacement"],
		["point", "POINT OF SAIL", "—"],
		["maneuver", "TACK / MANEUVER", "—"],
		["harness", "HARNESS", "unhooked"],
	]:
		_add_row(box, item[0], item[1], item[2])

func show_telemetry(data: Dictionary) -> void:
	var wind := float(data.get("true_wind_mps", 0.0))
	var flow := float(data.get("planing_factor", 0.0))
	_set_value("speed", "%.1f kn" % float(data.get("speed_knots", 0.0)))
	_set_value("wind", "calm" if wind < WindCompass.CALM_THRESHOLD_MPS else "%.1f kn" % float(data.get("true_wind_knots", 0.0)))
	_set_value("apparent", "%.1f kn" % float(data.get("apparent_wind_knots", 0.0)))
	var sail_area := float(data.get("sail_area_m2", 0.0))
	_set_value("sail", "%.1f m²" % sail_area if sail_area > 0.0 else "—")
	_set_value("trim", "%.0f deg" % float(data.get("sail_trim_degrees", 0.0)))
	_set_value("drive", "%d N" % roundi(float(data.get("drive_force_n", 0.0))))
	_set_value("heel", "%.1f deg" % float(data.get("heel_degrees", 0.0)))
	_set_value("flow", "planing  %d %%" % roundi(clampf(flow, 0.0, 1.0) * 100.0) if flow >= 0.5 else "displacement")
	_set_value("maneuver", str(data.get("maneuver", "—")))
	_set_value("point", str(data.get("point_of_sail", "—")))
	_set_value("board", str(data.get("board_name", "—")) if not str(data.get("board_name", "")).is_empty() else "—")
	_set_value("harness", "HOOKED IN" if bool(data.get("hooked_in", false)) else "unhooked")

func set_instrumented(enabled: bool) -> void:
	for key in INSTRUMENTED_ROWS:
		(rows[key] as Control).visible = enabled

func set_activity_context(activity_id: String, phase: String, _tutorial_course_active: bool) -> void:
	visible = phase in ["countdown", "play"] and activity_id != "warboard"

func _add_row(parent: VBoxContainer, key: String, caption: String, initial: String) -> void:
	var row := HBoxContainer.new()
	row.name = "Telemetry%s" % key.capitalize().replace(" ", "")
	parent.add_child(row)
	var name_label := caption_label(caption, 13, Color("#a7bdc5"))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var value_label := Label.new()
	value_label.text = initial
	value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value_label.custom_minimum_size.x = 130.0
	row.add_child(value_label)
	values[key] = value_label
	rows[key] = row

func _set_value(key: String, value: String) -> void:
	(values[key] as Label).text = value
