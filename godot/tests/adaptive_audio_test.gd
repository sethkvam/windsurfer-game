extends "res://tests/test_case.gd"

## Adaptive music follows planing, gusts and combos on the beat; ambience sits
## in the world and the rig whistle tracks apparent wind; the playtest panel's
## edits reach what the director plays.

const AudioDirectorScript := preload("res://audio/audio_director.gd")
const AudioTuningPanelScript := preload("res://ui/audio_tuning_panel.gd")
const TestTemp := preload("res://tests/test_temp.gd")

var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var events := root.get_node_or_null("GameEvents")
	if events == null:
		events = preload("res://core/game_events.gd").new()
		events.name = "GameEvents"
		root.add_child(events)

	var rider := Node3D.new()
	rider.name = "AdaptiveAudioRider"
	root.add_child(rider)
	var audio := AudioDirectorScript.new()
	audio.name = "AdaptiveAudio"
	root.add_child(audio)
	audio.configure(rider, null)
	await process_frame

	# Beat-synced transitions need tempo metadata on every looping stem.
	var music := audio.music
	var stream := music.stream
	_check(stream.clip_count == 3 and stream.get_clip_name(0) == &"drift" and stream.get_clip_name(1) == &"planing" and stream.get_clip_name(2) == &"combo", "the score has drift, planing and combo clips")
	for index in stream.clip_count:
		var mix := stream.get_clip_stream(index) as AudioStreamSynchronized
		for stem_index in mix.stream_count:
			var stem := mix.get_sync_stream(stem_index) as AudioStreamOggVorbis
			_check(stem != null and stem.loop and is_equal_approx(stem.bpm, AdaptiveMusic.BPM) and stem.beat_count == AdaptiveMusic.BEAT_COUNT and stem.bar_beats == AdaptiveMusic.BAR_BEATS, "clip %d stem %d loops with the score's tempo" % [index, stem_index])
	var any := AudioStreamInteractive.CLIP_ANY
	_check(stream.get_transition_from_time(any, any) == AudioStreamInteractive.TRANSITION_FROM_TIME_NEXT_BEAT and stream.get_transition_from_time(any, 0) == AudioStreamInteractive.TRANSITION_FROM_TIME_NEXT_BAR, "building up waits for the beat; calming down to drift waits for the bar")

	# Clip choice follows the game.
	_check(music.current_clip == &"drift", "music starts in drift")
	events.planing_changed.emit(true)
	music._process(0.1)
	_check(music.current_clip == &"planing", "getting on the plane brings in bass and drums")
	events.trick_landed.emit("Spock", 900, 1, 900)
	music._process(0.1)
	_check(music.current_clip == &"planing", "a single trick is not a combo")
	events.trick_landed.emit("Forward", 1400, 2, 2300)
	music._process(0.1)
	_check(music.current_clip == &"combo", "a landed combo brings in the lead")
	music._process(AdaptiveMusic.COMBO_HOLD_SECONDS)
	_check(music.current_clip == &"planing", "the lead leaves when the combo goes cold")
	events.trick_landed.emit("Forward", 1400, 3, 3700)
	events.wipeout_started.emit("catapult", 900.0)
	music._process(0.1)
	_check(music.current_clip == &"drift", "a wipeout drops the music to drift")
	music.forced_clip = &"combo"
	music._process(0.1)
	_check(music.current_clip == &"combo", "the panel can audition a clip")
	music.forced_clip = &""

	# Gusts swell the gust stem without changing clip.
	var gust_index: int = AdaptiveMusic.CLIP_STEMS[&"drift"].find("gust")
	var drift_mix := stream.get_clip_stream(0) as AudioStreamSynchronized
	var calm_db := drift_mix.get_sync_stream_volume(gust_index)
	events.gust_arrived.emit(1.0, Vector3.RIGHT)
	music._process(1.0)
	_check(drift_mix.get_sync_stream_volume(gust_index) > calm_db + 3.0, "a gust swells the gust stem")

	# Ambience is placed in the world; the whistle tracks apparent wind.
	var ambience := audio.ambience
	_check(ambience.whistle.get_parent() == rider and is_equal_approx(ambience.whistle.position.y, AudioAmbience.WHISTLE_MAST_HEIGHT_M), "the rig whistle rides at the masthead")
	var home: Array = GameConfig.ISLANDS[0]
	ambience.update_positions((home[1] as Vector3) + Vector3(100.0, 0.0, 0.0))
	var shore := ambience.surf_players[0].position
	_check(is_equal_approx(Vector2(shore.x, shore.z).distance_to(Vector2(home[1].x, home[1].z)), float(home[2])) and shore.x > float(home[1].x), "surf plays from the shore facing the listener")
	events.publish_telemetry({"apparent_wind_mps": 4.0})
	ambience._process(2.0)
	var light_level := ambience.whistle_level
	var light_pitch := ambience.whistle.pitch_scale
	events.publish_telemetry({"apparent_wind_mps": 22.0})
	ambience._process(2.0)
	_check(light_level < 0.05 and ambience.whistle_level > 0.8, "the whistle stays quiet in light air and sings in strong apparent wind")
	_check(ambience.whistle.pitch_scale > light_pitch + 0.5, "the whistle rises in pitch with apparent wind")

	# Tuning edits reach playback and survive a save.
	events.gust_arrived.emit(1.0, Vector3.RIGHT)
	var default_volume := float(audio.last_event.volume)
	audio.tuning.set_event("wind.gust", "cue", "plane_entry")
	audio.tuning.set_event("wind.gust", "volume", 0.5)
	events.gust_arrived.emit(1.0, Vector3.RIGHT)
	_check(audio.last_event.cue == "plane_entry" and is_equal_approx(audio.last_event.volume, default_volume * 0.5), "a remapped event plays its new cue at the tuned volume")
	var path := TestTemp.path("windfall_audio_tuning_test.json")
	_check(audio.tuning.save_file(path) == OK, "tuning saves")
	var reloaded := AudioTuning.new()
	_check(reloaded.load_file(path) and reloaded.event("wind.gust").cue == "plane_entry" and is_equal_approx(reloaded.event("wind.gust").volume, 0.5), "a saved tuning loads back")
	DirAccess.remove_absolute(path)

	var panel := AudioTuningPanelScript.new()
	root.add_child(panel)
	panel.configure(audio)
	_check(panel.controls.size() == AudioTuning.EVENTS.size() + AudioTuning.MIX.size(), "the panel has a row for every event and mix level")
	_check((panel.controls["wind.gust"].cue as OptionButton).get_item_text((panel.controls["wind.gust"].cue as OptionButton).selected) == "plane_entry", "the panel shows the current mapping")
	(panel.controls["trick.bail"].cue as OptionButton).item_selected.emit(0)
	_check(audio.tuning.event("trick.bail").cue == "" and panel.mapped_label.text == "%d / %d mapped" % [AudioTuning.EVENTS.size() - 1, AudioTuning.EVENTS.size()], "unmapping an event updates the mapped count")
	(panel.controls["music.lead"].level as HSlider).value = 150.0
	_check(is_equal_approx(audio.tuning.level("music.lead"), 1.5), "a mix slider sets the stem level")
	panel.apply_filter("whistle")
	var whistle_row := panel.find_child("Mix_ambience_whistle", true, false) as Control
	var gust_row := panel.find_child("Event_wind_gust", true, false) as Control
	_check(whistle_row.visible and not gust_row.visible, "the filter narrows the list")
	if audio.music != null:
		panel.toggle()
		panel.clip_option.item_selected.emit(2)
		_check(not audio.music.forced_clip.is_empty(), "the open panel auditions a clip")
		panel.toggle()
		_check(audio.music.forced_clip.is_empty() and panel.clip_option.selected == 0, "closing the panel ends the audition")

	panel.queue_free()
	audio.queue_free()
	rider.queue_free()
	await process_frame
	if _failures == 0:
		print("PASS adaptive_audio_test")
	quit(_failures)

func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures += 1
		push_error("FAIL: " + message)
