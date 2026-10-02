extends Control

## Standalone authoring scene. It never creates a match, profile or network peer.
const Catalog := preload("res://tools/animation_lab/catalog.gd")
const Replay := preload("res://tools/animation_lab/replay.gd")
const Timeline := preload("res://tools/animation_lab/timeline.gd")
const Tuning := preload("res://player/rider_animation_tuning.gd")
const DRAFT_PATH := "user://animation-lab-draft.tres"
const INK := Color("e2eaf1")
const MUTED := Color("95a9ba")
const ACCENT := Color("7cddc7")

var catalog := Catalog.clips()
var selected := 14
var reference: Tuning = preload("res://player/rider_animation_defaults.tres").duplicate(true)
var edited: Tuning = reference.duplicate(true)
var playing := true
var looping := true
var speed := 1.0
var playhead := 0.0
var authored := true
var compare := true
var track_rig := true
var dirty := false
var camera_yaw := -0.65
var camera_pitch := 0.18
var camera_distance := 10.5
var camera_target := Vector3(0.0, 1.8, 0.0)
var lanes: Array = []
var cameras: Array[Camera3D] = []
var lane_panels: Array[Control] = []
var lane_readouts: Array[Label] = []
var _catalog_list: ItemList
var _rig_choice: OptionButton
var _inspector: VBoxContainer
var _transport: Button
var _scrubber: HSlider
var _clock: Label
var _heading: Label
var _status: Label
var _timeline: Control
var _phase_buttons: HBoxContainer
var _file_dialog: FileDialog
var _pending_seek := -1
var _file_action := "load"

func _ready() -> void:
	get_window().title = "Windfall · Animation Lab"
	DisplayServer.window_set_min_size(Vector2i(1100, 700))
	_build_theme()
	_build_ui()
	_select_clip(selected)

func _build_theme() -> void:
	theme = Theme.new()
	theme.default_font_size = 14
	theme.set_color("font_color", "Label", INK)
	theme.set_color("font_color", "Button", INK)
	theme.set_color("font_color", "CheckBox", INK)
	for type in ["Button", "OptionButton"]:
		for state in ["normal", "hover", "pressed", "focus"]:
			var box := StyleBoxFlat.new()
			box.bg_color = Color("213242") if state == "normal" else Color("36576a")
			box.set_corner_radius_all(5)
			box.content_margin_left = 12
			box.content_margin_right = 12
			box.content_margin_top = 8
			box.content_margin_bottom = 8
			theme.set_stylebox(state, type, box)
	theme.set_constant("separation", "VBoxContainer", 9)
	theme.set_constant("separation", "HBoxContainer", 8)
	var background := ColorRect.new()
	background.color = Color("101923")
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

func _build_ui() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for edge in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 18)
	add_child(margin)
	var all := VBoxContainer.new()
	margin.add_child(all)
	var header := HBoxContainer.new()
	all.add_child(header)
	var brand := _label("WINDFALL  /  ANIMATION LAB", 22, INK)
	brand.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(brand)
	header.add_child(_label("%d motions  ·  native rig  ·  60 Hz" % catalog.size(), 13, MUTED))
	var toolbar := HBoxContainer.new()
	all.add_child(toolbar)
	for view in ["Orbit", "Side", "Front", "Top", "Close"]:
		_button(toolbar, view, func(): set_camera(view))
	var comparison := CheckButton.new()
	comparison.text = "Compare"
	comparison.button_pressed = true
	comparison.toggled.connect(func(value: bool):
		compare = value
		lane_panels[0].visible = value)
	toolbar.add_child(comparison)
	var track := CheckBox.new()
	track.text = "Track rig"
	track.button_pressed = true
	track.toggled.connect(func(value: bool):
		track_rig = value
		_update_cameras())
	toolbar.add_child(track)
	var rig := OptionButton.new()
	_rig_choice = rig
	rig.add_item("Authored rider")
	rig.add_item("Procedural fallback")
	rig.item_selected.connect(func(index: int):
		authored = index == 0
		_rebuild_replays())
	toolbar.add_child(rig)
	var style := OptionButton.new()
	var settings := get_node("/root/GameSettings")
	for label in settings.ART_STYLE_NAMES:
		style.add_item(label)
	style.select(settings.art_style)
	style.item_selected.connect(func(index: int): settings.set_art_style(index))
	toolbar.add_child(style)
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	all.add_child(body)
	var library := VBoxContainer.new()
	library.custom_minimum_size.x = 190
	body.add_child(library)
	library.add_child(_label("MOTION LIBRARY", 12, ACCENT))
	var search := LineEdit.new()
	search.placeholder_text = "Filter motions…"
	search.text_changed.connect(_filter_catalog)
	library.add_child(search)
	_catalog_list = ItemList.new()
	_catalog_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_catalog_list.custom_minimum_size.x = 190
	_catalog_list.add_theme_constant_override("v_separation", 10)
	_catalog_list.item_selected.connect(func(index: int): _select_clip(int(_catalog_list.get_item_metadata(index))))
	library.add_child(_catalog_list)
	_filter_catalog("")
	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_child(center)
	_heading = _label("", 20, INK)
	center.add_child(_heading)
	var views := HBoxContainer.new()
	views.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.add_child(views)
	for index in 2:
		_build_lane(views, index)
	center.add_child(_label("Drag to orbit  ·  Scroll to zoom  ·  Synchronized cameras", 12, MUTED))
	var inspector_scroll := ScrollContainer.new()
	inspector_scroll.custom_minimum_size.x = 250
	inspector_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body.add_child(inspector_scroll)
	_inspector = VBoxContainer.new()
	_inspector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inspector_scroll.add_child(_inspector)
	var timeline_row := HBoxContainer.new()
	all.add_child(timeline_row)
	_phase_buttons = HBoxContainer.new()
	_phase_buttons.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	timeline_row.add_child(_phase_buttons)
	_clock = _label("", 14, ACCENT)
	timeline_row.add_child(_clock)
	_timeline = Timeline.new()
	_timeline.tooltip_text = "Green curve: supplied board height. Amber line: current frame."
	_timeline.custom_minimum_size.y = 68
	all.add_child(_timeline)
	_scrubber = HSlider.new()
	_scrubber.step = 1
	_scrubber.custom_minimum_size.y = 20
	_scrubber.value_changed.connect(func(value: float):
		playing = false
		_pending_seek = int(value)
		_sync_transport())
	all.add_child(_scrubber)
	var transport := HBoxContainer.new()
	all.add_child(transport)
	_button(transport, "Restart", func(): seek_tick(0))
	_button(transport, "−1 frame", func(): step_frame(-1))
	_transport = _button(transport, "Pause", toggle_playback)
	_button(transport, "+1 frame", func(): step_frame(1))
	var speed_select := OptionButton.new()
	for label in ["0.1×", "0.25×", "0.5×", "1×", "2×"]:
		speed_select.add_item(label)
	speed_select.select(3)
	speed_select.item_selected.connect(func(index: int): speed = [0.1, 0.25, 0.5, 1.0, 2.0][index])
	transport.add_child(speed_select)
	var loop := CheckBox.new()
	loop.text = "Loop"
	loop.button_pressed = true
	loop.toggled.connect(func(value: bool): looping = value)
	transport.add_child(loop)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	transport.add_child(spacer)
	_button(transport, "Save draft", func(): save_profile(DRAFT_PATH))
	_button(transport, "Load…", func(): _open_file_dialog("load"))
	_button(transport, "Export…", func(): _open_file_dialog("export"))
	_button(transport, "Capture…", func(): _open_file_dialog("capture"))
	_status = _label("Supplied-state pose replay · Space play/pause · ←/→ step · Drafts stay local", 12, MUTED)
	all.add_child(_status)
	_file_dialog = FileDialog.new()
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.filters = PackedStringArray(["*.tres ; Rider animation tuning"])
	_file_dialog.file_selected.connect(func(path: String):
		match _file_action:
			"export": save_profile(path)
			"load": load_profile(path)
			"capture": capture_frame(path)
	)
	add_child(_file_dialog)

func _build_lane(parent: Control, index: int) -> void:
	var panel := VBoxContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(panel)
	lane_panels.append(panel)
	panel.add_child(_label("REFERENCE" if index == 0 else "WORKING COPY", 12, MUTED if index == 0 else ACCENT))
	var surface := SubViewportContainer.new()
	surface.stretch = true
	surface.size_flags_vertical = Control.SIZE_EXPAND_FILL
	surface.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	surface.custom_minimum_size = Vector2(180, 260)
	surface.gui_input.connect(_camera_input)
	panel.add_child(surface)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_2X
	surface.add_child(viewport)
	var world := Node3D.new()
	viewport.add_child(world)
	_build_stage(world)
	var replay := Replay.new()
	world.add_child(replay)
	lanes.append(replay)
	var camera := Camera3D.new()
	camera.fov = 45.0
	camera.current = true
	world.add_child(camera)
	cameras.append(camera)
	var readout := _label("", 11, MUTED)
	readout.clip_text = true
	panel.add_child(readout)
	lane_readouts.append(readout)
	_update_cameras()

func _build_stage(world: Node3D) -> void:
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("172532")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("bbcfe0")
	environment.environment.ambient_light_energy = 0.7
	world.add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-45, -30, 0)
	light.light_energy = 1.5
	world.add_child(light)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20, 145, 0)
	fill.light_energy = 0.65
	world.add_child(fill)
	# A low inspection floor keeps the entire recovery body visible.
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(60, 60)
	var floor_node := MeshInstance3D.new()
	floor_node.name = "InspectionFloor"
	floor_node.mesh = floor_mesh
	floor_node.position.y = -1.85
	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_color = Color("1b2b36")
	floor_node.material_override = floor_material
	world.add_child(floor_node)
	var grid := ImmediateMesh.new()
	var grid_material := StandardMaterial3D.new()
	grid_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	grid_material.albedo_color = Color("354754")
	grid.surface_begin(Mesh.PRIMITIVE_LINES, grid_material)
	for i in range(-12, 13):
		grid.surface_add_vertex(Vector3(i, -1.84, -12))
		grid.surface_add_vertex(Vector3(i, -1.84, 12))
		grid.surface_add_vertex(Vector3(-12, -1.84, i))
		grid.surface_add_vertex(Vector3(12, -1.84, i))
	grid.surface_end()
	var grid_node := MeshInstance3D.new()
	grid_node.name = "InspectionGrid"
	grid_node.mesh = grid
	world.add_child(grid_node)

func _filter_catalog(query: String) -> void:
	_catalog_list.clear()
	var group := ""
	for index in catalog.size():
		var clip: Dictionary = catalog[index]
		if not query.is_empty() and not (String(clip.name) + " " + String(clip.group)).to_lower().contains(query.to_lower()):
			continue
		if clip.group != group:
			group = clip.group
			var heading := _catalog_list.add_item(group)
			_catalog_list.set_item_disabled(heading, true)
			_catalog_list.set_item_custom_fg_color(heading, ACCENT)
		var item := _catalog_list.add_item(clip.name)
		_catalog_list.set_item_metadata(item, index)
		if selected == index:
			_catalog_list.select(item)
	_catalog_list.ensure_current_is_visible()

func _select_clip(index: int) -> void:
	selected = index
	for item in _catalog_list.item_count:
		if not _catalog_list.is_item_disabled(item) and _catalog_list.get_item_metadata(item) == selected:
			_catalog_list.select(item)
			_catalog_list.ensure_current_is_visible()
			break
	playhead = 0.0
	_pending_seek = -1
	_heading.text = catalog[selected].name
	# A full sail loop goes below board level. Use an open studio for those
	# motions so the inspection floor cannot hide the inverted rig.
	var open_studio: bool = catalog[selected].has("flip") or catalog[selected].get("pose", "") == "Storm Orbit"
	for lane in lanes:
		lane.get_parent().get_node("InspectionFloor").visible = not open_studio
		lane.get_parent().get_node("InspectionGrid").visible = not open_studio
	_scrubber.set_block_signals(true)
	_scrubber.max_value = roundi(float(catalog[selected].duration) * Catalog.FPS)
	_scrubber.set_block_signals(false)
	_timeline.clip = catalog[selected]
	for child in _phase_buttons.get_children():
		_phase_buttons.remove_child(child)
		child.queue_free()
	for phase in Catalog.phases(catalog[selected]):
		var target := roundi(float(phase[0]) * Catalog.FPS)
		_button(_phase_buttons, phase[1], func():
			playing = false
			seek_tick(target))
	_rebuild_inspector()
	_rebuild_replays()

func _rebuild_replays() -> void:
	_rig_choice.select(0 if authored else 1)
	for index in 2:
		lanes[index].configure(catalog[selected], reference if index == 0 else edited, authored)
	seek_tick(roundi(playhead * Catalog.FPS))

func _rebuild_inspector() -> void:
	for child in _inspector.get_children():
		_inspector.remove_child(child)
		child.queue_free()
	_inspector.add_child(_label("MOTION TUNING", 12, ACCENT))
	var kind: String = catalog[selected].kind
	var keys: Array
	match kind:
		"air", "grind": keys = ["trick_response", "trick_arm_scale", "trick_leg_scale", "trick_body_scale"]
		"recovery": keys = ["recovery_arc", "swim_frequency", "recovery_response", "step_seconds", "step_height"]
		_: keys = ["step_seconds", "step_height"]
	for key in keys:
		_add_tuning_control(key)
	if catalog[selected].has("pose"):
		var pose: String = catalog[selected].pose
		_inspector.add_child(HSeparator.new())
		_inspector.add_child(_label(pose.to_upper() + "  /  POSE", 12, ACCENT))
		_inspector.add_child(_label("Additive angles · X / Y / Z · degrees", 11, MUTED))
		for role in Tuning.ROLES:
			_inspector.add_child(_label(String(role).capitalize(), 13, INK))
			var row := HBoxContainer.new()
			_inspector.add_child(row)
			for axis in 3:
				var spin := SpinBox.new()
				spin.min_value = -90.0
				spin.max_value = 90.0
				spin.step = 1.0
				spin.value = edited.offset_degrees(pose, role)[axis]
				spin.custom_minimum_size.x = 74
				spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				spin.tooltip_text = "%s %s" % [role, ["X", "Y", "Z"][axis]]
				spin.value_changed.connect(func(value: float):
					var offset := edited.offset_degrees(pose, role)
					offset[axis] = value
					edited.set_offset(pose, role, offset)
					_tuning_changed())
				row.add_child(spin)
	else:
		var help := _label("Watch foot plants, boom transfers and the return to support. Contact constraints remain active.", 13, MUTED)
		help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		help.custom_minimum_size.x = 228
		_inspector.add_child(help)
	_inspector.add_child(HSeparator.new())
	_button(_inspector, "Use copy as reference", pin_reference)
	_button(_inspector, "Reset copy to reference", reset_edited)
	var note := _label("Tuning is shared across related motions. Export a .tres to reuse it in the game.", 12, MUTED)
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.custom_minimum_size.x = 228
	_inspector.add_child(note)

func _add_tuning_control(key: String) -> void:
	var spec: Array = Tuning.CONTROLS[key]
	var row := HBoxContainer.new()
	_inspector.add_child(row)
	var label := _label(spec[0], 13, INK)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var number := _label("%.2f" % float(edited.get(key)), 12, ACCENT)
	row.add_child(number)
	var slider := HSlider.new()
	slider.min_value = spec[1]
	slider.max_value = spec[2]
	slider.step = spec[3]
	slider.value = edited.get(key)
	slider.tooltip_text = spec[0]
	slider.value_changed.connect(func(value: float):
		edited.set(key, value)
		number.text = "%.2f" % value
		_tuning_changed())
	_inspector.add_child(slider)

func _tuning_changed() -> void:
	dirty = true
	lanes[1].restart()
	_pending_seek = roundi(playhead * Catalog.FPS)
	_status.text = "Unsaved working copy · Reference held fixed · Save a draft or export to keep these changes"

func pin_reference() -> void:
	reference = edited.duplicate(true)
	_rebuild_replays()
	_status.text = "Reference updated from working copy · Both lanes now begin with identical tuning"

func reset_edited() -> void:
	edited = reference.duplicate(true)
	dirty = true
	_rebuild_inspector()
	_rebuild_replays()
	_status.text = "Working copy reset to reference · Save to replace your local draft"

func seek_tick(value: int) -> void:
	_pending_seek = -1
	var tick := clampi(value, 0, int(_scrubber.max_value))
	playhead = float(tick) / Catalog.FPS
	for lane in lanes:
		lane.seek(tick)
	_sync_transport()

func step_frame(direction: int) -> void:
	playing = false
	seek_tick(roundi(playhead * Catalog.FPS) + direction)

func toggle_playback() -> void:
	playing = not playing
	if playing and playhead >= float(catalog[selected].duration):
		seek_tick(0)
	_sync_transport()

func _process(delta: float) -> void:
	if lanes.is_empty():
		return
	if _pending_seek >= 0:
		seek_tick(_pending_seek)
		_pending_seek = -1
		return
	if playing:
		playhead += delta * speed
		var duration: float = catalog[selected].duration
		if playhead >= duration:
			if looping:
				playhead = fmod(playhead, duration)
				for lane in lanes:
					lane.restart()
			else:
				playhead = duration
				playing = false
		var tick := floori(playhead * Catalog.FPS)
		for lane in lanes:
			lane.seek(tick)
		_sync_transport()

func _sync_transport() -> void:
	if _transport == null:
		return
	_transport.text = "Pause" if playing else "Play"
	var tick := floori(playhead * Catalog.FPS)
	_scrubber.set_value_no_signal(tick)
	_clock.text = "%s  ·  %03d / %03d  ·  %.2fs" % [Catalog.phase_at(catalog[selected], playhead), tick, int(_scrubber.max_value), playhead]
	_timeline.seconds = float(tick) / Catalog.FPS
	_timeline.queue_redraw()
	for index in 2:
		lane_readouts[index].text = lanes[index].telemetry()
	_update_cameras()

func set_camera(view: String) -> void:
	camera_target = Vector3(0, 1.8, 0)
	camera_distance = 10.5
	match view:
		"Orbit": camera_yaw = -0.65; camera_pitch = 0.18
		"Side": camera_yaw = -PI / 2.0; camera_pitch = 0.05
		"Front": camera_yaw = PI; camera_pitch = 0.05
		"Top": camera_yaw = 0.0; camera_pitch = 1.52
		"Close":
			camera_yaw = -0.75
			camera_pitch = 0.12
			camera_distance = 5.5
			camera_target = Vector3(0, 1.0, 0.2)
	_update_cameras()

func _camera_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		camera_yaw -= event.relative.x * 0.008
		camera_pitch = clampf(camera_pitch + event.relative.y * 0.006, -0.5, 1.52)
		_update_cameras()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			camera_distance = maxf(3.0, camera_distance - 0.5)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			camera_distance = minf(18.0, camera_distance + 0.5)
		_update_cameras()

func _update_cameras() -> void:
	var direction := Vector3(sin(camera_yaw) * cos(camera_pitch), sin(camera_pitch), cos(camera_yaw) * cos(camera_pitch))
	var target := camera_target
	if track_rig and not lanes.is_empty() and is_instance_valid(lanes[0].visual):
		target = lanes[0].board.position + lanes[0].visual.transform * camera_target
	for camera in cameras:
		camera.position = target + direction * camera_distance
		camera.look_at(target)

func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if get_viewport().gui_get_focus_owner() is LineEdit or _file_dialog.visible:
		return
	match event.keycode:
		KEY_SPACE: toggle_playback()
		KEY_LEFT: step_frame(-1)
		KEY_RIGHT: step_frame(1)
		KEY_HOME: seek_tick(0)
		_: return
	get_viewport().set_input_as_handled()

func _open_file_dialog(action: String) -> void:
	playing = false
	_sync_transport()
	_file_action = action
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE if action == "load" else FileDialog.FILE_MODE_SAVE_FILE
	_file_dialog.title = {"load": "Load rider tuning", "export": "Export rider tuning", "capture": "Capture frame + tuning + replay details"}[action]
	_file_dialog.filters = PackedStringArray(["*.png ; Frame capture"]) if action == "capture" else PackedStringArray(["*.tres ; Rider animation tuning"])
	_file_dialog.current_dir = ProjectSettings.globalize_path("user://")
	_file_dialog.current_file = {"load": "animation-lab-draft.tres", "export": "rider-animation.tres", "capture": "%s-%03d.png" % [catalog[selected].id, floori(playhead * Catalog.FPS)]}[action]
	_file_dialog.popup_centered_ratio(0.7)

func capture_frame(path: String) -> Error:
	playing = false
	_sync_transport()
	_status.text = "Frame capture · %s · %03d · Supplied-state pose replay" % [catalog[selected].name, floori(playhead * Catalog.FPS)]
	await RenderingServer.frame_post_draw
	var error := get_viewport().get_texture().get_image().save_png(path)
	if error == OK:
		error = ResourceSaver.save(edited, path.get_basename() + ".tres")
	if error == OK:
		error = ResourceSaver.save(reference, path.get_basename() + "-reference.tres")
	if error == OK:
		var file := FileAccess.open(path.get_basename() + ".json", FileAccess.WRITE)
		if file == null:
			error = FileAccess.get_open_error()
		else:
			file.store_string(JSON.stringify({
				"claim": "Supplied-state pose replay, not gameplay physics evidence",
				"clip": catalog[selected].id, "tick": floori(playhead * Catalog.FPS),
				"fps": Catalog.FPS, "authored": authored,
				"art_style": get_node("/root/GameSettings").art_style,
				"camera": {"yaw": camera_yaw, "pitch": camera_pitch, "distance": camera_distance, "track_rig": track_rig,
					"target": [camera_target.x, camera_target.y, camera_target.z]},
				"working_copy": path.get_file().get_basename() + ".tres",
				"reference": path.get_file().get_basename() + "-reference.tres",
			}, "\t") + "\n")
	_status.text = "Captured frame + both tuning resources + replay details: " + path if error == OK else "Capture incomplete: " + error_string(error)
	return error

func save_profile(path: String) -> Error:
	if not edited.is_valid():
		_status.text = "Could not save: tuning contains an invalid value"
		return ERR_INVALID_DATA
	var error := ResourceSaver.save(edited, path)
	if error == OK:
		dirty = false
		_status.text = "Saved: " + ProjectSettings.globalize_path(path)
	else:
		_status.text = "Could not save: " + error_string(error)
	return error

func load_profile(path: String) -> Error:
	var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Tuning
	if loaded == null or not loaded.is_valid():
		_status.text = "Could not load: choose a valid rider animation tuning .tres"
		return ERR_INVALID_DATA
	edited = loaded.duplicate(true)
	dirty = false
	_rebuild_inspector()
	_rebuild_replays()
	_status.text = "Loaded working copy: " + ProjectSettings.globalize_path(path)
	return OK

func _label(value: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	return label

func _button(parent: Node, value: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = value
	button.pressed.connect(action)
	parent.add_child(button)
	return button
