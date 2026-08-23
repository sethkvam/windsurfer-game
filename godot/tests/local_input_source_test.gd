extends SceneTree

const Contract := preload("res://network/network_contract.gd")
const InputSourceScript := preload("res://network/local_input_source.gd")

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


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL local_input_source_test: " + message)
