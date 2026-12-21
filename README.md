# Windfall

Windfall is an original native wind-powered board-sports game built in Godot. It combines deterministic wind, physically grounded windsurfing, explicit direct host/join networking, authoritative combat and bots, Gale Run, Storm Crown, complete Warboard matches, automatic water recovery, three selectable art directions, and an optional High-resolution graphics tier.

## Run Windfall

Requirements: Godot 4.7 or newer. From the repository root:

```bash
./go.sh
```

Validate the full native project:

```bash
./godot/scripts/validate.sh
```

See [godot/README.md](godot/README.md) for controls, physics details, visual profiles, and current scope.

Iterate on tricks, sailing turns and recovery in the native Animation Lab:

```bash
./animation-lab.sh
```

It includes synchronized reference/copy views, 24 motions, frame scrubbing,
slow playback, pose tuning and portable drafts. See [the Animation Lab guide](docs/animation-lab.md).

Work through the open playtest issues beside the running game, approving,
denying, scoring or commenting on each step:

```bash
./playtest-studio.sh
```

Answers are written straight into the issue files. See [the Playtest Studio guide](docs/playtest-studio.md).

While playing, press F1 to start a coding agent on a note with a screenshot. See [the feedback chat guide](docs/feedback-chat.md).

First-session playtests can be recorded anonymously and locally from the
activity selector. See [godot/docs/FIRST_SESSION_PLAYTEST.md](godot/docs/FIRST_SESSION_PLAYTEST.md)
for the no-coaching protocol and evidence threshold.

## Repository layout

- `godot/` — native Godot project, physics, world, presentation, and headless tests.
- `tools/blender/` — reproducible Blender source scenes, GLB generators, and the audited project-scoped MCP setup.
- `tools/audio/` — generator for the adaptive music stems and surf bed.
- `go.sh` — root launcher for the Godot project.

Blender is an authoring tool only; it is not required to run the game. See [tools/blender/README.md](tools/blender/README.md) to rebuild the checked-in Godot assets.

## Licence

MIT; see [LICENSE](LICENSE). The rider's base body is generated from MakeHuman's CC0 base mesh, targets and rigs.
The textures, music, surf and other models come from the scripts in `tools/`.
