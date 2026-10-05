extends "res://tests/test_case.gd"
const Waves := preload("res://physics/wave_surface.gd")
const Contact := preload("res://physics/board_contact.gd")
class SlopingWater:
	extends RefCounted
	func sample_at(position: Vector3, _time: float) -> Dictionary:
		return {"height": 0.1 * position.x + 0.05 * position.z, "normal": Vector3(-0.1, 1.0, -0.05).normalized(), "velocity": Vector3.ZERO, "gradient": Vector2(0.1, 0.05)}

var failures := 0
func check(value: bool, label: String) -> void:
	if not value:
		failures += 1
		push_error(label)
func _initialize() -> void:
	call_deferred("run")
func run() -> void:
	var waves := Waves.new()
	for t in [0.0, 100.0, 3600.0]:
		var flat: Dictionary = waves.sample_at(Vector3(43, 9, -31), t)
		check(flat.height == GameConfig.WATER_LEVEL and flat.normal == Vector3.UP and flat.velocity == Vector3.ZERO, "exact flat output")
	waves.set_condition(true, 0.0, true)
	var p := Vector3(2.5, 0, 7.0)
	var a: Dictionary = waves.sample_at(p, 10.0)
	check(a == waves.sample_at(p, 10.0), "deterministic")
	var e := 0.001
	var dh: float = (waves.sample_at(p, 10.0 + e).height - waves.sample_at(p, 10.0 - e).height) / (2.0 * e)
	check(absf(dh - a.elevation_rate) < 0.0001, "analytic surface elevation rate")
	check(absf(a.velocity.y - a.elevation_rate - Vector2(a.velocity.x, a.velocity.z).dot(a.gradient)) < 0.0001, "fluid velocity satisfies moving surface boundary")
	var dx: float = (waves.sample_at(p + Vector3.RIGHT * e, 10.0).height - waves.sample_at(p - Vector3.RIGHT * e, 10.0).height) / (2.0 * e)
	check(absf(dx - a.gradient.x) < 0.0001, "analytic normal")
	waves.set_condition(false, 10.0)
	check(waves.sample_at(p, 10.0) == a, "transition begins without jump")
	check(waves.sample_at(p, 12.0).height == GameConfig.WATER_LEVEL, "transition ends exactly flat")
	waves.set_condition(true, 20.0)
	var transitioning: Dictionary = waves.sample_at(p, 20.7)
	waves.set_condition(false, 20.7)
	var interrupted: Dictionary = waves.sample_at(p, 20.7)
	check(is_equal_approx(transitioning.height, interrupted.height) and Vector3(transitioning.velocity).is_equal_approx(interrupted.velocity), "interrupted transition preserves height and surface velocity")
	waves.set_condition(false, 0.0, true)
	var contact := Contact.new()
	var pos := Vector3(0, 0.14, 0)
	var velocity := Vector3.ZERO
	var peak_late := 0.0
	for tick in 1200:
		contact.sample(waves, 12.0 + tick / 60.0, Transform3D(Basis.IDENTITY, pos), velocity, 0.0, 0.0, 0.045)
		velocity.y += contact.acceleration / 60.0
		pos += velocity / 60.0
		contact.advance(1.0 / 60.0)
		if tick > 600:
			peak_late = maxf(peak_late, absf(pos.y - 0.045))
	check(peak_late < 0.00001, "resting buoyancy converges without flat spring")
	waves.set_condition(true, 0, true)
	var max_error := 0.0
	for tick in 18000:
		var time := tick / 60.0
		contact.sample(waves, time, Transform3D(Basis.IDENTITY, pos), velocity, 0.0, 0.0, 0.045)
		velocity.y += contact.acceleration / 60.0
		pos += velocity / 60.0
		contact.advance(1.0 / 60.0)
		max_error = maxf(max_error, absf(pos.y - waves.sample_at(pos, time).height))
	check(max_error < 0.18 and absf(contact.pitch) < 0.3, "five minutes bounded chop")
	contact.reset()
	contact.sample(waves, 1.7, Transform3D.IDENTITY, Vector3.ZERO, 0, 0, 0.045)
	var bow: float = waves.sample_at(Vector3(0,0,-1.35),1.7).height
	var stern: float = waves.sample_at(Vector3(0,0,1.35),1.7).height
	check(is_equal_approx(contact._pitch_target, atan2(bow-stern,2.7)), "bow stern restoring sign")
	var right: float = waves.sample_at(Vector3(0.43,0,0),1.7).height
	var left: float = waves.sample_at(Vector3(-0.43,0,0),1.7).height
	check(is_equal_approx(contact.surface_roll, atan2(right-left,0.86)), "rail restoring sign")
	# Exercise the actual attitude integrators on a known plane, not just targets.
	var slope := SlopingWater.new()
	var dynamics := preload("res://physics/sailing_dynamics.gd")
	var step_input := dynamics.StepInput.new()
	var step_output := dynamics.StepOutput.new()
	contact.reset()
	for tick in 600:
		contact.sample(slope, tick / 60.0, Transform3D(Basis.IDENTITY, Vector3(0,0.045,0)), Vector3.ZERO, step_input.heel_angle_rad, step_input.roll_rate_rps, 0.045)
		contact.advance(1.0 / 60.0)
		step_input.surface_roll = contact.surface_roll
		step_input.surface_roll_rate = contact.surface_roll_rate
		dynamics.step(step_input, step_output)
		step_input.heel_angle_rad = step_output.heel_angle_rad
		step_input.roll_rate_rps = step_output.roll_rate_rps
	check(absf(contact.pitch + atan(0.05)) < 0.005, "bow and stern forces converge to the sloping surface")
	check(absf(step_output.heel_angle_rad - atan(0.1)) < 0.005 and absf(step_output.roll_rate_rps) < 0.001, "rail restoring response converges without a second roll spring")
	# Rotating probe locations cross different water heights even when the board
	# centre is still. Compare target rates against independently moved samples.
	for yaw_rate in [-0.8, 0.0, 0.8]:
		check_turning_surface_rates(slope, yaw_rate)
		check_turning_surface_rates(waves, yaw_rate)
	var sea_before: Dictionary = waves.sample_at(p, 30.0)
	waves.set_wind_direction(Vector3.LEFT, 30.0)
	var sea_after: Dictionary = waves.sample_at(p, 30.0)
	check(absf(sea_after.height - sea_before.height) < 0.000001 and Vector3(sea_after.velocity).is_equal_approx(sea_before.velocity), "weather turn starts with continuous phase and velocity")
	var turn_time := 70.0
	var turning: Dictionary = waves.sample_at(p, turn_time)
	var turning_dh: float = (waves.sample_at(p, turn_time + e).height - waves.sample_at(p, turn_time - e).height) / (2.0 * e)
	check(absf(turning_dh - turning.elevation_rate) < 0.0001, "surface velocity includes changing wave direction")
	check(absf(waves.direction_at(31.0).x) < 0.001, "gust-scale time cannot swing sea direction")
	waves.set_wind_direction(Vector3.FORWARD, turn_time)
	check(Vector3(waves.sample_at(p, turn_time).velocity).is_equal_approx(turning.velocity), "interrupted weather turn preserves surface motion")
	waves.locked_flat = true
	check(waves.sample_at(p, 1.7).height == 0.0, "network flat lock overrides chop")
	print("Wave contact: failures=%d late_flat_error=%f five_minute_max_clearance=%f" % [failures, peak_late, max_error])
	if failures == 0:
		print("PASS wave_contact_test")
	quit(1 if failures else 0)

func check_turning_surface_rates(water, yaw_rate: float) -> void:
	var epsilon := 0.002
	var targets: Array[Vector2] = []
	var centre := Contact.new()
	for offset in [-epsilon, 0.0, epsilon]:
		var probe := Contact.new()
		probe.pitch = 0.16 + 0.15 * offset
		probe.pitch_rate = 0.15
		var transform := Transform3D(Basis(Vector3.UP, 0.7 + yaw_rate * offset), Vector3(2, 0.1, 7) + Vector3(3, 0, -2) * offset)
		probe.sample(water, 1.7 + offset, transform, Vector3(3, 0, -2), 0.12 - 0.1 * offset, -0.1, 0.045, yaw_rate)
		targets.append(Vector2(probe._pitch_target, probe.surface_roll))
		if offset == 0.0:
			centre = probe
	var numerical := (targets[2] - targets[0]) / (2.0 * epsilon)
	check(absf(centre._pitch_surface_rate - numerical.x) < 0.0001, "pitch target rate follows translating and rotating bow/stern probes")
	check(absf(centre.surface_roll_rate - numerical.y) < 0.0001, "roll target rate follows translating and rotating rail probes")
