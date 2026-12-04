# Arc Lance v1.2 (Prism Laser + Tesla Coil): discharge branches land on real enemies

Recipe `laser+tesla`. Built and tested on origin/main **a98ef62**, on top of Arc Lance v1.1. All numbers are **SUGGESTED**.
The model, the growing beam, the mechanic and the stats are unchanged. This revision makes every discharge branch a
real hit on a real nearby enemy.

**What changed.** The user said "make sure the charge beams that bounce off target other enemies".
- **Picking (`Game.arc_can_branch` / `arc_branch_targets`):** a branch is only offered to a living, non-fake enemy
  within `ARC_BRANCH_R` of the locked target, not the target itself, and not one marked untargetable or underground
  (property or meta; current main has no such flag, but the gate is in place). The nearest `arc_branches()` of those
  are the only ones hit (`ARC_BRANCH_PCT`) and the only ones sent to the FX. Fewer in range means fewer bolts.
- **Drawing (`ArcLanceFX`):** one jagged bolt from the locked target's chest to each of those enemies' chests, following
  their live position every frame while the burst is visible. The upward burst at the target is the discharge itself,
  not a branch. The two decorative side forks that used to fly into empty space are gone. No random endpoints.
- **v1.1 growing beam is unchanged** (`WIDTH_HOT` 2.7, snaps thin after a discharge).

**Unchanged.** The GLB (21,170 tris, 1.93 m), tower.json, `ArcLanceBeam` / `ArcLanceStatic`, and all game numbers
(10-point meter, +25%/s lock fill up to 2×, 0.6 / 0.2 discharge, 4–6 branches, `ARC_TRADE` 0.52). The real test run
with 5 discharges of 6 branches each was **612 DPS = 0.93× cap** (660).

## Tests
- Controlled discharges at **0, 1, 4 and 6+** nearby enemies: every drawn branch endpoint matches a damaged enemy,
  starts at the locked target, follows the enemy if it moves; out-of-range, untargetable and underground enemies are
  skipped. `ARC LANCE DONE fails=0`.
- v1.1 checks still pass: beam 7.0 px at static 0 → 18.4 px at 0.96 (×2.63), snaps back to 7.0 px.
- `MERGE SELFTEST DONE fails=0`, laser+tesla PASS.
