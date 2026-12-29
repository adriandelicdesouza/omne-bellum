# Omne Bellum

A single-player, persistent living-war sandbox combining **Foxhole's scale and logistics granularity**, **Squad's slow tactical tension**, a **physical interactive HQ base**, and **seamless AI role-swapping**.

## Core Pillars
- **Grounded Command:** Run the war as a physical Commander persona inside an interactive HQ (map table, radio desk, logistics board, bunk/letters)—no disembodied god-eye camera.
- **Seamless AI Handoff:** Swap between HQ Commander, Squad Leader, and any Specialist (infantry, medic, engineer, logistics driver, field artillery). AI competently fills every unpossessed seat.
- **Slow Tempo & Acoustic Atmosphere:** Logistics paces offensives. Distant, physically accurate audio (~343 m/s delay, terrain/dugout occlusion, off-screen artillery rumble) carries tension between engagements.
- **One Engine, Every Era:** Data-driven era packs (WW2, Cold War Proxy, Modern/Afghanistan, Ukraine-style) plus mix-and-match environments.

## Visual & Audio Target
- **Visuals:** *Ravenfield*-style clean low-poly geometry with realistic muted palettes, atmospheric lighting, and heavy smoke/tracer/weather VFX.
- **Audio:** Speed-of-sound propagation delay, distance low-pass filtering, interior bunker muffling, and filtered radio text + procedural barks.

## Spec Index
- [Studio Pitch](docs/pitch.md)
- [00 — Locked Decisions (D1–D22)](docs/00-decisions.md)
- [01 — Vision, Camera & Toggles](docs/01-vision-and-toggles.md)
- [02 — Interactive HQ & AI Role Handoff](docs/02-hq-and-role-handoff.md)
- [03 — 3-Tier Simulation & Persistence](docs/03-simulation-and-persistence.md)
- [04 — Logistics, Trenching & Artillery](docs/04-logistics-trenching-artillery.md)
- [05 — Audio & Visual Direction](docs/05-audio-and-visuals.md)
- [06 — Human Layer (Optional)](docs/06-human-layer.md)
- [07 — Multi-Era Data Schema](docs/07-multi-era-schema.md)
- [08 — WW2 Vertical Slice & Roadmap](docs/08-vertical-slice-roadmap.md)
- [09 — Tech Stack, GOAP AI & AI Asset Pipeline](docs/09-tech-ai-assets.md)
- [10 — Issue Templates](docs/10-issue-templates.md)
- [11 — Bases and Formations](docs/11-bases-and-formations.md)
- [12 — The Generated Country](docs/12-generated-country.md)

## Development Conventions & CI Gates
- [CLAUDE.md](CLAUDE.md) — Binding rules & issue workflow
- [AGENTS.md](AGENTS.md) — Agent build rules, invariants & pitfalls
- [CONTRIBUTING.md](CONTRIBUTING.md) — Branches, PRs, releases & disk hygiene
- [Agent Dispatch Prompt](docs/AGENT_PROMPT.md) — Copy-paste prompt for agent tasks

Run all local CI gates before opening a PR:
```powershell
powershell -ExecutionPolicy Bypass -File tools/ci_local.ps1
```

## Era Packs
- [World War II (1944)](schemas/era_pack_ww2.example.json)
- [Cold War Proxy (1970s)](schemas/era_pack_cold_war.example.json)
- [Mountain Patrols (2000s)](schemas/era_pack_afghanistan.example.json)
- [Modern Attrition (2020s)](schemas/era_pack.example.json)

Any part of one era can be mixed into another, and your own packs go in a mods folder. See [07 — Multi-Era Data Schema](docs/07-multi-era-schema.md).

## Local Setup (Windows `D:\developing`)
```powershell
cd D:\developing
git clone https://github.com/adriandelicdesouza/omne-bellum.git
cd omne-bellum
```
Open `project.godot` in **Godot 4.8**, the version it is tested on, and press **Play**. (4.3 is the oldest version the project aims for, but nobody has tried it there.)

On Windows the game draws with Direct3D 12, because Vulkan often shows only a black screen on Snapdragon X chips. If the picture stays black, start `OmneBellum.exe` with `--rendering-driver vulkan` or `--rendering-method mobile`. The log is in `%APPDATA%\Godot\app_userdata\Omne Bellum\logs`.

### How it plays
On a first campaign, short notes walk you through the opening: the map table, the first beds, an order, more men, the supply runs, taking over a man in the field, the guns and the attack. They stay until the first town is won, and say how to recover from a failed attack. `O` takes out the operation order again at any time on foot, with the state of the fronts.

The game opens on a folder of papers: continue, load, or start a new campaign and pick the era, the kind and size of the country, what your lorries bring on the first trip, how tense the front is, and how hard the guns, wounds and seasons should be. You begin with the men and stores you loaded, a lorry, a howitzer and a dugout, and no units: how many men fight, build or carry, in groups of what size and with which weapons, is up to you. Everything else you build. How many men you can keep depends on beds, food, rifles and what the country has left. The enemy loads and grows by the same rules, and nobody can tell you how many he is or where. Every war has a country of its own, with rivers, bridges, forests, towns and sometimes a coast, laid out in hexagons 4 km across: cities, towns, open fields and crossroads with supply yards, up to 725 of them over 100 by 100 km. Your headquarters stands in one of them. Get three men into the town in front of you, clear it and hold it for ten minutes on the clock, then move headquarters and go on towards the enemy's capital. The war ends when a capital falls, or when an army has no men left to send and no will to go on. The last report then gives the totals, and you can begin again.

1. **Map table:** pick a squad or a platoon, pick an order, click the map. Under Build, choose a building and click where it should stand. Engineers and carriers then put it up. The mouse wheel zooms, holding it down slides the map, and a right click turns the building. Drag to draw a trench or another fieldwork. Call artillery on what has been reported. In later eras, send the watcher and the strike drones from the same sheet. The theatre map shows the other fronts, and lets you choose which one is fed with men and convoys first.
2. **Radio desk:** answer squads that call for help, or take over a squad leader, a lorry or a howitzer.
3. **Logistics board:** start the supply runs, set how much of each crate the front should hold, and give convoys an escort. Where bombs are buried in the road, order it swept.
4. **Personnel desk:** run the army: how many recruits you want, new units of any size and what they carry, platoons, lorries and guns. Move men between units and name leaders. Also read and answer letters, and see the roll, the losses and past sitreps.
5. **In the field:** shoot, dig, treat the wounded and give orders on the spot. Carry a crate by hand from the depot or a lorry to a squad, a building site or the gun. `H` brings you back to the dugout.
6. **Bunk:** sleep and let the front fight on. The Forward Depot runs dry in about ten minutes unless crates move.

### Controls
| Key | On foot | Truck | Howitzer |
| :--- | :--- | :--- | :--- |
| `WASD` | Move | Drive | Traverse and range, or the sights in mils on the manual steps |
| `Shift` / `C` / `Z` | Sprint / crouch / prone | | `Shift`: turn the sights finely |
| `Q` / `E` | Lean | | |
| `Alt` | Look around without turning | | |
| `1`–`9` | | | Pick a target, or a charge |
| Left mouse or `Space` | Fire | | Fire |
| Right mouse | Aim | | |
| `R` | Reload | Load or unload crates at a depot | Load a shell |
| `F` | Use, dig, treat a casualty, take ammunition, pick up or put down a crate | | |
| `B` / `N` / `G` | Bandage / tourniquet / throw smoke | | |
| `Tab` | Squad orders, when you are the squad leader | | Fire-plan map (assisted step) |
| `V` | Third person | | |

Everywhere: `T` watch, kit and objective · `O` operation order (on foot or in the field) · `H` return to HQ · `1–9` pick from an open list · `Esc` step away, or open the folder to save and change settings · `F1` controls · `F3` AI plan inspector

Keys can be changed under Settings, then Change the keys. The mouse buttons, `Esc` and the number keys stay as they are.
