class_name AdaptiveMusic
extends Node

## Layered score on Godot's AudioStreamInteractive. The three clips share one
## tempo and song position and differ only in which stems they mix:
##   drift    pad and gust swell: off the plane, crashed or recovering
##   planing  adds bass and drums: on the plane
##   combo    adds the lead: for a while after a landed trick combo
## A change waits for the next beat (the next bar when calming to drift) and
## cross-fades at the same song position, so layers enter in time. The gust
## stem follows the live gust factor on every clip, so gusts swell the music
## without a clip change. Stem levels come from AudioTuning.

const BPM := 100.0
const BAR_BEATS := 4
const BEAT_COUNT := 32
const STEM_DIR := "res://assets/audio/music/"
const STEMS: Array[String] = ["pad", "bass", "drums", "gust", "lead"]
const CLIP_NAMES: Array[StringName] = [&"drift", &"planing", &"combo"]
const CLIP_STEMS := {
	&"drift": ["pad", "gust"],
	&"planing": ["pad", "bass", "drums", "gust"],
	&"combo": ["pad", "bass", "drums", "gust", "lead"],
}
## Landing a combo of at least this many moves brings in the lead.
const COMBO_MIN := 2
const COMBO_HOLD_SECONDS := 12.0
## A gust event lifts the swell this far, then lets go over GUST_BUMP_SECONDS.
const GUST_BUMP_SECONDS := 4.0
## The swell keeps a breath of air even in steady wind.
const GUST_FLOOR := 0.2
const GUST_SMOOTHING_PER_SECOND := 1.8

var tuning: AudioTuning
var master_volume := 0.8
var stream: AudioStreamInteractive
var player: AudioStreamPlayer
## The clip the music is in or heading to.
var current_clip: StringName = &"drift"
## Playtest audition: when set, this clip plays regardless of the game state.
var forced_clip: StringName = &""
## Smoothed 0..1 gust level driving the gust stem.
var gust_level := 0.0

var _planing := false
var _wiped_out := false
var _telemetry_combo := 0
var _telemetry_gust := 0.0
var _gust_bump := 0.0
var _combo_seconds_left := 0.0
var _clip_mixes: Dictionary = {}

func _ready() -> void:
	if tuning == null:
		tuning = AudioTuning.new()
	stream = build_stream()
	player = AudioStreamPlayer.new()
	player.name = "MusicPlayer"
	player.stream = stream
	add_child(player)
	apply_levels()
	var events := get_node_or_null("/root/GameEvents")
	if events != null:
		events.telemetry_updated.connect(_on_telemetry)
		events.planing_changed.connect(_on_planing_changed)
		events.gust_arrived.connect(_on_gust)
		events.trick_landed.connect(_on_trick_landed)
		events.grind_ended.connect(_on_grind_ended)
		events.trick_bailed.connect(_on_combo_broken)
		events.wipeout_started.connect(_on_wipeout)
		events.run_reset.connect(_on_run_reset)
	if AudioDirector.playback_available():
		player.play()

func _exit_tree() -> void:
	if is_instance_valid(player):
		player.stop()
		player.stream = null

func build_stream() -> AudioStreamInteractive:
	var stems := {}
	for stem_name in STEMS:
		stems[stem_name] = load(STEM_DIR + stem_name + ".ogg")
	var interactive := AudioStreamInteractive.new()
	interactive.clip_count = CLIP_NAMES.size()
	for index in CLIP_NAMES.size():
		var clip_name := CLIP_NAMES[index]
		var names: Array = CLIP_STEMS[clip_name]
		var mix := AudioStreamSynchronized.new()
		mix.stream_count = names.size()
		for stem_index in names.size():
			mix.set_sync_stream(stem_index, stems[names[stem_index]])
		interactive.set_clip_name(index, clip_name)
		interactive.set_clip_stream(index, mix)
		_clip_mixes[clip_name] = mix
	interactive.initial_clip = 0
	# Lookup prefers (any -> drift) over (any -> any), so calming down waits for
	# the bar line and fades over a full bar; building up answers on the beat.
	interactive.add_transition(
		AudioStreamInteractive.CLIP_ANY, AudioStreamInteractive.CLIP_ANY,
		AudioStreamInteractive.TRANSITION_FROM_TIME_NEXT_BEAT,
		AudioStreamInteractive.TRANSITION_TO_TIME_SAME_POSITION,
		AudioStreamInteractive.FADE_CROSS, 2.0)
	interactive.add_transition(
		AudioStreamInteractive.CLIP_ANY, CLIP_NAMES.find(&"drift"),
		AudioStreamInteractive.TRANSITION_FROM_TIME_NEXT_BAR,
		AudioStreamInteractive.TRANSITION_TO_TIME_SAME_POSITION,
		AudioStreamInteractive.FADE_CROSS, 4.0)
	return interactive

func _process(delta: float) -> void:
	_combo_seconds_left = maxf(0.0, _combo_seconds_left - delta)
	_gust_bump = maxf(0.0, _gust_bump - delta / GUST_BUMP_SECONDS)
	var gust_target := maxf(_telemetry_gust, _gust_bump)
	gust_level = lerpf(gust_level, gust_target, 1.0 - exp(-GUST_SMOOTHING_PER_SECOND * delta))
	apply_levels()
	_switch_to(forced_clip if not forced_clip.is_empty() else choose_clip())

## The clip the game state asks for, ignoring any playtest audition.
func choose_clip() -> StringName:
	if _wiped_out:
		return &"drift"
	if _combo_seconds_left > 0.0:
		return &"combo"
	if _planing:
		return &"planing"
	return &"drift"

func apply_levels() -> void:
	player.volume_db = _to_db(master_volume * tuning.level("music.master"))
	var gust := lerpf(GUST_FLOOR, 1.0, gust_level)
	for clip_name in _clip_mixes:
		var mix: AudioStreamSynchronized = _clip_mixes[clip_name]
		var names: Array = CLIP_STEMS[clip_name]
		for stem_index in names.size():
			var stem_level := tuning.level("music." + names[stem_index])
			if names[stem_index] == "gust":
				stem_level *= gust
			# Synchronized streams read stem volumes while mixing, so this is live.
			mix.set_sync_stream_volume(stem_index, _to_db(stem_level))

func _switch_to(clip_name: StringName) -> void:
	if clip_name == current_clip:
		return
	current_clip = clip_name
	if not player.playing:
		return
	var playback := player.get_stream_playback() as AudioStreamPlaybackInteractive
	if playback != null:
		playback.switch_to_clip_by_name(clip_name)

func _on_telemetry(data: Dictionary) -> void:
	_wiped_out = bool(data.get("wiped_out", false))
	_telemetry_combo = int(data.get("trick_combo", 0))
	_telemetry_gust = clampf(float(data.get("gust_factor", 0.0)), 0.0, 1.0)

func _on_planing_changed(is_planing: bool) -> void:
	_planing = is_planing

func _on_gust(strength: float, _direction: Vector3) -> void:
	# Same normalization as the gust cue: 0..1.5 factors or m/s strengths.
	_gust_bump = maxf(_gust_bump, clampf(strength if strength <= 1.5 else strength / 20.0, 0.25, 1.0))

func _on_trick_landed(_label: String, _score: int, combo_count: int, _total_score: int) -> void:
	if combo_count >= COMBO_MIN:
		_combo_seconds_left = COMBO_HOLD_SECONDS

func _on_grind_ended(_label: String, score: int) -> void:
	# A clean rail extends the chain the last telemetry reported.
	if score > 0 and _telemetry_combo + 1 >= COMBO_MIN:
		_combo_seconds_left = COMBO_HOLD_SECONDS

func _on_combo_broken(_reason: String, _lost_score: int) -> void:
	_combo_seconds_left = 0.0

func _on_wipeout(_reason: String, _sail_force_n: float) -> void:
	_wiped_out = true
	_planing = false
	_combo_seconds_left = 0.0

func _on_run_reset() -> void:
	_planing = false
	_wiped_out = false
	_combo_seconds_left = 0.0
	_gust_bump = 0.0

func _to_db(value: float) -> float:
	return linear_to_db(maxf(value, 0.0001))
