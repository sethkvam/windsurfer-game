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
	await _test_shared_buttons_follow_combat(source)
	source.configure(player)
	source.set_active(true)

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


## Pad Y is both Reset Board and Cycle Weapon, pad X both Signature and
## Reload. While combat is live for the local player, such a press counts only
## as the combat action; keyboard R still resets, and once combat ends (a
## countdown, or the session closing) Y resets and X fires the signature again.
func _test_shared_buttons_follow_combat(source: LocalInputSource) -> void:
	var field := WindField.new()
	root.add_child(field)
	field.set_physics_process(false)
	var rider := WindSurfer.new()
	rider.configure(field)
	root.add_child(rider)
	rider.set_physics_process(false)
	source.set_physics_process(false)
	source.configure(rider)
	source.set_active(true)
	var players := {"2": Contract.make_player("2", "Mira", "coral")}
	var gale_run := Contract.default_match("gale-run")
	gale_run.phase = "active"
	source.apply_snapshot(Contract.make_snapshot(1, 1000, "shared", players, [], [], gale_run), "2")
	var pad_y := InputEventJoypadButton.new()
	pad_y.button_index = JOY_BUTTON_Y
	var pad_x := InputEventJoypadButton.new()
	pad_x.button_index = JOY_BUTTON_X
	var key_r := InputEventKey.new()
	key_r.physical_keycode = KEY_R

	var press := await _press(source, rider, pad_y)
	_expect(not press.reset and "select-weapon" in press.types, "in Gale Run pad Y cycles the weapon without resetting the board (reset %s, sent %s)" % [press.reset, press.types])
	press = await _press(source, rider, pad_x)
	_expect(not press.signature and "reload" in press.types, "in Gale Run pad X reloads without the signature (signature %s, sent %s)" % [press.signature, press.types])
	press = await _press(source, rider, key_r)
	_expect(press.reset, "in Gale Run keyboard R, which only resets, still resets the board")

	gale_run.phase = "countdown"
	source.apply_snapshot(Contract.make_snapshot(2, 1100, "shared", players, [], [], gale_run), "2")
	press = await _press(source, rider, pad_x)
	_expect(press.signature, "with combat held for the countdown, pad X fires the signature")
	gale_run.phase = "active"
	source.apply_snapshot(Contract.make_snapshot(3, 1200, "shared", players, [], [], gale_run), "2")
	source.set_active(false)
	press = await _press(source, rider, pad_y)
	_expect(press.reset, "after the session closes, pad Y resets the board again")
	source.set_physics_process(true)
	rider.queue_free()
	field.queue_free()


## Presses `event` on the next physics tick the rider samples and the source
## sends on, then releases it. Reports whether the rider reset to its spawn,
## whether the sent input carried the signature, and the command types sent.
func _press(source: LocalInputSource, rider: WindSurfer, event: InputEvent) -> Dictionary:
	var spawn := rider.sim.spawn_transform.origin
	rider.global_position = spawn + Vector3(40.0, 0.0, 0.0)
	_commands.clear()
	await _parse(event, true)
	rider._physics_process(1.0 / 60.0)
	source._physics_process(1.0 / 30.0)
	await _parse(event, false)
	var types: Array[String] = []
	var signature := false
	for command in _commands:
		types.append(str(command.type))
		if str(command.type) == "input":
			signature = bool(command.signature)
	return {"reset": rider.global_position.distance_to(spawn) < 1.0, "signature": signature, "types": types}


## Godot applies queued input events between frames, so a press parsed now
## reaches the first physics tick after this frame ends; resumes in that tick.
func _parse(event: InputEvent, pressed: bool) -> void:
	var copy := event.duplicate() as InputEvent
	copy.pressed = pressed
	Input.parse_input_event(copy)
	await process_frame
	await physics_frame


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
