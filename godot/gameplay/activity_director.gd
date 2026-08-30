class_name ActivityDirector
extends Node

## Sole runtime owner of activity selection and lifecycle. It coordinates the
## pure state controller, local gameplay rules, authoritative matches, and HUDs
## without allowing presentation code to decide gameplay state.

const ActivityControllerScript := preload("res://ui/activity_controller.gd")

var controller: RefCounted

var _player: Node
var _course_director: Node
var _game_hud: Node
var _activity_hud: Node
var _multiplayer_hud: Node
var _network_bridge: Node
var _previous_activity_id := ""
var _previous_phase := ""
var _connection_setup := false
var _tutorial_session := false
var _tutorial_starting := false


func configure(
	player: Node,
	course_director: Node,
	game_hud: Node,
	activity_hud: Node,
	multiplayer_hud: Node,
	network_bridge: Node
) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = player
	_course_director = course_director
	_game_hud = game_hud
	_activity_hud = activity_hud
	_multiplayer_hud = multiplayer_hud
	_network_bridge = network_bridge
	controller = ActivityControllerScript.new()
	controller.changed.connect(_on_activity_changed)
	_connect_hud()
	_connect_runtime()
	_apply_snapshot(controller.snapshot())


func _process(_delta: float) -> void:
	if controller == null:
		return
	controller.tick(Time.get_ticks_msec())
	var phase := str(controller.snapshot().get("phase", "selection"))
	if phase in ["selection", "countdown", "results"] and not get_tree().paused:
		get_tree().paused = true


func snapshot() -> Dictionary:
	return controller.snapshot() if controller != null else {}


## Public coordination seam used by the tutorial and observed-playtest flows.
func start_first_ride() -> void:
	_on_tutorial_requested()


func _connect_hud() -> void:
	if not _activity_hud.solo_requested.is_connected(_on_solo_requested):
		_activity_hud.solo_requested.connect(_on_solo_requested)
	if not _activity_hud.multiplayer_requested.is_connected(_on_multiplayer_requested):
		_activity_hud.multiplayer_requested.connect(_on_multiplayer_requested)
	if not _activity_hud.rematch_requested.is_connected(_on_rematch_requested):
		_activity_hud.rematch_requested.connect(_on_rematch_requested)
	if not _activity_hud.exit_requested.is_connected(_on_exit_requested):
		_activity_hud.exit_requested.connect(_on_exit_requested)
	if not _activity_hud.finish_requested.is_connected(_on_finish_requested):
		_activity_hud.finish_requested.connect(_on_finish_requested)
	if not _activity_hud.tutorial_requested.is_connected(_on_tutorial_requested):
		_activity_hud.tutorial_requested.connect(_on_tutorial_requested)


func _connect_runtime() -> void:
	var events := get_node_or_null("/root/GameEvents")
	if events != null and not events.lap_completed.is_connected(_on_lap_completed):
		events.lap_completed.connect(_on_lap_completed)
	if not _network_bridge.match_updated.is_connected(_on_match_updated):
		_network_bridge.match_updated.connect(_on_match_updated)
	if not _network_bridge.activity_status_changed.is_connected(_on_activity_status_changed):
		_network_bridge.activity_status_changed.connect(_on_activity_status_changed)


func _on_solo_requested(activity_id: String) -> void:
	if not _tutorial_starting:
		_tutorial_session = false
	if not controller.select(activity_id):
		return
	if not controller.start_selected("solo", Time.get_ticks_msec()):
		return
	_connection_setup = false
	_activity_hud.visible = true
	if activity_id in ["gale-run", "storm-crown", "warboard"]:
		if not _network_bridge.start_solo_activity(activity_id):
			controller.exit_to_selection()
			_activity_hud.set_connection_message(activity_id, "Could not start the local activity.")


func _on_multiplayer_requested(activity_id: String) -> void:
	_tutorial_session = false
	if not controller.select(activity_id):
		return
	if not controller.start_selected("multiplayer", Time.get_ticks_msec()):
		return
	_connection_setup = true
	_activity_hud.visible = false
	if not _network_bridge.prepare_multiplayer_activity(activity_id):
		_connection_setup = false
		_activity_hud.visible = true
		controller.exit_to_selection()


func _on_rematch_requested() -> void:
	var before: Dictionary = controller.snapshot()
	if not controller.rematch(Time.get_ticks_msec()):
		return
	_reset_player()
	if bool(before.get("authority_pending", false)) or str(before.get("selected_activity_id", "")) in ["gale-run", "storm-crown", "warboard"] or str(before.get("play_mode", "")) == "multiplayer":
		_network_bridge.request_rematch()


func _on_exit_requested() -> void:
	_tutorial_session = false
	_connection_setup = false
	_network_bridge.go_offline()
	controller.exit_to_selection()
	_activity_hud.visible = true
	_reset_player()


func _on_finish_requested() -> void:
	controller.finish_local("Freeride session complete.")


func _on_tutorial_requested() -> void:
	_tutorial_session = true
	_tutorial_starting = true
	_game_hud.restart_tutorial()
	_on_solo_requested("freeride")
	_tutorial_starting = false


func _on_lap_completed(_lap_number: int, lap_seconds: float, best_seconds: float, personal_best: bool) -> void:
	controller.observe_local_lap(lap_seconds, best_seconds, personal_best)


func _on_match_updated(match: Dictionary, snapshot: Dictionary) -> void:
	controller.observe_match(match, int(snapshot.get("server_time_ms", Time.get_ticks_msec())))


func _on_activity_status_changed(status: String, detail: String) -> void:
	var selected_id := str(controller.snapshot().get("selected_activity_id", ""))
	if not selected_id.is_empty():
		_activity_hud.set_connection_message(selected_id, detail)
	if status in ["local", "hosting", "connected"]:
		_connection_setup = false
		_activity_hud.visible = true
	elif status == "offline" and _connection_setup:
		_connection_setup = false
		controller.exit_to_selection()
		_activity_hud.visible = true


func _on_activity_changed(next: Dictionary) -> void:
	_apply_snapshot(next)


func _apply_snapshot(next: Dictionary) -> void:
	_activity_hud.apply_snapshot(next)
	var activity_id := str(next.get("selected_activity_id", ""))
	var phase := str(next.get("phase", "selection"))
	var gameplay_active := phase == "play"
	var tutorial_active := gameplay_active and activity_id == "freeride" and _tutorial_session
	_game_hud.set_activity_context(activity_id, phase, tutorial_active)
	_course_director.set_activity_enabled(gameplay_active and (activity_id == "windward-circuit" or tutorial_active))
	_player.set_freestyle_enabled(gameplay_active and activity_id == "freeride")
	if gameplay_active and (phase != _previous_phase or activity_id != _previous_activity_id):
		_reset_player()
	get_tree().paused = phase != "play"
	_previous_activity_id = activity_id
	_previous_phase = phase


func _reset_player() -> void:
	if _player != null and is_instance_valid(_player) and _player.has_method("reset_to_spawn"):
		_player.reset_to_spawn()
