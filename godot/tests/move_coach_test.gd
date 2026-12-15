extends "res://tests/test_case.gd"

## Named-move prompts: a Forward Loop prompt fires once its entry
## (TrickController's own thresholds, with a ramp ahead) holds, shows once per
## session, retires once the profile records it landed, and EventToast shows
## it only at a clear moment in Freeride with Coaching hints on.

const TestTemp := preload("res://tests/test_temp.gd")
const MoveCoachScript := preload("res://ui/move_coach.gd")
const EventToastScript := preload("res://ui/hud/event_toast.gd")
const PlayerProfileScript := preload("res://core/player_profile.gd")
const InputBindingsScript := preload("res://core/input_bindings.gd")

const STEP := 0.1

var _failures: Array[String] = []
var _save_path := TestTemp.path("windfall-move-coach-profile-%d.json") % OS.get_process_id()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_cleanup()
	_test_ramp_ahead()
	_test_trigger_and_once_per_session()
	_test_retirement()
	_test_toast_waits_for_a_clear_moment()
	await _test_live_rider_facts()
	_cleanup()
	if _failures.is_empty():
		print("PASS move_coach_test: a Forward Loop prompt triggers on its entry, shows once per session, retires once landed and waits for a clear moment")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


## Facts of a rider sailing at `speed` on the water toward a ramp, on a
## planing beam reach with flat water underfoot.
func _facts(speed: float, kicker_ahead := "ramp") -> Dictionary:
	return {
		"on_water": true,
		"speed_mps": speed,
		"planing": 1.0,
		"wind_off_bow_degrees": 90.0,
		"downwind_spin": 1.0,
		"kicker": false,
		"kicker_ahead": kicker_ahead,
	}


## Advances `coach` for `seconds` and returns every move it prompted.
func _ride(coach: MoveCoach, facts: Dictionary, seconds: float, landed: Array = [], can_show := true) -> Array[String]:
	var prompted: Array[String] = []
	for frame in int(round(seconds / STEP)):
		var label := coach.advance(facts, STEP, landed, can_show)
		if not label.is_empty():
			prompted.append(label)
	return prompted


func _test_ramp_ahead() -> void:
	var ramp := StaticBody3D.new()
	ramp.add_to_group("course_ramp")
	ramp.position = Vector3(0.0, 0.55, 0.0)
	ramp.rotation = Vector3(deg_to_rad(-9.5), 0.0, 0.0)
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(9.5, 0.7, 13.0)
	collision.shape = box
	ramp.add_child(collision)
	root.add_child(ramp)
	var ramps: Array = [ramp]
	# The box rises toward local +Z, so its foot is at z = -6.5.
	_expect(MoveCoachScript.kicker_ahead(Vector3(0.0, 0.0, -22.0), Vector3(0.0, 0.0, 10.0), ramps, null, 0.0) == "ramp", "a ramp 15 m ahead at 10 m/s is a kicker ahead")
	_expect(MoveCoachScript.kicker_ahead(Vector3(0.0, 0.0, -22.0), Vector3(0.0, 0.0, -10.0), ramps, null, 0.0).is_empty(), "a ramp behind is not ahead")
	_expect(MoveCoachScript.kicker_ahead(Vector3(9.0, 0.0, -22.0), Vector3(0.0, 0.0, 10.0), ramps, null, 0.0).is_empty(), "a ramp off to the side is not ahead")
	_expect(MoveCoachScript.kicker_ahead(Vector3(0.0, 0.0, 30.0), Vector3(0.0, 0.0, -10.0), ramps, null, 0.0).is_empty(), "the ramp's high end, approached head on, is no kicker")
	_expect(MoveCoachScript.kicker_ahead(Vector3(0.0, 0.0, -9.0), Vector3(0.0, 0.0, 10.0), ramps, null, 0.0).is_empty(), "a ramp too close to act on is not prompted")
	ramp.free()


func _test_trigger_and_once_per_session() -> void:
	var fast := _facts(TrickController.LOOP_SPEED_MPS + 1.0)
	_expect("Forward Loop" not in _ride(MoveCoachScript.new(), _facts(TrickController.LOOP_SPEED_MPS - 0.5), 60.0), "below TrickController.LOOP_SPEED_MPS there is no Forward Loop prompt")
	_expect("Forward Loop" not in _ride(MoveCoachScript.new(), _facts(TrickController.LOOP_SPEED_MPS + 1.0, ""), 60.0), "without a ramp or rising face ahead there is no Forward Loop prompt")
	var airborne := fast.duplicate()
	airborne.on_water = false
	_expect(_ride(MoveCoachScript.new(), airborne, 60.0).is_empty(), "nothing prompts off the water")
	var coach := MoveCoachScript.new()
	_expect(_ride(coach, fast, 30.0, [], false).is_empty(), "no prompt while the moment is not clear")
	_expect(coach.advance(fast, STEP, [], true) == "Forward Loop", "the Forward Loop prompts as soon as the moment clears, its entry already held")
	var fresh := MoveCoachScript.new()
	var first := _ride(fresh, fast, MoveCoachScript.ENTRY_HOLD_SECONDS - 0.15)
	_expect(first.is_empty(), "an entry held briefly prompts nothing yet")
	var later := _ride(fresh, fast, 120.0)
	_expect(not later.is_empty() and later[0] == "Forward Loop", "the Forward Loop prompts first once its entry holds (%s)" % [later])
	_expect(later.count("Forward Loop") == 1, "the Forward Loop prompts once per session (%s)" % [later])
	_expect("Double Forward Loop" not in later, "the Double Forward Loop waits until a Forward Loop is landed")


func _test_retirement() -> void:
	# A profile saved before move prompts has no landed moves and still loads.
	var old_file := FileAccess.open(_save_path, FileAccess.WRITE)
	old_file.store_string(JSON.stringify({"schema_version": 1, "records": {"freestyle_high_score": 640}, "settings": {"art_style": 1}}))
	old_file.close()
	var store := PlayerProfileScript.new(_save_path, false)
	_expect(store.load(), "a profile saved before move prompts loads")
	_expect((store.snapshot().records.landed_moves as Array).is_empty() and int(store.snapshot().records.freestyle_high_score) == 640, "it keeps its records and has landed no moves yet")
	_expect(bool(store.snapshot().settings.coaching_hints), "coaching hints default on for an older profile")
	_expect(store.observe_landed_trick("West Launch Crest + Forward Loop + Sail Grab"), "landing a Forward Loop in a chain records it")
	_expect(not store.observe_landed_trick("Forward Loop"), "a move already landed records nothing new")
	_expect(not store.observe_landed_trick("360° Flip"), "a plain rotation is no named move")
	_expect(store.snapshot().records.landed_moves == ["Forward Loop"], "only the named move is recorded")
	_expect(store.save(), "the profile saves")
	var reloaded := PlayerProfileScript.new(_save_path, false)
	_expect(reloaded.load(), "the profile reloads")
	var landed: Array = reloaded.snapshot().records.landed_moves
	_expect(landed == ["Forward Loop"], "the landed move survives a save and reload")
	# A later session reads the landed moves from the profile.
	var next_session := _ride(MoveCoachScript.new(), _facts(TrickController.LOOP_SPEED_MPS + 1.0), 120.0, landed)
	_expect("Forward Loop" not in next_session, "a landed Forward Loop never prompts again (%s)" % [next_session])
	_expect(not next_session.is_empty() and next_session[0] == "Double Forward Loop", "the Double Forward Loop takes its place once a Forward Loop is landed (%s)" % [next_session])


func _test_toast_waits_for_a_clear_moment() -> void:
	var toast := EventToastScript.new()
	root.add_child(toast)
	toast.set_process(false)
	var label := toast.find_child("EventToastLabel", true, false) as Label
	var facts := _facts(TrickController.LOOP_SPEED_MPS + 1.0)
	toast.set_move_prompt_sources(func() -> Dictionary: return facts, func() -> Array: return [])
	toast.refresh_prompts("keyboard_mouse")
	toast.apply_settings({"coaching_hints": true})
	toast.set_activity_context("freeride", "play", true)
	_step(toast, 5.0)
	_expect(label.text.is_empty(), "no prompt during the first ride")
	toast.set_activity_context("daily-circuit", "play", false)
	_step(toast, 5.0)
	_expect(label.text.is_empty(), "no prompt outside Freeride")
	toast.set_activity_context("freeride", "countdown", false)
	_step(toast, 5.0)
	_expect(label.text.is_empty(), "no prompt outside the play phase")
	toast.set_activity_context("freeride", "play", false)
	toast.apply_settings({"coaching_hints": false})
	toast.show_telemetry({"planing_factor": 0.1, "speed_mps": 3.0, "true_wind_mps": 6.0})
	_step(toast, EventToastScript.PUMP_HINT_DELAY_SECONDS + 2.0)
	_expect(label.text.is_empty(), "Coaching hints off silences the pumping hint and the move prompts")
	toast.show_telemetry({})
	toast.apply_settings({"coaching_hints": true})
	toast.show_message("GATE 1 / 7", 3.0, Color.WHITE)
	_step(toast, 2.0)
	_expect(label.text == "GATE 1 / 7", "a prompt waits while another toast shows")
	_step(toast, 3.0)
	var key := InputBindingsScript.primary_prompt(&"sail_in", "keyboard_mouse", "S")
	_expect(label.text.begins_with("FORWARD LOOP") and ("HOLD %s TO ROLL FORWARD" % key) in label.text and "RAMP AHEAD" in label.text, "once the toast clears, the prompt names the Forward Loop and its bound key (%s)" % label.text)
	toast.free()


## A live rider's facts carry the pop's takeoff facts and the water state.
func _test_live_rider_facts() -> void:
	var field := WindField.new()
	root.add_child(field)
	var surfer := WindSurfer.new()
	surfer.reads_local_input = false
	surfer.configure(field)
	surfer.position = Vector3(40.0, GameConfig.WATER_LEVEL + WindSurfer.WATER_RIDE_HEIGHT, 20.0)
	root.add_child(surfer)
	await physics_frame
	await physics_frame
	surfer.velocity = Vector3.ZERO
	var facts := MoveCoachScript.rider_facts(surfer)
	_expect(facts.has("speed_mps") and facts.has("wind_off_bow_degrees") and str(facts.get("source", "")) == "pop", "a live rider's facts are its pop's takeoff facts (%s)" % [facts])
	_expect(bool(facts.get("on_water", false)) and str(facts.get("kicker_ahead", "?")).is_empty(), "a rider at rest is on the water with no kicker ahead (%s)" % [facts])
	surfer.is_airborne = true
	_expect(not bool(MoveCoachScript.rider_facts(surfer).on_water), "an airborne rider is not on the water")
	surfer.queue_free()
	field.queue_free()
	await process_frame


# Runs the toast's frame update by hand for `seconds`.
func _step(toast: Node, seconds: float) -> void:
	for frame in int(round(seconds / STEP)):
		toast._process(STEP)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL move_coach_test: " + message)


func _cleanup() -> void:
	for suffix in ["", ".tmp", ".bak", ".rejected"]:
		if FileAccess.file_exists(_save_path + suffix):
			DirAccess.remove_absolute(_save_path + suffix)
