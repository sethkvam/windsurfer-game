#!/usr/bin/env python3
"""Build Windfall's Blender-authored landmark and course prop kit.

Run with Blender, not the system Python:

    /Applications/Blender.app/Contents/MacOS/Blender --background \
      --python tools/blender/build_course_kit.py

Pass ``-- --inspect`` to import and inspect the generated GLBs without
rebuilding them. The script uses no external assets or network access.
"""

from __future__ import annotations

import hashlib
import json
import math
import sys
from pathlib import Path
from typing import Iterable

import bpy
from mathutils import Vector


REPO_ROOT = Path(__file__).resolve().parents[2]
MODEL_DIR = REPO_ROOT / "godot" / "assets" / "models"
BLEND_DIR = REPO_ROOT / "tools" / "blender" / "source"
BLEND_PATH = BLEND_DIR / "course_kit.blend"
MANIFEST_PATH = MODEL_DIR / "course_kit_manifest.json"

ASSETS = {
    "WindwardBeacon": MODEL_DIR / "windward_beacon.glb",
    "CourseGate": MODEL_DIR / "course_gate.glb",
    "CourseBuoy": MODEL_DIR / "course_buoy.glb",
    "ReefRock": MODEL_DIR / "reef_rock.glb",
}
TEXTURE_MANIFEST_PATH = "godot/assets/textures/models/model_texture_manifest.json"


def _texture_atlas_for_object(name: str) -> str:
    return "reef" if name.startswith("Rock") else "course_trim"


def _assign_uv_map(obj: bpy.types.Object) -> None:
    """Create stable UV0 using a dominant-axis projection per polygon."""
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
    obj["windfall_texture_atlas"] = _texture_atlas_for_object(obj.name)


def _clean_scene() -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    for collection in list(bpy.data.collections):
        bpy.data.collections.remove(collection)
    for data_blocks in (bpy.data.meshes, bpy.data.materials, bpy.data.cameras, bpy.data.lights):
        for data_block in list(data_blocks):
            data_blocks.remove(data_block)


def _material(
    name: str,
    color: tuple[float, float, float, float],
    *,
    roughness: float,
    metallic: float = 0.0,
    emission: tuple[float, float, float, float] | None = None,
    emission_strength: float = 0.0,
    transmission: float = 0.0,
) -> bpy.types.Material:
    material = bpy.data.materials.new(name=name)
    material.use_nodes = True
    material.diffuse_color = color
    material.metallic = metallic
    material.roughness = roughness
    nodes = material.node_tree.nodes
    principled = next(node for node in nodes if node.type == "BSDF_PRINCIPLED")
    principled.inputs["Base Color"].default_value = color
    principled.inputs["Metallic"].default_value = metallic
    principled.inputs["Roughness"].default_value = roughness
    if "Transmission Weight" in principled.inputs:
        principled.inputs["Transmission Weight"].default_value = transmission
    if emission is not None:
        emission_input = "Emission Color" if "Emission Color" in principled.inputs else "Emission"
        principled.inputs[emission_input].default_value = emission
        principled.inputs["Emission Strength"].default_value = emission_strength
    return material


def _materials() -> dict[str, bpy.types.Material]:
    return {
        "ivory": _material("BeaconIvory", (0.82, 0.78, 0.63, 1.0), roughness=0.62),
        "coral": _material("CourseCoral", (0.78, 0.10, 0.055, 1.0), roughness=0.44),
        "gold": _material("CourseGold", (0.94, 0.59, 0.08, 1.0), roughness=0.38, metallic=0.08),
        "navy": _material("NauticalNavy", (0.025, 0.08, 0.12, 1.0), roughness=0.35, metallic=0.18),
        "glass": _material(
            "BeaconLensGlass",
            (0.96, 0.54, 0.12, 1.0),
            roughness=0.12,
            metallic=0.05,
            emission=(1.0, 0.28, 0.035, 1.0),
            emission_strength=2.2,
            transmission=0.18,
        ),
        "rock": _material("RockBasalt", (0.15, 0.22, 0.22, 1.0), roughness=0.94),
        "lichen": _material("RockLichen", (0.30, 0.42, 0.28, 1.0), roughness=0.98),
    }


def _new_asset(name: str) -> tuple[bpy.types.Collection, bpy.types.Object]:
    collection = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(collection)
    root = bpy.data.objects.new(name, None)
    root.empty_display_type = "PLAIN_AXES"
    root.empty_display_size = 0.7
    collection.objects.link(root)
    return collection, root


def _move_to_collection(obj: bpy.types.Object, collection: bpy.types.Collection) -> None:
    for existing in list(obj.users_collection):
        existing.objects.unlink(obj)
    collection.objects.link(obj)


def _finish(
    obj: bpy.types.Object,
    *,
    name: str,
    collection: bpy.types.Collection,
    root: bpy.types.Object,
    material: bpy.types.Material,
    apply_scale: bool = True,
) -> bpy.types.Object:
    obj.name = name
    obj.data.name = f"{name}Mesh"
    _move_to_collection(obj, collection)
    obj.parent = root
    obj.data.materials.append(material)
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=apply_scale)
    _assign_uv_map(obj)
    obj.select_set(False)
    return obj


def _cylinder(
    *,
    name: str,
    collection: bpy.types.Collection,
    root: bpy.types.Object,
    material: bpy.types.Material,
    radius: float,
    depth: float,
    z: float,
    vertices: int = 16,
) -> bpy.types.Object:
    bpy.ops.mesh.primitive_cylinder_add(vertices=vertices, radius=radius, depth=depth, location=(0.0, 0.0, z))
    return _finish(
        bpy.context.object,
        name=name,
        collection=collection,
        root=root,
        material=material,
    )


def _cone(
    *,
    name: str,
    collection: bpy.types.Collection,
    root: bpy.types.Object,
    material: bpy.types.Material,
    radius1: float,
    radius2: float,
    depth: float,
    z: float,
    vertices: int = 16,
    location_x: float = 0.0,
) -> bpy.types.Object:
    bpy.ops.mesh.primitive_cone_add(
        vertices=vertices,
        radius1=radius1,
        radius2=radius2,
        depth=depth,
        location=(location_x, 0.0, z),
    )
    return _finish(
        bpy.context.object,
        name=name,
        collection=collection,
        root=root,
        material=material,
    )


def _box(
    *,
    name: str,
    collection: bpy.types.Collection,
    root: bpy.types.Object,
    material: bpy.types.Material,
    size: tuple[float, float, float],
    location: tuple[float, float, float],
) -> bpy.types.Object:
    bpy.ops.mesh.primitive_cube_add(location=location)
    obj = bpy.context.object
    obj.scale = (size[0] * 0.5, size[1] * 0.5, size[2] * 0.5)
    return _finish(obj, name=name, collection=collection, root=root, material=material)


def _torus(
    *,
    name: str,
    collection: bpy.types.Collection,
    root: bpy.types.Object,
    material: bpy.types.Material,
    major_radius: float,
    minor_radius: float,
    z: float,
    location_x: float = 0.0,
    major_segments: int = 16,
    minor_segments: int = 6,
) -> bpy.types.Object:
    bpy.ops.mesh.primitive_torus_add(
        align="WORLD",
        major_segments=major_segments,
        minor_segments=minor_segments,
        location=(location_x, 0.0, z),
        major_radius=major_radius,
        minor_radius=minor_radius,
    )
    return _finish(
        bpy.context.object,
        name=name,
        collection=collection,
        root=root,
        material=material,
    )


def _wedge(
    *,
    name: str,
    collection: bpy.types.Collection,
    root: bpy.types.Object,
    material: bpy.types.Material,
    points: tuple[tuple[float, float], tuple[float, float], tuple[float, float]],
    thickness: float,
) -> bpy.types.Object:
    half = thickness * 0.5
    vertices = [(x, -half, z) for x, z in points] + [(x, half, z) for x, z in points]
    faces = [
        (0, 2, 1),
        (3, 4, 5),
        (0, 1, 4, 3),
        (1, 2, 5, 4),
        (2, 0, 3, 5),
    ]
    mesh = bpy.data.meshes.new(f"{name}Mesh")
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name, mesh)
    collection.objects.link(obj)
    obj.parent = root
    obj.data.materials.append(material)
    _assign_uv_map(obj)
    return obj


def _build_beacon(materials: dict[str, bpy.types.Material]) -> None:
    collection, root = _new_asset("WindwardBeacon")
    _cylinder(
        name="BeaconFoundation",
        collection=collection,
        root=root,
        material=materials["navy"],
        radius=2.1,
        depth=0.55,
        z=0.275,
        vertices=20,
    )
    _cylinder(
        name="BeaconFoundationStep",
        collection=collection,
        root=root,
        material=materials["gold"],
        radius=1.82,
        depth=0.22,
        z=0.66,
        vertices=20,
    )

    tower_bottom = 0.77
    tower_top = 10.85
    band_height = (tower_top - tower_bottom) / 5.0
    for index in range(5):
        z0 = tower_bottom + band_height * index
        z1 = z0 + band_height
        radius0 = 1.62 + (1.08 - 1.62) * ((z0 - tower_bottom) / (tower_top - tower_bottom))
        radius1 = 1.62 + (1.08 - 1.62) * ((z1 - tower_bottom) / (tower_top - tower_bottom))
        _cone(
            name=f"BeaconTowerBand{index + 1:02d}",
            collection=collection,
            root=root,
            material=materials["ivory"] if index % 2 == 0 else materials["coral"],
            radius1=radius0,
            radius2=radius1,
            depth=band_height + 0.012,
            z=(z0 + z1) * 0.5,
            vertices=20,
        )

    _cylinder(
        name="BeaconGalleryDeck",
        collection=collection,
        root=root,
        material=materials["navy"],
        radius=1.72,
        depth=0.28,
        z=11.02,
        vertices=20,
    )
    _torus(
        name="BeaconGalleryRail",
        collection=collection,
        root=root,
        material=materials["gold"],
        major_radius=1.48,
        minor_radius=0.055,
        z=11.82,
        major_segments=20,
        minor_segments=5,
    )
    for index in range(10):
        angle = math.tau * index / 10.0
        bpy.ops.mesh.primitive_cylinder_add(
            vertices=8,
            radius=0.045,
            depth=0.78,
            location=(math.cos(angle) * 1.48, math.sin(angle) * 1.48, 11.43),
        )
        _finish(
            bpy.context.object,
            name=f"BeaconGalleryPost{index + 1:02d}",
            collection=collection,
            root=root,
            material=materials["gold"],
        )

    _cylinder(
        name="BeaconLensRoom",
        collection=collection,
        root=root,
        material=materials["glass"],
        radius=0.92,
        depth=1.38,
        z=11.88,
        vertices=16,
    )
    for index in range(8):
        angle = math.tau * index / 8.0
        bpy.ops.mesh.primitive_cylinder_add(
            vertices=8,
            radius=0.045,
            depth=1.42,
            location=(math.cos(angle) * 0.91, math.sin(angle) * 0.91, 11.88),
        )
        _finish(
            bpy.context.object,
            name=f"BeaconLensFrame{index + 1:02d}",
            collection=collection,
            root=root,
            material=materials["navy"],
        )
    _cone(
        name="BeaconRoof",
        collection=collection,
        root=root,
        material=materials["coral"],
        radius1=1.30,
        radius2=0.08,
        depth=1.34,
        z=13.25,
        vertices=20,
    )
    _cylinder(
        name="BeaconFinial",
        collection=collection,
        root=root,
        material=materials["gold"],
        radius=0.07,
        depth=0.68,
        z=14.22,
        vertices=8,
    )
    # Icospheres have stable face ordering across Blender headless runs, unlike
    # the UV-sphere triangulation path in Blender 5.2.
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=0.14, location=(0.0, 0.0, 14.58))
    _finish(
        bpy.context.object,
        name="BeaconFinialTop",
        collection=collection,
        root=root,
        material=materials["gold"],
    )


def _build_gate(materials: dict[str, bpy.types.Material]) -> None:
    collection, root = _new_asset("CourseGate")
    for side, x in (("Port", -5.72), ("Starboard", 5.72)):
        _cylinder(
            name=f"Gate{side}Foot",
            collection=collection,
            root=root,
            material=materials["navy"],
            radius=0.52,
            depth=0.18,
            z=0.09,
            vertices=14,
        ).location.x = x
        for index in range(3):
            z0 = 0.18 + index * 1.48
            z1 = z0 + 1.48
            radius0 = 0.39 - index * 0.045
            radius1 = radius0 - 0.045
            _cone(
                name=f"Gate{side}PylonBand{index + 1:02d}",
                collection=collection,
                root=root,
                material=materials["coral"] if (index + (0 if side == "Port" else 1)) % 2 == 0 else materials["gold"],
                radius1=radius0,
                radius2=radius1,
                depth=1.50,
                z=(z0 + z1) * 0.5,
                vertices=14,
                location_x=x,
            )
        _torus(
            name=f"Gate{side}ShoulderRing",
            collection=collection,
            root=root,
            material=materials["navy"],
            major_radius=0.30,
            minor_radius=0.055,
            z=4.63,
            location_x=x,
            major_segments=14,
            minor_segments=5,
        )

    _box(
        name="GateHeader",
        collection=collection,
        root=root,
        material=materials["navy"],
        size=(11.66, 0.28, 0.30),
        location=(0.0, 0.0, 4.72),
    )
    _box(
        name="GateHeaderGoldInset",
        collection=collection,
        root=root,
        material=materials["gold"],
        size=(8.2, 0.34, 0.12),
        location=(0.0, 0.0, 4.72),
    )
    _wedge(
        name="GatePortPennant",
        collection=collection,
        root=root,
        material=materials["coral"],
        points=((-5.70, 4.88), (-3.72, 5.42), (-5.70, 5.42)),
        thickness=0.12,
    )
    _wedge(
        name="GateStarboardPennant",
        collection=collection,
        root=root,
        material=materials["gold"],
        points=((5.70, 4.88), (3.72, 5.42), (5.70, 5.42)),
        thickness=0.12,
    )


def _build_buoy(materials: dict[str, bpy.types.Material]) -> None:
    collection, root = _new_asset("CourseBuoy")
    _cone(
        name="BuoyBody",
        collection=collection,
        root=root,
        material=materials["coral"],
        radius1=0.38,
        radius2=0.28,
        depth=0.58,
        z=0.29,
        vertices=14,
    )
    _torus(
        name="BuoyLowerRing",
        collection=collection,
        root=root,
        material=materials["gold"],
        major_radius=0.34,
        minor_radius=0.055,
        z=0.18,
        major_segments=14,
        minor_segments=5,
    )
    _torus(
        name="BuoyUpperRing",
        collection=collection,
        root=root,
        material=materials["gold"],
        major_radius=0.27,
        minor_radius=0.045,
        z=0.56,
        major_segments=14,
        minor_segments=5,
    )
    _cylinder(
        name="BuoyTopStem",
        collection=collection,
        root=root,
        material=materials["navy"],
        radius=0.075,
        depth=0.32,
        z=0.74,
        vertices=10,
    )
    _wedge(
        name="BuoyDiamondTopmark",
        collection=collection,
        root=root,
        material=materials["gold"],
        points=((0.0, 0.83), (-0.16, 1.00), (0.0, 1.18)),
        thickness=0.11,
    )
    _wedge(
        name="BuoyDiamondTopmarkMirror",
        collection=collection,
        root=root,
        material=materials["gold"],
        points=((0.0, 0.83), (0.16, 1.00), (0.0, 1.18)),
        thickness=0.11,
    )


def _build_rock(materials: dict[str, bpy.types.Material]) -> None:
    collection, root = _new_asset("ReefRock")
    rock_specs = (
        ("RockMain", (0.0, 0.0, 0.88), (1.48, 1.08, 0.88), (0.10, -0.05, 0.04), materials["rock"]),
        ("RockShoulder", (0.82, 0.10, 0.52), (0.86, 0.72, 0.52), (-0.18, 0.12, -0.10), materials["rock"]),
        ("RockLichenCap", (-0.28, 0.02, 1.50), (0.72, 0.60, 0.24), (0.05, 0.03, 0.12), materials["lichen"]),
    )
    for name, location, scale, rotation, material in rock_specs:
        bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=1, radius=1.0, location=location, rotation=rotation)
        obj = bpy.context.object
        obj.scale = scale
        _finish(obj, name=name, collection=collection, root=root, material=material)
    bpy.context.view_layer.update()
    minimum_z = min(
        (obj.matrix_world @ Vector(corner)).z
        for obj in root.children_recursive
        if obj.type == "MESH"
        for corner in obj.bound_box
    )
    for obj in root.children_recursive:
        if obj.type == "MESH":
            obj.location.z -= minimum_z
    bpy.context.view_layer.update()


def _asset_objects(root_name: str) -> list[bpy.types.Object]:
    root = bpy.data.objects[root_name]
    return [root, *list(root.children_recursive)]


def _triangle_count(objects: Iterable[bpy.types.Object]) -> int:
    return sum(
        max(0, len(polygon.vertices) - 2)
        for obj in objects
        if obj.type == "MESH"
        for polygon in obj.data.polygons
    )


def _bounds(objects: Iterable[bpy.types.Object]) -> dict[str, list[float]]:
    points: list[Vector] = []
    for obj in objects:
        if obj.type != "MESH":
            continue
        points.extend(obj.matrix_world @ Vector(corner) for corner in obj.bound_box)
    minimum = [min(point[axis] for point in points) for axis in range(3)]
    maximum = [max(point[axis] for point in points) for axis in range(3)]
    return {
        "min": [round(value, 4) for value in minimum],
        "max": [round(value, 4) for value in maximum],
        "size": [round(maximum[i] - minimum[i], 4) for i in range(3)],
    }


def _asset_metadata(root_name: str) -> dict[str, object]:
    objects = _asset_objects(root_name)
    mesh_objects = [obj for obj in objects if obj.type == "MESH"]
    return {
        "root": root_name,
        "objects": [obj.name for obj in objects],
        "mesh_objects": [obj.name for obj in mesh_objects],
        "materials": sorted(
            {
                slot.material.name
                for obj in mesh_objects
                for slot in obj.material_slots
                if slot.material is not None
            }
        ),
        "bounds_blender_xyz_m": _bounds(objects),
        "triangles": _triangle_count(objects),
        "uv_coverage": _uv_coverage(mesh_objects),
    }


def _uv_coverage(mesh_objects: Iterable[bpy.types.Object]) -> dict[str, object]:
    meshes = sorted(mesh_objects, key=lambda obj: obj.name)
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


def _export_asset(root_name: str, output_path: Path) -> dict[str, object]:
    bpy.ops.object.select_all(action="DESELECT")
    objects = _asset_objects(root_name)
    for obj in objects:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = bpy.data.objects[root_name]
    bpy.ops.export_scene.gltf(
        filepath=str(output_path),
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=True,
        export_materials="EXPORT",
        export_cameras=False,
        export_lights=False,
        export_extras=True,
    )
    metadata = _asset_metadata(root_name)
    metadata["file"] = str(output_path.relative_to(REPO_ROOT))
    metadata["bytes"] = output_path.stat().st_size
    metadata["sha256"] = hashlib.sha256(output_path.read_bytes()).hexdigest()
    return metadata


def _write_manifest(asset_metadata: dict[str, dict[str, object]]) -> None:
    manifest = {
        "schema": 1,
        "generator": "tools/blender/build_course_kit.py",
        "source_blend": str(BLEND_PATH.relative_to(REPO_ROOT)),
        "units": "meters",
        "up_axis_in_blender": "+Z",
        "godot_import_up_axis": "+Y",
        "texture_manifest": TEXTURE_MANIFEST_PATH,
        "texture_manifest_schema": 1,
        "asset_count": len(asset_metadata),
        "combined_triangles": sum(int(entry["triangles"]) for entry in asset_metadata.values()),
        "assets": asset_metadata,
    }
    MANIFEST_PATH.write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def build() -> None:
    MODEL_DIR.mkdir(parents=True, exist_ok=True)
    BLEND_DIR.mkdir(parents=True, exist_ok=True)
    _clean_scene()
    materials = _materials()
    _build_beacon(materials)
    _build_gate(materials)
    _build_buoy(materials)
    _build_rock(materials)
    bpy.context.scene.unit_settings.system = "METRIC"
    bpy.context.scene.unit_settings.scale_length = 1.0
    bpy.context.scene.render.engine = "BLENDER_EEVEE"
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(BLEND_PATH), check_existing=False)

    metadata: dict[str, dict[str, object]] = {}
    for root_name, output_path in ASSETS.items():
        metadata[root_name] = _export_asset(root_name, output_path)
    _write_manifest(metadata)
    print("WINDFALL_COURSE_KIT=" + json.dumps(metadata, sort_keys=True))


def inspect_exports() -> None:
    report: dict[str, dict[str, object]] = {}
    for expected_root, path in ASSETS.items():
        bpy.ops.object.select_all(action="SELECT")
        bpy.ops.object.delete(use_global=False)
        for data_blocks in (bpy.data.meshes, bpy.data.materials):
            for data_block in list(data_blocks):
                data_blocks.remove(data_block)
        bpy.ops.import_scene.gltf(filepath=str(path))
        roots = [obj for obj in bpy.context.scene.objects if obj.parent is None]
        mesh_objects = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
        report[expected_root] = {
            "file": str(path.relative_to(REPO_ROOT)),
            "exists": path.is_file(),
            "root_objects": sorted(obj.name for obj in roots),
            "mesh_objects": sorted(obj.name for obj in mesh_objects),
            "materials": sorted(
                {
                    slot.material.name
                    for obj in mesh_objects
                    for slot in obj.material_slots
                    if slot.material is not None
                }
            ),
            "bounds_imported_blender_xyz_m": _bounds(mesh_objects),
            "triangles": _triangle_count(mesh_objects),
            "uv_coverage": _uv_coverage(mesh_objects),
            "bytes": path.stat().st_size,
            "sha256": hashlib.sha256(path.read_bytes()).hexdigest(),
        }
    print("WINDFALL_COURSE_KIT_INSPECTION=" + json.dumps(report, sort_keys=True))


def main() -> None:
    arguments = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    if "--inspect" in arguments:
        inspect_exports()
    else:
        build()


if __name__ == "__main__":
    main()
