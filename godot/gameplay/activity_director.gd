class_name ActivityDirector
extends Node

## Sole runtime owner of activity selection and lifecycle. It coordinates the
## pure state controller, local gameplay rules, authoritative matches, and HUDs
## without allowing presentation code to decide gameplay state.

const ActivityControllerScript := preload("res://ui/activity_controller.gd")
const DailyCircuitScript := preload("res://gameplay/daily_circuit.gd")
const SkillTrialDirectorScript := preload("res://gameplay/skill_trial_director.gd")
const CourseCatalogScript := preload("res://gameplay/courses/course_catalog.gd")
const ActivityCatalogScript := preload("res://gameplay/activity_catalog.gd")
const PauseScript := preload("res://core/pause.gd")
const FreerideSessionScript := preload("res://gameplay/freeride_session.gd")

## Pure activity phase controller that tracks selection, countdown, play, and results.
var controller: RefCounted
## Child director that runs Skill trial objectives during play.
var skill_trials: SkillTrialDirectorScript
## The running Freeride session's distance, top speed, longest plane and time.
var freeride_session := FreerideSessionScript.new()

var _player: Node
var _course_director: Node
var _game_hud: Node
var _activity_hud: Node
var _network_bridge: Node
var _previous_activity_id := ""
var _previous_phase := ""
var _connection_setup := false
var _tutorial_session := false
# The activity whose session overrides (wind, sea, light, board, spawn and
# record) are in place, if any.
var _conditions_activity_id := ""
# The selected activity's ActivityCatalog.session, fixed at its countdown.
var _session: Dictionary = {}
var _home_spawn := Transform3D.IDENTITY
var _profile_director: Node
# Session bests when no profile is attached.
var _session_trial_bests: Dictionary = {}
# This director is resetting the rider itself, so its run_reset is not R.
var _resetting := false
# The activity card carrying the last connection message.
var _message_activity_id := ""
# True while a Freeride session is in play and its figures are counting.
var _freeride_tracking := false
# The whole seconds and tens of metres the HUD last showed.
var _freeride_published := Vector2i(-1, -1)
# The Freeride wind in place (a FreerideWind choice); CHANGING when none is.
var _freeride_wind := FreerideWind.CHANGING
# Joined to another rider's room, whose host decides the wind.
var _room_client := false


## Binds the player, course director, HUDs, and network bridge, and initializes
## the activity controller and Skill trial director.
func configure(
	player: Node,
	course_director: Node,
	game_hud: Node,
	activity_hud: Node,
	network_bridge: Node
) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = player
	_course_director = course_director
	_game_hud = game_hud
	_activity_hud = activity_hud
	_network_bridge = network_bridge
	_home_spawn = _player.sim.spawn_transform
	if skill_trials == null:
		skill_trials = SkillTrialDirectorScript.new()
		skill_trials.name = "SkillTrials"
		skill_trials.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(skill_trials)
		skill_trials.finished.connect(_on_skill_trial_finished)
	skill_trials.configure(player)
	controller = ActivityControllerScript.new()
	controller.changed.connect(_apply_snapshot)
	_connect_hud()
	_connect_runtime()
	_apply_snapshot(controller.snapshot())


func _process(delta: float) -> void:
	if controller == null:
		return
	if _freeride_tracking:
		# Paused time (Settings, the Rider Lab, photo mode) counts for nothing.
		freeride_session.advance(delta, get_tree().paused)
		_publish_freeride_session()
	var now_ms := Time.get_ticks_msec()
	# Settings, the Rider Lab or photo mode opened mid-countdown hold it, so
	# the attempt does not start behind the menu.
	if PauseScript.held_by_player_for(self):
		controller.hold_countdown(now_ms)
	else:
		controller.resume_countdown(now_ms)
	controller.tick(now_ms)


## Returns a detached snapshot of the current activity controller state.
func snapshot() -> Dictionary:
	return controller.snapshot() if controller != null else {}


## Connects the local profile director so Skill trial bests load from and save
## to the player's profile.
func set_profile_director(profile_director: Node) -> void:
	_profile_director = profile_director


## Starts a first ride: Freeride with the tutorial and its gate practice,
## leaving whatever activity is running. Used by the selector, Settings'
## restart, and the observed-playtest flow.
func start_first_ride() -> void:
	if str(controller.snapshot().get("phase", "selection")) != "selection":
		_on_exit_requested()
	_on_tutorial_requested()


# Skip or Dismiss ends the first ride: the card hides and gate practice
# stops, while the rider sails on in Freeride.
func _on_first_ride_dismissed() -> void:
	if not _tutorial_session:
		return
	_tutorial_session = false
	_apply_snapshot(controller.snapshot())


func _connect_hud() -> void:
	if not _activity_hud.solo_requested.is_connected(_on_solo_requested):
		_activity_hud.solo_requested.connect(_on_solo_requested)
	if not _activity_hud.multiplayer_requested.is_connected(_on_multiplayer_requested):
		_activity_hud.multiplayer_requested.connect(_on_multiplayer_requested)
	if not _activity_hud.rematch_requested.is_connected(_on_rematch_requested):
		_activity_hud.rematch_requested.connect(_on_rematch_requested)
	if not _activity_hud.exit_requested.is_connected(_on_exit_requested):
		_activity_hud.exit_requested.connect(_on_exit_requested)
	if not _activity_hud.finish_requested.is_connected(_on_finish_requested):
		_activity_hud.finish_requested.connect(_on_finish_requested)
	if not _activity_hud.tutorial_requested.is_connected(_on_tutorial_requested):
		_activity_hud.tutorial_requested.connect(_on_tutorial_requested)
	if not _game_hud.first_ride_requested.is_connected(start_first_ride):
		_game_hud.first_ride_requested.connect(start_first_ride)
	if not _game_hud.first_ride_dismissed.is_connected(_on_first_ride_dismissed):
		_game_hud.first_ride_dismissed.connect(_on_first_ride_dismissed)


func _connect_runtime() -> void:
	var events := get_node_or_null("/root/GameEvents")
	if events != null and not events.lap_completed.is_connected(_on_lap_completed):
		events.lap_completed.connect(_on_lap_completed)
	if events != null and not events.run_reset.is_connected(_on_run_reset):
		events.run_reset.connect(_on_run_reset)
	if events != null and not events.telemetry_updated.is_connected(_on_telemetry):
		events.telemetry_updated.connect(_on_telemetry)
	if not _network_bridge.match_updated.is_connected(_on_match_updated):
		_network_bridge.match_updated.connect(_on_match_updated)
	if not _network_bridge.activity_status_changed.is_connected(_on_activity_status_changed):
		_network_bridge.activity_status_changed.connect(_on_activity_status_changed)
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null and not settings.settings_changed.is_connected(_on_settings_changed):
		settings.settings_changed.connect(_on_settings_changed)


func _on_solo_requested(activity_id: String, tutorial: bool = false) -> void:
	_tutorial_session = tutorial
	if not controller.select(activity_id):
		return
	if not controller.start_selected("solo", Time.get_ticks_msec()):
		return
	_set_connection_message(activity_id, "")
	_connection_setup = false
	_activity_hud.visible = true
	if bool(ActivityCatalogScript.find(activity_id).get("authority_backed", false)):
		if not _network_bridge.start_solo_activity(activity_id):
			controller.exit_to_selection()
			_set_connection_message(activity_id, "Could not start the local activity.")


func _on_multiplayer_requested(activity_id: String) -> void:
	_tutorial_session = false
	if not controller.select(activity_id):
		return
	if not controller.start_selected("multiplayer", Time.get_ticks_msec()):
		return
	_set_connection_message(activity_id, "")
	_connection_setup = true
	_activity_hud.visible = false
	if not _network_bridge.prepare_multiplayer_activity(activity_id):
		_connection_setup = false
		_activity_hud.visible = true
		controller.exit_to_selection()


func _on_rematch_requested() -> void:
	var before: Dictionary = controller.snapshot()
	if not controller.rematch(Time.get_ticks_msec()):
		return
	_reset_player()
	var authority_backed := bool(ActivityCatalogScript.find(str(before.get("selected_activity_id", ""))).get("authority_backed", false))
	if bool(before.get("authority_pending", false)) or authority_backed or str(before.get("play_mode", "")) == "multiplayer":
		_network_bridge.request_rematch()


func _on_exit_requested() -> void:
	# Leaving Freeride without Finish still keeps the session's bests.
	if _freeride_tracking:
		_record_freeride_bests(freeride_session.summary())
	_tutorial_session = false
	_connection_setup = false
	_network_bridge.go_offline()
	controller.exit_to_selection()
	_activity_hud.visible = true
	_reset_player()


func _on_finish_requested() -> void:
	if not _freeride_tracking:
		controller.finish_local("Freeride session complete.")
		return
	var figures := freeride_session.summary()
	controller.finish_local("Freeride session complete.", figures, _record_freeride_bests(figures))


func _on_telemetry(data: Dictionary) -> void:
	if _freeride_tracking:
		freeride_session.observe_telemetry(data)


# Saves the session's top speed and longest plane to the profile and returns
# which set a new best.
func _record_freeride_bests(figures: Dictionary) -> Dictionary:
	if _profile_director == null:
		return {}
	return _profile_director.observe_freeride_session(figures)


# Tells the HUD the session's distance and time when either moves on by
# what it shows (tens of metres, whole seconds), or when the session starts
# or ends.
func _publish_freeride_session(force := false) -> void:
	var shown := Vector2i(floori(freeride_session.session_seconds), floori(freeride_session.distance_m / 10.0)) if _freeride_tracking else Vector2i(-1, -1)
	if shown == _freeride_published and not force:
		return
	_freeride_published = shown
	var events := get_node_or_null("/root/GameEvents") if is_inside_tree() else null
	if events == null:
		return
	var data := freeride_session.summary()
	data.active = _freeride_tracking
	events.freeride_session_updated.emit(data)


func _on_tutorial_requested() -> void:
	_game_hud.restart_tutorial()
	_on_solo_requested("freeride", true)


func _on_lap_completed(_lap_number: int, lap_seconds: float, best_seconds: float, personal_best: bool) -> void:
	controller.observe_local_lap(lap_seconds, best_seconds, personal_best)


func _on_match_updated(match_state: Dictionary, room_snapshot: Dictionary) -> void:
	controller.observe_match(match_state, int(room_snapshot.get("server_time_ms", Time.get_ticks_msec())))


func _on_activity_status_changed(status: String, detail: String) -> void:
	# Only the host changes or restarts a room's activity.
	controller.set_owns_room(status != "connected")
	_room_client = status == "connected"
	_sync_freeride_wind()
	var selected_id := str(controller.snapshot().get("selected_activity_id", ""))
	if not selected_id.is_empty():
		# A bare "Offline" is the session ending (Exit, or a cancelled setup):
		# nothing to report on the card.
		_set_connection_message(selected_id, "" if detail == "Offline" else detail)
	if status in ["local", "hosting", "connected"]:
		_connection_setup = false
		_activity_hud.visible = true
	elif status == "offline" and (_connection_setup or str(controller.snapshot().get("play_mode", "")) == "multiplayer"):
		# The connection failed, was refused, or the host left: back to the
		# selector, its card keeping the reason, rather than a host-driven
		# phase with no host (a paused countdown would wait forever).
		_connection_setup = false
		controller.exit_to_selection()
		_activity_hud.visible = true


# One card carries the last connection message. A message for another card
# clears it there: a client switched to the host's activity leaves its first
# choice's card behind, and starting an activity clears the last attempt's.
func _set_connection_message(activity_id: String, message: String) -> void:
	if not _message_activity_id.is_empty() and _message_activity_id != activity_id:
		_activity_hud.set_connection_message(_message_activity_id, "")
	_message_activity_id = activity_id
	_activity_hud.set_connection_message(activity_id, message)


# The activity lifecycle: each phase has declared entry actions, run once
# when the phase (or the selected activity) changes, and every snapshot
# re-syncs the rules and HUD that follow from the phase.
#
# | Phase     | On entry                                                     |
# | --------- | ------------------------------------------------------------ |
# | selection | leave overrides, Windward Circuit, steady wind, Daily label  |
# | countdown | fix the session, its course, then start the attempt          |
# | play      | reset to the start, then start a Skill trial                 |
# | results   | stop a Skill trial                                           |
#
# Starting an attempt (a countdown, or R in a local activity) is one path,
# _start_attempt: the same pinned weather, sea, light and shift pattern each
# time.
func _apply_snapshot(next: Dictionary) -> void:
	_activity_hud.apply_snapshot(next)
	var activity_id := str(next.get("selected_activity_id", ""))
	var activity := ActivityCatalogScript.find(activity_id)
	var phase := str(next.get("phase", "selection"))
	var entering := phase != _previous_phase or activity_id != _previous_activity_id
	if entering:
		if not _conditions_activity_id.is_empty() and (activity_id != _conditions_activity_id or phase == "selection"):
			_restore_conditions()
		# Before the phase's entry: leaving Freeride releases its wind before
		# a Skill trial or Daily Circuit pins its own.
		_sync_freeride_wind(next)
		match phase:
			"selection":
				_enter_selection()
			"countdown":
				_enter_countdown(activity_id)
			"play":
				_enter_play(activity_id, activity)
			_:
				skill_trials.stop()
	_sync_rules(activity_id, activity, phase)
	_previous_activity_id = activity_id
	_previous_phase = phase


func _enter_selection() -> void:
	skill_trials.stop()
	_session = {}
	_select_course(CourseCatalogScript.WINDWARD_CIRCUIT)
	_player.wind_field.set_shift_pattern(WindField.SHIFT_NONE)
	var today := DailyCircuitScript.today()
	var conditions := DailyCircuitScript.conditions(today)
	var light: String = TimeOfDay.NAMES[int(conditions.time_of_day)]
	var shifts := WindField.shift_pattern_title(int(conditions.shift_pattern))
	_activity_hud.set_daily_label("Daily · %s · %s · %s wind" % [DailyCircuitScript.course(today).title, light.to_lower(), shifts])


# Each countdown fixes the session, so a rematch after midnight UTC sails
# the new day's Daily Circuit.
func _enter_countdown(activity_id: String) -> void:
	skill_trials.stop()
	_session = ActivityCatalogScript.session(activity_id, DailyCircuitScript.today())
	_select_course(_session.get("course", CourseCatalogScript.WINDWARD_CIRCUIT))
	_apply_overrides(activity_id)
	_start_attempt()
	# The countdown already shows the start position on the fixed water.
	_reset_player()


func _enter_play(activity_id: String, activity: Dictionary) -> void:
	# A host can move an activity straight to play without a local countdown,
	# and a client can be switched to the host's activity mid-play.
	if _session.is_empty() or activity_id != _previous_activity_id:
		_session = ActivityCatalogScript.session(activity_id, DailyCircuitScript.today())
		_select_course(_session.get("course", CourseCatalogScript.WINDWARD_CIRCUIT))
	if bool(activity.get("freestyle", false)):
		freeride_session.reset()
	# Reset first: a Skill trial's start sets the rider's starting speed.
	_reset_player()
	if bool(activity.get("skill_trial", false)):
		skill_trials.start(activity_id, _trial_best_label(activity_id))


# The rules that follow from the phase, re-applied on every snapshot.
func _sync_rules(activity_id: String, activity: Dictionary, phase: String) -> void:
	var gameplay_active := phase == "play"
	var freestyle := bool(activity.get("freestyle", false))
	var first_ride := gameplay_active and freestyle and _tutorial_session
	_game_hud.set_activity_context(activity_id, phase, first_ride)
	_course_director.set_activity_enabled(gameplay_active and (bool(activity.get("times_course", false)) or first_ride))
	_player.set_freestyle_enabled(gameplay_active and freestyle)
	if _freeride_tracking != (gameplay_active and freestyle):
		_freeride_tracking = gameplay_active and freestyle
		_publish_freeride_session(true)
	if gameplay_active:
		PauseScript.release_for(self, PauseScript.ACTIVITY)
	else:
		PauseScript.hold_for(self, PauseScript.ACTIVITY)


# Pins what every attempt at this session starts from: the fixed weather,
# sea and light of a Daily Circuit or Skill trial, and the shift pattern
# from its start.
func _start_attempt() -> void:
	var conditions: Dictionary = _session.get("conditions", {})
	if not conditions.is_empty():
		var field: WindField = _player.wind_field
		var weather := _weather_director()
		if weather != null:
			weather.start_fixed_weather(int(conditions.weather_seed), float(conditions.weather_start_seconds), conditions.weather)
			field.start_fixed_conditions(weather.weather_snapshot(), int(conditions.sea_condition))
		else:
			var pinned: Dictionary = field.weather.duplicate()
			pinned.merge(conditions.weather, true)
			field.start_fixed_conditions(pinned, int(conditions.sea_condition))
		var style := _style_director()
		if style != null:
			style.set_time_of_day_override(int(conditions.get("time_of_day", -1)))
	_player.wind_field.set_shift_pattern(int(_session.get("shift_pattern", WindField.SHIFT_NONE)))


func _on_settings_changed(_snapshot: Dictionary) -> void:
	_sync_freeride_wind()


# Freeride sails the player's wind choice (GameSettings.freeride_wind) from its
# countdown to its end, solo or as a room's host, whose wind its clients sail
# with the rest of the host's weather. A fixed strength pins the wind through
# the fixed-weather path. From the countdown it starts fully in place on the
# player's own sea; changed during play, the wind eases to it as weather does,
# and Changing weather resumes the player's weather where it paused.
func _sync_freeride_wind(state: Dictionary = {}) -> void:
	if controller == null:
		return
	if state.is_empty():
		state = controller.snapshot()
	var phase := str(state.get("phase", "selection"))
	var activity := ActivityCatalogScript.find(str(state.get("selected_activity_id", "")))
	var settings := get_node_or_null("/root/GameSettings")
	var choice := FreerideWind.CHANGING
	if settings != null and bool(activity.get("wind_choice", false)) and phase in ["countdown", "play"] and not _room_client:
		choice = FreerideWind.clamp_choice(int(settings.freeride_wind))
	var weather := _weather_director()
	if choice == _freeride_wind or weather == null:
		return
	_freeride_wind = choice
	if not FreerideWind.is_fixed(choice):
		weather.stop_fixed_weather()
		return
	weather.start_fixed_weather(FreerideWind.WEATHER_SEED, 0.0, FreerideWind.overrides(choice))
	if phase == "countdown":
		var field: WindField = _player.wind_field
		field.start_fixed_conditions(weather.weather_snapshot(), -1, field.simulation_time_seconds)


# Pressing R in a local activity restarts the attempt as a rematch would: the
# lap and Skill trial restart on run_reset, and the conditions restart here.
# Resets this director makes itself, and an authority match's respawns, do not.
func _on_run_reset() -> void:
	# Every reset teleports the rider: the jump counts for nothing.
	freeride_session.observe_reset()
	if _resetting or controller == null:
		return
	var state: Dictionary = controller.snapshot()
	if str(state.get("phase", "")) != "play" or _session.is_empty():
		return
	if bool(ActivityCatalogScript.find(str(state.get("selected_activity_id", ""))).get("authority_backed", false)):
		return
	_start_attempt()
	# The reset placed the rider on the old clock's sea. Place them again on
	# the restarted one, as the countdown does. The lap and Skill trial simply
	# restart once more on this reset's run_reset.
	_reset_player()


# The session's course is timed and shown from its own start. The menu shows
# the Windward Circuit.
func _select_course(next: CourseDefinition) -> void:
	if next == _course_director.course:
		return
	_course_director.set_course(next)
	_player.set_spawn_transform(next.spawn_transform(_home_spawn))
	_reset_player()


# Applies the session's player overrides while its countdown holds the world
# paused: a borrowed board, its own start and its own record. The pinned
# weather, sea and light are part of each attempt (_start_attempt).
func _apply_overrides(activity_id: String) -> void:
	if not ActivityCatalogScript.overrides_player(_session):
		return
	_conditions_activity_id = activity_id
	var board := int(_session.board)
	if board >= 0:
		_player.lend_board(board)
	else:
		_player.return_board()
	var spawn: Vector4 = _session.spawn
	if spawn.is_finite():
		_player.set_spawn_transform(Transform3D(Basis(Vector3.UP, deg_to_rad(spawn.w)), Vector3(spawn.x, spawn.y, spawn.z)))
	_course_director.set_record_id(str(_session.record_id))


# Leaving a session with overrides returns the player's own weather, where
# their provider paused, their sea setting, light, board, the course start and
# the course's own record.
func _restore_conditions() -> void:
	_conditions_activity_id = ""
	var weather := _weather_director()
	if weather != null:
		weather.stop_fixed_weather()
	_player.wind_field.stop_fixed_conditions()
	_player.return_board()
	var style := _style_director()
	if style != null:
		style.set_time_of_day_override(-1)
	_player.set_spawn_transform(_course_director.course.spawn_transform(_home_spawn))
	_course_director.set_record_id("")


func _on_skill_trial_finished(result: Dictionary) -> void:
	var trial_id := str(result.trial_id)
	var passed := bool(result.passed)
	var new_best := false
	if passed:
		if _profile_director != null:
			new_best = _profile_director.observe_skill_trial(trial_id, float(result.score))
		elif SkillTrialDirectorScript.is_better(trial_id, float(result.score), float(_session_trial_bests.get(trial_id, 0.0))):
			_session_trial_bests[trial_id] = float(result.score)
			new_best = true
	var summary := str(result.summary)
	if new_best:
		summary += " New best!"
	else:
		summary += " Best: %s." % _trial_best_label(trial_id)
	controller.observe_trial_result(trial_id, passed, summary)


func _trial_best_label(trial_id: String) -> String:
	var best := float(_session_trial_bests.get(trial_id, 0.0))
	if _profile_director != null:
		best = _profile_director.skill_trial_best(trial_id)
	return SkillTrialDirectorScript.format_score(trial_id, best) if best > 0.0 else "not passed yet"


func _weather_director() -> WeatherDirector:
	return get_tree().get_first_node_in_group("weather_director") as WeatherDirector if is_inside_tree() else null


func _style_director() -> StyleDirector:
	return get_tree().get_first_node_in_group("style_director") as StyleDirector if is_inside_tree() else null


func _reset_player() -> void:
	if _player != null and is_instance_valid(_player):
		_resetting = true
		_player.reset_to_spawn()
		_resetting = false
