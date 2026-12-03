# Fusion Torch v1.1 (Prism Laser + Plasma Cannon): integration notes for Claude

Recipe `laser+plasma`, data name **"Fusion Torch"**, recipe color #7FE0C0 (`data/recipes.tres`). Merge tower #11.

**The model (v1.1).** It's short and centred over the yaw pivot.
- **Base and body:** the real Plasma Cannon base, head/cradle and gun body. The gun body's rear housing and fin blocks are
  compressed toward the pivot (everything behind y 0.05 is squeezed to half), so there's no long back section.
- **Barrel:** a short clear glass tube (`TubeGlass`, alpha 0.36, mint) with a plasma core inside (`Core`). The core fills the
  tube from the back and goes orange → white-hot as the beam heats up.
- **Rings and collars:** three thin rings cut from the Plasma Cannon's real barrel wrap the tube, each with an orange →
  white-hot glow band. A back collar and the barrel's real mouth lip (with a teal lens) frame the tube.
- **Gem:** the Prism Laser's real crystal (`Gem`) crowns the turret. It stands tip-up on a dark/cream/teal socket above the
  pivot, with a glow shell (`GemGlow`) that goes from laser pink to white-hot with heat.
- **Vents:** the fins are still the cooling vents (glow slabs, and steam at the flare).
- **Size:** **1.53 m tall** to the gem tip (Plasma Cannon 1.33 m, Prism Laser 1.90 m), 1.35 m across the base.
  - The muzzle is 1.08 m in front of the pivot (v1: 1.62 m).
  - The gun runs from the muzzle to the back fins in 1.49 m (v1: 2.41 m).

## Files → `godot/art_src/towers/merges/laser_plasma/`
```
fusion_torch.glb, fusion_torch.glb.import   model (textures embedded; .import: remove_immutable_tracks=false, idle + fire loop)
fusion_torch_accent_mask.png / _b.png       path-colour masks (A = laser: gem, socket, lens; B = plasma; R trim, G glow, B detail)
tower.json                                  (unchanged from v1)
fx/fusion_torch_beam.tscn/.gd/.gdshader     the held beam (class FusionTorchBeam); v1.1: tighter nozzle flame
fx/fusion_torch_heat.gd                     model heat look (class FusionTorchHeat): v1.1 adds the Core fill + Gem/glass glow
fx/fusion_torch_fx.tscn  fx/fusion_torch_fx.gd   2D board FX (class FusionTorchFX, driven by tick()): pops, flare, pools (unchanged)
```

## Model
- **27,587 tris**: 25,988 body + 1,599 FX meshes (glass, core, flows, gem glow, ring bands, vents, steam, muzzle). One 2048²
  atlas (color, normal, ORM, emission).
- Muzzle at rest, in Godot: (0, 0.936, 1.09), the tube's lens. BuffPoint is at y 1.583.
- `tower.json` is unchanged:
  - yaw `Turret`, pitch `Turret/Gun`, `aim` 0.06
  - `beam` true, `charge_time` 0.3, `fire_time` 0.8, `fire_loop` true, `shot_time` 0.0
  - `vent_tips` VentTip0..3 (they moved with the compressed fins)
  - `beam_fx`, `heat_script` and `fx`
- Masks follow the base towers' own class rules (base_colors `zones.json`). A and B never overlap.
  - **A (laser: gem, socket, lens):** R 19.8% / G 11.1% / B 2.4%.
  - **B (plasma):** R 11.4% / G 2.2% / B 6.2%.

Node tree (Godot):
```
Base                      plasma base (static, never keyed)
Turret                    YAW node (game-driven, never keyed), y 0.455
  Head                    plasma head / cradle (spawn pop)
  Gun                     PITCH node (never keyed)
    Body                  plasma gun body (rear housing + fins compressed toward the pivot) + the gem socket
    Gem                   the Prism Laser crystal, tip-up above the pivot (bobs in idle, lifts + half turn in charge,
      GemGlow             hovers and hums in fire); GemGlow = its light shell (FusionTorchHeat: pink -> white-hot)
    TubeGlass             the clear glass tube (alpha blend; FusionTorchHeat tints it over the last of the heat)
    Core                  the plasma inside (no tracks: FusionTorchHeat sets scale = (girth, girth, FILL) - local Z
                          runs from the tube's back to the muzzle, fill 0.18 cold -> 1.0 hot)
    Flow0/1               plasma blobs streaming down the tube in the fire loop
    Collar                back collar + the plasma barrel's mouth lip + teal lens
    Ring0..2, RingGlow0..2   rings cut from the plasma barrel + their glow bands
    VentGlow0/1, Steam0..3, VentTip0..3   fin vents (unchanged roles; positions follow the compressed fins)
    Muzzle                the tube's lens (beam origin)
      MuzzleGlow, ChargeHalo
BuffPoint
```
- 17 animated nodes. Base, Turret, Gun, Core, GemGlow, Steam and the tip markers are never keyed. Clips are sorted idle-first,
  and the rest pose is idle frame 0.

| clip | length | loop | what |
|---|---|---|---|
| `idle` | 4.0 s | yes | The ring bands breathe, an ember sits in the lens, and the gem bobs gently on its socket. |
| `charge` | 0.3 s | no | A flash runs down the rings, back to front. The gem lifts off its socket with a half turn, plasma blobs appear at the back of the tube, the mouth swells and the halo spins up. Ends on fire frame 0. |
| `fire` | 0.8 s | yes | Plasma blobs stream down the clear tube (two every 0.4 s). A pulse runs down the rings, the gem hovers and hums, the mouth throbs and the halo spins. |
| `spawn` | 1.2 s | no | Head, body, then the tube (glass and collar), the rings one by one, then the gem drops in. The glows light last. Ends on idle frame 0. |

**The heat look isn't in a clip.** `FusionTorchHeat.apply(model, heat)` runs every frame from `_sync_lance` (unchanged board
code):
- **The Core fills the tube:** `scale.z` goes from 0.18 to 1.0, with girth 0.8 → 1.15. Its colour goes orange → white-hot
  (energy ×2.6).
- The gem glow goes pink → white-hot (×4.5).
- The glass catches an orange tint over the last of the heat.
- Ring bands ×3.2, vents ×7 after heat 0.35, plus the muzzle and halo.
- The clip speeds up to 1 + 0.6·heat.

After a flare, the board keeps the look at `max(heat, 1 − since/0.6)`, so the tube stays full and white-hot for a moment, then
drains as the heat restarts. `vent()` is unchanged: wisps from heat 0.8, a 0.9 s blast after the flare.

## Mechanic (all numbers SUGGESTED; constants in game.gd after LANCE_SPARK_PCT)

**`tower.gd`:** `var torch := false`, `var torch_n := 0`, `var torch_r := 0.0`, `var torch_flare_at := -99.0`.

**`try_merge`** (non-super `laser+plasma`, after the Prism Lance block, before the DPS cap):
- Flags: `beam = true`, `lance = true` (Prism Lance's held beam: charge, a tick every `rate`, heat on one target), `torch = true`.
- Heat: `ramp = TORCH_RAMP (0.07)` and `ramp_max = TORCH_HEAT (12)`, so +7% a tick and 12 ticks of heat to the flare.
- `spark_n = 0`, so it has no Prism Lance sparks.
- `rate × TORCH_RATE (1.5)`: slower, heavier ticks.
- `torch_r = clamp(splash × TORCH_POP_R 0.5, 36, 60)`. The Plasma Cannon's splash becomes the pop radius.
- `splash = 0`, so a tick has no splash.
- **After** the cap: `dmg × TORCH_TRADE (0.6)`. The pops, the flare and the pool are paid for out of the beam.

**`_land`:** `if t.torch and not fake: torch_tick(...)`, before the lance sparks.

**`torch_tick(t, target, d, aslow)`:**
- `torch_n += 1`.
- **At full heat** (`stacks >= ramp_max`), the **overheat flare**:
  - `apply_hit(d × TORCH_FLARE_MUL 4.0)` to everything within `torch_r × TORCH_FLARE_R 1.8`.
  - A **plasma pool**: one `zone()` with `r = torch_r × 0.85`, `t = 2.5 s`,
    `dps = t.dmg × mod_tower_dmg / rate × 0.35` (the plain unheated DPS, so orbital/big bursts don't spike it),
    `src = t`, `quiet`. Since it's a zone of this tower's, the existing rule (an enemy takes only the strongest zone per src
    Tower per frame) means overlapping pools never stack.
  - `fx "torch_flare"` (carries the zone), `do_shake`, `sfx("boom")`.
  - Resets: `stacks = 0`, `torch_n = 0`, `torch_flare_at = S.time`. The heat then builds again.
- **Otherwise, every 4th tick** (`TORCH_POP_EVERY`), a **pop**: `apply_hit(d × TORCH_POP_PCT 0.6)` to everything within `torch_r`,
  plus `fx "torch_pop"`.

**Board:**
- In `_sync_lance`, torch towers get the heat look above, plus `vent()`.
- **`_sync_torch`** runs after `_sync_star` and drives one shared FusionTorchFX (`_merge_fx_for`):
  - `set_ground(low)`: the pools draw under the towers and enemies.
  - `pop(at, r, pw)`: a flash, a ring and molten drops.
  - `flare(at, r, pw)`: a big flash, a shock ring, embers and smoke.
  - `pool(at, r, t, pw) -> id`: a bubbling plasma puddle that cools over its time.
  - If the zone goes early (a reset), `douse(id)` puts it out.
  - Then `tick(dt × speed)`.
- The beam is `FusionTorchBeam`, a flowing flame body. It's mint when cold, then orange, then white-hot, and widens up to
  1.6×. It has a nozzle flame and a molten splash.

**ui_text:** one traits line (from `Game.TORCH_*`). **recipes.tres / seed_data.gd / simple_texts.tres:** new descriptions.
**merge_selftest.gd:** `"laser+plasma": "fusion_torch.glb"` added to RECIPES.

## Measured (box run, canal, maxed Prism Laser + maxed Plasma Cannon)

| | value |
|---|---|
| parents | laser 44.2 / 0.17 s = 254 DPS, splash 0; plasma 212.2 / 1.22 s = 174 DPS, splash 104 → **cap 660 DPS** |
| beam tick | 103.4 every 0.26 s = **396 DPS** (cap × 0.6), +7% a tick on one target (v1.1: unchanged) |
| pop | every 4th tick, 0.6 × tick, radius **52 px** |
| flare | 4 × the full-heat tick, radius **93 px**; reached after ~1.9 s on one enemy when maxed |
| pool | radius 44 px, 2.5 s, **138.7 DPS**, its own pools never stack |
| one target over a heat cycle | **987 DPS = 1.49× cap** (Prism Lance at full heat: 1.8×) |
| real run (dense test crowd of tough enemies, all targets) | 3,951 to 18,629 DPS over about 4.6 s across the v1 and v1.1 runs (6× to 28× the cap). It scales with how many enemies are packed into the 93 px flare and 44 px pool, so it is not a balance number. In the pool-stacking check, two pools never do more than one. |

For context: the crowd number counts every enemy hit by the pops, the flare and the pool. A plain splash merge would hit the
whole 104 px area on *every* tick at full capped damage. The Torch hits only one target per tick, with 0.6 × 52 px pops and a
flare every cycle, so its area damage per enemy is close to a plain merge's (about 1.04× base per tick on average). The
difference is that it comes in bursts you can see.

How it differs:
- **Prism Lance** (arcane+laser) chains sparks off every tick.
- **Starbolt** (arcane+plasma) fires bolts.
- **The Torch** is one heavy beam whose heat builds into a visible overheat: the rings go white-hot, the vents glow, then wisps,
  then steam. The flare blast leaves a burning pool on the ground.

## Tests (v1.1, on origin/main a20e870)
- `tests/fusion_torch.tscn`: **0 fails**. These checks are new in v1.1:
  - the barrel is a clear glass tube
  - the core sits low when cold and fills the tube as it heats (0.18 → 1.00), burning brighter (energy 2.5 → 6.5)
  - the gem crowns the turret over the pivot (0.26 m above the muzzle, 0.13 m off the pivot)
  - a short barrel (muzzle 1.14 from the pivot in Godot units)
  - Two older checks were made less flaky: the heat reset is now read 0.3 s after the flare, and the pool-stacking check
    stuns the whole crowd and uses a 10 px zone.
- Merge self-test (`tests/merge_models.tscn`): **10/10 PASS, `MERGE SELFTEST DONE fails=0`**.
- **The game code is the same as v1.** `fusion_torch_code_v1_1.patch` differs from the v1 patch only in `tests/fusion_torch.gd`,
  and it applies cleanly to a20e870.
- blender-skills QA (advisory, Blender 5.3):
  - Gem z-fighting: 8 pairs, inside the laser's own crystal and sub-pixel. Head z-fighting: 1 pair.
  - The v1 Head↔Body z-fighting is gone.
  - Duplicate vertices are UV seams.
