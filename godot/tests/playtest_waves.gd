extends SceneTree

const TestTemp := preload("res://tests/test_temp.gd")
## Real engine ticks, optional wall-time playback; close contact and gameplay views.
const DT := 1.0/60.0
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	DirAccess.make_dir_recursive_absolute(TestTemp.path("windfall-realism"))
	var start := Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	var realtime := args.size()>0 and args[0]=="realtime"
	var record := "record" in args
	if not realtime:
		Engine.physics_ticks_per_second=600
		Engine.time_scale=10
	var game := preload("res://main.tscn").instantiate()
	root.add_child(game)
	await process_frame
	game.profile_director._persistence_enabled=false
	game.profile_director.profile._autosave=false
	var settings := root.get_node("GameSettings")
	for child in game.get_children():
		freeze(child)
		if child is CanvasLayer:
			child.visible=false
	var player: WindSurfer=game.player
	player.set_freestyle_enabled(true)
	var field: WindField=game.wind_field
	var camera_rig: SpringFollowCamera=player.get_node("SpringFollowCamera")
	var camera:Camera3D=camera_rig.get_node("ChaseCamera")
	var cases := [["head",71.565,1,false],["following",-108.435,1,false],["beam",-18.435,1,false],["jump",0,1,false],["recovery",0,1,false],["ink",0,0,true],["stormglass",0,2,true],["gameplay",0,1,false],["first-person",0,1,false],["first-person-reduced",0,1,true],["first-person-recovery",0,1,false],["flat",0,1,false]]
	var results:Array=[]
	for trial in cases:
		if args.size() > 1 and trial[0] != args[1]:
			continue
		var recording_dir := TestTemp.path("windfall-realism/record-") + String(trial[0])
		if record:
			DirAccess.make_dir_recursive_absolute(recording_dir)
		settings.set_art_style(trial[2])
		settings.set_graphics_quality(trial[2])
		settings.set_reduced_motion(trial[3])
		settings.set_camera_view(1 if String(trial[0]).begins_with("first-person") else 0)
		settings.sea_condition=0 if trial[0]=="flat" else 2
		field.waves.set_sea_state(settings.sea_condition,0,true)
		field.waves.set_wind_direction(Vector3(0.3, 0, 0.1),0,true)
		field.simulation_time_seconds=0
		field._weather_target={}
		field.base_speed_mps=11
		field.gust_delta_mps=0
		field.turbulence_limit_mps=0
		field.prevailing_direction=Vector3.RIGHT
		player.set_spawn_transform(Transform3D(Basis.from_euler(Vector3(0,deg_to_rad(trial[1]),0)),Vector3(30,0,35)))
		player.reset_to_spawn()
		player.velocity=-player.basis.z*6
		var max_pitch:=0.0
		for tick in 360:
			await physics_frame
			assert(Engine.is_in_physics_frame())
			Input.action_release("steer_left")
			Input.action_release("steer_right")
			var error:=clampf(wrapf(player.rotation.y-deg_to_rad(trial[1]),-PI,PI)*3+player.sim.yaw_rate_rps*0.45,-1,1)
			Input.action_press("steer_right" if error>0 else "steer_left",absf(error))
			if trial[0]=="jump" and tick==90:
				Input.action_press("jump")
			if tick==91:
				Input.action_release("jump")
			if trial[0] in ["recovery", "first-person-recovery"] and tick==90:
				player.sim.begin_wipeout(Vector3.RIGHT*10,400)
			field._physics_process(DT)
			player._physics_process(DT)
			max_pitch=maxf(max_pitch,absf(rad_to_deg(player.contact.pitch)))
			if trial[0]=="gameplay" or String(trial[0]).begins_with("first-person"):
				camera_rig._process(DT)
			else:
				camera_rig.global_position=player.global_position+player.basis.x*6+Vector3.UP*1.2+player.basis.z*2
				camera_rig.look_at(player.global_position+Vector3.UP*0.65)
				camera.fov=48
			game.recovery_feedback._process(DT)
			if DisplayServer.get_name()!="headless" and tick in [89,119,179,299,359]:
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png(TestTemp.path("windfall-realism/waves-%s-%d.png") %[trial[0],tick])
			if record and DisplayServer.get_name() != "headless" and tick % 2 == 0:
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png(recording_dir + "/%04d.png" % (tick / 2))
		results.append({"case":trial[0],"max_pitch_deg":max_pitch,"position":str(player.position),"airborne":player.is_airborne,"wiped_out":player.is_wiped_out})
	for action in ["steer_left","steer_right","jump"]:
		Input.action_release(action)
	print(JSON.stringify(results))
	print("Wave visual replay seconds: ",(Time.get_ticks_msec()-start)/1000.0)
	var file:=FileAccess.open(TestTemp.path("windfall-realism/waves-visual%s.json") % ("-" + args[1] if args.size() > 1 else ""),FileAccess.WRITE)
	file.store_string(JSON.stringify(results,"\t"))
	quit()
func freeze(node:Node)->void:
	node.set_process(false)
	node.set_physics_process(false)
	for child in node.get_children():
		freeze(child)
