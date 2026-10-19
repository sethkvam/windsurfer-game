# Issue tracker: Local Markdown

Issues and specs for this repo live as markdown files in `.scratch/`.

## Conventions

- One feature per directory: `.scratch/<feature-slug>/`
- The spec is `.scratch/<feature-slug>/spec.md`
- Implementation issues are one file per ticket at `.scratch/<feature-slug>/issues/<NN>-<slug>.md`, numbered from `01`, never a single combined tickets file
- Issue lifecycle is recorded as `State: open` or `State: closed` near the top. Discover and triage only open issues.
- Triage state for open issues is recorded as a `Status:` line near the top (see `triage-labels.md` for the role strings). A closed issue has no `Status:` line, except `Status: wontfix` for an issue closed without the work.
- For triaged issues, record `Category: bug` or `Category: enhancement` near the top
- Comments and conversation history append to the bottom of the file under a `## Comments` heading
- `tools/tracker.sh check` enforces these lifecycle rules in CI.

## Listing open issues

Run `tools/tracker.sh open`: one line per open issue with its id, status, acceptance criteria ticked/total, `merged` when a commit subject names the issue, and title. Read an issue file only after it has earned a look from this list.

## Finishing an issue

The PR that finishes an issue also closes it, so merging the PR closes the issue:

- Name the issue in the commit subject and PR title as `(<feature-slug>/<NN>)`, such as `(animation-lab/04)`. Architecture-review issues keep their `(A41)` form.
- Tick the acceptance criteria the change meets.
- When every criterion is met, set `State: closed`, remove the `Status:` line, and append a dated closing note naming the commits and checks under `## Comments`.
- When a criterion needs a person (a playtest, a visual check), leave the issue open as `Status: ready-for-human` and say in a comment what they should look at.

## Playtest issues

The owner answers `.scratch/playtests/issues/` in the [Playtest Studio](../playtest-studio.md). It reads checklist items (`- [ ]`), `Score …:` lines (labels split on `·`, each ending in `___`) and `Result:` lines from every section except What to do, Acceptance criteria and Comments, so write new playtests in that shape. Their answers arrive as ticked boxes plus a `<!-- playtest-studio … -->` block under `## Comments`. Read that block for findings, and leave it unedited: the studio rewrites it on each save.

## When a skill says "publish to the issue tracker"

Create a new file under `.scratch/<feature-slug>/` (creating the directory if needed).

## When a skill says "fetch the relevant ticket"

Read the file at the referenced path. The user will normally pass the path or the issue number directly.

## Wayfinding operations

Used by `/wayfinder`. The **map** is a file with one **child** file per ticket.

- **Map**: `.scratch/<effort>/map.md` (the Notes / Decisions-so-far / Fog body).
- **Child ticket**: `.scratch/<effort>/issues/NN-<slug>.md`, numbered from `01`, with the question in the body. A `Type:` line records the ticket type (`research`/`prototype`/`grilling`/`task`); a `Status:` line records `open`/`claimed`/`resolved`. These wayfinding states apply to the typed child tickets; triaged implementation issues use the triage roles above.
- **Blocking**: a `Blocked by: NN, NN` line near the top. A ticket is unblocked when every file it lists is `resolved`.
- **Frontier**: scan `.scratch/<effort>/issues/` for files that are open, unblocked, and unclaimed; first by number wins.
- **Claim**: set `Status: claimed` and save before any work.
- **Resolve**: append the answer under an `## Answer` heading, set `Status: resolved`, then append a context pointer (gist + link) to the map's Decisions-so-far in `map.md`.
