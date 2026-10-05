extends "res://tests/test_case.gd"

## The rider's lean about the feet decides sailing wipeouts: steady overpowering
## only deepens the lean, losing pull suddenly while hanging deep drops the rider
## backward past 80 degrees, a backwinded sail pushes them over, and a strong
## pull while upright catapults them forward.

const SailingDynamicsScript := preload("res://physics/sailing_dynamics.gd")
const DT := 1.0 / 60.0
const REALISTIC := 0.08
const ACCESSIBLE := 0.74

var failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var deep := _reach(26.0, REALISTIC)
	var ride := _settle(deep, 20.0)
	_expect(ride.reason == "", "steady overpowering must not wipe out (%s)" % ride.reason)
	_expect(ride.lean_deg > 45.0 and ride.lean_deg <= 55.01, "steady overpowering hangs the rider far back (%.1f deg)" % ride.lean_deg)

	var snapped := _reach(26.0, REALISTIC)
	_settle(snapped, 6.0)
	snapped.effective_true_wind = Vector3.ZERO
	var drop := _hold(snapped, 3.0)
	_expect(drop.reason == "Fell backward", "losing all pull while hanging deep drops the rider backward (%s)" % drop.reason)

	var eased := _reach(26.0, REALISTIC)
	_settle(eased, 6.0)
	var ramp := _ramp(eased, 26.0, 0.0, 4.0)
	_expect(ramp.reason == "", "easing off over seconds stays upright (%s)" % ramp.reason)
	_expect(ramp.lean_deg < 10.0, "the rider stands back up as pull fades (%.1f deg)" % ramp.lean_deg)

	for assist in [REALISTIC, ACCESSIBLE]:
		var moderate := _reach(18.0, assist)
		var settled := _settle(moderate, 6.0)
		moderate.effective_true_wind = Vector3.ZERO
		var lull := _hold(moderate, 3.0)
		if assist == REALISTIC:
			_expect(lull.reason == "Fell backward", "a realistic rider at %.0f deg falls back when the wind dies (%s)" % [settled.lean_deg, lull.reason])
		else:
			_expect(lull.reason == "" and lull.lean_deg < 10.0, "an accessible rider at %.0f deg recovers when the wind dies (%s, %.1f deg)" % [settled.lean_deg, lull.reason, lull.lean_deg])

	# A failed tack: the wind swings to the sail's side while the sail stays put.
	var backwind := _reach(14.0, REALISTIC)
	_settle(backwind, 6.0)
	backwind.effective_true_wind = Vector3(-14.0, 0.0, 0.0)
	var pushed := _hold(backwind, 3.0)
	_expect(pushed.reason == "Fell backward", "a loaded backwinded sail pushes the rider over backward (%s)" % pushed.reason)

	var upright := _reach(26.0, REALISTIC)
	var yanked := _hold(upright, 2.0)
	_expect(yanked.reason == "Catapulted", "full power hitting an upright rider catapults them (%s)" % yanked.reason)

	var gusted := _reach(12.0, REALISTIC)
	_settle(gusted, 6.0)
	gusted.effective_true_wind = Vector3(16.0, 0.0, 0.0)
	var gust := _hold(gusted, 6.0)
	_expect(gust.reason == "", "a moderate gust from a settled lean is absorbed (%s)" % gust.reason)

	var airborne := _reach(18.0, REALISTIC)
	_settle(airborne, 6.0)
	airborne.on_water = false
	airborne.effective_true_wind = Vector3.ZERO
	var flight := _hold(airborne, 1.0)
	_expect(flight.reason == "" and flight.lean_deg < 10.0, "airborne riders tuck over the board instead of falling (%s, %.1f deg)" % [flight.reason, flight.lean_deg])

	var tacking := _reach(18.0, REALISTIC)
	_settle(tacking, 6.0)
	tacking.sail_rotation_angle_rad = -0.3
	tacking.sail_chord = Vector3.FORWARD.rotated(Vector3.UP, -0.3)
	var output := SailingDynamicsScript.StepOutput.new()
	SailingDynamicsScript.step(tacking, output)
	_expect(output.rider_side == 1.0 and absf(output.rider_lean_rad) < 0.05, "swinging the sail across puts the rider on the new side upright")

	if failures.is_empty():
		print("PASS rider_balance_test: deep steady hang, backward falls on sudden depower and backwind, safe easing, assist strength, catapult, gusts, air and side switch")
		quit(0)
	else:
		for failure in failures:
			push_error(failure)
		quit(1)



## Beam reach with the wind from the rider's side (-X) and the sail trimmed to
## leeward, the way trim sets it in game. The rider starts upright.
func _reach(wind_mps: float, assist: float) -> SailingDynamics.StepInput:
	var input := SailingDynamicsScript.StepInput.new()
	input.delta_seconds = DT
	input.horizontal_velocity = Vector3(0.0, 0.0, -6.0)
	input.board_forward = Vector3.FORWARD
	input.sail_rotation_angle_rad = 0.3
	input.sail_chord = Vector3.FORWARD.rotated(Vector3.UP, 0.3)
	input.on_water = true
	input.stability_assist = assist
	input.effective_true_wind = Vector3(wind_mps, 0.0, 0.0)
	return input


## Builds power over 3 s, as accelerating onto a reach does, then holds it.
func _settle(input: SailingDynamics.StepInput, seconds: float) -> Dictionary:
	var wind := input.effective_true_wind.x
	var building := _ramp(input, 0.0, wind, 3.0)
	if building.reason != "":
		return building
	return _hold(input, maxf(seconds - 3.0, 0.0))


## Steps with fixed board motion, carrying only the rider's balance forward.
func _hold(input: SailingDynamics.StepInput, seconds: float) -> Dictionary:
	return _ramp(input, input.effective_true_wind.x, input.effective_true_wind.x, seconds)


func _ramp(input: SailingDynamics.StepInput, from_wind: float, to_wind: float, seconds: float) -> Dictionary:
	var output := SailingDynamicsScript.StepOutput.new()
	var ticks := int(seconds / DT)
	for tick in ticks:
		if not is_equal_approx(from_wind, to_wind):
			input.effective_true_wind = Vector3(lerpf(from_wind, to_wind, float(tick + 1) / ticks), 0.0, 0.0)
		SailingDynamicsScript.step(input, output)
		input.rider_lean_rad = output.rider_lean_rad
		input.rider_lean_rate_rps = output.rider_lean_rate_rps
		input.rider_side = output.rider_side
		if output.wipeout_requested:
			return {"reason": output.wipeout_reason, "lean_deg": rad_to_deg(output.rider_lean_rad)}
	return {"reason": "", "lean_deg": rad_to_deg(input.rider_lean_rad)}


func _expect(condition: bool, message: String) -> void:
	if not condition:
		failures.append("FAIL rider_balance_test: " + message)
