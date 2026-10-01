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
# Wipeout reason -> count, so handling feedback shows what knocked riders off.
var _wipeouts: Dictionary = {}


func _init(path: String = DEFAULT_PATH) -> void:
	_path = path
	reset()


func reset() -> void:
	_first_success_ms.clear()
	_wipeouts.clear()
	for milestone in MILESTONES:
		_first_success_ms[milestone] = null


func observe(milestone: String, elapsed_ms: int) -> bool:
	if milestone not in MILESTONES or elapsed_ms < 0:
		return false
	if _first_success_ms[milestone] != null:
		return false
	_first_success_ms[milestone] = elapsed_ms
	return true


func observe_wipeout(reason: String) -> void:
	var key := reason if not reason.is_empty() else "Wipeout"
	_wipeouts[key] = int(_wipeouts.get(key, 0)) + 1


func first_success_ms(milestone: String) -> Variant:
	if milestone not in MILESTONES:
		return null
	return _first_success_ms[milestone]


func failure_point() -> String:
	for milestone in MILESTONES:
		if _first_success_ms[milestone] == null:
			return milestone
	return ""


func is_complete() -> bool:
	return failure_point().is_empty()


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
		"wipeouts": _wipeouts,
	}.duplicate(true)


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
