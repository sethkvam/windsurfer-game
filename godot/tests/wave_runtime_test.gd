extends "res://tests/test_case.gd"
const DT := 1.0 / 60.0
var failures := 0
var impacts: Array[float] = []
var scores := 0
func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	var start := Time.get_ticks_msec()
	Engine.physics_ticks_per_second = 600
	Engine.time_scale = 10
	var settings := root.get_node("GameSettings")
	settings.sea_condition = 2
	var game := preload("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	settings.sea_condition = 2
	var field: WindField = game.wind_field
	var player: WindSurfer = game.player
	for node in game.get_children():
		freeze(node)
	player.set_physics_process(false)
	player.set_freestyle_enabled(true)
	field.waves.set_sea_state(2,0,true)
	field.waves.set_wind_direction(Vector3(0.3,0,0.1),0,true)
	field.base_speed_mps = 0
	field.gust_delta_mps = 0
	field.turbulence_limit_mps = 0
	field._weather_target = {}
	player.set_spawn_transform(Transform3D(Basis.IDENTITY, Vector3(30,0,40)))
	player.reset_to_spawn()
	root.get_node("GameEvents").water_impact.connect(func(speed: float): impacts.append(speed))
	root.get_node("GameEvents").landing_scored.connect(func(_label: String,_score: int): scores += 1)
	for tick in 1800:
		await physics_frame
		field._physics_process(DT)
		player._physics_process(DT)
	check(impacts.is_empty() and scores == 0 and player.trick_controller.total_score == 0, "ordinary rolling swell never farms score or landing feedback")
	for jump in 3:
		var count := impacts.size()
		var min_clearance := 100.0
		for tick in 300:
			await physics_frame
			if tick == 0:
				Input.action_press("jump")
			if tick == 1:
				Input.action_release("jump")
			field._physics_process(DT)
			player._physics_process(DT)
			min_clearance = minf(min_clearance, player.position.y - field.waves.sample_at(player.position,field.simulation_time_seconds).height)
		check(impacts.size() == count + 1, "exactly one impact per jump")
		check(not player.is_airborne and not player.is_wiped_out, "clean jump returns to sailing")
		print("jump=",jump," min_clearance=",min_clearance," impacts=",impacts)
	player.sim.begin_wipeout(Vector3.RIGHT*10,400)
	for tick in 360:
		await physics_frame
		field._physics_process(DT)
		player._physics_process(DT)
	check(not player.is_wiped_out and not player.is_airborne, "recovery finishes on shared sea")
	# Enter an authored rail and pop through the normal physics-tick adapter.
	player.reset_to_spawn()
	var rail: Node3D = get_nodes_in_group("grind_rail")[0]
	var start_point := rail.to_global(rail.get_meta("rail_start"))
	var direction := (rail.to_global(rail.get_meta("rail_end")) - start_point).normalized()
	player.position = start_point + Vector3.UP * (float(rail.get_meta("ride_height")) + 0.1)
	player.velocity = direction * 8.0 + Vector3.DOWN
	player.is_airborne = true
	player.sim.intentional_air = true
	player.trick_controller.begin_airborne()
	var rail_ticks := 0
	for tick in 240:
		await physics_frame
		if tick == 30:
			Input.action_press("jump")
		if tick == 31:
			Input.action_release("jump")
		field._physics_process(DT)
		player._physics_process(DT)
		rail_ticks += int(player.trick_controller.grinding)
	check(rail_ticks > 0 and not player.trick_controller.grinding, "authored rail acquisition and pop survive shared water")
	# Approach the low end of the authored ramp using the CharacterBody collider.
	player.reset_to_spawn()
	var ramp: Node3D = get_nodes_in_group("course_ramp")[0]
	var approach := ramp.global_basis.z
	approach.y = 0.0
	approach = approach.normalized()
	player.position = ramp.position - approach * 9.0
	player.position.y = field.waves.sample_at(player.position, field.simulation_time_seconds).height + 0.045
	player.velocity = approach * 12.0
	player.rotation.y = atan2(-approach.x,-approach.z)
	var ramp_hits := 0
	for tick in 180:
		await physics_frame
		field._physics_process(DT)
		player._physics_process(DT)
		for hit in player.get_slide_collision_count():
			ramp_hits += int(player.get_slide_collision(hit).get_collider() == ramp)
	check(ramp_hits > 0 and player.position.is_finite(), "ramp collision remains active in chop")
	print("compatibility rail_ticks=",rail_ticks," ramp_hits=",ramp_hits)
	player.reset_to_spawn()
	check(absf(player.position.y-field.waves.sample_at(player.position,field.simulation_time_seconds).height-0.045)<0.00001,"reset samples current sea")
	var time := field.simulation_time_seconds
	var wave_before_weather: Dictionary = field.waves.sample_at(player.position, time)
	field.set_weather({"wind_mps": 18.0, "wind_from_degrees": 20.0})
	check(absf(field.waves.sample_at(player.position, time).height - wave_before_weather.height) < 0.000001, "weather transition preserves swell phase")
	var before: Dictionary = field.waves.sample_at(player.position,time)
	var render_gain: float = field.ocean_material.get_shader_parameter("wave_gain")
	for style in 3:
		for quality in 3:
			for reduced in [false,true]:
				settings.set_art_style(style)
				settings.set_graphics_quality(quality)
				settings.set_reduced_motion(reduced)
				check(field.waves.sample_at(player.position,time)==before,"visual settings preserve sampled sea")
				check(field.ocean_material.get_shader_parameter("wave_gain") == render_gain, "styles quality and accessibility preserve rendered sea")
	field.set_physics_process(true)
	await physics_frame
	paused = true
	time = field.simulation_time_seconds
	for frame in 3:
		await process_frame
	check(field.simulation_time_seconds==time,"pause freezes shared sea clock")
	paused = false
	await physics_frame
	await physics_frame
	check(field.simulation_time_seconds>time and field.simulation_time_seconds-time<0.1,"resume advances without time jump")
	field.set_physics_process(false)
	game.network_bridge.start_solo_activity("gale-run")
	field._physics_process(DT)
	check(field.waves.gain_at(field.simulation_time_seconds).x == 1.0 and field.ocean_material.get_shader_parameter("wave_gain") == 1.0, "a bot event keeps the chosen Rolling Swell")
	game.network_bridge.go_offline()
	check_client_follows_host(game, field, settings)
	print("Runtime waves: failures=%d duration=%.3fs scores=%d" % [failures,(Time.get_ticks_msec()-start)/1000.0,scores])
	if failures == 0:
		print("PASS wave_runtime_test")
	quit(1 if failures else 0)
## An online client sails and shows the host's sea and weather whatever it chose
## itself, and gets its own choice back offline.
func check_client_follows_host(game: Node, field: WindField, settings: Node) -> void:
	var host := WindField.new()
	host.simulation_time_seconds = 500.0
	host.waves.set_sea_state(3, 495.0)
	host.set_weather({"condition_name": "squall", "wind_mps": 19.0, "wind_from_degrees": 40.0, "precipitation": 1.0})
	settings.sea_condition = 0
	game.network_bridge._follow_host_world(host.host_state())
	field._physics_process(DT)
	var t := field.simulation_time_seconds
	var p := Vector3(40.0, 0.0, -60.0)
	check(field.follows_host and is_equal_approx(t, 500.0 + DT), "a client adopts the host's clock")
	check(field.waves.sample_at(p, t) == host.waves.sample_at(p, t) and field.sample_at(p, t).velocity == host.sample_at(p, t).velocity, "a client samples the host's wind and sea")
	check(host.waves.big_gain_at(t).x > 0.1 and field.ocean_material.get_shader_parameter("big_wave_gain") == host.waves.big_gain_at(t).x, "a client renders the host's Big Wave Sets over its own Flat Water choice")
	var director: WeatherDirector = game.weather_director
	check(director.weather_snapshot().condition_name == "squall", "a client shows the host's weather")
	game.network_bridge.go_offline()
	field._physics_process(DT)
	check(not field.follows_host and field.waves.sea_condition == 0 and director.weather_snapshot().condition_name != "squall", "offline restores the player's own sea and weather")
	settings.sea_condition = 2
	host.free()


func freeze(node: Node) -> void:
	node.set_process(false)
	node.set_physics_process(false)
	for child in node.get_children():
		freeze(child)
