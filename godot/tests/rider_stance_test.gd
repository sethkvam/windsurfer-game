extends "res://tests/test_case.gd"

## RiderStance is the rider's body model for every rider. Its skeleton table
## must match the authored hero, and a displayed rider must sail exactly like a
## headless one because the presentation only shows the stance.

const RiderSimScript := preload("res://player/rider_sim.gd")
const RiderIntentScript := preload("res://player/rider_intent.gd")
const RiderStanceScript := preload("res://physics/rider_stance.gd")
const DT := 1.0 / 60.0

var failures: Array[String] = []
var blocked_ticks := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	await _test_skeleton_matches_asset()
	await _test_presented_matches_headless()
	await _test_mid_tack_wipeout_recovers()
	await _test_luffing_board_settles()
	await _test_backwinded_reach_sails_on()
	await _test_turn_sails_away_after_the_sail_comes_across()
	await _test_hiked_tack_entry_comes_upright()
	_test_trick_poses_mirror_by_tack()
	if failures.is_empty():
		print("PASS rider_stance_test: authored skeleton table, headless route hold and steps, presented rider identical to headless (%d contact-blocked ticks), mid-tack wipeouts recover at every route stage, a luffing board stops routing round the mast, a backwinded reach walks round and sails on, a strong-wind tack and gybe sail away once the sail comes across, a hiked-out tack entry comes upright, trick poses mirror by tack" % blocked_ticks)
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)

func _test_skeleton_matches_asset() -> void:
	var visual := RiderPresentation.new()
	root.add_child(visual)
	await process_frame
	_expect(visual.uses_authored_visuals(), "the authored hero must load for the skeleton check")
	for key in RiderStanceScript.JOINTS.keys():
		var authored: Vector3 = visual._sailing_joints.get(key, Vector3.INF)
		_expect(authored.distance_to(RiderStanceScript.JOINTS[key]) < 0.0005, "stance joint %s must match the authored rig (%s vs %s)" % [key, authored, RiderStanceScript.JOINTS[key]])
	for key in RiderStanceScript.GRIPS.keys():
		var grip := visual._sailing_grips.get(key) as Node3D
		var authored := visual._sail_pivot.to_local(grip.global_position) if grip != null else Vector3.INF
		_expect(authored.distance_to(RiderStanceScript.GRIPS[key]) < 0.0005, "stance grip %s must match the authored boom (%s)" % [key, authored])
	# The skinned rider pivots trick limbs on its shoulder and hip bones so the
	# skin never tears; those joints sit within a hand's width of the table.
	var limb_tolerance := 0.13 if visual._skeleton != null else 0.0005
	for role in RiderStanceScript.LIMB_ANCHORS.keys():
		var anchor: Vector3 = visual._rider_role_anchors.get(role, Vector3.INF)
		_expect(anchor.distance_to(RiderStanceScript.LIMB_ANCHORS[role]) < limb_tolerance, "stance limb anchor %s must match the authored limb (%s)" % [role, anchor])
	_expect(visual._sail_base_position.distance_to(RiderStanceScript.SAIL_BASE.origin) < 0.0005, "stance sail base must match the authored sail rig")
	_expect(visual._rider_base_position.distance_to(RiderStanceScript.RIDER_BASE.origin) < 0.0005 and visual._rider_base_rotation.is_zero_approx(), "stance rider base must match the authored rider rig")
	visual.queue_free()
	await process_frame

## A contact-heavy tack at 13 m/s: the displayed rider and a presentation-free
## rider receive the same intents and must not diverge at all.
func _test_presented_matches_headless() -> void:
	var field := WindField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field._weather_target = {}
	field.simulation_time_seconds = 1200.0
	field.base_speed_mps = 13.0
	field.prevailing_direction = Vector3.RIGHT
	field.gust_delta_mps = 0.0
	field.turbulence_limit_mps = 0.0
	field.waves.set_sea_state(1, 1200.0, true)
	field.waves.set_wind_direction(Vector3.RIGHT, 1200.0, true)
	var surfer := WindSurfer.new()
	surfer.configure(field)
	root.add_child(surfer)
	surfer.set_physics_process(false)
	surfer.reads_local_input = false
	surfer.rotation.y = deg_to_rad(25.0)
	surfer.global_position = Vector3(45.0, WindSurfer.WATER_RIDE_HEIGHT, 30.0)
	surfer.global_position.y += field.waves.sample_at(surfer.global_position, 1200.0).height
	surfer.velocity = -surfer.global_basis.z * 6.0
	var headless := RiderSimScript.new()
	headless.wind_field = field
	headless.body.global_transform = surfer.global_transform
	headless.body.velocity = surfer.velocity
	var presented_events: Array[StringName] = []
	var headless_events: Array[StringName] = []
	surfer.sim.event_emitted.connect(func(event_name: StringName, _arguments: Array): presented_events.append(event_name))
	headless.event_emitted.connect(func(event_name: StringName, _arguments: Array): headless_events.append(event_name))
	var intent := RiderIntentScript.new()
	var max_gap := 0.0
	var max_sail_gap := 0.0
	var route_stages := {}
	var min_feet := 2
	for tick in 600:
		await physics_frame
		intent.clear()
		intent.sail = 1.0 if tick < 30 else 0.0
		intent.steer = -1.0 if tick >= 80 and tick < 380 else 0.0
		surfer.intent.copy_from(intent)
		field._physics_process(DT)
		var tuning: Dictionary = surfer._get_sailing_tuning()
		surfer.sim.tuning = tuning
		headless.tuning = tuning
		if tick == 390:
			# An upright rider walks clear of the swinging rig, so place both
			# riders against the mast as the sail comes across: the swing must
			# stop at the body identically in both.
			for stance in [surfer.sim.stance, headless.stance]:
				stance.rider.origin = Vector3(-0.12, -0.06, -0.05)
				stance.rig_contact.body = stance.rider
		# Two copies of one rider on one field would sail in each other's wind
		# shadow, so each steps without the other's.
		field.clear_shadow(headless.get_instance_id())
		surfer.sim.step(DT, surfer.intent)
		field.clear_shadow(surfer.sim.get_instance_id())
		headless.step(DT, intent)
		max_gap = maxf(max_gap, surfer.global_position.distance_to(headless.body.global_transform.origin))
		max_sail_gap = maxf(max_sail_gap, absf(angle_difference(surfer.sail_rotation_angle, headless.sail_rotation_angle)))
		if absf(headless.rig_contact.blocked_angle) > deg_to_rad(0.5):
			blocked_ticks += 1
		route_stages[headless.rig_contact.stage] = true
		if not headless.is_wiped_out:
			min_feet = mini(min_feet, headless.stance.supported_feet())
	_expect(max_gap == 0.0 and max_sail_gap == 0.0, "presented and headless riders must not diverge (%.6f m, %.6f rad)" % [max_gap, max_sail_gap])
	_expect(presented_events == headless_events, "presented and headless riders must emit the same events")
	_expect(blocked_ticks > 0, "the tack must exercise body/rig contact so the comparison means something")
	_expect(route_stages.size() > 1, "a headless tack must walk the rider around the mast (stages seen: %s)" % [route_stages.keys()])
	_expect(min_feet < 2, "a headless tack must step a foot around the mast")
	surfer.queue_free()
	field.queue_free()
	await process_frame

## A24: a wipeout partway around the mast must recover into a clear route.
## Before the fix, recovery restarted the route on the interrupted tack's far
## side, trapping the rider and rig on opposite sides of the mast.
func _test_mid_tack_wipeout_recovers() -> void:
	var field := _steady_field(13.0)
	# The rider climbs back on from the side they fell, so cover both.
	for case in range(10):
		var wipeout_stage := case % 5 + 1
		var push_side := -1.0 if case < 5 else 1.0
		var sim := RiderSimScript.new()
		sim.wind_field = field
		sim.body.global_transform = Transform3D(Basis(Vector3.UP, deg_to_rad(25.0)), Vector3(45.0, WindSurfer.WATER_RIDE_HEIGHT, 30.0))
		sim.body.velocity = -sim.body.global_transform.basis.z * 6.0
		var intent := RiderIntentScript.new()
		var wiped := false
		for tick in 900:
			intent.clear()
			if not wiped:
				intent.steer = -1.0 if tick >= 80 else 0.0
				if tick >= 80 and sim.rig_contact.stage == wipeout_stage:
					sim.begin_wipeout(Vector3.ZERO, 400.0, false, push_side * sim.body.global_transform.basis.x)
					wiped = true
			sim.step(DT, intent)
			if wiped and not sim.is_wiped_out:
				break
		if not wiped:
			failures.append("the tack never reached route stage %d" % wipeout_stage)
			continue
		# The deadlock pins the route on its way to the mast (stages 1-2), where
		# the rider must pass the rig. A board left luffing head to wind may
		# settle slowly at the end of a route (A28); that is not this bug.
		var pinned_ticks := 0
		var longest_pin := 0
		var last_stage := sim.rig_contact.stage
		for tick in 600:
			intent.clear()
			sim.step(DT, intent)
			var stage := sim.rig_contact.stage
			pinned_ticks = pinned_ticks + 1 if stage in [1, 2] and stage == last_stage else 0
			longest_pin = maxi(longest_pin, pinned_ticks)
			last_stage = stage
		_expect(longest_pin < 180, "a wipeout (push %+.0f) at route stage %d must recover clear of the mast (stage %d pinned for %d ticks, body x %.2f, sail %.1f°)" % [push_side, wipeout_stage, sim.rig_contact.stage, longest_pin, sim.stance.rider.origin.x, rad_to_deg(sim.sail_rotation_angle)])
	field.queue_free()
	await process_frame

## A board left head to wind flaps its sail across the centreline. The rider
## must not keep walking round the mast and back, and a route that ends with the
## sail near the centreline must still finish (A28).
func _test_luffing_board_settles() -> void:
	var field := _steady_field(13.0)
	for case in [["a tack released at route stage 3", 3, false], ["a wipeout at route stage 5", 5, true]]:
		var sim := RiderSimScript.new()
		sim.wind_field = field
		sim.body.global_transform = Transform3D(Basis(Vector3.UP, deg_to_rad(25.0)), Vector3(45.0, WindSurfer.WATER_RIDE_HEIGHT, 30.0))
		sim.body.velocity = -sim.body.global_transform.basis.z * 6.0
		var intent := RiderIntentScript.new()
		var released := false
		for tick in 900:
			intent.clear()
			if not released:
				intent.steer = -1.0 if tick >= 80 else 0.0
				if tick >= 80 and sim.rig_contact.stage == case[1]:
					if case[2]:
						sim.begin_wipeout(Vector3.ZERO, 400.0, false, -sim.body.global_transform.basis.x)
					released = true
			sim.step(DT, intent)
			if released and not sim.is_wiped_out:
				break
		var routing_ticks := 0
		var stage_changes := 0
		var last_stage := sim.rig_contact.stage
		for tick in 1560:
			intent.clear()
			sim.step(DT, intent)
			routing_ticks += 1 if sim.rig_contact.stage != 0 else 0
			stage_changes += 1 if sim.rig_contact.stage != last_stage else 0
			last_stage = sim.rig_contact.stage
		# On main the released tack routed for all 1560 ticks with 31 stage
		# changes, and the wipeout held the settle step for over 1100 ticks.
		_expect(routing_ticks < 780 and stage_changes <= 14 and sim.rig_contact.stage == 0, "after %s the luffing rider must settle (routing %d/1560 ticks, %d stage changes, final stage %d)" % [case[0], routing_ticks, stage_changes, sim.rig_contact.stage])
	field.queue_free()
	await process_frame

## A34: a rider on a reach whose sail the wind takes aback (here the wind
## swings to the same angle on the other side of the bow) must walk round the
## mast and sail on. Before the fix all eight cases failed: the board sailed
## backward at 3.4-6.2 m/s, with up to 8 s and no headway, or the rider fell.
## The route started late, because the eased sail angle restarts from the
## blocked rig every tick, then held the backed sail powered on its old side
## while the rider walked to the mast.
func _test_backwinded_reach_sails_on() -> void:
	for realism in [0, 2]:
		for side in [1.0, -1.0]:
			for speed in [0.0, 4.0]:
				var field := _steady_field(13.0)
				var sim := RiderSimScript.new()
				sim.wind_field = field
				sim.tuning = RiderSimScript.tuning_for_realism(realism)
				# Prevailing wind +X: yaw 90° is head to wind; hold 80° off it.
				var heading := deg_to_rad(90.0 + side * 80.0)
				sim.spawn_transform = Transform3D(Basis(Vector3.UP, heading), Vector3(45.0, WindSurfer.WATER_RIDE_HEIGHT, 30.0))
				sim.reset_to_spawn()
				var intent := RiderIntentScript.new()
				for tick in 120:
					sim.step(DT, intent)
				sim.body.velocity = -sim.body.global_transform.basis.z * speed
				var shifted := _steady_field(13.0, Vector3.RIGHT.rotated(Vector3.UP, side * deg_to_rad(160.0)))
				sim.wind_field = shifted
				var stall := 0.0
				var longest_stall := 0.0
				var backward := 0.0
				var wipeouts := 0
				for tick in 600:
					var yaw: float = sim.body.global_transform.basis.get_euler().y
					intent.steer = clampf(-wrapf(heading - yaw, -PI, PI), -0.5, 0.5)
					var was_wiped := sim.is_wiped_out
					sim.step(DT, intent)
					wipeouts += 1 if sim.is_wiped_out and not was_wiped else 0
					var forward: float = (sim.body.velocity as Vector3).dot(-sim.body.global_transform.basis.z)
					backward = minf(backward, forward)
					stall = 0.0 if sim.is_wiped_out or forward >= 0.5 else stall + DT
					longest_stall = maxf(longest_stall, stall)
				var final_forward: float = (sim.body.velocity as Vector3).dot(-sim.body.global_transform.basis.z)
				# BotPilot restarts a rider after 6 s with no headway.
				_expect(wipeouts == 0 and backward > -2.0 and longest_stall < 5.0 and final_forward > 2.0 and sim.rig_contact.stage == 0, "a backwinded reach (realism %d, side %+.0f, %.0f m/s) must sail on: %d wipeouts, %.1f m/s backward, %.1f s without headway, %.1f m/s after 10 s, route stage %d" % [realism, side, speed, wipeouts, -backward, longest_stall, final_forward, sim.rig_contact.stage])
				field.queue_free()
				shifted.queue_free()
	await process_frame

## A35: a tack or gybe in a strong wind, steered the way a player does (held
## over until near the new heading). The sail comes across while the rider is
## still in front of the mast; it used to arrive fully sheeted with the rider's
## lean reset upright, so 350-430 N through the hands pulled them over the boom
## ("Catapulted" at route stages 3-5) in every case below. The rider must now
## sheet in on the new side and sail away.
func _test_turn_sails_away_after_the_sail_comes_across() -> void:
	var field := _steady_field(16.0)
	# [kind, realism, start degrees off the wind, exit degrees off, steering limit]
	for case in [["tack", 1, 50.0, 75.0, 0.8], ["gybe", 2, 135.0, 80.0, 1.0]]:
		for side in [1.0, -1.0]:
			var sim := RiderSimScript.new()
			sim.wind_field = field
			sim.tuning = RiderSimScript.tuning_for_realism(case[1])
			# Prevailing wind +X: yaw 90° is head to wind.
			var start := deg_to_rad(90.0 - side * case[2])
			var finish := deg_to_rad(90.0 + side * case[3])
			sim.spawn_transform = Transform3D(Basis(Vector3.UP, start), Vector3(45.0, WindSurfer.WATER_RIDE_HEIGHT, 30.0))
			sim.reset_to_spawn()
			sim.body.velocity = -sim.body.global_transform.basis.z * 7.0
			var intent := RiderIntentScript.new()
			var reasons: Array[String] = []
			sim.event_emitted.connect(func(event_name: StringName, arguments: Array) -> void:
				if event_name == &"wipeout_started":
					reasons.append("%s at route stage %d" % [arguments[0], sim.rig_contact.stage]))
			var turned := false
			for tick in 18 * 60:
				# Sail in for 8 s, then turn onto the other tack.
				var target := start if tick < 8 * 60 else finish
				var yaw: float = sim.body.global_transform.basis.get_euler().y
				intent.clear()
				intent.steer = clampf(wrapf(yaw - target, -PI, PI) * 3.0 + sim.yaw_rate_rps * 0.45, -case[4], case[4])
				sim.step(DT, intent)
				turned = turned or sim.maneuver != RiderSimScript.Maneuver.NONE
			var forward: float = (sim.body.velocity as Vector3).dot(-sim.body.global_transform.basis.z)
			_expect(turned and reasons.is_empty() and sim.rig_contact.stage == 0 and forward > 6.0, "a %s (realism %d, side %+.0f) must sail away after the sail comes across: wipeouts %s, route stage %d, %.1f m/s after 10 s" % [case[0], case[1], side, str(reasons), sim.rig_contact.stage, forward])
	field.queue_free()
	await process_frame

## A36: a rider hanging out on the boom on a fast close reach starts a tack.
## The walk to the mast lets go of the boom while the rider still hangs past
## the lean they can hold without pull, and the backed sail pushed them
## through hands no longer on it, so they fell backward at route stages 1-2.
## They must now step back under their weight and come round.
func _test_hiked_tack_entry_comes_upright() -> void:
	# [wind m/s, realism, side]
	for case in [[13.0, 0, 1.0], [13.0, 0, -1.0], [15.0, 1, -1.0]]:
		var field := _steady_field(case[0])
		var side: float = case[2]
		var sim := RiderSimScript.new()
		sim.wind_field = field
		sim.tuning = RiderSimScript.tuning_for_realism(case[1])
		# Prevailing wind +X: yaw 90° is head to wind. Sail 55° off it, then tack
		# onto 50° off the other way.
		var start := deg_to_rad(90.0 - side * 55.0)
		var finish := deg_to_rad(90.0 + side * 50.0)
		sim.spawn_transform = Transform3D(Basis(Vector3.UP, start), Vector3(45.0, WindSurfer.WATER_RIDE_HEIGHT, 30.0))
		sim.reset_to_spawn()
		sim.body.velocity = -sim.body.global_transform.basis.z * 7.0
		var intent := RiderIntentScript.new()
		var reasons: Array[String] = []
		sim.event_emitted.connect(func(event_name: StringName, arguments: Array) -> void:
			if event_name == &"wipeout_started":
				reasons.append("%s at route stage %d" % [arguments[0], sim.rig_contact.stage]))
		var hang := 0.0
		var furthest_stage := 0
		for tick in 16 * 60:
			# Sail in for 10 s, then tack the way a player does.
			var target := start if tick < 10 * 60 else finish
			if tick == 10 * 60:
				hang = rad_to_deg(sim.rider_lean_rad)
			var yaw: float = sim.body.global_transform.basis.get_euler().y
			intent.clear()
			intent.steer = clampf(wrapf(yaw - target, -PI, PI) * 3.0 + sim.yaw_rate_rps * 0.45, -1.0, 1.0)
			sim.step(DT, intent)
			furthest_stage = maxi(furthest_stage, sim.rig_contact.stage)
		_expect(hang > 35.0 and reasons.is_empty() and furthest_stage >= 3, "a rider hanging %.0f° who tacks (%.0f m/s wind, realism %d, side %+.0f) must come upright and walk round the mast: wipeouts %s, furthest route stage %d" % [hang, case[0], case[1], side, str(reasons), furthest_stage])
		field.queue_free()
	await process_frame

## Trick poses are authored on port tack (sail to +X). On starboard the same
## tuning must show the exact mirror, including targets and offsets, while a
## grind's balance keeps its physical side.
func _test_trick_poses_mirror_by_tack() -> void:
	var tuning: RiderAnimationTuning = RiderStanceScript.new().animation_tuning.duplicate(true)
	tuning.set_offset("Fin Reach", "left_arm", Vector3(20.0, 15.0, -30.0))
	tuning.set_target("Fin Reach", "right_hand", Vector3(0.35, 0.9, 0.2))
	for pose in ["Sail Grab", "Fin Reach"]:
		var port := _held_trick_stance(tuning, 1.0, pose, 0.0)
		var starboard := _held_trick_stance(tuning, -1.0, pose, 0.0)
		_expect(starboard.rider.origin.distance_to(starboard.mirror_trick_point(port.rider.origin)) < 0.0001, "%s body must mirror across the centreline (%s vs %s)" % [pose, port.rider.origin, starboard.rider.origin])
		var port_euler := port.rider.basis.get_euler()
		_expect(starboard.rider.basis.get_euler().distance_to(Vector3(port_euler.x, -port_euler.y, -port_euler.z)) < 0.0001, "%s body lean must mirror toward the sail" % pose)
		for joint in ["LeftHand", "RightHand"]:
			var opposite: String = "Right" + joint.trim_prefix("Left") if joint.begins_with("Left") else "Left" + joint.trim_prefix("Right")
			var expected := starboard.mirror_trick_point(port.limb_endpoint(joint))
			_expect(starboard.limb_endpoint(opposite).distance_to(expected) < 0.0005, "%s %s must show on the starboard %s (%s vs %s)" % [pose, joint, opposite, expected, starboard.limb_endpoint(opposite)])
		var leg: Vector3 = port.limb_rotations[&"right_leg"]
		_expect((starboard.limb_rotations[&"left_leg"] as Vector3).distance_to(Vector3(leg.x, -leg.y, -leg.z)) < 0.0001, "%s right leg must swap to the starboard left leg" % pose)
	var port_grind := _held_trick_stance(tuning, 1.0, "Grind", 0.6)
	var starboard_grind := _held_trick_stance(tuning, -1.0, "Grind", 0.6)
	_expect(absf(port_grind.rider.origin.x - starboard_grind.rider.origin.x) < 0.0001 and port_grind.rider.origin.x > 0.0, "a grind balance must lean to the same board side on both tacks")

func _held_trick_stance(tuning: RiderAnimationTuning, side: float, pose: String, balance: float) -> RiderStance:
	var stance := RiderStanceScript.new()
	stance.animation_tuning = tuning
	stance.reset(0.66 * side)
	stance.stance_side = side
	var frame := RiderStanceScript.Frame.new()
	frame.trick_active = true
	frame.grinding = pose == "Grind"
	frame.grind_balance = balance
	frame.current_grab = "" if frame.grinding else pose
	for tick in 240:
		stance._update_trick_rider_pose(DT, frame)
	return stance

func _steady_field(speed_mps: float, direction := Vector3.RIGHT) -> WindField:
	var field := WindField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field._weather_target = {}
	field.simulation_time_seconds = 1200.0
	field.base_speed_mps = speed_mps
	field.prevailing_direction = direction
	field.gust_delta_mps = 0.0
	field.turbulence_limit_mps = 0.0
	field.waves.set_sea_state(1, 1200.0, true)
	field.waves.set_wind_direction(direction, 1200.0, true)
	return field

func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
