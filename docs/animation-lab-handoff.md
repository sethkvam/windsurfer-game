# Animation Lab workstream handoff

Updated 2026-10-02. Start the next session with the companion
[initialization prompt](animation-lab-next-agent-prompt.md).

## Outcome and next milestone

Windfall now has a native Godot Animation Lab for comparing and tuning tricks
and common rider motions. The suite requested from this
[editor reference](https://x.com/trq212/status/2105849295580889208)
is implemented locally. The shared runtime tuning resource still contains the
original values; **no animation improvement has been promoted into gameplay**.

The recommended next milestone is one polished **Sail Grab**, carried through
lab comparison, resource export, real gameplay, and regression verification.
That establishes the delivery workflow before expanding the editor. The user
asked for this handoff after discussing next steps; the recommendations below
are prospective work, not already completed features.

## Resume the correct working tree

| Item | State at handoff |
| --- | --- |
| Worktree | `/Users/kvams/.t3/worktrees/windsurfer-game/t3code-07ae5625` |
| Branch | `t3code/tricks-animation-suite` |
| Base HEAD | `1586191534c336158ac83baee0aa5cb8e40559bd` |
| Engine verified locally | `4.7.2.stable.mono.official.ed1daf0bf` |
| Delivery | Working-tree changes only; no commit, push, or PR |

**All lab implementation and evidence are uncommitted.** A new checkout from
HEAD will omit them. Resume in this worktree, inspect status, and preserve the
existing changes. The primary checkout at
`/Users/kvams/__projects/placeholder/windsurfer-game` is on a different branch.

Tracked modifications from this workstream:

- `README.md` and `godot/scripts/validate.sh`.
- `godot/physics/rider_stance.gd`.
- `godot/player/rider_presentation.gd`, `mast_windsock.gd`, and
  `sail_surface_material.gd`.

New files include `animation-lab.sh`, the three `docs/animation-lab*.md` guides,
`docs/playtests/animation-lab/`, the tuning script/resource, two test drivers,
and `godot/tools/animation_lab/` with their Godot UID files. Recheck the live
status before editing; this list is a handoff snapshot.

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
| [`rider_animation_tuning.gd`](../godot/player/rider_animation_tuning.gd) | Shared Resource schema, controls, and finite/range validation |
| [`rider_animation_defaults.tres`](../godot/player/rider_animation_defaults.tres) | Resource preloaded by the runtime and lab; original defaults today |
| [`rider_stance.gd`](../godot/physics/rider_stance.gd) | Shared pose/contact solution; consumes tuning |
| [`rider_presentation.gd`](../godot/player/rider_presentation.gd) | Mesh rendering, standalone preview reset, and preview shader time |
| [`animation_lab_test.gd`](../godot/tests/animation_lab_test.gd) | Replay, copy isolation, resource round-trip, and editor lifecycle checks |
| [`capture_animation_lab.gd`](../godot/tests/capture_animation_lab.gd) | Native render sweep and capture bundles |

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
3. Fix the default-dependent test assumptions described below before adopting
   the first resource with nonempty pose offsets.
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

## First follow-up: one Sail Grab end to end

Start with per-pose offsets and minimal global changes. The existing exaggerated
example demonstrates editing, not a proposed final pose. Define a concrete
visual improvement after viewing the baseline, then verify that the grip, body
silhouette, release, and transition back to sailing remain readable.

**Known test issue to fix first:** `animation_lab_test.gd` asserts
`baseline.pose_offsets.is_empty()`, `lab.reference.pose_offsets.is_empty()`, and
`lab.edited.pose_offsets.is_empty()` for independence/reset checks. Those pass
with today's defaults and will fail after legitimate tuning is adopted.
Compare against saved/deeply copied baseline values instead. Select test edits
that differ from the baseline within supported bounds; fixed example angles
can eventually equal a promoted default. Retain the isolation, reset,
round-trip, and visibly changed-pose assertions.

Use actual input or `RiderIntent` through `RiderSim` for repeatable gameplay
evidence. If existing drivers cannot reproduce Sail Grab, add only the small
scenario needed. The existing `rider_input_trials.gd` covers tacks/gybes,
reversal, and recovery; its six-case pass does not prove the Sail Grab pipeline.
Label staged starting conditions and forced events, and preserve the driver's
profile/input-persistence isolation.

Completion evidence for this milestone:

- A documented candidate and baseline with repeatable lab comparison.
- Real gameplay evidence of the intended trick through release and landing,
  identifying any staged setup and confirming which profile was loaded.
- Authored/fallback inspection and relevant adjacent motions; expand coverage
  across realism modes and both maneuver directions if shared tuning changes.
- Focused lab and full regression results for the adopted profile, with actual
  elapsed times; clear separation of rendered, automated, and human evidence.
- Updated operator/handoff notes explaining the final resource and remaining gaps.

## Recorded verification, with chronology

These results are from the implementation session, not fresh runs for this
documentation handoff. Godot 4.7.2 ran on macOS / Apple M3 Pro using OpenGL
Compatibility for native renders.

| Evidence | Result and scope |
| --- | --- |
| [Full validation log](playtests/animation-lab/validation.txt) | 58 regression scripts, six rolling-swell input cases, and main-scene smoke passed in **72.83 s**, using original tuning defaults |
| [Focused lab log](playtests/animation-lab/lab-checks.txt) | 46 replay cases: 23 authored + 23 fallback; exact seek/reuse equality, finite transforms, isolation, persistence, transport; **10.87 s** total (5.24 s authored, 4.63 s fallback) |
| [Native capture log](playtests/animation-lab/render-checks.txt) | 27 captures: 23 motions, two edited comparisons, two extra recovery phases; **5.47 s** |
| Native UI exercise | Pause, phase jump, keyboard frame step, Close camera, numeric pose edit, and export; saved left-arm X value was verified in the resource |

The full suite passed before the final preview reset/camera/label refinements.
Focused lab checks and native capture were rerun after reset/camera fixes; the
last selector-label adjustment was followed by native rendering. Do not describe
the prior full-suite run as a check of every final working-tree edit.

Five selected bundles are retained in `docs/playtests/animation-lab/`:
`edited-comparison`, `fallback-comparison`, `spin_720`, `recovery_port`, and
`storm_orbit`. Each includes PNG, both resources, and JSON. Temporary outputs
under `/tmp/windfall-animation-lab` may disappear. All checks were agent-operated;
there is no independent human animation-quality/controller-feel approval, and
no gameplay validation of a newly tuned production resource yet.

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

# Full validation after runtime changes; whitespace check before handoff.
./godot/scripts/validate.sh
git diff --check
```

Native Godot exited 134 inside the managed sandbox; the approved exact native
command succeeded with host graphics access. Full validation includes localhost
network tests. Use the environment's narrow approval mechanism if blocked.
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

After the first verified animation adoption, consider **Try draft in game**:
a process-local profile override that makes testing a draft easier. It does not
exist today; neither a launch flag nor a UI button has been implemented.

Then evaluate entry/hold/release weighting, using Godot `Curve` resources if
they fit the requirement and keeping authoritative timing in `RiderSim` and
`TrickController`. The current editor changes pose offsets and shared response
parameters, not editable keyframes or per-phase curves. Follow with common
jump/landing and tack/gybe transitions before more complex signature tricks.
These are ordered recommendations, not a request to implement the entire backlog.
