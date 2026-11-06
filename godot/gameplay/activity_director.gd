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

var controller: RefCounted
var skill_trials: SkillTrialDirectorScript

var _player: Node
var _course_director: Node
var _game_hud: Node
var _activity_hud: Node
var _multiplayer_hud: Node
var _network_bridge: Node
var _previous_activity_id := ""
var _previous_phase := ""
var _connection_setup := false
var _tutorial_session := false
var _tutorial_starting := false
## The activity whose session overrides (wind, sea, light, board, spawn and
## record) are in place, if any.
var _conditions_activity_id := ""
## The selected activity's ActivityCatalog.session, fixed at its countdown.
var _session: Dictionary = {}
var _home_spawn := Transform3D.IDENTITY
var _profile_director: Node
## Session bests when no profile is attached.
var _session_trial_bests: Dictionary = {}


func configure(
	player: Node,
	course_director: Node,
	game_hud: Node,
	activity_hud: Node,
	multiplayer_hud: Node,
	network_bridge: Node
) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_player = player
	_course_director = course_director
	_game_hud = game_hud
	_activity_hud = activity_hud
	_multiplayer_hud = multiplayer_hud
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
	controller.changed.connect(_on_activity_changed)
	_connect_hud()
	_connect_runtime()
	_apply_snapshot(controller.snapshot())


func _process(_delta: float) -> void:
	if controller == null:
		return
	var now_ms := Time.get_ticks_msec()
	# Settings, the Rider Lab or photo mode opened mid-countdown hold it, so
	# the attempt does not start behind the menu.
	if PauseScript.held_by_player_for(self):
		controller.hold_countdown(now_ms)
	else:
		controller.resume_countdown(now_ms)
	controller.tick(now_ms)


func snapshot() -> Dictionary:
	return controller.snapshot() if controller != null else {}


## Skill trial bests come from, and are saved to, the player's profile.
func set_profile_director(profile_director: Node) -> void:
	_profile_director = profile_director


## Public coordination seam used by the tutorial and observed-playtest flows.
func start_first_ride() -> void:
	_on_tutorial_requested()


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


func _connect_runtime() -> void:
	var events := get_node_or_null("/root/GameEvents")
	if events != null and not events.lap_completed.is_connected(_on_lap_completed):
		events.lap_completed.connect(_on_lap_completed)
	if not _network_bridge.match_updated.is_connected(_on_match_updated):
		_network_bridge.match_updated.connect(_on_match_updated)
	if not _network_bridge.activity_status_changed.is_connected(_on_activity_status_changed):
		_network_bridge.activity_status_changed.connect(_on_activity_status_changed)


func _on_solo_requested(activity_id: String) -> void:
	if not _tutorial_starting:
		_tutorial_session = false
	if not controller.select(activity_id):
		return
	if not controller.start_selected("solo", Time.get_ticks_msec()):
		return
	_connection_setup = false
	_activity_hud.visible = true
	if bool(ActivityCatalogScript.find(activity_id).get("authority_backed", false)):
		if not _network_bridge.start_solo_activity(activity_id):
			controller.exit_to_selection()
			_activity_hud.set_connection_message(activity_id, "Could not start the local activity.")


func _on_multiplayer_requested(activity_id: String) -> void:
	_tutorial_session = false
	if not controller.select(activity_id):
		return
	if not controller.start_selected("multiplayer", Time.get_ticks_msec()):
		return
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
	_tutorial_session = false
	_connection_setup = false
	_network_bridge.go_offline()
	controller.exit_to_selection()
	_activity_hud.visible = true
	_reset_player()


func _on_finish_requested() -> void:
	controller.finish_local("Freeride session complete.")


func _on_tutorial_requested() -> void:
	_tutorial_session = true
	_tutorial_starting = true
	_game_hud.restart_tutorial()
	_on_solo_requested("freeride")
	_tutorial_starting = false


func _on_lap_completed(_lap_number: int, lap_seconds: float, best_seconds: float, personal_best: bool) -> void:
	controller.observe_local_lap(lap_seconds, best_seconds, personal_best)


func _on_match_updated(match: Dictionary, snapshot: Dictionary) -> void:
	controller.observe_match(match, int(snapshot.get("server_time_ms", Time.get_ticks_msec())))


func _on_activity_status_changed(status: String, detail: String) -> void:
	var selected_id := str(controller.snapshot().get("selected_activity_id", ""))
	if not selected_id.is_empty():
		_activity_hud.set_connection_message(selected_id, detail)
	if status in ["local", "hosting", "connected"]:
		_connection_setup = false
		_activity_hud.visible = true
	elif status == "offline" and _connection_setup:
		_connection_setup = false
		controller.exit_to_selection()
		_activity_hud.visible = true


func _on_activity_changed(next: Dictionary) -> void:
	_apply_snapshot(next)


func _apply_snapshot(next: Dictionary) -> void:
	_activity_hud.apply_snapshot(next)
	var activity_id := str(next.get("selected_activity_id", ""))
	var activity := ActivityCatalogScript.find(activity_id)
	var phase := str(next.get("phase", "selection"))
	var gameplay_active := phase == "play"
	var freestyle := bool(activity.get("freestyle", false))
	var tutorial_active := gameplay_active and freestyle and _tutorial_session
	var entering := phase != _previous_phase or activity_id != _previous_activity_id
	if not _conditions_activity_id.is_empty() and (activity_id != _conditions_activity_id or phase == "selection"):
		_restore_conditions()
	# Each countdown fixes the session, so a rematch after midnight UTC sails
	# the new day's Daily.
	if phase == "selection":
		_session = {}
	elif entering and (phase == "countdown" or _session.is_empty() or activity_id != _previous_activity_id):
		_session = ActivityCatalogScript.session(activity_id, DailyCircuitScript.today())
	if entering:
		_select_course(_session.get("course", CourseCatalogScript.WINDWARD_CIRCUIT))
	if phase == "countdown" and entering:
		_apply_conditions(activity_id)
		_player.wind_field.set_shift_pattern(int(_session.shift_pattern))
	elif phase == "selection" and entering:
		_player.wind_field.set_shift_pattern(WindField.SHIFT_NONE)
	if phase == "selection" and _activity_hud.has_method("set_daily_label"):
		var today := DailyCircuitScript.today()
		var conditions := DailyCircuitScript.conditions(today)
		var light: String = TimeOfDay.NAMES[int(conditions.time_of_day)]
		var shifts := WindField.shift_pattern_title(int(conditions.shift_pattern))
		_activity_hud.set_daily_label("Daily · %s · %s · %s wind" % [DailyCircuitScript.course(today).title, light.to_lower(), shifts])
	_game_hud.set_activity_context(activity_id, phase, tutorial_active)
	_course_director.set_activity_enabled(gameplay_active and (bool(activity.get("times_course", false)) or tutorial_active))
	_player.set_freestyle_enabled(gameplay_active and freestyle)
	if not gameplay_active:
		skill_trials.stop()
	if gameplay_active and entering:
		if bool(activity.get("skill_trial", false)):
			skill_trials.start(activity_id, _trial_best_label(activity_id))
		_reset_player()
	if phase == "play":
		PauseScript.release_for(self, PauseScript.ACTIVITY)
	else:
		PauseScript.hold_for(self, PauseScript.ACTIVITY)
	_previous_activity_id = activity_id
	_previous_phase = phase


## The session's course is timed and shown from its own start; the menu shows
## the Windward Circuit.
func _select_course(next: CourseDefinition) -> void:
	if next == _course_director.course:
		return
	_course_director.set_course(next)
	_player.set_spawn_transform(next.spawn_transform(_home_spawn))
	_reset_player()


## Applies the session's overrides while its countdown holds the world paused,
## so each attempt starts from the same conditions: fixed wind, sea and light,
## a borrowed board, its own start and its own record.
func _apply_conditions(activity_id: String) -> void:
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
	var conditions: Dictionary = _session.conditions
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
	# The countdown already shows the start position on the fixed water.
	_reset_player()


## Leaving a session with overrides returns the player's own weather, where
## their provider paused, their sea setting, light, board, the course start and
## the course's own record.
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
	if _player != null and is_instance_valid(_player) and _player.has_method("reset_to_spawn"):
		_player.reset_to_spawn()
