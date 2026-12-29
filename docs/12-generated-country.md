# 12: The generated country

Adrian's direction of 2026-12-29: *procedurally generated mapping*, and *vast maps like Foxhole*. Every new war is now fought over a country made from its seed. This page says how that works. It builds on [03 (simulation)](03-simulation-and-persistence.md), [05 (visuals)](05-audio-and-visuals.md) and [11 (bases)](11-bases-and-formations.md).

Code: `scripts/core/world_map.gd` (the land), `country_layout.gd` and `tile_layout.gd` (what stands on it), `sector_terrain.gd` (the ground of one region), `theatre_sim.gd` (the war over all of them), `scripts/world/country_view.gd` and `country_sheet.gd` (how it looks). Checks: `tests/suites/suite_hexagons.gd`, and `suite_country.gd` for square countries.

Adrian's second direction of the same day, with a detailed map of a Normandy town as the measure: towns that dense, *different styles of tiles* (town, city, field, roadway and supply), *organized in hexagons across a total of 100 by 100 km*, with field and road tiles not labelled.

## Size
A tile is a hexagon 4 km wide, standing on a point. The player picks the size of the country for a new war:

| Choice | Hexagons | Ground |
| :--- | :--- | :--- |
| A province | 7 by 7 = 49 | 30 by 25 km |
| Half a country | 13 by 15 = 195 | 54 by 53 km |
| The whole country (default) | 25 by 29 = 725 | 102 by 102 km |

Each row of tiles is a road from our side to the enemy's, with one front on it. The capitals stand at the two ends of the middle row.

## Four styles of tile
`WorldMap.Style`, laid out by `scripts/core/tile_layout.gd`:

| Style | About how many of 725 | What stands there | Named on the theatre map |
| :--- | :--- | :--- | :--- |
| City | 23 | 700 houses, ring streets, taller blocks, ten or so strongpoints | yes |
| Town | 81 | 360 houses, closed rows in the middle, gardens at the edge, hospital, school, works, station, cemetery | yes, once zoomed in |
| Road and supply | 150 | a highway junction, houses along the road, a supply yard with sheds | no |
| Field | 470 | a walled farm to take, nine more farms, big fields, more woods | no |

- **Cities** lie at least four steps apart. **Highways** link each to its nearest two, and the two capitals to each other. A highway makes a road tile of any open country it crosses.
- **Streets** grow out of the roads, houses line both sides of every street, lots with hedges or walls lie behind them, and fields begin where the lots end. Houses never overlap one another, a road or water.
- **Strongpoints** are big buildings and yards with a name: they are in `SectorLayout.SITES` with the kind `strongpoint`.
- **Fields** (`scripts/core/fields.gd`) are rows of parcels that lie at an angle and bend slightly, with pasture, stubble, plough, green crop or hay. The ground, the paper map and the hedges all read the same plan. Crops do not hide anybody.
- **Roads meet at the borders.** `WorldMap.gates()` gives the same crossings to both tiles.
- **In the war,** convoys are fastest over road tiles and slowest over fields, and losing a city hurts morale about four times as much as losing fields.

## One land, not a set of tiles
`WorldMap` answers for any point of the country: how high it is, whether it is wooded or parcelled into fields, how far the next river is. It needs only the seed, the biome and the size, so none of this is saved. Regions are cut from it, which is why hills, rivers, forests and roads go on across every border.

- **High ground** stands between the rows, so each row has a valley an army can move along.
- **Great rivers** run north to south, about one for every three columns. Streams join them from the side. Water never runs uphill.
- **The sea** lies along the north or the south edge in some countries. Regions there have ports.
- **Roads** run through every region from west to east and across its other borders, and meet in its town. They cross rivers on bridges.
- **Five biomes** differ in relief, water, woods and fields. Desert river beds are dry.

## A tile
A place to take, both sides' first lines, depots, farms and woods. `SectorLayout.SITES` lists the places worth holding, as `{"pos", "kind", "name"}`. The kinds are city, village, strongpoint, farm, crossing, wood and hill. Nothing in the map says who holds them or where the enemy is.

The camp keeps clear of rivers and the town is always within reach of the guns at headquarters.

## Water
- Wading is slow, and nobody walks into water deeper than 1.5 m.
- Lorries can ford 0.75 m. For anything deeper they need a bridge.
- Nothing can be built in water.

## The war over it
- All 29 fronts of the whole country are fought at once. A deep country has more men to give, and a front that is pushed back calls up those of its own stretch.
- What the regions behind the front produce is added to each army's supplies. A broad country has more factories, more recruits and more fronts.
- A long war takes longer to run out of men, and one lost region hurts morale less the more regions there are.
- An army pushed back near its capital finds stronger garrisons there.

## What stays as it was
- Wars begun in a country of square regions (5 by 3 to 11 by 7) keep it. `WorldMap` and `CountryLayout` still make exactly that ground.
- Wars saved before that keep their fifteen sectors and the hand-made Normandy one (D20).
- One region at a time is simulated man by man, the one headquarters is in. The others are fought in the abstract (D7).

## Limits
- The dugout stands at the same place in every region. The land around it changes.
- Bridges cannot be destroyed yet.
- The map table shows the middle 3.8 by 2.1 km of a tile, where the fighting is. The hills north and south of it can be walked but are not on the sheet.
- Neighbouring regions are seen on the horizon but cannot be walked into. Headquarters moves there instead.
- Loading a tile takes a few seconds, a city longest.
- Nobody has yet crossed a city by hand or measured its frame rate on a real graphics card. From about 190 m on, houses are drawn a block of 80 m at a time, as plain walls, roofs and windows. In a test view down a city street this cut the picture from 1.34 to 0.89 million triangles and from 864 to 437 draw calls.

## Assumptions
Marked `# assumption:` in the code: wading depth and speed, fording depth, river depth, clear-air visibility, ore and oil from regions held, how many cities and towns there are, how dense they are, the shares of crops, what a style is worth to morale, how many men a deep country has, and how fast convoys cross it.
