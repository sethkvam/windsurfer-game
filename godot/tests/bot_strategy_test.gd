extends "res://tests/test_case.gd"

## A18: host bots sail the activity's objective with only RiderIntent. A bot
## rounds a downwind and then a dead-upwind Gale Run mark hidden behind
## HomeIsland in order, never closer to the island than its board allows; it
## turns downwind through a gybe and upwind through a tack; and stopped head
## to wind it sails itself out of irons well before the no-headway restart.

const Contract := preload("res://network/network_contract.gd")
const ServerScript := preload("res://gameplay/native_game_server.gd")
const BotPilotScript := preload("res://gameplay/bot_pilot.gd")

const STEP_SECONDS := 1.0 / 60.0
## HomeIsland's collision radius (0.88 of 28 m) plus the board's half-length.
const HOME_CONTACT_M := 28.0 * 0.88 + 1.8

var _failures: Array[String] = []
var _metrics := {}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_turn_direction()
	_test_gale_run_round_the_island()
	_test_irons_escape()
	if _failures.is_empty():
		print("PASS bot_strategy_test: a bot rounds a downwind then a dead-upwind mark behind HomeIsland in order in %.1f s (identical on a rerun), at least %.1f m off the island's edge, with no restart; from head to wind it clears 70° off the wind in %.1f s and makes %.1f m/s by %.1f s" % [_metrics.gale_seconds, _metrics.island_margin, _metrics.irons_turned, _metrics.irons_speed, _metrics.irons_seconds])
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_turn_direction() -> void:
	var upwind := 0.0
	# Broad reach to broad reach on the other side: bear away through downwind.
	var gybe := BotPilotScript.turn_toward(deg_to_rad(120.0), deg_to_rad(-120.0), upwind, 12.0)
	_expect(gybe > 0.0, "a turn between downwind headings gybes (yaw change %.2f rad)" % gybe)
	# A reach toward close-hauled on the other tack at speed: tack through the wind.
	var tack := BotPilotScript.turn_toward(deg_to_rad(80.0), deg_to_rad(-75.0), upwind, 12.0)
	_expect(tack < 0.0 and tack > -PI, "an upwind turn at speed tacks (yaw change %.2f rad)" % tack)
	# The same turn too slowly to carry through the wind gybes instead.
	var slow := BotPilotScript.turn_toward(deg_to_rad(80.0), deg_to_rad(-75.0), upwind, 2.0)
	_expect(slow > 0.0, "a slow upwind turn bears away instead of stalling in a tack (yaw change %.2f rad)" % slow)


## The room's own wind (Flat Water) blows toward +X/+Z, so (60, 40) is
## downwind of the spawn and (-110, -40) is dead upwind of it with HomeIsland
## (-68, -20) on the straight line between them.
func _sail_gale_run() -> Dictionary:
	var route: Array[Dictionary] = [
		{"id": "downwind", "label": "Downwind", "position": Vector3(60.0, 0.0, 40.0), "radius": 7.0},
		{"id": "behind-home", "label": "Behind Home", "position": Vector3(-110.0, 0.0, -40.0), "radius": 7.0},
	]
	var server := ServerScript.new({"room_id": "bots", "modes": {"gale_run": {"route": route, "countdown_ms": 0, "maximum_duration_ms": 300_000}}})
	server.join_peer(1, {"protocol": Contract.PROTOCOL_VERSION, "name": "Mira", "color": "coral"}, 0)
	server.reconcile_solo_bot(0)
	var bot_id := _bot_id(server)
	server.handle_command(1, {"type": "join-mode", "mode": "gale-run"}, 0)
	var home := Vector2(-68.0, -20.0)
	var closest := INF
	var restarts := 0
	var last_yaw := NAN
	var now_ms := 0
	var finish_ms := -1
	for tick in 240 * 60:
		now_ms = roundi((tick + 1) * STEP_SECONDS * 1000.0)
		server.step(now_ms, STEP_SECONDS)
		var transform_state := (server.players[bot_id] as Dictionary).transform as Dictionary
		var position := transform_state.position as Vector3
		closest = minf(closest, Vector2(position.x, position.z).distance_to(home))
		var yaw := float(transform_state.yaw)
		# A restart turns the board instantly; sailing turns at most ~2 rad/s.
		if not is_nan(last_yaw) and absf(wrapf(yaw - last_yaw, -PI, PI)) > 0.3:
			restarts += 1
		last_yaw = yaw
		var match_state := server.snapshot(now_ms).match as Dictionary
		if int((match_state.scores as Dictionary).get(bot_id, 0)) >= route.size() or str(match_state.phase) == "results":
			finish_ms = now_ms
			break
	var scores := (server.snapshot(now_ms).match as Dictionary).scores as Dictionary
	return {"finish_ms": finish_ms, "closest": closest, "restarts": restarts, "score": int(scores.get(bot_id, 0))}


func _test_gale_run_round_the_island() -> void:
	var run := _sail_gale_run()
	_metrics.gale_seconds = float(run.finish_ms) / 1000.0
	_metrics.island_margin = float(run.closest) - HOME_CONTACT_M
	_expect(int(run.finish_ms) > 0, "the bot rounds both marks in order (reached %d of 2)" % int(run.score))
	_expect(float(run.closest) > HOME_CONTACT_M, "the bot beats around HomeIsland, not into it (closest %.1f m from its centre, contact at %.1f m)" % [run.closest, HOME_CONTACT_M])
	_expect(int(run.restarts) == 0, "the bot finishes without a no-headway restart (%d)" % int(run.restarts))
	var rerun := _sail_gale_run()
	_expect(int(rerun.finish_ms) == int(run.finish_ms) and is_equal_approx(float(rerun.closest), float(run.closest)), "the same room replays the same bot run (%d vs %d ms)" % [rerun.finish_ms, run.finish_ms])


func _test_irons_escape() -> void:
	var server := ServerScript.new({"room_id": "irons"})
	server.join_peer(1, {"protocol": Contract.PROTOCOL_VERSION, "name": "Mira", "color": "coral"}, 0)
	server.reconcile_solo_bot(0)
	var bot_id := _bot_id(server)
	var start := Vector3(0.0, 0.8, 40.0)
	var wind := SailingDynamics.resolve_true_wind(server._wind_field.sample_at(start, 0.0))
	var upwind := atan2(wind.x, wind.z)
	var transform_state := (server.players[bot_id] as Dictionary).transform as Dictionary
	transform_state.position = start
	transform_state.yaw = upwind
	transform_state.velocity = Vector3.ZERO
	var turned := -1.0
	var now_ms := 0
	for tick in 300:
		now_ms = roundi((tick + 1) * STEP_SECONDS * 1000.0)
		server.step(now_ms, STEP_SECONDS)
		var yaw := float(((server.players[bot_id] as Dictionary).transform as Dictionary).yaw)
		if turned < 0.0 and absf(wrapf(yaw - upwind, -PI, PI)) > deg_to_rad(70.0):
			turned = (tick + 1) * STEP_SECONDS
	var velocity := ((server.players[bot_id] as Dictionary).transform as Dictionary).velocity as Vector3
	_metrics.irons_turned = turned
	_metrics.irons_seconds = 300 * STEP_SECONDS
	_metrics.irons_speed = Vector2(velocity.x, velocity.z).length()
	# Before A18 the bot only steered at half lock, took ~9 s to bear away and
	# was usually restarted at 6 s. Backing the sail clears in ~2.5 s.
	_expect(turned > 0.0 and turned < 4.0, "a bot in irons bears away past 70° within 4 s (%.1f s)" % turned)
	_expect(_metrics.irons_speed > 4.0, "and is sailing by 5 s (%.1f m/s)" % _metrics.irons_speed)


func _bot_id(server: NativeGameServer) -> String:
	for player_id in server.players.keys():
		if str(player_id).begins_with("bot-"):
			return str(player_id)
	_expect(false, "a solo room adds a bot")
	return ""


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
