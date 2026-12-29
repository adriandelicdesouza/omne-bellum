# 02 — Interactive HQ Base & AI Role Handoff

## The Interactive HQ Base
The HQ is a physical, destructible location on the map—not a flat menu screen.

### Core Stations
1. **Map Table / Operations Wall** — Primary RTS interface. Shows **only known intel** (filtered by era comms latency). Draw trench blueprints, set supply policies, assign squad sector orders, and mark artillery fire plans.
2. **Radio / Comms Desk** — Structured queue of AI callouts (*"Bravo pinned at Orchard, requesting smoke or pullback"*). Priority, expiration timer, and one-click actions: **Approve / Deny / Reroute Support / Swap Into Squad**.
3. **Logistics Board / Quartermaster** — Macro ledger of refineries, factories, convoy health, depot stock levels, and standing orders.
4. **Personnel Desk & Bunk** *(full feature set when Human Layer is ON)* — Physical inbox of letters, soldier roster files, and cot to sleep/advance time.
5. **Door / Yard (Physical World Link)** — Real weather, time of day, distant flashes/explosions, arriving supply trucks, idling vehicles, parked artillery. Opening the door transitions audio from muffled interior occlusion to crisp distant soundscapes.

### HQ Displacement
If an HQ sector falls or comes under counter-battery fire, the Commander can pack the HQ into a **Command Truck / Convoy** and relocate to a rear depot. While relocating, comms latency increases and order clarity temporarily degrades.

## Role-Swap & AI Handoff State Machine
Every playable unit is the same underlying `Agent` entity with a `Controller` slot (`PLAYER` or `AI`).

```mermaid
stateDiagram-v2
    [*] --> HQ_Player: Campaign Start
    HQ_Player --> Field_Player: Swap to Unit (Radio / Map)
    Field_Player --> HQ_Player: Return to HQ
    Field_Player --> Field_Player: Swap to Another Unit
    Field_Player --> Dead_State: Swapped Unit Killed
    Dead_State --> HQ_Player: Soldier dies permanently; return to HQ
    HQ_Player --> Campaign_End: Commander Killed (Permadeath ON)
    HQ_Player --> HQ_Respawn: Commander Killed (Permadeath OFF)
```

### Bidirectional Handoff Contract
- **Leaving a unit (`PLAYER → AI`):** Preserves position, inventory, suppression, fatigue, and current squad objective. AI inherits the task cleanly (e.g., continues driving a logi truck along its nav route). Includes a **5-second `Hold/Resume` grace window** so AI never immediately bolts into open fire.
- **Leaving HQ (`HQ Commander → AI`):** An **Acting AI Commander** maintains standing orders, approves routine supply/support requests within policy, and **will not** unilaterally erase drawn trench plans unless a sector suffers catastrophic collapse.
- **Playing as Squad Leader (`SL`):** Receives clear, optional orders from the Acting AI Commander. Controls fireteam with simple radial commands (`Move/Cover`, `Suppress`, `Smoke`, `Dig In`, `Follow`, `Hold Fire`).
- **Playing as Specialist:** Guided by AI SL waypoints and concise radio cues. Artillery requires manual gun handling (elevation, azimuth, charge, reload, firing).
