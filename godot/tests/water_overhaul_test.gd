extends "res://tests/test_case.gd"

const Waves := preload("res://physics/wave_surface.gd")
const Contact := preload("res://physics/board_contact.gd")
const Dynamics := preload("res://physics/sailing_dynamics.gd")
var failures := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func run() -> void:
	var started := Time.get_ticks_msec()
	var waves := Waves.new()
	var maximum_height := 0.0
	var maximum_flow := 0.0
	var derivative_error := 0.0
	for state in [0, 1, 2]:
		waves.set_sea_state(state, 0.0, true)
		waves.set_wind_direction(Vector3.RIGHT, 0.0, true)
		waves.set_wind_direction(Vector3.FORWARD, 30.0)
		for time in [0.5, 12.4, 45.0, 3600.0]:
			for x in range(-150, 151, 30):
				var p := Vector3(x, 0.0, x * 0.37 + 7.2)
				var s: Dictionary = waves.sample_at(p, time)
				var e := 0.002
				var dx: float = (waves.sample_at(p + Vector3.RIGHT * e, time).height - waves.sample_at(p - Vector3.RIGHT * e, time).height) / (2.0 * e)
				var dz: float = (waves.sample_at(p + Vector3.BACK * e, time).height - waves.sample_at(p - Vector3.BACK * e, time).height) / (2.0 * e)
				var dt: float = (waves.sample_at(p, time + e).height - waves.sample_at(p, time - e).height) / (2.0 * e)
				derivative_error = maxf(derivative_error, maxf(absf(dx - s.gradient.x), maxf(absf(dz - s.gradient.y), absf(dt - s.elevation_rate))))
				check(absf(s.velocity.y - s.elevation_rate - Vector2(s.velocity.x, s.velocity.z).dot(s.gradient)) < 0.00001, "fluid remains tangent to the moving surface")
				maximum_height = maxf(maximum_height, absf(s.height))
				maximum_flow = maxf(maximum_flow, Vector2(s.velocity.x, s.velocity.z).length())
	check(derivative_error < 0.002, "full swell gradients and elevation rate match finite differences")
	check(maximum_height > 0.6 and maximum_flow > 0.7, "rolling swell has metre-scale relief and moving water")
	var p := Vector3(42, 0, -28)
	var transition_time := 100.0
	for state in [1, 2, 0, 2, 0]:
		transition_time += 0.37
		var t := transition_time
		var before: Dictionary = waves.sample_at(p, t)
		waves.set_sea_state(state, t)
		var after: Dictionary = waves.sample_at(p, t)
		check(is_equal_approx(before.height, after.height) and Vector3(before.velocity).is_equal_approx(after.velocity), "interrupted sea changes preserve height and fluid velocity")
	waves.set_sea_state(0, 200.0, true)
	check(waves.sample_at(p, 201.0).velocity == Vector3.ZERO, "flat water has no orbital current")

	# Real force integration: current-relative drag is frame invariant, waves
	# accelerate downhill only during contact, and air never receives water force.
	var input := Dynamics.StepInput.new()
	input.horizontal_velocity = Vector3(0, 0, -7)
	input.effective_true_wind = Vector3(9, 0, 0)
	var first := Dynamics.StepOutput.new()
	Dynamics.step(input, first)
	var current := Vector3(1.2, 0, -0.6)
	input.water_velocity = current
	input.horizontal_velocity += current
	input.effective_true_wind += current
	var moving := Dynamics.StepOutput.new()
	Dynamics.step(input, moving)
	check((moving.horizontal_velocity - current).distance_to(first.horizontal_velocity) < 0.0001, "drag uses velocity relative to water")
	check(absf(moving.yaw_delta_rad - first.yaw_delta_rad) < 0.0001, "fin and steering use speed through water")
	input = Dynamics.StepInput.new()
	input.surface_acceleration = Vector3(1.2, 0, 0)
	Dynamics.step(input, moving)
	check(moving.horizontal_velocity.x > 0.015, "a wave face pushes the board downhill")
	input.on_water = false
	Dynamics.step(input, moving)
	check(moving.horizontal_velocity == Vector3.ZERO, "wave pressure never pushes airborne riders")

	# Five minutes of unforced heave in full swell, independent of rendering.
	waves.set_sea_state(2, 0, true)
	waves.set_wind_direction(Vector3.RIGHT, 0, true)
	var contact := Contact.new()
	p = Vector3(30, 0, 40)
	p.y = waves.sample_at(p, 0).height + 0.045
	var velocity := Vector3.ZERO
	var clearance := 0.0
	for tick in 18000:
		var t := tick / 60.0
		contact.sample(waves, t, Transform3D(Basis.IDENTITY, p), velocity, 0.0, 0.0, 0.045)
		velocity.y += contact.acceleration / 60.0
		p.y += velocity.y / 60.0
		contact.advance(1.0 / 60.0)
		clearance = maxf(clearance, absf(p.y - waves.sample_at(p, t).height))
	check(clearance < 0.23 and p.is_finite(), "full-swell buoyancy remains bounded for five minutes")
	print("Water overhaul: failures=%d derivative_error=%f peak_height=%f peak_flow=%f resting_clearance=%f elapsed=%.2fs" % [failures, derivative_error, maximum_height, maximum_flow, clearance, (Time.get_ticks_msec() - started) / 1000.0])
	if failures == 0:
		print("PASS water_overhaul_test")
	quit(failures)
