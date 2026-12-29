# Agent Dispatch Prompt — Omne Bellum

Copy-paste prompt for dispatching Claude Code, Antigravity, or parallel subagents on `omne-bellum`:

```text
Work in omne-bellum (GitHub: adriandelicdesouza/omne-bellum). Before making changes, read CLAUDE.md, AGENTS.md, CONTRIBUTING.md, docs/00-decisions.md, and any docs/ spec pages linked by the issue.

Follow these binding repo conventions:
- Approved decisions D1–D22 in docs/00-decisions.md are locked; if blocked on an open/proposed item (O1–O3 or any unapproved addon/dependency/design fork), stop and ask (label `needs-decision`).
- Single simulation source of truth (D10): persistent entity/sector/depot state lives in `scripts/core/`, never exclusively on transient 3D scene nodes. UI (`scripts/ui/`) only formats state and dispatches commands.
- Non-negotiable time-speed contract (D4): `GameState.time_speed` is locked to `1.0x` in `HQ_ON_FOOT`, `RADIO_DESK`, and `FIELD_PERSONA`; pause/fast-forward (`0x`, `2x`, `4x`, sleep) is allowed ONLY in `MAP_TABLE` or `BUNK` and clamps back to `1.0x` on exit.
- Strict symmetric fog-of-war (D12): enemy AI and Map Table intel operate only on spotted/reported observations subject to era comms latency—never omniscient scene queries.
- Physically grounded acoustics (D14): distant blasts/gunfire route through `AudioAcoustics` (~343.0 m/s propagation delay, distance low-pass, interior dugout occlusion).
- One simulation core, data-driven era packs (D8): era differences live in validated `schemas/*.json` packs. Cite real-world physical/ballistic constants; mark estimates `# assumption:` and note them in the PR.
- Switches that ship off (D5): `offline_persistence`, `permadeath_enabled`, and `seasonal_drift_enabled` ship false by default. Zero telemetry and zero runtime network calls.
- Respect subsystem boundaries (`tools/check_boundaries.py`, D21): `scripts/core/` imports nothing outside core; `scripts/ai/` imports only `core`; `hq` and `world` never import `player` or `ui`.
- Never commit secrets, `.env`, keys, tokens, SQLite save DBs, build binaries/zips, unlicensed game assets, or unstandardized >=10MB meshes. Do not touch host services, firewall, tunnels, Docker, or unrelated folders (no sudo/admin). Check free disk space and clean temporary build/worktree artifacts before finishing.
- Git: branch from `origin/main` as `issue-<n>-<short-slug>`, stage by explicit path (keep `.gd.uid` sidecars paired via `git mv`), keep history intact (no force-push/rebase of published branches), one issue per PR. PR title `<summary> (#<n>)` with `Closes #<n>` only when every acceptance criterion is verified (`Part of #<n>` otherwise). Never bump `config/version` unless a release is requested.
- Never weaken time-speed, fog-of-war, acoustic-delay, boundary, schema, or save-compatibility tests.

Run all CI gates locally before opening/updating the PR (`powershell -ExecutionPolicy Bypass -File tools/ci_local.ps1` or `bash tools/ci_local.sh`):
- `python tools/check_forbidden.py`
- `python tools/check_boundaries.py`
- `python tools/check_schemas.py`
- `python -m unittest discover -s tools`
- `godot --headless --quit --path .`
- `godot --headless --path . --script res://tests/run_tests.gd`

Task:
<describe the issue/task here>
```
