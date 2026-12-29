# Omne Bellum — Studio Pitch

> **Elevator Pitch:**  
> *Omne Bellum* is a single-player, persistent living-war game combining ***Foxhole*’s scale and logistics granularity**, ***Squad*’s slow, tense tactical feel**, and **seamless AI role-swapping**. Play as a grounded persona—running the war from a **physical, interactive HQ base** via map tables, radio desks, and drone monitors, or stepping into the boots of any squad leader, rifleman, logistics driver, or artillery gunner—while the AI competently fills every seat you aren’t occupying.

## Market Gap
- ***Squad* / *Hell Let Loose*:** Great boots-on-the-ground tension, undermined by sensory overload, noisy lobbies, and frantic match resets.
- ***Foxhole*:** Unmatched scale, logistics depth, and trench persistence—but exhausting because every task requires human grind. Log off, and your front collapses.
- **Traditional RTS / Wargames:** Smart macro control, zero human connection to the soldiers in the mud.

**White Space:** A **slower, self-sustaining, single-player living war** that adapts to the player's mood and schedule—high-level planning, quiet logistics runs, or tense trench defense—inside one persistent world.

## Locked Pre-Production Decisions
- **Title:** *Omne Bellum*
- **Engine:** Godot 4 — hybrid GDScript (UI/glue) + optional C#/GDExtension for hot-paths
- **AI & Saves:** Full GOAP squad/soldier planner + SQLite campaign saves + JSON era/mod packs
- **Asset Pipeline:** AI-generated 3D meshes & PBR textures standardized in Blender + procedural triplanar mud/grass/concrete shaders & dynamic weather/wetness
- **Camera:** First-person default with optional third-person toggle in vehicles/field
- **HUD & Medical:** Ultra-minimal diegetic field HUD + adaptable medical realism (basic bandage → elaborate trauma/evac)
- **World Cycle:** Dynamic weather & full 24h day/night cycle (+ optional seasonal drift across multi-week wars)
- **Lead Era (Vertical Slice):** WW2 — wet autumn Normandy hedgerow/farmland (wooden dugout HQ, grease-pencil map, field phone, iron sights, trenches, field artillery)
- **Permadeath Rule:** Commander-Bound (swapped soldiers die permanently; only HQ Commander death ends the war)
- **Victory / Defeat:** Dynamic Theater Control + Exhaustion (enemy capital falls OR army manpower/morale breaks)
- **Factions & Fairness:** Fictionalized inspired factions (moddable to real ones via JSON) + **strict symmetric Fog-of-War** (no omniscient enemy AI)
- **Controls:** Tactical-light (lean, crouch/prone, mag check, watch/map, freelook)
- **Visual Style:** *Ravenfield*-style clean low-poly models + realistic muted palettes, lighting, and heavy VFX
- **Audio Style:** Distant physically accurate soundscape (~343 m/s delay, occlusion, dugout muffling) + filtered radio text/barks
- **Offline Persistence:** Safe-cap catch-up (max 24–72h tick, cautious AI hold, player persona cannot die offscreen)

## Comparable Titles
*Squad*, *Foxhole*, *Mount & Blade*, *Radio Commander*, *This War of Mine*, *Kenshi*, *Ravenfield*.
