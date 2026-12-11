class_name MultiplayerSession
extends Node

## Explicit native Godot transport boundary. Creating this node starts offline,
## and callers must choose host() or join() before any socket is opened.
## Peer 1 is the only authority and every inbound payload is attributed from
## MultiplayerAPI.get_remote_sender_id(), never from client-authored fields.
## As with every Godot high-level RPC node, the main scene must give this
## node the same scene path on host and clients.

## Emitted when connection status or status detail changes.
signal status_changed(status: String, detail: String)
## Emitted when a peer completes the hello handshake.
signal peer_joined(peer_id: int)
## Emitted when an accepted peer disconnects.
signal peer_left(peer_id: int)
## Emitted on the host when an accepted peer's sanitized hello is admitted.
signal hello_received(peer_id: int, hello: Dictionary)
## Emitted on the host when a sanitized command arrives from an accepted peer.
signal command_received(peer_id: int, command: Dictionary)
## Emitted when a validated schema-v1 snapshot is delivered locally or from peer 1.
signal snapshot_received(snapshot: Dictionary)
## Emitted when a detached gameplay event is delivered locally or from peer 1.
signal event_received(event: Dictionary)
## Emitted when a local call or remote payload violates the protocol contract.
signal protocol_error(peer_id: int, code: String, message: String)

const Contract := preload("res://network/network_contract.gd")
## Status string while no socket or listener is open.
const STATUS_OFFLINE := "offline"
## Status string while acting as the authoritative WebSocket server.
const STATUS_HOSTING := "hosting"
## Status string while opening a client WebSocket connection to a host.
const STATUS_CONNECTING := "connecting"
## Status string after connecting while awaiting host hello acceptance.
const STATUS_HANDSHAKING := "handshaking"
## Status string once the client hello has been accepted by peer 1.
const STATUS_CONNECTED := "connected"
## Seconds a refused peer keeps its connection, so the reason reaches it first.
const REJECT_DISCONNECT_SECONDS := 0.5

## Current session role on this node.
enum Role {
	OFFLINE,
	HOST,
	CLIENT,
}

var _role: Role = Role.OFFLINE
var _status := STATUS_OFFLINE
var _status_detail := ""
var _transport: WebSocketMultiplayerPeer
var _local_hello: Dictionary = {}
var _accepted_hellos: Dictionary = {}
var _transport_peers: Dictionary = {}
var _hello_sent := false
## Optional host-side admission callback: `func(peer_id, hello) -> {ok, code, message}`.
## The game's room uses it to add or refuse a rider before the session accepts its hello.
var admit := Callable()


func _ready() -> void:
	# Signal wiring alone has no network side effect. In particular, _ready()
	# never creates a peer, binds a port, or starts a client connection.
	_connect_multiplayer_signals()


func _exit_tree() -> void:
	_role = Role.OFFLINE
	_close_transport()


## Starts an authoritative WebSocket server. The sanitized host hello is
## surfaced as peer 1 so the game server can create the local rider through the
## same signal it uses for remote riders.
func host(port: int, display_name: String, color: String, room_id: String) -> Error:
	if not is_inside_tree():
		_report_local_error("session-not-ready", "Add MultiplayerSession to the scene tree before hosting.")
		return ERR_UNCONFIGURED
	if port < 1 or port > 65535:
		_report_local_error("invalid-port", "Host port must be between 1 and 65535.")
		return ERR_INVALID_PARAMETER
	var sanitized := Contract.sanitize_hello(_make_hello(display_name, color, room_id))
	if not bool(sanitized.ok):
		_report_contract_error(Contract.HOST_PEER_ID, sanitized)
		return ERR_INVALID_PARAMETER

	_teardown()
	var peer := WebSocketMultiplayerPeer.new()
	var error := peer.create_server(port)
	if error != OK:
		_report_local_error("host-failed", "Could not open the host listener: %s" % error_string(error))
		go_offline("Could not host: %s" % error_string(error))
		return error

	_role = Role.HOST
	_transport = peer
	_local_hello = (sanitized.value as Dictionary).duplicate(true)
	multiplayer.multiplayer_peer = peer
	_set_status(STATUS_HOSTING, "Listening on port %d" % port)
	_accepted_hellos[Contract.HOST_PEER_ID] = _local_hello.duplicate(true)
	peer_joined.emit(Contract.HOST_PEER_ID)
	hello_received.emit(Contract.HOST_PEER_ID, _local_hello.duplicate(true))
	return OK


## Connects to either a complete ws:// or wss:// URL, or to ws://address:port
## when a bare hostname/address is supplied. A complete URL is used unchanged.
func join(address_or_url: String, port: int, display_name: String, color: String, room_id: String) -> Error:
	if not is_inside_tree():
		_report_local_error("session-not-ready", "Add MultiplayerSession to the scene tree before joining.")
		return ERR_UNCONFIGURED
	if port < 1 or port > 65535:
		_report_local_error("invalid-port", "Join port must be between 1 and 65535.")
		return ERR_INVALID_PARAMETER
	var target := address_or_url.strip_edges()
	if target.is_empty():
		_report_local_error("invalid-address", "A host address or WebSocket URL is required.")
		return ERR_INVALID_PARAMETER
	var sanitized := Contract.sanitize_hello(_make_hello(display_name, color, room_id))
	if not bool(sanitized.ok):
		_report_contract_error(0, sanitized)
		return ERR_INVALID_PARAMETER

	_teardown()
	var url := target if target.begins_with("ws://") or target.begins_with("wss://") else "ws://%s:%d" % [target, port]
	var peer := WebSocketMultiplayerPeer.new()
	var error := peer.create_client(url)
	if error != OK:
		_report_local_error("join-failed", "Could not start the client connection: %s" % error_string(error))
		go_offline("Could not join: %s" % error_string(error))
		return error

	_role = Role.CLIENT
	_transport = peer
	_local_hello = (sanitized.value as Dictionary).duplicate(true)
	_hello_sent = false
	multiplayer.multiplayer_peer = peer
	_set_status(STATUS_CONNECTING, url)
	return OK


## Returns to the startup-safe state and closes any owned listener or connection.
## `reason` explains why the session ended on its own (such as a refused join or
## host disconnect) and stays on the offline status for display.
func go_offline(reason: String = "") -> void:
	_teardown()
	_set_status(STATUS_OFFLINE, reason)


# Closes the session without announcing offline: host() and join() replace it
# with their own status, so a switch never passes through "offline".
func _teardown() -> void:
	_role = Role.OFFLINE
	_close_transport()
	_local_hello.clear()
	_accepted_hellos.clear()
	_transport_peers.clear()
	_hello_sent = false


## Returns the current connection status string.
func get_status() -> String:
	return _status


## Returns the human-readable detail message for the current connection status.
func get_status_detail() -> String:
	return _status_detail


## Returns true when this session is hosting as peer 1.
func is_authority() -> bool:
	return _role == Role.HOST


## Returns true while hosting or connected/connecting as a client.
func is_online() -> bool:
	return _role != Role.OFFLINE


## Returns the local peer id (1 for host, assigned id for client, or 0 offline).
func get_local_peer_id() -> int:
	if _role == Role.HOST:
		return Contract.HOST_PEER_ID
	if _role == Role.CLIENT and is_inside_tree() and multiplayer.has_multiplayer_peer():
		return multiplayer.get_unique_id()
	return 0


## Sends bounded intent. Hosts receive their own local command directly, while
## clients address peer 1 and the host sanitizes the payload again on receipt.
func submit_command(command: Dictionary) -> bool:
	var sanitized := Contract.sanitize_command(command)
	if not bool(sanitized.ok):
		_report_contract_error(get_local_peer_id(), sanitized)
		return false
	var detached := (sanitized.value as Dictionary).duplicate(true)
	if _role == Role.HOST:
		return _handle_command_from(Contract.HOST_PEER_ID, detached, true)
	if _role != Role.CLIENT or _status != STATUS_CONNECTED:
		_report_local_error("not-connected", "Join and complete the hello handshake before sending commands.")
		return false
	_rpc_submit_command.rpc_id(Contract.HOST_PEER_ID, detached)
	return true


## Host-only schema-v1 state delivery. The emitted and serialized dictionaries
## are deep copies, so later authority mutation cannot change delivered state.
func broadcast_snapshot(snapshot: Dictionary) -> bool:
	if not is_authority():
		_report_local_error("authority-required", "Only peer 1 may broadcast snapshots.")
		return false
	if not Contract.snapshot_is_valid(snapshot):
		_report_local_error("invalid-snapshot", "Snapshot did not match the native schema.")
		return false
	var detached := snapshot.duplicate(true)
	snapshot_received.emit(detached.duplicate(true))
	for peer_id_value in _accepted_hellos.keys():
		var peer_id := int(peer_id_value)
		if peer_id > Contract.HOST_PEER_ID and _transport_peers.has(peer_id):
			_rpc_deliver_snapshot.rpc_id(peer_id, detached)
	return true


## Host-only detached game-event delivery. Gameplay owns event schemas, and
## the transport accepts only non-empty dictionaries without interpreting them.
func broadcast_event(event: Dictionary) -> bool:
	if not is_authority():
		_report_local_error("authority-required", "Only peer 1 may broadcast events.")
		return false
	if event.is_empty():
		_report_local_error("invalid-event", "Game events must be non-empty dictionaries.")
		return false
	var detached := event.duplicate(true)
	event_received.emit(detached.duplicate(true))
	for peer_id_value in _accepted_hellos.keys():
		var peer_id := int(peer_id_value)
		if peer_id > Contract.HOST_PEER_ID and _transport_peers.has(peer_id):
			_rpc_deliver_event.rpc_id(peer_id, detached)
	return true


## Host-only targeted protocol-error delivery. Peer 1 receives locally, and
## other peers receive an authority-only RPC they cannot invoke themselves.
func send_protocol_error(peer_id: int, code: String, message: String) -> bool:
	if not is_authority():
		_report_local_error("authority-required", "Only peer 1 may deliver protocol errors.")
		return false
	var safe_code := code.strip_edges().substr(0, 48)
	var safe_message := message.strip_edges().substr(0, 180)
	if peer_id < Contract.HOST_PEER_ID or safe_code.is_empty() or safe_message.is_empty():
		_report_local_error("invalid-error", "Protocol errors require a target, code, and message.")
		return false
	if peer_id == Contract.HOST_PEER_ID:
		protocol_error.emit(peer_id, safe_code, safe_message)
		return true
	if not _transport_peers.has(peer_id):
		return false
	_rpc_deliver_protocol_error.rpc_id(peer_id, safe_code, safe_message)
	return true


@rpc("any_peer", "call_remote", "reliable")
func _rpc_submit_hello(payload: Variant) -> void:
	var sender_id := multiplayer.get_remote_sender_id()
	_handle_hello_from(sender_id, payload, is_authority())


@rpc("authority", "call_remote", "reliable")
func _rpc_accept_hello(hello: Dictionary) -> void:
	var sender_id := multiplayer.get_remote_sender_id()
	if is_authority() or sender_id != Contract.HOST_PEER_ID:
		_report_local_error("unauthorized-hello-ack", "Only peer 1 may accept a client hello.")
		return
	var sanitized := Contract.sanitize_hello(hello)
	if not bool(sanitized.ok):
		_report_contract_error(sender_id, sanitized)
		return
	var local_peer_id := get_local_peer_id()
	_accepted_hellos[local_peer_id] = (sanitized.value as Dictionary).duplicate(true)
	peer_joined.emit(local_peer_id)
	_set_status(STATUS_CONNECTED, "Connected as peer %d" % local_peer_id)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_submit_command(payload: Variant) -> void:
	var sender_id := multiplayer.get_remote_sender_id()
	_handle_command_from(sender_id, payload, is_authority())


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_deliver_snapshot(snapshot: Variant) -> void:
	var sender_id := multiplayer.get_remote_sender_id()
	_handle_snapshot_from(sender_id, snapshot, is_authority())


@rpc("authority", "call_remote", "reliable")
func _rpc_deliver_event(event: Variant) -> void:
	var sender_id := multiplayer.get_remote_sender_id()
	_handle_event_from(sender_id, event, is_authority())


@rpc("authority", "call_remote", "reliable")
func _rpc_deliver_protocol_error(code: String, message: String) -> void:
	var sender_id := multiplayer.get_remote_sender_id()
	_handle_protocol_error_from(sender_id, code, message, is_authority())


# Sender-explicit handlers keep RPC trust checks deterministic in headless tests.
# RPC entry points always pass the actual remote sender and actual local role.
func _handle_hello_from(sender_id: int, payload: Variant, receiver_is_authority: bool) -> bool:
	if not receiver_is_authority or sender_id < Contract.HOST_PEER_ID:
		_reject_incoming(sender_id, "authority-required", "Only peer 1 may receive rider hellos.")
		return false
	if sender_id != Contract.HOST_PEER_ID and not _transport_peers.is_empty() and not _transport_peers.has(sender_id):
		_reject_incoming(sender_id, "unknown-peer", "Hello sender is not connected to this host.")
		return false
	if _accepted_hellos.has(sender_id):
		_reject_incoming(sender_id, "already-joined", "This peer already completed its hello handshake.")
		return false
	var sanitized := Contract.sanitize_hello(payload)
	if not bool(sanitized.ok):
		var error: Dictionary = sanitized.get("error", {})
		_reject_hello(sender_id, str(error.get("code", "invalid-message")), str(error.get("message", "Payload was rejected.")))
		return false
	var hello := (sanitized.value as Dictionary).duplicate(true)
	if not _local_hello.is_empty() and str(hello.room_id) != str(_local_hello.room_id):
		_reject_hello(sender_id, "room-mismatch", "Client and host selected different rooms.")
		return false
	if _accepted_hellos.size() >= Contract.MAX_PLAYERS:
		_reject_hello(sender_id, "room-full", "The wind circle already has eight riders.")
		return false
	# The game's room decides too (it may be full, or refuse the rider). A peer
	# it refuses is never accepted, so it can never be "connected" without a
	# rider in the room.
	if admit.is_valid() and sender_id != Contract.HOST_PEER_ID:
		var admission: Dictionary = admit.call(sender_id, hello.duplicate(true))
		if not bool(admission.get("ok", false)):
			_reject_hello(sender_id, str(admission.get("code", "join-failed")), str(admission.get("message", "The room refused this rider.")))
			return false
	_accepted_hellos[sender_id] = hello.duplicate(true)
	# Accept first: anything announced to the game (a snapshot to the new
	# rider) must reach the client after it knows it is connected.
	if is_authority() and sender_id != Contract.HOST_PEER_ID:
		_rpc_accept_hello.rpc_id(sender_id, hello)
	peer_joined.emit(sender_id)
	hello_received.emit(sender_id, hello.duplicate(true))
	return true


# Refuses a peer's hello: it hears why, and is then disconnected rather than
# left connected and waiting forever in its handshake.
func _reject_hello(peer_id: int, code: String, message: String) -> void:
	_reject_incoming(peer_id, code, message)
	if is_authority() and peer_id > Contract.HOST_PEER_ID and _transport != null and is_inside_tree():
		var transport := _transport
		# A moment's grace lets the reliable error reach the client first.
		get_tree().create_timer(REJECT_DISCONNECT_SECONDS).timeout.connect(func() -> void:
			if _transport == transport and _transport_peers.has(peer_id):
				transport.disconnect_peer(peer_id))


func _handle_command_from(sender_id: int, payload: Variant, receiver_is_authority: bool) -> bool:
	if not receiver_is_authority:
		_reject_incoming(sender_id, "authority-required", "Commands must be submitted to peer 1.")
		return false
	if sender_id < Contract.HOST_PEER_ID or not _accepted_hellos.has(sender_id):
		_reject_incoming(sender_id, "hello-required", "Send a valid hello before game input.")
		return false
	var sanitized := Contract.sanitize_command(payload)
	if not bool(sanitized.ok):
		_report_contract_error(sender_id, sanitized, true)
		return false
	command_received.emit(sender_id, (sanitized.value as Dictionary).duplicate(true))
	return true


func _handle_snapshot_from(sender_id: int, payload: Variant, receiver_is_authority: bool) -> bool:
	if receiver_is_authority or sender_id != Contract.HOST_PEER_ID:
		_reject_incoming(sender_id, "unauthorized-snapshot", "Only peer 1 may deliver snapshots to clients.")
		return false
	if not Contract.snapshot_is_valid(payload):
		_reject_incoming(sender_id, "invalid-snapshot", "Snapshot did not match the native schema.")
		return false
	snapshot_received.emit((payload as Dictionary).duplicate(true))
	return true


func _handle_event_from(sender_id: int, payload: Variant, receiver_is_authority: bool) -> bool:
	if receiver_is_authority or sender_id != Contract.HOST_PEER_ID:
		_reject_incoming(sender_id, "unauthorized-event", "Only peer 1 may deliver game events to clients.")
		return false
	if not payload is Dictionary or (payload as Dictionary).is_empty():
		_reject_incoming(sender_id, "invalid-event", "Game event payload is malformed.")
		return false
	event_received.emit((payload as Dictionary).duplicate(true))
	return true


func _handle_protocol_error_from(
	sender_id: int,
	code: String,
	message: String,
	receiver_is_authority: bool
) -> bool:
	if receiver_is_authority or sender_id != Contract.HOST_PEER_ID:
		_reject_incoming(sender_id, "unauthorized-error", "Only peer 1 may deliver protocol errors to clients.")
		return false
	var safe_code := code.strip_edges().substr(0, 48)
	var safe_message := message.strip_edges().substr(0, 180)
	if safe_code.is_empty() or safe_message.is_empty():
		_reject_incoming(sender_id, "invalid-error", "Protocol error payload is malformed.")
		return false
	protocol_error.emit(get_local_peer_id(), safe_code, safe_message)
	# Refused during the handshake: the host will not accept this hello, so
	# stop waiting for it, and say why.
	if _status == STATUS_HANDSHAKING:
		go_offline("The host refused to join: %s" % safe_message)
	return true


func _connect_multiplayer_signals() -> void:
	if not multiplayer.peer_connected.is_connected(_on_transport_peer_connected):
		multiplayer.peer_connected.connect(_on_transport_peer_connected)
	if not multiplayer.peer_disconnected.is_connected(_on_transport_peer_disconnected):
		multiplayer.peer_disconnected.connect(_on_transport_peer_disconnected)
	if not multiplayer.connected_to_server.is_connected(_on_connected_to_server):
		multiplayer.connected_to_server.connect(_on_connected_to_server)
	if not multiplayer.connection_failed.is_connected(_on_connection_failed):
		multiplayer.connection_failed.connect(_on_connection_failed)
	if not multiplayer.server_disconnected.is_connected(_on_server_disconnected):
		multiplayer.server_disconnected.connect(_on_server_disconnected)


func _on_transport_peer_connected(peer_id: int) -> void:
	_transport_peers[peer_id] = true


func _on_transport_peer_disconnected(peer_id: int) -> void:
	_transport_peers.erase(peer_id)
	if _accepted_hellos.erase(peer_id):
		peer_left.emit(peer_id)


func _on_connected_to_server() -> void:
	if _role != Role.CLIENT or _hello_sent:
		return
	_hello_sent = true
	_set_status(STATUS_HANDSHAKING, "Connected; waiting for host hello acceptance")
	_rpc_submit_hello.rpc_id(Contract.HOST_PEER_ID, _local_hello.duplicate(true))


func _on_connection_failed() -> void:
	if _role != Role.CLIENT:
		return
	_report_local_error("connection-failed", "The host connection failed.")
	go_offline("Could not reach the host.")


func _on_server_disconnected() -> void:
	if _role != Role.CLIENT:
		return
	_report_local_error("server-disconnected", "The host closed the session.")
	go_offline("The host left the session.")


func _close_transport() -> void:
	if _transport != null:
		var closing_peer := _transport
		_transport = null
		if is_inside_tree() and multiplayer.multiplayer_peer == closing_peer:
			multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
		closing_peer.close()


func _make_hello(display_name: String, color: String, room_id: String) -> Dictionary:
	return {
		"protocol": Contract.PROTOCOL_VERSION,
		"name": display_name,
		"color": color,
		"room_id": room_id,
	}


func _set_status(next_status: String, detail: String) -> void:
	if _status == next_status and _status_detail == detail:
		return
	_status = next_status
	_status_detail = detail
	status_changed.emit(_status, _status_detail)


func _report_contract_error(peer_id: int, result: Dictionary, deliver_to_peer := false) -> void:
	var error: Dictionary = result.get("error", {})
	_reject_incoming(peer_id, str(error.get("code", "invalid-message")), str(error.get("message", "Payload was rejected.")), deliver_to_peer)


func _reject_incoming(peer_id: int, code: String, message: String, deliver_to_peer := true) -> void:
	var safe_code := code.strip_edges().substr(0, 48)
	var safe_message := message.strip_edges().substr(0, 180)
	protocol_error.emit(peer_id, safe_code, safe_message)
	if deliver_to_peer and is_authority() and peer_id > Contract.HOST_PEER_ID and _transport_peers.has(peer_id):
		_rpc_deliver_protocol_error.rpc_id(peer_id, safe_code, safe_message)


func _report_local_error(code: String, message: String) -> void:
	protocol_error.emit(get_local_peer_id(), code, message)
