class_name WarboardAuthority
extends RefCounted

## Deterministic Warboard controller. Board moves, bots, duel simulation,
## damage, capture, and results are all derived from supplied commands/time.

const Rules := preload("res://gameplay/modes/warboard_rules.gd")

## Default time limit in milliseconds for one board turn.
const DEFAULT_TURN_DURATION_MS := 20000
## Default time limit in milliseconds for one capture duel.
const DEFAULT_DUEL_DURATION_MS := 15000
## Default delay in milliseconds before a seated bot takes its turn.
const DEFAULT_BOT_THINK_MS := 450
## Half-extent in metres of the square duel arena.
const ARENA_RADIUS := 7.0
## Duration in milliseconds that resolved duel feedback remains visible.
const RESOLVED_FEEDBACK_MS := 1800
## Idle timeout in milliseconds after which stale duel movement input clears.
const INPUT_TIMEOUT_MS := 280

## Combat stats for each Warboard piece kind during capture duels.
const DUEL_PROFILES := {
	"crown": {"health": 110, "speed": 4.8, "weapon": "zephyr-rifle", "damage": 24.0, "range": 20.0, "cooldown_ms": 650, "knockback": 0.25, "projectile_speed": 24.0, "projectile_lifetime_ms": 1050},
	"rider": {"health": 90, "speed": 7.2, "weapon": "coral-scatter", "damage": 34.0, "range": 6.2, "cooldown_ms": 760, "knockback": 0.7, "projectile_speed": 28.0, "projectile_lifetime_ms": 350},
	"gust": {"health": 78, "speed": 6.2, "weapon": "gale-orb", "damage": 21.0, "range": 16.0, "cooldown_ms": 920, "knockback": 1.5, "projectile_speed": 15.0, "projectile_lifetime_ms": 1150},
	"reef": {"health": 145, "speed": 3.8, "weapon": "zephyr-rifle", "damage": 18.0, "range": 18.0, "cooldown_ms": 720, "knockback": 0.2, "projectile_speed": 22.0, "projectile_lifetime_ms": 1050},
}

var _participants: Dictionary = {}
var _turn_duration_ms := DEFAULT_TURN_DURATION_MS
var _duel_duration_ms := DEFAULT_DUEL_DURATION_MS
var _bot_think_ms := DEFAULT_BOT_THINK_MS
var _state: Dictionary = {}
var _duel_runtime: Dictionary = {}
var _resolved_feedback_until_ms := -1
var _duel_serial := 0
var _projectile_serial := 0
var _bot_action_at_ms := 0


func _init(options: Dictionary = {}) -> void:
	var now_ms := int(options.get("now_ms", 0))
	_turn_duration_ms = int(options.get("turn_duration_ms", DEFAULT_TURN_DURATION_MS))
	_duel_duration_ms = int(options.get("duel_duration_ms", DEFAULT_DUEL_DURATION_MS))
	_bot_think_ms = int(options.get("bot_think_ms", DEFAULT_BOT_THINK_MS))
	var sun: Dictionary = options.get("sun", {"player_id": "warboard-bot-sun", "is_bot": true})
	var storm: Dictionary = options.get("storm", {"player_id": "warboard-bot-storm", "is_bot": true})
	_participants = {
		"sun": _participant(sun, "sun"),
		"storm": _participant(storm, "storm"),
	}
	var initial_state: Dictionary = options.get("initial_state", {})
	_state = initial_state.duplicate(true) if not initial_state.is_empty() else Rules.create_initial_state(now_ms, _turn_duration_ms)
	assert((_state.get("duel", {}) as Dictionary).is_empty(), "Restored Warboard state cannot contain an in-progress duel.")
	_state.duel_snapshot = {}
	_state.last_duel_result = {}
	_bot_action_at_ms = now_ms + _bot_think_ms


## Returns a detached snapshot of the current board, turn, and duel state.
func state_snapshot() -> Dictionary:
	return _state.duplicate(true)


## Returns detached copies of the Sun and Storm seat descriptors in order.
func participants_snapshot() -> Array:
	return [_participants.sun.duplicate(true), _participants.storm.duplicate(true)]


## Assigns a human or bot controller to `team` (`sun` or `storm`).
func seat(team: String, player_id: String, is_bot: bool = false, identity: Dictionary = {}) -> void:
	if team not in Rules.TEAMS:
		return
	_participants[team] = {"team": team, "player_id": player_id, "is_bot": is_bot}
	if not identity.is_empty():
		_participants[team].identity = identity.duplicate(true)
	if not _duel_runtime.is_empty() and not (_state.duel as Dictionary).is_empty():
		_sync_duel_snapshot(int(_duel_runtime.last_step_at_ms))


## Replaces a disconnected player's seat with a deterministic bot and returns its team.
func replace_disconnected_player(player_id: String) -> String:
	var participant := _participant_for(player_id)
	if participant.is_empty():
		return ""
	var team := str(participant.team)
	seat(team, "warboard-bot-%s" % team, true)
	return team


## Returns the team assigned to `player_id`, or empty if not seated.
func team_for_player(player_id: String) -> String:
	var participant := _participant_for(player_id)
	return "" if participant.is_empty() else str(participant.team)


## Returns the player id holding the winning team's seat, or empty while active.
func winner_player_id() -> String:
	var winner := str(_state.get("winner", ""))
	return "" if winner.is_empty() else str((_participants[winner] as Dictionary).player_id)


## Validates and applies a seated player's board move, starting a duel on capture.
func handle_move(player_id: String, move: Dictionary, now_ms: int) -> Dictionary:
	var participant := _participant_for(player_id)
	if participant.is_empty():
		return _failure("not-a-player", "This rider is not seated at the Warboard.")
	if bool(participant.is_bot):
		return _failure("bot-controlled", "Bot turns are controlled by the server.")
	if (_state.duel as Dictionary).is_empty() and str(_state.winner).is_empty() and now_ms >= int(_state.turn_ends_at_ms):
		return _failure("turn-expired", "The turn timer has expired; the server is choosing the move.")
	return _apply_move(str(participant.team), move, now_ms)


## Validates and stores a seated player's movement and fire input during an active duel.
func handle_duel_input(player_id: String, input: Dictionary, now_ms: int) -> Dictionary:
	if _duel_runtime.is_empty() or (_state.duel as Dictionary).is_empty():
		return _failure("no-duel", "There is no active Warboard duel.")
	if now_ms >= int(_state.duel.ends_at_ms):
		return _failure("duel-expired", "The duel timer has elapsed.")
	var participant := _participant_for(player_id)
	if participant.is_empty():
		return _failure("not-a-player", "This rider is not seated at the Warboard.")
	if bool(participant.is_bot):
		return _failure("bot-controlled", "Bot duel input is controlled by the server.")
	var fighter: Dictionary = {}
	if str(_duel_runtime.attacker.team) == str(participant.team):
		fighter = _duel_runtime.attacker
	elif str(_duel_runtime.defender.team) == str(participant.team):
		fighter = _duel_runtime.defender
	if fighter.is_empty():
		return _failure("not-in-duel", "Your team is not part of this duel.")
	# The host aims every duel shot (_face), so any aim the client sends is ignored.
	var sequence_value: Variant = input.get("sequence", null)
	var delta_value: Variant = input.get("delta", null)
	var move_value: Variant = input.get("move", null)
	if not sequence_value is int or not (delta_value is int or delta_value is float) or not move_value is Vector2:
		return _failure("invalid-duel-input", "The duel input was outside the authoritative input contract.")
	var delta := float(delta_value)
	var move_axis := move_value as Vector2
	if int(sequence_value) < 0 or not is_finite(delta) or delta < 0.0 or delta > 0.1 or not move_axis.is_finite() or move_axis.length() > 1.001:
		return _failure("invalid-duel-input", "The duel input was outside the authoritative input contract.")
	if int(sequence_value) <= int(fighter.last_processed_input):
		return _failure("stale-duel-input", "The duel input was already processed or arrived out of order.")
	fighter.input = {
		"move": move_axis.limit_length(1.0),
		"fire": bool(input.get("fire", false)),
	}
	fighter.last_input_at_ms = now_ms
	fighter.last_processed_input = int(sequence_value)
	_sync_duel_snapshot(now_ms)
	return _success(true)


## Advances resolved feedback timers, active duels, bot turns, and turn timeouts.
func tick(now_ms: int) -> Dictionary:
	var cleared_feedback := _clear_resolved_feedback(now_ms)
	if not str(_state.get("winner", "")).is_empty():
		return _success(cleared_feedback)
	if not _duel_runtime.is_empty() and not (_state.duel as Dictionary).is_empty():
		return _step_duel(now_ms)
	var team := str(_state.turn)
	var participant: Dictionary = _participants[team]
	if (bool(participant.is_bot) and now_ms >= _bot_action_at_ms) or now_ms >= int(_state.turn_ends_at_ms):
		var move := choose_bot_move(_state, team)
		if move.is_empty():
			_advance_turn(team, now_ms)
			return _success(true)
		return _apply_move(team, move, now_ms)
	return _success(cleared_feedback)


## Restarts a completed match when requested by a seated player.
func rematch(player_id: String, now_ms: int) -> Dictionary:
	if _participant_for(player_id).is_empty():
		return _failure("not-a-player", "Only seated players can request a rematch.")
	if str(_state.get("winner", "")).is_empty():
		return _failure("match-active", "Finish the current Warboard match before rematching.")
	return restart(now_ms)


## Resets the board and duel state to a fresh match starting at `now_ms`.
func restart(now_ms: int) -> Dictionary:
	_state = Rules.create_initial_state(now_ms, _turn_duration_ms)
	_duel_runtime.clear()
	_resolved_feedback_until_ms = -1
	_bot_action_at_ms = now_ms + _bot_think_ms
	return _success(true)


## Resolves the active duel immediately in favor of `winner_piece_id`.
func resolve_active_duel(winner_piece_id: String, now_ms: int) -> Dictionary:
	if _duel_runtime.is_empty() or (_state.duel as Dictionary).is_empty():
		return _failure("no-duel", "There is no active duel to resolve.")
	if winner_piece_id not in [str(_state.duel.attacker_piece_id), str(_state.duel.defender_piece_id)]:
		return _failure("invalid-winner", "The supplied piece is not fighting in this duel.")
	return _finish_duel(winner_piece_id, now_ms)


func _apply_move(team: String, move: Dictionary, now_ms: int) -> Dictionary:
	var validation := Rules.validate_move(_state, team, move)
	if not bool(validation.ok):
		var code := str(validation.get("code", "illegal-move"))
		return _failure(code, _move_error(code))
	var piece := _piece(str(validation.piece_id))
	var occupant := _piece(str(validation.occupant_id))
	if not occupant.is_empty():
		_start_duel(piece, occupant, move, now_ms)
		return _success(true)
	piece.square = move.to
	_advance_turn(team, now_ms)
	return _success(true)


func _start_duel(attacker: Dictionary, defender: Dictionary, move: Dictionary, now_ms: int) -> void:
	var attacker_profile: Dictionary = DUEL_PROFILES[str(attacker.kind)]
	var defender_profile: Dictionary = DUEL_PROFILES[str(defender.kind)]
	_state.duel = {
		"attacker_piece_id": str(attacker.id),
		"defender_piece_id": str(defender.id),
		"started_at_ms": now_ms,
		"ends_at_ms": now_ms + _duel_duration_ms,
		"attacker_health": int(attacker_profile.health),
		"defender_health": int(defender_profile.health),
	}
	_state.duel_snapshot = {}
	_state.last_duel_result = {}
	_resolved_feedback_until_ms = -1
	var duel_id := "warboard-duel-%d-%s-%s-%d" % [now_ms, str(attacker.id), str(defender.id), _duel_serial]
	_duel_serial += 1
	_duel_runtime = {
		"id": duel_id,
		"attacker": _create_fighter(attacker, -4.5, int(attacker_profile.health), now_ms),
		"defender": _create_fighter(defender, 4.5, int(defender_profile.health), now_ms),
		"projectiles": [],
		"contested_square": move.to,
		"last_step_at_ms": now_ms,
	}
	_face(_duel_runtime.attacker, _duel_runtime.defender)
	_face(_duel_runtime.defender, _duel_runtime.attacker)
	_sync_duel_snapshot(now_ms)


func _step_duel(now_ms: int) -> Dictionary:
	var delta_seconds := clampf(float(now_ms - int(_duel_runtime.last_step_at_ms)) / 1000.0, 0.0, 0.1)
	_duel_runtime.last_step_at_ms = now_ms
	(_duel_runtime.attacker as Dictionary).firing = false
	(_duel_runtime.defender as Dictionary).firing = false
	_prepare_bot_input(_duel_runtime.attacker, _duel_runtime.defender, now_ms)
	_prepare_bot_input(_duel_runtime.defender, _duel_runtime.attacker, now_ms)
	_move_fighter(_duel_runtime.attacker, delta_seconds, now_ms)
	_move_fighter(_duel_runtime.defender, delta_seconds, now_ms)
	_face(_duel_runtime.attacker, _duel_runtime.defender)
	_face(_duel_runtime.defender, _duel_runtime.attacker)
	_step_projectiles(delta_seconds, now_ms)
	_try_fire(_duel_runtime.attacker, now_ms)
	if float(_duel_runtime.defender.health) > 0.0:
		_try_fire(_duel_runtime.defender, now_ms)
	_state.duel.attacker_health = maxi(0, roundi(float(_duel_runtime.attacker.health)))
	_state.duel.defender_health = maxi(0, roundi(float(_duel_runtime.defender.health)))
	if float(_duel_runtime.attacker.health) <= 0.0 or float(_duel_runtime.defender.health) <= 0.0:
		return _finish_duel(str(_duel_runtime.attacker.piece_id) if float(_duel_runtime.attacker.health) > 0.0 else str(_duel_runtime.defender.piece_id), now_ms)
	if now_ms >= int(_state.duel.ends_at_ms):
		var winner_piece_id := str(_duel_runtime.attacker.piece_id) if float(_duel_runtime.attacker.health) >= float(_duel_runtime.defender.health) else str(_duel_runtime.defender.piece_id)
		return _finish_duel(winner_piece_id, now_ms)
	_sync_duel_snapshot(now_ms)
	return _success(true)


func _move_fighter(fighter: Dictionary, delta_seconds: float, now_ms: int) -> void:
	var piece := _piece(str(fighter.piece_id))
	if piece.is_empty():
		return
	if now_ms - int(fighter.last_input_at_ms) > INPUT_TIMEOUT_MS:
		fighter.input = {"move": Vector2.ZERO, "fire": false}
	var move_axis: Vector2 = fighter.input.move
	var profile: Dictionary = DUEL_PROFILES[str(piece.kind)]
	var velocity := move_axis.limit_length(1.0) * float(profile.speed) + (fighter.knockback as Vector2)
	fighter.velocity = velocity
	fighter.position = Vector2(
		clampf(float(fighter.position.x) + velocity.x * delta_seconds, -ARENA_RADIUS, ARENA_RADIUS),
		clampf(float(fighter.position.y) + velocity.y * delta_seconds, -ARENA_RADIUS, ARENA_RADIUS)
	)
	fighter.knockback = (fighter.knockback as Vector2) * pow(0.08, delta_seconds)


func _try_fire(source: Dictionary, now_ms: int) -> void:
	if not bool(source.input.fire) or now_ms < int(source.next_fire_at_ms):
		return
	var piece := _piece(str(source.piece_id))
	if piece.is_empty():
		return
	var profile: Dictionary = DUEL_PROFILES[str(piece.kind)]
	source.next_fire_at_ms = now_ms + int(profile.cooldown_ms)
	source.firing = true
	source.input.fire = false
	var direction := Vector2(sin(float(source.aim_yaw)), cos(float(source.aim_yaw)))
	var projectile_id := "%s-projectile-%d" % [str(_duel_runtime.id), _projectile_serial]
	_projectile_serial += 1
	(_duel_runtime.projectiles as Array).append({
		"id": projectile_id,
		"owner_piece_id": str(source.piece_id),
		"owner_team": str(source.team),
		"weapon": str(profile.weapon),
		"position": (source.position as Vector2) + direction * 0.8,
		"velocity": direction * float(profile.projectile_speed),
		"damage": float(profile.damage),
		"knockback": float(profile.knockback),
		"spawned_at_ms": now_ms,
		"expires_at_ms": now_ms + int(profile.projectile_lifetime_ms),
	})


func _step_projectiles(delta_seconds: float, now_ms: int) -> void:
	var surviving: Array = []
	for projectile: Dictionary in _duel_runtime.projectiles as Array:
		if now_ms >= int(projectile.expires_at_ms):
			continue
		var start: Vector2 = projectile.position
		projectile.position = start + (projectile.velocity as Vector2) * delta_seconds
		var target: Dictionary = _duel_runtime.defender if str(projectile.owner_team) == str(_duel_runtime.attacker.team) else _duel_runtime.attacker
		if float(target.health) > 0.0 and _segment_distance(start, projectile.position, target.position) <= 0.82:
			target.health = maxf(0.0, float(target.health) - float(projectile.damage))
			target.last_hit_at_ms = now_ms
			var impulse := (projectile.velocity as Vector2).normalized() * float(projectile.knockback) * 5.0
			target.knockback = (target.knockback as Vector2) + impulse
			target.velocity = (target.velocity as Vector2) + impulse
			continue
		if (projectile.position as Vector2).length() <= ARENA_RADIUS + 1.5:
			surviving.append(projectile)
	_duel_runtime.projectiles = surviving


func _prepare_bot_input(fighter: Dictionary, target: Dictionary, now_ms: int) -> void:
	var participant: Dictionary = _participants[str(fighter.team)]
	if not bool(participant.is_bot):
		return
	var offset: Vector2 = (target.position as Vector2) - (fighter.position as Vector2)
	var distance := maxf(offset.length(), 0.00001)
	var piece := _piece(str(fighter.piece_id))
	if piece.is_empty():
		return
	var profile: Dictionary = DUEL_PROFILES[str(piece.kind)]
	var approach := 1.0 if distance > float(profile.range) * 0.72 else (-0.45 if distance < minf(3.2, float(profile.range) * 0.35) else 0.0)
	var direction := offset / distance
	fighter.input = {
		"move": direction * approach + Vector2(direction.y, -direction.x) * 0.18,
		"fire": true,
	}
	fighter.last_input_at_ms = now_ms


# The host aims each fighter at its opponent where it stands now, for bots
# and humans alike: the skill in a duel is dodging.
static func _face(fighter: Dictionary, opponent: Dictionary) -> void:
	var offset: Vector2 = (opponent.position as Vector2) - (fighter.position as Vector2)
	fighter.aim_yaw = atan2(offset.x, offset.y)


func _finish_duel(winner_piece_id: String, now_ms: int) -> Dictionary:
	var loser_piece_id := str(_state.duel.defender_piece_id) if winner_piece_id == str(_state.duel.attacker_piece_id) else str(_state.duel.attacker_piece_id)
	var winner_piece := _piece(winner_piece_id)
	var loser_piece := _piece(loser_piece_id)
	if winner_piece.is_empty() or loser_piece.is_empty():
		return _failure("missing-piece", "A duel piece no longer exists.")
	var loser_fighter: Dictionary = _duel_runtime.attacker if str(_duel_runtime.attacker.piece_id) == loser_piece_id else _duel_runtime.defender
	loser_fighter.health = 0.0
	loser_fighter.last_hit_at_ms = now_ms
	loser_piece.alive = false
	if winner_piece_id == str(_state.duel.attacker_piece_id):
		winner_piece.square = _duel_runtime.contested_square
	var crown_eliminated := str(loser_piece.kind) == "crown"
	var result := {
		"winner_piece_id": winner_piece_id,
		"loser_piece_id": loser_piece_id,
		"square": _duel_runtime.contested_square,
		"crown_eliminated": crown_eliminated,
		"resolved_at_ms": now_ms,
	}
	_sync_duel_snapshot(now_ms)
	var active_snapshot: Dictionary = _state.duel_snapshot
	if not active_snapshot.is_empty():
		active_snapshot.phase = "resolved"
		active_snapshot.projectiles = []
		active_snapshot.result = result.duplicate(true)
	_state.last_duel_result = result.duplicate(true)
	_state.duel = {}
	_duel_runtime = {}
	_resolved_feedback_until_ms = now_ms + RESOLVED_FEEDBACK_MS
	if crown_eliminated:
		_state.winner = str(winner_piece.team)
		_state.turn_ends_at_ms = now_ms
	else:
		_advance_turn(str(_state.turn), now_ms)
	var update := _success(true)
	update.events = [{"type": "duel-result", "result": result.duplicate(true)}]
	return update


func _clear_resolved_feedback(now_ms: int) -> bool:
	if _resolved_feedback_until_ms < 0 or now_ms < _resolved_feedback_until_ms:
		return false
	_resolved_feedback_until_ms = -1
	_state.duel_snapshot = {}
	_state.last_duel_result = {}
	return true


func _sync_duel_snapshot(now_ms: int) -> void:
	if _duel_runtime.is_empty() or (_state.duel as Dictionary).is_empty():
		return
	var attacker: Dictionary = _duel_runtime.attacker
	var defender: Dictionary = _duel_runtime.defender
	_state.duel_snapshot = {
		"id": str(_duel_runtime.id),
		"phase": "active",
		"started_at_ms": int(_state.duel.started_at_ms),
		"ends_at_ms": int(_state.duel.ends_at_ms),
		"participants": {
			"sun": _fighter_snapshot(attacker if str(attacker.team) == "sun" else defender, now_ms),
			"storm": _fighter_snapshot(attacker if str(attacker.team) == "storm" else defender, now_ms),
		},
		"projectiles": _projectile_snapshots(),
		"result": {},
	}


func _fighter_snapshot(fighter: Dictionary, now_ms: int) -> Dictionary:
	var piece := _piece(str(fighter.piece_id), false)
	assert(not piece.is_empty(), "An active Warboard fighter is missing.")
	var participant: Dictionary = _participants[str(fighter.team)]
	var profile: Dictionary = DUEL_PROFILES[str(piece.kind)]
	var position: Vector2 = fighter.position
	var velocity: Vector2 = fighter.velocity
	return {
		"identity": _participant_identity(participant),
		"piece_id": str(fighter.piece_id),
		"team": str(fighter.team),
		"piece_kind": str(piece.kind),
		"transform": {"position": Vector3(position.x, 0.9, position.y), "yaw": float(fighter.aim_yaw), "velocity": Vector3(velocity.x, 0.0, velocity.y)},
		"aim": {"yaw": float(fighter.aim_yaw), "pitch": 0.0},
		"health": {"current": maxi(0, roundi(float(fighter.health))), "max": int(profile.health), "eliminated": float(fighter.health) <= 0.0, "respawn_at_ms": -1},
		"weapon": {"id": str(profile.weapon), "cooldown_ends_at_ms": int(fighter.next_fire_at_ms), "firing": bool(fighter.firing) and int(fighter.next_fire_at_ms) > now_ms},
		"last_processed_input": int(fighter.last_processed_input),
		"last_hit_at_ms": int(fighter.last_hit_at_ms),
	}


func _projectile_snapshots() -> Array:
	var result: Array = []
	for projectile: Dictionary in _duel_runtime.projectiles as Array:
		var position: Vector2 = projectile.position
		var velocity: Vector2 = projectile.velocity
		result.append({
			"id": str(projectile.id),
			"owner_piece_id": str(projectile.owner_piece_id),
			"weapon": str(projectile.weapon),
			"position": Vector3(position.x, 0.9, position.y),
			"velocity": Vector3(velocity.x, 0.0, velocity.y),
			"spawned_at_ms": int(projectile.spawned_at_ms),
			"expires_at_ms": int(projectile.expires_at_ms),
		})
	return result


func _advance_turn(completed_team: String, now_ms: int) -> void:
	_state.turn = Rules.opposing_team(completed_team)
	_state.turn_ends_at_ms = now_ms + _turn_duration_ms
	_bot_action_at_ms = now_ms + _bot_think_ms


func _participant_for(player_id: String) -> Dictionary:
	for participant: Dictionary in _participants.values():
		if str(participant.player_id) == player_id:
			return participant
	return {}


func _piece(piece_id: String, alive_only := true) -> Dictionary:
	if piece_id.is_empty():
		return {}
	for candidate: Dictionary in _state.pieces as Array:
		if str(candidate.id) == piece_id and (not alive_only or bool(candidate.alive)):
			return candidate
	return {}


func _success(changed: bool) -> Dictionary:
	return {"ok": true, "changed": changed, "warboard": state_snapshot(), "events": []}


func _failure(code: String, message: String) -> Dictionary:
	return {"ok": false, "changed": false, "warboard": state_snapshot(), "events": [], "error": {"code": code, "message": message}}


## Deterministically selects the highest-scoring legal move for `team`, or empty if none exist.
static func choose_bot_move(state: Dictionary, team: String) -> Dictionary:
	var enemy_crown: Dictionary = {}
	for candidate: Dictionary in state.get("pieces", []) as Array:
		if bool(candidate.alive) and str(candidate.team) != team and str(candidate.kind) == "crown":
			enemy_crown = candidate
			break
	var moves := Rules.all_legal_moves(state, team)
	if moves.is_empty():
		return {}
	if enemy_crown.is_empty():
		return (moves[0] as Dictionary).duplicate(true)
	var values := {"crown": 10000.0, "rider": 180.0, "gust": 130.0, "reef": 160.0}
	var best_move: Dictionary = {}
	var best_score := -INF
	for move: Dictionary in moves:
		var moving_piece: Dictionary = {}
		for candidate: Dictionary in state.pieces as Array:
			if str(candidate.id) == str(move.piece_id):
				moving_piece = candidate
				break
		if moving_piece.is_empty():
			continue
		var occupant := Rules.piece_at(state.pieces as Array, move.to)
		var approach := Rules.manhattan(moving_piece.square, enemy_crown.square) - Rules.manhattan(move.to, enemy_crown.square)
		var center := 4 - absi(int(move.to.x) - 2) - absi(int(move.to.y) - 2)
		var capture_score := float(values.get(str(occupant.get("kind", "")), 0.0)) if not occupant.is_empty() and str(occupant.team) != team else 0.0
		var score := capture_score + float(approach) * 12.0 + float(center) * 0.15
		if score > best_score or (is_equal_approx(score, best_score) and (best_move.is_empty() or str(move.piece_id) < str(best_move.piece_id))):
			best_score = score
			best_move = move
	return best_move.duplicate(true)


static func _participant(value: Dictionary, team: String) -> Dictionary:
	var participant := {"team": team, "player_id": str(value.get("player_id", "warboard-bot-%s" % team)), "is_bot": bool(value.get("is_bot", true))}
	var identity: Dictionary = value.get("identity", {})
	if not identity.is_empty():
		participant.identity = identity.duplicate(true)
	return participant


static func _create_fighter(piece: Dictionary, x: float, health: int, now_ms: int) -> Dictionary:
	return {
		"piece_id": str(piece.id),
		"team": str(piece.team),
		"position": Vector2(x, 0.0),
		"velocity": Vector2.ZERO,
		"knockback": Vector2.ZERO,
		"health": float(health),
		"next_fire_at_ms": now_ms,
		"last_input_at_ms": now_ms,
		"last_processed_input": -1,
		"last_hit_at_ms": -1,
		"firing": false,
		"aim_yaw": 0.0,
		"input": {"move": Vector2.ZERO, "fire": false},
	}


static func _participant_identity(participant: Dictionary) -> Dictionary:
	var identity: Dictionary = participant.get("identity", {})
	if not identity.is_empty():
		return identity.duplicate(true)
	var team := str(participant.team)
	return {
		"id": str(participant.player_id),
		"name": "%s tide bot" % team.capitalize() if bool(participant.is_bot) else str(participant.player_id),
		"color": "gold" if team == "sun" else "violet",
		"is_bot": bool(participant.is_bot),
	}


static func _move_error(code: String) -> String:
	match code:
		"not-your-turn": return "The other tide has the turn."
		"duel-active": return "Finish the current duel before moving another piece."
		"wrong-team": return "That piece belongs to the other tide."
		"piece-unavailable": return "That piece is no longer on the board."
		"match-complete": return "The opposing Crown has already fallen."
		"turn-expired": return "The turn timer has expired."
	return "That piece cannot travel to the selected square."


static func _segment_distance(start: Vector2, finish: Vector2, point: Vector2) -> float:
	var segment := finish - start
	var length_squared := segment.length_squared()
	var weight := 0.0 if is_zero_approx(length_squared) else clampf((point - start).dot(segment) / length_squared, 0.0, 1.0)
	return point.distance_to(start + segment * weight)
