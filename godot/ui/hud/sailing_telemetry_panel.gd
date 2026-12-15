extends "res://ui/hud/hud_panel.gd"

## Top-left sailing gauges. The focused view keeps the information needed to
## sail and follow the next objective. Diagnostic forces and duplicate wind/flow
## readouts appear only with the Instrumented HUD setting.

const INSTRUMENTED_ROWS: Array[String] = ["wind", "apparent", "sail", "board", "drive", "heel", "flow", "phase"]

## Row containers keyed by gauge id ("speed", "wind", and so on).
var rows: Dictionary = {}
## Value labels keyed by gauge id.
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
		["trim", "SAIL TRIM", "0 deg"],
		["drive", "SAIL DRIVE", "0 N"],
		["heel", "HEEL", "0.0 deg"],
		["flow", "FLOW / PLANING", "displacement"],
		["point", "POINT OF SAIL", "—"],
		["maneuver", "TACK / MANEUVER", "—"],
		["phase", "ROUND THE MAST", "—"],
		["harness", "HARNESS", "unhooked"],
		["foil", "RIDE HEIGHT", "on the water"],
		["session", "SESSION", "0.00 km  ·  0:00"],
	]:
		_add_row(box, item[0], item[1], item[2])
	(rows["foil"] as Control).visible = false
	(rows["session"] as Control).visible = false

func _ready() -> void:
	_listen(&"freeride_session_updated", _show_freeride_session)

# A running Freeride session's distance and session time; hidden otherwise.
func _show_freeride_session(data: Dictionary) -> void:
	var active := bool(data.get("active", false))
	(rows["session"] as Control).visible = active
	if active:
		_set_value("session", "%s  ·  %s" % [
			PersonalRecords.format_kilometres(float(data.get("distance_m", 0.0))),
			PersonalRecords.format_duration(float(data.get("session_seconds", 0.0))),
		])

## Updates all gauge readouts from the latest telemetry observation.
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
	var phase := str(data.get("maneuver_phase", ""))
	_set_value("phase", phase if not phase.is_empty() else "—")
	_set_value("point", str(data.get("point_of_sail", "—")))
	var board_name := str(data.get("board_name", ""))
	_set_value("board", board_name if not board_name.is_empty() else "—")
	_set_value("harness", "HOOKED IN" if bool(data.get("hooked_in", false)) else "unhooked")
	_show_ride_height(bool(data.get("foil_board", false)), bool(data.get("foiling", false)), float(data.get("foil_height", 0.0)))

# Shows a foil board's ride height as a bar from the water up to the breach
# line, turning amber near the top where the wing is about to break the surface.
func _show_ride_height(foil_board: bool, flying: bool, height: float) -> void:
	(rows["foil"] as Control).visible = foil_board
	if not foil_board:
		return
	var label := values["foil"] as Label
	if not flying:
		label.text = "on the water"
		label.remove_theme_color_override("font_color")
		return
	var share := clampf(height / Hydrofoil.BREACH_HEIGHT_M, 0.0, 1.0)
	var bars := roundi(share * 6.0)
	label.text = "%.2f m  %s%s" % [height, "▮".repeat(bars), "▯".repeat(6 - bars)]
	label.add_theme_color_override("font_color", Color("#ffb45c") if share > 0.8 else Color("#9df5ff"))

## Shows or hides the extra diagnostic rows controlled by Instrumented HUD.
func set_instrumented(enabled: bool) -> void:
	for key in INSTRUMENTED_ROWS:
		(rows[key] as Control).visible = enabled

## Hides telemetry outside active sailing phases and during Warboard.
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
