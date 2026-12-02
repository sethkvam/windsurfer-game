extends "res://tests/test_case.gd"

const Contract := preload("res://network/network_contract.gd")
const ServerScript := preload("res://gameplay/native_game_server.gd")
const RiderSimScript := preload("res://player/rider_sim.gd")
const RiderIntentScript := preload("res://player/rider_intent.gd")

var _failures: Array[String] = []
var _metrics := {}


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_room_movement_combat_and_snapshots()
	_test_integrated_modes()
	_test_warboard_seats_a_joining_human()
	_test_buffered_input_presses_and_sail_sign()
	_test_remote_rider_matches_local_sim()
	_test_bot_sails_real_physics()
	_test_bot_keeps_firing()
	_test_bot_ammo_feeds_its_rifle()
	_test_respawn_and_knockback_reach_the_sim()
	_test_client_samples_host_world()
	await _test_remote_rider_meets_islands()
	if _failures.is_empty():
		print("PASS native_game_server_test: room authority runs RiderSim for remote riders (%.4f m from a local sim after 10 s) and bots (%.0f m in 20 s, top %.1f m/s); sail in %.1f vs out %.1f m/s; a remote rider stops %.1f m short of a wall it passes through without a body; a client on the host's snapshot world matches its wind within %.7f m/s and Big Wave Sets height (crests to %.1f m) within %.7f m over 10 s; combat, pickups and modes integrate" % [_metrics.gap, _metrics.bot_distance, _metrics.bot_top_speed, _metrics.pulled, _metrics.pushed, _metrics.wall_margin, _metrics.wind_gap, _metrics.crest, _metrics.height_gap])
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_room_movement_combat_and_snapshots() -> void:
	var server := ServerScript.new({"room_id": "shared"})
	var first := server.join_peer(1, _hello("Mira", "coral"), 1000)
	var second := server.join_peer(2, _hello("Ivo", "ocean"), 1000)
	_expect(bool(first.ok) and bool(second.ok), "two peers join one authoritative room")
	_expect(not bool(server.join_peer(3, {"protocol": 99, "name": "Bad"}, 1000).ok), "invalid hello never enters room state")

	var input := _step_input(0, -1.0)
	_expect(not server.handle_command(2, input, 1000).has("error"), "bounded remote input is accepted")
	var before := ((server.players["2"] as Dictionary).transform as Dictionary).position as Vector3
	server.step(1050, 0.05)
	var after := ((server.players["2"] as Dictionary).transform as Dictionary).position as Vector3
	_expect(after.distance_to(before) > 0.0, "host simulates a remote rider from intent")
	var stale := server.handle_command(2, input, 1060)
	_expect(str((stale.error as Dictionary).code) == "stale-input", "input sequence cannot be replayed")

	server.set_authority_transform("1", Vector3(70.0, 1.0, 0.0), 0.0, Vector3.ZERO)
	server.set_authority_transform("2", Vector3(70.0, 1.0, -15.0), 0.0, Vector3.ZERO)
	for index in 3:
		var now_ms := 1200 + index * 360
		var result := server.handle_command(1, {
			"type": "fire",
			"sequence": index,
			"weapon": "zephyr-rifle",
			"origin": Vector3(70.0, 1.0, 0.0),
			"direction": Vector3(0.0, 0.0, -1.0),
			"client_time_ms": now_ms,
		}, now_ms)
		_expect(not result.has("error"), "server accepts authoritative rifle shot %d" % (index + 1))
	var target_health := (server.players["2"] as Dictionary).health as Dictionary
	_expect(bool(target_health.eliminated), "server-owned damage eliminates after three rifle hits")
	_expect(int((server.players["1"] as Dictionary).score) == 100, "elimination score is host-owned")
	var respawn_at := int(target_health.respawn_at_ms)
	server.step(respawn_at, 0.05)
	_expect(not bool(((server.players["2"] as Dictionary).health as Dictionary).eliminated), "host respawns the eliminated rider on its deadline")

	var snapshot := server.snapshot(respawn_at)
	_expect(Contract.snapshot_is_valid(snapshot), "integrated room emits the shared snapshot schema")
	_expect((snapshot.pickups as Array).size() == 5, "combat pickups are replicated")
	(server.players["1"] as Dictionary).score = 999
	_expect(int(snapshot.players["1"].score) == 100, "snapshot is detached from later room mutation")


func _test_integrated_modes() -> void:
	var route: Array[Dictionary] = [
		{"id": "start", "label": "Start", "position": Vector3.ZERO, "radius": 3.0},
		{"id": "finish", "label": "Finish", "position": Vector3(20.0, 0.0, 0.0), "radius": 3.0},
	]
	var server := ServerScript.new({
		"modes": {"gale_run": {"route": route, "countdown_ms": 0, "maximum_duration_ms": 10_000}},
	})
	server.join_peer(1, _hello("Mira", "violet"), 0)
	var start := server.handle_command(1, {"type": "join-mode", "mode": "gale-run"}, 0)
	_expect(bool(start.get("ok", false)), "Gale Run starts through the integrated room command")
	server.set_authority_transform("1", Vector3.ZERO, 0.0, Vector3.ZERO)
	server.step(0, 0.0)
	server.set_authority_transform("1", Vector3(10.0, 0.0, 10.0), 0.0, Vector3.ZERO)
	server.step(100, 0.1)
	server.set_authority_transform("1", Vector3(20.0, 0.0, 0.0), 0.0, Vector3.ZERO)
	server.step(200, 0.1)
	_expect(str(server.snapshot(200).match.phase) == "results", "Gale Run authority completes from host-observed checkpoints")

	var warboard := server.handle_command(1, {"type": "join-mode", "mode": "warboard"}, 300)
	_expect(bool(warboard.get("ok", false)), "Warboard starts through the same room seam")
	var state := server.snapshot(300).warboard as Dictionary
	_expect((state.get("pieces", []) as Array).size() == 10, "complete Warboard state replicates ten initial pieces")
	var open_world := server.handle_command(1, {"type": "join-mode", "mode": "open-world"}, 400)
	_expect(not open_world.has("error") and str(server.snapshot(400).match.mode) == "open-world", "room can return safely to open world")


## A host alone starts the Warboard against the Storm bot. A human who joins
## mid-match takes the bot's seat and plays Storm's turns; a third human finds
## no seat free and leaves the match as it was.
func _test_warboard_seats_a_joining_human() -> void:
	var server := ServerScript.new({"room_id": "shared"})
	server.join_peer(1, _hello("Mira", "coral"), 0)
	server.reconcile_solo_bot(0)
	server.handle_command(1, {"type": "join-mode", "mode": "warboard"}, 0)
	var now_ms := ModeAuthority.WARBOARD_COUNTDOWN_MS + 100
	server.step(now_ms, 0.1)
	server.join_peer(2, _hello("Ivo", "ocean"), now_ms)
	server.reconcile_solo_bot(now_ms)
	server.handle_command(1, {"type": "warboard-move", "piece_id": "sun-reef", "to": Vector2i(0, 3)}, now_ms)
	var storm_move := server.handle_command(2, {"type": "warboard-move", "piece_id": "storm-reef", "to": Vector2i(4, 1)}, now_ms + 10)
	_expect(not storm_move.has("error"), "a human who joins a running Warboard plays the Storm seat the bot held (%s)" % [storm_move.get("error", {})])
	_expect((server.snapshot(now_ms + 10).match.scores as Dictionary).has("2"), "the match lists the joining human as a player")
	var before := server.snapshot(now_ms + 20)
	server.join_peer(3, _hello("Noa", "violet"), now_ms + 20)
	var after := server.snapshot(now_ms + 20)
	_expect(after.match == before.match and after.warboard == before.warboard, "a third human finds no free seat and the match is unchanged")
	var third_move := server.handle_command(3, {"type": "warboard-move", "piece_id": "sun-gust-west", "to": Vector2i(2, 2)}, now_ms + 30)
	_expect(str((third_move.get("error", {}) as Dictionary).get("code", "")) == "not-a-player", "the third human cannot move a piece")


func _test_buffered_input_presses_and_sail_sign() -> void:
	var server := ServerScript.new({"room_id": "shared"})
	server.join_peer(1, _hello("Mira", "coral"), 1000)
	server.join_peer(2, _hello("Ivo", "ocean"), 1000)
	var rider := (server.players["2"] as Dictionary).transform as Dictionary
	# Get the board planing first so the jump has a launch speed.
	server.handle_command(2, _step_input(0, 0.0), 1000)
	var now_ms := 1000
	for tick in 120:
		now_ms += 16
		server.step(now_ms, 1.0 / 60.0)
		if tick % 4 == 0:
			server.handle_command(2, _step_input(1 + tick, 0.0), now_ms)
	var sequence := 200
	var jump := _step_input(sequence, 0.0)
	jump.jump = true
	server.handle_command(2, jump, now_ms)
	server.handle_command(2, _step_input(sequence + 1, 0.0), now_ms + 5)
	now_ms += 16
	server.step(now_ms, 1.0 / 60.0)
	_expect((rider.velocity as Vector3).y > 1.0, "a jump survives a newer command arriving before the host simulates it")
	var risen_at := now_ms
	for tick in 90:
		now_ms += 16
		server.step(now_ms, 1.0 / 60.0)
		if (rider.velocity as Vector3).y > 1.0 and now_ms - risen_at > 600:
			_expect(false, "a simulated jump does not repeat while the command is held")
			break

	var pushed := _ride_straight(1.0)
	var pulled := _ride_straight(-1.0)
	_metrics.pushed = pushed
	_metrics.pulled = pulled
	_expect(pulled > pushed + 0.5, "pulling the sail in (-1) drives harder than pushing it away (+1), matching RiderIntent.sail (%.2f vs %.2f m/s)" % [pulled, pushed])


## Holds one sail input for three seconds from a standing start and returns the
## final board speed.
func _ride_straight(sail: float) -> float:
	var server := ServerScript.new({"room_id": "shared"})
	server.join_peer(1, _hello("Mira", "coral"), 0)
	server.join_peer(2, _hello("Ivo", "ocean"), 0)
	var now_ms := 0
	for tick in 180:
		now_ms += 16
		if tick % 2 == 0:
			var input := _step_input(tick, sail)
			input.realism = 2
			server.handle_command(2, input, now_ms)
		server.step(now_ms, 1.0 / 60.0)
	var velocity := ((server.players["2"] as Dictionary).transform as Dictionary).velocity as Vector3
	return Vector2(velocity.x, velocity.z).length()


## The host's copy of a remote rider is the same RiderSim the client predicts
## with: identical intents through the room and through a bare RiderSim on the
## same wind give the same ride, so client prediction has nothing to correct.
## The rider sails the 7.8 m² sail, so the host must also honour the sail size.
func _test_remote_rider_matches_local_sim() -> void:
	var field := WindField.new()
	var server := ServerScript.new({"room_id": "shared", "wind_field": field})
	server.join_peer(1, _hello("Mira", "coral"), 0)
	server.join_peer(2, _hello("Ivo", "ocean"), 0)
	var spawn := ((server.players["2"] as Dictionary).transform as Dictionary).position as Vector3
	# As in the game, the host drives its own rider (here it holds still and
	# casts no wind shadow), so only rider 2 is simulated by the room.
	var host_spawn := ((server.players["1"] as Dictionary).transform as Dictionary).position as Vector3
	server.set_authority_transform("1", host_spawn, 0.0, Vector3.ZERO)
	# The comparison rider sails an identical field of its own: on one field
	# the two copies, side by side, would sail in each other's wind shadow.
	var local_field := WindField.new()
	var local := RiderSimScript.new()
	local.wind_field = local_field
	var kit := Kit.new(BoardTypes.SLALOM, 2, Kit.Realism.ACCESSIBLE)
	local.kit = kit
	local.spawn_transform = Transform3D(Basis.IDENTITY, spawn)
	local.reset_to_spawn()
	var intent := RiderIntentScript.new()
	var dt := 1.0 / 60.0
	var now_ms := 0
	for tick in 600:
		now_ms += 16
		var command := _step_input(tick, -0.4 if tick < 30 else 0.0)
		command.steer = 0.7 if tick >= 200 and tick < 320 else 0.0
		command.boost = tick >= 400 and tick < 440
		command.kit = kit.to_dict()
		server.handle_command(2, command, now_ms)
		Contract.fill_rider_intent(Contract.sanitize_command(command).value as Dictionary, intent)
		field.simulation_time_seconds += dt
		local_field.simulation_time_seconds = field.simulation_time_seconds
		local.step(dt, intent)
		server.step(now_ms, dt)
	var remote := (server.players["2"] as Dictionary).transform as Dictionary
	var gap := (remote.position as Vector3).distance_to(local.body.global_transform.origin)
	local_field.free()
	_metrics.gap = gap
	_expect(gap < 0.001, "a remote rider sails exactly like a local RiderSim given the same intents (gap %.4f m)" % gap)
	var travelled := Vector2((remote.position as Vector3).x - spawn.x, (remote.position as Vector3).z - spawn.z).length()
	_expect(travelled > 20.0, "a remote rider sails away from spawn under real physics (%.1f m)" % travelled)
	_expect((remote.position as Vector3).y < 0.5, "a remote rider rides on the water, not at the old arcade height")
	_expect(Kit.from_dict((server.snapshot(now_ms).players["2"] as Dictionary).kit).equals(kit), "snapshots carry the kit the rider's input chose")
	server = null
	field.free()


func _test_bot_sails_real_physics() -> void:
	var server := ServerScript.new({"room_id": "solo"})
	server.join_peer(1, _hello("Mira", "coral"), 0)
	server.reconcile_solo_bot(0)
	var bot_id := ""
	for player_id in server.players.keys():
		if str(player_id).begins_with("bot-"):
			bot_id = str(player_id)
	_expect(not bot_id.is_empty(), "a solo room adds a bot")
	if bot_id.is_empty():
		return
	var start := ((server.players[bot_id] as Dictionary).transform as Dictionary).position as Vector3
	var top_speed := 0.0
	var now_ms := 0
	var path := 0.0
	var last := start
	for tick in 1200:
		now_ms += 16
		server.step(now_ms, 1.0 / 60.0)
		var position := ((server.players[bot_id] as Dictionary).transform as Dictionary).position as Vector3
		path += Vector2(position.x - last.x, position.z - last.z).length()
		last = position
		var velocity := ((server.players[bot_id] as Dictionary).transform as Dictionary).velocity as Vector3
		top_speed = maxf(top_speed, Vector2(velocity.x, velocity.z).length())
	var finish := ((server.players[bot_id] as Dictionary).transform as Dictionary).position as Vector3
	_metrics.bot_distance = path
	_metrics.bot_top_speed = top_speed
	# The bot roams back and forth near the spawn, so measure the water it
	# sails rather than how far it ends from where it started.
	_expect(path > 100.0 and start.distance_to(finish) > 5.0, "the bot sails under RiderSim (%.1f m sailed in 20 s)" % path)
	_expect(top_speed < 25.0, "the bot is bound by sailing physics, not the 44 m/s arcade cap (%.1f m/s)" % top_speed)


## A bot shooting at the host in open water empties its rifle's magazine,
## reloads from reserve and shoots again.
## A bot fires whichever weapon it holds, through magazines and reloads; a
## weapon pickup selects that weapon, as it does for a human.
func _test_bot_keeps_firing() -> void:
	# The rifle through its first magazine and a reload.
	var rifle := _bot_shots("zephyr-rifle", 8, 16, 30.0, 360)
	_expect(int(rifle.get("zephyr-rifle", 0)) > 8, "the bot fires its rifle again after its first magazine (%s)" % rifle)
	# A picked-up Coral Scatter (34 m reach) in close: fired through magazines.
	var scatter := _bot_shots("coral-scatter", 4, 8, 20.0, 600)
	_expect(int(scatter.get("coral-scatter", 0)) > 4, "the bot fires a picked-up Coral Scatter through its reload (%s)" % scatter)
	# Spent with no reserve: the bot goes back to a weapon that has rounds.
	var spent := _bot_shots("coral-scatter", 0, 0, 20.0, 240)
	_expect(int(spent.get("zephyr-rifle", 0)) > 0, "a bot whose weapon is spent fires its rifle again (%s)" % spent)
	# Out of the Scatter's reach: no wasted Scatter shots; the rifle reaches.
	var far := _bot_shots("coral-scatter", 4, 8, 100.0, 240)
	_expect(int(far.get("coral-scatter", 0)) == 0 and int(far.get("zephyr-rifle", 0)) > 0, "a bot fires only weapons that reach its target (%s)" % far)


## An ammo cache keeps a bot's long-reach rifle fed even while it holds a
## short-reach pickup weapon, so it is not left unable to reach anyone.
func _test_bot_ammo_feeds_its_rifle() -> void:
	var server := ServerScript.new({"room_id": "solo"})
	server.join_peer(1, _hello("Mira", "coral"), 0)
	server.reconcile_solo_bot(0)
	var bot_id := ""
	for player_id in server.players.keys():
		if str(player_id).begins_with("bot-"):
			bot_id = str(player_id)
	var bot := server.players[bot_id] as Dictionary
	var inventory := bot.inventory as Dictionary
	inventory.selected = "coral-scatter"
	var rifle := (inventory.weapons as Dictionary)["zephyr-rifle"] as Dictionary
	rifle.ammo = 0
	rifle.reserve = 0
	var cache_position := Vector3.ZERO
	for pickup in server.get("_pickups"):
		if str(pickup.id) == "ammo-east":
			cache_position = pickup.position
	(bot.transform as Dictionary).position = cache_position
	server.set_authority_transform("1", cache_position + Vector3(0.0, 0.0, 300.0), 0.0, Vector3.ZERO)
	server.step(16, 1.0 / 60.0)
	_expect(int(rifle.reserve) > 0, "an ammo cache refills a bot's rifle while it holds a Coral Scatter (rifle reserve %d)" % int(rifle.reserve))


## Shots by weapon from a solo room's bot holding `weapon_id` (ammo and
## reserve as a weapon cache leaves them) with the host `distance` m away, both
## outside the sanctuary and clear of every pickup.
func _bot_shots(weapon_id: String, ammo: int, reserve: int, distance: float, ticks: int) -> Dictionary:
	var server := ServerScript.new({"room_id": "solo"})
	server.join_peer(1, _hello("Mira", "coral"), 0)
	server.reconcile_solo_bot(0)
	var bot_id := ""
	for player_id in server.players.keys():
		if str(player_id).begins_with("bot-"):
			bot_id = str(player_id)
	if bot_id.is_empty():
		_expect(false, "a solo room adds a bot")
		return {}
	# The host soaks every hit so it stays the bot's target.
	(server.players["1"] as Dictionary).health.current = 100_000
	var bot_transform := (server.players[bot_id] as Dictionary).transform as Dictionary
	bot_transform.position = Vector3(-150.0, 0.8, 100.0)
	var inventory := (server.players[bot_id] as Dictionary).inventory as Dictionary
	inventory.selected = weapon_id
	var held := (inventory.weapons as Dictionary)[weapon_id] as Dictionary
	held.ammo = ammo
	held.reserve = reserve
	var shots := {}
	var now_ms := 0
	for tick in ticks:
		now_ms += 16
		# Hold both riders in place: the bot's own sailing must not change the range.
		bot_transform.position = Vector3(-150.0, 0.8, 100.0)
		server.set_authority_transform("1", Vector3(-150.0, 0.8, 100.0 + distance), 0.0, Vector3.ZERO)
		for event in server.step(now_ms, 1.0 / 60.0):
			if str((event as Dictionary).get("type", "")) == "shot" and str(event.get("player_id", "")) == bot_id:
				var weapon := str(event.get("weapon", ""))
				shots[weapon] = int(shots.get(weapon, 0)) + 1
	return shots


func _test_respawn_and_knockback_reach_the_sim() -> void:
	var server := ServerScript.new({"room_id": "shared"})
	server.join_peer(1, _hello("Mira", "coral"), 0)
	server.join_peer(2, _hello("Ivo", "ocean"), 0)
	server.step(16, 1.0 / 60.0)
	var rider := (server.players["2"] as Dictionary).transform as Dictionary
	# What combat does on a respawn: move the rider in the room state.
	rider.position = Vector3(30.0, 0.8, 30.0)
	rider.yaw = 0.0
	rider.velocity = Vector3.ZERO
	server.step(32, 1.0 / 60.0)
	var position := rider.position as Vector3
	_expect(Vector2(position.x, position.z).distance_to(Vector2(30.0, 30.0)) < 0.1, "a room-side respawn moves the simulated rider")
	rider.velocity = (rider.velocity as Vector3) + Vector3(0.0, 0.0, 9.0)
	server.step(48, 1.0 / 60.0)
	_expect((rider.velocity as Vector3).z > 6.0, "a room-side knockback reaches the simulated rider's velocity")


## Every snapshot carries the host's WindField state. A client that adopts it,
## through the wire encoding, samples the host's wind and sea (Big Wave Sets
## included) at the same sim time, whatever its own clock and weather were.
func _test_client_samples_host_world() -> void:
	var host := WindField.new()
	host.simulation_time_seconds = 300.0
	host.set_weather({"wind_mps": 14.0, "wind_from_degrees": 300.0, "gust_delta_mps": 7.0})
	host.simulation_time_seconds = 302.0
	# A second forecast mid-transition, so the client must copy transition history.
	host.set_weather({"condition_name": "squall", "wind_mps": 18.0, "wind_from_degrees": 320.0, "gust_delta_mps": 9.0, "gust_period_seconds": 6.0})
	host.waves.set_sea_state(3, 296.0)
	var server := ServerScript.new({"room_id": "shared", "wind_field": host})
	server.join_peer(1, _hello("Mira", "coral"), 0)
	server.join_peer(2, _hello("Ivo", "ocean"), 0)
	var client := WindField.new()
	client.simulation_time_seconds = 12.0
	client.set_weather({"wind_mps": 6.0, "wind_from_degrees": 90.0})
	var wire := bytes_to_var(var_to_bytes(server.snapshot(1000))) as Dictionary
	_expect(Contract.snapshot_is_valid(wire) and client.apply_host_state(wire.world as Dictionary), "a client adopts the world from a host snapshot after wire encoding")
	_expect(client.follows_host and client.simulation_time_seconds == host.simulation_time_seconds, "a joining client's clock jumps to the host's")
	_expect(str(client.weather.condition_name) == "squall" and client.waves.sea_condition == 3, "a client gets the host's weather and sea condition")
	# Local weather waits while following the host.
	client.set_weather({"wind_mps": 3.0})
	var points: Array[Vector3] = [Vector3(40.0, 0.0, -60.0), Vector3(-90.0, 1.0, 20.0), Vector3(15.0, 0.5, 110.0)]
	var dt := 1.0 / 60.0
	var wind_gap := 0.0
	var height_gap := 0.0
	var crest := 0.0
	for tick in 600:
		host.simulation_time_seconds += dt
		client.simulation_time_seconds += dt
		var t := host.simulation_time_seconds
		for point in points:
			wind_gap = maxf(wind_gap, (host.sample_at(point, t).velocity - client.sample_at(point, t).velocity).length())
			var height: float = host.waves.sample_at(point, t).height
			height_gap = maxf(height_gap, absf(height - float(client.waves.sample_at(point, t).height)))
			crest = maxf(crest, height)
	_metrics.wind_gap = wind_gap
	_metrics.height_gap = height_gap
	_metrics.crest = crest
	_expect(wind_gap < 0.000001 and height_gap < 0.000001, "host and client sample the same wind (%.7f m/s) and waves (%.7f m) over 10 s" % [wind_gap, height_gap])
	_expect(host.waves.big_gain_at(host.simulation_time_seconds).x == 1.0 and crest > 1.5, "the shared sea is Big Wave Sets, not Flat Water (crest %.1f m)" % crest)
	# A new host forecast reaches the client in the next snapshot.
	host.set_weather({"wind_mps": 9.0, "wind_from_degrees": 200.0})
	var point := points[0]
	var later := host.simulation_time_seconds + 2.0
	_expect(not host.sample_at(point, later).velocity.is_equal_approx(client.sample_at(point, later).velocity), "a host weather change differs until the next snapshot")
	# A client running 0.2 s behind slews its clock instead of jumping.
	client.simulation_time_seconds -= 0.2
	var behind := client.simulation_time_seconds
	client.apply_host_state(server.snapshot(2000).world as Dictionary)
	_expect(is_equal_approx(client.simulation_time_seconds - behind, WindField.CLOCK_SLEW_SECONDS), "a client slews a small clock error (%.3f s)" % (client.simulation_time_seconds - behind))
	_expect(host.sample_at(point, later).velocity == client.sample_at(point, later).velocity, "the next snapshot brings the host's new weather")
	_expect(not client.apply_host_state({"time": 1.0, "sea": PackedFloat64Array()}), "a malformed world is ignored")

	# Between changes a snapshot carries only the host's clock, which the
	# client follows on its last whole world; changes, keyframes and joins
	# send the whole world again.
	var whole_bytes := var_to_bytes(host.host_state()).size()
	var unchanged := server.snapshot(2050).world as Dictionary
	_expect(unchanged.keys() == ["time"] and var_to_bytes(unchanged).size() <= 32, "an unchanged world sends only its clock (%d bytes, whole %d)" % [var_to_bytes(unchanged).size(), whole_bytes])
	client.simulation_time_seconds = host.simulation_time_seconds
	host.simulation_time_seconds += WindField.CLOCK_SLEW_SECONDS
	_expect(client.apply_host_state(bytes_to_var(var_to_bytes(server.snapshot(2100).world)) as Dictionary) and is_equal_approx(client.simulation_time_seconds, host.simulation_time_seconds), "a client follows the clock-only world")
	_expect(host.sample_at(point, later).velocity == client.sample_at(point, later).velocity, "the client keeps the host's wind between whole worlds")
	var joining := WindField.new()
	_expect(not joining.apply_host_state(unchanged), "a client waits for a whole world before following the clock")
	joining.free()
	var leading := WindField.new()
	_expect(leading.apply_host_state(host.host_state(), 0.1) and is_equal_approx(leading.simulation_time_seconds, host.simulation_time_seconds + 0.1), "a client runs its round trip ahead of the host's clock")
	leading.free()
	_expect(server.snapshot(2000 + Contract.WORLD_KEYFRAME_MS).world.has("weather"), "the whole world goes again every %d ms" % Contract.WORLD_KEYFRAME_MS)
	host.set_weather({"wind_mps": 12.0, "wind_from_degrees": 210.0})
	_expect(server.snapshot(3050).world.has("weather"), "a weather change sends the whole world")
	var joined := server.join_peer(3, _hello("Noa", "violet"), 3060)
	_expect(bool(joined.get("ok", false)) and server.snapshot(3100).world.has("weather"), "a joining rider gets the whole world")
	server = null
	host.free()
	client.free()


## With a `body_factory`, the host's remote riders collide with world geometry
## (islands, layer 1) instead of sailing through it.
func _test_remote_rider_meets_islands() -> void:
	var field := WindField.new()
	var free_ride := await _ride_toward(field, Callable())
	var spawn := free_ride[0] as Vector3
	var heading := Vector3((free_ride[1] as Vector3).x - spawn.x, 0.0, (free_ride[1] as Vector3).z - spawn.z).normalized()
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var wall_shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(60.0, 10.0, 2.0)
	wall_shape.shape = box
	wall.add_child(wall_shape)
	root.add_child(wall)
	wall.global_transform = Transform3D(Basis.looking_at(heading), spawn + heading * 12.0)
	var bodies: Array = []
	var factory := func() -> CharacterBody3D:
		var body := CharacterBody3D.new()
		body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
		body.collision_layer = 0
		body.collision_mask = 1
		body.add_child(WindSurfer.make_board_collision())
		root.add_child(body)
		bodies.append(body)
		return body
	await physics_frame
	var blocked := await _ride_toward(field, factory)
	var travelled := ((blocked[1] as Vector3) - spawn).dot(heading)
	var unblocked := ((free_ride[1] as Vector3) - spawn).dot(heading)
	_metrics.wall_margin = 12.0 - travelled
	# The wall stands 12 m out; an unhooked rider starting in gusty 11.5 m/s
	# eases the sail, so allow a margin rather than a fixed 20 m.
	_expect(unblocked > 15.0, "without a body the rider sails through the wall (%.1f m)" % unblocked)
	_expect(travelled < 11.0, "with a body the rider stops at the wall (%.1f m of 12)" % travelled)
	_expect(bodies.size() == 2, "the factory makes one body per simulated rider (%d for 2)" % bodies.size())
	await process_frame
	_expect(bodies.all(func(body: Variant) -> bool: return not is_instance_valid(body)), "the room frees a rider's body when the room goes away")
	wall.queue_free()
	field.free()


## Sails peer 2 straight for 5 s; returns [spawn, finish].
func _ride_toward(field: WindField, body_factory: Callable) -> Array:
	var server := ServerScript.new({"room_id": "shared", "wind_field": field, "body_factory": body_factory})
	server.join_peer(1, _hello("Mira", "coral"), 0)
	server.join_peer(2, _hello("Ivo", "ocean"), 0)
	var spawn := ((server.players["2"] as Dictionary).transform as Dictionary).position as Vector3
	var now_ms := 0
	for tick in 300:
		await physics_frame
		now_ms += 16
		server.handle_command(2, _step_input(tick, -0.4 if tick < 30 else 0.0), now_ms)
		field.simulation_time_seconds += 1.0 / 60.0
		server.step(now_ms, 1.0 / 60.0)
	var finish := ((server.players["2"] as Dictionary).transform as Dictionary).position as Vector3
	return [spawn, finish]


func _hello(display_name: String, color: String) -> Dictionary:
	return {"protocol": Contract.PROTOCOL_VERSION, "name": display_name, "color": color, "room_id": "shared"}


func _step_input(sequence: int, sail: float) -> Dictionary:
	return {
		"type": "input",
		"sequence": sequence,
		"delta": 1.0 / 30.0,
		"steer": 0.0,
		"sail": sail,
		"jump": false,
		"boost": false,
	}


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL native_game_server_test: " + message)
