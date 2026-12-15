extends "res://tests/test_case.gd"

const SpringFollowCameraScript := preload("res://player/spring_follow_camera.gd")

var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var settings := root.get_node("GameSettings")
	var events := root.get_node("GameEvents")
	settings.set_reduced_motion(false)
	settings.set_camera_shake(true)

	var target := CharacterBody3D.new()
	target.name = "CameraTestBoard"
	root.add_child(target)
	var camera_rig := SpringFollowCameraScript.new() as SpringFollowCamera
	camera_rig.name = "SpringFollowCamera"
	camera_rig.configure(target)
	target.add_child(camera_rig)
	await process_frame
	_check(camera_rig.get_node_or_null("ChaseCamera") is Camera3D, "stable ChaseCamera child is constructed")
	_check((camera_rig.get_node("ChaseCamera") as Camera3D).current, "ChaseCamera is current")

	camera_rig._process(1.0)
	var rest_fov := camera_rig.target_fov
	target.velocity = Vector3(0.0, 0.0, -GameConfig.MAX_SAFE_SPEED_MPS)
	camera_rig._process(1.0)
	_check(rest_fov >= 66.0 and rest_fov <= 68.0, "rest FOV stays in the expected range")
	_check(camera_rig.target_fov > rest_fov + 9.0 and camera_rig.target_fov <= 80.0, "safe speed smoothly widens FOV within cap")
	_check(camera_rig.velocity_look_blend > 0.4, "speed engages velocity-aware look ahead")

	target.velocity = Vector3(12.0, 0.0, -8.0)
	camera_rig._process(1.0)
	_check(absf(camera_rig.lateral_framing) > 0.3 and absf(camera_rig.bank_degrees) > 1.0, "lateral travel adds restrained framing and bank")

	target.velocity = Vector3(0.0, 0.0, -8.0)
	camera_rig._process(1.0)
	var cruising_fov := camera_rig.target_fov
	var cruising_distance := camera_rig.global_position.distance_to(target.global_position)
	events.planing_changed.emit(true)
	for i in 30:
		camera_rig._process(0.1)
	_check(camera_rig.target_fov > cruising_fov + 2.0, "planing widens the view at the same speed")
	_check(camera_rig.global_position.distance_to(target.global_position) > cruising_distance + 0.6, "planing eases the camera back")
	events.planing_changed.emit(false)
	for i in 30:
		camera_rig._process(0.1)
	_check(camera_rig.planing_blend < 0.05, "dropping off the plane returns the framing")

	events.wipeout_started.emit("test", 900.0)
	var wipeout_impulse := camera_rig.current_impulse_magnitude
	camera_rig._process(0.1)
	_check(wipeout_impulse >= 0.85, "wipeout produces a strong bounded impulse")
	_check(camera_rig.current_impulse_magnitude < wipeout_impulse, "impulse deterministically decays")

	# Turning shake off clears the current impulse; a new landing must not add one.
	settings.set_camera_shake(false)
	events.water_impact.emit(8.0)
	_check(is_zero_approx(camera_rig.current_impulse_magnitude), "camera shake setting suppresses new impact impulses")
	settings.set_camera_shake(true)
	events.water_impact.emit(8.0)
	_check(camera_rig.current_impulse_magnitude > 0.3, "a water landing with shake on produces an impulse")
	camera_rig.current_impulse_magnitude = 0.0
	settings.set_camera_shake(true)
	events.trick_landed.emit("test combo", 1600, 4, 1600)
	_check(camera_rig.current_impulse_magnitude >= 0.4 and camera_rig.current_impulse_magnitude <= 0.5, "large clean tricks produce restrained bounded emphasis")
	camera_rig.current_impulse_magnitude = 0.0
	events.grind_started.emit("test rail")
	_check(camera_rig.current_impulse_magnitude > 0.0 and camera_rig.current_impulse_magnitude < 0.2, "rail lock uses subtle tactile feedback")
	settings.set_reduced_motion(true)
	target.velocity = Vector3(0.0, 0.0, -GameConfig.MAX_SAFE_SPEED_MPS)
	camera_rig._process(1.0)
	events.signature_trick_started.emit("test signature")
	_check(camera_rig.target_fov <= 69.0, "reduced motion sharply caps dynamic FOV")
	_check(is_zero_approx(camera_rig.current_impulse_magnitude), "reduced motion suppresses impulses")

	camera_rig.queue_free()
	target.queue_free()
	await process_frame
	await _check_quarter_view(settings, events)
	await _check_orbit(settings)
	await _check_quarter_on_a_rider(settings)
	if _failures == 0:
		print("PASS camera_polish_test")
	quit(_failures)

# A board heading -Z whose rider stands on `rider_side` (+1 is the board's right, +X).
class SidedBoard extends CharacterBody3D:
	var rider_side := 1.0

func _sided_rig() -> SpringFollowCamera:
	var board := SidedBoard.new()
	board.name = "CameraTestSidedBoard"
	board.velocity = Vector3(0.0, 0.0, -8.0)
	root.add_child(board)
	var rig := SpringFollowCameraScript.new() as SpringFollowCamera
	rig.configure(board)
	board.add_child(rig)
	return rig

func _settle(rig: SpringFollowCamera) -> void:
	for i in 60:
		rig._process(0.1)

func _offset(rig: SpringFollowCamera) -> Vector3:
	return rig.global_position - rig.target.global_position

func _action(action: StringName) -> InputEventAction:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	return event

func _check_quarter_view(settings: Node, events: Node) -> void:
	settings.set_reduced_motion(false)
	settings.set_camera_shake(true)
	settings.set_camera_view(SpringFollowCamera.VIEW_CHASE)
	var rig := _sided_rig()
	var board := rig.target as SidedBoard
	await process_frame
	_settle(rig)
	var chase := _offset(rig)
	_check(absf(chase.x) < 0.05 and chase.z > 9.0, "Chase stays dead astern")

	# V steps through every view and back to Chase.
	rig._unhandled_input(_action(&"toggle_camera"))
	_check(settings.camera_view == SpringFollowCamera.VIEW_FIRST_PERSON, "the view control goes from Chase to First Person")
	rig._unhandled_input(_action(&"toggle_camera"))
	_check(settings.camera_view == SpringFollowCamera.VIEW_QUARTER and settings.snapshot().camera_view_name == "Quarter", "the view control reaches Quarter")
	rig._unhandled_input(_action(&"toggle_camera"))
	_check(settings.camera_view == SpringFollowCamera.VIEW_CHASE, "the view control returns to Chase")

	settings.set_camera_view(SpringFollowCamera.VIEW_QUARTER)
	_settle(rig)
	var quarter := _offset(rig)
	_check(quarter.x > 3.0 and quarter.z > 3.0, "Quarter sits on the aft quarter the rider stands on")
	_check(quarter.length() < chase.length() - 2.5 and quarter.y < chase.y - 1.5, "Quarter is lower and closer than Chase")

	# A change of sides: the camera eases round behind the board to the new side.
	board.rider_side = -1.0
	rig._process(0.05)
	_check(_offset(rig).x > 3.0, "the camera does not jump when the rider changes sides")
	var passed_astern := false
	var nearest := INF
	for i in 60:
		rig._process(0.05)
		var offset := _offset(rig)
		nearest = minf(nearest, Vector2(offset.x, offset.z).length())
		if absf(offset.x) < 0.6 and offset.z > 5.0:
			passed_astern = true
	var crossed := _offset(rig)
	_check(crossed.x < -3.0 and crossed.z > 3.0, "the camera settles on the rider's new side")
	_check(passed_astern and nearest > 5.0, "the camera crosses behind the board at its full distance, clear of the sail")
	board.rider_side = 0.0
	_settle(rig)
	_check(_offset(rig).x < -3.0, "the camera keeps its side while the rider has none")

	# The chase effects run in Quarter too.
	var cruising_distance := _offset(rig).length()
	var cruising_fov := rig.target_fov
	events.planing_changed.emit(true)
	_settle(rig)
	_check(_offset(rig).length() > cruising_distance + 0.6 and rig.target_fov > cruising_fov + 2.0, "planing eases the Quarter camera back and widens its view")
	events.planing_changed.emit(false)
	rig.current_impulse_magnitude = 0.0
	events.water_impact.emit(8.0)
	_check(rig.current_impulse_magnitude > 0.3, "a water landing shakes the Quarter camera")
	settings.set_reduced_motion(true)
	board.velocity = Vector3(0.0, 0.0, -GameConfig.MAX_SAFE_SPEED_MPS)
	rig._process(1.0)
	_check(rig.target_fov <= 69.0 and is_zero_approx(rig.current_impulse_magnitude), "reduced motion caps the Quarter view's FOV and removes its shake")
	settings.set_reduced_motion(false)
	board.queue_free()
	await process_frame

func _check_orbit(settings: Node) -> void:
	settings.set_camera_view(SpringFollowCamera.VIEW_CHASE)
	var rig := _sided_rig()
	var board := rig.target as SidedBoard
	await process_frame
	_settle(rig)

	Input.action_press(&"camera_orbit_right")
	for i in 10:
		rig._process(0.05)
	Input.action_release(&"camera_orbit_right")
	var held := rig.orbit_yaw
	_check(absf(held - 0.5 * SpringFollowCamera.ORBIT_STICK_RATE_RPS) < 0.01, "the orbit control swings the camera at a steady rate")
	_settle(rig)
	_check(is_equal_approx(rig.orbit_yaw, held) and _offset(rig).x > 6.0, "the camera stays where the player left it, to the board's right")

	var drag := InputEventMouseMotion.new()
	drag.relative = Vector2(100.0, 0.0)
	rig._unhandled_input(drag)
	_check(is_equal_approx(rig.orbit_yaw, held), "mouse movement alone leaves the camera alone")
	Input.action_press(&"camera_orbit_drag")
	rig._unhandled_input(drag)
	Input.action_release(&"camera_orbit_drag")
	_check(absf(rig.orbit_yaw - (held - 100.0 * SpringFollowCamera.ORBIT_MOUSE_RAD_PER_PX)) < 0.001, "a held drag swings the camera with the pointer")

	rig._unhandled_input(_action(&"camera_recentre"))
	_settle(rig)
	_check(is_zero_approx(rig.orbit_yaw) and absf(_offset(rig).x) < 0.05, "recentring returns the camera to dead astern")

	# In Quarter the orbit adds to the view's own angle, and a new view drops it.
	rig.orbit_by(0.7)
	settings.set_camera_view(SpringFollowCamera.VIEW_QUARTER)
	_settle(rig)
	var quarter_x := _offset(rig).x
	_check(is_zero_approx(rig.orbit_yaw), "changing view recentres the orbit")
	rig.orbit_by(0.5)
	_settle(rig)
	_check(is_equal_approx(rig.orbit_yaw, 0.5) and _offset(rig).x > quarter_x + 1.0, "Quarter orbits from its own framing and holds the angle")
	settings.set_camera_view(SpringFollowCamera.VIEW_FIRST_PERSON)
	rig.orbit_by(1.0)
	_check(is_zero_approx(rig.orbit_yaw), "first person takes no orbit")
	settings.set_camera_view(SpringFollowCamera.VIEW_CHASE)

	# The default orbit bindings, sent as real device events, move no other action.
	var sent: Array[InputEvent] = []
	for action: StringName in [&"camera_orbit_right", &"camera_orbit_drag"]:
		for bound in InputMap.action_get_events(action):
			if bound is InputEventJoypadMotion or bound is InputEventMouseButton:
				var event := bound.duplicate() as InputEvent
				if event is InputEventMouseButton:
					(event as InputEventMouseButton).pressed = true
				sent.append(event)
				Input.parse_input_event(event)
	await process_frame
	_check(sent.size() == 2 and Input.get_axis(&"camera_orbit_left", &"camera_orbit_right") > 0.9 and Input.is_action_pressed(&"camera_orbit_drag"), "the right stick and the right mouse button drive the orbit")
	var others: Array[String] = []
	for action in InputMap.get_actions():
		if not String(action).begins_with("camera_orbit") and Input.is_action_pressed(action):
			others.append(String(action))
	_check(others.is_empty(), "orbit input reaches no other action: %s" % [others])
	for event in sent:
		if event is InputEventMouseButton:
			(event as InputEventMouseButton).pressed = false
		else:
			(event as InputEventJoypadMotion).axis_value = 0.0
		Input.parse_input_event(event)
	await process_frame
	board.queue_free()
	await process_frame

# On a real rider the camera reads the side from the simulation and stays
# above the water.
func _check_quarter_on_a_rider(settings: Node) -> void:
	settings.set_camera_view(SpringFollowCamera.VIEW_QUARTER)
	var player := WindSurfer.new()
	root.add_child(player)
	player.set_physics_process(false)
	player.wind_field.set_physics_process(false)
	var rig: SpringFollowCamera = player.get_node("SpringFollowCamera")
	await process_frame
	for side: float in [1.0, -1.0]:
		player.sim.rider_side = side
		_settle(rig)
		_check(player.to_local(rig.global_position).x * side > 3.0, "Quarter follows the rider's side %+d" % int(side))
	player.global_position.y -= 6.0
	_settle(rig)
	var sea: Dictionary = player.wind_field.waves.sample_at(rig.global_position, player.simulation_time)
	_check(rig.global_position.y >= float(sea.height) + 0.79, "Quarter stays above the water")
	settings.set_camera_view(SpringFollowCamera.VIEW_CHASE)
	player.queue_free()
	await process_frame

func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures += 1
		push_error("FAIL: " + message)
