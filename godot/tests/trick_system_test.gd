extends "res://tests/test_case.gd"

const TrickControllerScript := preload("res://player/trick_controller.gd")

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	_test_airborne_scoring()
	_test_signature_gate_and_reward()
	_test_rail_acquisition_and_resolution()
	_test_named_moves()
	_test_takeoff_facts()
	await _test_wind_surfer_integration()

	if failures.is_empty():
		print("PASS trick_system_test: aerial scoring, signature flow, deterministic rails, and named moves with their entry rules")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)

func _test_airborne_scoring() -> void:
	var tricks = TrickControllerScript.new()
	tricks.begin_airborne()
	tricks.update_airborne(1.0, 1.0, 0.0, true, false, false)
	tricks.update_airborne(0.01, 0.0, 0.0, false, false, false)
	var result: Dictionary = tricks.resolve_landing()
	_expect(bool(result.get("landed", false)), "a complete spin and held grab must land cleanly")
	_expect("360°" in String(result.get("label", "")), "a complete spin must quantize to 360 degrees")
	_expect("Sail Grab" in String(result.get("label", "")), "the left aerial input must name a Sail Grab")
	_expect(int(result.get("score", 0)) > 0, "a clean named trick must bank score")
	var first_score := int(result.get("score", 0))
	tricks.begin_airborne()
	tricks.update_airborne(1.0, 1.0, 0.0, true, false, false)
	tricks.update_airborne(0.01, 0.0, 0.0, false, false, false)
	var repeat: Dictionary = tricks.resolve_landing()
	_expect(int(repeat.get("score", 0)) < first_score, "exact repetition must decay despite the combo multiplier")
	_expect(tricks.total_score == first_score + int(repeat.get("score", 0)), "clean tricks must bank into total score")
	tricks.begin_airborne()
	tricks.update_airborne(0.5, 1.0, 0.0, false, false, false)
	var pending_before_bail: int = tricks.pending_score
	var total_before_bail: int = tricks.total_score
	var bail: Dictionary = tricks.bail("Test splash")
	_expect(int(bail.get("lost_score", -1)) == pending_before_bail, "a bail must report all lost pending score")
	_expect(tricks.total_score == total_before_bail, "a bail must not erase previously banked score")
	_expect(tricks.combo_count == 0, "a bail must break the session combo")
	var right_grab = TrickControllerScript.new()
	right_grab.begin_airborne()
	right_grab.update_airborne(0.30, 0.0, 0.0, false, true, false)
	var right_result: Dictionary = right_grab.resolve_landing()
	_expect("Fin Reach" in String(right_result.get("label", "")), "the right aerial input must name a distinct Fin Reach")
	var transfer = TrickControllerScript.new()
	transfer.begin_airborne()
	transfer.update_airborne(0.30, 0.0, 0.0, true, true, false)
	var transfer_result: Dictionary = transfer.resolve_landing()
	_expect("Rig Transfer" in String(transfer_result.get("label", "")), "both grab inputs must name the higher-value Rig Transfer")
	_expect(int(transfer_result.get("score", 0)) > int(right_result.get("score", 0)), "Rig Transfer must be worth more than a single grab")
	var under_rotated = TrickControllerScript.new()
	under_rotated.begin_airborne()
	under_rotated.update_airborne(0.80, 0.0, 1.0, false, false, false)
	var unsafe: Dictionary = under_rotated.resolve_landing()
	_expect(bool(unsafe.get("bailed", false)) and "Under-rotated" in String(unsafe.get("reason", "")), "an unfinished flip must bail instead of banking")
	var spam_guard = TrickControllerScript.new()
	spam_guard.begin_airborne()
	for _frame in 10:
		spam_guard.update_airborne(0.05, 0.0, 0.0, true, false, false)
	var held_result: Dictionary = spam_guard.resolve_landing()
	var single_hold = TrickControllerScript.new()
	single_hold.begin_airborne()
	single_hold.update_airborne(0.50, 0.0, 0.0, true, false, false)
	var single_result: Dictionary = single_hold.resolve_landing()
	_expect(int(held_result.get("score", 0)) == int(single_result.get("score", 0)), "held grabs must score once by duration, not once per frame")
	tricks.reset()
	_expect(tricks.total_score == 0 and tricks.flow == 0.0 and tricks.last_result == "reset", "run reset must clear score, flow, and active state")

## Real moves are named from the air's rotation and its takeoff; the same
## rotation from the wrong entry scores plainly and says what was missing.
func _test_named_moves() -> void:
	var crest := {"source": "launch", "kicker": true, "speed_mps": 11.0, "planing": 1.0, "wind_off_bow_degrees": 100.0, "downwind_spin": 1.0}
	var flat_pop := {"source": "pop", "kicker": false, "speed_mps": 11.0, "planing": 1.0, "wind_off_bow_degrees": 90.0, "downwind_spin": 1.0}
	var off_the_wind := {"source": "pop", "kicker": false, "speed_mps": 10.0, "planing": 1.0, "wind_off_bow_degrees": 140.0, "downwind_spin": 1.0}
	var forward := _air(crest, 1.2, 0.0, -1.0)
	_expect(forward.label == "Forward Loop" and int(forward.score) > 0, "a forward rotation off a crest at speed is a Forward Loop (%s)" % forward.label)
	var flat_forward := _air(flat_pop, 1.2, 0.0, -1.0)
	_expect(flat_forward.label == "360° Flip" and str(flat_forward.entry_note).begins_with("Forward Loop needs"), "the same rotation off flat water is a plain flip with a note (%s / %s)" % [flat_forward.label, flat_forward.entry_note])
	_expect(int(forward.score) > int(flat_forward.score), "a named move outscores the same plain rotation")
	_expect(_air(crest, 2.4, 0.0, -1.0).label == "Double Forward Loop", "two forward rotations off a crest are a Double Forward Loop")
	_expect(_air(flat_pop, 1.2, 0.0, 1.0).label == "Backloop", "a backward rotation at speed is a Backloop")
	var slow := flat_pop.duplicate()
	slow.speed_mps = 4.0
	_expect(_air(slow, 1.2, 0.0, 1.0).label == "360° Flip", "a slow backward rotation is a plain flip")
	_expect(_air(flat_pop, 0.5, 1.0, 0.0).label == "Vulcan", "a half downwind spin popped from the plane on a reach is a Vulcan")
	_expect(_air(flat_pop, 1.0, 1.0, 0.0).label == "Spock", "a full downwind spin from the same pop is a Spock")
	var upwind := _air(flat_pop, 0.5, -1.0, 0.0)
	_expect(upwind.label == "180°" and str(upwind.entry_note).is_empty(), "a half spin toward the wind is a plain 180 (%s)" % upwind.label)
	_expect(_air(off_the_wind, 0.5, 1.0, 0.0).label == "Air Jibe", "a half downwind spin off the wind is an Air Jibe")
	var table := TrickControllerScript.new()
	table.begin_airborne(false, flat_pop)
	table.update_airborne(0.6, 0.0, 0.0, false, true, false)
	table.update_airborne(0.5, 0.0, 0.0, false, false, false)
	var table_result: Dictionary = table.resolve_landing()
	_expect(str(table_result.label) == "Table Top", "a held Fin Reach in big air at speed is a Table Top (%s)" % table_result.label)
	var plain := TrickControllerScript.new()
	plain.begin_airborne()
	plain.update_airborne(1.2, 0.0, -1.0, false, false, false)
	_expect(str(plain.resolve_landing().label) == "360° Flip", "without takeoff facts an air scores plain rotations")

## Rotates for `seconds` at full spin and flip input from `takeoff`, lands and
## returns {label, score, entry_note}.
func _air(takeoff: Dictionary, seconds: float, spin: float, flip: float) -> Dictionary:
	var tricks := TrickControllerScript.new()
	tricks.begin_airborne(false, takeoff)
	tricks.update_airborne(seconds, spin, flip, false, false, false)
	var result: Dictionary = tricks.resolve_landing()
	return {"label": str(result.get("label", "")), "score": int(result.get("score", 0)), "entry_note": str(result.get("entry_note", tricks.entry_note))}

## A rider's takeoff records the wind's angle off the bow and which way a
## spin turns the bow downwind: with the wind from the left, a negative
## (rightward) spin.
func _test_takeoff_facts() -> void:
	var field := WindField.new()
	field.base_speed_mps = 11.0
	field.prevailing_direction = Vector3.RIGHT
	field.gust_delta_mps = 0.0
	field.turbulence_limit_mps = 0.0
	field.simulation_time_seconds = 1200.0
	var sim := RiderSim.new()
	sim.wind_field = field
	sim.spawn_transform = Transform3D(Basis.IDENTITY, Vector3(40.0, 0.0, 30.0))
	sim.reset_to_spawn()
	var intent := RiderIntent.new()
	for tick in 300:
		field.simulation_time_seconds += 1.0 / 60.0
		sim.step(1.0 / 60.0, intent)
	var facts: Dictionary = sim._takeoff_facts("pop")
	_expect(absf(float(facts.wind_off_bow_degrees) - 90.0) < 15.0 and is_equal_approx(float(facts.downwind_spin), -1.0) and not bool(facts.kicker), "a flat beam-reach pop with the wind from the left spins downwind to the right (%s)" % [facts])
	field.free()

func _test_signature_gate_and_reward() -> void:
	var tricks = TrickControllerScript.new()
	var signature_starts := [0]
	tricks.signature_started.connect(func(_label: String) -> void: signature_starts[0] += 1)
	tricks.begin_airborne()
	tricks.update_airborne(0.25, 0.0, 0.0, false, false, true)
	_expect(not tricks.signature_active, "signature input must be gated below full flow")
	tricks.clear_active_state()
	tricks.flow = 1.0
	tricks.begin_airborne()
	tricks.update_airborne(0.25, 0.0, 0.0, false, false, false)
	tricks.update_airborne(0.01, 0.0, 0.0, false, false, true)
	_expect(tricks.signature_active, "full flow plus airborne commitment must start the signature")
	_expect(signature_starts[0] == 1, "signature start must emit exactly once")
	tricks.update_airborne(0.90, 0.0, 0.0, false, false, false)
	var result: Dictionary = tricks.resolve_landing()
	_expect(bool(result.get("landed", false)), "a completed signature must land cleanly")
	_expect(String(result.get("label", "")) == "Storm Orbit", "the signature must use the original Storm Orbit name")
	_expect(float(result.get("boost_reward", 0.0)) <= 0.32, "signature boost reward must remain bounded")
	_expect(tricks.flow < 1.0, "starting a signature must consume full flow")
	var unfinished = TrickControllerScript.new()
	unfinished.flow = 1.0
	unfinished.begin_airborne()
	unfinished.update_airborne(0.25, 0.0, 0.0, false, false, true)
	var unfinished_result: Dictionary = unfinished.resolve_landing()
	_expect(bool(unfinished_result.get("bailed", false)) and "Unfinished Storm Orbit" == String(unfinished_result.get("reason", "")), "landing before signature commitment completes must bail")
	# A quarter spin and a part flip begun before the signature are replaced
	# by the orbit, so they cannot fail its landing.
	var prespun = TrickControllerScript.new()
	prespun.flow = 1.0
	prespun.begin_airborne()
	prespun.update_airborne(0.25, 1.0, 1.0, false, false, false)
	_expect(absf(prespun.spin_degrees) >= 45.0 and absf(prespun.flip_degrees) >= 70.0, "the setup spins and flips before the signature")
	prespun.update_airborne(0.01, 0.0, 0.0, false, false, true)
	prespun.update_airborne(0.90, 1.0, 1.0, false, false, false)
	var prespun_result: Dictionary = prespun.resolve_landing()
	_expect(bool(prespun_result.get("landed", false)) and String(prespun_result.get("label", "")) == "Storm Orbit", "a completed signature lands whatever was spun before it (%s)" % prespun_result.get("reason", ""))
	# A reset or a recovery clears the named-move note the trick card shows.
	prespun.entry_note = "Forward Loop needs a crest"
	prespun.reset()
	_expect(prespun.entry_note.is_empty(), "a reset clears the last named-move note")
	prespun.entry_note = "Forward Loop needs a crest"
	prespun.clear_active_state()
	_expect(prespun.entry_note.is_empty(), "a recovery clears the last named-move note")

func _test_rail_acquisition_and_resolution() -> void:
	var rail := _make_rail("Harbor Spine", Vector3.ZERO, Vector3(20.0, 0.0, 0.0), 1.25, 1.5)
	rail.position = Vector3(10.0, 2.0, -4.0)
	var tricks = TrickControllerScript.new()
	var grind_starts: Array[String] = []
	var grind_ends: Array[String] = []
	tricks.grind_started.connect(func(label: String) -> void: grind_starts.append(label))
	tricks.grind_ended.connect(func(label: String, _score: int) -> void: grind_ends.append(label))
	var rail_position := Vector3(11.0, 2.55, -3.8)
	var ineligible: Dictionary = tricks.try_begin_grind(rail_position, Vector3(8.0, 0.0, 0.0), [rail], false)
	_expect(not bool(ineligible.get("acquired", false)), "a rail must not acquire an ineligible rider")
	var misaligned: Dictionary = tricks.try_begin_grind(rail_position, Vector3(0.0, 0.0, 8.0), [rail], true)
	_expect(not bool(misaligned.get("acquired", false)), "rail acquisition must reject implausible velocity alignment")
	var distant: Dictionary = tricks.try_begin_grind(Vector3(11.0, 6.0, -4.0), Vector3(8.0, 0.0, 0.0), [rail], true)
	_expect(not bool(distant.get("acquired", false)), "rail acquisition must respect authored snap radius")
	var acquired: Dictionary = tricks.try_begin_grind(rail_position, Vector3(8.0, -1.0, 0.0), [rail], true)
	_expect(bool(acquired.get("acquired", false)), "an aligned rider inside the snap radius must acquire the rail")
	_expect(tricks.grinding, "rail acquisition must enter grinding state")
	_expect(grind_starts == ["Harbor Spine"], "rail start must emit once only at the successful transition")
	_expect(is_equal_approx(Vector3(acquired.get("position", Vector3.ZERO)).y, 2.56), "rail ride height must be applied in world up")
	var riding: Dictionary = tricks.update_grind(0.50, 0.0, false)
	_expect(bool(riding.get("active", false)), "a rider before the endpoint must stay on the rail")
	_expect(tricks.pending_score > 0, "grind time, speed, balance, and multiplier must accumulate pending score")
	var pop: Dictionary = tricks.update_grind(0.01, 0.0, true)
	_expect(bool(pop.get("ended", false)) and String(pop.get("exit_reason", "")) == "pop", "Space must pop cleanly off a rail")
	_expect(not tricks.grinding and int(pop.get("score", 0)) > 0, "a rail pop must bank earned grind score")
	_expect(Vector3(pop.get("velocity", Vector3.ZERO)).y > 0.0, "a rail pop must return an upward impulse")
	_expect(grind_ends == ["Harbor Spine"], "rail end must emit exactly once")

	var endpoint_tricks = TrickControllerScript.new()
	var short_rail := _make_rail("Jetty Line", Vector3.ZERO, Vector3(3.0, 0.0, 0.0), 1.25, 1.0)
	endpoint_tricks.try_begin_grind(Vector3(0.2, 0.55, 0.0), Vector3(6.0, 0.0, 0.0), [short_rail], true)
	var endpoint: Dictionary = endpoint_tricks.update_grind(1.0, 0.0, false)
	_expect(bool(endpoint.get("ended", false)) and String(endpoint.get("exit_reason", "")) == "endpoint", "reaching a rail endpoint must exit cleanly")
	_expect(int(endpoint.get("score", 0)) > 0, "an endpoint exit must bank grind score")

	var balance_tricks = TrickControllerScript.new()
	var long_rail := _make_rail("Breakwater", Vector3.ZERO, Vector3(100.0, 0.0, 0.0), 1.25, 1.0)
	balance_tricks.try_begin_grind(Vector3(0.2, 0.55, 0.0), Vector3(8.0, 0.0, 0.0), [long_rail], true)
	for _step in 15:
		if not balance_tricks.grinding:
			break
		balance_tricks.update_grind(0.10, 1.0, false)
	_expect(not balance_tricks.grinding, "leaving the balance envelope must throw the rider off the rail")
	_expect("bailed" in balance_tricks.last_result, "a balance loss must resolve as a bail")
	_expect(balance_tricks.pending_score == 0, "a balance bail must lose unbanked grind score")
	var interrupted_grind = TrickControllerScript.new()
	interrupted_grind.try_begin_grind(Vector3(0.2, 0.55, 0.0), Vector3(8.0, 0.0, 0.0), [long_rail], true)
	interrupted_grind.update_grind(0.25, 0.0, false)
	interrupted_grind.bail("Wipeout")
	_expect(not interrupted_grind.grinding and interrupted_grind.pending_score == 0, "wipeout bail must clear the rail and lose its pending score")
	_test_rail_is_part_of_the_air(long_rail)


## A rail is part of the air: an air trick carried onto it and the grind stay
## pending through the next air and bank together on a clean water landing;
## an unsafe rotation is saved by the rail rather than bailed; losing the rail
## loses the whole chain.
func _test_rail_is_part_of_the_air(rail: Node3D) -> void:
	var tricks = TrickControllerScript.new()
	var landed: Array[String] = []
	tricks.landed.connect(func(label: String, _score: int, _combo: int, _total: int) -> void: landed.append(label))
	tricks.begin_airborne()
	tricks.update_airborne(0.5, 1.0, 0.0, false, false, false)
	_expect(absf(tricks.spin_degrees) >= 135.0, "the setup spins before the rail")
	while absf(tricks.spin_degrees) < 180.0:
		tricks.update_airborne(0.02, 1.0, 0.0, false, false, false)
	tricks.spin_degrees = 180.0
	tricks.try_begin_grind(Vector3(0.2, 0.55, 0.0), Vector3(8.0, 0.0, 0.0), [rail], true)
	_expect(tricks.grinding and tricks.total_score == 0 and landed.is_empty(), "a spin carried onto a rail stays pending")
	tricks.update_grind(0.5, 0.0, false)
	var exit: Dictionary = tricks.update_grind(0.01, 0.0, true)
	_expect(bool(exit.get("clean", false)) and tricks.total_score == 0, "a clean grind stays pending until the water")
	var at_stake: int = tricks.get_state().pending_score
	_expect(at_stake > int(exit.get("score", 0)) and int(tricks.get_state().chain_count) == 2, "the HUD shows the whole chain at stake")
	tricks.begin_airborne(true, {"source": "rail"})
	# The balance key still held off the rail does not spin the board.
	tricks.update_airborne(0.3, 1.0, 0.0, false, false, false)
	_expect(is_zero_approx(tricks.spin_degrees), "a balance key held off the rail does not spin the board")
	tricks.update_airborne(0.02, 0.0, 0.0, false, false, false)
	tricks.update_airborne(0.1, 1.0, 0.0, false, false, false)
	_expect(tricks.spin_degrees > 0.0, "once released, the key spins again")
	tricks.spin_degrees = 0.0
	var result: Dictionary = tricks.resolve_landing()
	_expect(bool(result.get("landed", false)) and tricks.total_score > 0 and tricks.combo_count == 2, "a clean water landing banks the spin and the grind")
	_expect(landed.size() == 1 and landed[0].contains("+"), "the chain lands as one announcement, not one per element (%s)" % [landed])

	# A grind alone is announced at the rail; banking it is no landed trick,
	# and a grind that earned nothing adds nothing.
	var bare = TrickControllerScript.new()
	var bare_landed := [0]
	bare.landed.connect(func(_label: String, _score: int, _combo: int, _total: int) -> void: bare_landed[0] += 1)
	bare.try_begin_grind(Vector3(0.2, 0.55, 0.0), Vector3(8.0, 0.0, 0.0), [rail], true)
	bare.update_grind(0.0, 0.0, true)
	bare.begin_airborne(true, {"source": "rail"})
	bare.resolve_landing()
	_expect(bare_landed[0] == 0, "a grind with no air trick is not announced as a landed trick")

	# Landing on the rail saves an under-rotated spin: no bail, no score.
	var saved = TrickControllerScript.new()
	var bails := [0]
	saved.bailed.connect(func(_reason: String, _lost: int) -> void: bails[0] += 1)
	saved.combo_count = 3
	saved.begin_airborne()
	saved.spin_degrees = 100.0
	saved.try_begin_grind(Vector3(0.2, 0.55, 0.0), Vector3(8.0, 0.0, 0.0), [rail], true)
	_expect(saved.grinding and bails[0] == 0 and saved.combo_count == 3, "the rail saves an under-rotated spin")
	_expect(saved.entry_note == "Saved on the rail" and int(saved.get_state().chain_count) == 0, "a saved rotation scores nothing")

	# Losing the rail loses the air carried onto it too.
	var lost_chain = TrickControllerScript.new()
	var lost := [0]
	lost_chain.bailed.connect(func(_reason: String, score: int) -> void: lost[0] = score)
	lost_chain.begin_airborne()
	lost_chain.spin_degrees = 180.0
	lost_chain.try_begin_grind(Vector3(0.2, 0.55, 0.0), Vector3(8.0, 0.0, 0.0), [rail], true)
	var carried: int = lost_chain.get_state().pending_score
	for _step in 30:
		if not lost_chain.grinding:
			break
		lost_chain.update_grind(0.10, 1.0, false)
	_expect(not lost_chain.grinding and lost[0] >= carried and carried > 0 and lost_chain.total_score == 0, "losing the rail loses the spin carried onto it")

func _make_rail(label: String, start: Vector3, finish: Vector3, snap_radius: float, multiplier: float) -> Node3D:
	var rail := Node3D.new()
	rail.name = label.replace(" ", "")
	rail.set_meta("rail_label", label)
	rail.set_meta("rail_start", start)
	rail.set_meta("rail_end", finish)
	rail.set_meta("snap_radius", snap_radius)
	rail.set_meta("ride_height", 0.56)
	rail.set_meta("score_multiplier", multiplier)
	root.add_child(rail)
	rail.add_to_group("grind_rail")
	return rail

func _test_wind_surfer_integration() -> void:
	var events := root.get_node_or_null("GameEvents")
	var field := WindField.new()
	field.name = "TrickTestWindField"
	root.add_child(field)
	var surfer := WindSurfer.new()
	surfer.name = "TrickTestWindSurfer"
	surfer.configure(field)
	surfer.position = Vector3(40.0, GameConfig.WATER_LEVEL + WindSurfer.WATER_RIDE_HEIGHT, 20.0)
	root.add_child(surfer)
	await process_frame
	await physics_frame
	_expect(surfer.trick_controller != null, "WindSurfer must compose the deterministic TrickController")
	var body_basis := surfer.global_transform.basis
	var body_velocity := surfer.velocity
	surfer.sim._advance_stance(0.10, Vector3.ZERO, Vector3.ZERO, 0.0)
	_expect(surfer.global_transform.basis.is_equal_approx(body_basis), "idle trick presentation must not rotate the CharacterBody collision basis")
	_expect(surfer.velocity.is_equal_approx(body_velocity), "idle trick presentation must not change physical velocity")

	var visual := surfer.find_child("VisualRig", true, false) as Node3D
	surfer.trick_controller.begin_airborne()
	surfer.trick_controller.update_airborne(0.50, 1.0, 0.5, true, false, false)
	surfer.sim._advance_stance(0.10, Vector3.ZERO, Vector3.ZERO, 0.0)
	_expect(visual != null and (absf(visual.rotation.x) > 0.1 or absf(visual.rotation.y) > 0.1), "aerial rotation must be visible on VisualRig")
	_expect(surfer.global_transform.basis.is_equal_approx(body_basis), "aerial presentation must leave the CharacterBody basis authoritative")
	surfer.reset_to_spawn()
	_expect(visual != null and absf(visual.rotation.x) < 0.001 and absf(visual.rotation.y) < 0.001, "reset must restore VisualRig rotation")
	_expect(not surfer.trick_controller.opportunity_active and not surfer.trick_controller.grinding, "reset must clear aerial and grind state")
	var adapter_rail := _make_rail(
		"Adapter Rail",
		surfer.global_position + Vector3(-1.0, -WindSurfer.WATER_RIDE_HEIGHT, 0.0),
		surfer.global_position + Vector3(8.0, -WindSurfer.WATER_RIDE_HEIGHT, 0.0),
		1.25,
		1.0
	)
	surfer.velocity = Vector3(8.0, -1.0, 0.0)
	surfer.is_airborne = true
	surfer.trick_controller.begin_airborne()
	_expect(surfer.sim._try_attach_to_grind_rail(false), "WindSurfer must acquire a valid authored rail through the metadata adapter")
	_expect(surfer.trick_controller.grinding and not surfer.is_airborne, "the physical player must enter rail-riding state after acquisition")
	var rail_sample := field.sample_at(surfer.global_position, 0.0)
	surfer.sim._update_grinding_state(0.20, 0.0, true, rail_sample, rail_sample.velocity - surfer.velocity)
	_expect(not surfer.trick_controller.grinding and surfer.is_airborne and surfer.velocity.y > 0.0, "the physical rail adapter must pop back into airborne motion")
	adapter_rail.queue_free()
	surfer.reset_to_spawn()

	var telemetry_packets: Array[Dictionary] = []
	var clean_landing_events := [0]
	var trick_bail_events := [0]
	if events != null:
		events.telemetry_updated.connect(func(data: Dictionary) -> void: telemetry_packets.append(data))
		events.landing_scored.connect(func(_label: String, _score: int) -> void: clean_landing_events[0] += 1)
		events.trick_bailed.connect(func(_reason: String, _lost_score: int) -> void: trick_bail_events[0] += 1)
	var sample := field.sample_at(surfer.global_position, 0.0)
	surfer._emit_telemetry(sample, sample.velocity - surfer.velocity)
	_expect(not telemetry_packets.is_empty(), "WindSurfer must continue publishing telemetry")
	if not telemetry_packets.is_empty():
		var packet := telemetry_packets[-1]
		for key in ["trick_score", "trick_pending", "trick_combo", "trick_flow", "trick_label", "grinding", "grind_balance"]:
			_expect(packet.has(key), "trick telemetry must include " + key)

	surfer.boost_charge = 0.92
	surfer.trick_controller.flow = 1.0
	surfer.trick_controller.begin_airborne()
	surfer.trick_controller.update_airborne(0.25, 0.0, 0.0, false, false, true)
	surfer.trick_controller.update_airborne(0.90, 0.0, 0.0, false, false, false)
	surfer.trick_controller.resolve_landing()
	_expect(surfer.boost_charge > 0.92 and surfer.boost_charge <= 1.0, "clean signature reward must replenish boost without exceeding its cap")

	surfer.trick_controller.begin_airborne()
	surfer.trick_controller.update_airborne(0.3, 1.0, 0.0, false, false, false)
	surfer.is_airborne = true
	surfer.sim.landing_air_time = 0.5
	surfer.sim.intentional_air = true
	surfer.velocity = Vector3(8.0, 0.0, 0.0)
	surfer.sim._integrate_vertical(1.0 / GameConfig.PHYSICS_HZ, true, false)
	_expect(not surfer.trick_controller.opportunity_active, "wipeout recovery must clear active trick state")
	_expect(trick_bail_events[0] == 1, "an unsafe trick landing must publish one bail")
	_expect(clean_landing_events[0] == 0, "an unsafe trick landing must not publish conflicting clean-landing feedback")
	surfer.sim._finish_recovery()
	_expect(visual != null and absf(visual.rotation.x) < 0.001 and absf(visual.rotation.y) < 0.001, "recovery must restore VisualRig trick offsets")
	surfer.queue_free()
	field.queue_free()
	await process_frame

func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
