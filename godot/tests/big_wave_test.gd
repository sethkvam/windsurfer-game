extends "res://tests/test_case.gd"

const Waves := preload("res://physics/wave_surface.gd")
const Contact := preload("res://physics/board_contact.gd")
const TestTemp := preload("res://tests/test_temp.gd")
var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures.append(label)
		push_error(label)

func run() -> void:
	var started := Time.get_ticks_msec()
	var waves := Waves.new()
	waves.set_sea_state(3, 0.0, true)
	waves.set_wind_direction(Vector3.RIGHT, 0.0, true)
	var low := INF
	var high := -INF
	var slope := 0.0
	var smallest_set := INF
	var largest_set := 0.0
	# Sample two full set envelopes: large crests must alternate with lulls.
	for window in 16:
		var crest := -INF
		var trough := INF
		for tick in 600:
			var sample := waves.sample_at(Vector3(20, 0, -30), window * 10.0 + tick / 60.0)
			crest = maxf(crest, sample.height)
			trough = minf(trough, sample.height)
			slope = maxf(slope, Vector2(sample.gradient).length())
		low = minf(low, trough)
		high = maxf(high, crest)
		smallest_set = minf(smallest_set, crest - trough)
		largest_set = maxf(largest_set, crest - trough)
	check(largest_set > 9.0 and high < Waves.MAX_DISPLACEMENT and low > -6.0, "dramatic sets stay inside render bounds and above the lagoon floor")
	check(largest_set > smallest_set * 2.0, "sets have distinct lulls instead of uniformly enlarged chop")
	check(slope > 0.35 and slope < 0.85, "faces are steep and remain a rideable height field")

	var derivative_error := 0.0
	waves.set_wind_direction(Vector3.FORWARD, 30.0)
	# The diagonal line plus one point inside every shoaling band.
	var derivative_points: Array[Vector3] = []
	for x in range(-150, 151, 30):
		derivative_points.append(Vector3(x, 0, x * 0.37))
	for shoal in Waves.shoals():
		var middle := (shoal.z + shoal.w) * 0.5
		derivative_points.append(Vector3(shoal.x + middle * 0.6, 0, shoal.y + middle * 0.8))
	for time in [0.5, 30.0, 47.0, 3600.0]:
		for p in derivative_points:
			var sample := waves.sample_at(p, time)
			var epsilon := 0.005
			var dx: float = (waves.sample_at(p + Vector3.RIGHT * epsilon, time).height - waves.sample_at(p - Vector3.RIGHT * epsilon, time).height) / (2.0 * epsilon)
			var dz: float = (waves.sample_at(p + Vector3.BACK * epsilon, time).height - waves.sample_at(p - Vector3.BACK * epsilon, time).height) / (2.0 * epsilon)
			var dt: float = (waves.sample_at(p, time + epsilon).height - waves.sample_at(p, time - epsilon).height) / (2.0 * epsilon)
			derivative_error = maxf(derivative_error, maxf(absf(dx - sample.gradient.x), maxf(absf(dz - sample.gradient.y), absf(dt - sample.elevation_rate))))
			check(absf(sample.velocity.y - sample.elevation_rate - Vector2(sample.velocity.x, sample.velocity.z).dot(sample.gradient)) < 0.00001, "water velocity follows the moving big-wave surface")
	check(derivative_error < 0.004, "big-wave contact derivatives match finite differences, including turning swell and shoaling")

	# A29: long swells are calm wherever a board can meet an island or the
	# reef, so water stays inside their fixed collision heights.
	var rolling := Waves.new()
	rolling.set_sea_state(2, 0.0, true)
	rolling.set_wind_direction(Vector3.RIGHT, 0.0, true)
	waves.set_wind_direction(Vector3.RIGHT, 0.0, true)
	var shore_error := 0.0
	for shoal in Waves.shoals():
		for step in 48:
			var angle := TAU * step / 48.0
			var shore := Vector3(shoal.x + cos(angle) * shoal.z, 0, shoal.y + sin(angle) * shoal.z)
			for t in [0.0, 37.0, 74.0, 111.0]:
				shore_error = maxf(shore_error, absf(waves.sample_at(shore, t).height - rolling.sample_at(shore, t).height))
	check(shore_error < 0.000001, "long swells are calm at every island shore and the reef")
	var arena_slope := 0.0
	for x in range(-160, 161, 4):
		for z in range(-160, 161, 4):
			for t in [0.0, 37.0]:
				arena_slope = maxf(arena_slope, Vector2(waves.sample_at(Vector3(x, 0, z), t).gradient).length())
	check(arena_slope < 0.85, "shoaling keeps faces a rideable height field across the arena")

	var p := Vector3(40, 0, -35)
	var time := 200.0
	for condition in [0, 3, 2, 3, 1, 0]:
		time += 0.37
		var before := waves.sample_at(p, time)
		waves.set_sea_state(condition, time)
		var after := waves.sample_at(p, time)
		check(is_equal_approx(before.height, after.height) and Vector3(before.velocity).is_equal_approx(after.velocity), "interrupted big-wave transitions preserve height and velocity")
	check(waves.sample_at(p, time + Waves.BIG_TRANSITION_SECONDS).height == 0.0 and waves.sample_at(p, time + Waves.BIG_TRANSITION_SECONDS).velocity == Vector3.ZERO, "transition to Flat Water reaches exact still water")
	# An online client imports the host's sea and renders and rides the same sets.
	var host := Waves.new()
	host.set_sea_state(2, 0.0, true)
	host.set_wind_direction(Vector3.FORWARD, 60.0)
	host.set_sea_state(3, 95.0)
	var client := Waves.new()
	check(client.import_state(host.export_state()) and not client.import_state(PackedFloat64Array([1.0])), "a client adopts the host's sea state and rejects malformed state")
	var material := OceanSurfaceMaterial.create()
	client.apply_to(material, 100.0)
	check(client.sample_at(p, 100.0) == host.sample_at(p, 100.0) and material.get_shader_parameter("big_wave_gain") == host.big_gain_at(100.0).x and host.big_gain_at(100.0).x > 0.1, "a client's contact and rendered big waves match the host mid-transition")
	waves.set_sea_state(3, 0.0, true)

	# Five minutes of real support integration, covering repeated high sets.
	waves.set_wind_direction(Vector3.RIGHT, 0.0, true)
	var contact := Contact.new()
	p = Vector3(20, 0, -30)
	p.y = waves.sample_at(p, 0.0).height + 0.045
	var velocity := Vector3.ZERO
	var clearance := 0.0
	for tick in 18000:
		time = tick / 60.0
		contact.sample(waves, time, Transform3D(Basis.IDENTITY, p), velocity, 0.0, 0.0, 0.045)
		velocity.y += contact.acceleration / 60.0
		p.y += velocity.y / 60.0
		contact.advance(1.0 / 60.0)
		clearance = maxf(clearance, absf(p.y - waves.sample_at(p, time).height))
	check(clearance < 0.65 and p.is_finite(), "big-wave support remains bounded for five minutes")

	var settings := root.get_node("GameSettings")
	settings.set_sea_condition(3)
	var path := TestTemp.path("windfall-big-wave-profile-%d.json") % OS.get_process_id()
	var profile := PlayerProfile.new(path, false)
	profile.update_settings(settings.snapshot())
	check(profile.save(), "big-wave profile saves")
	var loaded := PlayerProfile.new(path, false)
	check(loaded.load(), "big-wave profile loads")
	settings.set_sea_condition(0)
	settings.apply_persisted(loaded.snapshot().settings)
	check(settings.sea_condition == 3 and settings.snapshot().sea_condition_name == "Big Wave Sets", "selection survives profile sanitization and settings restore")
	DirAccess.remove_absolute(path)
	print("Big wave sampler: height=[%.3f, %.3f] set_relief=[%.3f, %.3f] max_slope=%.3f derivative_error=%.6f arena_slope=%.3f resting_clearance=%.3f elapsed=%.2fs" % [low, high, smallest_set, largest_set, slope, derivative_error, arena_slope, clearance, (Time.get_ticks_msec() - started) / 1000.0])
	print("PASS big_wave_test" if failures.is_empty() else "FAIL big_wave_test")
	quit(0 if failures.is_empty() else 1)
