extends SceneTree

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
	if not _require(game.get_node_or_null("StyleDirector") is StyleDirector, "style director is composed"):
		return
	if not _require(game.get_node_or_null("GameHUD") is GameHUD, "HUD is composed"):
		return
	if not _require(game.get_node_or_null("AudioDirector") is AudioDirector, "audio director is composed"):
		return
	if not _require(_telemetry_packets > 0, "player publishes live telemetry"):
		return
	if not _require(float(_last_telemetry.get("wind_speed_mps", 0.0)) > 0.0, "telemetry includes sampled wind"):
		return

	var settings := root.get_node("GameSettings")
	var original_realism: int = int(settings.sailing_realism)
	settings.set_art_style(int(settings.art_style) + 1)
	settings.set_graphics_quality(int(settings.graphics_quality) + 1)
	if not _require(int(settings.sailing_realism) == original_realism, "visual settings stay independent of physics realism"):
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
