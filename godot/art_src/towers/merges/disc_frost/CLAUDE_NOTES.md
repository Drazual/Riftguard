# Rime Ripper (Sawblade + Frost Pylon): integration notes for Claude

Recipe `disc+frost`. It was called "Frost Saw" and is renamed to **"Rime Ripper"** in `data/recipes.tres` (the patch also
updates the description). Recipe colour stays (0.66, 0.95, 1) = #A8F2FF.
This is merge tower #17. It was built on origin/main **75baa85** plus the local Solar Battery, Glyph Mortar v1.1 and
Storm Saw base commits.
Apply it **after** Solar Battery, Glyph Mortar v1.1 and Storm Saw.

## The model
The Frost Pylon's real pedestal, crystal column and claws (its `Base`) carry its real icicle-cross crown (its `Head`). The
crown is joined into the Base as one static mesh, because it never turns here and that leaves no moving seam that could
clip. The real Sawblade disc (the Sawblade's `Barrel` mesh) hovers flat about 5 cm over the crown.
A ring of 12 frost crystals sits just off the saw's teeth. The crystals are new geometry using a material tinted from the
Pylon's own ChargeShards material. They are children of the spin node, so they turn with the blade, and the charge grows
them.
- **20,510 tris** (Base 17,800 = pedestal 14,000 + crown 3,800, Disc 1,990, 12 crystals × 60). One 2048² atlas for the
  Base and Disc is embedded in the GLB.
- **1.91 m tall** (disc top; BuffPoint at 2.01 m). The footprint is 1.20 × 1.20 m, the same as the Frost Pylon's.
  Parents for comparison: Sawblade 1.62 m and Frost Pylon 2.04 m (see `previews/rime_ripper_vs_parents.png`).
- **No clipping.** Triangle overlap between every pair of parts is zero on every frame of idle, fire, spawn and charge.
  Every idle and fire frame was also checked with the live poses applied (`scripts/clip_all.py`, STEP=1, 3,770 poses,
  `CLIPALL_TOTAL 0`):
  - crystals at none, half, full, and a staggered mid-charge ring;
  - the disc turned to 0 / 7.5 / 15 / 22.5°;
  - the saw's pop-back scale.

Node tree (Godot):
```
Turret                     (no yaw/pitch: rotationally symmetric; tower.json yaw/pitch "-")
  Base                     Frost Pylon pedestal + crystal + claws + icicle crown (static)
  Hover                    floats the saw (clips: bob, charge lift, fire kick, spawn drop)
    SawSpin                spin node (live RimeRipperCharge: spin-up, hidden while the saw is out; not keyed by idle/fire)
      Disc                 the real Sawblade disc
      FrostCrystal0..11    the frost ring on the teeth (live RimeRipperCharge grows them; not keyed by idle/fire)
    Muzzle                 disc centre (tower.json "muzzle": where the saw leaves / returns)
    SawRim, SawRimR        front / side rim points: the FX derives the disc's on-screen ellipse from them
  BuffPoint
```
Clips (60 fps, in this order):
- **idle** (4.0 s, first)
- **fire** (1.0 s)
- **spawn** (1.2 s)
- **charge** (1.2 s, a preview of the charge look)

## Files → `godot/art_src/towers/merges/disc_frost/`
```
rime_ripper.glb, rime_ripper.glb.import     model (textures embedded; .import slim: remove_immutable_tracks=false, idle/fire loop)
rime_ripper_accent_mask.png / _b.png        path-colour masks (A = Sawblade disc, B = Frost Pylon parts; baked from the parents' own masks)
tower.json
fx/rime_ripper_fx.tscn  fx/rime_ripper_fx.gd    2D board FX (class RimeRipperFX, driven by tick())
fx/rime_ripper_charge.gd                    heat_script (class RimeRipperCharge): crystals grow, disc spins up, saw hidden while away
```
There are no loose atlas PNGs: Godot reads the textures out of the GLB. Godot rewrites the `.glb.import` to a long form
on import; the slim one (633 B) is the one that matters.

## Mechanic (all numbers SUGGESTED)
- **Charge:** each throw takes `RIPPER_CHARGE` 2.4 s. The merged rate is set to 2.4 s and the shot is scaled by the
  same factor, so DPS doesn't change before the cap.
  - During the charge the 12 crystals grow one after another around the teeth, from nothing to full size, and the
    disc spins up from 1.6 to 14 rad/s.
  - RimeRipperFX winks frost glints on around the rim as the ring fills.
- **Throw:**
  - The saw leaves the model, which hides it. In the air it is the Razor Disc's own projectile sprite (the `disc`
    tower's "shot" SpriteFrames) with a frost tint, a cold halo and a frost wake.
  - It flies in a straight line toward where the target will be (the aim is led), out to the tower's full range, at
    `RIPPER_SPEED` 700 px/s. Then it comes back along the same line to the tower.
  - Every real enemy whose body comes within `RIPPER_WIDTH` 20 px of the saw is cut once going out and once coming
    back. Fake/decoy and dead enemies are never cut, and cuts only happen where the saw actually is.
  - Each cut deals `RIPPER_OUT` / `RIPPER_BACK` = 0.5 / 1.1 of the shot. Every cut chills (Frost's +10% from towers,
    longer than one throw cycle), so in steady play the two cuts add up to exactly one shot per enemy per throw. The
    very first throw on a fresh enemy deals 0.955 of a shot because the first cut is unchilled.
  - Each cut slows by `max(inherited slow, RIPPER_SLOW 35%)` for `max(inherited, RIPPER_SLOW_DUR 2.0 s)` and leaves a
    short frost trail (0.9 s) along the line.
  - The tower waits for the saw to come home; the cooldown keeps running while the saw is away.
- **Stripped in `try_merge`** (the DPS cap never counted them): chain, chain_blast, splash, echo, cluster, mark, burn,
  ramp, orbital, surge, nova, storm, overload, pierce, hex, hex_nova, brittle, static_amp, multi, shatter, crush,
  execute, frostfire, shred, sunder and death_blast.
  These still carry over, as on the other frost merges and Storm Saw: slow and slow duration, freeze, stun, hypothermia
  and the disc's boss bonus.
- Constants are named `RIPPER_*` because `RIME_*` is already taken by Rimeshard (arcane+frost). The tower flags are
  `ripper`, `ripper_away`, `ripper_cuts` and `ripper_saw`.

## Damage vs cap (maxed parents: Sawblade 517.7 / 1.91 s, Frost Pylon 12.0 / 0.44 s, cap 703.3 DPS)
- Shot DPS is 703.3, **1.00x the merge cap** (dmg 1687.8, rate 2.40 s, range 220). The slow is 83% for 4.8 s,
  inherited from the maxed Frost Pylon.
- **Single target, both passes, steady play:** exactly 1.000 shot per throw.
  - Headless: 2.407 s per throw = **1.00x cap** (701.3 DPS).
  - Rendered run: 2.450 s per throw = 0.98x. The cooldown restarts on the frame of the throw, so a slow render loses a
    frame per cycle. That is the game's general behaviour, not this tower's.
- **Crowd of 5 still enemies on the line:** every one is cut both ways on every throw.
  - Headless: 1.00x cap each (4.99x together).
  - Rendered: 0.98x each (4.90x together).
  - The crowd total is the line pierce.

## Tests
- `DISPLAY=:5 godot --path godot --rendering-driver opengl3 --resolution 1600x900 res://tests/rime_ripper.tscn -- <out>`:
  `RIME RIPPER DONE fails=0` (52 ok). It checks:
  - the loader and tower.json, the name, the stats and the stripped traits;
  - the charge look on the model (crystals grow one after another, the disc spins up, the saw is hidden while away);
  - one throw at 3 enemies on the line and 3 off it: each on-line enemy is cut once out and once back, every cut is on
    a real enemy where the saw is, nobody off the line is touched, and the saw returns;
  - the hp lost and the slow on every cut;
  - walking enemies (the lead keeps the target on the line both ways);
  - single-target DPS over both passes vs the cap, and a crowd of 5;
  - the GIF run.
- `godot --headless --path godot -- --merge-selftest`: `MERGE SELFTEST DONE fails=0`, all **17 recipes PASS** including
  disc+frost. The 4th run `["disc","tesla","frost","laser"]` already covers disc and frost, so no new run was needed.
