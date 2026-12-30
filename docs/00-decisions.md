# 00 — Decisions

This file has two parts:

- [Approved decisions](#approved-decisions): **D1–D22**, locked across pre-production Grill Rounds 1–5 and repository setup (2026-12-28). Do not re-open them in issues or PRs. Changing an approved decision requires Adrian's explicit approval on a `needs-decision` issue and a dated update here.
- [Proposed / open](#proposed--open): unresolved design or technical forks. Any issue that depends on one carries the `needs-decision` label; agents stop and ask rather than guessing.

---

## Approved decisions

All entries locked 2026-12-28.

### Product & Core Loop

<a id="d1"></a>
**D1. Single-player persistent living-war sandbox.**
- Initial release is strictly single-player. Multiplayer/co-op is out of scope so time-speed control, pause, save/load, and 3-tier simulation stay deterministic and responsive.

<a id="d2"></a>
**D2. Grounded HQ Command (no disembodied god-eye camera).**
- Command gameplay occurs inside a physical, destructible, relocatable HQ base (Map Table, Radio/Comms Desk, Logistics Board, Personnel Desk/Bunk, Yard Door) inhabited by the player's Commander persona ([02-hq-and-role-handoff.md](02-hq-and-role-handoff.md)).

<a id="d3"></a>
**D3. Seamless AI Role Handoff.**
- Every playable role (Commander, Squad Leader, Rifleman, Medic, Engineer, Logistics Driver, Field Artillery Gunner) uses one shared `Agent` entity model with a `PLAYER` or `AI` controller slot.
- Leaving a field unit preserves position, inventory, suppression, fatigue, and task with a 5-second `Hold/Resume` grace window. Leaving HQ hands macro routine within standing policy to an Acting AI Commander that preserves player-drawn trench blueprints.

<a id="d4"></a>
**D4. Non-negotiable Time-Speed Contract.**
- Time speed (`GameState.time_speed`) is locked to `1.0x` whenever walking in HQ (`HQ_ON_FOOT`), seated at the Radio Desk (`RADIO_DESK`), or possessing any field unit (`FIELD_PERSONA`).
- Pause (`0x`) and acceleration (`2x`, `4x`, or Bunk sleep fast-forward) are allowed **only** at `MAP_TABLE` or `BUNK` ([01-vision-and-toggles.md](01-vision-and-toggles.md)). Stepping away immediately clamps `time_speed` back to `1.0x`.

<a id="d5"></a>
**D5. Configurable Campaign Toggles & Ship-Off Defaults.**
- `offline_persistence`, `permadeath_enabled`, and `seasonal_drift_enabled` ship **OFF** (`false`) by default.
- `human_layer_enabled`, `medical_realism_level` (`0..2`), and `artillery_difficulty` (`0..3`) are user-configurable per campaign.
- Gameplay runtime ships with zero telemetry and zero outbound network calls.

<a id="d6"></a>
**D6. Commander-Bound Permadeath & Safe-Cap Offline Persistence.**
- When Permadeath is ON, dying while possessing a swapped soldier kills that soldier permanently and returns control to HQ; only the HQ Commander's death ends the campaign.
- When Offline Persistence is ON, loading a save ticks Tier 2/3 simulation forward by `min(ElapsedUTC, SafeCapHours)` (24–72h cap) in a cautious hold posture, emits a Morning Sitrep, and **cannot** kill the player's HQ Commander offscreen ([03-simulation-and-persistence.md](03-simulation-and-persistence.md)).

<a id="d7"></a>
**D7. Dynamic Theater Control + Exhaustion Victory/Defeat.**
- A campaign ends when either faction loses its theater capital/HQ stronghold **or** suffers army manpower and morale exhaustion ([01-vision-and-toggles.md](01-vision-and-toggles.md)).

### Simulation, Fairness & Era Data

<a id="d8"></a>
**D8. One Simulation Core, Data-Driven Era Packs.**
- WW2, Cold War Proxy, Modern (Afghanistan), Ukraine-style attrition, and mix-and-match biomes share one simulation core. Era differences live strictly in validated JSON data packs (`schemas/*.json`), never per-era hardcoded engine forks ([07-multi-era-schema.md](07-multi-era-schema.md)).

<a id="d9"></a>
**D9. Fictionalized Era-Inspired Factions.**
- Base game ships fictionalized, era-inspired factions with distinct silhouettes, palettes, and doctrines so multi-era mix-and-match works cleanly; real-world factions remain trivial to mod via JSON.

<a id="d10"></a>
**D10. 3-Tier Simulation & Single-Source-of-Truth State.**
- World simulates across Tier 1 (Active 3D Bubble, 800–1500 m), Tier 2 (Active Sector tactical abstraction, 1–5 s tick), and Tier 3 (Strategic logistics flow graph, 30–60 s tick).
- Authoritative entity state (`EntityID`, ammo, cargo, headcount, craters, trenches) lives on persistent sector data structures, never exclusively on instanced 3D nodes ([03-simulation-and-persistence.md](03-simulation-and-persistence.md)).

<a id="d11"></a>
**D11. Physicalized Supply Chain & Standing-Order Logistics.**
- Finite crates travel physically between depots. Supply exhaustion degrades fire rate, morale, and posture and triggers radio requests—never despawning units magically.
- Commander sets min/max depot standing orders; AI logistics dispatches trucks automatically ([04-logistics-trenching-artillery.md](04-logistics-trenching-artillery.md)).

<a id="d12"></a>
**D12. Strict Symmetric Fog-of-War.**
- Both friendly Map Table displays and the Enemy AI Commander operate strictly on spotted/reported intel filtered by era comms latency. No omniscient AI target queries.

<a id="d13"></a>
**D13. WW2 Normandy Vertical Slice Scope.**
- Phase 1 Vertical Slice is strictly WW2 wet autumn Normandy hedgerow/farmland (1 contested 2 km × 2 km sector, infantry + 1 logistics truck + 1 field artillery gun). APCs, tanks, helicopters, drones, multi-era UI, and offline catch-up belong to Phase 2+ ([08-vertical-slice-roadmap.md](08-vertical-slice-roadmap.md)).

### Audio, Visuals & Controls

<a id="d14"></a>
**D14. Distant Physically Grounded Soundscape.**
- Acoustic events propagate at ~`343.0 m/s` with distance low-pass attenuation, dugout/trench occlusion muffling, and directional Tier 2 off-screen battle rumble ([05-audio-and-visuals.md](05-audio-and-visuals.md)).
- Radio traffic uses filtered concise text logs + era audio cues + short barks, avoiding overlapping voice chaos.

<a id="d15"></a>
**D15. *Ravenfield*-Clean Low-Poly Visuals + Standardized Blender Asset Pass.**
- Clean low-poly silhouettes paired with grounded muted palettes, procedural triplanar mud/grass/concrete shaders, heavy smoke/tracer VFX, dynamic weather, and a full 24h day/night cycle.
- AI-generated 3D meshes and PBR textures pass a Blender standardization pipeline (decimate budget, 1 unit = 1 m, `-Z` forward, collision hulls, palette lock) before entering the repository ([09-tech-ai-assets.md](09-tech-ai-assets.md)).

<a id="d16"></a>
**D16. First-Person Default, Ultra-Minimal Diegetic HUD & Tactical-Light Controls.**
- First-person default camera with optional third-person toggle in field/vehicles.
- No permanent minimap or arcade HUD counters: physical watch/compass/map checks, physical mag check, suppression vignette, lean, crouch/prone, and freelook.

<a id="d17"></a>
**D17. Spline-Cut Heightmap Trenching & 4-Step Artillery Spectrum.**
- Trenching uses spline-cut heightmap deformation + snap-in modular props (blueprint vs. excavated state).
- Field artillery supports a 4-step realism setting (Assisted, Semi-Diegetic cranks/card, Manual azimuth/mils, Full ballistics math with in-world quick-help card) on one ballistic simulation ([04-logistics-trenching-artillery.md](04-logistics-trenching-artillery.md)).

### Engineering, AI & Workflow

<a id="d18"></a>
**D18. Godot 4 Hybrid Scripting.**
- Godot 4.3+ (validated on 4.8-stable) using GDScript for UI, scenes, camera, HQ stations, and gameplay glue. C# or GDExtension is added **only** if profiling proves a Tier 2/3 or pathfinding bottleneck ([09-tech-ai-assets.md](09-tech-ai-assets.md)).

<a id="d19"></a>
**D19. Full GOAP Squad/Soldier AI + Required GOAP Plan Inspector.**
- Squad leaders and soldiers run a Goal-Oriented Action Planner (`GoapAgent`). A live dev-mode **GOAP Plan Inspector** (`F3`) displaying active goal, plan queue, world state, and blocked preconditions is mandatory and maintained alongside every planner expansion.

<a id="d20"></a>
**D20. SQLite Campaign Persistence + Forward-Compatible Saves.**
- Campaign saves use SQLite; static era/faction/doctrine packs use human-readable JSON. Every schema evolution must preserve backward-compatible loading of prior save/era fixtures via defaults or migrations.

<a id="d21"></a>
**D21. Subsystem Dependency Boundaries.**
- `scripts/core/` is pure state/simulation/acoustics/schema logic and never depends on `ai`, `hq`, `world`, `player`, or `ui`.
- `scripts/ai/` depends only on `scripts/core/`.
- `scripts/hq/` and `scripts/world/` never depend on `player` or `ui`.
- Enforced automatically in CI by `tools/check_boundaries.py`.

<a id="d22"></a>
**D22. Issue-Driven Git Workflow & `CI passed` Required Check.**
- `main` is protected; all work lands via one-issue-per-branch PRs (`issue-<n>-<short-slug>`), staged by explicit path, squash-merged once the umbrella `CI passed` check is green. Merging a `config/version` bump (with required `docs/releases/v<version>.md`) publishes a release.

---

## Answered questions

- **Growing an army.** Decided by Adrian on 2026-12-29: the game has **no fixed number of squads, no starting army and no fixed series of objectives**. The player starts small and builds, recruits, organizes and supplies an army, and autonomous personnel do the building in the physical world. [11-bases-and-formations.md](11-bases-and-formations.md) describes it, and it wins where an older page speaks of two squads a side.
- **No assumed numbers.** Decided by Adrian on 2026-12-29: the game assumes **no unit counts and no squad sizes, for either side**. They follow from what the player decides in logistics and deployment, and for the enemy from the same rules. What the enemy has, where he is and when he moves is not known until somebody sees it.
- **O2. Terrain heightmap for spline trenching (Phase 1 M3).** Answered by Adrian on 2026-12-28: a **built-in chunked height grid in plain GDScript, with no terrain add-on**. The grid lives in `scripts/core/sector_terrain.gd`; trenches and craters are cut into it, and the 3D view, the soldiers and sight lines all read the same heights.
- **O1. SQLite for campaign saves (Phase 2).** Answered by Adrian on 2026-12-28: a **small SQLite file reader and writer in plain GDScript, with no add-on**. Saves are ordinary `.sqlite` files that any SQLite tool can open. Each save rewrites the whole file, and the game runs no SQL queries. The code lives in `scripts/core/sqlite_file.gd`.

---

## Proposed / open

Items below require a `needs-decision` issue and Adrian's answer before implementation begins:

- **O3. External tool/runtime dependencies:** Answered by Adrian on **2026-12-29** for this private single-player project: approved to use internet research, Godot 4 addons/GDExtensions (e.g., `Zylann/godot_voxel` v1.7x MIT GDExtension, native binaries kept out of git via `.gitignore` and restored by `tools/install_addons.ps1`), and curated CC0/CC-BY mid-poly 3D assets credited in [THIRD-PARTY-NOTICES.md](../THIRD-PARTY-NOTICES.md).

---

## Ground-Up Rebuild Amendment (2026-12-29)

Approved by Adrian on 2026-12-29 (`feat/ground-up-rebuild`), superseding earlier low-poly / vertical-slice / heightgrid constraints where they conflict:

- **A1 (supersedes D15 — Mid-Poly + Real Volumetric Voxels):** Replace Ravenfield-style flat low-poly primitives with **mid-poly PBR 3D assets** (higher poly than Ravenfield, beveled architectural detail, enterable modular interiors, articulated turrets/wheels/weapons, real roughness/metallic/normal maps, Godot 4.8 `Trail3D`, volumetric fog & SSAO) paired with **actual 3D volumetric smooth voxel terrain** (`Zylann/godot_voxel` `VoxelLodTerrain` + `VoxelMesherTransvoxel` + `VoxelTool`, with a deterministic SDF data core and pure-GDScript fallback for headless CI). No pixel-art dithering or flat heightgrid-only terrain.
- **A2 (supersedes O2 & D17 terrain):** Terrain, trenches, dugouts, underground bunkers, berms, and artillery craters are real 3D volumetric SDF voxel edits with automatic 3D physics colliders and dynamic `NavigationServer3D` updates.
- **A3 (supersedes D13 — Full Complete Game, No Premade Battles):** Build a complete, release-grade single-player grand strategy + individual possession game from the ground up with full Main Menu, Procedural Hex World Campaign Generator (live hex map preview, seed, size, climate/biome, eras/factions, toggles), Save/Load, and Settings. Zero hardcoded Normandy or premade battles.
- **A4 (expands D11 — Full Foxhole Economy & Resource Conversion):** Implement the full physical supply chain: `Raw Resource Fields (Salvage, Components, Sulfur, Crude Oil, Coal) → Harvesters/Mines → Refineries (Bmats, Rmats, Emats, HEmats, Diesel, Petrol, Concrete) → Factories & Mass Production Factories (timed queues, bulk crates) → Storage Depots → Convoys (Trucks/Flatbeds) → Base Stockpiles & Physical Armories`.
- **A5 (expands D3, D11, D19 — Foxhole Base Building + Arma Reforger Deployment, Armories & Tactical AI):** Modular Foxhole-style base building (Town Halls, Relic Bases, FOBs, Bunker Cores, T1/T2/T3 Trenches & Bunkers, Rifle/MG/AT/Howitzer Garrisons, Engine Rooms, Observation Bunkers, Pillboxes, Watchtowers, Barracks, Armories, Factories, Refineries, Vehicle Garages, Field Hospitals, Power/Pipes) + 35+ itemized weapons, kits, tools, ammo, medical items, uniforms & crates stocked in physical Armories + Arma Reforger-style custom squad deployment, NavMesh/cover/bounding-overwatch tactical AI, and full player/AI possession of **every** role including multi-crew **Tanks, APCs, Armored Cars, Halftracks, Harvesters, Trucks, Flatbeds, and Artillery**.
- **Master Architecture Reference:** See [13 — Ground-Up Architecture](13-ground-up-architecture.md).
