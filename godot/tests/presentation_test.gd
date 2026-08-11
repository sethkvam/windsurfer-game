extends SceneTree

const StyleDirectorScript := preload("res://styles/style_director.gd")
const GameHUDScript := preload("res://ui/game_hud.gd")
const AudioDirectorScript := preload("res://audio/audio_director.gd")
const SailSurfaceMaterialScript := preload("res://player/sail_surface_material.gd")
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
	var world := Node3D.new()
	world.name = "PresentationTestWorld"
	root.add_child(world)
	var water := MeshInstance3D.new()
	water.name = "LagoonFloor"
	water.set_meta("style_role", "water")
	water.mesh = PlaneMesh.new()
	world.add_child(water)
	var animated_water := MeshInstance3D.new()
	animated_water.name = "AnimatedWater"
	animated_water.add_to_group("style_water")
	animated_water.set_meta("style_role", "water")
	var animated_plane := PlaneMesh.new()
	var water_shader := Shader.new()
	water_shader.code = "shader_type spatial; uniform vec3 shallow_color : source_color; uniform vec3 deep_color : source_color; uniform float wave_height; void vertex(){ VERTEX.y += sin(VERTEX.x) * wave_height; } void fragment(){ ALBEDO = mix(deep_color, shallow_color, 0.5); }"
	var animated_material := ShaderMaterial.new()
	animated_material.shader = water_shader
	animated_plane.material = animated_material
	animated_water.mesh = animated_plane
	world.add_child(animated_water)
	var sail := MeshInstance3D.new()
	sail.name = "MainSail"
	sail.mesh = PlaneMesh.new()
	world.add_child(sail)
	var reactive_sail := MeshInstance3D.new()
	reactive_sail.name = "ReactiveSailCanopy"
	reactive_sail.mesh = PlaneMesh.new()
	reactive_sail.set_meta("style_role", "sail")
	reactive_sail.set_meta("wind_deformed_sail", true)
	var reactive_sail_material := SailSurfaceMaterialScript.create(false)
	reactive_sail.material_override = reactive_sail_material
	world.add_child(reactive_sail)
	var wind_particles := GPUParticles3D.new()
	wind_particles.name = "WindStreaks"
	wind_particles.amount = 8
	world.add_child(wind_particles)
	var wind_multimesh := MultiMeshInstance3D.new()
	wind_multimesh.name = "SpatialWindStreaks"
	wind_multimesh.add_to_group("style_wind")
	wind_multimesh.set_meta("style_role", "wind")
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.instance_count = 110
	multimesh.mesh = BoxMesh.new()
	wind_multimesh.multimesh = multimesh
	world.add_child(wind_multimesh)

	var director := StyleDirectorScript.new()
	root.add_child(director)
	await process_frame
	settings.set_sailing_realism(GameSettingsScript.SailingRealism.SIMULATION)
	settings.set_art_style(GameSettingsScript.ArtStyle.COASTAL_INK)
	settings.set_graphics_quality(GameSettingsScript.GraphicsQuality.PERFORMANCE)
	director.apply_current_style(world)
	_check(water.material_override != null, "style assigns water material")
	_check(animated_water.material_override == null, "style preserves authored animated water shader")
	_check(animated_material.get_shader_parameter("wave_height") != null, "style parameterizes animated water")
	_check(sail.material_overlay != null, "Coastal Ink assigns calligraphic outline")
	_check(reactive_sail.material_override == reactive_sail_material and reactive_sail.material_overlay != null, "style preserves reactive sail shader and outline")
	_check(wind_particles.amount == 28, "Performance uses the wind-streak budget")
	_check(wind_multimesh.material_override != null, "style colors MultiMesh wind cues")
	_check(multimesh.visible_instance_count == 28, "Performance budgets MultiMesh wind cues")
	_check(settings.sailing_realism == GameSettingsScript.SailingRealism.SIMULATION, "visual changes leave sailing realism untouched")
	var coastal_color: Color = (sail.material_override as StandardMaterial3D).albedo_color
	var reactive_coastal: Color = reactive_sail_material.get_shader_parameter("sail_color")

	settings.set_art_style(GameSettingsScript.ArtStyle.NATURAL_REALISM)
	var natural_color: Color = (sail.material_override as StandardMaterial3D).albedo_color
	var reactive_natural: Color = reactive_sail_material.get_shader_parameter("sail_color")
	_check(sail.material_overlay == null, "Natural Realism removes ink outline")
	_check(not coastal_color.is_equal_approx(natural_color), "Natural Realism differs from Coastal Ink")
	_check(not reactive_coastal.is_equal_approx(reactive_natural), "reactive sail follows the Natural Realism palette")

	settings.set_art_style(GameSettingsScript.ArtStyle.STORMGLASS)
	settings.set_graphics_quality(GameSettingsScript.GraphicsQuality.HIGH)
	_check(sail.material_overlay == null, "Stormglass removes ink outline")
	var storm_color: Color = (sail.material_override as StandardMaterial3D).albedo_color
	var reactive_storm: Color = reactive_sail_material.get_shader_parameter("sail_color")
	_check(not natural_color.is_equal_approx(storm_color), "all three art profiles are materially distinct")
	_check(not reactive_natural.is_equal_approx(reactive_storm), "reactive sail follows the Stormglass palette")
	_check(wind_particles.amount == 110, "High uses the wind-streak budget")
	_check(multimesh.visible_instance_count == 110, "High restores MultiMesh wind cues")
	settings.set_reduced_motion(true)
	_check(float(reactive_sail_material.get_shader_parameter("motion_scale")) < 0.3, "reduced motion reaches the reactive sail shader")
	settings.set_reduced_motion(false)

	var hud := GameHUDScript.new()
	root.add_child(hud)
	var audio := AudioDirectorScript.new()
	root.add_child(audio)
	await process_frame
	hud.configure(null, world, director)
	audio.configure(null, world)
	events.telemetry_updated.emit({
		"speed_mps": 9.0,
		"true_wind_mps": 12.0,
		"apparent_wind_mps": 15.0,
		"sail_trim": 0.64,
		"drive_force_n": 790.0,
		"heel_degrees": 14.0,
		"planing_ratio": 0.8,
		"point_of_sail": "close reach",
		"true_wind_vector": Vector3(1.0, 0.0, -1.0),
		"apparent_wind_vector": Vector3(0.3, 0.0, -1.0),
		"gust_factor": 0.78,
	})
	await process_frame
	_check(hud.get_node("SafeArea/TelemetryPanel") != null, "HUD builds responsive telemetry")
	var compass := hud.find_child("WindCompass", true, false) as WindCompass
	var wind_state_label := hud.find_child("WindStateLabel", true, false) as Label
	_check(compass != null and compass.true_wind.length() > 1.0, "wind compass preserves speed magnitude for animated scaling")
	_check(wind_state_label != null and "GUST" in wind_state_label.text and "FROM" in wind_state_label.text, "wind compass headline exposes gust, speed and source direction")
	events.telemetry_updated.emit({
		"speed_mps": 0.0,
		"true_wind_mps": 0.0,
		"apparent_wind_mps": 0.0,
		"true_wind_vector": Vector3.ZERO,
		"apparent_wind_vector": Vector3.ZERO,
		"gust_factor": 0.0,
	})
	await process_frame
	_check(compass != null and compass.is_calm(), "calm wind suppresses compass arrows")
	_check(wind_state_label != null and wind_state_label.text == "CALM  /  NO WIND", "calm wind is stated without a fake direction")
	var player_up_probe := WindCompass.new()
	root.add_child(player_up_probe)
	await process_frame
	player_up_probe.set_wind(Vector3(-10.0, 0.0, 0.0), Vector3(-12.0, 0.0, 0.0), PI * 0.5)
	var relative_forward := player_up_probe.to_player_view(Vector2.LEFT).normalized()
	var relative_north := player_up_probe.to_player_view(Vector2.UP).normalized()
	_check(relative_forward.is_equal_approx(Vector2.UP), "player heading remains fixed at the top of the compass")
	_check(relative_north.is_equal_approx(Vector2.RIGHT), "compass cardinals rotate relative to player POV")
	player_up_probe.queue_free()
	_check(audio.get_node("WindBed") != null, "audio director builds procedural loop")

	settings.set_art_style(int(original.art_style))
	settings.set_graphics_quality(int(original.graphics_quality))
	settings.set_sailing_realism(int(original.sailing_realism))
	settings.set_reduced_motion(bool(original.reduced_motion))
	audio.queue_free()
	hud.queue_free()
	director.queue_free()
	world.queue_free()
	await process_frame
	if _failures == 0:
		print("PASS presentation_test")
	quit(_failures)

func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures += 1
		push_error("FAIL: " + message)
