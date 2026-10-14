class_name AudioTuning
extends RefCounted

## Playtest-tunable event-to-sound mapping and mix levels. Each game event maps
## to one synthesized cue with volume and pitch multipliers on top of the
## AudioDirector's own emphasis; mix levels scale music stems and ambience.
## Defaults reproduce the shipped sound. Edits apply live and can be saved to
## user://, or exported as JSON to paste back into these defaults.

signal changed()

const SAVE_PATH := "user://audio_tuning.json"
const FORMAT_VERSION := 1

## id, readable event, GameEvents trigger, sound-design note, default cue.
const EVENTS: Array[Dictionary] = [
	{"id": "wind.gust", "group": "Wind & board", "label": "Gust arrives", "trigger": "gust_arrived", "note": "Airy whoosh, louder for stronger gusts", "cue": "gust"},
	{"id": "board.plane_entry", "group": "Wind & board", "label": "Board gets on the plane", "trigger": "planing_changed(true)", "note": "Rushing hiss as the hull frees", "cue": "plane_entry"},
	{"id": "board.plane_exit", "group": "Wind & board", "label": "Board drops off the plane", "trigger": "planing_changed(false)", "note": "Low settling bump", "cue": "plane_exit"},
	{"id": "rig.pump", "group": "Wind & board", "label": "Sail pump", "trigger": "sail_pumped", "note": "Short cloth pull, fuller for deeper reaches", "cue": "pump"},
	{"id": "rig.harness_hook", "group": "Wind & board", "label": "Hooks into the harness", "trigger": "harness_hooked(true)", "note": "Bright clack of the hook on the line", "cue": "harness"},
	{"id": "rig.harness_unhook", "group": "Wind & board", "label": "Unhooks from the harness", "trigger": "harness_hooked(false)", "note": "Softer, lower flick as the line falls free", "cue": "harness"},
	{"id": "air.jump", "group": "Air", "label": "Jump takeoff", "trigger": "jump_started", "note": "Rising pop", "cue": "jump"},
	{"id": "air.water_impact", "group": "Air", "label": "Touchdown on water", "trigger": "water_impact", "note": "Thump scaled by closing speed", "cue": "landing"},
	{"id": "crash.wipeout", "group": "Crash & recovery", "label": "Wipeout", "trigger": "wipeout_started", "note": "Heavy splash scaled by sail force", "cue": "wipeout"},
	{"id": "recovery.treading", "group": "Crash & recovery", "label": "Rider in the water", "trigger": "recovery_phase_changed(treading)", "note": "Body splash", "cue": "water_entry"},
	{"id": "recovery.climbing", "group": "Crash & recovery", "label": "Climbing back aboard", "trigger": "recovery_phase_changed(climbing)", "note": "Hopeful upward blip", "cue": "reboard"},
	{"id": "course.gate", "group": "Course", "label": "Gate cleared", "trigger": "gate_cleared", "note": "Bright chime, rises through the lap", "cue": "gate_clear"},
	{"id": "course.lap", "group": "Course", "label": "Lap completed", "trigger": "lap_completed", "note": "Long rising sweep, louder on a best", "cue": "lap_complete"},
	{"id": "trick.land", "group": "Tricks", "label": "Trick landed", "trigger": "trick_landed", "note": "Reward sweep, brighter for combos", "cue": "trick_land"},
	{"id": "trick.bail", "group": "Tricks", "label": "Trick bailed", "trigger": "trick_bailed", "note": "Falling scuff", "cue": "trick_bail"},
	{"id": "grind.lock", "group": "Tricks", "label": "Rail lock-on", "trigger": "grind_started", "note": "Metallic downward clack", "cue": "grind_lock"},
	{"id": "grind.end", "group": "Tricks", "label": "Rail exit with score", "trigger": "grind_ended", "note": "Upward release", "cue": "grind_end"},
	{"id": "trick.signature", "group": "Tricks", "label": "Signature trick starts", "trigger": "signature_trick_started", "note": "Big wide sweep", "cue": "signature"},
]

## id, group, label, default linear level.
const MIX: Array[Dictionary] = [
	{"id": "music.master", "group": "Music", "label": "Music overall", "level": 0.55},
	{"id": "music.pad", "group": "Music", "label": "Pad (always)", "level": 0.7},
	{"id": "music.bass", "group": "Music", "label": "Bass (planing)", "level": 0.8},
	{"id": "music.drums", "group": "Music", "label": "Drums (planing)", "level": 0.7},
	{"id": "music.gust", "group": "Music", "label": "Gust swell (gust strength)", "level": 0.6},
	{"id": "music.lead", "group": "Music", "label": "Lead (trick combo)", "level": 0.6},
	{"id": "ambience.surf", "group": "Ambience", "label": "Surf on shores and reef", "level": 0.7},
	{"id": "ambience.birds", "group": "Ambience", "label": "Seabirds over islands", "level": 0.5},
	{"id": "ambience.whistle", "group": "Ambience", "label": "Rig whistle (apparent wind)", "level": 0.45},
]

## event id -> {"cue": String, "volume": float, "pitch": float}
var events: Dictionary = {}
## mix id -> linear level
var mix: Dictionary = {}

func _init() -> void:
	reset()

func reset() -> void:
	events.clear()
	for row in EVENTS:
		events[row.id] = {"cue": row.cue, "volume": 1.0, "pitch": 1.0}
	mix.clear()
	for row in MIX:
		mix[row.id] = float(row.level)
	changed.emit()

func event(id: String) -> Dictionary:
	return events.get(id, {"cue": "", "volume": 1.0, "pitch": 1.0})

func set_event(id: String, key: String, value: Variant) -> void:
	if not events.has(id) or not events[id].has(key):
		return
	events[id][key] = str(value) if key == "cue" else clampf(float(value), 0.0, 4.0)
	changed.emit()

func level(id: String) -> float:
	return float(mix.get(id, 1.0))

func set_level(id: String, value: float) -> void:
	if not mix.has(id):
		return
	mix[id] = clampf(value, 0.0, 2.0)
	changed.emit()

func mapped_count() -> int:
	var count := 0
	for id in events:
		if not String(events[id].cue).is_empty():
			count += 1
	return count

func to_dict() -> Dictionary:
	return {"version": FORMAT_VERSION, "events": events.duplicate(true), "mix": mix.duplicate()}

## Applies known keys only, so a file from an older build keeps new defaults.
func apply_dict(data: Dictionary) -> void:
	var saved_events: Dictionary = data.get("events", {}) if data.get("events") is Dictionary else {}
	for id in saved_events:
		if events.has(id) and saved_events[id] is Dictionary:
			var row: Dictionary = saved_events[id]
			events[id].cue = String(row.get("cue", events[id].cue))
			events[id].volume = clampf(float(row.get("volume", events[id].volume)), 0.0, 4.0)
			events[id].pitch = clampf(float(row.get("pitch", events[id].pitch)), 0.0, 4.0)
	var saved_mix: Dictionary = data.get("mix", {}) if data.get("mix") is Dictionary else {}
	for id in saved_mix:
		if mix.has(id):
			mix[id] = clampf(float(saved_mix[id]), 0.0, 2.0)
	changed.emit()

func to_json() -> String:
	return JSON.stringify(to_dict(), "\t", false)

func save_file(path := SAVE_PATH) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(to_json())
	return OK

## Returns false when the file is missing or unreadable; tuning is unchanged.
func load_file(path := SAVE_PATH) -> bool:
	if not FileAccess.file_exists(path):
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not parsed is Dictionary:
		return false
	apply_dict(parsed)
	return true
