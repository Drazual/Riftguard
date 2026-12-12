# Storm Saw (Sawblade + Tesla Coil): integration notes for Claude

Recipe `disc+tesla`, name **"Storm Saw"** (already in `data/recipes.tres`), recipe colour #99FFEB (0.6, 1, 0.92).
Merge tower #16. Built on origin/main **75baa85** plus the local Solar Battery and Glyph Mortar v1.1 base commits.
Apply it **after** Solar Battery and Glyph Mortar v1.1.

## The model
The real Sawblade plinth (its base and turntable, scaled down) carries the real Tesla coil column and cap in the middle.
The real Sawblade loaded disc (the `Barrel` mesh) hovers just above the cap. Four Tesla corner insulators stand as posts
at the plinth's four corners, so the disc sits inside a ring of Tesla prongs. Slim and balanced, not tall, not back-heavy.
- **16,514 tris** (Base 4,276, Column 5,190, Cap 278, Disc 1,990, four posts 1,195 each). One 2048² atlas, embedded in the GLB.
- **0.99 m tall** (post tips; BuffPoint at 1.09 m), footprint about 1.03 × 1.13 m.
- Reused parts only (decimated Sawblade base, Tesla column cut from the coil and closed, Tesla cap, Tesla insulators,
  the Sawblade disc).
- **No clipping:** triangle overlap between every pair of parts is zero on every frame of idle, fire, spawn and charge,
  and with the live charge lean (0-7°) and disc spin applied on every frame (`scripts/clip_all.py`, STEP=1:
  `CLIPALL_TOTAL 0`). The posts hinge on their inner foot edge so leaning in never digs into the plinth; supports keep
  1 mm gaps and flattened pads (coplanar faces count as overlaps).

Node tree (Godot):
```
Base                       Sawblade plinth (not animated)
Turret                     (no yaw/pitch: rotationally symmetric; tower.json yaw/pitch "-")
  Column                   Tesla coil column
  Cap
  Hover                    floats the saw (clips: bob, charge lift, fire kick, spawn drop)
    SawSpin                disc spin node (live StormSawCharge spins it up; not keyed by idle/fire)
      Disc                 the real Sawblade disc
    Muzzle                 disc centre (tower.json "muzzle": where the saw leaves / returns)
    SawRim, SawRimR        front / side rim points: the FX derives the disc's on-screen ellipse from them
  ProngHinge0..3           lean pivots (live StormSawCharge leans them in; not keyed by idle/fire)
    Prong0..3
      ProngTip0..3         post tips: the charge arcs start here (tower.json "charge_tips")
BuffPoint
```
Clips (60 fps, in this order): **idle** (4.0 s, first), **fire** (1.0 s), **spawn** (1.2 s), **charge** (1.2 s, preview
of the charge look).

## Files → `godot/art_src/towers/merges/disc_tesla/`
```
storm_saw.glb, storm_saw.glb.import         model (textures embedded; .import slim: remove_immutable_tracks=false, idle/fire loop)
storm_saw_accent_mask.png / _b.png          path-colour masks (A = Sawblade parts, B = Tesla parts; baked from the parents' own masks)
tower.json
fx/storm_saw_fx.tscn  fx/storm_saw_fx.gd    2D board FX (class StormSawFX, driven by tick())
fx/storm_saw_charge.gd                      heat_script (class StormSawCharge): disc spin-up, posts lean in, disc hidden while away
```
No loose atlas PNGs: Godot reads the textures out of the GLB. Godot rewrites the `.glb.import` to a long form on import;
the slim one (631 B) is the one that matters.

## Mechanic (all numbers SUGGESTED)
- Charge: the cooldown is long (`SAW_RATE` 3.0 × the merged rate, 2.87 s with maxed parents). The shot is scaled by the
  same 3.0 so the DPS is unchanged. Over the charge the disc spins up (1.6 → 22 rad/s), the posts lean in 7°, and
  StormSawFX draws arcs that start **at the four post tips** and crawl onto the blade; from half charge the blade glows.
- Throw: the saw (the disc leaves its mount and is hidden there) flies to the target, cuts it for `SAW_CUT` 0.7 of the
  shot, and `SAW_ZAP_DELAY` 0.12 s later zaps it for `SAW_ZAP` 0.3 (sum 1.0). Then it ricochets to the nearest enemy it
  has not cut yet within `SAW_REACH` 150 px, up to `SAW_BOUNCES` 4 times (so up to 5 enemies), and flies home.
- Every hit lands on a real enemy: the flight is led to where the enemy will be; if that enemy dies on the way, the
  nearest fresh enemy takes its place, and if none is left the saw goes home. Never empty space. Each enemy is cut at
  most once per throw. The tower waits for the saw to be home before the next throw.
- `SAW_TRADE` 1.0 × the capped damage.
- Stripped in `try_merge` (the DPS cap never counted them): chain, chain_blast, splash, echo, cluster, mark, burn, ramp,
  orbital, surge, nova, storm, overload, pierce, hex, hex_nova, brittle, static_amp, multi. Slow / stun / freeze and the
  disc's boss bonus still carry over.

## Damage vs cap (maxed parents: Sawblade 517.7 / 1.91 s, Tesla 154.7 / 0.96 s, cap 703.3 DPS)
- Shot DPS 703.3 = **1.00x the merge cap** (dmg 2019.1, rate 2.87 s).
- 16 s real run, crowd of 5 still enemies: **0.91x cap per enemy** (641.6 DPS each; 6 throws, 30 cuts, 30 zaps, 6
  catches; 4.56x total, that is the crowd).

## Tests
- `DISPLAY=:5 godot --path godot --rendering-driver opengl3 --resolution 1600x900 res://tests/storm_saw.tscn -- <out>`:
  `STORM SAW DONE fails=0` (49 ok). Checks the loader, tower.json, stats, stripped traits, the charge look on the model,
  one throw (5 cuts on real enemies, each once, landings on the enemy, hops within reach, return home), a target removed
  in flight (retargets or goes home), moving enemies (landing within 1.8 px), and the sustained DPS vs cap.
- `godot --headless --path godot -- --merge-selftest`: `MERGE SELFTEST DONE fails=0`, 16 recipes PASS (a 4th run
  `["disc","tesla","frost","laser"]` was added).
