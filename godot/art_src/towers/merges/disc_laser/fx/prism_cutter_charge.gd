class_name PrismCutterCharge
extends RefCounted
## Prism Cutter's charge-up look on the model (tower.json "heat_script"; Board._sync_cutter calls it every frame).
##   - SawSpin holds LaserSaw (a flat saw of laser light: the real Sawblade's tooth outline, emissive) and GlowSawCore (its
##     faint hub haze), lying level in the open between the yoke's arms (Core), a hair above a small emitter pad. As the
##     charge builds the saw forms from a spark, grows to full size, spins up and brightens.
##   - At launch the saw flares (LaserSaw and its haze flash to full for a moment) and the fire clip shrinks it away (Core
##     scale: it has left); the next charge regrows it from a spark.
##   - full: every saw the tower may have is out (it can't launch): only a dim spark turns above the pad.
## The idle and fire clips don't key SawSpin (scripts/strip_driven.py), so this script owns its spin and size.
##   PrismCutterCharge.apply(merge3d.model, charge, time, full)

const IDLE_W := 1.57 # rad/s (one turn per 4 s)
const FULL_W := 16.0 # rad/s at full charge
const FLASH := 0.22 # s the saw flares at a launch
const SPARK := 0.12 # the saw's size (of full) right after a launch / while full


static func _glow(model: Node, name: String, a: float) -> void:
	var g := model.find_child(name, true, false) as GeometryInstance3D
	if g != null:
		g.transparency = clampf(1.0 - a, 0.0, 1.0)
		g.visible = a > 0.01


static func apply(model: Node, charge: float, time := 0.0, full := false) -> void:
	if model == null:
		return
	var c := 0.0 if full else clampf(charge, 0.0, 1.0)
	var e := c * c * (3.0 - 2.0 * c) # smoothstep
	var spin := model.find_child("SawSpin", true, false) as Node3D
	if spin == null:
		return
	if not spin.has_meta("pc_rest_q"):
		spin.set_meta("pc_rest_q", spin.quaternion)
		spin.set_meta("pc_t", time)
		spin.set_meta("pc_a", 0.0)
		spin.set_meta("pc_c", 0.0)
		spin.set_meta("pc_flash", -10.0)
	var dt := clampf(time - float(spin.get_meta("pc_t")), 0.0, 0.1)
	spin.set_meta("pc_t", time)
	var a := fmod(float(spin.get_meta("pc_a")) + dt * lerpf(IDLE_W, FULL_W, e * e), TAU)
	spin.set_meta("pc_a", a)
	spin.quaternion = (spin.get_meta("pc_rest_q") as Quaternion) * Quaternion(Vector3.UP, a)
	var k := lerpf(SPARK, 1.0, e)
	spin.scale = Vector3(k, k, k)
	# a launch: the charge drops from (near) full to (near) empty
	var prev := float(spin.get_meta("pc_c"))
	if prev > 0.85 and c < 0.25:
		spin.set_meta("pc_flash", time)
	spin.set_meta("pc_c", c)
	var fl := clampf(1.0 - (time - float(spin.get_meta("pc_flash"))) / FLASH, 0.0, 1.0)
	var tw := 0.5 + 0.5 * sin(time * 11.0)
	_glow(model, "LaserSaw", maxf(fl, 0.3 + 0.7 * e * (0.9 + 0.1 * tw)))
	_glow(model, "GlowSawCore", maxf(fl * 0.9, 0.08 + 0.55 * e))
