class_name AudioAmbience
extends Node

## Positional 3D ambience heard from the active camera. Surf loops play from
## the stretch of each island shore and boundary reef nearest the listener,
## seabirds call over each island, and a rig whistle rises in volume and pitch
## with apparent wind. Levels come from AudioTuning.

const SURF_STREAM_PATH := "res://assets/audio/ambience/surf.ogg"
const SURF_HEIGHT_M := 0.4
const SURF_UNIT_SIZE_M := 14.0
const SURF_MAX_DISTANCE_M := 170.0
const REEF_RADIUS_M := GameConfig.WORLD_RADIUS - 5.5
const BIRD_HEIGHT_ABOVE_ISLAND_M := 7.0
const BIRD_INTERVAL_SECONDS := Vector2(4.0, 13.0)
const BIRD_MAX_DISTANCE_M := 140.0
const WHISTLE_MAST_HEIGHT_M := 4.3
## Apparent wind speed where the rig whistle starts, and where it reaches full voice.
const WHISTLE_ONSET_MPS := 7.0
const WHISTLE_FULL_MPS := 20.0
const WHISTLE_PITCH_RANGE := Vector2(0.8, 1.7)
const WHISTLE_PITCH_WIND_MPS := Vector2(4.0, 26.0)
const WHISTLE_SMOOTHING_PER_SECOND := 3.0

## Shared audio tuning table providing ambience mix levels.
var tuning: AudioTuning
## Linear master volume multiplier in 0.0..1.0.
var master_volume := 0.8
## Spatial player mounted at the masthead for the apparent-wind rig whistle.
var whistle: AudioStreamPlayer3D
## Spatial surf players for each island shore followed by the outer reef.
var surf_players: Array[AudioStreamPlayer3D] = []
## Spatial seabird call players positioned above each island.
var bird_players: Array[AudioStreamPlayer3D] = []
## Smoothed rig whistle intensity in 0.0..1.0.
var whistle_level := 0.0

var _player: Node3D
var _apparent_wind_mps := 0.0
var _wiped_out := false
var _bird_countdowns: Array[float] = []
var _rng := RandomNumberGenerator.new()

## Creates surf, bird, and rig-whistle 3D players and binds telemetry updates.
## The rig whistle mounts on player when valid, or stays under this node in tests.
func configure(player: Node3D, whistle_stream: AudioStream, bird_stream: AudioStream) -> void:
	_player = player
	_rng.seed = 0x42495244
	if tuning == null:
		tuning = AudioTuning.new()
	var surf_stream := load(SURF_STREAM_PATH) as AudioStream
	for island in GameConfig.ISLANDS:
		surf_players.append(_make_player("Surf" + str(island[0]), surf_stream, SURF_UNIT_SIZE_M, SURF_MAX_DISTANCE_M, self))
		var birds := _make_player("Birds" + str(island[0]), bird_stream, 10.0, BIRD_MAX_DISTANCE_M, self)
		birds.max_polyphony = 2
		birds.position = (island[1] as Vector3) + Vector3.UP * (float(island[3]) + BIRD_HEIGHT_ABOVE_ISLAND_M)
		bird_players.append(birds)
		_bird_countdowns.append(_rng.randf_range(1.0, BIRD_INTERVAL_SECONDS.y))
	surf_players.append(_make_player("SurfReef", surf_stream, SURF_UNIT_SIZE_M * 1.5, SURF_MAX_DISTANCE_M, self))
	var mount: Node = player if is_instance_valid(player) else self
	whistle = _make_player("RigWhistle", whistle_stream, 6.0, 60.0, mount)
	whistle.position = Vector3.UP * WHISTLE_MAST_HEIGHT_M
	if AudioDirector.playback_available():
		# Offset starts and pitches so the shared surf loop never lines up.
		for surf in surf_players:
			surf.pitch_scale = _rng.randf_range(0.9, 1.06)
			surf.play(_rng.randf_range(0.0, 15.0))
		whistle.play()
	apply_levels()
	update_positions(_listener_position())
	var events := get_node_or_null("/root/GameEvents")
	if events != null:
		events.telemetry_updated.connect(_on_telemetry)

func _exit_tree() -> void:
	for audio_player in surf_players + bird_players:
		audio_player.stop()
		audio_player.stream = null
	# The whistle lives under the rider, so it leaves with the director.
	if is_instance_valid(whistle):
		whistle.stop()
		whistle.stream = null
		if whistle.get_parent() != self:
			whistle.queue_free()

func _make_player(player_name: String, stream: AudioStream, unit_size: float, max_distance: float, parent: Node) -> AudioStreamPlayer3D:
	var audio_player := AudioStreamPlayer3D.new()
	audio_player.name = player_name
	audio_player.stream = stream
	audio_player.unit_size = unit_size
	audio_player.max_distance = max_distance
	audio_player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
	parent.add_child(audio_player)
	return audio_player

func _process(delta: float) -> void:
	if whistle == null:
		return
	var target := 0.0 if _wiped_out else smoothstep(WHISTLE_ONSET_MPS, WHISTLE_FULL_MPS, _apparent_wind_mps)
	whistle_level = lerpf(whistle_level, target, 1.0 - exp(-WHISTLE_SMOOTHING_PER_SECOND * delta))
	apply_levels()
	update_positions(_listener_position())
	_update_birds(delta)

## Updates surf, bird, and whistle player volumes and whistle pitch from tuning and wind.
func apply_levels() -> void:
	var surf_db := AudioDirector.to_db(master_volume * tuning.level("ambience.surf"))
	for surf in surf_players:
		surf.volume_db = surf_db
	var birds_db := AudioDirector.to_db(master_volume * tuning.level("ambience.birds"))
	for birds in bird_players:
		birds.volume_db = birds_db
	whistle.volume_db = AudioDirector.to_db(master_volume * tuning.level("ambience.whistle") * whistle_level)
	var pitch_mix := inverse_lerp(WHISTLE_PITCH_WIND_MPS.x, WHISTLE_PITCH_WIND_MPS.y, _apparent_wind_mps)
	whistle.pitch_scale = lerpf(WHISTLE_PITCH_RANGE.x, WHISTLE_PITCH_RANGE.y, clampf(pitch_mix, 0.0, 1.0))

## Moves each surf emitter along its island shore or reef perimeter to face listener.
func update_positions(listener: Vector3) -> void:
	for index in GameConfig.ISLANDS.size():
		var island: Array = GameConfig.ISLANDS[index]
		var center := island[1] as Vector3
		surf_players[index].position = _ring_point(center, float(island[2]), listener)
	surf_players[-1].position = _ring_point(Vector3.ZERO, REEF_RADIUS_M, listener)

func _ring_point(center: Vector3, radius: float, listener: Vector3) -> Vector3:
	var outward := Vector3(listener.x - center.x, 0.0, listener.z - center.z)
	if outward.length_squared() < 0.0001:
		outward = Vector3.FORWARD
	var point := center + outward.normalized() * radius
	point.y = SURF_HEIGHT_M
	return point

func _update_birds(delta: float) -> void:
	for index in bird_players.size():
		_bird_countdowns[index] -= delta
		if _bird_countdowns[index] > 0.0:
			continue
		_bird_countdowns[index] = _rng.randf_range(BIRD_INTERVAL_SECONDS.x, BIRD_INTERVAL_SECONDS.y)
		if AudioDirector.playback_available():
			bird_players[index].pitch_scale = _rng.randf_range(0.85, 1.2)
			bird_players[index].play()

func _listener_position() -> Vector3:
	var viewport := get_viewport()
	var camera := viewport.get_camera_3d() if viewport != null else null
	if camera != null:
		return camera.global_position
	if is_instance_valid(_player):
		return _player.global_position
	return Vector3.ZERO

func _on_telemetry(data: Dictionary) -> void:
	_apparent_wind_mps = float(data.get("apparent_wind_mps", 0.0))
	_wiped_out = bool(data.get("wiped_out", false))
