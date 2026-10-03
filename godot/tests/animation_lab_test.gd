extends SceneTree

const Catalog := preload("res://tools/animation_lab/catalog.gd")
const Replay := preload("res://tools/animation_lab/replay.gd")
const Tuning := preload("res://player/rider_animation_tuning.gd")
const LabScene := preload("res://tools/animation_lab/animation_lab.tscn")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var started := Time.get_ticks_msec()
	var clips := Catalog.clips()
	var baseline: Tuning = preload("res://player/rider_animation_defaults.tres").duplicate(true)
	check(baseline.is_valid(), "runtime tuning defaults are within the editor's supported ranges")
	var replay := Replay.new()
	root.add_child(replay)
	for authored in [true, false]:
		var batch_started := Time.get_ticks_msec()
		for clip in clips:
			replay.configure(clip, baseline, authored)
			# Step exactly as live playback does, then seek away and back.
			for tick in 125:
				replay.seek(tick)
			var forward := transforms(replay.visual)
			replay.seek(roundi(float(clip.duration) * Catalog.FPS))
			check(replay.frame.recovery_phase == &"riding" and not replay.frame.trick_active, clip.id + " reaches the settled state")
			replay.seek(124)
			check(transforms(replay.visual) == forward, clip.id + " rewind equals forward playback (%s)" % authored)
			replay.restart()
			replay.seek(124)
			check(transforms(replay.visual) == forward, clip.id + " direct seek equals forward playback (%s)" % authored)
			var cold := Replay.new()
			root.add_child(cold)
			cold.configure(clip, baseline, authored)
			cold.seek(124)
			check(transforms(cold.visual) == forward, clip.id + " reused rig equals a fresh instance (%s)" % authored)
			cold.free()
			for transform in forward:
				check(transform.is_finite(), clip.id + " has finite mesh transforms")
		print("Animation Lab %s: %d clips in %.2fs" % ["authored" if authored else "fallback", clips.size(), (Time.get_ticks_msec() - batch_started) / 1000.0])
	# An edit must alter the displayed limb, leave the reference unchanged, and
	# reproduce after a resource round trip (the same resource gameplay loads).
	# Edits derive from the loaded profile, so these checks stay meaningful
	# whatever the runtime defaults contain.
	var saved_offsets := baseline.pose_offsets.duplicate(true)
	var base_arm := baseline.offset_degrees("Sail Grab", "left_arm")
	var edited := baseline.duplicate(true) as Tuning
	edited.set_offset("Sail Grab", "left_arm", distinct_offset(base_arm, 25.0))
	check(baseline.pose_offsets == saved_offsets, "editing an independent profile preserves the reference")
	replay.configure(clips[14], baseline, true)
	replay.seek(90)
	var reference_meshes := transforms(replay.visual)
	replay.configure(clips[14], edited, true)
	replay.seek(90)
	check(transforms(replay.visual) != reference_meshes, "pose offsets change the rendered rider")
	var edited_meshes := transforms(replay.visual)
	var path := OS.get_temp_dir().path_join("windfall-animation-lab-%s.tres" % OS.get_process_id())
	check(ResourceSaver.save(edited, path) == OK, "tuning saves successfully")
	var loaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Tuning
	check(loaded != null and loaded.is_valid(), "saved tuning loads successfully")
	if loaded != null:
		replay.configure(clips[14], loaded, true)
		replay.seek(90)
		check(transforms(replay.visual) == edited_meshes, "resource round trip reproduces the displayed pose")
	edited.trick_response = NAN
	check(not edited.is_valid(), "nonfinite tuning is rejected")
	edited.trick_response = 12.0
	edited.set_offset("Sail Grab", "left_arm", Vector3(91, 0, 0))
	check(not edited.is_valid(), "out-of-range pose offsets are rejected")
	replay.free()
	# Exercise the actual scene's transport and editing lifecycle headlessly.
	var lab := LabScene.instantiate()
	root.add_child(lab)
	lab.playing = false
	lab.set_process(false)
	lab.seek_tick(90)
	check(lab.lanes[0].tick == 90 and lab.lanes[1].tick == 90, "both viewports seek to the same frame")
	lab.step_frame(-1)
	check(lab.lanes[0].tick == 89 and lab.lanes[1].tick == 89, "backward frame step keeps both lanes aligned")
	var draft_arm := distinct_offset(base_arm, 20.0)
	lab.edited.set_offset("Sail Grab", "left_arm", draft_arm)
	lab._tuning_changed()
	lab._process(0.0)
	check(lab.lanes[1].tick == 89, "an edit preserves the playhead")
	check(lab.reference.pose_offsets == saved_offsets, "scene editing preserves its reference")
	check(lab.save_profile(path) == OK, "scene saves a draft")
	lab.reset_edited()
	check(lab.edited.pose_offsets == saved_offsets, "reset restores the reference")
	check(lab.load_profile(path) == OK and lab.edited.offset_degrees("Sail Grab", "left_arm") == draft_arm, "scene loads the saved draft")
	lab.pin_reference()
	check(lab.reference.offset_degrees("Sail Grab", "left_arm") == draft_arm, "pin promotes the working copy to reference")
	lab.edited.set_offset("Sail Grab", "left_arm", distinct_offset(draft_arm, 10.0))
	check(lab.reference.offset_degrees("Sail Grab", "left_arm") == draft_arm, "pinned reference remains independent")
	lab._select_clip(22)
	lab.seek_tick(300)
	lab._select_clip(8)
	check(lab.lanes[0].tick == 0 and lab.lanes[1].tick == 0, "changing motion discards recovery state")
	lab.looping = false
	lab.playing = true
	lab._process(20.0)
	check(not lab.playing and lab.lanes[0].tick == 252, "non-looping playback stops on the final frame")
	lab.toggle_playback()
	check(lab.playing and lab.lanes[0].tick == 0, "play restarts from the endpoint")
	lab.seek_tick(250)
	lab.looping = true
	lab._process(0.1)
	check(lab.lanes[0].tick < 10 and lab.lanes[0].tick == lab.lanes[1].tick, "looping playback resets both lanes")
	lab.free()
	DirAccess.remove_absolute(path)
	await process_frame
	for failure in failures:
		push_error(failure)
	print("%s animation_lab_test: 46 replay cases, deterministic scrubbing, tuning isolation, persistence and transport in %.2fs" % ["PASS" if failures.is_empty() else "FAIL", (Time.get_ticks_msec() - started) / 1000.0])
	quit(0 if failures.is_empty() else 1)

## A supported offset whose X differs from `from` by `step` degrees.
func distinct_offset(from: Vector3, step: float) -> Vector3:
	return Vector3(from.x - step if from.x + step > 90.0 else from.x + step, from.y, from.z)

func transforms(node: Node) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	if node is Node3D:
		result.append(node.transform)
	for child in node.get_children():
		result.append_array(transforms(child))
	return result

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
