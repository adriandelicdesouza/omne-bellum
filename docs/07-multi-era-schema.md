# 07 — Multi-Era & Mix-and-Match Data Schema

All four target eras run on the **exact same simulation core**. Eras are data-driven JSON/Resource packs overriding ballistics, comms latency, intel tools, logistics risk, trench modifiers, and AI doctrine weights.

## Factions
**Fictionalized, era-inspired factions** with distinct silhouettes, flags, palettes, and doctrines—cleanly supporting multi-era mix-and-match with zero historical baggage. Real-world faction packs remain straightforward to add as JSON mods.

## Era Comparison Matrix

| Era Pack | HQ Environment | Intel & Comms | Core Logistics | Tactical Signature |
| :--- | :--- | :--- | :--- | :--- |
| **WW2** *(Lead Slice)* | Wooden dugout, oil lamp, grease-pencil map | Runners, field phones, flares | Railheads & heavy trucks | Connected trenches, iron-sight firefights, line-of-sight artillery |
| **Cold War Proxy** | Canvas command tent, teletype, radio racks | Analog radio nets, spotter planes | Convoy corridors, early helis | Mechanized ambushes, RPG threats, contested highways |
| **Modern (Afghanistan)** | Tactical Ops Center (TOC), digital monitors | Digital BFT, satellite/HUD pings | FOB air & ground lift | Asymmetric patrols, elevation control, IED/road clearance |
| **Ukraine-Style** | Camouflaged basement bunker, drone wall | Live drone feeds & overhead spotting | Dispersed micro-caches | Drone-corrected artillery, FPV attrition, anti-drone netted trenches |

## The packs that ship
| `era_id` | File | Brings |
| :--- | :--- | :--- |
| `ww2_western_front` | `schemas/era_pack_ww2.example.json` | Bolt rifles, field telephone (12 s delay), bonneted lorry |
| `cold_war_proxy` | `schemas/era_pack_cold_war.example.json` | Assault rifles, rockets, spotter plane, supply helicopter, tracked carrier |
| `afghanistan_modern` | `schemas/era_pack_afghanistan.example.json` | Surveillance drone, thermal sights, supply helicopter, wheeled vehicle, bombs in the road |
| `ukraine_modern` | `schemas/era_pack.example.json` | Live drone picture, strike drones, jamming, netting, tracked fighting vehicle, 155 mm guns |

## Mixing eras
- Any era can be fought in any country (`europe_farmland`, `mountain_valley`, `desert_highway`, `urban_ruins`, `winter_steppe`). Picking an era suggests its `home_biome`.
- **New campaign → Era → Mix in parts of other eras** takes any of seven parts from another pack. Both armies get it. Taking a part from an era that has none of it removes it.
- The mixed pack is stored whole in the save, so a campaign keeps its rules even if a pack file later changes or disappears.

| Part | Pack fields it moves |
| :--- | :--- |
| Weapons | `weapon_pool`, `weapons`, `loadout`, `launcher`, `artillery` |
| Radios | `comms` |
| Aircraft and drones | `air` |
| Armour | `armor` |
| Supply | `logistics` |
| Tactics and fieldworks | `trench_modifiers`, `doctrine_weights` |
| Uniforms and headquarters | `look`, `hq_scene`, `people` |

## Making your own era pack
1. Copy one of the shipped packs and give it a new `era_id` (lower-case letters, digits and `_`). A pack with the `era_id` of a shipped era replaces it.
2. Put the `.json` file in the mods folder, or in a folder of its own inside it. **New campaign → Era → Open the folder for your own era packs** opens it; on Windows it is `%APPDATA%\Godot\app_userdata\Omne Bellum\mods`.
3. Open the era list again. No restart is needed. A file with a mistake is left out, and the list names the file and its first mistake.

[`schemas/era_pack.schema.json`](../schemas/era_pack.schema.json) describes every field. The game (`scripts/core/pack_check.gd`) and CI (`tools/check_schemas.py`) both read that file, so they agree. An editor that knows JSON Schema can check a pack as you type if you point it at the schema. Unknown fields are refused, which catches spelling mistakes.

A pack holds numbers and names only. It cannot contain code, models or sounds; shapes are picked from the lists below.

## Fields
Everything marked optional has a fallback, so packs written for an earlier version keep loading (D20).

| Field | Meaning |
| :--- | :--- |
| `year`, `summary`, `home_biome` | Optional. Place in the era list, one line about the era, and the country it suggests. |
| `hq_scene` | `hq_wooden_dugout`, `hq_canvas_tent`, `hq_toc` or `hq_basement_bunker`. Any other name gives the dugout. |
| `comms.base_latency_sec` | Seconds before an order or a report arrives. One second is 15 seconds on the clock. |
| `comms.jamming_susceptibility` | 0 to 1. Costs strike drones and watchers. |
| `comms.supports_live_drone_feed`, `supports_bft_pings` | A screen in headquarters with the drone's picture; squad reports every 4 s instead of the usual interval. |
| `comms.desk_name` | Optional. Name of the radio desk. |
| `logistics.truck_name`, `truck_model`, `interdiction_risk` | Optional. The lorry (`bonnet`, `cab_over`, `pickup`) and the chance that a convoy is hit on its last stretch. |
| `logistics.road_bombs` | Optional. `count` bombs in our supply road and `relay_sec` until a new one is laid. |
| `trench_modifiers` | Whether bunkers and netting can be built, and how well both sides see in the dark (`thermal_signature_weight`). |
| `doctrine_weights` | Gap between men, tempo of the guns, and whether the enemy masses early or keeps probing. All are measured against the 1944 pack. |
| `weapons` | Optional numbers for weapons in `weapon_pool`, and `model`: `bolt_rifle`, `assault_rifle`, `curved_rifle`, `machine_gun` or `belt_gun`. Fields left out use `scripts/core/combat_model.gd`. |
| `loadout` | Optional. Rifle and machine gun for each side. |
| `launcher` | Optional. The squad's explosive weapon. `scatter_m` is the spread at `max_range_m` and shrinks in step with the distance. |
| `artillery` | Optional. Name of the gun and its danger area against a 105 mm shell. |
| `air.recon`, `air.strike`, `air.lift` | Optional. A watcher (`quad` or `plane`), strike drones and supply helicopters. |
| `armor` | Optional. One light vehicle a side, tracked or wheeled. |
| `look` | Optional. Colours of cloth and helmet for each side, and `helmet_shape`: `brim`, `flared`, `modern` or `cap`. |
| `people` | Optional. First names, home towns and trades for the men on the roll. |
| `assumptions` | Optional. Which numbers have no cited source, and why each was chosen. `*` stands for any name, and a path covers everything below it. The game ignores it. |

These required fields describe an era but change nothing in the game yet: `comms.supports_field_phone`, `comms.supports_runners`, `logistics.primary_transport`, `logistics.interdiction_threat`, `logistics.recommended_cache_dispersion` and `environment_tags`.

## Where the numbers come from
Each pack's `assumptions` says of every number where it comes from. Muzzle velocities, magazine sizes and the 40 mm grenade's speed and range name the page they were checked against; most of those pages are reference sites, not original manuals. Everything else is marked as an estimate or a tuning value. `tools/check_schemas.py` refuses a shipped pack with an unmarked number (D8). A more exact entry goes above a general one. When you find a source, name it in that entry, and never cite a page you have not read.

## Limits
- Each side has one armoured vehicle in the sector being fought in full. It cannot be crewed by the player, and there are no tanks.
- Other fronts are abstract battles. Strike drones count there; vehicles and watchers do not.
