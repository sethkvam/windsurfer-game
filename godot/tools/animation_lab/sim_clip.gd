extends RefCounted

## Sails a headless RiderSim from one scripted RiderIntent per tick so Animation
## Lab's turns, pumping, and recovery run real gameplay motion rather than
## approximations. Steady wind on flat water, a fixed spawn, and a fixed
## timestep make every rebuild step through the same ticks so seeking stays
## repeatable.
##
## Gameplay faces the board into the world, while the lab keeps it facing -Z so
## its cameras stay on the board. Call lab_frame to turn world-space wind and
## force vectors into that frame.
const Sim := preload("res://player/rider_sim.gd")
const Intent := preload("res://player/rider_intent.gd")
const Stance := preload("res://physics/rider_stance.gd")
const DT := 1.0 / 60.0
## The board sails its entry heading this long before tick 0, so the clip
## starts at speed and with the stance and rig settled.
const LEAD_IN_TICKS := 240
const WIND_CLOCK_SECONDS := 1200.0
## When the scripted steer, pump or wipeout begins (each clip's first phase).
const ACTION_SECONDS := 0.65
const STEER_LIMIT := 0.7
## Per kind: true wind (m/s) and steered headings as [from_seconds, degrees_off_wind],
## with negative degrees on the opposite tack. A cancelled tack bears away again
## before the bow crosses the wind.
const SCRIPTS := {
	"tack": {"wind": 11.0, "headings": [[-INF, 50.0], [ACTION_SECONDS, -60.0]]},
	"gybe": {"wind": 11.0, "headings": [[-INF, 135.0], [ACTION_SECONDS, -80.0]]},
	"reversal": {"wind": 11.0, "headings": [[-INF, 50.0], [ACTION_SECONDS, -60.0], [1.15, 50.0]]},
	"pumping": {"wind": 5.0, "headings": [[-INF, 90.0]]},
	"recovery": {"wind": 11.0, "headings": [[-INF, 90.0]]},
}

## Headless RiderSim instance sailing the active clip.
var sim: Sim
## Clip metadata dictionary currently being simulated.
var clip: Dictionary
## Clip tick of the last step, or -1 before the clip starts.
var tick := -1
var _intent := Intent.new()
var _field: WindField
var _side := 1.0
var _headings: Array = []
var _spawn_height := 0.0
var _lab_frame := Stance.Frame.new()

## Returns true when this driver handles the given clip dictionary's kind.
static func simulates(value: Dictionary) -> bool:
	return SCRIPTS.has(value.get("kind", ""))

## Creates a steady flat-water WindField for lab riders. Calling rebuild clears
## the previous rider's wind shadow so one field serves every replay of a lane.
## Kept out of the scene tree, it never advances its own clock and must be freed
## by its owner.
static func make_field() -> WindField:
	var field := WindField.new()
	field._weather_target = {}
	field.prevailing_direction = Vector3.RIGHT
	field.gust_delta_mps = 0.0
	field.turbulence_limit_mps = 0.0
	field.waves.set_sea_state(0, WIND_CLOCK_SECONDS, true)
	field.waves.set_wind_direction(Vector3.RIGHT, WIND_CLOCK_SECONDS, true)
	return field

## Builds a fresh RiderSim for value on field without spawning it yet. Port
## (side +1) puts the sail to +X, matching the pose fixtures.
func rebuild(value: Dictionary, field: WindField, tuning: Stance.AnimationTuning, presenter: Object) -> void:
	if sim != null:
		field.clear_shadow(sim.get_instance_id())
	clip = value
	_field = field
	_side = clip.get("side", 1.0)
	var script: Dictionary = SCRIPTS[clip.kind]
	field.base_speed_mps = script.wind
	field.simulation_time_seconds = WIND_CLOCK_SECONDS
	_headings = script.headings
	sim = Sim.new()
	sim.wind_field = field
	sim.stance.animation_tuning = tuning
	sim.spawn_transform = Transform3D(Basis(Vector3.UP, _heading_yaw(-INF)), Vector3(0.0, Sim.WATER_RIDE_HEIGHT, 0.0))
	sim.presenter = presenter

## Spawns on the entry heading and sails the lead-in. The presenter receives
## every stance frame, including lead-in frames, so the shown rig settles.
func start() -> void:
	sim.reset_to_spawn()
	_spawn_height = sim.body.global_transform.origin.y
	sim.body.velocity = -sim.body.global_transform.basis.z * (3.0 if clip.kind == "pumping" else 6.0)
	tick = -LEAD_IN_TICKS - 1
	while tick < -1:
		_step()

## Steps the headless simulation forward until tick reaches target_tick.
func advance_to(target_tick: int) -> void:
	while tick < target_tick:
		_step()

## Returns the board's current vertical offset from its spawn water height.
func height() -> float:
	return sim.body.global_transform.origin.y - _spawn_height

## Returns frame with world vectors turned into the lab's board-facing frame.
## Reuses one Frame instance, so read it before the next tick.
func lab_frame(frame: Stance.Frame) -> Stance.Frame:
	for property in frame.get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			_lab_frame.set(property.name, frame.get(property.name))
	var to_board: Basis = sim.body.global_transform.basis.inverse()
	_lab_frame.apparent_wind = to_board * frame.apparent_wind
	_lab_frame.sail_force_world = to_board * frame.sail_force_world
	return _lab_frame

func _step() -> void:
	tick += 1
	var seconds := tick * DT
	_intent.clear()
	var target := _heading_yaw(seconds)
	var yaw: float = sim.body.global_transform.basis.get_euler().y
	_intent.steer = clampf(wrapf(yaw - target, -PI, PI) * 3.0 + sim.yaw_rate_rps * 0.45, -STEER_LIMIT, STEER_LIMIT)
	if clip.kind == "pumping" and seconds >= ACTION_SECONDS:
		# One pump a second: hold to reach the rig out, let go to pull it in.
		_intent.pump = fmod(seconds - ACTION_SECONDS, 1.0) < Sim.PUMP_REACH_SECONDS
	if clip.kind == "recovery" and tick == roundi(ACTION_SECONDS / DT):
		var apparent: Vector3 = _field.sample_at(sim.body.global_transform.origin, _field.simulation_time_seconds).velocity - sim.body.velocity
		sim.begin_wipeout(apparent, sim.sailing_output.sail_force_n, false, Vector3.ZERO, "Catapulted")
	sim.step(DT, _intent)
	_field.simulation_time_seconds += DT

# Prevailing wind +X: yaw 90 deg is head to wind.
func _heading_yaw(seconds: float) -> float:
	var degrees := 0.0
	for heading in _headings:
		if seconds >= float(heading[0]):
			degrees = heading[1]
	return deg_to_rad(90.0 - _side * degrees)
