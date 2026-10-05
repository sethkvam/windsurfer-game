extends "res://tests/test_case.gd"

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
	# A hand target bends the arm so the hand arrives there, in the stance the
	# game uses, and survives a resource round trip.
	var reaching := baseline.duplicate(true) as Tuning
	var mast_point := Vector3(-0.05, 1.75, 0.2)
	reaching.set_target("Sail Grab", "left_hand", mast_point)
	check(reaching.is_valid(), "in-range limb targets are valid")
	replay.configure(clips[14], reaching, true)
	replay.seek(120)
	check(replay.visual.stance.active_pose == "Sail Grab", "the stance reports the pose it shows")
	check(replay.visual.stance.limb_endpoint("LeftHand").distance_to(mast_point) < 0.02, "a reachable hand target is reached (%.3f m)" % replay.visual.stance.limb_endpoint("LeftHand").distance_to(mast_point))
	check(ResourceSaver.save(reaching, path) == OK, "targets save")
	var reloaded := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as Tuning
	check(reloaded != null and reloaded.target("Sail Grab", "left_hand") == mast_point, "targets reload")
	reaching.limb_targets["Sail Grab"]["left_hand"] = Vector3(0, 9, 0)
	check(not reaching.is_valid(), "out-of-range targets are rejected")
	# An authored entry sets how the shown limbs move into the pose: a linear
	# half-second entry is about half way a quarter-second after the grab.
	var paced := baseline.duplicate(true) as Tuning
	paced.set_phase("Sail Grab", "entry", 0.5, Tween.TRANS_LINEAR, Tween.EASE_IN)
	paced.clear_phase("Sail Grab", "release")
	check(paced.is_valid(), "in-range pose phases are valid")
	replay.configure(clips[14], paced, true)
	var grab_tick := roundi(0.9 * Catalog.FPS)
	var hand_at := func(tick: int) -> Vector3:
		replay.seek(tick)
		return replay.visual._skeleton_limbs.filter(func(limb): return limb.key == "LeftElbow")[0].shown_end.origin
	var start: Vector3 = hand_at.call(grab_tick - 1)
	var halfway: Vector3 = hand_at.call(grab_tick + 14)
	var held: Vector3 = hand_at.call(grab_tick + 40)
	var progress := start.distance_to(halfway) / maxf(start.distance_to(held), 0.001)
	check(progress > 0.35 and progress < 0.65, "a linear 0.5 s entry is half way at 0.25 s (%.2f)" % progress)
	paced.pose_phases["Sail Grab"]["entry"]["seconds"] = 0.0
	check(not paced.is_valid(), "out-of-range pose phases are rejected")
	# Starboard staging mirrors the sail, and physics readouts stay finite.
	replay.configure(Catalog.on_tack(clips[14], -1.0), baseline, true)
	replay.seek(120)
	check(replay.visual.stance.sail.basis.get_euler().y < 0.0, "starboard staging puts the sail to -X")
	check(is_finite(replay.roll_moment_nm) and is_finite(replay.clearance_m) and replay.peak_roll_nm >= absf(replay.roll_moment_nm), "rig roll and sail gap readouts are finite")
	check(Catalog.on_tack(clips[3], -1.0).side == clips[3].side, "directional motions keep their own side")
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
	# A capture bundle restores its motion, frame, tack, camera and profiles.
	lab._select_clip(14)
	lab.set_tack(-1.0)
	lab.set_camera("Close")
	lab.edited.set_target("Sail Grab", "right_hand", Vector3(0.1, 1.6, 0.3))
	lab.seek_tick(100)
	var bundle := OS.get_temp_dir().path_join("windfall-lab-bundle-%s.png" % OS.get_process_id())
	check(lab.write_bundle(bundle, Image.create(2, 2, false, Image.FORMAT_RGB8), lab.capture_details(bundle)) == OK, "a capture bundle writes")
	var bundled_edit: Tuning = lab.edited.duplicate(true)
	lab.reset_edited()
	lab.set_tack(1.0)
	lab.set_camera("Orbit")
	lab._select_clip(0)
	check(lab.open_capture(bundle.get_basename() + ".json") == OK, "a capture bundle opens")
	check(lab.selected == 14 and lab.lanes[1].tick == 100 and lab.tack_side < 0.0, "opening restores motion, frame and tack")
	check(is_equal_approx(lab.camera_distance, 5.5) and lab.edited.limb_targets == bundled_edit.limb_targets, "opening restores camera and working copy")
	# Targets are stored on port tack; starboard shows them on the mirrored limb.
	lab.playing = false
	lab._process(0.0)
	var shown: Vector3 = lab.lanes[1].visual.stance.limb_endpoint("RightHand")
	lab.pin_target("Sail Grab", "left_hand")
	check(lab.edited.target("Sail Grab", "left_hand").is_equal_approx(Vector3(-shown.x, shown.y, shown.z)), "a starboard pin stores the port-tack position")
	lab._process(0.0)
	check(lab.handles["left_hand"].visible and lab.handles["left_hand"].global_position.is_equal_approx(lab.lanes[1].visual.to_global(shown)), "a starboard handle sits on the mirrored limb")
	lab.free()
	for suffix in [".png", ".tres", "-reference.tres", ".json"]:
		DirAccess.remove_absolute(bundle.get_basename() + suffix)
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
