extends "res://tests/test_case.gd"

const ModeAuthorityScript := preload("res://gameplay/modes/mode_authority.gd")
const WarboardAuthorityScript := preload("res://gameplay/modes/warboard_authority.gd")
const Rules := preload("res://gameplay/modes/warboard_rules.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	_test_initial_rules_and_facade()
	_test_authoritative_duel()
	_test_duel_shots_aim_at_the_opponent()
	_test_crown_result_rematch_and_disconnect()
	_test_timeout_and_bot_turn()
	_test_complete_bot_match()
	if _failures.is_empty():
		print("PASS warboard_authority_test: layout, moves, blocking, duels, damage, crown result, disconnect and bots")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_initial_rules_and_facade() -> void:
	var players := {"sun-player": _rider("sun-player"), "storm-player": _rider("storm-player")}
	var authority := ModeAuthorityScript.new()
	var started: Dictionary = authority.start("warboard", players, 0)
	_expect(started.warboard.pieces.size() == 10, "Warboard starts with the contracted ten-piece 5x5 layout")
	_expect(started.warboard.turn == "sun" and int(started.warboard.turn_ends_at_ms) == 23000, "Sun's timed turn starts after the activity countdown")
	_expect(started.match.mode == "warboard" and started.match.phase == "countdown" and int(started.match.started_at_ms) == 3000, "ModeAuthority publishes the Warboard countdown")
	var countdown_move: Dictionary = authority.handle_command("sun-player", {"type": "warboard-move", "piece_id": "sun-gust-west", "to": Vector2i(2, 2)}, players, 10)
	_expect(not bool(countdown_move.ok) and countdown_move.error.code == "match-countdown", "Warboard input is locked during countdown")
	authority.step(players, 3000)
	_expect(authority.match_snapshot().phase == "active", "Warboard enters active play at the authoritative threshold")

	var before := authority.warboard_snapshot()
	var illegal: Dictionary = authority.handle_command("sun-player", {"type": "warboard-move", "piece_id": "sun-reef", "to": Vector2i(1, 3)}, players, 3010)
	_expect(not bool(illegal.ok) and illegal.error.code == "illegal-move", "Warboard rejects an illegal diagonal Reef move")
	_expect(authority.warboard_snapshot() == before, "an illegal Warboard move cannot mutate state")
	var wrong_turn: Dictionary = authority.handle_command("storm-player", {"type": "warboard-move", "piece_id": "storm-gust-west", "to": Vector2i(2, 2)}, players, 3015)
	_expect(not bool(wrong_turn.ok) and wrong_turn.error.code == "not-your-turn", "Warboard rejects the stale team")
	var legal: Dictionary = authority.handle_command("sun-player", {"type": "warboard-move", "piece_id": "sun-gust-west", "to": Vector2i(2, 2)}, players, 3020)
	_expect(bool(legal.ok) and legal.warboard.turn == "storm", "a legal unoccupied move advances the authoritative turn")

	var rider := _piece("probe-rider", "sun", "rider", 2, 2)
	var blocker := _piece("probe-blocker", "sun", "reef", 3, 2)
	var moves := Rules.legal_moves_for_piece(rider, [rider, blocker])
	_expect(Vector2i(3, 2) not in moves and Vector2i(4, 2) not in moves, "Riders cannot enter or jump over a friendly blocker")
	var detached := authority.warboard_snapshot()
	detached.pieces[0].alive = false
	_expect(bool(authority.warboard_snapshot().pieces[0].alive), "Warboard replication snapshots are detached")


func _test_authoritative_duel() -> void:
	var initial := _scenario([
		_piece("sun-crown", "sun", "crown", 0, 4),
		_piece("sun-rider", "sun", "rider", 2, 1),
		_piece("storm-crown", "storm", "crown", 4, 0),
		_piece("storm-reef", "storm", "reef", 2, 2),
	])
	var controller := WarboardAuthorityScript.new({
		"sun": {"player_id": "sun-player", "is_bot": false},
		"storm": {"player_id": "storm-player", "is_bot": false},
		"initial_state": initial,
		"now_ms": 0,
	})
	var started: Dictionary = controller.handle_move("sun-player", {"piece_id": "sun-rider", "to": Vector2i(2, 2)}, 100)
	_expect(bool(started.ok) and started.warboard.duel.attacker_piece_id == "sun-rider", "an occupied legal square starts an action duel")
	_expect(started.warboard.duel_snapshot.participants.sun.transform.position == Vector3(-4.5, 0.9, 0.0), "the duel snapshot includes authoritative participant transforms")

	var accepted: Dictionary = controller.handle_duel_input("sun-player", _duel_input(0, true), 110)
	_expect(bool(accepted.ok) and int(accepted.warboard.duel_snapshot.participants.sun.last_processed_input) == 0, "the host accepts a fresh sequenced duel intent")
	var stale_before := controller.state_snapshot()
	var stale: Dictionary = controller.handle_duel_input("sun-player", _duel_input(0, false), 120)
	_expect(not bool(stale.ok) and stale.error.code == "stale-duel-input" and controller.state_snapshot() == stale_before, "stale duel input is rejected without mutation")
	var fired: Dictionary = controller.tick(200)
	_expect(fired.warboard.duel_snapshot.projectiles.size() == 1, "duel fire intent creates a host-owned projectile")

	var update := fired
	var sequence := 1
	for now_ms in range(300, 8001, 100):
		controller.handle_duel_input("sun-player", _duel_input(sequence, true), now_ms)
		sequence += 1
		update = controller.tick(now_ms)
		if (update.warboard.duel as Dictionary).is_empty():
			break
	var resolved := (update.warboard.duel as Dictionary).is_empty()
	_expect(resolved, "deterministic projectile simulation resolves the duel")
	_expect(resolved and update.events.size() == 1 and update.events[0].type == "duel-result", "duel resolution emits the authoritative result")
	var duel_result: Dictionary = update.warboard.last_duel_result
	_expect(resolved and duel_result.get("winner_piece_id", "") == "sun-rider" and duel_result.get("loser_piece_id", "") == "storm-reef", "server-owned hits and health determine the duel result")
	var reef := _piece_in(update.warboard, "storm-reef")
	var rider := _piece_in(update.warboard, "sun-rider")
	_expect(not bool(reef.alive) and rider.square == Vector2i(2, 2), "the winning attacker captures the contested square")


## The host aims every duel shot at the opponent where it stands as the shot
## leaves, from either seat, for humans (whatever aim they send) and bots alike.
func _test_duel_shots_aim_at_the_opponent() -> void:
	for storm_is_bot: bool in [false, true]:
		var controller := WarboardAuthorityScript.new({
			"sun": {"player_id": "sun-player", "is_bot": false},
			"storm": {"player_id": "storm-player", "is_bot": storm_is_bot},
			"initial_state": _scenario([
				_piece("sun-crown", "sun", "crown", 0, 4),
				_piece("sun-rider", "sun", "rider", 2, 1),
				_piece("storm-crown", "storm", "crown", 4, 0),
				_piece("storm-reef", "storm", "reef", 2, 2),
			]),
			"now_ms": 0,
		})
		controller.handle_move("sun-player", {"piece_id": "sun-rider", "to": Vector2i(2, 2)}, 100)
		# Humans dodge sideways, sending an aim straight down the arena rather
		# than at each other.
		var dodge := _duel_input(0, true)
		dodge.move = Vector2.UP
		dodge.aim_yaw = 0.0
		controller.handle_duel_input("sun-player", dodge, 110)
		if not storm_is_bot:
			dodge.move = Vector2.DOWN
			controller.handle_duel_input("storm-player", dodge, 110)
		var duel: Dictionary = controller.tick(200).warboard.duel_snapshot
		var projectiles: Array = duel.projectiles
		_expect(projectiles.size() == 2, "both fighters fire (%d shots)" % projectiles.size())
		for projectile: Dictionary in projectiles:
			var team := "sun" if str(projectile.owner_piece_id).begins_with("sun") else "storm"
			var shooter: Vector3 = duel.participants[team].transform.position
			var opponent: Vector3 = duel.participants["storm" if team == "sun" else "sun"].transform.position
			var alignment := (projectile.velocity as Vector3).normalized().dot((opponent - shooter).normalized())
			var who := "bot" if storm_is_bot and team == "storm" else "human"
			_expect(alignment > 0.9999, "a %s %s duel shot flies at the opponent's current position (alignment %.4f)" % [who, team, alignment])


func _test_crown_result_rematch_and_disconnect() -> void:
	var initial := _scenario([
		_piece("sun-crown", "sun", "crown", 0, 4),
		_piece("sun-rider", "sun", "rider", 2, 1),
		_piece("storm-crown", "storm", "crown", 2, 0),
	])
	var controller := WarboardAuthorityScript.new({
		"sun": {"player_id": "sun-player", "is_bot": false},
		"storm": {"player_id": "storm-player", "is_bot": false},
		"initial_state": initial,
		"now_ms": 0,
	})
	controller.handle_move("sun-player", {"piece_id": "sun-rider", "to": Vector2i(2, 0)}, 100)
	_expect(controller.replace_disconnected_player("storm-player") == "storm", "a disconnected seated human is replaced in place")
	_expect(controller.team_for_player("storm-player") == "" and bool(controller.participants_snapshot()[1].is_bot), "disconnect replacement hands the active team to a server bot")
	var victory: Dictionary = controller.resolve_active_duel("sun-rider", 200)
	_expect(victory.warboard.winner == "sun" and bool(victory.events[0].result.crown_eliminated), "losing a Crown ends the complete Warboard match")
	var denied: Dictionary = controller.handle_move("sun-player", {"piece_id": "sun-rider", "to": Vector2i(3, 0)}, 300)
	_expect(not bool(denied.ok) and denied.error.code == "match-complete", "moves after a Crown result are rejected")
	var rematch: Dictionary = controller.rematch("sun-player", 10000)
	_expect(bool(rematch.ok) and rematch.warboard.pieces.size() == 10 and rematch.warboard.turn == "sun" and rematch.warboard.winner == "", "a seated participant can reset a completed Warboard match")


func _test_timeout_and_bot_turn() -> void:
	var initial := _scenario([
		_piece("sun-reef", "sun", "reef", 0, 4),
		_piece("sun-crown", "sun", "crown", 2, 4),
		_piece("storm-crown", "storm", "crown", 2, 0),
		_piece("storm-reef", "storm", "reef", 4, 0),
	])
	var controller := WarboardAuthorityScript.new({
		"sun": {"player_id": "sun-player", "is_bot": false},
		"storm": {"player_id": "storm-bot", "is_bot": true},
		"initial_state": initial,
		"now_ms": 0,
	})
	var expired_input: Dictionary = controller.handle_move("sun-player", {"piece_id": "sun-reef", "to": Vector2i(0, 3)}, 20000)
	_expect(not bool(expired_input.ok) and expired_input.error.code == "turn-expired", "a move arriving at the turn deadline is rejected")
	var expired: Dictionary = controller.tick(20000)
	_expect(bool(expired.changed) and expired.warboard.turn == "storm", "the server chooses a deterministic move when a human turn expires")
	var bot: Dictionary = controller.tick(20450)
	_expect(bool(bot.changed) and (bot.warboard.turn == "sun" or not (bot.warboard.duel as Dictionary).is_empty()), "the server executes the seated bot after its think delay")


func _test_complete_bot_match() -> void:
	var controller := WarboardAuthorityScript.new({
		"sun": {"player_id": "sun-bot", "is_bot": true},
		"storm": {"player_id": "storm-bot", "is_bot": true},
		"now_ms": 0,
		"bot_think_ms": 1,
		"turn_duration_ms": 2000,
		"duel_duration_ms": 4000,
	})
	var update := controller.tick(0)
	for now_ms in range(100, 180001, 100):
		update = controller.tick(now_ms)
		if not str(update.warboard.winner).is_empty():
			break
	var winner := str(update.warboard.winner)
	var losing_crown_alive := true
	for candidate: Dictionary in update.warboard.pieces as Array:
		if str(candidate.kind) == "crown" and str(candidate.team) != winner:
			losing_crown_alive = bool(candidate.alive)
	_expect(winner in ["sun", "storm"] and not losing_crown_alive, "server bots can complete a deterministic full match through Crown capture")


func _scenario(pieces: Array, turn: String = "sun", now_ms: int = 0) -> Dictionary:
	return {"pieces": pieces, "turn": turn, "turn_ends_at_ms": now_ms + 20000, "duel": {}, "duel_snapshot": {}, "last_duel_result": {}, "winner": ""}


func _piece(id: String, team: String, kind: String, x: int, y: int) -> Dictionary:
	return {"id": id, "team": team, "kind": kind, "square": Vector2i(x, y), "alive": true}


func _piece_in(state: Dictionary, piece_id: String) -> Dictionary:
	for candidate: Dictionary in state.pieces as Array:
		if str(candidate.id) == piece_id:
			return candidate
	return {}


func _duel_input(sequence: int, fire: bool) -> Dictionary:
	return {"type": "warboard-duel-input", "sequence": sequence, "delta": 0.05, "move": Vector2.RIGHT, "fire": fire, "aim_yaw": PI / 2.0}


func _rider(player_id: String) -> Dictionary:
	return {"identity": {"id": player_id, "name": player_id, "color": "coral", "is_bot": false}, "transform": {"position": Vector3.ZERO, "yaw": 0.0, "velocity": Vector3.ZERO}, "health": {"current": 100, "max": 100, "eliminated": false, "respawn_at_ms": -1}, "score": 0}


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures.append("FAIL warboard_authority_test: " + message)
