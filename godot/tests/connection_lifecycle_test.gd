extends "res://tests/test_case.gd"

## The connection lifecycle ends cleanly however it ends: a refused hello is
## not left waiting, the room is asked before a rider is accepted, a dropped
## session leaves nothing behind and returns the player to the selector, and a
## client plays the activity its host runs.

const SessionScript := preload("res://network/multiplayer_session.gd")
const Contract := preload("res://network/network_contract.gd")
const ActivityControllerScript := preload("res://ui/activity_controller.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await _test_refused_hello_ends_the_handshake()
	await _test_room_admits_before_accepting()
	_test_client_follows_the_host_activity()
	await _test_lobby_keeps_its_errors()
	await _test_dropped_session_returns_to_the_selector()
	if _failures.is_empty():
		print("PASS connection_lifecycle_test: refused hellos end, the room admits first, a client follows its host's activity, a dropped session tears down")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_refused_hello_ends_the_handshake() -> void:
	var client = SessionScript.new()
	root.add_child(client)
	await process_frame
	client.set("_role", SessionScript.Role.CLIENT)
	client._set_status(SessionScript.STATUS_HANDSHAKING, "waiting")
	client._handle_protocol_error_from(1, "room-full", "The wind circle already has eight riders.", false)
	_expect(client.get_status() == SessionScript.STATUS_OFFLINE, "a refused hello ends the handshake instead of waiting forever")
	_expect(client.get_status_detail().contains("eight riders"), "and the reason stays on the offline status (%s)" % client.get_status_detail())
	client.queue_free()


func _test_room_admits_before_accepting() -> void:
	var host = SessionScript.new()
	root.add_child(host)
	await process_frame
	var order: Array[String] = []
	host.admit = func(peer_id: int, _hello: Dictionary) -> Dictionary:
		order.append("admit %d" % peer_id)
		return {"ok": peer_id != 9, "code": "room-full", "message": "No room."}
	host.hello_received.connect(func(peer_id: int, _hello: Dictionary) -> void: order.append("hello %d" % peer_id))
	var joined: Array[int] = []
	host.peer_joined.connect(func(peer_id: int) -> void: joined.append(peer_id))
	var hello := {"protocol": Contract.PROTOCOL_VERSION, "name": "Mira", "color": "violet", "room_id": "shared"}
	_expect(host._handle_hello_from(7, hello, true), "an admitted rider's hello is accepted")
	_expect(order == ["admit 7", "hello 7"], "the room is asked before the rider is announced (%s)" % [order])
	_expect(not host._handle_hello_from(9, hello, true), "a rider the room refuses is not accepted")
	_expect(joined == [7], "so it is never connected without a rider in the room (%s)" % [joined])
	host.queue_free()


func _test_client_follows_the_host_activity() -> void:
	var controller = ActivityControllerScript.new()
	controller.select("gale-run")
	controller.start_selected("multiplayer", 0)
	controller.set_owns_room(false)
	controller.observe_match({"mode": "storm-crown", "phase": "active", "started_at_ms": 0, "ends_at_ms": -1, "scores": {}, "winner_id": ""}, 100)
	var state: Dictionary = controller.snapshot()
	_expect(str(state.selected_activity_id) == "storm-crown" and str(state.phase) == "play", "a client joining a Storm Crown host plays Storm Crown (%s, %s)" % [state.selected_activity_id, state.phase])
	controller.observe_match({"mode": "open-world", "phase": "idle", "started_at_ms": -1, "ends_at_ms": -1, "scores": {}, "winner_id": ""}, 200)
	_expect(str(controller.snapshot().selected_activity_id) == "freeride", "and Freeride when the host sails the open world")
	# The room's owner ignores a stale snapshot from another activity.
	var host = ActivityControllerScript.new()
	host.select("gale-run")
	host.start_selected("multiplayer", 0)
	host.observe_match({"mode": "storm-crown", "phase": "active", "started_at_ms": 0, "ends_at_ms": -1, "scores": {}, "winner_id": ""}, 100)
	_expect(str(host.snapshot().selected_activity_id) == "gale-run", "the host keeps its own activity")


## A name or address the lobby refuses before connecting shows in the lobby,
## which stays open, instead of closing it with the player stuck behind it.
func _test_lobby_keeps_its_errors() -> void:
	var hud := MultiplayerHUD.new()
	root.add_child(hud)
	await process_frame
	hud.set_network_status("offline", "")
	hud.open_connection_setup("gale-run")
	hud.show_protocol_error("invalid-name", "A rider name is required.")
	var lobby := hud.find_child("MultiplayerLobby", true, false) as Control
	_expect(lobby.visible, "the lobby stays open after it refuses a name")
	var status := hud.find_child("NetworkStatus", true, false) as Label
	_expect(status != null and status.text.contains("rider name is required"), "and shows why")
	hud.queue_free()


func _test_dropped_session_returns_to_the_selector() -> void:
	var game: Node = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	await process_frame
	var director := game.get_node("ActivityDirector")
	var bridge := game.get_node("NetworkGameplayBridge")
	var player: WindSurfer = game.get_node("WindSurfer")
	director.call("_on_multiplayer_requested", "freeride")
	# Connected as a client, mid-activity, the rider frozen by a snapshot.
	bridge.session._set_status(SessionScript.STATUS_CONNECTED, "Connected as peer 2")
	player.set_physics_process(false)
	_expect(director.snapshot().phase != "selection", "the client is in the activity")
	# The host leaves.
	bridge.session.go_offline("The host left the session.")
	await process_frame
	_expect(director.snapshot().phase == "selection", "losing the host returns the player to the selector")
	_expect(player.is_physics_processing(), "the local rider moves again")
	var lobby := game.find_child("MultiplayerLobby", true, false) as Control
	_expect(lobby != null and not lobby.visible, "the lobby does not stay over the selector")
	game.queue_free()
	await process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL connection_lifecycle_test: " + message)
