class_name KitVisuals
extends RefCounted

## Shows a Kit on one rider model: the sail scales to its area, the hull and
## fin take the board's shape, and a foil board gets its hydrofoil. The local
## rider's RiderPresentation and a remote rider's lighter hero model each own
## one, so both show a kit the same way.

## The fin's root under the hull, which a bigger or smaller fin grows from.
const FIN_ROOT := Vector3(0.0, -0.09, 0.96)

var _root: Node3D
## Sail parts and board parts, each mapped to its rigged transform.
var _sail_parts: Dictionary = {}
var _board_parts: Dictionary = {}
var _foil_assembly: Node3D


## `root` holds the board (the authored BoardRig or the procedural Board, and
## the fin) and receives the foil assembly; `sail_rig` holds the sail and mast.
## Either may be missing, in which case that part of the kit is not shown.
func _init(root: Node3D, sail_rig: Node3D) -> void:
	_root = root
	if sail_rig != null:
		for part in sail_rig.get_children():
			if part is MeshInstance3D and (part.name.begins_with("Sail") or part.name == "Mast"):
				_sail_parts[part] = (part as Node3D).transform
	if root == null:
		return
	for part_name in ["BoardRig", "BoardFin"]:
		var part := root.find_child(part_name, true, false) as Node3D
		if part != null:
			_board_parts[part] = part.transform
	if _board_parts.is_empty():
		var procedural := root.find_child("Board", true, false) as Node3D
		if procedural != null:
			_board_parts[procedural] = procedural.transform


## Shows `kit` and returns the sail's linear scale against the rigged sail.
func show(kit: Kit) -> float:
	var linear := _scale_sail(kit.sail_area_m2())
	_shape_board(kit.board())
	return linear


## The canopy, battens, luff sleeve and mast scale about the mast foot by the
## sail's linear size; the booms and their grips stay put, so the hands and
## stance are unchanged.
func _scale_sail(area_m2: float) -> float:
	var linear := sqrt(maxf(area_m2, 0.1) / GameConfig.SAIL_AREA_M2)
	for part: Node3D in _sail_parts:
		var vertical_only := part.name.contains("Mast") or part.name.contains("Luff")
		var scale_basis := Basis.from_scale(Vector3(1.0, linear, 1.0 if vertical_only else linear))
		part.transform = Transform3D(scale_basis, Vector3.ZERO) * (_sail_parts[part] as Transform3D)
	return linear


## The hull stretches to the board's length and width (its deck height, and so
## the rider's feet, stay put) and the fin grows or shrinks from its root.
func _shape_board(spec: Dictionary) -> void:
	for part: Node3D in _board_parts:
		var base := _board_parts[part] as Transform3D
		if part.name == "BoardFin":
			var fin := float(spec.fin)
			# A foil board's mast stands where the fin would.
			part.visible = fin > 0.0
			if fin > 0.0:
				var grow := Basis.from_scale(Vector3(1.0, fin, fin))
				part.transform = Transform3D(grow, FIN_ROOT - grow * FIN_ROOT) * base
		else:
			part.transform = Transform3D(Basis.from_scale(Vector3(float(spec.width), 1.0, float(spec.length))), Vector3.ZERO) * base
	var foil := bool(spec.get("foil", false))
	if foil and _foil_assembly == null and _root != null:
		_foil_assembly = _make_foil_assembly()
		_root.add_child(_foil_assembly)
		StyleDirector.style_subtree(_foil_assembly)
	if _foil_assembly != null:
		_foil_assembly.visible = foil


## The hydrofoil under a foil board, in board-rig space: a carbon mast down
## from the hull's foil box, the fuselage, the front wing and the tail wing,
## with a bright leading edge so the wing reads through the water.
static func _make_foil_assembly() -> Node3D:
	var assembly := Node3D.new()
	assembly.name = "FoilAssembly"
	var carbon := StandardMaterial3D.new()
	carbon.albedo_color = Color("1b2027")
	carbon.metallic = 0.25
	carbon.roughness = 0.35
	var edge := StandardMaterial3D.new()
	edge.albedo_color = Color("3fe0ff")
	edge.emission_enabled = true
	edge.emission = Color("3fe0ff") * 0.25
	var parts := [
		# name, size, position, material
		["FoilMast", Vector3(0.022, 0.86, 0.13), Vector3(0.0, -0.58, 0.62), carbon],
		["FoilFuselage", Vector3(0.036, 0.036, 0.78), Vector3(0.0, -1.02, 0.56), carbon],
		["FoilFrontWing", Vector3(0.86, 0.016, 0.17), Vector3(0.0, -1.04, 0.24), carbon],
		["FoilLeadingEdge", Vector3(0.84, 0.018, 0.022), Vector3(0.0, -1.04, 0.15), edge],
		["FoilTailWing", Vector3(0.36, 0.012, 0.08), Vector3(0.0, -1.02, 0.92), carbon],
	]
	for part in parts:
		var mesh := BoxMesh.new()
		mesh.size = part[1]
		var instance := MeshInstance3D.new()
		instance.name = part[0]
		instance.mesh = mesh
		instance.position = part[2]
		instance.material_override = part[3]
		assembly.add_child(instance)
	# A gentle arc in the front wing's tips.
	for side in [-1.0, 1.0]:
		var tip_mesh := BoxMesh.new()
		tip_mesh.size = Vector3(0.12, 0.014, 0.12)
		var tip := MeshInstance3D.new()
		tip.name = "FoilWingTip" + ("Left" if side < 0.0 else "Right")
		tip.mesh = tip_mesh
		tip.material_override = carbon
		tip.position = Vector3(side * 0.47, -1.02, 0.25)
		tip.rotation.z = side * deg_to_rad(18.0)
		assembly.add_child(tip)
	# Board hardware that keeps its carbon and edge through restyles while
	# taking the art style's outline with the rest of the rig.
	for part in assembly.get_children():
		part.set_meta("style_role", "board")
		part.set_meta("authored_palette", "fixed")
	return assembly
