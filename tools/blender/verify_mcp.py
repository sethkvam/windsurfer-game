"""Exercise the installed Blender MCP server through its real STDIO transport."""

from __future__ import annotations

import json
import tomllib
from pathlib import Path

import anyio
from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client


SERVER = str(Path.home() / ".local/bin/blender-mcp-server")
PROJECT_CONFIG = Path(__file__).resolve().parents[2] / ".codex/config.toml"
EXPECTED_CODEX_TOOLS = {
    "blender_scene_get_info",
    "blender_scene_list_objects",
    "blender_object_get_transform",
    "blender_object_get_hierarchy",
    "blender_material_list",
    "blender_object_create",
    "blender_object_translate",
    "blender_object_rotate",
    "blender_object_scale",
    "blender_object_duplicate",
    "blender_material_create",
    "blender_material_assign",
    "blender_history_undo",
    "blender_history_redo",
}


async def verify() -> None:
    parameters = StdioServerParameters(command=SERVER)
    async with stdio_client(parameters) as streams:
        async with ClientSession(*streams) as session:
            await session.initialize()
            tools = await session.list_tools()
            names = sorted(tool.name for tool in tools.tools)
            config = tomllib.loads(PROJECT_CONFIG.read_text(encoding="utf-8"))
            enabled = set(config["mcp_servers"]["blender"]["enabled_tools"])
            if enabled != EXPECTED_CODEX_TOOLS:
                raise RuntimeError(f"Codex Blender tool allowlist drifted: {sorted(enabled)}")
            result = await session.call_tool("blender_scene_get_info", {})
            if result.isError:
                raise RuntimeError(f"Blender scene probe failed: {result.content}")
            print(
                json.dumps(
                    {
                        "upstream_advertised_tools": len(names),
                        "codex_enabled_tools": len(enabled),
                        "scene_probe": str(result.content),
                    },
                    indent=2,
                )
            )


if __name__ == "__main__":
    anyio.run(verify)
