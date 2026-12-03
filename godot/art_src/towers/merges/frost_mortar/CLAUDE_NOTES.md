# Avalanche Mortar (Frost Pylon + Siege Mortar): integration notes for Claude

Recipe `frost+mortar`, data name **"Avalanche Mortar"**, recipe color #E0F0E8 (`data/recipes.tres`). Merge tower #10.

**The model.** The real Siege Mortar is in the middle at full size, as the main weapon: base with all 6 feet, gear ring,
head, cradle, and the cream barrel at its own lob lean. Five of the Frost Pylon's real hex crystals, cut from its central
column, stand on the gear ring as a frosty crown (at 30/90/150/210/330°, front open) on small dark/cream/teal hex sockets.
They lean out 14° and sit on the yaw node, so they turn with the mortar. A chunky frozen collar of ice lumps and spikes
rings the barrel under the mouth, with 7 of the Pylon's real icicles hanging from it. While it charges, frost streams pour
from each crystal tip and swirl into the mouth, where an ice boulder grows; then the mortar lobs it.
- **1.36 m tall** (the mortar alone is 1.41 m), 1.91 m across the base. Slim, not bottom-heavy, and it reads as a mortar first.

## Files → `godot/art_src/towers/merges/frost_mortar/`
```
avalanche_mortar.glb, avalanche_mortar.glb.import   model (textures embedded; .import: remove_immutable_tracks=false, idle loops)
avalanche_mortar_accent_mask.png / _b.png           path-colour masks (A = frost, B = mortar; R trim, G glow, B detail)
tower.json
fx/avalanche_mortar_fx.tscn  fx/avalanche_mortar_fx.gd   2D board FX (class AvalancheMortarFX, driven by tick())
```

## Model
- **28,654 tris**: 23,488 body + 5,166 FX meshes. One 2048² atlas (color, normal, ORM, emission).
- Muzzle at rest, in Godot: (−0.006, 1.355, 0.320). That's the boulder's centre, where the shot leaves. BuffPoint is at y 1.645.
- Masks follow the base towers' own class rules (base_colors `zones.json`):
  - **A (frost: crystals, collar, icicles):** G = hot cyan glow, R = bright teal + cream, B = pale ice body.
  - **B (mortar):** G = pink/cyan stripes, R = cream armour (not the ring base, like the base mortar's mask), B = teal / dim pink.
  - A and B never overlap.

Node tree (Godot):
```
Base                         mortar base, feet, gear ring (static, never keyed)
Turret                       YAW node (game-driven, never keyed), y 0.314
  Head                       mortar head (spawn pop)
  Crys0..4                   the Pylon's crystals on hex sockets (jolt at the shot, pop in spawn)
  FrostNest
    Stream0..4               frost ribbons, crystal tip -> boulder (reach out while charging)
    CrysGlow0..4             small glow on each crystal tip
    CrysTip0..4              never-keyed markers on the crystal tips (tower.json "charge_tips") for the 2D streams
  Gun                        PITCH node (never keyed); rest = the mortar's own lean, so "aim": 0.0
    Cradle
    Barrel                   mortar barrel + frozen collar + icicles (sags while charging, 12 cm recoil)
      FrostSwirl, SwirlMotes three spiral ribbons + snow flecks winding into the mouth
      ShockRing, FrostHalo
      Muzzle                 boulder centre (shot point)
        Boulder, BoulderCore, MuzzleFlash
BuffPoint
```
- 25 animated nodes. Base, Turret, Gun and the tip markers are never keyed. The clips are sorted idle-first, and the rest pose is idle frame 0.

| clip | length | loop | what |
|---|---|---|---|
| `idle` | 4.0 s | yes | A small frost seed (0.24×) turns slowly in the mouth. The crystal tips breathe and the collar halo pulses. |
| `fire` | 1.5 s | no | **Charge 0–1.05 s:** the tips flare in turn and ribbons of frost reach from each crystal to the mouth (0.06 s apart). The spiral swirl winds in, faster and tighter. The boulder grows from the seed to 1.27× (r ≈ 0.24 m, bigger than the mouth) and shudders. The barrel sags a little under the weight. **SHOT at 1.05 s (`shot_time`)**: the boulder vanishes, with a snow puff, a pressure ring and a 12 cm recoil. The crystals jolt. The seed regrows by 1.5 s (= idle frame 0). |
| `spawn` | 1.2 s | no | Head, cradle, barrel, then each crystal scale in with overshoot. The tips flash and the seed appears. Ends on idle frame 0. |

`merge_clip_k` speeds the clip up when the tower fires faster than 1.5 s. Maxed (rate 0.88 s) it plays at ~1.85×, so the charge shows for ~0.57 s.

## Mechanic (all numbers SUGGESTED; constants in game.gd next to `ava_boulder`)

**`tower.gd`:** `var ava := false`, `var ava_roll := 0.0`.

**`run.gd`:** `var avalanches: Array = []` holds the live snow waves.

**`try_merge`** (non-super `frost+mortar`):
- `ava = true`.
- Before the DPS cap: `rate × AVA_RATE (2.0)`, `splash = max(splash, 60) × AVA_SPLASH (1.15)`.
- **After** the cap: `dmg × AVA_TRADE (0.8)`, so its DPS is 80% of a plain merge's. It trades damage for control (the cap would otherwise even it out).
- It always offers its own path, **Rolling Avalanche** (`"avalanche"` in `data/fusions.tres`). It replaces the 5th pick, like Rimeshard's Splintering Volley, and `pick_fusions` never offers it to other merges. Each point adds `ava_roll += 0.3 × m`. The wave rolls (1 + ava_roll)× as far and pushes (1 + 0.8·ava_roll)× as hard.

**`fire()`:**
- Once per volley, it adds `"ava_charge"` (lead seconds). That's the 2D frost streams from the CrysTips plus a frost glow.
- Then `later(lead)` → `ava_boulder`.

**`ava_boulder`:**
- Flight = `lob_flight` 0.55 s + board distance / `lob_speed` 900 px/s (≈0.7–0.85 s: a high, heavy lob, apex = `lob_k` 0.45 × distance, 40–130 px). It's led along the path.
- Adds an `"ava_boulder"` fx.
- On landing:
  - `_land` on the spot (fake target; the generic ring is skipped for `t.ava`). Splash damage, and Frost's own slow on every hit.
  - Plus a heavy slow on everything in the splash: `slow_enemy(AVA_SLOW 0.5, AVA_SLOW_T 2.2 s)`.
  - `"ava_shatter"` fx, `do_shake`.
  - Then `ava_wave`.

**`ava_wave` / `_avalanche_step`** (stepped in the game loop next to `_holes_step`). This is the twist, and it's not a ground patch like Rime Cannon's:
- A wave front starts at the impact's path distance d0 and rolls **back up the path toward spawn** (decreasing d) at AVA_WAVE_SPEED 300 px/s, for AVA_WAVE_LEN 110 px × (1 + ava_roll).
- It stays on the impact's lane. It runs on every lane only if it started past the point where the lanes join.
- Each enemy between the front and d0 (+12) is caught once and goes through `ava_push`:
  - **Everyone:** `slow_enemy(AVA_WAVE_SLOW 0.3, 1.5 s)`.
  - **Pushable:** pushed back AVA_PUSH 36 px × (1 + 0.8·ava_roll) through the normal `push_t`/`push_spd` stepping, over 0.25 s. It wears off like spell pushes (`R.push_wear` per push within `R.push_wear_time`, using `push_n`/`push_at`), so it can't hold a lane forever.
  - **Bosses:** only nudged, AVA_BOSS_PUSH 0.15 of the push (5.4 px) via `back_d`. They get nothing during the wave's fury, if their data is pushback_immune, or under "anchored".
  - **Other unpushable enemies:** slowed only.
  - **Enemies still walking in off the map** (d < MapInfo.C): untouched. `back_d` never moves anything off the map.
  - Main has no underground/untargetable flag today. If one is added, gate it in `_avalanche_step`.
- The wave deals no damage.

**Board `_sync_avalanche`** (like `_sync_thunder`) drives one shared AvalancheMortarFX:
- `charge(getter → {at = merge_muzzle, tips = merge_point(CrysTip k)})`.
- `shoot(muzzle, ground point, flight, pw, lob_k, tower ground)`: a tumbling faceted boulder, a snow trail, and a ground shadow sliding under it.
- `shatter(point, splash, pw)`: flash, frost disc and ring, 12–16 ice chunks, snow dust.
- `wave(point_at(d) = pos_at(d, lane) → screen, d0, len, spd, pw)`: a rolling snow crest across the road, with a settling-snow trail. One per lane it runs on.
- Then `tick(dt * speed)`.

**ui_text:** one traits line. **simple_texts:** `fusion:avalanche`, and the recipe line is updated.

## Measured (box run, canal, maxed Frost + maxed Mortar)

| | value |
|---|---|
| dmg / rate | 455.8 every 0.88 s → 516.6 DPS (merge cap 645.8 → 0.80×) |
| +1 Rolling Avalanche | 516.9 dmg (+8%), wave 143 px, push 44.6 px |
| range / splash | 240 / 143.1 (69.6 with other path picks) |
| slows | Frost's own 0.83 on hit; shatter 0.5 for 2.2 s; wave 0.3 for 1.5 s |
| wave | 110 px back up the path at 300 px/s; push 36 px (wears 0.5× per repeat within 3 s); bosses 5.4 px |
| charge on screen | 1.05 s unscaled, ~0.57 s maxed |

## Tests
- `tests/avalanche_mortar.tscn`: 12/12 ok (merge, the DPS trade, the path offered and never offered elsewhere, ava_roll; the grunt pushed + slowed, the boss nudged 5.4 px, nothing during fury, unpushable slowed only; then a real wave: charges/boulders/shatters/waves seen and 7 enemies pushed back).
- Merge self-test (`tests/merge_models.tscn`): **10/10 PASS** (`frost+mortar` added to RECIPES).
- Unrelated: `tests/rimeshard.tscn` has 2 FAILs on clean origin/main too (shard/shatter numbers after the upgrade rebalance). Not caused by this.
- blender-skills QA (advisory): the crystals are clean. Its z-fighting list is exactly the same as the Thunder Battery's (the same decimated mortar parts) and much smaller than the parent mortar.glb's (149 pairs in Base alone → 17). Nothing new to fix.
