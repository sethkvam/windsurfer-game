class_name WindCompass
extends Control

## Compact, code-drawn compass: cyan is true wind, magenta is apparent wind,
## and the white notch is board heading. No texture assets required.

var true_wind := Vector2(0.0, -1.0)
var apparent_wind := Vector2(0.0, -1.0)
var heading_radians := 0.0
var high_readability := true

func _ready() -> void:
	custom_minimum_size = Vector2(164.0, 164.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func set_wind(true_vector: Variant, apparent_vector: Variant, heading: float) -> void:
	true_wind = _flatten(true_vector, true_wind)
	apparent_wind = _flatten(apparent_vector, apparent_wind)
	heading_radians = heading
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
		var angle := float(index) * TAU / 16.0 - PI * 0.5
		var length := 9.0 if index % 4 == 0 else 5.0
		var outward := Vector2(cos(angle), sin(angle))
		draw_line(center + outward * (radius - length), center + outward * radius, Color(0.8, 0.9, 0.95, 0.75), 2.0)
	_draw_cardinal("N", center + Vector2(-6.0, -radius - 13.0))
	_draw_cardinal("E", center + Vector2(radius + 5.0, 6.0))
	_draw_cardinal("S", center + Vector2(-5.0, radius + 22.0))
	_draw_cardinal("W", center + Vector2(-radius - 17.0, 6.0))
	_draw_arrow(center, true_wind, radius * 0.78, Color("#65e8ff"), 5.0)
	_draw_arrow(center, apparent_wind, radius * 0.60, Color("#ff70dc"), 4.0)
	var heading := Vector2(sin(heading_radians), -cos(heading_radians))
	var left := heading.rotated(-0.38)
	var right := heading.rotated(0.38)
	draw_colored_polygon(PackedVector2Array([
		center + heading * (radius - 2.0),
		center + left * (radius - 14.0),
		center + right * (radius - 14.0),
	]), Color.WHITE)

func _draw_arrow(center: Vector2, direction: Vector2, length: float, color: Color, width: float) -> void:
	var normalized := direction.normalized() if direction.length_squared() > 0.001 else Vector2.UP
	var tip := center + normalized * length
	draw_line(center - normalized * 7.0, tip, color, width, true)
	var side := normalized.rotated(PI * 0.5)
	draw_colored_polygon(PackedVector2Array([
		tip,
		tip - normalized * 13.0 + side * 7.0,
		tip - normalized * 13.0 - side * 7.0,
	]), color)

func _draw_cardinal(text: String, position: Vector2) -> void:
	draw_string(ThemeDB.fallback_font, position, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 13, Color(0.9, 0.96, 1.0))

func _flatten(value: Variant, fallback: Vector2) -> Vector2:
	if value is Vector3:
		var vector3 := value as Vector3
		return Vector2(vector3.x, vector3.z).normalized()
	if value is Vector2:
		return (value as Vector2).normalized()
	return fallback

