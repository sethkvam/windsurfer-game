extends "res://ui/hud/hud_panel.gd"

## Top-left sailing gauges. The focused view keeps the information needed to
## sail and follow the next objective. Diagnostic forces and duplicate wind/flow
## readouts appear only with the Instrumented HUD setting.

const InputBindingsScript := preload("res://core/input_bindings.gd")

const INSTRUMENTED_ROWS: Array[String] = ["wind", "apparent", "sail", "board", "drive", "heel", "flow", "phase"]
## Sail-out and sail-in prompts shown when an action has no binding for the device.
const TRIM_FALLBACKS := {
	"keyboard_mouse": {"sail_out": "W", "sail_in": "S"},
	"controller": {"sail_out": "RIGHT STICK ↑", "sail_in": "RIGHT STICK ↓"},
}
const IN_TRIM_COLOR := Color("#8dffb0")
const OUT_OF_TRIM_COLOR := Color("#ffb45c")
const NEUTRAL_TRIM_COLOR := Color("#a7bdc5")

## The sheet's range as a bar, sheeted in at the left and eased out at the
## right: a marker at the current sheet angle over a band of the sheet angles
## that keep flow attached (`SailTrim`). The band is hidden while trim cannot
## be judged.
class TrimBar:
	extends Control
	## 0..1 position of the sheet across its range.
	var marker := 0.0
	## 0..1 centre of the band: the sheet angle trim assistance steers to.
	var band_center := 0.0
	## Half the band's width as a share of the sheet's range.
	var band_half_width := 0.0
	## Whether the band is drawn. False is the neutral state.
	var band_visible := false
	## The `SailTrim.State` colouring the marker.
	var state: int = SailTrim.State.NEUTRAL
	## Taller bar, heavier marker and an outlined band for high readability.
	var high_readability := true

	func _init() -> void:
		name = "TelemetryTrimBar"
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_fit()

	## Redraws the bar when anything it shows has changed.
	func show_trim(next_marker: float, next_center: float, next_half_width: float, next_band_visible: bool, next_state: int) -> void:
		if is_equal_approx(next_marker, marker) and is_equal_approx(next_center, band_center) and is_equal_approx(next_half_width, band_half_width) and next_band_visible == band_visible and next_state == state:
			return
		marker = next_marker
		band_center = next_center
		band_half_width = next_half_width
		band_visible = next_band_visible
		state = next_state
		queue_redraw()

	func set_high_readability(enabled: bool) -> void:
		high_readability = enabled
		_fit()
		queue_redraw()

	## Returns the band's left and right edges as 0..1 shares of the bar, clipped to it.
	func band_span() -> Vector2:
		return Vector2(clampf(band_center - band_half_width, 0.0, 1.0), clampf(band_center + band_half_width, 0.0, 1.0))

	func _fit() -> void:
		custom_minimum_size.y = 18.0 if high_readability else 12.0

	func _draw() -> void:
		var inset := 3.0
		var track := Rect2(0.0, inset, size.x, size.y - inset * 2.0)
		draw_rect(track, Color(0.55, 0.72, 0.78, 0.26 if high_readability else 0.18))
		if band_visible:
			var span := band_span()
			var band := Rect2(track.position.x + span.x * track.size.x, track.position.y, (span.y - span.x) * track.size.x, track.size.y)
			var in_trim := state == SailTrim.State.IN_TRIM
			draw_rect(band, Color(IN_TRIM_COLOR, 0.9 if in_trim else 0.5))
			if high_readability:
				draw_rect(band, IN_TRIM_COLOR, false, 1.0)
		var width := 4.0 if high_readability else 3.0
		var x := clampf(marker, 0.0, 1.0) * (size.x - width)
		var color := NEUTRAL_TRIM_COLOR
		if state == SailTrim.State.IN_TRIM:
			color = Color.WHITE
		elif state != SailTrim.State.NEUTRAL:
			color = OUT_OF_TRIM_COLOR
		# A dark edge keeps the marker legible over the bright band.
		draw_rect(Rect2(x - 1.0, 0.0, width + 2.0, size.y), Color(0.015, 0.035, 0.06, 0.9))
		draw_rect(Rect2(x, 0.0, width, size.y), color)

## Row containers keyed by gauge id ("speed", "wind", and so on).
var rows: Dictionary = {}
## Value labels keyed by gauge id.
var values: Dictionary = {}
## The sail trim bar under the SAIL TRIM row.
var trim_bar: TrimBar
var _device := "keyboard_mouse"
var _trim_state: int = SailTrim.State.NEUTRAL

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
		["trim", "SAIL TRIM", "—"],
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
		if item[0] == "trim":
			trim_bar = TrimBar.new()
			box.add_child(trim_bar)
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
	_show_trim(float(data.get("sail_trim", 0.0)), float(data.get("sail_trim_target_degrees", 0.0)), SailTrim.state_from_name(str(data.get("sail_trim_state", ""))))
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

# Shows the sheet as a marker on the trim bar over the band of sheet angles
# that keep flow attached. The label reads IN TRIM in the band and otherwise
# names the correction with the active device's binding. While trim cannot be
# judged the band is hidden and the label is blank.
func _show_trim(trim: float, target_degrees: float, state: int) -> void:
	var sheet_range := RiderSim.MAX_SHEET_RAD - RiderSim.MIN_SHEET_RAD
	trim_bar.show_trim(
		trim,
		inverse_lerp(RiderSim.MIN_SHEET_RAD, RiderSim.MAX_SHEET_RAD, deg_to_rad(target_degrees)),
		SailTrim.BAND_HALF_WIDTH_RAD / sheet_range,
		state != SailTrim.State.NEUTRAL,
		state
	)
	_trim_state = state
	_label_trim()

func _label_trim() -> void:
	var label := values["trim"] as Label
	var fallbacks: Dictionary = TRIM_FALLBACKS[_device]
	match _trim_state:
		SailTrim.State.IN_TRIM:
			label.text = "IN TRIM"
			label.add_theme_color_override("font_color", IN_TRIM_COLOR)
		SailTrim.State.STALLED:
			# Sheeted in too far: push the sail away to ease it.
			label.text = "SAIL OUT · %s" % InputBindingsScript.primary_prompt("sail_out", _device, str(fallbacks.sail_out))
			label.add_theme_color_override("font_color", OUT_OF_TRIM_COLOR)
		SailTrim.State.LUFFING:
			# Eased too far: pull the sail in.
			label.text = "SAIL IN · %s" % InputBindingsScript.primary_prompt("sail_in", _device, str(fallbacks.sail_in))
			label.add_theme_color_override("font_color", OUT_OF_TRIM_COLOR)
		_:
			label.text = "—"
			label.add_theme_color_override("font_color", NEUTRAL_TRIM_COLOR)

## Applies high-readability styling to the trim bar.
func apply_settings(snapshot: Dictionary) -> void:
	trim_bar.set_high_readability(bool(snapshot.get("high_readability", true)))

## Re-reads the sail-in and sail-out bindings for the active input device.
func refresh_prompts(device: String) -> void:
	_device = device
	_label_trim()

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
