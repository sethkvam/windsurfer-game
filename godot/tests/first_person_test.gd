extends "res://tests/test_case.gd"

const TestTemp := preload("res://tests/test_temp.gd")
const RigBodyContactScript := preload("res://physics/rig_body_contact.gd")

var failures := 0
func _initialize() -> void:
	call_deferred("run")
func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func run() -> void:
	var settings := root.get_node("GameSettings")
	settings.set_camera_view(0)
	var player := WindSurfer.new()
	root.add_child(player)
	player.set_physics_process(false)
	player.wind_field.set_physics_process(false)
	var rig: SpringFollowCamera = player.get_node("SpringFollowCamera")
	var camera: Camera3D = rig.get_node("ChaseCamera")
	await process_frame
	# Dispatch actual remappable action events through the viewport input path.
	var toggle := InputEventAction.new()
	toggle.action = "toggle_camera"
	toggle.pressed = true
	Input.parse_input_event(toggle)
	await process_frame
	await process_frame
	check(settings.camera_view == 1 and rig.first_person_active, "camera action enters first person")
	check(camera.near <= 0.08 and not camera.get_cull_mask_value(20), "near rig remains visible while head interior is excluded")
	var head := player.presentation.find_child("RiderHead", true, false) as MeshInstance3D
	check(head.layers == (1 << 19) and head.visible, "head remains available to chase and other cameras")
	for heading in [0.0, 1.4, -2.7]:
		player.rotation.y = heading
		player.position = Vector3(30.0, 0.7, -20.0)
		player.contact.pitch = 0.25
		player.heel_angle = 0.4
		player.velocity = Vector3(5, 0, -8)
		rig._process(1.0)
		var eye := player.presentation.eye_position()
		check(Vector2(rig.global_position.x - eye.x, rig.global_position.z - eye.z).length() < 0.15, "eye stays attached through turns")
		check(absf(rig.global_basis.x.y) < 0.0001 and camera.fov <= 83.0, "first-person horizon and FOV remain stable")
	player.is_airborne = true
	rig._process(0.1)
	check(rig.first_person_active, "jump retains rider-eye view without following trick spins")
	player.is_airborne = false
	player.is_wiped_out = true
	rig._process(0.1)
	check(not rig.first_person_active and settings.camera_view == 1 and camera.get_cull_mask_value(20), "recovery uses chase while retaining the chosen view")
	player.is_wiped_out = false
	rig._process(0.1)
	check(rig.first_person_active, "recovery restores first person")
	settings.set_reduced_motion(true)
	root.get_node("GameEvents").water_impact.emit(8.0)
	rig._process(0.1)
	check(rig.current_impulse_magnitude == 0.0 and camera.position == Vector3.ZERO and rig.bank_degrees == 0.0, "reduced motion removes first-person impact and bank")
	var location := player.position
	player.reset_to_spawn()
	check(rig.global_position.distance_to(player.presentation.eye_position() + Vector3.UP * 0.30) < 0.15, "reset snaps first person to the new rider location and comfort height")
	# A respawn is shown through a paused countdown before the stance ticks.
	var eye_in_sail := player.sim.stance.sail.affine_inverse() * (player.presentation.transform.affine_inverse() * player.to_local(rig.global_position))
	var sail_min: Vector3 = RigBodyContactScript.SAIL_MIN
	var sail_max: Vector3 = RigBodyContactScript.SAIL_MAX
	check(eye_in_sail.x < sail_min.x or eye_in_sail.x > sail_max.x or eye_in_sail.z < sail_min.z or eye_in_sail.z > sail_max.z, "respawned rider eye starts outside the sail: %s" % eye_in_sail)
	settings.set_camera_view(0)
	rig._process(0.1)
	check(not rig.first_person_active and camera.position == Vector3.ZERO, "chase restores after first person")
	check(player.position != location, "camera reset test exercised a teleport")
	# A real local profile round trip carries both additions.
	var path := TestTemp.path("windfall-camera-profile-%d.json") % OS.get_process_id()
	var profile := PlayerProfile.new(path, false)
	profile.update_settings({"camera_view": 1, "sea_condition": 2})
	check(profile.save(), "camera settings save")
	var loaded := PlayerProfile.new(path, false)
	check(loaded.load() and loaded.snapshot().settings.camera_view == 1 and loaded.snapshot().settings.sea_condition == 2, "camera and swell persist together")
	DirAccess.remove_absolute(path)
	# Older input files get the new action without resetting a custom sail key.
	path = TestTemp.path("windfall-camera-bindings-%d.json") % OS.get_process_id()
	var bindings := preload("res://core/input_bindings.gd").new(path, false)
	var key := InputEventKey.new()
	key.physical_keycode = KEY_K
	check(bindings.apply_binding("sail_in", key), "fixture remaps a pre-existing action")
	bindings.save_bindings()
	var old: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	old.bindings.erase("toggle_camera")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(old))
	file.close()
	check(bindings.load_bindings(), "pre-camera input profile loads")
	check(bindings.primary_prompt("sail_in", "keyboard_mouse", "") == "K", "old custom keys survive camera action migration")
	check(not InputMap.action_get_events("toggle_camera").is_empty(), "new camera action receives defaults")
	DirAccess.remove_absolute(path)
	player.queue_free()
	await process_frame
	print("First person: failures=%d" % failures)
	if failures == 0:
		print("PASS first_person_test")
	quit(failures)
