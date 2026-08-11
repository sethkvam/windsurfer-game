#!/usr/bin/env python3
"""Build Windfall's deterministic low-poly windsurfer hero.

Run with:
  /Applications/Blender.app/Contents/MacOS/Blender --background \
    --python tools/blender/build_windsurfer_hero.py

Blender is Z-up and the glTF exporter maps Blender +Y to Godot -Z, so the
authoring scene faces +Y.  The exported root remains at the board centre and
waterline.  Runtime collision and styling intentionally remain Godot-owned.
"""

from __future__ import annotations

import hashlib
import json
import math
from pathlib import Path

import bpy
from mathutils import Vector


REPO_ROOT = Path(__file__).resolve().parents[2]
BLEND_PATH = REPO_ROOT / "tools/blender/source/windsurfer_hero.blend"
GLB_PATH = REPO_ROOT / "godot/assets/models/windsurfer_hero.glb"
MANIFEST_PATH = REPO_ROOT / "godot/assets/models/windsurfer_hero.manifest.json"


def reset_scene() -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for datablocks in (bpy.data.meshes, bpy.data.curves, bpy.data.materials):
        for datablock in list(datablocks):
            if datablock.users == 0:
                datablocks.remove(datablock)


def material(
    name: str,
    color: tuple[float, float, float, float],
    roughness: float = 0.5,
    metallic: float = 0.0,
    *,
    transmission: float = 0.0,
) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    mat.diffuse_color = color
    mat.use_backface_culling = False
    principled = mat.node_tree.nodes.get("Principled BSDF")
    principled.inputs["Base Color"].default_value = color
    principled.inputs["Metallic"].default_value = metallic
    principled.inputs["Roughness"].default_value = roughness
    principled.inputs["Alpha"].default_value = color[3]
    if "Transmission Weight" in principled.inputs:
        principled.inputs["Transmission Weight"].default_value = transmission
    if color[3] < 1.0:
        # Blender 4.2+ uses surface_render_method instead of blend_method.
        if hasattr(mat, "surface_render_method"):
            mat.surface_render_method = "DITHERED"
        elif hasattr(mat, "blend_method"):
            mat.blend_method = "BLEND"
    return mat


def add_empty(name: str, parent: bpy.types.Object | None = None) -> bpy.types.Object:
    obj = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(obj)
    obj.empty_display_type = "PLAIN_AXES"
    obj.empty_display_size = 0.18
    obj.parent = parent
    return obj


def finish_mesh(
    obj: bpy.types.Object,
    mat: bpy.types.Material,
    parent: bpy.types.Object,
    *,
    smooth: bool = True,
) -> bpy.types.Object:
    obj.parent = parent
    if mat is not None:
        obj.data.materials.append(mat)
    if smooth:
        for polygon in obj.data.polygons:
            polygon.use_smooth = True
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    obj.select_set(False)
    return obj


def uv_ellipsoid(
    name: str,
    location: tuple[float, float, float],
    scale: tuple[float, float, float],
    mat: bpy.types.Material,
    parent: bpy.types.Object,
    *,
    segments: int = 20,
    rings: int = 12,
) -> bpy.types.Object:
    # Build the topology directly: Blender's UV-sphere operator can emit
    # equivalent triangles in a different binary index order between fresh
    # processes, which made otherwise identical GLB exports non-reproducible.
    vertices = [(location[0], location[1], location[2] + scale[2])]
    for ring in range(1, rings):
        polar = math.pi * ring / rings
        radial = math.sin(polar)
        for segment in range(segments):
            azimuth = 2.0 * math.pi * segment / segments
            vertices.append(
                (
                    location[0] + math.cos(azimuth) * radial * scale[0],
                    location[1] + math.sin(azimuth) * radial * scale[1],
                    location[2] + math.cos(polar) * scale[2],
                )
            )
    bottom = len(vertices)
    vertices.append((location[0], location[1], location[2] - scale[2]))

    faces: list[tuple[int, ...]] = []
    first_ring = 1
    for segment in range(segments):
        current = first_ring + segment
        following = first_ring + (segment + 1) % segments
        faces.append((0, current, following))
    for ring in range(rings - 2):
        upper = first_ring + ring * segments
        lower = upper + segments
        for segment in range(segments):
            a = upper + segment
            b = upper + (segment + 1) % segments
            c = lower + (segment + 1) % segments
            d = lower + segment
            faces.extend(((a, d, c), (a, c, b)))
    last_ring = first_ring + (rings - 2) * segments
    for segment in range(segments):
        current = last_ring + segment
        following = last_ring + (segment + 1) % segments
        faces.append((current, bottom, following))
    return custom_mesh(name, vertices, faces, [mat], parent)


def cylinder_between(
    name: str,
    start: tuple[float, float, float] | Vector,
    end: tuple[float, float, float] | Vector,
    radius: float,
    mat: bpy.types.Material,
    parent: bpy.types.Object,
    *,
    end_radius: float | None = None,
    vertices: int = 12,
) -> bpy.types.Object:
    start_v = Vector(start)
    end_v = Vector(end)
    direction = end_v - start_v
    depth = direction.length
    bpy.ops.mesh.primitive_cone_add(
        vertices=vertices,
        radius1=radius,
        radius2=radius if end_radius is None else end_radius,
        depth=depth,
        location=(start_v + end_v) * 0.5,
    )
    obj = bpy.context.object
    obj.name = name
    obj.rotation_mode = "QUATERNION"
    obj.rotation_quaternion = Vector((0.0, 0.0, 1.0)).rotation_difference(direction.normalized())
    return finish_mesh(obj, mat, parent)


def curved_tube(
    name: str,
    points: list[tuple[float, float, float]],
    radius: float,
    mat: bpy.types.Material,
    parent: bpy.types.Object,
) -> bpy.types.Object:
    curve = bpy.data.curves.new(name + "Curve", "CURVE")
    curve.dimensions = "3D"
    curve.resolution_u = 1
    curve.bevel_depth = radius
    curve.bevel_resolution = 1
    curve.resolution_u = 2
    spline = curve.splines.new("BEZIER")
    spline.bezier_points.add(len(points) - 1)
    for bezier_point, point in zip(spline.bezier_points, points):
        bezier_point.co = point
        bezier_point.handle_left_type = "AUTO"
        bezier_point.handle_right_type = "AUTO"
    obj = bpy.data.objects.new(name, curve)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    curve.materials.append(mat)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.convert(target="MESH")
    obj = bpy.context.object
    for polygon in obj.data.polygons:
        polygon.use_smooth = True
    obj.select_set(False)
    return obj


def custom_mesh(
    name: str,
    vertices: list[tuple[float, float, float]],
    faces: list[tuple[int, ...]],
    materials: list[bpy.types.Material],
    parent: bpy.types.Object,
    *,
    material_indices: list[int] | None = None,
    smooth: bool = True,
) -> bpy.types.Object:
    mesh = bpy.data.meshes.new(name + "Mesh")
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = parent
    for mat in materials:
        mesh.materials.append(mat)
    if material_indices:
        for polygon, index in zip(mesh.polygons, material_indices):
            polygon.material_index = index
    if smooth:
        for polygon in mesh.polygons:
            polygon.use_smooth = True
    return obj


def build_board(parent: bpy.types.Object, mats: dict[str, bpy.types.Material]) -> None:
    # Elliptical cross-sections form a compact freeride hull with a kicked nose.
    sections = [
        (-1.86, 0.05, 0.035, 0.03),
        (-1.72, 0.42, 0.095, 0.01),
        (-1.10, 0.53, 0.135, 0.00),
        (-0.20, 0.57, 0.155, 0.00),
        (0.82, 0.51, 0.145, 0.025),
        (1.52, 0.35, 0.12, 0.09),
        (1.88, 0.04, 0.035, 0.19),
    ]
    ring_points = 14
    vertices: list[tuple[float, float, float]] = []
    for y, width, height, lift in sections:
        for index in range(ring_points):
            angle = 2.0 * math.pi * index / ring_points
            # A slightly flatter deck and deeper rail give the board a planing read.
            z = math.sin(angle) * height + lift
            if z > lift:
                z = lift + z * 0.72
            vertices.append((math.cos(angle) * width, y, z))
    faces: list[tuple[int, ...]] = []
    for section_index in range(len(sections) - 1):
        for ring_index in range(ring_points):
            a = section_index * ring_points + ring_index
            b = section_index * ring_points + (ring_index + 1) % ring_points
            c = (section_index + 1) * ring_points + (ring_index + 1) % ring_points
            d = (section_index + 1) * ring_points + ring_index
            faces.append((a, b, c, d))
    faces.append(tuple(range(ring_points - 1, -1, -1)))
    last = (len(sections) - 1) * ring_points
    faces.append(tuple(last + i for i in range(ring_points)))
    board = custom_mesh("Board", vertices, faces, [mats["board"]], parent)
    bevel = board.modifiers.new("BoardRailSoftness", "BEVEL")
    bevel.width = 0.025
    bevel.segments = 2

    uv_ellipsoid(
        "BoardDeckPad",
        (0.0, -0.38, 0.15),
        (0.39, 0.82, 0.025),
        mats["deck"],
        parent,
        segments=20,
        rings=8,
    )

    fin_vertices = [
        (-0.035, -1.12, -0.07),
        (0.035, -1.12, -0.07),
        (-0.035, -0.78, -0.09),
        (0.035, -0.78, -0.09),
        (-0.028, -1.02, -0.57),
        (0.028, -1.02, -0.57),
    ]
    fin_faces = [(0, 2, 3, 1), (0, 1, 5, 4), (2, 4, 5, 3), (0, 4, 2), (1, 3, 5)]
    custom_mesh("BoardFin", fin_vertices, fin_faces, [mats["fin"]], parent, smooth=False)

    for side, x in (("Port", -0.21), ("Starboard", 0.21)):
        curved_tube(
            f"BoardFootStrap{side}",
            [
                (x - 0.11, -0.53, 0.17),
                (x - 0.06, -0.50, 0.30),
                (x + 0.06, -0.50, 0.30),
                (x + 0.11, -0.53, 0.17),
            ],
            0.026,
            mats["strap"],
            parent,
        )


def build_sail(parent: bpy.types.Object, mats: dict[str, bpy.types.Material]) -> None:
    # All coordinates are local to SailRig.  The rig's origin is the mast foot.
    cylinder_between("Mast", (0.0, 0.0, 0.03), (0.0, 0.0, 4.34), 0.037, mats["carbon"], parent)

    # Cambered, triangulated canopy. Boundary and centre vertices are shared so
    # there are no coincident panel surfaces or z-fighting at runtime.
    a = (0.005, 0.02, 0.20)
    b = (0.005, 0.02, 4.22)
    d = (0.005, 1.12, 2.65)
    c = (0.005, 2.20, 0.76)
    e = (0.005, 1.03, 0.46)
    centre = (0.065, 0.85, 1.73)
    vertices = [a, b, d, c, e, centre]
    faces = [(0, 1, 5), (1, 2, 5), (2, 3, 5), (3, 4, 5), (4, 0, 5)]
    canopy = custom_mesh(
        "SailCanopy",
        vertices,
        faces,
        [mats["sail_orange"], mats["sail_coral"], mats["sail_window"]],
        parent,
        material_indices=[0, 1, 2, 0, 1],
        smooth=False,
    )
    # Explicit semantic marker for inspection/import tooling.
    canopy["windfall_style_role"] = "sail"

    # Leading edge sleeve and framed battens make the silhouette readable at distance.
    cylinder_between("SailLuffSleeve", (0.015, 0.02, 0.18), (0.015, 0.02, 4.24), 0.052, mats["sail_edge"], parent)
    batten_specs = [
        ((0.045, 0.03, 1.02), (0.045, 2.04, 1.02)),
        ((0.045, 0.03, 1.74), (0.045, 1.68, 1.74)),
        ((0.045, 0.03, 2.48), (0.045, 1.23, 2.48)),
        ((0.04, 0.03, 3.20), (0.04, 0.72, 3.20)),
    ]
    for index, (start, end) in enumerate(batten_specs, 1):
        cylinder_between(f"SailBatten{index}", start, end, 0.012, mats["sail_edge"], parent, vertices=8)

    # Two boom rails wrap the sail and remain visually distinct from the battens.
    for side, x in (("Port", -0.082), ("Starboard", 0.082)):
        cylinder_between(
            f"Boom{side}",
            (x, 0.05, 1.95),
            (x, 1.35, 1.70),
            0.025,
            mats["boom"],
            parent,
            vertices=10,
        )
        cylinder_between(
            f"BoomGrip{side}",
            (x, 1.35, 1.70),
            (x, 1.46, 1.62),
            0.032,
            mats["grip"],
            parent,
            vertices=10,
        )


def build_rider(parent: bpy.types.Object, mats: dict[str, bpy.types.Material]) -> None:
    # Athletic counter-lean: feet on the aft straps, hips low, shoulders away
    # from the mast, hands reaching forward to the boom.
    left_foot = Vector((-0.20, -0.55, 0.19))
    right_foot = Vector((0.20, -0.55, 0.19))
    left_knee = Vector((-0.28, -0.62, 0.64))
    right_knee = Vector((0.28, -0.60, 0.67))
    left_hip = Vector((-0.12, -0.46, 0.98))
    right_hip = Vector((0.12, -0.46, 0.98))
    chest = Vector((0.0, -0.70, 1.62))

    for name, start, end in (
        ("RiderLeftShin", left_foot, left_knee),
        ("RiderRightShin", right_foot, right_knee),
        ("RiderLeftThigh", left_knee, left_hip),
        ("RiderRightThigh", right_knee, right_hip),
    ):
        cylinder_between(name, start, end, 0.075, mats["wetsuit"], parent, end_radius=0.095)

    cylinder_between(
        "RiderTorso",
        (0.0, -0.46, 0.97),
        chest,
        0.19,
        mats["vest"],
        parent,
        end_radius=0.245,
        vertices=14,
    )
    cylinder_between(
        "RiderNeck",
        chest + Vector((0.0, -0.01, 0.02)),
        (0.0, -0.73, 1.80),
        0.072,
        mats["skin"],
        parent,
        vertices=10,
    )
    uv_ellipsoid(
        "RiderHead",
        (0.0, -0.73, 1.95),
        (0.145, 0.13, 0.18),
        mats["skin"],
        parent,
        segments=18,
        rings=10,
    )
    # Low, bright helmet improves player-direction recognition at gameplay scale.
    helmet = uv_ellipsoid(
        "RiderHelmet",
        (0.0, -0.735, 2.01),
        (0.157, 0.142, 0.13),
        mats["helmet"],
        parent,
        segments=18,
        rings=8,
    )
    helmet.scale.z = 0.72
    bpy.context.view_layer.objects.active = helmet
    helmet.select_set(True)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    helmet.select_set(False)

    left_shoulder = chest + Vector((-0.18, 0.0, -0.01))
    right_shoulder = chest + Vector((0.18, 0.0, -0.01))
    left_elbow = Vector((-0.22, -0.15, 1.53))
    right_elbow = Vector((0.23, -0.03, 1.56))
    left_hand = Vector((-0.10, 0.73, 1.78))
    right_hand = Vector((0.10, 1.08, 1.70))
    for name, start, end, mat in (
        ("RiderLeftUpperArm", left_shoulder, left_elbow, mats["wetsuit"]),
        ("RiderRightUpperArm", right_shoulder, right_elbow, mats["wetsuit"]),
        ("RiderLeftForearm", left_elbow, left_hand, mats["skin"]),
        ("RiderRightForearm", right_elbow, right_hand, mats["skin"]),
    ):
        cylinder_between(name, start, end, 0.055, mat, parent, end_radius=0.048, vertices=10)
    for side, hand in (("Left", left_hand), ("Right", right_hand)):
        uv_ellipsoid(
            f"Rider{side}Hand",
            tuple(hand),
            (0.065, 0.075, 0.055),
            mats["skin"],
            parent,
            segments=12,
            rings=6,
        )


def mesh_triangle_count() -> int:
    depsgraph = bpy.context.evaluated_depsgraph_get()
    total = 0
    for obj in bpy.context.scene.objects:
        if obj.type != "MESH":
            continue
        evaluated = obj.evaluated_get(depsgraph)
        mesh = evaluated.to_mesh()
        mesh.calc_loop_triangles()
        total += len(mesh.loop_triangles)
        evaluated.to_mesh_clear()
    return total


def build_manifest(triangle_count: int) -> dict[str, object]:
    mesh_objects = sorted(obj.name for obj in bpy.context.scene.objects if obj.type == "MESH")
    materials = sorted(mat.name for mat in bpy.data.materials)
    return {
        "asset": "windsurfer_hero",
        "asset_contract_version": 1,
        "units": "meters",
        "godot_up_axis": "+Y",
        "godot_forward_axis": "-Z",
        "origin": "board center at waterline",
        "authoring_blender_version": bpy.app.version_string,
        "mesh_objects": mesh_objects,
        "materials": materials,
        "triangle_count": triangle_count,
        "triangle_budget": 20000,
        "generator_sha256": hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),
        "glb_sha256": hashlib.sha256(GLB_PATH.read_bytes()).hexdigest(),
    }


def main() -> None:
    BLEND_PATH.parent.mkdir(parents=True, exist_ok=True)
    GLB_PATH.parent.mkdir(parents=True, exist_ok=True)
    # A generated authoring snapshot should not leave Blender's rotating
    # ``.blend1`` backups in the source tree on idempotency checks.
    bpy.context.preferences.filepaths.save_version = 0
    reset_scene()

    mats = {
        "board": material("BoardShell", (0.91, 0.95, 0.91, 1.0), 0.30),
        "deck": material("BoardDeckGrip", (0.07, 0.15, 0.20, 1.0), 0.78),
        "fin": material("BoardFinCarbon", (0.025, 0.035, 0.045, 1.0), 0.24, 0.3),
        "strap": material("BoardFootStrap", (0.04, 0.05, 0.06, 1.0), 0.86),
        "carbon": material("SailMastCarbon", (0.025, 0.03, 0.04, 1.0), 0.24, 0.55),
        "boom": material("SailBoomAlloy", (0.12, 0.14, 0.17, 1.0), 0.30, 0.48),
        "grip": material("SailBoomGrip", (0.025, 0.035, 0.04, 1.0), 0.88),
        "sail_orange": material("SailPanelOrange", (1.0, 0.22, 0.055, 0.88), 0.40, transmission=0.03),
        "sail_coral": material("SailPanelCoral", (0.95, 0.055, 0.15, 0.86), 0.42, transmission=0.04),
        "sail_window": material("SailWindow", (0.12, 0.58, 0.76, 0.45), 0.18, transmission=0.15),
        "sail_edge": material("SailPanelFrame", (0.04, 0.055, 0.075, 1.0), 0.43),
        "wetsuit": material("RiderWetsuit", (0.025, 0.065, 0.105, 1.0), 0.64),
        "vest": material("RiderImpactVest", (0.05, 0.28, 0.42, 1.0), 0.58),
        "skin": material("RiderSkin", (0.50, 0.24, 0.13, 1.0), 0.68),
        "helmet": material("RiderHelmet", (1.0, 0.62, 0.04, 1.0), 0.26),
    }

    root = add_empty("WindsurferHero")
    root["windfall_asset_contract"] = "windsurfer_hero_v1"
    board_rig = add_empty("BoardRig", root)
    sail_rig = add_empty("SailRig", root)
    sail_rig.location = (0.0, 0.28, 0.0)
    rider_rig = add_empty("RiderRig", root)
    build_board(board_rig, mats)
    build_sail(sail_rig, mats)
    build_rider(rider_rig, mats)

    triangle_count = mesh_triangle_count()
    if triangle_count > 20000:
        raise RuntimeError(f"Hero triangle budget exceeded: {triangle_count} > 20000")

    bpy.context.scene.unit_settings.system = "METRIC"
    bpy.context.scene.unit_settings.scale_length = 1.0
    bpy.context.scene["windfall_triangle_count"] = triangle_count
    bpy.context.scene["windfall_forward_mapping"] = "Blender +Y -> Godot -Z"

    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_PATH), compress=True)
    bpy.ops.export_scene.gltf(
        filepath=str(GLB_PATH),
        export_format="GLB",
        export_yup=True,
        export_apply=True,
        export_materials="EXPORT",
        export_cameras=False,
        export_lights=False,
    )

    manifest = build_manifest(triangle_count)
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    print(json.dumps(manifest, indent=2, sort_keys=True))
    print(f"Saved {BLEND_PATH}")
    print(f"Exported {GLB_PATH}")


if __name__ == "__main__":
    main()
