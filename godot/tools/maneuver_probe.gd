extends SceneTree

## Measures how often tacks, gybes and walks round the mast succeed, so a change
## to rider physics can be compared with main on the same cases (ADR 0001).
##
##   Godot --headless --audio-driver Dummy --path godot --script res://tools/maneuver_probe.gd -- turns [--sea=1]
##   Godot --headless --audio-driver Dummy --path godot --script res://tools/maneuver_probe.gd -- bots [--seconds=180] [--offsets=4]
##
## `turns` sails headless riders in steady wind: 8 s on the entry heading, then
## a player-style steer onto the exit heading for 10 s. A turn succeeds with no
## wipeout, the walk round the mast finished, both hands on the boom and the
## board making headway. It prints the success rate per kind, wind and realism
## and every failure.
##
## `bots` loads the main scene and races four host bots round the Windward
## Circuit for `--seconds` at each of `--offsets` wind-clock offsets, with
## island, reef and pillar collisions. It counts tacks and gybes started and
## completed, wipeouts by reason and route stage, and no-headway restarts.

const RiderSimScript := preload("res://player/rider_sim.gd")
const RiderIntentScript := preload("res://player/rider_intent.gd")
const ServerScript := preload("res://gameplay/native_game_server.gd")
const Contract := preload("res://network/network_contract.gd")
const DT := 1.0 / 60.0
const WINDS := [8.0, 11.0, 14.0, 17.0, 20.0]
## [kind, degrees off the wind before the turn, degrees off after it]
const TURNS := [["tack", 50.0, 60.0], ["tack", 60.0, 75.0], ["gybe", 135.0, 80.0], ["gybe", 145.0, 120.0]]
const STEER_LIMITS := [0.7, 1.0]
## Wind clock each turn case starts from: long after any sea build-up.
const PROBE_START_SECONDS := 1200.0

var _args := {}

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		var parts := argument.trim_prefix("--").split("=", true, 1)
		_args[parts[0]] = parts[1] if parts.size() > 1 else "true"
	call_deferred("_run")

func _run() -> void:
	var started := Time.get_ticks_msec()
	if _args.has("bots"):
		await _run_bots()
	else:
		_run_turns()
	print("Total runtime: %.1f s" % ((Time.get_ticks_msec() - started) / 1000.0))
	quit(0)

func _run_turns() -> void:
	var sea := int(_args.get("sea", "1"))
	var groups := {}
	var failures: Array[String] = []
	var settle_total := 0.0
	var settled := 0
	var skipped := 0
	for turn: Array in TURNS:
		for wind: float in WINDS:
			var field := _steady_field(wind, sea)
			for realism in 3:
				for side in [1.0, -1.0]:
					for limit: float in STEER_LIMITS:
						var result := _sail_turn(field, turn, realism, side, limit)
						if result.skipped:
							skipped += 1
							continue
						var key := "%s %2.0f m/s realism %d" % [turn[0], wind, realism]
						var group: Array = groups.get(key, [0, 0])
						group[1] += 1
						if result.ok:
							group[0] += 1
							settle_total += float(result.settle_s)
							settled += 1
						else:
							failures.append("%s %.0f→%.0f° %2.0f m/s realism %d side %+.0f steer %.1f: %s" % [turn[0], turn[1], turn[2], wind, realism, side, limit, result.why])
						groups[key] = group
			field.free()
	var passed := 0
	var total := 0
	for kind in ["tack", "gybe"]:
		var kind_passed := 0
		var kind_total := 0
		for key: String in groups.keys():
			if key.begins_with(kind):
				kind_passed += int(groups[key][0])
				kind_total += int(groups[key][1])
		print("%s: %d / %d succeed" % [kind, kind_passed, kind_total])
		passed += kind_passed
		total += kind_total
	for key: String in groups.keys():
		if int(groups[key][0]) < int(groups[key][1]):
			print("  %s: %d / %d" % [key, groups[key][0], groups[key][1]])
	print("turns (sea %d): %d / %d succeed (%d more wiped out on the entry reach and were not turned); mean %.2f s from turn start to both hands on the new boom" % [sea, passed, total, skipped, settle_total / maxf(settled, 1.0)])
	for failure in failures:
		print("  FAIL " + failure)

## Each case starts the field's clock afresh and advances it every tick, so it
## sails the same moving sea whatever ran before it, and no earlier rider's
## wind shadow is still fresh.
func _sail_turn(field: WindField, turn: Array, realism: int, side: float, limit: float) -> Dictionary:
	field.simulation_time_seconds = PROBE_START_SECONDS
	var sim := RiderSimScript.new()
	sim.wind_field = field
	sim.kit = Kit.new(BoardTypes.DEFAULT_BOARD, Kit.DEFAULT_SAIL_SIZE, realism)
	# Prevailing wind +X: yaw 90° is head to wind.
	var start := deg_to_rad(90.0 - side * float(turn[1]))
	var finish := deg_to_rad(90.0 + side * float(turn[2]))
	sim.spawn_transform = Transform3D(Basis(Vector3.UP, start), Vector3(45.0, WindSurfer.WATER_RIDE_HEIGHT, 30.0))
	sim.reset_to_spawn()
	sim.body.velocity = -sim.body.global_transform.basis.z * 6.0
	var intent := RiderIntentScript.new()
	var reasons: Array[String] = []
	sim.event_emitted.connect(func(event_name: StringName, arguments: Array) -> void:
		if event_name == &"wipeout_started":
			reasons.append("%s at route stage %d" % [arguments[0], sim.rig_contact.stage]))
	var turn_tick := 8 * 60
	var settle_s := -1.0
	var left_route := false
	for tick in 18 * 60:
		var target := start if tick < turn_tick else finish
		var yaw: float = sim.body.global_transform.basis.get_euler().y
		intent.clear()
		intent.steer = clampf(wrapf(yaw - target, -PI, PI) * 3.0 + sim.yaw_rate_rps * 0.45, -limit, limit)
		if tick == turn_tick:
			# A rider overpowered on the entry reach (A32) never turns; that case
			# measures the reach, not the turn.
			if not reasons.is_empty() or sim.is_wiped_out:
				field.clear_shadow(sim.get_instance_id())
				return {"ok": false, "skipped": true, "why": "wiped out before the turn: %s" % ", ".join(reasons), "settle_s": -1.0}
			reasons.clear()
		sim.step(DT, intent)
		field.simulation_time_seconds += DT
		if tick >= turn_tick:
			left_route = left_route or sim.rig_contact.stage != 0
			var gripping: bool = sim.stance.hand_gripping.get("Left", false) and sim.stance.hand_gripping.get("Right", false)
			if settle_s < 0.0 and left_route and sim.rig_contact.stage == 0 and gripping and not sim.is_wiped_out:
				settle_s = (tick - turn_tick) * DT
	field.clear_shadow(sim.get_instance_id())
	var forward: float = (sim.body.velocity as Vector3).dot(-sim.body.global_transform.basis.z)
	var why := ""
	if not reasons.is_empty():
		why = "wipeout %s" % ", ".join(reasons)
	elif not left_route:
		why = "never walked round the mast"
	elif sim.rig_contact.stage != 0:
		why = "route unfinished at stage %d" % sim.rig_contact.stage
	elif forward < 2.0:
		why = "stalled at %.1f m/s" % forward
	return {"ok": why.is_empty(), "skipped": false, "why": why, "settle_s": settle_s}

func _steady_field(speed_mps: float, sea: int) -> WindField:
	var field := WindField.new()
	root.add_child(field)
	field.set_physics_process(false)
	field._weather_target = {}
	field.simulation_time_seconds = PROBE_START_SECONDS
	field.base_speed_mps = speed_mps
	field.prevailing_direction = Vector3.RIGHT
	field.gust_delta_mps = 0.0
	field.turbulence_limit_mps = 0.0
	field.waves.set_sea_state(sea, PROBE_START_SECONDS, true)
	field.waves.set_wind_direction(Vector3.RIGHT, PROBE_START_SECONDS, true)
	return field

func _run_bots() -> void:
	var seconds := float(_args.get("seconds", "180"))
	var offsets := int(_args.get("offsets", "4"))
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	for frame in 30:
		await process_frame
	var player := get_first_node_in_group("player") as WindSurfer
	player.set_physics_process(false)
	var wind_field: WindField = player.wind_field
	wind_field.set_physics_process(false)
	var route: Array[Dictionary] = main.course_director.get_checkpoint_route()
	var bodies := Node3D.new()
	root.add_child(bodies)
	var totals := {"tacks": 0, "tacks_done": 0, "gybes": 0, "gybes_done": 0, "restarts": 0, "gates": 0}
	var wipeouts := {}
	var base_time := wind_field.simulation_time_seconds
	for offset in offsets:
		var run_started := Time.get_ticks_msec()
		wind_field.simulation_time_seconds = base_time + offset * 223.0
		var server := ServerScript.new({
			"room_id": "probe",
			"wind_field": wind_field,
			"rail_source": func() -> Array: return get_nodes_in_group("grind_rail"),
			"body_factory": func() -> CharacterBody3D:
				var body := CharacterBody3D.new()
				body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
				body.collision_layer = 0
				body.collision_mask = 1
				body.add_child(WindSurfer.make_board_collision())
				bodies.add_child(body)
				return body,
			"modes": {"gale_run": {"route": route, "countdown_ms": 0, "maximum_duration_ms": int(seconds * 1000.0) + 1000}},
		})
		server.join_peer(1, {"protocol": Contract.PROTOCOL_VERSION, "name": "Probe", "color": "coral"}, 0)
		while server.players.size() < 5:
			server._add_bot(0)
		server.handle_command(1, {"type": "join-mode", "mode": "gale-run"}, 0)
		var watched := {}
		var ticks := roundi(seconds / DT)
		for tick in ticks:
			var now_ms := roundi((tick + 1) * DT * 1000.0)
			wind_field.simulation_time_seconds += DT
			server.step(now_ms, DT)
			for id in server._riders.keys():
				if watched.has(id) or not str(id).begins_with("bot-"):
					continue
				var rider: RiderSim = server._riders[id]
				watched[id] = true
				rider.event_emitted.connect(_count_bot_event.bind(rider, totals, wipeouts))
			if tick % 60 == 0:
				await physics_frame
		var scores := (server.snapshot(roundi(seconds * 1000.0)).match as Dictionary).get("scores", {}) as Dictionary
		for id in scores.keys():
			if str(id).begins_with("bot-"):
				totals.gates += int(scores[id])
		for body in bodies.get_children():
			body.free()
		print("offset %d: %.1f s wall" % [offset, (Time.get_ticks_msec() - run_started) / 1000.0])
	var bot_minutes := 4.0 * offsets * seconds / 60.0
	var wipeout_count := 0
	for key in wipeouts.keys():
		wipeout_count += int(wipeouts[key])
	print("bots: 4 × %d runs × %.0f s; tacks completed %d / %d, gybes %d / %d, gates scored %d, restarts %d, wipeouts %d (%.2f per bot-minute)" % [
		offsets, seconds, totals.tacks_done, totals.tacks, totals.gybes_done, totals.gybes, totals.gates, totals.restarts, wipeout_count, wipeout_count / bot_minutes])
	var keys := wipeouts.keys()
	keys.sort()
	for key in keys:
		print("  %3d × %s" % [wipeouts[key], key])

func _count_bot_event(event_name: StringName, arguments: Array, rider: RiderSim, totals: Dictionary, wipeouts: Dictionary) -> void:
	if event_name == &"maneuver_started":
		totals[str(arguments[0]) + "s"] += 1
	elif event_name == &"maneuver_completed":
		totals[str(arguments[0]) + "s_done"] += 1
	elif event_name == &"run_reset":
		totals.restarts += 1
	elif event_name == &"wipeout_started":
		var key := "%s at route stage %d" % [arguments[0], rider.rig_contact.stage]
		wipeouts[key] = int(wipeouts.get(key, 0)) + 1
