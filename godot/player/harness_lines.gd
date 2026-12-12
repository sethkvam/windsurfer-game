class_name HarnessLines
extends MeshInstance3D

## The harness lines: a rope loop under each side of the wishbone boom. A
## loop hangs slack until the rider hooks in, then the rider's side pulls
## into a V down to the hook at the front of their harness. Built in the
## rider presentation's board-rig space from the stance each tick for display only.

## Where each loop is tied along the boom, sail-rig z (between the hands).
const FRONT_TIE_Z := 0.50
const BACK_TIE_Z := 0.80
## How far a slack loop sags below the boom.
const SLACK_SAG := 0.30
## The harness hook, rider-rig space: front of the waist below the ribs.
const HOOK := Vector3(0.0, 0.97, 0.43)
const SEGMENTS := 12
const ROPE_WIDTH := 0.02

var _mesh := ImmediateMesh.new()


func _init() -> void:
	name = "HarnessLines"
	mesh = _mesh
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var material := StandardMaterial3D.new()
	material.albedo_color = Color("ece6d6")
	material.roughness = 0.8
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material_override = material


## Draws both loops for this tick. `harness_load` (0..1) is how far the rider's
## side has pulled taut to the hook, and `rider_rail` is the boom side they hold.
func update_lines(sail: Transform3D, rider: Transform3D, rider_rail: float, harness_load: float) -> void:
	_mesh.clear_surfaces()
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for rail in [1.0, -1.0]:
		var front := sail * _boom_point(rail, FRONT_TIE_Z)
		var back := sail * _boom_point(rail, BACK_TIE_Z)
		var sag := (front + back) * 0.5 + sail.basis * Vector3.DOWN * SLACK_SAG
		var taut := clampf(harness_load, 0.0, 1.0) if signf(rail) == signf(rider_rail) else 0.0
		var low := sag.lerp(rider * HOOK, smoothstep(0.0, 1.0, taut))
		var points := PackedVector3Array()
		for index in SEGMENTS + 1:
			var t := float(index) / float(SEGMENTS)
			# A slack loop curves through its low point. A taut one runs nearly
			# straight to the hook and back.
			var straight := front.lerp(low, t * 2.0) if t <= 0.5 else low.lerp(back, t * 2.0 - 1.0)
			points.append(straight.lerp(_bezier(front, low, back, t), 1.0 - taut))
		_add_rope(points)
	_mesh.surface_end()


# Wishbone boom point at sail-rig z on a rail (+1 the port boom, as in
# RiderStance.rail_target).
static func _boom_point(rail: float, z: float) -> Vector3:
	var front: Vector3 = RiderStance.GRIPS["PortFront" if rail > 0.0 else "StarboardFront"]
	var back: Vector3 = RiderStance.GRIPS["PortBack" if rail > 0.0 else "StarboardBack"]
	return front.lerp(back, (z - front.z) / (back.z - front.z)) + Vector3.DOWN * 0.03


static func _bezier(a: Vector3, control: Vector3, b: Vector3, t: float) -> Vector3:
	# The low point is on the curve at its middle, not just a control point.
	var c := control * 2.0 - (a + b) * 0.5
	return a.lerp(c, t).lerp(c.lerp(b, t), t)


# Two crossed ribbons along the points read as a round rope from any side.
func _add_rope(points: PackedVector3Array) -> void:
	for index in points.size() - 1:
		var a := points[index]
		var b := points[index + 1]
		var along := (b - a).normalized()
		var side := along.cross(Vector3.UP)
		if side.length_squared() < 0.0001:
			side = Vector3.RIGHT
		side = side.normalized() * ROPE_WIDTH * 0.5
		var up := side.cross(along).normalized() * ROPE_WIDTH * 0.5
		for offset in [side, up]:
			_mesh.surface_add_vertex(a - offset)
			_mesh.surface_add_vertex(a + offset)
			_mesh.surface_add_vertex(b + offset)
			_mesh.surface_add_vertex(a - offset)
			_mesh.surface_add_vertex(b + offset)
			_mesh.surface_add_vertex(b - offset)
