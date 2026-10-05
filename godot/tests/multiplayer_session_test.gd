extends "res://tests/test_case.gd"

const Contract := preload("res://network/network_contract.gd")
const SessionScript := preload("res://network/multiplayer_session.gd")
const RemoteRiderScript := preload("res://network/remote_rider.gd")

var _failures: Array[String] = []
var _hellos: Array[Dictionary] = []
var _commands: Array[Dictionary] = []
var _snapshots: Array[Dictionary] = []
var _events: Array[Dictionary] = []
var _errors: Array[Dictionary] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var session := SessionScript.new()
	root.add_child(session)
	session.hello_received.connect(_on_hello_received)
	session.command_received.connect(_on_command_received)
	session.snapshot_received.connect(_on_snapshot_received)
	session.event_received.connect(_on_event_received)
	session.protocol_error.connect(_on_protocol_error)
	await process_frame

	_expect(session.get_status() == session.STATUS_OFFLINE, "session starts offline")
	_expect(not session.is_online(), "session creates no transport in _ready")
	_expect(not session.is_authority(), "offline session is not authority")
	_expect(not session.broadcast_snapshot(_valid_snapshot()), "offline peer cannot broadcast snapshots")
	_expect(not session.broadcast_event({"type": "round-started"}), "offline peer cannot broadcast events")
	_expect(not session.send_protocol_error(2, "test", "test"), "offline peer cannot deliver host errors")

	var hello := {
		"protocol": Contract.PROTOCOL_VERSION,
		"name": "  Mira  ",
		"color": "violet",
		"room_id": "shared",
	}
	_expect(session._handle_hello_from(7, hello, true), "authority seam accepts valid hello")
	_expect(_hellos.size() == 1 and int(_hellos[0].peer_id) == 7, "hello uses the actual sender id")
	_expect(str(_hellos[0].hello.name) == "Mira", "host emits sanitized hello")
	_expect(not session._handle_hello_from(8, {"protocol": 99, "name": "Bad"}, true), "host rejects invalid hello")
	_expect(not session._handle_hello_from(9, hello, false), "non-authority cannot receive hello")

	var command := {
		"type": "input",
		"sequence": 4,
		"delta": 1.0 / 60.0,
		"steer": -0.3,
		"sail": 0.7,
		"aim_yaw": 0.2,
		"aim_pitch": -0.1,
		"peer_id": 999,
	}
	_expect(session._handle_command_from(7, command, true), "host accepts bounded command after hello")
	_expect(_commands.size() == 1 and int(_commands[0].peer_id) == 7, "command attribution cannot be impersonated")
	_expect(not (_commands[0].command as Dictionary).has("peer_id"), "sanitization removes client identity fields")
	var invalid_command := command.duplicate(true)
	invalid_command.steer = 8.0
	_expect(not session._handle_command_from(7, invalid_command, true), "host rejects out-of-contract command")
	_expect(not session._handle_command_from(77, command, true), "command requires accepted hello")
	_expect(not session._handle_command_from(7, command, false), "client cannot receive authority commands")
	_expect(session._handle_hello_from(1, hello, true), "authority seam counts the host rider")
	for peer_id in range(10, 16):
		_expect(session._handle_hello_from(peer_id, hello, true), "room accepts rider %d up to capacity" % peer_id)
	_expect(not session._handle_hello_from(16, hello, true), "room rejects a ninth rider")

	var client := SessionScript.new()
	root.add_child(client)
	client.snapshot_received.connect(_on_snapshot_received)
	client.event_received.connect(_on_event_received)
	client.protocol_error.connect(_on_protocol_error)
	await process_frame
	var source_snapshot := _valid_snapshot()
	_expect(client._handle_snapshot_from(1, source_snapshot, false), "client accepts authority snapshot")
	(source_snapshot.players["7"].health as Dictionary).current = 0
	_expect(int(_snapshots[-1].players["7"].health.current) == 100, "received snapshot is deeply detached")
	_expect(not client._handle_snapshot_from(3, _valid_snapshot(), false), "client rejects spoofed snapshot sender")
	_expect(not client._handle_snapshot_from(1, {}, false), "client rejects malformed snapshot")
	_expect(not client._handle_snapshot_from(1, _valid_snapshot(), true), "authority refuses inbound snapshot delivery")
	var source_event := {"type": "hit", "data": {"damage": 9}}
	_expect(client._handle_event_from(1, source_event, false), "client accepts authority event")
	(source_event.data as Dictionary).damage = 90
	_expect(int(_events[-1].event.data.damage) == 9, "received event is deeply detached")
	_expect(not client._handle_event_from(4, {"type": "hit"}, false), "client rejects spoofed event sender")
	_expect(client._handle_protocol_error_from(1, "room-full", "Room is full.", false), "client accepts authority protocol error")
	_expect(not client._handle_protocol_error_from(4, "fake", "No.", false), "client rejects spoofed protocol error")

	var rider := RemoteRiderScript.new()
	root.add_child(rider)
	await process_frame
	_expect(rider.has_presentation(), "remote rider builds authored presentation")
	_expect(not _tree_contains_local_only_nodes(rider), "remote presentation contains no camera or audio player")
	var player := Contract.make_player("7", "Mira", "violet", false, Vector3.ZERO)
	_expect(rider.apply_player_snapshot(player), "remote rider accepts canonical player snapshot")
	var canopy := rider.find_child("SailCanopy", true, false) as MeshInstance3D
	var canopy_top := _canopy_top(canopy)
	var next_player := player.duplicate(true)
	next_player.sail_size = 2
	_expect(rider.apply_player_snapshot(next_player), "remote rider accepts a rider on the big sail")
	var bigger := sqrt(RiderSim.SAIL_SIZES_M2[2] / GameConfig.SAIL_AREA_M2)
	_expect(canopy != null and absf(_canopy_top(canopy) / canopy_top - bigger) < 0.001, "a remote rider on the 7.8 m² sail shows a canopy taller by its linear size")
	next_player.sail_size = Contract.DEFAULT_SAIL_SIZE
	next_player.transform.position = Vector3(10.0, 0.5, -4.0)
	next_player.transform.yaw = PI
	next_player.health.current = 72
	_expect(rider.apply_player_snapshot(next_player), "remote rider accepts next authority sample")
	rider.advance_presentation(0.1)
	_expect(rider.global_position.x > 0.0 and rider.global_position.x < 10.0, "remote rider interpolates instead of teleporting")
	_expect(absf(rider.global_rotation.y) > 0.0 and absf(rider.global_rotation.y) < PI, "remote rider interpolates yaw on the shortest arc")
	var metadata := rider.get_presentation_metadata()
	_expect(str(metadata.identity.name) == "Mira" and int(metadata.health.current) == 72, "identity and health metadata are presented")
	_expect(canopy != null and absf(_canopy_top(canopy) - canopy_top) < 0.001, "the all-round sail restores the authored canopy")
	next_player.health.current = 1
	_expect(int(rider.get_presentation_metadata().health.current) == 72, "remote presentation metadata is detached")
	_expect(not rider.apply_player_snapshot({"identity": {}, "transform": {}, "health": {}}), "remote rider rejects malformed state")
	rider.clear_presentation()
	_expect(not rider.has_presentation(), "remote presentation cleans up safely")

	session.queue_free()
	client.queue_free()
	rider.queue_free()
	await process_frame
	if _failures.is_empty():
		print("PASS multiplayer_session_test: authority transport seams and remote presentation")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _valid_snapshot() -> Dictionary:
	return Contract.make_snapshot(
		3,
		1200,
		"shared",
		{"7": Contract.make_player("7", "Mira", "violet")},
		[],
		[],
		Contract.default_match()
	)


## Height of the canopy's top above its sail rig's origin (the mast foot).
func _canopy_top(canopy: MeshInstance3D) -> float:
	if canopy == null:
		return NAN
	var top := -INF
	for corner in 8:
		top = maxf(top, (canopy.transform * canopy.get_aabb().get_endpoint(corner)).y)
	return top


func _tree_contains_local_only_nodes(root_node: Node) -> bool:
	var nodes: Array[Node] = [root_node]
	var cursor := 0
	while cursor < nodes.size():
		var node := nodes[cursor]
		if node is Camera3D or node is AudioStreamPlayer or node is AudioStreamPlayer2D or node is AudioStreamPlayer3D:
			return true
		for child in node.get_children():
			nodes.append(child)
		cursor += 1
	return false


func _on_hello_received(peer_id: int, hello: Dictionary) -> void:
	_hellos.append({"peer_id": peer_id, "hello": hello.duplicate(true)})


func _on_command_received(peer_id: int, command: Dictionary) -> void:
	_commands.append({"peer_id": peer_id, "command": command.duplicate(true)})


func _on_snapshot_received(snapshot: Dictionary) -> void:
	_snapshots.append(snapshot.duplicate(true))


func _on_event_received(event: Dictionary) -> void:
	_events.append({"event": event.duplicate(true)})


func _on_protocol_error(peer_id: int, code: String, message: String) -> void:
	_errors.append({"peer_id": peer_id, "code": code, "message": message})


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL multiplayer_session_test: " + message)
