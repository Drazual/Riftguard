class_name StormSawFX
extends Node2D
## Storm Saw (disc+tesla) board FX, drawn in 2D on the board's effects layer (board.top), board pixels, like Glyph
## Mortar's (GlyphMortarFX). One shared node holds every Storm Saw's effects. Pure visuals: the game owns the throw, the
## ricochets, the timing and the damage (Game.stormsaw_throw / stormsaw_leg).
##
##   fx.charge(key, tips, hub, rx, ry, charge, away, time)  # every frame per tower: arcs from the four post TIPS crawl
##                                                          #   along the blade; the blade glows as charge -> 1
##   fx.leg(from, to, secs, power, home)                    # the flying saw (a spinning toothed ellipse + a lightning trail)
##   fx.hit(at, power)                                      # the cut: a white-cyan burst and sparks on the enemy
##   fx.zap(at, power)                                      # the short zap that follows: forked bolts from above
##   fx.catch(at, power)                                    # the saw is home: a ring on the mount
##   fx.tick(game_dt)                                       # step in game time (else it runs on _process)
## tips: the four board-space tip points (ProngTip0..3, they turn with the model); hub: where the disc's centre shows (the
## model's Muzzle); rx/ry: the disc's on-screen radii (SawRimR / SawRim). The posts stand at the plinth's four corners in the
## order back-right, back-left, front-left, front-right, so each arc's landing on the rim is chosen from its index.
## Normal blend throughout (additive layers wash out on bright boards).

const K := 0.75 # Board.K: the ground's vertical squash
const CY := Color(0.35, 0.95, 1.0) # electric cyan
const PALE := Color(0.80, 1.0, 0.97)
const WHITE := Color(1.0, 1.0, 1.0)
const DEEP := Color(0.10, 0.55, 0.75)
const STEEL := Color(0.17, 0.20, 0.25)
const HUB := Color(1.0, 0.30, 0.85)
# unit rim direction (x right, y toward the viewer) each post's arc lands at: back-right, back-left, front-left, front-right
const LAND := [Vector2(0.71, -0.71), Vector2(-0.71, -0.71), Vector2(-0.71, 0.71), Vector2(0.71, 0.71)]
const TEETH := 14

var driven := false
var legs: Array[Dictionary] = []
var hits: Array[Dictionary] = []
var zaps: Array[Dictionary] = []
var catches: Array[Dictionary] = []
var charges := {} # key -> { tips, hub, rx, ry, c, away, time, seen }
var _t := 0.0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


func charge(key, tips: Array, hub: Vector2, rx: float, ry: float, c: float, away: bool, time := 0.0) -> void:
	charges[key] = { tips = tips, hub = hub, rx = maxf(4.0, rx), ry = maxf(3.0, ry), c = clampf(c, 0.0, 1.0), away = away, time = time, seen = _t }
	queue_redraw()


func clear(key) -> void:
	charges.erase(key)


func leg(from: Vector2, to: Vector2, secs := 0.2, power := 1.0, home := false) -> void:
	legs.append({ a = from, b = to, t = 0.0, T = maxf(0.05, secs), pw = power, home = home, trail = [], spin = _rng.randf() * TAU })
	queue_redraw()


func hit(at: Vector2, power := 1.0) -> void:
	var sp := []
	for i in 9:
		var a: float = TAU * i / 9 + _rng.randf_range(-0.25, 0.25)
		sp.append({ v = Vector2(cos(a), sin(a) * K) * _rng.randf_range(0.7, 1.2), l = _rng.randf_range(10.0, 22.0) })
	hits.append({ p = at, t = 0.0, pw = power, sp = sp })
	queue_redraw()


func zap(at: Vector2, power := 1.0) -> void:
	zaps.append({ p = at, t = 0.0, pw = power, seed = _rng.randi() })
	queue_redraw()


func catch(at: Vector2, power := 1.0) -> void:
	catches.append({ p = at, t = 0.0, pw = power })
	queue_redraw()


func busy() -> bool:
	return not (legs.is_empty() and hits.is_empty() and zaps.is_empty() and catches.is_empty() and charges.is_empty())


func tick(dt: float) -> void:
	driven = true
	_step(dt)


func _process(dt: float) -> void:
	if not driven:
		_step(dt)


func _step(dt: float) -> void:
	_t += dt
	for l in legs:
		l.t += dt
		var u := clampf(l.t / l.T, 0.0, 1.0)
		var p := _leg_pos(l, u)
		l.trail.push_front(p)
		if l.trail.size() > 9:
			l.trail.pop_back()
		l.spin += dt * 38.0
	legs = legs.filter(func(l): return l.t < l.T + 0.12)
	for a in [hits, zaps, catches]:
		for h in a:
			h.t += dt
	hits = hits.filter(func(h): return h.t < 0.35)
	zaps = zaps.filter(func(h): return h.t < 0.4)
	catches = catches.filter(func(h): return h.t < 0.35)
	for k in charges.keys():
		if _t - charges[k].seen > 0.25:
			charges.erase(k)
	queue_redraw()


func _leg_pos(l: Dictionary, u: float) -> Vector2:
	var e := u * u * (3.0 - 2.0 * u) if l.home else u
	return l.a.lerp(l.b, e)


func _draw() -> void:
	for k in charges:
		_draw_charge(charges[k])
	for l in legs:
		_draw_leg(l)
	for h in hits:
		_draw_hit(h)
	for z in zaps:
		_draw_zap(z)
	for c in catches:
		_draw_catch(c)


# ---- helpers -----------------------------------------------------------------------------------------------------

## A jagged bolt from a to b with `n` kinks of up to `amp` px sideways, deterministic in `seed`.
func _bolt(a: Vector2, b: Vector2, n: int, amp: float, seed: int) -> PackedVector2Array:
	var r := RandomNumberGenerator.new()
	r.seed = seed
	var pts := PackedVector2Array([a])
	var d := b - a
	var nrm := Vector2(-d.y, d.x).normalized()
	for i in range(1, n):
		var f := float(i) / n
		pts.append(a + d * f + nrm * r.randf_range(-amp, amp) * sin(PI * f) * 1.2)
	pts.append(b)
	return pts


func _glow_line(pts: PackedVector2Array, col: Color, w: float, a := 1.0) -> void:
	if pts.size() < 2:
		return
	draw_polyline(pts, Color(DEEP, 0.30 * a), w * 3.2, true)
	draw_polyline(pts, Color(col, 0.75 * a), w * 1.5, true)
	draw_polyline(pts, Color(WHITE, 0.95 * a), maxf(1.0, w * 0.6), true)


func _ellipse(c: Vector2, rx: float, ry: float, n := 28) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a: float = TAU * i / n
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return pts


# ---- charge-up: arcs from the post tips crawl onto the blade, the blade glows ------------------------------------------

func _draw_charge(ch: Dictionary) -> void:
	if ch.away or ch.c < 0.02:
		return
	var c: float = ch.c
	var hub: Vector2 = ch.hub
	var rx: float = ch.rx
	var ry: float = ch.ry
	var q := int(ch.time * 16.0) # the arcs re-roll 16x a second: a crackle, not a wobble
	# the blade's glow: grows from 55% to full charge
	var g := clampf((c - 0.5) / 0.5, 0.0, 1.0)
	if g > 0.0:
		var ring := _ellipse(hub, rx * 1.04, ry * 1.04)
		draw_colored_polygon(ring, Color(CY, 0.20 * g))
		draw_colored_polygon(_ellipse(hub, rx * 0.62, ry * 0.62), Color(PALE, 0.22 * g))
		draw_circle(hub, rx * 0.2, Color(WHITE, 0.55 * g))
		var closed := ring.duplicate()
		closed.append(ring[0])
		draw_polyline(closed, Color(CY, 0.85 * g), 2.0, true)
		draw_polyline(closed, Color(WHITE, 0.5 * g), 1.0, true)
	var tips: Array = ch.tips
	for i in tips.size():
		var tip: Vector2 = tips[i]
		var land: Vector2 = hub + Vector2(LAND[i].x * rx * 0.96, LAND[i].y * ry * 0.96)
		# 1) the arc leaves the TIP and reaches the rim over the first third of the charge
		var s1 := clampf(c / 0.33, 0.0, 1.0)
		var reach := tip.lerp(land, s1)
		var seed := q * 17 + i * 101
		var amp := 5.0 + 3.0 * (1.0 - s1)
		var path := _bolt(tip, reach, 6, amp, seed)
		_glow_line(path, CY, 1.0 + 0.8 * c)
		# a hot bead rides the tip, growing with the charge
		draw_circle(tip, 2.0 + 3.0 * c, Color(CY, 0.5))
		draw_circle(tip, 1.2 + 1.6 * c, Color(WHITE, 0.95))
		# 2) then it crawls over the blade: two branches creep from the rim point toward the hub, deeper as c -> 1
		var s2 := clampf((c - 0.25) / 0.65, 0.0, 1.0)
		if s2 > 0.0:
			for br in 2:
				var dir := (hub - land).normalized().rotated((br - 0.5) * 0.9 + sin(ch.time * 9.0 + i) * 0.1)
				var tipb := land + dir * (hub - land).length() * 0.85 * s2
				var cp := _bolt(land, tipb, 5, 3.5, seed + 7 + br * 31)
				_glow_line(cp, PALE, 0.8, 0.9)
	# near full charge the rim itself crackles
	if c > 0.8:
		for j in 3:
			var a: float = TAU * (j / 3.0) + float(ch.time) * 6.0
			var p := hub + Vector2(cos(a) * rx, sin(a) * ry)
			var p2 := hub + Vector2(cos(a + 0.5) * rx * 1.12, sin(a + 0.5) * ry * 1.12)
			_glow_line(_bolt(p, p2, 3, 3.0, q * 5 + j), CY, 0.7, (c - 0.8) / 0.2)


# ---- the flying saw ----------------------------------------------------------------------------------------------

func _draw_leg(l: Dictionary) -> void:
	var u := clampf(l.t / l.T, 0.0, 1.0)
	var p := _leg_pos(l, u)
	var R: float = 16.0 + 3.0 * (clampf(float(l.pw), 0.7, 1.4) - 1.0)
	# the lightning trail the saw drags (older points fade)
	var tr: Array = l.trail
	for i in range(1, tr.size()):
		var f := 1.0 - float(i) / tr.size()
		var seg := _bolt(tr[i - 1], tr[i], 3, 3.0, i * 13 + int(l.spin))
		draw_polyline(seg, Color(CY, 0.55 * f), 3.0 * f + 1.0, true)
		draw_polyline(seg, Color(WHITE, 0.8 * f), 1.0, true)
	# the saw: a toothed ellipse spinning, steel blade with a cyan-lit rim and a magenta hub
	var pts := PackedVector2Array()
	for i in TEETH * 2:
		var a: float = l.spin + TAU * i / (TEETH * 2)
		var rr: float = R if i % 2 == 0 else R * 0.8
		pts.append(p + Vector2(cos(a) * rr, sin(a) * rr * 0.62))
	draw_colored_polygon(_ellipse(p, R * 1.35, R * 0.95), Color(CY, 0.22))
	draw_colored_polygon(pts, STEEL)
	var closed := pts.duplicate()
	closed.append(pts[0])
	draw_polyline(closed, Color(CY, 0.95), 1.6, true)
	draw_colored_polygon(_ellipse(p, R * 0.55, R * 0.34), Color(DEEP, 0.9))
	draw_circle(p, R * 0.2, HUB)
	draw_circle(p, R * 0.09, WHITE)


# ---- the cut, the zap, the catch -----------------------------------------------------------------------------------

func _draw_hit(h: Dictionary) -> void:
	var u: float = h.t / 0.35
	var f: float = 1.0 - u
	var r: float = (6.0 + 22.0 * u) * float(h.pw)
	draw_circle(h.p, r * 0.7, Color(CY, 0.25 * f))
	draw_circle(h.p, (5.0 * f + 1.5) * clampf(float(h.pw), 0.7, 1.4), Color(WHITE, 0.8 * f))
	for s in h.sp:
		var v: Vector2 = s.v
		var r0 := 4.0 + 20.0 * u
		draw_line(h.p + v * r0, h.p + v * (r0 + s.l * f * 0.7), Color(PALE, 0.9 * f), 1.6, true)


func _draw_zap(z: Dictionary) -> void:
	var u: float = z.t / 0.4
	var f := 1.0 - u
	var top: Vector2 = z.p + Vector2(_rng_x(z.seed) * 10.0, -46.0 * clampf(z.pw, 0.7, 1.4))
	var q := int(z.t * 30.0)
	_glow_line(_bolt(top, z.p, 7, 9.0, z.seed + q), CY, 1.6 * z.pw, f)
	for j in 3:
		var a := -PI * (0.15 + 0.35 * j) - 0.3
		var e: Vector2 = z.p + Vector2(cos(a), sin(a) * K) * (18.0 + 6.0 * j) * z.pw
		_glow_line(_bolt(z.p, e, 3, 4.0, z.seed + 5 + j + q), PALE, 0.8, f)
	draw_circle(z.p, 9.0 * f * z.pw, Color(WHITE, 0.8 * f))


func _rng_x(seed: int) -> float:
	return float(seed % 200) / 100.0 - 1.0


func _draw_catch(c: Dictionary) -> void:
	var u: float = c.t / 0.35
	var f := 1.0 - u
	var r: float = (8.0 + 24.0 * u) * float(c.pw)
	var ring := _ellipse(c.p, r, r * K)
	ring.append(ring[0])
	draw_polyline(ring, Color(CY, 0.9 * f), 2.5 * f + 0.5, true)
	draw_polyline(ring, Color(WHITE, 0.6 * f), 1.0, true)
	draw_circle(c.p, 6.0 * f, Color(WHITE, 0.7 * f))
