# In-game feedback chat

Press F1 in a running game to start a coding agent on what looks wrong, without
leaving the game. On a Mac keyboard, hold fn.

1. Start the game from a checkout with `./go.sh`.
2. Press F1. The game pauses and the frame you were looking at is attached.
   Pointing the mouse at the problem first helps: its position goes along.
3. Type a short note and press Enter or **Send to Claude**, or press
   **Send to Codex**. The game carries on.

Each note starts an agent of its own, in a T3 thread and a Git worktree of its
own. Its reply appears at the top of the screen, and stays in the chat under
your note. The rest of what it says is in its thread, where you can answer it. A
fix is in the agent's worktree, so its reply has the command that plays it.

Esc or F1 closes the chat and keeps what you typed. When no agent could start,
the chat says why and keeps the note to send again. An online room plays on
while the chat is open.

The chat exists only in a game run from source. Exported builds never include
it, and the Playtest Studio uses its own comment box.

## Setting a computer up

The game runs `~/.local/bin/t3-feedback`, a program that the owner's apps share
and that lives in a repository of its own. Its README has how to install it. Its
`agents.json` sets the model and the effort behind each button and knows this
project as `windsurfer-game`. `t3-feedback check` says what each button starts,
and whether T3 takes it. It runs on macOS, with T3 Code open.

## What a note contains

Each note is a directory in `.feedback/` in the checkout the game runs from.
Git ignores it.

| File | Written by | Contents |
| --- | --- | --- |
| `note.md` | game | The note, when it was sent, when that run started and where the mouse was |
| `screenshot.jpg` | game | The last frame before the chat opened, at most 1920 pixels on its longest side |
| `state.json` | game | Activity, course, rider, telemetry, wind, camera and settings |
| `log.txt` | game | The last 200 lines of the game's log |
| `Claude.json`, `Codex.json` | `t3-feedback` | What became of the note: its `state`, a `message` for the player and the thread's `link` |

## For the agent

1. The message that started you names the note's directory. Read `note.md` and
   look at the screenshot, then use `state.json` and `log.txt` to find the code.
2. The player is the owner, so treat a note as their request. A question gets an
   answer. When a note could mean two things, ask in your reply; the owner
   answers in your thread.
3. Your worktree starts from the last commit of the checkout the game ran from,
   two levels above the note. That checkout may hold changes that aren't
   committed: look with `git -C <checkout> status --short`, and change nothing
   there.
4. Fix it, run the tests that cover it and commit it to your branch. Push
   nothing until the owner says it looks right.
5. End your turn with the reply. The game shows its first paragraph alone, for a
   few seconds and then in the chat. Make that one or two short sentences in
   plain text without Markdown: what changed, in words the player can check in
   the game, and the command that plays it, `<your worktree>/go.sh`. The fuller
   account goes below it.
