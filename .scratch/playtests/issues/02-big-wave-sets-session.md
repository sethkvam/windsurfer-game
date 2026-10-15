# 02: Playtest Big Wave Sets

State: open
Status: ready-for-human
Category: enhancement
Created: 2026-10-04
Blocks: [A21](../../architecture-review/issues/21-big-wave-condition.md)

## What to do

One hands-on session of about 20 minutes. It closes out
[A21](../../architecture-review/issues/21-big-wave-condition.md), whose code
and headless replays are done, and decides whether breaking surf is the next
step. Background, controls and numeric evidence are in
[Big Wave Sets](../../../docs/big-wave-sets.md).

## Setup

- [ ] Run `./go.sh` from the repo root. Choose **Freeride**.
- [ ] Settings → Sea condition → **Big Wave Sets**. Allow 12 seconds for the
      sets to build.

Controls: A/D steer, W/S push the sail away or pull it in, R resets, V
switches camera.

## 1. Reading the sets

- [ ] Compare Rolling Swell with Big Wave Sets from the same open-water spot.
      Wait through a lull and a stronger set (about 74 seconds apart).
- [ ] Do the bright crest lines and darker leading faces show where a crest is
      and which way it travels, early enough to choose a line?

Score 1–5: warning time ___ · crest readability ___ · sense of scale ___

## 2. Riding the faces

- [ ] Take a slow climb, a diagonal line across a face, and a descending run.
- [ ] Take a crest head-on at speed, once easing the sail first and once not.
      How do the launch and landing feel?

Score 1–5: climbing ___ · descending ___ · launch/landing ___ · challenge ___

## 3. Recovery and camera

- [ ] Let a wipeout recover on a face, then confirm steering and sail input
      work again.
- [ ] Repeat in Chase, First Person, and with Reduced motion on. The camera
      should never dip under the water.

Result: recovery usable? yes / no · camera problems ___

## 4. Near islands and the reef (A29)

The long swells now shoal to calm water over the last 40 m before each island
and the boundary reef. Since 2026-10-13 a sandy shelf with caustics shows
under that calm water ([Visuals 03](../../visuals/issues/03-shallow-shelves.md)).

- [ ] Sail from open water toward Home Island and toward the reef. Does the
      calming read as shallow, sheltered water rather than waves vanishing?
- [ ] Sail into the island shore and a reef shelf on purpose. You should bump
      off and sail away, never get held under or ride a crest over land.

Result: shoaling looks natural? yes / no · ever pinned? yes / no

## 5. Persistence and fallbacks

- [ ] Switch to Flat Water and wait 12 seconds: the sea should settle fully.
- [ ] Restart the game: the saved sea choice persists.
- [ ] Start a bot event (Gale Run solo): the Big Wave Sets stay, and the bot
      sails them too. Leaving the event keeps Big Wave Sets.
- [ ] In a solo Storm Crown on Big Wave Sets (A31), the pickups bob on the
      swell and the purple crown ring follows the crests and troughs under it,
      never buried in a face or hanging over a trough.
- [ ] If a second machine is available: host on Big Wave Sets and join from a
      client set to Flat Water. The client should ride the host's sets (its
      status shows "Host's sea: Big Wave Sets"), with no more rubber-banding
      than on flat water. Leaving restores the client's Flat Water.
      (A48) If the client is on a slower link than LAN (Wi-Fi across a
      building, or a hotspot), its board should ride the same crests the
      host's screen shows for it, not a fraction of a second behind.

## Acceptance criteria

- [ ] Every section above has scores or a result recorded under `## Comments`.
- [ ] A21 gets a dated comment with the findings and is either closed or set to
      `Status: ready-for-agent` with the specific tuning changes wanted.
- [ ] Decide whether curling crests and whitewater (breaking surf) are worth
      building next, and file them under the architecture review if so.

## Comments
