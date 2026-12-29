# Rules for coding agents

For any coding agent working in `omne-bellum` (Antigravity, Claude Code, Codex, Cursor). Read [CONTRIBUTING.md](CONTRIBUTING.md) for branches, PRs, releases, and disk space, [docs/00-decisions.md](docs/00-decisions.md) for locked design decisions (`D1–D22`), and [README.md](README.md) for project layout and controls.

## Before you start
- **Build only what was dispatched.** The issue's `Scope` and `Acceptance criteria` ([docs/10-issue-templates.md](docs/10-issue-templates.md)) win over background prose. If a tuning constant or minor edge behavior is unspecified, mark it `# assumption:` in code and call it out in the PR body.
- **Stop on open decisions.** Do not invent product or dependency choices. If blocked on an unapproved fork, label/comment `needs-decision` and stop.
- **One issue per PR**, on a fresh branch cut from `origin/main`. Check the issue for an existing branch/PR first and continue it rather than opening a duplicate.
- **`Closes #N` only when every acceptance criterion is met.** Otherwise write `Part of #N` and list what is still missing.
- **Report checks honestly.** Tick a box only after running it. Headless Godot (`--headless`) validates scripts, scenes, autoloads, and simulation math, not GPU shader visuals or real audio output—explicitly note what needs an in-editor play check on Windows.
- **Avoid file contention.** `scenes/main.tscn`, `project.godot`, `scripts/core/game_state.gd`, and `scripts/ui/diegetic_hud.gd` are touched often. Put new features in focused scripts (`scripts/core/`, `scripts/ai/`, `scripts/hq/`, `scripts/world/`, `scripts/player/`, `scripts/ui/`) and instanced sub-scenes (`scenes/`) where practical.

## Hard limits
- **Never commit secrets or machine-specific state.** `.env` files, API keys, tokens, personal local paths, `export_presets.cfg` credentials, and SQLite campaign databases (`*.db`, `*.sqlite*`) are blocked by `tools/check_forbidden.py`.
- **Never commit unlicensed or raw bloated assets.** Third-party game rips/icons/audio are forbidden. 3D meshes and textures entering the repo must pass the [D15](docs/00-decisions.md#d15) Blender standardization budget (low-poly *Ravenfield*-clean geometry, 1 unit = 1 m, `-Z` forward, shared muted materials); single binary files ≥ 10 MB are rejected by CI. Credit every third-party file in [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).
- **Port facts and physical formulas, not unlicensed code.** Cite real-world ballistic, acoustic, or doctrinal sources in comments; credit permissive CC0/MIT sources in `THIRD-PARTY-NOTICES.md` when added.
- **Never bulk-reformat unrelated files.** Do not run repo-wide formatters that rewrite untouched `.tscn`, `.tres`, or `.gd` files and bury the diff. Match surrounding indentation (tabs in `.gd`).
- **No version bump, tag, or release** unless the issue explicitly requests one.
- **Do not touch host infrastructure.** Never modify outside directories, system services, firewall rules, Docker containers, tunnels, or run `sudo`/elevated shells.
- **Disk hygiene:** check free disk space before any export/build (`df -h .` or `Get-PSDrive`), and delete temporary build outputs (`build/`, `dist/`, scratch exports) before finishing.

## How the interface behaves
- **Grounded & diegetic first ([D2](docs/00-decisions.md#d2), [D16](docs/00-decisions.md#d16)).** No permanent arcade minimap, floating ammo counters, or disembodied RTS camera. Field awareness comes from physical watch/compass/map checks, magazine checks, suppression vignettes, and audio.
- **Pick lists over blind cycling.** Any HQ station control or Squad Leader order menu with 3+ choices presents an explicit list or radial ring (at most 9 entries so `1–9` keys reach every option, `Esc` steps back/closes) rather than cycling blindly on repeated presses.
- **Persistent settings & toggles.** Any new campaign or view toggle belongs in `GameState` (and serialized settings/save state once SQLite saves land) with a safe default so older saves still open cleanly, plus a test verifying default load. Disable unavailable actions with a short plain-English reason rather than hiding failures silently.
- **Nothing slow on the main frame thread.** Tier 2/3 catch-up ticks, pathfinding batches, heightmap trench cuts, and SQLite writes must be budgeted or chunked off the frame hitch path; UI rebuilds only on signals (`mode_changed`, `radio_message_added`, etc.), never every `_process` frame unless displaying a live timer/inspector.
- **Copy style:** short, plain English, sentence case, military-grounded without jargon bloat.

## Code that is easy to get wrong
- **3D coordinates & scale ([D15](docs/00-decisions.md#d15)):** Godot uses right-handed 3D meters: `+Y` is up, `-Z` is forward, `+X` is right. Map conventions align `+X` east and `+Z` south (so `-Z` faces north). Keep all distances in meters (`m`), speeds in `m/s`, and mass in `kg`.
- **Simulation clock vs. frame delta ([D4](docs/00-decisions.md#d4)):**
  - World simulation, AI movement, cooldowns, and logistics progress scale by `delta * GameState.time_speed` (which equals `0.0` while paused at the Map Table).
  - UI responsiveness (button hover, closing a station with `Esc`, pocket watch fade) uses unscaled `delta`.
  - Leaving `MAP_TABLE` or `BUNK` **must** immediately clamp `GameState.time_speed` back to `1.0`.
- **Speed-of-sound acoustics ([D14](docs/00-decisions.md#d14)):** Distant explosions and gunfire queue through `AudioAcoustics.queue_world_sound(...)` (`343.0 m/s` propagation delay + distance low-pass + dugout interior occlusion), never played instantaneously at full spectrum from remote coordinates.
- **3-tier entity identity ([D10](docs/00-decisions.md#d10)):** Never store authoritative ammo, health, or cargo counts solely on a `Node3D` that disappears when despawned. State lives on the persistent record keyed by `EntityID`; 3D nodes materialize from and flush back to that record.
- **No assumed sizes ([docs/11](docs/11-bases-and-formations.md)):** Never write down how many men a unit has or how many units there are. Read `Formations.full_strength()`, and let numbers follow from supply and decisions (`Deployment`).
- **No fixed list of squads ([docs/11](docs/11-bases-and-formations.md)):** Units are formed, filled, moved and broken up during play. Ask `SectorSim.squad_ids(side)` or `BaseSim.formations()`, and pass lorry and gun ids along instead of assuming `logi_truck_1` or `gun_105mm_1`.
- **Symmetric fog-of-war ([D12](docs/00-decisions.md#d12)):** AI planners (`GoapAgent`, Acting AI Commander, enemy Commander) may only read perceived intel records (subject to `EraLoader.get_comms_latency_sec()`), never raw enemy scene node transforms.
- **Godot `.gd.uid` sidecars:** Godot 4.4+ creates a `.gd.uid` sidecar next to each `.gd` script. Commit `.gd.uid` files alongside new scripts and always use `git mv` when moving/renaming scripts so `uid://` references stay intact.
- **Old saves & era packs must keep loading ([D20](docs/00-decisions.md#d20)):** New JSON era-pack fields and SQLite save fields must have fallback defaults in `EraLoader` / save loaders, backed by fixture tests.

## Testing
```powershell
powershell -ExecutionPolicy Bypass -File tools/ci_local.ps1   # Windows
# or on Linux:
bash tools/ci_local.sh
```
- Put deterministic simulation, logistics, acoustic, era-schema, and GOAP logic in unit-testable scripts covered by `tests/run_tests.gd` (or Python schema/guardrail tests in `tools/`).
- Derive expected test numbers from independent hand calculations (e.g., `686.0 m / 343.0 m/s == 2.0 s` acoustic delay), not by copying the implementation's output.
- Never weaken existing invariant tests (`time_speed` clamp, acoustic delay/occlusion, subsystem boundaries, schema validation, save compatibility).
