class_name StormSawCharge
extends RefCounted
## Storm Saw's charge-up look on the model (tower.json "heat_script"; Board._sync_stormsaw calls it every frame).
##   - SawSpin (the real Sawblade disc's spin node): the disc spins up from a lazy idle turn to a blur as the charge builds.
##   - ProngHinge0..3: the four Tesla posts lean in toward the blade (LEAN_DEG at full charge); their tips are where the
##     board arcs start (charge_tips in tower.json). The hinge sits on each post's inner foot edge, so the lean never
##     digs into the plinth (checked: no clipping in any pose, scripts/clip_all.py).
##   - Disc: hidden while the saw is out (thrown, ricocheting or flying home); pops back in when it is caught.
## The idle and fire clips don't key SawSpin or the hinge rotation (scripts/strip_driven.py), so this script owns them.
## It never touches Hover (the clips float the whole saw).
##   StormSawCharge.apply(merge3d.model, charge, time, away)

const LEAN_DEG := 7.0
const IDLE_W := 1.57 # rad/s (one turn per 4 s: the idle clip's)
const FULL_W := 22.0 # rad/s at full charge
const HIDDEN := 0.001
const POP := 0.25 # s: the disc grows back when the saw is caught


static func apply(model: Node, charge: float, time := 0.0, away := false) -> void:
	if model == null:
		return
	var c := clampf(charge, 0.0, 1.0)
	var e := c * c * (3.0 - 2.0 * c) # smoothstep
	# spin: integrate the angular speed (no jumps when the speed changes)
	var spin := model.find_child("SawSpin", true, false) as Node3D
	if spin:
		if not spin.has_meta("saw_rest_q"):
			spin.set_meta("saw_rest_q", spin.quaternion)
			spin.set_meta("saw_t", time)
			spin.set_meta("saw_a", 0.0)
		var dt := clampf(time - float(spin.get_meta("saw_t")), 0.0, 0.1)
		spin.set_meta("saw_t", time)
		var a := fmod(float(spin.get_meta("saw_a")) + dt * lerpf(IDLE_W, FULL_W, e * e), TAU)
		spin.set_meta("saw_a", a)
		spin.quaternion = (spin.get_meta("saw_rest_q") as Quaternion) * Quaternion(Vector3.UP, a)
	# the posts lean in (about the hinge's own tangent axis, stored in the model: a hinge-local +X turn leans it outward)
	for k in 4:
		var h := model.find_child("ProngHinge%d" % k, true, false) as Node3D
		if h:
			if not h.has_meta("saw_rest_q"):
				h.set_meta("saw_rest_q", h.quaternion)
			var q0: Quaternion = h.get_meta("saw_rest_q")
			h.quaternion = q0 * Quaternion(Vector3.RIGHT, deg_to_rad(LEAN_DEG) * e)
	# the disc: gone while the saw is out, a short pop when it is back, a small pulse near full charge
	var d := model.find_child("Disc", true, false) as Node3D
	if d:
		if not d.has_meta("saw_away_t"):
			d.set_meta("saw_away_t", -10.0)
			d.set_meta("saw_was_away", false)
		var was: bool = d.get_meta("saw_was_away")
		if away and not was:
			d.set_meta("saw_was_away", true)
		elif not away and was:
			d.set_meta("saw_was_away", false)
			d.set_meta("saw_away_t", time)
		var back := clampf((time - float(d.get_meta("saw_away_t"))) / POP, 0.0, 1.0)
		var grow := 1.0 - pow(1.0 - back, 3.0)
		var pulse := 1.0 + (0.025 * sin(time * 24.0) if c > 0.9 else 0.0)
		d.scale = Vector3.ONE * (HIDDEN if away else maxf(HIDDEN, grow * pulse))
