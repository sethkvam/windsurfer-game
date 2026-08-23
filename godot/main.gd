extends Node3D

## Lead-owned composition root. Systems, physics, and fallbacks are runtime
## authored; compact Blender GLBs provide optional presentation detail.

const CourseDirectorScript := preload("res://gameplay/course_director.gd")
const RecoveryFeedbackScript := preload("res://player/recovery_feedback.gd")
const WeatherDirectorScript := preload("res://world/weather_director.gd")
const WeatherPresentationScript := preload("res://world/weather_presentation.gd")
const MultiplayerHUDScript := preload("res://ui/multiplayer_hud.gd")
const NetworkGameplayBridgeScript := preload("res://network/network_gameplay_bridge.gd")

var wind_field: WindField
var world: WorldBuilder
var player: WindSurfer
var recovery_feedback: Node3D
var course_director: Node3D
var weather_director: Node
var weather_presentation: Node3D
var style_director: StyleDirector
var hud: GameHUD
var multiplayer_hud: MultiplayerHUD
var network_bridge: Node
var network_riders: Node3D
var audio_director: AudioDirector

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

	recovery_feedback = RecoveryFeedbackScript.new()
	recovery_feedback.name = "RecoveryFeedback"
	recovery_feedback.configure(player)
	player.add_child(recovery_feedback)

	course_director = CourseDirectorScript.new()
	course_director.name = "CourseDirector"
	course_director.configure(player, world)
	add_child(course_director)

	weather_director = WeatherDirectorScript.new()
	weather_director.name = "WeatherDirector"
	weather_director.configure()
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

	audio_director = AudioDirector.new()
	audio_director.name = "AudioDirector"
	add_child(audio_director)
	audio_director.configure(player, world)

	var events := get_node_or_null("/root/GameEvents")
	if events != null and not events.telemetry_updated.is_connected(_on_player_telemetry):
		events.telemetry_updated.connect(_on_player_telemetry)

func _on_player_telemetry(data: Dictionary) -> void:
	if not is_instance_valid(weather_director):
		return
	weather_director.call("set_activity", clampf(float(data.get("weather_activity", 0.0)), 0.0, 1.0))
