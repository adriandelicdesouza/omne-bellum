# 05 — Visual & Audio Direction

## Visual Direction: Ravenfield-Poly + Realistic Atmosphere
- **Geometry:** Clean, readable low-poly silhouettes inspired by *Ravenfield*—keeps draw distances large, destructible trench meshes cheap, and multi-era asset production realistic for a small team/solo dev.
- **Soldiers:** One skinned body per uniform. `SoldierView` bends each limb to a target, so boots stay planted, hands hold the weapon, and men kneel, crawl, dig, bandage and fall without stored animations. The same arms are drawn in first person.
- **Color & Lighting:** Grounded, muted military palettes (mud, wet olive, slate, overcast sky, winter dust) with **dynamic weather and a full 24h day/night cycle** (dark tense nights where flares and muzzle flashes pop) plus optional **seasonal drift** over multi-week campaigns.
- **Field HUD:** **Ultra-minimal & diegetic**—no permanent minimap or arcade clutter. Check compass/pocket watch/map physically, perform physical magazine checks, and read fire intensity through subtle suppression vignettes.
- **Country view from above:** Near photographic. The view starts steep and with a long lens, and still turns and tilts freely. A low, crisp sun throws long shadows; ground, walls and roofs carry CC0 pictures (`Surfaces`). The region's climate decides the rest: autumn fields and tiled roofs, snow and bare trees, or sand, flat roofs, walled yards and palms. Trenches and shell holes are drawn cut into the ground, broken houses lose their roofs and show their rooms, and shells leave marks on the land (`BattleMarks`, picture only).
- **VFX Weight:** Crisp muzzle flashes, tracer arcs, lingering volumetric smoke, dirt plumes, mud kickup, and lingering battlefield debris make simple geometry feel serious and tense.

## Audio Direction: Distant Physically Accurate Soundscape
Audio is a **primary gameplay & mood pillar**, not decorative background noise.

1. **Speed-of-Sound Propagation (~343 m/s):** Distant flashes and impacts arrive *before* their booms. While the clock is paused, sounds in the world and on their way wait with it. Close supersonic rounds produce a sharp crack before the muffled rifle report.
2. **Distance Attenuation & Low-Pass Filtering:** Sharp gunfire softens into dull rhythmic pops and low rolling thunder over distance, conveying battlefield scale from safety.
3. **Interior / Terrain Occlusion:** Dugouts, canvas tents, basements, and trenches apply dynamic low-pass reverb and muffled earth vibration when shells land nearby. Opening the HQ door instantly reveals the crisp exterior soundscape.
4. **Live Tier 2 Ambient Events:** Off-screen Tier 2 firefights and barrages emit real directional sound events weighted by range, caliber, and terrain—you *hear* a sector heating up before the radio desk reports it.
5. **Radio & Comms Presentation:** Filtered radio text log + era-appropriate audio cues (field-phone ring, analog static click, digital chime, whistle) + short procedural voice barks—atmospheric without drowning the player in chatter.
6. **Audio Asset Pipeline:** Field recordings under CC0, cut by `tools/sounds/build.py` and packed by `tools/sounds/pack.gd` into `assets/sounds/`, several takes to a sound. Distance and walls are low-pass buses (`SoundBank.AIR_HZ`), rooms a reverb bus. Only the shell's whistle and the small drone's buzz are made by code.
7. **Silence is allowed:** No constant wind, hiss or hum. A quiet field is quiet.
