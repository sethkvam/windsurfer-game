class_name NetworkContract
extends RefCounted

## Variant-safe native multiplayer contract. Peer 1 owns every authoritative
## mutation, while clients submit only bounded intent and render detached snapshots.

## Current wire protocol version validated during the hello handshake.
## Version history:
## 2: input `sail` uses the RiderIntent sign and input carries grabs/signature.
## 3: input carries the rider's sailing `realism` level, and the host runs RiderSim.
## 4: input carries the one-shot `pump` sail stroke.
## 5: snapshots carry the host's `world` (WindField.host_state): clock, weather
##    and sea state. Clients sail the host's wind and sea, not Flat Water.
## 6: input carries the rider's `sail_size` (index into Kit.SAIL_SIZES_M2).
## 7: snapshot players carry that `sail_size`, so clients draw each rider's sail.
## 8: `pump` is held (reach the rig out) rather than a one-shot stroke.
## 9: snapshot players carry `sail_up`, and the host's `world` its wind-shift
##    pattern, so clients feel every sail's wind shadow and the same shifts.
## 10: input and snapshot players carry the rider's `board` (BoardTypes index).
## 11: input and snapshot players carry the rider's whole `kit` (Kit.to_dict())
##     in place of the separate `realism`, `sail_size` and `board`.
## 12: between changes the host's `world` carries only its clock (`time`), while
##     weather, sea, and shifts arrive on change and every WORLD_KEYFRAME_MS.
## 13: snapshot players carry `last_input_at_ms`, the host time their latest
##     input arrived, so a client can measure its round trip.
## 14: input no longer carries the unread `interact`, `aim_yaw` and
##     `aim_pitch`, nor Warboard duel input its `aim_yaw`: the host aims every
##     duel shot at the opponent.
const PROTOCOL_VERSION := 14
## Schema version expected on every replicated room snapshot.
const SNAPSHOT_SCHEMA_VERSION := 1
## Maximum simultaneous human players allowed in one room.
const MAX_PLAYERS := 8
## Maximum character length accepted for a rider display name.
const MAX_NAME_LENGTH := 18
## Default room identifier used when none is specified.
const DEFAULT_ROOM_ID := "windfall"
## Client input sampling and submission rate in Hz.
const AUTHORITY_TICK_HZ := 30
## Host snapshot broadcast rate in Hz.
const SNAPSHOT_HZ := 20
## Longest gap between snapshots carrying the host's whole world, so a client
## that lost one (snapshots are unreliable) catches up within a second.
const WORLD_KEYFRAME_MS := 1000

## One-shot input fields: true only in the command sampled after the press.
## Clients hold a press until the next send, and the host keeps it until simulated.
const INPUT_EDGES: Array[String] = ["jump", "signature"]
## Expected Variant types for each field an `input` command carries. A field of
## another type denies the command, while an absent one takes its default.
const INPUT_TYPES := {
	"sequence": TYPE_INT,
	"delta": TYPE_FLOAT,
	"steer": TYPE_FLOAT,
	"sail": TYPE_FLOAT,
	"jump": TYPE_BOOL,
	"boost": TYPE_BOOL,
	"grab_left": TYPE_BOOL,
	"grab_right": TYPE_BOOL,
	"signature": TYPE_BOOL,
	"pump": TYPE_BOOL,
	"kit": TYPE_DICTIONARY,
}

## Supported authoritative room mode identifiers.
const MODES: Array[String] = ["open-world", "gale-run", "storm-crown", "warboard"]
## Valid lifecycle phase names reported inside snapshot match headers.
const MATCH_PHASES: Array[String] = ["idle", "countdown", "active", "results"]
## Supported combat weapon identifiers in cycle order.
const WEAPONS: Array[String] = ["zephyr-rifle", "coral-scatter", "gale-orb"]
## Supported cosmetic rider color identifiers.
const COLORS: Array[String] = ["coral", "ocean", "violet", "gold", "ink", "ivory"]
## Host peer identifier: only its commands change or restart the room's mode.
const HOST_PEER_ID := 1
## How long results stay up before the room starts the next round.
const RESULTS_HOLD_MS := 12000

## Expected top-level field types of a snapshot player entry validated before clients read it.
const PLAYER_TYPES := {
	"identity": TYPE_DICTIONARY, "transform": TYPE_DICTIONARY, "health": TYPE_DICTIONARY,
	"inventory": TYPE_DICTIONARY, "kit": TYPE_DICTIONARY, "score": TYPE_FLOAT, "sail_up": TYPE_BOOL,
	"last_processed_input": TYPE_FLOAT, "last_input_at_ms": TYPE_FLOAT,
}
## Expected nested field types inside a snapshot player's sub-dictionaries.
const PLAYER_PART_TYPES := {
	"identity": {"is_bot": TYPE_BOOL},
	"transform": {"position": TYPE_VECTOR3, "yaw": TYPE_FLOAT, "velocity": TYPE_VECTOR3},
	"health": {"current": TYPE_FLOAT, "max": TYPE_FLOAT, "eliminated": TYPE_BOOL, "respawn_at_ms": TYPE_FLOAT},
	"inventory": {"weapons": TYPE_DICTIONARY, "tailwind_until_ms": TYPE_FLOAT},
}


## Returns what a match phase allows, read by the host's room and every client
## (which freezes its predicted rider exactly when the host does):
## - `rider_locked`: riders hold still during countdown, results, and Warboard play.
## - `combat`: weapons fire and hit, and pickups can be collected.
## - `bot_fire`: bots may shoot, never at riders who cannot move.
static func phase_policy(mode: String, phase: String) -> Dictionary:
	var on_board := mode == "warboard" and phase == "active"
	var locked := phase in ["countdown", "results"] or on_board
	return {
		"rider_locked": locked,
		"combat": not locked,
		"bot_fire": not locked,
	}


## Returns a fresh idle match header dictionary for `mode`.
static func default_match(mode: String = "open-world") -> Dictionary:
	var safe_mode := mode if mode in MODES else "open-world"
	return {
		"mode": safe_mode,
		"phase": "idle",
		"started_at_ms": -1,
		"ends_at_ms": -1,
		"scores": {},
		"winner_id": "",
	}


## Returns the starting ammunition and reload state for `weapon_id`, or empty if unknown.
static func default_weapon_state(weapon_id: String) -> Dictionary:
	match weapon_id:
		"zephyr-rifle":
			return {"id": weapon_id, "ammo": 8, "reserve": 16, "reload_ends_at_ms": -1}
		"coral-scatter", "gale-orb":
			return {"id": weapon_id, "ammo": 0, "reserve": 0, "reload_ends_at_ms": -1}
	return {}


## Constructs a canonical authoritative player entry for a joining peer or bot.
static func make_player(
	player_id: String,
	display_name: String,
	color: String,
	is_bot: bool = false,
	spawn_position: Vector3 = Vector3.ZERO
) -> Dictionary:
	var weapons := {}
	for weapon_id in WEAPONS:
		weapons[weapon_id] = default_weapon_state(weapon_id)
	return {
		"identity": {
			"id": player_id,
			"name": _bounded_name(display_name),
			"color": color if color in COLORS else COLORS[0],
			"is_bot": is_bot,
		},
		"transform": {
			"position": spawn_position,
			"yaw": 0.0,
			"velocity": Vector3.ZERO,
		},
		"movement_mode": "mounted",
		"kit": Kit.new().to_dict(),
		"health": {"current": 100, "max": 100, "eliminated": false, "respawn_at_ms": -1},
		"inventory": {"selected": WEAPONS[0], "weapons": weapons, "tailwind_until_ms": -1},
		"score": 0,
		"last_processed_input": -1,
		"last_input_at_ms": -1,
	}


## Constructs a detached schema-v1 room snapshot suitable for replication.
static func make_snapshot(
	tick: int,
	server_time_ms: int,
	room_id: String,
	players: Dictionary,
	projectiles: Array,
	pickups: Array,
	match_state: Dictionary,
	warboard_state: Dictionary = {},
	world: Dictionary = {}
) -> Dictionary:
	return {
		"world": world.duplicate(true),
		"schema_version": SNAPSHOT_SCHEMA_VERSION,
		"tick": maxi(tick, 0),
		"server_time_ms": maxi(server_time_ms, 0),
		"room_id": _bounded_room_id(room_id),
		"players": players.duplicate(true),
		"projectiles": projectiles.duplicate(true),
		"pickups": pickups.duplicate(true),
		"match": match_state.duplicate(true),
		"warboard": warboard_state.duplicate(true),
	}


## Validates and normalizes a client or host hello payload, returning `{ok, value}` or `{ok, error}`.
static func sanitize_hello(payload: Variant) -> Dictionary:
	if not payload is Dictionary:
		return _denied("invalid-hello", "Hello payload must be a dictionary.")
	var data := payload as Dictionary
	if not _well_typed(data, {"protocol": TYPE_INT}) or int(data.get("protocol", -1)) != PROTOCOL_VERSION:
		return _denied("protocol-mismatch", "Client and host protocol versions differ.")
	var display_name := _bounded_name(str(data.get("name", "")))
	if display_name.is_empty():
		return _denied("invalid-name", "Rider name must contain at least one visible character.")
	var color := str(data.get("color", COLORS[0]))
	if color not in COLORS:
		return _denied("invalid-color", "Rider color is not supported.")
	return _accepted({
		"protocol": PROTOCOL_VERSION,
		"name": display_name,
		"color": color,
		"room_id": _bounded_room_id(str(data.get("room_id", DEFAULT_ROOM_ID))),
	})


## Validates and normalizes an inbound command payload, returning `{ok, value}` or `{ok, error}`.
static func sanitize_command(payload: Variant) -> Dictionary:
	if not payload is Dictionary:
		return _denied("invalid-command", "Command must be a dictionary.")
	var command := payload as Dictionary
	var kind := str(command.get("type", ""))
	match kind:
		"input":
			return _sanitize_input(command)
		"fire":
			return _sanitize_fire(command)
		"reload", "rematch":
			return _accepted({"type": kind})
		"select-weapon":
			var weapon := str(command.get("weapon", ""))
			return _accepted({"type": kind, "weapon": weapon}) if weapon in WEAPONS else _denied("invalid-weapon", "Unknown weapon.")
		"join-mode":
			var mode := str(command.get("mode", ""))
			return _accepted({"type": kind, "mode": mode}) if mode in MODES else _denied("invalid-mode", "Unknown game mode.")
		"warboard-move":
			return _sanitize_warboard_move(command)
		"warboard-duel-input":
			return _sanitize_warboard_duel_input(command)
	return _denied("invalid-command", "Unsupported command type.")


## Copies a sanitized `input` command into the rider's per-tick control record.
## The axes share RiderIntent's meaning: `sail` +1 pushes the sail away.
static func fill_rider_intent(command: Dictionary, intent: RiderIntent) -> void:
	intent.steer = float(command.get("steer", 0.0))
	intent.sail = float(command.get("sail", 0.0))
	intent.boost = bool(command.get("boost", false))
	intent.grab_left = bool(command.get("grab_left", false))
	intent.grab_right = bool(command.get("grab_right", false))
	intent.jump = bool(command.get("jump", false))
	intent.signature = bool(command.get("signature", false))
	intent.pump = bool(command.get("pump", false))
	intent.reset = false


## Returns true when `snapshot` matches the schema-v1 room snapshot contract.
static func snapshot_is_valid(snapshot: Variant) -> bool:
	if not snapshot is Dictionary:
		return false
	var data := snapshot as Dictionary
	if not _well_typed(data, {"schema_version": TYPE_INT, "tick": TYPE_INT, "server_time_ms": TYPE_INT}):
		return false
	if int(data.get("schema_version", -1)) != SNAPSHOT_SCHEMA_VERSION:
		return false
	if int(data.get("tick", -1)) < 0 or int(data.get("server_time_ms", -1)) < 0:
		return false
	if not data.get("players", null) is Dictionary or not data.get("match", null) is Dictionary:
		return false
	if not data.get("world", {}) is Dictionary:
		return false
	for player: Variant in (data.players as Dictionary).values():
		if not _player_well_typed(player):
			return false
	var match_state := data.match as Dictionary
	return str(match_state.get("mode", "")) in MODES and str(match_state.get("phase", "")) in MATCH_PHASES


static func _player_well_typed(player: Variant) -> bool:
	if not player is Dictionary or not _well_typed(player as Dictionary, PLAYER_TYPES):
		return false
	for part: String in PLAYER_PART_TYPES:
		if (player as Dictionary).has(part) and not _well_typed((player as Dictionary)[part], PLAYER_PART_TYPES[part]):
			return false
	for weapon: Variant in ((player as Dictionary).get("inventory", {}) as Dictionary).get("weapons", {}).values():
		if not weapon is Dictionary or not _well_typed(weapon as Dictionary, {"ammo": TYPE_FLOAT, "reserve": TYPE_FLOAT}):
			return false
	return true


static func _sanitize_input(command: Dictionary) -> Dictionary:
	if not _well_typed(command, INPUT_TYPES):
		return _denied("invalid-input", "An input field has the wrong type.")
	var sequence := int(command.get("sequence", -1))
	var delta := float(command.get("delta", -1.0))
	var steer := float(command.get("steer", INF))
	var sail := float(command.get("sail", INF))
	if sequence < 0 or not _finite_in_range(delta, 0.0, 0.1):
		return _denied("invalid-input", "Input sequence or delta is outside the accepted range.")
	if not _finite_in_range(steer, -1.0, 1.0) or not _finite_in_range(sail, -1.0, 1.0):
		return _denied("invalid-input", "Sailing axes must stay in [-1, 1].")
	var kit := command.get("kit", {}) as Dictionary
	var unknown := Kit.unknown_choice(kit)
	if not unknown.is_empty():
		return _denied("invalid-input", "Kit choice %s is unknown." % unknown)
	return _accepted({
		"type": "input",
		"sequence": sequence,
		"delta": delta,
		"steer": steer,
		"sail": sail,
		"jump": bool(command.get("jump", false)),
		"boost": bool(command.get("boost", false)),
		"grab_left": bool(command.get("grab_left", false)),
		"grab_right": bool(command.get("grab_right", false)),
		"signature": bool(command.get("signature", false)),
		"pump": bool(command.get("pump", false)),
		"kit": Kit.from_dict(kit).to_dict(),
	})


static func _sanitize_fire(command: Dictionary) -> Dictionary:
	if not _well_typed(command, {"sequence": TYPE_INT, "client_time_ms": TYPE_INT}):
		return _denied("invalid-fire", "Shot sequence, weapon, or timestamp is invalid.")
	var sequence := int(command.get("sequence", -1))
	var weapon := str(command.get("weapon", ""))
	var origin: Variant = command.get("origin", null)
	var direction: Variant = command.get("direction", null)
	var client_time_ms := int(command.get("client_time_ms", -1))
	if sequence < 0 or weapon not in WEAPONS or client_time_ms < 0:
		return _denied("invalid-fire", "Shot sequence, weapon, or timestamp is invalid.")
	if not origin is Vector3 or not direction is Vector3:
		return _denied("invalid-fire", "Shot origin and direction must be Vector3 values.")
	if not (origin as Vector3).is_finite() or not (direction as Vector3).is_finite() or (direction as Vector3).is_zero_approx():
		return _denied("invalid-fire", "Shot vectors must be finite and direction must be non-zero.")
	return _accepted({
		"type": "fire",
		"sequence": sequence,
		"weapon": weapon,
		"origin": origin,
		"direction": (direction as Vector3).normalized(),
		"client_time_ms": client_time_ms,
	})


static func _sanitize_warboard_move(command: Dictionary) -> Dictionary:
	var piece_id := str(command.get("piece_id", ""))
	var target: Variant = command.get("to", null)
	if piece_id.is_empty() or piece_id.length() > 32 or not target is Vector2i:
		return _denied("invalid-warboard-move", "Warboard move payload is malformed.")
	var square := target as Vector2i
	if square.x < 0 or square.x >= 5 or square.y < 0 or square.y >= 5:
		return _denied("invalid-warboard-move", "Warboard target must be on the 5x5 board.")
	return _accepted({"type": "warboard-move", "piece_id": piece_id, "to": square})


static func _sanitize_warboard_duel_input(command: Dictionary) -> Dictionary:
	if not _well_typed(command, {"sequence": TYPE_INT, "delta": TYPE_FLOAT, "fire": TYPE_BOOL}):
		return _denied("invalid-duel-input", "Warboard duel input is malformed.")
	var sequence := int(command.get("sequence", -1))
	var delta := float(command.get("delta", -1.0))
	var move: Variant = command.get("move", null)
	if sequence < 0 or not move is Vector2 or not _finite_in_range(delta, 0.0, 0.1):
		return _denied("invalid-duel-input", "Warboard duel input is malformed.")
	var move_axis := move as Vector2
	if not move_axis.is_finite() or move_axis.length() > 1.001:
		return _denied("invalid-duel-input", "Warboard duel movement is outside the unit circle.")
	return _accepted({
		"type": "warboard-duel-input",
		"sequence": sequence,
		"delta": delta,
		"move": move_axis,
		"fire": bool(command.get("fire", false)),
	})


static func _bounded_name(value: String) -> String:
	return value.strip_edges().substr(0, MAX_NAME_LENGTH)


static func _bounded_room_id(value: String) -> String:
	var safe := value.strip_edges().substr(0, 24)
	return DEFAULT_ROOM_ID if safe.is_empty() else safe


# Whether each field of `types` that `data` holds has that type (a float field
# also takes an int), so a sanitizer can then convert it without a script
# error. Absent fields pass: the caller defaults or denies them.
static func _well_typed(data: Dictionary, types: Dictionary) -> bool:
	for key: String in types:
		if data.has(key) and typeof(data[key]) != types[key] and not (types[key] == TYPE_FLOAT and data[key] is int):
			return false
	return true


static func _finite_in_range(value: float, minimum: float, maximum: float) -> bool:
	return is_finite(value) and value >= minimum and value <= maximum


static func _accepted(value: Dictionary) -> Dictionary:
	return {"ok": true, "value": value.duplicate(true)}


static func _denied(code: String, message: String) -> Dictionary:
	return {"ok": false, "error": {"code": code, "message": message}}
