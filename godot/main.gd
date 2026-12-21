extends Node3D

## Root scene node that wires the simulation, world, UI, audio, weather,
## networking, and profile directors together at startup.

const PhotoModeScript := preload("res://ui/photo_mode.gd")
const AudioTuningPanelScript := preload("res://ui/audio_tuning_panel.gd")
const FeedbackChatScript := preload("res://ui/feedback_chat.gd")

## Spatial wind and wave authority shared by physics and presentation.
var wind_field: WindField
## Procedural island, ocean, course, and landmark builder.
var world: WorldBuilder
## Local player windsurfer body and simulation host.
var player: WindSurfer
## Splash, foam, and audio cues for wipeout recovery.
var recovery_feedback: RecoveryFeedback
## Active race gate progression and lap timer director.
var course_director: CourseDirector
## Ghost lap recorder and playback director.
var ghost_director: GhostDirector
## Weather regime and equipment condition director.
var weather_director: WeatherDirector
## Visual rain, cloud, and atmosphere presenter attached to the rider.
var weather_presentation: WeatherPresentation
## Art direction, lighting, and graphics quality presenter.
var style_director: StyleDirector
## Primary riding HUD, settings menu, and Rider Lab overlay.
var hud: GameHUD
## Multiplayer room status, combat, and scoreboard overlay.
var multiplayer_hud: MultiplayerHUD
## Host and client networking bridge for multiplayer sessions.
var network_bridge: NetworkGameplayBridge
## Container node holding remote rider presentations.
var network_riders: Node3D
## Activity selection, countdown, and results overlay.
var activity_hud: ActivityHUD
## Lifecycle owner for solo and multiplayer activities.
var activity_director: ActivityDirector
## Progress, records, and challenges overlay.
var profile_hud: ProfileHUD
## Local player profile persistence and challenge tracker.
var profile_director: ProfileDirector
## Control remapping and analog deadzone overlay.
var input_remap_hud: InputRemapHUD
## Runtime controller for remappable input bindings.
var input_director: InputDirector
## First-session playtest milestone recorder.
var playtest_director: PlaytestDirector
## Adaptive audio engine for cues, music, and positional ambience.
var audio_director: AudioDirector
## Live playtest panel for auditioning and tuning audio mappings.
var audio_tuning_panel: CanvasLayer
## Controller rumble feedback director.
var haptics_director: HapticsDirector
## Offline free-camera photo mode controller.
var photo_mode: Node
## Chat with the coding agent, only in a game run from source.
var feedback_chat: CanvasLayer
## Path of the Animation Lab draft the local rider uses for this launch, if any.
var draft_animation_profile := ""

func _ready() -> void:
	name = "Windfall"
	var persist := DisplayServer.get_name() != "headless"

	wind_field = WindField.new()
	wind_field.name = "WindField"
	add_child(wind_field)

	world = WorldBuilder.new()
	add_child(world)
	world.configure(wind_field)
	# WorldBuilder gives itself a descriptive standalone name while building.
	# Reset the name so scene paths stay stable for tests and tooling.
	world.name = "World"

	var spawn := world.get_spawn_transform()
	player = WindSurfer.new()
	player.name = "WindSurfer"
	player.collision_layer = 2
	player.collision_mask = 1
	player.global_transform = spawn
	player.configure(wind_field)
	add_child(player)
	player.set_spawn_transform(spawn)
	apply_draft_animation_profile(OS.get_cmdline_user_args())

	recovery_feedback = RecoveryFeedback.new()
	recovery_feedback.name = "RecoveryFeedback"
	recovery_feedback.configure(func():
		var local: Vector3 = player.presentation.water_contact_position()
		var point := player.to_global(local)
		point.y = wind_field.waves.sample_at(point, wind_field.simulation_time_seconds).height
		return player.to_local(point))
	player.add_child(recovery_feedback)

	course_director = CourseDirector.new()
	course_director.name = "CourseDirector"
	course_director.configure(player, world.course)
	course_director.course_changed.connect(world.set_active_course)
	add_child(course_director)

	# Added after the course so it reads each tick's lap state once it settles.
	ghost_director = GhostDirector.new()
	ghost_director.name = "GhostDirector"
	ghost_director.configure(
		player,
		course_director,
		GhostDirector.save_path_for(world.course.id) if persist else ""
	)
	add_child(ghost_director)

	weather_director = WeatherDirector.new()
	weather_director.name = "WeatherDirector"
	# Headless runs (tests and smoke runs) leave the player's equipment save alone.
	weather_director.configure(WeatherDirector.DEFAULT_SEED, WeatherDirector.DEFAULT_SAVE_PATH, persist)
	add_child(weather_director)

	weather_presentation = WeatherPresentation.new()
	weather_presentation.name = "WeatherPresentation"
	player.add_child(weather_presentation)

	style_director = StyleDirector.new()
	style_director.name = "StyleDirector"
	add_child(style_director)
	style_director.configure_weather(weather_presentation)
	weather_director.bind_runtime(wind_field, Callable(style_director, "apply_weather"))
	# Applying at the root styles both the environment and the rider.
	style_director.apply_current_style(self)

	hud = GameHUD.new()
	hud.name = "GameHUD"
	add_child(hud)
	hud.bind_wind_map(player)

	network_riders = Node3D.new()
	network_riders.name = "NetworkRiders"
	add_child(network_riders)

	multiplayer_hud = MultiplayerHUD.new()
	multiplayer_hud.name = "MultiplayerHUD"
	add_child(multiplayer_hud)

	network_bridge = NetworkGameplayBridge.new()
	network_bridge.name = "NetworkGameplayBridge"
	add_child(network_bridge)
	network_bridge.configure(
		player,
		multiplayer_hud,
		network_riders,
		spawn.origin,
		course_director.get_checkpoint_route()
	)

	activity_hud = ActivityHUD.new()
	activity_hud.name = "ActivityHUD"
	add_child(activity_hud)

	activity_director = ActivityDirector.new()
	activity_director.name = "ActivityDirector"
	add_child(activity_director)
	activity_director.configure(
		player,
		course_director,
		hud,
		activity_hud,
		network_bridge
	)

	profile_hud = ProfileHUD.new()
	profile_hud.name = "ProfileHUD"
	add_child(profile_hud)

	profile_director = ProfileDirector.new()
	profile_director.name = "ProfileDirector"
	add_child(profile_director)
	profile_director.configure(
		profile_hud,
		activity_hud,
		course_director,
		"user://player_profile.json",
		persist
	)
	hud.set_profile_director(profile_director)
	hud.set_move_prompt_sources(player, profile_director)
	activity_director.set_profile_director(profile_director)

	input_remap_hud = InputRemapHUD.new()
	input_remap_hud.name = "InputRemapHUD"
	add_child(input_remap_hud)

	input_director = InputDirector.new()
	input_director.name = "InputDirector"
	add_child(input_director)
	input_director.configure(
		input_remap_hud,
		hud,
		"user://input_bindings.json",
		persist
	)

	playtest_director = PlaytestDirector.new()
	playtest_director.name = "PlaytestDirector"
	add_child(playtest_director)
	playtest_director.configure(
		activity_hud,
		activity_director,
		"user://playtests",
		persist
	)

	audio_director = AudioDirector.new()
	audio_director.name = "AudioDirector"
	add_child(audio_director)
	audio_director.configure(player, world)

	audio_tuning_panel = AudioTuningPanelScript.new()
	audio_tuning_panel.name = "AudioTuningPanel"
	add_child(audio_tuning_panel)
	audio_tuning_panel.configure(audio_director)

	haptics_director = HapticsDirector.new()
	haptics_director.name = "HapticsDirector"
	add_child(haptics_director)

	photo_mode = PhotoModeScript.new()
	photo_mode.name = "PhotoMode"
	add_child(photo_mode)
	var session_is_online := func() -> bool:
		return network_bridge.session != null and network_bridge.session.is_online()
	photo_mode.configure(player, session_is_online)
	# Online the host owns the clock, so Settings opens over the live game.
	var pause := get_node_or_null("/root/Pause")
	if pause != null:
		pause.configure(session_is_online)

	# Notes go to the checkout the game runs from, so an exported build has no
	# chat. In the Playtest Studio F1 belongs to the studio's own panel.
	if OS.has_feature("editor") and get_tree().current_scene == self:
		feedback_chat = FeedbackChatScript.new()
		feedback_chat.name = "FeedbackChat"
		add_child(feedback_chat)
		feedback_chat.configure(_feedback_state)

	var events := get_node_or_null("/root/GameEvents")
	if events != null:
		events.telemetry_updated.connect(_on_player_telemetry)

## Applies an Animation Lab draft profile passed via `-- --animation-profile=<path>`.
## The local rider uses the draft for this launch only without saving, and the
## window title and an on-screen badge label the active draft.
func apply_draft_animation_profile(arguments: PackedStringArray) -> void:
	for argument in arguments:
		if not argument.begins_with("--animation-profile="):
			continue
		var path := argument.trim_prefix("--animation-profile=")
		var draft := ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE) as RiderAnimationTuning
		if draft == null or not draft.is_valid():
			push_warning("Ignoring animation profile %s: it is missing or invalid" % path)
			return
		player.sim.stance.animation_tuning = draft
		draft_animation_profile = path
		get_window().title = "%s · draft animation %s" % [ProjectSettings.get_setting("application/config/name"), path.get_file()]
		var layer := CanvasLayer.new()
		layer.name = "DraftAnimationBadge"
		layer.layer = 100
		var badge := Label.new()
		badge.text = "DRAFT ANIMATION · " + path.get_file()
		badge.add_theme_font_size_override("font_size", 14)
		badge.add_theme_color_override("font_color", Color(1.0, 0.82, 0.35))
		badge.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
		badge.position.y = 6.0
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(badge)
		add_child(layer)
		return

# What an agent needs to find or rebuild the moment a feedback note is about.
func _feedback_state() -> Dictionary:
	var activity := activity_director.snapshot()
	activity.erase("catalog")
	var camera := get_viewport().get_camera_3d()
	return {
		"activity": activity,
		"course": {
			"id": course_director.course_id,
			"next_gate_index": course_director.next_gate_index,
			"lap_active": course_director.lap_active,
			"elapsed_seconds": course_director.elapsed_seconds,
		},
		"rider": {
			"position": player.global_position,
			"rotation_degrees": player.global_rotation_degrees,
			"velocity": player.velocity,
		},
		"camera": {
			"position": camera.global_position,
			"rotation_degrees": camera.global_rotation_degrees,
			"fov": camera.fov,
		} if camera != null else {},
		"simulation_time_seconds": wind_field.simulation_time_seconds,
		"weather": wind_field.weather,
		"settings": get_node("/root/GameSettings").snapshot(),
		"frames_per_second": Engine.get_frames_per_second(),
	}

func _on_player_telemetry(data: Dictionary) -> void:
	if not is_instance_valid(weather_director):
		return
	weather_director.set_activity(clampf(float(data.get("weather_activity", 0.0)), 0.0, 1.0))
