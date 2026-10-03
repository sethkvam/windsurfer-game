extends SceneTree

## Intent-driven Sail Grab through the real WindSurfer, RiderSim and scoring.
## Staged: steady 11 m/s wind, flat sea, 8 m/s start on a port reach. The
## starboard case first completes a real tack. All control (steer, sail, jump,
## grab hold/release) enters through RiderIntent; nothing is forced. Profile
## and input persistence are disabled.
##   ./go.sh --headless --script res://tests/sail_grab_trial.gd
##   ./go.sh --script res://tests/sail_grab_trial.gd -- --mode=1 --view=close --output-dir=/tmp/sail-grab
## `--profile=path.tres` swaps the stance tuning for an A/B comparison only.
const DT := 1.0 / 60.0
const PORT_HEADING := 25.0
const STARBOARD_HEADING := 155.0
# Ticks before the jump: settle on port, or tack (as rider_input_trials) and settle.
const LEAD_IN := {"port": 90, "starboard": 420}
const AFTER_JUMP := 330
const CASES := ["port", "starboard"]

var failures: Array[String] = []
var rows: Array = []
var events: Array = []
var output_dir := ""
var views: Array = []
var modes: Array = [0, 1, 2]

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var started := Time.get_ticks_msec()
	var profile_path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output-dir="):
			output_dir = arg.trim_prefix("--output-dir=")
		elif arg.begins_with("--view="):
			views = [arg.trim_prefix("--view=")]
		elif arg.begins_with("--mode="):
			modes = [arg.trim_prefix("--mode=").to_int()]
		elif arg.begins_with("--profile="):
			profile_path = arg.trim_prefix("--profile=")
	var rendered := DisplayServer.get_name() != "headless"
	if rendered and views.is_empty():
		views = ["normal", "close"]
	if not rendered:
		views = ["headless"]
		# Keep 1/60 s simulation ticks but run faster than wall time, as
		# rider_input_trials does.
		Engine.physics_ticks_per_second = 2400
		Engine.time_scale = 40.0
		Engine.max_physics_steps_per_frame = 64
	if not output_dir.is_empty():
		DirAccess.make_dir_recursive_absolute(output_dir)
	var settings := root.get_node("GameSettings")
	settings.sea_condition = 0
	var game := preload("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.profile_director._persistence_enabled = false
	game.profile_director.profile._autosave = false
	game.input_director._persistence_enabled = false
	settings.sea_condition = 0
	for child in game.get_children():
		_freeze(child)
		if child is CanvasLayer:
			child.visible = false
	var player := game.get_node("WindSurfer") as WindSurfer
	player.process_mode = Node.PROCESS_MODE_ALWAYS
	player.set_physics_process(false)
	player.reads_local_input = false
	player.freestyle_enabled = true
	if not profile_path.is_empty():
		player.sim.stance.animation_tuning = ResourceLoader.load(profile_path, "", ResourceLoader.CACHE_MODE_IGNORE)
	var tuning: RiderAnimationTuning = player.sim.stance.animation_tuning
	var game_events := root.get_node("GameEvents")
	game_events.trick_landed.connect(func(label: String, score: int, _combo: int, _total: int): events.append(["landed", label, score]))
	game_events.trick_bailed.connect(func(reason: String, _lost: int): events.append(["bailed", reason]))
	game_events.wipeout_started.connect(func(reason: String, _force: float): events.append(["wipeout", reason]))
	for view in views:
		for mode in modes:
			settings.sailing_realism = mode
			var sides := []
			for tack in CASES:
				sides.append(await _run_case(player, mode, tack, view, rendered))
			if sides[0] == sides[1]:
				failures.append("mode%d port and starboard cases took off on the same rider side" % mode)
	var report := {
		"schema": "sail-grab-trial/v1",
		"profile": {"path": tuning.resource_path if profile_path.is_empty() else profile_path, "runtime_default": profile_path.is_empty(), "pose_offsets": var_to_str(tuning.pose_offsets)},
		"staged": "steady 11 m/s wind toward +X, flat sea, 8 m/s start on a 25 degree port reach; starboard tacks to 155 degrees first; inputs via RiderIntent only",
		"rendered": rendered,
		"cases": rows,
		"failures": failures,
		"runtime_ms": Time.get_ticks_msec() - started,
	}
	if not output_dir.is_empty():
		var file := FileAccess.open(output_dir.path_join("sail-grab-trial.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify(report, "\t") + "\n")
	for failure in failures:
		push_error(failure)
	print("%s sail_grab_trial: %d cases, profile %s, in %.2fs" % ["PASS" if failures.is_empty() else "FAIL", rows.size(), report.profile.path, report.runtime_ms / 1000.0])
	game.queue_free()
	await process_frame
	quit(0 if failures.is_empty() else 1)

func _run_case(player: WindSurfer, mode: int, tack: String, view: String, rendered: bool) -> float:
	var field := player.wind_field
	field._weather_target = {}
	field._has_sample_time = false
	field.simulation_time_seconds = 1200.0
	field.waves.set_sea_state(0, 1200.0, true)
	field.waves.set_wind_direction(Vector3.RIGHT, 1200.0, true)
	field.base_speed_mps = 11.0
	field.prevailing_direction = Vector3.RIGHT
	field.gust_delta_mps = 0.0
	field.turbulence_limit_mps = 0.0
	player.reset_to_spawn()
	player.simulation_time = 1200.0
	player.rotation.y = deg_to_rad(PORT_HEADING)
	player.global_position = Vector3(45.0, WindSurfer.WATER_RIDE_HEIGHT, 30.0)
	player.global_position.y += field.waves.sample_at(player.global_position, player.simulation_time).height
	player.velocity = -player.global_basis.z * 8.0
	events.clear()
	var id := "mode%d-%s" % [mode, tack]
	var takeoff := -1
	var grab_start := -1
	var grab_end := -1
	var landing := -1
	var regrip := -1
	var pose_ticks := 0
	var was_airborne := false
	var takeoff_speed := 0.0
	var takeoff_side := 0.0
	var max_roll_moment := 0.0
	var sail_angle_sum := 0.0
	var camera := player.get_node("SpringFollowCamera") as SpringFollowCamera
	var shots := {}
	var jump_tick: int = LEAD_IN[tack]
	for tick in jump_tick + AFTER_JUMP:
		await physics_frame
		var intent := player.intent
		intent.clear()
		var heading := PORT_HEADING
		var tacking := tack == "starboard" and tick > 40 and tick < 220
		if tack == "starboard":
			heading = lerpf(PORT_HEADING, STARBOARD_HEADING, minf(tick / 200.0, 1.0))
		if tacking:
			intent.sail = 0.8
		elif not player.is_airborne:
			intent.sail = _trim(player)
		intent.steer = clampf(wrapf(player.rotation.y - deg_to_rad(heading), -PI, PI) * 3.0 + player.sim.yaw_rate_rps * 0.45, -1.0, 1.0) * (0.0 if player.is_airborne else 1.0)
		intent.jump = tick == jump_tick
		if player.is_airborne and takeoff >= 0:
			var clearance: float = player.global_position.y - WindSurfer.WATER_RIDE_HEIGHT - field.waves.sample_at(player.global_position, player.simulation_time).height
			# Grab after the pop, release on the way down before touchdown.
			intent.grab_left = tick - takeoff >= 6 and (player.velocity.y > 0.0 or clearance > 0.45)
		field._physics_process(DT)
		player._physics_process(DT)
		if player.is_airborne and not was_airborne and takeoff < 0:
			takeoff = tick
			takeoff_speed = Vector2(player.velocity.x, player.velocity.z).length()
			takeoff_side = player.sim.rider_side
		if player.trick_controller.current_grab == "Sail Grab":
			grab_start = tick if grab_start < 0 else grab_start
			grab_end = tick
		if player.sim._frame.current_grab == "Sail Grab" and player.sim.stance.limbs_rotated:
			pose_ticks += 1
		if was_airborne and not player.is_airborne and landing < 0:
			landing = tick
		if landing >= 0 and regrip < 0 and player.sim.stance.supported_feet() == 2 and player.sim.stance.hand_gripping.get("Left", false) and player.sim.stance.hand_gripping.get("Right", false):
			regrip = tick
		was_airborne = player.is_airborne
		if grab_start >= 0 and landing < 0:
			max_roll_moment = maxf(max_roll_moment, absf(player.rig_contact.roll_moment_nm))
			sail_angle_sum += player.sim.sail_rotation_angle
		if not player.global_position.is_finite() or not player.velocity.is_finite():
			failures.append("%s non-finite state at tick %d" % [id, tick])
			break
		if rendered:
			_place_camera(camera, player, view)
			var release := grab_end + 3 if grab_end >= 0 and player.trick_controller.current_grab.is_empty() else -1
			for phase in [["entry", grab_start, 4], ["hold", grab_start, 30], ["release", release, 0], ["landing", landing, 2], ["sailing", landing, 90]]:
				if phase[1] >= 0 and tick == phase[1] + phase[2] and not output_dir.is_empty():
					await RenderingServer.frame_post_draw
					var path: String = output_dir.path_join("%s-%s-%s.png" % [id, view, phase[0]])
					var image := root.get_texture().get_image()
					var error := image.save_png(path) if image != null and not image.is_empty() else ERR_CANT_CREATE
					if error != OK:
						failures.append("%s %s capture failed: %s" % [id, phase[0], error_string(error)])
					shots[phase[0]] = path.get_file()
	var landed := events.filter(func(e): return e[0] == "landed")
	var label: String = landed[0][1] if not landed.is_empty() else ""
	var row := {
		"case": id, "view": view, "takeoff_tick": takeoff, "takeoff_speed_mps": takeoff_speed, "rider_side": takeoff_side, "grab_ticks": [grab_start, grab_end], "pose_ticks": pose_ticks,
		"landing_tick": landing, "regrip_tick": regrip, "events": events.duplicate(), "trick_label": label,
		"max_roll_moment_nm": max_roll_moment, "mean_sail_angle_during_grab": sail_angle_sum / maxf(float(landing - grab_start), 1.0),
		"end_speed_mps": Vector2(player.velocity.x, player.velocity.z).length(), "screenshots": shots,
	}
	rows.append(row)
	var held := float(grab_end - grab_start + 1) * DT
	if takeoff < 0 or grab_start < 0 or held < 0.18:
		failures.append("%s did not hold a scoring Sail Grab (takeoff %d, held %.2fs)" % [id, takeoff, held])
	if grab_end >= landing - 1:
		failures.append("%s did not release before touchdown" % id)
	if pose_ticks < 10:
		failures.append("%s stance did not show the Sail Grab pose" % id)
	if not "Sail Grab" in label or events.any(func(e): return e[0] != "landed"):
		failures.append("%s expected a clean Sail Grab landing, got %s" % [id, events])
	if regrip < 0 or regrip - landing > 60:
		failures.append("%s did not return to a two-foot, two-hand sailing stance within 1s (landing %d, regrip %d)" % [id, landing, regrip])
	if player.is_wiped_out or Vector2(player.velocity.x, player.velocity.z).length() < 2.0:
		failures.append("%s is not sailing after the trick" % id)
	return takeoff_side

## A player's sheet hand: ease/pull toward attached flow on the apparent wind.
func _trim(player: WindSurfer) -> float:
	var apparent := player.wind_field.sample_at(player.global_position, player.simulation_time).velocity - player.velocity
	var forward := -player.global_basis.z
	var wind_angle := absf(forward.signed_angle_to(-Vector3(apparent.x, 0.0, apparent.z), Vector3.UP))
	var target := clampf(wind_angle - deg_to_rad(15.0), RiderSim.MIN_SHEET_RAD, RiderSim.MAX_SHEET_RAD)
	var error := target - player.sail_sheet_angle
	return clampf(error * 3.0, -1.0, 1.0) if absf(error) > deg_to_rad(3.0) else 0.0

func _place_camera(camera: SpringFollowCamera, player: WindSurfer, view: String) -> void:
	if view != "close":
		camera._process(DT)
		return
	# Look from the side the rider's body actually occupies, not through the sail.
	var side := -1.0 if player.sim.stance.rider.origin.x < 0.0 else 1.0
	camera.global_position = player.global_position + player.global_basis.x * (3.0 * side) + Vector3.UP * 2.4 + player.global_basis.z * 3.2
	camera.look_at(player.global_position + Vector3.UP * 1.4, Vector3.UP)

func _freeze(node: Node) -> void:
	node.set_process(false)
	node.set_physics_process(false)
	for child in node.get_children():
		_freeze(child)
