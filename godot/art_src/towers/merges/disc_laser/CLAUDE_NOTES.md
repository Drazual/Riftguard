# Prism Cutter (Sawblade + Prism Laser): integration notes for Claude

Recipe `disc+laser`. It was called "Laser Lathe" and is renamed to **"Prism Cutter"** in `data/recipes.tres` (the patch
also updates the description). Recipe colour stays (1, 0.62, 0.8) = #FF9ECC.
This is merge tower #18. It was built on origin/main **75baa85** plus the local Solar Battery, Glyph Mortar v1.1, Storm
Saw and Rime Ripper base commits. Apply it **after** Solar Battery, Glyph Mortar v1.1, Storm Saw and Rime Ripper.
The attack is Elijah's own design (replacing the earlier sweep pitch). **Every number below is SUGGESTED.**
This is the **v3** look: the upright Sawblade disc "lens wheel" of the first version is gone, and so is the glass prism of
v2. The saw of laser light now charges out in the open between the yoke's arms, on a small emitter pad, and the launch is
slower (5 s) because it is a strong attack.

## The model
The real Prism Laser pedestal (`Base`) and yoke / canister / battery head (`Head`) **without its prism** (the prism and its
glow shell are gone from the model). Between the yoke's arms, in the open where the prism sat (a little lower, centred on
the arms' axis, 1.32 m up), lies a **saw of laser light**: `LaserSaw`, a flat toothed ring (outer edge = the real Sawblade
disc's tooth outline, 17 teeth, measured off the Sawblade model by `scripts/saw_tooth.py`; radius 0.20 m; emissive pink
#ff3fb4, a little see-through) with a faint haze disc (`GlowSawCore`). It lies level and turns about the vertical, so from
the 3/4 game camera it reads as a round saw glowing in the yoke. It hovers 10 mm above a small **emitter cradle** so it
doesn't float: a slim post rising from the yoke's floor, a pad (r 0.075 m) and a thin magenta ring (r 0.058 m) on the pad.
The cradle is three small cylinders (84 tris) joined into the Head, using the parent's own material and texels (a dark
gunmetal patch for the post and pad, the parent's magenta pipe colour for the ring), so it picks up the path colours like
the rest of the head. The saw is contained between the arms: it never touches the yoke, the pad or the post.
- **20,753 tris** in the GLB (Base 6,996; Head 9,725 incl. the cradle; LaserSaw 3,264; GlowSawCore 768).
- **1.91 m tall** (canister top, bbox 1.905; BuffPoint 2.0 m). Footprint about 1.44 x 1.40 m, the Prism Laser's own.
  Parents: Sawblade 1.62 m, Prism Laser 1.90 m (see `previews/prism_cutter_vs_parents.png`). The silhouette is the Prism
  Laser's pedestal, yoke and canister, a little shorter in front because the prism's long tip is gone.
- The Turret is lifted 3 mm off the pedestal because the parent rests coplanar on it (coplanar faces count as clips).
- **No clipping.** `scripts/clip_all.py` (STEP=1): every frame of idle, fire, spawn and charge, at 5 turret yaws and, for
  idle/fire, 6 saw spin-angle x grow-scale combinations (the live charge grows the saw from 0.12 to 1): 9,790 poses,
  `CLIPALL_TOTAL 0`. LaserSaw is checked against Base and Head; GlowSawCore (the haze) is excluded, as the Glow* meshes are in
  the other merges.

Node tree (Godot):
```
Base                       Prism Laser pedestal (static, yaw-less)
Turret                     yaw pivot (tower.json "yaw": "Turret"; "pitch": "-" because the prism is fixed to the yoke)
  Head                     yoke + canister + battery + the emitter cradle (one mesh)
  Gun                      the yoke's old pitch pivot (static)
    Muzzle                 just in front of the saw (tower.json "muzzle")
  Core                     the saw's centre between the arms: where the saw forms and from where it leaves (idle/fire/spawn float or scale it)
    SawSpin                spin and size node (live PrismCutterCharge; idle/fire don't key it), local Z = up
      LaserSaw             the saw of laser light (the Sawblade's tooth outline)
      GlowSawCore          its faint haze
    SawRimF, SawRimR       rim points (front, right): the FX derives the saw's on-screen ellipse from them
BuffPoint
```
Clips (60 fps, in this order): **idle** (4.0 s, first), **fire** (1.0 s), **spawn** (1.2 s), **charge** (1.2 s, preview).
Charge look (live, `fx/prism_cutter_charge.gd`, tower.json "heat_script", called by `Board._sync_cutter` every frame
with `charge = 1 - cd / rate`): the saw **forms from a spark** (scale 0.12), **grows to full size, spins up** (1.6 to 16 rad/s)
and brightens with the charge; at each launch the saw flares (LaserSaw and its haze flash to full for 0.22 s) and the fire
clip shrinks it away (it has left); the next charge regrows it. There is no prism and no prism glow any more. When every
allowed saw is out the tower can't launch: only a dim spark turns above the pad. `PrismCutterFX` also draws the charging
saw on the board layer (from `Core` / `SawRimF` / `SawRimR`) so it reads at board scale, with laser glints round it.
The launched saw is a **procedural emissive laser saw** (not a sprite): the same 17-tooth outline, a deep magenta edge, a hot
pink body, a white-hot teeth edge and a bright hub, which grows and brightens with the ramp.

## Files -> `godot/art_src/towers/merges/disc_laser/`
```
prism_cutter.glb, prism_cutter.glb.import   model (textures embedded; slim .import: root "PrismCutter", idle/fire loop)
prism_cutter_accent_mask.png / _b.png       path-colour masks (A = the pedestal, which carries the Sawblade's path colours; B = the turret, cradle included)
tower.json
fx/prism_cutter_fx.tscn  fx/prism_cutter_fx.gd   2D board FX (class PrismCutterFX, driven by tick())
fx/prism_cutter_charge.gd                   heat_script (class PrismCutterCharge)
```
No loose atlas PNGs: Godot reads the textures out of the GLB. The tooth table in `prism_cutter_fx.gd` (`TOOTH`, 24 radii)
is the median of the Sawblade's 17 teeth (`scripts/saw_tooth.py` writes it).

## Mechanic (all numbers SUGGESTED)
- **Launch:** `CUTTER_RATE` **5.0 s** per launch (it was 3.0 s). The merged rate is set to 5.0 s and the shot is scaled by
  the same factor (the cap then trims it), so the shot is 3,516 a launch at the same 703.3 DPS. `fire()` calls `cutter_launch` in
  both branches (lead and non-lead), and the default `line(...)` is skipped for this type.
- **The saw:** leaves from between the yoke's arms and homes in on its target at `CUTTER_SPEED` 320 px/s (about 0.4 s to a target
  150 px out), then follows it with a small per-saw orbit offset so two saws on one enemy don't overlap.
- **Cuts:** while in contact (within `CUTTER_R` 16 px x size plus the enemy's radius) a cut lands every `CUTTER_TICK`
  0.25 s (the cut clock carries its overshoot, so the rate is exact at any frame rate). Only real, living enemies are
  cut or chased: `fake` and dead enemies never are, and a cut is always where the saw is.
- **Ramp:** each consecutive cut on the same enemy adds `CUTTER_RAMP` +0.1 of base, up to `CUTTER_RAMP_MAX` x2.0 (+100%,
  the 11th cut). Size grows with it up to +`CUTTER_GROW` 50% (the hit radius grows too). A different enemy resets both.
  **Each saw keeps its own ramp** (it is in the saw's own table: two saws on one enemy don't stack or share anything).
- **Lifetimes:** on its first target a saw lasts up to `CUTTER_FIRST_LIFE` 30 s, then fades. Once that target dies or is
  lost (dead, removed, fake) the saw retargets the nearest real enemy within `CUTTER_SEEK` 260 px of itself and has
  `CUTTER_AFTER_LIFE` 8 s left from that moment, then fades (a thin life ring shows it running down). With nothing
  near, it flies home and fades at the tower.
- **Saw limit (upgrade):** `cutter_max(t)` = `CUTTER_MAX` 2, or `CUTTER_MAX_UP` 3 from hybrid level `CUTTER_UP_LVL` 7 (the
  game's existing `Tower.lvl`, 1..13). SUGGESTED. The next launch waits (the tick hold, after the cooldown check) until a
  saw ends. **With the 5 s launch two saws still fit easily:** the 2nd launches 5 s after the 1st, well inside the 30 s a
  saw lives on its first target (three saws at 10 s, from level 7).
- **Base cut:** `cutter_base(t, d) = d * CUTTER_TICK / (CUTTER_RAMP_MAX * saws * rate)`: with every allowed saw out and fully
  ramped on one enemy the tower deals exactly its capped DPS. With maxed parents: **43.95 a cut at base, 87.9 at x2.**
  **This did not change with the slower launch, on purpose:** the cap is a DPS budget, so a 5 s launch carries a bigger
  shot (3,516 instead of 2,110) but the same budget per second; the per-cut damage is that budget spread over the saws'
  cuts (`d / rate` is the same). The slower launch only means a saw comes out less often (the first one is later; the
  2nd saw arrives 5 s after the 1st), not that each cut hits harder.
- **Stripped in `try_merge`** (the DPS cap never counted them): chain, chain_blast, splash, echo, cluster, mark, burn,
  **ramp and ramp_max (the laser's own heat ramp, replaced by the saw ramp), heat_gain, phase_lock, melt, retain, prism
  splits, spark_n**, orbital, surge, nova, storm, overload, pierce, hex, hex_nova, brittle, static_amp, multi, beam, lance.
  Still carried over: slow, freeze, stun and the disc's boss bonus (applied by `apply_hit`).
- Constants are `CUTTER_*` (no clash: `RIME_*` and `RIPPER_*` belong to other towers). Tower flags: `cutter`,
  `cutter_saws`, `cutter_n`. Fx events: `cutter_launch`, `cutter_cut`, `cutter_retarget`, `cutter_fade` (consumed by the
  board, which marks them `_b`).

## Damage vs cap (maxed parents: Sawblade 517.7 / 1.91 s, Prism Laser 44.2 / 0.17 s, cap 703.3 DPS)
Shot DPS is 703.3 = **1.00x the merge cap** (dmg 3,516.3, rate 5.00 s, range 220), `CUTTER_TRADE` 1.0.
| single target (hp-measured) | unramped (x1.0) | fully ramped (x2.0) |
|---|---|---|
| 1 saw | 0.25x (175.8) | 0.50x (351.6) |
| **2 saws** (level 1-6) | 0.50x (351.6) | **1.00x (703.3)** |
| 3 saws (level 7+; cap = the tower's own capped DPS) | 0.50x | 1.00x |
The steady-state ramped ceiling is 1.00x and never higher: nothing carries the saws past it. A saw spends 10 cuts (2.5 s)
ramping, so a saw that keeps its enemy for several seconds averages near the ramped figure; the 2nd saw launches one
launch (5 s) after the 1st, so the full 2-saw figure is reached about 5 s + 2.5 s after the first launch.
Because the ramp resets on every new enemy, fast-dying enemies are cut at about the unramped rate (0.5x of cap with 2 saws).
That is deliberate: the tower rewards long fights (bosses, tanks) and is weak against fodder.

## Tests
- `DISPLAY=:5 godot --path godot --rendering-driver opengl3 --resolution 1600x900 res://tests/prism_cutter.tscn -- <out>`
  (add `gif` after `<out>` to run only the in-game GIF scenario; the headless run works too, without the GIF frames):
  `PRISM CUTTER DONE fails=0` (48 checks). It checks:
  - the loader and tower.json, the name, the stats (rate 5 s, DPS = the cap) and the stripped traits;
  - the model: Core > SawSpin > LaserSaw + GlowSawCore, and no `Prism` / `GlowPrism` node;
  - the charge look on the model (the laser saw between the arms spins up 1.6 -> 16 rad/s, grows 0.15 -> 1.0 and brightens);
  - one launch: homing closes on the target every frame and arrives in 0.4 s; the ramp is x1.0, +0.1 a cut, capped at x2.0;
    size reaches +50%; a cut every 0.25 s; each cut is where the saw is, on a living real enemy, takes base x ramp off;
    a fake decoy next to the target is never hurt;
  - two saws on one enemy: the 2nd launches 5 s after the 1st, never a 3rd, each keeps its own ramp (the 2nd starts at x1.0
    on the enemy the 1st has at x2.0), 2-saw ramped DPS = 1.000x cap by cut sum and by hp lost over 6 s;
  - the 30 s first-target cap (a saw on a living target fades at 30.00 s);
  - the first target dies: the saw retargets the nearest real enemy (not the fake, not the far one), the ramp restarts
    at x1.0 and the saw fades 8.0 s after the first target died;
  - nothing near: the saw flies home and fades at the tower;
  - level 7: a 3rd saw, never a 4th, 3-saw ramped DPS = 1.000x;
  - the GIF run (a fresh 5 s charge, two saws, walkers cut down, retarget, 8 s fade).
- `godot --headless --path godot -- --merge-selftest`: `MERGE SELFTEST DONE fails=0`, **18 recipes PASS** including
  disc+laser (the 4th run `["disc","tesla","frost","laser"]` already covers disc and laser; the comment now says
  "Four runs cover all 18 recipes").

## Things to watch
- Constants are in `game.gd` next to the Rime Ripper block. If the balance feels off, `CUTTER_RATE`, `CUTTER_RAMP` /
  `CUTTER_RAMP_MAX`, `CUTTER_FIRST_LIFE` and `CUTTER_UP_LVL` are the knobs; `cutter_base` keeps the 1.00x ceiling whatever you pick.
- The hybrid level that adds a saw reuses the game's `Tower.lvl` (the "+8% damage per point" fusion upgrades): no new
  upgrade UI. A real upgrade-tree entry would be a larger change, so it is left to you.
- Godot rewrites `.glb.import` to a long form on import; the slim one (root "PrismCutter") is the one that matters.
- The saw's material is blended (alpha) so it glows; the toon shader keeps it see-through, as with the parents' glows.
