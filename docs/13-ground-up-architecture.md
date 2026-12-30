# 13 — Ground-Up Architecture: Omne Bellum v1.0

Authoritative architecture blueprint for the 2026-12-29 ground-up rebuild (`feat/ground-up-rebuild`), blending **Foxhole** (procedural hex continent, resource-to-armory logistics, modular bunker/base building), **Arma Reforger** (troop deployment, deep tactical squad AI, comprehensive weapon kits & armories, crewed armor/vehicles), **Squad** (grounded tactical gunplay, 343 m/s speed-of-sound acoustics, diegetic situational awareness), and the **Omne Bellum** core loop (physical interactive HQ War Room ↔ seamless individual possession).

---

## 1. Visual & Terrain Contract (A1, A2)

1. **Actual 3D Volumetric Smooth Voxel Terrain — ZERO Pixel Art:**
   - **Data Core (`scripts/core/voxel_world.gd` — `VoxelWorldData`):** Pure deterministic 3D Signed Distance Field (SDF) generator + edit journal per hex region (`carve_sphere`, `carve_trench_capsule`, `carve_bunker_room`, `raise_berm`, `flatten_pad`, `material_at`). Stores persistent voxel edits compactly for SQLite save/load (`D10`, `D20`).
   - **3D Renderer (`scripts/world/voxel_terrain_view.gd`):** Uses `Zylann/godot_voxel` v1.7x GDExtension (`VoxelLodTerrain` + `VoxelMesherTransvoxel` + `VoxelTool` + `VoxelViewer`) for real C++ multithreaded smooth Transvoxel/Marching-Cubes meshing, seamless LODs, true caves/overhangs/dugouts/trenches/craters, and automatic 3D physics collision shapes. Includes a deterministic pure-GDScript fallback mesher when running headless without GDExtension binaries (CI).
   - **Triplanar PBR Terrain Shader (`shaders/voxel_pbr.gdshader`):** Crisp world-space triplanar normal/roughness/albedo blending for wet grass, churned mud, rock strata (steep slopes/excavated trench walls), asphalt/gravel roadbeds, concrete bunker foundations, sand, and snow — zero pixelation or low-res dithering.
2. **Mid-Poly PBR Visuals (Higher Poly Than Ravenfield):**
   - **Mid-Poly Procedural + GLB Library (`scripts/world/midpoly_kit.gd`, `scripts/world/vehicle_models.gd`, `scripts/world/building_models.gd`, `assets/models/`):**
     - Beveled corners, recessed firing slits/windows, corrugated iron roofs, timber beams, sandbag courses (individual staggered sandbags), articulated tank hulls/turrets/barrels/tracks/wheels, detailed crate stacks, ammo racks, control consoles, radios, and enterable architectural interiors with real `StaticBody3D` wall/floor/roof colliders.
     - Shared PBR surface materials (`scripts/world/pbr_materials.gd`) with procedural high-frequency normal, roughness, AO, and metallic variation maps generated on startup (cached `ImageTexture`), plus Godot 4.8 `Trail3D` weapon tracers/artillery arcs, volumetric fog, SSAO, and dynamic 24h sky/weather.

---

## 2. Procedural Hex Continent & 3-Tier World (A3, D10)

- **`scripts/core/hex_math.gd` (`HexMath`):** Pure axial `(q, r)` / cube hex coordinate math (distance, ring, spiral, 6 neighbors, pixel/world projection, 6 border gate vectors, A* hex pathfinding & supply-cutoff flood fill).
- **`scripts/core/hex_world.gd` (`HexWorld`):** Procedurally generates a complete war continent from `(seed, radius_rings, biome_mix, resource_density, era_id)`:
  - Sizes: **Skirmish** (radius 2 = 19 hexes), **Campaign** (radius 4 = 61 hexes), **Grand War** (radius 6 = 127 hexes), **Continental** (radius 10 = 331 hexes).
  - Multi-octave continental elevation, oceans/coastlines/ports, continuous cross-hex rivers & bridges, mountain passes, highway & rail graphs connecting hex gates.
  - Each `HexRegion` owns: terrain biome, town/victory point sites, Relic Base sites, procedural **Resource Fields** (`salvage`, `components`, `sulfur`, `crude_oil`, `coal`), **Industry Hubs** (Refineries, Factories, MPFs, Storage Depots, Seaports), faction control, Garrison Supply status, intel fog-of-war timestamp, and Tier 1/2/3 simulation state.
  - **Zero premade battles:** Every war starts procedurally with asymmetric home territories, neutral/contested middle hexes, and player/AI-built armies.

---

## 3. Full Foxhole Resource-to-Armory Economy (A4, D11)

- **`scripts/core/item_catalog.gd` (`ItemCatalog`):** Unified registry of **5 Raw Resources**, **7 Refined Materials**, **38+ Weapons/Ammo/Tools/Medical/Uniforms/Ordnance Items**, **8 Vehicle Blueprints**, and their **Crate definitions** (items per crate, craft material costs, craft seconds, weight kg, weapon ballistics/range/caliber/penetration, era availability).
- **`scripts/core/stockpile.gd` (`Stockpile`):** Component attached to every Town Hall, Relic Base, FOB, Bunker Core, Armory, Storage Depot, Factory, Refinery, and Vehicle. Tracks:
  - `raw: Dictionary` (Salvage, Components, Sulfur, Crude Oil, Coal)
  - `materials: Dictionary` (Bmats, Rmats, Emats, HEmats, Concrete, Diesel, Petrol)
  - `crates: Dictionary` (item_id -> crate count; sealed crates for fast bulk hauling)
  - `unboxed: Dictionary` (item_id -> individual item count; directly pullable at Armories / Bases!)
  - `standing_orders: Dictionary` (min/target crate & material thresholds per facility)
- **`scripts/core/logistics_economy.gd` (`LogisticsEconomy`):**
  - **Resource Nodes & Harvesters:** Physical resource nodes respawn over time; players (with Sledgehammer or Harvester vehicle) and AI Harvester crews mine raw resources.
  - **Refinery Simulation:** Real Foxhole conversion ratios & processing queues (`Salvage 2:1 Bmats`, `10:1 Emats`, `10:1 Diesel`; `Components 20:1 Rmats`, `10:1 Concrete`; `Sulfur 20:1 HEmats`; `Crude Oil 3:1 Petrol`).
  - **Factory & MPF Queues:** Timed crate manufacturing across 6 production lines (Small Arms, Heavy/AT, Ammo/Shells, Utility/Tools, Medical, Uniforms/Supplies) + Vehicle Assembly Pad (Truck, Flatbed, Harvester, Armored Car, Halftrack APC, Light Tank, Medium Battle Tank, Towed Howitzer). MPF gives 10–30% bulk discount on 3–9 crate batches.
  - **Convoy Routing:** Road-graph routing for AI logistics trucks & flatbeds fulfilling depot/base standing orders across hexes, vulnerable to enemy ambushes/interdiction.

---

## 4. Modular Foxhole Base Building & Bunker Networks (A5)

- **`scripts/core/base_catalog.gd` (`BaseCatalog`):** 26 distinct buildable structures across 5 categories:
  1. **Command & Spawn:** Town Hall, Relic Base, Forward Operating Base (FOB), Bunker Base Core, Command Post, Radio Relay Tower
  2. **Trench & Bunker Network (T1 Earth/Timber → T2 Plank/Sandbag → T3 Concrete):** Trench, Trench Connector, Bunker Square, Bunker Corner, Bunker Ramp, **Rifle Garrison**, **MG Garrison**, **AT Garrison**, **Howitzer Garrison**, **Observation Bunker**, **Engine Room (Power)**, **Ammo Room**
  3. **Defenses & Fieldworks:** Rifle Pillbox, MG Pillbox, AT Pillbox, Watchtower (live intel radius), Sandbag Wall, Barbed Wire, Dragon's Teeth (Tank Traps), Concrete Wall & Gate, Minefield
  4. **Logistics & Industry:** Resource Mine, Refinery, Factory, Storage Depot, Vehicle Garage / Assembly Pad, Fuel Silo, Power Generator
  5. **Military Support:** Barracks, **Armory**, Field Hospital, Artillery Emplacement
- **`scripts/core/base_builder.gd` (`BaseBuilder`):**
  - Grid/spline blueprint placement with terrain slope, water, and overlap checks.
  - Connected bunker structural integrity, Garrison AI range (40 m–80 m around active Cores powered by Garrison Supplies & Engine Rooms), tech tier unlocking (T1 → T2 → T3), hammer/shovel construction progress consuming Bmats/Rmats/Concrete, shell damage, collapse/ruin state, and repair.
  - Automatically issues voxel carving calls to `VoxelWorldData` for trenches, dugouts, bunker basements, and leveled building pads!

---

## 5. Arma Reforger Arsenal, Troop Deployment, Vehicles & Tactical AI (A5, D3, D12, D19)

- **Armory & Loadouts (`scripts/core/loadout.gd`):** Every soldier (Player or AI) carries a real typed `Loadout` (Primary, Secondary/Launcher, Tool/Sidearm, 3 Utility/Medical/Grenade slots, Uniform, Helmet/Gas Mask, Ammo magazines, Weight/Encumbrance affecting sprint/stamina). Pulling a kit or preset (`Rifleman`, `Automatic Rifleman`, `Grenadier`, `AT Specialist`, `Combat Medic`, `Combat Engineer`, `Logistics Driver`, `Artillery Crew`, `Tank Crewman`, `Scout/Sniper`) deducts real items from the local Base Armory!
- **Troop Deployment (`scripts/core/deployment_manager.gd`):** Zero fixed armies. Deploy custom squads at any Barracks / Town Hall / FOB spending Soldier Supplies ("Shirts") + Armory Weapons/Kits + optional Vehicles.
- **Multi-Crew Vehicles (`scripts/core/vehicle_registry.gd`):** First-class entities with fuel, hull HP, armor thickness (front/side/rear/top), sloped penetration math, tracks/engine/turret subsystems, ammo racks, cargo slots, and discrete crew seats (`DRIVER`, `GUNNER`, `COMMANDER`, `PASSENGER`). All 8 vehicle classes are **fully drivable and crewable by Player OR AI**.
- **Tactical AI (`scripts/ai/`):**
  - `goap_planner.gd` + `goap_agent.gd`: Expanded GOAP with F3 Plan Inspector covering combat, cover, suppression, smoke, medic revive, engineer building/digging, logistics harvesting/hauling, and armor gunnery.
  - `squad_tactics.gd`: Arma Reforger-style fireteam tactics — bounding overwatch (suppressing element + flanking element), tactical cover scoring, building/trench garrisoning, vehicle embark/disembark, strict symmetric fog-of-war (`D12`).
  - `strategic_ai.gd`: Enemy Grand Strategy Commander managing hex production, base building, troop deployment, convoys, and multi-hex offensives strictly from spotted intel.

---

## 6. Complete Game Flow, UI & Seamless Possession (D2, D4, A3)

- **Dedicated Entry Scene (`scenes/menu.tscn` → `scripts/ui/main_menu.gd` + `world_setup_ui.gd`):**
  - Title Screen with animated 3D procedural terrain backdrop → **New Campaign (World Generator)** with live interactive Hex Map Preview, Seed, Continent Size, Era/Faction/Biome, Economy/AI Difficulty, Campaign Toggles → **Continue / Load Campaign** → **Settings** (Graphics, Audio, Controls/Keybinds, Gameplay) → **Credits**.
- **Physical Interactive HQ War Room (`scenes/main.tscn` + `scripts/world/hq_war_room.gd`):**
  - Walkable mid-poly command bunker/war room with interactive stations:
    - **Hex War Map Table (`MAP_TABLE`):** Zoom seamlessly from **Hex Continent Grand Strategy** (borders, supply routes, factories, intel) down to **Active Hex Tactical Map** (squads, blueprints, artillery, garrison ranges). Time speed `0x / 1x / 2x / 4x` ONLY here & at Bunk (`D4`).
    - **Radio & Troop Deployment Desk (`RADIO_DESK`):** Incoming tactical callouts, fire support requests, **Troop Deployment & OOB Manager**, and one-click **Possess Any Unit / Vehicle**.
    - **Logistics & Industry Board (`LOGISTICS_BOARD`):** Live Resource Fields, Refinery queues, Factory/MPF queues, Depot stockpiles, Standing Orders, Convoy monitor.
    - **Armory & Personnel Desk (`PERSONNEL_DESK`):** Base Armory loadout manager, Soldier Roster, Casualty Ledger, Letters (Human Layer), Sitreps.
    - **Commander's Bunk (`BUNK`):** Rest/Sleep fast-forward.
- **In-World Possession (`scripts/player/player_controller.gd` + `scripts/ui/radial_wheel.gd`):**
  - First-person default (optional `V` 3rd-person), lean `Q/E`, crouch `C`, prone `Z`, freelook `Alt`, iron-sight ADS, recoil/ballistics, `B` bandage, `G` smoke/grenade, `F` interact/armory/enter vehicle/revive/use tool, `Tab` Squad Leader Radial Command Wheel / Engineer 3D Build Wheel, `1–5` weapon/tool hotbar, `H` return to HQ, `F3` GOAP Plan Inspector!

---

## 7. Subsystem Boundaries (`D21`)

All new and rebuilt modules strictly obey `tools/check_boundaries.py`:
- `scripts/core/` → `core` only (pure simulation, voxel SDF math, hex graph, economy, catalog, construction, combat, vehicles, saves)
- `scripts/ai/` → `core`, `ai` (GOAP, squad tactics, logistics/engineer/armor AI, strategic enemy & acting commander)
- `scripts/hq/` → `core`, `ai`, `hq` (physical HQ station interactables)
- `scripts/world/` → `core`, `ai`, `world` (VoxelTerrainView, MidPolyKit, buildings, vehicles, soldiers, battle FX, sky/weather, acoustics sound bank)
- `scripts/player/` → `core`, `ai`, `hq`, `world`, `player` (FPS/3PS controller, vehicle driving/gunnery, 3D build ghost placement, digging/hammering, weapon viewmodels)
- `scripts/ui/` → all layers (Main Menu, World Setup UI, Hex War Map UI, Armory UI, Logistics/Factory/Refinery UI, Radial Command/Build Wheels, Diegetic HUD, F3 GOAP Inspector)
