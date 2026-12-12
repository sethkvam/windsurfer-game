class_name RemoteRider
extends Node3D

## Presentation-only network rider proxy. It never reads Input, creates a
## camera or audio player, or participates in physics. Authoritative snapshots
## supply its target world position, yaw, kit, and detached identity/health metadata.

const Contract := preload("res://network/network_contract.gd")
const HERO_ASSET_PATH := "res://assets/models/windsurfer_hero.glb"
## Farther than this from its new sample, a remote rider is placed there at once
## (as the local rider is in NetworkGameplayBridge._reconcile_local).
const SNAP_DISTANCE_M := 15.0

## Exponential smoothing rate in Hz for remote position and yaw interpolation.
@export_range(1.0, 30.0, 0.5) var interpolation_rate := 12.0
## Whether `_ready()` immediately instantiates the remote rider presentation.
@export var build_on_ready := true

var _visual_root: Node3D
var _target_position := Vector3.ZERO
var _target_yaw := 0.0
var _target_velocity := Vector3.ZERO
var _has_target := false
var _metadata: Dictionary = {}
# Shows the rider's kit on the hero model.
var _kit_visuals: KitVisuals


func _ready() -> void:
	if build_on_ready:
		build_presentation()


func _process(delta: float) -> void:
	advance_presentation(delta)


## Instantiates only the authored rider presentation hierarchy. Any camera,
## audio, or collision node found in an asset revision is disabled or removed
## here so a remote rider cannot steal local presentation or affect physics.
func build_presentation() -> Node3D:
	if is_instance_valid(_visual_root):
		return _visual_root
	_visual_root = Node3D.new()
	_visual_root.name = "RemotePresentation"
	_visual_root.add_to_group(RiderCustomization.REMOTE_RIDER_GROUP)
	add_child(_visual_root)
	if ResourceLoader.exists(HERO_ASSET_PATH):
		var packed := load(HERO_ASSET_PATH) as PackedScene
		if packed != null:
			var hero := packed.instantiate()
			hero.name = "RemoteWindsurferHero"
			_visual_root.add_child(hero)
			_scrub_local_only_nodes(hero)
			_kit_visuals = KitVisuals.new(hero, hero.find_child("SailRig", true, false) as Node3D)
	StyleDirector.style_subtree(_visual_root)
	_apply_metadata_to_presentation()
	return _visual_root


## Immediately releases optional rider presentation while leaving the proxy
## safe to reuse. A later `build_presentation()` call recreates it.
func clear_presentation() -> void:
	_kit_visuals = null
	if not is_instance_valid(_visual_root):
		_visual_root = null
		return
	if _visual_root.get_parent() == self:
		remove_child(_visual_root)
	_visual_root.free()
	_visual_root = null


## Returns true while the authored rider presentation hierarchy is instantiated.
func has_presentation() -> bool:
	return is_instance_valid(_visual_root)


## Applies a player entry from `NetworkContract.make_snapshot()`. The first
## sample snaps to spawn, and later samples interpolate with frame-rate-independent
## exponential position smoothing and shortest-arc yaw smoothing.
func apply_player_snapshot(player_snapshot: Dictionary) -> bool:
	var identity: Variant = player_snapshot.get("identity", null)
	var transform_state: Variant = player_snapshot.get("transform", null)
	var health: Variant = player_snapshot.get("health", null)
	if not identity is Dictionary or not transform_state is Dictionary or not health is Dictionary:
		return false
	var position_value: Variant = (transform_state as Dictionary).get("position", null)
	var yaw := float((transform_state as Dictionary).get("yaw", INF))
	if not position_value is Vector3 or not (position_value as Vector3).is_finite() or not is_finite(yaw):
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
	var was_eliminated := not _metadata.is_empty() and bool(_metadata.health.eliminated)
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
		"sail_up": bool(player_snapshot.get("sail_up", true)),
		"kit": Kit.from_dict(player_snapshot.get("kit", {}) as Dictionary).to_dict(),
	}
	var velocity_value: Variant = (transform_state as Dictionary).get("velocity", Vector3.ZERO)
	_target_velocity = velocity_value as Vector3 if velocity_value is Vector3 and (velocity_value as Vector3).is_finite() else Vector3.ZERO
	_target_position = position_value as Vector3
	_target_yaw = wrapf(yaw, -PI, PI)
	# A respawn or any other teleport (a new round) places the rider at once
	# rather than gliding it across the water from where it was.
	var respawned := was_eliminated and not bool(_metadata.health.eliminated)
	if not _has_target or respawned or global_position.distance_to(_target_position) > SNAP_DISTANCE_M:
		_has_target = true
		global_position = _target_position
		var initial_rotation := global_rotation
		initial_rotation.y = _target_yaw
		global_rotation = initial_rotation
	if build_on_ready and is_inside_tree() and not has_presentation():
		build_presentation()
	_apply_metadata_to_presentation()
	return true


## Returns a detached copy of the latest sanitized identity, health, and kit metadata.
func get_presentation_metadata() -> Dictionary:
	return _metadata.duplicate(true)


## Advances deterministic position and yaw interpolation for `_process()` and headless tests.
func advance_presentation(delta: float) -> void:
	if not _has_target or delta <= 0.0:
		return
	var weight := 1.0 - exp(-interpolation_rate * minf(delta, 0.25))
	global_position = global_position.lerp(_target_position, weight)
	var next_rotation := global_rotation
	next_rotation.y = lerp_angle(next_rotation.y, _target_yaw, weight)
	global_rotation = next_rotation


## Casts this remote rider's sail wind shadow into `wind_field` on an online
## client so the local rider feels the same wake the host simulates.
func cast_wind_shadow(wind_field: WindField) -> void:
	var caster := get_instance_id()
	if not _has_target or _metadata.is_empty() or bool(_metadata.health.eliminated) or not bool(_metadata.sail_up):
		wind_field.clear_shadow(caster)
		return
	var wind := wind_field.sample_at(global_position, wind_field.simulation_time_seconds, caster).velocity
	wind_field.cast_shadow(caster, global_position, wind - _target_velocity, Kit.from_dict(_metadata.kit).sail_area_m2())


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
	if _kit_visuals != null:
		_kit_visuals.show(Kit.from_dict(_metadata.kit))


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
