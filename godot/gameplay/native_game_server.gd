class_name NativeGameServer
extends RefCounted

## One-room host authority. The transport authenticates a command to a peer;
## this module owns state mutation, movement, combat, pickups, bots, modes, and
## detached snapshots. It never reads local Input or the SceneTree clock.
##
## Every rider the host does not drive itself (remote peers and bots) sails the
## same headless `RiderSim` as the local player, fed one `RiderIntent` per tick
## from its latest input command. The optional `body_factory` returns a
## collision body (the game passes a `CharacterBody3D` in its world) so these
## riders meet islands and ramps; without it they use a `FreeBody` with no
## collisions. Grind rails come from the optional `rail_source`.

const Contract := preload("res://network/network_contract.gd")
const CombatAuthorityScript := preload("res://gameplay/combat/combat_authority.gd")
const ModeAuthorityScript := preload("res://gameplay/modes/mode_authority.gd")
const RiderSimScript := preload("res://player/rider_sim.gd")
const RiderIntentScript := preload("res://player/rider_intent.gd")
const SailingDynamicsScript := preload("res://physics/sailing_dynamics.gd")

const SANCTUARY_RADIUS := 52.0
const PICKUP_RADIUS := 7.0
const PICKUP_RESPAWN_MS := 15_000
const INPUT_TIMEOUT_MS := 250
const WORLD_LIMIT := 340.0
const MAX_AUTHORITY_SPEED := 66.0
## Bots hold at least this far off the true wind; closer, the sail stalls.
const BOT_CLOSE_HAULED_RAD := deg_to_rad(75.0)
## A bot beating upwind tacks once the target is this far onto the other side.
const BOT_TACK_HYSTERESIS_RAD := deg_to_rad(20.0)
const BOT_STEER_GAIN := 1.0
const BOT_MAX_STEER := 0.5
## Bots only boost once they are nearly on course.
const BOT_BOOST_YAW_ERROR_RAD := 0.25
## A riding bot that makes no headway this long (in irons, or the stance
## deadlock after a recovery that ends mid-tack, A24) restarts where it is on a
## beam reach, as a player would reset out of it.
const BOT_STALL_SECONDS := 6.0
const BOT_STALL_SPEED_MPS := 0.5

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

var room_id := Contract.DEFAULT_ROOM_ID
var players: Dictionary = {}

var _combat: CombatAuthority
var _modes: ModeAuthority
var _mode_options: Dictionary = {}
var _inputs: Dictionary = {}
var _externally_driven: Dictionary = {}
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
## player_id -> RiderSim for every rider the host simulates.
var _riders: Dictionary = {}
## player_id -> the pose last written from that rider's sim, so combat respawns
## and mode knockbacks applied to the room state can be fed back into the sim.
var _written_poses: Dictionary = {}
var _intent := RiderIntentScript.new()
var _bot_stalled_seconds: Dictionary = {}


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


func reset(now_ms: int = 0) -> void:
	players.clear()
	_inputs.clear()
	_externally_driven.clear()
	for rider in _riders.values():
		_release_body(rider)
	_riders.clear()
	_written_poses.clear()
	_bot_stalled_seconds.clear()
	_bot_fire_sequence.clear()
	_tick = 0
	_last_step_ms = now_ms
	_next_bot_id = 1
	_bot_phase = 0.0
	_combat.reset()
	_modes = ModeAuthorityScript.new(_mode_options)
	_pickups = _create_pickups()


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
	_last_step_ms = now_ms if _last_step_ms < 0 else _last_step_ms
	return {
		"ok": true,
		"player_id": player_id,
		"player": (player as Dictionary).duplicate(true),
		"snapshot": snapshot(now_ms),
	}


func disconnect_peer(peer_id: int) -> void:
	_remove_player(str(peer_id))


func has_peer(peer_id: int) -> bool:
	return players.has(str(peer_id))


func player_count() -> int:
	return players.size()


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
		# Snapshots carry the sail size so every client draws this rider's sail.
		player.sail_size = int(command.sail_size)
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
		if kind == "fire" and str(_modes.match_snapshot().get("phase", "idle")) == "countdown":
			return _error("match-countdown", "Wait for the activity countdown to finish.")
		return _combat.handle_command(player_id, command, players, now_ms)
	if kind == "join-mode":
		if str(command.mode) == "open-world":
			_modes = ModeAuthorityScript.new(_mode_options)
			return {"events": [{"type": "mode", "match": _modes.match_snapshot()}]}
		return _modes.start(str(command.mode), players, now_ms)
	if kind in ["rematch", "warboard-move", "warboard-duel-input"]:
		return _modes.handle_command(player_id, command, players, now_ms)
	return _error("unsupported-command", "The authoritative room does not handle that command.")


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
	var phase := str(match_state.get("phase", "idle"))
	var match_countdown := phase == "countdown"
	# Riders hold still exactly when a client freezes its own predicted rider.
	var riders_frozen := phase in ["countdown", "results"] or (str(match_state.get("mode", "")) == "warboard" and phase == "active")

	for player_id_value in players.keys():
		var player_id := str(player_id_value)
		if not _externally_driven.has(player_id):
			_simulate_player(player_id, now_ms, delta, riders_frozen)
		var player := players.get(player_id, {}) as Dictionary
		if not match_countdown and not player.is_empty() and bool((player.identity as Dictionary).get("is_bot", false)):
			events.append_array(_maybe_bot_fire(player_id, player, now_ms))
		if not match_countdown:
			_collect_nearby_pickup(player_id, now_ms, events)

	if not match_countdown:
		events.append_array(_combat.step(players, now_ms, delta))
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


## The composition root may feed the host rider's real native physics into the
## room. This seam is never remotely callable; remote peers remain input-only.
func set_authority_transform(player_id: String, position: Vector3, yaw: float, velocity: Vector3) -> bool:
	var player := players.get(player_id, {}) as Dictionary
	if player.is_empty() or not _finite_vector(position) or not _finite_vector(velocity) or not _finite(yaw):
		return false
	if absf(position.x) > WORLD_LIMIT or absf(position.z) > WORLD_LIMIT or position.y < -20.0 or position.y > 80.0:
		return false
	var transform_state := player.transform as Dictionary
	transform_state.position = position
	transform_state.yaw = wrapf(yaw, -PI, PI)
	transform_state.velocity = velocity.limit_length(MAX_AUTHORITY_SPEED)
	_externally_driven[player_id] = true
	_riders.erase(player_id)
	_written_poses.erase(player_id)
	return true


func clear_authority_transform(player_id: String) -> void:
	_externally_driven.erase(player_id)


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
		_wind_field.host_state()
	)


func _simulate_player(player_id: String, now_ms: int, delta: float, frozen: bool) -> void:
	var player := players.get(player_id, {}) as Dictionary
	if player.is_empty():
		return
	var rider := _rider_for(player_id, player)
	if bool((player.health as Dictionary).get("eliminated", false)):
		return
	var is_bot := bool((player.identity as Dictionary).get("is_bot", false))
	# Read input even while frozen so a press made during a countdown is spent.
	var input := _bot_input(player, rider) if is_bot else _buffered_input(player_id, now_ms)
	if frozen or delta <= 0.0:
		return
	Contract.fill_rider_intent(input, _intent)
	rider.tuning = RiderSimScript.tuning_for_realism(int(input.get("realism", Contract.DEFAULT_REALISM)))
	rider.sail_area_m2 = RiderSimScript.sail_area_for_size(int(input.get("sail_size", Contract.DEFAULT_SAIL_SIZE)))
	if int((player.inventory as Dictionary).get("tailwind_until_ms", -1)) > now_ms:
		rider.boost_charge = 1.0
	rider.step(delta, _intent)
	if is_bot:
		_unstick_bot(player_id, rider, delta)
	_keep_in_world(rider)
	_write_pose(player_id, player, rider)


## Returns this player's sim, first applying any pose the room changed since the
## sim last wrote it: a combat respawn or reset moves the rider to the new pose,
## and a knockback changes only its velocity.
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
	_written_poses[player_id] = {
		"position": transform_state.position,
		"yaw": transform_state.yaw,
		"velocity": transform_state.velocity,
	}


func _unstick_bot(player_id: String, rider: RiderSim, delta: float) -> void:
	var body_transform: Transform3D = rider.body.global_transform
	var headway: float = (rider.body.velocity as Vector3).dot(-body_transform.basis.z)
	var stalled := 0.0 if rider.is_wiped_out or headway >= BOT_STALL_SPEED_MPS else float(_bot_stalled_seconds.get(player_id, 0.0)) + delta
	if stalled < BOT_STALL_SECONDS:
		_bot_stalled_seconds[player_id] = stalled
		return
	_bot_stalled_seconds[player_id] = 0.0
	var yaw := body_transform.basis.get_euler().y
	var upwind_yaw := _upwind_yaw(body_transform.origin)
	if not is_nan(upwind_yaw):
		var side := signf(wrapf(yaw - upwind_yaw, -PI, PI))
		yaw = upwind_yaw + (side if side != 0.0 else 1.0) * PI * 0.5
	rider.spawn_transform = Transform3D(Basis(Vector3.UP, yaw), body_transform.origin)
	rider.reset_to_spawn()


## The heading that points straight into the true wind, or NAN in a calm.
func _upwind_yaw(position: Vector3) -> float:
	var true_wind := SailingDynamicsScript.resolve_true_wind(_wind_field.sample_at(position, _wind_field.simulation_time_seconds))
	if Vector2(true_wind.x, true_wind.z).length_squared() <= 0.01:
		return NAN
	# Heading into the wind faces opposite to where it blows.
	return atan2(true_wind.x, true_wind.z)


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
	# A press is simulated once; held axes repeat until the next command.
	for edge in Contract.INPUT_EDGES:
		command[edge] = false
	if now_ms - int(buffered.get("received_at_ms", 0)) > INPUT_TIMEOUT_MS:
		# A stalled client lets go of the controls but keeps its handling and sail.
		return {
			"realism": input.get("realism", Contract.DEFAULT_REALISM),
			"sail_size": input.get("sail_size", Contract.DEFAULT_SAIL_SIZE),
		}
	return input


## Steers toward a slowly circling target and lets auto-trim work the sail.
## Toward an upwind target it beats close-hauled, tacking when the target is
## clearly on the other side of the wind.
func _bot_input(player: Dictionary, rider: RiderSim) -> Dictionary:
	var body_transform: Transform3D = rider.body.global_transform
	var position := body_transform.origin
	var yaw := body_transform.basis.get_euler().y
	var target := _spawn_origin + Vector3(cos(_bot_phase * 0.17) * 88.0, 0.0, sin(_bot_phase * 0.17) * 88.0)
	var desired_yaw := atan2(-(target.x - position.x), -(target.z - position.z))
	var upwind_yaw := _upwind_yaw(position)
	if not is_nan(upwind_yaw):
		var off_wind := wrapf(desired_yaw - upwind_yaw, -PI, PI)
		if absf(off_wind) < BOT_CLOSE_HAULED_RAD:
			var tack_side := signf(wrapf(yaw - upwind_yaw, -PI, PI))
			if tack_side == 0.0 or (signf(off_wind) != tack_side and absf(off_wind) > BOT_TACK_HYSTERESIS_RAD):
				tack_side = signf(off_wind) if off_wind != 0.0 else 1.0
			desired_yaw = upwind_yaw + tack_side * BOT_CLOSE_HAULED_RAD
	var yaw_error := wrapf(desired_yaw - yaw, -PI, PI)
	return {
		# Positive steer pivots the board right, which lowers yaw.
		"steer": clampf(-yaw_error * BOT_STEER_GAIN, -BOT_MAX_STEER, BOT_MAX_STEER),
		"sail": 0.0,
		"boost": sin(_bot_phase * 0.43) > 0.75 and absf(yaw_error) < BOT_BOOST_YAW_ERROR_RAD,
		# The bot only steers; Accessible assists trim the sail and keep it upright.
		"realism": 0,
	}


func _maybe_bot_fire(player_id: String, player: Dictionary, now_ms: int) -> Array:
	var position := (player.transform as Dictionary).position as Vector3
	if Vector2(position.x, position.z).length() <= SANCTUARY_RADIUS:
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
		if Vector2(target_position.x, target_position.z).length() <= SANCTUARY_RADIUS:
			continue
		var distance := position.distance_to(target_position)
		if distance < nearest_distance:
			nearest_id = target_id
			nearest_distance = distance
			nearest_position = target_position
	if nearest_id.is_empty() or nearest_distance > 140.0:
		return []
	var sequence := int(_bot_fire_sequence.get(player_id, 0))
	var result := _combat.handle_command(player_id, {
		"type": "fire",
		"sequence": sequence,
		"weapon": "zephyr-rifle",
		"origin": position,
		"direction": (nearest_position - position).normalized(),
		"client_time_ms": now_ms,
	}, players, now_ms)
	_bot_fire_sequence[player_id] = sequence + 1
	return (result.get("events", []) as Array).duplicate(true)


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
	_release_body(_riders.get(player_id, null))
	_riders.erase(player_id)
	_written_poses.erase(player_id)
	_bot_stalled_seconds.erase(player_id)
	_bot_fire_sequence.erase(player_id)
	_combat.unregister_player(player_id)
	_modes.remove_player(player_id)


## Frees a factory-made body when its rider leaves the room.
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


func _collect_nearby_pickup(player_id: String, now_ms: int, events: Array) -> void:
	var player := players.get(player_id, {}) as Dictionary
	if player.is_empty() or bool((player.health as Dictionary).get("eliminated", false)):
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
			var weapons := inventory.weapons as Dictionary
			var weapon := weapons[weapon_id] as Dictionary
			var magazine := {"zephyr-rifle": 8, "coral-scatter": 4, "gale-orb": 3}.get(weapon_id, 1) as int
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


func _finite(value: float) -> bool:
	return not is_nan(value) and not is_inf(value)


func _finite_vector(value: Vector3) -> bool:
	return _finite(value.x) and _finite(value.y) and _finite(value.z)


func _error(code: String, message: String) -> Dictionary:
	return {"events": [], "error": {"code": code, "message": message}}
