# Domain Docs

How the engineering skills should consume this repo's domain documentation when exploring the codebase.

## Before exploring, read these

This repository uses a single context:

- Read `CONTEXT.md` at the repository root for Windfall's domain vocabulary.
- Read ADRs in `docs/adr/` that touch the area you are about to work in.

Proceed silently when a document or directory is absent. `/domain-modeling`, reached via `/grill-with-docs` and `/improve-codebase-architecture`, creates domain docs and ADRs lazily as terms or decisions are resolved.

## File structure

```text
/
├── CONTEXT.md
├── docs/adr/                 # Created when a decision needs an ADR
│   └── 0001-<decision-slug>.md
├── godot/
└── tools/blender/
```

## Use the glossary's vocabulary

When naming a domain concept in an issue title, refactor proposal, hypothesis, or test name, use the term defined in `CONTEXT.md`.

When a needed concept is missing, reconsider whether it belongs to the domain; note a real gap for `/domain-modeling`.

## Flag ADR conflicts

Explicitly surface any proposal that contradicts an existing ADR, identify the decision, and explain why it should be reopened.
