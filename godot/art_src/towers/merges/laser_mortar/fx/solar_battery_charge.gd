class_name SolarBatteryCharge
extends RefCounted
## Solar Battery's charge-up look on the model (tower.json "heat_script"; Board._sync_solar calls it every frame).
##   - MirrorGlow0..5: the mirror panels catch the light one after another during the charge (back to front order of
##     the ring), lit while the beam strikes.
##   - FocusBeam0..5: beams grow from each mirror into the barrel as the charge goes on.
##   - MouthSun / SunHalo: the mouth goes from a small ember to a small sun at the end of the charge, and blazes
##     while the strike is on.
## charge: 0..1 progress of the charge-up; strike: true while the sun beam is on the ground.
##   SolarBatteryCharge.apply(merge3d.model, charge, strike, time)

const ORDER := [2, 3, 1, 4, 0, 5] # the ring lights back -> front (Mirror2/3 are the back panels)
const EMBER := 0.22


static func _grow(s: Node3D, k: float) -> void:
	if not s.has_meta("base_scale"):
		s.set_meta("base_scale", s.scale)
	var b: Vector3 = s.get_meta("base_scale")
	s.scale = b * maxf(0.001, k)


static func apply(model: Node, charge: float, strike: bool, time := 0.0) -> void:
	if model == null:
		return
	var c := clampf(charge, 0.0, 1.0)
	if strike:
		c = 1.0
	for j in 6:
		var k: int = ORDER[j]
		var a0 := 0.04 + 0.09 * j
		var lit := smoothstep(a0, a0 + 0.3, c)
		var mg := model.find_child("MirrorGlow%d" % k, true, false) as Node3D
		if mg:
			_grow(mg, lit * (1.0 + 0.06 * sin(time * 9.0 + j)))
		var fb := model.find_child("FocusBeam%d" % k, true, false) as Node3D
		if fb:
			var b0 := 0.2 + 0.07 * j
			_grow(fb, smoothstep(b0, minf(1.0, b0 + 0.4), c) * (0.9 + 0.1 * sin(time * 14.0 + j * 1.3)))
	var sun := model.find_child("MouthSun", true, false) as Node3D
	if sun:
		var g := EMBER + (1.0 - EMBER) * c * c
		_grow(sun, g * (1.0 + (0.06 * sin(time * 12.0) if strike else 0.0)))
	var halo := model.find_child("SunHalo", true, false) as Node3D
	if halo:
		_grow(halo, smoothstep(0.5, 1.0, c) * (1.0 + (0.08 * sin(time * 7.0) if strike else 0.0)))
