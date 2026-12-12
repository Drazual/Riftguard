class_name RimeRipperCharge
extends RefCounted
## Rime Ripper's charge-up look on the model (tower.json "heat_script"; Board._sync_ripper calls it every frame).
##   - FrostCrystal0..11: a ring of frost crystals on the saw's teeth (children of SawSpin, so they turn with the blade).
##     They grow one after another around the ring as the charge builds (from nothing to full size); a full ring = ready.
##   - SawSpin (the real Sawblade disc's spin node): the disc spins up from the idle turn as the charge builds.
##     While the saw is out (thrown, on its line, coming back) SawSpin is hidden (disc and crystals); it pops back in when
##     the saw is caught, with no crystals: the next charge grows them again.
## The idle and fire clips don't key SawSpin or the crystal scale (scripts/strip_driven.py), so this script owns them.
## It never touches Hover (the clips float the whole saw).
##   RimeRipperCharge.apply(merge3d.model, charge, time, away)

const N := 12
const IDLE_W := 1.57 # rad/s (one turn per 4 s: the idle clip's)
const FULL_W := 14.0 # rad/s at full charge
const HIDDEN := 0.001
const POP := 0.25 # s: the saw grows back when it is caught
const GROW := 0.30 # the share of the charge each crystal takes to grow (they start one after another)


static func apply(model: Node, charge: float, time := 0.0, away := false) -> void:
	if model == null:
		return
	var c := clampf(charge, 0.0, 1.0)
	var e := c * c * (3.0 - 2.0 * c) # smoothstep
	var spin := model.find_child("SawSpin", true, false) as Node3D
	if spin == null:
		return
	if not spin.has_meta("rr_rest_q"):
		spin.set_meta("rr_rest_q", spin.quaternion)
		spin.set_meta("rr_t", time)
		spin.set_meta("rr_a", 0.0)
		spin.set_meta("rr_away_t", -10.0)
		spin.set_meta("rr_was_away", false)
	var dt := clampf(time - float(spin.get_meta("rr_t")), 0.0, 0.1)
	spin.set_meta("rr_t", time)
	var a := fmod(float(spin.get_meta("rr_a")) + dt * lerpf(IDLE_W, FULL_W, e * e), TAU)
	spin.set_meta("rr_a", a)
	spin.quaternion = (spin.get_meta("rr_rest_q") as Quaternion) * Quaternion(Vector3.UP, a)
	var was: bool = spin.get_meta("rr_was_away")
	if away and not was:
		spin.set_meta("rr_was_away", true)
	elif not away and was:
		spin.set_meta("rr_was_away", false)
		spin.set_meta("rr_away_t", time)
	var back := clampf((time - float(spin.get_meta("rr_away_t"))) / POP, 0.0, 1.0)
	spin.scale = Vector3.ONE * (HIDDEN if away else maxf(HIDDEN, 1.0 - pow(1.0 - back, 3.0)))
	# the crystal ring grows around the teeth, one crystal after another
	for k in N:
		var cr := model.find_child("FrostCrystal%d" % k, true, false) as Node3D
		if cr == null:
			continue
		var s0 := (1.0 - GROW) * float(k) / float(N - 1)
		var u := clampf((c - s0) / GROW, 0.0, 1.0)
		var g := 1.0 - pow(1.0 - u, 3.0)
		cr.scale = Vector3.ONE * maxf(HIDDEN, g)
