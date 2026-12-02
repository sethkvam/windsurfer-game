extends "res://tests/test_case.gd"

const Contract := preload("res://network/network_contract.gd")
const MultiplayerHUDScript := preload("res://ui/multiplayer_hud.gd")
const ServerScript := preload("res://gameplay/native_game_server.gd")

var _failures: Array[String] = []
var _host_options: Dictionary = {}
var _commands: Array[Dictionary] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var hud := MultiplayerHUDScript.new()
	hud.host_requested.connect(func(options: Dictionary) -> void: _host_options = options)
	hud.command_requested.connect(func(command: Dictionary) -> void: _commands.append(command))
	root.add_child(hud)
	await process_frame

	_expect(hud.find_child("MultiplayerLobby", true, false) is PanelContainer, "multiplayer lobby is composed")
	_expect(not (hud.find_child("MultiplayerLobby", true, false) as PanelContainer).visible, "offline startup does not force a connection dialog")
	_expect(str((hud.find_child("NetworkStatus", true, false) as Label).text).begins_with("Offline"), "offline startup is explicit")
	hud.call("_request_host")
	_expect(int(_host_options.get("port", 0)) == 8910, "host intent carries the configured port")

	var player := Contract.make_player("2", "Mira", "coral", false, Vector3(70.0, 1.0, 0.0))
	var match_state := Contract.default_match("warboard")
	match_state.phase = "active"
	match_state.scores = {"2": 400}
	var warboard := {
		"pieces": [
			{"id": "sun-crown", "team": "sun", "kind": "crown", "square": Vector2i(2, 4), "alive": true},
			{"id": "storm-crown", "team": "storm", "kind": "crown", "square": Vector2i(2, 0), "alive": true},
		],
		"turn": "sun",
		"winner": "",
		"duel": {},
	}
	var snapshot := Contract.make_snapshot(4, 2000, "shared", {"2": player}, [], [], match_state, warboard)
	hud.set_network_status("connected", "Joined shared")
	hud.set_local_player_id("2")
	hud.apply_snapshot(snapshot)
	_expect((hud.find_child("CombatHUD", true, false) as PanelContainer).visible, "connected combat HUD is visible")
	_expect((hud.find_child("WarboardPanel", true, false) as PanelContainer).visible, "Warboard snapshot opens the tactical board")
	hud.call("_on_warboard_square", Vector2i(2, 4))
	hud.call("_on_warboard_square", Vector2i(2, 3))
	_expect(_commands.size() == 1, "Warboard selection emits one move intent")
	if not _commands.is_empty():
		_expect(_commands[0] == {"type": "warboard-move", "piece_id": "sun-crown", "to": Vector2i(2, 3)}, "Warboard move retains piece and target")

	_test_storm_warnings(hud)

	if _failures.is_empty():
		print("PASS multiplayer_hud_test: explicit connection shell, combat HUD, Warboard intent, and Storm Crown hazard warnings")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


## The room's snapshots carry no hazard fields: a peer reads the coming gust or
## wave from the round's start and the snapshot's host clock. A snapshot the
## host sends inside a gust's warning window warns before the impact.
func _test_storm_warnings(hud: MultiplayerHUD) -> void:
	var server := ServerScript.new({"room_id": "storm"})
	server.join_peer(1, {"protocol": Contract.PROTOCOL_VERSION, "name": "Mira", "color": "coral"}, 0)
	server.handle_command(1, {"type": "join-mode", "mode": "storm-crown"}, 0)
	var started_at := int(server.snapshot(0).match.started_at_ms)
	server.step(started_at, 0.0)
	var warning := hud.find_child("StormWarning", true, false) as Label
	_expect(warning != null, "the combat HUD has a Storm Crown warning line")
	if warning == null:
		return
	hud.set_local_player_id("1")
	hud.apply_snapshot(server.snapshot(started_at + 2000))
	_expect(not warning.visible, "no warning while the storm is calm")
	var gust_at := started_at + StormCrownAuthority.GUST_PERIOD_MS
	hud.apply_snapshot(server.snapshot(gust_at - 600))
	_expect(warning.visible and warning.text.contains("GUST") and warning.text.contains("0.6"), "a snapshot 0.6 s before the first gust warns of it (%s)" % warning.text)
	var wave_at := started_at + StormCrownAuthority.WAVE_PERIOD_MS
	hud.apply_snapshot(server.snapshot(wave_at - 1000))
	_expect(warning.visible and warning.text.contains("WAVE") and not warning.text.contains("GUST"), "a snapshot before the first wave warns of the wave alone (%s)" % warning.text)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL multiplayer_hud_test: " + message)
