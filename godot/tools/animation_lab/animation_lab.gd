extends Control

## Standalone authoring scene. It never creates a match, profile or network peer.
const Catalog := preload("res://tools/animation_lab/catalog.gd")
const Replay := preload("res://tools/animation_lab/replay.gd")
const Timeline := preload("res://tools/animation_lab/timeline.gd")
const Studio := preload("res://tools/animation_lab/studio.gd")
const Tuning := preload("res://player/rider_animation_tuning.gd")
const TrickTrial := preload("res://tests/trick_trial.gd")
const DRAFT_PATH := "user://animation-lab-draft.tres"
const PLAY_DIR := "user://animation-lab-play-in-game"
const CAPTURE_SCHEMA := "animation-lab-capture/v2"
const INK := Color("e2eaf1")
const MUTED := Color("95a9ba")
const ACCENT := Color("7cddc7")
const GHOST := Color(1.0, 0.62, 0.30, 0.34)
## Handle colours per end point, also reused for limb trails.
const END_COLORS := {"left_hand": Color("5cc8ff"), "right_hand": Color("ffc35c"), "left_foot": Color("7be08a"), "right_foot": Color("ff7fb0")}
const END_JOINTS := {"left_hand": "LeftHand", "right_hand": "RightHand", "left_foot": "LeftFoot", "right_foot": "RightFoot"}
const HANDLE_PICK_PX := 18.0

## All available motion clips from the Animation Lab catalog.
var catalog := Catalog.clips()
## Index of the currently selected clip in catalog.
var selected := 14
## Pinned reference animation tuning displayed in the left lane.
var reference: Tuning = preload("res://player/rider_animation_defaults.tres").duplicate(true)
## Editable working-copy animation tuning displayed in the right lane.
var edited: Tuning = reference.duplicate(true)
## Whether timeline playback is currently advancing.
var playing := true
## Whether playback wraps back to tick 0 at the end of a clip.
var looping := true
## Playback speed multiplier applied to frame delta.
var speed := 1.0
## Current timeline position in seconds.
var playhead := 0.0
## Whether the lanes render the authored rider GLB (true) or procedural fallback.
var authored := true
## Whether the reference lane is visible alongside the working copy.
var compare := true
## Whether the orbit cameras follow board and trick transforms.
var track_rig := true
## Stages direction-free motions on port (+1, sail to +X) or starboard (-1).
var tack_side := 1.0
## Whether the translucent reference ghost overlays the working copy.
var ghost_enabled := false
## Whether limb endpoint trails are drawn over the clip duration.
var trails_enabled := false
## Current orbit camera yaw angle in radians.
var camera_yaw := -0.65
## Current orbit camera pitch angle in radians.
var camera_pitch := 0.18
## Current orbit camera distance from camera_target in meters.
var camera_distance := 10.5
## Local focus point targeted by the orbit cameras.
var camera_target := Vector3(0.0, 1.8, 0.0)
## Reference (index 0) and working-copy (index 1) Replay instances.
var lanes: Array = []
## Reference replay drawn translucently inside the working-copy view.
var ghost: Replay
## Offscreen Studio renderer used for captures, filmstrips, and trails.
var studio: Studio
## Orbit cameras for the reference and working-copy subviewports.
var cameras: Array[Camera3D] = []
## Container panels for the reference and working-copy lanes.
var lane_panels: Array[Control] = []
## Telemetry readout labels beneath the reference and working-copy lanes.
var lane_readouts: Array[Label] = []
## Draggable 3D endpoint handle meshes keyed by limb target name.
var handles: Dictionary = {}
var _catalog_list: ItemList
var _rig_choice: OptionButton
var _style_choice: OptionButton
var _tack_choice: OptionButton
var _play_button: Button
var _inspector: VBoxContainer
var _transport: Button
var _scrubber: HSlider
var _clock: Label
var _heading: Label
var _status: Label
var _timeline: Control
var _phase_buttons: HBoxContainer
var _file_dialog: FileDialog
var _trails: MeshInstance3D
var _pending_seek := -1
var _file_action := "load"
var _dragging := ""
var _drag_pose := ""
var _drag_plane := Plane()
var _drag_dirty := false
var _play_pid := -1

func _ready() -> void:
	get_window().title = "Windfall · Animation Lab"
	DisplayServer.window_set_min_size(Vector2i(1100, 700))
	_build_theme()
	_build_ui()
	studio = Studio.new()
	add_child(studio)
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
	_button(header, "Capture…", func(): _open_file_dialog("capture")).tooltip_text = "Reference and working copy at this frame and camera, with both tuning resources and replay details"
	_button(header, "Filmstrip…", func(): _open_file_dialog("filmstrip")).tooltip_text = "Reference vs working copy at every phase, from the Side, Front and Close cameras"
	_button(header, "Variant grid…", func(): _open_file_dialog("variants")).tooltip_text = "Render several tuning files beside the reference and working copy at this frame"
	_button(header, "Open capture…", func(): _open_file_dialog("open")).tooltip_text = "Restore a capture's motion, frame, camera, tack and both profiles"
	_play_button = _button(header, "Play in game", play_in_game)
	_button(header, "Play freely", play_freely).tooltip_text = "Open the normal game with the working copy for this launch only; your saved drafts and the runtime profile stay unchanged"
	var toolbar := HBoxContainer.new()
	all.add_child(toolbar)
	for view in Studio.VIEWS:
		_button(toolbar, view, func(): set_camera(view))
	var comparison := CheckButton.new()
	comparison.text = "Compare"
	comparison.button_pressed = true
	comparison.toggled.connect(func(value: bool):
		compare = value
		lane_panels[0].visible = value)
	toolbar.add_child(comparison)
	var overlay := CheckBox.new()
	overlay.text = "Ghost"
	overlay.tooltip_text = "Draw the reference translucently over the working copy"
	overlay.toggled.connect(func(value: bool):
		ghost_enabled = value
		_rebuild_replays())
	toolbar.add_child(overlay)
	var trail_toggle := CheckBox.new()
	trail_toggle.text = "Trails"
	trail_toggle.tooltip_text = "Hand and foot paths over the whole motion (reference too while Ghost is on)"
	trail_toggle.toggled.connect(func(value: bool):
		trails_enabled = value
		_refresh_trails())
	toolbar.add_child(trail_toggle)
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
	_tack_choice = OptionButton.new()
	_tack_choice.add_item("Port tack")
	_tack_choice.add_item("Starboard tack")
	_tack_choice.item_selected.connect(func(index: int): set_tack(1.0 if index == 0 else -1.0))
	toolbar.add_child(_tack_choice)
	_style_choice = OptionButton.new()
	var settings := get_node("/root/GameSettings")
	for label in settings.ART_STYLE_NAMES:
		_style_choice.add_item(label)
	_style_choice.select(settings.art_style)
	_style_choice.item_selected.connect(_set_art_style)
	toolbar.add_child(_style_choice)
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
	center.add_child(_label("Drag to orbit  ·  Scroll to zoom  ·  Drag a coloured handle to place a hand or foot during a trick", 12, MUTED))
	var inspector_scroll := ScrollContainer.new()
	inspector_scroll.custom_minimum_size.x = 270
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
	_status = _label("Space play/pause · ←/→ step · Drafts stay local", 12, MUTED)
	all.add_child(_status)
	_file_dialog = FileDialog.new()
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.file_selected.connect(func(path: String):
		match _file_action:
			"export": save_profile(path)
			"load": load_profile(path)
			"capture": capture_frame(path)
			"filmstrip": export_filmstrip(path)
			"open": open_capture(path)
	)
	_file_dialog.files_selected.connect(func(paths: PackedStringArray): render_variants(Array(paths)))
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
	surface.gui_input.connect(_camera_input.bind(index))
	panel.add_child(surface)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.msaa_3d = Viewport.MSAA_2X
	surface.add_child(viewport)
	var world := Node3D.new()
	viewport.add_child(world)
	Studio.build_stage(world)
	var replay := Replay.new()
	world.add_child(replay)
	lanes.append(replay)
	if index == 1:
		ghost = Replay.new()
		ghost.visible = false
		world.add_child(ghost)
		_build_handles(world)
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

# Builds draggable spheres for the working copy's hands and feet, plus trails.
func _build_handles(world: Node3D) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 0.055
	sphere.height = 0.11
	for end in END_COLORS:
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.no_depth_test = true
		material.albedo_color = END_COLORS[end]
		material.render_priority = 1
		var handle := MeshInstance3D.new()
		handle.name = "Handle_" + end
		handle.mesh = sphere
		handle.material_override = material
		handle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		handle.visible = false
		world.add_child(handle)
		handles[end] = handle
	_trails = MeshInstance3D.new()
	_trails.name = "Trails"
	_trails.mesh = ImmediateMesh.new()
	_trails.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(_trails)

func _filter_catalog(query: String) -> void:
	_catalog_list.clear()
	var group := ""
	# List clips by group in first-seen order, so a clip appended to the catalog
	# still appears under its group while catalog indices stay stable.
	var groups: Array = []
	for clip in catalog:
		if clip.group not in groups:
			groups.append(clip.group)
	var order := range(catalog.size())
	order.sort_custom(func(a: int, b: int): return groups.find(catalog[a].group) * 1000 + a < groups.find(catalog[b].group) * 1000 + b)
	for index in order:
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

## Returns the selected motion staged on the chosen tack when direction-free.
func active_clip() -> Dictionary:
	return Catalog.on_tack(catalog[selected], tack_side)

## Returns "port" or "starboard" for the current tack_side.
func tack_name() -> String:
	return "port" if tack_side > 0.0 else "starboard"

## Switches tack staging (+1 port, -1 starboard) and rebuilds the replays.
func set_tack(side: float) -> void:
	tack_side = side
	_tack_choice.select(0 if side > 0.0 else 1)
	_rebuild_replays()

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
	_status.text = Catalog.source(catalog[selected])
	_scrubber.set_block_signals(true)
	_scrubber.max_value = roundi(float(catalog[selected].duration) * Catalog.FPS)
	_scrubber.set_block_signals(false)
	for child in _phase_buttons.get_children():
		_phase_buttons.remove_child(child)
		child.queue_free()
	for phase in Catalog.phases(catalog[selected]):
		var target := roundi(float(phase[0]) * Catalog.FPS)
		_button(_phase_buttons, phase[1], func():
			playing = false
			seek_tick(target))
	var own_side: bool = catalog[selected].has("side")
	_tack_choice.disabled = own_side
	_tack_choice.tooltip_text = "This motion is defined for one direction; pick its mirror in the library" if own_side else "Stage this motion with the sail to port or starboard"
	var trial: bool = TrickTrial.TRICKS.has(catalog[selected].id)
	_play_button.disabled = not trial
	_play_button.tooltip_text = "Run this trick in the real game with the working copy on the selected tack" if trial else "Play in game covers: " + ", ".join(TrickTrial.TRICKS.keys())
	_rebuild_inspector()
	_rebuild_replays()

func _rebuild_replays() -> void:
	_rig_choice.select(0 if authored else 1)
	var clip := active_clip()
	_timeline.clip = clip
	for lane in lanes:
		Studio.show_floor(lane.get_parent(), clip)
	for index in 2:
		lanes[index].configure(clip, reference if index == 0 else edited, authored)
	ghost.visible = ghost_enabled
	if ghost_enabled:
		ghost.configure(clip, reference, authored)
		_apply_ghost_look(ghost)
	seek_tick(roundi(playhead * Catalog.FPS))
	_refresh_trails()

func _replays() -> Array:
	return lanes + [ghost] if ghost_enabled else lanes

# Tints the reference rider and rig. Its board matches the working copy's
# exactly, so it is hidden rather than drawn over it.
func _apply_ghost_look(node: Node, rig_part := false) -> void:
	var visual: Node = ghost.visual
	rig_part = rig_part or node == visual._rider_rig or node == visual._sail_pivot
	if node is GeometryInstance3D:
		node.visible = rig_part
		var material := StandardMaterial3D.new()
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.cull_mode = BaseMaterial3D.CULL_DISABLED
		material.albedo_color = GHOST
		node.material_override = material
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for child in node.get_children():
		_apply_ghost_look(child, rig_part)

func _set_art_style(index: int) -> void:
	get_node("/root/GameSettings").set_art_style(index)
	_style_choice.select(index)
	if ghost_enabled:
		_apply_ghost_look.call_deferred(ghost)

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
		_inspector.add_child(_label(pose.to_upper() + "  /  ENTRY & RELEASE", 12, ACCENT))
		_inspector.add_child(_wrapped("How the torso and limbs move into and out of this pose. Gameplay still decides when it starts and ends. Off: torso response and a 0.22 s limb blend.", MUTED))
		for phase_name in Tuning.PHASES:
			_add_phase_control(pose, phase_name)
		_inspector.add_child(HSeparator.new())
		_inspector.add_child(_label(pose.to_upper() + "  /  HAND & FOOT TARGETS", 12, ACCENT))
		_inspector.add_child(_wrapped("Drag a handle in the working copy, or Pin to hold the current position. A target bends that limb toward it and replaces its angles. Metres in board space: X starboard, Y up, Z aft.", MUTED))
		for end in Tuning.TARGETS:
			_add_target_control(pose, end)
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
		_inspector.add_child(_wrapped("Watch foot plants, boom transfers and the return to support. Contact constraints remain active.", MUTED))
	_inspector.add_child(HSeparator.new())
	_button(_inspector, "Use copy as reference", pin_reference)
	_button(_inspector, "Reset copy to reference", reset_edited)
	_inspector.add_child(_wrapped("Tuning is shared across related motions. Export a .tres to reuse it in the game.", MUTED))

# Adds seconds, Tween curve, and easing controls for one phase with a preview curve.
func _add_phase_control(pose: String, phase_name: String) -> void:
	var shape := edited.phase(pose, phase_name)
	var toggle := CheckBox.new()
	toggle.text = "Shape " + phase_name
	toggle.button_pressed = not shape.is_empty()
	toggle.toggled.connect(func(on: bool):
		if on:
			edited.set_phase(pose, phase_name, Replay.Presentation.LIMB_BLEND_SECONDS, Tween.TRANS_SINE, Tween.EASE_IN_OUT)
		else:
			edited.clear_phase(pose, phase_name)
		_tuning_changed()
		_rebuild_inspector.call_deferred())
	_inspector.add_child(toggle)
	if shape.is_empty():
		return
	var row := HBoxContainer.new()
	_inspector.add_child(row)
	var seconds := SpinBox.new()
	seconds.min_value = Tuning.PHASE_SECONDS[0]
	seconds.max_value = Tuning.PHASE_SECONDS[1]
	seconds.step = 0.01
	seconds.value = shape.seconds
	seconds.suffix = "s"
	seconds.tooltip_text = phase_name.capitalize() + " time"
	row.add_child(seconds)
	var curve := OptionButton.new()
	for label in Tuning.TRANSITIONS:
		curve.add_item(label)
	curve.select(shape.transition)
	curve.tooltip_text = "Curve (Godot Tween transition)"
	row.add_child(curve)
	var easing := OptionButton.new()
	for label in Tuning.EASES:
		easing.add_item(label)
	easing.select(shape.ease)
	easing.tooltip_text = "Easing"
	row.add_child(easing)
	var sketch := Control.new()
	sketch.custom_minimum_size = Vector2(240, 34)
	sketch.draw.connect(func():
		var current := edited.phase(pose, phase_name)
		var points := PackedVector2Array()
		for step in 33:
			var t := step / 32.0
			points.append(Vector2(t * sketch.size.x, (1.0 - 0.8 * Tuning.shape_weight(current, t * current.seconds)) * sketch.size.y - 0.1 * sketch.size.y))
		sketch.draw_line(Vector2(0, 0.1 * sketch.size.y), Vector2(sketch.size.x, 0.1 * sketch.size.y), MUTED * Color(1, 1, 1, 0.4))
		sketch.draw_polyline(points, ACCENT, 2.0, true))
	_inspector.add_child(sketch)
	var apply := func(_value: Variant = null):
		edited.set_phase(pose, phase_name, seconds.value, curve.selected, easing.selected)
		sketch.queue_redraw()
		_tuning_changed()
	seconds.value_changed.connect(apply)
	curve.item_selected.connect(apply)
	easing.item_selected.connect(apply)

func _add_target_control(pose: String, end: String) -> void:
	var row := HBoxContainer.new()
	_inspector.add_child(row)
	var end_label := _label(end.capitalize(), 13, END_COLORS[end])
	end_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(end_label)
	if not edited.has_target(pose, end):
		_button(row, "Pin", func(): pin_target(pose, end))
		return
	_button(row, "Clear", func():
		edited.clear_target(pose, end)
		_tuning_changed()
		_rebuild_inspector())
	var values := HBoxContainer.new()
	_inspector.add_child(values)
	for axis in 3:
		var spin := SpinBox.new()
		spin.min_value = Tuning.TARGET_MIN[axis]
		spin.max_value = Tuning.TARGET_MAX[axis]
		spin.step = 0.01
		spin.value = edited.target(pose, end)[axis]
		spin.custom_minimum_size.x = 74
		spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		spin.tooltip_text = "%s %s (m)" % [end, ["X", "Y", "Z"][axis]]
		spin.value_changed.connect(func(value: float):
			var target_pos := edited.target(pose, end)
			target_pos[axis] = value
			edited.set_target(pose, end, target_pos)
			_tuning_changed())
		values.add_child(spin)

## Holds an end point where the working copy shows it now. Outside the pose,
## this is the limb's rest reach, which still makes a sensible start. Targets
## are stored on port tack, and starboard shows them mirrored on the other limb.
func pin_target(pose: String, end: String) -> void:
	var stance: RiderStance = lanes[1].visual.stance
	edited.set_target(pose, end, stance.mirror_trick_point(stance.limb_endpoint(stance.trick_end_joint(end))))
	_tuning_changed()
	_rebuild_inspector()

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
	lanes[1].restart()
	_pending_seek = roundi(playhead * Catalog.FPS)
	_status.text = "Unsaved working copy · Reference held fixed · Save a draft or export to keep these changes"
	if _dragging.is_empty():
		_refresh_trails()

## Promotes the working copy to the pinned reference tuning.
func pin_reference() -> void:
	reference = edited.duplicate(true)
	_rebuild_replays()
	_status.text = "Reference updated from working copy · Both lanes now begin with identical tuning"

## Resets the working copy back to the pinned reference tuning.
func reset_edited() -> void:
	edited = reference.duplicate(true)
	_rebuild_inspector()
	_rebuild_replays()
	_status.text = "Working copy reset to reference · Save to replace your local draft"

## Seeks every active replay lane to tick and refreshes transport readouts.
func seek_tick(value: int) -> void:
	_pending_seek = -1
	var tick := clampi(value, 0, int(_scrubber.max_value))
	playhead = float(tick) / Catalog.FPS
	for lane in _replays():
		lane.seek(tick)
	_sync_transport()

## Pauses playback and advances or rewinds by direction frames.
func step_frame(direction: int) -> void:
	playing = false
	seek_tick(roundi(playhead * Catalog.FPS) + direction)

## Toggles playback, restarting from tick 0 if already at the end of the clip.
func toggle_playback() -> void:
	playing = not playing
	if playing and playhead >= float(catalog[selected].duration):
		seek_tick(0)
	_sync_transport()

func _process(delta: float) -> void:
	if lanes.is_empty():
		return
	_poll_play_in_game()
	if _drag_dirty:
		_drag_dirty = false
		_tuning_changed()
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
				for lane in _replays():
					lane.restart()
			else:
				playhead = duration
				playing = false
		var tick := floori(playhead * Catalog.FPS)
		for lane in _replays():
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
	_update_handles()

# Shows handles while a trick pose is active. A set target draws at the target
# itself so a reach the limb cannot complete stays visible.
func _update_handles() -> void:
	var replay: Replay = lanes[1]
	var pose: String = replay.visual.stance.active_pose if is_instance_valid(replay.visual) else ""
	for end in handles:
		var handle: MeshInstance3D = handles[end]
		handle.visible = not pose.is_empty()
		if not handle.visible or end == _dragging:
			continue
		var stance: RiderStance = replay.visual.stance
		var point := stance.mirror_trick_point(edited.target(pose, end)) if edited.has_target(pose, end) else stance.limb_endpoint(stance.trick_end_joint(end))
		handle.global_position = replay.visual.to_global(point)

func _pick_handle(screen_pos: Vector2) -> String:
	var best := ""
	var nearest := HANDLE_PICK_PX
	for end in handles:
		var handle: MeshInstance3D = handles[end]
		if not handle.visible or cameras[1].is_position_behind(handle.global_position):
			continue
		var distance := cameras[1].unproject_position(handle.global_position).distance_to(screen_pos)
		if distance < nearest:
			nearest = distance
			best = end
	return best

func _drag_handle(screen_pos: Vector2) -> void:
	var camera := cameras[1]
	var hit: Variant = _drag_plane.intersects_ray(camera.project_ray_origin(screen_pos), camera.project_ray_normal(screen_pos))
	if hit == null:
		return
	handles[_dragging].global_position = hit
	edited.set_target(_drag_pose, _dragging, lanes[1].visual.stance.mirror_trick_point(lanes[1].visual.to_local(hit)))
	_drag_dirty = true

# Rebuilds hand and foot paths over the whole clip using the offscreen studio.
func _refresh_trails() -> void:
	if _trails == null:
		return
	var mesh: ImmediateMesh = _trails.mesh
	mesh.clear_surfaces()
	if not trails_enabled or studio == null:
		return
	var profiles := [[edited, 1.0]]
	if ghost_enabled:
		profiles.append([reference, 0.45])
	var clip := active_clip()
	var replay: Replay = studio._replay
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	for profile in profiles:
		replay.configure(clip, profile[0], authored)
		var paths := {}
		for end in END_JOINTS:
			paths[end] = PackedVector3Array()
		for tick in range(0, roundi(float(clip.duration) * Catalog.FPS) + 1, 2):
			replay.seek(tick)
			for end in END_JOINTS:
				paths[end].append(replay.visual.to_global(replay.visual.stance.limb_endpoint(END_JOINTS[end])))
		for end in END_JOINTS:
			var color: Color = END_COLORS[end]
			color.a = profile[1]
			mesh.surface_begin(Mesh.PRIMITIVE_LINE_STRIP, material)
			for point in paths[end]:
				mesh.surface_set_color(color)
				mesh.surface_add_vertex(point)
			mesh.surface_end()

## Moves both orbit cameras to a named preset from Studio.VIEWS.
func set_camera(view: String) -> void:
	var preset := Studio.camera_preset(view)
	camera_yaw = preset.yaw
	camera_pitch = preset.pitch
	camera_distance = preset.distance
	camera_target = preset.target
	_update_cameras()

## Returns the current orbit camera parameters as a view dictionary.
func current_view() -> Dictionary:
	return {"yaw": camera_yaw, "pitch": camera_pitch, "distance": camera_distance, "target": camera_target}

func _camera_input(event: InputEvent, lane: int) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed and lane == 1:
			_dragging = _pick_handle(event.position)
			if not _dragging.is_empty():
				playing = false
				_drag_pose = lanes[1].visual.stance.active_pose
				_drag_plane = Plane(cameras[1].global_basis.z, handles[_dragging].global_position)
				_status.text = "Placing %s for the %s pose · release to keep it" % [_dragging.capitalize().to_lower(), _drag_pose]
				_sync_transport()
				return
		elif not event.pressed and not _dragging.is_empty():
			_dragging = ""
			_refresh_trails()
			_rebuild_inspector()
			return
	if event is InputEventMouseMotion and not _dragging.is_empty():
		_drag_handle(event.position)
		return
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
	if lanes.size() < cameras.size():
		return
	for camera in cameras:
		Studio.place_camera(camera, current_view(), lanes[0], track_rig)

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
	var tick := floori(playhead * Catalog.FPS)
	var clip_id: String = catalog[selected].id
	var modes := {"load": FileDialog.FILE_MODE_OPEN_FILE, "open": FileDialog.FILE_MODE_OPEN_FILE, "variants": FileDialog.FILE_MODE_OPEN_FILES}
	_file_dialog.file_mode = modes.get(action, FileDialog.FILE_MODE_SAVE_FILE)
	_file_dialog.title = {
		"load": "Load rider tuning", "export": "Export rider tuning",
		"capture": "Capture frame + tuning + replay details", "filmstrip": "Export phase filmstrip",
		"variants": "Choose tuning variants to compare at this frame", "open": "Open a capture bundle",
	}[action]
	var filters := {"capture": "*.png ; Frame capture", "filmstrip": "*.png ; Filmstrip", "open": "*.json ; Capture bundle"}
	_file_dialog.filters = PackedStringArray([filters.get(action, "*.tres ; Rider animation tuning")])
	_file_dialog.current_dir = ProjectSettings.globalize_path("user://")
	_file_dialog.current_file = {
		"load": "animation-lab-draft.tres", "export": "rider-animation.tres", "open": "",
		"capture": "%s-%s-%03d.png" % [clip_id, tack_name(), tick], "variants": "",
		"filmstrip": "%s-%s-filmstrip.png" % [clip_id, tack_name()],
	}[action]
	_file_dialog.popup_centered_ratio(0.7)

## Builds metadata shared by every capture bundle, read back by open_capture.
func capture_details(path: String) -> Dictionary:
	return {
		"schema": CAPTURE_SCHEMA,
		"claim": Catalog.source(catalog[selected]),
		"clip": catalog[selected].id, "tick": floori(playhead * Catalog.FPS), "side": active_clip().get("side", 1.0),
		"fps": Catalog.FPS, "authored": authored,
		"art_style": get_node("/root/GameSettings").art_style,
		"camera": {"yaw": camera_yaw, "pitch": camera_pitch, "distance": camera_distance, "track_rig": track_rig,
			"target": [camera_target.x, camera_target.y, camera_target.z]},
		"physics": {"reference": lanes[0].physics_readout(), "working_copy": lanes[1].physics_readout()},
		"working_copy": path.get_file().get_basename() + ".tres",
		"reference": path.get_file().get_basename() + "-reference.tres",
	}

## Writes PNG, working `.tres`, reference `-reference.tres` and JSON together.
func write_bundle(path: String, image: Image, details: Dictionary) -> Error:
	var error := image.save_png(path) if image != null and not image.is_empty() else ERR_CANT_CREATE
	if error == OK:
		error = ResourceSaver.save(edited, path.get_basename() + ".tres")
	if error == OK:
		error = ResourceSaver.save(reference, path.get_basename() + "-reference.tres")
	if error == OK:
		var file := FileAccess.open(path.get_basename() + ".json", FileAccess.WRITE)
		if file == null:
			error = FileAccess.get_open_error()
		else:
			file.store_string(JSON.stringify(details, "\t") + "\n")
	return error

## Reference and working copy at the current frame and camera, rendered
## offscreen so the capture never waits for the window to present.
func capture_frame(path: String) -> Error:
	playing = false
	_sync_transport()
	var tick := floori(playhead * Catalog.FPS)
	_status.text = "Capturing · %s · %03d" % [catalog[selected].name, tick]
	var title := "%s · %s tack · %s · %03d" % [catalog[selected].name, tack_name().capitalize(), Catalog.phase_at(catalog[selected], playhead), tick]
	var image: Image = await studio.sheet(title, active_clip(), [["Reference", reference], ["Working copy", edited]], [tick], [["Current", current_view()]], authored, track_rig)
	var error := write_bundle(path, image, capture_details(path))
	_status.text = "Captured frame + both tuning resources + replay details: " + path if error == OK else "Capture incomplete: " + error_string(error)
	return error

## Reference vs working copy at every phase midpoint from three cameras.
func export_filmstrip(path: String, views := ["Side", "Front", "Close"]) -> Error:
	playing = false
	_sync_transport()
	_status.text = "Rendering filmstrip · %s" % catalog[selected].name
	var started := Time.get_ticks_msec()
	var ticks := Catalog.phase_ticks(catalog[selected])
	var view_specs := views.map(func(view): return [view, Studio.camera_preset(view)])
	var title := "%s · %s tack · %s rider" % [catalog[selected].name, tack_name().capitalize(), "authored" if authored else "fallback"]
	var image: Image = await studio.sheet(title, active_clip(), [["Reference", reference], ["Working copy", edited]], ticks, view_specs, authored, true)
	var details := capture_details(path)
	details.kind = "filmstrip"
	details.ticks = ticks
	details.views = views
	var error := write_bundle(path, image, details)
	_status.text = ("Filmstrip (%d frames × %d cameras) in %.1fs: %s" % [ticks.size(), views.size(), (Time.get_ticks_msec() - started) / 1000.0, path]) if error == OK else "Filmstrip incomplete: " + error_string(error)
	return error

## Several tuning files beside the reference and working copy at this frame.
func render_variants(paths: Array, output := "") -> Error:
	playing = false
	_sync_transport()
	var profiles := [["Reference", reference], ["Working copy", edited]]
	for path in paths:
		var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Tuning
		if loaded == null or not loaded.is_valid():
			_status.text = "Variant grid: %s is not a valid rider animation tuning" % path
			return ERR_INVALID_DATA
		profiles.append([String(path).get_file().get_basename(), loaded])
	var tick := floori(playhead * Catalog.FPS)
	if output.is_empty():
		output = String(paths[0]).get_base_dir().path_join("variants-%s-%s-%03d.png" % [catalog[selected].id, tack_name(), tick])
	var title := "%s · %s tack · %03d · %d variants" % [catalog[selected].name, tack_name().capitalize(), tick, paths.size()]
	var image: Image = await studio.sheet(title, active_clip(), profiles, [tick], [["Current", current_view()], ["Close", Studio.camera_preset("Close")]], authored, track_rig)
	var details := capture_details(output)
	details.kind = "variants"
	details.variants = paths
	var error := write_bundle(output, image, details)
	_status.text = "Variant grid: " + output if error == OK else "Variant grid incomplete: " + error_string(error)
	return error

## Restores a capture's motion, frame, tack, rig, style, camera and profiles.
func open_capture(path: String) -> Error:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	var index := -1
	if data is Dictionary:
		for candidate in catalog.size():
			if catalog[candidate].id == data.get("clip", ""):
				index = candidate
	if index < 0:
		_status.text = "Could not open: not an Animation Lab capture bundle"
		return ERR_INVALID_DATA
	var folder := path.get_base_dir()
	var working := ResourceLoader.load(folder.path_join(data.working_copy), "", ResourceLoader.CACHE_MODE_IGNORE) as Tuning
	var pinned := ResourceLoader.load(folder.path_join(data.reference), "", ResourceLoader.CACHE_MODE_IGNORE) as Tuning
	if working == null or pinned == null or not working.is_valid() or not pinned.is_valid():
		_status.text = "Could not open: the bundle's tuning resources are missing or invalid"
		return ERR_FILE_CORRUPT
	reference = pinned.duplicate(true)
	edited = working.duplicate(true)
	authored = bool(data.get("authored", true))
	tack_side = float(data.get("side", 1.0))
	_tack_choice.select(0 if tack_side > 0.0 else 1)
	_set_art_style(int(data.get("art_style", get_node("/root/GameSettings").art_style)))
	var camera: Dictionary = data.get("camera", {})
	camera_yaw = camera.get("yaw", camera_yaw)
	camera_pitch = camera.get("pitch", camera_pitch)
	camera_distance = camera.get("distance", camera_distance)
	track_rig = camera.get("track_rig", track_rig)
	var target: Array = camera.get("target", [camera_target.x, camera_target.y, camera_target.z])
	camera_target = Vector3(target[0], target[1], target[2])
	_select_clip(index)
	playing = false
	seek_tick(int(data.get("tick", 0)))
	_status.text = "Opened capture: " + path
	return OK

## Runs the selected trick through the real game with the working copy, on
## this tack, in a separate process. The result lands in the status line.
func play_in_game() -> Error:
	var trick: String = catalog[selected].id
	if not TrickTrial.TRICKS.has(trick):
		return ERR_UNAVAILABLE
	if _play_pid > 0 and OS.is_process_running(_play_pid):
		_status.text = "Play in game is already running (pid %d)" % _play_pid
		return ERR_BUSY
	var profile := _save_play_profile()
	if profile.is_empty():
		return ERR_FILE_CANT_WRITE
	var output := ProjectSettings.globalize_path(PLAY_DIR)
	DirAccess.remove_absolute(output.path_join(TrickTrial.REPORT))
	_play_pid = OS.create_process(OS.get_executable_path(), [
		"--path", ProjectSettings.globalize_path("res://"), "--script", "res://tests/trick_trial.gd", "--",
		"--trick=" + trick, "--tack=" + tack_name(), "--view=close",
		"--mode=%d" % get_node("/root/GameSettings").kit.sailing_realism,
		"--profile=" + profile, "--output-dir=" + output,
	])
	_status.text = ("Playing %s on %s in the game with the working copy…" % [catalog[selected].name, tack_name()]) if _play_pid > 0 else "Play in game could not start Godot"
	return OK if _play_pid > 0 else ERR_CANT_FORK

## Opens the normal interactive game with the working copy, so its motions can
## be tried with real input. The game applies it for that launch only.
func play_freely() -> Error:
	var profile := _save_play_profile()
	if profile.is_empty():
		return ERR_FILE_CANT_WRITE
	var args := PackedStringArray(["--path", ProjectSettings.globalize_path("res://"), "--", "--animation-profile=" + profile])
	var pid := OS.create_process(OS.get_executable_path(), args)
	_status.text = ("Playing freely with the working copy (%s)" % profile.get_file()) if pid > 0 else "Play freely could not start Godot"
	return OK if pid > 0 else ERR_CANT_FORK

# Saves the working copy where game launches read it, apart from both the
# runtime profile and the author's drafts. Returns "" on failure.
func _save_play_profile() -> String:
	DirAccess.make_dir_recursive_absolute(PLAY_DIR)
	var profile := ProjectSettings.globalize_path(PLAY_DIR.path_join("working-copy.tres"))
	var error := ResourceSaver.save(edited, profile)
	if error != OK:
		_status.text = "Could not save the working copy to play it: " + error_string(error)
		return ""
	return profile

func _poll_play_in_game() -> void:
	if _play_pid <= 0 or OS.is_process_running(_play_pid):
		return
	_play_pid = -1
	var report: Variant = JSON.parse_string(FileAccess.get_file_as_string(PLAY_DIR.path_join(TrickTrial.REPORT)))
	if not report is Dictionary or report.cases.is_empty():
		_status.text = "Play in game ended without a report (window closed early?)"
		return
	var row: Dictionary = report.cases[0]
	_status.text = "In game · %s · %s · landed \"%s\" · peak rig roll %.0f N·m%s  ·  %s" % [
		row.case, "PASS" if report.failures.is_empty() else "FAIL", row.trick_label, row.max_roll_moment_nm,
		"" if report.failures.is_empty() else " · " + "; ".join(report.failures), ProjectSettings.globalize_path(PLAY_DIR)]

## Validates and saves the working-copy tuning resource to path.
func save_profile(path: String) -> Error:
	if not edited.is_valid():
		_status.text = "Could not save: tuning contains an invalid value"
		return ERR_INVALID_DATA
	var error := ResourceSaver.save(edited, path)
	if error == OK:
		_status.text = "Saved: " + ProjectSettings.globalize_path(path)
	else:
		_status.text = "Could not save: " + error_string(error)
	return error

## Loads a tuning resource from path into the working copy and refreshes lanes.
func load_profile(path: String) -> Error:
	var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Tuning
	if loaded == null or not loaded.is_valid():
		_status.text = "Could not load: choose a valid rider animation tuning .tres"
		return ERR_INVALID_DATA
	edited = loaded.duplicate(true)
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

func _wrapped(value: String, color: Color) -> Label:
	var label := _label(value, 12, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 240
	return label

func _button(parent: Node, value: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = value
	button.pressed.connect(action)
	parent.add_child(button)
	return button
