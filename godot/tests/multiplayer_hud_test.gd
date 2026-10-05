extends "res://tests/test_case.gd"

const Contract := preload("res://network/network_contract.gd")
const MultiplayerHUDScript := preload("res://ui/multiplayer_hud.gd")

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

	if _failures.is_empty():
		print("PASS multiplayer_hud_test: explicit connection shell, combat HUD, and Warboard intent")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL multiplayer_hud_test: " + message)
