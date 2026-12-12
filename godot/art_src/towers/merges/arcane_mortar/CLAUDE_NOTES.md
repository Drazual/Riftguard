# Glyph Mortar v1.1 (Arcane Bolt + Siege Mortar): integration notes for Claude

**v1.1 replaces v1.** Feedback on v1: "i dont like how the thing is cliping through the front". In v1 the big front rune
petal (really the Arcane crown's central crystal/core, fused into the petal mesh) rose up through the barrel and out of the
muzzle ring. v1.1 fixes that; the game code, mechanic and numbers are exactly v1's.

What changed in the model (v1.1):
- The crown keeps v1's placement (bore-aligned, rolled 180°, scale 1.25), but the central core is removed, so the front
  petal is now a small cream rune tab that sits **below and in front of the muzzle**, clear of it. The mouth is fully open.
- Stray pieces left from the core (a floating tip above the mouth, remnants inside the bore) are removed.
- Petal faces that went into the barrel, at rest or while the petals open (0-21°), are trimmed on the hidden inner side;
  the visible petal shapes stay.
- The petal hinges (`PetalHinge0..2`) are now children of `Barrel`, so the 7 cm fire recoil carries the petals with the
  barrel instead of sliding the barrel into the petal roots. Their rest pose and names are unchanged.
- Spawn: the petals now pop in at full size (hidden until about 60 % of their pop window, same timing) instead of growing
  out of their hinge origins, which swept them through the barrel.
- Checked: triangle overlap of each petal against the Barrel is zero on every frame of idle, charge, fire and spawn, and
  also with the live charge opening (0-18°) applied on every frame. Renders from the front, the game camera and the side
  across all four clips are in `previews/clip_checks/`. Petal roots still sit in the Cradle/Head mount, as in v1.
- **25,207 tris** (was 32,715): Base 6,464, Head 6,478, Cradle 4,500, Barrel 3,199, Petal0 2,071, Petal1 585, Petal2 1,874,
  glyphs 6-10 each. **1.49 m tall** (was 1.66 m), 1.91 m across the base.
- The atlas was rebaked, so the A/B accent masks are new (same meaning: A = arcane petals, B = mortar).

Node tree (Godot), v1.1:
```
Base
Turret                       YAW node
  Head
  Gun                        PITCH node
    Cradle
    Barrel                   7 cm recoil in fire
      Muzzle
      PetalHinge0..2         open/close pivots (driven live by GlyphMortarCharge); ride with the barrel recoil
        Petal0..2
    Glyph0..3
BuffPoint
```

---

The v1 notes below still apply to everything except the model description, the counts and the node tree above.

# Glyph Mortar (Arcane Bolt + Siege Mortar): integration notes for Claude

Recipe `arcane+mortar`, data name **"Glyph Mortar"** (was the placeholder "Starfall Battery"), recipe colour #FFB0E0
(`data/recipes.tres`). Merge tower #15. Built on origin/main **75baa85**; Solar Battery is NOT in main and is not needed.

**The model.** The real Siege Mortar is the centre and the main weapon: base with all 6 feet and the gear ring, head,
cradle and the cream barrel at its own lob lean. The real Arcane Bolt crown (its collar ring and three cream rune
petals on teal supports) is lifted off the Arcane Bolt, aligned to the mortar's bore (62° elevation), rolled so the big
rune petal stands under the mouth, scaled 1.25× and split into three petal groups that hold the barrel like an opening
flower. Four small magenta rune glyphs sit on the barrel in the gaps beside the front petal. Slim and balanced, not
bottom-heavy: the weight is the mortar, the petals are light.
- **32,715 tris** (Base 6,464, Head 6,478, Cradle 4,500, Barrel 3,199, Petal0 3,266, Petal1 2,619, Petal2 6,153, four
  glyphs 6-10 each). One 2048² atlas (colour, normal, ORM, emission), embedded in the GLB.
- **1.66 m tall** (petal tips; the mortar alone is 1.41 m), 1.91 m across the base.
- Reused parts only (decimated mortar parts 6.5k/6.5k/4.5k/3.2k; the petals are the Arcane Bolt's real faces, split by
  k-means so the tall back slab stays in one petal). The glyphs are the only new geometry (an emissive FX material,
  not in the atlas).

## Files → `godot/art_src/towers/merges/arcane_mortar/`
```
glyph_mortar.glb, glyph_mortar.glb.import     model (textures embedded; .import: remove_immutable_tracks=false, idle/fire loop)
glyph_mortar_accent_mask.png / _b.png         path-colour masks (A = arcane petals, B = mortar; R trim, G glow, B detail)
tower.json
fx/glyph_mortar_fx.tscn  fx/glyph_mortar_fx.gd         2D board FX (class GlyphMortarFX, driven by tick())
fx/glyph_mortar_charge.gd                              heat_script (class GlyphMortarCharge): petals open + glyphs light from the cooldown
```
No loose atlas PNGs: Godot reads the textures out of the GLB. Do not commit the 279 KB `.glb.import` Godot rewrites on
first import; the slim one (635 B) is the one that matters (the editor will regenerate its own).

Node tree (Godot):
```
Base                         mortar base, feet, gear ring (static, never keyed)
Turret                       YAW node (game-driven, never keyed)
  Head                       mortar head (spawn pop)
  Gun                        PITCH node (never keyed); rest = the mortar's own lean, so "aim": 0.0
    Cradle
    Barrel                   mortar barrel (7 cm recoil in fire)
      Muzzle                 the shell's start point
    PetalHinge0..2           open/close pivots at each petal's root (driven live by GlyphMortarCharge)
      Petal0..2              the Arcane Bolt's petals (spawn pop)
    Glyph0..3                rune glyphs on the barrel (scale 0.001 = dark, 1.3 = lit; driven live)
BuffPoint
```
Masks: A = Arcane petals (R 27.8 %, G 3.8 %, B 28.0 % coverage), B = mortar (7.9 / 0.9 / 6.1 %). They never overlap.

| clip | length | loop | what |
|---|---|---|---|
| `idle` | 4.0 s | yes | closed petals, dark glyphs, still. **First clip; the rest pose is its frame 0.** |
| `fire` | 1.0 s | no | barrel recoils 7 cm down the bore and returns. `shot_time` 0 (the shell leaves at once). |
| `spawn` | 1.2 s | no | head, cradle, barrel, then each petal pop in with overshoot. |
| `charge` | 1.2 s | no | preview/QA clip: petals open 18° and the four glyphs light one by one. |

**Why the live charge look is a script, not a clip.** Merge3D only plays a `charge` clip for beams, and the charge of
a lobbed merge is its cooldown (rate × 3), which changes with upgrades. So `strip_driven.py` removes the petal
rotation and glyph scale tracks from `idle` and `fire`, and `GlyphMortarCharge.apply(model, charge, time)` sets them
every frame from `charge = 1 - cd / (rate × mod)`: the petals ease open to 18° over 90 % of the charge, and glyph j
lights (grows 0.001 → 1.3) between 12 + 20j % and +22 % of the charge, so they light one by one; a lit glyph pulses a
little. When the shell leaves, the cooldown restarts and the petals close again.

## Mechanic (all numbers SUGGESTED; constants in game.gd next to `glyph_shell`)

**`tower.gd`:** `var glyph := false`.

**`try_merge`** (non-super `arcane+mortar`):
- `glyph = true`; before the DPS cap: `rate × GLYPH_RATE (3.0)` (0.5 s → 1.5 s: a visible charge), `splash = max(splash, GLYPH_SPLASH 65)`.
- **After** the cap: `dmg × GLYPH_TRADE (0.9)`.
- **Stripped** (set to 0 after the traits merge): `chain`, `echo`, `cluster`, `mark`, `burn`, `ramp`, `hex`, `hex_nova`,
  `orbital`, `surge`, `nova`, `storm`, `overload`, `pierce`. The cap never saw these, and the first box run measured
  **99× the cap** with them: Burn stacks on ramped, tripled hits (976k of 1.17M damage), then Arcane's Hex pulses feeding
  on themselves in a crowd. The blast, the echo and the mark are the whole design. (A signature-granted Hex every 5th
  shot still exists: small, 0.02.) Slow, stun, freeze and the other utility traits carry over.

**`fire()`** (a merge with `shot_time` 0 takes the plain path): `t.glyph` → `glyph_shell` instead of the beam / ball.

**`glyph_shell`**: flight = `lob_flight` 0.5 s + board distance / `lob_speed` 900 px/s, led along the path like the
mortar's shells (≈0.55 s at close range). Adds a `"glyph_shell"` fx. On landing: `glyph_blast` for **0.6 × the shot**
(`GLYPH_IMPACT`) on every real enemy within `max(splash, 65)` px, then `"glyph_blast"` and `"glyph_rune"` fx (a magenta
rune circle). After `GLYPH_ECHO_DELAY` **1.0 s** the rune detonates again: `glyph_blast` for **0.4 × the shot**
(`GLYPH_ECHO`), and every enemy it hit gets `add_vuln(e, "glyph", GLYPH_MARK 0.2, GLYPH_MARK_T 3.0)` (+20 % damage from
towers for 3 s; re-hit refreshes it, it does not stack) plus a `"glyph_mark"` sigil fx. Impact + echo = 1.0 × the shot.
`glyph_blast` skips dead and `fake` enemies; every hit goes through `apply_hit`, so armour, execute, boss bonus and the
rest of the normal rules apply. The generic ring of `_land` is skipped for `t.glyph`.

**Board `_sync_glyph`** (like `_sync_avalanche`): applies the heat script every frame, and drives one shared GlyphMortarFX
(`shoot` high lob with a shadow under it, `blast`, `rune` with glyphs lighting around the ring as the echo nears, `echo`
a brighter second pulse, `mark` a small sigil over each marked enemy) and `tick(dt × speed)`.

**ui_text:** one traits line. **Recipe text** (recipes.tres, simple_texts.tres, seed_data.gd, src/main.js, src/simple.js): renamed
to Glyph Mortar and describes the charge, shell, rune, echo and mark.

## Measured (box run, canal, maxed Arcane + maxed Mortar)

| | value |
|---|---|
| parents | Arcane 123.8 / 0.43 s = 285 DPS; Mortar 972.4 / 3.92 s = 248 DPS → merge cap 739.7 DPS |
| merged | dmg 868.8 every 1.30 s = **665.7 DPS = 0.90× cap** (shot DPS) |
| level 1 parents (28/0.5 s, 220/4.5 s) | cap 145.6; merged 196.6 every 1.5 s = 131 DPS (0.90×) |
| range / splash | 288 / 124 px (blast, rune and echo radius) |
| one shot on an enemy in the blast | impact 521.3 + echo 347.5 = 868.8; the next shell's impact hits a marked enemy for 625.5 (+20 %) |
| sustained, 4 enemies in the blast, 16 s | **742.7 DPS each = 1.00× cap per enemy** (all four in the blast: 4.02× total, that is the area; the mark's +20 % lifts the 0.90× shot DPS to 1.00×) |
| timings | shell 0.55 s; echo 1.05 s after impact (design 1.0); mark gone 3.05 s after the last echo (design 3.0) |
| charge look | petals open 18.0°, glyphs light in order 0,1,2,3 |

## Tests
- `tests/glyph_mortar.tscn`: **fails=0**: loader/tower.json (parents in recipe-key order, clips idle first), merge + flag +
  name, DPS = 0.9× cap, rate ≥ 1.2 s, nothing inherited (chain/echo/cluster/mark/burn/hex/ramp/orbital/surge/nova/storm/overload),
  model nodes, petals open during the charge, glyphs light one by one, the shell blasts on impact (real enemies), the rune
  circle, the echo 1.0 s later (damage ratio 0.67 = 0.4/0.6), the mark on every enemy in the echo (+20 %, 3 s), the mark
  wears off ~3 s after the last echo (the tower is stopped so nothing re-marks), enemies alive, and **1.00× cap per enemy**
  over 16 s (0.6–1.3 allowed). It writes the frame sequence for the in-game GIF (`GLYPH_FAR=1` puts the crowd ~170 px away so the
  shell's flight shows).
- Merge self-test (`godot --headless --path godot -- --merge-selftest`): **fails=0**, `arcane+mortar` PASS
  (`arcane+mortar` → `glyph_mortar.glb` added to RECIPES).
