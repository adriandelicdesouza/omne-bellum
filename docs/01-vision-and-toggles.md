# 01 — Vision, Camera Contract & Mode Toggles

## Core Fantasy
You live inside an active, persistent war with **no disembodied god-eye camera**. You control your own pace by changing *altitude*—from planning trench lines at your HQ map table to digging mud in a frontline sector.

## Camera & Time-Speed Contract

| Mode | Camera / Body | Allowed Interactions | Time Speed |
| :--- | :--- | :--- | :--- |
| **HQ On Foot** | First-person Commander persona inside a physical HQ base | Walk base, inspect yard/vehicles, talk to staff, interact with stations | **Locked `1x`** |
| **HQ Station: Map Table** | Angled/top-down view of the physical map, screens, or grease-pencil board | Draw trench plans, set depot policies, move frontlines, assign squad orders, inspect intel | **Pause, `1x`, `2x`, `4x`** |
| **HQ Station: Radio / Comms** | Seated at field phone / radio rack / drone wall | Handle squad requests, approve/deny fire missions, initiate persona swap | **Locked `1x`** ([D4](00-decisions.md#d4)) |
| **HQ Station: Desk / Bunk** | Seated at desk or resting in cot | Read/write letters, inspect soldier profiles, sleep (advances clock + recovers fatigue) | **`1x` or Fast-Forward (Sleep)** |
| **Field Persona (SL / Specialist)** | First-person default (optional 3rd-person toggle in field/vehicles) | Shoot, dig, drive, load/fire artillery, issue local fireteam orders (if SL) | **Locked `1x`** |

### Non-Negotiable Rule
**Time cannot be accelerated while possessing a field unit or standing loose in the world.** Fast-forward is strictly a *planning or resting* verb (Map Table or Bunk).

## Configurable Toggle Matrix

| Toggle | Default (Off) | Enabled (On) |
| :--- | :--- | :--- |
| **Offline Persistence** | Classic save/load; war only ticks in-session. | War advances using real-world elapsed time between sessions (safe-cap 24–72h). Opens with a **Morning Sitrep**. |
| **Permadeath** | Commander death respawns/replaces HQ persona. | **Commander-Bound:** Swapped frontline soldiers die permanently and snap you back to HQ; dying as your HQ Commander ends the war. |
| **Human Layer** | Pure tactical/logistics sandbox; bunk is a simple time-skip. | Enables fatigue/sleep, soldier identities, family profiles, procedural letters home, and morale feedback. |
| **Medical Realism** | **Basic:** Single bandage stabilizes and restores combat effectiveness. | **Adaptable Spectrum:** Scales up to bleeding, tourniquets, limb penalties, field-medic stabilization, and evac for severe trauma. |
| **Seasonal Drift** | Locked to chosen biome season. | Gradual seasonal transitions across multi-week campaigns (e.g., autumn rain/mud → winter frost/snow). |

## Controls & Fairness Rules
- **Infantry Controls (Tactical-Light):** Lean, crouch/prone, physical mag check, pocket watch/map check, freelook—grounded tactical feel without 40-key *Arma* overload.
- **Enemy AI Fog-of-War:** **Strict symmetric intel.** The enemy AI Commander only reacts to what its scouts, field phones, observers, or drones actually spot and report—no omniscient cheating.

## War Victory & Defeat Conditions
**Dynamic Theater Control + Exhaustion:** A campaign ends when either side loses its **theater capital/HQ stronghold**, **OR** collapses from **manpower and morale exhaustion** (unable to sustain frontline regiments).

No war lasts for ever. From the third day both sides get fewer recruits, and after the fourth none, while sickness and other duties empty the depots. An army with nobody left to send loses heart within about a day, sooner if it has lost ground. An army short of men only attacks where it is clearly stronger (`TheatreSim.recruiting`, `will_to_fight`). These are tuning values, the same for both sides.

## Edge-Case Interactions
- **Persistence ON + Permadeath ON:** HQ and Commander persona enter a safe "hold/bunker" posture while offline. Offline catch-up can damage defenses and drain supplies, creating an urgent sitrep—but **cannot** kill the player's Commander offscreen.
- **Persistence OFF + Human Layer ON:** Letters and fatigue updates fire on in-game day boundaries during Map/Sleep fast-forward.
