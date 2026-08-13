# Windfall

Windfall is an original wind-powered board-sports game explored through two parallel, runnable implementations:

- **Godot** is the native single-player sailing playground, with deterministic wind, physically grounded windsurfing including tacks and gybes, a timed seven-gate circuit, automatic water recovery, a dynamic action camera, reactive ocean/sail/contact effects, and three selectable art directions.
- **Web** is the browser multiplayer vertical slice, with shared client/server movement, combat, bots, open-world activities, and the Gale Run, Storm Crown, and Warboard modes.

The implementations share the same premise, but they are independent runtimes. Godot currently provides the deeper sailing simulation and native presentation; the web build remains the multiplayer and game-mode reference.

## Run the Godot version

Requirements: Godot 4.7 or newer. From the repository root:

```bash
./go.sh
```

Validate the full native project:

```bash
./godot/scripts/validate.sh
```

See [godot/README.md](godot/README.md) for controls, physics details, visual profiles, and current scope.

## Run the web version

Requirements: Node.js 20 or newer, npm 10 or newer, and a WebGL 2 browser.

```bash
cd web
npm install
npm run dev:all
```

Open <http://localhost:5173>. See [web/README.md](web/README.md) for multiplayer setup, controls, architecture, validation, and limitations.

## Repository layout

- `godot/` — native Godot project, physics, world, presentation, and headless tests.
- `web/` — self-contained Vite client, Node WebSocket server, shared simulation, tests, and web documentation.
- `tools/blender/` — reproducible Blender source scenes, GLB generators, and the audited project-scoped MCP setup.
- `go.sh` — root launcher for the Godot project.

Blender is an authoring tool only; it is not required to run either game. See [tools/blender/README.md](tools/blender/README.md) to rebuild the checked-in Godot assets.

## Validate everything

```bash
./godot/scripts/validate.sh

cd web
npm run test
npm run typecheck
npm run build
```
