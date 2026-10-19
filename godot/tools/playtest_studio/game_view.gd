extends Control

## Shows a game in its own SubViewport beside the studio panel, rendered at the
## window's real pixel density so it stays as sharp as the full-window game.
## SubViewportContainer would render at the base-resolution size and upscale.
## The game's 2D HUD still lays out in base units. While paused (the owner is
## typing a comment), key and controller events stop reaching the game.

var viewport := SubViewport.new()


func _init() -> void:
	viewport.audio_listener_enable_2d = true
	viewport.audio_listener_enable_3d = true
	viewport.size_2d_override_stretch = true
	# Not inside a SubViewportContainer, so "when visible" would never render.
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	mouse_filter = Control.MOUSE_FILTER_STOP
	resized.connect(_fit)


func _ready() -> void:
	get_viewport().size_changed.connect(_fit)
	_fit()


func _fit() -> void:
	var pixels := (size * get_viewport().get_final_transform().get_scale()).round()
	viewport.size = Vector2i(maxi(int(pixels.x), 1), maxi(int(pixels.y), 1))
	viewport.size_2d_override = Vector2i(maxi(int(size.x), 1), maxi(int(size.y), 1))
	queue_redraw()


func _draw() -> void:
	draw_texture_rect(viewport.get_texture(), Rect2(Vector2.ZERO, size), false)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouse:
		# The SubViewport takes events in its pixel space and maps them to its
		# base-unit 2D space itself.
		var pixel_scale := Vector2(viewport.size) / size
		viewport.push_input(event.xformed_by(Transform2D.IDENTITY.scaled(pixel_scale)))
		accept_event()


func _input(event: InputEvent) -> void:
	if not event is InputEventMouse:
		viewport.push_input(event)
