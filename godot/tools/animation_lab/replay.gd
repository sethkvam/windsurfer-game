extends Node3D

## Seeks rebuild and replay the contact solver at 60 Hz. Rewinding therefore
## cannot inherit hands, recovery transitions or stepping from a later frame.
## Simulated clips show the stance a headless RiderSim advances (SimClip);
## pose fixtures advance the presentation's own stance from Catalog frames.
const Catalog := preload("res://tools/animation_lab/catalog.gd")
const SimClip := preload("res://tools/animation_lab/sim_clip.gd")
const Presentation := preload("res://player/rider_presentation.gd")
const Tuning := preload("res://player/rider_animation_tuning.gd")
const RigContact := preload("res://physics/rig_body_contact.gd")
var visual: Presentation
var clip: Dictionary
var tuning: Tuning
var authored := true
var tick := -1
var frame: Presentation.Frame
var board := Node3D.new()
## Rig-contact load as gameplay computes it from this stance, and the body's
## gap to the sail. Peaks cover the clip from tick 0 to the playhead.
var roll_moment_nm := 0.0
var peak_roll_nm := 0.0
var clearance_m := 0.0
var min_clearance_m := INF
var _visual_authored := true
## The rider sailing a simulated clip, or null for a pose fixture.
var sim_clip: SimClip
var _wind: WindField

func _ready() -> void:
	add_child(board)

func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _wind != null:
		_wind.free()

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

func seek(target_tick: int) -> void:
	var end := roundi(float(clip.duration) * Catalog.FPS)
	target_tick = clampi(target_tick, 0, end)
	if target_tick < tick:
		restart()
	while tick < target_tick:
		tick += 1
		var contact := visual.stance.rig_contact
		if sim_clip != null:
			# The sim loads the rig itself; `present_rider` shows each tick.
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

func present_rider(sim_frame: Presentation.Frame, delta: float) -> void:
	frame = sim_clip.lab_frame(sim_frame)
	visual.advance(frame, delta)

func clear_trick_pose(heel_angle: float, preserve_rider_pose := false) -> void:
	visual.clear_trick_pose(heel_angle, preserve_rider_pose)

func smooth_snap(local_offset: Vector3, yaw_offset: float) -> void:
	visual.smooth_snap(local_offset, yaw_offset)

func reset_presentation() -> void:
	visual.reset_pose(sim_clip.sim.heel_angle, sim_clip.sim.sail_rotation_angle)
	visual.rotation.x = sim_clip.sim.contact.pitch

func publish_rider_step(_delta: float, _wind_sample: WindSample, _apparent: Vector3, _planing_factor: float, _boost_active: bool, _airborne: bool) -> void:
	pass

# ------------------------------------------------------------------------------

func telemetry() -> String:
	var motion := ""
	if frame.trick_active:
		motion = "Pitch %3.0f°  ·  Spin %3.0f°  ·  Height %.2f m" % [rad_to_deg(frame.trick_rotation.x), rad_to_deg(frame.trick_rotation.y), board.position.y]
	else:
		var hands := int(visual.stance.posed_gripping.get("Left", false)) + int(visual.stance.posed_gripping.get("Right", false))
		motion = "Feet %d/2  ·  Hands %d/2  ·  %s" % [visual.supported_feet(), hands, String(frame.recovery_phase).capitalize()]
	return motion + "\n" + physics_readout()

func physics_readout() -> String:
	return "Rig roll %3.0f N·m (peak %3.0f)  ·  Sail gap %4.1f cm (min %4.1f)" % [absf(roll_moment_nm), peak_roll_nm, clearance_m * 100.0, min_clearance_m * 100.0]
