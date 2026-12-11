# Solar Battery (Prism Laser + Siege Mortar): integration notes for Claude

Recipe `laser+mortar`, data name **"Solar Battery"**, recipe color #FFC090 (`data/recipes.tres`). Merge tower #14.
Built and tested on origin/main **75baa85**. All numbers are **SUGGESTED**.

**The user's spec.** "i like the mirrors, make the attack be it charges up and then hits a target area, beaming down and
hitting the whole area. the beam can move and track enemies slowly. if enemies leave the aoe of its attack it recharges
up and hits the new area. should have massive range for a tower. make it so each attack last atleast 5 seconds before
switching, but an attack can last longer if the attack priority thingy hasnt changed".

**The model.** The Siege Mortar's real base, head, cradle and barrel (big and clearly a mortar), with a ring of 6 angled
mirror panels around the barrel. Each panel is the Prism Laser prism's big triangular glass facet, tilted outward/up
(TILT 0.75), on dark struts with small hubs (`MirrorMount`). Slim and balanced on the mortar base.
- **Charge-up look** (tower.json `heat_script` = `fx/solar_battery_charge.gd`, class `SolarBatteryCharge`): the mirrors
  catch light one after another (`MirrorGlow0..5`), beams grow from each mirror into the barrel (`FocusBeam0..5`) and the
  mouth goes from a small ember to a small sun (`MouthSun`, `SunHalo`) at the end of the charge; it blazes while the
  strike is on. Idle: a faint ember in the mouth.
- **Size:** **1.35 m** tall to the barrel mouth (BuffPoint 1.45 m). **21,975 tris** (Base 6,464, Head 6,478, Cradle 4,500,
  Barrel 3,199, Mirror x6 47, MirrorMount 408, MirrorGlow x6 47, FocusBeam x6 2, MouthSun 320, SunHalo 30).

## Files → `godot/art_src/towers/merges/laser_mortar/`
```
solar_battery.glb, solar_battery.glb.import   model (textures embedded; slim .import: root_name SolarBattery, fps 60,
                                             remove_immutable_tracks=false, idle + fire loop)
solar_battery_accent_mask.png / _b.png        path-colour masks (A = laser, B = mortar)
tower.json
fx/solar_battery_charge.gd                    model charge look (class SolarBatteryCharge)
fx/solar_battery_fx.tscn / .gd                2D board FX (class SolarBatteryFX, driven by tick()): sky beam + ground circle
```
Clips: `idle` (loop 4 s), `fire` (loop 1 s, strike), `spawn` (1.2 s), `charge` (1.2 s), idle first.
tower.json: yaw `Turret`, pitch `Turret/Gun`, `muzzle` Muzzle, `buff_point` BuffPoint, `heat_script`, `fx`. No `beam`
flag on purpose (the lance beam sync would fight the clips; the charge look is driven by the heat script).

## Mechanic (all numbers SUGGESTED; constants in game.gd next to the other merge constants)
- **tower.gd:** `solar`, `solar_state` ("" / charge / strike), `solar_t`, `solar_lock`, `solar_x/y` (zone centre),
  `solar_tick`, `solar_target_x/y`.
- **try_merge** (`laser+mortar`, non-super): `m.solar = true`, `m.range = SOLAR_RANGE (640)` = 2× the Mortar's 320 (the
  merge range formula alone gives 276). The parents' splash / chain are dropped (the strike already hits everything in
  the zone each tick).
- **States (`Game.solar_step`, called from `_towers_step`; the Solar Battery never fires normal shots):**
  - idle → **charge** (1.2 s) on the tower's priority target (first / last / strong / close, the existing aim setting,
    among enemies in the massive range; untargetable / underground enemies are skipped by `solar_ok`).
  - charge → **strike**: the zone (radius `SOLAR_ZONE_R` 85 px) lands on the locked priority target.
  - strike: every `SOLAR_TICK` 0.25 s every enemy in the zone takes `SOLAR_TICK_DMG` 0.35 × the tower's DPS
    (dmg / rate) × 0.25 s. The zone drifts at `SOLAR_TRACK` 35 px/s toward the locked enemy while it lives and is in the
    zone, else toward the centre of the enemies in the zone (slow tracking).
  - end: never before `SOLAR_MIN` 5 s. After 5 s the strike ends when the zone is empty, the locked enemy is dead / out
    of the zone, or the priority target is no longer the locked enemy. Then the tower charges up again for the new
    priority target.
- **Damage vs cap:** `SOLAR_TICK_DMG` is a fraction of the tower's DPS, so it scales with upgrades and stays under the
  merge DPS cap (2.6 × stronger parent = 660). Real test run (walking enemy, then a crowd of 3, including recharge
  downtime): **623 DPS = 0.94× cap**.

## Board FX
- `SolarBatteryFX` draws the ground circles and the sky beam column in normal blend (not additive): on the bright pink Ocean Drive ground, additive layers washed out to flat white. The column is banded deep orange at the edges to warm gold in the core, with light streaks running down it.

## Board
- `_sync_solar` (after `_sync_arc_lance`): passes the charge progress / strike flag to `SolarBatteryCharge` on the model
  view, and drives the shared `SolarBatteryFX`: strike → sky beam + ground circle on the zone; charge → faint target
  mark where the strike will land.

## Tests
- `godot/tests/solar_battery.gd/.tscn`: real run on canal; Prism Laser + Mortar merged and maxed. Checks the loader /
  tower.json, the merge, range 640 and an enemy 594 px away being struck, charge → strike (1.2 s), lock on the priority
  target, extension past 5 s while the priority target is unchanged (to 9 s), every enemy in the zone damaged, a
  priority change after 5 s ending the strike + recharge + strike on the new target, a priority change before 5 s not
  switching early, an empty zone lasting ≥ 5 s then recharging, slow tracking (≤ 35 px/s), and a new priority crowd
  ending / restriking. Result: `SOLAR BATTERY DONE fails=0`.
- `godot --headless --path godot -- --merge-selftest`: `MERGE SELFTEST DONE fails=0`, laser+mortar PASS.

## Texts
"Charges up, then a wide sun beam strikes down on a target area, hitting every enemy in it. The beam slowly follows its
target and lasts at least 5 seconds; it keeps going while the tower's priority target stays the same, and recharges for a
new area when that target changes or the zone empties. Massive range." (recipes.tres, seed_data.gd, src/main.js).
Simple: "Charges up, then beams down on an area and slowly follows its target. Strikes last at least 5 s. Massive range."
(simple_texts.tres, src/simple.js). Tower traits (ui_text.gd) list the numbers.
