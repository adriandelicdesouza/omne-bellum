# CLAUDE.md: rules for agents working in omne-bellum

Read [CONTRIBUTING.md](CONTRIBUTING.md) before branching, opening a PR, or bumping a version, [AGENTS.md](AGENTS.md) for hard limits, simulation invariants, UI rules, and testing, and [README.md](README.md) for layout and controls. Read any [docs/](docs/) spec pages linked by your issue before writing code.

## Binding rules

**Decisions**
- [docs/00-decisions.md](docs/00-decisions.md) **D1–D22** are approved and locked. Do not re-open them in issues or PRs.
- If your work is blocked on an item under **Proposed / open** (or introduces a new design/dependency choice), stop and ask on the issue (`needs-decision`).

**Authoritative simulation & fairness**
- **Single simulation source of truth ([D10](docs/00-decisions.md#d10)).** Persistent war state (`EntityID`, inventories, depot crate counts, squad headcount, trenches, craters) belongs to `scripts/core/` simulation data, never exclusively to transient Tier 1 3D scene nodes. UI (`scripts/ui/`) formats state and dispatches commands; it never runs combat, ballistic, or logistics math.
- **Time-speed contract ([D4](docs/00-decisions.md#d4)).** `GameState.time_speed` is locked to `1.0x` on foot in HQ, at the Radio Desk, and whenever possessing a field unit. Pause (`0x`) and fast-forward (`2x`, `4x`, sleep) are permitted **only** in `MAP_TABLE` or `BUNK`.
- **Strict symmetric fog-of-war ([D12](docs/00-decisions.md#d12)).** Enemy AI reacts strictly to spotted and reported intel subject to era comms latency—never omniscient scene queries.
- **Data-driven eras, never fabricated constants ([D8](docs/00-decisions.md#d8)).** Era behavior lives in `schemas/*.json`. Cite real-world ballistic/acoustic sources (e.g. `343.0 m/s` speed of sound) in comments; if a tuning value has no source yet, mark it `# assumption:` and name it in the PR.

**Switches that ship off ([D5](docs/00-decisions.md#d5))**
- `offline_persistence = false`, `permadeath_enabled = false`, and `seasonal_drift_enabled = false` ship disabled by default.
- Gameplay runtime makes zero outbound HTTP/network calls and includes zero telemetry.

**Subsystem boundaries ([D21](docs/00-decisions.md#d21))**
- Enforced by `python tools/check_boundaries.py`:
  - `scripts/core/` never references `scripts/ai/`, `scripts/hq/`, `scripts/world/`, `scripts/player/`, or `scripts/ui/`.
  - `scripts/ai/` references only `scripts/core/` (and itself).
  - `scripts/hq/` and `scripts/world/` never reference `scripts/player/` or `scripts/ui/`.

**Secrets, assets & machine protection**
- Never commit `.env` files, keys, tokens, personal paths, unlicensed game rips/assets, raw unstandardized high-poly mesh dumps, SQLite save files (`*.db`, `*.sqlite*`), or build binaries/archives (`*.exe`, `*.pck`, `*.zip`, `build/`, `dist/`).
- Do not touch unrelated directories, system services, firewall, Docker containers, Cloudflare Tunnel, or Tailscale. No `sudo` or elevated Administrator commands.
- **Disk space:** check free disk space before exporting or building; clean up temporary export folders and merged worktrees in the same session (see [CONTRIBUTING.md](CONTRIBUTING.md#disk-space)).

**Git & releases**
- Branch from `origin/main` as `issue-<n>-<short-slug>` (or `feat/<slug>`, `fix/<slug>`, `docs/<slug>`, `chore/<slug>`). Never push directly to `main`.
- Stage by explicit file path (`git add <path>...`). Move files with `git mv` (keeping Godot `.gd.uid` sidecars paired). Keep history intact—never force-push or rewrite published branches.
- No version bump, tag, or release unless the issue explicitly asks for one: bumping `config/version` in `project.godot` requires `docs/releases/v<version>.md` and publishes a release when merged.

## Issue workflow

1. **Pick one issue.** Take an `agent-ready` issue whose `Depends on` issues are closed. Check for an existing open PR/branch first.
2. **Branch** from latest `origin/main` (`issue-<n>-<short-slug>`).
3. **Stay in scope.** Build what `Scope` specifies and nothing in `Out of scope`. Every work-task issue follows [docs/10-issue-templates.md](docs/10-issue-templates.md).
4. **Test.** Run all local CI gates below. Never weaken time-speed, fog-of-war, acoustic delay, tier-transition, or save-compatibility tests to make a change pass.
5. **Open a PR** titled `<summary> (#<n>)`. Use `Closes #<n>` **only** when every acceptance box is verified; otherwise write `Part of #<n>` and list what remains. Adrian squash-merges once `CI passed` is green.

## Multi-agent orchestration workflow
- Parallel agents work in isolated git worktrees (`.claude/worktrees/<name>`), each owning a focused issue or disjoint file set.
- `scenes/main.tscn`, `project.godot`, `scripts/core/game_state.gd`, and `scripts/ui/diegetic_hud.gd` are high-contention files: put new mechanics in dedicated `scripts/<layer>/` modules and sub-scenes under `scenes/` wherever possible, and sync with `origin/main` before requesting merge.
- Clean up any build output and remove finished worktrees (`git worktree remove <path>`) once merged.

## Test gates

Run every gate locally (`powershell -ExecutionPolicy Bypass -File tools/ci_local.ps1` on Windows, or `bash tools/ci_local.sh` on Linux):

```bash
python tools/check_forbidden.py          # no secrets, .env, save DBs, binaries, or oversized raw assets
python tools/check_boundaries.py         # scripts/ subsystem dependency direction
python tools/check_schemas.py            # schemas/*.json era packs + project.godot version/release-note parity
python -m unittest discover -s tools     # unit tests for repo guardrails
godot --headless --quit --path .         # scene & GDScript parse/autoload validation
godot --headless --path . --script res://tests/run_tests.gd   # authoritative simulation & GOAP invariant tests
```
