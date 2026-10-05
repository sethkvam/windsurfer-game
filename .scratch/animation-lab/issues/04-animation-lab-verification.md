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
- [ ] Inspect rendered Sail Grab gameplay in Accessible and Simulation modes, retaining the existing Balanced evidence as its baseline.
- [ ] Verify capture, filmstrip, and variant-grid output while the native window is genuinely hidden or occluded.
- [ ] Use the actual Play in game button to launch a rendered gameplay trial and verify that it uses the working profile.
- [ ] Record human use of the drag handles and the resulting saved/loaded tuning.
- [ ] Use **Play freely** ([03](03-draft-free-play.md)) to try an edited Sail Grab with real input through entry, hold, release, landing and the return to sailing, then close 03.
- [ ] Append results, evidence paths, and any newly discovered follow-ups here, distinguishing human observations from scripted and synthetic checks.

## Blocked by

The current gaps can be checked against the existing profile and controls. Future profile or control changes may need their affected checks repeated.

## Comments

2026-10-03: Captured at the owner's request. Human input-device feedback and animation-quality review are still pending; the capture fix itself is already implemented.

2026-10-05 — Triage: the agent-runnable parts (Accessible and Simulation renders, the Play in game button path, hidden-window capture) are done in the animation wave. Keyboard/gamepad feel, drag-handle use and quality judgement need the owner.
