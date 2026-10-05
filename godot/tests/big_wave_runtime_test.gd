extends "res://tests/test_case.gd"

## Main-scene physics/input replay. Add -- --capture for native screenshots or
## -- --realtime for a watchable replay. All trial output stays in TMPDIR.
const DT := 1.0 / 60.0
const TestTemp := preload("res://tests/test_temp.gd")
var failures: Array[String] = []
var results: Array[Dictionary] = []
var player: WindSurfer
var field: WindField
var camera: SpringFollowCamera
var game: Node3D
var settings: Node
var capture := false
var output_dir := TestTemp.path("windfall-big-waves")

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
		push_error(label)

func run() -> void:
	var started := Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	capture = "--capture" in args and DisplayServer.get_name() != "headless"
	if "--realtime" not in args:
		Engine.physics_ticks_per_second = 600
		Engine.time_scale = 10.0
	DirAccess.make_dir_recursive_absolute(output_dir)
	game = preload("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.profile_director._persistence_enabled = false
	game.profile_director.profile._autosave = false
	game.input_director._persistence_enabled = false
	for child in game.get_children():
		freeze(child)
		if child is CanvasLayer:
			child.visible = false
	settings = root.get_node("GameSettings")
	settings.set_sea_condition(3)
	settings.set_sailing_realism(1)
	settings.set_art_style(1)
	settings.set_graphics_quality(1)
	settings.set_camera_view(0)
	player = game.player
	field = game.wind_field
	camera = player.get_node("SpringFollowCamera")
	player.set_freestyle_enabled(true)
	if capture:
		await capture_comparisons()
		if "--comparison-only" in args:
			quit()
			return
	# The same sailing input policy takes all three lines across a moving set.
	for trial in [["climb", PI / 2.0, 5.0], ["descend", -PI / 2.0, 11.0], ["across", 0.0, 11.0], ["crest-launch", PI / 2.0, 11.0]]:
		await sailing_trial(trial[0], trial[1], trial[2])
	# A29: the original reef-pinning start, and a line straight at Home Island.
	# Obstacle contact is allowed; being held under the water is not.
	await sailing_trial("reef-shelf", PI / 2.0, 11.0, Vector3(0, 0, -55))
	await sailing_trial("home-island", PI / 2.0, 11.0, Vector3(0, 0, -20))
	# Calm-wind recovery isolates the wave from sail overload. V selects rider-eye
	# view; during recovery the existing chase fallback must clear the water too.
	settings.set_camera_view(1)
	settings.set_reduced_motion(true)
	setup(0.0, 0.0)
	player.sim.begin_wipeout(Vector3.RIGHT * 10.0, 400.0)
	var recovery_min_clearance := INF
	var recovered := false
	for tick in 600:
		await step()
		recovered = recovered or not player.is_wiped_out
		recovery_min_clearance = minf(recovery_min_clearance, player.position.y - field.waves.sample_at(player.position, field.simulation_time_seconds).height)
		check_camera()
		if tick in [30, 150, 330, 599]:
			await screenshot("recovery-%03d" % tick)
	check(recovered and not player.is_wiped_out and not player.is_airborne, "recovery completes and stays usable in a large set")
	check(camera.first_person_active and camera.current_impulse_magnitude == 0.0, "recovery returns to a stable reduced-motion first-person view")
	check(recovery_min_clearance > -0.65, "recovery board follows moving water")
	results.append({"case": "recovery", "completed": recovered, "min_clearance": recovery_min_clearance})

	# Change presets while actually floating: entering and leaving cannot teleport
	# the board, strand it above flat water, or leave wave motion after settling.
	settings.set_camera_view(0)
	var transition_error := 0.0
	for condition in [0, 3, 2]:
		settings.set_sea_condition(condition)
		for tick in 900:
			await step()
			var clearance: float = player.position.y - field.waves.sample_at(player.position, field.simulation_time_seconds).height
			transition_error = maxf(transition_error, absf(clearance))
	check(transition_error < 0.65, "preset transitions stay rideable through the full 12-second swell fade")
	check(field.waves.big_gain_at(field.simulation_time_seconds) == Vector2.ZERO, "return to Rolling Swell removes long swells")
	settings.set_sea_condition(3)
	field.waves.set_sea_state(3, field.simulation_time_seconds, true)
	player.reset_to_spawn()
	check(absf(player.position.y - field.waves.sample_at(player.position, field.simulation_time_seconds).height - 0.045) < 0.0001, "reset samples the current big-wave phase")
	game.network_bridge.start_solo_activity("gale-run")
	field._physics_process(DT)
	check(field.waves.big_gain_at(field.simulation_time_seconds).x == 1.0 and field.ocean_material.get_shader_parameter("big_wave_gain") == 1.0, "a bot event keeps Big Wave Sets for contact and rendered water")
	game.network_bridge.go_offline()
	field._physics_process(DT)
	check(field.ocean_material.get_shader_parameter("big_wave_gain") == 1.0, "leaving the bot event keeps Big Wave Sets")
	var report := {"trials": results, "transition_clearance": transition_error, "failures": failures, "elapsed_seconds": (Time.get_ticks_msec() - started) / 1000.0}
	var report_name := "runtime-headless.json" if DisplayServer.get_name() == "headless" else "runtime-native.json"
	FileAccess.open(output_dir.path_join(report_name), FileAccess.WRITE).store_string(JSON.stringify(report, "\t") + "\n")
	print(JSON.stringify(report))
	print("PASS big_wave_runtime_test" if failures.is_empty() else "FAIL big_wave_runtime_test")
	quit(0 if failures.is_empty() else 1)

func setup(heading: float, wind: float, start := Vector3.INF) -> void:
	field._weather_target = {}
	field._has_sample_time = false
	field.simulation_time_seconds = 0.0
	field.base_speed_mps = wind
	field.gust_delta_mps = 0.0
	field.turbulence_limit_mps = 0.0
	field.prevailing_direction = Vector3.RIGHT.rotated(Vector3.UP, heading)
	field.waves.set_sea_state(3, 0.0, true)
	field.waves.set_wind_direction(Vector3.RIGHT, 0.0, true)
	# Start the head/following lines on opposite sides of the clear central lane
	# so a 20-second replay measures water contact before reaching the reef.
	if not start.is_finite():
		start = Vector3(100.0 * signf(heading), 0, -55)
	player.set_spawn_transform(Transform3D(Basis(Vector3.UP, heading), start))
	player.reset_to_spawn()
	player.velocity = -player.basis.z * (6.0 if wind > 0 else 0.0)
	camera._snap_to_target()

func sailing_trial(label: String, heading: float, wind: float, start := Vector3.INF) -> void:
	setup(heading, wind, start)
	var minimum := INF
	var maximum := -INF
	var pitch := 0.0
	var heel := 0.0
	var air_ticks := 0
	var recovery_ticks := 0
	var uphill_ticks := 0
	var downhill_ticks := 0
	var landings := 0
	var was_airborne := false
	var worst_contact := {}
	var deep_ticks := 0
	var longest_deep := 0
	var colliders := {}
	var start_position := player.position
	for tick in 1200:
		Input.action_release("steer_left")
		Input.action_release("steer_right")
		var correction := clampf(wrapf(player.rotation.y - heading, -PI, PI) * 3.0 + player.sim.yaw_rate_rps * 0.45, -1.0, 1.0)
		Input.action_press("steer_right" if correction > 0.0 else "steer_left", absf(correction))
		await step()
		var sea := field.waves.sample_at(player.position, field.simulation_time_seconds)
		var clearance: float = player.position.y - sea.height
		if clearance < minimum:
			worst_contact = {"tick": tick, "position": str(player.position), "velocity": str(player.velocity), "water_height": sea.height, "touching": player.contact.touching, "closing_speed": player.contact.closing_speed, "support_acceleration": player.contact.acceleration, "airborne": player.is_airborne, "recovering": player.is_wiped_out}
		for i in player.get_slide_collision_count():
			var name := str(player.get_slide_collision(i).get_collider().name)
			colliders[name] = int(colliders.get(name, 0)) + 1
		minimum = minf(minimum, clearance)
		deep_ticks = deep_ticks + 1 if clearance < -0.65 else 0
		longest_deep = maxi(longest_deep, deep_ticks)
		maximum = maxf(maximum, clearance)
		pitch = maxf(pitch, absf(player.contact.pitch))
		heel = maxf(heel, absf(player.heel_angle))
		air_ticks += int(player.is_airborne)
		landings += int(was_airborne and not player.is_airborne)
		was_airborne = player.is_airborne
		recovery_ticks += int(player.is_wiped_out)
		var face_rate := Vector2(player.velocity.x, player.velocity.z).dot(sea.gradient)
		uphill_ticks += int(face_rate > 0.4 and player.contact.touching)
		downhill_ticks += int(face_rate < -0.4 and player.contact.touching)
		check_camera()
		if tick in [179, 419, 779, 1199]:
			await screenshot("%s-%04d" % [label, tick])
	Input.action_release("steer_left")
	Input.action_release("steer_right")
	check(player.position.is_finite() and player.velocity.is_finite(), "%s stays finite" % label)
	if start.is_finite():
		check(not colliders.is_empty(), "%s replay reaches its obstacle" % label)
	else:
		check(colliders.is_empty(), "%s water-contact replay stays clear of authored obstacles" % label)
	# Hard landings may briefly plunge deeper; pinning (A29) holds a board under.
	check(minimum > (-2.0 if air_ticks > 0 else -0.65) and longest_deep < 20 and maximum < (8.0 if air_ticks > 0 else 1.5), "%s has bounded water contact and crest separation" % label)
	if label == "crest-launch":
		check(air_ticks > 0 and landings > 0, "a fast head-on crest launch returns to water contact")
	if label == "climb":
		check(uphill_ticks > 120, "a slower head-on approach climbs the face under sail")
	check(recovery_ticks < 360 and player.position.distance_to(start_position) > 30.0, "%s line remains sailable" % label)
	results.append({"case": label, "wind_mps": wind, "min_clearance": minimum, "longest_deep_ticks": longest_deep, "max_clearance": maximum, "pitch_deg": rad_to_deg(pitch), "heel_deg": rad_to_deg(heel), "air_ticks": air_ticks, "landings": landings, "recovery_ticks": recovery_ticks, "uphill_ticks": uphill_ticks, "downhill_ticks": downhill_ticks, "distance": player.position.distance_to(start_position), "worst_contact": worst_contact, "colliders": colliders})
	print(JSON.stringify(results.back()))

func step() -> void:
	await physics_frame
	field._physics_process(DT)
	player._physics_process(DT)
	camera._process(DT)
	game.recovery_feedback._process(DT)

func check_camera() -> void:
	var sea := field.waves.sample_at(camera.global_position, player.simulation_time)
	# Aggregate failure once so a bad view does not flood the log each tick.
	if camera.global_position.y < sea.height + 0.35 and "camera clears large faces" not in failures:
		check(false, "camera clears large faces")

func screenshot(label: String) -> void:
	if capture:
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png(output_dir.path_join(label + ".png"))

func capture_comparisons() -> void:
	# Same location, phase and chase framing; only the preset/style changes.
	for choice in [[2, 1], [3, 1], [3, 0], [3, 2]]:
		settings.set_art_style(choice[1])
		setup(0.0, 0.0)
		field.simulation_time_seconds = 7.0
		field.waves.set_sea_state(choice[0], 7.0, true)
		field.waves.apply_to(field.ocean_material, 7.0)
		player.reset_to_spawn()
		camera._snap_to_target()
		await process_frame
		await screenshot("compare-sea%d-style%d" % [choice[0], choice[1]])
	settings.set_art_style(1)

func freeze(node: Node) -> void:
	node.set_process(false)
	node.set_physics_process(false)
	for child in node.get_children():
		freeze(child)
