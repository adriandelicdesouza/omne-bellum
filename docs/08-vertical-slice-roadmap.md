# 08 — WW2 Vertical Slice & Production Roadmap

## Vertical Slice (Phase 1 — First Playable)
**Goal:** Prove the **HQ Dugout ↔ Field Infantry ↔ Logistics ↔ Artillery** loop, slow-paced tension, and distant accurate audio in the smallest shippable **Godot 4** build.

- **Era:** WW2 only.
- **Biome:** **Wet autumn Normandy hedgerow/farmland** (mud roads, sunken lanes, church village, treeline ridge) with **dynamic weather and full 24h day/night cycle**.
- **Map:** 1 contested sector (~2km × 2km).
- **Sites:** 1 Player Dugout HQ (Map Table + Field Phone/Radio Desk + Bunk), 1 Backline Depot, 1 Forward Depot, 1 Enemy Outpost.
- **Units:** 2 friendly squads (6 AI each), 1 logistics truck, 1 field artillery piece, 2 enemy squads. *(No APCs, tanks, helis, or drones in Slice—scheduled for Phase 2+.)*

### Acceptance Criteria
1. Walk to Map Table, draw 1 trench line, assign Squad Alpha to hold ridge → AI moves, excavates slowly, holds cover without micromanagement.
2. Swap into logistics truck, haul 1 ammo crate to Forward Depot, exit → AI resumes/parks cleanly.
3. Swap into field artillery piece, fire 3 shells at an observer mark from the Radio Desk → shells leave real craters, consume physical crate count, and trigger accurate distant boom/delay acoustics from HQ.
4. Return to HQ, use Bunk/Map Table to fast-forward time → frontline ammo drops and weather/time shifts accurately.

### Build status (2026-12-28, branch `feat/m2-playable-sector`)
All four criteria were run against `scenes/main.tscn` with scripted input and pass. They still need a hands-on play check, above all for sound, which has only been tested as numbers.

- **Built:** the 2 km sector with hedgerows, sunken lane, village, ridge and woods; terrain cut by trenches and craters; rain and a 24 h day; two squads a side run by the GOAP planner; an enemy commander who probes, assaults and uses mortars on reported positions; rifle and light machine gun; wounds, medics, replacements and finite ammunition; support calls to answer at the Radio Desk.
- **Winning and losing:** hold Sainte-Aubière with three men for 40 s (ten minutes on the clock), or exhaust the enemy. Men who have held a position for 90 s are better covered, on both sides, so an attack wants the guns or a beaten-off probe first. The sector is lost if the enemy holds the dugout for 40 s or nobody is left (D7).
- **Added on `feat/phase1-finish`:** the 4-step artillery difficulty on one shell-flight model (`scripts/core/ballistics.gd`), a plotting board for the reported fall of shot, free-look on foot, trench props, finite enemy supply, and sound that waits while the clock is paused.

### Hard Non-Goals for Vertical Slice
- No multi-era assets or mix-and-match UI.
- No offline persistence catch-up yet.
- No economy chains beyond `Backline Depot → Truck → Forward Depot`.
- No multiplayer/co-op.

## Full Phased Roadmap

| Phase | Milestone | Success Criteria |
| :--- | :--- | :--- |
| **Phase 1** | WW2 Vertical Slice | Seamless HQ ↔ Infantry ↔ Logi ↔ Artillery swap + accurate distant audio |
| **Phase 2** | Alpha (Living War) | 3-tier simulation, multi-sector map, standing-order AI logistics, time-speed rule, save/load |
| **Phase 3** | Beta (Toggles & Depth) | Human Layer, Commander-Bound Permadeath, safe-cap Offline Persistence + sitrep UI, full fortification set |
| **Phase 4** | 1.0 Launch | Shipped era packs + mix-and-match sandbox + mod-friendly JSON schemas |
| **Post-Launch** | Expansion | Additional eras, biomes, community modding |

### Build status of Phases 2 to 4 (2026-12-29)
Every phase has been built and passes the test suites. None of them has had a hands-on play check yet, and sound has only been tested as numbers.

| Phase | Branch | Built |
| :--- | :--- | :--- |
| **Phase 2** | `feat/phase2-living-war` | Fifteen sectors in three tiers, seven kinds of crate, factories, convoys, moving headquarters, the logistics board, SQLite saves and autosave |
| **Phase 3** | `feat/phase3-depth` | Personnel desk with letters, roll, losses and sitreps; three steps of wounds; six fieldworks; permadeath; catch-up after time away; seasons and five countries |
| **Phase 4** | `feat/phase4-eras` | Four era packs with their own weapons, uniforms, headquarters, aircraft, vehicles and road bombs; mixing seven parts; a mods folder checked against one schema |

**Balance.** Simulated wars of 16 hours on the clock, six per era, with a commander who only grants calls for fire: 1944 held headquarters in 6 of 6, Cold War in 4, Afghanistan in 4 and Ukraine in 6. Six wars are few, so treat this as a rough guide.

**Not built:** tanks, crewing an armoured vehicle, and vehicles in the abstract battles on other fronts.
