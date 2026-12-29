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
