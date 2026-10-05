extends Node

## Shared base for suite tests. `res://tests/run_tests.gd` discovers every
## script under `res://tests/` that extends this one and runs them in a single
## Godot process. The members below mirror the SceneTree API the tests were
## written against, so a test body reads like a standalone `--script`:
## `_initialize()` starts it, `root`, `process_frame`, `physics_frame` and
## `paused` reach the shared tree, and `quit(code)` reports its result.

var root: Window
var process_frame: Signal
var physics_frame: Signal
var paused: bool:
	get:
		return get_tree().paused
	set(value):
		get_tree().paused = value
## -1 until the test calls quit(); then its exit code (0 passes).
var exit_code := -1


func _enter_tree() -> void:
	var tree := get_tree()
	root = tree.root
	process_frame = tree.process_frame
	physics_frame = tree.physics_frame


func _initialize() -> void:
	pass


func quit(code: int = 0) -> void:
	if exit_code < 0:
		exit_code = code


func get_root() -> Window:
	return root


func get_nodes_in_group(group: StringName) -> Array[Node]:
	return get_tree().get_nodes_in_group(group)


func create_timer(time_sec: float, process_always := true, process_in_physics := false, ignore_time_scale := false) -> SceneTreeTimer:
	return get_tree().create_timer(time_sec, process_always, process_in_physics, ignore_time_scale)
