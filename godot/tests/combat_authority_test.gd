extends "res://tests/test_case.gd"

const CombatAuthorityScript := preload("res://gameplay/combat/combat_authority.gd")
const NetworkContractScript := preload("res://network/network_contract.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	_test_invalid_fire_intent_does_not_mutate_host_state()
	_test_sanctuary_blocks_fire_and_damage()
	_test_rifle_hitscan_damage_is_host_calculated()
	_test_cooldown_ammo_and_reload_follow_server_time()
	_test_elimination_and_respawn_are_host_owned()
	_test_gale_orb_collision_knockback_and_detached_snapshot()
	_test_scatter_hitscan_uses_distance_falloff()
	_test_fire_validation_covers_client_clock_sequence_reload_empty_and_elimination()
	_test_gale_orb_expires_from_server_time()
	_test_unregister_removes_owned_projectiles_and_authority()

	if _failures.is_empty():
		print("PASS combat_authority_test: deterministic host-owned combat")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_invalid_fire_intent_does_not_mutate_host_state() -> void:
	var fixture := _duel_fixture()
	var authority = fixture.authority
	var players: Dictionary = fixture.players
	var initial_ammo := int(players.shooter.inventory.weapons["zephyr-rifle"].ammo)

	var malformed: Dictionary = authority.handle_command("shooter", {"type": "fire"}, players, 1000)
	_expect(str(malformed.error.code) == "invalid-fire", "malformed fire intent must be rejected")

	var mismatch: Dictionary = authority.handle_command(
		"shooter",
		_fire_command(1, 1000, "coral-scatter"),
		players,
		1000
	)
	_expect(str(mismatch.error.code) == "weapon-mismatch", "unselected weapon must be rejected")

	var spoofed := _fire_command(2, 1000)
	spoofed.origin = Vector3(-500.0, 1.0, 0.0)
	var spoof_result: Dictionary = authority.handle_command("shooter", spoofed, players, 1000)
	_expect(str(spoof_result.error.code) == "invalid-origin", "spoofed shot origin must be rejected")

	var zero_direction := _fire_command(3, 1000)
	zero_direction.direction = Vector3.ZERO
	var zero_result: Dictionary = authority.handle_command("shooter", zero_direction, players, 1000)
	_expect(str(zero_result.error.code) == "invalid-direction", "zero shot direction must be rejected")

	var injected_damage: Dictionary = authority.handle_command(
		"shooter",
		{"type": "damage", "target_id": "target", "amount": 9999},
		players,
		1000
	)
	_expect(str(injected_damage.error.code) == "invalid-command", "client-authored damage must be rejected")
	_expect(int(players.target.health.current) == 100, "invalid intent must not damage another player")
	_expect(
		int(players.shooter.inventory.weapons["zephyr-rifle"].ammo) == initial_ammo,
		"invalid intent must not consume ammunition"
	)


func _test_sanctuary_blocks_fire_and_damage() -> void:
	var fixture := _duel_fixture()
	var authority = fixture.authority
	var players: Dictionary = fixture.players
	players.shooter.transform.position = Vector3(0.0, 1.0, 0.0)
	var before_ammo := int(players.shooter.inventory.weapons["zephyr-rifle"].ammo)
	var from_sanctuary := _fire_command(1, 1000)
	from_sanctuary.origin = Vector3(0.0, 1.0, 0.0)
	from_sanctuary.direction = Vector3.RIGHT
	var denied: Dictionary = authority.handle_command("shooter", from_sanctuary, players, 1000)
	_expect(str(denied.error.code) == "sanctuary", "riders inside sanctuary must not fire")
	_expect(
		int(players.shooter.inventory.weapons["zephyr-rifle"].ammo) == before_ammo,
		"sanctuary denial must not consume ammunition"
	)

	players.shooter.transform.position = Vector3(70.0, 1.0, 0.0)
	players.target.transform.position = Vector3(45.0, 1.0, 0.0)
	var toward_sanctuary := _fire_command(2, 1000)
	toward_sanctuary.direction = Vector3.LEFT
	var result: Dictionary = authority.handle_command("shooter", toward_sanctuary, players, 1000)
	_expect(not result.has("error"), "a valid shot toward sanctuary must still be accepted")
	_expect(not _has_event(result.events, "damage"), "sanctuary target must not receive damage")
	_expect(int(players.target.health.current) == 100, "sanctuary target health must remain host-owned and unchanged")


func _test_rifle_hitscan_damage_is_host_calculated() -> void:
	var fixture := _duel_fixture()
	var authority = fixture.authority
	var players: Dictionary = fixture.players
	var result: Dictionary = authority.handle_command("shooter", _fire_command(1, 1000), players, 1000)
	var damage: Dictionary = _event_of_type(result.events, "damage")
	_expect(not damage.is_empty(), "a rifle ray through a vulnerable target must damage it")
	_expect(int(players.target.health.current) == 66, "rifle damage must come from authoritative weapon tuning")
	_expect(int(players.shooter.inventory.weapons["zephyr-rifle"].ammo) == 7, "accepted rifle fire must consume one round")
	if not damage.is_empty():
		_expect(str(damage.event.source_id) == "shooter", "damage source must come from the command session")
		_expect(str(damage.event.target_id) == "target", "hitscan must select the server-observed target")
		_expect(int(damage.event.amount) == 34, "damage event must report the host-applied amount")


func _test_cooldown_ammo_and_reload_follow_server_time() -> void:
	var fixture := _duel_fixture()
	var authority = fixture.authority
	var players: Dictionary = fixture.players
	authority.handle_command("shooter", _fire_command(1, 1000), players, 1000)
	var cooldown: Dictionary = authority.handle_command("shooter", _fire_command(2, 1100), players, 1100)
	_expect(str(cooldown.error.code) == "cooldown", "host time must enforce weapon cooldown")
	_expect(int(players.shooter.inventory.weapons["zephyr-rifle"].ammo) == 7, "cooldown denial must not consume ammo")

	var second: Dictionary = authority.handle_command("shooter", _fire_command(3, 1360), players, 1360)
	_expect(not second.has("error"), "fire at the exact cooldown boundary must succeed")
	_expect(int(players.shooter.inventory.weapons["zephyr-rifle"].ammo) == 6, "second accepted shot must consume ammo")

	var reload: Dictionary = authority.handle_command("shooter", {"type": "reload"}, players, 1360)
	_expect(not reload.has("error"), "eligible reload command must be accepted")
	_expect(
		int(players.shooter.inventory.weapons["zephyr-rifle"].reload_ends_at_ms) == 2610,
		"reload deadline must be derived from supplied server time"
	)
	authority.step(players, 2609, 0.0)
	_expect(int(players.shooter.inventory.weapons["zephyr-rifle"].ammo) == 6, "reload must not finish before server deadline")
	authority.step(players, 2610, 0.0)
	var weapon: Dictionary = players.shooter.inventory.weapons["zephyr-rifle"]
	_expect(int(weapon.ammo) == 8 and int(weapon.reserve) == 14, "reload must transfer only required reserve ammo")
	_expect(int(weapon.reload_ends_at_ms) == -1, "completed reload must clear its deadline")


func _test_elimination_and_respawn_are_host_owned() -> void:
	var fixture := _duel_fixture()
	var authority = fixture.authority
	var players: Dictionary = fixture.players
	players.target.last_processed_input = 44
	var result: Dictionary = {}
	for shot in [{"sequence": 1, "time": 1000}, {"sequence": 2, "time": 1360}, {"sequence": 3, "time": 1720}]:
		result = authority.handle_command(
			"shooter",
			_fire_command(int(shot.sequence), int(shot.time)),
			players,
			int(shot.time)
		)
	var eliminated: Dictionary = players.target
	_expect(int(eliminated.health.current) == 0, "lethal damage must clamp health to zero")
	_expect(bool(eliminated.health.eliminated), "lethal host damage must mark target eliminated")
	_expect(int(eliminated.health.respawn_at_ms) == 4720, "host must schedule respawn three seconds after elimination")
	_expect(str(eliminated.movement_mode) == "wiped-out", "elimination must move the target into wiped-out state")
	_expect(int(players.shooter.score) == 100, "elimination must award exactly 100 host-owned score")
	_expect(_has_event(result.events, "elimination"), "lethal damage must emit a detached elimination event")

	authority.step(players, 4719, 0.0)
	_expect(bool(players.target.health.eliminated), "target must remain eliminated before respawn deadline")
	authority.step(players, 4720, 0.0)
	var respawned: Dictionary = players.target
	_expect(
		int(respawned.health.current) == 100 and not bool(respawned.health.eliminated),
		"respawn must restore host-owned health"
	)
	_expect(int(respawned.health.respawn_at_ms) == -1, "respawn must clear its deadline")
	_expect(str(respawned.movement_mode) == "mounted", "respawn must restore mounted movement")
	_expect(int(respawned.last_processed_input) == -1, "respawn must discard pre-elimination movement input")
	var respawn_position := respawned.transform.position as Vector3
	_expect(
		Vector2(respawn_position.x, respawn_position.z).length() < CombatAuthorityScript.SANCTUARY_RADIUS,
		"respawn must place the target inside sanctuary"
	)
	_expect(int(players.shooter.score) == 100, "target respawn must preserve source score")


func _test_gale_orb_collision_knockback_and_detached_snapshot() -> void:
	var fixture := _duel_fixture()
	var authority = fixture.authority
	var players: Dictionary = fixture.players
	players.shooter.inventory.weapons["gale-orb"].ammo = 1
	authority.handle_command(
		"shooter",
		{"type": "select-weapon", "weapon": "gale-orb"},
		players,
		1000
	)
	var result: Dictionary = authority.handle_command(
		"shooter",
		_fire_command(1, 1000, "gale-orb"),
		players,
		1000
	)
	_expect(_has_event(result.events, "shot"), "accepted gale-orb fire must emit a shot event")
	var snapshot: Array = authority.projectile_snapshot()
	_expect(snapshot.size() == 1, "gale-orb fire must spawn one server projectile")
	if snapshot.size() == 1:
		_expect(str(snapshot[0].id) == "test-projectile-0", "projectile IDs must be host-generated deterministically")
		_expect((snapshot[0].velocity as Vector3).is_equal_approx(Vector3(0.0, 0.0, 28.0)), "orb velocity must use host tuning")
		snapshot[0].position = Vector3.ZERO
		var fresh: Array = authority.projectile_snapshot()
		_expect(
			(fresh[0].position as Vector3).is_equal_approx(Vector3(70.0, 2.4, 0.0)),
			"projectile snapshots must be detached from authority state"
		)

	var collision_events: Array = []
	for index in range(1, 30):
		collision_events = authority.step(players, 1000 + index * 33, 0.033)
		if _has_event(collision_events, "damage"):
			break
	_expect(_has_event(collision_events, "damage"), "server projectile segment must collide with vulnerable target")
	_expect(int(players.target.health.current) == 80, "gale-orb collision must apply host-tuned damage")
	_expect((players.target.transform.velocity as Vector3).z > 15.0, "gale-orb collision must apply gust knockback")
	_expect(authority.projectile_snapshot().is_empty(), "collided projectile must be consumed by the host")


func _test_scatter_hitscan_uses_distance_falloff() -> void:
	var fixture := _duel_fixture()
	var authority = fixture.authority
	var players: Dictionary = fixture.players
	players.shooter.inventory.weapons["coral-scatter"].ammo = 1
	authority.handle_command(
		"shooter",
		{"type": "select-weapon", "weapon": "coral-scatter"},
		players,
		1000
	)
	var result: Dictionary = authority.handle_command(
		"shooter",
		_fire_command(1, 1000, "coral-scatter"),
		players,
		1000
	)
	var damage := _event_of_type(result.events, "damage")
	_expect(not damage.is_empty(), "scatter cone must hit an aligned target in range")
	_expect(int(players.target.health.current) == 68, "scatter damage must fall off from 58 to 32 at fifteen meters")
	if not damage.is_empty():
		_expect(int(damage.event.amount) == 32, "scatter event must report the host-calculated falloff damage")


func _test_fire_validation_covers_client_clock_sequence_reload_empty_and_elimination() -> void:
	var fixture := _duel_fixture()
	var authority = fixture.authority
	var players: Dictionary = fixture.players
	# A client stamps its own uptime, which has nothing to do with the room's clock.
	var far_clock: Dictionary = authority.handle_command("shooter", _fire_command(1, 9_000_000), players, 1000)
	_expect(not far_clock.has("error") and _has_event(far_clock.events, "shot"), "a shot stamped by a client clock far from the host's is accepted (%s)" % [far_clock.get("error", {})])
	var repeated: Dictionary = authority.handle_command("shooter", _fire_command(1, 1000), players, 1000)
	_expect(str(repeated.error.code) == "stale-fire", "processed fire sequence must not be replayed")

	authority.handle_command("shooter", _fire_command(2, 1000), players, 1000)
	authority.handle_command("shooter", {"type": "reload"}, players, 1000)
	var while_reloading: Dictionary = authority.handle_command("shooter", _fire_command(3, 1000), players, 1000)
	_expect(str(while_reloading.error.code) == "reloading", "fire must be rejected while selected weapon reloads")

	var empty_fixture := _duel_fixture()
	var empty_authority = empty_fixture.authority
	var empty_players: Dictionary = empty_fixture.players
	empty_players.shooter.inventory.weapons["zephyr-rifle"].ammo = 0
	var empty: Dictionary = empty_authority.handle_command("shooter", _fire_command(1, 1000), empty_players, 1000)
	_expect(str(empty.error.code) == "empty", "host ammo state must reject empty fire")

	var eliminated_fixture := _duel_fixture()
	var eliminated_authority = eliminated_fixture.authority
	var eliminated_players: Dictionary = eliminated_fixture.players
	eliminated_players.shooter.health.eliminated = true
	var eliminated: Dictionary = eliminated_authority.handle_command(
		"shooter", _fire_command(1, 1000), eliminated_players, 1000
	)
	_expect(str(eliminated.error.code) == "eliminated", "eliminated riders must not fire")
	eliminated_authority.handle_command(
		"shooter",
		{"type": "select-weapon", "weapon": "gale-orb"},
		eliminated_players,
		1000
	)
	_expect(
		str(eliminated_players.shooter.inventory.selected) == "zephyr-rifle",
		"eliminated riders must not change selected weapon"
	)


func _test_gale_orb_expires_from_server_time() -> void:
	var fixture := _duel_fixture()
	var authority = fixture.authority
	var players: Dictionary = fixture.players
	players.shooter.inventory.weapons["gale-orb"].ammo = 1
	authority.handle_command(
		"shooter",
		{"type": "select-weapon", "weapon": "gale-orb"},
		players,
		1000
	)
	var away := _fire_command(1, 1000, "gale-orb")
	away.direction = Vector3.RIGHT
	authority.handle_command("shooter", away, players, 1000)
	authority.step(players, 5499, 0.1)
	_expect(authority.projectile_snapshot().size() == 1, "projectile must survive before host expiry deadline")
	authority.step(players, 5500, 0.0)
	_expect(authority.projectile_snapshot().is_empty(), "projectile must expire at its host deadline")


func _test_unregister_removes_owned_projectiles_and_authority() -> void:
	var fixture := _duel_fixture()
	var authority = fixture.authority
	var players: Dictionary = fixture.players
	players.shooter.inventory.weapons["gale-orb"].ammo = 1
	authority.handle_command(
		"shooter",
		{"type": "select-weapon", "weapon": "gale-orb"},
		players,
		1000
	)
	authority.handle_command("shooter", _fire_command(1, 1000, "gale-orb"), players, 1000)
	_expect(authority.projectile_snapshot().size() == 1, "disconnect fixture must begin with an owned projectile")
	authority.unregister_player("shooter")
	_expect(authority.projectile_snapshot().is_empty(), "unregister must immediately remove owner projectiles")
	var denied: Dictionary = authority.handle_command("shooter", _fire_command(2, 2000), players, 2000)
	_expect(str(denied.error.code) == "not-joined", "unregistered player must lose combat command authority")


func _duel_fixture() -> Dictionary:
	var authority := CombatAuthorityScript.new()
	authority.configure({"projectile_id_prefix": "test-projectile"})
	authority.register_player("shooter", Vector3(-8.0, 1.0, -6.0))
	authority.register_player("target", Vector3(8.0, 1.0, -6.0))
	return {
		"authority": authority,
		"players": {
			"shooter": NetworkContractScript.make_player(
				"shooter", "Shooter", "coral", false, Vector3(70.0, 1.0, 0.0)
			),
			"target": NetworkContractScript.make_player(
				"target", "Target", "ocean", false, Vector3(70.0, 1.0, 15.0)
			),
		},
	}


func _fire_command(
	sequence: int,
	now_ms: int,
	weapon: String = "zephyr-rifle"
) -> Dictionary:
	return {
		"type": "fire",
		"sequence": sequence,
		"weapon": weapon,
		"origin": Vector3(70.0, 1.0, 0.0),
		"direction": Vector3(0.0, 0.0, 1.0),
		"client_time_ms": now_ms,
	}


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL combat_authority_test: " + message)


func _has_event(events: Array, event_type: String) -> bool:
	for event in events:
		if event is Dictionary and str(event.get("type", "")) == event_type:
			return true
	return false


func _event_of_type(events: Array, event_type: String) -> Dictionary:
	for event in events:
		if event is Dictionary and str(event.get("type", "")) == event_type:
			return event
	return {}
