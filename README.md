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
- [13 — Ground-Up Architecture](docs/13-ground-up-architecture.md)
- [14 — The Soldier Level](docs/14-soldier-level.md)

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
You run one side of a war over a whole country, seen from above and as close as you like. Each side starts with one town and no army.

1. **Build your town.** A refinery turns what the land gives into materials, factories make rations, rifles, ammunition and kit, and a garage makes trucks, guns and tanks. Click the town to open its window.
2. **Claim the land next to you.** Click a neighbouring hexagon to start a base there. Trucks bring the materials by themselves, to whoever has been short for longest.
3. **Decide what each base keeps.** Soldiers eat rations, so the rations a base keeps decide how many can live there. They come by themselves when there are kits and rifles. The staff fills in whatever you leave alone.
4. **Dig in where you want.** Trenches, wire, sandbags, tank traps, bunkers and gun positions go exactly where you point them. Digging takes no materials. Lead a trench up from the base, set it across the way the enemy comes and give it bends: fire along a straight one finds everybody in it, and shells can cut it.
5. **Pick your technology.** Press `T` for 27 steps in five branches, paid for in materials at your home town.
6. **Keep it standing.** Bases outside your home town use maintenance supplies, one an hour for each thing that stands there. Without them they start to fall apart after a day or so. Factories make the supplies and trucks bring them.
7. **Make it stronger.** A base you have held for 14.5 hours can be raised to braced works, and after 60 hours to concrete. Gun casemates shell whoever attacks within 120 degrees of where they face.
8. **Work the backline.** A storage depot lets a base keep more and speeds up its trucks. With mass production, three or more crates of the same thing at once cost less each.
9. **Name the next town to take.** Your soldiers attack when they have the men and the ammunition for it. Hold enough victory towns, or outlast the other army, and the war is won. A base that is taken falls into ruin and has to be built again before anyone holds the ground.

The enemy plays by the same rules, and you only know of him what your people have seen.

### Dev console
The key left of `1` (`` ` ``) opens a console over any screen, and stops the game while it is open. `help` lists the commands. The quickest ways into the parts that take long to reach:
- `skip 3d` runs a campaign three days ahead, `skip battle` runs it to your next battle, and `staff on` lets the computer play your side meanwhile.
- `battle 20` starts a battle with 20 men on each side, and `join` takes you into it as a soldier.
- `give all`, `men 50`, `tech all` and `finish` fill, man, teach and build.
- In a fight: `god`, `ammo on`, `spawn 5 them here`, `freeze`, `speed 0.2`.

Commands live in `scripts/ui/dev_commands.gd`, one row each.

### Controls
| Key | |
| :--- | :--- |
| Left mouse | Pick something, or drag the land |
| Right mouse | Turn and tilt the view |
| Wheel | Closer and further |
| `W` `A` `S` `D`, `Q` `E`, `H` | Move, turn, back to your home town |
| `Space`, `1` `2` `3` | Pause and speed |
| `R` | Turn what you are about to put down |
| `Ctrl` or `Shift` click | Order five, or keep an order coming |
| `T` | Technology |
| `F5` | Save |
| `Esc` | Close what is open, or the menu |

### Where the rebuild stands
The game today is the country level and the soldier level: any battle can be fought as one of its soldiers ([14: The Soldier Level](docs/14-soldier-level.md)). Commanding a single hexagon and the walk-in headquarters are still to come. The earlier first-person game is not in the new menu. Its code is still here: open `scenes/main.tscn` in Godot and run that scene. [13: Ground-Up Architecture](docs/13-ground-up-architecture.md) describes the rebuild. The pillars and spec pages above describe the whole game, not only what is playable today.
