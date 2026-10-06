extends RefCounted

## Every authored gate course. WorldBuilder builds all of them and shows the
## one being timed; each course's id is also its time-trial activity id.

const WINDWARD_CIRCUIT: CourseDefinition = preload("res://gameplay/courses/windward_circuit.tres")
## A downwind slalom: broad reaches from the north-west corner to the east,
## with a gybe at every gate.
const DOWNWIND_SLALOM: CourseDefinition = preload("res://gameplay/courses/downwind_slalom.tres")
const ALL: Array[CourseDefinition] = [WINDWARD_CIRCUIT, DOWNWIND_SLALOM]


## The course with `id`, or null.
static func find(id: String) -> CourseDefinition:
	for course in ALL:
		if course.id == id:
			return course
	return null
