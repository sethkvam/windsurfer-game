extends SceneTree

const Contract := preload("res://network/network_contract.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	var hello := Contract.sanitize_hello({
		"protocol": Contract.PROTOCOL_VERSION,
		"name": "  Mira  ",
		"color": "violet",
		"room_id": "shared",
	})
	_expect(bool(hello.ok), "valid hello is accepted")
	_expect(str(hello.value.name) == "Mira", "hello name is canonicalized")
	_expect(not bool(Contract.sanitize_hello({"protocol": 99, "name": "Mira"}).ok), "protocol mismatch is rejected")

	var input := Contract.sanitize_command({
		"type": "input",
		"sequence": 7,
		"delta": 1.0 / 60.0,
		"steer": -0.5,
		"sail": 0.75,
		"aim_yaw": 0.4,
		"aim_pitch": -0.2,
		"jump": true,
		"boost": false,
	})
	_expect(bool(input.ok), "bounded input is accepted")
	_expect(not bool(Contract.sanitize_command({
		"type": "input",
		"sequence": 8,
		"delta": 1.0 / 60.0,
		"steer": 9.0,
		"sail": 0.0,
		"aim_yaw": 0.0,
		"aim_pitch": 0.0,
	}).ok), "out-of-range client input is rejected")

	var fire := Contract.sanitize_command({
		"type": "fire",
		"sequence": 2,
		"weapon": "zephyr-rifle",
		"origin": Vector3(70.0, 1.0, 0.0),
		"direction": Vector3(0.0, 0.0, 4.0),
		"client_time_ms": 1000,
	})
	_expect(bool(fire.ok), "valid shot intent is accepted")
	_expect((fire.value.direction as Vector3).is_equal_approx(Vector3.FORWARD * -1.0), "shot direction is normalized")

	var player := Contract.make_player("2", "Mira", "coral", false, Vector3(4.0, 1.0, 8.0))
	var snapshot := Contract.make_snapshot(
		3,
		1200,
		"shared",
		{"2": player},
		[],
		[],
		Contract.default_match()
	)
	_expect(Contract.snapshot_is_valid(snapshot), "canonical snapshot validates")
	player.health.current = 0
	_expect(int(snapshot.players["2"].health.current) == 100, "snapshot is detached from authority state")

	if _failures.is_empty():
		print("PASS network_contract_test: bounded commands and detached snapshots")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL network_contract_test: " + message)
