extends RefCounted

## Catalog of authored gate courses. WorldBuilder builds every course and shows
## the one being timed. Each course's id is also its time-trial activity id.

## Seven-gate windward-leeward loop around the harbor.
const WINDWARD_CIRCUIT: CourseDefinition = preload("res://gameplay/courses/windward_circuit.tres")
## A downwind slalom: broad reaches from the north-west corner to the east,
## with a gybe at every gate.
const DOWNWIND_SLALOM: CourseDefinition = preload("res://gameplay/courses/downwind_slalom.tres")
## All authored courses in catalog order.
const ALL: Array[CourseDefinition] = [WINDWARD_CIRCUIT, DOWNWIND_SLALOM]


## Returns the course with `id`, or null when none matches.
static func find(id: String) -> CourseDefinition:
	for course in ALL:
		if course.id == id:
			return course
	return null
