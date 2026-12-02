# Windfall Blender toolchain

Blender 5.2 LTS authors the Godot GLB assets; Blender is not a game runtime dependency.

## Rebuild model textures and game art

From the repository root, first rebuild the original analytic model textures with stock Python, then rebuild both UV-authored GLB sets with Blender:

```bash
python3 tools/blender/build_model_textures.py
/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup --python tools/blender/build_windsurfer_hero.py
/Applications/Blender.app/Contents/MacOS/Blender --background --factory-startup --python tools/blender/build_course_kit.py
```

Run the generators serially. Concurrent headless Blender 5.2 launches can contend during macOS GPU initialization and exit before either Python script starts. The texture generator uses only Python's standard library and has no source-image, font, random, timestamp, or network inputs. It writes PNGs with fixed filters, chunk order, and compression plus a manifest containing dimensions, byte counts, and SHA-256 hashes.

Each texture tier contains three styles (`coastal_ink`, `natural_realism`, `stormglass`), five atlases (`hero_board`, `hero_sail`, `hero_rider`, `course_trim`, `reef`), and five RGBA8 maps. Standard and High therefore contain 75 PNGs each, 150 total:

| Map | Color space and channel contract |
| --- | --- |
| `basecolor` | sRGB; RGB surface color, A opacity (currently opaque) |
| `normal` | Linear; RGB OpenGL tangent-space +X/+Y/+Z, A unused |
| `orm` | Linear; R ambient occlusion, G roughness, B metallic, A unused |
| `customization` | Linear; R primary, G secondary, B accent tint weight, A unused |
| `condition` | Linear; R wetness, G salt/dirt, B abrasion susceptibility, A unused |

The integrated-GPU Standard tier uses 1024×1024 maps for the three hero atlases and 512×512 for course trim and reef. The optional High tier doubles those dimensions to 2048×2048 and 1024×1024 and is selected by the in-game High graphics setting. Both tiers use VRAM compression and mipmaps. A missing High map falls back to its Standard counterpart; a missing Standard map retains the authored material fallback.

The scripts write reproducible `.blend` sources to `tools/blender/source/` and runtime `.glb` files to `godot/assets/models/`. Blender sources intentionally stay outside `godot/`; otherwise Godot redundantly launches Blender during its own import scan.

The windsurfer manifest records total and board-only triangle counts, Blender-axis board bounds, semantic board mesh names, material families, and a SHA-256 of both the generator and exported GLB. The authored board remains below the 27,000-triangle hero ceiling and contains no collision geometry; Godot continues to own deterministic collision and the procedural fallback. After replacing a GLB, force Godot's editor import before focused tests if the local `.godot/` cache still points to the prior artifact:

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


The hero's sail trails aft of the mast (Blender -Y, Godot +Z). Its canopy has
shared subdivisions for runtime pressure deformation. `PoseLeft/Right` joint
anchors and `BoomPort/StarboardFront/BackTarget` grip anchors survive GLB export
and let `RiderPresentation` pose connected limbs without stretching the geometry.
The shorter rider arms and lower boom are authored together; keep these anchors
aligned when refining either. The existing board geometry and collision owner
are retained.

The rider's visible boots are `RiderLeftFoot` and `RiderRightFoot`, using the
`RiderWetsuit` material. Their centers sit 0.02 m below `PoseLeftFoot` and
`PoseRightFoot`, with 0.09 m lateral, 0.16 m fore/aft, and 0.07 m vertical
half-extents so the soles rest just above the deck. Blender +Y maps to Godot -Z:
the authored foot anchors are staggered at Blender Y -0.32 and -0.78 (Godot Z
0.32 and 0.78). Both leg chains are approximately 0.78 m and both arm chains
approximately 0.75 m; preserve these equal lengths and all twelve pose-anchor
names when refining the rider.
