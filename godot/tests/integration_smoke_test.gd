extends SceneTree

const CourseDirectorScript := preload("res://gameplay/course_director.gd")
const RecoveryFeedbackScript := preload("res://player/recovery_feedback.gd")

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
	if not _require(game.get_node_or_null("GameHUD") is GameHUD, "HUD is composed"):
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
	if not _require(game.get_tree().get_nodes_in_group("blender_authored_art").size() >= 70, "authored hero and batched environment art are composed"):
		return
	if not _require(game.find_child("BoardSpray", true, false) is GPUParticles3D, "board wake and spray VFX are composed"):
		return
	if not _require(_telemetry_packets > 0, "player publishes live telemetry"):
		return
	if not _require(float(_last_telemetry.get("wind_speed_mps", 0.0)) > 0.0, "telemetry includes sampled wind"):
		return

	var player := game.get_node("WindSurfer") as WindSurfer
	var world := game.get_node("World") as WorldBuilder
	var batch_stats: Dictionary = world.get_prop_batch_stats()
	if not _require(int(batch_stats.get("logical_instances", 0)) == 67 and int(batch_stats.get("draw_batches", 999)) < 100, "repeated props use bounded spatial MultiMesh batches"):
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
	var original_realism: int = int(settings.sailing_realism)
	settings.set_art_style(int(settings.art_style) + 1)
	settings.set_graphics_quality(int(settings.graphics_quality) + 1)
	if not _require(int(settings.sailing_realism) == original_realism, "visual settings stay independent of physics realism"):
		return
	var rider_torso := player.find_child("RiderTorso", true, false) as MeshInstance3D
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

	print("PASS integration_smoke_test: %d telemetry packets" % _telemetry_packets)
	game.queue_free()
	await process_frame
	quit(0)

func _on_telemetry(data: Dictionary) -> void:
	_telemetry_packets += 1
	_last_telemetry = data

func _require(condition: bool, message: String) -> bool:
	if condition:
		return true
	push_error("FAIL integration_smoke_test: " + message)
	quit(1)
	return false
