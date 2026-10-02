class_name NativeGameServer
extends RefCounted

## One-room host authority. The transport authenticates a command to a peer;
## this module owns state mutation, movement, combat, pickups, bots, modes, and
## detached snapshots. It never reads local Input or the SceneTree clock.

const Contract := preload("res://network/network_contract.gd")
const CombatAuthorityScript := preload("res://gameplay/combat/combat_authority.gd")
const ModeAuthorityScript := preload("res://gameplay/modes/mode_authority.gd")

const SANCTUARY_RADIUS := 52.0
const PICKUP_RADIUS := 7.0
const PICKUP_RESPAWN_MS := 15_000
const INPUT_TIMEOUT_MS := 250
const WORLD_LIMIT := 340.0
const MOUNTED_MAX_SPEED := 44.0
const MOUNTED_ACCELERATION := 19.0
const TURN_RATE := 1.9
const GRAVITY := 24.0
const JUMP_SPEED := 12.0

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


func _init(options: Dictionary = {}) -> void:
	room_id = str(options.get("room_id", Contract.DEFAULT_ROOM_ID)).strip_edges().substr(0, 24)
	if room_id.is_empty():
		room_id = Contract.DEFAULT_ROOM_ID
	_spawn_origin = options.get("spawn_origin", Vector3.ZERO) as Vector3
	_combat = CombatAuthorityScript.new()
	_combat.configure(options.get("combat", {}) as Dictionary)
	_mode_options = (options.get("modes", {}) as Dictionary).duplicate(true)
	_modes = ModeAuthorityScript.new(_mode_options)
	_pickups = _create_pickups()


func reset(now_ms: int = 0) -> void:
	players.clear()
	_inputs.clear()
	_externally_driven.clear()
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
	var player_id := str(peer_id)
	players.erase(player_id)
	_inputs.erase(player_id)
	_externally_driven.erase(player_id)
	_bot_fire_sequence.erase(player_id)
	_combat.unregister_player(player_id)
	_modes.remove_player(player_id)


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
	var events: Array = []
	var match_countdown := str(_modes.match_snapshot().get("phase", "idle")) == "countdown"

	for player_id_value in players.keys():
		var player_id := str(player_id_value)
		if not _externally_driven.has(player_id):
			_simulate_player(player_id, now_ms, delta)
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
	transform_state.velocity = velocity.limit_length(MOUNTED_MAX_SPEED * 1.5)
	_externally_driven[player_id] = true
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
			players.erase(bot_id)
			_inputs.erase(bot_id)
			_bot_fire_sequence.erase(bot_id)
			_combat.unregister_player(bot_id)
			_modes.remove_player(bot_id)


func snapshot(now_ms: int) -> Dictionary:
	return Contract.make_snapshot(
		_tick,
		now_ms,
		room_id,
		players,
		_combat.projectile_snapshot(),
		_pickups,
		_modes.match_snapshot(),
		_modes.warboard_snapshot()
	)


func _simulate_player(player_id: String, now_ms: int, delta: float) -> void:
	var player := players.get(player_id, {}) as Dictionary
	if player.is_empty():
		return
	var health := player.health as Dictionary
	if bool(health.get("eliminated", false)):
		return
	var identity := player.identity as Dictionary
	var input := _bot_input(player_id, player, now_ms) if bool(identity.get("is_bot", false)) else _buffered_input(player_id, now_ms)
	if str(_modes.match_snapshot().get("phase", "idle")) == "countdown":
		input = _neutral_input()
	var transform_state := player.transform as Dictionary
	var position := transform_state.get("position", Vector3.ZERO) as Vector3
	var velocity := transform_state.get("velocity", Vector3.ZERO) as Vector3
	var yaw := float(transform_state.get("yaw", 0.0))
	var steer := float(input.get("steer", 0.0))
	var sail := float(input.get("sail", 0.0))
	yaw = wrapf(yaw + steer * TURN_RATE * delta, -PI, PI)
	var inventory := player.inventory as Dictionary
	var tailwind := int(inventory.get("tailwind_until_ms", -1)) > now_ms
	var boost_scale := 1.18 if bool(input.get("boost", false)) or tailwind else 1.0
	# Pulling the sail in (negative) powers the arcade rider up.
	var target_speed := MOUNTED_MAX_SPEED * maxf(-sail, 0.0) * boost_scale
	var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var horizontal := Vector3(velocity.x, 0.0, velocity.z).move_toward(forward * target_speed, MOUNTED_ACCELERATION * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if bool(input.get("jump", false)) and position.y <= _spawn_origin.y + 1.0:
		velocity.y = JUMP_SPEED
	velocity.y -= GRAVITY * delta
	position += velocity * delta
	if position.y < _spawn_origin.y + 0.8:
		position.y = _spawn_origin.y + 0.8
		velocity.y = 0.0
	position.x = clampf(position.x, -WORLD_LIMIT, WORLD_LIMIT)
	position.z = clampf(position.z, -WORLD_LIMIT, WORLD_LIMIT)
	transform_state.position = position
	transform_state.velocity = velocity
	transform_state.yaw = yaw


func _buffered_input(player_id: String, now_ms: int) -> Dictionary:
	var buffered := _inputs.get(player_id, {}) as Dictionary
	if buffered.is_empty():
		return _neutral_input()
	var command := buffered.command as Dictionary
	var input := command.duplicate(true)
	# A press is simulated once; held axes repeat until the next command.
	for edge in Contract.INPUT_EDGES:
		command[edge] = false
	if now_ms - int(buffered.get("received_at_ms", 0)) > INPUT_TIMEOUT_MS:
		return _neutral_input()
	return input


func _neutral_input() -> Dictionary:
	return {"steer": 0.0, "sail": 0.0, "jump": false, "boost": false}


func _bot_input(player_id: String, player: Dictionary, now_ms: int) -> Dictionary:
	var transform_state := player.transform as Dictionary
	var position := transform_state.position as Vector3
	var target := _spawn_origin + Vector3(cos(_bot_phase * 0.17) * 88.0, 0.8, sin(_bot_phase * 0.17) * 88.0)
	var desired_yaw := atan2(-(target.x - position.x), -(target.z - position.z))
	var yaw_error := wrapf(desired_yaw - float(transform_state.yaw), -PI, PI)
	return {
		"type": "input",
		"sequence": int(player.get("last_processed_input", -1)) + 1,
		"delta": 1.0 / Contract.AUTHORITY_TICK_HZ,
		"steer": clampf(yaw_error * 1.4, -1.0, 1.0),
		"sail": -1.0,
		"aim_yaw": desired_yaw,
		"aim_pitch": 0.0,
		"jump": false,
		"boost": sin(_bot_phase * 0.43) > 0.75,
		"interact": false,
		"server_time_ms": now_ms,
		"player_id": player_id,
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
			players.erase(player_id)
			_inputs.erase(player_id)
			_bot_fire_sequence.erase(player_id)
			_combat.unregister_player(player_id)
			_modes.remove_player(player_id)
			return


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
		if not bool(pickup.active) or position.distance_squared_to(pickup.position as Vector3) > PICKUP_RADIUS * PICKUP_RADIUS:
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
