extends "res://tests/test_case.gd"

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
	_expect(not bool(input.value.grab_left) and not bool(input.value.signature), "missing trick fields default to released")
	_expect(int(input.value.realism) == Contract.DEFAULT_REALISM, "missing realism defaults to Balanced handling")
	var unknown_realism := (input.value as Dictionary).duplicate()
	unknown_realism.realism = 7
	_expect(not bool(Contract.sanitize_command(unknown_realism).ok), "an unknown realism level is rejected")
	_expect(int(input.value.sail_size) == Contract.DEFAULT_SAIL_SIZE, "missing sail size defaults to the all-round sail")
	var unknown_sail := (input.value as Dictionary).duplicate()
	unknown_sail.sail_size = 3
	_expect(not bool(Contract.sanitize_command(unknown_sail).ok), "an unknown sail size is rejected")
	_expect(int(input.value.board) == Contract.DEFAULT_BOARD, "missing board defaults to the freeride")
	var unknown_board := (input.value as Dictionary).duplicate()
	unknown_board.board = Contract.BOARDS
	_expect(not bool(Contract.sanitize_command(unknown_board).ok), "an unknown board is rejected")
	_expect(Contract.BOARDS == BoardTypes.BOARDS.size(), "the contract knows every board in the quiver")
	var trick := Contract.sanitize_command({
		"type": "input",
		"sequence": 9,
		"delta": 1.0 / 30.0,
		"steer": 0.25,
		"sail": -0.6,
		"aim_yaw": 0.0,
		"aim_pitch": 0.0,
		"jump": true,
		"boost": true,
		"grab_left": true,
		"grab_right": false,
		"signature": true,
		"pump": true,
	})
	var intent := RiderIntent.new()
	Contract.fill_rider_intent(trick.value as Dictionary, intent)
	_expect(is_equal_approx(intent.steer, 0.25) and is_equal_approx(intent.sail, -0.6), "input axes copy into RiderIntent unchanged")
	_expect(intent.jump and intent.boost and intent.grab_left and not intent.grab_right and intent.signature and intent.pump and not intent.reset, "input carries jump, boost, grabs, signature, and pump into RiderIntent")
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
	_expect(int(snapshot.players["2"].sail_size) == Contract.DEFAULT_SAIL_SIZE, "a snapshot player carries its sail size, the all-round sail until input says otherwise")
	player.health.current = 0
	_expect(int(snapshot.players["2"].health.current) == 100, "snapshot is detached from authority state")
	var with_world := snapshot.duplicate(true)
	with_world.world = "flat"
	_expect(not Contract.snapshot_is_valid(with_world), "a snapshot whose world is not a dictionary is rejected")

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
