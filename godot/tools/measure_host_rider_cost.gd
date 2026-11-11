extends SceneTree

## Measures what the host spends simulating riders in a full room (A27).
## Loads the main scene, so islands, ramps, grind rails and the live wind field
## are present, then steps a NativeGameServer holding one peer and seven bots
## once per engine physics frame for 20 s and prints the step cost.
##
##   Godot --headless --audio-driver Dummy --path godot --script res://tools/measure_host_rider_cost.gd

const ServerScript := preload("res://gameplay/native_game_server.gd")
const Contract := preload("res://network/network_contract.gd")
const WARMUP_TICKS := 60
const MEASURED_TICKS := 1200

var _server: NativeGameServer
var _step_usec: Array[int] = []
var _physics_ms: Array[float] = []
var _now_ms := 0
var _ticks := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	root.add_child(load("res://main.tscn").instantiate())
	for frame in 30:
		await process_frame
	var player := get_first_node_in_group("player") as WindSurfer
	var bodies := Node3D.new()
	root.add_child(bodies)
	_server = ServerScript.new({
		"room_id": "measure",
		"wind_field": player.wind_field,
		"rail_source": func() -> Array: return get_nodes_in_group("grind_rail"),
		"body_factory": func() -> CharacterBody3D:
			var body := CharacterBody3D.new()
			body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
			body.collision_layer = 0
			body.collision_mask = 1
			body.add_child(WindSurfer.make_board_collision())
			bodies.add_child(body)
			return body,
	})
	_server.join_peer(1, {"protocol": Contract.PROTOCOL_VERSION, "name": "Host", "color": "coral"}, 0)
	while _server.players.size() < Contract.MAX_PLAYERS:
		_server._add_bot(0)
	physics_frame.connect(_tick)

func _tick() -> void:
	_now_ms += 17
	var start := Time.get_ticks_usec()
	_server.step(_now_ms, 1.0 / 60.0)
	var elapsed := Time.get_ticks_usec() - start
	_ticks += 1
	if _ticks <= WARMUP_TICKS:
		return
	_step_usec.append(elapsed)
	_physics_ms.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	if _step_usec.size() < MEASURED_TICKS:
		return
	physics_frame.disconnect(_tick)
	_step_usec.sort()
	_physics_ms.sort()
	var total := 0
	for sample in _step_usec:
		total += sample
	print("NativeGameServer.step, %d riders, %d ticks: mean %.2f ms, p50 %.2f, p95 %.2f, max %.2f" % [
		_server.players.size(), _step_usec.size(), total / 1000.0 / _step_usec.size(),
		_percentile_ms(0.5), _percentile_ms(0.95), _step_usec[-1] / 1000.0])
	print("engine physics frame: p50 %.2f ms, p95 %.2f ms" % [_physics_ms[_physics_ms.size() / 2], _physics_ms[int(_physics_ms.size() * 0.95)]])
	quit(0)

func _percentile_ms(fraction: float) -> float:
	return _step_usec[int(_step_usec.size() * fraction)] / 1000.0
