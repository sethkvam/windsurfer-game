class_name LocalInputSource
extends Node

## Samples the existing native controls at the network contract's 30 Hz input
## rate. It emits bounded intent only and never mutates authoritative state.
## Presses are checked every physics tick and held until the next 30 Hz send,
## so a tap between sends is never lost.

signal command_ready(command: Dictionary)

const Contract := preload("res://network/network_contract.gd")
const EDGE_ACTIONS: Array[StringName] = [
	&"jump", &"trick_signature", &"interact", &"cycle_weapon", &"combat_reload", &"combat_fire",
]

var _player: Node3D
var _active := false
var _sequence := 0
var _fire_sequence := 0
var _accumulator := 0.0
var _selected_weapon := Contract.WEAPONS[0]
var _duel_active := false
var _held_presses: Dictionary = {}


func configure(player: Node3D) -> void:
	_player = player


func set_active(active: bool) -> void:
	_active = active
	_accumulator = 0.0
	_held_presses.clear()


func apply_snapshot(snapshot: Dictionary, local_player_id: String) -> void:
	if not Contract.snapshot_is_valid(snapshot):
		return
	var players := snapshot.players as Dictionary
	var player := players.get(local_player_id, {}) as Dictionary
	var inventory := player.get("inventory", {}) as Dictionary
	_selected_weapon = str(inventory.get("selected", _selected_weapon))
	var match_state := snapshot.match as Dictionary
	var warboard := snapshot.get("warboard", {}) as Dictionary
	var duel_snapshot := warboard.get("duel_snapshot", warboard.get("duel", {})) as Dictionary
	_duel_active = str(match_state.get("mode", "")) == "warboard" and not duel_snapshot.is_empty() and str(duel_snapshot.get("phase", "active")) == "active"


func _physics_process(delta: float) -> void:
	if not _active or _player == null or not is_instance_valid(_player):
		return
	for action in EDGE_ACTIONS:
		if Input.is_action_just_pressed(action):
			_held_presses[action] = true
	_accumulator += maxf(delta, 0.0)
	var period := 1.0 / float(Contract.AUTHORITY_TICK_HZ)
	if _accumulator < period:
		return
	var sampled_delta := minf(_accumulator, 0.1)
	_accumulator = fmod(_accumulator, period)
	_emit_movement(sampled_delta)
	_emit_actions()
	_held_presses.clear()


func _pressed_since_send(action: StringName) -> bool:
	return bool(_held_presses.get(action, false))


func _emit_movement(delta: float) -> void:
	var steer := Input.get_axis("steer_left", "steer_right")
	var aim_yaw := _player.global_rotation.y
	if _duel_active:
		var forward := Input.get_axis("sail_out", "sail_in")
		var duel_command := {
			"type": "warboard-duel-input",
			"sequence": _sequence,
			"delta": delta,
			"move": Vector2(steer, forward).limit_length(1.0),
			"fire": Input.is_action_pressed("combat_fire"),
			"aim_yaw": aim_yaw,
		}
		_sequence += 1
		command_ready.emit(duel_command)
		return
	var command := {
		"type": "input",
		"sequence": _sequence,
		"delta": delta,
		"steer": steer,
		# Same sign as RiderIntent.sail: +1 pushes the sail away.
		"sail": Input.get_axis("sail_in", "sail_out"),
		"aim_yaw": aim_yaw,
		"aim_pitch": 0.0,
		"jump": _pressed_since_send(&"jump"),
		"boost": Input.is_action_pressed("boost"),
		"interact": _pressed_since_send(&"interact"),
		"grab_left": Input.is_action_pressed("trick_grab_left"),
		"grab_right": Input.is_action_pressed("trick_grab_right"),
		"signature": _pressed_since_send(&"trick_signature"),
		"pump": Input.is_action_pressed("pump"),
		# The host simulates this rider with the same handling assists and sail.
		"realism": _sailing_realism(),
		"sail_size": _sail_size(),
		"board": _board(),
	}
	_sequence += 1
	command_ready.emit(command)


func _sailing_realism() -> int:
	var settings := get_node_or_null("/root/GameSettings")
	return int(settings.get("sailing_realism")) if settings != null else Contract.DEFAULT_REALISM


func _sail_size() -> int:
	var settings := get_node_or_null("/root/GameSettings")
	return int(settings.get("sail_size")) if settings != null else Contract.DEFAULT_SAIL_SIZE


func _board() -> int:
	var settings := get_node_or_null("/root/GameSettings")
	return int(settings.get("board_type")) if settings != null else Contract.DEFAULT_BOARD


func _emit_actions() -> void:
	if _duel_active:
		return
	if _pressed_since_send(&"cycle_weapon"):
		var index := Contract.WEAPONS.find(_selected_weapon)
		_selected_weapon = Contract.WEAPONS[(index + 1) % Contract.WEAPONS.size()]
		command_ready.emit({"type": "select-weapon", "weapon": _selected_weapon})
	if _pressed_since_send(&"combat_reload"):
		command_ready.emit({"type": "reload"})
	if _pressed_since_send(&"combat_fire"):
		command_ready.emit(make_fire_intent(Time.get_ticks_msec()))


func make_fire_intent(client_time_ms: int) -> Dictionary:
	var origin := Vector3.ZERO
	var direction := Vector3.FORWARD
	if _player != null and is_instance_valid(_player):
		origin = _player.global_position
		direction = -_player.global_transform.basis.z
	var command := {
		"type": "fire",
		"sequence": _fire_sequence,
		"weapon": _selected_weapon,
		"origin": origin,
		"direction": direction.normalized(),
		"client_time_ms": client_time_ms,
	}
	_fire_sequence += 1
	return command
