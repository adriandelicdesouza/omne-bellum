# 05 — Visual & Audio Direction

## Visual Direction: Ravenfield-Poly + Realistic Atmosphere
- **Geometry:** Clean, readable low-poly silhouettes inspired by *Ravenfield*—keeps draw distances large, destructible trench meshes cheap, and multi-era asset production realistic for a small team/solo dev.
- **Color & Lighting:** Grounded, muted military palettes (mud, wet olive, slate, overcast sky, winter dust) with strong directional sun/fog, dynamic weather, and time-of-day shifts.
- **VFX Weight:** Crisp muzzle flashes, tracer arcs, lingering volumetric smoke, dirt plumes, mud kickup, and lingering battlefield debris make simple geometry feel serious and tense.

## Audio Direction: Distant Physically Accurate Soundscape
Audio is a **primary gameplay & mood pillar**, not decorative background noise.

1. **Speed-of-Sound Propagation (~343 m/s):** Distant flashes and impacts arrive *before* their booms. Close supersonic rounds produce a sharp crack before the muffled rifle report.
2. **Distance Attenuation & Low-Pass Filtering:** Sharp gunfire softens into dull rhythmic pops and low rolling thunder over distance, conveying battlefield scale from safety.
3. **Interior / Terrain Occlusion:** Dugouts, canvas tents, basements, and trenches apply dynamic low-pass reverb and muffled earth vibration when shells land nearby. Opening the HQ door instantly reveals the crisp exterior soundscape.
4. **Live Tier 2 Ambient Events:** Off-screen Tier 2 firefights and barrages emit real directional sound events weighted by range, caliber, and terrain—you *hear* a sector heating up before the radio desk reports it.
5. **Radio & Comms Presentation:** Filtered radio text log + era-appropriate audio cues (field-phone ring, analog static click, digital chime, whistle) + short procedural voice barks—atmospheric without drowning the player in chatter.
