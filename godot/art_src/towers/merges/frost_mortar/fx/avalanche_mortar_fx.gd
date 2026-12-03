class_name AvalancheMortarFX
extends Node2D
## Avalanche Mortar's board effects, drawn in 2D like Thunder Battery's (ThunderBatteryFX): frost pours from the crown
## crystals into the mouth while the boulder grows; the boulder flies on a high, heavy lob with its shadow sliding along
## the ground under it; it shatters in a burst of ice chunks and snow; then a snow wave rolls back UP the path toward
## spawn. One shared node on board.top holds every tower's effects; it has no "f" meta, so the board's reaper leaves
## it alone. Pure visuals: the game owns targets, damage, slows and pushes (Game.ava_boulder / Game._avalanche_step).
##
##   fx.charge(get_points, secs, power)                   # frost streams tip -> mouth and a growing frost glow
##   fx.shoot(muzzle, landing, flight, power, lob_k, ground)  # the boulder; apex = lob_k x distance (40..130 px)
##   fx.shatter(landing, splash_px, power)                # flash, frost disc + ring, ice chunks, snow dust
##   fx.wave(point_at, d0, length, speed, power)          # the snow wave: point_at(d) = screen point d along its lane
##   fx.tick(game_dt)                                     # step in game time (else it runs on _process)
## get_points() returns { at = the mouth's screen point, tips = [each crystal tip's screen point] } or null when the
## tower is gone (which ends the charge). power (0.5..2, default 1) scales size.

const K := 0.75 # Board.K: the ground's vertical squash
const SHATTER := 0.65
const WAVE_FADE := 0.35
const ICE := Color(0.62, 0.86, 1.0) # Frost Pylon ice
const SNOW := Color(0.95, 0.98, 1.0)
const DEEP := Color(0.30, 0.55, 0.78) # shaded ice
const PALE := Color(0.878, 0.941, 0.910) # Avalanche Mortar #E0F0E8

var driven := false
var charges: Array[Dictionary] = []
var boulders: Array[Dictionary] = []
var shatters: Array[Dictionary] = []
var waves: Array[Dictionary] = []
var _t := 0.0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


func charge(get_points: Callable, secs := 1.0, power := 1.0) -> void:
	charges.append({ at = get_points, t = 0.0, T = maxf(0.05, secs), pw = power, p = Vector2.ZERO, tips = [], seed = _rng.randf() * 100.0 })
	_place(charges[-1])
	queue_redraw()


func shoot(from: Vector2, to: Vector2, flight := 0.8, power := 1.0, lob_k := 0.45, ground = null) -> void:
	var g: Vector2 = ground if ground is Vector2 else from + Vector2(0, 40)
	boulders.append({ a = from, b = to, g = g, t = 0.0, T = maxf(0.08, flight), pw = power, lob = lob_k, trail = [], spin = _rng.randf() * TAU,
		facets = _facets(7, 0.22) })
	queue_redraw()


func shatter(at: Vector2, radius := 70.0, power := 1.0) -> void:
	var chunks := []
	for i in 12 + int(4 * power):
		var a := TAU * i / (12 + int(4 * power)) + _rng.randf_range(-0.25, 0.25)
		chunks.append({ v = Vector2(cos(a), sin(a) * K) * _rng.randf_range(0.55, 1.05) * radius * 1.5, up = _rng.randf_range(30.0, 70.0),
			s = _rng.randf_range(2.0, 4.2) * power, rot = _rng.randf() * TAU, w = _rng.randf_range(-9.0, 9.0), facets = _facets(5, 0.3) })
	var dust := []
	for i in 14:
		dust.append({ v = Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(0.2, 0.9) * radius, s = _rng.randf_range(4.0, 9.0) * power })
	shatters.append({ p = at, r = radius, t = 0.0, pw = power, chunks = chunks, dust = dust })
	queue_redraw()


## The snow wave: from d0 it rolls back along the path (toward spawn, decreasing d) at speed for length, then settles.
func wave(point_at: Callable, d0: float, length := 120.0, speed := 300.0, power := 1.0) -> void:
	var puffs := []
	for i in 7:
		puffs.append({ o = lerpf(-1.0, 1.0, i / 6.0) + _rng.randf_range(-0.12, 0.12), s = _rng.randf_range(0.75, 1.15), ph = _rng.randf() * TAU })
	waves.append({ at = point_at, d0 = d0, len = maxf(10.0, length), spd = maxf(50.0, speed), pw = power, t = 0.0, puffs = puffs, seed = _rng.randf() * 100.0 })
	queue_redraw()


func busy() -> bool:
	return not (charges.is_empty() and boulders.is_empty() and shatters.is_empty() and waves.is_empty())


func tick(dt: float) -> void:
	driven = true
	_step(dt)


func _process(dt: float) -> void:
	if not driven:
		_step(dt)


func _place(c: Dictionary) -> void:
	var w = (c.at as Callable).call() if (c.at as Callable).is_valid() else null
	if w == null:
		c.t = c.T
	elif w is Dictionary:
		c.p = w.at
		c.tips = w.get("tips", [])
	else:
		c.p = w


func _step(dt: float) -> void:
	if not busy():
		return
	_t += dt
	for c in charges:
		c.t += dt
		_place(c)
	charges = charges.filter(func(c): return c.t < c.T)
	for s in boulders:
		s.t += dt
		s.trail.append(_boulder_pos(s))
		if s.trail.size() > 10:
			s.trail.pop_front()
	boulders = boulders.filter(func(s): return s.t < s.T)
	for b in shatters:
		b.t += dt
	shatters = shatters.filter(func(b): return b.t < SHATTER)
	for w in waves:
		w.t += dt
	waves = waves.filter(func(w): return w.t < w.len / w.spd + WAVE_FADE and (w.at as Callable).is_valid())
	queue_redraw()


func _apex(s: Dictionary) -> float:
	return clampf((s.b - s.a).length() * float(s.lob), 40.0, 130.0)


func _boulder_pos(s: Dictionary) -> Vector2:
	var u: float = clampf(s.t / s.T, 0.0, 1.0)
	return (s.a as Vector2).lerp(s.b, u) + Vector2(0, -_apex(s) * 4.0 * u * (1.0 - u))


func _facets(n: int, j: float) -> Array:
	var out := []
	for i in n:
		out.append(1.0 + _rng.randf_range(-j, j))
	return out


## A faceted ice rock: a lit half and a shaded half, outlined.
func _rock(p: Vector2, r: float, rot: float, facets: Array, a := 1.0) -> void:
	var pts := PackedVector2Array()
	var n := facets.size()
	for i in n:
		pts.append(p + Vector2.from_angle(rot + TAU * i / n) * r * float(facets[i]))
	draw_colored_polygon(pts, Color(DEEP, a))
	var lit := PackedVector2Array([p])
	for i in n / 2 + 2:
		lit.append(pts[(i + n - 1) % n].lerp(p, 0.12))
	if lit.size() >= 3:
		draw_colored_polygon(lit, Color(ICE.lightened(0.25), a))
	draw_circle(p + Vector2(-0.3, -0.35) * r, r * 0.28, Color(SNOW, 0.9 * a))
	pts.append(pts[0])
	draw_polyline(pts, Color(0.12, 0.22, 0.36, 0.85 * a), maxf(1.0, r * 0.14))


func _draw() -> void:
	# ---- charge: frost streams from every crystal tip into the mouth, a frost glow building on the boulder
	for c in charges:
		var u: float = clampf(c.t / c.T, 0.0, 1.0)
		var pw: float = c.pw
		var p: Vector2 = c.p
		var tips: Array = c.tips
		for k in tips.size():
			var tip: Vector2 = tips[k]
			var uk := clampf((u - 0.05 * k) / 0.35, 0.0, 1.0) # staggered like the model's streams
			if uk <= 0.0:
				continue
			draw_circle(tip, (1.0 + 1.6 * uk) * pw, Color(ICE, 0.35 + 0.35 * uk))
			var bulge := Vector2(0, -minf(18.0, tip.distance_to(p) * 0.35))
			for m in 6:
				var q := fmod(_t * 1.6 + m / 6.0 + k * 0.13, 1.0) * uk
				var s := tip.lerp(p, q) + bulge * 4.0 * q * (1.0 - q)
				draw_circle(s, (0.9 + 0.8 * (1.0 - q)) * pw, Color(SNOW, 0.85 * uk))
		var r := (1.5 + 4.5 * u * u) * minf(pw, 1.3)
		draw_circle(p, r * 2.0, Color(ICE, 0.10 + 0.20 * u))
		for k in 3: # the swirl: three snow flecks circling in
			var a := _t * 9.0 + k * TAU / 3.0
			var rr := r * (2.6 - 1.4 * u)
			draw_circle(p + Vector2(cos(a) * rr, sin(a) * rr * K), 1.1 * pw, Color(SNOW, 0.8 * u))
	# ---- boulders: a ground shadow sliding under a tumbling faceted boulder with a snow trail
	for s in boulders:
		var u: float = clampf(s.t / s.T, 0.0, 1.0)
		var pw: float = s.pw
		var p := _boulder_pos(s)
		var gp: Vector2 = (s.g as Vector2).lerp(s.b, u)
		var hgt := 4.0 * u * (1.0 - u)
		_fill_ellipse(gp, 7.0 * pw * (1.0 - 0.45 * hgt), Color(0.02, 0.05, 0.12, 0.30 * (1.0 - 0.5 * hgt)))
		var tr: Array = s.trail
		for i in tr.size():
			var k := float(i + 1) / tr.size()
			draw_circle(tr[i], (1.5 + 3.0 * k) * pw, Color(SNOW, 0.10 + 0.25 * k))
		_rock(p, 6.5 * pw, float(s.spin) + s.t * 7.0, s.facets)
	# ---- shatters: white flash, frost disc and ring out to the splash, ice chunks thrown up and out, snow dust
	for b in shatters:
		var q: float = b.t / SHATTER
		var r: float = b.r
		var pw: float = b.pw
		var p: Vector2 = b.p
		var e := 1.0 - pow(1.0 - minf(1.0, q / 0.5), 3.0)
		var fade := 1.0 - q
		if b.t < 0.08:
			var f: float = 1.0 - b.t / 0.08
			draw_circle(p, r * 0.25 * pw, Color(1, 1, 1, 0.55 * f))
		_fill_ellipse(p, r * (0.3 + 0.7 * e), Color(ICE, 0.16 * fade))
		_ellipse(p, r * e, Color(SNOW, 0.9 * fade), 2.4 * pw)
		_ellipse(p, r * e * 1.04, Color(ICE, 0.45 * fade), 5.0 * pw)
		for d in b.dust:
			var dp: Vector2 = p + Vector2(d.v.x, d.v.y * K) * e - Vector2(0, 10.0 * e)
			draw_circle(dp, float(d.s) * (0.6 + 0.6 * e), Color(SNOW, 0.32 * fade))
		for c in b.chunks:
			var tt: float = b.t
			var cp: Vector2 = p + c.v * minf(1.0, tt / 0.45) + Vector2(0, -float(c.up) * 4.0 * minf(1.0, tt / 0.5) * (1.0 - minf(1.0, tt / 0.5)))
			_rock(cp, float(c.s), float(c.rot) + float(c.w) * tt, c.facets, clampf(fade * 1.6, 0.0, 1.0))
	# ---- waves: a rolling crest of snow across the road, running back up the path, with a dust trail behind it
	for w in waves:
		var run: float = minf(w.len, w.spd * w.t)
		var front: float = w.d0 - run
		var fade := 1.0 - clampf((w.t - w.len / w.spd) / WAVE_FADE, 0.0, 1.0)
		var pw: float = w.pw
		var at := w.at as Callable
		var fp = at.call(front)
		var fq = at.call(front + 4.0)
		if not (fp is Vector2 and fq is Vector2):
			continue
		# the trail: settling snow over the stretch it just covered
		var dd := 6.0
		while dd < minf(run, 70.0):
			var tp = at.call(front + dd)
			if tp is Vector2:
				var k := 1.0 - dd / 70.0
				draw_circle(tp + Vector2(0, -2.0), (3.0 + 6.0 * k) * pw, Color(SNOW, 0.22 * k * fade))
			dd += 6.0
		var tan: Vector2 = (fp - fq).normalized() if fp != fq else Vector2.LEFT # pointing up the path
		var nrm := Vector2(-tan.y, tan.x * K)
		var half := 17.0 * pw
		_fill_ellipse(fp + tan * 2.0, half * 1.05, Color(ICE, 0.22 * fade))
		for pf in w.puffs:
			var bob := sin(_t * 18.0 + float(pf.ph)) * 2.0
			var pp: Vector2 = fp + nrm * float(pf.o) * half + tan * (3.0 - absf(float(pf.o)) * 4.0) + Vector2(0, -4.0 + bob)
			var pr := (5.0 + 2.5 * (1.0 - absf(float(pf.o)))) * float(pf.s) * pw
			draw_circle(pp + Vector2(0, 1.5), pr, Color(DEEP, 0.55 * fade))
			draw_circle(pp, pr * 0.92, Color(SNOW, 0.95 * fade))
			draw_circle(pp + Vector2(-0.3, -0.35) * pr, pr * 0.35, Color(1, 1, 1, fade))
		for i in 4: # glints: small ice shards tumbling ahead of the crest
			var a := float(w.seed) + i * 1.7 + _t * 6.0
			var gp: Vector2 = fp + tan * (6.0 + 4.0 * sin(a)) + nrm * cos(a * 1.3) * half * 0.8 + Vector2(0, -8.0 - 4.0 * absf(sin(a * 2.0)))
			draw_circle(gp, 1.4 * pw, Color(ICE.lightened(0.4), 0.9 * fade))


func _ellipse(c: Vector2, r: float, col: Color, w: float) -> void:
	var pts := PackedVector2Array()
	for i in 41:
		var a := TAU * i / 40
		pts.append(c + Vector2(cos(a) * r, sin(a) * r * K))
	draw_polyline(pts, col, w)


func _fill_ellipse(c: Vector2, r: float, col: Color) -> void:
	if r < 1.0:
		return
	var pts := PackedVector2Array()
	for i in 40:
		var a := TAU * i / 40
		pts.append(c + Vector2(cos(a) * r, sin(a) * r * K))
	draw_colored_polygon(pts, col)
