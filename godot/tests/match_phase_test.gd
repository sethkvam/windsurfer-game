extends "res://tests/test_case.gd"

## A room's match lifecycle follows declared rules: only the host changes or
## restarts the activity, results move on to the next round by themselves,
## riders eliminated before a round take part in it, one table says what each
## phase allows, and a rider leaving a Warboard does not flip it back into a
## countdown.

const ServerScript := preload("res://gameplay/native_game_server.gd")
const Contract := preload("res://network/network_contract.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_only_the_host_changes_the_activity()
	_test_results_advance_on_their_own()
	_test_eliminated_riders_take_part()
	_test_phase_policy()
	_test_leaving_a_warboard_keeps_it_running()
	if _failures.is_empty():
		print("PASS match_phase_test: host-only activity changes, results advance, eliminated riders take part, one phase policy, Warboard phase kept on leave")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_only_the_host_changes_the_activity() -> void:
	var server := _room()
	server.join_peer(2, _hello("Ivo"), 0)
	var from_client := server.handle_command(2, {"type": "join-mode", "mode": "storm-crown"}, 0)
	_expect(str((from_client.get("error", {}) as Dictionary).get("code", "")) == "host-only", "a client cannot change the room's activity")
	_expect(str(server.snapshot(0).match.mode) == "open-world", "the room keeps its activity")
	var from_host := server.handle_command(1, {"type": "join-mode", "mode": "storm-crown"}, 0)
	_expect(bool(from_host.get("ok", false)) and str(server.snapshot(0).match.mode) == "storm-crown", "the host starts an activity")
	var restart := server.handle_command(2, {"type": "join-mode", "mode": "storm-crown"}, 100)
	_expect(str((restart.get("error", {}) as Dictionary).get("code", "")) == "host-only", "a client cannot restart a running activity")
	var rematch := server.handle_command(2, {"type": "rematch"}, 100)
	_expect(str((rematch.get("error", {}) as Dictionary).get("code", "")) == "host-only", "a client cannot request a rematch")
	# A host rematch mid-round restarts nothing, so it revives nobody either.
	var downed := server.players["2"] as Dictionary
	server.step(200, 0.1)
	downed.health.current = 0
	downed.health.eliminated = true
	downed.health.respawn_at_ms = 5000
	server.handle_command(1, {"type": "rematch"}, 300)
	_expect(bool(downed.health.eliminated), "a rematch press mid-round does not revive anyone")


func _test_results_advance_on_their_own() -> void:
	var server := _room()
	server.handle_command(1, {"type": "join-mode", "mode": "gale-run"}, 0)
	server.set_authority_transform("1", Vector3.ZERO, 0.0, Vector3.ZERO)
	server.step(0, 0.0)
	server.set_authority_transform("1", Vector3(20.0, 0.0, 0.0), 0.0, Vector3.ZERO)
	server.step(100, 0.1)
	_expect(str(server.snapshot(100).match.phase) == "results", "the race ends in results")
	server.step(100 + Contract.RESULTS_HOLD_MS - 200, 0.1)
	_expect(str(server.snapshot(100 + Contract.RESULTS_HOLD_MS - 200).match.phase) == "results", "results stay up for their hold")
	var later := 200 + Contract.RESULTS_HOLD_MS
	server.step(later, 0.1)
	var phase := str(server.snapshot(later).match.phase)
	_expect(phase in ["countdown", "active"], "then the next round starts by itself (%s)" % phase)


func _test_eliminated_riders_take_part() -> void:
	var server := _room()
	server.join_peer(2, _hello("Ivo"), 0)
	var downed := server.players["2"] as Dictionary
	downed.health.current = 0
	downed.health.eliminated = true
	downed.health.respawn_at_ms = 3000
	server.handle_command(1, {"type": "join-mode", "mode": "storm-crown"}, 0)
	_expect(not bool((server.players["2"] as Dictionary).health.eliminated), "an eliminated rider is back for the round")
	_expect((server.snapshot(0).match.scores as Dictionary).has("2"), "and is in the round's scores")


func _test_phase_policy() -> void:
	for phase in ["countdown", "results"]:
		var policy := Contract.phase_policy("gale-run", phase)
		_expect(bool(policy.rider_locked) and not bool(policy.combat) and not bool(policy.bot_fire), "%s holds riders and stops all combat" % phase)
	var board := Contract.phase_policy("warboard", "active")
	_expect(bool(board.rider_locked) and not bool(board.bot_fire), "bots never shoot riders held for the Warboard")
	var racing := Contract.phase_policy("gale-run", "active")
	_expect(not bool(racing.rider_locked) and bool(racing.combat) and bool(racing.bot_fire), "a running race allows everything")


func _test_leaving_a_warboard_keeps_it_running() -> void:
	var server := _room()
	server.join_peer(2, _hello("Ivo"), 0)
	server.join_peer(3, _hello("Ana"), 0)
	server.handle_command(1, {"type": "join-mode", "mode": "warboard"}, 0)
	var running := ModeAuthority.WARBOARD_COUNTDOWN_MS + 500
	server.step(running, 0.1)
	_expect(str(server.snapshot(running).match.phase) == "active", "the Warboard is under way")
	server.disconnect_peer(3)
	_expect(str(server.snapshot(running).match.phase) == "active", "a rider leaving does not flip the board back into a countdown")


func _room() -> NativeGameServer:
	var route: Array[Dictionary] = [
		{"id": "start", "label": "Start", "position": Vector3.ZERO, "radius": 3.0},
		{"id": "finish", "label": "Finish", "position": Vector3(20.0, 0.0, 0.0), "radius": 3.0},
	]
	var server := ServerScript.new({
		"room_id": "shared",
		"modes": {"gale_run": {"route": route, "countdown_ms": 0, "maximum_duration_ms": 10_000}},
	})
	server.join_peer(1, _hello("Mira"), 0)
	return server


func _hello(display_name: String) -> Dictionary:
	return {"protocol": Contract.PROTOCOL_VERSION, "name": display_name, "color": "coral", "room_id": "shared"}


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL match_phase_test: " + message)
