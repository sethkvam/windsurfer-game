class_name SpringFollowCamera
extends Node3D

var target: Node3D
var follow_distance := 10.5
var follow_height := 4.6
var look_ahead := 5.5
var position_response := 7.0
var look_response := 9.0
var _look_point := Vector3.ZERO

func configure(target_node: Node3D) -> void:
	target = target_node

func _ready() -> void:
	top_level = true
	var camera := Camera3D.new()
	camera.name = "ChaseCamera"
	camera.fov = 67.0
	camera.current = true
	add_child(camera)
	if is_instance_valid(target):
		_snap_to_target()

func _process(delta: float) -> void:
	if not is_instance_valid(target):
		return
	var forward := -target.global_transform.basis.z.normalized()
	var speed: float = target.velocity.length() if target is CharacterBody3D else 0.0
	var speed_pullback := clampf(speed * 0.055, 0.0, 1.8)
	var desired_position := target.global_position - forward * (follow_distance + speed_pullback) + Vector3.UP * follow_height
	var desired_look := target.global_position + forward * (look_ahead + speed * 0.12) + Vector3.UP * 0.8
	var position_weight := 1.0 - exp(-position_response * delta)
	var look_weight := 1.0 - exp(-look_response * delta)
	global_position = global_position.lerp(desired_position, position_weight)
	_look_point = _look_point.lerp(desired_look, look_weight)
	look_at(_look_point, Vector3.UP)

func _snap_to_target() -> void:
	var forward := -target.global_transform.basis.z.normalized()
	global_position = target.global_position - forward * follow_distance + Vector3.UP * follow_height
	_look_point = target.global_position + forward * look_ahead + Vector3.UP * 0.8
	look_at(_look_point, Vector3.UP)
