extends Node3D

## Deterministic 60 Hz motion replay lane for Animation Lab. Seeks rebuild and
## replay the contact solver from tick 0 so rewinding cannot inherit hands,
## recovery transitions, or stepping from a later frame. Simulated clips show
## the stance advanced by a headless RiderSim (SimClip), while pose fixtures
## advance the presentation's own stance from Catalog frames.
const Catalog := preload("res://tools/animation_lab/catalog.gd")
const SimClip := preload("res://tools/animation_lab/sim_clip.gd")
const Presentation := preload("res://player/rider_presentation.gd")
const Tuning := preload("res://player/rider_animation_tuning.gd")
const RigContact := preload("res://physics/rig_body_contact.gd")

## Active RiderPresentation displaying the board, sail, and rider rig.
var visual: Presentation
## Currently configured clip metadata dictionary.
var clip: Dictionary
## Animation tuning resource applied to this replay lane.
var tuning: Tuning
## Whether the lane displays the authored GLB rig (true) or procedural fallback.
var authored := true
## Last evaluated simulation tick, or -1 before the first seek.
var tick := -1
## Latest presentation frame applied to visual.
var frame: Presentation.Frame
## Parent node translating the board and visual vertically for waves and jumps.
var board := Node3D.new()
## Latest rig-contact roll moment in newton-meters.
var roll_moment_nm := 0.0
## Peak absolute rig-contact roll moment observed from tick 0 to the playhead.
var peak_roll_nm := 0.0
## Latest clearance between the rider body and sail in meters.
var clearance_m := 0.0
## Minimum body-to-sail clearance observed from tick 0 to the playhead.
var min_clearance_m := INF
## Active SimClip driver for simulated motions, or null for pose fixtures.
var sim_clip: SimClip

var _visual_authored := true
var _wind: WindField

func _ready() -> void:
	add_child(board)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _wind != null:
		_wind.free()

## Sets the clip, animation tuning profile, and rig mode, then restarts from tick 0.
func configure(value: Dictionary, profile: Tuning, use_authored: bool) -> void:
	clip = value
	tuning = profile
	authored = use_authored
	restart()

## Resets the rig, simulated rider (if any), and peak telemetry back to tick 0.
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
	if Catalog.simulated(clip):
		if _wind == null:
			_wind = SimClip.make_field()
		if sim_clip == null:
			sim_clip = SimClip.new()
		sim_clip.rebuild(clip, _wind, tuning, self)
		visual.restart_preview(tuning, sim_clip.sim.stance)
		sim_clip.start()
		board.position.y = sim_clip.height()
	else:
		if sim_clip != null:
			_wind.clear_shadow(sim_clip.sim.get_instance_id())
			sim_clip = null
		visual.restart_preview(tuning)
		frame = Catalog.sample(clip, 0.0).frame
		# Both lanes begin from the same settled stance.
		for warmup in 45:
			visual.advance(frame, Catalog.DT)
	tick = -1
	peak_roll_nm = 0.0
	min_clearance_m = INF

## Advances (or restarts and replays) the clip deterministically to target_tick.
func seek(target_tick: int) -> void:
	var end := roundi(float(clip.duration) * Catalog.FPS)
	target_tick = clampi(target_tick, 0, end)
	if target_tick < tick:
		restart()
	while tick < target_tick:
		tick += 1
		var contact := visual.stance.rig_contact
		if sim_clip != null:
			# The sim loads the rig itself, and present_rider updates the visual each tick.
			sim_clip.advance_to(tick)
			board.position.y = sim_clip.height()
		else:
			var state := Catalog.sample(clip, tick * Catalog.DT)
			var was_trick := frame.trick_active
			frame = state.frame
			if was_trick and not frame.trick_active:
				visual.clear_trick_pose(frame.heel_angle)
			board.position.y = state.height
			visual.advance(frame, Catalog.DT)
			contact.load_support(Catalog.DT, frame.sail_force_n, visual.supported_feet())
		roll_moment_nm = contact.roll_moment_nm
		peak_roll_nm = maxf(peak_roll_nm, absf(roll_moment_nm))
		clearance_m = RigContact.clearance(visual.stance.rider, visual.stance.sail)
		min_clearance_m = minf(min_clearance_m, clearance_m)
	# Pin shader time to the playhead, too. Native gameplay retains wall time.
	visual.set_preview_time(tick * Catalog.DT)

# --- RiderSim presenter for simulated clips -------------------------------------

## RiderSim presenter callback that transforms and advances a simulated frame.
func present_rider(sim_frame: Presentation.Frame, delta: float) -> void:
	frame = sim_clip.lab_frame(sim_frame)
	visual.advance(frame, delta)

## RiderSim presenter callback that clears any active trick pose on visual.
func clear_trick_pose(heel_angle: float, preserve_rider_pose := false) -> void:
	visual.clear_trick_pose(heel_angle, preserve_rider_pose)

## RiderSim presenter callback that applies a visual snap blend offset.
func smooth_snap(local_offset: Vector3, yaw_offset: float) -> void:
	visual.smooth_snap(local_offset, yaw_offset)

## RiderSim presenter callback that resets the presented rig pose on spawn.
func reset_presentation() -> void:
	visual.reset_pose(sim_clip.sim.heel_angle, sim_clip.sim.sail_rotation_angle)
	visual.rotation.x = sim_clip.sim.contact.pitch

## RiderSim presenter no-op hook for per-step simulation telemetry.
func publish_rider_step(_delta: float, _wind_sample: WindSample, _apparent: Vector3, _planing_factor: float, _boost_active: bool, _airborne: bool) -> void:
	pass

# ------------------------------------------------------------------------------

## Formats the two-line pose and contact telemetry readout shown beneath a lane.
func telemetry() -> String:
	var motion := ""
	if frame.trick_active:
		motion = "Pitch %3.0f°  ·  Spin %3.0f°  ·  Height %.2f m" % [rad_to_deg(frame.trick_rotation.x), rad_to_deg(frame.trick_rotation.y), board.position.y]
	else:
		var hands := int(visual.stance.posed_gripping.get("Left", false)) + int(visual.stance.posed_gripping.get("Right", false))
		motion = "Feet %d/2  ·  Hands %d/2  ·  %s" % [visual.supported_feet(), hands, String(frame.recovery_phase).capitalize()]
	return motion + "\n" + physics_readout()

## Formats the rig roll moment and sail clearance summary line.
func physics_readout() -> String:
	return "Rig roll %3.0f N·m (peak %3.0f)  ·  Sail gap %4.1f cm (min %4.1f)" % [absf(roll_moment_nm), peak_roll_nm, clearance_m * 100.0, min_clearance_m * 100.0]
