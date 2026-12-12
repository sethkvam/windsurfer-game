class_name WarboardRules
extends RefCounted

## Pure 5x5 Warboard movement rules. All returned dictionaries and arrays are
## detached so callers cannot mutate authoritative state through a query.

## Side length of the square Warboard grid in tiles.
const BOARD_SIZE := 5
## Canonical team identifiers in turn order.
const TEAMS: Array[String] = ["sun", "storm"]


## Returns the starting array of ten Sun and Storm pieces on the 5x5 grid.
static func create_initial_pieces() -> Array:
	return [
		_piece("storm-rider", "storm", "rider", 0, 0),
		_piece("storm-crown", "storm", "crown", 2, 0),
		_piece("storm-reef", "storm", "reef", 4, 0),
		_piece("storm-gust-west", "storm", "gust", 1, 1),
		_piece("storm-gust-east", "storm", "gust", 3, 1),
		_piece("sun-reef", "sun", "reef", 0, 4),
		_piece("sun-crown", "sun", "crown", 2, 4),
		_piece("sun-rider", "sun", "rider", 4, 4),
		_piece("sun-gust-west", "sun", "gust", 1, 3),
		_piece("sun-gust-east", "sun", "gust", 3, 3),
	]


## Creates a fresh initial board state with Sun moving first.
static func create_initial_state(now_ms: int, turn_duration_ms: int) -> Dictionary:
	return {
		"pieces": create_initial_pieces(),
		"turn": "sun",
		"turn_ends_at_ms": now_ms + turn_duration_ms,
		"duel": {},
		"duel_snapshot": {},
		"last_duel_result": {},
		"winner": "",
	}


## Returns all legal destination squares for `piece_to_move` given `pieces`.
static func legal_moves_for_piece(piece_to_move: Dictionary, pieces: Array) -> Array:
	if not bool(piece_to_move.get("alive", false)):
		return []
	var legal: Array = []
	for square: Vector2i in _movement_candidates(piece_to_move):
		if not _inside_board(square):
			continue
		var occupant := piece_at(pieces, square)
		if not occupant.is_empty() and str(occupant.get("team", "")) == str(piece_to_move.get("team", "")):
			continue
		if _path_is_clear(piece_to_move, square, pieces):
			legal.append(square)
	return legal


## Validates whether `team` can execute `move` against `state`.
static func validate_move(state: Dictionary, team: String, move: Dictionary) -> Dictionary:
	if not str(state.get("winner", "")).is_empty():
		return {"ok": false, "code": "match-complete"}
	if not (state.get("duel", {}) as Dictionary).is_empty():
		return {"ok": false, "code": "duel-active"}
	if str(state.get("turn", "")) != team:
		return {"ok": false, "code": "not-your-turn"}
	var pieces: Array = state.get("pieces", []) as Array
	var piece_id := str(move.get("piece_id", ""))
	var selected := _find_piece(pieces, piece_id)
	if selected.is_empty() or not bool(selected.get("alive", false)):
		return {"ok": false, "code": "piece-unavailable"}
	if str(selected.get("team", "")) != team:
		return {"ok": false, "code": "wrong-team"}
	var target: Variant = move.get("to", null)
	if not target is Vector2i:
		return {"ok": false, "code": "illegal-move"}
	var target_square: Vector2i = target
	if target_square not in legal_moves_for_piece(selected, pieces):
		return {"ok": false, "code": "illegal-move"}
	return {
		"ok": true,
		"piece_id": piece_id,
		"occupant_id": str(piece_at(pieces, target_square).get("id", "")),
	}


## Returns all legal `{piece_id, to}` moves available to `team` in `state`.
static func all_legal_moves(state: Dictionary, team: String) -> Array:
	var pieces: Array = state.get("pieces", []) as Array
	var moves: Array = []
	for candidate: Dictionary in pieces:
		if not bool(candidate.get("alive", false)) or str(candidate.get("team", "")) != team:
			continue
		for square: Vector2i in legal_moves_for_piece(candidate, pieces):
			moves.append({"piece_id": str(candidate.id), "to": square})
	return moves


## Returns the living piece occupying `square`, or an empty dictionary.
static func piece_at(pieces: Array, square: Vector2i) -> Dictionary:
	for candidate: Dictionary in pieces:
		if bool(candidate.get("alive", false)) and candidate.get("square", Vector2i(-1, -1)) == square:
			return candidate
	return {}


## Returns the opposing team name for `team`.
static func opposing_team(team: String) -> String:
	return "storm" if team == "sun" else "sun"


## Returns the Manhattan grid distance between `left` and `right`.
static func manhattan(left: Vector2i, right: Vector2i) -> int:
	return absi(left.x - right.x) + absi(left.y - right.y)


static func _piece(id: String, team: String, kind: String, x: int, y: int) -> Dictionary:
	return {"id": id, "team": team, "kind": kind, "square": Vector2i(x, y), "alive": true}


static func _find_piece(pieces: Array, piece_id: String) -> Dictionary:
	for candidate: Dictionary in pieces:
		if str(candidate.get("id", "")) == piece_id:
			return candidate
	return {}


static func _movement_candidates(piece_to_move: Dictionary) -> Array[Vector2i]:
	var square: Vector2i = piece_to_move.get("square", Vector2i(-1, -1))
	var offsets: Array[Vector2i] = []
	match str(piece_to_move.get("kind", "")):
		"crown":
			for dx in range(-1, 2):
				for dy in range(-1, 2):
					if dx != 0 or dy != 0:
						offsets.append(Vector2i(dx, dy))
		"rider":
			offsets = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(2, 0), Vector2i(-2, 0), Vector2i(0, 2), Vector2i(0, -2)]
		"gust":
			offsets = [Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1), Vector2i(2, 2), Vector2i(2, -2), Vector2i(-2, 2), Vector2i(-2, -2)]
		"reef":
			offsets = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
	var candidates: Array[Vector2i] = []
	for offset in offsets:
		candidates.append(square + offset)
	return candidates


static func _path_is_clear(piece_to_move: Dictionary, destination: Vector2i, pieces: Array) -> bool:
	var origin: Vector2i = piece_to_move.get("square", Vector2i(-1, -1))
	var delta := destination - origin
	if maxi(absi(delta.x), absi(delta.y)) < 2:
		return true
	var middle := origin + Vector2i(signi(delta.x), signi(delta.y))
	return piece_at(pieces, middle).is_empty()


static func _inside_board(square: Vector2i) -> bool:
	return square.x >= 0 and square.x < BOARD_SIZE and square.y >= 0 and square.y < BOARD_SIZE
