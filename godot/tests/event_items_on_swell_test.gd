extends "res://tests/test_case.gd"

## A31: on Big Wave Sets the host collects a pickup a rider sails over on a
## crest or in a trough, and the bridge draws pickups and the Storm Crown ring
## on the moving water rather than at their calm-water heights.

const Contract := preload("res://network/network_contract.gd")
const ServerScript := preload("res://gameplay/native_game_server.gd")
const BridgeScript := preload("res://network/network_gameplay_bridge.gd")
const MultiplayerHUDScript := preload("res://ui/multiplayer_hud.gd")
const WeatherContractScript := preload("res://world/weather_contract.gd")

## The east ammo pickup of a room spawned at the origin.
const PICKUP_ID := "ammo-east"
const PICKUP_CALM := Vector3(72.0, 0.8, 4.0)

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var field := WindField.new()
	field.start_fixed_conditions(WeatherContractScript.default_weather(), WaveSurface.BIG_SEA_STATE)
	# The highest crest and deepest trough over the pickup in two minutes.
	var crest := Vector2(0.0, -INF)
	var trough := Vector2(0.0, INF)
	for step in 1200:
		var time := step * 0.1
		var height: float = field.waves.sample_at(PICKUP_CALM, time).height
		if height > crest.y:
			crest = Vector2(time, height)
		if height < trough.y:
			trough = Vector2(time, height)
	_expect(crest.y > 4.0 and trough.y < -3.0, "Big Wave Sets lift the pickup's water to %.1f m and drop it to %.1f m" % [crest.y, trough.y])
	for water in [crest, trough]:
		_test_host_collects_over(field, water)
	await _test_bridge_draws_items_on_sea(field, crest)
	field.free()
	if _failures.is_empty():
		print("PASS event_items_on_swell_test: on Big Wave Sets a rider collects a pickup from a %.1f m crest and a %.1f m trough, and pickups and the Storm Crown ring ride the water" % [crest.y, trough.y])
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


## A rider 6 m to the side of the pickup, riding the water at that moment, is
## out of 3D reach on these swells but inside the horizontal pickup radius.
func _test_host_collects_over(field: WindField, water: Vector2) -> void:
	field.simulation_time_seconds = water.x
	var server := ServerScript.new({"wind_field": field})
	server.join_peer(1, {"protocol": Contract.PROTOCOL_VERSION, "name": "Mira", "color": "coral"}, 0)
	var rider := Vector3(PICKUP_CALM.x + 6.0, water.y, PICKUP_CALM.z)
	_expect(rider.distance_to(PICKUP_CALM) > ServerScript.PICKUP_RADIUS, "the rider at %.1f m is outside the old 3D reach" % water.y)
	server.set_authority_transform("1", rider + Vector3(4.0, 0.0, 0.0), 0.0, Vector3.ZERO)
	_expect(not _collected(server.step(100, 0.05)), "a rider 10 m to the side does not collect the pickup")
	server.set_authority_transform("1", rider, 0.0, Vector3.ZERO)
	_expect(_collected(server.step(150, 0.05)), "a rider on %.1f m water collects the pickup it sails over" % water.y)


func _collected(events: Array) -> bool:
	return events.any(func(event: Dictionary) -> bool: return str(event.get("type", "")) == "pickup" and str(event.get("pickup_id", "")) == PICKUP_ID)


func _test_bridge_draws_items_on_sea(field: WindField, crest: Vector2) -> void:
	var player := WindSurfer.new()
	player.configure(field)
	root.add_child(player)
	var hud := MultiplayerHUDScript.new()
	root.add_child(hud)
	var world := Node3D.new()
	root.add_child(world)
	var bridge := BridgeScript.new()
	root.add_child(bridge)
	var gale_route: Array[Dictionary] = [
		{"id": "start", "label": "Start", "position": Vector3.ZERO, "radius": 3.0},
		{"id": "finish", "label": "Finish", "position": Vector3(20.0, 0.0, 0.0), "radius": 3.0},
	]
	bridge.configure(player, hud, world, Vector3.ZERO, gale_route)
	await process_frame
	_expect(bridge.start_solo_activity("storm-crown"), "a solo Storm Crown starts")
	var pickup := world.find_child("Pickup_" + PICKUP_ID, true, false) as Node3D
	var ring := world.find_child("StormCrownZone", true, false) as MeshInstance3D
	_expect(pickup != null and ring != null and ring.visible, "the room's pickups and the crown ring are drawn")
	if pickup != null and ring != null:
		field.simulation_time_seconds = crest.x
		bridge._process(0.0)
		var lift := pickup.global_position.y - PICKUP_CALM.y
		_expect(absf(lift - crest.y) < 0.001, "a pickup rides the %.1f m crest under it (lifted %.2f m)" % [crest.y, lift])
		_expect(Vector2(pickup.global_position.x, pickup.global_position.z) == Vector2(PICKUP_CALM.x, PICKUP_CALM.z), "a pickup keeps the host's horizontal position")
		var material := ring.material_override as ShaderMaterial
		_expect(material != null and is_equal_approx(float(material.get_shader_parameter("wave_time")), crest.x) and is_equal_approx(float(material.get_shader_parameter("big_wave_gain")), 1.0), "the crown ring is displaced by the same Big Wave Sets swell at the same time")
		_expect(ring.extra_cull_margin >= WaveSurface.MAX_DISPLACEMENT, "the displaced ring is not culled by its flat bounds")
	bridge.go_offline()
	for node: Node in [bridge, world, hud, player]:
		node.queue_free()
	await process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL event_items_on_swell_test: " + message)
