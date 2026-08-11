extends SceneTree

var failures: Array[String] = []
var telemetry_count := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var settings := root.get_node_or_null("GameSettings")
	if settings == null:
		settings = preload("res://core/game_settings.gd").new()
		settings.name = "GameSettings"
		root.add_child(settings)
	var events := root.get_node_or_null("GameEvents")
	if events == null:
		events = preload("res://core/game_events.gd").new()
		events.name = "GameEvents"
		root.add_child(events)
	var field := WindField.new()
	field.name = "TestWindField"
	root.add_child(field)
	var surfer := WindSurfer.new()
	surfer.name = "WindSurferUnderTest"
	surfer.configure(field)
	surfer.position = GameConfig.START_POSITION
	root.add_child(surfer)
	events.telemetry_updated.connect(_on_telemetry)
	await process_frame
	await physics_frame
	await physics_frame
	# Script-mode SceneTree runs do not always schedule Node physics callbacks.
	surfer._physics_process(1.0 / GameConfig.PHYSICS_HZ)

	_expect(surfer.wind_field == field, "configure must retain the supplied WindField")
	_expect(surfer.find_child("BoardCollision", true, false) is CollisionShape3D, "player needs a board collision shape")
	_expect(surfer.uses_authored_visuals(), "Blender-authored hero should load when its GLB is present")
	_expect(surfer.find_child("AuthoredWindsurferHero", true, false) is Node3D, "authored hero root is missing")
	_expect(surfer.find_child("Board", true, false) is MeshInstance3D, "board visual is missing")
	_expect(surfer.find_child("RiderHead", true, false) is MeshInstance3D, "rider visual is missing")
	_expect(surfer.find_child("SailCanopy", true, false) is MeshInstance3D, "sail visual is missing")
	var sail_material := surfer.get_sail_surface_material()
	_expect(sail_material is ShaderMaterial, "wind-reactive sail material is missing")
	_expect(float(sail_material.get_shader_parameter("wind_pressure")) > 0.0, "live apparent wind drives visual sail pressure")
	_expect(surfer.find_child("BoardSpray", true, false) is GPUParticles3D, "speed-reactive board spray is missing")
	_expect(surfer.find_child("WakePort", true, false) is MeshInstance3D, "paired wake visual is missing")
	_expect(surfer.find_child("ChaseCamera", true, false) is Camera3D, "spring follow camera is missing")
	_expect(telemetry_count > 0, "player must publish telemetry during physics updates")
	settings.call("set_sailing_realism", 0)
	var accessible: Dictionary = surfer._get_sailing_tuning()
	settings.call("set_sailing_realism", 2)
	var simulation: Dictionary = surfer._get_sailing_tuning()
	_expect(float(accessible.auto_trim) > float(simulation.auto_trim), "Accessible mode must add meaningful trim assistance")
	_expect(float(accessible.stability_assist) > float(simulation.stability_assist), "Accessible mode must add meaningful stability assistance")
	settings.call("set_sailing_realism", 1)
	settings.call("set_reduced_motion", true)
	_expect(float(sail_material.get_shader_parameter("motion_scale")) < 0.3, "reduced motion limits sail deformation")
	settings.call("set_reduced_motion", false)

	surfer.velocity = Vector3(5.0, 2.0, -8.0)
	surfer.boost_charge = 0.2
	surfer.reset_to_spawn()
	_expect(surfer.velocity.is_zero_approx(), "reset must clear velocity")
	_expect(is_equal_approx(surfer.boost_charge, 1.0), "reset must restore boost")

	if failures.is_empty():
		print("PASS test_wind_surfer: authored hero, VFX, camera, telemetry and reset")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)

func _on_telemetry(data: Dictionary) -> void:
	telemetry_count += 1
	_expect(data.has("speed_knots"), "telemetry must include board speed")
	_expect(data.has("apparent_wind_mps"), "telemetry must include apparent wind")
	_expect(data.has("planing_factor"), "telemetry must include planing state")
	_expect(data.has("heel_degrees"), "telemetry must include heel")

func _expect(condition: bool, message: String) -> void:
	if not condition and not failures.has(message):
		failures.append(message)
