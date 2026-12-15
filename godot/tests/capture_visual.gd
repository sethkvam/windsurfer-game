extends SceneTree

const TestTemp := preload("res://tests/test_temp.gd")

## Manual visual-regression capture.
## Usage: Godot --path godot --script res://tests/capture_visual.gd -- /tmp/frame.png 0 [ride|focused|instrumented|shift-hud|wind-map|playtest-result|shore|course|ghost|catapult|treading|climbing|lean-<degrees>|board|board-<index>|sail-shadow|wind-shadow|windsock|gusts|trick|harness|harness-off|foil|rail|custom|profile|controls] [clean|wet|weathered]

func _initialize() -> void:
	call_deferred("_capture")

func _capture() -> void:
	var arguments := OS.get_cmdline_user_args()
	var output_path := arguments[0] if not arguments.is_empty() else TestTemp.path("windfall-capture.png")
	var art_style := int(arguments[1]) if arguments.size() > 1 else 0
	var capture_mode := arguments[2] if arguments.size() > 2 else "ride"
	var condition_mode := arguments[3] if arguments.size() > 3 else "clean"
	var settings := root.get_node_or_null("GameSettings")
	if settings != null:
		settings.set_art_style(art_style)
		settings.set_graphics_quality(2)
		if capture_mode == "instrumented":
			settings.set_instrumented_hud(true)
		if capture_mode == "custom":
			settings.set_outfit_style(3)
			settings.set_helmet_style(1)
			settings.set_skin_tone(2)
			settings.set_board_livery(3)
			settings.set_sail_livery(3)

	var game := preload("res://main.tscn").instantiate()
	root.add_child(game)
	for _frame in 12:
		await physics_frame
		await process_frame
	# Apply the deterministic comparison state after the live scene has finished
	# its initial provider/style setup so capture-only weather is not overwritten.
	_apply_capture_condition(game, condition_mode)

	var player := game.get_node("WindSurfer") as WindSurfer
	if capture_mode == "profile":
		_prepare_profile_capture(game)
	elif capture_mode == "controls":
		game.get_node("InputDirector").show_controls()
	elif capture_mode == "playtest-result":
		_prepare_playtest_result_capture(game)
	elif capture_mode in ["focused", "instrumented"]:
		_prepare_hud_capture(game, player)
	elif capture_mode == "shift-hud":
		_prepare_shift_hud_capture(game, player)
	elif capture_mode == "wind-map":
		_prepare_wind_map_capture(game, player)
	elif capture_mode in ["catapult", "treading", "climbing"]:
		_prepare_recovery_capture(player, capture_mode)
	elif capture_mode.begins_with("lean-"):
		_prepare_lean_capture(player, float(capture_mode.trim_prefix("lean-")))
	elif capture_mode == "course":
		_prepare_course_capture(game, player)
	elif capture_mode == "ghost":
		await _prepare_ghost_capture(game, player)
	elif capture_mode == "board":
		_prepare_board_capture(player)
	elif capture_mode.begins_with("board-"):
		# board-<BoardTypes index>: the same close-up of another board.
		_prepare_board_capture(player)
		player.lend_board(int(capture_mode.trim_prefix("board-")))
	elif capture_mode == "sail-shadow":
		_prepare_sail_shadow_capture(game, player)
	elif capture_mode == "windsock":
		_prepare_windsock_capture(game, player)
	elif capture_mode == "gusts":
		_prepare_gust_capture(game, player)
	elif capture_mode == "wind-shadow":
		_prepare_wind_shadow_capture(game, player)
	elif capture_mode == "rail":
		_prepare_rail_capture(game, player)
	elif capture_mode == "ramp":
		_prepare_ramp_capture(game, player)
	elif capture_mode == "trick":
		_prepare_trick_capture(player)
	elif capture_mode in ["harness", "harness-off"]:
		_prepare_harness_capture(game, player, capture_mode == "harness")
	elif capture_mode == "foil":
		_prepare_foil_capture(game, player)
	elif capture_mode == "custom":
		_prepare_custom_capture(player)
	elif capture_mode == "shore":
		player.global_position = Vector3(-34.0, GameConfig.WATER_LEVEL + 0.52, -20.0)
		player.rotation.y = PI * 0.5
		player.velocity = Vector3.ZERO
	else:
		player.velocity = -player.global_transform.basis.z * 11.0
		var effects := player.get_node_or_null("BoardVFX")
		if effects != null:
			effects.update_from_state(11.0, 1.0, true, false, 1.0)
	# The startup selector owns a separate CanvasLayer from GameHUD. Visual-only
	# captures keep the frozen gameplay pose and show it without menu overlays.
	if capture_mode.begins_with("board-") or capture_mode in ["catapult", "treading", "climbing", "board", "sail-shadow", "wind-shadow", "windsock", "gusts", "trick", "rail", "ramp", "custom", "ghost", "harness", "harness-off", "foil"] or capture_mode.begins_with("lean-"):
		for child in game.get_children():
			if child is CanvasLayer:
				child.visible = false
	var settle_frames := 18 if capture_mode == "shore" else 60 if capture_mode in ["shift-hud", "wind-map"] else (12 if capture_mode in ["focused", "instrumented", "playtest-result"] else 4)
	for _frame in settle_frames:
		await process_frame

	var image := root.get_texture().get_image()
	if image == null:
		push_error("Visual capture requires a real rendering driver; do not use --headless")
		quit(1)
		return
	var error := image.save_png(output_path)
	if error != OK:
		push_error("Visual capture failed with error %d" % error)
		quit(1)
		return
	print("Saved Windfall visual capture: %s" % output_path)
	game.queue_free()
	# Give the real audio mixer time to retire synthesized WAV playbacks after
	# AudioDirector stops and detaches its streams during tree exit.
	for _frame in 4:
		await process_frame
	quit(0)

func _prepare_profile_capture(game: Node) -> void:
	var director := game.get_node_or_null("ProfileDirector")
	if director == null:
		return
	director.profile.observe_lap("windward-circuit", 74.38)
	director.profile.observe_lap("windward-circuit", 69.52)
	director.profile.observe_trick_score(1500)
	director.profile.observe_recovery()
	director.show_progress()

func _prepare_playtest_result_capture(game: Node) -> void:
	var session := preload("res://core/playtest_session.gd").new("")
	session.observe("accelerate", 740)
	game.get_node("ActivityHUD").show_playtest_result(session.report(), true)

func _prepare_hud_capture(game: Node, player: WindSurfer) -> void:
	var activity_director := game.get_node("ActivityDirector")
	var now := Time.get_ticks_msec()
	activity_director.start_first_ride()
	activity_director.controller.tick(now + 4000)
	player.velocity = -player.global_transform.basis.z * 8.4
	var events := root.get_node_or_null("GameEvents")
	if events != null:
		events.publish_telemetry({
			"speed_mps": 8.4,
			"true_wind_mps": 11.0,
			"apparent_wind_mps": 14.0,
			"sail_trim": 0.63,
			"sail_rotation_degrees": 38.0,
			"drive_force_n": 780.0,
			"yaw_moment_nm": 180.0,
			"heel_degrees": 12.0,
			"planing_factor": 0.72,
			"point_of_sail": "close reach",
			"maneuver": "starboard tack",
			"true_wind_vector": Vector3(2.0, 0.0, -10.8),
		})

## A close-hauled rider headed 9° by a wind shift, sailing in another sail's
## wind shadow: the compass shows the mean-wind diamond and the orange header
## arc, the panel says to tack, and the wind line reads dirty air.
func _prepare_shift_hud_capture(game: Node, player: WindSurfer) -> void:
	_prepare_hud_capture(game, player)
	player.set_physics_process(false)
	var heading := deg_to_rad(40.0)
	var wind := Vector3(0.0, 0.0, 11.0).rotated(Vector3.UP, deg_to_rad(9.0))
	var events := root.get_node_or_null("GameEvents")
	if events != null:
		events.publish_telemetry({
			"speed_mps": 7.6,
			"true_wind_mps": 9.2,
			"apparent_wind_mps": 14.0,
			"apparent_wind_vector": wind - Vector3(-sin(heading), 0.0, -cos(heading)) * 7.6,
			"sail_trim": 0.3,
			"sail_rotation_degrees": 14.0,
			"drive_force_n": 520.0,
			"yaw_moment_nm": 20.0,
			"heading_radians": heading,
			"planing_factor": 0.6,
			"point_of_sail": "close-hauled",
			"maneuver": "starboard tack",
			"true_wind_vector": wind * 0.84,
			"base_wind_vector": wind,
			"wind_shift_degrees": -9.0,
			"wind_shift_pattern": "Oscillating",
			"wind_shadow": 0.16,
		})


## The wind and control map's field arrows: a close-hauled rider with a gust
## band 25 m upwind, brightening the arrows ahead before it reaches the rider,
## and a rival's wake tinting the cells behind it amber.
func _prepare_wind_map_capture(game: Node, player: WindSurfer) -> void:
	_prepare_hud_capture(game, player)
	player.set_physics_process(false)
	var field := game.get_node("WindField") as WindField
	game.get_node("WeatherDirector").set_physics_process(false)
	field.set_weather({"wind_mps": 9.0, "wind_from_degrees": 0.0, "gust_delta_mps": 6.0, "gust_period_seconds": 9.0, "turbulence_mps": 0.6})
	field.simulation_time_seconds += 30.0
	# A still clock holds the gust and keeps the rival's wake fresh.
	field.set_physics_process(false)
	var heading := deg_to_rad(-40.0)
	player.rotation.y = heading
	var origin := player.global_position
	var along := Vector3(0.0, 0.0, 1.0)
	var best_time := field.simulation_time_seconds
	var best_gust := -1.0
	for step in 90:
		var time := field.simulation_time_seconds + step * 0.1
		var gust := field.sample_at(origin - along * 25.0, time).gust_velocity.length()
		if gust > best_gust:
			best_gust = gust
			best_time = time
	field.simulation_time_seconds = best_time
	# The rival reaches east upwind, so its wake runs back beside the rider.
	var rival := origin + Vector3(24.0, 0.0, -22.0)
	field.cast_shadow(99, rival, field.sample_at(rival, best_time).velocity - Vector3(6.0, 0.0, 0.0), 7.8)
	var wind := field.sample_at(origin, best_time, player.sim.get_instance_id())
	var forward := Vector3(-sin(heading), 0.0, -cos(heading))
	var events := root.get_node_or_null("GameEvents")
	if events != null:
		events.publish_telemetry({
			"speed_mps": 7.0,
			"true_wind_mps": wind.velocity.length(),
			"true_wind_vector": wind.velocity,
			"base_wind_vector": wind.base_velocity,
			"apparent_wind_vector": wind.velocity - forward * 7.0,
			"heading_radians": heading,
			"sail_trim": 0.3,
			"sail_rotation_degrees": -14.0,
			"drive_force_n": 520.0,
			"yaw_moment_nm": 20.0,
			"planing_factor": 0.6,
			"point_of_sail": "close-hauled",
			"maneuver": "port tack",
			"gust_factor": wind.gust_factor,
			"wind_shadow": wind.shadow_deficit,
		})


## Looks down a planing rider's wake of slowed air: two other sails upwind
## shade the water into pale slicks along their apparent wind.
func _prepare_wind_shadow_capture(game: Node, player: WindSurfer) -> void:
	var field := game.get_node("WindField") as WindField
	game.get_node("WeatherDirector").set_physics_process(false)
	field.set_weather({"wind_mps": 11.0, "wind_from_degrees": 270.0, "gust_delta_mps": 0.0, "gust_period_seconds": 9.0})
	field.simulation_time_seconds += 30.0
	player.set_physics_process(false)
	player.velocity = Vector3.ZERO
	var origin := player.global_position
	var flow := Vector3(11.0, 0.0, 9.0)
	var along := flow.normalized()
	var across := Vector3(-along.z, 0.0, along.x)
	for offset in [Vector3.ZERO, across * 13.0 - along * 4.0, -across * 12.0 + along * 6.0]:
		field.cast_shadow(int(offset.length() * 10.0) + 7, origin + offset, flow, 6.2)
	field.apply_shadows_to(field.ocean_material, field.simulation_time_seconds)
	var camera_rig := player.find_child("SpringFollowCamera", true, false) as Node3D
	var camera := camera_rig.get_node_or_null("ChaseCamera") as Camera3D if camera_rig != null else null
	if camera == null:
		return
	camera_rig.set_process(false)
	camera_rig.set_physics_process(false)
	camera_rig.global_position = origin - along * 14.0 + Vector3.UP * 16.0
	camera_rig.look_at(origin + along * 20.0, Vector3.UP)
	camera.position = Vector3.ZERO
	camera.rotation = Vector3.ZERO
	camera.fov = 62.0


func _apply_capture_condition(game: Node, condition_mode: String) -> void:
	var style_director := game.get_node_or_null("StyleDirector")
	if style_director == null or condition_mode == "clean":
		return
	var weather := {
		"source": "capture",
		"condition_name": "clear",
		"precipitation": 0.0,
		"humidity": 0.62,
		"sunlight": 0.84,
		"uv_index": 5.0,
		"salt_air": 0.52,
		"temperature_c": 21.0,
		"wind_mps": 9.0,
	}
	var condition := {
		"wetness": 0.0,
		"salt": 0.0,
		"sun_fade": 0.0,
		"abrasion": 0.0,
	}
	if condition_mode == "wet":
		weather.merge({
			"condition_name": "squall",
			"precipitation": 0.88,
			"humidity": 0.96,
			"sunlight": 0.16,
		}, true)
		condition.merge({"wetness": 0.94, "salt": 0.18, "abrasion": 0.10}, true)
	elif condition_mode == "weathered":
		condition.merge({"wetness": 0.06, "salt": 0.72, "sun_fade": 0.58, "abrasion": 0.66}, true)
	style_director.call("apply_weather", weather, condition)

func _prepare_recovery_capture(player: WindSurfer, capture_mode: String) -> void:
	# Advance the real deterministic recovery controller instead of setting a
	# presentation-only pose, so these frames also exercise phase integration.
	player.set_physics_process(false)
	player.sim.begin_wipeout(Vector3(12.0, 0.0, 2.0), 750.0)
	var target_seconds := 0.58
	if capture_mode == "treading":
		target_seconds = WindSurfer.CATAPULT_DURATION_SECONDS + 0.72
	elif capture_mode == "climbing":
		target_seconds = (
			WindSurfer.CATAPULT_DURATION_SECONDS
			+ WindSurfer.TREADING_DURATION_SECONDS
			+ 0.64
		)
	var fixed_delta := 1.0 / GameConfig.PHYSICS_HZ
	for _frame in ceili(target_seconds / fixed_delta):
		var sample := player.wind_field.sample_at(player.global_position, player.simulation_time)
		var apparent := sample.velocity - player.velocity
		player.simulation_time += fixed_delta
		player.sim._update_wipeout(fixed_delta, sample, apparent)
	# The selector pauses normal processing; place contact effects at the final
	# deterministic recovery pose before the renderer takes its snapshot.
	var feedback := player.get_node_or_null("RecoveryFeedback")
	if feedback != null:
		feedback.call("_process", 0.0)
	var camera := player.find_child("SpringFollowCamera", true, false)
	if camera != null:
		camera.call("_snap_to_target")

func _prepare_course_capture(game: Node, player: WindSurfer) -> void:
	var beacon := game.find_child("ActiveGateBeacon", true, false) as Node3D
	if beacon == null:
		return
	player.global_transform = Transform3D(
		beacon.global_transform.basis,
		beacon.global_position + beacon.global_transform.basis.z * 28.0
	)
	player.velocity = -player.global_transform.basis.z * 7.0
	var camera_rig := player.find_child("SpringFollowCamera", true, false)
	if camera_rig != null and camera_rig.has_method("_snap_to_target"):
		camera_rig.call("_snap_to_target")

## Replays a ghost lap made from the rider's own settled pose, placed ahead
## and to windward so the translucent ghost and the live rider share a frame.
func _prepare_ghost_capture(game: Node, player: WindSurfer) -> void:
	player.velocity = -player.global_transform.basis.z * 7.0
	for _frame in 30:
		await physics_frame
	var presentation := player.presentation
	var rig := presentation.global_transform
	rig.origin += player.global_transform.basis * Vector3(-4.5, 0.0, -9.0)
	var lap := preload("res://gameplay/ghost_lap.gd").new()
	lap.course_id = "windward-circuit"
	lap.lap_seconds = 60.0
	for time in [0.0, 60.0]:
		lap.record(time, rig, presentation.sail_rig_transform(), presentation.rider_rig_transform(), true)
	var course := game.get_node("CourseDirector")
	course.set_physics_process(false)
	course.best_seconds = 60.0
	course.lap_active = true
	course.elapsed_seconds = 30.0
	var ghosts := game.get_node("GhostDirector")
	ghosts.best_lap = lap
	# The startup selector pauses the tree, so tick the director once here.
	ghosts._physics_process(0.0)

## Holds a physical rider lean through the real stance and presentation, seen
## from astern so the roll about the feet is visible.
func _prepare_lean_capture(player: WindSurfer, degrees: float) -> void:
	player.set_physics_process(false)
	player.velocity = Vector3.ZERO
	player.sim.sail_rotation_angle = 0.5
	player.sim.rider_side = -1.0
	player.sim.rider_lean_rad = deg_to_rad(degrees)
	var fixed_delta := 1.0 / GameConfig.PHYSICS_HZ
	for _frame in 90:
		var sample := player.wind_field.sample_at(player.global_position, player.simulation_time)
		player.sim._advance_stance(fixed_delta, sample.velocity, sample.velocity, 0.0)
	var camera_rig := player.find_child("SpringFollowCamera", true, false) as Node3D
	if camera_rig == null:
		return
	var camera := camera_rig.get_node_or_null("ChaseCamera") as Camera3D
	if camera == null:
		return
	var forward := -player.global_transform.basis.z.normalized()
	camera_rig.set_process(false)
	camera_rig.global_position = player.global_position - forward * 5.2 + Vector3.UP * 1.7
	camera_rig.look_at(player.global_position + Vector3.UP * 1.1, Vector3.UP)
	camera.fov = 50.0
	camera.current = true

func _prepare_board_capture(player: WindSurfer) -> void:
	# This remains the real main-scene player and authored GLB. Freeze only the
	# manual capture pose so the close-up cannot drift between runs.
	var hud := player.get_parent().get_node_or_null("GameHUD") as CanvasLayer
	if hud != null:
		hud.visible = false
	player.set_physics_process(false)
	player.velocity = Vector3.ZERO
	player.global_position += Vector3.UP * 0.82
	player.rotation.y = deg_to_rad(-28.0)
	var camera_rig := player.find_child("SpringFollowCamera", true, false) as Node3D
	if camera_rig == null:
		return
	var camera := camera_rig.get_node_or_null("ChaseCamera") as Camera3D
	if camera == null:
		return
	var forward := -player.global_transform.basis.z.normalized()
	var right := player.global_transform.basis.x.normalized()
	camera_rig.set_process(false)
	camera_rig.global_position = player.global_position + right * 3.05 + forward * 3.25 + Vector3.UP * 2.35
	camera_rig.look_at(player.global_position + forward * 0.12 - Vector3.UP * 0.12, Vector3.UP)
	camera.fov = 46.0
	camera.current = true

func _prepare_sail_shadow_capture(game: Node, player: WindSurfer) -> void:
	# Keep the authored sail, runtime shader, world light, and shadow atlas in the
	# loop while removing UI and gameplay motion from the comparison frame.
	for child in game.get_children():
		if child is CanvasLayer:
			(child as CanvasLayer).visible = false
	player.set_physics_process(false)
	player.velocity = Vector3.ZERO
	player.global_position += Vector3.UP * 0.72
	player.rotation.y = deg_to_rad(24.0)
	var camera_rig := player.find_child("SpringFollowCamera", true, false) as Node3D
	if camera_rig == null:
		return
	var camera := camera_rig.get_node_or_null("ChaseCamera") as Camera3D
	if camera == null:
		return
	var forward := -player.global_transform.basis.z.normalized()
	var right := player.global_transform.basis.x.normalized()
	camera_rig.set_process(false)
	camera_rig.global_position = player.global_position + right * 4.9 + forward * 4.4 + Vector3.UP * 3.25
	camera_rig.look_at(player.global_position + Vector3.UP * 1.58, Vector3.UP)
	camera.fov = 36.0
	camera.current = true


## Looks downwind from chase height with strong, steady gusts so the darker
## gust bands on the water can be compared before and after shader changes.
func _prepare_gust_capture(game: Node, player: WindSurfer) -> void:
	var field := game.get_node("WindField") as WindField
	game.get_node("WeatherDirector").set_physics_process(false)
	field.set_weather({"wind_mps": 9.0, "wind_from_degrees": 250.0, "gust_delta_mps": 8.0, "gust_period_seconds": 9.0})
	field.simulation_time_seconds += 30.0
	field.apply_gusts_to(field.ocean_material, field.simulation_time_seconds)
	var camera_rig := player.find_child("SpringFollowCamera", true, false) as Node3D
	var camera := camera_rig.get_node_or_null("ChaseCamera") as Camera3D if camera_rig != null else null
	if camera == null:
		return
	camera_rig.set_process(false)
	camera_rig.set_physics_process(false)
	var downwind := Vector3(field.sample_at(player.global_position, field.simulation_time_seconds).base_velocity.normalized())
	camera_rig.global_position = player.global_position - downwind * 10.0 + Vector3.UP * 5.0
	camera_rig.look_at(player.global_position + downwind * 70.0, Vector3.UP)
	camera.position = Vector3.ZERO
	camera.rotation = Vector3.ZERO
	camera.fov = 60.0


func _prepare_windsock_capture(game: Node, player: WindSurfer) -> void:
	for child in game.get_children():
		if child is CanvasLayer:
			(child as CanvasLayer).visible = false
	player.set_physics_process(false)
	player.velocity = Vector3.ZERO
	player.global_position += Vector3.UP * 0.72
	player.rotation.y = deg_to_rad(18.0)
	var windsock: Variant = player.find_child("MastWindsock", true, false)
	var camera_rig := player.find_child("SpringFollowCamera", true, false) as Node3D
	if windsock == null or camera_rig == null:
		return
	windsock.update_from_wind(Vector3(12.5, 0.0, -4.5), 0.82, 2.0)
	var camera := camera_rig.get_node_or_null("ChaseCamera") as Camera3D
	if camera == null:
		return
	camera_rig.set_process(false)
	var anchor := Vector3(windsock.global_position)
	camera_rig.global_position = anchor + Vector3(1.4, 1.15, 3.8)
	camera_rig.look_at(anchor + Vector3(windsock.display_direction) * 0.48 - Vector3.UP * 0.08, Vector3.UP)
	camera.fov = 32.0
	camera.current = true

func _prepare_rail_capture(game: Node, player: WindSurfer) -> void:
	var rails := game.get_tree().get_nodes_in_group("grind_rail")
	var rail: Node3D
	for candidate in rails:
		if candidate is Node3D and String(candidate.get_meta("rail_label", "")) == "Crosswind Kink Entry":
			rail = candidate as Node3D
			break
	if rail == null:
		return
	var start := rail.to_global(rail.get_meta("rail_start", Vector3.ZERO) as Vector3)
	var finish := rail.to_global(rail.get_meta("rail_end", Vector3.ZERO) as Vector3)
	var direction := (finish - start).normalized()
	var side := direction.cross(Vector3.UP).normalized()
	var midpoint := start.lerp(finish, 0.5)
	var hud := game.get_node_or_null("GameHUD") as CanvasLayer
	if hud != null:
		hud.visible = false
	player.set_physics_process(false)
	player.global_position = start - direction * 2.6 + Vector3.UP * 0.48
	player.velocity = direction * 9.0
	player.look_at(player.global_position + direction, Vector3.UP)
	var camera_rig := player.find_child("SpringFollowCamera", true, false) as Node3D
	if camera_rig == null:
		return
	var camera := camera_rig.get_node_or_null("ChaseCamera") as Camera3D
	if camera == null:
		return
	camera_rig.set_process(false)
	camera_rig.global_position = midpoint - direction * 10.0 + side * 8.0 + Vector3.UP * 6.2
	camera_rig.look_at(midpoint + direction * 1.5 + Vector3.UP * 0.35, Vector3.UP)
	camera.fov = 52.0
	camera.current = true

func _prepare_ramp_capture(game: Node, player: WindSurfer) -> void:
	var ramp := game.find_child("WestLaunchRamp", true, false) as Node3D
	if ramp == null:
		return
	var uphill := ramp.global_transform.basis.z
	uphill = Vector3(uphill.x, 0.0, uphill.z).normalized()
	var side := uphill.cross(Vector3.UP).normalized()
	player.set_physics_process(false)
	player.global_position = ramp.global_position - uphill * 14.0 + Vector3.UP * 0.48
	player.look_at(player.global_position + uphill, Vector3.UP)
	var camera_rig := player.find_child("SpringFollowCamera", true, false) as Node3D
	if camera_rig == null:
		return
	var camera := camera_rig.get_node_or_null("ChaseCamera") as Camera3D
	if camera == null:
		return
	camera_rig.set_process(false)
	camera_rig.global_position = ramp.global_position - uphill * 13.0 - side * 9.0 + Vector3.UP * 5.5
	camera_rig.look_at(ramp.global_position + uphill * 6.0 + Vector3.UP * 0.5, Vector3.UP)
	camera.fov = 55.0
	camera.current = true

func _prepare_trick_capture(player: WindSurfer) -> void:
	var game := player.get_parent()
	var hud := game.get_node_or_null("GameHUD") as CanvasLayer
	if hud != null:
		hud.visible = false
	player.set_physics_process(false)
	player.global_position += Vector3.UP * 2.8
	player.velocity = -player.global_transform.basis.z * 8.0 + Vector3.UP * 1.6
	player.is_airborne = true
	player.trick_controller.begin_airborne()
	player.trick_controller.update_airborne(0.50, 1.0, 0.0, true, true, false)
	var wind := player.wind_field.sample_at(player.global_position, player.simulation_time)
	player.sim._advance_stance(1.0, wind.velocity - player.velocity, wind.velocity, wind.gust_factor)
	var camera_rig := player.find_child("SpringFollowCamera", true, false) as Node3D
	if camera_rig == null:
		return
	var camera := camera_rig.get_node_or_null("ChaseCamera") as Camera3D
	if camera == null:
		return
	var forward := -player.global_transform.basis.z.normalized()
	var right := player.global_transform.basis.x.normalized()
	camera_rig.set_process(false)
	camera_rig.global_position = player.global_position + right * 4.5 + forward * 4.8 + Vector3.UP * 1.8
	camera_rig.look_at(player.global_position + Vector3.UP * 0.5, Vector3.UP)
	camera.fov = 48.0
	camera.current = true

## Planes a 6.2 m² sail in a steady 12 m/s for 12 s, hooked into the harness
## (or with the harness disabled), then frames the rider from windward: the
## lines, the bent arms and where the palms meet the boom.
func _prepare_harness_capture(game: Node, player: WindSurfer, hooked: bool) -> void:
	var field := game.get_node("WindField") as WindField
	game.get_node("WeatherDirector").set_physics_process(false)
	field.set_weather({"wind_mps": 12.0, "wind_from_degrees": 270.0, "gust_delta_mps": 0.0, "gust_period_seconds": 9.0, "turbulence_mps": 0.0})
	field.simulation_time_seconds += 30.0
	player.set_physics_process(false)
	player.sim.harness_enabled = hooked
	# Wind from the west blows east (+X); heading north (-Z) is a beam reach.
	player.sim.spawn_transform = Transform3D(Basis.IDENTITY, player.global_position)
	player.sim.reset_to_spawn()
	var intent := RiderIntent.new()
	for tick in 720:
		var yaw: float = player.global_transform.basis.get_euler().y
		intent.clear()
		intent.steer = clampf(wrapf(yaw, -PI, PI) * 1.5, -1.0, 1.0)
		field.simulation_time_seconds += 1.0 / 60.0
		player.sim.step(1.0 / 60.0, intent)
	var camera_rig := player.find_child("SpringFollowCamera", true, false) as Node3D
	var camera := camera_rig.get_node_or_null("ChaseCamera") as Camera3D if camera_rig != null else null
	if camera == null:
		return
	camera_rig.set_process(false)
	camera_rig.set_physics_process(false)
	var forward := -player.global_transform.basis.z.normalized()
	var right := player.global_transform.basis.x.normalized()
	print("harness capture: hooked %s, load %.2f, planing %.2f, spill %.2f" % [player.sim.hooked_in, player.sim.harness_load, player.sim.sailing_output.planing_factor, player.sim.sail_spill])
	# Ahead of the mast on the windward (west, -X) side, looking back at the
	# rider's front, where the lines meet the harness hook.
	camera_rig.global_position = player.global_position - forward * 3.4 + right * 0.6 + Vector3.UP * 1.9
	camera_rig.look_at(player.global_position + Vector3.UP * 1.0 + forward * 0.3, Vector3.UP)
	camera.position = Vector3.ZERO
	camera.rotation = Vector3.ZERO
	camera.fov = 42.0
	camera.current = true


## Flies the hydrofoil in 8 m/s for 15 s, then frames it from low on the
## leeward side: the hull clear of the water and the wing below the surface.
func _prepare_foil_capture(game: Node, player: WindSurfer) -> void:
	var field := game.get_node("WindField") as WindField
	game.get_node("WeatherDirector").set_physics_process(false)
	field.set_weather({"wind_mps": 8.0, "wind_from_degrees": 270.0, "gust_delta_mps": 0.0, "gust_period_seconds": 9.0, "turbulence_mps": 0.0})
	field.simulation_time_seconds += 30.0
	player.set_physics_process(false)
	player.lend_board(BoardTypes.FOIL)
	player.sim.spawn_transform = Transform3D(Basis.IDENTITY, player.global_position)
	player.sim.reset_to_spawn()
	var intent := RiderIntent.new()
	for tick in 900:
		var yaw: float = player.global_transform.basis.get_euler().y
		intent.clear()
		intent.steer = clampf(wrapf(yaw, -PI, PI) * 1.5, -1.0, 1.0)
		field.simulation_time_seconds += 1.0 / 60.0
		player.sim.step(1.0 / 60.0, intent)
	print("foil capture: flying %s at %.2f m, %.1f m/s" % [player.sim.foil.is_flying(), player.sim.foil.height, Vector2(player.velocity.x, player.velocity.z).length()])
	var camera_rig := player.find_child("SpringFollowCamera", true, false) as Node3D
	var camera := camera_rig.get_node_or_null("ChaseCamera") as Camera3D if camera_rig != null else null
	if camera == null:
		return
	camera_rig.set_process(false)
	camera_rig.set_physics_process(false)
	var forward := -player.global_transform.basis.z.normalized()
	var right := player.global_transform.basis.x.normalized()
	# Leeward (east, +X) and a little ahead, just above the water.
	camera_rig.global_position = player.global_position + right * 5.5 + forward * 1.5 + Vector3.UP * 0.35
	camera_rig.look_at(player.global_position + Vector3.UP * 0.4, Vector3.UP)
	camera.position = Vector3.ZERO
	camera.rotation = Vector3.ZERO
	camera.fov = 50.0
	camera.current = true


func _prepare_custom_capture(player: WindSurfer) -> void:
	var game := player.get_parent()
	var hud := game.get_node_or_null("GameHUD") as CanvasLayer
	if hud != null:
		hud.visible = false
	player.set_physics_process(false)
	player.velocity = Vector3.ZERO
	player.global_position += Vector3.UP * 0.66
	player.rotation.y = deg_to_rad(24.0)
	var camera_rig := player.find_child("SpringFollowCamera", true, false) as Node3D
	if camera_rig == null:
		return
	var camera := camera_rig.get_node_or_null("ChaseCamera") as Camera3D
	if camera == null:
		return
	var forward := -player.global_transform.basis.z.normalized()
	var right := player.global_transform.basis.x.normalized()
	camera_rig.set_process(false)
	camera_rig.global_position = player.global_position + right * 3.6 + forward * 3.4 + Vector3.UP * 2.85
	camera_rig.look_at(player.global_position + Vector3.UP * 1.28, Vector3.UP)
	camera.fov = 42.0
	camera.current = true
