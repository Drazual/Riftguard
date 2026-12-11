class_name GlyphMortarFX
extends Node2D
## Glyph Mortar (arcane+mortar) board FX, drawn in 2D on the board's effects layer (board.top), board pixels, like
## Avalanche Mortar's (AvalancheMortarFX). One shared node holds every Glyph Mortar's effects. Pure visuals: the game
## owns the shell, the timing and the damage (Game.glyph_shell / Game.glyph_blast).
##
##   fx.shoot(muzzle, landing, flight, power, lob_k, ground)  # the rune shell on a high lob, shadow sliding under it
##   fx.blast(landing, r, power)                             # impact blast: magenta flash, shock ring out to r
##   fx.rune(landing, r, secs)                               # the magenta rune circle left on the ground; its glyphs
##                                                           #   light up around the ring as the echo comes closer
##   fx.echo(landing, r, power)                              # the echo blast ~1 s later: a second, brighter ring pulse
##   fx.mark(get_point, secs)                                # a small glyph sigil over a marked enemy (takes +damage)
##   fx.tick(game_dt)                                        # step in game time (else it runs on _process)
## power (0.5..2, default 1) scales size. Normal blend throughout: on the bright pink ground additive layers wash out.

const K := 0.75 # Board.K: the ground's vertical squash
const BLAST := 0.55
const ECHO := 0.7
const MAG := Color(1.0, 0.31, 0.847) # #FF4FD8
const DEEP := Color(0.62, 0.10, 0.55)
const PALE := Color(1.0, 0.80, 0.96)
const WHITE := Color(1.0, 0.95, 1.0)
const TEAL := Color(0.35, 0.85, 0.82)

var driven := false
var shells: Array[Dictionary] = []
var blasts: Array[Dictionary] = []
var runes: Array[Dictionary] = []
var echoes: Array[Dictionary] = []
var marks: Array[Dictionary] = []
var _t := 0.0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


func shoot(from: Vector2, to: Vector2, flight := 0.8, power := 1.0, lob_k := 0.4, ground = null) -> void:
	var g: Vector2 = ground if ground is Vector2 else from + Vector2(0, 40)
	shells.append({ a = from, b = to, g = g, t = 0.0, T = maxf(0.08, flight), pw = power, lob = lob_k, trail = [], spin = _rng.randf() * TAU })
	queue_redraw()


func blast(at: Vector2, radius := 65.0, power := 1.0) -> void:
	var sparks := []
	for i in 14:
		var a := TAU * i / 14 + _rng.randf_range(-0.2, 0.2)
		sparks.append({ v = Vector2(cos(a), sin(a) * K) * _rng.randf_range(0.6, 1.1), up = _rng.randf_range(25.0, 60.0), s = _rng.randf_range(1.6, 3.2) })
	blasts.append({ p = at, r = radius, t = 0.0, pw = power, sparks = sparks })
	queue_redraw()


func rune(at: Vector2, radius := 65.0, secs := 1.0) -> void:
	runes.append({ p = at, r = radius, t = 0.0, T = maxf(0.1, secs), rot = _rng.randf() * TAU })
	queue_redraw()


func echo(at: Vector2, radius := 65.0, power := 1.0) -> void:
	echoes.append({ p = at, r = radius, t = 0.0, pw = power })
	queue_redraw()


func mark(get_point: Callable, secs := 3.0) -> void:
	marks.append({ at = get_point, t = 0.0, T = maxf(0.1, secs) })
	queue_redraw()


func busy() -> bool:
	return not (shells.is_empty() and blasts.is_empty() and runes.is_empty() and echoes.is_empty() and marks.is_empty())


func tick(dt: float) -> void:
	driven = true
	_step(dt)


func _process(dt: float) -> void:
	if not driven:
		_step(dt)


func _step(dt: float) -> void:
	if not busy():
		return
	_t += dt
	for s in shells:
		s.t += dt
		s.trail.append(_shell_pos(s))
		if s.trail.size() > 9:
			s.trail.pop_front()
	shells = shells.filter(func(s): return s.t < s.T)
	for b in blasts:
		b.t += dt
	blasts = blasts.filter(func(b): return b.t < BLAST)
	for r in runes:
		r.t += dt
	runes = runes.filter(func(r): return r.t < r.T)
	for e in echoes:
		e.t += dt
	echoes = echoes.filter(func(e): return e.t < ECHO)
	for m in marks:
		m.t += dt
	marks = marks.filter(func(m): return m.t < m.T and (m.at as Callable).is_valid())
	queue_redraw()


func _apex(s: Dictionary) -> float:
	return clampf((s.b - s.a).length() * float(s.lob), 50.0, 150.0)


func _shell_pos(s: Dictionary) -> Vector2:
	var u: float = clampf(s.t / s.T, 0.0, 1.0)
	return (s.a as Vector2).lerp(s.b, u) + Vector2(0, -_apex(s) * 4.0 * u * (1.0 - u))


## A small rune: a stem with a diamond / ticks (like the barrel glyphs).
func _glyph(p: Vector2, s: float, kind: int, col: Color, w: float, rot := 0.0) -> void:
	var up := Vector2.from_angle(-PI / 2 + rot)
	var side := Vector2(-up.y, up.x)
	draw_line(p - up * s, p + up * s, col, w, true)
	if kind == 0 or kind == 2:
		var c := p + up * s * 0.25
		var d := PackedVector2Array([c + up * s * 0.55, c + side * s * 0.4, c - up * s * 0.55, c - side * s * 0.4, c + up * s * 0.55])
		draw_polyline(d, col, w, true)
	if kind == 1:
		draw_line(p - up * s * 0.3, p - up * s * 0.3 + (side + up * 0.6) * s * 0.6, col, w, true)
		draw_line(p + up * s * 0.1, p + up * s * 0.1 - (side - up * 0.6) * s * 0.6, col, w, true)
	if kind == 2:
		draw_line(p - up * s * 0.7 - side * s * 0.45, p - up * s * 0.7 + side * s * 0.45, col, w, true)


func _draw() -> void:
	# ---- shells: ground shadow, a dark-magenta orb with a glowing rune, magenta trail
	for s in shells:
		var u: float = clampf(s.t / s.T, 0.0, 1.0)
		var pw: float = s.pw
		var p := _shell_pos(s)
		var gp: Vector2 = (s.g as Vector2).lerp(s.b, u)
		var hgt := 4.0 * u * (1.0 - u)
		_fill_ellipse(gp, 6.0 * pw * (1.0 - 0.45 * hgt), Color(0.05, 0.0, 0.08, 0.30 * (1.0 - 0.5 * hgt)))
		var tr: Array = s.trail
		for i in tr.size():
			var k := float(i + 1) / tr.size()
			draw_circle(tr[i], (1.5 + 2.6 * k) * pw, Color(MAG, 0.10 + 0.35 * k))
		var rr := 5.5 * pw
		draw_circle(p, rr * 1.5, Color(MAG, 0.25))
		draw_circle(p, rr, DEEP)
		draw_circle(p, rr * 0.8, Color(0.30, 0.05, 0.28))
		_glyph(p, rr * 0.6, 0, Color(PALE, 0.95), 1.4 * pw, float(s.spin) + s.t * 5.0)
	# ---- impact blast
	for b in blasts:
		var q: float = b.t / BLAST
		var r: float = b.r
		var pw: float = b.pw
		var p: Vector2 = b.p
		var e := 1.0 - pow(1.0 - minf(1.0, q / 0.6), 3.0)
		var fade := 1.0 - q
		if b.t < 0.09:
			var f: float = 1.0 - b.t / 0.09
			draw_circle(p, r * 0.3 * pw, Color(WHITE, 0.7 * f))
		_fill_ellipse(p, r * (0.3 + 0.7 * e), Color(MAG, 0.22 * fade))
		_ellipse(p, r * e, Color(PALE, 0.9 * fade), 2.6 * pw)
		_ellipse(p, r * e * 1.05, Color(DEEP, 0.5 * fade), 5.0 * pw)
		for c in b.sparks:
			var tt: float = b.t
			var k := minf(1.0, tt / 0.4)
			var cp: Vector2 = p + c.v * r * k + Vector2(0, -float(c.up) * 4.0 * minf(1.0, tt / 0.5) * (1.0 - minf(1.0, tt / 0.5)))
			draw_circle(cp, float(c.s) * pw * fade, Color(MAG.lightened(0.3), 0.9 * fade))
	# ---- rune circle on the ground: ring + inner ring + glyphs around it, brightening toward the echo
	for r in runes:
		var u: float = clampf(r.t / r.T, 0.0, 1.0)
		var p: Vector2 = r.p
		var R: float = r.r
		var a := 0.55 + 0.45 * u
		var pulse := 0.85 + 0.15 * sin(_t * (6.0 + 14.0 * u))
		_fill_ellipse(p, R, Color(MAG, 0.16 * a))
		_ellipse(p, R, Color(DEEP, 0.75 * a), 4.5)
		_ellipse(p, R, Color(MAG.lightened(0.2), a * pulse), 2.4)
		_ellipse(p, R * 0.62, Color(MAG, 0.8 * a), 1.6)
		var n := 8
		for i in n:
			var ang: float = r.rot + TAU * i / n + _t * 0.4
			var gp := p + Vector2(cos(ang), sin(ang) * K) * R * 0.81
			var lit := clampf((u * n - i) / 1.5 + 0.35, 0.0, 1.0)
			_glyph(gp, 5.0, i % 3, Color(PALE, (0.35 + 0.65 * lit) * a), 1.5, ang + PI / 2)
		# centre sigil
		_glyph(p, R * 0.28, 0, Color(PALE, 0.9 * a * pulse), 2.2)
	# ---- echo blast: a bright double ring snapping out, rune flash
	for e in echoes:
		var q: float = e.t / ECHO
		var p: Vector2 = e.p
		var R: float = e.r
		var pw: float = e.pw
		var fade := 1.0 - q
		var grow := 1.0 + 0.35 * (1.0 - pow(1.0 - q, 2.0))
		if e.t < 0.1:
			var f: float = 1.0 - e.t / 0.1
			_fill_ellipse(p, R * 0.8, Color(WHITE, 0.45 * f))
		_ellipse(p, R * grow, Color(PALE, 0.95 * fade), 3.2 * pw)
		_ellipse(p, R * grow * 1.12, Color(MAG, 0.6 * fade), 6.0 * pw)
		_ellipse(p, R * (0.6 + 0.9 * q), Color(TEAL.lightened(0.2), 0.5 * fade), 1.8 * pw)
	# ---- marks: a small floating glyph sigil above marked enemies
	for m in marks:
		var w = (m.at as Callable).call()
		if not (w is Vector2):
			continue
		var fade := clampf((m.T - m.t) / 0.4, 0.0, 1.0) * clampf(m.t / 0.1, 0.0, 1.0)
		var bob := sin(_t * 5.0) * 1.5
		var p: Vector2 = w + Vector2(0, -6.0 + bob)
		draw_circle(p, 8.0, Color(MAG, 0.25 * fade))
		_ellipse(p, 7.0, Color(MAG, 0.8 * fade), 1.4)
		_glyph(p, 4.5, 1, Color(PALE, fade), 1.5)


func _ellipse(c: Vector2, r: float, col: Color, w: float) -> void:
	var pts := PackedVector2Array()
	for i in 49:
		var a := TAU * i / 48
		pts.append(c + Vector2(cos(a) * r, sin(a) * r * K))
	draw_polyline(pts, col, w)


func _fill_ellipse(c: Vector2, r: float, col: Color) -> void:
	if r < 1.0:
		return
	var pts := PackedVector2Array()
	for i in 48:
		var a := TAU * i / 48
		pts.append(c + Vector2(cos(a) * r, sin(a) * r * K))
	draw_colored_polygon(pts, col)
