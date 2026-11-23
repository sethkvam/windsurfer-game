extends "res://tests/test_case.gd"

## The host's own rider is simulated locally and written into the room each
## frame. What the room does to it (a respawn, a knockback) is handed back to
## the local rider instead of being overwritten by the next written pose. A
## remote rider that respawns is placed at once rather than gliding there.

const ServerScript := preload("res://gameplay/native_game_server.gd")
const Contract := preload("res://network/network_contract.gd")
const RemoteRiderScript := preload("res://network/remote_rider.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_respawn_is_handed_back()
	_test_knockback_is_handed_back()
	await _test_remote_rider_snaps_on_respawn()
	await _test_solo_rider_respawns_at_its_spawn()
	await _test_host_rider_reports_its_sail()
	if _failures.is_empty():
		print("PASS host_handback_test: the room's respawn and knockback reach the locally simulated host rider; remote riders snap on respawn; the room reports the host rider's sail")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_respawn_is_handed_back() -> void:
	var server := _room()
	var death_spot := Vector3(60.0, 0.0, -40.0)
	server.set_authority_transform("1", death_spot, 0.0, Vector3.ZERO)
	_expect(server.take_handback("1").is_empty(), "nothing to hand back while the room leaves the rider alone")
	var host := server.players["1"] as Dictionary
	host.health.current = 0
	host.health.eliminated = true
	host.health.respawn_at_ms = 3000
	server.step(3000, 0.05)
	_expect(not bool(host.health.eliminated), "the room respawns the host on its deadline")
	var handback := server.take_handback("1")
	_expect(handback.has("teleport"), "the respawn is handed back as a teleport (%s)" % [handback])
	if handback.has("teleport"):
		var position: Vector3 = handback.teleport.position
		_expect(position.distance_to(death_spot) > 1.0, "to the respawn point, not the death spot")
	_expect(server.take_handback("1").is_empty(), "a hand-back is taken once")


func _test_knockback_is_handed_back() -> void:
	var server := _room()
	server.set_authority_transform("1", Vector3(10.0, 0.0, 0.0), 0.0, Vector3(4.0, 0.0, 0.0))
	# Any room writer that pushes the rider: a combat hit's knockback, a Storm
	# Crown gust or wave.
	var transform_state := (server.players["1"] as Dictionary).transform as Dictionary
	transform_state.velocity = (transform_state.velocity as Vector3) + Vector3(0.0, 0.0, 6.0)
	var handback := server.take_handback("1")
	_expect(handback.has("impulse") and (handback.impulse as Vector3).is_equal_approx(Vector3(0.0, 0.0, 6.0)), "a push is handed back as an impulse (%s)" % [handback])


func _test_remote_rider_snaps_on_respawn() -> void:
	var rider = RemoteRiderScript.new()
	rider.build_on_ready = false
	root.add_child(rider)
	await process_frame
	var player := Contract.make_player("7", "Mira", "violet", false, Vector3(50.0, 0.0, 50.0))
	player.health.eliminated = true
	rider.apply_player_snapshot(player)
	var respawned := Contract.make_player("7", "Mira", "violet", false, Vector3(2.0, 0.0, 3.0))
	rider.apply_player_snapshot(respawned)
	_expect(rider.global_position.distance_to(Vector3(2.0, 0.0, 3.0)) < 0.01, "a remote rider that respawns appears at its spawn, not gliding from where it fell")
	rider.queue_free()


## In the running game: a solo player eliminated far out on the water comes
## back at the room's respawn point, not where they fell.
func _test_solo_rider_respawns_at_its_spawn() -> void:
	var game: Node = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	await process_frame
	var bridge := game.get_node("NetworkGameplayBridge")
	var player: WindSurfer = game.get_node("WindSurfer")
	_expect(bool(bridge.start_solo_activity("storm-crown")), "a solo Storm Crown starts")
	paused = false
	await physics_frame
	var server: NativeGameServer = bridge.get("_server")
	var local_id := str(bridge.get("_local_activity_player_id"))
	var spawn: Vector3 = (server.players[local_id] as Dictionary).transform.position
	player.global_position = spawn + Vector3(80.0, 0.0, 80.0)
	await physics_frame
	var host := server.players[local_id] as Dictionary
	var resets := [0]
	root.get_node("GameEvents").run_reset.connect(func() -> void: resets[0] += 1)
	var spawn_yaw: float = player.sim.spawn_transform.basis.get_euler().y
	host.health.current = 0
	host.health.eliminated = true
	host.health.respawn_at_ms = 0
	for _frame in 20:
		await physics_frame
	_expect(not bool(host.health.eliminated), "the room respawns the solo player")
	_expect(resets[0] == 1, "the respawn resets the rider once, not twice (%d)" % resets[0])
	_expect(absf(angle_difference(player.global_rotation.y, spawn_yaw)) < 0.05, "facing its spawn heading, which its sail is sheeted for")
	_expect(Vector2(player.global_position.x, player.global_position.z).distance_to(Vector2(spawn.x, spawn.z)) < 20.0, "the local rider is back near its spawn, not 113 m away where it fell (%.1f m)" % Vector2(player.global_position.x, player.global_position.z).distance_to(Vector2(spawn.x, spawn.z)))
	bridge.go_offline()
	game.queue_free()
	await process_frame


## In the running game: the room's snapshot of the host's own rider says its
## sail is down while it is wiped out, so clients stop casting its wind shadow.
func _test_host_rider_reports_its_sail() -> void:
	var game: Node = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	await process_frame
	var bridge := game.get_node("NetworkGameplayBridge")
	var player: WindSurfer = game.get_node("WindSurfer")
	_expect(bool(bridge.start_solo_activity("storm-crown")), "a solo Storm Crown starts")
	paused = false
	await physics_frame
	await physics_frame
	var server: NativeGameServer = bridge.get("_server")
	var local_id := str(bridge.get("_local_activity_player_id"))
	var sailing := server.snapshot(0).players[local_id] as Dictionary
	_expect(not player.is_wiped_out and bool(sailing.get("sail_up", false)), "the host's sailing rider has its sail up (%s)" % [sailing.get("sail_up")])
	player.sim.begin_wipeout(Vector3.RIGHT * 10.0, 400.0)
	await physics_frame
	await physics_frame
	var wiped := server.snapshot(0).players[local_id] as Dictionary
	_expect(player.is_wiped_out and not bool(wiped.get("sail_up", true)), "the host's wiped-out rider has its sail down (%s)" % [wiped.get("sail_up")])
	bridge.go_offline()
	game.queue_free()
	await process_frame


func _room() -> NativeGameServer:
	var server := ServerScript.new({"room_id": "shared"})
	server.join_peer(1, {"protocol": Contract.PROTOCOL_VERSION, "name": "Mira", "color": "coral", "room_id": "shared"}, 0)
	return server


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL host_handback_test: " + message)
