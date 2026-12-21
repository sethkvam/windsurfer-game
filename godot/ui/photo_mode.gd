extends Node

## Photo mode: `photo_mode` (H / D-pad right) pauses the simulation, hides
## every HUD layer and orbits a free camera around the rider. Inside it the
## sailing controls are reused, so remaps carry over: the jump control
## (Space / A) saves the frame as `user://screenshots/windfall-<timestamp>.png`,
## steering and sail controls or a mouse drag orbit, and the grab controls or
## the mouse wheel zoom. The confirmation appears only after the frame is read,
## so it is never in the photo. `photo_mode` or Settings (Esc / Start) leaves,
## restoring the previous camera and HUD and resuming. An online room cannot
## pause for one rider, so photo mode stays unavailable while a session is
## online.

const InputBindingsScript := preload("res://core/input_bindings.gd")
const PauseScript := preload("res://core/pause.gd")

const PIVOT_HEIGHT_M := 1.2
const MIN_DISTANCE_M := 1.5
const MAX_DISTANCE_M := 40.0
const MIN_PITCH_RAD := -0.12
const MAX_PITCH_RAD := 1.45
const MIN_CAMERA_HEIGHT_M := 0.3
const ORBIT_RATE_RPS := 1.6
const ZOOM_RATE := 1.8
const MOUSE_ORBIT_RAD_PER_PX := 0.006
const WHEEL_ZOOM_STEP := 1.12
const TOAST_SECONDS := 2.5

## Destination directory for saved PNG screenshots.
var screenshot_dir := "user://screenshots"
## True while photo mode is active and holding the pause.
var active := false
## Path of the last saved photo, empty when the last capture failed.
var last_photo_path := ""

var _target: Node3D
var _is_online := Callable()
var _camera: Camera3D
var _previous_camera: Camera3D
var _hidden_layers: Array[CanvasLayer] = []
var _overlay: CanvasLayer
var _hint: Label
var _toast: Label
var _toast_seconds := 0.0
var _capturing := false
var _yaw := 0.0
var _pitch := 0.3
var _distance := 8.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_camera = Camera3D.new()
	_camera.name = "PhotoCamera"
	add_child(_camera)
	_overlay = CanvasLayer.new()
	_overlay.name = "PhotoModeOverlay"
	_overlay.layer = 120
	_overlay.visible = false
	add_child(_overlay)
	_hint = _label(Control.PRESET_CENTER_BOTTOM, 15)
	_overlay.add_child(_hint)
	_toast = _label(Control.PRESET_CENTER_TOP, 18)
	_toast.visible = false
	_overlay.add_child(_toast)


## Configures the target rider to orbit and an optional callable returning true
## while an online session is active.
func configure(target: Node3D, is_online: Callable = Callable()) -> void:
	_target = target
	_is_online = is_online


# Only allowed while an activity is in play, since menus hold the pause.
func _can_enter() -> bool:
	if active or get_tree().paused or not is_instance_valid(_target):
		return false
	# Not over Settings, Controls or progress, which can be open unpaused online.
	var pause := PauseScript.of(self)
	if pause != null and pause.has_modal():
		return false
	if _is_online.is_valid() and bool(_is_online.call()):
		return false
	return get_viewport().get_camera_3d() != null


## Enters photo mode, pausing the simulation, hiding HUD layers, and switching
## to the free orbit camera. Returns false when unavailable.
func enter() -> bool:
	if not _can_enter():
		return false
	_previous_camera = get_viewport().get_camera_3d()
	_camera.fov = _previous_camera.fov
	_camera.near = _previous_camera.near
	_camera.far = _previous_camera.far
	var offset := _previous_camera.global_position - _pivot()
	_distance = clampf(offset.length(), MIN_DISTANCE_M, MAX_DISTANCE_M)
	_yaw = atan2(offset.x, offset.z)
	_pitch = clampf(asin(clampf(offset.y / maxf(offset.length(), 0.001), -1.0, 1.0)), MIN_PITCH_RAD, MAX_PITCH_RAD)
	_place_camera()
	_camera.make_current()
	_hidden_layers.clear()
	for layer: CanvasLayer in get_tree().root.find_children("*", "CanvasLayer", true, false):
		if layer.visible and layer != _overlay:
			layer.visible = false
			_hidden_layers.append(layer)
	_hint.text = "PHOTO MODE   ·   drag or steer/sail to orbit   ·   wheel or grabs to zoom   ·   %s / %s save   ·   %s / %s exit" % [
		InputBindingsScript.primary_prompt("jump", "keyboard_mouse", "SPACE"),
		InputBindingsScript.primary_prompt("jump", "controller", "A"),
		InputBindingsScript.primary_prompt("photo_mode", "keyboard_mouse", "H"),
		InputBindingsScript.primary_prompt("photo_mode", "controller", "DPAD →"),
	]
	_toast.visible = false
	PauseScript.hold_for(self, PauseScript.PHOTO)
	active = true
	_refresh_overlay()
	return true


## Exits photo mode, restoring the previous camera, HUD layers, and pause hold.
func exit() -> void:
	if not active:
		return
	active = false
	_camera.current = false
	if is_instance_valid(_previous_camera):
		_previous_camera.make_current()
	_previous_camera = null
	for layer in _hidden_layers:
		if is_instance_valid(layer):
			layer.visible = true
	_hidden_layers.clear()
	_toast.visible = false
	_refresh_overlay()
	PauseScript.release_for(self, PauseScript.PHOTO)


## Saves the next rendered frame without the photo-mode overlay, then confirms.
func capture() -> void:
	if not active or _capturing:
		return
	_capturing = true
	_refresh_overlay()
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	_capturing = false
	save_photo(image)
	if active:
		_show_toast("Saved %s" % last_photo_path.get_file() if not last_photo_path.is_empty() else "Could not save the photo")
	else:
		_refresh_overlay()


## Writes `image` as a timestamped PNG under `screenshot_dir` and returns the
## path, or an empty string when the image is missing or cannot be written.
func save_photo(image: Image) -> String:
	last_photo_path = ""
	if image == null or image.is_empty():
		return ""
	DirAccess.make_dir_recursive_absolute(screenshot_dir)
	var stamp := Time.get_datetime_string_from_system(false, true).replace(":", "-").replace(" ", "_")
	var path := screenshot_dir.path_join("windfall-%s.png" % stamp)
	var suffix := 2
	while FileAccess.file_exists(path):
		path = screenshot_dir.path_join("windfall-%s-%d.png" % [stamp, suffix])
		suffix += 1
	if image.save_png(path) == OK:
		last_photo_path = path
	return last_photo_path


func _unhandled_input(event: InputEvent) -> void:
	if active or not event.is_action_pressed("photo_mode") or event.is_echo():
		return
	# D-pad right is also `ui_right`: with a control focused, the press was menu
	# navigation. A key or a clicked button's lingering focus is no such press.
	if event is InputEventJoypadButton and get_viewport().gui_get_focus_owner() != null:
		return
	if enter():
		get_viewport().set_input_as_handled()
	elif _is_online.is_valid() and bool(_is_online.call()):
		_show_toast("Photo mode is unavailable online: the room cannot pause")


# While active, photo mode owns every press so menus and gameplay shortcuts
# stay closed behind the hidden HUD. Only the feedback chat opens over it, and
# then the keys are the note's.
func _input(event: InputEvent) -> void:
	if not active or PauseScript.input_blocked_for(self):
		return
	if event is InputEventMouseMotion and (event as InputEventMouseMotion).button_mask != 0:
		var motion := event as InputEventMouseMotion
		_yaw -= motion.relative.x * MOUSE_ORBIT_RAD_PER_PX
		_pitch = clampf(_pitch + motion.relative.y * MOUSE_ORBIT_RAD_PER_PX, MIN_PITCH_RAD, MAX_PITCH_RAD)
	elif event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
		var button := (event as InputEventMouseButton).button_index
		if button == MOUSE_BUTTON_WHEEL_UP:
			_distance = clampf(_distance / WHEEL_ZOOM_STEP, MIN_DISTANCE_M, MAX_DISTANCE_M)
		elif button == MOUSE_BUTTON_WHEEL_DOWN:
			_distance = clampf(_distance * WHEEL_ZOOM_STEP, MIN_DISTANCE_M, MAX_DISTANCE_M)
	elif event.is_echo():
		pass
	elif event.is_action_pressed("photo_mode") or event.is_action_pressed("toggle_settings"):
		exit()
	elif event.is_action_pressed("jump"):
		capture()
	if not event is InputEventMouseMotion:
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _toast.visible:
		_toast_seconds -= delta
		_toast.visible = _toast_seconds > 0.0
		_refresh_overlay()
	if not active or PauseScript.input_blocked_for(self):
		return
	_yaw += Input.get_axis("steer_left", "steer_right") * ORBIT_RATE_RPS * delta
	_pitch = clampf(_pitch + Input.get_axis("sail_in", "sail_out") * ORBIT_RATE_RPS * delta, MIN_PITCH_RAD, MAX_PITCH_RAD)
	_distance = clampf(_distance * exp(Input.get_axis("trick_grab_left", "trick_grab_right") * ZOOM_RATE * delta), MIN_DISTANCE_M, MAX_DISTANCE_M)
	_place_camera()


func _pivot() -> Vector3:
	return _target.global_position + Vector3.UP * PIVOT_HEIGHT_M


func _place_camera() -> void:
	var pivot := _pivot()
	var position := pivot + Vector3(sin(_yaw) * cos(_pitch), sin(_pitch), cos(_yaw) * cos(_pitch)) * _distance
	position.y = maxf(position.y, GameConfig.WATER_LEVEL + MIN_CAMERA_HEIGHT_M)
	_camera.global_transform = Transform3D(Basis.IDENTITY, position).looking_at(pivot, Vector3.UP)


func _show_toast(text: String) -> void:
	_toast.text = text
	_toast.visible = true
	_toast_seconds = TOAST_SECONDS
	_refresh_overlay()


# The hint shows only in photo mode, and nothing of the overlay is drawn while
# a frame is being captured.
func _refresh_overlay() -> void:
	_hint.visible = active
	_overlay.visible = not _capturing and (active or _toast.visible)


func _label(preset: Control.LayoutPreset, font_size: int) -> Label:
	var label := Label.new()
	label.set_anchors_and_offsets_preset(preset)
	label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.position.y += 18.0 if preset == Control.PRESET_CENTER_TOP else -42.0
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color("#f3fbff"))
	label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	label.add_theme_constant_override("outline_size", 6)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
