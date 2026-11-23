extends "res://tests/test_case.gd"

const StyleDirectorScript := preload("res://styles/style_director.gd")
const GameHUDScript := preload("res://ui/game_hud.gd")
const AudioDirectorScript := preload("res://audio/audio_director.gd")
const SailSurfaceMaterialScript := preload("res://player/sail_surface_material.gd")
const GameSettingsScript := preload("res://core/game_settings.gd")
const GameEventsScript := preload("res://core/game_events.gd")
const Contract := preload("res://network/network_contract.gd")
const RemoteRiderScript := preload("res://network/remote_rider.gd")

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
	var board_shell := MeshInstance3D.new()
	board_shell.name = "BoardShell"
	var board_shell_mesh := BoxMesh.new()
	var authored_shell := StandardMaterial3D.new()
	authored_shell.resource_name = "BoardShell"
	authored_shell.albedo_color = Color("d7d2c5")
	authored_shell.roughness = 0.32
	board_shell_mesh.material = authored_shell
	board_shell.mesh = board_shell_mesh
	world.add_child(board_shell)
	var board_deck := MeshInstance3D.new()
	board_deck.name = "BoardDeckPad"
	var board_deck_mesh := BoxMesh.new()
	var authored_deck := StandardMaterial3D.new()
	authored_deck.resource_name = "BoardDeckGrip_EVA"
	authored_deck.albedo_color = Color("242a2d")
	authored_deck.roughness = 0.86
	board_deck_mesh.material = authored_deck
	board_deck.mesh = board_deck_mesh
	world.add_child(board_deck)
	var rider := Node3D.new()
	rider.name = "Rider"
	world.add_child(rider)
	var rider_torso := MeshInstance3D.new()
	rider_torso.name = "RiderTorso"
	var rider_torso_mesh := BoxMesh.new()
	var rider_torso_material := StandardMaterial3D.new()
	rider_torso_material.resource_name = "RiderWetsuit"
	rider_torso_material.albedo_color = Color("253b50")
	rider_torso_material.roughness = 0.57
	rider_torso_mesh.material = rider_torso_material
	rider_torso.mesh = rider_torso_mesh
	rider.add_child(rider_torso)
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
	# Course trim (buoys, gates) is styled from the same equipment condition.
	var buoy := MeshInstance3D.new()
	buoy.name = "CourseBuoyCheck"
	buoy.mesh = CylinderMesh.new()
	buoy.set_meta("style_role", "landmark")
	world.add_child(buoy)

	var director := StyleDirectorScript.new()
	root.add_child(director)
	await process_frame
	settings.set_kit(Kit.new(BoardTypes.DEFAULT_BOARD, Kit.DEFAULT_SAIL_SIZE, Kit.Realism.SIMULATION))
	settings.set_art_style(GameSettingsScript.ArtStyle.COASTAL_INK)
	settings.set_graphics_quality(GameSettingsScript.GraphicsQuality.PERFORMANCE)
	director.apply_current_style(world)
	_check(root.msaa_3d == Viewport.MSAA_DISABLED, "Performance avoids multisample cost")
	_check(water.material_override != null, "style assigns water material")
	_check(animated_water.material_override == null, "style preserves authored animated water shader")
	_check(animated_material.get_shader_parameter("shallow_color") != null, "style colors animated water")
	_check(sail.material_overlay != null, "Coastal Ink assigns calligraphic outline")
	var coastal_shell := board_shell.get_surface_override_material(0) as StandardMaterial3D
	var coastal_deck := board_deck.get_surface_override_material(0) as StandardMaterial3D
	_check(board_shell.material_override == null and coastal_shell != null, "style preserves authored board surfaces instead of flattening them")
	_check(coastal_shell.roughness < coastal_deck.roughness, "style retains distinct composite-shell and EVA finishes")
	_check(board_shell.material_overlay != null, "Coastal Ink outlines the detailed board")
	_check(reactive_sail.material_override == reactive_sail_material and reactive_sail.material_overlay == null, "style preserves reactive fabric without an inverted hull obscuring its back face")
	_check(wind_particles.amount == 28, "Performance uses the wind-streak budget")
	_check(wind_multimesh.material_override != null, "style colors MultiMesh wind cues")
	_check(multimesh.visible_instance_count == 28, "Performance budgets MultiMesh wind cues")
	_check(settings.kit.sailing_realism == Kit.Realism.SIMULATION, "visual changes leave sailing realism untouched")
	var coastal_color: Color = (sail.material_override as StandardMaterial3D).albedo_color
	var reactive_coastal: Color = reactive_sail_material.get_shader_parameter("sail_color")
	settings.set_master_volume(0.37)
	settings.set_camera_view(1)
	settings.set_camera_view(0)
	_check(board_shell.get_surface_override_material(0) == coastal_shell and sail.material_overlay != null, "volume and camera changes leave the styled scene as it is")
	var water_material_before_weather := water.material_override
	var board_material_before_weather := board_shell.get_surface_override_material(0)
	var dry_shell_color := coastal_shell.albedo_color
	var dry_sail_hardware_color := (sail.material_override as StandardMaterial3D).albedo_color
	var dry_rider := rider_torso.get_surface_override_material(0) as StandardMaterial3D
	var dry_rider_color := dry_rider.albedo_color
	var dry_buoy := buoy.material_override as StandardMaterial3D
	var dry_buoy_color := dry_buoy.albedo_color if dry_buoy != null else Color.BLACK
	director.call("apply_weather", {"precipitation": 0.82, "humidity": 0.94, "sunlight": 0.18}, {"wetness": 0.005})
	_check(
		water.material_override == water_material_before_weather
		and board_shell.get_surface_override_material(0) == board_material_before_weather
		and coastal_shell.albedo_color.is_equal_approx(dry_shell_color),
		"sub-threshold weather ticks leave materials untouched for integrated-GPU stability"
	)
	director.call("apply_weather", {"precipitation": 0.82, "humidity": 0.94, "sunlight": 0.18}, {"wetness": 0.20})
	_check(
		board_shell.get_surface_override_material(0) == board_material_before_weather
		and coastal_shell.albedo_color.get_luminance() < dry_shell_color.get_luminance()
		and (sail.material_override as StandardMaterial3D).albedo_color.get_luminance() < dry_sail_hardware_color.get_luminance()
		and rider_torso.get_surface_override_material(0) == dry_rider
		and dry_rider.albedo_color.get_luminance() < dry_rider_color.get_luminance(),
		"a visible condition step weathers the existing board, sail hardware and rider materials in place"
	)
	_check(
		dry_buoy != null and buoy.material_override == dry_buoy
		and dry_buoy.albedo_color.get_luminance() < dry_buoy_color.get_luminance(),
		"a visible condition step weathers course trim in place too"
	)

	settings.set_art_style(GameSettingsScript.ArtStyle.NATURAL_REALISM)
	var natural_color: Color = (sail.material_override as StandardMaterial3D).albedo_color
	var natural_board_color: Color = (board_shell.get_surface_override_material(0) as StandardMaterial3D).albedo_color
	var reactive_natural: Color = reactive_sail_material.get_shader_parameter("sail_color")
	_check(sail.material_overlay == null, "Natural Realism removes ink outline")
	_check(board_shell.material_overlay == null and not natural_board_color.is_equal_approx(dry_shell_color), "Natural Realism retints the authored board without an outline")
	_check(not coastal_color.is_equal_approx(natural_color), "Natural Realism differs from Coastal Ink")
	_check(not reactive_coastal.is_equal_approx(reactive_natural), "reactive sail follows the Natural Realism palette")

	settings.set_art_style(GameSettingsScript.ArtStyle.STORMGLASS)
	settings.set_graphics_quality(GameSettingsScript.GraphicsQuality.HIGH)
	_check(root.msaa_3d == Viewport.MSAA_4X and root.use_debanding, "High keeps fine board silhouettes crisp with 4x MSAA")
	# Hero gear uses shared baked maps at every tier; High still opts the
	# course and reef atlases into their 2x texture tier.
	var high_course: Dictionary = preload("res://styles/model_texture_library.gd").get_pack(2, "course_trim", 2)
	_check(str(high_course.get("effective_tier", "")) == "high", "High selects the optional 2x course texture tier")
	var high_board := board_shell.get_surface_override_material(0) as StandardMaterial3D
	_check(high_board != null and not high_board.detail_enabled, "High keeps analytic atlas art off hero board parts")
	_check(sail.material_overlay == null, "Stormglass removes ink outline")
	var storm_color: Color = (sail.material_override as StandardMaterial3D).albedo_color
	var reactive_storm: Color = reactive_sail_material.get_shader_parameter("sail_color")
	_check(natural_color.is_equal_approx(storm_color), "sail hardware keeps its authored finish instead of the livery tint")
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
	audio.configure(null, world)
	var tutorial_panel := hud.find_child("TutorialPanel", true, false) as PanelContainer
	var tutorial_instruction := hud.find_child("TutorialInstruction", true, false) as Label
	var tutorial_progress := hud.find_child("TutorialProgress", true, false) as ProgressBar
	var replay_tutorial := hud.find_child("ReplayTutorial", true, false) as Button
	_check(
		tutorial_panel != null and tutorial_panel.visible
		and hud.tutorial_snapshot().step_id == "accelerate",
		"interactive first-ride tutorial starts with an observed acceleration objective"
	)
	_check(replay_tutorial != null, "settings expose tutorial replay")
	(hud.find_child("TutorialTechnique", true, false) as Button).pressed.emit()
	_check(
		bool(hud.tutorial_snapshot().advanced)
		and "Advanced:" in (hud.find_child("TutorialDetail", true, false) as Label).text,
		"advanced tutorial technique is optional and explicitly revealable"
	)
	(hud.find_child("TutorialTechnique", true, false) as Button).pressed.emit()
	events.publish_telemetry({
		"speed_mps": 9.0,
		"speed_knots": 1.0,
		"true_wind_mps": 12.0,
		"true_wind_knots": 2.0,
		"apparent_wind_mps": 15.0,
		"apparent_wind_knots": 3.0,
		"sail_trim": 0.64,
		"sail_rotation_degrees": 38.0,
		"drive_force_n": 790.0,
		"yaw_moment_nm": 180.0,
		"heel_degrees": 14.0,
		"planing_ratio": 0.8,
		"point_of_sail": "close reach",
		"maneuver": "TREADING WATER — RECOVERING (R TO RESET)",
		"true_wind_vector": Vector3(1.0, 0.0, -1.0),
		"apparent_wind_vector": Vector3(0.3, 0.0, -1.0),
		"gust_factor": 0.78,
	})
	await process_frame
	var gauges := hud.get_node("SafeArea/TelemetryPanel")
	var compass_control := hud.find_child("WindCompass", true, false) as WindCompass
	_check(gauges != null, "HUD builds responsive telemetry")
	_check(
		(gauges.rows["speed"] as Control).visible
		and (gauges.rows["trim"] as Control).visible
		and (gauges.rows["point"] as Control).visible
		and (gauges.rows["maneuver"] as Control).visible,
		"focused HUD retains essential sailing and progress telemetry"
	)
	_check(
		not (gauges.rows["wind"] as Control).visible
		and not (gauges.rows["apparent"] as Control).visible
		and not (gauges.rows["drive"] as Control).visible
		and not (gauges.rows["heel"] as Control).visible
		and not (gauges.rows["flow"] as Control).visible,
		"focused HUD hides advanced sailing diagnostics by default"
	)
	_check(
		(gauges.values["speed"] as Label).text == "17.5 kn"
		and (gauges.values["wind"] as Label).text == "23.3 kn"
		and (gauges.values["apparent"] as Label).text == "29.2 kn",
		"HUD consumes GameEvents-derived canonical knot values"
	)
	var control_effect := hud.find_child("WindControlEffect", true, false) as Label
	_check(hud.find_child("WindControlMapTitle", true, false) is Label and hud.find_child("WindControlLegend", true, false) is Label, "HUD exposes a dedicated wind and control minimap")
	_check(
		(hud.find_child("WindControl_sail_out_Key", true, false) as Label).text == "W"
		and (hud.find_child("WindControl_sail_in_Key", true, false) as Label).text == "S"
		and (hud.find_child("WindControl_steer_left_Key", true, false) as Label).text == "A"
		and (hud.find_child("WindControl_steer_right_Key", true, false) as Label).text == "D",
		"control minimap shows the four embodied default bindings"
	)
	_check(
		(hud.find_child("WindControl_sail_out_Action", true, false) as Label).text.contains("AWAY")
		and (hud.find_child("WindControl_sail_in_Action", true, false) as Label).text.contains("TOWARD")
		and (hud.find_child("WindControl_steer_left_Action", true, false) as Label).text.contains("PIVOT"),
		"control minimap explains physical sail and board choices"
	)
	_check(control_effect.text.contains("790 N DRIVE") and control_effect.text.contains("TURNING LEFT"), "control minimap explains the live wind-to-sail result")
	for _frame in 180:
		if absf(rad_to_deg(compass_control.sail_rotation_radians) - 38.0) < 0.1 and absf(compass_control.yaw_moment_nm - 180.0) < 0.5:
			break
		await process_frame
	_check(absf(rad_to_deg(compass_control.sail_rotation_radians) - 38.0) < 0.1 and absf(compass_control.yaw_moment_nm - 180.0) < 0.5, "control minimap shows sail pose and physical yaw tendency")
	var instrumented_hud_button := hud.find_child("InstrumentedHud", true, false) as Button
	_check(
		instrumented_hud_button != null and "OFF" in instrumented_hud_button.text
		and not hud.is_instrumented_hud_enabled(),
		"settings expose the focused HUD default"
	)
	hud._toggle_instrumented_hud()
	await process_frame
	_check(
		hud.is_instrumented_hud_enabled()
		and bool(settings.instrumented_hud)
		and (gauges.rows["wind"] as Control).visible
		and (gauges.rows["apparent"] as Control).visible
		and (gauges.rows["drive"] as Control).visible
		and (gauges.rows["heel"] as Control).visible
		and (gauges.rows["flow"] as Control).visible
		and "ON" in instrumented_hud_button.text,
		"instrumented HUD setting reveals all sailing telemetry"
	)
	settings.set_instrumented_hud(false)
	var wind_bed := audio.get_node("WindBed") as AudioStreamPlayer
	var water_bed := audio.get_node("WaterBed") as AudioStreamPlayer
	_check(
		wind_bed.pitch_scale > 1.0 and water_bed.pitch_scale > 1.0
		and wind_bed.volume_db > -30.0 and water_bed.volume_db > -30.0,
		"canonical SI telemetry drives observable wind and water audio"
	)
	var telemetry_panel := hud.get_node("SafeArea/TelemetryPanel") as PanelContainer
	var course_panel := hud.find_child("CoursePanel", true, false) as PanelContainer
	var course_objective := hud.find_child("CourseObjective", true, false) as Label
	var course_timer := hud.find_child("CourseTimer", true, false) as Label
	var master_volume := hud.find_child("MasterVolume", true, false) as HSlider
	var trick_panel := hud.find_child("TrickPanel", true, false) as PanelContainer
	var trick_label := hud.find_child("TrickLabel", true, false) as Label
	var flow_status := hud.find_child("FlowStatus", true, false) as Label
	var flow_meter := hud.find_child("FlowMeter", true, false) as ProgressBar
	var rider_lab := hud.find_child("RiderLab", true, false) as PanelContainer
	_check(course_panel != null and course_objective != null and course_timer != null, "HUD exposes a goal-first course readout")
	_check(trick_panel != null and trick_label != null and flow_status != null and flow_meter != null, "HUD exposes freestyle score, combo, and flow feedback")
	_check(rider_lab != null and not rider_lab.visible, "Rider Lab is available without obstructing sailing")
	_check(not telemetry_panel.get_global_rect().intersects(course_panel.get_global_rect()), "expanded recovery telemetry does not cover the course objective")
	events.course_updated.emit({
		"gate_count": 7,
		"next_gate": 3,
		"lap_number": 2,
		"lap_active": true,
		"elapsed_seconds": 42.35,
		"best_seconds": 81.20,
		"distance_to_next": 36.0,
		"objective": "Gate 3 / 7",
		"progress": 2.0 / 7.0,
	})
	await process_frame
	_check("GATE 3 / 7" in course_objective.text and "36 m" in course_objective.text, "course objective combines ordered progress and world distance")
	_check("00:42.35" in course_timer.text, "course timer formats deterministic lap time")
	events.gate_cleared.emit(3, 7, 42.35)
	await process_frame
	var toast := hud.find_child("EventToastLabel", true, false) as Label
	_check(toast != null and "GATE 3 / 7" in toast.text, "gate clear produces a redundant text confirmation")
	events.trick_state_updated.emit({
		"current_label": "rail transfer",
		"pending_score": 840,
		"total_score": 12000,
		"combo_count": 3,
		"flow": 0.72,
		"grinding": true,
		"grind_balance": -0.25,
	})
	await process_frame
	_check("RAIL TRANSFER" in trick_label.text and is_equal_approx(flow_meter.value, 72.0), "freestyle telemetry clearly distinguishes pending score and flow")
	_check((hud.find_child("GrindBalance", true, false) as ProgressBar).visible, "grind balance appears only while locked to a rail")
	events.trick_landed.emit("rail transfer", 840, 3, 12840)
	await process_frame
	_check("COMBO x3" in toast.text and "+840" in toast.text, "clean trick landings receive redundant score confirmation")
	events.trick_state_updated.emit({"flow": 1.0, "combo_count": 3, "total_score": 12840})
	await process_frame
	_check("F SIGNATURE" in flow_status.text, "full Flow gives a redundant actionable signature prompt")
	_check(master_volume != null, "settings expose a master-volume control")
	settings.set_camera_shake(false)
	settings.set_master_volume(0.55)
	settings.set_outfit_style(2)
	settings.set_board_livery(3)
	await process_frame
	var camera_button := hud.find_child("CameraImpactFeedback", true, false) as Button
	_check(camera_button != null and "OFF" in camera_button.text, "settings expose live camera-impact control")
	_check(master_volume != null and is_equal_approx(master_volume.value, 55.0), "master-volume setting is reflected without a signal loop")
	_check("Storm Tech" in (hud.find_child("Outfit", true, false) as Button).text and "Night Voltage" in (hud.find_child("BoardLivery", true, false) as Button).text, "Rider Lab reflects live clothing and equipment choices")
	var customized_torso := rider_torso.get_surface_override_material(0) as StandardMaterial3D
	_check(customized_torso != null and not customized_torso.albedo_color.is_equal_approx(rider_torso_material.albedo_color), "StyleDirector applies Rider Lab clothing to rider meshes")
	var customized_board := board_shell.get_surface_override_material(0) as StandardMaterial3D
	_check(customized_board != null and not customized_board.albedo_color.is_equal_approx(natural_board_color), "board livery remains integrated with per-surface PBR styling")
	var compass := hud.find_child("WindCompass", true, false) as WindCompass
	var wind_state_label := hud.find_child("WindStateLabel", true, false) as Label
	_check(compass != null and compass.true_wind.length() > 1.0, "wind compass preserves speed magnitude for animated scaling")
	_check(wind_state_label != null and "GUST" in wind_state_label.text and "FROM" in wind_state_label.text, "wind compass headline exposes gust, speed and source direction")
	events.publish_telemetry({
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
	_check(
		hud.tutorial_snapshot().step_id == "turn"
		and tutorial_instruction.text.length() > 0
		and tutorial_progress.value > 0.0,
		"tutorial advances from observed speed and trim changes instead of elapsed time"
	)
	events.publish_telemetry({
		"speed_mps": 2.5,
		"sail_trim": 0.0,
		"heading_degrees": 20.0,
	})
	events.maneuver_completed.emit("tack", "starboard")
	events.wipeout_started.emit("tutorial", 500.0)
	events.recovery_phase_changed.emit("treading")
	_check(hud.tutorial_snapshot().step_id == "recover", "tutorial waits for completed recovery after a wipeout")
	events.recovery_phase_changed.emit("riding")
	events.recovery_completed.emit()
	await process_frame
	_check(
		bool(hud.tutorial_snapshot().complete)
		and tutorial_progress.value == 100.0
		and tutorial_panel.visible,
		"cached gate and trick facts complete the ordered tutorial after recovery"
	)
	hud.skip_tutorial()
	_check(not tutorial_panel.visible, "completed tutorial can be dismissed")
	hud.restart_tutorial()
	_check(
		tutorial_panel.visible and hud.tutorial_snapshot().step_id == "accelerate",
		"tutorial can be restarted for replay"
	)
	var player_up_probe := WindCompass.new()
	root.add_child(player_up_probe)
	await process_frame
	player_up_probe.set_wind(Vector3(-10.0, 0.0, 0.0), Vector3(-12.0, 0.0, 0.0), PI * 0.5)
	var relative_forward := player_up_probe.to_player_view(Vector2.LEFT).normalized()
	var relative_north := player_up_probe.to_player_view(Vector2.UP).normalized()
	_check(relative_forward.is_equal_approx(Vector2.UP), "player heading remains fixed at the top of the compass")
	_check(relative_north.is_equal_approx(Vector2.RIGHT), "compass cardinals rotate relative to player POV")
	player_up_probe.queue_free()
	_check(audio.get_one_shot_stream("trick_land") != null and audio.get_one_shot_stream("grind_lock") != null and audio.get_one_shot_stream("signature") != null, "freestyle events use cached synthesized cues")
	_check_remote_rider(settings, world)

	settings.set_art_style(int(original.art_style))
	settings.set_graphics_quality(int(original.graphics_quality))
	settings.set_kit(Kit.from_dict(original))
	settings.set_reduced_motion(bool(original.reduced_motion))
	settings.set_camera_shake(bool(original.camera_shake))
	settings.set_high_readability(bool(original.high_readability))
	settings.set_instrumented_hud(bool(original.instrumented_hud))
	settings.set_master_volume(float(original.master_volume))
	settings.set_outfit_style(int(original.outfit_style))
	settings.set_helmet_style(int(original.helmet_style))
	settings.set_skin_tone(int(original.skin_tone))
	settings.set_board_livery(int(original.board_livery))
	settings.set_sail_livery(int(original.sail_livery))
	# Clear instance overrides before freeing the synthetic mesh resources. The
	# dummy renderer otherwise reports null-material teardown noise in headless CI.
	board_shell.set_surface_override_material(0, null)
	board_deck.set_surface_override_material(0, null)
	rider_torso.set_surface_override_material(0, null)
	audio.queue_free()
	hud.queue_free()
	director.queue_free()
	world.queue_free()
	await process_frame
	if _failures == 0:
		print("PASS presentation_test")
	quit(_failures)

## A remote rider joining a Coastal Ink scene is styled at once and never wears
## the local player's Rider Lab choices; its hydrofoil keeps its own finish and
## takes the rig's outline.
func _check_remote_rider(settings: Node, world: Node3D) -> void:
	settings.set_art_style(GameSettingsScript.ArtStyle.COASTAL_INK)
	var remote := RemoteRiderScript.new()
	world.add_child(remote)
	var player := Contract.make_player("7", "Mira", "violet", false, Vector3.ZERO)
	remote.apply_player_snapshot(player)
	var board := remote.find_child("Board", true, false) as MeshInstance3D
	var body := remote.find_child("RiderBody", true, false) as MeshInstance3D
	var helmet := remote.find_child("RiderHelmet", true, false) as MeshInstance3D
	_check(board.get_surface_override_material(0) != null and board.material_overlay != null, "a remote rider joining a Coastal Ink scene is styled and outlined at once")
	var joined := [_shown_color(board), _shown_color(body), _shown_color(helmet)]
	settings.set_outfit_style(1)
	settings.set_skin_tone(3)
	settings.set_helmet_style(3)
	settings.set_board_livery(1)
	_check(helmet.visible and _shown_color(body).is_equal_approx(joined[1]) and _shown_color(helmet).is_equal_approx(joined[2]), "a remote rider keeps its own outfit, skin and helmet through Rider Lab changes")
	_check(_shown_color(board).is_equal_approx(joined[0]), "a remote rider's board keeps its look when the local board livery changes")

	player.kit.board_type = BoardTypes.FOIL
	remote.apply_player_snapshot(player)
	var foil_parts := remote.find_child("FoilAssembly", true, false).get_children()
	var foil_materials := foil_parts.map(func(part: MeshInstance3D) -> Material: return part.material_override)
	var outlined := func() -> bool: return foil_parts.all(func(part: MeshInstance3D) -> bool: return part.material_overlay != null)
	_check(outlined.call(), "a new hydrofoil takes Coastal Ink's outline")
	settings.set_graphics_quality(GameSettingsScript.GraphicsQuality.BALANCED)
	_check(
		foil_parts.map(func(part: MeshInstance3D) -> Material: return part.material_override) == foil_materials and outlined.call(),
		"the hydrofoil keeps its carbon and leading edge, outlined, through a restyle"
	)
	remote.free()

## The albedo surface 0 renders with.
func _shown_color(mesh_instance: MeshInstance3D) -> Color:
	var material := mesh_instance.material_override
	if material == null:
		material = mesh_instance.get_surface_override_material(0)
	if material == null:
		material = mesh_instance.mesh.surface_get_material(0)
	return (material as StandardMaterial3D).albedo_color

func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures += 1
		push_error("FAIL: " + message)
