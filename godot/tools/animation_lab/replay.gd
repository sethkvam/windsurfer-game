extends Node3D

## Seeks rebuild and replay the contact solver at 60 Hz. Rewinding therefore
## cannot inherit hands, recovery transitions or stepping from a later frame.
const Catalog := preload("res://tools/animation_lab/catalog.gd")
const Presentation := preload("res://player/rider_presentation.gd")
const Tuning := preload("res://player/rider_animation_tuning.gd")
var visual: Presentation
var clip: Dictionary
var tuning: Tuning
var authored := true
var tick := -1
var frame: Presentation.Frame
var board := Node3D.new()
var _visual_authored := true

func _ready() -> void:
	add_child(board)

func configure(value: Dictionary, profile: Tuning, use_authored: bool) -> void:
	clip = value
	tuning = profile
	authored = use_authored
	restart()

func restart() -> void:
	board.position = Vector3.ZERO
	if visual != null and _visual_authored != authored:
		board.remove_child(visual)
		visual.free()
		visual = null
	if visual == null:
		visual = Presentation.new(Presentation.HERO_ASSET_PATH if authored else "")
		_visual_authored = authored
		board.add_child(visual)
	visual.restart_preview(tuning)
	frame = Catalog.sample(clip, 0.0).frame
	# Both lanes begin from the same settled stance.
	for warmup in 45:
		visual.advance(frame, Catalog.DT)
	tick = -1

func seek(target_tick: int) -> void:
	var end := roundi(float(clip.duration) * Catalog.FPS)
	target_tick = clampi(target_tick, 0, end)
	if target_tick < tick:
		restart()
	while tick < target_tick:
		tick += 1
		var state := Catalog.sample(clip, tick * Catalog.DT)
		var was_trick := frame.trick_active
		frame = state.frame
		if was_trick and not frame.trick_active:
			visual.clear_trick_pose(frame.heel_angle)
		board.position.y = state.height
		visual.advance(frame, Catalog.DT)
	# Pin shader time to the playhead, too. Native gameplay retains wall time.
	visual.set_preview_time(tick * Catalog.DT)

func telemetry() -> String:
	if frame.trick_active:
		return "Pitch %3.0f°  ·  Spin %3.0f°  ·  Height %.2f m" % [rad_to_deg(frame.trick_rotation.x), rad_to_deg(frame.trick_rotation.y), board.position.y]
	var hands := int(visual.stance.posed_gripping.get("Left", false)) + int(visual.stance.posed_gripping.get("Right", false))
	return "Feet %d/2  ·  Hands %d/2  ·  %s" % [visual.supported_feet(), hands, String(frame.recovery_phase).capitalize()]
