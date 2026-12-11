class_name SkillTrialDirector
extends Node

## Runs one Skill trial at a time: a short objective sailed in fixed
## conditions and judged from GameEvents as the rider sails. ActivityDirector
## applies a trial's conditions and spawn, starts it when play begins and turns
## `finished` into the activity result. A board reset restarts the attempt.

## Emitted when the active Skill trial passes, fails, or runs out of time.
signal finished(result: Dictionary)

const PersonalRecordsScript := preload("res://core/personal_records.gd")
const GameEventsScript := preload("res://core/game_events.gd")

## Authored Skill trials in selector order. `conditions` uses DailyCircuit's
## shape (weather seed, start time, pinned weather fields, and sea condition).
## `spawn` is x, y, z, and yaw in degrees, and `start_speed_mps` launches the
## board along it. `goal` picks the pass condition, `score` is `"exit_speed"`
## (higher is better) or `"seconds"` (lower is better), and an optional `board`
## index lends that board for the trial.
const TRIALS := [
	{
		"id": "trial-carve-gybe",
		"title": "Carve gybe on the plane",
		"objective": "You start planing on a reach. Bear away and gybe without dropping off the plane.",
		"goal": "planing_gybe",
		"score": "exit_speed",
		"limit_seconds": 25.0,
		# A broad reach on port tack down open water between the start and
		# the South Islet.
		"spawn": Vector4(30.0, 0.12, -30.0, 150.0),
		"start_speed_mps": 9.0,
		# 10 m/s keeps a committed carve on the plane while a slow one drops off.
		"conditions": {
			"weather_seed": 3101,
			"weather_start_seconds": 0.0,
			"weather": {"wind_mps": 10.0, "wind_from_degrees": 90.0, "gust_delta_mps": 0.5, "gust_period_seconds": 12.0, "direction_variation_degrees": 1.0, "turbulence_mps": 0.3},
			"sea_condition": 1,
		},
	},
	{
		"id": "trial-gust-gates",
		"title": "Gust gates",
		"objective": "Clear the first three Windward Circuit gates in strong, gusty wind.",
		"goal": "gates",
		"gates": 3,
		"score": "seconds",
		# A simple steer-at-the-gate autopilot needs 34 to 45 s.
		"limit_seconds": 60.0,
		# The world start, turned 10 degrees off the dead run so the sail starts
		# on a definite side rather than flipping randomly straight downwind.
		"spawn": Vector4(0.0, 0.12, 18.0, 190.0),
		"conditions": {
			"weather_seed": 2202,
			"weather_start_seconds": 510.0,
			"weather": {"wind_mps": 11.0, "wind_from_degrees": 0.0, "gust_delta_mps": 7.0, "gust_period_seconds": 7.0},
			"sea_condition": 1,
		},
	},
	{
		"id": "trial-pump-to-plane",
		"title": "Pump onto the plane",
		"objective": "Light wind holds the board off the plane. Hold P to reach the rig out and release to pump it in until you plane.",
		"goal": "plane",
		"score": "seconds",
		"limit_seconds": 20.0,
		"spawn": Vector4(30.0, 0.12, -30.0, 180.0),
		"start_speed_mps": 0.0,
		# Marginal light-wind beam reach: 7.5 m/s alone never planes here, while
		# a broad reach has too little drive to plane even when pumped.
		"conditions": {
			"weather_seed": 1301,
			"weather_start_seconds": 0.0,
			"weather": {"wind_mps": 7.5, "wind_from_degrees": 90.0, "gust_delta_mps": 0.0, "direction_variation_degrees": 0.0, "turbulence_mps": 0.0},
			"sea_condition": 0,
		},
	},
	{
		"id": "trial-foil-flight",
		"title": "Fly the foil",
		"objective": "On the hydrofoil, take off and stay flying for 15 s straight. Q lifts the nose, E presses it down.",
		"goal": "foil_flight",
		"flight_seconds": 15.0,
		"score": "seconds",
		"limit_seconds": 60.0,
		"board": BoardTypes.FOIL,
		"spawn": Vector4(30.0, 0.12, -30.0, 180.0),
		"start_speed_mps": 3.0,
		# A light, gusty beam reach: too light to plane a hull, enough to fly,
		# and the gusts lift the foil so the height needs minding.
		"conditions": {
			"weather_seed": 4404,
			"weather_start_seconds": 0.0,
			"weather": {"wind_mps": 8.0, "wind_from_degrees": 90.0, "gust_delta_mps": 2.0, "gust_period_seconds": 9.0, "direction_variation_degrees": 2.0, "turbulence_mps": 0.6},
			"sea_condition": 1,
		},
	},
]

## Active trial definition dictionary, or empty when no Skill trial is running.
var active: Dictionary = {}
## Elapsed time in seconds during the active Skill trial attempt.
var elapsed_seconds := 0.0

var _player: Node
var _best_label := ""
var _planing := false
var _gybing := false
var _gates_cleared := 0
var _flight_seconds := 0.0


## Returns a detached copy of the trial definition for `activity_id`, or empty.
static func trial(activity_id: String) -> Dictionary:
	for entry: Dictionary in TRIALS:
		if entry.id == activity_id:
			return entry.duplicate(true)
	return {}


## Formats `score` in knots or seconds according to `trial_id`'s scoring rule.
static func format_score(trial_id: String, score: float) -> String:
	if higher_is_better(trial_id):
		return "%.1f kn" % (score * GameEventsScript.KNOTS_PER_MPS)
	return PersonalRecordsScript.format_seconds(score)


## Returns true when `score` beats `old_score` for `trial_id`.
static func is_better(trial_id: String, score: float, old_score: float) -> bool:
	return PersonalRecordsScript.is_better(score, old_score, higher_is_better(trial_id))


## Returns true when higher scores are better for `trial_id` (exit speed).
static func higher_is_better(trial_id: String) -> bool:
	return trial(trial_id).get("score", "") == "exit_speed"


## Binds the local rider observed by Skill trial pass and fail conditions.
func configure(player: Node) -> void:
	_player = player


func _ready() -> void:
	var events := get_node_or_null("/root/GameEvents")
	if events == null:
		return
	events.planing_changed.connect(_on_planing_changed)
	events.maneuver_started.connect(_on_maneuver_started)
	events.maneuver_completed.connect(_on_maneuver_completed)
	events.wipeout_started.connect(_on_wipeout_started)
	events.gate_cleared.connect(_on_gate_cleared)
	events.run_reset.connect(_on_run_reset)


## Starts an attempt for `activity_id` and displays `best_label` on the HUD.
func start(activity_id: String, best_label: String = "") -> void:
	active = trial(activity_id)
	_best_label = best_label
	_begin()


## Stops the active Skill trial and clears its HUD state.
func stop() -> void:
	if active.is_empty():
		return
	active = {}
	_publish()


func _begin() -> void:
	elapsed_seconds = 0.0
	_gybing = false
	_gates_cleared = 0
	_flight_seconds = 0.0
	_planing = bool(_player.get("is_planing"))
	var speed := float(active.get("start_speed_mps", 0.0))
	if speed > 0.0:
		_player.velocity = -_player.global_basis.z * speed
	_publish()


func _physics_process(delta: float) -> void:
	if active.is_empty():
		return
	elapsed_seconds += delta
	# A wipeout or reset ends a gybe without a completed or cancelled event.
	if _gybing and int(_player.get("maneuver")) == RiderSim.Maneuver.NONE:
		_gybing = false
	if active.goal == "foil_flight":
		var foil: Hydrofoil = _player.sim.foil if _player.get("sim") != null else null
		_flight_seconds = _flight_seconds + delta if foil != null and foil.is_flying() else 0.0
		if _flight_seconds >= float(active.flight_seconds):
			_finish(true, elapsed_seconds, "Flew %d s straight, done in %s." % [roundi(float(active.flight_seconds)), format_score(active.id, elapsed_seconds)])
			return
	if elapsed_seconds >= float(active.limit_seconds):
		_finish(false, 0.0, "Time's up.")
	else:
		_publish()


func _on_run_reset() -> void:
	if not active.is_empty():
		_begin()


func _on_planing_changed(is_planing: bool) -> void:
	_planing = is_planing
	if active.is_empty():
		return
	if active.goal == "planing_gybe" and not is_planing and _gybing:
		_finish(false, 0.0, "Dropped off the plane mid-gybe.")
	elif active.goal == "plane" and is_planing:
		_finish(true, elapsed_seconds, "Planing after %s." % format_score(active.id, elapsed_seconds))


func _on_maneuver_started(kind: String, _from_tack: String) -> void:
	if active.is_empty() or active.goal != "planing_gybe" or kind != "gybe":
		return
	if not _planing:
		_finish(false, 0.0, "The gybe started off the plane.")
	else:
		_gybing = true


func _on_maneuver_completed(kind: String, _to_tack: String) -> void:
	if active.is_empty() or active.goal != "planing_gybe" or kind != "gybe" or not _gybing:
		return
	var velocity: Vector3 = _player.velocity
	var exit_speed := Vector2(velocity.x, velocity.z).length()
	_finish(true, exit_speed, "Gybed on the plane, exiting at %s." % format_score(active.id, exit_speed))


func _on_wipeout_started(reason: String, _sail_force_n: float) -> void:
	if not active.is_empty() and active.goal == "planing_gybe":
		_finish(false, 0.0, "Wiped out.")
	elif not active.is_empty() and active.goal == "foil_flight":
		_finish(false, 0.0, "Crashed off the foil." if reason == "Breached the foil" else "Wiped out.")


func _on_gate_cleared(gate_index: int, _gate_count: int, _split_seconds: float) -> void:
	if active.is_empty() or active.goal != "gates":
		return
	_gates_cleared = gate_index
	if gate_index >= int(active.gates):
		_finish(true, elapsed_seconds, "Cleared %d gates in %s." % [gate_index, format_score(active.id, elapsed_seconds)])


func _finish(passed: bool, score: float, summary: String) -> void:
	var result := {"trial_id": str(active.id), "title": str(active.title), "passed": passed, "score": score, "summary": summary}
	active = {}
	_publish()
	finished.emit(result)


func _status() -> String:
	match str(active.get("goal", "")):
		"planing_gybe":
			return "GYBING ON THE PLANE" if _gybing else ("PLANING  •  BEAR AWAY TO GYBE" if _planing else "OFF THE PLANE")
		"gates":
			return "GATES %d / %d" % [_gates_cleared, int(active.gates)]
		"plane":
			return "PUMP WITH P  •  NOT PLANING YET"
		"foil_flight":
			return "FLYING %.1f / %d s" % [_flight_seconds, roundi(float(active.flight_seconds))] if _flight_seconds > 0.0 else "ON THE WATER  •  HOLD Q TO FLY"
	return ""


func _publish() -> void:
	var events := get_node_or_null("/root/GameEvents")
	if events == null:
		return
	events.skill_trial_updated.emit({
		"active": not active.is_empty(),
		"elapsed_seconds": elapsed_seconds,
		"limit_seconds": float(active.get("limit_seconds", 0.0)),
		"status": _status(),
		"best_label": _best_label,
	})
