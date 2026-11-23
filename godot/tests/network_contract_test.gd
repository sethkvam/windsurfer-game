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
		"jump": true,
		"boost": false,
	})
	_expect(bool(input.ok), "bounded input is accepted")
	_expect(not bool(input.value.grab_left) and not bool(input.value.signature), "missing trick fields default to released")
	_expect(Kit.from_dict(input.value.kit).equals(Kit.new()), "a missing kit defaults to the freeride, the all-round sail and Balanced handling")
	for choice in ["board_type", "sail_size", "sailing_realism"]:
		var unknown := (input.value as Dictionary).duplicate(true)
		unknown.kit[choice] = 99
		_expect(not bool(Contract.sanitize_command(unknown).ok), "an unknown %s is rejected, not clamped" % choice)
	var trick := Contract.sanitize_command({
		"type": "input",
		"sequence": 9,
		"delta": 1.0 / 30.0,
		"steer": 0.25,
		"sail": -0.6,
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
	_expect(Kit.from_dict(snapshot.players["2"].kit).equals(Kit.new()), "a snapshot player carries its kit, the default until input says otherwise")
	player.health.current = 0
	_expect(int(snapshot.players["2"].health.current) == 100, "snapshot is detached from authority state")
	var with_world := snapshot.duplicate(true)
	with_world.world = "flat"
	_expect(not Contract.snapshot_is_valid(with_world), "a snapshot whose world is not a dictionary is rejected")
	_test_wrong_types_are_denied(input.value as Dictionary, fire.value as Dictionary, snapshot)

	if _failures.is_empty():
		print("PASS network_contract_test: bounded commands and detached snapshots")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


## Every typed field, sent as an array, dictionary, string or null, is a clean
## denial: the suite fails a test on any script error, so a sanitizer that
## converts the value with int(), float() or bool() fails here.
func _test_wrong_types_are_denied(input: Dictionary, fire: Dictionary, snapshot: Dictionary) -> void:
	var wrong_types := [[1], {"value": 1}, "1", null]
	var duel := {"type": "warboard-duel-input", "sequence": 3, "delta": 1.0 / 30.0, "move": Vector2(0.5, 0.0), "fire": true}
	var hello := {"protocol": Contract.PROTOCOL_VERSION, "name": "Mira", "color": "violet"}
	var cases := [
		[input, ["sequence", "delta", "steer", "sail", "jump", "boost", "grab_left", "grab_right", "signature", "pump"]],
		[fire, ["sequence", "client_time_ms"]],
		[duel, ["sequence", "delta", "fire"]],
	]
	_expect(bool(Contract.sanitize_command(duel).ok) and bool(Contract.sanitize_hello(hello).ok), "the duel input and hello the cases start from are valid")
	for case: Array in cases:
		var valid: Dictionary = case[0]
		for field: String in case[1]:
			for wrong: Variant in wrong_types:
				var command := valid.duplicate(true)
				command[field] = wrong
				_expect(not bool(Contract.sanitize_command(command).ok), "%s %s sent as %s is denied" % [valid.type, field, type_string(typeof(wrong))])
	for wrong: Variant in wrong_types:
		var label := type_string(typeof(wrong))
		for choice in ["board_type", "sail_size", "sailing_realism"]:
			var command := input.duplicate(true)
			command.kit = {choice: wrong}
			_expect(not bool(Contract.sanitize_command(command).ok), "a kit %s sent as %s is denied" % [choice, label])
		if not wrong is Dictionary:
			var command := input.duplicate(true)
			command.kit = wrong
			_expect(not bool(Contract.sanitize_command(command).ok), "a kit sent as %s is denied" % label)
		var bad_hello := hello.duplicate(true)
		bad_hello.protocol = wrong
		_expect(not bool(Contract.sanitize_hello(bad_hello).ok), "a hello protocol sent as %s is denied" % label)
		for field in ["schema_version", "tick", "server_time_ms"]:
			var bad_snapshot := snapshot.duplicate(true)
			bad_snapshot[field] = wrong
			_expect(not Contract.snapshot_is_valid(bad_snapshot), "a snapshot %s sent as %s is invalid" % [field, label])
		# Clients read these player fields straight from a snapshot the
		# contract has passed, so a wrong type is the contract's to reject.
		for path: Array in [["transform", "yaw"], ["transform", "position"], ["health", "current"], ["health", "eliminated"],
				["identity", "is_bot"], ["last_processed_input"], ["last_input_at_ms"], ["score"], ["sail_up"], ["kit"],
				["inventory"], ["inventory", "weapons", "zephyr-rifle", "ammo"]]:
			if wrong is Dictionary and path.back() in ["kit", "inventory"]:
				continue
			var bad_snapshot := snapshot.duplicate(true)
			var holder: Dictionary = bad_snapshot.players["2"]
			for key: String in path.slice(0, path.size() - 1):
				holder = holder[key]
			holder[path.back()] = wrong
			_expect(not Contract.snapshot_is_valid(bad_snapshot), "a snapshot player's %s sent as %s is invalid" % [".".join(path), label])


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL network_contract_test: " + message)
