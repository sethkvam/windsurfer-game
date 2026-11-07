class_name CombatAuthority
extends RefCounted

## Deterministic host-side combat rules. Callers own `players`; this module may
## mutate only the registered command source, a server-selected hit target, and
## its private projectile/authority state. Commands never supply damage, hits,
## scores, respawn results, or projectile identities.

const WEAPONS: Array[String] = ["zephyr-rifle", "coral-scatter", "gale-orb"]
const SANCTUARY_RADIUS := 52.0
const MAX_HEALTH := 100
const RESPAWN_MS := 3000
const FIRE_ORIGIN_TOLERANCE := 8.0
const MAX_CLIENT_CLOCK_SKEW_MS := 30_000

const WEAPON_TUNING := {
	"zephyr-rifle": {
		"magazine": 8,
		"starting_ammo": 8,
		"starting_reserve": 16,
		"damage": 34,
		"cooldown_ms": 360,
		"reload_ms": 1250,
		"range": 170.0,
		"knockback": 5.0,
		"projectile_speed": -1.0,
	},
	"coral-scatter": {
		"magazine": 4,
		"starting_ammo": 0,
		"starting_reserve": 0,
		"damage": 58,
		"cooldown_ms": 760,
		"reload_ms": 1600,
		"range": 34.0,
		"knockback": 11.0,
		"projectile_speed": -1.0,
	},
	"gale-orb": {
		"magazine": 3,
		"starting_ammo": 0,
		"starting_reserve": 0,
		"damage": 20,
		"cooldown_ms": 900,
		"reload_ms": 1850,
		"range": 120.0,
		"knockback": 25.0,
		"projectile_speed": 28.0,
	},
}

var _fire_authority: Dictionary = {}
var _respawn_positions: Dictionary = {}
var _projectiles: Array[Dictionary] = []
var _projectile_id_prefix := "projectile"
var _next_projectile_id := 0


func configure(options: Dictionary = {}) -> void:
	_projectile_id_prefix = str(options.get("projectile_id_prefix", "projectile"))
	if _projectile_id_prefix.is_empty():
		_projectile_id_prefix = "projectile"


## Registers command authority and a host-chosen sanctuary respawn. This does
## not mutate the caller's player dictionary.
func register_player(player_id: String, respawn_position: Vector3 = Vector3.ZERO) -> void:
	_fire_authority[player_id] = {"last_fire_at_ms": -1_000_000_000_000, "last_fire_sequence": -1}
	_respawn_positions[player_id] = respawn_position if _is_in_sanctuary(respawn_position) else Vector3.ZERO


## Removes only internal authority/spawn state and projectiles owned by this ID;
## the caller remains responsible for removing its host-owned player entry.
func unregister_player(player_id: String) -> void:
	_fire_authority.erase(player_id)
	_respawn_positions.erase(player_id)
	var survivors: Array[Dictionary] = []
	for projectile in _projectiles:
		if str(projectile.owner_id) != player_id:
			survivors.append(projectile)
	_projectiles = survivors


## Clears only internal state. It never mutates the caller-owned player map.
func reset() -> void:
	_fire_authority.clear()
	_respawn_positions.clear()
	_projectiles.clear()
	_next_projectile_id = 0


## Processes one sanitized-or-raw combat intent against the mutable host player
## map. It may change only the command source's selection/ammo/reload/score, a
## server-selected target's health/velocity/elimination fields, and internal
## projectiles. Returned events never share Dictionary or Array state with it.
func handle_command(
	player_id: String,
	command: Variant,
	players: Dictionary,
	now_ms: int
) -> Dictionary:
	if not command is Dictionary:
		return _denied("invalid-command", "Command must be a dictionary.")
	if not players.has(player_id) or not _fire_authority.has(player_id):
		return _denied("not-joined", "No firing authority exists for this player.")
	var data := command as Dictionary
	match str(data.get("type", "")):
		"fire":
			return _handle_fire(player_id, data, players, now_ms)
		"reload":
			return _start_reload(player_id, players, now_ms)
		"select-weapon":
			return _select_weapon(player_id, data, players)
	return _denied("invalid-command", "Unsupported combat command type.")


## Advances host deadlines and projectiles. It may mutate reload/respawn,
## transform, movement, and processed-input fields on registered players plus
## health/velocity on server-selected collision targets. Returned events are
## newly allocated and detached from internal state.
func step(players: Dictionary, now_ms: int, delta_seconds: float) -> Array:
	step_respawns(players, now_ms)
	return _step_projectiles(players, now_ms, clampf(delta_seconds, 0.0, 0.1))


## Reloads finish and due respawns happen. Runs on its own while a match
## phase holds combat (a countdown, results), so riders are back for the round.
func step_respawns(players: Dictionary, now_ms: int) -> void:
	var player_ids: Array = players.keys()
	player_ids.sort()
	for player_id in player_ids:
		if not _fire_authority.has(str(player_id)):
			continue
		var player_value: Variant = players[player_id]
		if player_value is Dictionary:
			var player := player_value as Dictionary
			_finish_reloads(player, now_ms)
			if (
				_player_has_combat_shape(player)
				and bool(player.health.eliminated)
				and int(player.health.respawn_at_ms) >= 0
				and now_ms >= int(player.health.respawn_at_ms)
			):
				_respawn(str(player_id), player)


## Drops every shot in flight, as a round starts.
func clear_projectiles() -> void:
	_projectiles.clear()


## Brings an eliminated rider back at once, as a round starts.
func revive(player_id: String, player: Dictionary, _now_ms: int) -> void:
	if _fire_authority.has(player_id) and _player_has_combat_shape(player) and bool(player.health.eliminated):
		_respawn(player_id, player)


## Returns a deep copy suitable for an outward network snapshot.
func projectile_snapshot() -> Array:
	return _projectiles.duplicate(true)


func _handle_fire(
	player_id: String,
	command: Dictionary,
	players: Dictionary,
	now_ms: int
) -> Dictionary:
	if not _fire_command_has_valid_shape(command):
		return _denied("invalid-fire", "Shot command is malformed.")
	var player: Dictionary = players[player_id]
	var weapon_id := str(command.weapon)
	var authority: Dictionary = _fire_authority[player_id]
	var sequence := int(command.sequence)
	var error := _validate_fire(player, command, authority, now_ms)
	authority.last_fire_sequence = maxi(int(authority.last_fire_sequence), sequence)
	if not error.is_empty():
		return {"events": [], "error": error}
	authority.last_fire_at_ms = now_ms
	var weapon: Dictionary = player.inventory.weapons[weapon_id]
	weapon.ammo = int(weapon.ammo) - 1
	var events: Array = [{"type": "shot", "player_id": player_id, "weapon": weapon_id}]
	var origin := player.transform.position as Vector3 + Vector3(0.0, 1.4, 0.0)
	var direction := (command.direction as Vector3).normalized()
	if weapon_id == "gale-orb":
		_projectiles.append({
			"id": _next_projectile_identity(),
			"owner_id": player_id,
			"weapon": weapon_id,
			"position": origin,
			"velocity": direction * float(WEAPON_TUNING[weapon_id].projectile_speed),
			"expires_at_ms": now_ms + 4500,
		})
	elif weapon_id == "zephyr-rifle":
		var target := _find_rifle_target(player_id, origin, direction, players)
		if not target.is_empty():
			events.append_array(_apply_damage(player_id, str(target.player_id), weapon_id, direction, players, now_ms))
	elif weapon_id == "coral-scatter":
		var target := _find_scatter_target(player_id, origin, direction, players)
		if not target.is_empty():
			events.append_array(_apply_damage(
				player_id,
				str(target.player_id),
				weapon_id,
				direction,
				players,
				now_ms,
				float(target.distance)
			))
	return {"events": events}


func _select_weapon(player_id: String, command: Dictionary, players: Dictionary) -> Dictionary:
	var weapon_id := str(command.get("weapon", ""))
	if weapon_id not in WEAPONS:
		return _denied("invalid-weapon", "Unknown weapon.")
	var player: Dictionary = players[player_id]
	if not _player_has_combat_shape(player):
		return _denied("invalid-player-state", "Authoritative player combat state is malformed.")
	if not bool(player.health.eliminated):
		player.inventory.selected = weapon_id
	return {"events": []}


func _start_reload(player_id: String, players: Dictionary, now_ms: int) -> Dictionary:
	var player: Dictionary = players[player_id]
	if not _player_has_combat_shape(player):
		return _denied("invalid-player-state", "Authoritative player combat state is malformed.")
	if bool(player.health.eliminated):
		return {"events": []}
	var weapon_id := str(player.inventory.selected)
	var weapon: Dictionary = player.inventory.weapons[weapon_id]
	var tuning: Dictionary = WEAPON_TUNING[weapon_id]
	if (
		int(weapon.reload_ends_at_ms) >= 0
		or int(weapon.ammo) >= int(tuning.magazine)
		or int(weapon.reserve) <= 0
	):
		return {"events": []}
	weapon.reload_ends_at_ms = now_ms + int(tuning.reload_ms)
	return {"events": []}


func _finish_reloads(player: Dictionary, now_ms: int) -> void:
	if not _player_has_combat_shape(player):
		return
	for weapon_id in WEAPONS:
		var weapon: Dictionary = player.inventory.weapons[weapon_id]
		var deadline := int(weapon.reload_ends_at_ms)
		if deadline < 0 or now_ms < deadline:
			continue
		var tuning: Dictionary = WEAPON_TUNING[weapon_id]
		var required := int(tuning.magazine) - int(weapon.ammo)
		var transferred := mini(required, int(weapon.reserve))
		weapon.ammo = int(weapon.ammo) + transferred
		weapon.reserve = int(weapon.reserve) - transferred
		weapon.reload_ends_at_ms = -1


func _validate_fire(
	player: Dictionary,
	command: Dictionary,
	authority: Dictionary,
	now_ms: int
) -> Dictionary:
	if not _player_has_combat_shape(player):
		return _error("invalid-player-state", "Authoritative player combat state is malformed.")
	if bool(player.health.eliminated):
		return _error("eliminated", "Eliminated riders cannot fire.")
	if _is_in_sanctuary(player.transform.position as Vector3):
		return _error("sanctuary", "Combat is quiet inside the sanctuary.")
	if int(command.sequence) <= int(authority.last_fire_sequence):
		return _error("stale-fire", "The firing sequence was already processed.")
	if str(command.weapon) != str(player.inventory.selected):
		return _error("weapon-mismatch", "The requested weapon is not selected.")
	if absf(float(now_ms) - float(command.client_time_ms)) > MAX_CLIENT_CLOCK_SKEW_MS:
		return _error("stale-clock", "The firing timestamp is outside the accepted window.")
	var weapon: Dictionary = player.inventory.weapons[str(command.weapon)]
	if int(weapon.reload_ends_at_ms) >= 0:
		return _error("reloading", "The weapon is still reloading.")
	if int(weapon.ammo) <= 0:
		return _error("empty", "The weapon is out of ammunition.")
	if now_ms - int(authority.last_fire_at_ms) < int(WEAPON_TUNING[str(command.weapon)].cooldown_ms):
		return _error("cooldown", "The weapon is cooling down.")
	var origin := command.origin as Vector3
	var position := player.transform.position as Vector3
	if origin.distance_squared_to(position) > FIRE_ORIGIN_TOLERANCE * FIRE_ORIGIN_TOLERANCE:
		return _error("invalid-origin", "The shot origin is too far from the authoritative player position.")
	var direction := command.direction as Vector3
	if direction.length_squared() < 0.00000001:
		return _error("invalid-direction", "The shot direction must be non-zero.")
	return {}


func _fire_command_has_valid_shape(command: Dictionary) -> bool:
	if str(command.get("type", "")) != "fire":
		return false
	if not command.has("sequence") or not command.has("client_time_ms"):
		return false
	if int(command.get("sequence", -1)) < 0 or int(command.get("client_time_ms", -1)) < 0:
		return false
	if str(command.get("weapon", "")) not in WEAPONS:
		return false
	var origin: Variant = command.get("origin", null)
	var direction: Variant = command.get("direction", null)
	return origin is Vector3 and direction is Vector3 and _finite_vector(origin) and _finite_vector(direction)


func _player_has_combat_shape(player: Dictionary) -> bool:
	if not player.get("transform", null) is Dictionary:
		return false
	if not player.transform.get("position", null) is Vector3:
		return false
	if not player.get("health", null) is Dictionary or not player.get("inventory", null) is Dictionary:
		return false
	if not player.inventory.get("weapons", null) is Dictionary:
		return false
	var selected := str(player.inventory.get("selected", ""))
	if selected not in WEAPONS or not player.inventory.weapons.has(selected):
		return false
	for weapon_id in WEAPONS:
		if not player.inventory.weapons.has(weapon_id):
			return false
	return true


func _find_rifle_target(
	source_id: String,
	origin: Vector3,
	direction: Vector3,
	players: Dictionary
) -> Dictionary:
	var nearest := {}
	var player_ids: Array = players.keys()
	player_ids.sort()
	for target_id_value in player_ids:
		var target_id := str(target_id_value)
		if not _can_damage(source_id, target_id, players):
			continue
		var target: Dictionary = players[target_id_value]
		var target_point := target.transform.position as Vector3 + Vector3(0.0, 1.2, 0.0)
		var offset := target_point - origin
		var target_distance := offset.length()
		if target_distance > float(WEAPON_TUNING["zephyr-rifle"].range) or target_distance < 0.001:
			continue
		var along := offset.dot(direction)
		var closest := origin + direction * maxf(0.0, along)
		if along < 0.0 or along > float(WEAPON_TUNING["zephyr-rifle"].range):
			continue
		if closest.distance_squared_to(target_point) > 2.4 * 2.4:
			continue
		if nearest.is_empty() or target_distance < float(nearest.distance):
			nearest = {"player_id": target_id, "distance": target_distance}
	return nearest


func _find_scatter_target(
	source_id: String,
	origin: Vector3,
	direction: Vector3,
	players: Dictionary
) -> Dictionary:
	var nearest := {}
	var player_ids: Array = players.keys()
	player_ids.sort()
	for target_id_value in player_ids:
		var target_id := str(target_id_value)
		if not _can_damage(source_id, target_id, players):
			continue
		var target: Dictionary = players[target_id_value]
		var target_point := target.transform.position as Vector3 + Vector3(0.0, 1.2, 0.0)
		var offset := target_point - origin
		var target_distance := offset.length()
		if target_distance > float(WEAPON_TUNING["coral-scatter"].range) or target_distance < 0.001:
			continue
		if offset.normalized().dot(direction) < cos(0.24):
			continue
		if nearest.is_empty() or target_distance < float(nearest.distance):
			nearest = {"player_id": target_id, "distance": target_distance}
	return nearest


func _apply_damage(
	source_id: String,
	target_id: String,
	weapon_id: String,
	direction: Vector3,
	players: Dictionary,
	now_ms: int,
	distance: float = 0.0
) -> Array:
	if not _can_damage(source_id, target_id, players):
		return []
	var target: Dictionary = players[target_id]
	var amount := mini(int(target.health.current), _damage_for_weapon(weapon_id, distance))
	var knockback := direction * float(WEAPON_TUNING[weapon_id].knockback)
	target.health.current = int(target.health.current) - amount
	target.transform.velocity = target.transform.velocity as Vector3 + knockback
	var eliminated := int(target.health.current) <= 0
	var events: Array = [{
		"type": "damage",
		"event": {
			"target_id": target_id,
			"source_id": source_id,
			"weapon": weapon_id,
			"amount": amount,
			"knockback": knockback,
			"eliminated": eliminated,
		},
	}]
	if eliminated:
		target.health.current = 0
		target.health.eliminated = true
		target.health.respawn_at_ms = now_ms + RESPAWN_MS
		target.movement_mode = "wiped-out"
		var source: Dictionary = players[source_id]
		source.score = int(source.score) + 100
		events.append({"type": "elimination", "player_id": target_id, "by_id": source_id})
	return events


func _damage_for_weapon(weapon_id: String, distance: float) -> int:
	var tuning: Dictionary = WEAPON_TUNING[weapon_id]
	if weapon_id != "coral-scatter":
		return int(tuning.damage)
	var falloff := maxf(0.35, 1.0 - distance / float(tuning.range))
	return roundi(float(tuning.damage) * falloff)


func _can_damage(source_id: String, target_id: String, players: Dictionary) -> bool:
	if (
		source_id == target_id
		or not players.has(source_id)
		or not players.has(target_id)
		or not _fire_authority.has(source_id)
		or not _fire_authority.has(target_id)
	):
		return false
	var source: Dictionary = players[source_id]
	var target: Dictionary = players[target_id]
	if not _player_has_combat_shape(source) or not _player_has_combat_shape(target):
		return false
	return (
		not bool(source.health.eliminated)
		and not bool(target.health.eliminated)
		and not _is_in_sanctuary(source.transform.position as Vector3)
		and not _is_in_sanctuary(target.transform.position as Vector3)
	)


func _respawn(player_id: String, player: Dictionary) -> void:
	player.health.current = MAX_HEALTH
	player.health.max = MAX_HEALTH
	player.health.eliminated = false
	player.health.respawn_at_ms = -1
	player.movement_mode = "mounted"
	player.transform.position = _respawn_positions.get(player_id, Vector3.ZERO)
	player.transform.yaw = 0.0
	player.transform.velocity = Vector3.ZERO
	player.last_processed_input = -1
	for weapon_id in WEAPONS:
		var weapon: Dictionary = player.inventory.weapons[weapon_id]
		weapon.reload_ends_at_ms = -1


func _step_projectiles(players: Dictionary, now_ms: int, delta_seconds: float) -> Array:
	var events: Array = []
	var survivors: Array[Dictionary] = []
	for projectile in _projectiles:
		if now_ms >= int(projectile.expires_at_ms):
			continue
		var source_id := str(projectile.owner_id)
		if not players.has(source_id):
			continue
		var old_position := projectile.position as Vector3
		var velocity := projectile.velocity as Vector3
		var next_position := old_position + velocity * delta_seconds
		var segment := next_position - old_position
		var segment_length := segment.length()
		var direction := velocity.normalized() if not velocity.is_zero_approx() else Vector3.FORWARD
		var hit_id := _projectile_hit(source_id, old_position, direction, segment_length, players)
		if hit_id.is_empty():
			projectile.position = next_position
			survivors.append(projectile)
		else:
			events.append_array(_apply_damage(
				source_id,
				hit_id,
				str(projectile.weapon),
				direction,
				players,
				now_ms
			))
	_projectiles = survivors
	return events


func _projectile_hit(
	source_id: String,
	origin: Vector3,
	direction: Vector3,
	segment_length: float,
	players: Dictionary
) -> String:
	var hit_id := ""
	var nearest_along := INF
	var player_ids: Array = players.keys()
	player_ids.sort()
	for target_id_value in player_ids:
		var target_id := str(target_id_value)
		if not _can_damage(source_id, target_id, players):
			continue
		var target: Dictionary = players[target_id_value]
		var target_point := target.transform.position as Vector3 + Vector3(0.0, 1.1, 0.0)
		var offset := target_point - origin
		var along := offset.dot(direction)
		if along < 0.0 or along > segment_length:
			continue
		var closest := origin + direction * along
		if closest.distance_squared_to(target_point) > 2.8 * 2.8:
			continue
		if along < nearest_along:
			nearest_along = along
			hit_id = target_id
	return hit_id


func _next_projectile_identity() -> String:
	var identity := "%s-%d" % [_projectile_id_prefix, _next_projectile_id]
	_next_projectile_id += 1
	return identity


func _is_in_sanctuary(position: Vector3) -> bool:
	return Vector2(position.x, position.z).length_squared() <= SANCTUARY_RADIUS * SANCTUARY_RADIUS


func _finite_vector(value: Vector3) -> bool:
	return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)


func _denied(code: String, message: String) -> Dictionary:
	return {"events": [], "error": _error(code, message)}


func _error(code: String, message: String) -> Dictionary:
	return {"code": code, "message": message}
