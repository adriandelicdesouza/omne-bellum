# 14: The soldier level

The third of the three levels: country, sector, soldier. One fight is played man by man, by its own rules in
`scripts/core/`, and seen through one soldier's eyes.

## Where it starts

- **Main menu, "Fight as a soldier".** Pick attack or defence, a side and a job, and if wanted the country, the time and
  weather, how dug in and how damaged the village is, and how many men each side has. What is left at "Any" or "Not said" is
  made up and not told in advance. "Fight somewhere else" after a fight keeps the choices. With fewer men than jobs, the player
  still gets the job picked.
- **A battle in the country.** The window of a base that is fighting has a button, "Fight as a soldier at ...". `FightHandover` takes every man at both bases into the fight, and writes the dead, the ammunition fired and the winner back. Leaving early keeps the losses, and the battle goes on without the player. The country waits meanwhile.

## Rules

| Part | File | What it does |
|---|---|---|
| Weapons | `schemas/small_arms/arms.json`, `small_arms.gd` | Bullets slow down and fall (G7 drag), sights are set to a distance, materials stop a bullet or let it through. Sources are listed in the file; what has none is marked there as an assumption. |
| The air | `fight_air.gd` | Hour, haze, light, sun and wind, from the fight's seed. The picture, the eyes, the bullets and the smoke all read it. |
| Ground | `fight_ground.gd` | 360 by 360 m of fields, hedgerows, houses and trenches, the same every time for the same place. |
| A man | `rifleman.gd` | Any height between standing and lying, weapon sway and recoil, separate magazines, wounds, blood, pain and fear. |
| The fight | `firefight.gd` | Steps 60 times a second, separately from the picture, until one side holds the village or gives up. |
| The others | `scripts/ai/fight_mind.gd` | Each knows only what he sees, hears or is told. Reports take 1.8 s to pass. F3 shows what each one is about. |

A man who falls does not end the fight: the player goes on as another man of the same side.

## Handling

It follows the game Squad: its developers' notes on the
[infantry overhaul](https://www.joinsquad.com/archive/infantry-combat-overhaul-10b70), later
[patch](https://www.joinsquad.com/updates/squad-9-0-release-notes) [notes](https://patched.gg/games/squad/squad-104-patch-notes),
and timed runs. Squad publishes no numbers for sway, recoil or suppression, so ours are tuned by play and marked as assumptions.

- **Stamina.** 43 s of sprinting empties it. Below half he slows down, but he can always run. It comes back fastest lying down and still. Crawling, jumping and climbing cost some. A thin line in the corner shows it while he is short of it, and is gone when he is not.
- **Sway.** Running, turning, changing stance and raising the weapon unsettle it, and it calms down in a second or two, faster when low or rested and slower when spent. `Shift` while aiming holds his breath, which steadies him over two seconds and lets him look closer.
- **Recoil.** It is in the weapon and the hands, never in the view. Each shot pushes the weapon back into his shoulder and it rides up (`Rifleman.ride`). Moving the mouse down brings the weapon down first and turns his look only after that; left alone, it comes back in about a second. A shot also throws the sights out of line (`Rifleman.tilt`), which only time puts right. Every push is spread over some hundredths of a second, so nothing jerks. The round goes where the barrel points. Crouching, lying down and resting the weapon all help.
- **From the hip** the weapon turns ahead of his look, within a cone.
- **Suppression.** Every near miss presses him, by the kind of weapon (`press` in `arms.json`). The deeper it goes, the longer it takes to fade. He flinches, sways more, and the corners of his view blur and close in. The whole view blurs only for a moment, when a round hits him or all but does. His own side's bullets do not press him, but their explosions do.

The computer's soldiers live by the same rules, and save some breath for the fight.

## What the hands show

Taken from a Squad clip Adrian gave as the example (2026-12-30). A magazine change is done high and rolled over, so the
magazine and both hands are in view. While a wound is treated the weapon is put by and the hands wind a dressing before
him. A drawn weapon comes up muzzle first, and it cants on the way to the eye. A step while aiming moves the whole
weapon, never turning it off the line the round takes. Suppression darkens and drains the view more than it did.
All the positions are by eye.

## Turning, stoppages and hits

- **Turning.** The look turns first, then the front hand with the muzzle, and the shoulder last, as in the game Bodycam. So the
  front sight runs ahead of the rear sight into a turn, and they come back into line when it ends. The round goes where the barrel
  points. Bodycam publishes no figures, so the delays are ours.
- **Stoppages and fumbles.** About one round in five hundred to a thousand fails to feed, and the reload key clears it. A magazine can
  slip or not seat. Wounded arms, pain, tiredness, weight over 20 kg and fire make both likelier (`Rifleman.clumsiness`). The
  odds are an assumption.
- **Hits.** `hit_body.gd` holds a capsule for every part, on the joints of the soldier as drawn, measured from the picture.
  `suite_hits.gd` holds the two together. A man down on the ground is met more roughly.
- **The body.** `body_model.gd` has the 17 parts of the planned self (head, neck, chest, stomach, groin, and each
  upper arm, forearm, hand, thigh, shin and foot), with brain, spine, heart, lungs, liver, gut, main arteries and bones
  placed on the same joints. Every place and size is an assumption from general anatomy. A bullet is followed through
  him: it loses speed in flesh, turns sideways after a depth that depends on the cartridge and then loses it much faster,
  loses more on bone, and comes out or stays in. Each part it crosses gets its own wound, which records what was broken
  or cut and whether it came out, so that a medical system can treat each one.
- **What a wound does.** The brain and the spine in the neck kill, the heart nearly always. A cut artery bleeds far
  harder, a holed lung takes his wind, a broken leg will not hold him upright and a broken arm spoils his aim even when
  dressed, and a shot through the back takes his legs. A helmet stops a pistol bullet, not a rifle's. There is no body
  armour, and grenade fragments are not followed through him.

## What a man makes out

The enemy aims as well as he sees (D12). `FightAir.contrast` takes what leaves, smoke and dust let through, then dims it by
the haze (Koschmieder's law, with the same density the picture's fog is drawn with), by poor light and by a low sun behind the
target. `FightAir.made_out` adds distance: how large he looks, how much of him shows, and what a scope enlarges. Near misses
halve it at worst. The poorer the result, the further beside his target a man aims, the longer he takes to settle, the worse he
judges distance and lead, and the longer he waits between shots. F3 shows it as "makes out". How much each of these counts is an
assumption, tuned by play.

`Rifleman.nerves()` is the one place where suppression and pain turn into bad aim. Stress will be added there.

## How bullets fly

- Air slows them by the G7 drag curve, and gravity pulls them down. Sights are set to a distance.
- Wind carries them off by the time they lose to the air. A 5.56 mm bullet goes 0.30 m off at 300 m in 10 mph from the side; US
  Army FM 3-22.9 gives 15 inches (0.38 m) for the older, lighter M193. Grass and smoke show the wind. It makes no sound.
- Every cartridge is a little faster or slower than the last, and every weapon has its own spread.
- Materials let a bullet through, slower and bent, or stop it (US Army FM 3-06.11). Behind anything but leaves it tumbles and soon
  runs out. A flat strike on earth, stone or steel skips off, the likelier the flatter it is.
- What it can still go through falls off faster than its speed, and a bullet already flying sideways gets six tenths as
  far into cover.
- A wound is as bad as the energy the bullet leaves in that part. A bullet can go through one man into the next.

Left out, because it is a few centimetres at these ranges: drift from the spin, the turning earth, temperature and height.

## When men fall

A man who dies or passes out goes limp: `ragdoll.gd` drops fifteen weights joined by sticks from the pose he was in, with his
own speed and the push of what hit him, and he folds over walls and into trenches. This is picture only. Where he lies for
bullets, bandages and pouches stays `Rifleman.pos`, so nobody is thrown further than a step or two. The player sees his own fall
from his own head.

`fight_gore.gd` draws the blood: spray where a bullet comes out, marks on whatever is behind, stains that move with the wound,
drops behind a man who bleeds as he walks, and a pool that spreads under one who lies. A grenade right beside a man can take a
limb off. Every kind has a fixed number of pieces, so a long fight does not get slower. The main menu's settings switch it off.

## Trenches

In a battle from the country the trenches, sandbags and pillboxes stand where they were built there, turned so that
the attack comes from the south. A trench bends every nine metres. A man who ducks in it cannot be seen from the
field, and men move along it where they can. Joined trenches are joined here too. One shelled below 35% of its strength is only a ditch.

A dugout (`fight_works.gd`) is a room two metres down behind a trench, under logs and earth, with one door into the trench.
Nothing from the field gets in except through that door, where a grenade does. Reserves of the defenders come out of the
dugouts, ten from each, unless an enemy is within 14 m of it. It is moved a few metres when a house or a bend of the trench is in the way.

What is still being built is there as far as it has got, inside white tape. If it is a trench, dugout, wall or post that the
base's crew was at, and the materials are there, up to five riflemen are digging when the fight begins. They stop when they
are shot at or know of an enemy within 80 m (assumption), and go back when all is quiet. Their work counts in the country afterwards,
but the ground does not change during the fight.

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

## Sound

Gunfire is worked out, not played back: the ballistic audio engine in `addons/ballistic_audio` takes each shot, the listener, the ground of the
fight and the air, solves what reaches the ear and when (muzzle report by distance, angle and atmosphere; the bullet's shock wave from its real
trajectory, only inside its cone; the whiz of a near pass; reflections off walls, trees and high ground; the answer of the place; the action of a
near weapon), and renders it from the CC0 recordings plus made parts. Every gun has its own report and working parts, kept close to how they were recorded. No free recording of a light machine gun was found, so a Springfield 1917 stands in for the 5.56 mm gun and an SKS for the 5.45 mm one. The engine is developed in the `ballistic-acoustics-sandbox` repository,
where it can be heard and drawn one shot at a time; change it there and run `tools/sync_to_game.sh`, which a test checks. Weapon profiles are in
`addons/ballistic_audio/data/weapons.json`.

Every other sound of the place (hits, blasts, fragments, ricochets, footsteps, cases landing on road, soil, mud, snow or boards) is also played by
the engine, which takes from it what air and walls on the way take. Your own hands and feet are at your ear and only take the mix. How loud each
sort is, and how a passing bullet sounds, is in `addons/ballistic_audio/data/mix.json`; a player's `audio_mix.json` in the game's user folder is
added on top and is read again when saved.

`fight_sound.gd` hands the engine every shot and the ground (rebuilt when something is built during the fight) and plays the rest itself: hits,
bursts, fragments, ricochets (`ricochet_synth.gd`), footsteps, and the weapon in your own hands (brought up, let down, rested, shaken, reloaded,
the empty cases on a hard floor). Near a grenade, or with another man's muzzle by your head, the ears ring with a short tone that dies away, and the
gunfire comes through dulled. Godot dulls every quiet 3D sound by itself, so `SoundBank.OPEN_HZ` switches that off. Over the map, `country_sound.gd` sounds only where there is fighting. To rebuild the files:

```bash
python tools/sounds/build.py SOURCES /tmp/w
godot --headless --path . --script res://tools/sounds/pack.gd -- /tmp/w
```
A near crack is played turned up 8 dB (`crack_up_db` in the engine's `crack.gd`).

## Not there yet

Voices and cries, vehicles, mounted guns, launchers, mortars, and the sector commander's level in between.
