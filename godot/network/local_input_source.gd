class_name LocalInputSource
extends Node

## Samples the existing native controls at the network contract's 30 Hz input
## rate. It emits bounded intent only and never mutates authoritative state.
## Presses are checked every physics tick and held until the next 30 Hz send,
## so a tap between sends is never lost.

## Emitted when a sampled movement, duel, or combat command is ready to submit.
signal command_ready(command: Dictionary)

const Contract := preload("res://network/network_contract.gd")
const PauseScript := preload("res://core/pause.gd")
## Round trips longer than this are dropped as stale rather than averaged in.
const MAX_ROUND_TRIP_SECONDS := 1.0
## Exponential smoothing weight applied to measured round-trip times.
const ROUND_TRIP_SMOOTHING := 0.1
## Maximum sent inputs remembered for round-trip measurement (about two seconds at 30 Hz).
const MAX_PENDING_INPUTS := 64
## One-shot input actions latched across physics ticks until the next 30 Hz send.
const EDGE_ACTIONS: Array[StringName] = [
	&"jump", &"trick_signature", &"cycle_weapon", &"combat_reload", &"combat_fire",
]

var _player: Node3D
var _active := false
# An overlay owns the keys (Settings over an online game): send neutral input
# so the host's rider sails on rather than reacting to menu presses.
var _blocked := false
var _sequence := 0
var _fire_sequence := 0
var _accumulator := 0.0
var _selected_weapon := Contract.WEAPONS[0]
var _duel_active := false
# The room's phase lets this player fight: pad Y and X then count only as
# Cycle Weapon and Reload, here and on the local rider (RiderIntent.COMBAT_SHARED).
var _combat_live := false
var _held_presses: Dictionary = {}
## Smoothed time from sending an input to seeing the host's snapshot of it,
## less the time the host held it. Zero until the first measurement.
var round_trip_seconds := 0.0
# Input sequence -> Time.get_ticks_msec() when sent, for recent inputs.
var _sent_at_ms: Dictionary = {}
var _measured := false


## Binds the local rider node whose kit, position, and facing supply outgoing commands.
func configure(player: Node3D) -> void:
	_player = player


## Enables or disables 30 Hz input sampling and clears pending round-trip history.
func set_active(active: bool) -> void:
	_active = active
	_accumulator = 0.0
	_held_presses.clear()
	_sent_at_ms.clear()
	round_trip_seconds = 0.0
	_measured = false
	# The next snapshot says whether the new session's combat is live.
	_set_combat_live(false)


## Updates selected weapon, duel mode, combat-live state, and round-trip timing from a snapshot.
func apply_snapshot(snapshot: Dictionary, local_player_id: String, now_ms: int = Time.get_ticks_msec()) -> void:
	if not Contract.snapshot_is_valid(snapshot):
		return
	var players := snapshot.players as Dictionary
	var player := players.get(local_player_id, {}) as Dictionary
	_measure_round_trip(player, int(snapshot.server_time_ms), now_ms)
	var inventory := player.get("inventory", {}) as Dictionary
	_selected_weapon = str(inventory.get("selected", _selected_weapon))
	var match_state := snapshot.match as Dictionary
	var warboard := snapshot.get("warboard", {}) as Dictionary
	var duel_snapshot := warboard.get("duel_snapshot", warboard.get("duel", {})) as Dictionary
	_duel_active = str(match_state.get("mode", "")) == "warboard" and not duel_snapshot.is_empty() and str(duel_snapshot.get("phase", "active")) == "active"
	_set_combat_live(_active and bool(Contract.phase_policy(str(match_state.mode), str(match_state.phase)).combat))


func _set_combat_live(live: bool) -> void:
	_combat_live = live
	if is_instance_valid(_player) and _player is WindSurfer:
		(_player as WindSurfer).combat_live = live


# One round trip per new input the host has processed: the time since it was
# sent, less how long the host held it before this snapshot.
func _measure_round_trip(player: Dictionary, server_time_ms: int, now_ms: int) -> void:
	var sequence := int(player.get("last_processed_input", -1))
	if not _sent_at_ms.has(sequence):
		return
	var held_ms := server_time_ms - int(player.get("last_input_at_ms", server_time_ms))
	var sample := float(now_ms - int(_sent_at_ms[sequence]) - maxi(held_ms, 0)) / 1000.0
	for sent in _sent_at_ms.keys():
		if int(sent) <= sequence:
			_sent_at_ms.erase(sent)
	if sample < 0.0 or sample > MAX_ROUND_TRIP_SECONDS:
		return
	round_trip_seconds = sample if not _measured else lerpf(round_trip_seconds, sample, ROUND_TRIP_SMOOTHING)
	_measured = true


func _physics_process(delta: float) -> void:
	if not _active or _player == null or not is_instance_valid(_player):
		return
	_blocked = PauseScript.input_blocked_for(self)
	if not _blocked:
		for action in EDGE_ACTIONS:
			if RiderIntent.just_pressed(action, _combat_live):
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


func _axis(negative: StringName, positive: StringName) -> float:
	return 0.0 if _blocked else Input.get_axis(negative, positive)


func _held(action: StringName) -> bool:
	return not _blocked and Input.is_action_pressed(action)


func _emit_movement(delta: float) -> void:
	var steer := _axis("steer_left", "steer_right")
	if _duel_active:
		var forward := _axis("sail_out", "sail_in")
		# The host aims every duel shot at the opponent.
		var duel_command := {
			"type": "warboard-duel-input",
			"sequence": _sequence,
			"delta": delta,
			"move": Vector2(steer, forward).limit_length(1.0),
			"fire": _held("combat_fire"),
		}
		_sequence += 1
		command_ready.emit(duel_command)
		return
	var kit: Variant = _player.get("kit")
	var command := {
		"type": "input",
		"sequence": _sequence,
		"delta": delta,
		"steer": steer,
		# Same sign as RiderIntent.sail: +1 pushes the sail away.
		"sail": _axis("sail_in", "sail_out"),
		"jump": _pressed_since_send(&"jump"),
		"boost": _held("boost"),
		"grab_left": _held("trick_grab_left"),
		"grab_right": _held("trick_grab_right"),
		"signature": _pressed_since_send(&"trick_signature"),
		"pump": _held("pump"),
		# The host simulates this rider with the same kit, including a board a
		# Skill trial lends.
		"kit": (kit as Kit if kit is Kit else Kit.new()).to_dict(),
	}
	_sent_at_ms[_sequence] = Time.get_ticks_msec()
	if _sent_at_ms.size() > MAX_PENDING_INPUTS:
		_sent_at_ms.erase(_sent_at_ms.keys()[0])
	_sequence += 1
	command_ready.emit(command)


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


## Builds a sequenced fire command from the rider's current world origin and facing.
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
