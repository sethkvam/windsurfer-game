# 38: Stop a bot near land turning a slow bear-away back into a tack

State: open
Status: needs-info
Category: bug
Created: 2026-10-06
Source: found while fixing [A37](37-bot-slow-tack-loop.md)

## What happened

After A37, Gale Run bots still start about 90 tacks in 8 runs (of ~460)
within 5 s of a tack that failed. Most come from one place in
`BotPilot.input_for`: a slow bot within `TURN_HAZARD_M` of land or reef bears
away round downwind, and as soon as it reaches `TACK_MIN_SPEED_MPS` (4 m/s)
the "swing away from land" branch swaps the turn into a tack. The tack fails
at 4-5 m/s, the bot slows, bears away again and repeats every ~4.5 s (seen
for bot-4 at HomeIsland, gale offset 0, t = 58-107 s).

A second, rarer loop: in `tack_probe` (no collision world) one bot spent
~120 s just downwind of HomeIsland with its destination dead upwind behind
the island. The land early-tack sends it onto the tack away from the island;
that tack, started at 5-10 m/s, stalls in irons; then `tack_reach` (which
shrinks with speed) no longer sees the island, the destination calls the
other tack, and the bot gybes back toward the island and repeats.

## What was tried (A37)

- Using the A37 bear-away latch in the swap as well (no swap once a turn is
  bearing away) stopped the retries but let bots chatter at a heading error
  of exactly ±180° and sail straight off the map (two of four bots outside
  the reef at offset 0).
- Committing any bear-away turn until it is nearly done cut retries from
  ~90 to ~10 but bots finished far fewer Gale Runs in 180 s (14-16 of 32,
  against 25 on `main`): bearing away round near land costs more than the
  failed tacks.
- Starting the A37 tack hold only once the board is on its new tack fixed
  the HomeIsland trap in `tack_probe` but cost Gale Run progress (20 of 32
  finished).

## Acceptance criteria

- [ ] A bot near land does not start more than one tack it is too slow to
      carry before it has built speed on a new leg.
- [ ] Gale Run progress in the A18 bot probe (gates and finishes over 8 wind
      offsets) is no worse than before.

2026-10-06 — Triage (lead): needs-info. This is bot polish after A18/A34–A37. Decide after playtest 01 §10 (do bots read as fair, competent rivals?) whether more bot work is worth it.
