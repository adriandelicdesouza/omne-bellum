# 10 — Issue Templates

Every GitHub issue in `omne-bellum` follows one of four shapes, using these exact headings in order so any contributor or agent immediately knows Scope, Out of scope, Acceptance criteria, and Depends on.

Rules for all shapes:
- Write what is known. If a section is empty, write `None.`, never omit it.
- Link issues as `#n` and decisions/specs as relative paths (e.g. `docs/00-decisions.md#d4`).
- Never invent an owner decision: file a **Decision (`needs-decision`)** issue and wait for Adrian's answer.

## 1. Work task (`agent-ready`)

One agent, one branch, one PR. Bugs use this shape too (`Context` holds reproduction steps, expected, and actual).

```markdown
## Context
Why this task exists and which spec section it implements (or steps to reproduce for a bug).

## Scope
Short checkable list of what to build.

## Out of scope
What not to touch, even if adjacent.

## Files likely touched
Explicit repo paths. Mark uncertain new paths with `(guess)`.

## Acceptance criteria
- [ ] Observable, verifiable outcome 1
- [ ] Observable, verifiable outcome 2

## Tests required
Named tests in `tests/run_tests.gd` or `tools/` + local gate command (`tools/ci_local.ps1` / `tools/ci_local.sh`).

## Depends on
Issue numbers that must close first, or `None.`

## Definition of done
Acceptance criteria verified, `CI passed` green, PR titled `<summary> (#n)` with `Closes #n` (or `Part of #n` if partial), docs updated if behavior or controls changed.
```

## 2. Decision (`needs-decision`)

Blocks dependent work tasks until Adrian records an answer.

```markdown
## Context
What fork is being decided and why now.

## Decision needed
Single clear question ending with a question mark?

## Options
- **Option A:** summary, tradeoffs, cost.
- **Option B:** summary, tradeoffs, cost.

## Recommendation
Option the agent recommends and why, or `None yet.`

## Consequences
Code, data schema, disk/asset, or spec impact per option.

## Blocks
Issue numbers waiting on this decision, or `None.`

## Decided
Blank until Adrian answers. Then: chosen option, date, and `docs/00-decisions.md#d<N>` anchor.
```

## 3. Milestone tracker

Tracks ordered delivery of a milestone from [docs/08-vertical-slice-roadmap.md](08-vertical-slice-roadmap.md).

```markdown
## Issues in order
- [ ] #n short title

## Proposed (blocked on decision)
- [ ] #n (`needs-decision`)

## Exit criteria
See matching milestone in `docs/08-vertical-slice-roadmap.md`.
```

## 4. Spec change

Used when modifying `docs/` or `schemas/`. Follow the **Work task** template, listing affected `docs/` and `schemas/` paths under `Files likely touched` and `python tools/check_schemas.py` under `Tests required`.

## Labels
- `agent-ready` — complete Work task body with all `Depends on` closed
- `needs-decision` — open Decision issue awaiting owner sign-off
- `area:core`, `area:ai`, `area:hq`, `area:logistics`, `area:artillery`, `area:trenching`, `area:audio`, `area:ui`, `area:schemas`, `area:ci`
