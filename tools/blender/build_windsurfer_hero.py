#!/usr/bin/env python3
"""Build Windfall's deterministic windsurfer hero.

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
import bmesh
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree
from mathutils.kdtree import KDTree


REPO_ROOT = Path(__file__).resolve().parents[2]
BLEND_PATH = REPO_ROOT / "tools/blender/source/windsurfer_hero.blend"
GLB_PATH = REPO_ROOT / "godot/assets/models/windsurfer_hero.glb"
MANIFEST_PATH = REPO_ROOT / "godot/assets/models/windsurfer_hero.manifest.json"

BOARD_PROFILE = [
    # y, half-width, bottom centre, rail centre, deck centre
    (-1.86, 0.015, 0.015, 0.035, 0.060),
    (-1.80, 0.220, -0.050, 0.015, 0.075),
    (-1.68, 0.420, -0.110, 0.005, 0.095),
    (-1.25, 0.515, -0.145, 0.000, 0.105),
    (-0.55, 0.560, -0.160, 0.000, 0.112),
    (-0.10, 0.568, -0.160, 0.000, 0.116),
    (0.55, 0.550, -0.135, 0.018, 0.130),
    (1.05, 0.470, -0.075, 0.055, 0.155),
    (1.45, 0.350, 0.010, 0.110, 0.185),
    (1.72, 0.190, 0.090, 0.160, 0.205),
    (1.88, 0.015, 0.165, 0.190, 0.215),
]

BOARD_DETAIL_FEATURES = [
    "sculpted freeride rocker, tucked rails, and double-concave planing surface",
    "clear-coated composite shell with painted rail inlays",
    "segmented EVA deck pad with raised transverse grooves",
    "anodized mast track, base plate, and rubber universal joint",
    "swept carbon foil fin with reinforced fin box",
    "carry-handle recess, pressure vent, and baked deck/bottom graphics",
]

TEXTURE_MANIFEST_PATH = "godot/assets/textures/models/model_texture_manifest.json"
RIDER_BAKE_DIR = REPO_ROOT / "godot/assets/textures/models/baked"
RIDER_BAKE_SIZE = 2048
RIDER_RELIEF_M = 0.0024

# Garment surface families for the rider detail bake.
RIDER_FABRICS = {
    "RiderWetsuit": 0,
    "RiderGlove": 0,
    "RiderBootie": 0,
    "RiderImpactVest": 1,
    "RiderRashAccent": 1,
    "RiderSkin": 2,
    "RiderLips": 2,
    "RiderHarness": 3,
    "RiderBoardShorts": 4,
    "RiderBootieSole": 5,
    "RiderEyewear": 6,
    "RiderHelmet": 6,
    "RiderHair": 7,
}

# Height field for the detail bake (one unit = RIDER_RELIEF_M of relief).
# Rest is the vertex's rest-pose position (metres, +Z up, face toward -Y) and
# Hem its distance to the nearest garment edge, so the detail follows the
# body's anatomy, not the pose. Cycles has no surface derivatives while
# baking, so the height is baked to an image and converted to a tangent-space
# normal map in numpy.
RIDER_DETAIL_OSL = """
shader rider_detail(
    float Fabric = 0.0,
    float Hem = 1.0,
    vector Rest = vector(0.0),
    float KneeZ = 0.45,
    output float Height = 0.0)
{
    point r = point(Rest);
    float h = 0.0;
    // Stitch dashes: a fine 3D lattice that alternates along any seam direction.
    float dash = step(0.0, sin(r[0] * 880.0) + sin(r[1] * 880.0) + sin(r[2] * 880.0));

    if (Fabric < 0.5 || (Fabric > 2.5 && Fabric < 5.5)) {
        // Welted seam groove at garment edges, topstitching 8 mm inside.
        h -= 0.70 * (1.0 - smoothstep(0.002, 0.007, Hem));
        h -= 0.35 * (1.0 - smoothstep(0.0008, 0.0018, abs(Hem - 0.008))) * dash;
    } else if (Fabric < 1.5) {
        // Vest: rolled binding at the neckline, armholes and hem.
        h += 0.60 * (1.0 - smoothstep(0.003, 0.008, Hem));
        h -= 0.35 * (1.0 - smoothstep(0.0008, 0.0018, abs(Hem - 0.011))) * dash;
        // Flatlocked princess seams front and back.
        float seam = 1.0 - smoothstep(0.0015, 0.004, abs(abs(r[0]) - 0.075));
        h -= 0.45 * seam;
        h += 0.25 * seam * step(0.5, mod(r[2] * 220.0, 1.0));
        // Centre-front zip: recessed tape with fine teeth.
        if (r[1] < 0.0) {
            float tape = 1.0 - smoothstep(0.004, 0.006, abs(r[0]));
            float teeth = step(0.5, mod(r[2] * 400.0, 1.0)) * (1.0 - smoothstep(0.0015, 0.0025, abs(r[0])));
            h += tape * (-0.4 + 0.7 * teeth);
        }
    }

    if (Fabric < 0.5) {
        // Neoprene: compression folds around the knee, closed-cell orange peel.
        float knee = 1.0 - smoothstep(0.03, 0.09, abs(r[2] - KneeZ));
        float wobble = noise("perlin", r * 30.0);
        h += 0.55 * knee * sin((r[2] + 0.01 * wobble) * M_2PI / 0.028);
        h += 0.08 * noise("perlin", r * 420.0);
    } else if (Fabric < 1.5) {
        // Knit courses.
        h += 0.02 * sin(r[2] * M_2PI * 300.0) + 0.03 * noise("perlin", r * 600.0);
    } else if (Fabric < 2.5) {
        // Skin: very soft pore breakup.
        h += 0.035 * noise("perlin", r * 520.0);
    } else if (Fabric < 3.5) {
        // Harness webbing: horizontal weave bands.
        h += 0.10 * sin(r[2] * M_2PI * 180.0) + 0.04 * noise("perlin", r * 500.0);
    } else if (Fabric < 4.5) {
        // Board-short twill: diagonal weave.
        h += 0.02 * sin((r[0] + r[2]) * M_2PI * 240.0) + 0.03 * noise("perlin", r * 500.0);
    } else if (Fabric < 5.5) {
        // Bootie sole tread.
        h += 0.35 * step(0.5, mod(r[1] * 45.0, 1.0));
    } else if (Fabric > 6.5) {
        // Hair: strands combed front to back.
        h += 0.35 * noise("perlin", point(r[0] * 260.0, r[1] * 18.0, r[2] * 260.0));
    }
    Height = h;
}
"""


def texture_atlas_for_object(name: str) -> str:
    if name.startswith("Board"):
        return "hero_board"
    if name.startswith(("Sail", "Boom", "Mast")):
        return "hero_sail"
    if name.startswith("Rider"):
        return "hero_rider"
    raise ValueError(f"No model texture atlas assigned for hero mesh {name}")


def assign_uv_map(obj: bpy.types.Object) -> None:
    """Assign deterministic, finite UV0 coordinates with non-zero face area.

    Each polygon uses the planar projection aligned with its dominant normal.
    This intentionally permits seams and repetition: runtime style packs need a
    dependable tangent basis more than a fragile hand-packed UV island layout.
    """
    mesh = obj.data
    while mesh.uv_layers:
        mesh.uv_layers.remove(mesh.uv_layers[0])
    layer = mesh.uv_layers.new(name="UVMap")
    minimum = [min(vertex.co[axis] for vertex in mesh.vertices) for axis in range(3)]
    maximum = [max(vertex.co[axis] for vertex in mesh.vertices) for axis in range(3)]
    spans = [max(maximum[axis] - minimum[axis], 1.0e-9) for axis in range(3)]
    digest = hashlib.sha256(obj.name.encode("utf-8")).digest()
    offset_u = 0.015 + (digest[0] / 255.0) * 0.17
    offset_v = 0.015 + (digest[1] / 255.0) * 0.17

    for polygon in mesh.polygons:
        dominant_axis = max(range(3), key=lambda axis: abs(polygon.normal[axis]))
        axis_u, axis_v = ((1, 2), (0, 2), (0, 1))[dominant_axis]
        flip_u = polygon.normal[dominant_axis] < 0.0
        for loop_index in polygon.loop_indices:
            coordinate = mesh.vertices[mesh.loops[loop_index].vertex_index].co
            u = (coordinate[axis_u] - minimum[axis_u]) / spans[axis_u]
            v = (coordinate[axis_v] - minimum[axis_v]) / spans[axis_v]
            if flip_u:
                u = 1.0 - u
            layer.data[loop_index].uv = (offset_u + u * 0.78, offset_v + v * 0.78)
    obj["windfall_texture_atlas"] = texture_atlas_for_object(obj.name)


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
    coat_weight: float = 0.0,
    coat_roughness: float = 0.12,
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
    if "Coat Weight" in principled.inputs:
        principled.inputs["Coat Weight"].default_value = coat_weight
    if "Coat Roughness" in principled.inputs:
        principled.inputs["Coat Roughness"].default_value = coat_roughness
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
    assign_uv_map(obj)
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
    assign_uv_map(obj)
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
    assign_uv_map(obj)
    return obj


def board_profile_at(y: float) -> tuple[float, float, float, float]:
    """Interpolate the authored rocker and section controls without modifiers."""
    for index in range(len(BOARD_PROFILE) - 1):
        left = BOARD_PROFILE[index]
        right = BOARD_PROFILE[index + 1]
        if y <= right[0]:
            t = (y - left[0]) / (right[0] - left[0])
            t = max(0.0, min(1.0, t))
            t = t * t * (3.0 - 2.0 * t)
            return tuple(left[value] + (right[value] - left[value]) * t for value in range(1, 5))
    return tuple(BOARD_PROFILE[-1][1:5])


def board_cross_section_point(y: float, angle: float, outset: float = 0.0) -> tuple[float, float, float]:
    half_width, bottom, rail, deck = board_profile_at(y)
    sine = math.sin(angle)
    cosine = math.cos(angle)
    x = cosine * half_width
    if sine >= 0.0:
        # The low exponent creates a broad deck crown and a tight highlight at
        # the tucked rail instead of reading as a scaled sphere.
        z = rail + (deck - rail) * sine**0.42
    else:
        depth = -sine
        z = rail + (bottom - rail) * depth**0.76
        # A restrained centre ridge makes the mid-board bottom read as a
        # double concave while fading out at the kicked nose and square tail.
        middle_weight = max(0.0, 1.0 - abs(y + 0.05) / 1.35)
        normalized_x = abs(x) / max(half_width, 0.001)
        centre_ridge = math.exp(-((normalized_x / 0.27) ** 2))
        z += 0.008 * middle_weight * centre_ridge * depth**2
    if outset > 0.0 and abs(cosine) > 0.01:
        x += math.copysign(outset, cosine)
    return (x, y, z)


def board_deck_z(x: float, y: float) -> float:
    half_width, _bottom, rail, deck = board_profile_at(y)
    normalized_x = max(-1.0, min(1.0, x / max(half_width, 0.001)))
    sine = math.sqrt(max(0.0, 1.0 - normalized_x * normalized_x))
    return rail + (deck - rail) * sine**0.42


def rounded_outline(
    center_x: float,
    center_y: float,
    width: float,
    length: float,
    radius: float,
    corner_segments: int = 5,
) -> list[tuple[float, float]]:
    half_width = width * 0.5
    half_length = length * 0.5
    radius = min(radius, half_width, half_length)
    corners = [
        (half_width - radius, -half_length + radius, -math.pi * 0.5, 0.0),
        (half_width - radius, half_length - radius, 0.0, math.pi * 0.5),
        (-half_width + radius, half_length - radius, math.pi * 0.5, math.pi),
        (-half_width + radius, -half_length + radius, math.pi, math.pi * 1.5),
    ]
    points: list[tuple[float, float]] = []
    for corner_x, corner_y, start, end in corners:
        for step in range(corner_segments):
            t = step / (corner_segments - 1)
            angle = start + (end - start) * t
            points.append(
                (
                    center_x + corner_x + math.cos(angle) * radius,
                    center_y + corner_y + math.sin(angle) * radius,
                )
            )
    return points


def rounded_deck_prism(
    name: str,
    center: tuple[float, float],
    width: float,
    length: float,
    height: float,
    radius: float,
    mat: bpy.types.Material,
    parent: bpy.types.Object,
    *,
    base_offset: float = 0.003,
) -> bpy.types.Object:
    bevel = min(0.006, height * 0.24, radius * 0.35)
    levels = [
        (base_offset, bevel),
        (base_offset + bevel, 0.0),
        (base_offset + height - bevel, 0.0),
        (base_offset + height, bevel),
    ]
    vertices: list[tuple[float, float, float]] = []
    outlines: list[list[tuple[float, float]]] = []
    for z_offset, inset in levels:
        outline = rounded_outline(
            center[0],
            center[1],
            width - inset * 2.0,
            length - inset * 2.0,
            max(0.002, radius - inset),
        )
        outlines.append(outline)
        vertices.extend((x, y, board_deck_z(x, y) + z_offset) for x, y in outline)
    ring_points = len(outlines[0])
    faces: list[tuple[int, ...]] = []
    for ring in range(len(levels) - 1):
        for point in range(ring_points):
            following = (point + 1) % ring_points
            a = ring * ring_points + point
            b = ring * ring_points + following
            c = (ring + 1) * ring_points + following
            d = (ring + 1) * ring_points + point
            faces.append((a, b, c, d))
    faces.append(tuple(range(ring_points - 1, -1, -1)))
    top = (len(levels) - 1) * ring_points
    faces.append(tuple(top + point for point in range(ring_points)))
    return custom_mesh(name, vertices, faces, [mat], parent, smooth=False)


def deck_surface_patch(
    name: str,
    points: list[tuple[float, float]],
    mat: bpy.types.Material,
    parent: bpy.types.Object,
    *,
    offset: float = 0.004,
) -> bpy.types.Object:
    vertices = [(x, y, board_deck_z(x, y) + offset) for x, y in points]
    return custom_mesh(name, vertices, [tuple(range(len(vertices)))], [mat], parent, smooth=False)


def swept_carbon_fin(parent: bpy.types.Object, mat: bpy.types.Material) -> bpy.types.Object:
    stations = 10
    chord_points = 15
    vertices: list[tuple[float, float, float]] = []
    for station in range(stations):
        t = station / (stations - 1)
        z = -0.090 + (-0.570 + 0.090) * t
        leading = -0.770 - 0.205 * t**0.82
        trailing = -1.150 + 0.090 * t
        for side in (-1.0, 1.0):
            for chord in range(chord_points):
                u = chord / (chord_points - 1)
                y = trailing + (leading - trailing) * u
                foil = math.sin(math.pi * u) ** 0.68
                thickness = 0.002 + 0.030 * (1.0 - 0.58 * t) * foil
                vertices.append((side * thickness, y, z))

    faces: list[tuple[int, ...]] = []
    section_size = chord_points * 2
    for station in range(stations - 1):
        for side_index in range(2):
            base = station * section_size + side_index * chord_points
            following_base = base + section_size
            for chord in range(chord_points - 1):
                a = base + chord
                b = base + chord + 1
                c = following_base + chord + 1
                d = following_base + chord
                faces.append((a, b, c, d) if side_index == 1 else (d, c, b, a))
        for chord_index in (0, chord_points - 1):
            port = station * section_size + chord_index
            starboard = port + chord_points
            next_port = port + section_size
            next_starboard = starboard + section_size
            faces.append((port, next_port, next_starboard, starboard))
    faces.append(tuple(range(chord_points - 1, -1, -1)) + tuple(range(chord_points, section_size)))
    tip = (stations - 1) * section_size
    faces.append(
        tuple(tip + chord for chord in range(chord_points))
        + tuple(tip + chord for chord in range(section_size - 1, chord_points - 1, -1))
    )
    return custom_mesh("BoardFin", vertices, faces, [mat], parent, smooth=True)


def set_board_shell_uvs(shell: bpy.types.Object) -> None:
    """Plan-view UVs in metres: one deck island and one bottom island.

    Board graphics are designed top-down like a real deck/bottom print, so a
    planar (x, y) projection keeps artwork undistorted where it is seen most.
    """
    mesh = shell.data
    uv = mesh.uv_layers["UVMap"]
    for polygon in mesh.polygons:
        offset = 0.0 if polygon.normal.z >= 0.0 else 1.4
        for loop_index in polygon.loop_indices:
            co = mesh.vertices[mesh.loops[loop_index].vertex_index].co
            uv.data[loop_index].uv = (co.x + offset, co.y)
    bpy.ops.object.select_all(action="DESELECT")
    shell.select_set(True)
    bpy.context.view_layer.objects.active = shell
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, scale=True, margin=0.01)
    bpy.ops.object.mode_set(mode="OBJECT")
    shell.select_set(False)


def build_board(parent: bpy.types.Object, mats: dict[str, bpy.types.Material]) -> None:
    before_meshes = {obj.name for obj in bpy.context.scene.objects if obj.type == "MESH"}

    # Dense but bounded support sections preserve the original 3.74 m x 1.14 m
    # footprint while giving the rocker, deck crown, and rails clean highlights.
    section_ys = {
        round(BOARD_PROFILE[0][0] + (BOARD_PROFILE[-1][0] - BOARD_PROFILE[0][0]) * index / 34, 6)
        for index in range(35)
    }
    section_ys.update(profile[0] for profile in BOARD_PROFILE)
    sections = sorted(section_ys)
    ring_points = 44
    vertices: list[tuple[float, float, float]] = []
    for y in sections:
        for ring in range(ring_points):
            angle = 2.0 * math.pi * ring / ring_points
            vertices.append(board_cross_section_point(y, angle))
    faces: list[tuple[int, ...]] = []
    for section in range(len(sections) - 1):
        for ring in range(ring_points):
            following = (ring + 1) % ring_points
            a = section * ring_points + ring
            b = section * ring_points + following
            c = (section + 1) * ring_points + following
            d = (section + 1) * ring_points + ring
            faces.append((a, b, c, d))
    faces.append(tuple(range(ring_points - 1, -1, -1)))
    final = (len(sections) - 1) * ring_points
    faces.append(tuple(final + ring for ring in range(ring_points)))
    shell = custom_mesh("Board", vertices, faces, [mats["board"]], parent)
    set_board_shell_uvs(shell)

    # Thin, geometry-backed paint inlays hug both rails and stay legible under
    # runtime recolouring because their semantic names still map to board style.
    accent_sections = [y for y in sections if -1.72 <= y <= 1.72]
    for side, centre_angle in (("Starboard", 0.0), ("Port", math.pi)):
        rail_vertices: list[tuple[float, float, float]] = []
        offsets = (-0.22, -0.11, 0.0, 0.11, 0.22)
        for y in accent_sections:
            for offset in offsets:
                rail_vertices.append(board_cross_section_point(y, centre_angle + offset, 0.002))
        rail_faces: list[tuple[int, ...]] = []
        for section in range(len(accent_sections) - 1):
            for strip in range(len(offsets) - 1):
                a = section * len(offsets) + strip
                b = a + 1
                c = a + len(offsets) + 1
                d = a + len(offsets)
                rail_faces.append((a, b, c, d))
        custom_mesh(
            f"BoardRailAccent{side}",
            rail_vertices,
            rail_faces,
            [mats["accent"]],
            parent,
        )

    pad_specs = [
        ("BoardDeckPadTail", (0.0, -1.20), 0.54, 0.22, 0.055),
        ("BoardDeckPadAft", (0.0, -0.91), 0.70, 0.32, 0.065),
        ("BoardDeckPad", (0.0, -0.55), 0.78, 0.34, 0.070),
        ("BoardDeckPadForward", (0.0, -0.20), 0.68, 0.30, 0.065),
        ("BoardDeckPadNose", (0.0, 0.035), 0.50, 0.12, 0.045),
    ]
    for name, center, width, length, radius in pad_specs:
        rounded_deck_prism(name, center, width, length, 0.018, radius, mats["deck"], parent)

    groove_specs = [
        (-1.23, 0.43),
        (-1.16, 0.48),
        (-0.99, 0.60),
        (-0.91, 0.62),
        (-0.83, 0.60),
        (-0.65, 0.67),
        (-0.56, 0.69),
        (-0.47, 0.66),
        (-0.28, 0.56),
        (-0.20, 0.58),
        (-0.12, 0.54),
        (0.02, 0.39),
        (0.06, 0.35),
    ]
    for index, (y, width) in enumerate(groove_specs, 1):
        rounded_deck_prism(
            f"BoardDeckGroove{index:02d}",
            (0.0, y),
            width,
            0.014,
            0.003,
            0.006,
            mats["deck_groove"],
            parent,
            base_offset=0.022,
        )

    # Track and universal joint align exactly with SailRig's unchanged mast-foot
    # position at y=0.28.
    rounded_deck_prism(
        "BoardMastTrack",
        (0.0, 0.28),
        0.095,
        0.32,
        0.014,
        0.035,
        mats["hardware"],
        parent,
    )
    rounded_deck_prism(
        "BoardMastTrackChannel",
        (0.0, 0.28),
        0.032,
        0.265,
        0.004,
        0.012,
        mats["recess"],
        parent,
        base_offset=0.018,
    )
    mast_deck = board_deck_z(0.0, 0.28)
    cylinder_between(
        "BoardMastBasePlate",
        (0.0, 0.28, mast_deck + 0.016),
        (0.0, 0.28, mast_deck + 0.032),
        0.072,
        mats["hardware"],
        parent,
        vertices=24,
    )
    cylinder_between(
        "BoardMastUniversalJoint",
        (0.0, 0.28, mast_deck + 0.030),
        (0.0, 0.28, mast_deck + 0.105),
        0.039,
        mats["joint"],
        parent,
        end_radius=0.031,
        vertices=20,
    )

    uv_ellipsoid(
        "BoardFinBox",
        (0.0, -0.96, -0.145),
        (0.055, 0.235, 0.022),
        mats["fin"],
        parent,
        segments=28,
        rings=7,
    )
    swept_carbon_fin(parent, mats["fin"])

    # The dark recess plus bridge reads as a usable handle rather than a decal.
    rounded_deck_prism(
        "BoardCarryHandleRecess",
        (0.0, 0.66),
        0.105,
        0.23,
        0.004,
        0.045,
        mats["recess"],
        parent,
    )
    handle_deck = board_deck_z(0.0, 0.66)
    cylinder_between(
        "BoardCarryHandleGrip",
        (0.0, 0.60, handle_deck + 0.018),
        (0.0, 0.72, handle_deck + 0.021),
        0.014,
        mats["handle"],
        parent,
        vertices=16,
    )
    vent_x, vent_y = 0.25, 0.58
    vent_deck = board_deck_z(vent_x, vent_y)
    cylinder_between(
        "BoardPressureVent",
        (vent_x, vent_y, vent_deck + 0.002),
        (vent_x, vent_y, vent_deck + 0.014),
        0.025,
        mats["hardware"],
        parent,
        vertices=20,
    )
    cylinder_between(
        "BoardPressureVentCore",
        (vent_x, vent_y, vent_deck + 0.013),
        (vent_x, vent_y, vent_deck + 0.017),
        0.012,
        mats["recess"],
        parent,
        vertices=16,
    )

    for obj in bpy.context.scene.objects:
        if obj.type == "MESH" and obj.name not in before_meshes:
            obj["windfall_asset_part"] = "board"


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
    # Give the pressure shader enough shared vertices to bend fabric smoothly.
    # Subdivision preserves panel materials and avoids five giant rigid facets.
    fabric = bmesh.new()
    fabric.from_mesh(canopy.data)
    bmesh.ops.subdivide_edges(fabric, edges=list(fabric.edges), cuts=7, use_grid_fill=True)
    bmesh.ops.triangulate(fabric, faces=list(fabric.faces))
    fabric.to_mesh(canopy.data)
    fabric.free()
    for polygon in canopy.data.polygons:
        polygon.use_smooth = True
    assign_uv_map(canopy)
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
    for side, x in (("Port", -0.22), ("Starboard", 0.22)):
        cylinder_between(
            f"Boom{side}",
            (x, 0.05, 1.48),
            (x, 1.35, 1.38),
            0.025,
            mats["boom"],
            parent,
            vertices=10,
        )
        cylinder_between(
            f"BoomGrip{side}",
            (x, 1.35, 1.38),
            (x, 1.46, 1.36),
            0.032,
            mats["grip"],
            parent,
            vertices=10,
        )

    # The leech and boom trail aft of the mast: Blender -Y -> Godot +Z.
    # Bake the rotation into geometry so runtime sail yaw retains its own pivot.
    turn = Matrix.Rotation(math.pi, 4, "Z")
    for obj in list(parent.children):
        if obj.type == "MESH":
            obj.data.transform(turn)
            obj.location = turn @ obj.location
    for side, x in (("Port", -0.22), ("Starboard", 0.22)):
        for grip, distance in (("Front", 0.40), ("Back", 0.88)):
            anchor = add_empty(f"Boom{side}{grip}Target", parent)
            anchor.location = (x, -distance, 1.48 - (distance - 0.05) / 1.30 * 0.10)


def loft_segment(
    name: str,
    start: tuple[float, float, float] | Vector,
    end: tuple[float, float, float] | Vector,
    sections: list[tuple],
    materials: list[bpy.types.Material],
    parent: bpy.types.Object,
    *,
    segments: int = 16,
    reference: tuple[float, float, float] = (0.0, 1.0, 0.0),
    face_material=None,
    folds: tuple[float, ...] = (),
    panels: bool = False,
) -> bpy.types.Object:
    """Loft closed elliptical sections along a straight segment axis.

    Each section is ``(t, rx, ry, material_index[, ox, oy])``: ``t`` is the
    fraction from ``start`` to ``end`` (overshoot builds rounded joint caps),
    ``rx``/``ry`` are the side/front radii and ``ox``/``oy`` offset the centre.
    The band from section *i* to *i + 1* uses section *i*'s material unless
    ``face_material(material_index, angle)`` overrides it. Both ends close to a
    pole, so the mesh is watertight and needs no separate cap geometry.
    """
    start_v = Vector(start)
    end_v = Vector(end)
    axis = end_v - start_v
    length = axis.length
    axis.normalize()
    ref = Vector(reference)
    if abs(ref.dot(axis)) > 0.94:
        ref = Vector((0.0, 0.0, 1.0)) if abs(axis.z) < 0.94 else Vector((0.0, 1.0, 0.0))
    front = (ref - axis * ref.dot(axis)).normalized()
    side = front.cross(axis).normalized()

    def centre(section: tuple) -> Vector:
        ox = section[4] if len(section) > 4 else 0.0
        oy = section[5] if len(section) > 5 else 0.0
        return start_v + axis * (section[0] * length) + side * ox + front * oy

    vertices: list[tuple[float, float, float]] = [tuple(centre(sections[0]))]
    for section in sections:
        c = centre(section)
        for index in range(segments):
            angle = 2.0 * math.pi * index / segments
            point = c + side * (math.sin(angle) * section[1]) + front * (math.cos(angle) * section[2])
            vertices.append(tuple(point))
    tip = len(vertices)
    vertices.append(tuple(centre(sections[-1])))

    faces: list[tuple[int, ...]] = []
    indices: list[int] = []

    def material_for(section_index: int, segment_index: int) -> int:
        base = sections[section_index][3]
        if face_material is None:
            return base
        return face_material(base, 2.0 * math.pi * (segment_index + 0.5) / segments)

    for index in range(segments):
        following = (index + 1) % segments
        faces.append((0, 1 + following, 1 + index))
        indices.append(material_for(0, index))
    for ring in range(len(sections) - 1):
        lower = 1 + ring * segments
        upper = lower + segments
        for index in range(segments):
            following = (index + 1) % segments
            faces.append((lower + index, lower + following, upper + following, upper + index))
            indices.append(material_for(ring, index))
    last = 1 + (len(sections) - 1) * segments
    for index in range(segments):
        following = (index + 1) % segments
        faces.append((tip, last + index, last + following))
        indices.append(material_for(len(sections) - 1, index))

    obj = custom_mesh(name, vertices, faces, materials, parent, material_indices=indices)
    fix = bmesh.new()
    fix.from_mesh(obj.data)
    bmesh.ops.recalc_face_normals(fix, faces=list(fix.faces))
    fix.to_mesh(obj.data)
    fix.free()
    set_loft_detail_uvs(obj, sections, segments, length, folds, panels)
    # Like the v1 cylinders, each segment's origin sits at its joint midpoint.
    midpoint = (start_v + end_v) * 0.5
    obj.data.transform(Matrix.Translation(-midpoint))
    obj.location = midpoint
    obj.data.update()
    return obj


def ellipse_circumference(rx: float, ry: float) -> float:
    return math.pi * (3.0 * (rx + ry) - math.sqrt(max((3.0 * rx + ry) * (rx + 3.0 * ry), 0.0)))


def set_loft_detail_uvs(
    obj: bpy.types.Object,
    sections: list[tuple],
    segments: int,
    length: float,
    folds: tuple[float, ...],
    panels: bool,
) -> None:
    """Write metric UVs plus the semantic data the detail bake reads.

    ``UVMap`` is unrolled in metres (circumference x length) so every island
    has the same texel density before packing. ``Loft`` keeps the unpacked
    (angle fraction, metres along the segment) coordinates, and corner
    attributes carry the distance to the nearest garment edge (``hem``), the
    local circumference, joint-fold weight and whether colour panels exist.
    """
    mesh = obj.data
    circumferences = [ellipse_circumference(section[1], section[2]) for section in sections]
    average_circumference = sum(circumferences) / len(circumferences)
    boundaries = [
        sections[index + 1][0]
        for index in range(len(sections) - 1)
        if sections[index][3] != sections[index + 1][3]
    ]
    tip = 1 + len(sections) * segments

    def ring_of(vertex: int) -> tuple[int, int]:
        if vertex == 0:
            return 0, -1
        if vertex == tip:
            return len(sections) - 1, -1
        return (vertex - 1) // segments, (vertex - 1) % segments

    uv = mesh.uv_layers["UVMap"]
    loft = mesh.uv_layers.new(name="Loft")
    hem = mesh.attributes.new(name="hem", type="FLOAT", domain="CORNER")
    circ = mesh.attributes.new(name="circ", type="FLOAT", domain="CORNER")
    fold = mesh.attributes.new(name="fold", type="FLOAT", domain="CORNER")
    panel = mesh.attributes.new(name="panels", type="FLOAT", domain="CORNER")
    for polygon in mesh.polygons:
        rings = [ring_of(mesh.loops[index].vertex_index) for index in polygon.loop_indices]
        indices = [segment for _, segment in rings if segment >= 0]
        wraps = segments - 1 in indices and 0 in indices
        us = []
        for _, segment in rings:
            if segment < 0:
                us.append(None)
            else:
                us.append((segments if wraps and segment == 0 else segment) / segments)
        known = [value for value in us if value is not None]
        pole_u = sum(known) / len(known)
        for loop_index, (ring, _), u in zip(polygon.loop_indices, rings, us):
            u = pole_u if u is None else u
            t = sections[ring][0]
            along = t * length
            uv.data[loop_index].uv = (u * average_circumference, along)
            loft.data[loop_index].uv = (u, along)
            hem.data[loop_index].value = min((abs(t - b) * length for b in boundaries), default=1.0)
            circ.data[loop_index].value = circumferences[ring]
            fold.data[loop_index].value = max((max(0.0, 1.0 - abs(t - j) * length / 0.11) for j in folds), default=0.0)
            panel.data[loop_index].value = 1.0 if panels else 0.0


def set_planar_detail_uvs(obj: bpy.types.Object) -> None:
    """Metric front projection for small rigid parts such as eyewear."""
    mesh = obj.data
    uv = mesh.uv_layers["UVMap"]
    loft = mesh.uv_layers.new(name="Loft")
    for name, value in (("hem", 1.0), ("circ", 0.3), ("fold", 0.0), ("panels", 0.0)):
        attribute = mesh.attributes.new(name=name, type="FLOAT", domain="CORNER")
        for item in attribute.data:
            item.value = value
    for loop in mesh.loops:
        co = mesh.vertices[loop.vertex_index].co
        uv.data[loop.index].uv = (co.x, co.z)
        loft.data[loop.index].uv = (0.0, 0.0)


def pack_rider_uvs(objects: list[bpy.types.Object]) -> None:
    """Unwrap every rider mesh by angle and pack all islands into one shared
    0-1 atlas at uniform density (the source body UVs are too stretched,
    and garment cuts add unmapped vertices)."""
    bpy.ops.object.select_all(action="DESELECT")
    for obj in objects:
        obj.data.uv_layers.active = obj.data.uv_layers["UVMap"]
        obj.select_set(True)
    bpy.context.view_layer.objects.active = objects[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60.0), island_margin=0.004, scale_to_bounds=False)
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, scale=True, margin=0.004)
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.select_all(action="DESELECT")


def join_meshes(target: bpy.types.Object, others: list[bpy.types.Object]) -> bpy.types.Object:
    bpy.ops.object.select_all(action="DESELECT")
    for other in others:
        other.select_set(True)
    target.select_set(True)
    bpy.context.view_layer.objects.active = target
    bpy.ops.object.join()
    target.select_set(False)
    return target


def build_rider(parent: bpy.types.Object, mats: dict[str, bpy.types.Material]) -> None:
    # Athletic counter-lean: feet on the aft deck pad, hips low, shoulders away
    # from the mast, hands reaching forward to the boom. The rider faces +Y.
    # Joint anchors are unchanged from the v1 mannequin; runtime IK poses each
    # lofted segment rigidly along its joint axis, so clothing is banded into
    # the limb meshes rather than added as separate, unposed shells.
    left_foot = Vector((-0.20, -0.32, 0.19))
    right_foot = Vector((0.20, -0.78, 0.19))
    left_knee = Vector((-0.28, -0.46, 0.52))
    right_knee = Vector((0.28, -0.64, 0.52))
    left_hip = Vector((-0.12, -0.55, 0.91))
    right_hip = Vector((0.12, -0.55, 0.91))
    chest = Vector((0.0, -0.65, 1.44))
    left_shoulder = chest + Vector((-0.18, 0.0, -0.01))
    right_shoulder = chest + Vector((0.18, 0.0, -0.01))
    left_elbow = Vector((-0.30, -0.54, 1.18))
    right_elbow = Vector((0.30, -0.54, 1.18))
    left_hand = Vector((-0.22, -0.18, 1.44))
    right_hand = Vector((0.22, -0.18, 1.44))

    SKIN, SUIT, RASH, ACCENT, SHORTS, HARNESS, GLOVE, BOOTIE, SOLE, EYEWEAR, HAIR = range(11)
    palette = [
        mats["skin"], mats["wetsuit"], mats["vest"], mats["rash_accent"], mats["shorts"],
        mats["harness"], mats["glove"], mats["bootie"], mats["sole"], mats["eyewear"], mats["hair"],
    ]

    def side_panels(width: float, panel: int):
        # Colour-blocked side panels: |sin| selects the flanks of the section.
        def pick(base: int, angle: float) -> int:
            return panel if base in (RASH, SHORTS) and abs(math.sin(angle)) > width else base
        return pick

    # Torso: pelvis in board shorts, a harness waist band, then a fitted rash
    # vest through the ribs, chest and shoulder line.
    torso_start = Vector((0.0, -0.545, 0.80))
    torso_end = Vector((0.0, -0.675, 1.58))
    loft_segment(
        "RiderTorso",
        torso_start,
        torso_end,
        [
            (0.00, 0.070, 0.060, SHORTS),
            (0.03, 0.135, 0.095, SHORTS),
            (0.10, 0.168, 0.112, SHORTS),
            (0.20, 0.165, 0.110, SHORTS, 0.0, 0.004),
            (0.255, 0.156, 0.104, HARNESS),
            (0.256, 0.170, 0.118, HARNESS),
            (0.355, 0.166, 0.116, HARNESS),
            (0.356, 0.150, 0.104, RASH),
            (0.47, 0.158, 0.108, RASH, 0.0, 0.006),
            (0.62, 0.180, 0.120, RASH, 0.0, 0.014),
            (0.76, 0.198, 0.118, RASH, 0.0, 0.010),
            (0.85, 0.192, 0.100, RASH),
            (0.91, 0.140, 0.082, RASH),
            (0.955, 0.072, 0.060, RASH),
            (0.97, 0.050, 0.046, RASH),
        ],
        palette,
        parent,
        segments=24,
        face_material=side_panels(0.82, ACCENT),
        panels=True,
    )
    loft_segment(
        "RiderNeck",
        (0.0, -0.668, 1.49),
        (0.0, -0.664, 1.69),
        [(0.0, 0.050, 0.048, SKIN), (0.5, 0.047, 0.047, SKIN), (1.0, 0.044, 0.046, SKIN)],
        palette,
        parent,
        segments=12,
    )

    # Head: jaw and chin push forward, wrap sunglasses sit at eye level and a
    # short hair cap reads when the helmet is hidden. One mesh keeps the
    # first-person head-hide layer covering all of it.
    head_centre = Vector((0.0, -0.67, 1.60))
    head_top = Vector((0.0, -0.67, 1.95))
    head_sections = [
        (0.10, 0.030, 0.028, SKIN, 0.0, 0.046),
        (0.14, 0.060, 0.056, SKIN, 0.0, 0.042),
        (0.24, 0.088, 0.088, SKIN, 0.0, 0.028),
        (0.37, 0.101, 0.106, SKIN, 0.0, 0.014),
        (0.50, 0.106, 0.116, SKIN, 0.0, 0.006),
        (0.64, 0.108, 0.120, SKIN),
        (0.78, 0.103, 0.116, SKIN, 0.0, -0.004),
        (0.90, 0.082, 0.096, SKIN, 0.0, -0.008),
        (0.97, 0.046, 0.056, SKIN, 0.0, -0.010),
        (1.00, 0.010, 0.012, SKIN, 0.0, -0.010),
    ]
    head = loft_segment("RiderHead", head_centre, head_top, head_sections, palette, parent, segments=20)
    hair = loft_segment(
        "RiderHeadHair",
        head_centre,
        head_top,
        [
            (0.66, 0.111, 0.122, HAIR, 0.0, -0.004),
            (0.78, 0.107, 0.120, HAIR, 0.0, -0.006),
            (0.90, 0.087, 0.101, HAIR, 0.0, -0.012),
            (0.98, 0.050, 0.060, HAIR, 0.0, -0.014),
            (1.015, 0.010, 0.012, HAIR, 0.0, -0.014),
        ],
        palette,
        parent,
        segments=20,
    )
    # Wrap sunglasses: a thick curved strip around the front of the face.
    lens_vertices: list[tuple[float, float, float]] = []
    lens_faces: list[tuple[int, ...]] = []
    eye_z = 1.60 + 0.35 * 0.60
    arc = 24
    for index in range(arc + 1):
        angle = math.radians(-78.0 + 156.0 * index / arc)
        for radius_scale, height in ((1.075, 0.0), (1.075, 0.036), (1.035, 0.036), (1.035, 0.0)):
            x = math.sin(angle) * 0.106 * radius_scale
            y = -0.67 + 0.006 + math.cos(angle) * 0.117 * radius_scale
            lift = 0.006 * math.cos(angle)
            lens_vertices.append((x, y, eye_z - 0.018 + height + lift))
    for index in range(arc):
        a = index * 4
        b = a + 4
        for corner in range(4):
            following = (corner + 1) % 4
            lens_faces.append((a + corner, a + following, b + following, b + corner))
    lens_faces.append((0, 3, 2, 1))
    lens_faces.append((arc * 4, arc * 4 + 1, arc * 4 + 2, arc * 4 + 3))
    glasses = custom_mesh("RiderHeadEyewear", lens_vertices, lens_faces, [mats["eyewear"]], parent)
    set_planar_detail_uvs(glasses)
    join_meshes(head, [hair, glasses])

    # Low-profile watersports helmet shell over the hair cap. Hidden entirely
    # by the "No helmet" Rider Lab choice.
    loft_segment(
        "RiderHelmet",
        head_centre,
        head_top + Vector((0.0, 0.0, 0.03)),
        [
            (0.52, 0.112, 0.118, 0, 0.0, -0.018),
            (0.53, 0.120, 0.128, 0, 0.0, -0.016),
            (0.66, 0.126, 0.136, 0, 0.0, -0.010),
            (0.80, 0.120, 0.132, 0, 0.0, -0.010),
            (0.91, 0.098, 0.110, 0, 0.0, -0.014),
            (0.98, 0.058, 0.068, 0, 0.0, -0.016),
            (1.00, 0.016, 0.020, 0, 0.0, -0.016),
        ],
        [mats["helmet"]],
        parent,
        segments=22,
    )

    # Arms: short-sleeve rash vest over the deltoids, bare forearms and dark
    # sailing gloves with a cuff.
    for side, shoulder, elbow, hand in (
        ("Left", left_shoulder, left_elbow, left_hand),
        ("Right", right_shoulder, right_elbow, right_hand),
    ):
        loft_segment(
            f"Rider{side}UpperArm",
            shoulder,
            elbow,
            [
                (-0.16, 0.012, 0.012, RASH),
                (-0.12, 0.040, 0.042, RASH),
                (-0.04, 0.060, 0.062, RASH),
                (0.10, 0.064, 0.064, RASH),
                (0.30, 0.058, 0.056, RASH),
                (0.46, 0.056, 0.054, RASH),
                (0.461, 0.047, 0.047, SKIN),
                (0.62, 0.047, 0.050, SKIN, 0.0, 0.004),
                (0.86, 0.043, 0.044, SKIN),
                (1.00, 0.040, 0.040, SKIN),
                (1.08, 0.030, 0.030, SKIN),
                (1.12, 0.010, 0.010, SKIN),
            ],
            palette,
            parent,
            segments=14,
            folds=(1.0,),
        )
        loft_segment(
            f"Rider{side}Forearm",
            elbow,
            hand,
            [
                (-0.07, 0.010, 0.010, SKIN),
                (-0.04, 0.032, 0.032, SKIN),
                (0.00, 0.041, 0.041, SKIN),
                (0.18, 0.046, 0.044, SKIN),
                (0.42, 0.038, 0.036, SKIN),
                (0.66, 0.030, 0.028, SKIN),
                (0.74, 0.028, 0.027, GLOVE),
                (0.741, 0.034, 0.033, GLOVE),
                (0.80, 0.034, 0.033, GLOVE),
                (0.84, 0.020, 0.020, GLOVE),
            ],
            palette,
            parent,
            segments=12,
            folds=(0.0,),
        )
        # Closed fist around the boom: rounded mitt plus a wrapped thumb.
        mirror = -1.0 if side == "Left" else 1.0
        fist = loft_segment(
            f"Rider{side}Hand",
            hand + Vector((0.0, -0.055, 0.0)),
            hand + Vector((0.0, 0.050, 0.0)),
            [
                (0.00, 0.020, 0.018, GLOVE),
                (0.10, 0.036, 0.034, GLOVE),
                (0.35, 0.046, 0.040, GLOVE),
                (0.65, 0.047, 0.043, GLOVE, 0.0, 0.004),
                (0.88, 0.042, 0.040, GLOVE, 0.0, 0.006),
                (1.00, 0.020, 0.018, GLOVE, 0.0, 0.006),
            ],
            palette,
            parent,
            segments=12,
            reference=(0.0, 0.0, 1.0),
        )
        thumb = loft_segment(
            f"Rider{side}Thumb",
            hand + Vector((-mirror * 0.030, -0.030, -0.018)),
            hand + Vector((-mirror * 0.010, 0.030, -0.036)),
            [(0.0, 0.012, 0.012, GLOVE), (0.2, 0.019, 0.017, GLOVE), (0.8, 0.017, 0.015, GLOVE), (1.0, 0.008, 0.008, GLOVE)],
            palette,
            parent,
            segments=8,
        )
        join_meshes(fist, [thumb])

    # Legs: wetsuit leggings under board shorts, neoprene booties.
    def shorts_stripe(base: int, angle: float) -> int:
        return ACCENT if base == SHORTS and abs(math.sin(angle)) > 0.93 else base

    for side, foot, knee, hip in (
        ("Left", left_foot, left_knee, left_hip),
        ("Right", right_foot, right_knee, right_hip),
    ):
        outward = -1.0 if side == "Left" else 1.0
        loft_segment(
            f"Rider{side}Thigh",
            knee,
            hip,
            [
                (-0.11, 0.012, 0.012, SUIT),
                (-0.06, 0.042, 0.042, SUIT),
                (0.00, 0.056, 0.056, SUIT),
                (0.16, 0.062, 0.064, SUIT, 0.0, 0.004),
                (0.34, 0.070, 0.074, SUIT, 0.0, 0.006),
                (0.341, 0.086, 0.090, SHORTS, 0.0, 0.006),
                (0.40, 0.086, 0.090, SHORTS, 0.0, 0.006),
                (0.62, 0.090, 0.094, SHORTS, 0.0, 0.004),
                (0.86, 0.094, 0.096, SHORTS),
                (1.02, 0.090, 0.090, SHORTS),
                (1.12, 0.062, 0.062, SHORTS),
                (1.17, 0.012, 0.012, SHORTS),
            ],
            palette,
            parent,
            segments=16,
            reference=(outward * 0.0, 1.0, 0.0),
            face_material=shorts_stripe,
            folds=(0.0,),
        )
        loft_segment(
            f"Rider{side}Shin",
            foot,
            knee,
            [
                (-0.04, 0.020, 0.020, BOOTIE),
                (0.00, 0.044, 0.046, BOOTIE),
                (0.16, 0.047, 0.049, BOOTIE),
                (0.20, 0.050, 0.052, BOOTIE),
                (0.201, 0.045, 0.047, SUIT),
                (0.36, 0.052, 0.056, SUIT, 0.0, -0.008),
                (0.56, 0.060, 0.064, SUIT, 0.0, -0.014),
                (0.80, 0.055, 0.056, SUIT, 0.0, -0.006),
                (1.00, 0.053, 0.053, SUIT),
                (1.07, 0.036, 0.036, SUIT),
                (1.11, 0.010, 0.010, SUIT),
            ],
            palette,
            parent,
            segments=14,
            folds=(1.0,),
        )
        # Bootie: a lofted foot along +Y with a dark sole band beneath. Its
        # centre sits just below the ankle anchor so the sole meets the deck.
        def sole(base: int, angle: float) -> int:
            return SOLE if math.cos(angle) < -0.55 else base

        loft_segment(
            f"Rider{side}Foot",
            foot + Vector((0.0, -0.105, -0.035)),
            foot + Vector((0.0, 0.165, -0.035)),
            [
                (0.00, 0.020, 0.030, BOOTIE, 0.0, 0.010),
                (0.06, 0.042, 0.050, BOOTIE, 0.0, 0.012),
                (0.22, 0.048, 0.060, BOOTIE, 0.0, 0.018),
                (0.50, 0.050, 0.046, BOOTIE, 0.0, 0.008),
                (0.78, 0.052, 0.034, BOOTIE, 0.0, 0.000),
                (0.94, 0.040, 0.026, BOOTIE, 0.0, -0.004),
                (1.00, 0.012, 0.010, BOOTIE, 0.0, -0.006),
            ],
            palette,
            parent,
            segments=14,
            reference=(0.0, 0.0, 1.0),
            face_material=sole,
        )

    # Explicit joint anchors keep procedural posing independent of mesh bounds.
    for side in ("Left", "Right"):
        points = (left_foot, left_knee, left_hip, left_shoulder, left_elbow, left_hand) if side == "Left" else (right_foot, right_knee, right_hip, right_shoulder, right_elbow, right_hand)
        for joint, point in zip(("Foot", "Knee", "Hip", "Shoulder", "Elbow", "Hand"), points):
            anchor = add_empty(f"Pose{side}{joint}", parent)
            anchor.location = point


# The skinned rider body needs ~13k triangles for a smooth human silhouette.
HERO_TRIANGLE_BUDGET = 27000
RIDER_BASE_PATH = REPO_ROOT / "tools/blender/source/rider_base.blend"
RIDER_SCALE = 1.1
# Segment proxies the runtime poses; each drives one skeleton bone.
RIDER_SEGMENT_BONES = {
    "Thigh": "thigh", "Shin": "calf", "Foot": "foot",
    "UpperArm": "upperarm", "Forearm": "lowerarm", "Hand": "hand",
}
# Boom grip: curl in degrees per phalanx (side suffix stripped).
RIDER_GRIP_CURL = {
    **{f"{finger}_{joint}": curl for finger in ("index", "middle", "ring", "pinky")
       for joint, curl in (("01", 45.0), ("02", 65.0), ("03", 40.0))},
    "thumb_02": 30.0,
    "thumb_03": 30.0,
}


def add_surface_strip(
    mesh: bmesh.types.BMesh,
    rows: list[list[Vector]],
    material_index: int,
    head_group: int,
    inside: Vector,
) -> None:
    """Append a quad strip (rows of equal length) skinned fully to the head,
    facing away from ``inside``, with metric UVs and the detail-bake attributes."""
    deform = mesh.verts.layers.deform.verify()
    rest = mesh.verts.layers.float_vector.get("rest")
    uv = mesh.loops.layers.uv["UVMap"]
    hem = mesh.loops.layers.float.get("hem")
    grid = []
    for row in rows:
        verts = []
        for point in row:
            vertex = mesh.verts.new(point)
            vertex[deform][head_group] = 1.0
            if rest is not None:
                vertex[rest] = point
            verts.append(vertex)
        grid.append(verts)
    for r in range(len(grid) - 1):
        for c in range(len(grid[r]) - 1):
            face = mesh.faces.new((grid[r][c], grid[r][c + 1], grid[r + 1][c + 1], grid[r + 1][c]))
            face.material_index = material_index
            face.smooth = True
            for loop, (rr, cc) in zip(face.loops, ((r, c), (r, c + 1), (r + 1, c + 1), (r + 1, c))):
                along = sum((rows[rr][i + 1] - rows[rr][i]).length for i in range(cc))
                loop[uv].uv = (along, (rows[rr][cc] - rows[0][cc]).length)
                if hem is not None:
                    loop[hem] = 1.0
            face.normal_update()
            if face.normal.dot(face.calc_center_median() - inside) < 0.0:
                face.normal_flip()


def add_brows(head: bpy.types.Object, landmarks: dict, material_index: int) -> None:
    """Short tapered brows laid on the brow ridge above each upper lid."""
    mesh = bmesh.new()
    mesh.from_mesh(head.data)
    tree = BVHTree.FromBMesh(mesh)
    head_group = head.vertex_groups["head"].index
    for side, sign in (("l", 1.0), ("r", -1.0)):
        eye, lid = landmarks[side]
        rows = [[], []]
        for step in range(9):
            t = step / 8.0
            x = sign * (abs(eye.x) * 0.42 + t * abs(eye.x) * 1.45)
            # Arched: rises toward two-thirds out, thick inside, tapered outside.
            z = lid.z + 0.013 + 0.006 * math.sin(math.pi * min(t / 0.66, 1.0) * 0.5) - 0.006 * max(t - 0.66, 0.0) / 0.34
            thickness = 0.0065 - 0.0038 * t
            for row, dz in zip(rows, (-thickness * 0.5, thickness * 0.5)):
                hit, normal, _index, _distance = tree.ray_cast(Vector((x, lid.y - 0.1, z + dz)), Vector((0.0, 1.0, 0.0)))
                if hit is not None:
                    row.append(hit + normal * 0.0012)
        if len(rows[0]) == len(rows[1]) == 9:
            add_surface_strip(mesh, rows, material_index, head_group, Vector((0.0, eye.y + 0.075, eye.z)))
    mesh.to_mesh(head.data)
    mesh.free()


def _duplicate_skinned(source: bpy.types.Object, name: str) -> bpy.types.Object:
    copy = source.copy()
    copy.data = source.data.copy()
    copy.name, copy.data.name = name, f"{name}Mesh"
    for collection in source.users_collection:
        collection.objects.link(copy)
    return copy


def build_hair_cap(head: bpy.types.Object, material_index: int) -> bpy.types.Object:
    """Close-cropped hair: the scalp region lifted off the skull, feathered to
    the skin at the hairline. Shows when the helmet is off."""
    hair = _duplicate_skinned(head, "RiderHeadHair")
    scalp = hair.vertex_groups["scalp"].index
    mesh = bmesh.new()
    mesh.from_mesh(hair.data)
    deform = mesh.verts.layers.deform.active

    def on_scalp(vertex) -> bool:
        return vertex[deform].get(scalp, 0.0) > 0.5

    bmesh.ops.delete(mesh, geom=[face for face in mesh.faces if not all(on_scalp(v) for v in face.verts)], context="FACES")
    bmesh.ops.delete(mesh, geom=[vertex for vertex in mesh.verts if not vertex.link_faces], context="VERTS")
    edge = {vertex for vertex in mesh.verts if vertex.is_boundary}
    near_edge = {other for vertex in edge for link in vertex.link_edges for other in link.verts} - edge
    # Relax the hairline along itself so it reads as a smooth curve rather
    # than the face staircase, then return it to the skull surface.
    skull = bmesh.new()
    skull.from_mesh(head.data)
    tree = BVHTree.FromBMesh(skull)
    for _ in range(6):
        moved = {}
        for vertex in edge:
            neighbours = [link.other_vert(vertex) for link in vertex.link_edges if link.is_boundary]
            if len(neighbours) == 2:
                moved[vertex] = vertex.co * 0.4 + (neighbours[0].co + neighbours[1].co) * 0.3
        for vertex, co in moved.items():
            vertex.co = tree.find_nearest(co)[0]
    skull.free()
    mesh.normal_update()
    for face in mesh.faces:
        face.material_index = material_index
    for vertex in mesh.verts:
        vertex.co += vertex.normal * (0.0015 if vertex in edge else 0.004 if vertex in near_edge else 0.006)
    mesh.to_mesh(hair.data)
    mesh.free()
    return hair


def build_eyewear(head: bpy.types.Object, landmarks: dict, mat: bpy.types.Material) -> bpy.types.Object:
    """Wraparound sport sunglasses: a lens band that follows the face's
    curvature at brow-ridge depth, with a nose bridge and temple arms."""
    eyewear = _duplicate_skinned(head, "RiderHeadEyewear")
    eyewear.data.materials.clear()
    eyewear.data.materials.append(mat)
    mesh = bmesh.new()
    mesh.from_mesh(head.data)
    tree = BVHTree.FromBMesh(mesh)
    mesh.free()
    eye = (landmarks["l"][0] + landmarks["r"][0]) * 0.5
    centre = Vector((0.0, eye.y + 0.075, eye.z))

    def direction(angle: float) -> Vector:
        return Vector((math.sin(angle), -math.cos(angle), 0.0))

    def surface_radius(angle: float, z: float) -> float | None:
        origin = centre + direction(angle) * 0.3 + Vector((0.0, 0.0, z - centre.z))
        hit, _normal, _index, _distance = tree.ray_cast(origin, -direction(angle))
        if hit is None:
            return None
        return (hit - Vector((centre.x, centre.y, hit.z))).length

    mesh = bmesh.new()
    mesh.from_mesh(eyewear.data)
    bmesh.ops.delete(mesh, geom=list(mesh.verts), context="VERTS")
    head_group = eyewear.vertex_groups["head"].index
    top = eye.z + 0.013

    # Lenses: depth from the brow ridge so they bridge the nose and cheeks;
    # each lens is deepest under its eye and narrows into the temple wrap.
    eye_angle = math.atan2(abs(landmarks["l"][0].x - centre.x), centre.y - eye.y)
    angles = [math.radians(-72.0 + 144.0 * i / 32) for i in range(33)]
    radii = [surface_radius(angle, eye.z + 0.009) for angle in angles]
    if None not in radii:
        smoothed = [max(radii[max(i - 1, 0) : i + 2]) + 0.006 for i in range(len(radii))]
        rows = []
        for v in (0.0, 0.25, 0.5, 0.75, 1.0):
            row = []
            for angle, radius in zip(angles, smoothed):
                offset = (abs(angle) - eye_angle) / 0.34
                bottom = eye.z - 0.002 - 0.020 * math.exp(-offset * offset)
                lens_top = top - 0.002 + 0.003 * math.exp(-offset * offset * 0.5)
                z = bottom + (lens_top - bottom) * v
                row.append(centre + direction(angle) * (radius - 0.003 * (1.0 - v)) + Vector((0.0, 0.0, z - centre.z)))
            rows.append(row)
        add_surface_strip(mesh, rows, 0, head_group, centre)
    # Temple arms run back toward the ears just off the skin.
    for sign in (1.0, -1.0):
        arm_angles = [sign * math.radians(70.0 + 62.0 * i / 7) for i in range(8)]
        arm_radii = [surface_radius(angle, top - 0.004) for angle in arm_angles]
        if None in arm_radii:
            continue
        rows = [
            [centre + direction(angle) * (radius + 0.003) + Vector((0.0, 0.0, z - centre.z)) for angle, radius in zip(arm_angles, arm_radii)]
            for z in (top - 0.008, top - 0.002)
        ]
        if sign < 0.0:
            rows.reverse()
        add_surface_strip(mesh, rows, 0, head_group, centre)
    mesh.to_mesh(eyewear.data)
    mesh.free()
    return eyewear


def build_skinned_rider(parent: bpy.types.Object, mats: dict[str, bpy.types.Material]) -> None:
    """Replace the lofted rider segments with the skinned MakeHuman body.

    build_rider() runs first: its helmet is refitted onto the new skull and
    its joint targets define the riding pose, which becomes the skeleton's
    rest pose. Empties named after the old segments (RiderLeftThigh, ...)
    sit on the matching bones so the runtime stance code can keep posing
    "segments" while a small adapter copies them onto the skeleton.
    """
    targets = {anchor.name: anchor.location.copy() for anchor in parent.children if anchor.name.startswith("Pose")}
    old_head = bpy.data.objects["RiderHead"]
    old_box = [old_head.matrix_world @ Vector(corner) for corner in old_head.bound_box]
    old_min = Vector([min(v[i] for v in old_box) for i in range(3)])
    old_max = Vector([max(v[i] for v in old_box) for i in range(3)])
    helmet = bpy.data.objects["RiderHelmet"]
    for obj in list(parent.children_recursive):
        if obj is not helmet:
            bpy.data.objects.remove(obj, do_unlink=True)

    with bpy.data.libraries.load(str(RIDER_BASE_PATH)) as (_source, loaded):
        loaded.objects = ["RiderBody", "RiderSkeleton"]
    body = next(obj for obj in loaded.objects if obj.type == "MESH")
    skeleton = next(obj for obj in loaded.objects if obj.type == "ARMATURE")
    for obj in (body, skeleton):
        bpy.context.scene.collection.objects.link(obj)
        obj.make_local()
    body.data = body.data.copy()
    skeleton.data = skeleton.data.copy()
    body.name, skeleton.name = "RiderBody", "RiderSkeleton"
    bones = skeleton.data.bones

    # One un-subdivide pass keeps MakeHuman's clean edge loops and a smooth
    # silhouette at ~13k triangles.
    decimate = body.modifiers.new("Decimate", "DECIMATE")
    decimate.decimate_type = "UNSUBDIV"
    decimate.iterations = 1
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.modifier_move_to_index(modifier="Decimate", index=0)
    bpy.ops.object.modifier_apply(modifier="Decimate")

    # Garment zones from rest-pose heights and arm position, so edges follow
    # the body's horizontal edge loops.
    zone_materials = ["skin", "wetsuit", "vest", "shorts", "harness", "glove", "bootie", "lips", "hair"]
    body.data.materials.clear()
    for key in zone_materials:
        body.data.materials.append(mats[key])
    group_names = {group.index: group.name for group in body.vertex_groups if group.name in bones}
    lips_group = body.vertex_groups["lips"].index

    def dominant(vertex) -> str:
        best = max((group for group in vertex.groups if group.group in group_names), key=lambda group: group.weight, default=None)
        return group_names[best.group] if best else ""

    def in_lips(vertex) -> bool:
        return any(group.group == lips_group and group.weight > 0.5 for group in vertex.groups)

    def head_of(name: str) -> Vector:
        return bones[name].head_local

    ankle_z = head_of("foot_l").z + 0.025
    knee_z = head_of("calf_l").z
    hip_z = head_of("thigh_l").z
    hem_z = knee_z + (hip_z - knee_z) * 0.42
    waist_z = head_of("spine_01").z + 0.035
    harness_top = waist_z + 0.075
    neck_z = head_of("neck_01").z + 0.015
    arm_bones = ("upperarm", "lowerarm", "hand", "thumb", "index", "middle", "ring", "pinky")

    def zone(polygon) -> str:
        vertices = body.data.vertices
        centre = sum((vertices[index].co for index in polygon.vertices), Vector()) / len(polygon.vertices)
        counts: dict[str, int] = {}
        for index in polygon.vertices:
            name = dominant(vertices[index])
            counts[name] = counts.get(name, 0) + 1
        bone = max(counts, key=counts.get)
        if bone.startswith(arm_bones):
            side = "l" if centre.x > 0.0 else "r"
            shoulder, elbow, wrist = head_of(f"upperarm_{side}"), head_of(f"lowerarm_{side}"), head_of(f"hand_{side}")
            if (centre - wrist).dot((wrist - elbow).normalized()) > -0.01:
                return "glove"
            upper = elbow - shoulder
            return "vest" if (centre - shoulder).dot(upper) / upper.length_squared < 0.42 else "skin"
        z = centre.z
        if z > neck_z:
            return "lips" if all(in_lips(vertices[index]) for index in polygon.vertices) else "skin"
        if z < ankle_z:
            return "bootie"
        if z < hem_z:
            return "wetsuit"
        if z < waist_z:
            return "shorts"
        if z < harness_top:
            return "harness"
        return "vest"

    # Cut exact garment edges into the mesh: horizontal planes through the
    # body, and planes across each arm, so every hem is a clean line.
    def is_arm(name: str) -> bool:
        return name.startswith(arm_bones)

    def cut(plane_co: Vector, plane_no: Vector, keep_face) -> None:
        mesh = bmesh.new()
        mesh.from_mesh(body.data)
        deform = mesh.verts.layers.deform.active
        faces = []
        for face in mesh.faces:
            weights: dict[str, float] = {}
            for vertex in face.verts:
                for group, weight in vertex[deform].items():
                    if group in group_names:
                        name = group_names[group]
                        weights[name] = weights.get(name, 0.0) + weight
            if weights and keep_face(max(weights, key=weights.get), face.calc_center_median()):
                faces.append(face)
        edges = {edge for face in faces for edge in face.edges}
        verts = {vertex for face in faces for vertex in face.verts}
        bmesh.ops.bisect_plane(mesh, geom=list(verts) + list(edges) + faces, dist=0.0005, plane_co=plane_co, plane_no=plane_no)
        mesh.to_mesh(body.data)
        mesh.free()

    # neck_z + 0.02 is where the separately skinned head meets the body.
    for height in (ankle_z, hem_z, waist_z, harness_top, neck_z, neck_z + 0.02):
        cut(Vector((0.0, 0.0, height)), Vector((0.0, 0.0, 1.0)), lambda bone, _centre: not is_arm(bone))
    for side in ("l", "r"):
        shoulder, elbow, wrist = head_of(f"upperarm_{side}"), head_of(f"lowerarm_{side}"), head_of(f"hand_{side}")
        on_side = (lambda bone, centre, side=side: is_arm(bone) and (centre.x > 0.0) == (side == "l"))
        cut(shoulder + (elbow - shoulder) * 0.42, (elbow - shoulder).normalized(), on_side)
        forearm = (wrist - elbow).normalized()
        cut(wrist - forearm * 0.01, forearm, on_side)
    body.data.update()

    for polygon in body.data.polygons:
        polygon.material_index = zone_materials.index(zone(polygon))
        polygon.use_smooth = True

    # Shorts drape over the pelvis: flatten the front of the crotch, then lift
    # the vest onto the skin and raise the shorts and harness as fabric bands.
    mesh = bmesh.new()
    mesh.from_mesh(body.data)
    front_y = min(v.co.y for v in mesh.verts if abs(v.co.x) < 0.05 and abs(v.co.z - hip_z) < 0.04)
    drape = [v for v in mesh.verts if abs(v.co.x) < 0.075 and hip_z - 0.14 < v.co.z < hip_z + 0.05 and v.co.y < front_y + 0.07]
    for _ in range(20):
        bmesh.ops.smooth_vert(mesh, verts=drape, factor=0.7, use_axis_x=False, use_axis_y=True, use_axis_z=False)
    mesh.to_mesh(body.data)
    mesh.free()
    def zones_by_vertex() -> list[set[str]]:
        zones: list[set[str]] = [set() for _ in body.data.vertices]
        for polygon in body.data.polygons:
            for index in polygon.vertices:
                zones[index].add(zone_materials[polygon.material_index])
        return zones

    # The vest lies on the skin; its neckline and armholes roll proud of it.
    for vertex, keys in zip(body.data.vertices, zones_by_vertex()):
        if "vest" in keys:
            collar = {"vest", "skin"} <= keys and vertex.co.z > harness_top
            vertex.co += vertex.normal * (0.007 if collar else 0.004)
    # Shorts and harness stand off the body as one 12 mm band with clean
    # walled edges; the harness then steps out a further 6 mm.
    mesh = bmesh.new()
    mesh.from_mesh(body.data)
    for keys, thickness in ((("shorts", "harness"), 0.012), (("harness",), 0.006)):
        indices = {zone_materials.index(key) for key in keys}
        faces = [face for face in mesh.faces if face.material_index in indices]
        mesh.normal_update()
        region = set(faces)
        normals = {}
        for face in faces:
            for vertex in face.verts:
                if vertex.co.to_tuple(6) not in normals:
                    total = sum((linked.normal for linked in vertex.link_faces if linked in region), Vector())
                    normals[vertex.co.to_tuple(6)] = total.normalized()
        extruded = bmesh.ops.extrude_face_region(mesh, geom=faces, use_keep_orig=False)["geom"]
        wall_material = zone_materials.index(keys[-1])
        for element in extruded:
            if isinstance(element, bmesh.types.BMVert):
                element.co += normals[element.co.to_tuple(6)] * thickness
            elif isinstance(element, bmesh.types.BMFace) and element.material_index not in indices:
                element.material_index = wall_material
    mesh.normal_update()
    mesh.to_mesh(body.data)
    mesh.free()
    vertex_zones = zones_by_vertex()
    body.data.uv_layers.active.name = "UVMap"

    # Detail-bake inputs: the rest position (pose-independent, metres; +Z up,
    # face toward -Y) and each corner's distance to the nearest garment edge.
    rest = body.data.attributes.new("rest", "FLOAT_VECTOR", "POINT")
    for vertex in body.data.vertices:
        rest.data[vertex.index].vector = vertex.co
    edge_vertices = [index for index, keys in enumerate(vertex_zones) if len(keys) > 1]
    edges_tree = KDTree(len(edge_vertices))
    for index in edge_vertices:
        edges_tree.insert(body.data.vertices[index].co, index)
    edges_tree.balance()
    hem = body.data.attributes.new("hem", "FLOAT", "CORNER")
    for loop in body.data.loops:
        hem.data[loop.index].value = edges_tree.find(body.data.vertices[loop.vertex_index].co)[2]
    bpy.context.scene["windfall_rider_knee_z"] = knee_z

    # The head is a separate skinned mesh so the first-person camera can hide
    # it while every other camera keeps it.
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="DESELECT")
    bpy.ops.object.mode_set(mode="OBJECT")
    head_zones = {zone_materials.index("skin"), zone_materials.index("lips")}
    for polygon in body.data.polygons:
        polygon.select = polygon.material_index in head_zones and polygon.center.z > neck_z + 0.02
    bpy.context.tool_settings.mesh_select_mode = (False, False, True)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.separate(type="SELECTED")
    bpy.ops.object.mode_set(mode="OBJECT")
    head = next(obj for obj in bpy.context.selected_objects if obj is not body)
    head.name, head.data.name = "RiderHead", "RiderHeadMesh"
    body.data.name = "RiderBodyMesh"

    # The cranium (the top 13 cm of the head) fits the helmet once posed; the
    # face and jaw must not pull the helmet down.
    crown = max(v.co.z for v in head.data.vertices)
    cranium_indices = [v.index for v in head.data.vertices if v.co.z > crown - 0.13]

    landmarks = {
        side: (Vector(body[f"landmark_joint-{side}-eye"]), Vector(body[f"landmark_joint-{side}-upperlid"]))
        for side in ("l", "r")
    }
    add_brows(head, landmarks, zone_materials.index("hair"))
    hair = build_hair_cap(head, zone_materials.index("hair"))
    eyewear = build_eyewear(head, landmarks, mats["eyewear"])
    skinned = [body, head, hair, eyewear]

    # Stand the skeleton in the rider rig: face +Y, scaled to an adult rider,
    # hips on the authored hip midpoint.
    hip_rest = (head_of("thigh_l") + head_of("thigh_r")) * 0.5
    hip_target = (targets["PoseLeftHip"] + targets["PoseRightHip"]) * 0.5
    skeleton.parent = parent
    skeleton.rotation_euler = (0.0, 0.0, math.pi)
    skeleton.scale = (RIDER_SCALE,) * 3
    skeleton.location = hip_target - Vector((-hip_rest.x, -hip_rest.y, hip_rest.z)) * RIDER_SCALE
    bpy.context.view_layer.update()

    def pose_empty(name: str, location: Vector) -> bpy.types.Object:
        obj = add_empty(name, parent)
        obj.location = location
        return obj

    helpers = []

    def ik(bone_name: str, target: Vector, pole: Vector | None, chain: int) -> None:
        constraint = skeleton.pose.bones[bone_name].constraints.new("IK")
        constraint.target = pose_empty(f"{bone_name}IKTarget", target)
        helpers.append(constraint.target)
        if pole is not None:
            constraint.pole_target = pose_empty(f"{bone_name}IKPole", pole)
            helpers.append(constraint.pole_target)
        constraint.chain_count = chain

    chest = (targets["PoseLeftShoulder"] + targets["PoseRightShoulder"]) * 0.5
    ik("spine_03", chest + Vector((0.0, -0.04, 0.04)), None, 3)
    for side, bone_side in (("Left", "l"), ("Right", "r")):
        hand, elbow = targets[f"Pose{side}Hand"], targets[f"Pose{side}Elbow"]
        foot, knee = targets[f"Pose{side}Foot"], targets[f"Pose{side}Knee"]
        wrist = hand + (elbow - hand).normalized() * 0.08
        ik(f"lowerarm_{bone_side}", wrist, elbow + Vector((0.0, -0.3, -0.2)), 2)
        ik(f"calf_{bone_side}", foot, knee + Vector((0.0, 0.4, 0.0)), 2)

    def joint_in_rig(bone_name: str) -> Vector:
        return parent.matrix_world.inverted() @ (skeleton.matrix_world @ skeleton.pose.bones[bone_name].head)

    # Pick each pole angle by landing the elbow/knee nearest its target.
    for side, bone_side in (("Left", "l"), ("Right", "r")):
        for bone_name, joint in ((f"lowerarm_{bone_side}", "Elbow"), (f"calf_{bone_side}", "Knee")):
            constraint = skeleton.pose.bones[bone_name].constraints["IK"]
            best = None
            for angle in range(-180, 180, 15):
                constraint.pole_angle = math.radians(angle)
                bpy.context.view_layer.update()
                error = (joint_in_rig(bone_name) - targets[f"Pose{side}{joint}"]).length
                if best is None or error < best[0]:
                    best = (error, angle)
            constraint.pole_angle = math.radians(best[1])
    # Power grip on the boom: each knuckle curls by its own angle so the
    # fingers wrap the tube instead of folding flat.
    for pose_bone in skeleton.pose.bones:
        curl = RIDER_GRIP_CURL.get(pose_bone.name[:-2])
        if curl is not None:
            pose_bone.rotation_mode = "XYZ"
            pose_bone.rotation_euler = (math.radians(curl), 0.0, 0.0)
    bpy.context.view_layer.update()

    # Bake the riding pose into the meshes and make it the skeleton's rest.
    for mesh_object in skinned:
        bpy.ops.object.select_all(action="DESELECT")
        bpy.context.view_layer.objects.active = mesh_object
        mesh_object.select_set(True)
        modifier = next(m for m in mesh_object.modifiers if m.type == "ARMATURE")
        bpy.ops.object.modifier_apply(modifier=modifier.name)
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = skeleton
    skeleton.select_set(True)
    bpy.ops.object.mode_set(mode="POSE")
    bpy.ops.pose.armature_apply(selected=False)
    for pose_bone in skeleton.pose.bones:
        for constraint in list(pose_bone.constraints):
            pose_bone.constraints.remove(constraint)
    bpy.ops.object.mode_set(mode="OBJECT")
    for helper in helpers:
        bpy.data.objects.remove(helper, do_unlink=True)
    for mesh_object in skinned:
        modifier = mesh_object.modifiers.new("Armature", "ARMATURE")
        modifier.object = skeleton
    bpy.context.view_layer.update()

    # Helmet: map the old head box onto the posed skull, then follow the head bone.
    head_to_rig = parent.matrix_world.inverted() @ head.matrix_world
    cranium = [head_to_rig @ head.data.vertices[index].co for index in cranium_indices]
    skull_min = Vector([min(v[i] for v in cranium) for i in range(3)])
    skull_max = Vector([max(v[i] for v in cranium) for i in range(3)])
    def crown_anchor(low: Vector, high: Vector) -> Vector:
        return Vector(((low.x + high.x) * 0.5, (low.y + high.y) * 0.5, high.z))

    # The new head has a face below the old cap, so the shell sits higher to
    # clear the brow.
    helmet_lift = Vector((0.0, -0.005, 0.03))

    remap = (
        Matrix.Translation(crown_anchor(skull_min, skull_max) + helmet_lift)
        @ Matrix.Diagonal((
            (skull_max - skull_min).x / (old_max - old_min).x,
            (skull_max - skull_min).y / (old_max - old_min).y,
            (skull_max - skull_min).x / (old_max - old_min).x,
            1.0,
        ))
        @ Matrix.Translation(-crown_anchor(old_min, old_max))
    )
    helmet_world = parent.matrix_world @ remap @ parent.matrix_world.inverted() @ helmet.matrix_world
    helmet.parent = skeleton
    helmet.parent_type = "BONE"
    helmet.parent_bone = "head"
    helmet.matrix_world = helmet_world

    # Segment proxies on the bones, plus the joint anchors the runtime reads.
    rig_inverse = parent.matrix_world.inverted()
    for side, bone_side in (("Left", "l"), ("Right", "r")):
        for segment, bone_prefix in RIDER_SEGMENT_BONES.items():
            bone = skeleton.data.bones[f"{bone_prefix}_{bone_side}"]
            proxy = add_empty(f"Rider{side}{segment}", parent)
            proxy.matrix_world = skeleton.matrix_world @ bone.matrix_local
            proxy["windfall_skeleton_bone"] = bone.name
        # Joint anchors stay on RiderStance's physics table (the targets the
        # skeleton was IK-fitted to); the body model and gameplay are unchanged.
        for joint in ("Foot", "Knee", "Hip", "Shoulder", "Elbow", "Hand"):
            add_empty(f"Pose{side}{joint}", parent).location = targets[f"Pose{side}{joint}"]
    for obj in skinned:
        obj["windfall_texture_atlas"] = "hero_rider"


BOARD_BAKE_SIZE = 2048


def board_graphics_osl() -> str:
    """Plan-view board graphics. Outputs Base (1 = livery, low = ink) and
    Accent (1 = sail-colour graphic). Outline comes from BOARD_PROFILE."""
    ys = ", ".join(f"{row[0]:.4f}" for row in BOARD_PROFILE)
    widths = ", ".join(f"{row[1]:.4f}" for row in BOARD_PROFILE)
    rails = ", ".join(f"{row[3]:.4f}" for row in BOARD_PROFILE)
    count = len(BOARD_PROFILE)
    return f"""
float profile(float y, float values[{count}]) {{
    float ys[{count}] = {{ {ys} }};
    for (int i = 0; i < {count - 1}; i++) {{
        if (y <= ys[i + 1]) {{
            float t = clamp((y - ys[i]) / (ys[i + 1] - ys[i]), 0.0, 1.0);
            t = t * t * (3.0 - 2.0 * t);
            return mix(values[i], values[i + 1], t);
        }}
    }}
    return values[{count - 1}];
}}

float band(float value, float low, float high) {{
    return step(low, value) * (1.0 - step(high, value));
}}

shader board_graphics(output color Graphics = color(1.0, 0.0, 0.0))
{{
    float widths[{count}] = {{ {widths} }};
    float rails[{count}] = {{ {rails} }};
    float x = P[0];
    float y = P[1];
    float hw = max(profile(y, widths), 0.02);
    // Deck/bottom by height against the rail line: independent of winding.
    float above = P[2] - profile(y, rails);
    float edge = hw - abs(x);
    float ax = abs(x);
    float ink = 0.0;
    float accent = 0.0;
    // Artwork stays 3 cm inside the rail, where the plan projection is clean.
    float inside = step(0.03, edge);
    if (above > 0.012) {{
        // Deck: bold nose chevron with an ink trailing stripe, rail
        // pinstripes and a solid accent tail block behind the pads.
        float along = band(y, -1.45, 1.40);
        accent = max(accent, band(edge, 0.035, 0.060) * along);
        float chevron = y - 1.02 + 0.85 * ax;
        accent = max(accent, band(chevron, 0.0, 0.17));
        ink = max(ink, band(chevron, 0.21, 0.26));
        accent = max(accent, 1.0 - step(-1.45, y));
        ink = max(ink, band(y, -1.45, -1.41));
    }} else if (above < -0.012) {{
        // Bottom: diagonal two-tone with an accent split.
        float split = y + 0.55 * x - 0.15;
        ink = max(ink, 1.0 - step(0.0, split));
        accent = max(accent, band(split, 0.0, 0.09));
    }}
    ink *= inside;
    accent *= inside;
    accent *= 1.0 - ink;
    Graphics = color(mix(1.0, 0.14, ink), accent, 0.0);
}}
"""


def bake_board_maps(shell: bpy.types.Object) -> None:
    """Bake deck/bottom graphics, accent mask and contact occlusion for the
    board shell. Pads and hardware occlude it; the rider and rig do not
    because they move relative to the board."""
    import numpy as np

    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.shading_system = True
    scene.render.bake.margin = 16
    if scene.world is None:
        scene.world = bpy.data.worlds.new("BakeWorld")
    scene.world.light_settings.distance = 0.08

    hidden = []
    for obj in scene.objects:
        if obj.type == "MESH" and obj.get("windfall_asset_part") != "board" and obj is not shell and not obj.hide_render:
            obj.hide_render = True
            hidden.append(obj)

    script = bpy.data.texts.new("board_graphics.osl")
    script.write(board_graphics_osl())
    mat = shell.material_slots[0].material
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    output = next(node for node in nodes if node.type == "OUTPUT_MATERIAL")
    principled = nodes.get("Principled BSDF")
    graphics = nodes.new("ShaderNodeScript")
    graphics.mode = "INTERNAL"
    graphics.script = script
    if "Graphics" not in graphics.outputs:
        raise RuntimeError("OSL board graphics shader did not compile; Cycles OSL is required")
    emission = nodes.new("ShaderNodeEmission")
    links.new(graphics.outputs["Graphics"], emission.inputs["Color"])
    target = bpy.data.images.new("BoardBakeTarget", BOARD_BAKE_SIZE, BOARD_BAKE_SIZE, alpha=False, float_buffer=True)
    image_node = nodes.new("ShaderNodeTexImage")
    image_node.image = target
    nodes.active = image_node

    bpy.ops.object.select_all(action="DESELECT")
    shell.select_set(True)
    bpy.context.view_layer.objects.active = shell
    pixel_count = BOARD_BAKE_SIZE * BOARD_BAKE_SIZE * 4

    links.new(emission.outputs["Emission"], output.inputs["Surface"])
    target.generated_color = (1.0, 0.0, 0.0, 1.0)
    scene.cycles.samples = 16
    bpy.ops.object.bake(type="EMIT", use_clear=True, uv_layer="UVMap")
    art = np.empty(pixel_count, dtype=np.float32)
    target.pixels.foreach_get(art)

    links.new(principled.outputs["BSDF"], output.inputs["Surface"])
    target.generated_color = (1.0, 1.0, 1.0, 1.0)
    scene.cycles.samples = 96
    bpy.ops.object.bake(type="AO", use_clear=True, uv_layer="UVMap")
    occlusion = np.empty(pixel_count, dtype=np.float32)
    target.pixels.foreach_get(occlusion)

    basecolor = np.ones(pixel_count, dtype=np.float32)
    for channel in range(3):
        basecolor[channel::4] = art[0::4]
    customization = np.zeros(pixel_count, dtype=np.float32)
    customization[0::4] = art[1::4]
    customization[3::4] = 1.0
    orm = np.ones(pixel_count, dtype=np.float32)
    orm[0::4] = occlusion[0::4]
    RIDER_BAKE_DIR.mkdir(parents=True, exist_ok=True)
    for name, data, space in (
        ("hero_board_basecolor.png", basecolor, "sRGB"),
        ("hero_board_customization.png", customization, "Non-Color"),
        ("hero_board_orm.png", orm, "Non-Color"),
    ):
        image = bpy.data.images.new(name, BOARD_BAKE_SIZE, BOARD_BAKE_SIZE, alpha=False)
        image.colorspace_settings.name = space
        image.pixels.foreach_set(data)
        image.filepath_raw = str(RIDER_BAKE_DIR / name)
        image.file_format = "PNG"
        image.save()
        bpy.data.images.remove(image)

    for node in (graphics, emission, image_node):
        nodes.remove(node)
    bpy.data.images.remove(target)
    bpy.data.texts.remove(script)
    for obj in hidden:
        obj.hide_render = False
    shell.select_set(False)


def bake_rider_maps(rider_objects: list[bpy.types.Object]) -> None:
    """Bake shared rider detail maps into the packed UVMap atlas.

    Writes a tangent-space OpenGL normal map and an ORM map whose R channel is
    short-range local ambient occlusion. G and B stay white so the runtime
    material roughness and metallic values pass through unchanged. Colour is
    deliberately not baked: garment colours stay material-driven for Rider Lab
    and all three art styles.
    """
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.shading_system = True
    scene.render.bake.margin = 12
    if scene.world is None:
        scene.world = bpy.data.worlds.new("BakeWorld")

    hidden = []
    for obj in scene.objects:
        if obj.type == "MESH" and obj not in rider_objects and not obj.hide_render:
            obj.hide_render = True
            hidden.append(obj)

    script = bpy.data.texts.new("rider_detail.osl")
    script.write(RIDER_DETAIL_OSL)
    materials = {slot.material for obj in rider_objects for slot in obj.material_slots if slot.material}
    added: list[tuple[bpy.types.Material, list]] = []
    target = bpy.data.images.new("RiderBakeTarget", RIDER_BAKE_SIZE, RIDER_BAKE_SIZE, alpha=False, float_buffer=True)
    target.generated_color = (0.5, 0.5, 0.5, 1.0)
    target.colorspace_settings.name = "Non-Color"
    for mat in materials:
        nodes = mat.node_tree.nodes
        links = mat.node_tree.links
        principled = nodes.get("Principled BSDF")
        detail = nodes.new("ShaderNodeScript")
        detail.mode = "INTERNAL"
        detail.script = script
        if "Fabric" not in detail.inputs:
            raise RuntimeError("OSL rider detail shader did not compile; Cycles OSL is required")
        detail.inputs["Fabric"].default_value = float(RIDER_FABRICS.get(mat.name, 0))
        # Cycles exports mesh attributes only when a node requests them.
        detail.inputs["KneeZ"].default_value = float(scene.get("windfall_rider_knee_z", 0.45))
        extra = []
        for attribute in ("Hem", "Rest"):
            reader = nodes.new("ShaderNodeAttribute")
            reader.attribute_name = attribute.lower()
            links.new(reader.outputs["Vector" if attribute == "Rest" else "Fac"], detail.inputs[attribute])
            extra.append(reader)
        # Encode height into [0, 1] for an emission bake: h * 0.2 + 0.5.
        encode = nodes.new("ShaderNodeMath")
        encode.operation = "MULTIPLY_ADD"
        encode.inputs[1].default_value = 0.2
        encode.inputs[2].default_value = 0.5
        links.new(detail.outputs["Height"], encode.inputs[0])
        height_emission = nodes.new("ShaderNodeEmission")
        links.new(encode.outputs["Value"], height_emission.inputs["Color"])
        # Self-only occlusion: independent of pose and of the removable helmet.
        occlusion = nodes.new("ShaderNodeAmbientOcclusion")
        occlusion.only_local = True
        occlusion.samples = 16
        occlusion.inputs["Distance"].default_value = 0.05
        emission = nodes.new("ShaderNodeEmission")
        links.new(occlusion.outputs["AO"], emission.inputs["Color"])
        output = next(node for node in nodes if node.type == "OUTPUT_MATERIAL")
        image_node = nodes.new("ShaderNodeTexImage")
        image_node.image = target
        nodes.active = image_node
        added.append((mat, [detail, encode, height_emission, occlusion, emission, image_node, *extra], (principled, height_emission, emission, output)))

    bpy.ops.object.select_all(action="DESELECT")
    for obj in rider_objects:
        obj.select_set(True)
        obj.data.uv_layers.active = obj.data.uv_layers["UVMap"]
    bpy.context.view_layer.objects.active = rider_objects[0]

    import numpy as np

    RIDER_BAKE_DIR.mkdir(parents=True, exist_ok=True)
    pixel_count = RIDER_BAKE_SIZE * RIDER_BAKE_SIZE * 4

    for mat, _, (_, height_emission, _, output) in added:
        mat.node_tree.links.new(height_emission.outputs["Emission"], output.inputs["Surface"])
    scene.cycles.samples = 4
    bpy.ops.object.bake(type="EMIT", use_clear=True, uv_layer="UVMap")
    encoded = np.empty(pixel_count, dtype=np.float32)
    target.pixels.foreach_get(encoded)
    height = (encoded[0::4].reshape(RIDER_BAKE_SIZE, RIDER_BAKE_SIZE) - 0.5) / 0.2 * RIDER_RELIEF_M
    # Pixel size in metres from the packed atlas density (area ratio).
    surface_area = 0.0
    uv_area = 0.0
    for obj in rider_objects:
        uv = obj.data.uv_layers["UVMap"].data
        for polygon in obj.data.polygons:
            surface_area += polygon.area
            corners = [uv[index].uv for index in polygon.loop_indices]
            uv_area += abs(sum(a.x * b.y - b.x * a.y for a, b in zip(corners, corners[1:] + corners[:1]))) * 0.5
    pixel_m = math.sqrt(surface_area / max(uv_area, 1.0e-9)) / RIDER_BAKE_SIZE
    # Image rows run bottom-to-top (+V), so this is the OpenGL (+Y) convention.
    slope_u = (np.roll(height, -1, axis=1) - np.roll(height, 1, axis=1)) / (2.0 * pixel_m)
    slope_v = (np.roll(height, -1, axis=0) - np.roll(height, 1, axis=0)) / (2.0 * pixel_m)
    slope_u = np.clip(slope_u, -2.0, 2.0)
    slope_v = np.clip(slope_v, -2.0, 2.0)
    length = np.sqrt(slope_u * slope_u + slope_v * slope_v + 1.0)
    normal = np.ones(pixel_count, dtype=np.float32)
    normal[0::4] = (-slope_u / length * 0.5 + 0.5).ravel()
    normal[1::4] = (-slope_v / length * 0.5 + 0.5).ravel()
    normal[2::4] = (1.0 / length * 0.5 + 0.5).ravel()

    for mat, _, (_, _, emission, output) in added:
        mat.node_tree.links.new(emission.outputs["Emission"], output.inputs["Surface"])
    scene.cycles.samples = 64
    target.generated_color = (1.0, 1.0, 1.0, 1.0)
    bpy.ops.object.bake(type="EMIT", use_clear=True, uv_layer="UVMap")
    occlusion = np.empty(pixel_count, dtype=np.float32)
    target.pixels.foreach_get(occlusion)

    orm = np.ones(pixel_count, dtype=np.float32)
    orm[0::4] = occlusion[0::4]
    for name, data in (("hero_rider_normal.png", normal), ("hero_rider_orm.png", orm)):
        image = bpy.data.images.new(name, RIDER_BAKE_SIZE, RIDER_BAKE_SIZE, alpha=False)
        image.colorspace_settings.name = "Non-Color"
        image.pixels.foreach_set(data)
        image.filepath_raw = str(RIDER_BAKE_DIR / name)
        image.file_format = "PNG"
        image.save()
        bpy.data.images.remove(image)

    for mat, nodes, (principled, _, _, output) in added:
        for node in nodes:
            mat.node_tree.nodes.remove(node)
        mat.node_tree.links.new(principled.outputs["BSDF"], output.inputs["Surface"])
    bpy.data.images.remove(target)
    bpy.data.texts.remove(script)
    for obj in hidden:
        obj.hide_render = False
    # The bake-only semantic data is not part of the runtime asset.
    for obj in rider_objects:
        mesh = obj.data
        if "Loft" in mesh.uv_layers:
            mesh.uv_layers.remove(mesh.uv_layers["Loft"])
        for name in ("hem", "circ", "fold", "panels", "rest"):
            if name in mesh.attributes:
                mesh.attributes.remove(mesh.attributes[name])
    bpy.ops.object.select_all(action="DESELECT")


def mesh_triangle_count(asset_part: str | None = None) -> int:
    depsgraph = bpy.context.evaluated_depsgraph_get()
    total = 0
    for obj in bpy.context.scene.objects:
        if obj.type != "MESH":
            continue
        if asset_part is not None and obj.get("windfall_asset_part") != asset_part:
            continue
        evaluated = obj.evaluated_get(depsgraph)
        mesh = evaluated.to_mesh()
        mesh.calc_loop_triangles()
        total += len(mesh.loop_triangles)
        evaluated.to_mesh_clear()
    return total


def mesh_bounds(object_names: set[str]) -> dict[str, list[float]]:
    depsgraph = bpy.context.evaluated_depsgraph_get()
    minimum = Vector((math.inf, math.inf, math.inf))
    maximum = Vector((-math.inf, -math.inf, -math.inf))
    for obj in bpy.context.scene.objects:
        if obj.type != "MESH" or obj.name not in object_names:
            continue
        evaluated = obj.evaluated_get(depsgraph)
        mesh = evaluated.to_mesh()
        for vertex in mesh.vertices:
            point = evaluated.matrix_world @ vertex.co
            minimum.x = min(minimum.x, point.x)
            minimum.y = min(minimum.y, point.y)
            minimum.z = min(minimum.z, point.z)
            maximum.x = max(maximum.x, point.x)
            maximum.y = max(maximum.y, point.y)
            maximum.z = max(maximum.z, point.z)
        evaluated.to_mesh_clear()
    dimensions = maximum - minimum
    return {
        "min": [round(value, 4) for value in minimum],
        "max": [round(value, 4) for value in maximum],
        "dimensions": [round(value, 4) for value in dimensions],
    }


def uv_coverage() -> dict[str, object]:
    meshes = sorted(
        (obj for obj in bpy.context.scene.objects if obj.type == "MESH"),
        key=lambda obj: obj.name,
    )
    with_uv = 0
    finite = 0
    nonzero_area = 0
    total_area = 0.0
    atlas_counts: dict[str, int] = {}
    for obj in meshes:
        atlas = str(obj.get("windfall_texture_atlas", ""))
        atlas_counts[atlas] = atlas_counts.get(atlas, 0) + 1
        layer = obj.data.uv_layers.get("UVMap")
        if layer is None or len(layer.data) != len(obj.data.loops):
            continue
        with_uv += 1
        coordinates = [tuple(layer.data[index].uv) for index in range(len(layer.data))]
        if all(math.isfinite(value) for uv in coordinates for value in uv):
            finite += 1
        area = 0.0
        for polygon in obj.data.polygons:
            loops = list(polygon.loop_indices)
            for index in range(1, len(loops) - 1):
                a = layer.data[loops[0]].uv
                b = layer.data[loops[index]].uv
                c = layer.data[loops[index + 1]].uv
                area += abs((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) * 0.5
        total_area += area
        if area > 1.0e-10:
            nonzero_area += 1
    return {
        "mesh_count": len(meshes),
        "meshes_with_uv0": with_uv,
        "meshes_with_finite_uv0": finite,
        "meshes_with_nonzero_uv_area": nonzero_area,
        "total_uv_area": round(total_area, 6),
        "uv_layer": "UVMap",
        "atlas_mesh_counts": dict(sorted(atlas_counts.items())),
        "tangent_basis": "MikkTSpace-compatible UV0",
    }


def build_manifest(triangle_count: int, board_triangle_count: int) -> dict[str, object]:
    mesh_objects = sorted(obj.name for obj in bpy.context.scene.objects if obj.type == "MESH")
    board_mesh_objects = sorted(
        obj.name
        for obj in bpy.context.scene.objects
        if obj.type == "MESH" and obj.get("windfall_asset_part") == "board"
    )
    materials = sorted(mat.name for mat in bpy.data.materials)
    return {
        "asset": "windsurfer_hero",
        "asset_contract_version": 2,
        "units": "meters",
        "godot_up_axis": "+Y",
        "godot_forward_axis": "-Z",
        "origin": "board center at waterline",
        "authoring_blender_version": bpy.app.version_string,
        "mesh_objects": mesh_objects,
        "board_mesh_objects": board_mesh_objects,
        "board_detail_features": BOARD_DETAIL_FEATURES,
        "board_triangle_count": board_triangle_count,
        "board_shell_bounds_blender_xyz_m": mesh_bounds({"Board"}),
        "board_planform_bounds_blender_xy_m": {
            key: values[:2]
            for key, values in mesh_bounds(set(board_mesh_objects)).items()
            if key in ("min", "max")
        },
        "materials": materials,
        "texture_manifest": TEXTURE_MANIFEST_PATH,
        "texture_manifest_schema": 1,
        "uv_coverage": uv_coverage(),
        "triangle_count": triangle_count,
        "triangle_budget": HERO_TRIANGLE_BUDGET,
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
        "board": material(
            "BoardShell",
            (0.91, 0.95, 0.91, 1.0),
            0.20,
            coat_weight=0.52,
            coat_roughness=0.10,
        ),
        "deck": material("BoardDeckGrip", (0.055, 0.12, 0.16, 1.0), 0.84),
        "deck_groove": material("BoardDeckGroove", (0.018, 0.042, 0.055, 1.0), 0.91),
        "fin": material(
            "BoardFinCarbon",
            (0.018, 0.025, 0.032, 1.0),
            0.25,
            coat_weight=0.30,
            coat_roughness=0.16,
        ),
        "handle": material("BoardHandleGrip", (0.025, 0.032, 0.038, 1.0), 0.90),
        "accent": material(
            "BoardRailAccentPaint",
            (0.98, 0.20, 0.035, 1.0),
            0.24,
            coat_weight=0.38,
            coat_roughness=0.12,
        ),
        "hardware": material("BoardHardwareAnodized", (0.12, 0.16, 0.19, 1.0), 0.27, 0.82),
        "hardware_dark": material("BoardHardwareDark", (0.025, 0.032, 0.040, 1.0), 0.34, 0.66),
        "joint": material("BoardMastJointRubber", (0.035, 0.045, 0.048, 1.0), 0.93),
        "recess": material("BoardRecess", (0.012, 0.022, 0.026, 1.0), 0.88),
        "decal": material(
            "BoardDecalVinyl",
            (0.04, 0.42, 0.56, 1.0),
            0.32,
            coat_weight=0.20,
            coat_roughness=0.18,
        ),
        "carbon": material("SailMastCarbon", (0.025, 0.03, 0.04, 1.0), 0.24, 0.55),
        "boom": material("SailBoomAlloy", (0.12, 0.14, 0.17, 1.0), 0.30, 0.48),
        "grip": material("SailBoomGrip", (0.025, 0.035, 0.04, 1.0), 0.88),
        "sail_orange": material("SailPanelOrange", (1.0, 0.22, 0.055, 0.88), 0.40, transmission=0.03),
        "sail_coral": material("SailPanelCoral", (0.95, 0.055, 0.15, 0.86), 0.42, transmission=0.04),
        "sail_window": material("SailWindow", (0.12, 0.58, 0.76, 0.45), 0.18, transmission=0.15),
        "sail_edge": material("SailPanelFrame", (0.04, 0.055, 0.075, 1.0), 0.43),
        "wetsuit": material("RiderWetsuit", (0.025, 0.065, 0.105, 1.0), 0.64),
        "vest": material("RiderImpactVest", (0.05, 0.28, 0.42, 1.0), 0.58),
        "rash_accent": material("RiderRashAccent", (0.92, 0.94, 0.90, 1.0), 0.52),
        "shorts": material("RiderBoardShorts", (0.07, 0.36, 0.52, 1.0), 0.62),
        "harness": material("RiderHarness", (0.030, 0.034, 0.040, 1.0), 0.48),
        "glove": material("RiderGlove", (0.030, 0.040, 0.050, 1.0), 0.70),
        "bootie": material("RiderBootie", (0.030, 0.040, 0.050, 1.0), 0.66),
        "sole": material("RiderBootieSole", (0.12, 0.13, 0.14, 1.0), 0.82),
        "eyewear": material("RiderEyewear", (0.010, 0.014, 0.020, 1.0), 0.08, 0.35),
        "hair": material("RiderHair", (0.070, 0.042, 0.028, 1.0), 0.72),
        "skin": material("RiderSkin", (0.50, 0.24, 0.13, 1.0), 0.68),
        "lips": material("RiderLips", (0.42, 0.16, 0.13, 1.0), 0.55),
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
    if RIDER_BASE_PATH.exists():
        build_skinned_rider(rider_rig, mats)
    rider_objects = [obj for obj in rider_rig.children_recursive if obj.type == "MESH"]
    pack_rider_uvs(rider_objects)
    bake_rider_maps(rider_objects)
    bake_board_maps(bpy.data.objects["Board"])

    triangle_count = mesh_triangle_count()
    board_triangle_count = mesh_triangle_count("board")
    if triangle_count > HERO_TRIANGLE_BUDGET:
        raise RuntimeError(f"Hero triangle budget exceeded: {triangle_count} > {HERO_TRIANGLE_BUDGET}")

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

    manifest = build_manifest(triangle_count, board_triangle_count)
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    print(json.dumps(manifest, indent=2, sort_keys=True))
    print(f"Saved {BLEND_PATH}")
    print(f"Exported {GLB_PATH}")


if __name__ == "__main__":
    main()
