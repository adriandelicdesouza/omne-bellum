# 11: Bases and formations

Adrian's direction of 2026-12-29: *the player should not be handed an army and told to use it. The player should build, organize, supply, expand, command, and sustain an army.* This page says how that works. It builds on [03 (simulation)](03-simulation-and-persistence.md) and [04 (logistics)](04-logistics-trenching-artillery.md).

Code: `scripts/core/buildings.gd` (catalogue), `base_sim.gd` (the camp's books), `base_crews.gd` (what men in camp do), `formations.gd` (how men are grouped), `scripts/world/base_view.gd` (how it looks). Checks: `tests/suites/suite_camp.gd` and `suite_desks.gd`.

## How a war opens
- On our own front: a dugout, a small dump, one rifle squad (Alpha), four engineers, three carriers, one lorry and one howitzer. The other two fronts start with one rifle squad and three engineers each.
- The enemy starts at the same scale and has to find beds, materials and time before he raises more squads, up to seven in a sector.
- Nobody attacks during the quiet build-up. The player picks its length for a new war: one, three or eight hours on the clock.
- Wars saved before this change go on under their old rules, without a camp.

## The loop
1. **Mark a site** on the map table. Only the player decides what is built and where.
2. **Crews build it.** Engineers walk to the site, carriers bring crates from the nearest dump, and a lorry brings them when the dump is more than 150 m away. The building rises as they work. No material, no hands or enemy fire means no progress, and the list of works says which.
3. **Beds bring recruits.** A lorry brings up to eight men an hour on the clock while there are free beds, rations, rifles and men left in the depots at home.
4. **Training makes them soldiers.** Recruits draw kit, train, and wait in camp for a posting.
5. **Trained men become units.** The player forms rifle squads, engineer, supply and medical sections and mechanics, moves men between them, names leaders, breaks units up and groups squads in platoons. Command posts set how many squads can be led.
6. **The army goes forward.** Buildings are kept when headquarters moves on. The sector behind still gives beds and storage, and squads can be sent from one front to another.

## Buildings

| Building | Materials (crates) | What it does |
| :--- | :--- | :--- |
| Tents | 2 | 6 beds |
| Barracks | 7 | 20 beds |
| Training ground | 3 | Recruits are ready in half the time, 12 at once |
| Field hospital | 5 | Treats 6 wounded, who return within a day. Needs medics |
| Supply depot | 3 | A dump of its own, which nearby squads draw from |
| Warehouse | 6 | Room for 90 more crates at the rear depot |
| Workshop | 5 | Makes heavy weapon crates and mends lorries. Needs mechanics |
| Vehicle garage | 5 | Room for two more lorries |
| Road | 1 for 40 m | Lorries and men move faster along it |
| Command post | 4 | Leads 3 more squads and one platoon |
| Signals post | 3 | Orders and reports arrive a quarter faster |
| Watchtower | 3 | A guard on top reports what he sees |
| Gun position | 4 | Room for one more howitzer and its crew |
| Ammunition store | 4 | Room for 24 more shells |

Shelling damages buildings, engineers repair them with more materials, and a building in ruins gives nothing.

## Rules for code
- A formation is a record in `SectorSim.squads` with a `branch`. Never list squads by name. `SectorSim.squad_ids(side)` returns the rifle squads and `BaseSim.formations()` returns every unit.
- Men in camp have a `job` and no brain of their own. `BaseCrews` moves them. Squads in the line are run by the planner ([D19](00-decisions.md#d19)).
- Lorries and guns that belong to the army have a `home`. The player can drive or fire any of them, so pass the id instead of assuming the first.
- The camp is saved with its sector ([D10](00-decisions.md#d10), [D20](00-decisions.md#d20)). Fronts away from headquarters build and recruit by the same limits in larger steps.
- Every list keeps to nine entries however large the army gets ([D16](00-decisions.md#d16)).

## Known limits
- The headquarters dugout stands in a fixed place in each sector.
- Buildings are seen and walked around, but not entered.
- Prices, labour and training times are tuning values, marked `# assumption:` in the code.
