# Working on Omne Bellum

This guide covers repository setup, branching, pull requests, releases, disk hygiene, and test gates. Operating rules for contributors and AI coding agents live in [CLAUDE.md](CLAUDE.md) and [AGENTS.md](AGENTS.md), and locked design decisions live in [docs/00-decisions.md](docs/00-decisions.md). Read those before changing simulation, AI, or schema logic.

## Before you start
- **Bugs:** search open issues first, then file one using `.github/ISSUE_TEMPLATE/bug_report.md`.
- **Features or behavior changes:** open an issue first using the shapes in [docs/10-issue-templates.md](docs/10-issue-templates.md) (`agent-ready` work task or `needs-decision` decision issue).
- **Locked decisions:** `D1–D22` in [docs/00-decisions.md](docs/00-decisions.md) are approved. Do not re-open them without an explicit owner decision issue.

## Local setup
Requirements:
- **Godot 4.3+** (validated locally on Godot 4.8-stable; set `GODOT_BIN` if `godot` is not on `PATH`)
- **Python 3.11+** (stdlib only — used for repository guardrails and schema checks)

```powershell
git clone https://github.com/adriandelicdesouza/omne-bellum.git
cd omne-bellum
powershell -ExecutionPolicy Bypass -File tools/ci_local.ps1
```

## Branches
- `main` is the only long-lived branch. It must always pass `CI passed`, and nobody pushes to `main` directly.
- Every change uses a short-lived branch cut from latest `origin/main`, one issue/purpose per branch:
  - Issue work: `issue-<n>-<short-slug>` (preferred once an issue number exists)
  - Small standalone pre-issue branches: `feat/<slug>`, `fix/<slug>`, `docs/<slug>`, or `chore/<slug>`
- Stage files by explicit path (`git add scripts/core/... tests/...`), never blind `git add .` or `git add -A`.
- Keep git history intact: never force-push or rewrite published branches. Delete the branch once its PR squash-merges and start the next task fresh from `origin/main`.

```bash
git fetch origin main
git switch -c issue-12-artillery-cranks origin/main
```

## Pull requests
1. Keep each PR to **one purpose / one issue**. Do not mix unrelated refactors with behavior changes.
2. Title the PR `<summary> (#<n>)` — squash-merging makes the PR title the commit message on `main`.
3. Fill in `.github/pull_request_template.md`:
   - Use `Closes #<n>` **only** when every acceptance criterion is satisfied and checked.
   - Use `Part of #<n>` when delivering a scoped slice, and list what remains.
4. Update `docs/` or `README.md` in the same PR whenever behavior, controls, or schemas change.
5. All jobs behind the **`CI passed`** status check must be green before squash-merging.

## Test gates
CI runs these checks on every push to `main` and every pull request (`.github/workflows/ci.yml`):

```bash
python tools/check_forbidden.py          # blocks secrets, .env, save DBs, binaries, raw >=10MB assets
python tools/check_boundaries.py         # enforces scripts/ layer dependency direction (D21)
python tools/check_schemas.py            # validates schemas/*.json & version/release-notes parity
python -m unittest discover -s tools     # unit tests for repo checks
godot --headless --quit --path .         # headless Godot project/scene/script load check
godot --headless --path . --script res://tests/run_tests.gd   # simulation & GOAP invariant tests
```

Run everything in one command with:
- **Windows (PowerShell):** `powershell -ExecutionPolicy Bypass -File tools/ci_local.ps1`
- **Linux / macOS:** `bash tools/ci_local.sh`

## Releases
Versions follow Semantic Versioning (`MAJOR.MINOR.PATCH`, or prereleases like `0.2.0-rc.1`):
1. In a dedicated release PR, update `config/version="<version>"` under `[application]` in `project.godot` and write `docs/releases/v<version>.md`. `tools/check_schemas.py` fails CI if a non-`-dev` version lacks its release notes file.
2. Squash-merge to `main`. Merging a version bump publishes the release; never bump `config/version` inside feature PRs. Once `CI passed` is green on `main`, the `Publish release` job in `.github/workflows/ci.yml` builds the Windows x86_64 and ARM64 zips, tags the commit and publishes them with the release notes. Versions with a suffix like `-rc.1` are published as prereleases, and `-dev` versions are not published. If the job fails, re-run it: it picks up where it left off and never changes a published release.
3. Never move published git tags. Fix release regressions on `main` and cut the next patch version.

## Windows build

`export_presets.cfg` holds one preset, `Windows`. It has no signing data; keep it that way. It leaves out `tests/`, `tools/` and `docs/`, and takes in the era packs, which Godot doesn't pack by itself. Install the export templates that match your Godot version (Editor > Manage Export Templates), then write the build outside the repository:

```powershell
godot --headless --path . --export-release Windows C:\path\outside\the\repo\OmneBellum.exe
```

Ship the `.exe` and the `.pck` together. Never commit either. Releases don't need this step: `tools/build_windows.sh <version> <output folder>` makes the release zips on Linux, and CI runs it.

## Disk space
Godot export templates, `.godot/imported/` caches, Blender staging meshes, and parallel agent worktrees can consume tens of gigabytes quickly across machines (Windows desktop, Surface, Linux homeserver):
- **Check free space first** before exporting builds or generating 3D assets (`Get-PSDrive` on Windows, `df -h .` on Linux). Under **25 GB** free, prune stale build/worktree artifacts first; under **10 GB** free, do not run binary exports locally (let CI build).
- **Clean up in the same session.** Delete temporary `build/`, `dist/`, `.zip`, `.pck`, and scratch staging files before ending a session. Once a worktree's PR merges, remove the worktree (`git worktree remove <path>`).
- **Only remove what is yours.** Never delete uncommitted work, another agent session's worktree, or user campaign saves.
