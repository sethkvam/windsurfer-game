class_name NativeGameServer
extends RefCounted

## One-room host authority. The transport authenticates each command to a peer,
## and this module owns state mutation, movement, combat, pickups, bots, modes,
## and detached snapshots. It never reads local Input or the SceneTree clock.
##
## Every rider the host does not drive itself (remote peers and bots) sails the
## same headless `RiderSim` as the local player, fed one `RiderIntent` per tick
## from its latest input command. The optional `body_factory` returns a
## collision body (the game passes a `CharacterBody3D` in its world) so these
## riders meet islands and ramps, while without it they use a `FreeBody` with
## no collisions. Grind rails come from the optional `rail_source`.

const Contract := preload("res://network/network_contract.gd")
const CombatAuthorityScript := preload("res://gameplay/combat/combat_authority.gd")
const ModeAuthorityScript := preload("res://gameplay/modes/mode_authority.gd")
const RiderSimScript := preload("res://player/rider_sim.gd")
const RiderIntentScript := preload("res://player/rider_intent.gd")
const BotPilotScript := preload("res://gameplay/bot_pilot.gd")

## Horizontal collection radius in metres for world pickups.
const PICKUP_RADIUS := 7.0
## Delay in milliseconds before a collected pickup respawns.
const PICKUP_RESPAWN_MS := 15_000
## Idle timeout in milliseconds after which stale client axes reset to neutral.
const INPUT_TIMEOUT_MS := 250
## Half-extent in metres clamping simulated rider positions inside the arena.
const WORLD_LIMIT := 340.0
## Maximum velocity magnitude accepted for externally driven host transforms.
const MAX_AUTHORITY_SPEED := 66.0
## Smallest move or push of a driven rider worth handing back (m, m/s).
const HANDBACK_EPSILON := 0.01
## Outside an activity, bots reach back and forth across the wind through the
## spawn, within about this radius of it.
const BOT_ROAM_RADIUS := 88.0

## Deterministic spawn offsets around the room's spawn origin.
const SPAWN_OFFSETS: Array[Vector3] = [
	Vector3(-8.0, 0.8, -6.0),
	Vector3(8.0, 0.8, -6.0),
	Vector3(-12.0, 0.8, 8.0),
	Vector3(12.0, 0.8, 8.0),
	Vector3(0.0, 0.8, -16.0),
	Vector3(0.0, 0.8, 16.0),
	Vector3(-18.0, 0.8, 0.0),
	Vector3(18.0, 0.8, 0.0),
]

## Bounded identifier of this authoritative room.
var room_id := Contract.DEFAULT_ROOM_ID
## Authoritative player state dictionaries keyed by string player id.
var players: Dictionary = {}

var _combat: CombatAuthority
var _modes: ModeAuthority
var _mode_options: Dictionary = {}
var _inputs: Dictionary = {}
var _externally_driven: Dictionary = {}
# player id -> the pose last written by set_authority_transform (or taken by
# take_handback), so the room's own moves and pushes can be handed back.
var _driven_poses: Dictionary = {}
var _bot_fire_sequence: Dictionary = {}
var _pickups: Array[Dictionary] = []
var _tick := 0
var _last_step_ms := -1
var _spawn_origin := Vector3.ZERO
var _next_bot_id := 1
var _bot_phase := 0.0
var _wind_field: WindField
var _owns_wind_field := false
var _rail_source := Callable()
var _body_factory := Callable()
# player_id -> RiderSim for every rider the host simulates.
var _riders: Dictionary = {}
# player_id -> the pose last written from that rider's sim, so combat respawns
# and mode knockbacks applied to the room state can be fed back into the sim.
var _written_poses: Dictionary = {}
var _intent := RiderIntentScript.new()
# player_id -> BotPilot for every bot.
var _bot_pilots: Dictionary = {}
# The world last sent whole, without its clock, and when it is next due.
var _sent_world: Dictionary = {}
var _world_keyframe_due_ms := -1


func _init(options: Dictionary = {}) -> void:
	room_id = str(options.get("room_id", Contract.DEFAULT_ROOM_ID)).strip_edges().substr(0, 24)
	if room_id.is_empty():
		room_id = Contract.DEFAULT_ROOM_ID
	_spawn_origin = options.get("spawn_origin", Vector3.ZERO) as Vector3
	# The game passes its own wind field so remote riders sail the same wind as
	# the host. A standalone room owns a field outside the tree, which stays on
	# Flat Water, and advances its clock.
	_wind_field = options.get("wind_field", null) as WindField
	if _wind_field == null:
		_wind_field = WindField.new()
		_owns_wind_field = true
	_rail_source = options.get("rail_source", Callable()) as Callable
	_body_factory = options.get("body_factory", Callable()) as Callable
	_combat = CombatAuthorityScript.new()
	_combat.configure(options.get("combat", {}) as Dictionary)
	_mode_options = (options.get("modes", {}) as Dictionary).duplicate(true)
	_modes = ModeAuthorityScript.new(_mode_options)
	_pickups = _create_pickups()


func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE:
		return
	for rider in _riders.values():
		_release_body(rider)
	if _owns_wind_field and is_instance_valid(_wind_field):
		_wind_field.free()


## Validates `hello_payload` and admits `peer_id` into the room, returning its
## player entry and an initial detached snapshot.
func join_peer(peer_id: int, hello_payload: Variant, now_ms: int) -> Dictionary:
	var hello_result := Contract.sanitize_hello(hello_payload)
	if not bool(hello_result.ok):
		return {"ok": false, "error": (hello_result.error as Dictionary).duplicate(true)}
	var player_id := str(peer_id)
	if players.has(player_id):
		return _error("already-joined", "This peer has already joined the room.")
	if _human_count() >= Contract.MAX_PLAYERS:
		return _error("room-full", "The wind circle already has eight riders.")
	_remove_replacement_bot_if_needed()
	var hello := hello_result.value as Dictionary
	var position := _spawn_for_index(players.size())
	var player := Contract.make_player(player_id, str(hello.name), str(hello.color), false, position)
	players[player_id] = player
	_inputs.erase(player_id)
	_combat.register_player(player_id, position)
	_modes.add_player(players, now_ms)
	_last_step_ms = now_ms if _last_step_ms < 0 else _last_step_ms
	var result := {
		"ok": true,
		"player_id": player_id,
		"player": (player as Dictionary).duplicate(true),
		"snapshot": snapshot(now_ms),
	}
	# The next broadcast carries the whole world for the new rider too.
	_sent_world = {}
	return result


## Removes `peer_id` and cleans up its rider sim, combat authority, and mode seat.
func disconnect_peer(peer_id: int) -> void:
	_remove_player(str(peer_id))


## Returns true if `peer_id` currently has a player entry in the room.
func has_peer(peer_id: int) -> bool:
	return players.has(str(peer_id))


## Sanitizes and executes one client or host command attributed to `peer_id`.
func handle_command(peer_id: int, payload: Variant, now_ms: int) -> Dictionary:
	var player_id := str(peer_id)
	if not players.has(player_id):
		return _error("not-joined", "Join the room before sending game input.")
	var sanitized := Contract.sanitize_command(payload)
	if not bool(sanitized.ok):
		return {"events": [], "error": (sanitized.error as Dictionary).duplicate(true)}
	var command := sanitized.value as Dictionary
	var kind := str(command.type)
	if kind == "input":
		var player := players[player_id] as Dictionary
		var sequence := int(command.sequence)
		if sequence <= int(player.get("last_processed_input", -1)):
			return _error("stale-input", "Input sequence was already processed.")
		player.last_processed_input = sequence
		player.last_input_at_ms = now_ms
		# Snapshots carry the kit so every client draws this rider's sail and board.
		player.kit = (command.kit as Dictionary).duplicate()
		var buffered := command.duplicate(true)
		# Only the latest command is kept, so carry presses the host has not
		# simulated yet instead of letting a newer command overwrite them.
		var previous := _inputs.get(player_id, {}) as Dictionary
		if not previous.is_empty():
			for edge in Contract.INPUT_EDGES:
				buffered[edge] = bool(buffered[edge]) or bool((previous.command as Dictionary).get(edge, false))
		_inputs[player_id] = {"command": buffered, "received_at_ms": now_ms}
		return {"events": []}
	if kind in ["fire", "reload", "select-weapon"]:
		var match_state := _modes.match_snapshot()
		if kind == "fire" and not bool(Contract.phase_policy(str(match_state.get("mode", "")), str(match_state.get("phase", "idle"))).combat):
			return _error("combat-held", "Weapons are held in this part of the activity.")
		return _combat.handle_command(player_id, command, players, now_ms)
	if kind in ["join-mode", "rematch"] and peer_id != Contract.HOST_PEER_ID:
		return _error("host-only", "Only the host can change or restart the room's activity.")
	if kind == "join-mode":
		if str(command.mode) == "open-world":
			_modes = ModeAuthorityScript.new(_mode_options)
			return {"events": [{"type": "mode", "match": _modes.match_snapshot()}]}
		_begin_round()
		return _modes.start(str(command.mode), players, now_ms)
	# A rematch only restarts a finished round and revives nobody mid-round.
	if kind == "rematch" and str(_modes.match_snapshot().get("phase", "")) == "results":
		_begin_round()
	if kind in ["rematch", "warboard-move", "warboard-duel-input"]:
		return _modes.handle_command(player_id, command, players, now_ms)
	return _error("unsupported-command", "The authoritative room does not handle that command.")


## Advances simulated riders, bots, pickups, combat, and the active mode by one tick.
func step(now_ms: int, requested_delta: float = -1.0) -> Array:
	var delta := requested_delta
	if delta < 0.0:
		delta = 0.0 if _last_step_ms < 0 else float(now_ms - _last_step_ms) / 1000.0
	delta = clampf(delta, 0.0, 0.1)
	_last_step_ms = now_ms
	_tick += 1
	_bot_phase += delta
	if _owns_wind_field:
		_wind_field.simulation_time_seconds += delta
	var events: Array = []
	var match_state := _modes.match_snapshot()
	# Results end on their own: the next round starts after the hold.
	if str(match_state.get("phase", "")) == "results" and _modes.results_due(now_ms):
		_begin_round()
		var next_round := _modes.rematch(players, now_ms)
		if bool(next_round.get("ok", false)):
			events.append_array(next_round.get("events", []) as Array)
			match_state = _modes.match_snapshot()
	# One declared table says what each phase allows, on the host and on every
	# client (Contract.phase_policy).
	var policy := Contract.phase_policy(str(match_state.get("mode", "")), str(match_state.get("phase", "idle")))
	var riders_frozen := bool(policy.rider_locked)

	for player_id_value in players.keys():
		var player_id := str(player_id_value)
		var player := players[player_id] as Dictionary
		if not _externally_driven.has(player_id):
			_simulate_player(player_id, player, now_ms, delta, riders_frozen)
		if bool(policy.bot_fire) and bool((player.identity as Dictionary).get("is_bot", false)):
			events.append_array(_maybe_bot_fire(player_id, player, now_ms))
		if bool(policy.combat):
			_collect_nearby_pickup(player_id, player, now_ms, events)

	if bool(policy.combat):
		events.append_array(_combat.step(players, now_ms, delta))
	else:
		# Respawns still come round while riders are held, so nobody sits out
		# the next round eliminated.
		_combat.step_respawns(players, now_ms)
	var mode_update := _modes.step(players, now_ms)
	if bool(mode_update.get("ok", true)):
		events.append_array(mode_update.get("events", []) as Array)
		for knockback_value in mode_update.get("knockbacks", []):
			var knockback := knockback_value as Dictionary
			var target_id := str(knockback.get("player_id", ""))
			var target := players.get(target_id, {}) as Dictionary
			if target.is_empty():
				continue
			var transform_state := target.get("transform", {}) as Dictionary
			transform_state.velocity = (transform_state.get("velocity", Vector3.ZERO) as Vector3) + (knockback.get("impulse", Vector3.ZERO) as Vector3)

	for pickup in _pickups:
		if not bool(pickup.active) and int(pickup.respawn_at_ms) >= 0 and now_ms >= int(pickup.respawn_at_ms):
			pickup.active = true
			pickup.respawn_at_ms = -1
	return events


## Feeds the host rider's real native physics pose into the room, along with
## whether its sail is up so clients cast its wind shadow only then. This method
## is never remotely callable, and remote peers remain input-only.
func set_authority_transform(player_id: String, position: Vector3, yaw: float, velocity: Vector3, sail_up: bool = true) -> bool:
	var player := players.get(player_id, {}) as Dictionary
	if player.is_empty() or not position.is_finite() or not velocity.is_finite() or not is_finite(yaw):
		return false
	if absf(position.x) > WORLD_LIMIT or absf(position.z) > WORLD_LIMIT or position.y < -20.0 or position.y > 80.0:
		return false
	var transform_state := player.transform as Dictionary
	transform_state.position = position
	transform_state.yaw = wrapf(yaw, -PI, PI)
	transform_state.velocity = velocity.limit_length(MAX_AUTHORITY_SPEED)
	player.sail_up = sail_up
	_externally_driven[player_id] = true
	_driven_poses[player_id] = _pose_of(transform_state)
	_release_body(_riders.get(player_id, null))
	_riders.erase(player_id)
	_written_poses.erase(player_id)
	return true


## What the room did to an externally driven rider since the host scene
## last wrote its pose: {"teleport": {position, yaw}} when the room moved it
## (a respawn, a round's revive), else {"impulse": Vector3} when it pushed it
## (a hit's knockback, a Storm Crown gust or wave), else {}. The host's own
## rider is simulated locally, so these must be handed back to it, or the next
## written pose erases them. Call it before set_authority_transform.
func take_handback(player_id: String) -> Dictionary:
	var player := players.get(player_id, {}) as Dictionary
	var written := _driven_poses.get(player_id, {}) as Dictionary
	if player.is_empty() or written.is_empty():
		return {}
	var now := _pose_of(player.transform as Dictionary)
	_driven_poses[player_id] = now
	if (now.position as Vector3).distance_to(written.position as Vector3) > HANDBACK_EPSILON:
		return {"teleport": {"position": now.position, "yaw": now.yaw}}
	var impulse := (now.velocity as Vector3) - (written.velocity as Vector3)
	if impulse.length() > HANDBACK_EPSILON:
		return {"impulse": impulse}
	return {}


static func _pose_of(transform_state: Dictionary) -> Dictionary:
	return {
		"position": transform_state.get("position", Vector3.ZERO) as Vector3,
		"yaw": float(transform_state.get("yaw", 0.0)),
		"velocity": transform_state.get("velocity", Vector3.ZERO) as Vector3,
	}


## Ensures a one-human room has a Squall bot and removes bots once two humans join.
func reconcile_solo_bot(now_ms: int) -> void:
	var humans := _human_count()
	var bot_ids: Array[String] = []
	for player_id_value in players.keys():
		var player_id := str(player_id_value)
		var player := players[player_id] as Dictionary
		if bool((player.identity as Dictionary).get("is_bot", false)):
			bot_ids.append(player_id)
	if humans == 1 and bot_ids.is_empty() and players.size() < Contract.MAX_PLAYERS:
		_add_bot(now_ms)
	elif humans >= 2:
		for bot_id in bot_ids:
			_remove_player(bot_id)


## Builds a detached schema-v1 room snapshot for broadcast or local consumption.
func snapshot(now_ms: int) -> Dictionary:
	return Contract.make_snapshot(
		_tick,
		now_ms,
		room_id,
		players,
		_combat.projectile_snapshot(),
		_pickups,
		_modes.match_snapshot(),
		_modes.warboard_snapshot(),
		_world_state(now_ms)
	)


# The host's world for a snapshot. The clock goes every time. The weather,
# sea and shifts, over a kilobyte, go when they change, at least every
# WORLD_KEYFRAME_MS, and straight after a rider joins.
func _world_state(now_ms: int) -> Dictionary:
	var world := _wind_field.host_state()
	var clock: float = world.time
	world.erase("time")
	if world == _sent_world and now_ms < _world_keyframe_due_ms:
		return {"time": clock}
	_sent_world = world.duplicate()
	_world_keyframe_due_ms = now_ms + Contract.WORLD_KEYFRAME_MS
	world.time = clock
	return world


func _simulate_player(player_id: String, player: Dictionary, now_ms: int, delta: float, frozen: bool) -> void:
	var rider := _rider_for(player_id, player)
	var is_bot := bool((player.identity as Dictionary).get("is_bot", false))
	if bool((player.health as Dictionary).get("eliminated", false)):
		# A press made while eliminated is spent, not carried to the respawn.
		if not is_bot:
			_buffered_input(player_id, now_ms)
		return
	# Read input even while frozen so a press made during a countdown is spent.
	var input := _bot_input(player_id, rider, now_ms) if is_bot else _buffered_input(player_id, now_ms)
	if frozen or delta <= 0.0:
		return
	Contract.fill_rider_intent(input, _intent)
	var kit := Kit.from_dict(input.get("kit", {}) as Dictionary)
	if not kit.equals(rider.kit):
		rider.kit = kit
	if int((player.inventory as Dictionary).get("tailwind_until_ms", -1)) > now_ms:
		rider.boost_charge = 1.0
	rider.step(delta, _intent)
	if is_bot:
		_bot_pilot(player_id).unstick(rider, delta)
	_keep_in_world(rider)
	_write_pose(player_id, player, rider)


# Returns this player's sim, first applying any pose the room changed since the
# sim last wrote it: a combat respawn or reset moves the rider to the new pose,
# and a knockback changes only its velocity.
func _rider_for(player_id: String, player: Dictionary) -> RiderSim:
	var transform_state := player.transform as Dictionary
	var position := transform_state.get("position", Vector3.ZERO) as Vector3
	var yaw := float(transform_state.get("yaw", 0.0))
	var velocity := transform_state.get("velocity", Vector3.ZERO) as Vector3
	var rider := _riders.get(player_id, null) as RiderSim
	var written := _written_poses.get(player_id, {}) as Dictionary
	if rider == null or written.position != position or not is_equal_approx(float(written.yaw), yaw):
		if rider == null:
			rider = RiderSimScript.new()
			if _body_factory.is_valid():
				rider.body = _body_factory.call()
			rider.wind_field = _wind_field
			rider.rail_source = _rail_source
			_riders[player_id] = rider
		rider.spawn_transform = Transform3D(Basis(Vector3.UP, yaw), position)
		rider.reset_to_spawn()
		rider.body.velocity = velocity
		_write_pose(player_id, player, rider)
	elif written.velocity != velocity:
		rider.body.velocity = velocity
		written.velocity = velocity
	return rider


func _write_pose(player_id: String, player: Dictionary, rider: RiderSim) -> void:
	var transform_state := player.transform as Dictionary
	var body_transform: Transform3D = rider.body.global_transform
	transform_state.position = body_transform.origin
	transform_state.yaw = wrapf(body_transform.basis.get_euler().y, -PI, PI)
	transform_state.velocity = rider.body.velocity
	# Clients cast this rider's wind shadow only while its sail is up.
	player.sail_up = not rider.is_wiped_out
	_written_poses[player_id] = _pose_of(transform_state)


func _keep_in_world(rider: RiderSim) -> void:
	var body_transform: Transform3D = rider.body.global_transform
	var origin := body_transform.origin
	var bounded := Vector3(clampf(origin.x, -WORLD_LIMIT, WORLD_LIMIT), origin.y, clampf(origin.z, -WORLD_LIMIT, WORLD_LIMIT))
	if bounded == origin:
		return
	body_transform.origin = bounded
	rider.body.global_transform = body_transform
	var velocity: Vector3 = rider.body.velocity
	if bounded.x != origin.x:
		velocity.x = 0.0
	if bounded.z != origin.z:
		velocity.z = 0.0
	rider.body.velocity = velocity


func _buffered_input(player_id: String, now_ms: int) -> Dictionary:
	var buffered := _inputs.get(player_id, {}) as Dictionary
	if buffered.is_empty():
		return {}
	var command := buffered.command as Dictionary
	var input := command.duplicate(true)
	# A press is simulated once, while held axes repeat until the next command.
	for edge in Contract.INPUT_EDGES:
		command[edge] = false
	if now_ms - int(buffered.get("received_at_ms", 0)) > INPUT_TIMEOUT_MS:
		# A stalled client lets go of the controls but keeps its kit.
		return {"kit": input.get("kit", {})}
	return input


# Sails a bot toward its activity's objective (the next Gale Run checkpoint,
# the Storm Crown zone) or, with none, the water around the spawn.
func _bot_input(player_id: String, rider: RiderSim, now_ms: int) -> Dictionary:
	var objective := _modes.bot_objective(player_id, now_ms)
	if objective.is_empty():
		objective = {"position": _spawn_origin, "hold_radius": BOT_ROAM_RADIUS}
	return _bot_pilot(player_id).input_for(rider, objective.position as Vector3, float(objective.hold_radius), _bot_phase)


func _bot_pilot(player_id: String) -> BotPilot:
	if not _bot_pilots.has(player_id):
		_bot_pilots[player_id] = BotPilotScript.new(_bot_pilots.size())
	return _bot_pilots[player_id] as BotPilot


func _maybe_bot_fire(player_id: String, player: Dictionary, now_ms: int) -> Array:
	var inventory := player.inventory as Dictionary
	var weapons := inventory.weapons as Dictionary
	var held := weapons[str(inventory.selected)] as Dictionary
	if int(held.ammo) <= 0 and int(held.reserve) > 0:
		# An empty magazine refills from reserve, while an active reload continues.
		_combat.handle_command(player_id, {"type": "reload"}, players, now_ms)
		return []
	var position := (player.transform as Dictionary).position as Vector3
	if Vector2(position.x, position.z).length() <= CombatAuthorityScript.SANCTUARY_RADIUS:
		return []
	var nearest_id := ""
	var nearest_distance := INF
	var nearest_position := Vector3.ZERO
	for target_id_value in players.keys():
		var target_id := str(target_id_value)
		if target_id == player_id:
			continue
		var target := players[target_id] as Dictionary
		if bool((target.identity as Dictionary).get("is_bot", false)) or bool((target.health as Dictionary).get("eliminated", false)):
			continue
		var target_position := (target.transform as Dictionary).position as Vector3
		if Vector2(target_position.x, target_position.z).length() <= CombatAuthorityScript.SANCTUARY_RADIUS:
			continue
		var distance := position.distance_to(target_position)
		if distance < nearest_distance:
			nearest_id = target_id
			nearest_distance = distance
			nearest_position = target_position
	if nearest_id.is_empty() or nearest_distance > 140.0:
		return []
	var weapon_id := _bot_weapon(weapons, str(inventory.selected), nearest_distance)
	if weapon_id.is_empty():
		return []
	if weapon_id != str(inventory.selected):
		_combat.handle_command(player_id, {"type": "select-weapon", "weapon": weapon_id}, players, now_ms)
	if int((weapons[weapon_id] as Dictionary).ammo) <= 0:
		_combat.handle_command(player_id, {"type": "reload"}, players, now_ms)
		return []
	var sequence := int(_bot_fire_sequence.get(player_id, 0))
	var result := _combat.handle_command(player_id, {
		"type": "fire",
		"sequence": sequence,
		"weapon": weapon_id,
		"origin": position,
		"direction": (nearest_position - position).normalized(),
		"client_time_ms": now_ms,
	}, players, now_ms)
	_bot_fire_sequence[player_id] = sequence + 1
	return (result.get("events", []) as Array).duplicate(true)


# The weapon a bot fires at a target `distance` m away: the one it holds
# while that has rounds and reaches, else the first that does. A weapon cache
# selects its weapon for a bot as for a human, so this is how a bot leaves a
# spent pickup or one too short for its target.
static func _bot_weapon(weapons: Dictionary, selected: String, distance: float) -> String:
	for weapon_id: String in [selected] + Contract.WEAPONS:
		var weapon := weapons.get(weapon_id, {}) as Dictionary
		var reach := float((CombatAuthorityScript.WEAPON_TUNING[weapon_id] as Dictionary).range)
		if int(weapon.get("ammo", 0)) + int(weapon.get("reserve", 0)) > 0 and distance <= reach:
			return weapon_id
	return ""


func _add_bot(now_ms: int) -> void:
	var player_id := "bot-%d" % _next_bot_id
	_next_bot_id += 1
	var position := _spawn_for_index(players.size())
	var bot := Contract.make_player(player_id, "Squall", "ocean", true, position)
	players[player_id] = bot
	_combat.register_player(player_id, position)
	_last_step_ms = now_ms if _last_step_ms < 0 else _last_step_ms


func _remove_replacement_bot_if_needed() -> void:
	if _human_count() < 1:
		return
	for player_id_value in players.keys():
		var player_id := str(player_id_value)
		var player := players[player_id] as Dictionary
		if bool((player.identity as Dictionary).get("is_bot", false)):
			_remove_player(player_id)
			return


func _remove_player(player_id: String) -> void:
	players.erase(player_id)
	_inputs.erase(player_id)
	_externally_driven.erase(player_id)
	_driven_poses.erase(player_id)
	_release_body(_riders.get(player_id, null))
	_riders.erase(player_id)
	_written_poses.erase(player_id)
	_bot_pilots.erase(player_id)
	_bot_fire_sequence.erase(player_id)
	_combat.unregister_player(player_id)
	_modes.remove_player(player_id, _last_step_ms)


# A round starts clean: everyone in the room takes part, even riders
# eliminated in the open water before it (they rejoin at their spawn), and no
# shot from before it is still in the air.
func _begin_round() -> void:
	_combat.clear_projectiles()
	for player_id_value in players.keys():
		var player := players[player_id_value] as Dictionary
		if bool((player.get("health", {}) as Dictionary).get("eliminated", false)):
			_combat.revive(str(player_id_value), player)


# Frees a factory-made body when its rider leaves the room.
static func _release_body(rider: RiderSim) -> void:
	if rider != null and is_instance_valid(rider.body) and rider.body is Node:
		(rider.body as Node).queue_free()


func _human_count() -> int:
	var count := 0
	for player_value in players.values():
		var player := player_value as Dictionary
		if not bool((player.identity as Dictionary).get("is_bot", false)):
			count += 1
	return count


func _create_pickups() -> Array[Dictionary]:
	return [
		{"id": "ammo-east", "kind": "ammo", "position": _spawn_origin + Vector3(72.0, 0.8, 4.0), "active": true, "respawn_at_ms": -1},
		{"id": "health-west", "kind": "health", "position": _spawn_origin + Vector3(-72.0, 0.8, -4.0), "active": true, "respawn_at_ms": -1},
		{"id": "tailwind-north", "kind": "tailwind", "position": _spawn_origin + Vector3(4.0, 0.8, -74.0), "active": true, "respawn_at_ms": -1},
		{"id": "coral-cache", "kind": "weapon", "weapon": "coral-scatter", "position": _spawn_origin + Vector3(0.0, 0.8, 86.0), "active": true, "respawn_at_ms": -1},
		{"id": "gale-cache", "kind": "weapon", "weapon": "gale-orb", "position": _spawn_origin + Vector3(92.0, 0.8, -36.0), "active": true, "respawn_at_ms": -1},
	]


func _collect_nearby_pickup(player_id: String, player: Dictionary, now_ms: int, events: Array) -> void:
	if bool((player.health as Dictionary).get("eliminated", false)):
		return
	var position := (player.transform as Dictionary).get("position", Vector3.ZERO) as Vector3
	for pickup in _pickups:
		# Horizontal reach only: pickups ride the sea, which on Big Wave Sets
		# lifts and drops a rider several metres from the pickup's calm height.
		var offset := position - (pickup.position as Vector3)
		if not bool(pickup.active) or Vector2(offset.x, offset.z).length_squared() > PICKUP_RADIUS * PICKUP_RADIUS:
			continue
		var inventory := player.inventory as Dictionary
		var kind := str(pickup.kind)
		if kind == "health":
			var health := player.health as Dictionary
			health.current = mini(int(health.current) + 45, int(health.max))
		elif kind == "tailwind":
			inventory.tailwind_until_ms = now_ms + 10_000
		else:
			var weapon_id := str(pickup.get("weapon", inventory.selected))
			# An ammo cache feeds a bot's rifle, its long reach, so a bot
			# holding a short-reach pickup weapon is not left unable to reach.
			if kind == "ammo" and bool((player.identity as Dictionary).get("is_bot", false)):
				weapon_id = Contract.WEAPONS[0]
			var weapons := inventory.weapons as Dictionary
			var weapon := weapons[weapon_id] as Dictionary
			var magazine := int((CombatAuthorityScript.WEAPON_TUNING[weapon_id] as Dictionary).magazine)
			var amount := {"zephyr-rifle": 12, "coral-scatter": 8, "gale-orb": 6}.get(weapon_id, 6) as int
			if kind == "weapon":
				weapon.ammo = maxi(int(weapon.ammo), magazine)
				inventory.selected = weapon_id
			weapon.reserve = int(weapon.reserve) + amount
		pickup.active = false
		pickup.respawn_at_ms = now_ms + PICKUP_RESPAWN_MS
		events.append({"type": "pickup", "player_id": player_id, "pickup_id": str(pickup.id)})
		return


func _spawn_for_index(index: int) -> Vector3:
	return _spawn_origin + SPAWN_OFFSETS[index % SPAWN_OFFSETS.size()]


func _error(code: String, message: String) -> Dictionary:
	return {"events": [], "error": {"code": code, "message": message}}
