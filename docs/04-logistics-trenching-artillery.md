# 04 — Logistics, Trenching & Field Artillery

## Physicalized Supply Chain
`Raw Resource Node → Refinery → Factory → Crates → Backline Depot → Convoy (Truck/Heli/Train) → Frontline Depot → Squad Cache → Soldier Inventory`

### Crate Categories
- Small Arms & Ammo
- Heavy Weapons / AT
- Artillery Shells (by caliber)
- Medical / Bandages
- Construction Materials (sandbags, timber, wire, concrete)
- Fuel
- Rations / Comfort Items *(Human Layer)*

### Standing Orders (No Convoy Micromanagement)
As Commander at the **Logistics Board** or **Map Table**, set min/max stock policies per depot (e.g., `Target: 40 Ammo, 15 Shells, 20 Mats`). AI logistics assigns idle trucks automatically and flags interdicted routes for escorts. On the theatre map the Commander can name one front to be fed first: it gets recruits and convoys before the others and may keep a larger reserve. The enemy makes the same choice under the same rules.

Running dry never magically deletes squads—it **slows fire rates, drops morale, triggers fallback decisions, and queues urgent radio callouts**.

### Crates by Hand
A man on foot can carry one crate from a depot or a parked lorry to a squad, a building site, the gun or another dump. He walks slower and cannot shoot meanwhile. If he falls, or the player leaves him, the crate goes back to the Forward Depot.

## Trenching & Base Building
- **Underlying Tech (Godot 4):** **Spline-cut heightmap deformation** paired with **snap-in modular props** (sandbags, timber retaining walls, duckboards, firing steps, wire belts, overhead netting).
- **Blueprint vs. Excavated State:** Commander sketches connected trench splines, bunker nodes, wire belts, and artillery pits at the Map Table.
- **Construction:** AI engineers/infantry (or the player directly) excavate blueprints using construction materials and stamina.
- **Persistence:** Trenches, bunkers, shell craters, and wrecks remain permanently until repaired, collapsed by heavy fire, or cleared.
- **Era Modifiers:** WW2 favors deep connected earthworks and timber bunkers; Ukraine-style adds overhead anti-drone netting, camouflage tarps, and dispersed dugouts.

## Tactile Field Artillery (Difficulty Spectrum)
Artillery uses a **configurable realism spectrum** so players can match their mood without rewriting gun physics:
1. **Assisted (Easy):** Point-and-click target selection on the fire-plan map; crew aims automatically while keeping authentic reload, flight time, and finite shell consumption.
2. **Semi-Diegetic (Standard):** Interactive physical cranks (traverse/elevation), manual shell loading/charge selection, lanyard pull, and a bearing/range firing card.
3. **Manual Ballistics:** Azimuth and milliradian (mil) sight dialing off observer spotting corrections.
4. **Full Simulation (Hardcore):** Wind, elevation delta, charge tables, and bracketing math—paired with optional **in-world quick-help reference cards** at the gun pit.

Observer pings (from AI SLs, field phones, or drones in modern eras) generate bracketing guidance; blind firing consumes finite local shell crates with lower accuracy. Heavy artillery leaves real heightmap craters and forces ammo trucks to keep running.
