extends Node3D

## Lead-owned composition root. Systems, physics, and fallbacks are runtime
## authored; compact Blender GLBs provide optional presentation detail.

const CourseDirectorScript := preload("res://gameplay/course_director.gd")
const RecoveryFeedbackScript := preload("res://player/recovery_feedback.gd")
const WeatherDirectorScript := preload("res://world/weather_director.gd")
const WeatherPresentationScript := preload("res://world/weather_presentation.gd")
const MultiplayerHUDScript := preload("res://ui/multiplayer_hud.gd")
const NetworkGameplayBridgeScript := preload("res://network/network_gameplay_bridge.gd")
const ActivityHUDScript := preload("res://ui/activity_hud.gd")
const ActivityDirectorScript := preload("res://gameplay/activity_director.gd")
const ProfileHUDScript := preload("res://ui/profile_hud.gd")
const ProfileDirectorScript := preload("res://gameplay/profile_director.gd")
const InputRemapHUDScript := preload("res://ui/input_remap_hud.gd")
const InputDirectorScript := preload("res://gameplay/input_director.gd")
const PlaytestDirectorScript := preload("res://gameplay/playtest_director.gd")
const GhostDirectorScript := preload("res://gameplay/ghost_director.gd")
const PhotoModeScript := preload("res://ui/photo_mode.gd")
const AudioTuningPanelScript := preload("res://ui/audio_tuning_panel.gd")

var wind_field: WindField
var world: WorldBuilder
var player: WindSurfer
var recovery_feedback: Node3D
var course_director: Node3D
var ghost_director: Node3D
var weather_director: Node
var weather_presentation: Node3D
var style_director: StyleDirector
var hud: GameHUD
var multiplayer_hud: MultiplayerHUD
var network_bridge: Node
var network_riders: Node3D
var activity_hud: Node
var activity_director: Node
var profile_hud: Node
var profile_director: Node
var input_remap_hud: Node
var input_director: Node
var playtest_director: Node
var audio_director: AudioDirector
var audio_tuning_panel: CanvasLayer
var haptics_director: HapticsDirector
var photo_mode: Node
## Path of the Animation Lab draft the local rider uses for this launch, if any.
var draft_animation_profile := ""

func _ready() -> void:
	name = "Windfall"

	wind_field = WindField.new()
	wind_field.name = "WindField"
	add_child(wind_field)

	world = WorldBuilder.new()
	world.name = "World"
	add_child(world)
	world.configure(wind_field)
	# WorldBuilder gives itself a descriptive standalone name while building;
	# keep the public composition path stable for tests and tooling.
	world.name = "World"

	player = WindSurfer.new()
	player.name = "WindSurfer"
	player.collision_layer = 2
	player.collision_mask = 1
	player.global_transform = world.get_spawn_transform()
	player.configure(wind_field)
	add_child(player)
	player.set_spawn_transform(world.get_spawn_transform())
	apply_draft_animation_profile(OS.get_cmdline_user_args())

	recovery_feedback = RecoveryFeedbackScript.new()
	recovery_feedback.name = "RecoveryFeedback"
	recovery_feedback.configure(func():
		var local: Vector3 = player.presentation.water_contact_position()
		var point := player.to_global(local)
		point.y = wind_field.waves.sample_at(point, wind_field.simulation_time_seconds).height
		return player.to_local(point))
	player.add_child(recovery_feedback)

	course_director = CourseDirectorScript.new()
	course_director.name = "CourseDirector"
	course_director.configure(player, world.course)
	course_director.course_changed.connect(world.set_active_course)
	add_child(course_director)

	# Added after the course so it reads each tick's lap state once it settles.
	ghost_director = GhostDirectorScript.new()
	ghost_director.name = "GhostDirector"
	ghost_director.configure(
		player,
		course_director,
		GhostDirectorScript.save_path_for(world.course.id) if DisplayServer.get_name() != "headless" else ""
	)
	add_child(ghost_director)

	weather_director = WeatherDirectorScript.new()
	weather_director.name = "WeatherDirector"
	# Headless runs (tests, the smoke run) leave the player's equipment save alone.
	weather_director.configure(WeatherDirectorScript.DEFAULT_SEED, WeatherDirectorScript.DEFAULT_SAVE_PATH, DisplayServer.get_name() != "headless")
	add_child(weather_director)

	weather_presentation = WeatherPresentationScript.new()
	weather_presentation.name = "WeatherPresentation"
	player.add_child(weather_presentation)

	style_director = StyleDirector.new()
	style_director.name = "StyleDirector"
	add_child(style_director)
	style_director.configure_weather(weather_presentation)
	weather_director.bind_runtime(wind_field, Callable(style_director, "apply_weather"))
	# Applying to the composition root styles both the environment and rider.
	style_director.apply_current_style(self)

	hud = GameHUD.new()
	hud.name = "GameHUD"
	add_child(hud)
	hud.configure(player, world, style_director)

	network_riders = Node3D.new()
	network_riders.name = "NetworkRiders"
	add_child(network_riders)

	multiplayer_hud = MultiplayerHUDScript.new()
	multiplayer_hud.name = "MultiplayerHUD"
	add_child(multiplayer_hud)

	network_bridge = NetworkGameplayBridgeScript.new()
	network_bridge.name = "NetworkGameplayBridge"
	add_child(network_bridge)
	network_bridge.configure(
		player,
		multiplayer_hud,
		network_riders,
		world.get_spawn_transform().origin,
		course_director.get_checkpoint_route()
	)

	activity_hud = ActivityHUDScript.new()
	activity_hud.name = "ActivityHUD"
	add_child(activity_hud)

	activity_director = ActivityDirectorScript.new()
	activity_director.name = "ActivityDirector"
	add_child(activity_director)
	activity_director.configure(
		player,
		course_director,
		hud,
		activity_hud,
		multiplayer_hud,
		network_bridge
	)

	profile_hud = ProfileHUDScript.new()
	profile_hud.name = "ProfileHUD"
	add_child(profile_hud)

	profile_director = ProfileDirectorScript.new()
	profile_director.name = "ProfileDirector"
	add_child(profile_director)
	profile_director.configure(
		profile_hud,
		activity_hud,
		course_director,
		"user://player_profile.json",
		DisplayServer.get_name() != "headless"
	)
	hud.set_profile_director(profile_director)
	activity_director.set_profile_director(profile_director)

	input_remap_hud = InputRemapHUDScript.new()
	input_remap_hud.name = "InputRemapHUD"
	add_child(input_remap_hud)

	input_director = InputDirectorScript.new()
	input_director.name = "InputDirector"
	add_child(input_director)
	input_director.configure(
		input_remap_hud,
		hud,
		"user://input_bindings.json",
		DisplayServer.get_name() != "headless"
	)

	playtest_director = PlaytestDirectorScript.new()
	playtest_director.name = "PlaytestDirector"
	add_child(playtest_director)
	playtest_director.configure(
		activity_hud,
		activity_director,
		"user://playtests",
		DisplayServer.get_name() != "headless"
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
	# Online the host owns the clock: Settings opens over the live game.
	var pause := get_node_or_null("/root/Pause")
	if pause != null:
		pause.configure(session_is_online)

	var events := get_node_or_null("/root/GameEvents")
	if events != null and not events.telemetry_updated.is_connected(_on_player_telemetry):
		events.telemetry_updated.connect(_on_player_telemetry)

## The Animation Lab's Play freely launches the normal game with
## `-- --animation-profile=<path>`. The local rider uses that draft for this
## launch only; nothing is saved, and the window and screen name the draft.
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

func _on_player_telemetry(data: Dictionary) -> void:
	if not is_instance_valid(weather_director):
		return
	weather_director.call("set_activity", clampf(float(data.get("weather_activity", 0.0)), 0.0, 1.0))
