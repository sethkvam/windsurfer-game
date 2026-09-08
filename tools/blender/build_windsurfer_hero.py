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
    "padded neoprene foot straps with metal attachment hardware",
    "swept carbon foil fin with reinforced fin box",
    "carry-handle recess, pressure vent, and deck graphics",
]

TEXTURE_MANIFEST_PATH = "godot/assets/textures/models/model_texture_manifest.json"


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


def padded_strap(
    name: str,
    center_x: float,
    mat: bpy.types.Material,
    pad_mat: bpy.types.Material,
    parent: bpy.types.Object,
) -> bpy.types.Object:
    path: list[Vector] = []
    steps = 11
    for index in range(steps):
        t = index / (steps - 1)
        x = center_x + (t - 0.5) * 0.24
        y = -0.53 + 0.012 * math.cos((t - 0.5) * math.pi)
        deck = board_deck_z(x, y)
        arch = math.sin(math.pi * t) ** 0.72
        path.append(Vector((x, y, deck + 0.035 + arch * 0.160)))

    ring_points = 12
    vertices: list[tuple[float, float, float]] = []
    for index, centre in enumerate(path):
        previous = path[max(0, index - 1)]
        following = path[min(len(path) - 1, index + 1)]
        tangent = (following - previous).normalized()
        normal = Vector((-tangent.z, 0.0, tangent.x)).normalized()
        for ring in range(ring_points):
            angle = 2.0 * math.pi * ring / ring_points
            vertex = centre + Vector((0.0, 0.052, 0.0)) * math.cos(angle) + normal * 0.021 * math.sin(angle)
            vertices.append(tuple(vertex))

    faces: list[tuple[int, ...]] = []
    material_indices: list[int] = []
    for section in range(steps - 1):
        for ring in range(ring_points):
            following = (ring + 1) % ring_points
            a = section * ring_points + ring
            b = section * ring_points + following
            c = (section + 1) * ring_points + following
            d = (section + 1) * ring_points + ring
            faces.append((a, b, c, d))
            mid_angle = 2.0 * math.pi * (ring + 0.5) / ring_points
            material_indices.append(1 if math.sin(mid_angle) > 0.25 else 0)
    faces.append(tuple(range(ring_points - 1, -1, -1)))
    material_indices.append(0)
    final = (steps - 1) * ring_points
    faces.append(tuple(final + ring for ring in range(ring_points)))
    material_indices.append(0)
    return custom_mesh(
        name,
        vertices,
        faces,
        [mat, pad_mat],
        parent,
        material_indices=material_indices,
        smooth=True,
    )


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
    custom_mesh("Board", vertices, faces, [mats["board"]], parent)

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

    for side, x in (("Port", -0.21), ("Starboard", 0.21)):
        padded_strap(f"BoardFootStrap{side}", x, mats["strap"], mats["strap_pad"], parent)
        for mount_name, mount_x in (("Inboard", x + 0.12), ("Outboard", x - 0.12)):
            rounded_deck_prism(
                f"BoardFootStrapMount{side}{mount_name}",
                (mount_x, -0.53),
                0.065,
                0.085,
                0.012,
                0.018,
                mats["hardware"],
                parent,
                base_offset=0.022,
            )
            screw_deck = board_deck_z(mount_x, -0.53)
            cylinder_between(
                f"BoardFootStrapScrew{side}{mount_name}",
                (mount_x, -0.53, screw_deck + 0.032),
                (mount_x, -0.53, screw_deck + 0.043),
                0.014,
                mats["hardware_dark"],
                parent,
                vertices=16,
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
        mats["strap"],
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

    deck_surface_patch(
        "BoardNoseDecalPort",
        [(-0.32, 0.91), (-0.10, 1.29), (-0.16, 1.33), (-0.39, 0.98)],
        mats["decal"],
        parent,
    )
    deck_surface_patch(
        "BoardNoseDecalStarboard",
        [(0.32, 0.91), (0.39, 0.98), (0.16, 1.33), (0.10, 1.29)],
        mats["decal"],
        parent,
    )
    deck_surface_patch(
        "BoardModelMark",
        [(-0.105, 0.90), (0.105, 0.90), (0.075, 1.02), (-0.075, 1.02)],
        mats["accent"],
        parent,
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


def build_rider(parent: bpy.types.Object, mats: dict[str, bpy.types.Material]) -> None:
    # Athletic counter-lean: feet on the aft straps, hips low, shoulders away
    # from the mast, hands reaching forward to the boom.
    # Feet are staggered fore/aft for a windsurfing stance.  Blender +Y maps
    # to Godot -Z, so the two authored contacts become Godot z ~= 0.32/.78.
    left_foot = Vector((-0.20, -0.32, 0.19))
    right_foot = Vector((0.20, -0.78, 0.19))
    # Keep both leg chains at the same authored length while retaining a
    # readable, symmetric bent stance around the unchanged hips.
    left_knee = Vector((-0.28, -0.46, 0.52))
    right_knee = Vector((0.28, -0.64, 0.52))
    left_hip = Vector((-0.12, -0.55, 0.91))
    right_hip = Vector((0.12, -0.55, 0.91))
    chest = Vector((0.0, -0.65, 1.44))

    for name, start, end in (
        ("RiderLeftShin", left_foot, left_knee),
        ("RiderRightShin", right_foot, right_knee),
        ("RiderLeftThigh", left_knee, left_hip),
        ("RiderRightThigh", right_knee, right_hip),
    ):
        cylinder_between(name, start, end, 0.075, mats["wetsuit"], parent, end_radius=0.095)

    cylinder_between(
        "RiderTorso",
        (0.0, -0.55, 0.90),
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
        (0.0, -0.67, 1.62),
        0.072,
        mats["skin"],
        parent,
        vertices=10,
    )
    uv_ellipsoid(
        "RiderHead",
        (0.0, -0.67, 1.77),
        (0.145, 0.13, 0.18),
        mats["skin"],
        parent,
        segments=18,
        rings=10,
    )
    # Low, bright helmet improves player-direction recognition at gameplay scale.
    helmet = uv_ellipsoid(
        "RiderHelmet",
        (0.0, -0.675, 1.83),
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
    # Match arm segment lengths so runtime IK does not visually stretch one
    # side while both hands follow the alternating boom targets.
    left_elbow = Vector((-0.30, -0.54, 1.18))
    right_elbow = Vector((0.30, -0.54, 1.18))
    left_hand = Vector((-0.22, -0.18, 1.44))
    right_hand = Vector((0.22, -0.18, 1.44))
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

    # Visible ankle-centered boots make planted contacts readable at gameplay
    # scale.  The centre sits 2 cm below the ankle anchor; the sole therefore
    # rests just above the deck while preserving Pose*Foot as the IK contact.
    for side, foot in (("Left", left_foot), ("Right", right_foot)):
        uv_ellipsoid(
            f"Rider{side}Foot",
            tuple(foot + Vector((0.0, 0.0, -0.02))),
            (0.09, 0.16, 0.07),
            mats["wetsuit"],
            parent,
            segments=12,
            rings=6,
        )

    # Explicit joint anchors keep procedural posing independent of mesh bounds.
    for side in ("Left", "Right"):
        points = (left_foot, left_knee, left_hip, left_shoulder, left_elbow, left_hand) if side == "Left" else (right_foot, right_knee, right_hip, right_shoulder, right_elbow, right_hand)
        for joint, point in zip(("Foot", "Knee", "Hip", "Shoulder", "Elbow", "Hand"), points):
            anchor = add_empty(f"Pose{side}{joint}", parent)
            anchor.location = point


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
        "strap": material("BoardFootStrap", (0.025, 0.032, 0.038, 1.0), 0.90),
        "strap_pad": material("BoardFootStrapPad", (0.075, 0.10, 0.115, 1.0), 0.82),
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
    board_triangle_count = mesh_triangle_count("board")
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

    manifest = build_manifest(triangle_count, board_triangle_count)
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n")
    print(json.dumps(manifest, indent=2, sort_keys=True))
    print(f"Saved {BLEND_PATH}")
    print(f"Exported {GLB_PATH}")


if __name__ == "__main__":
    main()
