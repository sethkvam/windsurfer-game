extends "res://tests/test_case.gd"

const Contact := preload("res://physics/rig_body_contact.gd")
const Dynamics := preload("res://physics/sailing_dynamics.gd")

var failures: Array[String] = []

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var contact := Contact.new()
	contact.initialized = true
	contact.body = Transform3D(Basis.IDENTITY, Vector3(-0.1, -0.06, 0))
	contact.rig = Transform3D(Basis(Vector3.UP, 0.66), Vector3(0, 0, -0.28))
	var requested := Transform3D(Basis(Vector3.UP, -0.66), Vector3(0, 0, -0.28))
	contact.resolve(contact.body, requested, func(_pose): return true)
	check(absf(contact.blocked_angle) > 0.2, "fast sweep must stop at body")
	check(Contact.correction(contact.body, contact.rig).length() < 0.0001, "accepted rig remains clear")
	contact.load_support(1.0 / 60.0, 1200, 2)
	check(not contact.fall_requested and contact.force_n > 0, "two feet absorb a single-tick knock")
	for tick in 21:
		contact.load_support(1.0 / 60.0, 1200, 2)
	check(contact.fall_requested, "a swing held against the body past 0.35 s requests a fall")
	contact.reset()
	contact.blocked_angle = 0.09
	for tick in 60:
		contact.load_support(1.0 / 60.0, 500, 2)
	check(not contact.fall_requested and contact.force_n > 0, "two-foot support resists moderate load indefinitely")
	contact.overload_seconds = 0.0
	for tick in 8:
		contact.load_support(1.0 / 60.0, 500, 1)
	check(not contact.fall_requested, "one foot braces briefly")
	for tick in 2:
		contact.load_support(1.0 / 60.0, 500, 1)
	check(contact.fall_requested, "same load held past 0.15 s exceeds one-foot support")
	contact.overload_seconds = 0.0
	contact.load_support(1.0 / 60.0, 0, 0)
	check(contact.fall_requested, "no supporting foot falls on any blocked swing")
	var input := Dynamics.StepInput.new()
	input.effective_true_wind = Vector3(5, 0, 0)
	var unloaded := Dynamics.StepOutput.new()
	var loaded := Dynamics.StepOutput.new()
	Dynamics.step(input, unloaded)
	input.rig_contact_moment_nm = 300
	Dynamics.step(input, loaded)
	check(loaded.roll_rate_rps > unloaded.roll_rate_rps, "contact moment reaches physical roll")
	var surfer := WindSurfer.new()
	root.add_child(surfer)
	surfer.set_physics_process(false)
	await process_frame
	var falls: Array[String] = []
	var events := root.get_node("GameEvents")
	var record := func(reason: String, _force: float): falls.append(reason)
	events.wipeout_started.connect(record)
	surfer.rig_contact = contact
	surfer.presentation.rig_contact = contact
	surfer.sim._apply_rig_contact(Vector3.RIGHT * 12, Vector3.RIGHT)
	surfer.sim._apply_rig_contact(Vector3.RIGHT * 12, Vector3.RIGHT)
	check(surfer.is_wiped_out and falls == ["Rig contact"], "contact starts exactly one authoritative fall")
	surfer.sim._advance_recovery_clock(WindSurfer.CATAPULT_DURATION_SECONDS + WindSurfer.TREADING_DURATION_SECONDS + WindSurfer.CLIMB_DURATION_SECONDS + 0.01)
	check(not surfer.is_wiped_out, "contact fall completes existing recovery")
	surfer.reset_to_spawn()
	events.wipeout_started.disconnect(record)
	surfer.queue_free()
	await process_frame
	contact.reset()
	check(not contact.fall_requested and contact.force_n == 0 and contact.stage == 0 and contact.overload_seconds == 0.0, "reset clears contact load and route")
	print("PASS rig_body_physics_test: swept collision, supported loads, roll and single fall/recovery" if failures.is_empty() else "FAIL rig_body_physics_test: " + str(failures))
	quit(0 if failures.is_empty() else 1)

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
