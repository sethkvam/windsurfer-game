# 04: Complete animation and lab verification

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-03
Source: [Remaining animation gaps](../../../docs/animation-lab-handoff.md#remaining-gaps) and [studio verification](../../../docs/animation-lab-handoff.md#animation-studio-upgrades-2026-10-02)

## What to verify

Close the documented human-feedback and rendered/UI coverage gaps for the adopted Sail Grab and the Animation Lab controls.

## Existing evidence

The handoff records scripted headless Sail Grab coverage for all three realism modes and both tacks. Rendered gameplay covered Balanced only. Lab capture, filmstrip, variant-grid, and synthetic handle-drag checks passed. The renderer's earlier frame_post_draw stall was addressed; a real hidden/occluded-window case still lacked verification.

## Acceptance criteria

- [ ] Record human keyboard and physical-gamepad feedback on Sail Grab button feel and timing, plus independent animation-quality observations.
- [x] Inspect rendered Sail Grab gameplay in Accessible and Simulation modes, retaining the existing Balanced evidence as its baseline.
- [x] Verify capture, filmstrip, and variant-grid output while the native window is genuinely hidden or occluded.
- [x] Use the actual Play in game button to launch a rendered gameplay trial and verify that it uses the working profile.
- [ ] Record human use of the drag handles and the resulting saved/loaded tuning.
- [ ] Use **Play freely** ([03](03-draft-free-play.md)) to try an edited Sail Grab with real input through entry, hold, release, landing and the return to sailing, then close 03.
- [ ] Append results, evidence paths, and any newly discovered follow-ups here, distinguishing human observations from scripted and synthetic checks.

## Blocked by

The current gaps can be checked against the existing profile and controls. Future profile or control changes may need their affected checks repeated.

## Comments

2026-10-03: Captured at the owner's request. Human input-device feedback and animation-quality review are still pending; the capture fix itself is already implemented.

2026-10-05 — Triage: the agent-runnable parts (Accessible and Simulation renders, the Play in game button path, hidden-window capture) are done in the animation wave. Keyboard/gamepad feel, drag-handle use and quality judgement need the owner.

2026-10-05 — Agent-runnable checks done; still `ready-for-human`.

This used the runtime profile *after* 02, which adds the Sail Grab entry/release
curves. Each check was a bare Godot 4.7.2 command on macOS / Apple M3 Pro,
OpenGL Compatibility.

**Scripted and synthetic checks (agent-run; no human observation):**

- **Accessible and Simulation renders** (`trick_trial --mode=0` / `--mode=2`).
  Both views (normal and close), both tacks.
  - Results: Accessible 4/4 PASS in 42.5 s, Simulation 4/4 PASS in 46.1 s,
    against the Balanced baseline of 4/4 in 42.2 s from the same run.
  - Each matches its headless counterpart exactly: takeoff, grab, landing and
    regrip ticks, labels, and scores of 440 port and 408–410 starboard.
  - Peak rig roll in the air: Accessible 65/52 N·m, Balanced 48/38,
    Simulation 0/0 (port/starboard).
  - Visually, the three modes show the same entry, hold (left hand to the mast
    on port, right hand on starboard), release, landing and sailing. I saw no
    mode-specific pose problem. The close camera still often looks through
    the sail at entry and landing; the hold frames are the clear ones.
  - Rows are Accessible, Balanced, Simulation; columns are entry, hold,
    release, landing, sailing:
    [port close](../../../docs/playtests/animation-lab-02/gameplay-port-close-modes.jpg),
    [starboard close](../../../docs/playtests/animation-lab-02/gameplay-starboard-close-modes.jpg).
    For the normal camera, columns are port hold, port release, starboard
    hold, starboard release:
    [normal-modes](../../../docs/playtests/animation-lab-02/gameplay-normal-modes.jpg).
  - The "release" frame (grab end + 3 ticks) still shows the grab pose.
    Gameplay keeps it until touchdown; see [05](05-lab-grab-release-timing.md).
- **Play in game, through the actual button.** A windowed run of the real
  `animation_lab.tscn`:
  - Setup: Sail Grab on the starboard tack, with a deliberately distinct
    working copy (entry 0.40 s Linear, `left_arm` X 70°).
  - The script emitted `_play_button.pressed`; there was no real mouse click.
  - The lab saved `user://animation-lab-play-in-game/working-copy.tres` and
    launched a rendered `trick_trial` child process (pid shown in the
    status).
  - It came back after 16.8 s with the status
    `In game · mode1-starboard · PASS · landed "Sail Grab" · peak rig roll 37 N·m`.
  - The report records that path with `runtime_default: false`. Its
    `pose_offsets` and `pose_phases` equal the lab's working copy, and so
    does the saved `.tres`. It captured all five frames.
  - [Lab window during the run](../../../docs/playtests/animation-lab-02/lab-window-phase-controls.jpg)
    shows the working copy and the new entry/release controls.
- **Minimized window.** In the same process,
  `DisplayServer.window_set_mode(WINDOW_MODE_MINIMIZED)` was set, followed by
  30 frames.
  - Godot then reported window mode 1 (minimized) and not focused.
  - Capture, filmstrip and variant grid (two variant `.tres`) all returned
    OK: 0.10 s, 0.42 s and 0.22 s. With the window visible they took 0.25 s,
    0.66 s and 0.24 s.
  - All three PNGs are **pixel-identical** to the ones rendered with the
    window visible (950×526, 2150×2776, 1750×976).
  - Each wrote its `.tres`, `-reference.tres` and JSON.

**Not verified:**

- Occlusion by another application's window. The agent sandbox can't open or
  script other apps.
- That the window physically went to the Dock. Only Godot's reported mode
  says so; no one watched the screen.
- A real mouse click on the button, rather than its `pressed` signal.

**Still needs the owner (unchanged):**

- Keyboard and gamepad feel of the Sail Grab.
- An animation-quality judgement. This now includes the quicker 0.18 s entry
  and the 0.12 s release that plays at touchdown (from 02).
- Drag-handle use with save/load.
- Play freely, then closing 03.

Probe script: git-ignored `godot/.godot/lab_window_probe.gd`; log in
`$TMPDIR/p04-lab/probe-log.txt`.

2026-10-05 — Added to the owner's checks after [05](05-lab-grab-release-timing.md),
[06](06-jump-takeoff-landing-torso.md) and [07](07-ease-tack-gybe-hand-transfers.md)
(all closed on measured criteria). In normal-speed play:

- **Grab release.** A grab now lets go when the button is released. Release a
  Sail Grab early in the descent: does its 0.12 s release read well in the
  air? Hold it to touchdown: does the landing still read cleanly?
- **Take-off.** Every jump now eases out of the sailing hang over 0.35 s
  (Airborne entry, Sine In-out). Is that responsive enough, or does the
  rider look late leaving the boom? Sheets:
  [gameplay jump](../../../docs/playtests/animation-lab-05-07/gameplay-jump-close.jpg),
  [lab Sail Grab](../../../docs/playtests/animation-lab-05-07/lab-sail-grab-takeoff-release-landing.jpg).
- **Touchdown.** The torso no longer snaps to centre on the landing frame.
  Confirm that no pop is visible on either tack.
- **Hands in tacks and gybes.** Mast hand transfers now speed up off the boom
  and slow onto the new grip. Do they read as natural, or still mechanical?

2026-10-14 — [A41](../../architecture-review/issues/41-run-animation-lab-through-rider-sim.md)
now drives the lab's tacks, gybes, cancelled tack, pumping and wipeouts through
a headless RiderSim, with longer clips (tack 7.5 s, gybe 6.0 s) and ADR 0001
phase markers. Please include them in the animation-quality look on both tacks.
Earlier lab captures of those clips show the old fixtures.

