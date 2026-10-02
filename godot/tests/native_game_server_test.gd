extends SceneTree

const Contract := preload("res://network/network_contract.gd")
const ServerScript := preload("res://gameplay/native_game_server.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	_test_room_movement_combat_and_snapshots()
	_test_integrated_modes()
	_test_buffered_input_presses_and_sail_sign()
	if _failures.is_empty():
		print("PASS native_game_server_test: room authority integrates movement, combat, pickups, and modes")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_room_movement_combat_and_snapshots() -> void:
	var server := ServerScript.new({"room_id": "shared"})
	var first := server.join_peer(1, _hello("Mira", "coral"), 1000)
	var second := server.join_peer(2, _hello("Ivo", "ocean"), 1000)
	_expect(bool(first.ok) and bool(second.ok), "two peers join one authoritative room")
	_expect(not bool(server.join_peer(3, {"protocol": 99, "name": "Bad"}, 1000).ok), "invalid hello never enters room state")

	var input := _input(0, -1.0)
	_expect(not server.handle_command(2, input, 1000).has("error"), "bounded remote input is accepted")
	var before := ((server.players["2"] as Dictionary).transform as Dictionary).position as Vector3
	server.step(1050, 0.05)
	var after := ((server.players["2"] as Dictionary).transform as Dictionary).position as Vector3
	_expect(after.distance_to(before) > 0.0, "host simulates a remote rider from intent")
	var stale := server.handle_command(2, input, 1060)
	_expect(str((stale.error as Dictionary).code) == "stale-input", "input sequence cannot be replayed")

	server.set_authority_transform("1", Vector3(70.0, 1.0, 0.0), 0.0, Vector3.ZERO)
	server.set_authority_transform("2", Vector3(70.0, 1.0, -15.0), 0.0, Vector3.ZERO)
	for index in 3:
		var now_ms := 1200 + index * 360
		var result := server.handle_command(1, {
			"type": "fire",
			"sequence": index,
			"weapon": "zephyr-rifle",
			"origin": Vector3(70.0, 1.0, 0.0),
			"direction": Vector3(0.0, 0.0, -1.0),
			"client_time_ms": now_ms,
		}, now_ms)
		_expect(not result.has("error"), "server accepts authoritative rifle shot %d" % (index + 1))
	var target_health := (server.players["2"] as Dictionary).health as Dictionary
	_expect(bool(target_health.eliminated), "server-owned damage eliminates after three rifle hits")
	_expect(int((server.players["1"] as Dictionary).score) == 100, "elimination score is host-owned")
	var respawn_at := int(target_health.respawn_at_ms)
	server.step(respawn_at, 0.05)
	_expect(not bool(((server.players["2"] as Dictionary).health as Dictionary).eliminated), "host respawns the eliminated rider on its deadline")

	var snapshot := server.snapshot(respawn_at)
	_expect(Contract.snapshot_is_valid(snapshot), "integrated room emits the shared snapshot schema")
	_expect((snapshot.pickups as Array).size() == 5, "combat pickups are replicated")
	(server.players["1"] as Dictionary).score = 999
	_expect(int(snapshot.players["1"].score) == 100, "snapshot is detached from later room mutation")


func _test_integrated_modes() -> void:
	var route: Array[Dictionary] = [
		{"id": "start", "label": "Start", "position": Vector3.ZERO, "radius": 3.0},
		{"id": "finish", "label": "Finish", "position": Vector3(20.0, 0.0, 0.0), "radius": 3.0},
	]
	var server := ServerScript.new({
		"modes": {"gale_run": {"route": route, "countdown_ms": 0, "maximum_duration_ms": 10_000}},
	})
	server.join_peer(1, _hello("Mira", "violet"), 0)
	var start := server.handle_command(1, {"type": "join-mode", "mode": "gale-run"}, 0)
	_expect(bool(start.get("ok", false)), "Gale Run starts through the integrated room command")
	server.set_authority_transform("1", Vector3.ZERO, 0.0, Vector3.ZERO)
	server.step(0, 0.0)
	server.set_authority_transform("1", Vector3(10.0, 0.0, 10.0), 0.0, Vector3.ZERO)
	server.step(100, 0.1)
	server.set_authority_transform("1", Vector3(20.0, 0.0, 0.0), 0.0, Vector3.ZERO)
	server.step(200, 0.1)
	_expect(str(server.snapshot(200).match.phase) == "results", "Gale Run authority completes from host-observed checkpoints")

	var warboard := server.handle_command(1, {"type": "join-mode", "mode": "warboard"}, 300)
	_expect(bool(warboard.get("ok", false)), "Warboard starts through the same room seam")
	var state := server.snapshot(300).warboard as Dictionary
	_expect((state.get("pieces", []) as Array).size() == 10, "complete Warboard state replicates ten initial pieces")
	var open_world := server.handle_command(1, {"type": "join-mode", "mode": "open-world"}, 400)
	_expect(not open_world.has("error") and str(server.snapshot(400).match.mode) == "open-world", "room can return safely to open world")


func _test_buffered_input_presses_and_sail_sign() -> void:
	var server := ServerScript.new({"room_id": "shared"})
	server.join_peer(1, _hello("Mira", "coral"), 1000)
	server.join_peer(2, _hello("Ivo", "ocean"), 1000)
	var rider := (server.players["2"] as Dictionary).transform as Dictionary
	var jump := _input(0, 0.0)
	jump.jump = true
	server.handle_command(2, jump, 1000)
	server.handle_command(2, _input(1, 0.0), 1010)
	server.step(1033, 1.0 / 30.0)
	_expect((rider.velocity as Vector3).y > 0.0, "a jump survives a newer command arriving before the host simulates it")
	rider.position = (rider.position as Vector3) * Vector3(1.0, 0.0, 1.0)
	rider.velocity = Vector3.ZERO
	server.step(1066, 1.0 / 30.0)
	_expect((rider.velocity as Vector3).y <= 0.0, "a simulated jump does not repeat while the command is held")

	rider.velocity = Vector3.ZERO
	server.handle_command(2, _input(2, 1.0), 1070)
	server.step(1100, 1.0 / 30.0)
	_expect(is_zero_approx(Vector2((rider.velocity as Vector3).x, (rider.velocity as Vector3).z).length()), "pushing the sail away (+1) does not power the rider")
	server.handle_command(2, _input(3, -1.0), 1110)
	server.step(1133, 1.0 / 30.0)
	_expect(Vector2((rider.velocity as Vector3).x, (rider.velocity as Vector3).z).length() > 0.0, "pulling the sail in (-1) powers the rider, matching RiderIntent.sail")


func _hello(display_name: String, color: String) -> Dictionary:
	return {"protocol": Contract.PROTOCOL_VERSION, "name": display_name, "color": color, "room_id": "shared"}


func _input(sequence: int, sail: float) -> Dictionary:
	return {
		"type": "input",
		"sequence": sequence,
		"delta": 1.0 / 30.0,
		"steer": 0.0,
		"sail": sail,
		"aim_yaw": 0.0,
		"aim_pitch": 0.0,
		"jump": false,
		"boost": false,
		"interact": false,
	}


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL native_game_server_test: " + message)
