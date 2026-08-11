class_name WindCompass
extends Control

## Compact, code-drawn player-up compass: cyan is true wind, magenta is
## apparent wind, and the fixed white notch is the rider's forward POV.
## The map, cardinals, and wind arrows rotate beneath it.

const CALM_THRESHOLD_MPS := 0.35
const STRONG_WIND_MPS := 22.0

var true_wind := Vector2.ZERO
var apparent_wind := Vector2.ZERO
var heading_radians := 0.0
var high_readability := true
var gust_factor := 0.0

var _target_true_wind := Vector2.ZERO
var _target_apparent_wind := Vector2.ZERO
var _target_heading := 0.0
var _target_gust := 0.0
var _animation_phase := 0.0
var _initialized := false

func _ready() -> void:
	custom_minimum_size = Vector2(164.0, 164.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)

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

func _process(delta: float) -> void:
	var response := 1.0 - exp(-7.0 * delta)
	true_wind = true_wind.lerp(_target_true_wind, response)
	apparent_wind = apparent_wind.lerp(_target_apparent_wind, response)
	heading_radians = lerp_angle(heading_radians, _target_heading, response)
	gust_factor = lerpf(gust_factor, _target_gust, response)
	_animation_phase = fposmod(_animation_phase + delta * (0.55 + true_wind.length() * 0.035), 1.0)
	queue_redraw()

func set_high_readability(enabled: bool) -> void:
	high_readability = enabled
	queue_redraw()

func _draw() -> void:
	var center := size * 0.5
	var radius := minf(size.x, size.y) * 0.39
	var backing := Color(0.015, 0.035, 0.06, 0.92 if high_readability else 0.72)
	draw_circle(center, radius + 17.0, backing)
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
	if not is_calm():
		var true_ratio := clampf(inverse_lerp(CALM_THRESHOLD_MPS, STRONG_WIND_MPS, true_wind.length()), 0.0, 1.0)
		var apparent_ratio := clampf(inverse_lerp(CALM_THRESHOLD_MPS, STRONG_WIND_MPS, apparent_wind.length()), 0.0, 1.0)
		var pulse := 0.5 + 0.5 * sin((_animation_phase + gust_factor * 0.08) * TAU)
		var true_length := radius * lerpf(0.50, 0.84, true_ratio) * lerpf(0.98, 1.05, pulse * gust_factor)
		var apparent_length := radius * lerpf(0.40, 0.68, apparent_ratio)
		_draw_arrow(center, to_player_view(true_wind), true_length, Color("#65e8ff"), lerpf(3.5, 5.5, true_ratio), _animation_phase)
		if apparent_wind.length() >= CALM_THRESHOLD_MPS:
			_draw_arrow(center, to_player_view(apparent_wind), apparent_length, Color("#ff70dc"), lerpf(3.0, 4.5, apparent_ratio), fposmod(_animation_phase + 0.34, 1.0))
	var player_forward := Vector2.UP
	var left := player_forward.rotated(-0.38)
	var right := player_forward.rotated(0.38)
	draw_colored_polygon(PackedVector2Array([
		center + player_forward * (radius - 2.0),
		center + left * (radius - 14.0),
		center + right * (radius - 14.0),
	]), Color.WHITE)

func is_calm() -> bool:
	return _target_true_wind.length() < CALM_THRESHOLD_MPS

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
