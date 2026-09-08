extends SceneTree

## Deterministic native rendered pose replay, not input/physics evidence.
## Run at 60 fps with --write-movie /absolute/output.avi; see rider_input_trials.gd
## for actual controller scenarios. Both views repeat exactly the same timeline.
const DT := 1.0 / 60.0
const CYCLE := 24.0
const OUT := "res://../docs/playtests/rider-motion/"
var captures: Array = []
var events: Array = []
var last_phase := ""
var frame := RiderPresentation.Frame.new()

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var started := Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	var label := args[0] if not args.is_empty() else "after"
	var settings := root.get_node("GameSettings")
	settings.graphics_quality = 1
	settings.sea_condition = 0
	var game := preload("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.profile_director._persistence_enabled = false
	game.profile_director.profile._autosave = false
	for child in game.get_children():
		_freeze(child)
		if child is CanvasLayer:
			child.visible = false
	var player := game.get_node("WindSurfer") as WindSurfer
	player.global_position = Vector3(30.0, WindSurfer.WATER_RIDE_HEIGHT, 45.0)
	player.rotation = Vector3.ZERO
	player.velocity = Vector3.ZERO
	var rig := player.presentation
	if args.size() > 1 and args[1] == "fallback":
		rig.hide()
		rig = RiderPresentation.new("")
		player.add_child(rig)
	var camera_rig := player.get_node("SpringFollowCamera") as Node3D
	var camera := camera_rig.get_node("ChaseCamera") as Camera3D
	var overlay := CanvasLayer.new()
	var caption := Label.new()
	caption.position = Vector2(24, 22)
	caption.add_theme_font_size_override("font_size", 24)
	overlay.add_child(caption)
	root.add_child(overlay)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
	for tick in int(CYCLE * 2.0 / DT):
		var close := tick >= int(CYCLE / DT)
		var t := fmod(tick * DT, CYCLE)
		if is_zero_approx(t):
			rig.reset_pose(0.0, 0.66)
		var phase := _timeline(t)
		frame.trick_active = args.size() > 1 and t >= 22.0
		if frame.trick_active:
			phase = "freestyle-grab"
			frame.current_grab = "tail"
			frame.trick_rotation = Vector3(0.0, (t - 22.0) * TAU, 0.0)
		rig.advance(frame, DT)
		var view := "close" if close else "normal"
		if phase != last_phase:
			events.append({"seconds": tick * DT, "phase": phase, "view": view})
			last_phase = phase
		if close:
			camera_rig.global_position = player.global_position + Vector3(-3.3, 2.7, 4.6)
			camera_rig.look_at(player.global_position + Vector3(0.0, 1.2, 0.1))
			camera.fov = 43.0
		else:
			# Stationary gameplay camera's actual distance, height, look-ahead/FOV.
			camera_rig.global_position = player.global_position + Vector3(0.0, 4.6, 10.5)
			camera_rig.look_at(player.global_position + Vector3(0.0, 0.8, -5.5))
			camera.fov = 67.0
		caption.text = "%s · %s · %s  %.2fs\nNative pose replay · 60 fps · gameplay state supplied" % [label, view, phase, t]
		await process_frame
		await RenderingServer.frame_post_draw
		# Regular samples preserve actual phase labels, both views and endpoints.
		if tick % 30 == 0:
			var path := OUT + "%s-%s-%04d.png" % [label, view, roundi(t * 60)]
			root.get_texture().get_image().save_png(path)
			captures.append({"seconds": tick * DT, "phase": phase, "view": view, "path": path})
	var result := {"claim": "deterministic native pose replay, not input physics", "fps": 60, "duration_seconds": CYCLE * 2, "events": events, "captures": captures, "wall_seconds": (Time.get_ticks_msec() - started) / 1000.0}
	FileAccess.open(OUT + label + "-manifest.json", FileAccess.WRITE).store_string(JSON.stringify(result, "\t") + "\n")
	print("RIDER_CAPTURE ", JSON.stringify({"label": label, "wall_seconds": result.wall_seconds, "frames": CYCLE * 2 / DT}))
	game.queue_free()
	overlay.queue_free()
	await process_frame
	quit()

func _timeline(t: float) -> String:
	frame.maneuver = &"none"
	frame.maneuver_progress = 0.0
	frame.recovery_phase = &"riding"
	frame.recovery_progress = 0.0
	frame.recovery_elapsed_seconds = 0.0
	frame.sail_rotation_angle = 0.66
	var phase := "reach"
	for spec in [[0.8, 3.8, "port-tack", -1.0], [4.6, 7.6, "starboard-tack", 1.0], [8.4, 10.4, "port-gybe", -1.0], [11.2, 13.2, "starboard-gybe", 1.0]]:
		if t >= spec[0] and t < spec[1]:
			phase = spec[2]
			frame.maneuver = &"tack" if "tack" in phase else &"gybe"
			frame.maneuver_progress = inverse_lerp(spec[0], spec[1], t)
			frame.maneuver_start_wind_side = spec[3]
			frame.sail_rotation_angle = -spec[3] * 0.66 * lerpf(1.0, -1.0, smoothstep(0.14, 0.86, frame.maneuver_progress))
	if (t >= 3.8 and t < 4.6) or (t >= 10.4 and t < 11.2):
		frame.sail_rotation_angle = -0.66
	for spec in [[13.2, 14.35, "catapult"], [14.35, 16.0, "treading"], [16.0, 17.35, "climbing"]]:
		if t >= spec[0] and t < spec[1]:
			phase = spec[2]
			frame.recovery_phase = StringName(phase)
			frame.recovery_elapsed_seconds = t - spec[0]
			frame.recovery_progress = inverse_lerp(spec[0], spec[1], t)
	if t >= 17.35 and t < 19.0:
		phase = "resumed"
	if t >= 19.0 and t < 22.0:
		phase = "reversed-tack"
		frame.maneuver = &"tack"
		frame.maneuver_start_wind_side = -1.0
		frame.maneuver_progress = sin((t - 19.0) / 3.0 * PI) * 0.63
		frame.sail_rotation_angle = 0.66 * lerpf(1.0, -1.0, smoothstep(0.14, 0.86, frame.maneuver_progress))
	frame.apparent_wind = Vector3.RIGHT * 11.0
	frame.true_wind = Vector3.RIGHT * 11.0
	frame.sail_force_n = 650.0
	frame.sheet_tension = 0.7
	frame.rider_lean_ratio = -signf(frame.sail_rotation_angle) * 0.45
	frame.heel_angle = -signf(frame.sail_rotation_angle) * 0.06
	frame.planing_factor = 0.65
	frame.steering = sin(frame.maneuver_progress * PI) * 0.6
	return phase

func _freeze(node: Node) -> void:
	node.set_process(false)
	node.set_physics_process(false)
	for child in node.get_children():
		_freeze(child)
