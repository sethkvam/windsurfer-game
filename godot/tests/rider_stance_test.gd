extends SceneTree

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
	if failures.is_empty():
		print("PASS rider_stance_test: authored skeleton table, headless route hold and steps, presented rider identical to headless (%d contact-blocked ticks)" % blocked_ticks)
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
		surfer.sim.step(DT, surfer.intent)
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

func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
