class_name PlaytestSession
extends RefCounted

## Local-only, anonymous evidence for a single observed first-play session.
## Callers supply elapsed milliseconds so the model stays deterministic and
## does not depend on wall-clock or engine state.

const SCHEMA_VERSION := 2
const DEFAULT_PATH := "user://playtest_session.json"
const MILESTONES := [
	"accelerate",
	"tack",
	"recover",
	"gate",
	"event_finish",
	"trick",
]

var _path: String
var _first_success_ms: Dictionary = {}
# Maps wipeout reason to count so handling feedback shows what knocked riders off.
var _wipeouts: Dictionary = {}


func _init(path: String = DEFAULT_PATH) -> void:
	_path = path
	reset()


## Clears all recorded milestone timestamps and wipeout counts.
func reset() -> void:
	_first_success_ms.clear()
	_wipeouts.clear()
	for milestone in MILESTONES:
		_first_success_ms[milestone] = null


## Records the first completion time in milliseconds for milestone.
## Returns false if milestone is unknown, elapsed_ms is negative, or already recorded.
func observe(milestone: String, elapsed_ms: int) -> bool:
	if milestone not in MILESTONES or elapsed_ms < 0:
		return false
	if _first_success_ms[milestone] != null:
		return false
	_first_success_ms[milestone] = elapsed_ms
	return true


## Increments the wipeout count for reason (defaulting to "Wipeout" when empty).
func observe_wipeout(reason: String) -> void:
	var key := reason if not reason.is_empty() else "Wipeout"
	_wipeouts[key] = int(_wipeouts.get(key, 0)) + 1


## Returns the first recorded timestamp in milliseconds for milestone, or null.
func first_success_ms(milestone: String) -> Variant:
	if milestone not in MILESTONES:
		return null
	return _first_success_ms[milestone]


## Returns the first milestone in MILESTONES that has not been achieved, or empty string.
func failure_point() -> String:
	for milestone in MILESTONES:
		if _first_success_ms[milestone] == null:
			return milestone
	return ""


## Returns true once every milestone in MILESTONES has been achieved.
func is_complete() -> bool:
	return failure_point().is_empty()


## Builds a detached summary report of milestone timings and wipeout counts.
func report() -> Dictionary:
	var milestone_evidence := {}
	for milestone in MILESTONES:
		milestone_evidence[milestone] = {
			"first_success_ms": _first_success_ms[milestone],
			"succeeded": _first_success_ms[milestone] != null,
		}
	return {
		"schema_version": SCHEMA_VERSION,
		"complete": is_complete(),
		"failure_point": failure_point(),
		"milestone_order": MILESTONES.duplicate(),
		"milestones": milestone_evidence,
		"wipeouts": _wipeouts.duplicate(),
	}


## Writes the current session report as formatted JSON to the configured path.
func save() -> bool:
	if _path.is_empty():
		return false
	var absolute_path := ProjectSettings.globalize_path(_path)
	var directory := absolute_path.get_base_dir()
	if not directory.is_empty():
		var mkdir_error := DirAccess.make_dir_recursive_absolute(directory)
		if mkdir_error != OK and mkdir_error != ERR_ALREADY_EXISTS:
			return false
	var file := FileAccess.open(_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(report(), "\t"))
	file.flush()
	file.close()
	return true
