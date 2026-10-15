extends "res://tests/test_case.gd"

const TestTemp := preload("res://tests/test_temp.gd")
const Catalog := preload("res://tools/animation_lab/catalog.gd")
const Replay := preload("res://tools/animation_lab/replay.gd")
const SimClip := preload("res://tools/animation_lab/sim_clip.gd")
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
	var sim_started := Time.get_ticks_msec()
	check_simulated_clips(clips, baseline)
	print("Animation Lab simulated clips against headless RiderSim in %.2fs" % ((Time.get_ticks_msec() - sim_started) / 1000.0))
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
	var path := TestTemp.path("windfall-animation-lab-%s.tres" % OS.get_process_id())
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
	var bundle := TestTemp.path("windfall-lab-bundle-%s.png" % OS.get_process_id())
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

## Lab turns, pumping and recovery are the gameplay sim's (A41). The lane
## shows the sim's own stance; presenting it leaves the sim identical to a
## headless one on the same script; a walk round the mast follows the wind
## target while the route holds the rig on its old side; and the phase markers
## sit where the sim reaches each phase, on both tacks.
func check_simulated_clips(clips: Array[Dictionary], baseline: Tuning) -> void:
	var replay := Replay.new()
	root.add_child(replay)
	var field := SimClip.make_field()
	for clip in clips:
		if not Catalog.simulated(clip):
			check(is_finite(Catalog.sample(clip, 1.0).frame.sail_target_angle), clip.id + " fixture declares its sail target")
			continue
		for side in [1.0, -1.0]:
			var staged := Catalog.on_tack(clip, side)
			if float(staged.get("side", 1.0)) != side:
				continue
			var label := "%s on %s" % [clip.id, "port" if side > 0.0 else "starboard"]
			replay.configure(staged, baseline, true)
			var headless := SimClip.new()
			headless.rebuild(staged, field, baseline, null)
			headless.start()
			var shown: RiderSim = replay.sim_clip.sim
			var bare: RiderSim = headless.sim
			check(replay.visual.stance == shown.stance, label + " shows the sim's stance")
			var start_side := signf(bare.sail_rotation_angle)
			var diverged := -1
			var held_opposite := 0
			var followed_target := true
			var pumped := false
			var reached := {}
			var last_stage := 0
			for tick in roundi(float(staged.duration) * Catalog.FPS) + 1:
				replay.seek(tick)
				headless.advance_to(tick)
				if diverged < 0 and (shown.stance.rider != bare.stance.rider or shown.sail_rotation_angle != bare.sail_rotation_angle
						or shown.rig_contact.stage != bare.rig_contact.stage or shown.sequence.phase != bare.sequence.phase):
					diverged = tick
				var route := bare.rig_contact
				if route.stage > 0 and signf(bare.sail_rotation_angle) != signf(bare.sail_target_angle) and absf(bare.sail_target_angle) >= ManeuverSequence.ROUTE_DEADBAND_RAD:
					held_opposite += 1
					followed_target = followed_target and route.exit_side == signf(bare.sail_target_angle)
				if route.stage != last_stage and not reached.has(route.stage):
					reached[route.stage] = tick * Catalog.DT
				last_stage = route.stage
				pumped = pumped or replay.frame.pump_stroke > 0.3
			field.clear_shadow(bare.get_instance_id())
			check(diverged < 0, "%s: the shown sim matches a headless sim (first difference at tick %d)" % [label, diverged])
			var gripping: bool = bare.stance.hand_gripping.get("Left", false) and bare.stance.hand_gripping.get("Right", false)
			check(gripping and route_done(bare), label + " ends sailing with both hands on the boom")
			match clip.kind:
				"tack", "gybe", "reversal":
					var phases := Catalog.phases(staged)
					var stages := [1, 3, 5, 0] if clip.kind != "reversal" else [1, 3, 0]
					for index in stages.size():
						var at: float = reached.get(stages[index], INF)
						check(absf(at - float(phases[index + 1][0])) <= 0.3, "%s: %s marker at %.2f s, sim reaches it at %.2f s" % [label, phases[index + 1][1], phases[index + 1][0], at])
					var end_side := signf(bare.sail_rotation_angle)
					if clip.kind == "reversal":
						check(end_side == start_side, label + " returns the sail to its own side")
					else:
						check(end_side == -start_side, label + " brings the sail onto the new side")
						check(held_opposite > 0 and followed_target, "%s: the walk follows the wind target while the rig is held on its old side (%d ticks)" % [label, held_opposite])
				"pumping":
					check(pumped, label + " shows the sim's pump strokes")
				"recovery":
					check(reached.is_empty() and replay.frame.recovery_phase == &"riding", label + " climbs back aboard and sails")
	replay.free()
	field.free()

func route_done(sim: RiderSim) -> bool:
	return sim.rig_contact.stage == 0 and not sim.is_wiped_out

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
