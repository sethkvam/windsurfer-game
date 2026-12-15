extends RefCounted

## Every activity, declared once: what the selector shows, which play modes it
## supports, which local rules it runs, and the session conditions it brings.
## ActivityController, ActivityDirector, the network bridge, and the HUD read
## activities from here instead of keeping their own lists.
##
## Capabilities on each declaration:
## - `authority_backed`: a host-owned match, while everything else runs solo.
## - `match_mode`: the host match mode it follows online, when it has one.
## - `times_course`: CourseDirector times gates during play.
## - `lap_records`: a lap ends the attempt in results, under the course card.
## - `freestyle`: Freeride trick rules apply.
## - `skill_trial`: SkillTrialDirector judges the attempt.
## - `records_per_day`: its record is the UTC day's (the Daily Circuit).
## - `wind_choice`: it sails the player's FreerideWind choice (Freeride).

const CourseCatalogScript := preload("res://gameplay/courses/course_catalog.gd")
const DailyCircuitScript := preload("res://gameplay/daily_circuit.gd")
const SkillTrialDirectorScript := preload("res://gameplay/skill_trial_director.gd")


## Every activity in selector order, Skill trials last. Fresh dictionaries
## each call, so callers cannot change the declarations.
static func all() -> Array:
	var activities := [
		_activity("freeride", "Freeride", "Sail and explore with no time limit.", "1–8 riders", {
			"multiplayer_supported": true,
			"match_mode": "open-world",
			"freestyle": true,
			"wind_choice": true,
		}),
		_course(CourseCatalogScript.WINDWARD_CIRCUIT, "Clear the course and set a faster lap.", {
			"daily_activity_id": DailyCircuitScript.ACTIVITY_ID,
		}),
		_course(CourseCatalogScript.DOWNWIND_SLALOM, "Blast down the broad reaches and gybe at every gate.", {}),
		# Started from the Windward Circuit card rather than listed on its own.
		_activity(DailyCircuitScript.ACTIVITY_ID, "Daily Circuit", "Today's course in today's wind and sea, the same for every rider.", "Solo time trial", {
			"listed": false,
			"times_course": true,
			"lap_records": true,
			"records_per_day": true,
		}),
		_match("gale-run", "Gale Run", "Race the wind through a competitive run.", "1+ riders; bots supported", {
			"shift_pattern": WindField.SHIFT_OSCILLATING,
		}),
		_match("storm-crown", "Storm Crown", "Hold the crown zone through shifting storms.", "1+ riders; bots supported", {}),
		_match("warboard", "Warboard", "Outmaneuver a rival on the tactical board.", "2 seats; bot opponent supported", {}),
	]
	for trial: Dictionary in SkillTrialDirectorScript.TRIALS:
		activities.append(_activity(str(trial.id), str(trial.title), str(trial.objective), "Skill trial · %d s limit" % int(trial.limit_seconds), {
			"group": "skill-trial",
			"start_label": "Start",
			"skill_trial": true,
			"times_course": str(trial.goal) == "gates",
		}))
	return activities


## The activity declared as `activity_id`, or an empty dictionary.
static func find(activity_id: String) -> Dictionary:
	for activity: Dictionary in all():
		if str(activity.id) == activity_id:
			return activity
	return {}


## Returns the display title for `activity_id`, falling back to its capitalized id.
static func title(activity_id: String) -> String:
	var activity := find(activity_id)
	return str(activity.title) if not activity.is_empty() else activity_id.capitalize()


## Returns the session configuration for `activity_id` on `date` (UTC YYYY-MM-DD):
## - `course`: the course timed and shown (Windward Circuit by default).
## - `record_id`: its record and ghost key, or empty for the course's own.
## - `conditions`: fixed weather, sea, and time of day in DailyCircuit's shape,
##   or empty to keep the player's own.
## - `board`: a BoardTypes index lent for the session, or -1 for the player's kit.
## - `spawn`: x, y, z, and yaw in degrees, or Vector4.INF for the course's start.
## - `shift_pattern`: the WindField shift pattern from each countdown.
static func session(activity_id: String, date: String) -> Dictionary:
	var activity := find(activity_id)
	var result := {
		"course": CourseCatalogScript.find(activity_id),
		"record_id": "",
		"conditions": {},
		"board": -1,
		"spawn": Vector4.INF,
		"shift_pattern": int(activity.get("shift_pattern", WindField.SHIFT_NONE)),
	}
	if bool(activity.get("records_per_day", false)):
		result.course = DailyCircuitScript.course(date)
		result.record_id = DailyCircuitScript.record_id(date)
		result.conditions = DailyCircuitScript.conditions(date)
		result.shift_pattern = int(result.conditions.shift_pattern)
	elif bool(activity.get("skill_trial", false)):
		# A trial times gates under its own record, so no course best or ghost
		# appears.
		var trial := SkillTrialDirectorScript.trial(activity_id)
		result.record_id = activity_id
		result.conditions = trial.conditions
		result.board = int(trial.get("board", -1))
		result.spawn = trial.get("spawn", Vector4.INF)
	if result.course == null:
		result.course = CourseCatalogScript.WINDWARD_CIRCUIT
	return result


## Whether a session overrides anything the player chose for themselves.
static func overrides_player(session_value: Dictionary) -> bool:
	return not (session_value.conditions as Dictionary).is_empty() or not str(session_value.record_id).is_empty() or int(session_value.board) >= 0 or (session_value.spawn as Vector4).is_finite()


static func _course(course: CourseDefinition, objective: String, extra: Dictionary) -> Dictionary:
	extra.merge({
		"times_course": true,
		"lap_records": true,
		"shift_pattern": WindField.SHIFT_OSCILLATING,
	})
	return _activity(course.id, course.title, objective, "Solo time trial", extra)


static func _match(id: String, title_text: String, objective: String, requirement: String, extra: Dictionary) -> Dictionary:
	extra.merge({
		"multiplayer_supported": true,
		"authority_backed": true,
		"match_mode": id,
	})
	return _activity(id, title_text, objective, requirement, extra)


static func _activity(id: String, title_text: String, objective: String, requirement: String, extra: Dictionary) -> Dictionary:
	var activity := {
		"id": id,
		"title": title_text,
		"short_objective": objective,
		"player_requirement_label": requirement,
		"solo_supported": true,
		"multiplayer_supported": false,
		"authority_backed": false,
	}
	activity.merge(extra, true)
	return activity
