extends "res://tests/test_case.gd"

## Verifies that Blender exports survive Godot's glTF importer with the names
## the runtime integration relies on. Physics intentionally remains separate.

const ASSETS := {
	"windsurfer": {
		"path": "res://assets/models/windsurfer_hero.glb",
		"required": ["Board", "SailRig", "SailCanopy", "Mast", "RiderHead"],
	},
	"beacon": {
		"path": "res://assets/models/windward_beacon.glb",
		"required": ["WindwardBeacon", "BeaconTowerBand01", "BeaconLensRoom"],
	},
	"gate": {
		"path": "res://assets/models/course_gate.glb",
		"required": ["CourseGate", "GateHeader", "GatePortFoot", "GateStarboardFoot"],
	},
	"buoy": {
		"path": "res://assets/models/course_buoy.glb",
		"required": ["CourseBuoy", "BuoyBody", "BuoyTopStem"],
	},
	"rock": {
		"path": "res://assets/models/reef_rock.glb",
		"required": ["ReefRock", "RockMain"],
	},
}

var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	for label in ASSETS:
		var contract: Dictionary = ASSETS[label]
		var path: String = contract.path
		_check(ResourceLoader.exists(path), "%s GLB exists" % label)
		var packed := load(path) as PackedScene
		_check(packed != null, "%s imports as PackedScene" % label)
		if packed == null:
			continue
		var instance := packed.instantiate()
		root.add_child(instance)
		var mesh_count := 0
		for node in _walk(instance):
			if node is MeshInstance3D:
				mesh_count += 1
			_check(not node is CollisionObject3D and not node is CollisionShape3D, "%s art contains no authoritative collision" % label)
		_check(mesh_count > 0, "%s retains renderable meshes" % label)
		for required_name in contract.required:
			_check(_find_named(instance, required_name) != null, "%s retains %s" % [label, required_name])
		instance.queue_free()
		await process_frame

	if _failures == 0:
		print("PASS asset_import_test: %d Blender GLBs" % ASSETS.size())
	quit(_failures)

func _find_named(root_node: Node, expected_name: String) -> Node:
	if root_node.name == expected_name:
		return root_node
	return root_node.find_child(expected_name, true, false)

func _walk(root_node: Node) -> Array[Node]:
	var result: Array[Node] = [root_node]
	var cursor := 0
	while cursor < result.size():
		for child in result[cursor].get_children():
			result.append(child)
		cursor += 1
	return result

func _check(condition: bool, message: String) -> void:
	if condition:
		return
	_failures += 1
	push_error("FAIL: " + message)
