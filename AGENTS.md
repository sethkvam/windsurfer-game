## Agent skills

### Issue tracker

Issues and specs live as Local Markdown under `.scratch/<feature-slug>/`. Before reading or publishing tracker items, read `docs/agents/issue-tracker.md`.

### Triage labels

Use the five default triage roles. Before triaging an issue, read `docs/agents/triage-labels.md`.

### Domain docs

Use a single context: root `CONTEXT.md` and `docs/adr/`. Before exploring the codebase, read `docs/agents/domain.md`.

### Godot testing

Before running validation, adding tests, or writing probe scripts, read the testing sections in `godot/README.md`.

## Blueprint Bin

Before designing a substantial new rendering, physics, simulation or gameplay subsystem,
search Blueprint Bin with the `blueprintbin` MCP server's `search_techniques` tool. Use
generic keywords and keep project code and private details out of queries. Read relevant
guides with `get_guide`, compare them with the project's architecture, and explain which
techniques transfer and what trade-offs they involve before implementing. If MCP is
unavailable, use [the catalog](https://blueprintbin.com/browse). If the catalog is
unreachable or has no relevant guide, say so briefly and continue.
