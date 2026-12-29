# 11: Bases and formations

Adrian's direction of 2026-12-29: *the player should not be handed an army and told to use it. The player should build, organize, supply, expand, command, and sustain an army.* This page says how that works. It builds on [03 (simulation)](03-simulation-and-persistence.md) and [04 (logistics)](04-logistics-trenching-artillery.md).

Code: `scripts/core/buildings.gd` (catalogue), `base_sim.gd` (the camp's books), `base_crews.gd` (what men in camp do), `formations.gd` (how men are grouped), `scripts/world/base_view.gd` (how it looks). Checks: `tests/suites/suite_camp.gd` and `suite_desks.gd`.

The same day he added: *you are making assumptions about unit counts and squad sizes. That's determined by what the player decides in terms of logistics, deployment.* So no rule here may say how many men a unit has or how many units an army has. A number of men anywhere has to follow from what was brought up, housed, fed, armed and lost, and from what somebody decided.

## How a war opens
- The player loads the lorries of the first trip: men (16 to a lorry), building materials, ammunition and weapons, food and medical stores. He picks four, six or nine lorries. What is on them is what he has, next to a dugout, one lorry of the army's own and one howitzer. Nobody belongs to a unit yet. He may bring nobody at all: a camp without men is not a defeat, and recruits come if there is food and there are rifles for them. A sector is lost for want of men only when the last one falls and nobody is on the road there.
- The commanders of our other fronts and every enemy commander load lorries of their own (`Deployment.draw`), decide how many men build and carry, and split the rest as they like, from one strong force to many small ones.
- Where the enemy's men lie, what their commander is like and when he first stirs are drawn for every war. Nobody on our side is told any of it, and he may hold the town or leave it empty ([D12](00-decisions.md#d12)). The player only picks how tense the front is.
- Wars saved before this change go on under their old rules, without a camp.

## The loop
1. **Mark a site** on the map table. Only the player decides what is built and where.
2. **Crews build it.** Engineers walk to the site, carriers bring crates from the nearest dump, and a lorry brings them when the dump is more than 150 m away. The building rises as they work. No material, no hands or enemy fire means no progress, and the list of works says which.
3. **Beds bring recruits.** The player says how many men he wants: a number, as many as possible, or none. A lorry brings up to a full load of them every hour on the clock, but never more than there are beds, rations and rifles for, or men left in the depots at home.
4. **Training makes them soldiers.** Recruits draw kit, train, and wait in camp for a posting.
5. **Trained men become units.** The player forms fighting units, engineers, supply, medics and mechanics from as many men as he says, one man or everybody. He issues machine guns, medical bags and tools to them, a crate each, sets the strength camp keeps them at, moves men, names leaders, breaks units up and groups them in platoons.
6. **Command keeps up, or not.** There is no limit on units. Headquarters directs two units or platoons without delay, and each command post three more. Every one beyond that makes all orders and reports 30 % slower.
7. **The army goes forward.** Buildings are kept when headquarters moves on. The sector behind still gives beds and storage, and units can be sent from one front to another.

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
| Command post | 4 | Directs 3 more units or platoons without delay, and leads one platoon |
| Signals post | 3 | Orders and reports arrive a quarter faster |
| Watchtower | 3 | A guard on top reports what he sees |
| Gun position | 4 | Room for one more howitzer and its crew |
| Ammunition store | 4 | Room for 24 more shells |

Shelling damages buildings, engineers repair them with more materials, and a building in ruins gives nothing.

## The enemy and the other fronts
They grow by the same sums: beds paid for in materials and put up by men, a lorry of recruits an hour while there are beds, food and rifles, then groups of whatever size their commander has gathered when he decides to send them out. He may also make a group he has larger. Our commanders elsewhere go on building beds and posts by themselves, and ask for no more than an even share of the men we have or can still call up. The enemy keeps a fifth of his back. Empty depots alone do not end such a war: an army gives up when its will is gone and it is also outnumbered two to one.

A sector deep in a country is defended by a share of the men still left in its depots.

## Rules for code
- Never write down a size. `squad["want"]` is the strength a commander set and `Formations.full_strength()` reads it; `squad["kit"]` says what was issued. `InfantrySim.SQUAD_SIZE` belongs to the old opening and old saves only.
- A formation is a record in `SectorSim.squads` with a `branch`. Never list squads by name. `SectorSim.squad_ids(side)` returns the units in the line and `BaseSim.formations()` returns every unit.
- Men in camp have a `job` and no brain of their own. `BaseCrews` moves them. Squads in the line are run by the planner ([D19](00-decisions.md#d19)).
- Lorries and guns that belong to the army have a `home`. The player can drive or fire any of them, so pass the id instead of assuming the first.
- The camp is saved with its sector ([D10](00-decisions.md#d10), [D20](00-decisions.md#d20)). Fronts away from headquarters build and recruit by the same limits in larger steps.
- Every list keeps to nine entries however large the army gets ([D16](00-decisions.md#d16)).

## Known limits
- The headquarters dugout stands in a fixed place in each sector.
- Buildings are seen and walked around, but not entered.
- A howitzer needs three men and a building site has room for four at once. Those come from the gun and the ground, not from a table of units.
- What a lorry holds, prices, labour and training times are tuning values, marked `# assumption:` in the code.
