class_name CourseDefinition
extends Resource

## An ordered gate course authored as data in `gameplay/courses/*.tres`.
## Riders cross the gates in order: entering gate 1 starts the lap clock and
## entering the last gate completes the lap. WorldBuilder places the gate art
## and route markers from it and CourseDirector times laps against the same
## gates, so a new course is a new resource rather than new code.

## Keys personal bests and the saved ghost (`user://ghosts/<id>.ghost`). Keep
## it fixed once riders have records on the course.
@export var id := ""
## Shown on the activity card, the course HUD and the Daily button.
@export var title := ""
## Gate centres in world metres, in crossing order.
@export var gate_positions := PackedVector3Array()
## Each gate's yaw about +Y in degrees, matching `gate_positions`. At 0° the
## opening spans X and riders cross along Z.
@export var gate_yaw_degrees := PackedFloat32Array()
## Half-size of every gate's trigger volume: X across the opening, Y up and Z
## along the crossing direction. Gale Run uses X as its checkpoint radius.
@export var gate_half_extents := Vector3(7.0, 6.5, 3.5)
## Low buoys that outline the route between gates without blocking it.
@export var marker_positions := PackedVector3Array()
## Where a time trial on this course starts: x, y, z and yaw in degrees, as a
## Skill trial's spawn. INF starts riders at the arena's home spawn.
@export var spawn := Vector4.INF


## Returns the number of complete gate entries authored on this course.
func gate_count() -> int:
	return mini(gate_positions.size(), gate_yaw_degrees.size())


## Returns the display node name for the zero-based gate `index`.
func gate_name(index: int) -> String:
	return "Gate%02d" % (index + 1)


## Returns the world transform of the zero-based gate `index`.
func gate_transform(index: int) -> Transform3D:
	return Transform3D(Basis(Vector3.UP, deg_to_rad(gate_yaw_degrees[index])), gate_positions[index])


## Returns the course's start transform, or `home` when it defines none.
func spawn_transform(home: Transform3D) -> Transform3D:
	if not spawn.is_finite():
		return home
	return Transform3D(Basis(Vector3.UP, deg_to_rad(spawn.w)), Vector3(spawn.x, spawn.y, spawn.z))
