class_name WindCompass
extends Control

## Compact, code-drawn player-up compass: cyan is true wind, magenta is
## apparent wind, and the fixed white notch is the rider's forward POV.
## The map, cardinals, and wind arrows rotate beneath it. On a course with
## wind shifts, a white diamond on the rim marks the mean wind and an arc from
## it to the wind's current source shows the shift: green when it lifts the
## rider's tack, orange when it heads it. Beneath it all, small arrows map the
## wind 40 m round the rider (WindFieldMap): brighter and longer in a gust,
## amber in another sail's dirty air.

const CALM_THRESHOLD_MPS := 0.35
const STRONG_WIND_MPS := 22.0
const STRONG_DRIVE_N := 1000.0
const STRONG_YAW_MOMENT_NM := 520.0
## A swing smaller than this reads as the mean wind.
const SHIFT_NOTICE_DEGREES := 3.0
## Off the bow the rider is beating below UPWIND, and running above DOWNWIND.
const UPWIND_DEGREES := 80.0
const DOWNWIND_DEGREES := 110.0
const LIFT_COLOR := Color("#7dff9a")
const HEADER_COLOR := Color("#ff9a5c")
## Field map arrows in clean air, and in another sail's dirty air (the wind
## line's DIRTY AIR colour).
const FIELD_ARROW_COLOR := Color("#9ff3ff")
const DIRTY_AIR_COLOR := Color("#ffc46b")
## A field map cell this fast against the mean draws shortest and dimmest, and
## one FIELD_GUST_RATIO as fast draws longest and brightest.
const FIELD_LULL_RATIO := 0.7
const FIELD_GUST_RATIO := 1.4

## Smoothed horizontal true wind vector in world X/Z space (m/s).
var true_wind := Vector2.ZERO
## Smoothed horizontal apparent wind vector in world X/Z space (m/s).
var apparent_wind := Vector2.ZERO
## Smoothed board heading angle in radians.
var heading_radians := 0.0
## Whether opaque high-readability backing is enabled.
var high_readability := true
## Smoothed normalized gust factor in [0, 1].
var gust_factor := 0.0
## Smoothed sail rotation angle in radians.
var sail_rotation_radians := 0.0
## Smoothed forward sail drive force in newtons.
var drive_force_n := 0.0
## Smoothed yaw moment acting on the board in newton-meters.
var yaw_moment_nm := 0.0
## Smoothed wind swing off the course mean in compass degrees (positive veered).
var shift_degrees := 0.0
## Whether the current course has active wind shifts.
var shifts_active := false
## The wind round the rider, drawn as a grid of small arrows behind the board
## and wind arrows. Null until the HUD binds a rider.
var field_map: WindFieldMap

var _target_true_wind := Vector2.ZERO
var _target_apparent_wind := Vector2.ZERO
var _target_heading := 0.0
var _target_gust := 0.0
var _target_sail_rotation := 0.0
var _target_drive_force_n := 0.0
var _target_yaw_moment_nm := 0.0
var _target_shift_degrees := 0.0
var _animation_phase := 0.0
var _initialized := false
var _field_arrow_head := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])

func _ready() -> void:
	custom_minimum_size = Vector2(204.0, 204.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

## Updates the target true/apparent wind vectors, board heading, and gust factor.
func set_wind(true_vector: Variant, apparent_vector: Variant, heading: float, gust: float = 0.0) -> void:
	_target_true_wind = _flatten(true_vector, _target_true_wind)
	_target_apparent_wind = _flatten(apparent_vector, _target_apparent_wind)
	_target_heading = heading
	_target_gust = clampf(gust, 0.0, 1.0)
	if not _initialized:
		true_wind = _target_true_wind
		apparent_wind = _target_apparent_wind
		heading_radians = _target_heading
		gust_factor = _target_gust
		_initialized = true
	queue_redraw()


## Receives already-resolved simulation facts. This control visualizes the
## wind-to-sail-to-board relationship but never feeds values back into physics.
func set_control_state(sail_angle_degrees: float, drive_n: float, yaw_nm: float) -> void:
	_target_sail_rotation = deg_to_rad(clampf(sail_angle_degrees, -89.0, 89.0))
	_target_drive_force_n = maxf(drive_n, 0.0)
	_target_yaw_moment_nm = yaw_nm
	if not _initialized:
		sail_rotation_radians = _target_sail_rotation
		drive_force_n = _target_drive_force_n
		yaw_moment_nm = _target_yaw_moment_nm
	queue_redraw()

## Sets the wind's swing off the course mean. Pass active = false for steady wind.
func set_shift(degrees: float, active: bool) -> void:
	_target_shift_degrees = clampf(degrees, -45.0, 45.0) if active else 0.0
	shifts_active = active
	queue_redraw()


## Returns degrees the shift has lifted (positive) or headed (negative) the
## rider's current heading from the mean wind, using the latest unsmoothed facts.
func lift_degrees() -> float:
	return _lift(-_target_true_wind, _target_shift_degrees, _target_heading)


## Returns the tactic suggested by the current shift, such as tacking on an
## upwind header or gybing on a downwind lift, or empty when no shift applies.
func shift_advice() -> String:
	var lift := lift_degrees()
	var source := -_target_true_wind
	if absf(lift) < SHIFT_NOTICE_DEGREES:
		return "MEAN WIND" if shifts_active and source.length() >= CALM_THRESHOLD_MPS else ""
	var off_bow := rad_to_deg(absf(Vector2.UP.angle_to(source.rotated(_target_heading))))
	var word := "LIFTED" if lift > 0.0 else "HEADED"
	var advice := ""
	if off_bow < UPWIND_DEGREES:
		advice = "  •  HOLD" if lift > 0.0 else "  •  TACK"
	elif off_bow > DOWNWIND_DEGREES:
		advice = "  •  GYBE" if lift > 0.0 else "  •  HOLD"
	return "%s %d°%s" % [word, roundi(absf(lift)), advice]


# Computes how far a shift of shift degrees has moved the wind from source aft
# (positive) of the bow at heading.
func _lift(source: Vector2, shift: float, heading: float) -> float:
	if not shifts_active or source.length() < CALM_THRESHOLD_MPS:
		return 0.0
	var now := source.rotated(heading)
	var mean := source.rotated(heading - deg_to_rad(shift))
	return rad_to_deg(absf(Vector2.UP.angle_to(now)) - absf(Vector2.UP.angle_to(mean)))


func _process(delta: float) -> void:
	var response := 1.0 - exp(-7.0 * delta)
	true_wind = true_wind.lerp(_target_true_wind, response)
	apparent_wind = apparent_wind.lerp(_target_apparent_wind, response)
	heading_radians = lerp_angle(heading_radians, _target_heading, response)
	gust_factor = lerpf(gust_factor, _target_gust, response)
	sail_rotation_radians = lerp_angle(sail_rotation_radians, _target_sail_rotation, response)
	drive_force_n = lerpf(drive_force_n, _target_drive_force_n, response)
	yaw_moment_nm = lerpf(yaw_moment_nm, _target_yaw_moment_nm, response)
	shift_degrees = lerpf(shift_degrees, _target_shift_degrees, response)
	_animation_phase = fposmod(_animation_phase + delta * (0.55 + true_wind.length() * 0.035), 1.0)
	if field_map != null and is_visible_in_tree():
		field_map.advance(delta, _target_heading)
	queue_redraw()

## Toggles opaque high-readability compass backing and schedules a redraw.
func set_high_readability(enabled: bool) -> void:
	high_readability = enabled
	queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.39
	var backing := Color(0.015, 0.035, 0.06, 0.92 if high_readability else 0.72)
	draw_circle(center, radius + 17.0, backing)
	_draw_field_map(center, radius)
	draw_arc(center, radius, 0.0, TAU, 72, Color(0.88, 0.96, 1.0, 0.9), 2.0, true)
	for index in range(16):
		var angle := float(index) * TAU / 16.0 - PI * 0.5 + heading_radians
		var length := 9.0 if index % 4 == 0 else 5.0
		var outward := Vector2(cos(angle), sin(angle))
		draw_line(center + outward * (radius - length), center + outward * radius, Color(0.8, 0.9, 0.95, 0.75), 2.0)
	_draw_cardinal("N", center, radius, Vector2.UP)
	_draw_cardinal("E", center, radius, Vector2.RIGHT)
	_draw_cardinal("S", center, radius, Vector2.DOWN)
	_draw_cardinal("W", center, radius, Vector2.LEFT)
	_draw_shift(center, radius)
	if not is_calm():
		var true_ratio := clampf(inverse_lerp(CALM_THRESHOLD_MPS, STRONG_WIND_MPS, true_wind.length()), 0.0, 1.0)
		var pulse := 0.5 + 0.5 * sin((_animation_phase + gust_factor * 0.08) * TAU)
		var true_length := radius * lerpf(0.50, 0.84, true_ratio) * lerpf(0.98, 1.05, pulse * gust_factor)
		_draw_arrow(center, to_player_view(true_wind), true_length, Color("#65e8ff"), lerpf(3.5, 5.5, true_ratio), _animation_phase)
	# A coasting board still feels apparent wind when the true wind dies.
	if apparent_wind.length() >= CALM_THRESHOLD_MPS:
		var apparent_ratio := clampf(inverse_lerp(CALM_THRESHOLD_MPS, STRONG_WIND_MPS, apparent_wind.length()), 0.0, 1.0)
		var apparent_length := radius * lerpf(0.40, 0.68, apparent_ratio)
		_draw_arrow(center, to_player_view(apparent_wind), apparent_length, Color("#ff70dc"), lerpf(3.0, 4.5, apparent_ratio), fposmod(_animation_phase + 0.34, 1.0))
	_draw_board_and_sail(center, radius)
	_draw_result_tendency(center, radius)
	var player_forward := Vector2.UP
	var left := player_forward.rotated(-0.38)
	var right := player_forward.rotated(0.38)
	draw_colored_polygon(PackedVector2Array([
		center + player_forward * (radius - 2.0),
		center + left * (radius - 14.0),
		center + right * (radius - 14.0),
	]), Color.WHITE)


# Draws the mean wind's diamond on the rim and the arc the wind has swung from it.
func _draw_shift(center: Vector2, radius: float) -> void:
	var source := -true_wind
	if not shifts_active or source.length() < CALM_THRESHOLD_MPS:
		return
	var now := to_player_view(source).normalized()
	var mean := now.rotated(-deg_to_rad(shift_degrees))
	var lift := _lift(source, shift_degrees, heading_radians)
	if absf(lift) >= SHIFT_NOTICE_DEGREES * 0.5:
		var color := LIFT_COLOR if lift > 0.0 else HEADER_COLOR
		var start := mean.angle()
		draw_arc(center, radius + 6.0, start, start + wrapf(now.angle() - start, -PI, PI), 24, color, 5.0, true)
		draw_circle(center + now * (radius + 6.0), 3.5, color)
	var tip := center + mean * (radius + 1.0)
	var outward := mean * 8.0
	var side := mean.rotated(PI * 0.5) * 5.0
	var diamond := PackedVector2Array([tip, tip + outward * 0.5 + side, tip + outward, tip + outward * 0.5 - side, tip])
	draw_colored_polygon(diamond.slice(0, 4), Color(0.015, 0.035, 0.06, 0.95))
	draw_polyline(diamond, Color.WHITE, 2.0, true)


# Draws the field map's grid inside the disc, under the ring, board and wind
# arrows. Each arrow points with its cell's wind; its length and brightness
# grow with that cell's speed against the mean, and dirty air is amber.
func _draw_field_map(center: Vector2, radius: float) -> void:
	if not _draws_field_map():
		return
	var reach := radius * 0.86
	var spacing := reach / float(WindFieldMap.CELLS_EACH_SIDE)
	var dimmest := 0.34 if high_readability else 0.22
	var width := 2.0 if high_readability else 1.5
	for index in field_map.cell_count():
		var wind := field_map.cell_wind(index)
		if wind.length() < CALM_THRESHOLD_MPS:
			continue
		var strength := clampf(inverse_lerp(FIELD_LULL_RATIO, FIELD_GUST_RATIO, field_map.cell_ratio(index)), 0.0, 1.0)
		var color := FIELD_ARROW_COLOR
		color.a = lerpf(dimmest, 0.95, strength)
		if field_map.cell_dirty(index):
			# Dirty air is slow, so it would draw dim: the amber stays bright to read.
			color = DIRTY_AIR_COLOR
		var direction := to_player_view(wind).normalized()
		var half_length := spacing * lerpf(0.2, 0.45, strength)
		var middle := center + field_map.cell_offset(index) * reach
		var tip := middle + direction * half_length
		draw_line(middle - direction * half_length, tip, color, width, true)
		var side := direction.rotated(PI * 0.5) * spacing * 0.16
		_field_arrow_head[0] = tip
		_field_arrow_head[1] = tip - direction * spacing * 0.26 + side
		_field_arrow_head[2] = tip - direction * spacing * 0.26 - side
		draw_colored_polygon(_field_arrow_head, color)


## Returns how many field map arrows the next draw shows: none in calm air.
func field_arrow_count() -> int:
	if not _draws_field_map():
		return 0
	var count := 0
	for index in field_map.cell_count():
		if field_map.cell_wind(index).length() >= CALM_THRESHOLD_MPS:
			count += 1
	return count


func _draws_field_map() -> bool:
	return field_map != null and field_map.has_samples() and field_map.mean_speed >= CALM_THRESHOLD_MPS


func _draw_board_and_sail(center: Vector2, radius: float) -> void:
	var forward := Vector2.UP
	var right := Vector2.RIGHT
	var nose := center + forward * 34.0
	var tail := center - forward * 31.0
	var board_points := PackedVector2Array([
		nose,
		center + right * 7.0 - forward * 18.0,
		tail + right * 4.0,
		tail - right * 4.0,
		center - right * 7.0 - forward * 18.0,
	])
	draw_colored_polygon(board_points, Color(0.92, 0.97, 1.0, 0.92))
	var pivot := center + forward * 3.0
	# The mast is forward of centre and the leech trails aft, matching the rig.
	var sail_direction := Vector2.DOWN.rotated(-sail_rotation_radians)
	var sail_tip := pivot + sail_direction * radius * 0.54
	var sail_side := sail_direction.rotated(PI * 0.5)
	draw_colored_polygon(PackedVector2Array([
		pivot,
		sail_tip,
		pivot + sail_side * 13.0,
	]), Color(0.36, 0.91, 1.0, 0.34))
	draw_line(pivot, sail_tip, Color("#d8f8ff"), 3.0, true)
	draw_circle(pivot, 4.0, Color("#f7e9a6"))


func _draw_result_tendency(center: Vector2, radius: float) -> void:
	if drive_force_n < 8.0 and absf(yaw_moment_nm) < 8.0:
		return
	var drive_ratio := clampf(drive_force_n / STRONG_DRIVE_N, 0.0, 1.0)
	var turn_ratio := clampf(yaw_moment_nm / STRONG_YAW_MOMENT_NM, -1.0, 1.0)
	# Positive Godot yaw turns board-forward left, so screen X is negated.
	var direction := Vector2(-turn_ratio * 0.72, -1.0).normalized()
	var length := radius * lerpf(0.28, 0.72, drive_ratio)
	_draw_arrow(center, direction, length, Color("#ffe985"), lerpf(2.5, 4.5, drive_ratio), fposmod(_animation_phase + 0.67, 1.0))

## Returns true when the latest true wind speed is below CALM_THRESHOLD_MPS.
func is_calm() -> bool:
	return _target_true_wind.length() < CALM_THRESHOLD_MPS

## Rotates a world X/Z vector into player-up compass space where board-forward is up.
func to_player_view(world_direction: Vector2) -> Vector2:
	# Player yaw is positive clockwise in the x/z projection used by the HUD.
	# Rotating the world vector by that yaw maps board-forward to screen-up.
	return world_direction.rotated(heading_radians)

func _draw_arrow(center: Vector2, direction: Vector2, length: float, color: Color, width: float, flow_phase: float) -> void:
	var normalized := direction.normalized()
	var tip := center + normalized * length
	draw_line(center - normalized * 7.0, tip, color, width, true)
	var trail_color := Color(color.r, color.g, color.b, color.a * 0.58)
	for index in range(3):
		var travel := fposmod(flow_phase + float(index) / 3.0, 1.0)
		var tail_end := center - normalized * lerpf(10.0, 31.0, travel)
		draw_line(tail_end, tail_end - normalized * 6.0, trail_color, maxf(1.5, width * 0.45), true)
	var side := normalized.rotated(PI * 0.5)
	draw_colored_polygon(PackedVector2Array([
		tip,
		tip - normalized * 13.0 + side * 7.0,
		tip - normalized * 13.0 - side * 7.0,
	]), color)

func _draw_cardinal(text: String, center: Vector2, radius: float, world_direction: Vector2) -> void:
	var direction := to_player_view(world_direction)
	var font := ThemeDB.fallback_font
	var font_size := 13
	var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size)
	var anchor := center + direction * (radius + 14.0)
	var baseline := anchor + Vector2(-text_size.x * 0.5, text_size.y * 0.34)
	draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, Color(0.9, 0.96, 1.0))

func _flatten(value: Variant, fallback: Vector2) -> Vector2:
	if value is Vector3:
		var vector3 := value as Vector3
		return Vector2(vector3.x, vector3.z)
	if value is Vector2:
		return value as Vector2
	return fallback
