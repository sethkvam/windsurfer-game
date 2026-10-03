# Animation Lab workstream handoff

Updated 2026-10-02. Start the next session with the companion
[initialization prompt](animation-lab-next-agent-prompt.md).

## Outcome and next milestone

Windfall has a native Godot Animation Lab for comparing and tuning tricks and
common rider motions, inspired by this
[editor reference](https://x.com/trq212/status/2105849295580889208).
The first animation has now been carried end to end: a **reworked Sail Grab**
was tuned in the lab, exported to the runtime profile, and verified in actual
gameplay and the full regression suite. See [Adopted Sail Grab](#adopted-sail-grab).

The recommendations at the end are prospective work, not completed features.

The [Local Markdown issues](../.scratch/animation-lab/README.md), captured on
2026-10-03, hold the current state of the four remaining follow-ups. Use them
when selecting work or recording new verification evidence.

## Resume the correct working tree

| Item | State at this handoff (2026-10-02) |
| --- | --- |
| Worktree | `/Users/kvams/.t3/worktrees/windsurfer-game/t3code-cddca1b2` |
| Branch | `t3code/cddca1b2` |
| Base HEAD | `d2da8ab` — `main` after merging the lab (PR #14) |
| Engine verified locally | `4.7.2.stable.mono.official.ed1daf0bf` |
| Delivery | Sail Grab milestone is working-tree changes only; no commit, push, or PR |

The lab itself is committed on `main`. **The Sail Grab milestone is
uncommitted:** the runtime profile, repaired lab test, new gameplay trial,
`validate.sh` entry, these docs, and `docs/playtests/animation-lab/sail-grab/`.
A fresh worktree also needs `./go.sh --headless --editor --import --quit`
before scripts resolve global classes.

## Read first and locate the implementation

Read the current [implementation contract](../godot/docs/IMPLEMENTATION_CONTRACT.md),
then the [operator guide](animation-lab.md). The older general
[`HANDOFF.md`](HANDOFF.md) is historical context; its older architecture and
pending-milestone sections are not the current lab specification.

| File | Responsibility |
| --- | --- |
| [`animation-lab.sh`](../animation-lab.sh) | Native scene launcher through `go.sh` |
| [`animation_lab.gd`](../godot/tools/animation_lab/animation_lab.gd) | Two viewports, editing, cameras, transport, resource persistence, capture |
| [`catalog.gd`](../godot/tools/animation_lab/catalog.gd) | 23 supplied-state scenarios, phases, and frame sampling |
| [`replay.gd`](../godot/tools/animation_lab/replay.gd) | Fixed-step replay and deterministic reset/seek |
| [`timeline.gd`](../godot/tools/animation_lab/timeline.gd) | Phase timeline and supplied board-height curve |
| [`studio.gd`](../godot/tools/animation_lab/studio.gd) | Offscreen renderer: captures, filmstrips, variant grids, trails; stage and camera presets |
| [`lab_sheet.gd`](../godot/tools/animation_lab/lab_sheet.gd) | Command-line filmstrip / variant grid |
| [`rider_animation_tuning.gd`](../godot/player/rider_animation_tuning.gd) | Shared Resource schema, controls, and finite/range validation |
| [`rider_animation_defaults.tres`](../godot/player/rider_animation_defaults.tres) | Resource preloaded by the runtime and lab; default scalars plus the adopted Sail Grab offsets |
| [`rider_stance.gd`](../godot/physics/rider_stance.gd) | Shared pose/contact solution; consumes tuning |
| [`rider_presentation.gd`](../godot/player/rider_presentation.gd) | Mesh rendering, standalone preview reset, and preview shader time |
| [`animation_lab_test.gd`](../godot/tests/animation_lab_test.gd) | Replay, copy isolation, resource round-trip, and editor lifecycle checks |
| [`capture_animation_lab.gd`](../godot/tests/capture_animation_lab.gd) | Native render sweep and capture bundles |
| [`trick_trial.gd`](../godot/tests/trick_trial.gd) | Intent-driven air tricks (`--trick=`, default Sail Grab) through the real game; headless check in `validate.sh`, optional rendered captures |

## Implemented behavior

- Reference and working copy use independent, deeply duplicated tuning resources.
  Pinning replaces the reference; reset copies the reference back into the draft.
- The library covers sailing, both tacks and gybes, cancelled tack, jump/landing,
  180/360/720 spins, forward/back loops, four named tricks, three grind balances,
  and both wipeout/recovery directions. See the operator guide for the full list.
- Transport supports phase jumps, 60 Hz scrubbing, frame steps, looping, and
  0.1–2× playback. Space/arrow/Home shortcuts respect focused text/numeric fields.
- Synchronized Orbit/Side/Front/Top/Close cameras, drag orbit, scroll zoom, rig
  tracking, authored/fallback rigs, and all three art styles are available.
  Full loops use an open studio so the floor cannot occlude the inverted sail.
- Global controls tune torso response, limb/body expression, step duration/lift,
  and recovery arc/cadence/response. Per-pose additive XYZ rotations cover body
  and four limbs. `Airborne` is shared by jumps/spins/flips; `Grind` is shared by
  all three rail balances. Global edits therefore require broader inspection.
- Save draft writes `user://animation-lab-draft.tres`. Load and Export use `.tres`
  files. Saving/loading is explicit; restarting does not restore a draft.
- Capture writes a PNG, working `.tres`, reference `-reference.tres`, and JSON
  containing clip, tick, FPS, rig, style, and camera settings. JSON is metadata;
  there is no automatic capture-bundle import or camera-restoration command.

## Ownership and evidence boundaries

`RiderSim` owns authoritative movement, tricks, recovery timing, and its
`RiderStance`. `WindSurfer` is the scene adapter and binds that stance into
`RiderPresentation`. A bound presentation renders the stance without advancing
or mutating it. The standalone lab presentation owns and advances its own stance.
Follow the live contract when older documentation describes earlier ownership.

Stance tuning participates in contact, supported-foot load, roll moment, and
fall decisions. An animation resource can affect gameplay physics. Preserve
headless/displayed consistency and the `RiderIntent` input seam.

The lab supplies synthetic `RiderStance.Frame` facts. It reuses the real stance,
contact solver, meshes, controller rotation rates, and recovery durations, but
its flight heights and events are scripted. It does not exercise player input,
flight physics, scoring, or rail acquisition.

Replay warms up for 45 ticks and advances at 60 Hz. Backward seeks reset stance,
contact/joint history, and wind cues before replaying. Meshes/shaders are reused.
The preview clock drives sail/windsock shaders; normal gameplay retains `TIME`.
Preserve the fixes that reset board height before rig initialization, clear a
queued seek on clip change, and keep the playhead stable during tuning edits.

## Pipeline from a draft to gameplay

1. Launch `./animation-lab.sh` in this worktree. Keep an original reference and
   save a baseline capture bundle before editing.
2. Tune one motion. Inspect entry, held pose, release, and landing at normal
   speed and in close view. Save/export the candidate and capture its comparison.
3. Optionally A/B the draft in real gameplay before adopting it:
   `trick_trial.gd -- --profile=<draft.tres>` swaps the stance tuning for
   that run only (Sail Grab only; other motions need their own scenario).
4. Export the reviewed candidate to
   `godot/player/rider_animation_defaults.tres` and inspect the exact Git diff.
   Parameter changes need no Blender rebuild.
5. Restart `./go.sh` from this worktree. The resource is preloaded; an existing
   game process does not hot-reload the exported candidate.
6. Exercise the actual trick, release, landing, and return to sailing. Compare
   normal gameplay and close views. Run relevant checks and the complete
   validation suite after changing the shared runtime profile.
7. Keep selected before/after evidence and record the profile, reproduction
   steps, results, and limitations. Commit/push only when requested.

## Adopted Sail Grab

**Problem in the original pose.** In the lab and in gameplay, the held Sail
Grab was hard to tell apart from a plain jump. The base pose rotates the left
arm −58° about X, which drops the left hand to the hip; the torso, legs and
right hand keep the plain jump pose. Nothing visibly reached the sail.

**Change.** The left hand now leaves the boom and reaches up to the mast/luff
above it, while the torso leans into the rig. The right hand stays on the boom.
Only two Sail Grab per-pose offsets changed; every global parameter keeps its
default:

```text
pose_offsets = { "Sail Grab": { "body": Vector3(0, 0, -15), "left_arm": Vector3(90, 0, -70) } }
```

Earlier candidates were rejected for these reasons. Raising the arm alone
(X +60…+90) curled the rigid bent forearm onto the helmet. Reaching across the
body folded the arm against the chest. Yawing the torso pulled the right hand
off the boom. The only edit of the existing global controls rejected outright
was arm scale, because it changes every trick pose.

**Exactly which profile the game used.** Gameplay runs without `--profile`
loaded the preloaded `res://player/rider_animation_defaults.tres`. Each trial
JSON records the path, `runtime_default: true`, and the offsets above. The
resource is preloaded, so each check started a new Godot process.
`git diff` shows the `pose_offsets` block plus Godot 4.7 serializer header
changes (`load_steps` dropped; generated ext-resource id).

### Reproduce

```bash
# Lab comparison: Load… the original, Use copy as reference, then Load… the
# runtime profile. Inspect Sail Grab in Close view: Launch → Express → Land.
git show d2da8ab:godot/player/rider_animation_defaults.tres > /tmp/sail-grab-original.tres
./animation-lab.sh

# Gameplay, intent-driven: 3 realism modes × both tacks, headless (~2 s).
./go.sh --headless --script res://tests/trick_trial.gd -- --output-dir=/tmp/sail-grab
# Rendered gameplay captures (entry/hold/release/landing/sailing), one mode.
./go.sh --audio-driver Dummy --script res://tests/trick_trial.gd -- \
  --mode=1 --view=close --output-dir=/tmp/sail-grab-close   # or --view=normal
# A/B any draft without adopting it.
./go.sh --headless --script res://tests/trick_trial.gd -- --profile=/path/draft.tres
```

`trick_trial.gd` drives the real `WindSurfer`, `RiderSim`,
`TrickController` and `GameEvents` scoring. **Staged conditions:** steady
11 m/s wind with no gusts or turbulence, flat sea, and an 8 m/s start on a 25°
port reach. The starboard case first completes a real tack by steering to 155°.
**Inputs:** steering, a player-like sheet trim toward attached flow, and
`jump`/`grab_left`, all entering through `RiderIntent` with
`reads_local_input = false`. Grab begins 6 ticks after takeoff and releases on
the way down above 0.45 m clearance. There are no forced events. Profile and
input persistence are disabled. Each case must hold a scoring grab, release
before touchdown, show the stance pose, land cleanly with a "Sail Grab" label
and no bail or wipeout, and regrip with two feet and two hands within 1 s. It
must also keep sailing at 2 m/s or faster, and the two tacks must take off
with opposite rider sides.

### Results (2026-10-02, Godot 4.7.2, macOS / Apple M3 Pro, OpenGL Compatibility)

| Evidence | Result |
| --- | --- |
| Lab, original vs adopted ([sequence close](playtests/animation-lab/sail-grab/sail-grab-sequence-close.png), [back](playtests/animation-lab/sail-grab/sail-grab-sequence-back.png); top row original) | Entry by tick 56, hold 62–140, release 150, landing/settle 158–190 match the original from touchdown on |
| Lab bundles ([authored](playtests/animation-lab/sail-grab/sail-grab-authored-hold.png), [fallback](playtests/animation-lab/sail-grab/sail-grab-fallback-hold.png)) | PNG + working `.tres` (= adopted) + `-reference.tres` (original) + JSON, tick 90, Close camera |
| Adjacent motions, exact transform comparison | All 23 clips × both rigs × every tick: only `sail_grab` changes. Post-release residual decays from 16 mm at touchdown to 0.3 mm 0.5 s later and under 0.01 mm by settle |
| Gameplay A/B, headless ([original](playtests/animation-lab/sail-grab/trial-original.json), [adopted](playtests/animation-lab/sail-grab/trial-adopted.json)) | 6/6 PASS each, about 2.1 s. Same events, labels, scores (408–440) and landing ticks. Sail angle while grabbing differs by 0.004 rad or less and end speed by 0.22 m/s or less. On starboard, hold-phase rig-contact roll moment drops from 39–53 N·m to 0 and regrip comes 10 ticks earlier (see gaps) |
| Gameplay rendered, Balanced mode ([close](playtests/animation-lab/sail-grab/trial-rendered-close-adopted.json), [normal](playtests/animation-lab/sail-grab/trial-rendered-normal-adopted.json)) | 2/2 PASS per view, 22.4 s each at real time. Port hold [original](playtests/animation-lab/sail-grab/gameplay-port-close-hold-original.png) vs [adopted](playtests/animation-lab/sail-grab/gameplay-port-close-hold-adopted.png), [release](playtests/animation-lab/sail-grab/gameplay-port-close-release-adopted.png), [sailing](playtests/animation-lab/sail-grab/gameplay-port-close-sailing-adopted.png), [starboard hold](playtests/animation-lab/sail-grab/gameplay-starboard-close-hold-adopted.png), normal camera [port](playtests/animation-lab/sail-grab/gameplay-port-normal-hold-adopted.png) / [starboard](playtests/animation-lab/sail-grab/gameplay-starboard-normal-hold-adopted.png). JSON screenshot names are the pre-rename `mode1-…` files |
| Focused lab test, adopted profile | PASS, 46 cases in **10.00 s** (4.80 s authored, 4.25 s fallback); also passed on the original profile, 10.22 s |
| Native capture sweep, adopted profile | 27 captures in **5.46 s**. `planing` differs between runs (spray); other captures repeat exactly |
| Full regression, adopted profile | All 59 scripts (58 + `sail_grab_trial`), the six-case rolling-swell replay (no invariant errors) and main-scene smoke passed. See the note below |

**Full-suite note.** `./godot/scripts/validate.sh` passed the first 35 scripts.
It then stopped at `animation_lab_test` because the wrapper ran Godot inside
the agent sandbox, which cannot write the macOS per-user temp directory
(`/var/folders/…`). The same test passes when Godot runs unsandboxed. The
remaining 24 scripts, the input replay and smoke then ran as bare Godot
commands with the same arguments, taking 102 s of wall time including agent
turnaround. There is no single uninterrupted suite time for this profile. Rerun
`./godot/scripts/validate.sh` in a normal terminal to get one.

**Evidence classes.** All results above are agent-operated automation and
rendering. Lab frames are supplied-state replays. Gameplay trials are real
simulation with scripted intents in staged wind and sea. There is no human
controller feedback or independent animation-quality review yet.

### Remaining gaps

- **Trick poses are not mirrored per tack.** Trick poses are authored in rider
  space and ignore the stance side. In the air the rider stays on the same
  board side whether the sail is to port or starboard; the original pose did
  this too. On port the new lean goes into the rig. On starboard it leans away
  from the sail, though the raised arm still reads at gameplay distance.
  Mirroring trick poses by `stance_side` in `RiderStance` is a code change
  that affects every trick. Verify it with both-tack gameplay renders.
  Tracked as [01: tack mirroring](../.scratch/animation-lab/issues/01-trick-tack-mirroring.md).
- The Sail Grab entry blends in over about 6 ticks because of torso response
  12. Shaping entry, hold and release needs the curve work below.
  Tracked as [02: phase and transition controls](../.scratch/animation-lab/issues/02-phase-transition-controls.md).
- Human playtest of the grab with keyboard and gamepad (button feel, timing).
- Rendered gameplay covered Balanced mode only. Headless gameplay covered all
  three realism modes.
  Both gaps are tracked in [04: verification](../.scratch/animation-lab/issues/04-animation-lab-verification.md).
- Native rendering used to stall on `frame_post_draw` when the window stopped
  presenting. Lab captures, filmstrips, variant grids and `trick_trial.gd`
  frames now draw with `RenderingServer.force_draw(false)` and read their own
  viewports instead (see Animation studio upgrades).

## Animation studio upgrades (2026-10-02)

Added on branch `t3code/animation-studio-upgrades`, stacked on the Sail Grab
branch. The [operator guide](animation-lab.md) describes each control.

| Item | Where |
| --- | --- |
| Hand/foot targets with drag handles, Pin, X/Y/Z fields | `RiderAnimationTuning.limb_targets`; `RiderStance._update_trick_rider_pose` reaches and records `limb_endpoints`/`active_pose`; `RiderPresentation._reach_trick_limbs` bends authored limbs; lab handles |
| Port/Starboard staging | `Catalog.on_tack`, lab toolbar |
| Filmstrip, variant grid, window-independent capture | `studio.gd` (offscreen SubViewports + `force_draw`), lab header, `lab_sheet.gd` CLI |
| Play in game | `tests/trick_trial.gd` (was `sail_grab_trial.gd`; `--trick=`, `--tack=`) |
| Open capture bundle | `open_capture`; JSON schema `animation-lab-capture/v2` adds `side` and physics |
| Rig roll / sail gap readouts | `Replay` calls `RigBodyContact.load_support` and the new `clearance` |
| Ghost reference + motion trails | lab toolbar |

A profile without `limb_targets` produces exactly the previous stance (the
focused lab test and all trick trials pass unchanged). A target does change
`_posed_joints`, and with it contact and recovery entry, so adopt one only after
the trick trial and full validation.

Verification (agent-operated, Godot 4.7.2, Apple M3 Pro): focused lab test PASS
in 10.96 s with new target/tack/readout/bundle checks; `trick_trial` PASS for
all 8 tricks × both tacks in Balanced (≈1.1 s each) and Sail Grab 6/6 in 2.23 s;
native capture sweep 27 bundles in 8.43 s through the offscreen path; CLI
filmstrip (2 profiles × 5 phases × 3 cameras) in 1.45 s; synthetic native
handle drag set and reached a target at about 50 ms per drag frame. Not
verified: a real hidden/occluded window (no way to occlude it from the agent
session), the rendered Play-in-game launch from the button, and human use of
the drag handles.
These outstanding checks are tracked in [04: verification](../.scratch/animation-lab/issues/04-animation-lab-verification.md).

## Earlier lab verification

The lab implementation session recorded these results on the original
profile: [full validation](playtests/animation-lab/validation.txt) passed in
72.83 s, the [focused lab test](playtests/animation-lab/lab-checks.txt) in
10.87 s, and the [native capture sweep](playtests/animation-lab/render-checks.txt)
in 5.47 s. A native UI exercise also passed. Five bundles from that session
remain in `docs/playtests/animation-lab/`. The fresh results above supersede
them for the adopted profile.

## Commands and environment notes

Run from the worktree root:

```bash
# Inspect before editing; import if generated Godot state is missing.
git status --short
./go.sh --version
./go.sh --headless --editor --import --quit

# Native lab and actual game (launch separately).
./animation-lab.sh
./go.sh

# Focused replay/editor checks.
./go.sh --headless --log-file /tmp/animation-lab-test.log \
  --script res://tests/animation_lab_test.gd

# Native render capture sweep.
./go.sh --audio-driver Dummy --log-file /tmp/animation-lab-capture.log \
  --script res://tests/capture_animation_lab.gd -- /tmp/animation-lab

# Intent-driven Sail Grab in the real game (see Adopted Sail Grab for options).
./go.sh --headless --script res://tests/trick_trial.gd

# Full validation after runtime changes; whitespace check before handoff.
./godot/scripts/validate.sh
git diff --check
```

Native Godot exited 134 inside the managed sandbox; the approved exact native
command succeeded with host graphics access. Full validation includes localhost
network tests. Use the environment's narrow approval mechanism if blocked. In
the Claude sandbox, Godot runs unsandboxed only when invoked bare (absolute
binary path, no `cd`, pipes or wrapper scripts). Run through `validate.sh`, it
stays sandboxed and `animation_lab_test` cannot write the macOS temp directory.
The focused headless log contains a macOS certificate lookup warning followed
by PASS/exit 0; distinguish that from script or assertion failures. A native
file dialog also encountered a user-data permission notice; explicit project or
temporary export destinations worked.

Prefer the existing Godot built-ins and check official documentation compatible
with the installed engine before adding APIs. No new runtime packages were
introduced. Follow applicable AGENTS instructions and use `$progress-check` for
long work; report measured step/batch times. Spawn agents only with explicit
authorization under the active instructions.

## Later recommendations

Consider mirroring trick poses by tack first (see gaps), since it decides
whether a lean goes into or away from the sail.

The lab's **Play in game** button now runs any of eight air tricks through
`trick_trial.gd` with the working copy. A free-play launch (the normal game with
a draft profile) still does not exist.
Tracked as [03: draft free play](../.scratch/animation-lab/issues/03-draft-free-play.md).

Then evaluate entry/hold/release weighting, using Godot `Curve` resources if
they fit the requirement and keeping authoritative timing in `RiderSim` and
`TrickController`. The current editor changes pose offsets and shared response
parameters, not editable keyframes or per-phase curves. Follow with common
jump/landing and tack/gybe transitions before more complex signature tricks.
These are ordered recommendations, not a request to implement the entire backlog.
