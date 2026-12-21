# In-game feedback chat

Press F1 in a running game to tell the coding agent what looks wrong, without
leaving the game. On a Mac keyboard, hold fn.

1. Ask the agent session working in this checkout to listen to the game.
2. Start the game from the same checkout with `./go.sh`.
3. Press F1. The game pauses and the frame you were looking at is attached.
   Pointing the mouse at the problem first helps: its position goes along.
4. Type a short note and press Enter. The game carries on.

The agent's reply appears at the top of the screen, and stays in the chat under
your note. **Restart game** in the chat starts the game again through `go.sh`
with the agent's changes in it.

Esc or F1 closes the chat and keeps what you typed. Notes sent while the agent
is busy or away wait for it, so you can send several in a row. An online room
plays on while the chat is open.

The chat exists only in a game run from source. Exported builds never include
it, and the Playtest Studio uses its own comment box.

## What a note contains

Each note is a directory in `.feedback/`, which Git ignores:

| File | Written by | Contents |
| --- | --- | --- |
| `note.md` | game | The note, when it was sent, when that run started and where the mouse was |
| `screenshot.jpg` | game | The last frame before the chat opened, at most 1920 pixels on its longest side |
| `state.json` | game | Activity, course, rider, telemetry, wind, camera and settings |
| `log.txt` | game | The last 200 lines of the game's log |
| `delivered` | `tools/feedback.sh` | Marks that the agent received the note |
| `reply.md` | `tools/feedback.sh` | The agent's replies, one per line |

## For the agent

1. Run `tools/feedback.sh listen` in the background, with the longest timeout
   the harness allows. It prints the unanswered notes and exits when there is at
   least one, which wakes the session. Start it again if it times out.
2. Answer each note at once with `tools/feedback.sh reply <id> 'On it: …'`, in
   single quotes. A note without a reply is printed again by the next `listen`.
3. Look at the screenshot, then use `state.json` and `log.txt` to find the code.
   The player is the owner, so treat a note as their request. When it could mean
   two things, ask in a reply; the answer arrives as a new note.
4. Fix it, run the tests that cover it and commit it on the current branch, one
   commit per note, so any single change can be rolled back.
5. Reply with what changed, in a sentence the player can check in the game, and
   say that it needs a restart.
6. Run `listen` again.
