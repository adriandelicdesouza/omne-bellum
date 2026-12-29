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

## Mix-and-Match Compatibility Rules
- Pair any `era_id` **equipment/doctrine pack** with any `environment_biome` (`europe_farmland`, `mountain_valley`, `desert_highway`, `urban_ruins`, `winter_steppe`).
- Optional **Hybrid Overrides** let players swap individual subsystems (e.g., *WW2 trenches + Ukraine-style drone spotting*, or *Cold War armor in Afghan mountains*).

## Weapon numbers (optional `weapons` block)
A pack may give numbers for any weapon named in its `weapon_pool`: `display_name`, `muzzle_velocity_mps`, `magazine_rounds`, `carried_rounds`, `cycle_sec`, `reload_sec`, `ai_interval_sec`, `burst`, `dispersion_mrad`, `damage`. Fields left out, or a pack with no `weapons` block, use the defaults in `scripts/core/combat_model.gd`. `tools/check_schemas.py` rejects unknown fields and values that are not above zero.

See example packs:
- `schemas/era_pack_ww2.example.json`
- `schemas/era_pack.example.json`
