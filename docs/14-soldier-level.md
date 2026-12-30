# 14: The soldier level

The third of the three levels: country, sector, soldier. One fight is played man by man, by its own rules in
`scripts/core/`, and seen through one soldier's eyes.

## Where it starts

- **Main menu, "Fight as a soldier".** Pick attack or defence, a side and a job. The place and the numbers are made up and not told in advance.
- **A battle in the country.** The window of a base that is fighting has a button, "Fight as a soldier at ...". `FightHandover` takes every man at both bases into the fight, and writes the dead, the ammunition fired and the winner back. Leaving early keeps the losses, and the battle goes on without the player. The country waits meanwhile.

## Rules

| Part | File | What it does |
|---|---|---|
| Weapons | `schemas/small_arms/arms.json`, `small_arms.gd` | Bullets slow down and fall (G7 drag), sights are set to a distance, materials stop a bullet or let it through. Sources are listed in the file; what has none is marked there as an assumption. |
| Ground | `fight_ground.gd` | 360 by 360 m of fields, hedgerows, houses and trenches, the same every time for the same place. |
| A man | `rifleman.gd` | Any height between standing and lying, weapon sway and recoil, separate magazines, wounds, blood, pain and fear. |
| The fight | `firefight.gd` | Steps 60 times a second, separately from the picture, until one side holds the village or gives up. |
| The others | `scripts/ai/fight_mind.gd` | Each knows only what he sees, hears or is told. Reports take 1.8 s to pass. F3 shows what each one is about. |

A man who falls does not end the fight: the player goes on as another man of the same side.

## Trenches

In a battle from the country the trenches, sandbags and pillboxes stand where they were built there, turned so that
the attack comes from the south. A trench bends every nine metres. A man who ducks in it cannot be seen from the
field, and men move along it where they can. Joined trenches are joined here too. One shelled below 35% of its strength is only a ditch.
Pillboxes and garrisons are drawn as sandbags on three sides. Wire, mines and tank traps are not on the ground yet.

## The weapons' shapes

`tools/weapons/build.py` builds every weapon, the grenades and the player's hands from measurements, with Blender's
Python module (`pip install bpy`, Python 3.13). `tools/weapons/pack.gd` packs the result into `assets/weapons/`.
They follow well-known weapons of the 1980s from general knowledge, carry no maker's marks, and use no downloads.
Colour, roughness, wear and shading are stored with each point, and `shaders/weapon.gdshader` draws the grain.
Bolt or slide, magazine, trigger, belt and bipod are separate parts. `ArmMeshes.FORM` says where the sights, the
muzzle and the case port are, and a test checks that nothing stands in the line of sight.

```bash
python tools/weapons/build.py /tmp/w
godot --headless --path . --script res://tools/weapons/pack.gd -- /tmp/w
```

## Not there yet

Vehicles, mounted guns, launchers, mortars, and the sector commander's level in between.
