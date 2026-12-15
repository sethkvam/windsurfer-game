extends "res://tests/test_case.gd"

## The wind field map: a player-up grid of WindField samples round the rider.
## An approaching gust band reads upwind first, another sail's shadow tints
## cells amber while the rider's own never does, calm air draws nothing, and
## sampling is rate-bounded. Prints the measured sampling cost.

const WindCompassScript := preload("res://ui/wind_compass.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_gust_band_reads_upwind_first()
	_test_shadows_tint_other_sails_only()
	_test_calm_air_draws_no_arrows()
	_test_sampling_is_rate_bounded()
	_measure_cost()
	if _failures.is_empty():
		print("PASS wind_field_map_test: gust band reads upwind first, rival shadows amber and own excluded, calm draws nothing, bounded sampling")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


# A steady field blowing towards +X with a strong travelling gust band and no
# turbulence, so only the band changes the speed.
func _field(base_mps := 10.0, gust_mps := 5.0) -> WindField:
	var field := WindField.new()
	field.prevailing_direction = Vector3(1.0, 0.0, 0.0)
	field.base_speed_mps = base_mps
	field.gust_delta_mps = gust_mps
	field.gust_period_seconds = 10.0
	field.turbulence_limit_mps = 0.0
	return field


func _rider() -> Node3D:
	var rider := Node3D.new()
	root.add_child(rider)
	return rider


# Board forward is (-sin h, 0, -cos h), so this heading points the bow upwind
# (-X) and the grid's top cell is the upwind one.
const HEAD_TO_WIND := PI * 0.5


func _cell_at(map: WindFieldMap, offset: Vector2) -> int:
	for index in map.cell_count():
		if map.cell_offset(index).is_equal_approx(offset):
			return index
	return -1


func _test_gust_band_reads_upwind_first() -> void:
	var field := _field()
	var rider := _rider()
	var map := WindFieldMap.new()
	map.bind(field, rider, 0)
	var upwind := _cell_at(map, Vector2(0.0, -1.0))
	var own := map.center_index()
	_expect(upwind >= 0 and own >= 0, "the grid has a rider cell and a cell at the top of the rim")
	# The band peaks at the rider at whole periods, so 7.5 s is the rider's lull.
	var upwind_first := NAN
	var own_first := NAN
	var time := 7.5
	while time < 17.5 and is_nan(own_first):
		field.simulation_time_seconds = time
		map.refresh(HEAD_TO_WIND)
		if is_nan(upwind_first) and map.cell_ratio(upwind) >= 1.25:
			upwind_first = time
		if is_nan(own_first) and map.cell_ratio(own) >= 1.25:
			own_first = time
		time += 0.05
	# The band travels downwind at 128 m per 10 s, so 40 m upwind leads by ~3 s.
	_expect(not is_nan(upwind_first) and not is_nan(own_first), "the gust reaches both cells (upwind %.2f s, rider %.2f s)" % [upwind_first, own_first])
	_expect(own_first - upwind_first > 2.5, "the upwind cell reads the gust %.2f s before the rider's own cell" % (own_first - upwind_first))
	# The rider's cell is the field at sail height, so it matches a direct sample.
	var direct := field.sample_at(rider.global_position + Vector3.UP * WindFieldMap.SAIL_HEIGHT_M, field.simulation_time_seconds)
	_expect(map.cell_wind(own).is_equal_approx(Vector2(direct.velocity.x, direct.velocity.z)), "the rider's cell is WindField.sample_at at sail height")
	rider.queue_free()
	field.free()


func _test_shadows_tint_other_sails_only() -> void:
	# Each case sails its own field so no wake leaks between them.
	var own_id := 4242
	var field := _field(10.0, 0.0)
	var rider := _rider()
	var map := WindFieldMap.new()
	map.bind(field, rider, own_id)
	field.simulation_time_seconds = 3.0
	field.cast_shadow(own_id, rider.global_position, Vector3(10.0, 0.0, 0.0), 6.2)
	map.refresh(HEAD_TO_WIND)
	_expect(_dirty_cells(map) == 0, "the rider's own wake tints no cell (%d)" % _dirty_cells(map))
	field.free()

	field = _field(10.0, 0.0)
	map.bind(field, rider, own_id)
	field.simulation_time_seconds = 3.0
	# A rival 20 m upwind blankets the rider and the air downwind of it.
	field.cast_shadow(7, Vector3(-20.0, 0.0, 0.0), Vector3(10.0, 0.0, 0.0), 6.2)
	map.refresh(HEAD_TO_WIND)
	var own := map.center_index()
	var upwind := _cell_at(map, Vector2(0.0, -1.0))
	_expect(map.cell_dirty(own) and map.cell_ratio(own) < 0.95, "the rival's wake tints the rider's cell (deficit %.2f)" % map.cell_shadow(own))
	_expect(not map.cell_dirty(upwind), "air upwind of the rival stays clean")
	var deficit := field.shadow_deficit_at(rider.global_position + Vector3.UP * WindFieldMap.SAIL_HEIGHT_M, 3.0, own_id)
	_expect(absf(map.cell_shadow(own) - deficit) < 0.0001, "a cell's tint follows WindField.shadow_deficit_at (%.4f, %.4f)" % [map.cell_shadow(own), deficit])
	rider.queue_free()
	field.free()


func _dirty_cells(map: WindFieldMap) -> int:
	var count := 0
	for index in map.cell_count():
		if map.cell_dirty(index):
			count += 1
	return count


func _test_calm_air_draws_no_arrows() -> void:
	var compass: WindCompass = WindCompassScript.new()
	root.add_child(compass)
	var rider := _rider()
	var field := _field(0.0, 0.0)
	compass.field_map = WindFieldMap.new()
	compass.field_map.bind(field, rider, 0)
	field.simulation_time_seconds = 2.0
	compass.field_map.refresh(0.0)
	_expect(compass.field_arrow_count() == 0, "calm air draws no field arrows (%d)" % compass.field_arrow_count())
	var breeze := _field(8.0, 0.0)
	compass.field_map.bind(breeze, rider, 0)
	breeze.simulation_time_seconds = 2.0
	compass.field_map.refresh(0.0)
	_expect(compass.field_arrow_count() == compass.field_map.cell_count(), "a breeze draws an arrow in every cell (%d of %d)" % [compass.field_arrow_count(), compass.field_map.cell_count()])
	compass.queue_free()
	rider.queue_free()
	field.free()
	breeze.free()


func _test_sampling_is_rate_bounded() -> void:
	var field := _field()
	var rider := _rider()
	var map := WindFieldMap.new()
	map.bind(field, rider, 0)
	# Each frame samples only its share of the grid, never the whole of it.
	var per_frame_limit := ceili(map.cell_count() * WindFieldMap.SAMPLE_HZ / 60.0)
	var busiest := 0
	for frame in 120:
		field.simulation_time_seconds += 1.0 / 60.0
		busiest = maxi(busiest, map.advance(1.0 / 60.0, 0.0))
	var expected := roundi(2.0 * WindFieldMap.SAMPLE_HZ * map.cell_count())
	_expect(absi(map.sample_count - expected) <= 1, "two seconds at 60 fps sample %d cells (%d Hz over %d cells)" % [map.sample_count, roundi(WindFieldMap.SAMPLE_HZ), map.cell_count()])
	_expect(busiest <= per_frame_limit, "no frame samples more than %d cells (%d)" % [per_frame_limit, busiest])
	# A long frame catches up at most one whole grid.
	var before := map.sample_count
	map.advance(5.0, 0.0)
	_expect(map.sample_count - before == map.cell_count(), "a long frame samples at most the grid once")
	rider.queue_free()
	field.free()


# Times whole-grid refreshes in clean air and with a full room's wakes, the
# worst case, and prints the cost per second at SAMPLE_HZ.
func _measure_cost() -> void:
	for wakes in [0, WindField.MAX_DRAWN_SHADOWS]:
		var field := _field()
		var rider := _rider()
		var map := WindFieldMap.new()
		map.bind(field, rider, 0)
		field.simulation_time_seconds = 5.0
		for caster in wakes:
			field.cast_shadow(caster + 1, Vector3(-30.0 + caster * 8.0, 0.0, -20.0 + caster * 5.0), Vector3(10.0, 0.0, 0.0), 6.2)
		map.refresh(0.0)
		var runs := 200
		var started := Time.get_ticks_usec()
		for run in runs:
			map.refresh(float(run) * 0.01)
		var per_refresh_us := float(Time.get_ticks_usec() - started) / float(runs)
		print("wind_field_map_test cost: %d cells, %d wakes: %.2f us per sample, %.0f us per grid, %.2f ms per second at %.0f Hz (%.0f us per 60 fps frame)" % [
			map.cell_count(), wakes, per_refresh_us / map.cell_count(), per_refresh_us,
			per_refresh_us * WindFieldMap.SAMPLE_HZ / 1000.0, WindFieldMap.SAMPLE_HZ, per_refresh_us * WindFieldMap.SAMPLE_HZ / 60.0,
		])
		rider.queue_free()
		field.free()


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL wind_field_map_test: " + message)
