"""Prototype: pose the MPFB rider body into the hero stance and render a
comparison against the current segmented rider."""
import math
import sys

import bpy
from mathutils import Vector

REPO = str(__import__("pathlib").Path(__file__).resolve().parents[2])
OUT = REPO + "/.captures/"
DECIMATE = 0.5  # below 1 applies two un-subdivide passes (~7.5k triangles)

bpy.ops.wm.open_mainfile(filepath=REPO + "/tools/blender/source/windsurfer_hero.blend")
rider_rig = bpy.data.objects["RiderRig"]
old_rider = [obj for obj in rider_rig.children_recursive if obj.type == "MESH"]

with bpy.data.libraries.load(REPO + "/tools/blender/source/rider_base.blend") as (src, dst):
    dst.objects = ["RiderBody", "RiderSkeleton"]
body = next(o for o in dst.objects if o.name.startswith("RiderBody"))
skel = next(o for o in dst.objects if o.name.startswith("RiderSkeleton"))
for obj in (body, skel):
    bpy.context.scene.collection.objects.link(obj)
bones = skel.data.bones

# --- Garment zones by dominant bone and position along that bone -----------
mats = {name: bpy.data.materials[name] for name in (
    "RiderSkin", "RiderWetsuit", "RiderImpactVest", "RiderBoardShorts",
    "RiderHarness", "RiderGlove", "RiderBootie")}
body.data.materials.clear()
order = list(mats)
for material in mats.values():
    body.data.materials.append(material)
group_names = {group.index: group.name for group in body.vertex_groups}


if DECIMATE < 1.0:
    modifier = body.modifiers.new("Decimate", "DECIMATE")
    modifier.decimate_type = "UNSUBDIV"
    modifier.iterations = 2
    bpy.context.view_layer.objects.active = body
    bpy.ops.object.modifier_move_to_index(modifier="Decimate", index=0)
    bpy.ops.object.modifier_apply(modifier="Decimate")

ARM = ("upperarm", "lowerarm", "hand", "thumb", "index", "middle", "ring", "pinky")


def head(name):
    return bones[name].head_local


def dominant(vertex):
    best = max(vertex.groups, key=lambda g: g.weight, default=None)
    return group_names.get(best.group, "") if best else ""


ankle_z = head("foot_l").z + 0.025
knee_z = head("calf_l").z
hip_z = head("thigh_l").z
hem_z = knee_z + (hip_z - knee_z) * 0.42
waist_z = head("spine_01").z + 0.035
harness_top = waist_z + 0.075
neck_z = head("neck_01").z + 0.015


def zone(polygon):
    centre = sum((body.data.vertices[i].co for i in polygon.vertices), Vector()) / len(polygon.vertices)
    counts = {}
    for index in polygon.vertices:
        name = dominant(body.data.vertices[index])
        counts[name] = counts.get(name, 0) + 1
    bone = max(counts, key=counts.get)
    if bone.startswith(ARM):
        side = "l" if centre.x > 0.0 else "r"
        shoulder, elbow, wrist = head(f"upperarm_{side}"), head(f"lowerarm_{side}"), head(f"hand_{side}")
        if (centre - wrist).dot(wrist - elbow) > -0.01:
            return "RiderGlove"
        upper = elbow - shoulder
        return "RiderImpactVest" if (centre - shoulder).dot(upper) / upper.length_squared < 0.42 else "RiderSkin"
    z = centre.z
    if z > neck_z or bone in ("head", "neck_01"):
        return "RiderSkin"
    if z < ankle_z:
        return "RiderBootie"
    if z < hem_z:
        return "RiderWetsuit"
    if z < waist_z:
        return "RiderBoardShorts"
    if z < harness_top:
        return "RiderHarness"
    return "RiderImpactVest"


for polygon in body.data.polygons:
    polygon.material_index = order.index(zone(polygon))
    polygon.use_smooth = True

# Board shorts drape over the pelvis: relax the crotch and seat into a
# smooth fabric surface before the garment layers are offset.
import bmesh
bm = bmesh.new()
bm.from_mesh(body.data)
bm.verts.ensure_lookup_table()
# The body faces -Y in its rest pose, so the front of the pelvis is -Y.
front_y = min(vertex.co.y for vertex in bm.verts if abs(vertex.co.x) < 0.05 and abs(vertex.co.z - hip_z) < 0.04)
drape = [vertex for vertex in bm.verts
         if abs(vertex.co.x) < 0.075 and hip_z - 0.14 < vertex.co.z < hip_z + 0.05 and vertex.co.y < front_y + 0.07]
for _ in range(20):
    bmesh.ops.smooth_vert(bm, verts=drape, factor=0.7, use_axis_x=False, use_axis_y=True, use_axis_z=False)
bm.to_mesh(body.data)
bm.free()
body.data.update()

# Board shorts and the harness sit off the skin as separate fabric layers.
offsets = {"RiderBoardShorts": 0.012, "RiderHarness": 0.022, "RiderImpactVest": 0.004}
mesh = body.data
mesh.calc_normals_split() if hasattr(mesh, "calc_normals_split") else None
vertex_offset = [0.0] * len(mesh.vertices)
for polygon in mesh.polygons:
    amount = offsets.get(order[polygon.material_index], 0.0)
    for index in polygon.vertices:
        vertex_offset[index] = max(vertex_offset[index], amount)
for vertex, amount in zip(mesh.vertices, vertex_offset):
    if amount:
        vertex.co += vertex.normal * amount

triangles = sum(len(p.vertices) - 2 for p in body.data.polygons)
print("PROTO_TRIANGLES", triangles)

# --- Place the skeleton under RiderRig, facing +Y ---------------------------
hip_rest = (bones["thigh_l"].head_local + bones["thigh_r"].head_local) * 0.5
skel.parent = rider_rig
skel.rotation_euler = (0.0, 0.0, math.pi)
SCALE = 1.1
skel.scale = (SCALE, SCALE, SCALE)
hip_target = Vector((0.0, -0.55, 0.91))
skel.location = hip_target - Vector((-hip_rest.x, -hip_rest.y, hip_rest.z)) * SCALE
for obj in old_rider:
    obj.hide_render = True
bpy.context.view_layer.update()


def empty(name, location):
    obj = bpy.data.objects.new(name, None)
    bpy.context.scene.collection.objects.link(obj)
    obj.parent = rider_rig
    obj.location = location
    return obj


def ik(bone, target, pole, chain, pole_angle=-90.0):
    constraint = skel.pose.bones[bone].constraints.new("IK")
    constraint.target = empty(f"{bone}Target", target)
    if pole is not None:
        constraint.pole_target = empty(f"{bone}Pole", pole)
        constraint.pole_angle = math.radians(pole_angle)
    constraint.chain_count = chain


# Targets from build_rider (rider-rig space).
left_foot, right_foot = Vector((-0.20, -0.32, 0.19)), Vector((0.20, -0.78, 0.19))
left_knee, right_knee = Vector((-0.28, -0.46, 0.52)), Vector((0.28, -0.64, 0.52))
left_elbow, right_elbow = Vector((-0.30, -0.54, 1.18)), Vector((0.30, -0.54, 1.18))
left_hand, right_hand = Vector((-0.22, -0.18, 1.44)), Vector((0.22, -0.18, 1.44))
neck_base = Vector((0.0, -0.69, 1.47))

ik("spine_03", neck_base, None, 3)
for side, hand, elbow, foot, knee in (
    ("l", left_hand, left_elbow, left_foot, left_knee),
    ("r", right_hand, right_elbow, right_foot, right_knee),
):
    wrist = hand + (elbow - hand).normalized() * 0.08
    ik(f"lowerarm_{side}", wrist, elbow + Vector((0.0, -0.3, -0.2)), 2)
    ik(f"calf_{side}", foot, knee + Vector((0.0, 0.4, 0.0)), 2)

# Refit the existing helmet and eyewear onto the new skull (measured in the
# rest pose), then bone-parent them so they follow the head.
skel.data.pose_position = "REST"
bpy.context.view_layer.update()
head_vertices = [body.matrix_world @ v.co for v in body.data.vertices if dominant(v) == "head"]
mins = Vector([min(v[i] for v in head_vertices) for i in range(3)])
maxs = Vector([max(v[i] for v in head_vertices) for i in range(3)])
old_head = bpy.data.objects["RiderHead"]
old_box = [old_head.matrix_world @ Vector(c) for c in old_head.bound_box]
old_min = Vector([min(v[i] for v in old_box) for i in range(3)])
old_max = Vector([max(v[i] for v in old_box) for i in range(3)])
fit = (maxs - mins).x / (old_max - old_min).x
print("PROTO_HEAD_FIT", round(fit, 3), tuple(round(c, 3) for c in mins), tuple(round(c, 3) for c in maxs))
from mathutils import Matrix
remap = Matrix.Translation((mins + maxs) * 0.5) @ Matrix.Scale(fit, 4) @ Matrix.Translation(-(old_min + old_max) * 0.5)
for name in ("RiderHelmet",):
    accessory = bpy.data.objects[name]
    world = remap @ accessory.matrix_world
    accessory.parent = skel
    accessory.parent_type = "BONE"
    accessory.parent_bone = "head"
    accessory.matrix_world = world
    accessory.hide_render = False
    if accessory in old_rider:
        old_rider.remove(accessory)
skel.data.pose_position = "POSE"
bpy.context.view_layer.update()

# Choose each limb's pole angle by measuring which one lands the middle joint
# (knee or elbow head) closest to the authored joint target.
def joint_world(bone):
    return rider_rig.matrix_world.inverted() @ (skel.matrix_world @ skel.pose.bones[bone].head)


for side, elbow, knee in (("l", left_elbow, left_knee), ("r", right_elbow, right_knee)):
    for chain_bone, mid_bone, desired in ((f"lowerarm_{side}", f"lowerarm_{side}", elbow), (f"calf_{side}", f"calf_{side}", knee)):
        constraint = skel.pose.bones[chain_bone].constraints["IK"]
        best = None
        for angle in range(-180, 180, 15):
            constraint.pole_angle = math.radians(angle)
            bpy.context.view_layer.update()
            error = (joint_world(mid_bone) - desired).length
            if best is None or error < best[0]:
                best = (error, angle)
        constraint.pole_angle = math.radians(best[1])
        print("PROTO_POLE", chain_bone, best[1], round(best[0], 3))
bpy.context.view_layer.update()

# Curl fingers around the boom.
for pose_bone in skel.pose.bones:
    name = pose_bone.name
    if name.startswith(("index", "middle", "ring", "pinky")):
        pose_bone.rotation_mode = "XYZ"
        pose_bone.rotation_euler = (math.radians(55.0), 0.0, 0.0)
    elif name.startswith("thumb_02") or name.startswith("thumb_03"):
        pose_bone.rotation_mode = "XYZ"
        pose_bone.rotation_euler = (math.radians(30.0), 0.0, 0.0)
bpy.context.view_layer.update()

# --- Render ------------------------------------------------------------------
scene = bpy.context.scene
scene.render.engine = "BLENDER_EEVEE"
scene.render.resolution_x = 1000
scene.render.resolution_y = 1000
if scene.world is None:
    scene.world = bpy.data.worlds.new("World")
scene.world.color = (0.55, 0.65, 0.72)
sun = bpy.data.objects.new("Sun", bpy.data.lights.new("Sun", "SUN"))
sun.data.energy = 3.5
sun.rotation_euler = (math.radians(50), math.radians(10), math.radians(140))
scene.collection.objects.link(sun)
cam = bpy.data.objects.new("Cam", bpy.data.cameras.new("Cam"))
scene.collection.objects.link(cam)
scene.camera = cam
cam.data.lens = 45
focus = Vector((0.0, -0.5, 0.95))
for label, offset in (("side", Vector((3.4, 0.6, 0.5))), ("front", Vector((0.8, 3.4, 0.6))), ("back", Vector((-2.4, -2.6, 0.9)))):
    for show_new in (True, False):
        body.hide_render = not show_new
        for obj in old_rider:
            obj.hide_render = show_new
        cam.location = focus + offset
        cam.rotation_euler = (focus - cam.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = OUT + f"r-proto-{label}-{'new' if show_new else 'old'}.png"
        bpy.ops.render.render(write_still=True)
