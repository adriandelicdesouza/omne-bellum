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

## Development Conventions & CI Gates
- [CLAUDE.md](CLAUDE.md) — Binding rules & issue workflow
- [AGENTS.md](AGENTS.md) — Agent build rules, invariants & pitfalls
- [CONTRIBUTING.md](CONTRIBUTING.md) — Branches, PRs, releases & disk hygiene
- [Agent Dispatch Prompt](docs/AGENT_PROMPT.md) — Copy-paste prompt for agent tasks

Run all local CI gates before opening a PR:
```powershell
powershell -ExecutionPolicy Bypass -File tools/ci_local.ps1
```

## Example Data Packs
- [WW2 Vertical Slice Pack](schemas/era_pack_ww2.example.json)
- [Ukraine-Style Modern Pack](schemas/era_pack.example.json)

## Local Setup (Windows `D:\developing`)
```powershell
cd D:\developing
git clone https://github.com/adriandelicdesouza/omne-bellum.git
cd omne-bellum
```
Open `project.godot` in **Godot 4.3+** and press **Play**.

### Current Controls (Vertical Slice M1)
- `WASD` Move / Drive Truck / Crank 105mm Aim · `Q`/`E` Lean · `C` Crouch · `Z` Prone
- `F` Interact with HQ Station (**Map Table**, **Radio Desk**, **Bunk**) or Board **Logi Truck** / Man **105mm Howitzer**
- `1–9` Pick option in open HQ Station list · `Esc` Step Away
- `R` Load/Unload Truck Ammo Crates (at depots) or Load 105mm Shell · `Space` Fire 105mm Howitzer
- `H` Return to HQ Commander (triggers 5s AI Hold/Resume grace window)
- `V` Toggle 1st / 3rd Person · `T` Check Pocket Watch / Convoy Manifest / 105mm Firing Card · `F3` GOAP Plan Inspector
