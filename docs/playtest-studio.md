# Playtest Studio

Run `./playtest-studio.sh` from the repository root. The full game runs on the
left; the panel on the right walks through the open playtest issues in
`.scratch/playtests/issues/`, one step at a time.

## Answer a step

Pick a playtest from the menu at the top. The list below it shows every step,
grouped by section: ✓ approved, ✗ denied, • answered with a comment or scores.
Click any step to jump to it. The current step shows its section's notes (setup
and controls) above the instruction.

| Step | Answer with |
| --- | --- |
| Checklist item | **Approve** (F2) when it works as described, **Deny** (F3) when it doesn't, plus an optional comment |
| Score line | 1–5 for each label, plus an optional comment; **Save answer** (F2) moves on |
| Result line or open question | A comment; **Save answer** (F2) moves on |

Approve and Deny move to the next step. Pressing the verdict a step already has
clears it. **Save comment** keeps a comment without a verdict.

Click the comment box or press F4 to type. Typing pauses the game, because
gameplay reads held keys directly. Esc or a click on the game resumes it, and
the comment saves.

F1 hides the panel and gives the game the whole window. On a Mac keyboard,
hold fn for the F keys.

## Where answers go

Every answer is written to its issue file at once, so quitting at any point
loses nothing:

- Approving a checklist item ticks its box; denying it, or clearing the
  approval, unticks it. A box ticked by hand before the studio first saves the
  issue counts as approved. After that, the studio's answers decide every box.
- One block under `## Comments`, between `<!-- playtest-studio … -->` and
  `<!-- /playtest-studio -->`, lists every answer by section. Its opening line
  keeps the raw answers as JSON so the studio can reload them. The studio
  rewrites the whole block on each save, so keep hand-written notes outside it.

The studio never changes an issue's `State:` or `Status:`. Once a session is
done, ask an agent to go through the answers and act on them: close the
blocked issues, or turn denials into `ready-for-agent` work.

To try the studio without touching the tracker, point it at a copy:
`./playtest-studio.sh -- --issues-dir=/path/to/copies`.
