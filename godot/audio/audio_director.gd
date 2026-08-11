class_name AudioDirector
extends Node

## Asset-free adaptive sound bed. Loops and one-shots are synthesized once as
## PCM WAV data, then inexpensive AudioStreamPlayers handle runtime playback.

const SAMPLE_RATE := 22050

var _player: Node
var _world: Node
var _wind_player: AudioStreamPlayer
var _water_player: AudioStreamPlayer
var _master_volume := 0.8
var _last_speed_mps := 0.0
var _last_wind_mps := 0.0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	_rng.seed = 0x57494e44
	_wind_player = _make_loop_player("WindBed", _synthesize_noise_loop(2.4, 0.045, 0.82))
	_water_player = _make_loop_player("WaterBed", _synthesize_noise_loop(2.9, 0.018, 0.58))
	var events := _events()
	if events != null and not events.telemetry_updated.is_connected(_on_telemetry):
		events.telemetry_updated.connect(_on_telemetry)
	if events != null and not events.gust_arrived.is_connected(_on_gust):
		events.gust_arrived.connect(_on_gust)
	if events != null and not events.jump_started.is_connected(_on_jump):
		events.jump_started.connect(_on_jump)
	if events != null and not events.landing_scored.is_connected(_on_landing):
		events.landing_scored.connect(_on_landing)
	var settings := _settings()
	if settings != null and not settings.settings_changed.is_connected(_on_settings_changed):
		settings.settings_changed.connect(_on_settings_changed)
	if settings != null:
		_on_settings_changed(settings.snapshot())

func configure(player: Node, world: Node) -> void:
	_player = player
	_world = world

func _exit_tree() -> void:
	# Release generated playback references explicitly so short headless runs and
	# hot reloads do not retain loop streams until engine teardown.
	for audio_player in [_wind_player, _water_player]:
		if is_instance_valid(audio_player):
			audio_player.stop()
			audio_player.stream = null

func _make_loop_player(player_name: String, stream: AudioStreamWAV) -> AudioStreamPlayer:
	var audio_player := AudioStreamPlayer.new()
	audio_player.name = player_name
	audio_player.stream = stream
	audio_player.bus = "Master"
	add_child(audio_player)
	# Headless and Dummy-audio verification have no real mixer callback to retire
	# WAV playback objects; streams stay attached so tests can inspect the graph.
	if _audio_playback_available():
		audio_player.play()
	return audio_player

func _on_telemetry(data: Dictionary) -> void:
	_last_speed_mps = _read_number(data, ["speed_mps", "board_speed_mps", "speed"])
	_last_wind_mps = _read_number(data, ["true_wind_mps", "wind_speed_mps", "wind_speed"])
	var wind_mix := clampf((_last_wind_mps - 2.0) / 18.0, 0.0, 1.0)
	var water_mix := clampf(_last_speed_mps / 15.0, 0.0, 1.0)
	_wind_player.volume_db = _to_db(_master_volume * lerpf(0.08, 0.42, wind_mix))
	_wind_player.pitch_scale = lerpf(0.82, 1.28, wind_mix)
	_water_player.volume_db = _to_db(_master_volume * lerpf(0.025, 0.34, water_mix))
	_water_player.pitch_scale = lerpf(0.76, 1.34, water_mix)

func _on_gust(strength: float, _direction: Vector3) -> void:
	var intensity := clampf(strength if strength <= 1.5 else strength / 20.0, 0.25, 1.0)
	_play_one_shot(_synthesize_noise_burst(0.48, 0.04, 0.90), _master_volume * intensity * 0.42, lerpf(0.85, 1.15, intensity))

func _on_jump() -> void:
	_play_one_shot(_synthesize_chirp(0.22, 170.0, 390.0), _master_volume * 0.34, 1.0)

func _on_landing(_label: String, score: int) -> void:
	var emphasis := clampf(float(score) / 1000.0, 0.0, 1.0)
	_play_one_shot(_synthesize_chirp(0.28, 110.0, 72.0), _master_volume * lerpf(0.30, 0.52, emphasis), 1.0)

func _on_settings_changed(snapshot: Dictionary) -> void:
	_master_volume = clampf(float(snapshot.get("master_volume", 0.8)), 0.0, 1.0)
	if is_instance_valid(_wind_player):
		_on_telemetry({"speed_mps": _last_speed_mps, "true_wind_mps": _last_wind_mps})

func _play_one_shot(stream: AudioStreamWAV, linear_volume: float, pitch: float) -> void:
	if not _audio_playback_available():
		return
	var one_shot := AudioStreamPlayer.new()
	one_shot.stream = stream
	one_shot.volume_db = _to_db(linear_volume)
	one_shot.pitch_scale = pitch
	add_child(one_shot)
	one_shot.finished.connect(one_shot.queue_free)
	one_shot.play()

func _synthesize_noise_loop(duration: float, smoothing: float, brightness: float) -> AudioStreamWAV:
	var count := maxi(64, int(duration * SAMPLE_RATE))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var slow := 0.0
	var fast := 0.0
	for index in range(count):
		var noise := _rng.randf_range(-1.0, 1.0)
		slow = lerpf(slow, noise, smoothing)
		fast = lerpf(fast, noise, minf(0.35, smoothing * 5.0))
		var envelope := sin(PI * float(index) / float(count - 1))
		samples[index] = (slow * (1.0 - brightness) + fast * brightness) * (0.62 + envelope * 0.12)
	# Crossfade the seam so the deterministic loop does not click.
	var crossfade := mini(count / 5, int(0.20 * SAMPLE_RATE))
	for index in range(crossfade):
		var blend := float(index) / float(crossfade)
		var tail_index := count - crossfade + index
		var mixed := lerpf(samples[tail_index], samples[index], blend)
		samples[tail_index] = mixed
		samples[index] = mixed
	return _wav_from_samples(samples, true)

func _synthesize_noise_burst(duration: float, smoothing: float, brightness: float) -> AudioStreamWAV:
	var count := maxi(32, int(duration * SAMPLE_RATE))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var filtered := 0.0
	for index in range(count):
		filtered = lerpf(filtered, _rng.randf_range(-1.0, 1.0), smoothing + brightness * 0.12)
		var phase := float(index) / float(count - 1)
		var envelope := sin(phase * PI) * (1.0 - phase * 0.35)
		samples[index] = filtered * envelope
	return _wav_from_samples(samples, false)

func _synthesize_chirp(duration: float, start_hz: float, end_hz: float) -> AudioStreamWAV:
	var count := maxi(32, int(duration * SAMPLE_RATE))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var phase_accumulator := 0.0
	for index in range(count):
		var progress := float(index) / float(count - 1)
		var frequency := lerpf(start_hz, end_hz, progress)
		phase_accumulator += TAU * frequency / float(SAMPLE_RATE)
		var envelope := sin(progress * PI)
		samples[index] = (sin(phase_accumulator) * 0.72 + sin(phase_accumulator * 0.5) * 0.18) * envelope
	return _wav_from_samples(samples, false)

func _wav_from_samples(samples: PackedFloat32Array, looped: bool) -> AudioStreamWAV:
	var bytes := PackedByteArray()
	bytes.resize(samples.size() * 2)
	for index in range(samples.size()):
		bytes.encode_s16(index * 2, clampi(roundi(samples[index] * 32767.0), -32768, 32767))
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = SAMPLE_RATE
	stream.stereo = false
	stream.data = bytes
	if looped:
		stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		stream.loop_begin = 0
		stream.loop_end = samples.size()
	return stream

func _read_number(data: Dictionary, keys: Array[String]) -> float:
	for key in keys:
		if data.has(key) and (data[key] is float or data[key] is int):
			return float(data[key])
	return 0.0

func _to_db(value: float) -> float:
	return linear_to_db(maxf(value, 0.0001))

func _settings() -> Node:
	return get_node_or_null("/root/GameSettings")

func _events() -> Node:
	return get_node_or_null("/root/GameEvents")

func _audio_playback_available() -> bool:
	return DisplayServer.get_name() != "headless" and AudioServer.get_driver_name() != "Dummy"
