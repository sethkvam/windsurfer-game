extends "res://tests/test_case.gd"

## The trim target has one source: trim assistance steers to
## `RiderSim.trim_target_rad`, telemetry publishes it, and the HUD's trim bar
## centres its band on it. `SailTrim.classify` is the one judgement the bar's
## label and the sail's telltales both show.

const RiderSimScript := preload("res://player/rider_sim.gd")
const RiderIntentScript := preload("res://player/rider_intent.gd")
const SailingDynamicsScript := preload("res://physics/sailing_dynamics.gd")
const ManeuverSequenceScript := preload("res://physics/maneuver_sequence.gd")
const TelemetryPanel := preload("res://ui/hud/sailing_telemetry_panel.gd")
const InputBindingsScript := preload("res://core/input_bindings.gd")
const DT := 1.0 / 60.0

var failures: Array[String] = []
var last_telemetry: Dictionary = {}
var _listening := false
var summary := ""

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var beam := _assisted_reach(0.0)
	var broad := _assisted_reach(-40.0)
	_expect(broad > beam + deg_to_rad(5.0), "bearing away moves the trim target outward (beam %.1f°, broad %.1f°)" % [rad_to_deg(beam), rad_to_deg(broad)])
	summary = "beam %.0f° and broad %.0f° targets" % [rad_to_deg(beam), rad_to_deg(broad)]
	_test_manual_trim_states()
	_test_neutral_states()
	await _test_published_trim()
	await _test_trim_bar()
	if failures.is_empty():
		print("PASS sail_trim_test: the assist steers to the published target (%s), the band follows the sim's stall and luff, neutral states, telltales and the HUD bar agree" % summary)
		quit(0)
	else:
		for failure in failures:
			push_error("FAIL sail_trim_test: " + failure)
		quit(1)

func _make_field(wind_mps := 10.0) -> WindField:
	var field := WindField.new()
	field.base_speed_mps = wind_mps
	field.prevailing_direction = Vector3.RIGHT
	field.gust_delta_mps = 0.0
	field.turbulence_limit_mps = 0.0
	field.waves.set_sea_state(0, 1200.0, true)
	field.waves.set_wind_direction(Vector3.RIGHT, 1200.0, true)
	field.simulation_time_seconds = 1200.0
	return field

## Wind blows toward +X and heading 0 faces -Z: a beam reach. Negative
## headings bear away.
func _make_sim(field: WindField, heading_degrees: float, realism: int) -> RiderSimScript:
	var sim := RiderSimScript.new()
	sim.wind_field = field
	sim.kit = Kit.new(BoardTypes.DEFAULT_BOARD, Kit.DEFAULT_SAIL_SIZE, realism)
	sim.spawn_transform = Transform3D(Basis(Vector3.UP, deg_to_rad(heading_degrees)), Vector3(40.0, 0.0, 30.0))
	sim.reset_to_spawn()
	return sim

func _hold_heading(sim: RiderSimScript, intent: RiderIntentScript, heading_degrees: float) -> void:
	var yaw: float = sim.body.global_transform.basis.get_euler().y
	intent.steer = clampf(-wrapf(deg_to_rad(heading_degrees) - yaw, -PI, PI) * 1.5, -1.0, 1.0)

# The apparent wind a sim's next step will trim to.
func _apparent(sim: RiderSimScript, field: WindField) -> Vector3:
	var sample := field.sample_at(sim.body.global_transform.origin, field.simulation_time_seconds, sim.get_instance_id())
	return SailingDynamicsScript.resolve_true_wind(sample) - sim.body.velocity

func _forward(sim: RiderSimScript) -> Vector3:
	return -sim.body.global_transform.basis.z.normalized()

## Sails an Accessible rider on a held heading. Every tick the assist must
## move the sheet toward exactly the target the shared function gives, and
## once settled it holds the sheet inside the band. Returns the settled target.
func _assisted_reach(heading_degrees: float) -> float:
	var field := _make_field()
	var sim := _make_sim(field, heading_degrees, Kit.Realism.ACCESSIBLE)
	var weight := 1.0 - exp(-float(sim.tuning.auto_trim) * 2.4 * DT)
	var intent := RiderIntentScript.new()
	var mismatches := 0
	for tick in 900:
		intent.clear()
		_hold_heading(sim, intent, heading_degrees)
		field.simulation_time_seconds += DT
		var expected := lerpf(sim.sail_sheet_angle, RiderSimScript.trim_target_rad(_apparent(sim, field), _forward(sim)), weight)
		sim.step(DT, intent)
		if sim.sail_sheet_angle != expected:
			mismatches += 1
	_expect(mismatches == 0, "at %.0f° the assist steers to the shared trim target on every tick (%d of 900 differed)" % [heading_degrees, mismatches])
	var apparent: Vector3 = sim.sailing_output.apparent_wind
	var target := RiderSimScript.trim_target_rad(apparent, _forward(sim))
	_expect(absf(sim.sail_sheet_angle - target) < SailTrim.BAND_HALF_WIDTH_RAD, "at %.0f° Accessible assistance holds the sheet inside the band (sheet %.1f°, target %.1f°)" % [heading_degrees, rad_to_deg(sim.sail_sheet_angle), rad_to_deg(target)])
	_expect(sim.trim_state(apparent) == SailTrim.State.IN_TRIM and not sim.sailing_output.stalled, "at %.0f° an assisted reach reads in trim with attached flow" % heading_degrees)
	_expect(target > RiderSimScript.MIN_SHEET_RAD and target < RiderSimScript.MAX_SHEET_RAD, "at %.0f° the target lies inside the sheet's range (%.1f°)" % [heading_degrees, rad_to_deg(target)])
	field.free()
	return target

## With no assistance the band is where the sim keeps its flow attached:
## sheeting in past it stalls the sail and easing out past it luffs it.
func _test_manual_trim_states() -> void:
	var field := _make_field()
	var sim := _make_sim(field, 0.0, Kit.Realism.SIMULATION)
	var intent := RiderIntentScript.new()
	var ride := func(ticks: int, sail: float) -> void:
		for tick in ticks:
			intent.clear()
			_hold_heading(sim, intent, 0.0)
			intent.sail = sail
			field.simulation_time_seconds += DT
			sim.step(DT, intent)
	ride.call(300, -1.0)
	var apparent: Vector3 = sim.sailing_output.apparent_wind
	_expect(sim.trim_state(apparent) == SailTrim.State.STALLED and sim.sailing_output.stalled, "a sail sheeted in past the band reads stalled, as the sim's stall flag says (sheet %.0f°, target %.0f°)" % [rad_to_deg(sim.sail_sheet_angle), rad_to_deg(RiderSimScript.trim_target_rad(apparent, _forward(sim)))])
	ride.call(300, 1.0)
	apparent = sim.sailing_output.apparent_wind
	_expect(sim.trim_state(apparent) == SailTrim.State.LUFFING and sim.sailing_output.angle_of_attack_rad < SailTrim.LUFF_ANGLE_RAD, "a sail eased past the band reads luffing, as the sim's angle of attack says (%.1f°)" % rad_to_deg(sim.sailing_output.angle_of_attack_rad))
	# The band's sheeted-in edge is the sim's stall angle, in every realism mode.
	var edge := SailTrim.ATTACHED_ANGLE_RAD + SailTrim.BAND_HALF_WIDTH_RAD
	var output := SailingDynamicsScript.StepOutput.new()
	for offset in [-0.01, 0.01]:
		SailingDynamicsScript._calculate_aerodynamics(Vector3(10.0, 0.0, 0.0), Vector3(10.0, 0.0, 0.0), Vector3.FORWARD, Vector3.LEFT.rotated(Vector3.UP, edge + offset), 0.0, 6.2, 1.0, output)
		_expect(output.stalled == (offset > 0.0), "the band's sheeted-in edge sits on the sim's stall angle (%.2f° of attack stalled: %s)" % [rad_to_deg(output.angle_of_attack_rad), output.stalled])
	field.free()

## Trim cannot be judged in calm air, in the air, through a change of sides or
## during Recovery.
func _test_neutral_states() -> void:
	var calm_field := _make_field(0.0)
	var calm := _make_sim(calm_field, 0.0, Kit.Realism.BALANCED)
	_ride(calm, calm_field, 60)
	_expect(calm.trim_state(calm.sailing_output.apparent_wind) == SailTrim.State.NEUTRAL, "calm air reads neutral")
	calm_field.free()
	var field := _make_field()
	var sim := _make_sim(field, 0.0, Kit.Realism.BALANCED)
	_ride(sim, field, 480)
	_expect(sim.trim_state(sim.sailing_output.apparent_wind) != SailTrim.State.NEUTRAL, "a settled reach is judged")
	var intent := RiderIntentScript.new()
	var seen := {"air": false, "air_judged": false, "turn": false, "turn_judged": false}
	for tick in 900:
		intent.clear()
		intent.jump = tick == 0
		# After the jump lands, pivot through the wind.
		if tick >= 120:
			intent.steer = 1.0
		field.simulation_time_seconds += DT
		sim.step(DT, intent)
		var judged := sim.trim_state(sim.sailing_output.apparent_wind) != SailTrim.State.NEUTRAL
		if sim.is_airborne:
			seen.air = true
			seen.air_judged = seen.air_judged or judged
		elif sim.sequence.phase != ManeuverSequenceScript.Phase.SAILING:
			seen.turn = true
			seen.turn_judged = seen.turn_judged or judged
	_expect(seen.air and not seen.air_judged, "a rider in the air reads neutral (%s)" % [seen])
	_expect(seen.turn and not seen.turn_judged, "a change of sides reads neutral (%s)" % [seen])
	sim.begin_wipeout(Vector3(10.0, 0.0, 0.0), 420.0)
	_ride(sim, field, 30)
	_expect(sim.is_wiped_out and sim.trim_state(Vector3(10.0, 0.0, 0.0)) == SailTrim.State.NEUTRAL, "Recovery reads neutral")
	field.free()

func _ride(sim: RiderSimScript, field: WindField, ticks: int) -> void:
	var intent := RiderIntentScript.new()
	for tick in ticks:
		intent.clear()
		field.simulation_time_seconds += DT
		sim.step(DT, intent)

## The local rider publishes the assist's target and one trim state, and its
## telltales show that same state. A rider the camera does not follow carries
## no telltales.
func _test_published_trim() -> void:
	var events := root.get_node("GameEvents")
	events.telemetry_updated.connect(_on_telemetry)
	var field := _make_field()
	root.add_child(field)
	var surfer := WindSurfer.new()
	surfer.configure(field)
	surfer.position = Vector3(40.0, 0.0, 30.0)
	root.add_child(surfer)
	# A scripted rider on its own field, so neither sails in the other's wind shadow.
	var other_field := _make_field()
	root.add_child(other_field)
	var other := WindSurfer.new()
	other.configure(other_field)
	other.reads_local_input = false
	other.position = Vector3(-60.0, 0.0, 30.0)
	root.add_child(other)
	await process_frame
	var agreed := true
	var states := {}
	for tick in 540:
		# Sheet hard in, then ease right out, so every judged state is published.
		Input.action_release("sail_in")
		Input.action_release("sail_out")
		if tick >= 120 and tick < 300:
			Input.action_press("sail_in")
		elif tick >= 300:
			Input.action_press("sail_out")
		field.simulation_time_seconds += DT
		other_field.simulation_time_seconds += DT
		last_telemetry = {}
		_listening = true
		surfer._physics_process(DT)
		_listening = false
		other._physics_process(DT)
		if last_telemetry.is_empty():
			continue
		var state := SailTrim.state_from_name(str(last_telemetry.sail_trim_state))
		states[state] = true
		agreed = agreed and surfer.presentation.telltales != null and surfer.presentation.telltales.state == state
		var forward := -surfer.global_transform.basis.z.normalized()
		var target := rad_to_deg(RiderSimScript.trim_target_rad(last_telemetry.apparent_wind_vector, forward))
		agreed = agreed and is_equal_approx(float(last_telemetry.sail_trim_target_degrees), target)
	Input.action_release("sail_in")
	Input.action_release("sail_out")
	events.telemetry_updated.disconnect(_on_telemetry)
	_expect(agreed, "the telltales show the published trim state and telemetry carries the assist's target on every observation")
	_expect(states.has(SailTrim.State.STALLED) and states.has(SailTrim.State.LUFFING), "sheeting in and easing out publish stalled and luffing (%s)" % [states.keys()])
	_expect(other.presentation.telltales == null, "a rider the camera does not follow carries no telltales")
	surfer.queue_free()
	other.queue_free()
	field.queue_free()
	other_field.queue_free()
	await process_frame

func _on_telemetry(data: Dictionary) -> void:
	# Both riders publish; only the local rider's observations are compared.
	if _listening:
		last_telemetry = data

## The HUD bar: the marker follows the sheet, the band is centred on the
## published target and hidden when trim is neutral, and the label reads
## IN TRIM or names the correction with the active device's binding.
func _test_trim_bar() -> void:
	var panel := TelemetryPanel.new()
	root.add_child(panel)
	await process_frame
	var label := panel.values["trim"] as Label
	var bar := panel.trim_bar
	var observe := func(sheet_degrees: float, target_degrees: float, state: int) -> void:
		panel.show_telemetry({
			"sail_trim": inverse_lerp(RiderSimScript.MIN_SHEET_RAD, RiderSimScript.MAX_SHEET_RAD, deg_to_rad(sheet_degrees)),
			"sail_trim_degrees": sheet_degrees,
			"sail_trim_target_degrees": target_degrees,
			"sail_trim_state": SailTrim.STATE_NAMES[state],
		})
	observe.call(41.0, 40.0, SailTrim.State.IN_TRIM)
	var span := bar.band_span()
	_expect(label.text == "IN TRIM" and bar.band_visible and bar.marker > span.x and bar.marker < span.y, "in trim the label reads IN TRIM with the marker inside the band (%s, marker %.2f, band %s)" % [label.text, bar.marker, span])
	_expect(is_equal_approx((span.x + span.y) * 0.5, inverse_lerp(9.0, 76.0, 40.0)), "the band is centred on the published target")
	observe.call(41.0, 62.0, SailTrim.State.STALLED)
	_expect(bar.band_span().x > span.x and bar.marker < bar.band_span().x, "bearing away moves the band outward, leaving the marker sheeted in of it")
	_expect(label.text == "SAIL OUT · %s" % InputBindingsScript.primary_prompt("sail_out", "keyboard_mouse", "?"), "sheeted in of the band the label names sail out with its key (%s)" % label.text)
	observe.call(70.0, 40.0, SailTrim.State.LUFFING)
	_expect(label.text == "SAIL IN · %s" % InputBindingsScript.primary_prompt("sail_in", "keyboard_mouse", "?") and bar.marker > bar.band_span().y, "eased out of the band the label names sail in with its key (%s)" % label.text)
	var keyboard_width := panel.get_combined_minimum_size().x
	panel.refresh_prompts("controller")
	var pad_prompt := InputBindingsScript.primary_prompt("sail_in", "controller", "?")
	_expect(pad_prompt != "?" and label.text == "SAIL IN · %s" % pad_prompt, "a controller shows its own binding (%s)" % label.text)
	_expect(is_equal_approx(panel.get_combined_minimum_size().x, keyboard_width), "the longer controller prompt does not widen the panel (%.0f vs %.0f px)" % [panel.get_combined_minimum_size().x, keyboard_width])
	observe.call(40.0, 40.0, SailTrim.State.NEUTRAL)
	_expect(not bar.band_visible and label.text == "—", "a neutral state hides the band and the label (%s)" % label.text)
	# An observation with no trim state (an older publisher) is neutral too.
	panel.show_telemetry({"sail_trim": 0.5})
	_expect(not bar.band_visible, "telemetry without a trim state draws no band")
	var tall := bar.custom_minimum_size.y
	panel.apply_settings({"high_readability": false})
	_expect(bar.custom_minimum_size.y < tall, "high readability draws a taller bar")
	panel.queue_free()
	await process_frame

func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)
