class_name NetworkGameplayBridge
extends Node

## Runtime bridge connecting explicit multiplayer transport, host room
## authority, the local WindSurfer, presentation-only remote riders, and
## multiplayer HUD. Offline mode stays inert for local solo play.

const Contract := preload("res://network/network_contract.gd")
const ActivityCatalogScript := preload("res://gameplay/activity_catalog.gd")
const SessionScript := preload("res://network/multiplayer_session.gd")
const InputSourceScript := preload("res://network/local_input_source.gd")
const RemoteRiderScript := preload("res://network/remote_rider.gd")
const NativeGameServerScript := preload("res://gameplay/native_game_server.gd")
const SEA_NAMES: Array = preload("res://core/game_settings.gd").SEA_NAMES
const PauseScript := preload("res://core/pause.gd")

## Seconds between host snapshot broadcasts or solo snapshot updates.
const SNAPSHOT_PERIOD := 1.0 / float(Contract.SNAPSHOT_HZ)

## Emitted with detached copies of the match header and full snapshot after each update.
signal match_updated(match_state: Dictionary, snapshot: Dictionary)
## Emitted when the bridge transitions between offline, setup, local, hosting, or connected states.
signal activity_status_changed(status: String, detail: String)

## Child transport node managing host and client WebSocket peers.
var session: MultiplayerSession
## Child input sampler emitting bounded 30 Hz rider and combat commands.
var input_source: LocalInputSource

var _server: NativeGameServer
var _player: WindSurfer
var _hud: MultiplayerHUD
var _remote_root: Node3D
var _effects_root: Node3D
var _storm_marker: MeshInstance3D
var _remote_riders: Dictionary = {}
var _projectile_nodes: Dictionary = {}
var _pickup_nodes: Dictionary = {}
var _spawn_origin := Vector3.ZERO
var _gale_route: Array[Dictionary] = []
var _snapshot_elapsed := 0.0
var _last_local_eliminated := false
var _solo_activity := false
var _pending_activity := "freeride"
var _local_activity_player_id := ""
# The host's sea condition last shown in a client's status, or -1.
var _host_sea := -1
# Milliseconds the player has held a solo room (Settings, photo mode), taken
# off the wall clock so the bot, the match timer and respawns all wait.
var _room_held_ms := 0
# When the current hold began, or -1 while the room runs.
var _room_held_since_ms := -1


## Binds the local rider, multiplayer HUD, remote rider container, spawn origin,
## and Gale Run checkpoint route.
func configure(
	player: WindSurfer,
	hud: MultiplayerHUD,
	remote_parent: Node3D,
	spawn_origin: Vector3,
	gale_route: Array[Dictionary]
) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = player
	_hud = hud
	_remote_root = remote_parent
	_spawn_origin = spawn_origin
	_gale_route = gale_route.duplicate(true)
	_ensure_children()
	_connect_hud()
	_connect_session()
	_hud.set_network_status(session.get_status(), session.get_status_detail())


func _physics_process(delta: float) -> void:
	if _server == null and session != null and session.is_online() and not session.is_authority() and _player != null and is_instance_valid(_player):
		for rider in _remote_riders.values():
			if is_instance_valid(rider):
				(rider as RemoteRider).cast_wind_shadow(_player.wind_field)
	if _server == null or (not _solo_activity and (session == null or not session.is_authority())):
		return
	if _solo_room_held():
		return
	var now_ms := _room_now_ms()
	var local_id := _local_activity_player_id if _solo_activity else str(session.get_local_peer_id())
	if not local_id.is_empty() and _player != null and is_instance_valid(_player) and _server.players.has(local_id):
		# The local rider is simulated here, so first take back what the room
		# did to it (a respawn, a knockback), then write its pose.
		_apply_handback(_server.take_handback(local_id))
		_server.set_authority_transform(local_id, _player.global_position, _player.global_rotation.y, _player.velocity, not _player.is_wiped_out)
	var events := _server.step(now_ms, delta)
	for event_value in events:
		var event := event_value as Dictionary
		if not event.is_empty():
			if _solo_activity:
				_on_event_received(event)
			else:
				session.broadcast_event(event)
	_snapshot_elapsed += maxf(delta, 0.0)
	if _snapshot_elapsed >= SNAPSHOT_PERIOD:
		_snapshot_elapsed = fmod(_snapshot_elapsed, SNAPSHOT_PERIOD)
		var snapshot := _server.snapshot(now_ms)
		if _solo_activity:
			_apply_snapshot(snapshot)
		else:
			session.broadcast_snapshot(snapshot)


# Applies the room's move or push to the locally simulated host (or solo)
# rider: a teleport places it (and resets it to riding, as a respawn should),
# and an impulse adds to its velocity.
func _apply_handback(handback: Dictionary) -> void:
	if handback.is_empty():
		return
	if handback.has("teleport"):
		var teleport := handback.teleport as Dictionary
		# reset_to_spawn sheets the sail for the spawn heading, so the rider
		# keeps that heading: only its position comes from the room, and the
		# next written pose tells the room which way it faces.
		_player.reset_to_spawn()
		_player.global_position = teleport.position as Vector3
		_player.velocity = Vector3.ZERO
	elif handback.has("impulse"):
		_player.velocity = (_player.velocity as Vector3) + (handback.impulse as Vector3)


# The room's clock: the wall clock, less any time the player held a solo room.
# Online, nothing local holds the host's clock.
func _room_now_ms() -> int:
	var now := Time.get_ticks_msec()
	var held := _room_held_ms
	if _room_held_since_ms >= 0:
		held += now - _room_held_since_ms
	return now - held


# True while the player holds a solo room. Tracks how long, so the room
# resumes exactly where it stopped.
func _solo_room_held() -> bool:
	var held := _solo_activity and PauseScript.held_by_player_for(self)
	var now := Time.get_ticks_msec()
	if held and _room_held_since_ms < 0:
		_room_held_since_ms = now
	elif not held and _room_held_since_ms >= 0:
		_room_held_ms += now - _room_held_since_ms
		_room_held_since_ms = -1
	return held


# Pickups and the Storm Crown ring ride the sea every frame, so on Big Wave
# Sets they stay on the surface instead of hiding under crests or hanging over
# troughs. A client sails the host's sea, so it draws them where the host's
# riders meet them.
func _process(_delta: float) -> void:
	if _player == null or not is_instance_valid(_player) or _player.wind_field == null:
		return
	var field := _player.wind_field
	var time := field.simulation_time_seconds
	for node_value in _pickup_nodes.values():
		var node := node_value as Node3D
		if is_instance_valid(node) and node.visible:
			var calm := node.get_meta("calm_position", Vector3.ZERO) as Vector3
			var water: float = field.waves.sample_at(calm, time).height
			node.global_position = Vector3(calm.x, calm.y + water - GameConfig.WATER_LEVEL, calm.z)
	if _storm_marker != null and _storm_marker.visible:
		field.waves.apply_to(_storm_marker.material_override as ShaderMaterial, time)


## Closes any active solo or online session, clears remote presentation, and
## returns the bridge to offline mode.
func go_offline() -> void:
	_leave_session()
	if session != null:
		session.go_offline()
	if _hud != null:
		_hud.set_network_status("offline", "Choose an activity to play")
	activity_status_changed.emit("offline", "Offline")


# Everything a session leaves behind is cleared, however it ended: the
# player choosing to leave, Host or Join replacing it, or the session
# dropping (the host leaving, a refused join). Remote riders, shots and
# pickups go, the local rider moves again, and nothing follows the host.
func _leave_session() -> void:
	_stop_following_host()
	_server = null
	_solo_activity = false
	_local_activity_player_id = ""
	_snapshot_elapsed = 0.0
	_last_local_eliminated = false
	if input_source != null:
		input_source.set_active(false)
	if _player != null and is_instance_valid(_player):
		_player.set_physics_process(true)
	_clear_network_presentation()


## Opens host/join connection setup for a multiplayer-capable `activity_id`.
func prepare_multiplayer_activity(activity_id: String) -> bool:
	if not bool(ActivityCatalogScript.find(activity_id).get("multiplayer_supported", false)):
		return false
	_pending_activity = activity_id
	if _hud != null:
		_hud.open_connection_setup(activity_id)
	activity_status_changed.emit("setup", "Choose Host or Join for %s" % ActivityCatalogScript.title(activity_id))
	return true


## Starts an authority-backed `activity_id` locally with an in-process server and Squall bot.
func start_solo_activity(activity_id: String, options: Dictionary = {}) -> bool:
	if not bool(ActivityCatalogScript.find(activity_id).get("authority_backed", false)):
		return false
	go_offline()
	_pending_activity = activity_id
	_solo_activity = true
	_local_activity_player_id = "1"
	_server = _make_server(options)
	var hello := {
		"protocol": Contract.PROTOCOL_VERSION,
		"name": str(options.get("name", "Rider")),
		"color": str(options.get("color", Contract.COLORS[0])),
		"room_id": str(options.get("room_id", Contract.DEFAULT_ROOM_ID)),
	}
	var joined := _server.join_peer(1, hello, _room_now_ms())
	if not bool(joined.get("ok", false)):
		go_offline()
		return false
	_server.reconcile_solo_bot(_room_now_ms())
	_hud.set_network_status("local", "Solo with Squall bot")
	_hud.set_local_player_id(_local_activity_player_id)
	input_source.set_active(true)
	_start_pending_mode(1)
	_apply_snapshot(_server.snapshot(_room_now_ms()))
	activity_status_changed.emit("local", "Solo activity running")
	return true


## Submits a rematch command to the active local or hosted authority.
func request_rematch() -> void:
	_on_local_command({"type": "rematch"})


## Returns true while running an authority-backed activity locally without a socket.
func is_solo_activity() -> bool:
	return _solo_activity


func _ensure_children() -> void:
	if session == null:
		session = SessionScript.new()
		session.name = "MultiplayerSession"
		add_child(session)
	if input_source == null:
		input_source = InputSourceScript.new()
		input_source.name = "LocalInputSource"
		input_source.configure(_player)
		input_source.command_ready.connect(_on_local_command)
		add_child(input_source)
	if _effects_root == null:
		_effects_root = Node3D.new()
		_effects_root.name = "NetworkGameplayPresentation"
		_remote_root.add_child(_effects_root)
		_build_storm_marker()


func _connect_hud() -> void:
	if not _hud.host_requested.is_connected(_on_host_requested):
		_hud.host_requested.connect(_on_host_requested)
	if not _hud.join_requested.is_connected(_on_join_requested):
		_hud.join_requested.connect(_on_join_requested)
	if not _hud.offline_requested.is_connected(go_offline):
		_hud.offline_requested.connect(go_offline)
	if not _hud.command_requested.is_connected(_on_local_command):
		_hud.command_requested.connect(_on_local_command)


func _connect_session() -> void:
	session.admit = _admit_peer
	if not session.status_changed.is_connected(_on_status_changed):
		session.status_changed.connect(_on_status_changed)
	if not session.hello_received.is_connected(_on_hello_received):
		session.hello_received.connect(_on_hello_received)
	if not session.command_received.is_connected(_on_command_received):
		session.command_received.connect(_on_command_received)
	if not session.peer_joined.is_connected(_on_peer_joined):
		session.peer_joined.connect(_on_peer_joined)
	if not session.peer_left.is_connected(_on_peer_left):
		session.peer_left.connect(_on_peer_left)
	if not session.snapshot_received.is_connected(_apply_snapshot):
		session.snapshot_received.connect(_apply_snapshot)
	if not session.event_received.is_connected(_on_event_received):
		session.event_received.connect(_on_event_received)
	if not session.protocol_error.is_connected(_on_protocol_error):
		session.protocol_error.connect(_on_protocol_error)


func _make_server(options: Dictionary = {}) -> NativeGameServer:
	var mode_options := {"gale_run": {"route": _gale_route.duplicate(true)}}
	return NativeGameServerScript.new({
		"room_id": str(options.get("room_id", Contract.DEFAULT_ROOM_ID)),
		"spawn_origin": _spawn_origin,
		"modes": mode_options,
		"wind_field": _player.wind_field if _player != null else null,
		"rail_source": _grind_rails,
		"body_factory": _make_host_rider_body,
	})


func _grind_rails() -> Array:
	return get_tree().get_nodes_in_group("grind_rail") if is_inside_tree() else []


# A collision body for a rider the host simulates. It hits islands and ramps
# (layer 1) like the local rider, but sits on no layer, so riders never block
# each other. The server frees it when the rider leaves.
func _make_host_rider_body() -> CharacterBody3D:
	var body := CharacterBody3D.new()
	body.name = "HostRiderBody"
	body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	body.collision_layer = 0
	body.collision_mask = 1
	body.add_child(WindSurfer.make_board_collision())
	add_child(body, true)
	return body


func _start_pending_mode(peer_id: int) -> void:
	if _server == null or not bool(ActivityCatalogScript.find(_pending_activity).get("authority_backed", false)):
		return
	var result := _server.handle_command(peer_id, {"type": "join-mode", "mode": _pending_activity}, _room_now_ms())
	if result.has("error"):
		var error := result.error as Dictionary
		_hud.show_protocol_error(str(error.get("code", "mode-start-failed")), str(error.get("message", "The activity could not start.")))


func _on_host_requested(options: Dictionary) -> void:
	_leave_session()
	_server = _make_server(options)
	var error := session.host(
		int(options.get("port", 8910)),
		str(options.get("name", "Rider")),
		str(options.get("color", Contract.COLORS[0])),
		str(options.get("room_id", Contract.DEFAULT_ROOM_ID))
	)
	if error != OK:
		_server = null


func _on_join_requested(options: Dictionary) -> void:
	_leave_session()
	var error := session.join(
		str(options.get("address", "127.0.0.1")),
		int(options.get("port", 8910)),
		str(options.get("name", "Rider")),
		str(options.get("color", Contract.COLORS[0])),
		str(options.get("room_id", Contract.DEFAULT_ROOM_ID))
	)
	if error != OK:
		input_source.set_active(false)


func _on_status_changed(status: String, detail: String) -> void:
	_hud.set_network_status(status, detail)
	activity_status_changed.emit(status, detail)
	if status == session.STATUS_OFFLINE:
		# However the session ended, nothing of it stays on screen or in control.
		_leave_session()
	elif status in [session.STATUS_HOSTING, session.STATUS_CONNECTED]:
		input_source.set_active(true)


# The session asks before accepting a remote rider's hello: the rider joins
# the room here, or the session refuses and disconnects it.
func _admit_peer(peer_id: int, hello: Dictionary) -> Dictionary:
	if _server == null:
		return {"ok": false, "code": "no-room", "message": "The host has no room open."}
	var result := _server.join_peer(peer_id, hello, _room_now_ms())
	if bool(result.get("ok", false)):
		return {"ok": true}
	var error := result.get("error", {}) as Dictionary
	return {"ok": false, "code": str(error.get("code", "join-failed")), "message": str(error.get("message", "The room rejected this rider."))}


func _on_hello_received(peer_id: int, hello: Dictionary) -> void:
	if not session.is_authority() or _server == null:
		return
	# Remote riders already joined through _admit_peer, while the host's own joins here.
	if not _server.has_peer(peer_id):
		var result := _server.join_peer(peer_id, hello, _room_now_ms())
		if not bool(result.get("ok", false)):
			var error := result.get("error", {}) as Dictionary
			session.send_protocol_error(peer_id, str(error.get("code", "join-failed")), str(error.get("message", "The room rejected this rider.")))
			return
	if peer_id == session.get_local_peer_id():
		_hud.set_local_player_id(str(peer_id))
	_server.reconcile_solo_bot(_room_now_ms())
	if peer_id == session.get_local_peer_id():
		_start_pending_mode(peer_id)
	session.broadcast_snapshot(_server.snapshot(_room_now_ms()))


func _on_peer_joined(peer_id: int) -> void:
	if not session.is_authority() and peer_id == session.get_local_peer_id():
		_hud.set_local_player_id(str(peer_id))
		input_source.set_active(true)


func _on_peer_left(peer_id: int) -> void:
	if session.is_authority() and _server != null:
		_server.disconnect_peer(peer_id)
		_server.reconcile_solo_bot(_room_now_ms())
		return
	if peer_id == session.get_local_peer_id():
		input_source.set_active(false)
	_free_presentation_node(_remote_riders, str(peer_id))


func _on_command_received(peer_id: int, command: Dictionary) -> void:
	if not session.is_authority() or _server == null:
		return
	var result := _server.handle_command(peer_id, command, _room_now_ms())
	if result.has("error"):
		var error := result.error as Dictionary
		session.send_protocol_error(peer_id, str(error.get("code", "command-rejected")), str(error.get("message", "Command was rejected.")))
	for event_value in result.get("events", []):
		var event := event_value as Dictionary
		if not event.is_empty():
			session.broadcast_event(event)


func _on_local_command(command: Dictionary) -> void:
	if _solo_activity and _server != null:
		var result := _server.handle_command(1, command, _room_now_ms())
		if result.has("error"):
			var error := result.error as Dictionary
			_hud.show_protocol_error(str(error.get("code", "command-rejected")), str(error.get("message", "Command was rejected.")))
		for event_value in result.get("events", []):
			var event := event_value as Dictionary
			if not event.is_empty():
				_on_event_received(event)
		_apply_snapshot(_server.snapshot(_room_now_ms()))
	elif session != null and session.is_online():
		session.submit_command(command)


func _apply_snapshot(snapshot: Dictionary) -> void:
	if not _solo_activity and session.is_online() and not session.is_authority():
		_follow_host_world(snapshot.get("world", {}) as Dictionary)
	var local_id := _local_activity_player_id if _solo_activity else str(session.get_local_peer_id())
	if local_id == "0":
		return
	_hud.set_local_player_id(local_id)
	_hud.apply_snapshot(snapshot)
	input_source.apply_snapshot(snapshot, local_id)
	_reconcile_local(snapshot, local_id)
	_sync_remote_riders(snapshot, local_id)
	_sync_projectiles(snapshot)
	_sync_pickups(snapshot)
	_sync_storm_marker(snapshot)
	match_updated.emit((snapshot.get("match", {}) as Dictionary).duplicate(true), snapshot.duplicate(true))


# A client sails the host's clock, wind and sea condition and shows the host's
# weather, so its predicted rider and the host's copy of it ride the same water.
# The world's clock is half a round trip old when it arrives, and this
# client's input reaches the host half a round trip after it is sailed, so
# the client runs a whole round trip ahead of the received clock: the host
# then simulates each input on the wind and waves the client predicted it on.
func _follow_host_world(world: Dictionary) -> void:
	if world.is_empty() or _player == null or _player.wind_field == null:
		return
	if not _player.wind_field.apply_host_state(world, input_source.round_trip_seconds) or not world.has("weather"):
		return
	var director := _weather_director()
	if director != null:
		director.follow_host_weather(_player.wind_field.weather)
	var sea := _player.wind_field.waves.sea_condition
	if sea != _host_sea:
		_host_sea = sea
		_hud.set_network_status(session.get_status(), "%s • Host's sea: %s" % [session.get_status_detail(), SEA_NAMES[sea]])


# Offline, the local weather and the player's own sea condition apply again.
func _stop_following_host() -> void:
	_host_sea = -1
	if _player != null and _player.wind_field != null:
		_player.wind_field.stop_following_host()
	var director := _weather_director()
	if director != null:
		director.follow_host_weather({})


func _weather_director() -> WeatherDirector:
	return get_tree().get_first_node_in_group("weather_director") as WeatherDirector if is_inside_tree() else null


func _on_event_received(event: Dictionary) -> void:
	# Events are immediate feedback, while canonical state still arrives in snapshots.
	# Keep the event available for diagnostics without letting presentation mutate
	# authority or duplicate score/damage logic.
	set_meta("last_network_event", event.duplicate(true))


func _on_protocol_error(peer_id: int, code: String, message: String) -> void:
	set_meta("last_protocol_error_peer", peer_id)
	# The host refusing another peer (a stranger in the wrong room) is that
	# peer's news, not the host player's.
	if session != null and session.is_authority() and peer_id > Contract.HOST_PEER_ID:
		return
	_hud.show_protocol_error(code, message)


func _reconcile_local(snapshot: Dictionary, local_id: String) -> void:
	var players := snapshot.players as Dictionary
	var local_state := players.get(local_id, {}) as Dictionary
	if local_state.is_empty() or _player == null or not is_instance_valid(_player):
		return
	var health := local_state.health as Dictionary
	var eliminated := bool(health.get("eliminated", false))
	var match_state := snapshot.match as Dictionary
	# The same table the host's room uses, so prediction freezes exactly when
	# the host holds this rider.
	var policy := Contract.phase_policy(str(match_state.get("mode", "")), str(match_state.get("phase", "idle")))
	_player.set_physics_process(not eliminated and not bool(policy.rider_locked))
	if int((local_state.inventory as Dictionary).get("tailwind_until_ms", -1)) > int(snapshot.server_time_ms):
		# A tailwind pickup keeps boost full, as the host does for remote riders.
		_player.boost_charge = 1.0
	var transform_state := local_state.transform as Dictionary
	var target_position := transform_state.position as Vector3
	var target_yaw := float(transform_state.yaw)
	if not _solo_activity and not session.is_authority():
		var distance := _player.global_position.distance_to(target_position)
		_player.global_position = target_position if distance > 15.0 else _player.global_position.lerp(target_position, 0.18)
		var rotation := _player.global_rotation
		rotation.y = lerp_angle(rotation.y, target_yaw, 0.18)
		_player.global_rotation = rotation
		_player.velocity = (_player.velocity as Vector3).lerp(transform_state.velocity as Vector3, 0.16)
	# A client's respawn arrives in the snapshot. The host's or a solo
	# player's arrives through the room's hand-back (_apply_handback), which
	# alone resets that rider, so it is reset once with one heading.
	var drives_room := _solo_activity or (session != null and session.is_authority())
	if _last_local_eliminated and not eliminated and not drives_room:
		_player.reset_to_spawn()
		_player.global_position = target_position
	_last_local_eliminated = eliminated


func _sync_remote_riders(snapshot: Dictionary, local_id: String) -> void:
	var players := snapshot.players as Dictionary
	var present: Dictionary = {}
	var remote_parent: Node3D = _remote_root if _remote_root != null else _effects_root
	for player_id_value in players.keys():
		var player_id := str(player_id_value)
		if player_id == local_id:
			continue
		present[player_id] = true
		var rider := _remote_riders.get(player_id, null) as RemoteRider
		if rider == null or not is_instance_valid(rider):
			rider = RemoteRiderScript.new()
			rider.name = "RemoteRider_%s" % player_id.validate_node_name()
			remote_parent.add_child(rider)
			_remote_riders[player_id] = rider
		rider.apply_player_snapshot(players[player_id] as Dictionary)
	for player_id_value in _remote_riders.keys():
		var player_id := str(player_id_value)
		if not present.has(player_id):
			_free_presentation_node(_remote_riders, player_id)


func _sync_projectiles(snapshot: Dictionary) -> void:
	var present: Dictionary = {}
	for projectile_value in snapshot.get("projectiles", []):
		var projectile := projectile_value as Dictionary
		var projectile_id := str(projectile.get("id", ""))
		if projectile_id.is_empty():
			continue
		present[projectile_id] = true
		var node := _projectile_nodes.get(projectile_id, null) as MeshInstance3D
		if node == null or not is_instance_valid(node):
			node = _make_orb(str(projectile.get("weapon", "gale-orb")))
			node.name = "Projectile_%s" % projectile_id.validate_node_name()
			_effects_root.add_child(node)
			_projectile_nodes[projectile_id] = node
		node.global_position = projectile.get("position", Vector3.ZERO) as Vector3
	for projectile_id_value in _projectile_nodes.keys():
		var projectile_id := str(projectile_id_value)
		if not present.has(projectile_id):
			_free_presentation_node(_projectile_nodes, projectile_id)


func _sync_pickups(snapshot: Dictionary) -> void:
	var present: Dictionary = {}
	for pickup_value in snapshot.get("pickups", []):
		var pickup := pickup_value as Dictionary
		var pickup_id := str(pickup.get("id", ""))
		if pickup_id.is_empty():
			continue
		present[pickup_id] = true
		var node := _pickup_nodes.get(pickup_id, null) as MeshInstance3D
		if node == null or not is_instance_valid(node):
			node = _make_pickup(str(pickup.get("kind", "ammo")))
			node.name = "Pickup_%s" % pickup_id.validate_node_name()
			_effects_root.add_child(node)
			_pickup_nodes[pickup_id] = node
			node.global_position = pickup.get("position", Vector3.ZERO) as Vector3
		# _process floats the pickup on the sea at the host's height above calm water.
		node.set_meta("calm_position", pickup.get("position", Vector3.ZERO) as Vector3)
		node.visible = bool(pickup.get("active", false))
	for pickup_id_value in _pickup_nodes.keys():
		var pickup_id := str(pickup_id_value)
		if not present.has(pickup_id):
			_free_presentation_node(_pickup_nodes, pickup_id)


func _build_storm_marker() -> void:
	_storm_marker = MeshInstance3D.new()
	_storm_marker.name = "StormCrownZone"
	var mesh := TorusMesh.new()
	mesh.inner_radius = 32.8
	mesh.outer_radius = 34.0
	mesh.rings = 12
	mesh.ring_segments = 64
	_storm_marker.mesh = mesh
	# Like the board's wake, the ring is displaced by the same wave field as the
	# ocean mesh, so every part of it rides the swell beneath it.
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled, world_vertex_coords;
""" + WaveSurface.shader_code() + """
uniform vec4 ring_color : source_color = vec4(0.55, 0.28, 0.95, 0.58);

void vertex() {
	VERTEX.y += surface(VERTEX.xz).x;
}

void fragment() {
	ALBEDO = ring_color.rgb;
	ALPHA = ring_color.a;
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	_storm_marker.material_override = material
	_storm_marker.extra_cull_margin = WaveSurface.MAX_DISPLACEMENT
	_storm_marker.visible = false
	_effects_root.add_child(_storm_marker)


func _sync_storm_marker(snapshot: Dictionary) -> void:
	var match_state := snapshot.match as Dictionary
	var active := str(match_state.get("mode", "")) == "storm-crown" and str(match_state.get("phase", "")) in ["countdown", "active"]
	_storm_marker.visible = active
	if not active:
		return
	var started_at := int(match_state.get("started_at_ms", snapshot.server_time_ms))
	# Through the countdown the zone waits where the round starts it.
	var centre := StormCrownAuthority.zone_at(started_at, maxi(int(snapshot.server_time_ms), started_at))
	# The ring's 0.6 m tube floats just clear of calm water.
	_storm_marker.global_position = Vector3(centre.x, 0.62, centre.z)


func _make_orb(weapon: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := SphereMesh.new()
	mesh.radius = 0.7 if weapon == "gale-orb" else 0.25
	mesh.height = mesh.radius * 2.0
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.45, 0.9, 1.0)
	material.emission_enabled = true
	material.emission = Color(0.25, 0.75, 1.0)
	material.emission_energy_multiplier = 2.4
	mesh.material = material
	node.mesh = mesh
	return node


func _make_pickup(kind: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	var mesh := CylinderMesh.new()
	mesh.top_radius = 0.7
	mesh.bottom_radius = 0.9
	mesh.height = 1.1
	var material := StandardMaterial3D.new()
	material.albedo_color = {
		"health": Color(0.35, 0.95, 0.55),
		"tailwind": Color(0.45, 0.85, 1.0),
		"weapon": Color(0.95, 0.65, 0.25),
	}.get(kind, Color(0.85, 0.78, 0.42)) as Color
	material.emission_enabled = true
	material.emission = material.albedo_color * 0.55
	mesh.material = material
	node.mesh = mesh
	# Its colour says what it gives, so the style pass must not read "tailwind"
	# as a wind cue and repaint it.
	node.set_meta("presentation_effect", "pickup")
	return node


func _free_presentation_node(registry: Dictionary, item_id: String) -> void:
	var node := registry.get(item_id, null) as Node
	registry.erase(item_id)
	if node != null and is_instance_valid(node):
		node.queue_free()


func _clear_network_presentation() -> void:
	for player_id_value in _remote_riders.keys():
		_free_presentation_node(_remote_riders, str(player_id_value))
	for item_id_value in _projectile_nodes.keys():
		_free_presentation_node(_projectile_nodes, str(item_id_value))
	for item_id_value in _pickup_nodes.keys():
		_free_presentation_node(_pickup_nodes, str(item_id_value))
	if _storm_marker != null:
		_storm_marker.visible = false
