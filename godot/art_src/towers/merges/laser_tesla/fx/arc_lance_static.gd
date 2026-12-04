class_name ArcLanceStatic
extends RefCounted
## Arc Lance's static look (the model's "heat_script" in tower.json; Board._sync_lance calls it every frame with the
## locked target's static meter = stacks / ramp_max, and with the charge progress while the beam warms up).
##   - WindGlow0..4: spark beads on the copper windings round the barrel, in 5 groups back -> front; each group pops in
##     (and flickers) as the static front passes it, so sparks crawl up the windings toward the muzzle.
##   - CrownSpark0..3: small lightning arcs round the Tesla crown; they crackle more, and grow, as the static rises.
##   - MuzzleGlow / ChargeHalo: the lens glows and swells with static (thin/dim at 0, peaking just before a discharge).
##   - a discharge (static just reset to 0 after being full) flashes all beads and crown sparks bright for a moment.
## Only touches the effect nodes and materials (no clip keys them), which Merge3D leaves alone.
##   ArcLanceStatic.apply(merge3d.model, static, time)
static func clip_speed(_h: float) -> float:
	return 1.0


## static 0 is the model exactly as exported (beads and crown sparks hidden).

const WIND_AT := [0.1, 0.3, 0.5, 0.7, 0.9]
const CHARGE_STATIC := 0.2 # the charge (before the first tick) already shows a few sparks at the back
const DISCHARGE_FLASH := 0.3 # s the model flashes after a discharge


static func front(h: float) -> float:
	return smoothstep(0.0, 0.95, clampf(h, 0.0, 1.0))


static func _flick(time: float, i: float, rate: float) -> float:
	return 0.55 + 0.45 * sin(time * rate + i * 2.4) * sin(time * rate * 0.37 + i)


static func apply(model: Node, h0: float, time := 0.0) -> void:
	if model == null:
		return
	var h := clampf(h0, 0.0, 1.0)
	# discharge flash: detect a drop from (nearly) full to 0
	var prev: float = model.get_meta("arc_prev", 0.0)
	if prev > 0.85 and h < 0.1:
		model.set_meta("arc_flash_at", time)
	model.set_meta("arc_prev", h)
	var fa: float = model.get_meta("arc_flash_at", -99.0)
	var flash := clampf(1.0 - (time - fa) / DISCHARGE_FLASH, 0.0, 1.0)
	var f := front(h)
	for i in WIND_AT.size():
		var s := model.find_child("WindGlow%d" % i, true, false) as Node3D
		if s == null:
			continue
		var k := smoothstep(WIND_AT[i] - 0.12, WIND_AT[i] + 0.05, f) if h > 0.001 else 0.0
		var fl := _flick(time, float(i), 23.0)
		_grow(s, maxf(k * (0.7 + 0.3 * fl), flash))
	# crown crackle: barely there when cold, then bigger, brighter and more restless as the meter fills
	for i in 4:
		var s := model.find_child("CrownSpark%d" % i, true, false) as Node3D
		if s == null:
			continue
		var fl := _flick(time, float(i) * 1.7 + 0.5, 24.0 + 18.0 * h)
		var k := smoothstep(0.05, 0.85, h) * maxf(0.0, fl) * (0.55 + 0.9 * h)
		_grow(s, maxf(k, flash * maxf(0.35, fl) * 1.15))
	# muzzle / halo: dim and small at static 0, swelling and brightening with the meter (and a brief flash on discharge)
	for nm in ["MuzzleGlow", "ChargeHalo"]:
		var mi := model.find_child(nm, true, false) as MeshInstance3D
		if mi == null:
			continue
		_grow(mi, 0.55 + 1.7 * h + 0.45 * flash)
		_glow(mi, 0.7 + 2.8 * h + 2.2 * flash, Color(0.7, 0.75, 1.0), h)


## scale a node by k of its exported scale (k 0 hides it)
static func _grow(s: Node3D, k: float) -> void:
	if not s.has_meta("base_scale"):
		s.set_meta("base_scale", s.scale)
	var b: Vector3 = s.get_meta("base_scale")
	s.scale = b * maxf(0.001, k) # hidden by scale (some views don't honour `visible` on model nodes)


## emission of a node's own material: energy x (1 + ...) and a tint toward cold
static func _glow(mi: MeshInstance3D, mul: float, cold: Color, k: float) -> void:
	if mi.mesh == null:
		return
	var m: StandardMaterial3D
	if mi.has_meta("static_mat"):
		m = mi.get_meta("static_mat")
	else:
		var src := mi.get_active_material(0) as StandardMaterial3D
		if src == null:
			return
		m = src.duplicate() as StandardMaterial3D
		m.set_meta("e0", m.emission_energy_multiplier)
		m.set_meta("c0", m.emission)
		mi.set_surface_override_material(0, m)
		mi.set_meta("static_mat", m)
	m.emission_enabled = true
	m.emission_energy_multiplier = float(m.get_meta("e0")) * mul
	m.emission = (m.get_meta("c0") as Color).lerp(cold, 0.6 * k)
