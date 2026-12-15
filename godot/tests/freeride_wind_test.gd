extends "res://tests/test_case.gd"

## Freeride's wind picker: each fixed strength is a wind where a different sail
## size is the fastest, the main scene's Freeride sails the chosen strength
## (and eases to a new one mid-session), the choice persists and is reachable
## from the selector card, and every other activity keeps its own wind.

const RiderSimScript := preload("res://player/rider_sim.gd")
const RiderIntentScript := preload("res://player/rider_intent.gd")
const ActivityCatalogScript := preload("res://gameplay/activity_catalog.gd")
const DT := 1.0 / 60.0
const STRENGTHS := [FreerideWind.LIGHT, FreerideWind.STEADY, FreerideWind.STRONG]

var _failures: Array[String] = []
var _sail_table := ""


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var started := Time.get_ticks_msec()
	_test_sail_spacing()
	await _test_freeride_session()
	if _failures.is_empty():
		print("PASS freeride_wind_test: %s; each strength reaches the rider and eases in mid-session, other activities keep their wind (%.1f s)" % [_sail_table, (Time.get_ticks_msec() - started) / 1000.0])
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


## The suited sail of each strength is the fastest of the three on a held beam
## reach in that strength's own gusty wind, and the three strengths suit three
## different sails.
func _test_sail_spacing() -> void:
	var suited := []
	var rows: Array[String] = []
	for choice in STRENGTHS:
		var sail := FreerideWind.suited_sail_size(choice)
		suited.append(sail)
		var speeds: Array[float] = []
		for index in Kit.SAIL_SIZES_M2.size():
			speeds.append(_beam_reach_speed(choice, index))
		rows.append("%s %.1f/%.1f/%.1f m/s" % [FreerideWind.NAMES[choice], speeds[0], speeds[1], speeds[2]])
		var fastest := speeds.find(speeds.max())
		_expect(fastest == sail, "in %s the %.1f m² sail is fastest (%s)" % [FreerideWind.describe(choice), Kit.SAIL_SIZES_M2[sail], ", ".join(rows)])
	_sail_table = ", ".join(rows)
	suited.sort()
	_expect(suited == [0, 1, 2], "Light, Steady and Strong each suit a different sail (%s)" % str(suited))
	_expect(FreerideWind.suited_sail_size(FreerideWind.CHANGING) == -1 and not FreerideWind.is_fixed(FreerideWind.CHANGING), "Changing weather pins nothing")


# Mean speed over the last 10 s of a 25 s held beam reach from rest.
func _beam_reach_speed(choice: int, sail: int) -> float:
	var field := WindField.new()
	field.start_fixed_conditions(WeatherContract.sanitize_weather(FreerideWind.overrides(choice)), 1, 1200.0)
	var sim := RiderSimScript.new()
	sim.wind_field = field
	# Heading across the wind: the travel direction rotated a quarter turn.
	var travel := Vector3(field.sample_at(Vector3.ZERO, 1200.0).base_velocity).normalized()
	var heading := atan2(-travel.z, travel.x)
	sim.spawn_transform = Transform3D(Basis(Vector3.UP, heading), Vector3(40.0, 0.0, 30.0))
	sim.reset_to_spawn()
	sim.kit = Kit.new(BoardTypes.DEFAULT_BOARD, sail)
	var intent := RiderIntentScript.new()
	var ticks := 1500
	var tail := 600
	var speed := 0.0
	for tick in ticks:
		intent.clear()
		var yaw: float = sim.body.global_transform.basis.get_euler().y
		intent.steer = clampf(-wrapf(heading - yaw, -PI, PI) * 1.5, -1.0, 1.0)
		field.simulation_time_seconds += DT
		sim.step(DT, intent)
		if tick >= ticks - tail:
			speed += Vector2(sim.body.velocity.x, sim.body.velocity.z).length() / tail
	field.free()
	return speed


func _test_freeride_session() -> void:
	var game := (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	await process_frame
	game.profile_director._persistence_enabled = false
	game.profile_director.profile._autosave = false
	_freeze(game)
	var settings := root.get_node("GameSettings")
	var director: Node = game.activity_director
	var hud: Node = game.activity_hud
	var weather: WeatherDirector = game.weather_director
	var field: WindField = game.wind_field
	var player: Node = game.player
	var weather_before: Dictionary = weather.weather_snapshot()
	_expect(settings.freeride_wind == FreerideWind.CHANGING, "Changing weather is the default")
	var wind_only := ActivityCatalogScript.all().filter(func(activity: Dictionary) -> bool: return bool(activity.get("wind_choice", false)))
	_expect(wind_only.size() == 1 and str(wind_only[0].id) == "freeride", "only Freeride sails the wind choice")

	# The card's picker names each choice's wind and sail and is reachable
	# from the card's Solo button with a controller.
	var light_button := hud.find_child("Activity_freeride_Wind_Light", true, false) as Button
	var strong_button := hud.find_child("Activity_freeride_Wind_Strong", true, false) as Button
	var changing_button := hud.find_child("Activity_freeride_Wind_Changing", true, false) as Button
	_expect(light_button != null and strong_button != null and changing_button != null and hud.find_child("Activity_freeride_Wind_Steady", true, false) != null, "the Freeride card offers Light, Steady, Strong and Changing weather")
	if light_button == null or strong_button == null or changing_button == null:
		game.queue_free()
		return
	_expect(changing_button.button_pressed and not light_button.button_pressed, "the card shows the saved choice")
	_expect(light_button.text.contains("kn") and light_button.text.contains("7.8 m²") and strong_button.text.contains("4.7 m²"), "each strength names its knots and sail (%s / %s)" % [light_button.text.replace("\n", " "), strong_button.text.replace("\n", " ")])
	await process_frame
	var solo := hud.find_child("Activity_freeride_Solo", true, false) as Button
	solo.grab_focus()
	var reached := _navigate(solo, [SIDE_LEFT, SIDE_TOP, SIDE_BOTTOM])
	_expect(reached != null and reached.name.begins_with("Activity_freeride_Wind_"), "a controller moves from Solo to the wind picker (%s)" % (reached.name if reached != null else "nothing"))

	light_button.pressed.emit()
	_expect(settings.freeride_wind == FreerideWind.LIGHT and light_button.button_pressed and not changing_button.button_pressed, "pressing Light chooses it")
	_expect(int(game.profile_director.profile.snapshot().settings.freeride_wind) == FreerideWind.LIGHT, "the choice persists with the profile's settings")
	var settings_button := game.hud.find_child("FreerideWind", true, false) as Button
	_expect(settings_button != null and settings_button.text.contains("Light") and settings_button.text.contains("kn") and settings_button.text.contains("7.8 m²"), "Settings shows the chosen wind (%s)" % (settings_button.text if settings_button != null else "missing"))

	# The countdown starts Freeride with the strength fully in place, on the
	# player's own sea.
	director.call("_on_solo_requested", "freeride")
	var rider := Vector3(player.global_position)
	_expect(field.sea_override == -1, "Freeride keeps the player's sea")
	_expect(_base_wind_matches(field, rider, field.simulation_time_seconds, FreerideWind.LIGHT), "Light is in place from the countdown")
	_expect(is_equal_approx(float(field.host_state().target.speed_mps), 8.5), "the host's wind state carries the choice to its clients")
	director.controller.tick(Time.get_ticks_msec() + 4000)
	await process_frame
	_expect(director.snapshot().phase == "play", "Freeride starts")

	# Each strength chosen mid-session eases in from the wind before it.
	for choice in [FreerideWind.STEADY, FreerideWind.STRONG, FreerideWind.LIGHT]:
		var now := field.simulation_time_seconds
		var before := field.sample_at(rider, now).base_velocity
		settings.set_freeride_wind(choice)
		var at_change := field.sample_at(rider, now).base_velocity
		_expect(at_change.is_equal_approx(before), "choosing %s does not jump the wind" % FreerideWind.NAMES[choice])
		var eased := now + 40.0
		_expect(_base_wind_matches(field, rider, eased, choice), "%s reaches the rider once the ease completes (%.2f m/s)" % [FreerideWind.NAMES[choice], field.sample_at(rider, eased).base_velocity.length()])
		field.simulation_time_seconds = eased

	settings.set_freeride_wind(FreerideWind.CHANGING)
	_expect(weather.weather_snapshot() == weather_before, "Changing weather resumes the player's weather where it paused")
	settings.set_freeride_wind(FreerideWind.STRONG)
	director.call("_on_exit_requested")
	_expect(weather.weather_snapshot() == weather_before, "leaving Freeride resumes the player's weather")

	# Other activities keep their own wind whatever Freeride's choice.
	director.call("_on_solo_requested", "trial-pump-to-plane")
	_expect(is_equal_approx(float(field.weather.wind_mps), 7.5), "a Skill trial sails its own wind (%.1f m/s)" % float(field.weather.wind_mps))
	director.call("_on_exit_requested")
	director.call("_on_solo_requested", "windward-circuit")
	_expect(weather.weather_snapshot() == weather_before, "a time trial sails the player's weather")
	director.call("_on_exit_requested")

	# A client in another rider's room sails the host's wind, not its own.
	director.call("_on_solo_requested", "freeride")
	_expect(is_equal_approx(float(field.weather.wind_mps), 17.5), "Freeride sails Strong")
	director.call("_on_activity_status_changed", "connected", "Connected")
	_expect(weather.weather_snapshot() == weather_before, "joining a room drops the rider's own choice for the host's")
	director.call("_on_activity_status_changed", "offline", "Offline")
	director.call("_on_exit_requested")
	paused = false
	game.queue_free()
	await process_frame


# The rider's base wind at `time` equals the one `choice` blows with no ease
# left: the same speed and direction a field that started in it samples.
func _base_wind_matches(field: WindField, at: Vector3, time: float, choice: int) -> bool:
	var reference := WindField.new()
	reference.start_fixed_conditions(WeatherContract.sanitize_weather(FreerideWind.overrides(choice)), 1, time)
	var expected := reference.sample_at(at, time).base_velocity
	reference.free()
	return field.sample_at(at, time).base_velocity.distance_to(expected) < 0.02 * expected.length()


# Follows focus neighbours from `from` along `sides`, one step each while the
# step lands on a control, and returns where focus ends up.
func _navigate(from: Control, sides: Array) -> Control:
	var current := from
	for side: int in sides:
		var next := current.find_valid_focus_neighbor(side)
		if next == null:
			continue
		current = next
		if current.name.begins_with("Activity_freeride_Wind_"):
			return current
	return current


func _freeze(node: Node) -> void:
	node.set_process(false)
	node.set_physics_process(false)
	for child in node.get_children():
		_freeze(child)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL freeride_wind_test: " + message)
