# Claude's build prioritization thoughts

Captured on 2026-10-03 from a review of the open `.scratch/` issues and the
[architecture review's feature ideas](../../docs/ARCHITECTURE_REVIEW.md#feature-ideas).
This is a recommendation, not a set of blocking edges; each issue file holds its
own state.

## Do first: bugs players can hit now

1. **[A24: Recovery can get stuck with the rider and rig on opposite sides of the mast](../architecture-review/issues/24-recovery-rig-deadlock.md).**
   If you wipe out partway through a tack, recovery can leave the rider on the
   wrong side of the mast. The sail stays near 0° and the board drifts backward
   until you reset. Bots already run into this, and players can too because they
   share the same stance code. It's small, it's a bug that ends a session, and
   you can reproduce it with the headless rider sim and a bot probe.

2. **[Animation Lab 01: Trick poses don't mirror by tack](../animation-lab/issues/01-trick-tack-mirroring.md).**
   Sail Grab leans into the rig on port but away from the sail on starboard, so
   it looks wrong on half of all jumps. It also affects every trick, so fixing it
   first saves rework in A25.

3. **[A25: Rider arms and legs look unnatural](../architecture-review/issues/25-rider-limb-presentation.md).**
   Players see this on every frame. Decide on the approach with renders before
   writing code. Lean toward the runtime fixes (pole vectors, no stretching of
   limb segments, IK-driven limbs during tricks with blending) rather than
   re-authoring the Blender rider, since the Animation Lab can now check them on
   both tacks.

## Next: features that already have what they need

4. **[A17: Ghost replays of your best Windward Circuit lap](../architecture-review/issues/17-ghost-replays.md).**
   The rider sim already runs headless and is driven by `RiderIntent`, so a ghost
   is just a recorded intent stream plus the weather seed, a few KB each. Little
   work for a lot of replay value, and it yields a deterministic regression
   fixture for physics changes as a side effect.

5. **Daily seeded conditions with a local best per seed** (part of
   [A19](../architecture-review/issues/19-later-feature-ideas.md)). A natural
   follow-on to ghosts: everyone gets the same wind each day, and you race your
   own ghost on that seed.

6. **Visible gusts** (part of [A19](../architecture-review/issues/19-later-feature-ideas.md)).
   Darken the water where the gust band in `WindField` is travelling. Right now
   gusts are invisible, so their effect on handling feels random. Showing them
   turns them into something to read and plan for, which is what a sailing game
   is about.

## Bigger bets

7. **[A21: Big-wave condition](../architecture-review/issues/21-big-wave-condition.md).**
   The most distinctive feature on the list. It's already scoped with the owner,
   and its prerequisite (A1) is closed. Do it after A24 and A25 so recovery and
   rider poses hold up on steep wave faces.

8. **[A11: Sync weather and the simulation clock in multiplayer](../architecture-review/issues/11-multiplayer-weather-clock.md).**
   Only needed if multiplayer matters soon. It's also what removes the
   flat-water lock in multiplayer, so big waves would need it to work online.

## New ideas

- **[Planing feedback](../game-feel/issues/01-planing-feedback.md).** When the
  board gets onto the plane, add a distinct sound and spray change, a slight
  camera pull-back, and controller rumble (rumble is already on the backlog's
  polish list). Planing is the payoff moment in windsurfing, and feedback here
  makes trimming the sail feel rewarding.
- **[Pump to plane](../game-feel/issues/02-pump-to-plane.md).** A timed
  sail-pumping input that helps you onto the plane in light wind. It adds skill
  to light-wind conditions, and the rider sim can support it without new
  systems.
- **[Short skill challenges built on ghosts and seeds](../game-feel/issues/03-skill-challenges.md).**
  For example: "carve-gybe without dropping off the plane", "clear 3 gates in a
  gust." These reuse the course, ghost and seed systems and give new players
  goals after the tutorial.

## Leave for later

A12, A13 and A14 (caching, telemetry, splitting the HUD) and A15 (running tests
in one process) are only worth doing when they're blocking something else. Hold
off on courses as data until a second course is being added.

**Suggested next PR:** A24, then tack mirroring. Both are tightly scoped, both
are bugs players hit, and both clear the way for limb polish and big waves.

## Update 2026-10-05: build order for the rest of the backlog

A24, tack mirroring, A17, visible gusts, planing feedback, pumping and A21 are
built and wait on playtests 01 and 02. The remaining agent work runs in this
order:

1. **Bugs and foundations, in parallel.** A11 (multiplayer weather and clock),
   A28 (luffing route loop), A14 with A13 (HUD panels and telemetry), A15
   (single-process tests), A12 with A27 (caching, host cost). A14 moved up
   because photo mode, sail size and challenges all add HUD.
2. **A19 features.** Courses as data, daily seeds, sail size, photo mode; the
   owner chose all four.
3. **Built on those.** Skill challenges (game-feel 03) and draft free play
   (Animation Lab 03).
4. **Rider look.** A25 runtime limb fixes, then Animation Lab 02 phase shaping,
   then the agent-runnable parts of Animation Lab 04. A30 decides on
   re-authoring the Blender rider from A25's renders.
5. **Bots.** A18.
6. **Last.** A16 moves playtest evidence to Git LFS with a history rewrite,
   once no other branches are open.
