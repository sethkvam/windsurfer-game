extends Control

## Timeline bar for Animation Lab that draws phase bands, second ticks, the
## fixture board height curve, and the current playhead line.

const Catalog := preload("res://tools/animation_lab/catalog.gd")

## Active clip metadata dictionary whose phases and height curve are drawn.
var clip: Dictionary
## Current playhead position in seconds.
var seconds := 0.0

func _draw() -> void:
	if clip.is_empty():
		return
	var font := ThemeDB.fallback_font
	var duration: float = clip.duration
	var phases := Catalog.phases(clip)
	for index in phases.size():
		var begin := float(phases[index][0])
		var end := float(phases[index + 1][0]) if index + 1 < phases.size() else duration
		var rect := Rect2(begin / duration * size.x, 0, (end - begin) / duration * size.x - 2, 26)
		var active := seconds >= begin and seconds <= end
		draw_rect(rect, Color("315866") if active else Color("202e3c"))
		draw_string(font, rect.position + Vector2(7, 18), phases[index][1], HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 10, 12, Color("e1e9ef"))
	for second in int(ceil(duration)):
		var x := float(second) / duration * size.x
		draw_line(Vector2(x, 30), Vector2(x, 65), Color("2b3846"))
		draw_string(font, Vector2(x + 4, 61), "%ds" % second, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("8c9dad"))
	# Simulated clips stay on flat water, so only fixtures supply a height curve.
	if not Catalog.simulated(clip):
		var points := PackedVector2Array()
		for i in 161:
			var t := float(i) / 160.0 * duration
			var state := Catalog.sample(clip, t)
			points.append(Vector2(t / duration * size.x, 49.0 - float(state.height) * 10.0))
		draw_polyline(points, Color("78d9c5"), 1.5, true)
	var playhead := seconds / duration * size.x
	draw_line(Vector2(playhead, 0), Vector2(playhead, 67), Color("ffc878"), 2.0)
