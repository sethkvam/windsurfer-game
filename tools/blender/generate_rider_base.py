"""Generate the rider's skinned base body with MPFB2 (MakeHuman for Blender).

MPFB itself is GPL and is not vendored; it is only needed to regenerate the
base body. Its base mesh, targets and rigs are CC0, so the generated output
(tools/blender/source/rider_base.blend) is committed and the hero build
consumes that file without MPFB installed.

Usage (MPFB unpacked from extensions.blender.org into <dir>/mpfb):
  Blender --background --factory-startup --python-exit-code 1 \
    --python tools/blender/generate_rider_base.py -- --mpfb-parent <dir>
"""

from __future__ import annotations

import importlib
import sys
from pathlib import Path

import bpy

REPO_ROOT = Path(__file__).resolve().parents[2]
OUTPUT_PATH = REPO_ROOT / "tools" / "blender" / "source" / "rider_base.blend"

# An athletic adult build: lean, muscular and of average height.
MACRO_DETAILS = {
    "gender": 0.72,
    "age": 0.42,
    "muscle": 0.68,
    "weight": 0.42,
    "proportions": 0.75,
    "height": 0.5,
    "cupsize": 0.5,
    "firmness": 0.5,
    "race": {"asian": 0.33, "caucasian": 0.33, "african": 0.33},
}

# MakeHuman regions kept as vertex groups for the face and hair styling.
REGION_GROUPS = ("lips", "scalp")
# Joint helpers whose centroids are stored as landmark_<name> properties.
LANDMARK_JOINTS = ("joint-l-eye", "joint-r-eye", "joint-l-upperlid", "joint-r-upperlid")


def _arguments() -> dict[str, str]:
    raw = sys.argv[sys.argv.index("--") + 1 :] if "--" in sys.argv else []
    parsed = {}
    for index in range(0, len(raw) - 1, 2):
        parsed[raw[index].lstrip("-")] = raw[index + 1]
    return parsed


def _load_mpfb(parent: Path):
    # MPFB expects to run as an installed extension. Keep its logs and user
    # data beside the unpacked copy instead of in Blender's user directory.
    user_home = parent / "mpfb_user"
    bpy.utils.extension_path_user = lambda *_args, **_kwargs: str(user_home)
    sys.path.insert(0, str(parent))
    mpfb = importlib.import_module("mpfb")
    # Without an installed extension there are no add-on preferences; use
    # MPFB's declared defaults (empty paths, auto-discovery off).
    defaults = {"mh_auto_user_data": False, "mpfb_codechecks": False}
    mpfb.get_preference = lambda name: defaults.get(name, "")
    mpfb.register()
    return importlib.import_module("mpfb.services.humanservice").HumanService


def main() -> None:
    arguments = _arguments()
    if "mpfb-parent" not in arguments:
        raise SystemExit("--mpfb-parent <directory containing mpfb/> is required")
    human_service = _load_mpfb(Path(arguments["mpfb-parent"]))

    for obj in list(bpy.data.objects):
        bpy.data.objects.remove(obj, do_unlink=True)

    body = human_service.create_human(
        mask_helpers=True,
        detailed_helpers=True,
        extra_vertex_groups=True,
        feet_on_ground=False,
        scale=0.1,
        macro_detail_dict=MACRO_DETAILS,
    )
    rig = human_service.add_builtin_rig(body, "game_engine", import_weights=True)

    # Bake shape keys and drop helper geometry so the result is a plain
    # skinned mesh that needs no MPFB code to consume.
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = body
    body.select_set(True)
    if body.data.shape_keys is not None:
        body.shape_key_add(name="Baked", from_mix=True)
        keys = body.data.shape_keys.key_blocks
        baked = keys["Baked"].data
        coordinates = [vertex.co.copy() for vertex in baked]
        body.shape_key_clear()
        for vertex, coordinate in zip(body.data.vertices, coordinates):
            vertex.co = coordinate
    # MPFB fits bones to the joint helpers, so lift the fitted pair together
    # until the soles rest on z = 0 (measured on the visible body only).
    body_group = body.vertex_groups["body"].index
    visible = [v for v in body.data.vertices if any(g.group == body_group and g.weight > 0.5 for g in v.groups)]
    lowest = min((body.matrix_world @ vertex.co).z for vertex in visible)
    rig.location.z -= lowest
    bpy.context.view_layer.update()
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    body.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    # Face landmarks from the joint helpers, which the mask removes.
    for joint in LANDMARK_JOINTS:
        index = body.vertex_groups[joint].index
        points = [v.co for v in body.data.vertices if any(g.group == index and g.weight > 0.5 for g in v.groups)]
        body[f"landmark_{joint}"] = list(sum(points, points[0] * 0.0) / len(points))
    bpy.context.view_layer.objects.active = body
    for modifier in list(body.modifiers):
        if modifier.type == "MASK":
            bpy.ops.object.modifier_apply(modifier=modifier.name)
    # Keep bone weights plus the anatomical regions the hero build styles.
    bone_names = {bone.name for bone in rig.data.bones}
    for group in list(body.vertex_groups):
        if group.name not in bone_names and group.name not in REGION_GROUPS:
            body.vertex_groups.remove(group)
    body.name = "RiderBody"
    body.data.name = "RiderBodyMesh"
    rig.name = "RiderSkeleton"
    rig.data.name = "RiderSkeletonData"

    OUTPUT_PATH.parent.mkdir(parents=True, exist_ok=True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(OUTPUT_PATH), check_existing=False, compress=True)
    dimensions = tuple(round(value, 3) for value in body.dimensions)
    print(
        f"WINDFALL_RIDER_BASE vertices={len(body.data.vertices)} faces={len(body.data.polygons)} "
        f"bones={len(rig.data.bones)} dimensions={dimensions} groups={len(body.vertex_groups)} "
        f"eye={[round(v, 3) for v in body['landmark_joint-l-eye']]}"
    )


if __name__ == "__main__":
    main()
