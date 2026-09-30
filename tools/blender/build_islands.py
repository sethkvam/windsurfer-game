#!/usr/bin/env python3
"""Build Windfall's sculpted islands and their baked terrain maps.

Run with:
  /Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup \
    --python tools/blender/build_islands.py

Each island is a polar terrain mesh in metres with the waterline at z = 0: a
wavy coastline, a shallow sand shelf under water, a sloping beach, dunes rising
to a grassy crown, rocky headlands and a few palms. All islands share one packed
UV atlas. A Cycles bake writes a terrain mask (R grass, G wet sand, B tonal
detail) and an ORM map (R ambient occlusion). Colours stay runtime-owned so
every art style can recolour sand and foliage. Godot keeps the authoritative
collision cylinders; these meshes are presentation only.
"""

from __future__ import annotations

import math
from pathlib import Path

import bpy
import bmesh
import numpy as np

REPO_ROOT = Path(__file__).resolve().parents[2]
BLEND_PATH = REPO_ROOT / "tools/blender/source/islands.blend"
GLB_PATH = REPO_ROOT / "godot/assets/models/islands.glb"
BAKE_DIR = REPO_ROOT / "godot/assets/textures/models/baked"
BAKE_SIZE = 2048

# name, legacy footprint radius, crown height above water, coast seed,
# plateau radius (lighthouse knoll), rocky headland angles (radians).
ISLANDS = [
    ("HomeIsland", 28.0, 6.1, 0.4, 4.5, (0.9, 3.6)),
    ("NorthIslet", 17.0, 3.2, 1.7, 0.0, (2.2,)),
    ("EastIslet", 20.0, 3.8, 2.9, 0.0, (4.4, 0.3)),
    ("SouthIslet", 14.0, 2.6, 4.1, 0.0, (5.3,)),
]

RING_U = (
    [0.0, 0.05, 0.10, 0.16, 0.22, 0.28, 0.34, 0.40, 0.46, 0.52, 0.58, 0.63, 0.68, 0.72, 0.76]
    + [0.79, 0.82, 0.85, 0.88, 0.91, 0.94, 0.965, 0.985, 1.0, 1.015, 1.035, 1.06, 1.1, 1.16, 1.24, 1.34]
)
SEGMENTS = 96
BEACH_INNER = 0.78
BEACH_TOP = 0.95


def coast_radius(radius: float, seed: float, theta: float) -> float:
    wobble = (
        0.055 * math.sin(3.0 * theta + seed)
        + 0.035 * math.sin(5.0 * theta + 2.1 * seed)
        + 0.018 * math.sin(9.0 * theta + 0.7 * seed)
    )
    return 0.9 * radius * (1.0 + wobble)


def smoothstep(edge0: float, edge1: float, x: float) -> float:
    t = max(0.0, min(1.0, (x - edge0) / (edge1 - edge0)))
    return t * t * (3.0 - 2.0 * t)


def terrain_height(u: float, theta: float, radius: float, top: float, seed: float, plateau: float, headlands) -> float:
    if u >= 1.0:
        # Sand shelf that drops away so shallows read through the water.
        depth = min(1.0, (u - 1.0) / 0.34) ** 1.3
        return -0.12 - depth * 3.2
    headland = 0.0
    for angle in headlands:
        delta = math.atan2(math.sin(theta - angle), math.cos(theta - angle))
        headland = max(headland, math.exp(-(delta / 0.22) ** 2))
    if u > BEACH_INNER:
        t = (1.0 - u) / (1.0 - BEACH_INNER)
        beach = -0.12 + t * (BEACH_TOP + 0.12)
        # Rocky headlands stand proud of the beach as small cliffs.
        return beach + headland * smoothstep(1.0, 0.86, u) * 1.6
    t = (BEACH_INNER - u) / BEACH_INNER
    rise = smoothstep(0.0, 1.0, t ** 0.75)
    height = BEACH_TOP + (top - BEACH_TOP) * rise
    dunes = 0.28 * math.sin(2.0 * theta + seed) * math.sin(math.pi * min(1.0, t * 1.4))
    height += dunes + headland * (1.0 - rise) * 1.4
    if plateau > 0.0:
        r = u * coast_radius(radius, seed, theta)
        height = height + (top - height) * smoothstep(plateau * 1.6, plateau, r)
    return height


def build_terrain(name: str, radius: float, top: float, seed: float, plateau: float, headlands, offset_x: float, material) -> bpy.types.Object:
    vertices = []
    for ring, u in enumerate(RING_U):
        count = 1 if ring == 0 else SEGMENTS
        for index in range(count):
            theta = 2.0 * math.pi * index / SEGMENTS
            r = u * coast_radius(radius, seed, theta)
            vertices.append((math.cos(theta) * r, math.sin(theta) * r, terrain_height(u, theta, radius, top, seed, plateau, headlands)))
    faces = []
    for index in range(SEGMENTS):
        faces.append((0, 1 + index, 1 + (index + 1) % SEGMENTS))
    for ring in range(1, len(RING_U) - 1):
        inner = 1 + (ring - 1) * SEGMENTS
        outer = inner + SEGMENTS
        for index in range(SEGMENTS):
            following = (index + 1) % SEGMENTS
            faces.append((inner + index, outer + index, outer + following, inner + following))
    mesh = bpy.data.meshes.new(name + "TerrainMesh")
    mesh.from_pydata(vertices, [], faces)
    mesh.update()
    obj = bpy.data.objects.new(name + "Terrain", mesh)
    bpy.context.scene.collection.objects.link(obj)
    mesh.materials.append(material)
    for polygon in mesh.polygons:
        polygon.use_smooth = True
    fix = bmesh.new()
    fix.from_mesh(mesh)
    bmesh.ops.recalc_face_normals(fix, faces=list(fix.faces))
    fix.to_mesh(mesh)
    fix.free()
    uv = mesh.uv_layers.new(name="UVMap")
    for loop in mesh.loops:
        co = mesh.vertices[loop.vertex_index].co
        uv.data[loop.index].uv = (co.x + offset_x, co.y)
    obj.location = (offset_x, 0.0, 0.0)
    obj["windfall_island_top_m"] = top
    return obj


def build_boulders(name: str, centre, count: int, scale: float, seed: float, rock_mat, parent) -> None:
    """Faceted low-poly boulders: jittered icospheres, deterministic."""
    for index in range(count):
        mesh = bpy.data.meshes.new(f"{name}{index + 1}Mesh")
        shape = bmesh.new()
        bmesh.ops.create_icosphere(shape, subdivisions=1, radius=1.0)
        for vertex in shape.verts:
            wobble = 0.78 + 0.22 * math.sin(vertex.co.x * 3.1 + vertex.co.y * 2.3 + seed + index)
            vertex.co *= wobble
        shape.to_mesh(mesh)
        shape.free()
        rock = bpy.data.objects.new(f"{name}{index + 1}", mesh)
        rock.data.materials.append(rock_mat)
        bpy.context.scene.collection.objects.link(rock)
        rock.parent = parent
        angle = seed + index * 2.4
        spread = scale * (0.6 + 0.5 * index)
        size = scale * (1.0 - 0.18 * index)
        rock.location = (centre[0] + math.cos(angle) * spread, centre[1] + math.sin(angle) * spread, centre[2] + size * 0.25)
        rock.scale = (size * 1.2, size, size * 0.8)
        rock.rotation_euler = (0.3 * index, 0.2, angle)


def build_palm(name: str, base, lean_angle: float, height: float, trunk_mat, frond_mat, parent) -> None:
    lean = (math.cos(lean_angle), math.sin(lean_angle))
    trunk_vertices = []
    trunk_faces = []
    sides = 7
    steps = 7
    points = []
    for step in range(steps + 1):
        t = step / steps
        bend = 0.18 * height * t * t
        points.append((base[0] + lean[0] * bend, base[1] + lean[1] * bend, base[2] + height * t))
    for step, point in enumerate(points):
        radius = 0.26 - 0.12 * step / steps
        for side in range(sides):
            angle = 2.0 * math.pi * side / sides
            trunk_vertices.append((point[0] + math.cos(angle) * radius, point[1] + math.sin(angle) * radius, point[2]))
    for step in range(steps):
        for side in range(sides):
            following = (side + 1) % sides
            a = step * sides + side
            trunk_faces.append((a, a + sides, step * sides + following + sides, step * sides + following))
    trunk = bpy.data.objects.new(name + "Trunk", bpy.data.meshes.new(name + "TrunkMesh"))
    trunk.data.from_pydata(trunk_vertices, [], trunk_faces)
    trunk.data.materials.append(trunk_mat)
    bpy.context.scene.collection.objects.link(trunk)
    trunk.parent = parent

    crown = points[-1]
    frond_vertices = []
    frond_faces = []
    for leaf in range(10):
        angle = 2.0 * math.pi * leaf / 10 + lean_angle * 0.3
        direction = (math.cos(angle), math.sin(angle))
        side = (-direction[1], direction[0])
        length = 3.3 + 0.5 * math.sin(leaf * 1.7)
        start = len(frond_vertices)
        for step in range(5):
            t = step / 4
            droop = -1.1 * t * t + 0.35 * t
            width = 0.75 * math.sin(math.pi * min(t * 1.15, 1.0)) + 0.05
            centre = (crown[0] + direction[0] * length * t, crown[1] + direction[1] * length * t, crown[2] + droop)
            frond_vertices.append((centre[0] + side[0] * width, centre[1] + side[1] * width, centre[2] - 0.08 * width))
            frond_vertices.append((centre[0] - side[0] * width, centre[1] - side[1] * width, centre[2] - 0.08 * width))
            frond_vertices.append((centre[0], centre[1], centre[2] + 0.06))
        for step in range(4):
            a = start + step * 3
            frond_faces.append((a, a + 3, a + 5, a + 2))
            frond_faces.append((a + 2, a + 5, a + 4, a + 1))
    fronds = bpy.data.objects.new(name + "Fronds", bpy.data.meshes.new(name + "FrondsMesh"))
    fronds.data.from_pydata(frond_vertices, [], frond_faces)
    fronds.data.materials.append(frond_mat)
    for polygon in fronds.data.polygons:
        polygon.use_smooth = True
    bpy.context.scene.collection.objects.link(fronds)
    fronds.parent = parent


TERRAIN_OSL = """
shader island_mask(output color Mask = color(0.0, 0.0, 1.0))
{
    float height = P[2];
    float slope = 1.0 - clamp(N[2], 0.0, 1.0);
    float coarse = noise("perlin", P * 0.18);
    float fine = noise("perlin", P * 1.3);
    // Grass above the dry beach, broken up with a ragged, noisy edge and
    // pulled back from steep rocky ground.
    float grass_line = 1.05 + 0.35 * coarse + 0.12 * fine;
    float grass = smoothstep(grass_line - 0.08, grass_line + 0.08, height);
    grass *= 1.0 - smoothstep(0.34, 0.5, slope);
    // Wet sand band at the waterline and the shelf beneath it.
    float wet = 1.0 - smoothstep(0.08, 0.35 + 0.06 * fine, height);
    // Tonal detail: sand ripples, grass clumps, darker rock on steep faces.
    float ripple = 0.5 + 0.5 * sin((P[0] * 0.8 + P[1] * 0.45) * 6.0 + fine * 2.0);
    float detail = mix(0.92 + 0.06 * ripple, 0.84 + 0.2 * (0.5 + 0.5 * noise("perlin", P * 0.9)), grass);
    detail = mix(detail, 0.55 + 0.12 * fine, smoothstep(0.38, 0.6, slope) * (1.0 - grass));
    Mask = color(grass, wet, detail);
}
"""


def bake(terrains: list[bpy.types.Object]) -> None:
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.shading_system = True
    scene.render.bake.margin = 16
    if scene.world is None:
        scene.world = bpy.data.worlds.new("BakeWorld")
    scene.world.light_settings.distance = 3.0

    bpy.ops.object.select_all(action="DESELECT")
    for obj in terrains:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = terrains[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=False, scale=True, margin=0.01)
    bpy.ops.object.mode_set(mode="OBJECT")

    mat = terrains[0].material_slots[0].material
    nodes = mat.node_tree.nodes
    links = mat.node_tree.links
    output = next(node for node in nodes if node.type == "OUTPUT_MATERIAL")
    principled = nodes.get("Principled BSDF")
    script = bpy.data.texts.new("island_mask.osl")
    script.write(TERRAIN_OSL)
    mask_node = nodes.new("ShaderNodeScript")
    mask_node.mode = "INTERNAL"
    mask_node.script = script
    if "Mask" not in mask_node.outputs:
        raise RuntimeError("OSL island shader did not compile; Cycles OSL is required")
    emission = nodes.new("ShaderNodeEmission")
    links.new(mask_node.outputs["Mask"], emission.inputs["Color"])
    target = bpy.data.images.new("IslandBakeTarget", BAKE_SIZE, BAKE_SIZE, alpha=False, float_buffer=True)
    image_node = nodes.new("ShaderNodeTexImage")
    image_node.image = target
    nodes.active = image_node
    pixels = BAKE_SIZE * BAKE_SIZE * 4

    links.new(emission.outputs["Emission"], output.inputs["Surface"])
    scene.cycles.samples = 16
    bpy.ops.object.bake(type="EMIT", use_clear=True, uv_layer="UVMap")
    mask = np.empty(pixels, dtype=np.float32)
    target.pixels.foreach_get(mask)

    links.new(principled.outputs["BSDF"], output.inputs["Surface"])
    target.generated_color = (1.0, 1.0, 1.0, 1.0)
    scene.cycles.samples = 64
    bpy.ops.object.bake(type="AO", use_clear=True, uv_layer="UVMap")
    occlusion = np.empty(pixels, dtype=np.float32)
    target.pixels.foreach_get(occlusion)

    orm = np.ones(pixels, dtype=np.float32)
    orm[0::4] = occlusion[0::4]
    mask[3::4] = 1.0
    BAKE_DIR.mkdir(parents=True, exist_ok=True)
    for name, data in (("islands_mask.png", mask), ("islands_orm.png", orm)):
        image = bpy.data.images.new(name, BAKE_SIZE, BAKE_SIZE, alpha=False)
        image.colorspace_settings.name = "Non-Color"
        image.pixels.foreach_set(data)
        image.filepath_raw = str(BAKE_DIR / name)
        image.file_format = "PNG"
        image.save()
        bpy.data.images.remove(image)

    for node in (mask_node, emission, image_node):
        nodes.remove(node)
    bpy.data.images.remove(target)
    bpy.data.texts.remove(script)
    bpy.ops.object.select_all(action="DESELECT")


def material(name: str, color) -> bpy.types.Material:
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    mat.diffuse_color = color
    principled = mat.node_tree.nodes.get("Principled BSDF")
    principled.inputs["Base Color"].default_value = color
    principled.inputs["Roughness"].default_value = 0.9
    return mat


def main() -> None:
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete(use_global=False)
    bpy.context.preferences.filepaths.save_version = 0
    terrain_mat = material("IslandTerrain", (0.85, 0.74, 0.47, 1.0))
    trunk_mat = material("IslandPalmTrunk", (0.20, 0.13, 0.08, 1.0))
    rock_mat = material("IslandRock", (0.16, 0.18, 0.19, 1.0))
    frond_mat = material("IslandPalmFronds", (0.18, 0.45, 0.30, 1.0))

    terrains = []
    offset_x = 0.0
    for name, radius, top, seed, plateau, headlands in ISLANDS:
        terrain = build_terrain(name, radius, top, seed, plateau, headlands, offset_x, terrain_mat)
        terrains.append(terrain)
        # Deterministic palms in the grass band, away from any lighthouse knoll.
        count = 5 if radius > 20.0 else 3
        for index in range(count):
            theta = seed * 1.9 + index * (2.0 * math.pi / count) + 0.35 * math.sin(index * 2.3)
            u = 0.52 + 0.12 * math.sin(index * 1.7 + seed)
            r = u * coast_radius(radius, seed, theta)
            base = (math.cos(theta) * r, math.sin(theta) * r, terrain_height(u, theta, radius, top, seed, plateau, headlands) - 0.2)
            build_palm(f"{name}Palm{index + 1}", base, theta, 5.2 + 1.2 * math.sin(index * 2.9 + seed), trunk_mat, frond_mat, terrain)
        for index, angle in enumerate(headlands):
            u = 0.93
            r = u * coast_radius(radius, seed, angle)
            centre = (math.cos(angle) * r, math.sin(angle) * r, terrain_height(u, angle, radius, top, seed, plateau, headlands))
            build_boulders(f"{name}Rock{index + 1}_", centre, 4, 1.3 + radius * 0.03, seed + index, rock_mat, terrain)
        offset_x += radius * 3.0

    bake(terrains)

    BLEND_PATH.parent.mkdir(parents=True, exist_ok=True)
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
    print(f"Exported {GLB_PATH}")


if __name__ == "__main__":
    main()
