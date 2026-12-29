# 09 — Technical Stack, GOAP AI & AI Asset Pipeline

## Engine & Scripting Architecture
- **Engine:** Godot 4
- **Scripting:** **Hybrid** — `GDScript` for UI, scenes, camera, HQ interactions, and gameplay glue. Heavy Tier 2/3 simulation, logistics graph, or pathfinding hot-paths can move to `C#` or `GDExtension` only if profiling demands it.
- **Persistence:** **SQLite** database per campaign save (tracks named soldiers, casualty ledger, letters, persistent craters/trenches, depot stocks, sitrep logs).
- **Modding / Data Packs:** Human-readable **JSON** era packs, biome configs, weapon tables, and doctrine weights (easy to share, diff, and mod).

## AI Architecture: Full GOAP (Goal-Oriented Action Planner)
Squad Leaders and individual soldiers use a **Goal-Oriented Action Planner (GOAP)** so emergent tactics arise naturally from supply state, suppression, cover, morale, and era doctrine.

### Core GOAP Loop
- **World State Atoms:** `in_cover`, `under_suppression`, `has_ammo`, `has_smoke`, `target_spotted`, `trench_available`, `fatigue_high`, `commander_order_active`, `artillery_available`, `is_wounded`.
- **Example Goals (weighted by era doctrine):** `HoldSector`, `SurviveSuppression`, `ResupplySquad`, `FlankTarget`, `ExcavatePosition`, `ExtractWounded`, `CallFireSupport`.
- **Example Actions:** `SeekCover`, `PopSmoke`, `SuppressTarget`, `CrawlToTrench`, `RequestAmmo`, `DigFoxhole`, `AdvanceByBounds`, `FallBackToDepot`.

### Debuggability Safeguard (Non-Negotiable)
Because GOAP can feel unpredictable to tune, build a lightweight **GOAP Plan Inspector** overlay early:
- Click any AI SL or soldier in dev mode to view: **Active Goal**, **Plan Queue**, **Action Costs**, and **Blocked Preconditions**.
- Guarantees slow, believable firefights without mystery bugs where a squad stalls or suicides.

## Visual Shading & AI Asset Generation Pipeline
- **Target Look:** *Ravenfield*-clean low-poly silhouettes + **procedural triplanar mud/grass/concrete shaders** + **dynamic weather/wetness** (rain sheen, snow dusting, mud buildup).
- **Asset Generation Workflow:**
  1. **Generate:** Use AI 3D mesh generators (e.g., Meshy/Tripo/local equivalents) + AI 2D texture/decal generators for props, vehicles, weapons, structures, uniforms, and soldier portraits.
  2. **Standardize (Blender Pass):** Automated/light cleanup script—decimate to low-poly target budget, normalize real-world meter scale, set forward axis (`-Z` for Godot), clean collision hulls, and unify pivot points.
  3. **Palette Lock:** Strip loud AI baked colors where needed and drive final look through **shared muted military PBR materials / triplanar shaders** so assets from different prompts still look like one cohesive game.
  - **What is built:** step 2 is `tools/bake_models.gd`, which runs in Godot instead of Blender. It reads `assets/source/*.glb`, sets metres and `-Z` forward, closes the soldier's fingers, separates wheels and rotors, and turns source materials into named paint slots. The result in `assets/models/*.res` is loaded by `BakedModel`, painted from the era pack's `look` colours and drawn with the shared props material. Helmets, webbing, truck beds, the machine guns, howitzer, tracked carrier and surveillance drone are built in code with `MeshKit`. To add a model: put the GLB in `assets/source/`, credit it in `THIRD-PARTY-NOTICES.md`, add an entry to `MODELS` and run the tool.
  4. **Multi-Era Reuse:** Shared humanoid rig & vehicle archetypes allow WW2, Cold War, Modern, and Ukraine packs to reuse animations and IK systems cleanly.
