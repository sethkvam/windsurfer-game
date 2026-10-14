extends "res://tests/test_case.gd"

## The hydrofoil board flies in light wind: the wing lifts the hull clear of
## the water, ride height is the rider's to hold (with realism assists), and
## climbing too high breaches the wing and crashes the board.

const RiderSimScript := preload("res://player/rider_sim.gd")
const RiderIntentScript := preload("res://player/rider_intent.gd")
const DT := 1.0 / 60.0

var _failures: Array[String] = []
var _summary: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_flies_in_light_wind()
	_test_assists_hold_height()
	_test_breach_crashes()
	_test_presentation()
	if _failures.is_empty():
		print("PASS foil_test: %s" % "; ".join(_summary))
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


## In 6 m/s no hull planes, but the foil flies and leaves the other boards
## behind; a hull board never leaves the water.
func _test_flies_in_light_wind() -> void:
	var foil := _run_board(BoardTypes.FOIL, 6.0, 1, Callable())
	var slalom := _run_board(BoardTypes.SLALOM, 6.0, 1, Callable())
	var freeride := _run_board(BoardTypes.FREERIDE, 6.0, 1, Callable())
	_summary.append("6 m/s: foil %.1f m/s flying %.0f%% at %.2f m, slalom %.1f, freeride %.1f" % [foil.speed, foil.flying * 100.0, foil.height, slalom.speed, freeride.speed])
	_expect(foil.flying > 0.9 and foil.speed > slalom.speed * 1.1 and foil.speed > freeride.speed * 1.2, "in 6 m/s the foil flies and outpaces the hull boards (%s)" % _summary.back())
	_expect(is_zero_approx(freeride.flying), "a hull board never flies")


## Accessible holds the cruising height on its own; Simulation leaves it to
## the rider, who flies far less of the time without using their feet.
func _test_assists_hold_height() -> void:
	var assisted := _run_board(BoardTypes.FOIL, 9.0, 0, Callable())
	var unaided := _run_board(BoardTypes.FOIL, 9.0, 2, Callable())
	_summary.append("9 m/s: Accessible flies %.0f%% (%d breaches), Simulation hands-off %.0f%% (%d breaches)" % [assisted.flying * 100.0, assisted.breaches, unaided.flying * 100.0, unaided.breaches])
	_expect(assisted.flying > 0.95 and assisted.breaches == 0 and absf(assisted.height - Hydrofoil.CRUISE_HEIGHT_M) < 0.08, "Accessible holds the cruising height (%s)" % _summary.back())
	_expect(unaided.flying < assisted.flying - 0.2, "Simulation leaves the height to the rider (%s)" % _summary.back())


## Holding the nose up climbs past the breach height; the ventilated wing drops
## the board onto its hull at speed and the rider crashes.
func _test_breach_crashes() -> void:
	var run := _run_board(BoardTypes.FOIL, 9.0, 1, func(tick: int, intent: RiderIntentScript) -> void:
		intent.grab_left = tick >= 600)
	_expect(run.breaches > 0 and run.crashes > 0, "climbing too high breaches the wing and crashes (%d breaches, %d crashes)" % [run.breaches, run.crashes])


func _test_presentation() -> void:
	var visual := RiderPresentation.new()
	root.add_child(visual)
	visual.set_board_type(BoardTypes.FOIL)
	var assembly := visual.find_child("FoilAssembly", true, false) as Node3D
	var fin := visual.find_child("BoardFin", true, false) as Node3D
	_expect(assembly != null and assembly.visible and (fin == null or not fin.visible), "a foil board shows its foil in place of the fin")
	visual.set_board_type(BoardTypes.FREERIDE)
	_expect(not assembly.visible and (fin == null or fin.visible), "a hull board hides the foil and shows its fin")
	visual.queue_free()


func _run_board(board: int, wind: float, realism: int, script: Callable) -> Dictionary:
	var field := WindField.new()
	field.base_speed_mps = wind
	field.prevailing_direction = Vector3.RIGHT
	field.gust_delta_mps = wind * 0.2
	field.gust_period_seconds = 8.5
	field.turbulence_limit_mps = 1.0
	field.waves.set_sea_state(1, 1200.0, true)
	field.simulation_time_seconds = 1200.0
	var sim := RiderSimScript.new()
	sim.wind_field = field
	sim.board_type = board
	sim.tuning = RiderSimScript.tuning_for_realism(realism)
	sim.spawn_transform = Transform3D(Basis.IDENTITY, Vector3(40.0, 0.0, 30.0))
	sim.reset_to_spawn()
	var result := {"speed": 0.0, "flying": 0.0, "height": 0.0, "breaches": 0, "crashes": 0}
	sim.event_emitted.connect(func(event_name: StringName, arguments: Array) -> void:
		if event_name == &"foil_breached":
			result.breaches += 1
		elif event_name == &"wipeout_started" and str(arguments[0]) == "Breached the foil":
			result.crashes += 1)
	var intent := RiderIntentScript.new()
	var ticks := 2400
	var tail := 1200
	var flying_ticks := 0
	for tick in ticks:
		var yaw: float = sim.body.global_transform.basis.get_euler().y
		intent.clear()
		intent.steer = clampf(wrapf(yaw, -PI, PI) * 1.5, -1.0, 1.0)
		if script.is_valid():
			script.call(tick, intent)
		field.simulation_time_seconds += DT
		sim.step(DT, intent)
		if tick >= ticks - tail:
			var velocity: Vector3 = sim.body.velocity
			result.speed += Vector2(velocity.x, velocity.z).length() / tail
			if sim.foil.is_flying():
				flying_ticks += 1
				result.height += sim.foil.height
	result.flying = float(flying_ticks) / tail
	result.height = result.height / maxf(flying_ticks, 1.0)
	field.free()
	return result


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
