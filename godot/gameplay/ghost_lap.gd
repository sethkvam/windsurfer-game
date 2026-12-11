class_name GhostLap
extends RefCounted

## One recorded course lap as sampled rider poses: the visual rig in world
## space plus the sail and rider rigs relative to it. Poses rather than intents
## keep a saved ghost valid when physics tuning or the weather changes.

## Minimum interval in seconds between consecutive recorded pose samples.
const SAMPLE_INTERVAL_SECONDS := 1.0 / 15.0
## Laps longer than this are not kept, which bounds the saved file size.
const MAX_LAP_SECONDS := 300.0
## Serialization schema version written to disk.
const FORMAT_VERSION := 1
## Floats per sample: time, rig origin + quaternion, sail origin + quaternion, rider origin + quaternion.
const STRIDE := 22

## Course or Daily Circuit record id that this ghost belongs to.
var course_id := ""
## Completed lap duration in seconds.
var lap_seconds := 0.0
## Packed pose samples laid out with stride `STRIDE`.
var samples := PackedFloat32Array()


## Interpolated rider presentation transforms sampled at one lap timestamp.
class Pose:
	## World-space transform of the presentation root.
	var rig := Transform3D.IDENTITY
	## Local transform of the sail rig relative to `rig`.
	var sail := Transform3D.IDENTITY
	## Local transform of the rider rig relative to `rig`.
	var rider := Transform3D.IDENTITY


## Returns the number of pose samples stored in `samples`.
func sample_count() -> int:
	return samples.size() / STRIDE


## Returns the timestamp of the last recorded sample, or 0 when empty.
func duration() -> float:
	return samples[samples.size() - STRIDE] if sample_count() > 0 else 0.0


## Appends a pose when at least one sample interval has passed since the last.
## Returns false once the lap exceeds `MAX_LAP_SECONDS`.
func record(time: float, rig: Transform3D, sail: Transform3D, rider: Transform3D, force := false) -> bool:
	if time > MAX_LAP_SECONDS:
		return false
	var count := sample_count()
	if count > 0 and not force and time - duration() < SAMPLE_INTERVAL_SECONDS - 0.0001:
		return true
	if count > 0 and time <= duration():
		return true
	samples.append(time)
	for transform in [rig, sail, rider]:
		_append_transform(transform)
	return true


## Returns the interpolated `Pose` at `time` seconds into the lap.
func pose_at(time: float) -> Pose:
	var pose := Pose.new()
	var count := sample_count()
	if count == 0:
		return pose
	# Samples are evenly spaced except the final one, so start from the estimate.
	var index := clampi(int(time / SAMPLE_INTERVAL_SECONDS), 0, count - 1)
	while index > 0 and _time(index) > time:
		index -= 1
	while index < count - 1 and _time(index + 1) <= time:
		index += 1
	var next := mini(index + 1, count - 1)
	var span := _time(next) - _time(index)
	var weight := clampf((time - _time(index)) / span, 0.0, 1.0) if span > 0.0 else 0.0
	pose.rig = _transform(index, 1).interpolate_with(_transform(next, 1), weight)
	pose.sail = _transform(index, 8).interpolate_with(_transform(next, 8), weight)
	pose.rider = _transform(index, 15).interpolate_with(_transform(next, 15), weight)
	return pose


## Serializes this lap to a versioned dictionary for disk storage.
func to_dictionary() -> Dictionary:
	return {
		"version": FORMAT_VERSION,
		"course_id": course_id,
		"lap_seconds": lap_seconds,
		"samples": samples,
	}


## Returns null unless `data` is a well-formed ghost from this format version.
static func from_dictionary(data: Variant) -> GhostLap:
	if not data is Dictionary:
		return null
	var source := data as Dictionary
	if int(source.get("version", 0)) != FORMAT_VERSION:
		return null
	var raw_samples: Variant = source.get("samples")
	if not raw_samples is PackedFloat32Array:
		return null
	var lap := GhostLap.new()
	lap.course_id = str(source.get("course_id", "")).strip_edges()
	lap.lap_seconds = float(source.get("lap_seconds", 0.0))
	lap.samples = raw_samples
	if lap.course_id.is_empty() or not is_finite(lap.lap_seconds) or lap.lap_seconds <= 0.0:
		return null
	if lap.samples.size() < STRIDE * 2 or lap.samples.size() % STRIDE != 0:
		return null
	for value in lap.samples:
		if not is_finite(value):
			return null
	if lap.duration() > MAX_LAP_SECONDS + SAMPLE_INTERVAL_SECONDS:
		return null
	var previous := -INF
	for index in lap.sample_count():
		var time := lap._time(index)
		if time <= previous:
			return null
		previous = time
	return lap


## Loads and validates a ghost file from `path`, or returns null on failure.
static func load_file(path: String) -> GhostLap:
	if path.is_empty() or not FileAccess.file_exists(path):
		return null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return null
	# Objects are never decoded, so a tampered file can only fail validation.
	var data: Variant = file.get_var(false)
	file.close()
	return from_dictionary(data)


## Atomically writes this ghost lap to `path`, returning true on success.
func save_file(path: String) -> bool:
	if path.is_empty():
		return false
	var directory := ProjectSettings.globalize_path(path).get_base_dir()
	if not directory.is_empty():
		var mkdir_error := DirAccess.make_dir_recursive_absolute(directory)
		if mkdir_error != OK and mkdir_error != ERR_ALREADY_EXISTS:
			return false
	var temp_path := path + ".tmp"
	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_var(to_dictionary(), false)
	file.close()
	return DirAccess.rename_absolute(ProjectSettings.globalize_path(temp_path), ProjectSettings.globalize_path(path)) == OK


func _append_transform(transform: Transform3D) -> void:
	var rotation := transform.basis.orthonormalized().get_rotation_quaternion()
	samples.append_array([
		transform.origin.x, transform.origin.y, transform.origin.z,
		rotation.x, rotation.y, rotation.z, rotation.w,
	])


func _time(index: int) -> float:
	return samples[index * STRIDE]


func _transform(index: int, offset: int) -> Transform3D:
	var base := index * STRIDE + offset
	var rotation := Quaternion(samples[base + 3], samples[base + 4], samples[base + 5], samples[base + 6])
	rotation = rotation.normalized() if rotation.length_squared() > 0.0001 else Quaternion.IDENTITY
	return Transform3D(Basis(rotation), Vector3(samples[base], samples[base + 1], samples[base + 2]))
