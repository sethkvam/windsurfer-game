extends "res://tests/test_case.gd"

const ModeAuthorityScript := preload("res://gameplay/modes/mode_authority.gd")
const StormCrownScript := preload("res://gameplay/modes/storm_crown_authority.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	_test_gale_run()
	_test_storm_crown()
	_test_storm_zone_stays_in_open_water()
	_test_invalid_command_is_inert()
	if _failures.is_empty():
		print("PASS mode_authority_test: Gale order, penalties, session best, Storm scoring, ties, hazards, rematches and an open-water zone")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_gale_run() -> void:
	var route := [
		{"id": "first", "label": "First", "position": Vector3.ZERO, "radius": 3.0},
		{"id": "finish", "label": "Finish", "position": Vector3(20.0, 0.0, 0.0), "radius": 3.0},
	]
	var authority := ModeAuthorityScript.new({
		"gale_run": {"route": route, "countdown_ms": 0, "maximum_duration_ms": 10000, "missed_checkpoint_penalty_ms": 1000},
	})
	var players := {"mira": _rider("mira", Vector3(20.0, 0.0, 0.0))}
	var start: Dictionary = authority.start("gale-run", players, 0)
	_expect(start.match.phase == "countdown" and int(start.match.started_at_ms) == 0, "Gale Run uses the supplied countdown timestamp")
	authority.step(players, 0)
	players.mira.transform.position = Vector3(10.0, 0.0, 10.0)
	authority.step(players, 100)
	players.mira.transform.position = Vector3.ZERO
	var first_gate: Dictionary = authority.step(players, 200)
	_expect(int(first_gate.match.scores.mira) == 1, "Gale Run accepts the expected checkpoint after an early missed-gate entry")
	players.mira.transform.position = Vector3(20.0, 0.0, 0.0)
	var finish: Dictionary = authority.step(players, 300)
	_expect(finish.match.phase == "results", "Gale Run finishes when every rider completes the route")
	_expect(int(finish.match.scores.mira) == 1300, "Gale Run owns elapsed time plus the missed-checkpoint penalty")
	_expect(finish.match.winner_id == "mira", "Gale Run declares the sole lowest-time rider")

	players.mira.transform.position = Vector3.ZERO
	var rematch: Dictionary = authority.rematch(players, 1000)
	_expect(rematch.match.phase == "countdown" and int(rematch.match.scores.mira) == 0, "Gale Run rematch clears round progress")
	authority.step(players, 1000)
	players.mira.transform.position = Vector3(10.0, 0.0, 10.0)
	authority.step(players, 1050)
	players.mira.transform.position = Vector3(20.0, 0.0, 0.0)
	var faster: Dictionary = authority.step(players, 1200)
	_expect(int(faster.match.scores.mira) == 200, "Gale Run publishes the faster rematch as the session best")
	var detached := authority.match_snapshot()
	detached.scores.mira = 999999
	_expect(int(authority.match_snapshot().scores.mira) == 200, "Gale Run match snapshots are detached")


func _test_storm_crown() -> void:
	var winner_authority := ModeAuthorityScript.new({"storm_crown": {"countdown_ms": 0, "duration_ms": 1000, "points_per_second": 10.0, "zone_radius": 10.0}})
	var players := {
		"mira": _rider("mira", StormCrownScript.zone_at(0, 0)),
		"ivo": _rider("ivo", StormCrownScript.zone_at(0, 0) + Vector3(40.0, 0.0, 0.0)),
	}
	winner_authority.start("storm-crown", players, 0)
	for now_ms in [250, 500, 750, 1000]:
		players.mira.transform.position = StormCrownScript.zone_at(0, now_ms)
		winner_authority.step(players, now_ms)
	var result := winner_authority.match_snapshot()
	_expect(is_equal_approx(float(result.scores.mira), 10.0) and is_zero_approx(float(result.scores.ivo)), "Storm Crown scores only host-observed moving-zone occupancy")
	_expect(result.phase == "results" and result.winner_id == "mira", "Storm Crown declares the sole high scorer")

	var tie_authority := ModeAuthorityScript.new({"storm_crown": {"countdown_ms": 0, "duration_ms": 8000, "zone_radius": 20.0}})
	var tied := {
		"mira": _rider("mira", StormCrownScript.zone_at(0, 0)),
		"ivo": _rider("ivo", StormCrownScript.zone_at(0, 0)),
	}
	tie_authority.start("storm-crown", tied, 0)
	var center := StormCrownScript.zone_at(0, 4900)
	tied.mira.transform.position = center
	tied.ivo.transform.position = center
	tie_authority.step(tied, 4900)
	center = StormCrownScript.zone_at(0, 5050)
	tied.mira.transform.position = center
	tied.ivo.transform.position = center
	var impact: Dictionary = tie_authority.step(tied, 5050)
	_expect(impact.knockbacks.size() == 2, "Storm Crown emits one host-owned gust impulse per active participant")
	_expect(impact.knockbacks.all(func(entry: Dictionary) -> bool: return entry.source == "storm-gust"), "Storm Crown labels deterministic gust impacts")
	var warning: Dictionary = StormCrownScript.hazards_at(0, 4300)[0]
	_expect(warning.phase == "warning" and int(warning.impact_at_ms) == 5000, "Storm Crown exposes deterministic hazard warnings")
	center = StormCrownScript.zone_at(0, 8000)
	tied.mira.transform.position = center
	tied.ivo.transform.position = center
	tie_authority.step(tied, 8000)
	_expect(tie_authority.match_snapshot().winner_id == "", "Storm Crown represents a tie without inventing a winner")
	var rematch: Dictionary = tie_authority.rematch(tied, 9000)
	_expect(rematch.match.phase == "countdown" and is_zero_approx(float(rematch.match.scores.mira)), "Storm Crown rematch clears scores and result state")


## Every rider can contest the whole Storm Crown zone wherever it drifts: all
## of it stays on open water, inside the farthest point bots aim at (so inside
## the boundary reef too) and outside the sanctuary, where riders cannot be shot.
func _test_storm_zone_stays_in_open_water() -> void:
	var radius := StormCrownScript.DEFAULT_ZONE_RADIUS
	var nearest := INF
	var farthest := 0.0
	var island_gap := INF
	# Both sways repeat after ten drift periods.
	for now_ms in range(0, StormCrownScript.ZONE_PERIOD_MS * 10, 50):
		var centre := StormCrownScript.zone_at(0, now_ms)
		var flat := Vector2(centre.x, centre.z)
		nearest = minf(nearest, flat.length() - radius)
		farthest = maxf(farthest, flat.length() + radius)
		for island: Array in GameConfig.ISLANDS:
			var island_centre := island[1] as Vector3
			island_gap = minf(island_gap, flat.distance_to(Vector2(island_centre.x, island_centre.z)) - float(island[2]) - radius)
	_expect(farthest <= BotPilot.BOUNDARY_RADIUS_M, "the Storm Crown zone reaches no farther than bots sail (%.1f m out, bots %.1f m, reef %.1f m)" % [farthest, BotPilot.BOUNDARY_RADIUS_M, BotPilot.REEF_INNER_RADIUS_M])
	_expect(nearest >= CombatAuthority.SANCTUARY_RADIUS, "the Storm Crown zone stays outside the sanctuary (%.1f m from centre, sanctuary %.1f m)" % [nearest, CombatAuthority.SANCTUARY_RADIUS])
	_expect(island_gap >= 0.0, "the Storm Crown zone never covers an island (%.1f m clear)" % island_gap)


func _test_invalid_command_is_inert() -> void:
	var authority := ModeAuthorityScript.new()
	var players := {"mira": _rider("mira", Vector3.ZERO)}
	authority.start("storm-crown", players, 10)
	var before := authority.match_snapshot()
	var denied: Dictionary = authority.handle_command("mira", {"type": "warboard-move", "piece_id": "x", "to": Vector2i.ZERO}, players, 11)
	_expect(not bool(denied.ok) and denied.error.code == "mode-not-ready", "commands for another mode return a stable error")
	_expect(authority.match_snapshot() == before, "an invalid mode command does not mutate authority state")


func _rider(player_id: String, position: Vector3, is_bot: bool = false) -> Dictionary:
	return {
		"identity": {"id": player_id, "name": player_id, "color": "coral", "is_bot": is_bot},
		"transform": {"position": position, "yaw": 0.0, "velocity": Vector3.ZERO},
		"health": {"current": 100, "max": 100, "eliminated": false, "respawn_at_ms": -1},
		"score": 0,
	}


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures.append("FAIL mode_authority_test: " + message)
