class_name FusionTorchHeat
extends RefCounted
## Fusion Torch's heat look: the plasma Core fills the clear tube from the back (its length) and swells, going from
## plasma orange to white-hot as the beam heats up; the ring bands, the gem's glow and the glass itself heat with it,
## the fin vents glow (mostly over the last half of the heat), the mouth burns brighter, and the fire clip runs faster.
## Near full heat the vents start to wisp steam; at the overheat flare they blast it (vent()). Only touches the effect
## materials and the Core / Steam nodes (no clip keys them), which Merge3D leaves alone.
##   FusionTorchHeat.apply(merge3d.model, heat)
##   FusionTorchHeat.vent(merge3d.model, heat, secs_since_flare, time)
##   merge3d.ap.speed_scale = FusionTorchHeat.clip_speed(heat)
## heat 0 is the model exactly as exported.

## node name -> [x energy at heat 1, the colour it heats toward, where its heat curve starts, x energy at heat 0]
const PARTS := {
	"RingGlow0": [3.2, Color(1.0, 0.97, 0.88), 0.0, 1.0],
	"RingGlow1": [3.2, Color(1.0, 0.97, 0.88), 0.0, 1.0],
	"RingGlow2": [3.2, Color(1.0, 0.97, 0.88), 0.0, 1.0],
	"VentGlow0": [7.0, Color(1.0, 0.62, 0.28), 0.35, 0.3], # dim embers between the fins until the heat is past a third
	"VentGlow1": [7.0, Color(1.0, 0.62, 0.28), 0.35, 0.3],
	"MuzzleGlow": [2.2, Color(1.0, 0.98, 0.92), 0.0, 1.0],
	"Core": [2.6, Color(1.0, 0.96, 0.86), 0.0, 1.0], # the plasma inside the tube: orange -> white-hot
	"Flow0": [1.8, Color(1.0, 0.98, 0.94), 0.0, 1.0],
	"Flow1": [1.8, Color(1.0, 0.98, 0.94), 0.0, 1.0],
	"GemGlow": [4.5, Color(1.0, 0.9, 0.95), 0.0, 1.0], # the gem on top: laser pink -> white-hot
	"TubeGlass": [3.0, Color(1.0, 0.72, 0.45), 0.2, 1.0], # the glass catches the heat over the last of it
	"ChargeHalo": [1.8, Color(1.0, 0.85, 0.6), 0.0, 1.0],
}
const STEAM := ["Steam0", "Steam1", "Steam2", "Steam3"]
## the Core's fill: its length (local Z, from the tube's back toward the muzzle) and girth from heat 0 to 1
const FILL := Vector2(0.18, 1.0)
const GIRTH := Vector2(0.8, 1.15)


## How full the tube is at this heat (0..1 of its length).
static func fill(heat: float) -> float:
	var h := clampf(heat, 0.0, 1.0)
	return lerpf(FILL.x, FILL.y, smoothstep(0.0, 0.92, h))
const BLAST := 0.9 # s the steam blast lasts after a flare


static func clip_speed(heat: float) -> float:
	return 1.0 + 0.6 * clampf(heat, 0.0, 1.0)


static func apply(model: Node, heat: float) -> void:
	if model == null:
		return
	var h0 := clampf(heat, 0.0, 1.0)
	var core := model.find_child("Core", true, false) as Node3D
	if core:
		var g := lerpf(GIRTH.x, GIRTH.y, h0)
		core.scale = Vector3(g, g, fill(h0))
	for nm in PARTS:
		var mi := model.find_child(nm, true, false) as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var m: StandardMaterial3D
		if mi.has_meta("heat_mat"):
			m = mi.get_meta("heat_mat")
		else:
			var src := mi.get_active_material(0) as StandardMaterial3D
			if src == null:
				continue
			m = src.duplicate() as StandardMaterial3D # per tower, so towers heat up on their own
			m.set_meta("e0", m.emission_energy_multiplier)
			m.set_meta("c0", m.emission)
			m.set_meta("a0", m.albedo_color)
			mi.set_surface_override_material(0, m)
			mi.set_meta("heat_mat", m)
		var gain: float = PARTS[nm][0]
		var hot: Color = PARTS[nm][1]
		var from: float = PARTS[nm][2]
		var rest: float = PARTS[nm][3]
		var h := smoothstep(from, 1.0, h0) if from > 0.0 else h0
		m.emission_energy_multiplier = float(m.get_meta("e0")) * (rest + (gain - rest) * h)
		m.emission = (m.get_meta("c0") as Color).lerp(hot, 0.85 * h * h)
		var a0: Color = m.get_meta("a0")
		var ac := a0.lerp(hot, 0.7 * h * h)
		ac.a = a0.a
		m.albedo_color = ac


## Steam from the fin vents: thin wisps from 80% heat, a full blast for BLAST s after the overheat flare.
static func vent(model: Node, heat: float, since_flare: float, time: float) -> void:
	if model == null:
		return
	var wisp := smoothstep(0.8, 1.0, clampf(heat, 0.0, 1.0)) * 0.35
	var blast := 0.0
	if since_flare >= 0.0 and since_flare < BLAST:
		var u := since_flare / BLAST
		blast = (1.0 - pow(1.0 - minf(1.0, since_flare / 0.1), 3.0)) * (1.25 - 0.55 * u) * (1.0 - u * u)
	for i in STEAM.size():
		var n := model.find_child(STEAM[i], true, false) as Node3D
		if n == null:
			continue
		var flick := 1.0 + 0.12 * sin(time * 17.0 + i * 2.1)
		var s := maxf(wisp * flick, blast * (1.0 + 0.08 * sin(time * 23.0 + i)))
		n.scale = Vector3.ONE * maxf(0.001, s)
