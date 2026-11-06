extends "res://tests/test_case.gd"

const SpringFollowCameraScript := preload("res://player/spring_follow_camera.gd")
const GameSettingsScript := preload("res://core/game_settings.gd")
const GameEventsScript := preload("res://core/game_events.gd")

var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var settings := root.get_node_or_null("GameSettings")
	if settings == null:
		settings = GameSettingsScript.new()
		settings.name = "GameSettings"
		root.add_child(settings)
	var events := root.get_node_or_null("GameEvents")
	if events == null:
		events = GameEventsScript.new()
		events.name = "GameEvents"
		root.add_child(events)
	var original: Dictionary = settings.snapshot()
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

	settings.set_reduced_motion(bool(original.reduced_motion))
	settings.set_camera_shake(bool(original.camera_shake))
	camera_rig.queue_free()
	target.queue_free()
	await process_frame
	if _failures == 0:
		print("PASS camera_polish_test")
	quit(_failures)

func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures += 1
		push_error("FAIL: " + message)
