class_name GhostDirector
extends Node3D

## Records each course lap from the course director's timer and replays the
## personal-best lap as a translucent rider presentation on the same clock.
## Presentation only: the ghost has no collision and never touches the sim.

const GhostLapScript := preload("res://gameplay/ghost_lap.gd")
const HERO_ASSET_PATH := "res://assets/models/windsurfer_hero.glb"

## Distance in metres inside which the ghost fades completely transparent.
const NEAR_FADE_METERS := 3.0
## Distance in metres beyond which the ghost renders at full GHOST_ALPHA.
const FAR_FADE_METERS := 9.0
## Maximum opacity of the replayed ghost rider presentation.
const GHOST_ALPHA := 0.32

## Loaded or newly saved personal-best lap for the active record id.
var best_lap: GhostLap
## In-progress lap recording while the player is between Gate 1 and finish.
var recording: GhostLap

var _player: Node3D
var _course: Node
var _save_path := ""
var _was_lap_active := false
var _visual: Node3D
var _sail_rig: Node3D
var _rider_rig: Node3D
var _material: StandardMaterial3D
# The ghost lays its own pale foam, so its line stays readable behind it.
var _foam: FoamTrail
var _foam_previous := Vector3.INF
# The replayed lap is placing the ghost this tick (even when it is faded out
# close to the player).
var _on_course := false


## Returns the saved ghost file path for `course_id`.
static func save_path_for(course_id: String) -> String:
	return "user://ghosts/%s.ghost" % course_id


## Binds the player, course director, and ghost save path, loading any saved best.
func configure(player: Node3D, course_director: Node, save_path: String) -> void:
	_player = player
	_course = course_director
	_save_path = save_path
	best_lap = GhostLapScript.load_file(_save_path)
	if not _course.record_changed.is_connected(_on_record_changed):
		_course.record_changed.connect(_on_record_changed)


# A Daily Circuit races its own ghost, saved beside the course's ghost.
func _on_record_changed(record_id: String) -> void:
	recording = null
	_was_lap_active = false
	if not _save_path.is_empty():
		_save_path = _save_path.get_base_dir().path_join("%s.ghost" % record_id)
	best_lap = GhostLapScript.load_file(_save_path)


func _ready() -> void:
	_build_visual()
	var events := get_node_or_null("/root/GameEvents")
	if events != null and not events.lap_completed.is_connected(_on_lap_completed):
		events.lap_completed.connect(_on_lap_completed)


func _physics_process(delta: float) -> void:
	if _course == null or not is_instance_valid(_course):
		return
	var lap_active: bool = _course.lap_active
	if lap_active and not _was_lap_active:
		recording = GhostLapScript.new()
		recording.course_id = str(_course.course_id)
	elif _was_lap_active and not lap_active:
		# A lap that ended without completing (reset or exit) is dropped.
		# Completed laps are judged in _on_lap_completed.
		recording = null
	_was_lap_active = lap_active
	if lap_active and recording != null and not _record_into(recording, float(_course.elapsed_seconds), false):
		recording = null
	_show_ghost(float(_course.elapsed_seconds) if lap_active else -1.0)
	_update_foam(delta)


## Returns `best_lap` when it matches the course director's active personal best.
func playable_lap() -> GhostLap:
	# A profile reset clears the course best. A ghost from before it is stale.
	if best_lap == null or _course == null:
		return null
	var best := float(_course.best_seconds)
	if best <= 0.0 or absf(best_lap.lap_seconds - best) > 0.01:
		return null
	return best_lap


# Judged on the tick the lap completes, at the finish gate. Waiting for the
# lap to end on a later tick fails: results pause the game in the same call,
# and leaving them (a rematch, the next activity's record_changed) moves the
# rider or drops the recording before this director runs again.
func _on_lap_completed(_lap_number: int, lap_seconds: float, _best_seconds: float, personal_best: bool) -> void:
	var finished := recording
	recording = null
	_was_lap_active = false
	if finished == null or not personal_best:
		return
	if lap_seconds > GhostLapScript.MAX_LAP_SECONDS or finished.sample_count() < 2:
		return
	_record_into(finished, lap_seconds, true)
	finished.lap_seconds = lap_seconds
	best_lap = finished
	finished.save_file(_save_path)
	_remove_other_daily_ghosts()


# Only the current day's Daily Circuit ghost is worth keeping, whichever
# course earlier days used.
func _remove_other_daily_ghosts() -> void:
	var file_name := _save_path.get_file()
	if _save_path.is_empty() or not "@" in file_name:
		return
	var directory := _save_path.get_base_dir()
	for other in DirAccess.get_files_at(directory):
		if "@" in other and other != file_name:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(directory.path_join(other)))


func _record_into(lap: GhostLap, time: float, force: bool) -> bool:
	if _player == null or not is_instance_valid(_player):
		return false
	var presentation: Node3D = _player.get("presentation")
	if presentation == null:
		return lap.record(time, _player.global_transform, Transform3D.IDENTITY, Transform3D.IDENTITY, force)
	return lap.record(
		time,
		presentation.global_transform,
		presentation.sail_rig_transform(),
		presentation.rider_rig_transform(),
		force
	)


func _show_ghost(time: float) -> void:
	if _visual == null:
		return
	var lap := playable_lap()
	_on_course = false
	if lap == null or time < 0.0 or time > lap.duration():
		_visual.visible = false
		return
	_on_course = true
	var pose := lap.pose_at(time)
	_visual.global_transform = pose.rig
	if _sail_rig != null:
		_sail_rig.transform = pose.sail
	if _rider_rig != null:
		_rider_rig.transform = pose.rider
	var alpha := GHOST_ALPHA
	if _player != null and is_instance_valid(_player):
		var distance := _player.global_position.distance_to(pose.rig.origin)
		alpha *= smoothstep(NEAR_FADE_METERS, FAR_FADE_METERS, distance)
	_material.albedo_color.a = alpha
	_visual.visible = alpha > 0.01


# The ghost's foam follows its replayed board: laid while it moves on the
# water, lifted when it is airborne or the lap ends.
func _update_foam(delta: float) -> void:
	if _foam == null or delta <= 0.0:
		return
	_foam.advance(delta)
	var rig := _visual.global_transform
	var speed := rig.origin.distance_to(_foam_previous) / delta if _foam_previous.is_finite() else 0.0
	_foam_previous = rig.origin if _on_course else Vector3.INF
	var on_water := rig.origin.y < GameConfig.WATER_LEVEL + 0.8
	if _on_course and on_water and speed > 1.8 and speed < 40.0:
		var strength := smoothstep(1.8, 10.0, speed)
		_foam.lay(rig * BoardVFX.WAKE_TAIL, rig.basis.x.normalized(), strength, 0.45, lerpf(BoardVFX.WAKE_MIN_LIFETIME, BoardVFX.WAKE_MAX_LIFETIME, strength))
	else:
		_foam.lift()
	if _player is WindSurfer and _player.wind_field != null:
		_player.wind_field.waves.apply_to(_foam.material_override, _player.simulation_time)


func _build_visual() -> void:
	if _visual != null:
		return
	_foam = FoamTrail.new()
	_foam.name = "GhostFoam"
	# Pale and cool like the ghost, and fainter than real foam.
	_foam.set_foam_color(Color(0.72, 0.93, 1.0, 0.45))
	add_child(_foam)
	_material = StandardMaterial3D.new()
	_material.albedo_color = Color(0.78, 0.95, 1.0, GHOST_ALPHA)
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_visual = Node3D.new()
	_visual.name = "GhostRider"
	_visual.set_meta("presentation_only", true)
	_visual.visible = false
	add_child(_visual)
	if not ResourceLoader.exists(HERO_ASSET_PATH):
		return
	var packed := load(HERO_ASSET_PATH) as PackedScene
	if packed == null:
		return
	var hero := packed.instantiate()
	hero.name = "GhostHero"
	_visual.add_child(hero)
	_sail_rig = hero.find_child("SailRig", true, false) as Node3D
	_rider_rig = hero.find_child("RiderRig", true, false) as Node3D
	for node in hero.find_children("*", "", true, false):
		if node is GeometryInstance3D:
			var geometry := node as GeometryInstance3D
			geometry.material_override = _material
			# StyleDirector skips presentation effects, so it keeps the ghost tint.
			geometry.set_meta("presentation_effect", "ghost")
			geometry.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif node is CollisionObject3D or node is Camera3D or node is AudioStreamPlayer3D:
			node.queue_free()
