# 03 — 3-Tier Simulation & Offline Persistence

To deliver *Foxhole*-scale wars smoothly in single-player, the world simulates across three seamlessly blended tiers.

```mermaid
flowchart TD
    T1["Tier 1: Active Bubble (Full 3D)\nPlayer body radius (800m-1500m).\nBallistics, LOS, craters, trenches, vehicles, inventories."]
    T2["Tier 2: Active Sector (Tactical Abstraction)\nContested borders & nearby corridors.\n1-5s tick: squads, suppression, cover, ammo, artillery arcs."]
    T3["Tier 3: Strategic Layer (Flow Graph)\nUnwatched backline, factories, long-haul convoys.\n30-60s tick: production rates, fuel, ambush risk."]

    T3 <-->|"Materializes unit/convoy when approached"| T2
    T2 <-->|"Instantiates exact surviving state"| T1
```

## Single-Source-of-Truth Invariants
1. **Persistent Data Model:** Inventory, headcount, trench geometry, crater maps, and vehicle fuel always persist on the sector state—never exclusively on live 3D scene actors.
2. **Smooth Materialization:** Approaching or swapping into a Tier 2/3 entity instantiates exact surviving soldiers, ammo counts, truck cargo crates, and damage states.
3. **Atomic Tier Transitions:** Every entity moves between tiers via a stable `EntityID` to prevent ghost duplication or state drift.

## Safe-Cap Offline Persistence
No dedicated server is required:
- On save/exit, record `LastSimulatedUTC`.
- On load (when **Offline Persistence = ON**), run a headless catch-up simulation of **Tier 2 & Tier 3** ticks for `min(NowUTC - LastSimulatedUTC, CapHours)` (recommended cap: **24–72 hours**).
- During offline catch-up, AI adopts a **cautious hold posture** and the player's **HQ Commander cannot be killed offscreen**.
- On entry, generate a **Morning Sitrep** summarizing territory shifts, losses, supply deliveries, urgent distress pings, and new letters.
