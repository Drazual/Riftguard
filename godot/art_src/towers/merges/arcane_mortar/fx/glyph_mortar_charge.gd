class_name GlyphMortarCharge
extends RefCounted
## Glyph Mortar's charge-up look on the model (tower.json "heat_script"; Board._sync_glyph calls it every frame).
##   - PetalHinge0..2: the three Arcane Bolt petals open outward as the charge goes on (18° at full charge).
##   - Glyph0..3: the rune glyphs on the barrel light up one by one (they grow from hidden to full size, staggered).
## The idle and fire clips don't key these nodes (scripts/strip_driven.py), so this script owns them. The spawn clip
## pops the petals in (their scale), and the preview "charge" clip shows the same motion.
## charge: 0..1 progress of the charge-up (cooldown progress: 1 - cd / rate). fired: seconds since the last shot.
##   GlyphMortarCharge.apply(merge3d.model, charge, time)

const OPEN_DEG := 18.0
const GLYPH_FULL := 1.3 # the glyphs' full size (the charge clip's lit size)
const HIDDEN := 0.001
# local rotation axis of each hinge (tangent = bore x radial), from the charge clip's open pose
const AXES := [
	Vector3(-0.3112, 0.4431, -0.8407),
	Vector3(-0.7055, -0.3304, 0.6270),
	Vector3(0.5281, -0.3959, 0.7512),
]


static func apply(model: Node, charge: float, time := 0.0) -> void:
	if model == null:
		return
	var c := clampf(charge, 0.0, 1.0)
	var open := 1.0 - pow(1.0 - clampf(c / 0.9, 0.0, 1.0), 2.0) # ease out over 90% of the charge
	for k in 3:
		var h := model.find_child("PetalHinge%d" % k, true, false) as Node3D
		if h:
			if not h.has_meta("glyph_rest_q"):
				h.set_meta("glyph_rest_q", h.quaternion)
			var q0: Quaternion = h.get_meta("glyph_rest_q")
			h.quaternion = q0 * Quaternion((AXES[k] as Vector3).normalized(), deg_to_rad(OPEN_DEG) * open)
	for j in 4:
		var g := model.find_child("Glyph%d" % j, true, false) as Node3D
		if g:
			var a0 := 0.12 + 0.2 * j # staggered: one by one
			var lit := 1.0 - pow(1.0 - clampf((c - a0) / 0.22, 0.0, 1.0), 2.0)
			var pulse := 1.0 + (0.08 * sin(time * 10.0 + j) if lit > 0.99 else 0.0)
			g.scale = Vector3.ONE * maxf(HIDDEN, GLYPH_FULL * lit * pulse)
