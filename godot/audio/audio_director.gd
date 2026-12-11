class_name AudioDirector
extends Node

## Adaptive sound bed and gameplay cue director. Loops and one-shots are
## synthesized once as PCM WAV data and played by lightweight AudioStreamPlayers.
## Each game event plays the cue mapped in AudioTuning while AdaptiveMusic
## layers the score and AudioAmbience places surf, birds, and the rig whistle in 3D.

const SAMPLE_RATE := 22050

var _wind_player: AudioStreamPlayer
var _water_player: AudioStreamPlayer
var _planing_player: AudioStreamPlayer
var _foil_player: AudioStreamPlayer
var _master_volume := 0.8
var _last_speed_mps := 0.0
var _last_wind_mps := 0.0
var _last_planing := 0.0
var _rng := RandomNumberGenerator.new()
var _one_shot_streams: Dictionary = {}
var _whistle_stream: AudioStreamWAV
var _bird_stream: AudioStreamWAV
## Event mapping and mix levels edited live by the playtest audio tuning panel.
var tuning := AudioTuning.new()
## Layered interactive music controller child.
var music: AdaptiveMusic
## Positional 3D ambience controller child created by configure().
var ambience: AudioAmbience
## Last event played as {"id", "cue", "volume", "pitch"}. Updated even when
## playback is unavailable so headless tests can inspect event routing.
var last_event: Dictionary = {}

func _ready() -> void:
	_rng.seed = 0x57494e44
	_wind_player = _make_loop_player("WindBed", _synthesize_noise_loop(2.4, 0.045, 0.82))
	_water_player = _make_loop_player("WaterBed", _synthesize_noise_loop(2.9, 0.018, 0.58))
	_build_one_shot_streams()
	# Built after the one-shots so earlier seeded streams keep their sound.
	_planing_player = _make_loop_player("PlaningBed", _synthesize_noise_loop(1.7, 0.30, 0.97))
	_whistle_stream = _synthesize_whistle_loop(2.0, 880.0)
	_bird_stream = _synthesize_gull_call()
	# A saved playtest tuning applies to real play only, while tests keep defaults.
	if playback_available():
		tuning.load_file()
	music = AdaptiveMusic.new()
	music.name = "AdaptiveMusic"
	music.tuning = tuning
	add_child(music)
	# A foil's wing sings as it flies with no hull hiss. The tone uses no
	# random numbers, so it does not perturb any seeded stream.
	_foil_player = _make_loop_player("FoilHum", _synthesize_tone_loop(1.0, 330.0))
	_foil_player.volume_db = to_db(0.0)
	var events := get_node_or_null("/root/GameEvents")
	if events != null:
		events.telemetry_updated.connect(_on_telemetry)
		events.gust_arrived.connect(_on_gust)
		events.planing_changed.connect(_on_planing_changed)
		events.sail_pumped.connect(_on_sail_pumped)
		events.harness_hooked.connect(_on_harness_hooked)
		events.jump_started.connect(_on_jump)
		events.water_impact.connect(_on_water_impact)
		events.wipeout_started.connect(_on_wipeout)
		events.recovery_phase_changed.connect(_on_recovery_phase)
		events.gate_cleared.connect(_on_gate_cleared)
		events.lap_completed.connect(_on_lap_completed)
		events.trick_landed.connect(_on_trick_landed)
		events.trick_bailed.connect(_on_trick_bailed)
		events.grind_started.connect(_on_grind_started)
		events.grind_ended.connect(_on_grind_ended)
		events.signature_trick_started.connect(_on_signature_trick_started)
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null:
		settings.settings_changed.connect(_on_settings_changed)
		_on_settings_changed(settings.snapshot())

## Attaches positional 3D ambience and mounts the rig whistle on player.
func configure(player: Node, _world: Node = null) -> void:
	if ambience == null:
		ambience = AudioAmbience.new()
		ambience.name = "Ambience"
		ambience.tuning = tuning
		ambience.master_volume = _master_volume
		add_child(ambience)
		ambience.configure(player as Node3D, _whistle_stream, _bird_stream)

func _exit_tree() -> void:
	# Release generated playback references explicitly so short headless runs and
	# hot reloads do not retain loop streams until engine teardown.
	for audio_player in [_wind_player, _water_player, _planing_player, _foil_player]:
		if is_instance_valid(audio_player):
			audio_player.stop()
			audio_player.stream = null

func _make_loop_player(player_name: String, stream: AudioStreamWAV) -> AudioStreamPlayer:
	var audio_player := AudioStreamPlayer.new()
	audio_player.name = player_name
	audio_player.stream = stream
	audio_player.bus = "Master"
	add_child(audio_player)
	# Headless and Dummy-audio runs have no real mixer callback to retire WAV
	# playback objects, so streams stay attached without playing.
	if playback_available():
		audio_player.play()
	return audio_player

func _on_telemetry(data: Dictionary) -> void:
	_last_speed_mps = float(data.get("speed_mps", 0.0))
	_last_wind_mps = float(data.get("true_wind_mps", 0.0))
	_last_planing = clampf(float(data.get("planing_factor", 0.0)), 0.0, 1.0)
	var wind_mix := clampf((_last_wind_mps - 2.0) / 18.0, 0.0, 1.0)
	var water_mix := clampf(_last_speed_mps / 15.0, 0.0, 1.0)
	_wind_player.volume_db = to_db(_master_volume * lerpf(0.08, 0.42, wind_mix))
	_wind_player.pitch_scale = lerpf(0.82, 1.28, wind_mix)
	_water_player.volume_db = to_db(_master_volume * lerpf(0.025, 0.34, water_mix))
	_water_player.pitch_scale = lerpf(0.76, 1.34, water_mix)
	# A bright hull hiss that only speaks up once the board is skimming.
	var planing_mix := smoothstep(0.3, 1.0, _last_planing)
	var foiling := bool(data.get("foiling", false))
	if foiling:
		planing_mix = 0.0
	_foil_player.volume_db = to_db(_master_volume * 0.16 * smoothstep(3.0, 12.0, _last_speed_mps) if foiling else 0.0)
	_foil_player.pitch_scale = lerpf(0.8, 1.6, clampf(_last_speed_mps / 18.0, 0.0, 1.0))
	_planing_player.volume_db = to_db(_master_volume * 0.30 * planing_mix)
	_planing_player.pitch_scale = lerpf(0.92, 1.22, water_mix)

func _on_sail_pumped(strength: float) -> void:
	# A deeper reach makes a fuller pull, so it sounds louder and higher.
	_play_event("rig.pump", _master_volume * lerpf(0.22, 0.36, strength), lerpf(0.9, 1.25, strength))

func _on_planing_changed(is_planing: bool) -> void:
	if is_planing:
		_play_event("board.plane_entry", _master_volume * 0.40, 1.0)
	else:
		_play_event("board.plane_exit", _master_volume * 0.22, 1.0)

func _on_harness_hooked(hooked: bool) -> void:
	# The hook clacking onto the line, or the line flicking free.
	if hooked:
		_play_event("rig.harness_hook", _master_volume * 0.28, 1.0)
	else:
		_play_event("rig.harness_unhook", _master_volume * 0.16, 0.8)

func _on_gust(strength: float, _direction: Vector3) -> void:
	var intensity := clampf(strength if strength <= 1.5 else strength / 20.0, 0.25, 1.0)
	_play_event("wind.gust", _master_volume * intensity * 0.42, lerpf(0.85, 1.15, intensity))

func _on_jump() -> void:
	_play_event("air.jump", _master_volume * 0.34, 1.0)

func _on_water_impact(speed: float) -> void:
	_play_event("air.water_impact", _master_volume * clampf(speed / 12.0, 0.1, 0.65), 1.0)

func _on_wipeout(_reason: String, sail_force_n: float) -> void:
	var impact := clampf(sail_force_n / 1200.0, 0.35, 1.0)
	_play_event("crash.wipeout", _master_volume * lerpf(0.28, 0.72, impact), lerpf(0.88, 1.08, impact))

func _on_recovery_phase(phase: String) -> void:
	match phase.to_lower():
		"treading":
			_play_event("recovery.treading", _master_volume * 0.46, 1.0)
		"climbing":
			_play_event("recovery.climbing", _master_volume * 0.38, 1.0)

func _on_gate_cleared(_gate_index: int, gate_count: int, _split_seconds: float) -> void:
	var completion := clampf(float(_gate_index) / maxf(float(gate_count), 1.0), 0.0, 1.0)
	_play_event("course.gate", _master_volume * lerpf(0.30, 0.46, completion), lerpf(0.94, 1.12, completion))

func _on_lap_completed(_lap_number: int, _lap_seconds: float, _best_seconds: float, is_personal_best: bool) -> void:
	_play_event("course.lap", _master_volume * (0.62 if is_personal_best else 0.50), 1.0)

func _on_trick_landed(_label: String, score: int, combo_count: int, _total_score: int) -> void:
	var emphasis := clampf(float(score) / 2600.0 + float(combo_count - 1) * 0.08, 0.0, 1.0)
	_play_event("trick.land", _master_volume * lerpf(0.34, 0.62, emphasis), lerpf(0.96, 1.16, emphasis))

func _on_trick_bailed(_reason: String, lost_score: int) -> void:
	var emphasis := clampf(float(lost_score) / 2200.0, 0.0, 1.0)
	_play_event("trick.bail", _master_volume * lerpf(0.30, 0.56, emphasis), lerpf(1.04, 0.84, emphasis))

func _on_grind_started(_label: String) -> void:
	_play_event("grind.lock", _master_volume * 0.38, 1.0)

func _on_grind_ended(_label: String, score: int) -> void:
	if score <= 0:
		return
	var emphasis := clampf(float(score) / 1400.0, 0.0, 1.0)
	_play_event("grind.end", _master_volume * lerpf(0.26, 0.45, emphasis), lerpf(0.96, 1.10, emphasis))

func _on_signature_trick_started(_label: String) -> void:
	_play_event("trick.signature", _master_volume * 0.58, 1.0)

func _on_settings_changed(snapshot: Dictionary) -> void:
	_master_volume = clampf(float(snapshot.get("master_volume", 0.8)), 0.0, 1.0)
	if is_instance_valid(music):
		music.master_volume = _master_volume
	if is_instance_valid(ambience):
		ambience.master_volume = _master_volume
	if is_instance_valid(_wind_player):
		_on_telemetry({"speed_mps": _last_speed_mps, "true_wind_mps": _last_wind_mps, "planing_factor": _last_planing})

func _play_one_shot(stream: AudioStreamWAV, linear_volume: float, pitch: float) -> void:
	if not playback_available():
		return
	var one_shot := AudioStreamPlayer.new()
	one_shot.stream = stream
	one_shot.volume_db = to_db(linear_volume)
	one_shot.pitch_scale = pitch
	add_child(one_shot)
	one_shot.finished.connect(one_shot.queue_free)
	one_shot.play()

## Returns the cached synthesized AudioStreamWAV for the given cue name, or null.
func get_one_shot_stream(name: String) -> AudioStreamWAV:
	return _one_shot_streams.get(name) as AudioStreamWAV

func _build_one_shot_streams() -> void:
	# Streams are synthesized once so event playback stays allocation-light. The
	# cache is also inspectable in Dummy/headless runs, where playback is skipped.
	_one_shot_streams = {
		"gust": _synthesize_noise_burst(0.48, 0.04, 0.90),
		"jump": _synthesize_chirp(0.22, 170.0, 390.0),
		"landing": _synthesize_chirp(0.28, 110.0, 72.0),
		"wipeout": _synthesize_noise_burst(0.52, 0.13, 0.92),
		"water_entry": _synthesize_noise_burst(0.34, 0.18, 0.66),
		"reboard": _synthesize_chirp(0.20, 126.0, 228.0),
		"gate_clear": _synthesize_chirp(0.18, 520.0, 760.0),
		"lap_complete": _synthesize_chirp(0.46, 360.0, 940.0),
		"trick_land": _synthesize_chirp(0.24, 310.0, 620.0),
		"trick_bail": _synthesize_noise_burst(0.38, 0.16, 0.74),
		"grind_lock": _synthesize_chirp(0.16, 690.0, 410.0),
		"grind_end": _synthesize_chirp(0.20, 420.0, 710.0),
		"signature": _synthesize_chirp(0.42, 250.0, 980.0),
		"plane_entry": _synthesize_noise_burst(0.55, 0.30, 0.95),
		"plane_exit": _synthesize_chirp(0.32, 190.0, 92.0),
		"pump": _synthesize_noise_burst(0.26, 0.06, 0.55),
		"harness": _synthesize_chirp(0.07, 1250.0, 820.0),
	}

## Returns the sorted list of available synthesized one-shot cue names.
func cue_names() -> Array:
	var names := _one_shot_streams.keys()
	names.sort()
	return names

# Plays the cue mapped to an event, scaling the handler's base volume and pitch
# by the corresponding AudioTuning row.
func _play_event(event_id: String, linear_volume: float, pitch: float) -> void:
	var row := tuning.event(event_id)
	last_event = {
		"id": event_id,
		"cue": str(row.cue),
		"volume": linear_volume * float(row.volume),
		"pitch": pitch * float(row.pitch),
	}
	var stream := get_one_shot_stream(row.cue)
	if stream != null:
		_play_one_shot(stream, last_event.volume, last_event.pitch)

## Plays an event's mapped cue at mid emphasis for the audio tuning panel.
func audition(event_id: String) -> void:
	_play_event(event_id, _master_volume * 0.45, 1.0)

func _crossfade_loop(samples: PackedFloat32Array, crossfade: int) -> void:
	var count := samples.size()
	for index in range(crossfade):
		var blend := float(index) / float(crossfade)
		var tail_index := count - crossfade + index
		var mixed := lerpf(samples[tail_index], samples[index], blend)
		samples[tail_index] = mixed
		samples[index] = mixed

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
	# Crossfade the loop boundary so the deterministic loop does not click.
	_crossfade_loop(samples, mini(count / 5, int(0.20 * SAMPLE_RATE)))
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

# Synthesizes a steady tone with a slow beat that loops seamlessly because a
# whole number of cycles fits the loop duration.
func _synthesize_tone_loop(duration: float, hz: float) -> AudioStreamWAV:
	var count := maxi(64, int(duration * SAMPLE_RATE))
	var samples := PackedFloat32Array()
	samples.resize(count)
	var cycles := roundf(hz * duration)
	for index in range(count):
		var phase := TAU * float(index) / float(count)
		var beat := 0.8 + 0.2 * sin(phase * 3.0)
		samples[index] = (sin(phase * cycles) * 0.6 + sin(phase * cycles * 2.0) * 0.18 + sin(phase * (cycles + 3.0)) * 0.12) * beat
	return _wav_from_samples(samples, true)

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

# Synthesizes wind singing across the rig using noise through a narrow resonator
# whose center frequency wavers slowly, plus a faint pure partial.
func _synthesize_whistle_loop(duration: float, center_hz: float) -> AudioStreamWAV:
	var count := int(duration * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	var radius := exp(-PI * 70.0 / float(SAMPLE_RATE))
	var previous := 0.0
	var before_previous := 0.0
	var peak := 0.0001
	for index in range(count):
		var progress := float(index) / float(count)
		var frequency := center_hz * (1.0 + 0.025 * sin(TAU * 3.0 * progress) + 0.01 * sin(TAU * 7.0 * progress))
		var resonance := 2.0 * radius * cos(TAU * frequency / float(SAMPLE_RATE)) * previous - radius * radius * before_previous
		var value := resonance + (1.0 - radius) * _rng.randf_range(-1.0, 1.0)
		before_previous = previous
		previous = value
		samples[index] = value
		peak = maxf(peak, absf(value))
	for index in range(count):
		var progress := float(index) / float(count)
		samples[index] = samples[index] / peak * 0.8 + sin(TAU * center_hz * progress * duration) * 0.06
	_crossfade_loop(samples, int(0.15 * SAMPLE_RATE))
	return _wav_from_samples(samples, true)

# Synthesizes a two-note gull call using rising then falling harmonics with rasp.
func _synthesize_gull_call() -> AudioStreamWAV:
	var syllables := [
		{"start": 0.0, "length": 0.46, "from_hz": 1350.0, "peak_hz": 2250.0, "to_hz": 1050.0},
		{"start": 0.56, "length": 0.18, "from_hz": 1600.0, "peak_hz": 2000.0, "to_hz": 1500.0},
	]
	var count := int(0.8 * SAMPLE_RATE)
	var samples := PackedFloat32Array()
	samples.resize(count)
	for syllable in syllables:
		var start := int(float(syllable.start) * SAMPLE_RATE)
		var length := int(float(syllable.length) * SAMPLE_RATE)
		var phase := 0.0
		for offset in range(length):
			var progress := float(offset) / float(length)
			var frequency: float
			if progress < 0.18:
				frequency = lerpf(syllable.from_hz, syllable.peak_hz, progress / 0.18)
			else:
				frequency = lerpf(syllable.peak_hz, syllable.to_hz, (progress - 0.18) / 0.82)
			phase += TAU * frequency / float(SAMPLE_RATE)
			var envelope := minf(1.0, progress / 0.06) * pow(1.0 - progress, 1.4)
			var rasp := 0.8 + 0.2 * sin(TAU * 48.0 * float(offset) / float(SAMPLE_RATE))
			samples[start + offset] += (sin(phase) * 0.6 + sin(phase * 2.0) * 0.28 + sin(phase * 3.0) * 0.12) * envelope * rasp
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

## Converts a linear gain to decibels, clamping near zero to avoid -INF.
static func to_db(value: float) -> float:
	return linear_to_db(maxf(value, 0.0001))

## Returns true when a real display and non-Dummy audio driver are active.
static func playback_available() -> bool:
	return DisplayServer.get_name() != "headless" and AudioServer.get_driver_name() != "Dummy"
