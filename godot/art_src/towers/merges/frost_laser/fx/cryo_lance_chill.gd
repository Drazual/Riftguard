class_name CryoLanceChill
extends RefCounted
## Cryo Lance's chill look (the model's "heat_script" in tower.json; Board._sync_lance calls it every frame with the
## game's chill = stacks / ramp_max, and with the charge progress while the beam warms up).
##   - FrostCreep: a frosted shell round the frosted-glass barrel whose origin is the barrel's BACK; its length (local Z
##     in Godot) grows from the back toward the muzzle with chill: the frost creeps up the barrel.
##   - FrostShard0..4: small Frost Pylon crystal shards on the barrel, back to front; each pops in as the frost front
##     passes it (and shrinks away as it goes back).
##   - CrystalGlow: the Frost Pylon crystal on top glows icy blue, brighter with chill.
##   - Conduit: the light from the crystal down into the barrel brightens with chill.
##   v1.1 barrel:
##   - InnerIce0..5: ice crystals rooted on the inner glass wall; each grows INWARD as the frost front passes it (scale
##     from its root), and glows brighter.
##   - SpiralRune0..5: the spiral frost band (a helix ribbon with rune diamonds) round the glass, in 6 groups back to
##     front; each lights up in turn as the frost front passes it.
##   - BarrelCore: the glowing core filament in the gap between the Laser emitter and the glass, upper side; brightens
##     with chill (the pulse beads running back along it toward the Pylon crystal are in the fire clip).
##   - FrostVapor00..11: frost vapour puffs at the clamps; they swell in with chill (the fire clip drifts them).
## Only touches the effect nodes and materials (no clip keys them), which Merge3D leaves alone.
##   CryoLanceChill.apply(merge3d.model, chill)
##   merge3d.ap.speed_scale = CryoLanceChill.clip_speed(chill)
## chill 0 is the model exactly as exported.

## node name -> [x energy at chill 1, the colour it goes toward, where its curve starts, x energy at chill 0]
const PARTS := {
	"CrystalGlow": [5.0, Color(0.35, 0.75, 1.0), 0.0, 1.0],
	"Conduit": [3.5, Color(0.6, 0.9, 1.0), 0.0, 1.0],
	"MuzzleGlow": [2.4, Color(0.85, 0.96, 1.0), 0.0, 1.0],
	"ChargeHalo": [1.8, Color(0.6, 0.9, 1.0), 0.0, 1.0],
	"FrostGlass": [1.6, Color(0.8, 0.94, 1.0), 0.3, 1.0],
	"FrostCreep": [1.5, Color(0.95, 0.99, 1.0), 0.0, 1.0],
	"BarrelCore": [3.2, Color(0.7, 0.92, 1.0), 0.0, 1.0],
}
const CREEP := Vector2(0.06, 1.0) # FrostCreep length at chill 0..1
## where each FrostShard sits along the barrel (0 = back, 1 = muzzle), back to front
const SHARD_AT := [0.15, 0.38, 0.55, 0.72, 0.88]
## where each InnerIce / SpiralRune group sits along the barrel (0 = back, 1 = muzzle)
const INNER_AT := [0.22, 0.40, 0.52, 0.66, 0.80, 0.90]
const SPIRAL_AT := [0.08, 0.25, 0.42, 0.58, 0.75, 0.92]
const VAPOR := ["FrostVapor00", "FrostVapor01", "FrostVapor10", "FrostVapor11"]
const CHARGE_CHILL := 0.25 # the charge (before the first tick) already frosts the back of the barrel this far


static func creep(chill: float) -> float:
	var h := clampf(chill, 0.0, 1.0)
	return lerpf(CREEP.x, CREEP.y, smoothstep(0.0, 0.95, h))


static func clip_speed(chill: float) -> float:
	return 1.0 + 0.4 * clampf(chill, 0.0, 1.0)


static func apply(model: Node, chill: float) -> void:
	if model == null:
		return
	var h0 := clampf(chill, 0.0, 1.0)
	var front := creep(h0)
	var fc := model.find_child("FrostCreep", true, false) as Node3D
	if fc:
		fc.scale = Vector3(1.0, 1.0, front)
		fc.visible = h0 > 0.001
	for i in SHARD_AT.size():
		var s := model.find_child("FrostShard%d" % i, true, false) as Node3D
		if s == null:
			continue
		var u: float = SHARD_AT[i]
		var k := smoothstep(u - 0.08, u + 0.08, front) if h0 > 0.001 else 0.0
		if not s.has_meta("base_scale"):
			s.set_meta("base_scale", s.scale)
		var b: Vector3 = s.get_meta("base_scale")
		s.scale = b * maxf(0.001, k)
		s.visible = k > 0.01
	# v1.1: inner ice crystals grow inward as the front passes
	for i in INNER_AT.size():
		var s := model.find_child("InnerIce%d" % i, true, false) as Node3D
		if s == null:
			continue
		var k := smoothstep(INNER_AT[i] - 0.10, INNER_AT[i] + 0.06, front) if h0 > 0.001 else 0.0
		_grow(s, k)
		_glow(s, 1.0 + 2.2 * k, Color(0.75, 0.94, 1.0), k)
	# v1.1: spiral frost band lights up back to front
	for i in SPIRAL_AT.size():
		var s := model.find_child("SpiralRune%d" % i, true, false) as MeshInstance3D
		if s == null:
			continue
		var k := smoothstep(SPIRAL_AT[i] - 0.10, SPIRAL_AT[i] + 0.04, front) if h0 > 0.001 else 0.0
		_glow(s, 1.0 + 4.0 * k, Color(0.7, 0.92, 1.0), k)
	# v1.1: vapour puffs at the clamps swell in with the chill
	for n in VAPOR:
		var s := model.find_child(n, true, false) as Node3D
		if s == null:
			continue
		var k := smoothstep(0.05, 0.8, h0)
		_grow(s, 0.001 + 0.999 * k)
	for nm in PARTS:
		var mi := model.find_child(nm, true, false) as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var m: StandardMaterial3D
		if mi.has_meta("chill_mat"):
			m = mi.get_meta("chill_mat")
		else:
			var src := mi.get_active_material(0) as StandardMaterial3D
			if src == null:
				continue
			m = src.duplicate() as StandardMaterial3D # per tower, so towers chill on their own
			m.set_meta("e0", m.emission_energy_multiplier)
			m.set_meta("c0", m.emission)
			mi.set_surface_override_material(0, m)
			mi.set_meta("chill_mat", m)
		var gain: float = PARTS[nm][0]
		var cold: Color = PARTS[nm][1]
		var from: float = PARTS[nm][2]
		var rest: float = PARTS[nm][3]
		var h := smoothstep(from, 1.0, h0) if from > 0.0 else h0
		m.emission_energy_multiplier = float(m.get_meta("e0")) * (rest + (gain - rest) * h)
		m.emission = (m.get_meta("c0") as Color).lerp(cold, 0.85 * h * h)


## scale a node by k of its exported scale (k 0 hides it)
static func _grow(s: Node3D, k: float) -> void:
	if not s.has_meta("base_scale"):
		s.set_meta("base_scale", s.scale)
	var b: Vector3 = s.get_meta("base_scale")
	s.scale = b * maxf(0.001, k)
	s.visible = k > 0.01


## emission of a node's own material: energy x (1 + ...) and a tint toward cold
static func _glow(mi: MeshInstance3D, mul: float, cold: Color, k: float) -> void:
	if mi.mesh == null:
		return
	var m: StandardMaterial3D
	if mi.has_meta("chill_mat"):
		m = mi.get_meta("chill_mat")
	else:
		var src := mi.get_active_material(0) as StandardMaterial3D
		if src == null:
			return
		m = src.duplicate() as StandardMaterial3D
		m.set_meta("e0", m.emission_energy_multiplier)
		m.set_meta("c0", m.emission)
		mi.set_surface_override_material(0, m)
		mi.set_meta("chill_mat", m)
	m.emission_enabled = true
	m.emission_energy_multiplier = float(m.get_meta("e0")) * mul
	m.emission = (m.get_meta("c0") as Color).lerp(cold, 0.6 * k)
