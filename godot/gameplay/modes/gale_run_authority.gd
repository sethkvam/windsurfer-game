class_name GaleRunAuthority
extends RefCounted

## Supplied-time, host-observed Gale Run authority.

const DEFAULT_COUNTDOWN_MS := 3000
const DEFAULT_MAXIMUM_DURATION_MS := 105000
const DEFAULT_MISSED_CHECKPOINT_PENALTY_MS := 3000
const DEFAULT_ROUTE: Array[Dictionary] = [
	{"id": "hush-gate", "label": "Hush Gate", "position": Vector3(-82.0, 0.0, -78.0), "radius": 14.0},
	{"id": "needle-turn", "label": "Needle Turn", "position": Vector3(-188.0, 0.0, -42.0), "radius": 15.0},
	{"id": "violet-teeth", "label": "Violet Teeth", "position": Vector3(-246.0, 0.0, 92.0), "radius": 16.0},
	{"id": "bellwater", "label": "Bellwater Fall", "position": Vector3(-136.0, 0.0, 208.0), "radius": 15.0},
	{"id": "sky-script", "label": "Sky Script", "position": Vector3(24.0, 0.0, 266.0), "radius": 17.0},
	{"id": "coral-arc", "label": "Coral Arc", "position": Vector3(178.0, 0.0, 184.0), "radius": 16.0},
	{"id": "storm-glass", "label": "Storm Glass", "position": Vector3(244.0, 0.0, 20.0), "radius": 15.0},
	{"id": "golden-lee", "label": "Golden Lee", "position": Vector3(134.0, 0.0, -154.0), "radius": 16.0},
	{"id": "inkwake", "label": "Inkwake", "position": Vector3(-12.0, 0.0, -218.0), "radius": 15.0},
	{"id": "hush-return", "label": "Hush Return", "position": Vector3(-82.0, 0.0, -78.0), "radius": 14.0},
]

var _route: Array = DEFAULT_ROUTE.duplicate(true)
var _countdown_ms := DEFAULT_COUNTDOWN_MS
var _maximum_duration_ms := DEFAULT_MAXIMUM_DURATION_MS
var _missed_checkpoint_penalty_ms := DEFAULT_MISSED_CHECKPOINT_PENALTY_MS
var _progress: Dictionary = {}
var _session_best_ms: Dictionary = {}
var _match := _idle_match()


func _init(options: Dictionary = {}) -> void:
	_route = (options.get("route", DEFAULT_ROUTE) as Array).duplicate(true)
	assert(_route.size() >= 2, "Gale Run requires at least two checkpoints.")
	_countdown_ms = int(options.get("countdown_ms", DEFAULT_COUNTDOWN_MS))
	_maximum_duration_ms = int(options.get("maximum_duration_ms", DEFAULT_MAXIMUM_DURATION_MS))
	_missed_checkpoint_penalty_ms = int(options.get("missed_checkpoint_penalty_ms", DEFAULT_MISSED_CHECKPOINT_PENALTY_MS))


func start(players: Dictionary, now_ms: int) -> Dictionary:
	var riders := _eligible_players(players)
	var started_at_ms := now_ms + _countdown_ms
	_progress.clear()
	var scores := {}
	for rider: Dictionary in riders:
		var player_id := _player_id(rider)
		_progress[player_id] = _fresh_progress()
		scores[player_id] = 0
	_match = {
		"mode": "gale-run",
		"phase": "countdown",
		"started_at_ms": started_at_ms,
		"ends_at_ms": started_at_ms + _maximum_duration_ms,
		"scores": scores,
		"winner_id": "",
	}
	return _update(true)


func rematch(players: Dictionary, now_ms: int) -> Dictionary:
	if str(_match.phase) != "results":
		return _update(false)
	return start(players, now_ms)


func step(players: Dictionary, now_ms: int) -> Dictionary:
	if str(_match.phase) in ["idle", "results"]:
		return _update(false)
	var started_at_ms := int(_match.get("started_at_ms", -1))
	if started_at_ms < 0:
		return _update(false)
	var changed := false
	if str(_match.phase) == "countdown":
		if now_ms < started_at_ms:
			return _update(false)
		_match.phase = "active"
		changed = true

	for player_id: String in _progress.keys():
		var rider: Dictionary = _progress[player_id]
		if int(rider.finish_ms) >= 0:
			continue
		var player: Dictionary = players.get(player_id, {})
		if player.is_empty() or _is_eliminated(player):
			continue
		var currently_inside := {}
		for index in _route.size():
			if _inside_checkpoint(player, _route[index]):
				currently_inside[index] = true
		var expected := int(rider.next_checkpoint)
		var previously_inside: Dictionary = rider.inside
		if currently_inside.has(expected) and not previously_inside.has(expected):
			rider.next_checkpoint = expected + 1
			(_match.scores as Dictionary)[player_id] = int(rider.next_checkpoint)
			changed = true
			if int(rider.next_checkpoint) == _route.size():
				rider.finish_ms = maxi(0, now_ms - started_at_ms) + int(rider.penalty_ms)
				var previous_best := int(_session_best_ms.get(player_id, -1))
				if previous_best < 0 or int(rider.finish_ms) < previous_best:
					_session_best_ms[player_id] = int(rider.finish_ms)
		else:
			var penalized_entries: Dictionary = rider.penalized_entries
			for index: int in currently_inside.keys():
				if index <= expected or previously_inside.has(index):
					continue
				var penalty_key := "%d:%d" % [expected, index]
				if penalized_entries.has(penalty_key):
					continue
				penalized_entries[penalty_key] = true
				rider.penalty_ms = int(rider.penalty_ms) + (index - expected) * _missed_checkpoint_penalty_ms
				changed = true
		rider.inside = currently_inside

	var all_finished := not _progress.is_empty()
	for rider: Dictionary in _progress.values():
		if int(rider.finish_ms) < 0:
			all_finished = false
			break
	if all_finished or now_ms >= started_at_ms + _maximum_duration_ms:
		_finish(now_ms)
		return _update(true)
	return _update(changed)


func remove_player(player_id: String) -> void:
	_progress.erase(player_id)
	_session_best_ms.erase(player_id)
	(_match.get("scores", {}) as Dictionary).erase(player_id)
	if str(_match.get("winner_id", "")) == player_id:
		_match.winner_id = ""


func match_snapshot() -> Dictionary:
	return _match.duplicate(true)


func progress_snapshot(player_id: String) -> Dictionary:
	var rider: Dictionary = _progress.get(player_id, {})
	if rider.is_empty():
		return {}
	return {
		"next_checkpoint": int(rider.next_checkpoint),
		"penalty_ms": int(rider.penalty_ms),
		"finish_ms": int(rider.finish_ms),
	}


## The checkpoint `player_id` enters next while a run counts down or is under
## way; empty once they finish or outside a run.
func next_checkpoint(player_id: String) -> Dictionary:
	var rider: Dictionary = _progress.get(player_id, {})
	if not str(_match.phase) in ["countdown", "active"] or rider.is_empty() or int(rider.finish_ms) >= 0:
		return {}
	return (_route[int(rider.next_checkpoint)] as Dictionary).duplicate(true)


func leaderboard_snapshot() -> Array:
	var entries: Array = []
	for player_id: String in _session_best_ms.keys():
		entries.append({"player_id": player_id, "score": int(_session_best_ms[player_id])})
	entries.sort_custom(func(left: Dictionary, right: Dictionary) -> bool:
		return int(left.score) < int(right.score) or (int(left.score) == int(right.score) and str(left.player_id) < str(right.player_id))
	)
	for index in entries.size():
		entries[index].rank = index + 1
	return entries.duplicate(true)


func route_snapshot() -> Array:
	return _route.duplicate(true)


func _finish(now_ms: int) -> void:
	var started_at_ms := int(_match.get("started_at_ms", now_ms))
	var round_scores := {}
	for player_id: String in _progress.keys():
		var rider: Dictionary = _progress[player_id]
		if int(rider.finish_ms) < 0:
			var missed := _route.size() - int(rider.next_checkpoint)
			rider.finish_ms = _maximum_duration_ms + int(rider.penalty_ms) + missed * _missed_checkpoint_penalty_ms
		round_scores[player_id] = int(rider.finish_ms)
	var lowest := 0
	if not round_scores.is_empty():
		lowest = int(round_scores.values()[0])
		for score: int in round_scores.values():
			lowest = mini(lowest, score)
	var winners: Array[String] = []
	var session_scores := {}
	for player_id: String in round_scores.keys():
		if int(round_scores[player_id]) == lowest:
			winners.append(player_id)
		session_scores[player_id] = int(_session_best_ms.get(player_id, round_scores[player_id]))
	_match = {
		"mode": "gale-run",
		"phase": "results",
		"started_at_ms": started_at_ms,
		"ends_at_ms": mini(now_ms, started_at_ms + _maximum_duration_ms),
		"scores": session_scores,
		"winner_id": winners[0] if winners.size() == 1 else "",
	}


func _update(changed: bool) -> Dictionary:
	var events: Array = []
	if changed:
		events.append({"type": "mode", "match": match_snapshot()})
	return {"ok": true, "changed": changed, "match": match_snapshot(), "events": events, "knockbacks": []}


static func _idle_match() -> Dictionary:
	return {"mode": "gale-run", "phase": "idle", "started_at_ms": -1, "ends_at_ms": -1, "scores": {}, "winner_id": ""}


static func _fresh_progress() -> Dictionary:
	return {"next_checkpoint": 0, "penalty_ms": 0, "finish_ms": -1, "inside": {}, "penalized_entries": {}}


## Everyone in the room races, eliminated riders too: they are back in the
## race once they respawn (owner's rule). Late joiners wait for the next round.
static func _eligible_players(players: Dictionary) -> Array:
	return players.values()


static func _player_id(player: Dictionary) -> String:
	return str((player.get("identity", {}) as Dictionary).get("id", ""))


static func _is_eliminated(player: Dictionary) -> bool:
	return bool((player.get("health", {}) as Dictionary).get("eliminated", false))


static func _inside_checkpoint(player: Dictionary, checkpoint: Dictionary) -> bool:
	var transform: Dictionary = player.get("transform", {})
	var position: Vector3 = transform.get("position", Vector3(INF, INF, INF))
	var center: Vector3 = checkpoint.get("position", Vector3.ZERO)
	var radius := float(checkpoint.get("radius", 0.0))
	var horizontal := Vector2(position.x - center.x, position.z - center.z)
	return horizontal.length_squared() <= radius * radius and absf(position.y - center.y) <= radius * 1.5
