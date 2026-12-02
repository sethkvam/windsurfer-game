class_name ModeAuthority
extends RefCounted

## Lead-consumable façade for deterministic gameplay-mode state. The host
## supplies canonical players, sanitized commands, and monotonic time.

const GaleRun := preload("res://gameplay/modes/gale_run_authority.gd")
const StormCrown := preload("res://gameplay/modes/storm_crown_authority.gd")
const Warboard := preload("res://gameplay/modes/warboard_authority.gd")
const Contract := preload("res://network/network_contract.gd")
const WARBOARD_COUNTDOWN_MS := 3000

var _options: Dictionary = {}
var _gale_run: GaleRunAuthority
var _storm_crown: StormCrownAuthority
var _warboard: WarboardAuthority
var _active_mode := ""
var _warboard_started_at_ms := -1
var _warboard_ended_at_ms := -1
## When the room's results began, or -1 outside results.
var _results_since_ms := -1
var _match := {
	"mode": "open-world",
	"phase": "idle",
	"started_at_ms": -1,
	"ends_at_ms": -1,
	"scores": {},
	"winner_id": "",
}


func _init(options: Dictionary = {}) -> void:
	_options = options.duplicate(true)
	_gale_run = GaleRun.new(_options.get("gale_run", {}))
	_storm_crown = StormCrown.new(_options.get("storm_crown", {}))


func start(mode: String, players: Dictionary, now_ms: int) -> Dictionary:
	match mode:
		"gale-run":
			_active_mode = mode
			_warboard = null
			_warboard_started_at_ms = -1
			return _activity_result(_gale_run.start(players, now_ms))
		"storm-crown":
			_active_mode = mode
			_warboard = null
			_warboard_started_at_ms = -1
			return _activity_result(_storm_crown.start(players, now_ms))
		"warboard":
			if _active_mode == "warboard" and _warboard != null:
				var changed := _seat_waiting_human(players)
				_sync_warboard_match(now_ms)
				return _warboard_result({"ok": true, "changed": changed, "events": [{"type": "mode", "match": match_snapshot()}]})
			var seats := _warboard_seats(players)
			var warboard_options: Dictionary = (_options.get("warboard", {}) as Dictionary).duplicate(true)
			warboard_options.sun = seats.sun
			warboard_options.storm = seats.storm
			var starts_at_ms := now_ms + WARBOARD_COUNTDOWN_MS
			warboard_options.now_ms = starts_at_ms
			_warboard = Warboard.new(warboard_options)
			_active_mode = mode
			_warboard_started_at_ms = starts_at_ms
			_sync_warboard_match(now_ms)
			return _warboard_result({"ok": true, "changed": true, "events": [{"type": "mode", "match": match_snapshot()}]})
	return _failure("invalid-mode", "ModeAuthority supports Gale Run, Storm Crown, and Warboard.")


func rematch(players: Dictionary, now_ms: int) -> Dictionary:
	match _active_mode:
		"gale-run":
			return _activity_result(_gale_run.rematch(players, now_ms))
		"storm-crown":
			return _activity_result(_storm_crown.rematch(players, now_ms))
		"warboard":
			if _warboard == null:
				return _failure("mode-not-ready", "Warboard is not active.")
			if str(_warboard.state_snapshot().get("winner", "")).is_empty():
				return _failure("match-active", "Finish the current Warboard match before rematching.")
			var starts_at_ms := now_ms + WARBOARD_COUNTDOWN_MS
			var update := _warboard.restart(starts_at_ms)
			_warboard_started_at_ms = starts_at_ms
			_sync_warboard_match(now_ms)
			return _warboard_result(update)
	return _failure("rematch-unavailable", "There is no active gameplay mode to replay.")


func handle_command(player_id: String, command: Dictionary, players: Dictionary, now_ms: int) -> Dictionary:
	match str(command.get("type", "")):
		"rematch":
			if _active_mode == "warboard" and _warboard != null:
				var starts_at_ms := now_ms + WARBOARD_COUNTDOWN_MS
				var update := _warboard.rematch(player_id, starts_at_ms)
				if bool(update.ok):
					_warboard_started_at_ms = starts_at_ms
					_sync_warboard_match(now_ms)
				return _warboard_result(update)
			return rematch(players, now_ms)
		"warboard-move":
			if _active_mode != "warboard" or _warboard == null:
				return _failure("mode-not-ready", "Warboard messages require an active Warboard match.")
			if str(_match.get("phase", "")) == "countdown":
				return _failure("match-countdown", "Wait for the Warboard countdown to finish.")
			var move_update := _warboard.handle_move(player_id, {"piece_id": command.get("piece_id", ""), "to": command.get("to", null)}, now_ms)
			if bool(move_update.ok):
				_sync_warboard_match(now_ms)
			return _warboard_result(move_update)
		"warboard-duel-input":
			if _active_mode != "warboard" or _warboard == null:
				return _failure("mode-not-ready", "Warboard messages require an active Warboard match.")
			if str(_match.get("phase", "")) == "countdown":
				return _failure("match-countdown", "Wait for the Warboard countdown to finish.")
			var duel_update := _warboard.handle_duel_input(player_id, command, now_ms)
			if bool(duel_update.ok):
				_sync_warboard_match(now_ms)
			return _warboard_result(duel_update)
	return _failure("invalid-mode-command", "The active gameplay mode does not accept this command.")


## Results have been up for Contract.RESULTS_HOLD_MS: the room starts the
## next round (NativeGameServer.step calls rematch).
func results_due(now_ms: int) -> bool:
	return str(_match.get("phase", "")) == "results" and _results_since_ms >= 0 and now_ms - _results_since_ms >= Contract.RESULTS_HOLD_MS


func step(players: Dictionary, now_ms: int) -> Dictionary:
	var result := _step_mode(players, now_ms)
	if str(_match.get("phase", "")) == "results":
		if _results_since_ms < 0:
			_results_since_ms = now_ms
	else:
		_results_since_ms = -1
	return result


func _step_mode(players: Dictionary, now_ms: int) -> Dictionary:
	match _active_mode:
		"gale-run":
			return _activity_result(_gale_run.step(players, now_ms))
		"storm-crown":
			return _activity_result(_storm_crown.step(players, now_ms))
		"warboard":
			if _warboard == null:
				return _failure("mode-not-ready", "Warboard is not active.")
			if now_ms < _warboard_started_at_ms:
				_sync_warboard_match(now_ms)
				return _warboard_result({"ok": true, "changed": false, "events": []})
			var update := _warboard.tick(now_ms)
			_sync_warboard_match(now_ms)
			return _warboard_result(update)
	return _success(false, [], [])


## A human joining the room takes the Warboard's Storm seat while a bot holds
## it, even mid-match; otherwise they wait without a seat.
func add_player(players: Dictionary, now_ms: int) -> void:
	if _active_mode == "warboard" and _warboard != null and _seat_waiting_human(players):
		_sync_warboard_match(now_ms)


## `now_ms` is the room's time. A Warboard's phase is worked out from it, so
## a stale time (its end time, -1 mid-match) read as a countdown and flipped
## clients back into one.
func remove_player(player_id: String, now_ms: int) -> void:
	_gale_run.remove_player(player_id)
	_storm_crown.remove_player(player_id)
	if _warboard != null:
		_warboard.replace_disconnected_player(player_id)
		_sync_warboard_match(now_ms)
	elif (_match.get("scores", {}) as Dictionary).has(player_id):
		(_match.scores as Dictionary).erase(player_id)


## Where a bot riding this activity heads: {"position", "hold_radius"} for the
## next Gale Run checkpoint (hold 0, pass through it) or the Storm Crown zone
## (stay inside it). Empty when the activity sets no destination.
func bot_objective(player_id: String, now_ms: int) -> Dictionary:
	match _active_mode:
		"gale-run":
			var checkpoint := _gale_run.next_checkpoint(player_id)
			if not checkpoint.is_empty():
				return {"position": checkpoint.position, "hold_radius": 0.0}
		"storm-crown":
			var zone := _storm_crown.zone_for(player_id, now_ms)
			if not zone.is_empty():
				return {"position": zone.position, "hold_radius": zone.radius}
	return {}


func match_snapshot() -> Dictionary:
	return _match.duplicate(true)


func warboard_snapshot() -> Dictionary:
	return {} if _warboard == null else _warboard.state_snapshot()


func _activity_result(update: Dictionary) -> Dictionary:
	_match = (update.get("match", _match) as Dictionary).duplicate(true)
	return {
		"ok": bool(update.get("ok", true)),
		"changed": bool(update.get("changed", false)),
		"match": match_snapshot(),
		"warboard": {},
		"events": (update.get("events", []) as Array).duplicate(true),
		"knockbacks": (update.get("knockbacks", []) as Array).duplicate(true),
	}


func _warboard_result(update: Dictionary) -> Dictionary:
	var result := {
		"ok": bool(update.get("ok", true)),
		"changed": bool(update.get("changed", false)),
		"match": match_snapshot(),
		"warboard": warboard_snapshot(),
		"events": (update.get("events", []) as Array).duplicate(true),
		"knockbacks": [],
	}
	if update.has("error"):
		result.error = (update.error as Dictionary).duplicate(true)
	return result


func _sync_warboard_match(now_ms: int) -> void:
	if _warboard == null:
		return
	var state := _warboard.state_snapshot()
	var scores := {}
	for participant: Dictionary in _warboard.participants_snapshot():
		var alive_count := 0
		for piece: Dictionary in state.pieces as Array:
			if bool(piece.alive) and str(piece.team) == str(participant.team):
				alive_count += 1
		scores[str(participant.player_id)] = alive_count * 100
	var winner_id := _warboard.winner_player_id()
	var won := not str(state.winner).is_empty()
	# The end time is when the crown fell, kept rather than rewritten each tick.
	if won and _warboard_ended_at_ms < 0:
		_warboard_ended_at_ms = now_ms
	elif not won:
		_warboard_ended_at_ms = -1
	_match = {
		"mode": "warboard",
		"phase": "results" if won else ("countdown" if now_ms < _warboard_started_at_ms else "active"),
		"started_at_ms": _warboard_started_at_ms if _warboard_started_at_ms >= 0 else now_ms,
		"ends_at_ms": _warboard_ended_at_ms,
		"scores": scores,
		"winner_id": winner_id,
	}


func _success(changed: bool, events: Array, knockbacks: Array) -> Dictionary:
	return {
		"ok": true,
		"changed": changed,
		"match": match_snapshot(),
		"warboard": warboard_snapshot(),
		"events": events.duplicate(true),
		"knockbacks": knockbacks.duplicate(true),
	}


func _failure(code: String, message: String) -> Dictionary:
	var result := _success(false, [], [])
	result.ok = false
	result.error = {"code": code, "message": message}
	return result


static func _warboard_seats(players: Dictionary) -> Dictionary:
	var humans: Array = []
	# An eliminated human still takes a seat: they play the board, not the water.
	for player: Dictionary in players.values():
		if not bool((player.get("identity", {}) as Dictionary).get("is_bot", false)):
			humans.append(player)
	var sun := _seat_from_player(humans[0], "sun") if humans.size() >= 1 else {"player_id": "warboard-bot-sun", "is_bot": true}
	var storm := _seat_from_player(humans[1], "storm") if humans.size() >= 2 else {"player_id": "warboard-bot-storm", "is_bot": true}
	return {"sun": sun, "storm": storm}


static func _seat_from_player(player: Dictionary, _team: String) -> Dictionary:
	var identity: Dictionary = player.get("identity", {})
	return {"player_id": str(identity.get("id", "")), "is_bot": bool(identity.get("is_bot", false)), "identity": identity.duplicate(true)}


func _seat_waiting_human(players: Dictionary) -> bool:
	var storm_participant: Dictionary = _warboard.participants_snapshot()[1]
	if not bool(storm_participant.is_bot):
		return false
	for player: Dictionary in players.values():
		var identity: Dictionary = player.get("identity", {})
		var player_id := str(identity.get("id", ""))
		# An eliminated human still takes the seat, as in _warboard_seats.
		if player_id.is_empty() or bool(identity.get("is_bot", false)):
			continue
		if _warboard.team_for_player(player_id).is_empty():
			_warboard.seat("storm", player_id, false, identity)
			return true
	return false
