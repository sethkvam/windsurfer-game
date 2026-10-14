extends "res://tests/test_case.gd"

const CourseDirectorScript := preload("res://gameplay/course_director.gd")
const RecoveryFeedbackScript := preload("res://player/recovery_feedback.gd")
const WeatherDirectorScript := preload("res://world/weather_director.gd")
const WeatherPresentationScript := preload("res://world/weather_presentation.gd")
const SimulatedWeatherProviderScript := preload("res://world/simulated_weather_provider.gd")
const MultiplayerHUDScript := preload("res://ui/multiplayer_hud.gd")
const NetworkGameplayBridgeScript := preload("res://network/network_gameplay_bridge.gd")
const TestTemp := preload("res://tests/test_temp.gd")

var _telemetry_packets := 0
var _last_telemetry: Dictionary = {}

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var events := root.get_node_or_null("GameEvents")
	if not _require(events != null, "GameEvents autoload exists"):
		return
	events.telemetry_updated.connect(_on_telemetry)

	var scene := load("res://main.tscn") as PackedScene
	if not _require(scene != null, "main scene loads"):
		return
	var game := scene.instantiate()
	root.add_child(game)

	for _index in 4:
		await physics_frame
		await process_frame

	if not _require(game.get_node_or_null("WindField") is WindField, "shared wind field is composed"):
		return
	if not _require(game.get_node_or_null("World") is WorldBuilder, "procedural world is composed"):
		return
	if not _require(game.get_node_or_null("WindSurfer") is WindSurfer, "playable windsurfer is composed"):
		return
	if not _require(game.get_node_or_null("CourseDirector") != null and game.get_node("CourseDirector").get_script() == CourseDirectorScript, "ordered time-trial course is composed"):
		return
	if not _require(game.get_node_or_null("StyleDirector") is StyleDirector, "style director is composed"):
		return
	var weather_director := game.get_node_or_null("WeatherDirector")
	if not _require(weather_director != null and weather_director.get_script() == WeatherDirectorScript, "presentation WeatherDirector is composed"):
		return
	var weather_presentation := game.get_node_or_null("WindSurfer/WeatherPresentation")
	if not _require(weather_presentation != null and weather_presentation.get_script() == WeatherPresentationScript, "player-local WeatherPresentation is composed"):
		return
	if not _require(weather_director.weather_snapshot() is Dictionary and weather_director.condition_snapshot() is Dictionary, "weather composition exposes bounded public snapshots"):
		return
	if not _require(weather_presentation.get_state() is Dictionary and game.find_child("WeatherRain", true, false) is GPUParticles3D, "weather composition exposes live rain presentation state"):
		return
	if not _require(game.get_node_or_null("GameHUD") is GameHUD, "HUD is composed"):
		return
	var multiplayer_hud := game.get_node_or_null("MultiplayerHUD")
	if not _require(multiplayer_hud != null and multiplayer_hud.get_script() == MultiplayerHUDScript, "explicit native multiplayer HUD is composed"):
		return
	var network_bridge := game.get_node_or_null("NetworkGameplayBridge")
	if not _require(network_bridge != null and network_bridge.get_script() == NetworkGameplayBridgeScript, "authoritative native networking bridge is composed"):
		return
	var multiplayer_session := network_bridge.get_node_or_null("MultiplayerSession")
	if not _require(multiplayer_session != null and str(multiplayer_session.call("get_status")) == "offline" and not bool(multiplayer_session.call("is_online")), "native multiplayer starts offline without opening a listener"):
		return
	if not _require(game.get_node_or_null("NetworkRiders") is Node3D, "remote-rider presentation root is composed"):
		return
	var activity_hud := game.get_node_or_null("ActivityHUD")
	var activity_director := game.get_node_or_null("ActivityDirector")
	if not _require(activity_hud != null and activity_director != null, "activity selection and lifecycle director are composed"):
		return
	if not _require(paused and (activity_hud.find_child("ActivitySelection", true, false) as Control).visible, "startup pauses at the activity selector"):
		return
	if not _require(activity_hud.find_child("Activity_freeride_Row", true, false) != null and activity_hud.find_child("Activity_warboard_Row", true, false) != null, "selector presents the activity catalog before connection setup"):
		return
	var profile_hud := game.get_node_or_null("ProfileHUD")
	var profile_director := game.get_node_or_null("ProfileDirector")
	if not _require(profile_hud != null and profile_director != null and int(profile_director.snapshot().schema_version) == 1, "recoverable local profile and progress HUD are composed"):
		return
	if not _require(activity_hud.find_child("OpenProgress", true, false) is Button, "activity selector exposes local progress and challenges"):
		return
	var input_remap_hud := game.get_node_or_null("InputRemapHUD")
	var input_director := game.get_node_or_null("InputDirector")
	if not _require(input_remap_hud != null and input_director != null and int(input_director.snapshot().schema_version) == 1, "schema-v1 input remapping and its presentation HUD are composed"):
		return
	if not _require(game.get_node("GameHUD").find_child("OpenInputRemapping", true, false) is Button, "settings expose input remapping and analog dead zones"):
		return
	if not _require(game.get_node_or_null("PlaytestDirector") != null and activity_hud.find_child("StartPlaytest", true, false) is Button, "anonymous local first-session evidence recording is composed"):
		return
	if not _require(not bool(root.get_node("GameSettings").instrumented_hud) and not game.get_node("GameHUD").find_child("TelemetryWind", true, false).visible, "startup uses the focused HUD with advanced telemetry disabled"):
		return
	activity_director.start_first_ride()
	var tutorial_start := Time.get_ticks_msec()
	activity_director.controller.tick(tutorial_start + 4000)
	await process_frame
	if not _require(bool(game.get_node("CourseDirector").activity_enabled) and bool(game.get_node("WindSurfer").freestyle_enabled) and (game.get_node("GameHUD").find_child("CoursePanel", true, false) as Control).visible and (game.get_node("GameHUD").find_child("CourseTitle", true, false) as Label).text.contains("GATE PRACTICE"), "first ride makes both its clearly labeled gate and trick objectives playable"):
		return
	activity_director.call("_on_exit_requested")
	if not _require(_has_gamepad_binding("steer_left") and _has_gamepad_binding("sail_in") and _has_gamepad_binding("jump") and _has_gamepad_binding("combat_fire"), "sailing, trim, tricks, and combat ship with gamepad bindings"):
		return
	var activity_now := Time.get_ticks_msec()
	activity_director.controller.select("freeride")
	activity_director.controller.start_selected("solo", activity_now)
	if not _require(paused and str(activity_director.snapshot().phase) == "countdown", "selected activity owns a paused countdown"):
		return
	activity_director.controller.tick(activity_now + 3000)
	for _index in 2:
		await physics_frame
		await process_frame
	if not _require(not paused and str(activity_director.snapshot().phase) == "play", "countdown enters playable Freeride"):
		return
	if not _require(not (game.get_node("GameHUD").find_child("StyleChip", true, false) as Control).visible, "focused play HUD does not overlap the activity strip with a duplicate style chip"):
		return
	if not _require(bool(game.get_node("WindSurfer").freestyle_enabled) and not bool(game.get_node("CourseDirector").activity_enabled), "only Freeride rules are active for the selected activity"):
		return
	if not _require(game.get_node_or_null("AudioDirector") is AudioDirector, "audio director is composed"):
		return
	var recovery_feedback := game.find_child("RecoveryFeedback", true, false)
	if not _require(recovery_feedback != null and recovery_feedback.get_script() == RecoveryFeedbackScript, "recovery water-contact feedback is composed"):
		return
	if not _require(game.find_child("ActiveGateBeacon", true, false) is Node3D, "active-gate world guidance is composed"):
		return
	if not _require(game.get_tree().get_nodes_in_group("grind_rail").size() == 7, "four authored freestyle lines expose seven grind segments"):
		return
	if not _require(game.get_tree().get_nodes_in_group("blender_authored_art").size() >= 40, "authored hero and batched environment art are composed (%d)" % game.get_tree().get_nodes_in_group("blender_authored_art").size()):
		return
	if not _require(game.find_child("BoardSpray", true, false) is GPUParticles3D, "board wake and spray VFX are composed"):
		return
	if not _require(_telemetry_packets > 0, "player publishes live telemetry"):
		return
	if not _require(float(_last_telemetry.get("true_wind_mps", 0.0)) > 0.0, "telemetry includes sampled wind"):
		return
	if not _require(
		is_equal_approx(float(_last_telemetry.get("speed_knots", 0.0)), float(_last_telemetry.get("speed_mps", 0.0)) * 1.943844)
		and is_equal_approx(float(_last_telemetry.get("true_wind_knots", 0.0)), float(_last_telemetry.get("true_wind_mps", 0.0)) * 1.943844)
		and is_equal_approx(float(_last_telemetry.get("apparent_wind_knots", 0.0)), float(_last_telemetry.get("apparent_wind_mps", 0.0)) * 1.943844),
		"live telemetry carries GameEvents-derived canonical units"
	):
		return
	var player := game.get_node("WindSurfer") as WindSurfer
	var world := game.get_node("World") as WorldBuilder
	var batch_stats: Dictionary = world.get_prop_batch_stats()
	if not _require(int(batch_stats.get("logical_instances", 0)) == 74 and int(batch_stats.get("draw_batches", 999)) < 100, "repeated props use bounded spatial MultiMesh batches"):
		return
	if not _require(player.get_sail_surface_material() is ShaderMaterial, "live wind-reactive sail material is composed"):
		return
	var hud := game.get_node("GameHUD") as GameHUD
	if not _require(hud.find_child("CoursePanel", true, false) is PanelContainer, "goal-first course HUD is composed"):
		return
	if not _require(hud.find_child("TrickPanel", true, false) is PanelContainer and hud.find_child("RiderLab", true, false) is PanelContainer, "freestyle HUD and Rider Lab are composed"):
		return
	if not _require(player.trick_controller != null, "deterministic trick and grind controller is composed"):
		return
	var simulation_time_before_settings := player.simulation_time
	hud.call("_set_settings_visible", true)
	if not _require(paused, "opening settings pauses the scene tree"):
		return
	for _index in 3:
		await physics_frame
		await process_frame
	if not _require(is_equal_approx(player.simulation_time, simulation_time_before_settings), "settings freeze sailing simulation"):
		return
	hud.call("_set_settings_visible", false)
	if not _require(not paused, "closing settings resumes the scene tree"):
		return
	hud.call("_set_customization_visible", true)
	if not _require(paused and hud.find_child("RiderLab", true, false).visible, "Rider Lab pauses sailing while the live loadout is edited"):
		return
	hud.call("_set_customization_visible", false)
	if not _require(not paused, "closing Rider Lab resumes sailing"):
		return

	var settings := root.get_node("GameSettings")
	var original_realism: int = int(settings.kit.sailing_realism)
	settings.set_art_style(0)
	await process_frame
	var board_shell := player.find_child("Board", true, false) as MeshInstance3D
	var rider_torso := player.find_child("RiderBody", true, false) as MeshInstance3D
	var coastal_board_material := _surface_material(board_shell)
	var coastal_rider_material := _garment_material(rider_torso, "RiderImpactVest")
	var coastal_sail_material := player.get_sail_surface_material()
	var board_maps: Dictionary = preload("res://player/board_surface_material.gd").SHELL_GRAPHICS_MAPS
	var rider_maps: Dictionary = preload("res://player/rider_customization.gd").RIDER_DETAIL_MAPS
	if not _require(coastal_board_material.albedo_texture != null and coastal_board_material.albedo_texture.resource_path == board_maps.basecolor and coastal_board_material.detail_enabled, "live board shell carries the baked deck and bottom graphics"):
		return
	if not _require(coastal_rider_material.normal_texture != null and coastal_rider_material.normal_texture.resource_path == rider_maps.normal, "live rider carries the baked clothing detail"):
		return
	if not _require(_sail_pack_is_complete(coastal_sail_material, "coastal_ink", "standard", 1024), "reactive sail owns the complete Coastal Ink Standard texture pack"):
		return
	var coastal_board_texture := coastal_board_material.albedo_texture
	var coastal_rider_normal := coastal_rider_material.normal_texture
	var coastal_sail_texture := coastal_sail_material.get_shader_parameter("basecolor_texture") as Texture2D
	settings.set_art_style(int(settings.art_style) + 1)
	settings.set_graphics_quality(int(settings.graphics_quality) + 1)
	await process_frame
	if not _require(int(settings.kit.sailing_realism) == original_realism, "visual settings stay independent of physics realism"):
		return
	var natural_board_material := _surface_material(board_shell)
	var natural_rider_material := _garment_material(rider_torso, "RiderImpactVest")
	var natural_sail_material := player.get_sail_surface_material()
	if not _require(_sail_pack_is_complete(natural_sail_material, "natural_realism", "high", 2048), "High installs the complete Natural Realism sail pack"):
		return
	if not _require(
		coastal_board_texture == natural_board_material.albedo_texture
		and coastal_rider_normal == natural_rider_material.normal_texture
		and coastal_sail_texture != natural_sail_material.get_shader_parameter("basecolor_texture"),
		"baked hero art is shared across styles and tiers while the sail pack follows the style"
	):
		return
	var rider_helmet := player.find_child("RiderHelmet", true, false) as MeshInstance3D
	settings.set_outfit_style(3)
	settings.set_helmet_style(1)
	await process_frame
	var torso_material := rider_torso.get_surface_override_material(0) as StandardMaterial3D if rider_torso != null else null
	var helmet_material := rider_helmet.get_surface_override_material(0) as StandardMaterial3D if rider_helmet != null else null
	if not _require(torso_material != null and helmet_material != null and rider_helmet.visible, "Rider Lab styles the authored clothing and visible helmet"):
		return
	if not _require(helmet_material.albedo_color.g > helmet_material.albedo_color.r, "Aqua helmet selection reaches the authored hero"):
		return
	settings.set_helmet_style(3)
	await process_frame
	if not _require(not rider_helmet.visible, "No helmet hides the authored helmet only"):
		return
	settings.set_helmet_style(1)
	await process_frame
	if not _require(rider_helmet.visible, "cycling helmet choices restores authored helmet visibility"):
		return

	# Use the real deterministic provider through WeatherDirector's public seam.
	# Persistence is disabled so this smoke remains isolated from user equipment.
	weather_director.configure(17411, "", false)
	weather_director.reset_new_equipment()
	var live_telemetry := _last_telemetry.duplicate(true)
	events.publish_telemetry({"speed_mps": 0.0})
	weather_director._physics_process(60.0)
	var idle_condition: Dictionary = weather_director.condition_snapshot()
	weather_director.reset_new_equipment()
	events.publish_telemetry({"speed_mps": 0.0, "grinding": true})
	weather_director._physics_process(60.0)
	var active_condition: Dictionary = weather_director.condition_snapshot()
	if not _require(float(active_condition.abrasion) > float(idle_condition.abrasion), "canonical weather activity changes public equipment condition through the composed runtime"):
		return
	events.publish_telemetry(live_telemetry)
	weather_director.reset_new_equipment()
	await process_frame
	var clear_rain: Dictionary = weather_presentation.get_state()
	var clear_condition: Dictionary = weather_director.condition_snapshot()
	var clear_wind_speed := float(_last_telemetry.get("base_wind_mps", 0.0))
	var clear_board_material := _surface_material(board_shell)
	var clear_rider_material := _garment_material(rider_torso, "RiderImpactVest")
	var clear_board_color := clear_board_material.albedo_color
	var clear_board_roughness := clear_board_material.roughness
	var clear_rider_color := clear_rider_material.albedo_color
	var clear_sail_condition: Vector4 = player.get_sail_surface_material().get_shader_parameter("equipment_condition")
	var rainy_provider := SimulatedWeatherProviderScript.new()
	rainy_provider.configure(17411, 320.0)
	weather_director.set_provider(rainy_provider)
	await create_timer(0.75).timeout
	await process_frame
	var rainy_weather: Dictionary = weather_director.weather_snapshot()
	var rainy_condition: Dictionary = weather_director.condition_snapshot()
	var rainy_rain: Dictionary = weather_presentation.get_state()
	var rainy_board_material := _surface_material(board_shell)
	var rainy_rider_material := _garment_material(rider_torso, "RiderImpactVest")
	var rainy_sail_condition: Vector4 = player.get_sail_surface_material().get_shader_parameter("equipment_condition")
	var rainy_wind_speed := float(_last_telemetry.get("base_wind_mps", 0.0))
	if not _require(
		float(rainy_weather.precipitation) > 0.7
		and float(rainy_rain.precipitation) > float(clear_rain.precipitation)
		and bool(rainy_rain.emitting)
		and int(rainy_rain.amount) > int(clear_rain.amount),
		"live rainy weather increases and emits quality-aware player-local rain"
	):
		return
	if not _require(float(rainy_condition.wetness) > float(clear_condition.wetness), "live weather advances persistent equipment wetness"):
		return
	if not _require(rainy_wind_speed > clear_wind_speed, "the same rainy macro-weather update smoothly reaches live sailing wind"):
		return
	if not _require(
		not rainy_board_material.albedo_color.is_equal_approx(clear_board_color)
		and not is_equal_approx(rainy_board_material.roughness, clear_board_roughness)
		and not rainy_rider_material.albedo_color.is_equal_approx(clear_rider_color)
		and rainy_sail_condition.x > clear_sail_condition.x,
		"condition updates reach live board, rider equipment, and reactive sail materials"
	):
		return
	if not _require(int(settings.kit.sailing_realism) == original_realism, "weather and equipment condition never change the selected sailing realism mode"):
		return

	# Animation Lab "Play freely": an ordinary launch keeps the runtime profile;
	# a draft path applies to this launch's local rider only.
	var player_stance: RiderStance = (game.get_node("WindSurfer") as WindSurfer).sim.stance
	if not _require(player_stance.animation_tuning.resource_path == "res://player/rider_animation_defaults.tres" and str(game.draft_animation_profile).is_empty(), "an ordinary launch uses the runtime animation profile"):
		return
	var draft := (player_stance.animation_tuning as RiderAnimationTuning).duplicate(true) as RiderAnimationTuning
	draft.trick_response = 7.5
	var draft_path := TestTemp.path("windfall-draft-%d.tres" % OS.get_process_id())
	if not _require(ResourceSaver.save(draft, draft_path) == OK, "a draft animation profile saves"):
		return
	game.apply_draft_animation_profile(PackedStringArray(["--animation-profile=" + draft_path]))
	DirAccess.remove_absolute(draft_path)
	if not _require(is_equal_approx(player_stance.animation_tuning.trick_response, 7.5) and game.draft_animation_profile == draft_path and game.has_node("DraftAnimationBadge"), "a draft animation profile drives the local rider and is labelled"):
		return
	if not _require(not is_equal_approx(preload("res://player/rider_animation_defaults.tres").trick_response, 7.5), "playing a draft leaves the runtime profile unchanged"):
		return

	print("PASS integration_smoke_test: %d telemetry packets" % _telemetry_packets)
	game.queue_free()
	await process_frame
	quit(0)

func _on_telemetry(data: Dictionary) -> void:
	_telemetry_packets += 1
	_last_telemetry = data

func _has_gamepad_binding(action_id: String) -> bool:
	for event in InputMap.action_get_events(action_id):
		if event is InputEventJoypadButton or event is InputEventJoypadMotion:
			return true
	return false

## The skinned rider is one multi-surface mesh; pick a garment surface by its
## imported material, since skin deliberately ignores equipment condition.
func _garment_material(mesh_instance: MeshInstance3D, garment: String) -> StandardMaterial3D:
	if mesh_instance == null or mesh_instance.mesh == null:
		return null
	for surface_index in mesh_instance.mesh.get_surface_count():
		var source := mesh_instance.mesh.surface_get_material(surface_index)
		if source != null and source.resource_name == garment:
			return mesh_instance.get_surface_override_material(surface_index) as StandardMaterial3D
	return _surface_material(mesh_instance)

func _surface_material(mesh_instance: MeshInstance3D) -> StandardMaterial3D:
	if mesh_instance == null or mesh_instance.mesh == null or mesh_instance.mesh.get_surface_count() == 0:
		return null
	var material := mesh_instance.get_surface_override_material(0)
	if material == null:
		material = mesh_instance.material_override
	return material as StandardMaterial3D

func _sail_pack_is_complete(
	material: ShaderMaterial,
	style_slug: String,
	tier: String,
	expected_resolution: int
) -> bool:
	if material == null:
		return false
	for map_name in ["basecolor", "normal", "orm", "customization", "condition"]:
		if not bool(material.get_shader_parameter("has_%s_texture" % map_name)):
			return false
		var texture := material.get_shader_parameter("%s_texture" % map_name) as Texture2D
		var tier_prefix := "" if tier == "standard" else "high/"
		var expected_path := "res://assets/textures/models/%s%s/hero_sail_%s.png" % [tier_prefix, style_slug, map_name]
		if texture == null or texture.resource_path != expected_path or texture.get_width() != expected_resolution or texture.get_height() != expected_resolution:
			return false
	return true

func _require(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("FAIL integration_smoke_test: " + message)
	quit(1)
	return false
