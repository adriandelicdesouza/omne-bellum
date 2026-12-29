# 12: The generated country

Adrian's direction of 2026-12-29: *procedurally generated mapping*, and *vast maps like Foxhole*. Every new war is now fought over a country made from its seed. This page says how that works. It builds on [03 (simulation)](03-simulation-and-persistence.md), [05 (visuals)](05-audio-and-visuals.md) and [11 (bases)](11-bases-and-formations.md).

Code: `scripts/core/world_map.gd` (the land), `country_layout.gd` (what stands on it), `sector_terrain.gd` (the ground of one region), `theatre_sim.gd` (the war over all of them), `scripts/world/country_view.gd` and `country_sheet.gd` (how it looks). Checks: `tests/suites/suite_country.gd`.

## Size
A region is 4 km by 4 km, four times the ground of the hand-made sector. The player picks the size of the country for a new war:

| Choice | Regions | Ground |
| :--- | :--- | :--- |
| Small | 5 by 3 | 20 by 12 km |
| Broad | 7 by 5 | 28 by 20 km |
| Vast (default) | 9 by 5 | 36 by 20 km |
| Endless | 11 by 7 | 44 by 28 km |

Each row of regions is a road from our side to the enemy's, with one front on it. The capitals stand at the two ends of the middle road.

## One land, not a set of tiles
`WorldMap` answers for any point of the country: how high it is, whether it is wooded or parcelled into fields, how far the next river is. It needs only the seed, the biome and the size, so none of this is saved. Regions are cut from it, which is why hills, rivers, forests and roads go on across every border.

- **High ground** stands between the rows, so each row has a valley an army can move along.
- **Great rivers** run north to south, about one for every three columns. Streams join them from the side. Water never runs uphill.
- **The sea** lies along the north or the south edge in some countries. Regions there have ports.
- **Roads** run through every region from west to east and from north to south, and meet in its town. They cross rivers on bridges.
- **Five biomes** differ in relief, water, woods and fields. Desert river beds are dry.

## A region
A town to take, both sides' first lines, depots, up to nine hamlets, farms and woods. `SectorLayout.SITES` lists the places worth holding, as `{"pos", "kind", "name"}`. The kinds are village, farm, crossing, wood and hill. Nothing in the map says who holds them or where the enemy is.

The camp keeps clear of rivers and the town is always within reach of the guns at headquarters.

## Water
- Wading is slow, and nobody walks into water deeper than 1.5 m.
- Lorries can ford 0.75 m. For anything deeper they need a bridge.
- Nothing can be built in water.

## The war over it
- What the regions behind the front produce is added to each army's supplies. A broad country has more factories, more recruits and more fronts.
- A long war takes longer to run out of men, and one lost region hurts morale less the more regions there are.
- An army pushed back near its capital finds stronger garrisons there.

## What stays as it was
- Wars saved before this change keep their fifteen sectors and the hand-made Normandy one (D20).
- One region at a time is simulated man by man, the one headquarters is in. The others are fought in the abstract (D7).

## Limits
- The dugout stands at the same place in every region. The land around it changes.
- Bridges cannot be destroyed yet.
- The map table shows the middle 3.8 by 2.1 km of a region, where the fighting is. The hills north and south of it can be walked but are not on the sheet.
- Neighbouring regions are seen on the horizon but cannot be walked into. Headquarters moves there instead.
- Loading a region takes about three seconds.

## Assumptions
Marked `# assumption:` in the code: wading depth and speed, fording depth, river depth, clear-air visibility, ore and oil from regions held.
