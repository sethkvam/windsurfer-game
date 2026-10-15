extends "res://tests/test_case.gd"

const Contract := preload("res://network/network_contract.gd")
const InputSourceScript := preload("res://network/local_input_source.gd")
const ServerScript := preload("res://gameplay/native_game_server.gd")

var _failures: Array[String] = []
var _commands: Array[Dictionary] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var player := Node3D.new()
	player.position = Vector3(70.0, 1.0, 8.0)
	player.rotation.y = 0.4
	root.add_child(player)
	var source := InputSourceScript.new()
	source.command_ready.connect(func(command: Dictionary) -> void: _commands.append(command))
	root.add_child(source)
	await process_frame
	source.configure(player)
	source.set_active(true)
	source.call("_emit_movement", 1.0 / 30.0)
	_expect(_commands.size() == 1, "one sampled tick emits one input command")
	if not _commands.is_empty():
		_expect(bool(Contract.sanitize_command(_commands[0]).ok), "sampled input satisfies the shared contract")
	var fire := source.make_fire_intent(1200)
	_expect(bool(Contract.sanitize_command(fire).ok), "fire intent satisfies the shared contract")
	_expect((fire.origin as Vector3).is_equal_approx(player.global_position), "fire origin follows local prediction")
	_expect((fire.direction as Vector3).is_equal_approx(-player.global_transform.basis.z), "fire direction follows rider heading")

	await _test_press_between_sends(source)
	_test_sail_matches_rider_intent(source)
	_test_round_trip(source)

	var native_player := Contract.make_player("2", "Mira", "coral")
	var match_state := Contract.default_match("warboard")
	match_state.phase = "active"
	var warboard := {"duel": {"phase": "active"}}
	var snapshot := Contract.make_snapshot(1, 1200, "shared", {"2": native_player}, [], [], match_state, warboard)
	source.apply_snapshot(snapshot, "2")
	_commands.clear()
	source.call("_emit_movement", 1.0 / 30.0)
	_expect(_commands.size() == 1 and str(_commands[0].type) == "warboard-duel-input", "active Warboard duel redirects controls to duel intent")
	if not _commands.is_empty():
		_expect(bool(Contract.sanitize_command(_commands[0]).ok), "duel input satisfies the shared contract")

	if _failures.is_empty():
		print("PASS local_input_source_test: bounded 30 Hz sailing, combat, and duel intent")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


## The round trip is the time from sending an input to the snapshot that
## processed it, less the time the host held it before that snapshot.
func _test_round_trip(source: LocalInputSource) -> void:
	var server := ServerScript.new({"room_id": "shared"})
	server.join_peer(2, {"protocol": Contract.PROTOCOL_VERSION, "name": "Mira", "color": "coral", "room_id": "shared"}, 0)
	source.set_active(true)
	_commands.clear()
	source.call("_emit_movement", 1.0 / 30.0)
	var sent_ms := Time.get_ticks_msec()
	server.handle_command(2, _commands[0], 5000)
	# Sent 120 ms before the snapshot arrives, 20 ms of it waiting on the host.
	source.apply_snapshot(server.snapshot(5020), "2", sent_ms + 120)
	_expect(absf(source.round_trip_seconds - 0.1) <= 0.002, "the first input measures a 100 ms round trip (%.3f s)" % source.round_trip_seconds)
	source.apply_snapshot(server.snapshot(5070), "2", sent_ms + 400)
	_expect(absf(source.round_trip_seconds - 0.1) <= 0.002, "a later snapshot of the same input measures nothing new")
	source.call("_emit_movement", 1.0 / 30.0)
	sent_ms = Time.get_ticks_msec()
	server.handle_command(2, _commands[1], 6000)
	source.apply_snapshot(server.snapshot(6000), "2", sent_ms + 300)
	_expect(absf(source.round_trip_seconds - 0.12) <= 0.002, "a slower trip moves the estimate a tenth of the way (%.3f s)" % source.round_trip_seconds)
	source.set_active(true)
	_expect(source.round_trip_seconds == 0.0, "a new session measures afresh")


## A tap that starts and ends between two 30 Hz sends reaches the next command
## exactly once (A8). The test drives the source's tick by hand so the press
## lands deterministically on a tick that does not send.
func _test_press_between_sends(source: LocalInputSource) -> void:
	source.set_physics_process(false)
	source.set_active(true)
	_commands.clear()
	Input.action_press("jump")
	await physics_frame
	source._physics_process(0.001)
	_expect(_commands.is_empty(), "a tick before the send period emits nothing")
	Input.action_release("jump")
	await physics_frame
	source._physics_process(1.0 / 30.0)
	_expect(_commands.size() == 1 and bool(_commands[0].jump), "a jump tapped between sends reaches the next command")
	await physics_frame
	source._physics_process(1.0 / 30.0)
	_expect(_commands.size() == 2 and not bool(_commands[1].jump), "a sent jump is not repeated")
	source.set_physics_process(true)


func _test_sail_matches_rider_intent(source: LocalInputSource) -> void:
	var intent := RiderIntent.new()
	for action in ["sail_out", "sail_in"]:
		Input.action_press(action)
		intent.sample_local_input()
		_commands.clear()
		source.call("_emit_movement", 1.0 / 30.0)
		Input.action_release(action)
		_expect(not _commands.is_empty() and is_equal_approx(float(_commands[0].sail), intent.sail), "%s samples the same sail sign as RiderIntent" % action)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL local_input_source_test: " + message)
