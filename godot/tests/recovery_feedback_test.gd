extends "res://tests/test_case.gd"

const RecoveryFeedbackScript := preload("res://player/recovery_feedback.gd")
const AudioDirectorScript := preload("res://audio/audio_director.gd")
const GameSettingsScript := preload("res://core/game_settings.gd")
const GameEventsScript := preload("res://core/game_events.gd")
const StyleDirectorScript := preload("res://styles/style_director.gd")

var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var settings := root.get_node_or_null("GameSettings")
	if settings == null:
		settings = GameSettingsScript.new()
		settings.name = "GameSettings"
		root.add_child(settings)
	var events := root.get_node_or_null("GameEvents")
	if events == null:
		events = GameEventsScript.new()
		events.name = "GameEvents"
		root.add_child(events)
	var original: Dictionary = settings.snapshot()

	var player := Node3D.new()
	player.name = "RecoveryFeedbackPlayer"
	root.add_child(player)
	var feedback := RecoveryFeedbackScript.new()
	feedback.name = "RecoveryFeedback"
	player.add_child(feedback)
	feedback.configure(func() -> Vector3: return Vector3(1.1, 0.08, -0.45))
	# As in main.gd, the scene's StyleDirector hears each settings change after
	# RecoveryFeedback and budgets every particle system under its root.
	var style := StyleDirectorScript.new()
	root.add_child(style)
	style.apply_current_style(player)
	await process_frame

	var impact := feedback.get_node_or_null("RecoveryImpactSpray") as GPUParticles3D
	var entry := feedback.get_node_or_null("RecoveryEntrySplash") as GPUParticles3D
	var climb := feedback.get_node_or_null("RecoveryClimbSpray") as GPUParticles3D
	var foam := feedback.get_node_or_null("RecoveryTreadingFoam") as GPUParticles3D
	var ring := feedback.get_node_or_null("RecoveryWaterRing") as MeshInstance3D
	_check(entry != null and entry.visibility_aabb.size.length() < 16.0, "entry splash has a bounded particle AABB")
	_check(ring != null and ring.material_override is ShaderMaterial, "water ring uses a transparent runtime shader")
	_check(is_equal_approx(feedback.position.x, 1.1) and is_equal_approx(feedback.position.z, -0.45), "feedback uses its supplied water contact")

	events.wipeout_started.emit("test wipeout", 880.0)
	_check(feedback.active_phase == "catapult", "wipeout enters catapult feedback")
	_check(impact != null and impact.emitting, "catapult starts an impact crown")
	_check(ring != null and ring.visible, "catapult starts a finite expanding ring")
	var impulses_after_catapult: int = feedback.effect_impulse_count
	events.recovery_phase_changed.emit("catapult")
	_check(feedback.effect_impulse_count == impulses_after_catapult, "repeated recovery phases are idempotent")

	events.recovery_phase_changed.emit("treading")
	_check(feedback.active_phase == "treading", "treading phase is observable")
	_check(entry != null and entry.emitting, "water entry creates its distinct splash burst")
	_check(foam != null and foam.emitting, "treading leaves readable looping foam contact")
	_check(feedback.active_effect_count() >= 2, "treading retains bounded active presentation effects")

	events.recovery_phase_changed.emit("climbing")
	_check(feedback.active_phase == "climbing", "climbing phase is observable")
	_check(climb != null and climb.emitting, "climbing adds a short reboard spray")
	_check(foam != null and not foam.emitting, "climbing stops treading foam")
	var climb_ring_scale := ring.scale.x
	feedback._process(0.3)
	_check(ring.scale.x > climb_ring_scale + 0.1, "the climbing ring expands rather than freezing")
	feedback._process(1.0)
	_check(not ring.visible, "the climbing ring fades out before the rider is aboard")
	events.recovery_phase_changed.emit("riding")
	await process_frame
	_check(feedback.active_phase == "riding" and feedback.active_effect_count() == 0, "riding clears recovery-only effects")

	settings.set_graphics_quality(GameSettingsScript.GraphicsQuality.PERFORMANCE)
	await process_frame
	var performance_amount := entry.amount if entry != null else 0
	var performance_impact := impact.amount if impact != null else 0
	_check(performance_amount <= 16, "Performance caps recovery splash allocation to its particle budget")
	_check(performance_impact < int(settings.get_graphics_budget().spray_particles), "the impact crown takes its share of the spray budget, not all of it")
	settings.set_reduced_motion(true)
	await process_frame
	_check(entry != null and entry.amount < performance_amount and entry.speed_scale < 0.6, "reduced motion lowers recovery particle density and motion")
	_check(impact != null and impact.amount < performance_impact, "reduced motion thins the impact crown too")
	events.recovery_phase_changed.emit("treading")
	await process_frame
	_check(foam != null and foam.amount_ratio <= 0.35, "reduced motion softens the treading loop")

	var audio := AudioDirectorScript.new()
	audio.name = "RecoveryAudio"
	root.add_child(audio)
	await process_frame
	for cue in ["wipeout", "water_entry", "reboard", "gate_clear", "lap_complete"]:
		var stream := audio.get_one_shot_stream(cue)
		_check(stream != null and stream.data.size() > 64 and stream.mix_rate == AudioDirector.SAMPLE_RATE, "audio cache synthesizes " + cue + " PCM")
	events.wipeout_started.emit("test wipeout", 1000.0)
	_check(str(audio.last_event.get("id", "")) == "crash.wipeout", "a wipeout plays its audio event")
	events.recovery_phase_changed.emit("treading")
	_check(str(audio.last_event.get("id", "")) == "recovery.treading", "treading water plays its recovery event")
	events.recovery_phase_changed.emit("climbing")
	_check(str(audio.last_event.get("id", "")) == "recovery.climbing", "climbing back on plays its recovery event")
	events.gate_cleared.emit(1, 3, 18.2)
	_check(str(audio.last_event.get("id", "")) == "course.gate", "a cleared gate plays its achievement event")
	events.lap_completed.emit(1, 52.4, 52.4, true)
	_check(str(audio.last_event.get("id", "")) == "course.lap", "a completed lap plays its achievement event")

	settings.set_art_style(int(original.art_style))
	settings.set_graphics_quality(int(original.graphics_quality))
	settings.set_kit(Kit.from_dict(original))
	settings.set_reduced_motion(bool(original.reduced_motion))
	settings.set_master_volume(float(original.master_volume))
	audio.queue_free()
	style.queue_free()
	player.queue_free()
	await process_frame
	if _failures == 0:
		print("PASS recovery_feedback_test")
	quit(_failures)

func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures += 1
		push_error("FAIL: " + message)
