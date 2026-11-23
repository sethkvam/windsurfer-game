extends "res://tests/test_case.gd"

## Photo mode pauses the simulation, hides every visible HUD layer behind a
## free camera, saves timestamped photos and restores the previous camera, HUD
## and running state on exit. It stays off online, while something else
## holds the pause, and while a menu control holds focus.

const PhotoModeScript := preload("res://ui/photo_mode.gd")
const TestTemp := preload("res://tests/test_temp.gd")

var _failures: Array[String] = []
var _online := false


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var rider := Node3D.new()
	root.add_child(rider)
	rider.global_position = Vector3(4.0, 0.0, -6.0)
	var chase := Camera3D.new()
	root.add_child(chase)
	chase.global_position = Vector3(4.0, 3.0, 2.0)
	chase.make_current()
	var hud := CanvasLayer.new()
	root.add_child(hud)
	var closed_menu := CanvasLayer.new()
	closed_menu.visible = false
	root.add_child(closed_menu)
	var photo := PhotoModeScript.new()
	photo.screenshot_dir = TestTemp.path("windfall-photo-mode-%d" % OS.get_process_id())
	root.add_child(photo)
	photo.configure(rider, func() -> bool: return _online)

	photo._unhandled_input(_action("photo_mode"))
	_expect(photo.active and paused, "the photo-mode action pauses the simulation")
	_expect(not hud.visible and not closed_menu.visible, "every HUD layer is hidden")
	var photo_camera := root.get_viewport().get_camera_3d()
	_expect(photo_camera != chase, "a free photo camera replaces the chase camera")
	var start := photo_camera.global_position
	photo._input(_mouse_drag(Vector2(120.0, -40.0)))
	photo._process(1.0 / 60.0)
	_expect(not photo_camera.global_position.is_equal_approx(start), "dragging orbits the camera")
	_expect(is_equal_approx(photo_camera.global_position.distance_to(rider.global_position + Vector3.UP * PhotoModeScript.PIVOT_HEIGHT_M), start.distance_to(rider.global_position + Vector3.UP * PhotoModeScript.PIVOT_HEIGHT_M)), "orbiting keeps the rider at the same distance")

	var image := Image.create(8, 4, false, Image.FORMAT_RGB8)
	var first := photo.save_photo(image)
	var second := photo.save_photo(image)
	_expect(first.get_file().begins_with("windfall-") and first.ends_with(".png") and FileAccess.file_exists(first), "a photo saves as a timestamped PNG (%s)" % first)
	_expect(FileAccess.file_exists(second) and second != first, "photos taken in the same second do not overwrite each other")
	_expect(photo.save_photo(null).is_empty(), "a missing frame reports failure instead of writing a file")
	# The headless renderer never draws a frame, so only the hide-before-capture
	# step is observable here; the windowed capture covers the saved image.
	var overlay := photo.get_node("PhotoModeOverlay") as CanvasLayer
	_expect(overlay.visible, "photo mode shows its control hint")
	photo._input(_action("jump"))
	_expect(not overlay.visible, "the jump control hides the overlay before the frame is captured")

	photo._input(_action("toggle_settings"))
	_expect(not photo.active and not paused, "Esc leaves photo mode and resumes")
	_expect(hud.visible and not closed_menu.visible, "leaving restores exactly the HUD layers that were visible")
	_expect(root.get_viewport().get_camera_3d() == chase, "leaving restores the previous camera")

	_online = true
	photo._unhandled_input(_action("photo_mode"))
	_expect(not photo.active and not paused and hud.visible, "photo mode stays off in an online session")
	_online = false
	paused = true
	_expect(not photo.enter(), "photo mode does not take over a pause another screen owns")
	paused = false

	# D-pad right is both `photo_mode` and `ui_right`. On a focused control with
	# nothing to its right the viewport leaves the press unhandled; it is menu
	# navigation, not a request for photo mode.
	var menu_button := Button.new()
	hud.add_child(menu_button)
	menu_button.grab_focus()
	root.push_input(_dpad_right())
	_expect(not photo.active and not paused, "D-pad right on a focused menu control does not open photo mode")
	# A clicked in-play button (the tutorial card's) keeps focus; H is no
	# menu navigation, so it still opens photo mode.
	root.push_input(_key_h())
	_expect(photo.active and paused, "H opens photo mode while a clicked button holds focus")
	photo.exit()
	menu_button.release_focus()
	root.push_input(_dpad_right())
	_expect(photo.active and paused, "D-pad right opens photo mode in play with no menu focused")
	photo.exit()

	for path in [first, second]:
		DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(photo.screenshot_dir)
	if _failures.is_empty():
		print("PASS photo_mode_test: pause, hidden HUD, orbit camera, timestamped PNG, restore, online, shared-pause and menu-focus guards")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _action(action: StringName) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	return event


func _key_h() -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = KEY_H
	event.physical_keycode = KEY_H
	event.pressed = true
	return event


func _dpad_right() -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_DPAD_RIGHT
	event.pressed = true
	return event


func _mouse_drag(relative: Vector2) -> InputEventMouseMotion:
	var event := InputEventMouseMotion.new()
	event.button_mask = MOUSE_BUTTON_MASK_LEFT
	event.relative = relative
	return event


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL photo_mode_test: " + message)
