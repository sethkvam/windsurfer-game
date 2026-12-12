class_name StormCrownAuthority
extends RefCounted

## Supplied-time Storm Crown zone-control authority. It returns hazard
## impulses for the host room to apply and never mutates player transforms directly.

## Default countdown duration in milliseconds before scoring begins.
const DEFAULT_COUNTDOWN_MS := 3000
## Default active round duration in milliseconds.
const DEFAULT_DURATION_MS := 45000
## Default scoring rate per second inside the crown zone.
const DEFAULT_POINTS_PER_SECOND := 10.0
## Default radius of the moving crown zone in metres.
const DEFAULT_ZONE_RADIUS := 34.0
## Base center of the moving zone over open water south-east of the spawn,
## outside the sanctuary and inside the bots' sailing radius.
const ZONE_BASE := Vector3(57.0, 0.5, 87.0)
## Primary sway vector along the open-water band.
const ZONE_SWAY_ALONG := Vector3(-20.0, 0.0, 13.0)
## Secondary sway vector across the open-water band.
const ZONE_SWAY_ACROSS := Vector3(2.0, 0.0, 3.0)
## Full sway period of the crown zone in milliseconds.
const ZONE_PERIOD_MS := 13000
## Interval in milliseconds between deterministic storm gusts.
const GUST_PERIOD_MS := 5000
## Warning lead time in milliseconds before each storm gust hits.
const GUST_WARNING_MS := 1000
## Interval in milliseconds between deterministic storm waves.
const WAVE_PERIOD_MS := 7500
## Warning lead time in milliseconds before each storm wave hits.
const WAVE_WARNING_MS := 1200
## Velocity impulse magnitude applied by a storm gust in metres per second.
const GUST_IMPULSE := 17.0
## Velocity impulse magnitude applied by a storm wave in metres per second.
const WAVE_IMPULSE := 12.0

var _countdown_ms := DEFAULT_COUNTDOWN_MS
var _duration_ms := DEFAULT_DURATION_MS
var _points_per_second := DEFAULT_POINTS_PER_SECOND
var _zone_radius := DEFAULT_ZONE_RADIUS
var _match := _idle_match()
var _participants: Dictionary = {}
var _last_step_at_ms := 0
var _last_hazard_at_ms := 0
var _applied_hazards: Dictionary = {}


func _init(options: Dictionary = {}) -> void:
	_countdown_ms = int(options.get("countdown_ms", DEFAULT_COUNTDOWN_MS))
	_duration_ms = int(options.get("duration_ms", DEFAULT_DURATION_MS))
	_points_per_second = float(options.get("points_per_second", DEFAULT_POINTS_PER_SECOND))
	_zone_radius = float(options.get("zone_radius", DEFAULT_ZONE_RADIUS))


## Starts a new Storm Crown countdown for all riders currently in the room.
func start(players: Dictionary, now_ms: int) -> Dictionary:
	var started_at_ms := now_ms + _countdown_ms
	_participants.clear()
	_applied_hazards.clear()
	var scores := {}
	# Everyone in the room takes part, eliminated riders too: they score once
	# they respawn. Late joiners wait for the next round.
	for player: Dictionary in players.values():
		var player_id := _player_id(player)
		_participants[player_id] = true
		scores[player_id] = 0.0
	_last_step_at_ms = started_at_ms
	_last_hazard_at_ms = started_at_ms
	_match = {
		"mode": "storm-crown",
		"phase": "countdown",
		"started_at_ms": started_at_ms,
		"ends_at_ms": started_at_ms + _duration_ms,
		"scores": scores,
		"winner_id": "",
	}
	return _update(true, [], true)


## Starts another round once the previous round has reached `results`.
func rematch(players: Dictionary, now_ms: int) -> Dictionary:
	if str(_match.phase) != "results":
		return _update(false, [], false)
	return start(players, now_ms)


## Advances countdown, zone scoring, deterministic hazards, and round completion.
func step(players: Dictionary, now_ms: int) -> Dictionary:
	if str(_match.phase) in ["idle", "results"]:
		return _update(false, [], false)
	var started_at_ms := int(_match.started_at_ms)
	var changed := false
	var lifecycle_changed := false
	if str(_match.phase) == "countdown":
		if now_ms < started_at_ms:
			return _update(false, [], false)
		_match.phase = "active"
		_last_step_at_ms = started_at_ms
		changed = true
		lifecycle_changed = true
	var ends_at_ms := started_at_ms + _duration_ms
	var score_until_ms := mini(now_ms, ends_at_ms)
	var delta_seconds := clampf(float(score_until_ms - _last_step_at_ms) / 1000.0, 0.0, 0.25)
	_last_step_at_ms = score_until_ms
	var zone := zone_at(started_at_ms, score_until_ms)
	if delta_seconds > 0.0:
		for player: Dictionary in players.values():
			var player_id := _player_id(player)
			if not _participants.has(player_id) or _is_eliminated(player) or not _inside_hill(player, zone):
				continue
			var score := float((_match.scores as Dictionary).get(player_id, 0.0)) + delta_seconds * _points_per_second
			(_match.scores as Dictionary)[player_id] = snappedf(score, 0.1)
			changed = true
	var knockbacks := _collect_hazards(players, started_at_ms, now_ms)
	if now_ms >= ends_at_ms:
		_finish(ends_at_ms)
		return _update(true, knockbacks, true)
	return _update(changed or not knockbacks.is_empty(), knockbacks, lifecycle_changed)


## Removes a disconnected rider from active participants and scores.
func remove_player(player_id: String) -> void:
	_participants.erase(player_id)
	(_match.get("scores", {}) as Dictionary).erase(player_id)
	if str(_match.get("winner_id", "")) == player_id:
		_match.winner_id = ""


## Returns a detached snapshot of the current Storm Crown match state.
func match_snapshot() -> Dictionary:
	return _match.duplicate(true)


## Returns the crown zone for `player_id` while a round counts down or is under
## way, as `{"position", "radius"}`, or empty for non-participants.
func zone_for(player_id: String, now_ms: int) -> Dictionary:
	if not str(_match.phase) in ["countdown", "active"] or not _participants.has(player_id):
		return {}
	var started_at_ms := int(_match.started_at_ms)
	return {"position": zone_at(started_at_ms, maxi(now_ms, started_at_ms)), "radius": _zone_radius}


## Returns the world center of the crown zone at `now_ms` for a round starting at `started_at_ms`.
static func zone_at(started_at_ms: int, now_ms: int) -> Vector3:
	var phase := (float(now_ms - started_at_ms) / float(ZONE_PERIOD_MS)) * TAU
	return ZONE_BASE + ZONE_SWAY_ALONG * sin(phase) + ZONE_SWAY_ACROSS * sin(phase * 0.7 + 0.8)


## The next gust and wave: each one's phase (calm, warning or impact),
## impact time and push direction. They follow from the round's start alone,
## so every peer reads them off a snapshot's `started_at_ms` and host clock.
static func hazards_at(started_at_ms: int, now_ms: int) -> Array:
	return [_hazard_state("gust", started_at_ms, now_ms), _hazard_state("wave", started_at_ms, now_ms)]


func _collect_hazards(players: Dictionary, started_at_ms: int, now_ms: int) -> Array:
	var knockbacks: Array = []
	for kind in ["gust", "wave"]:
		var period := GUST_PERIOD_MS if kind == "gust" else WAVE_PERIOD_MS
		var first_impact := maxi(1, floori(float(_last_hazard_at_ms - started_at_ms) / float(period)) + 1)
		var last_impact := floori(float(now_ms - started_at_ms) / float(period))
		for impact_number in range(first_impact, last_impact + 1):
			var sequence := impact_number - 1
			var key := "%s:%d" % [kind, sequence]
			if _applied_hazards.has(key):
				continue
			_applied_hazards[key] = true
			var hazard := _hazard_state(kind, started_at_ms, started_at_ms + impact_number * period)
			var magnitude := GUST_IMPULSE if kind == "gust" else WAVE_IMPULSE
			for player: Dictionary in players.values():
				var player_id := _player_id(player)
				if not _participants.has(player_id) or _is_eliminated(player):
					continue
				knockbacks.append({
					"player_id": player_id,
					"impulse": (hazard.direction as Vector3) * magnitude,
					"source": "storm-gust" if kind == "gust" else "storm-wave",
				})
	_last_hazard_at_ms = maxi(_last_hazard_at_ms, now_ms)
	return knockbacks


func _finish(ends_at_ms: int) -> void:
	var high_score := 0.0
	for score: float in (_match.scores as Dictionary).values():
		high_score = maxf(high_score, score)
	var winners: Array[String] = []
	for player_id: String in (_match.scores as Dictionary).keys():
		if is_equal_approx(float(_match.scores[player_id]), high_score):
			winners.append(player_id)
	_match.phase = "results"
	_match.ends_at_ms = ends_at_ms
	_match.winner_id = winners[0] if winners.size() == 1 else ""


func _update(changed: bool, knockbacks: Array, emit_event: bool) -> Dictionary:
	var events: Array = []
	if emit_event:
		events.append({"type": "mode", "match": match_snapshot()})
	return {"ok": true, "changed": changed, "match": match_snapshot(), "events": events, "knockbacks": knockbacks.duplicate(true)}


static func _idle_match() -> Dictionary:
	return {"mode": "storm-crown", "phase": "idle", "started_at_ms": -1, "ends_at_ms": -1, "scores": {}, "winner_id": ""}


static func _hazard_state(kind: String, started_at_ms: int, now_ms: int) -> Dictionary:
	var period := GUST_PERIOD_MS if kind == "gust" else WAVE_PERIOD_MS
	var warning := GUST_WARNING_MS if kind == "gust" else WAVE_WARNING_MS
	var elapsed := maxi(0, now_ms - started_at_ms)
	var impact_number := maxi(1, ceili(float(elapsed) / float(period)))
	var sequence := impact_number - 1
	var impact_at_ms := started_at_ms + impact_number * period
	var until_impact := impact_at_ms - now_ms
	var angle := float(sequence) * 2.399 + (1.2 if kind == "wave" else 0.0)
	var phase := "calm"
	if until_impact >= 0 and until_impact <= 80:
		phase = "impact"
	elif until_impact > 0 and until_impact <= warning:
		phase = "warning"
	return {
		"kind": kind,
		"phase": phase,
		"sequence": sequence,
		"impact_at_ms": impact_at_ms,
		"direction": Vector3(cos(angle), 0.28 if kind == "wave" else 0.08, sin(angle)),
	}


func _inside_hill(player: Dictionary, center: Vector3) -> bool:
	var position: Vector3 = (player.get("transform", {}) as Dictionary).get("position", Vector3(INF, INF, INF))
	var offset := Vector2(position.x - center.x, position.z - center.z)
	return offset.length_squared() <= _zone_radius * _zone_radius


static func _player_id(player: Dictionary) -> String:
	return str((player.get("identity", {}) as Dictionary).get("id", ""))


static func _is_eliminated(player: Dictionary) -> bool:
	return bool((player.get("health", {}) as Dictionary).get("eliminated", false))
