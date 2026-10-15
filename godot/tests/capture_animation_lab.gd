extends SceneTree

## Optional native render sweep. No game profile writes or input simulation.
## ./go.sh --script res://tests/capture_animation_lab.gd -- /tmp/animation-lab
const TestTemp := preload("res://tests/test_temp.gd")
const LabScene := preload("res://tools/animation_lab/animation_lab.tscn")

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var started := Time.get_ticks_msec()
	var args := OS.get_cmdline_user_args()
	var output := args[0] if not args.is_empty() else TestTemp.path("windfall-animation-lab")
	DirAccess.make_dir_recursive_absolute(output)
	var lab := LabScene.instantiate()
	root.add_child(lab)
	lab.playing = false
	lab.set_process(false)
	await process_frame
	for index in lab.catalog.size():
		lab._select_clip(index)
		var clip: Dictionary = lab.catalog[index]
		var tick := 125 if clip.kind != "recovery" else 240
		if clip.kind == "air":
			tick = 90
			if clip.has("spin"):
				tick = roundi(39.0 + absf(clip.spin) / 12.0)
			elif clip.has("flip"):
				tick = 75
			elif clip.pose == "Storm Orbit":
				tick = 79
		lab.seek_tick(tick)
		await process_frame
		var error: Error = await lab.capture_frame(output.path_join(lab.catalog[index].id + ".png"))
		if error != OK:
			push_error("Capture failed: " + error_string(error))
			quit(1)
			return
	# Deliberately exaggerated copy demonstrates isolation in a close comparison.
	lab._select_clip(14)
	lab.set_camera("Close")
	lab.edited.set_offset("Sail Grab", "left_arm", Vector3(35, 0, -20))
	lab.edited.trick_arm_scale = 1.25
	lab._rebuild_inspector()
	lab._rebuild_replays()
	lab.seek_tick(90)
	await process_frame
	await lab.capture_frame(output.path_join("edited-comparison.png"))
	lab.authored = false
	lab._rebuild_replays()
	await process_frame
	await lab.capture_frame(output.path_join("fallback-comparison.png"))
	lab.authored = true
	lab.set_camera("Orbit")
	lab._select_clip(22)
	for phase in [[75, "catapult"], [150, "treading"]]:
		lab.seek_tick(phase[0])
		await process_frame
		await lab.capture_frame(output.path_join(phase[1] + ".png"))
	print("Animation Lab rendered 23 motions + 2 edited comparisons + 2 recovery phases in %.2fs → %s" % [(Time.get_ticks_msec() - started) / 1000.0, output])
	lab.free()
	await process_frame
	quit()
