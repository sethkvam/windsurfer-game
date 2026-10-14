class_name RemoteRider
extends Node3D

const Contract := preload("res://network/network_contract.gd")
const HERO_ASSET_PATH := "res://assets/models/windsurfer_hero.glb"

## Presentation-only network proxy. It never reads Input, creates a camera or
## audio player, or participates in physics. Authoritative snapshots supply its
## target world position/yaw and detached identity/health metadata.

signal presentation_changed(metadata: Dictionary)

@export_range(1.0, 30.0, 0.5) var interpolation_rate := 12.0
@export var build_on_ready := true

var _visual_root: Node3D
var _target_position := Vector3.ZERO
var _target_yaw := 0.0
var _target_velocity := Vector3.ZERO
var _has_target := false
var _metadata: Dictionary = {}
## The hero's sail parts and their rigged transforms, scaled to the rider's sail.
var _sail_parts: Dictionary = {}
## The hero's hull and fin, shaped to the rider's board.
var _board_parts: Dictionary = {}


func _ready() -> void:
	set_process(true)
	if build_on_ready:
		build_presentation()


func _process(delta: float) -> void:
	advance_presentation(delta)


## Instantiates only the authored render hierarchy. Any camera, audio, or
## collision node found in a future asset revision is disabled/removed here so
## a remote rider cannot steal local presentation or affect authority physics.
func build_presentation() -> Node3D:
	if is_instance_valid(_visual_root):
		return _visual_root
	_visual_root = Node3D.new()
	_visual_root.name = "RemotePresentation"
	_visual_root.set_meta("remote_rider", true)
	add_child(_visual_root)
	if ResourceLoader.exists(HERO_ASSET_PATH):
		var packed := load(HERO_ASSET_PATH) as PackedScene
		if packed != null:
			var hero := packed.instantiate()
			hero.name = "RemoteWindsurferHero"
			_visual_root.add_child(hero)
			_scrub_local_only_nodes(hero)
			var sail_rig := hero.find_child("SailRig", true, false) as Node3D
			if sail_rig != null:
				_sail_parts = RiderPresentation.sail_part_transforms(sail_rig)
			_board_parts = RiderPresentation.board_part_transforms(hero)
	_apply_metadata_to_presentation()
	return _visual_root


## Immediately releases optional presentation while leaving the proxy safe to
## reuse; a later build_presentation() recreates it.
func clear_presentation() -> void:
	_sail_parts = {}
	_board_parts = {}
	if not is_instance_valid(_visual_root):
		_visual_root = null
		return
	if _visual_root.get_parent() == self:
		remove_child(_visual_root)
	_visual_root.free()
	_visual_root = null


func has_presentation() -> bool:
	return is_instance_valid(_visual_root)


## Applies the player entry from NetworkContract.make_snapshot(). The first
## sample snaps to spawn; later samples interpolate with frame-rate-independent
## exponential position smoothing and shortest-arc yaw smoothing.
func apply_player_snapshot(player_snapshot: Dictionary) -> bool:
	var identity: Variant = player_snapshot.get("identity", null)
	var transform_state: Variant = player_snapshot.get("transform", null)
	var health: Variant = player_snapshot.get("health", null)
	if not identity is Dictionary or not transform_state is Dictionary or not health is Dictionary:
		return false
	var position_value: Variant = (transform_state as Dictionary).get("position", null)
	var yaw := float((transform_state as Dictionary).get("yaw", INF))
	if not position_value is Vector3 or not _finite_vector(position_value as Vector3) or not _finite(yaw):
		return false
	var safe_identity := identity as Dictionary
	var player_id := str(safe_identity.get("id", "")).strip_edges().substr(0, 64)
	var display_name := str(safe_identity.get("name", "")).strip_edges().substr(0, Contract.MAX_NAME_LENGTH)
	var color := str(safe_identity.get("color", Contract.COLORS[0]))
	if player_id.is_empty() or display_name.is_empty() or color not in Contract.COLORS:
		return false
	var safe_health := health as Dictionary
	var health_max := maxi(int(safe_health.get("max", 100)), 1)
	var health_current := clampi(int(safe_health.get("current", health_max)), 0, health_max)
	_metadata = {
		"identity": {
			"id": player_id,
			"name": display_name,
			"color": color,
			"is_bot": bool(safe_identity.get("is_bot", false)),
		},
		"health": {
			"current": health_current,
			"max": health_max,
			"eliminated": bool(safe_health.get("eliminated", false)),
			"respawn_at_ms": int(safe_health.get("respawn_at_ms", -1)),
		},
		"movement_mode": str(player_snapshot.get("movement_mode", "mounted")),
		"score": int(player_snapshot.get("score", 0)),
		"sail_size": clampi(int(player_snapshot.get("sail_size", Contract.DEFAULT_SAIL_SIZE)), 0, Contract.SAIL_SIZES - 1),
		"sail_up": bool(player_snapshot.get("sail_up", true)),
		"board": clampi(int(player_snapshot.get("board", Contract.DEFAULT_BOARD)), 0, Contract.BOARDS - 1),
	}
	var velocity_value: Variant = (transform_state as Dictionary).get("velocity", Vector3.ZERO)
	_target_velocity = velocity_value as Vector3 if velocity_value is Vector3 and _finite_vector(velocity_value as Vector3) else Vector3.ZERO
	_target_position = position_value as Vector3
	_target_yaw = wrapf(yaw, -PI, PI)
	if not _has_target:
		_has_target = true
		global_position = _target_position
		var initial_rotation := global_rotation
		initial_rotation.y = _target_yaw
		global_rotation = initial_rotation
	if build_on_ready and is_inside_tree() and not has_presentation():
		build_presentation()
	_apply_metadata_to_presentation()
	presentation_changed.emit(_metadata.duplicate(true))
	return true


func get_presentation_metadata() -> Dictionary:
	return _metadata.duplicate(true)


## Public deterministic interpolation seam used by _process() and headless QA.
func advance_presentation(delta: float) -> void:
	if not _has_target or delta <= 0.0:
		return
	var weight := 1.0 - exp(-interpolation_rate * minf(delta, 0.25))
	global_position = global_position.lerp(_target_position, weight)
	var next_rotation := global_rotation
	next_rotation.y = lerp_angle(next_rotation.y, _target_yaw, weight)
	global_rotation = next_rotation


## On an online client, the host simulates this rider's sail; casting its wind
## shadow into the client's own field lets the local rider feel that wake as
## the host will. The host's riders cast their own.
func cast_wind_shadow(wind_field: WindField) -> void:
	var caster := get_instance_id()
	if not _has_target or _metadata.is_empty() or bool(_metadata.health.eliminated) or not bool(_metadata.sail_up):
		wind_field.clear_shadow(caster)
		return
	var wind := wind_field.sample_at(global_position, wind_field.simulation_time_seconds, caster).velocity
	wind_field.cast_shadow(caster, global_position, wind - _target_velocity, RiderSim.sail_area_for_size(int(_metadata.sail_size)))


func _apply_metadata_to_presentation() -> void:
	if not is_instance_valid(_visual_root) or _metadata.is_empty():
		return
	var identity: Dictionary = _metadata.identity
	var health: Dictionary = _metadata.health
	_visual_root.set_meta("player_id", str(identity.id))
	_visual_root.set_meta("display_name", str(identity.name))
	_visual_root.set_meta("cosmetic_color", str(identity.color))
	_visual_root.set_meta("health_current", int(health.current))
	_visual_root.set_meta("health_max", int(health.max))
	_visual_root.visible = not bool(health.eliminated)
	RiderPresentation.scale_sail_parts(_sail_parts, RiderSim.sail_area_for_size(int(_metadata.sail_size)))
	RiderPresentation.shape_board_parts(_board_parts, int(_metadata.board))
	var foil := bool(BoardTypes.spec(int(_metadata.board)).get("foil", false))
	var assembly := _visual_root.get_node_or_null("FoilAssembly") as Node3D
	if foil and assembly == null:
		assembly = RiderPresentation.make_foil_assembly()
		_visual_root.add_child(assembly)
	if assembly != null:
		assembly.visible = foil


func _scrub_local_only_nodes(root_node: Node) -> void:
	var nodes: Array[Node] = [root_node]
	var cursor := 0
	while cursor < nodes.size():
		var current := nodes[cursor]
		if current is Camera3D:
			(current as Camera3D).current = false
			_remove_and_free(current)
			cursor += 1
			continue
		elif current is AudioStreamPlayer or current is AudioStreamPlayer2D or current is AudioStreamPlayer3D:
			if current.has_method("stop"):
				current.call("stop")
			_remove_and_free(current)
			cursor += 1
			continue
		elif current is CollisionObject3D:
			var collision := current as CollisionObject3D
			collision.collision_layer = 0
			collision.collision_mask = 0
			collision.process_mode = Node.PROCESS_MODE_DISABLED
		for child in current.get_children():
			nodes.append(child)
		cursor += 1


func _remove_and_free(node: Node) -> void:
	if not is_instance_valid(node):
		return
	var parent := node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.free()


func _finite(value: float) -> bool:
	return not is_nan(value) and not is_inf(value)


func _finite_vector(value: Vector3) -> bool:
	return _finite(value.x) and _finite(value.y) and _finite(value.z)
