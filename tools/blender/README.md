# Windfall Blender toolchain

Blender 5.2 LTS authors the Godot GLB assets; Blender is not a game runtime dependency.

## Rebuild game art

From the repository root, run each checked-in generator with Blender's Python runtime:

```bash
/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup --python tools/blender/build_windsurfer_hero.py
/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup --python tools/blender/build_course_kit.py
```

Run the generators serially. Concurrent headless Blender 5.2 launches can contend during macOS GPU initialization and exit before either Python script starts.

The scripts write reproducible `.blend` sources to `tools/blender/source/` and runtime `.glb` files to `godot/assets/models/`. Blender sources intentionally stay outside `godot/`; otherwise Godot redundantly launches Blender during its own import scan.

The windsurfer manifest records total and board-only triangle counts, Blender-axis board bounds, semantic board mesh names, material families, and a SHA-256 of both the generator and exported GLB. The authored board remains below the 20,000-triangle hero ceiling and contains no collision geometry; Godot continues to own deterministic collision and the procedural fallback. After replacing a GLB, force Godot's editor import before focused tests if the local `.godot/` cache still points to the prior artifact:

```bash
/Applications/Godot_mono.app/Contents/MacOS/Godot --headless --editor --audio-driver Dummy --path godot --import
```

## Project-scoped Blender MCP

The commonly referenced `ahujasid/blender-mcp` source was unavailable during installation, so Windfall does not trust or enable that package. The configured bridge is source-pinned to `djeada/blender-mcp-server` commit `7eed33edf4aca2ab0ca84a6da27321f89f68b504` (`v0.1.3`) and pins `mcp==1.29.0` because upstream's open-ended dependency is incompatible with MCP 2.x.

Install the STDIO server:

```bash
env UV_PYTHON_DOWNLOADS=manual /Users/kvams/.local/bin/uv python install 3.13
/Users/kvams/.local/bin/uv tool install \
  --python /Users/kvams/.local/share/uv/python/cpython-3.13.8-macos-aarch64-none/bin/python3.13 \
  --force --with 'mcp==1.29.0' \
  'git+https://github.com/djeada/blender-mcp-server.git@7eed33edf4aca2ab0ca84a6da27321f89f68b504'
```

Clone that exact commit to a temporary audit directory, then install its `addon/` directory through Blender with safe defaults:

```bash
/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup \
  --python tools/blender/install_mcp_addon.py -- \
  /absolute/path/to/pinned-checkout/addon \
  /absolute/path/to/windfall
```

The installer compensates for Blender 5.x's script discovery cache and hardens the copied bridge to 14 local scene/object/material commands. File operations, delete, arbitrary Python, jobs, render, export, textures, and network-capable commands remain unavailable. Codex applies the same allowlist from `.codex/config.toml` and prompts for mutating tools.

Verify with Blender open:

```bash
codex mcp get blender
/Users/kvams/.local/share/uv/tools/blender-mcp-server/bin/python tools/blender/verify_mcp.py
```

After the initial configuration, restart the ChatGPT/Codex desktop task so its tool inventory includes the new local MCP. A running task cannot hot-load a newly configured server.
