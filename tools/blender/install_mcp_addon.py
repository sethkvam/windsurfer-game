"""Install Windfall's source-pinned Blender MCP bridge with safe defaults.

Run through Blender, not the system Python:

    Blender --background --factory-startup \
      --python tools/blender/install_mcp_addon.py -- \
      /path/to/blender-mcp-server/addon /path/to/windfall
"""

from __future__ import annotations

import shutil
import sys
from pathlib import Path

import addon_utils
import bpy


MODULE_NAME = "blender_mcp_bridge"
ALLOWED_COMMANDS = {
    "scene.get_info",
    "scene.list_objects",
    "object.get_transform",
    "object.get_hierarchy",
    "material.list",
    "object.create_mesh",
    "object.translate",
    "object.rotate",
    "object.scale",
    "object.duplicate",
    "material.create",
    "material.assign",
    "history.undo",
    "history.redo",
}


def _script_arguments() -> tuple[Path, Path]:
    try:
        separator = sys.argv.index("--")
    except ValueError as error:
        raise SystemExit("Expected -- <addon-source-directory> <windfall-root>") from error

    arguments = sys.argv[separator + 1 :]
    if len(arguments) != 2:
        raise SystemExit("Expected exactly two arguments after --")

    addon_source = Path(arguments[0]).expanduser().resolve()
    project_root = Path(arguments[1]).expanduser().resolve()
    if not (addon_source / "__init__.py").is_file() or not (addon_source / "models.py").is_file():
        raise SystemExit(f"Invalid Blender MCP add-on source: {addon_source}")
    if not (project_root / "godot" / "project.godot").is_file():
        raise SystemExit(f"Invalid Windfall project root: {project_root}")
    return addon_source, project_root


def main() -> None:
    addon_source, project_root = _script_arguments()
    addons_root = Path(bpy.utils.user_resource("SCRIPTS", path="addons", create=True))
    destination = addons_root / MODULE_NAME

    if destination.exists():
        shutil.rmtree(destination)
    shutil.copytree(addon_source, destination)

    # Upstream's Safe Mode description promises a command whitelist, but the
    # v0.1.3 implementation leaves it as None. Enforce a project-safe subset
    # inside Blender as defense in depth; file, network, delete, Python, job,
    # render, and export commands remain unavailable even to another local
    # process connecting directly to port 9876.
    init_path = destination / "__init__.py"
    source = init_path.read_text(encoding="utf-8")
    marker = "TOOL_WHITELIST: set[str] | None = None  # None = all tools allowed"
    if source.count(marker) != 1:
        raise SystemExit("Pinned add-on whitelist marker changed; audit the new source before installing")
    replacement = "TOOL_WHITELIST: set[str] | None = " + repr(ALLOWED_COMMANDS)
    init_path.write_text(source.replace(marker, replacement), encoding="utf-8")

    # Blender 5.x caches legacy add-on discovery for the current process.
    # Refresh after copying so the same headless invocation can enable it.
    bpy.utils.refresh_script_paths()
    addon_utils.modules_refresh()
    bpy.ops.preferences.addon_enable(module=MODULE_NAME)
    addon = bpy.context.preferences.addons.get(MODULE_NAME)
    if addon is None:
        raise SystemExit("Blender enabled the bridge but exposed no preferences")

    preferences = addon.preferences
    preferences.safe_mode = True
    preferences.allow_inline_code = False
    preferences.approved_script_roots = str(project_root)
    bpy.ops.wm.save_userpref()

    print(f"Installed {MODULE_NAME} at {destination}")
    print("Safe mode: enabled")
    print("Inline MCP Python: disabled")
    print(f"Bridge command allowlist: {len(ALLOWED_COMMANDS)} commands")
    print(f"Allowed project root: {project_root}")


if __name__ == "__main__":
    main()
