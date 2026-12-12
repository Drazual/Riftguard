class_name PrismCutterFX
extends Node2D
## Prism Cutter (disc+laser) board FX, drawn in 2D on the board's effects layer (board.top), board pixels, like Rime
## Ripper's (RimeRipperFX). One shared node holds every Prism Cutter's effects. Pure visuals: the game owns the saws,
## their homing, cuts, ramp, size and lifetimes (Game.cutter_launch / move_cutter).
##
##   fx.charge(key, hub, ra, rb, c, full, time)       # every frame per tower: the laser saw charging in the middle of the
##                                                    #   open between the yoke's arms (ra, rb: its right and front rim
##                                                    #   radii on screen; it is on the model too, this makes it read at
##                                                    #   board scale), laser glints
##   fx.saw(key, at, size, ramp, on, after, left, pw) # every frame per saw out: the saw of laser light (the Sawblade's own
##                                                    #   tooth outline, lying level, drawn as light: hot rim, white-hot
##                                                    #   teeth edge, bright core) growing and brightening with its ramp,
##                                                    #   its spectrum halo, its light trail; after its first target a
##                                                    #   fading life ring
##   fx.launch(at, power)                             # a saw leaves the tower: a light flash with a spectrum ring
##   fx.cut(at, ramp, size, power)                    # a cut: sparks off the enemy (more, whiter as the ramp builds)
##   fx.retarget(at)                                  # a saw picks a new enemy: a small blink
##   fx.fade(at, size, power)                         # a spent saw: it breaks into light
##   fx.tick(game_dt)                                 # step in game time (else it runs on _process)
## Normal blend throughout (additive layers wash out on bright boards).

const K := 0.75 # Board.K: the ground's vertical squash
const R0 := 24.0 # px: the laser saw's radius at size 1 (it grows to x1.5 with the ramp)
const PINK := Color(1.0, 0.62, 0.8) # the recipe colour
const CYAN := Color(0.56, 0.96, 1.0) # a cool counter-light (the life ring, the retarget blink)
const WHITE := Color(1.0, 1.0, 1.0)
const HOT := Color(1.0, 0.25, 0.71) # the laser saw's light (the model's LaserSaw)
const CORE := Color(1.0, 0.78, 0.93)
const DEEP := Color(0.78, 0.05, 0.48)
# one tooth of the real Sawblade disc (its median tooth: 24 radii of 1, from the hook round to the next; 17 teeth a turn),
# measured off the Sawblade model's silhouette (merges/disc_laser/scripts/saw_tooth.py) - the model's LaserSaw uses it too
const TOOTH := [0.996, 0.996, 1.000, 0.996, 0.995, 0.988, 0.981, 0.974, 0.982, 0.973, 0.959, 0.955, 0.942, 0.932, 0.921, 0.910, 0.899, 0.886, 0.873, 0.863, 0.860, 0.889, 0.983, 0.997]
const TEETH := 17
const TRAIL_N := 9

var driven := false
var saws := {} # key -> { p, size, ramp, on, after, left, pw, trail: [], seen, spin }
var charges := {} # key -> { hub, ra, rb, rx, ry, c, full, time, seen }
var cuts: Array[Dictionary] = []
var flashes: Array[Dictionary] = []
var blinks: Array[Dictionary] = []
var bursts: Array[Dictionary] = []
var _t := 0.0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


func charge(key, hub: Vector2, ra: Vector2, rb: Vector2, c: float, full: bool, time := 0.0) -> void:
	var rx := maxf(4.0, maxf(absf(ra.x), absf(rb.x)))
	charges[key] = { hub = hub, ra = ra, rb = rb, rx = rx, ry = maxf(2.0, maxf(absf(ra.y), absf(rb.y))), c = clampf(c, 0.0, 1.0), full = full, time = time, seen = _t }
	queue_redraw()


func clear(key) -> void:
	charges.erase(key)


func saw(key, at: Vector2, size: float, ramp: float, on: bool, after: bool, left: float, power := 1.0) -> void:
	var s: Dictionary = saws.get(key, {})
	if s.is_empty():
		s = { trail = [], spin = _rng.randf() * TAU }
		saws[key] = s
	s.p = at
	s.size = size
	s.ramp = clampf(ramp, 0.0, 1.0)
	s.on = on
	s.after = after
	s.left = left
	s.pw = power
	s.seen = _t
	queue_redraw()


func launch(at: Vector2, power := 1.0) -> void:
	flashes.append({ p = at, t = 0.0, pw = power })
	queue_redraw()


func cut(at: Vector2, ramp: float, size := 1.0, power := 1.0) -> void:
	var sp := []
	var n := 6 + int(round(6.0 * clampf(ramp, 0.0, 1.0)))
	for i in n:
		var a: float = TAU * i / n + _rng.randf_range(-0.3, 0.3)
		sp.append({ v = Vector2(cos(a), sin(a) * K) * _rng.randf_range(0.7, 1.2), l = _rng.randf_range(6.0, 14.0), h = _rng.randf() })
	cuts.append({ p = at, t = 0.0, pw = power, sp = sp, ramp = clampf(ramp, 0.0, 1.0), size = size })
	queue_redraw()


func retarget(at: Vector2) -> void:
	blinks.append({ p = at, t = 0.0 })
	queue_redraw()


func fade(at: Vector2, size := 1.0, power := 1.0) -> void:
	var sh := []
	for i in 12:
		var a: float = TAU * i / 12 + _rng.randf_range(-0.2, 0.2)
		sh.append({ v = Vector2(cos(a), sin(a) * K), h = float(i) / 12.0 })
	bursts.append({ p = at, t = 0.0, size = size, pw = power, sh = sh })
	queue_redraw()


func busy() -> bool:
	return not (saws.is_empty() and cuts.is_empty() and flashes.is_empty() and blinks.is_empty() and bursts.is_empty() and charges.is_empty())


func tick(dt: float) -> void:
	driven = true
	_step(dt)


func _process(dt: float) -> void:
	if not driven:
		_step(dt)


func _step(dt: float) -> void:
	_t += dt
	for k in saws.keys():
		var s: Dictionary = saws[k]
		if _t - float(s.get("seen", -1.0)) > 0.05 and s.has("p"):
			# the saw is spent (or the tower is gone)
			saws.erase(k)
			continue
		if not s.has("p"):
			continue
		s.spin += dt * (20.0 + 14.0 * float(s.ramp))
		var w: Array = s.trail
		w.push_front(s.p)
		if w.size() > TRAIL_N:
			w.pop_back()
	for a in [cuts, flashes, blinks, bursts]:
		for h in a:
			h.t += dt
	cuts = cuts.filter(func(h): return h.t < 0.35)
	flashes = flashes.filter(func(h): return h.t < 0.4)
	blinks = blinks.filter(func(h): return h.t < 0.3)
	bursts = bursts.filter(func(h): return h.t < 0.45)
	for k in charges.keys():
		if _t - charges[k].seen > 0.25:
			charges.erase(k)
	queue_redraw()


func _ellipse(c: Vector2, rx: float, ry: float, n := 28) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var a: float = TAU * i / n
		pts.append(c + Vector2(cos(a) * rx, sin(a) * ry))
	return pts


func _hue(h: float, a: float) -> Color:
	var c := Color.from_hsv(fposmod(h, 1.0), 0.55, 1.0)
	c.a = a
	return c


func _draw() -> void:
	for k in charges:
		_draw_charge(charges[k])
	for k in saws:
		if saws[k].has("p"):
			_draw_saw_under(saws[k])
			_draw_saw(saws[k])
	for c in cuts:
		_draw_cut(c)
	for f in flashes:
		_draw_flash(f)
	for b in blinks:
		_draw_blink(b)
	for b in bursts:
		_draw_burst(b)


# ---- charge: glints gather round the laser saw between the arms (its spin, growth and glow are on the model) --------

func _draw_charge(ch: Dictionary) -> void:
	var c: float = 0.0 if ch.full else ch.c
	var hub: Vector2 = ch.hub
	var e := c * c * (3.0 - 2.0 * c)
	# the laser saw forming between the yoke's arms (the model's LaserSaw, PrismCutterCharge: it grows from a spark and
	# spins up), drawn over it so it reads at board scale; while full (every saw out) just a dim spark
	var k := lerpf(0.12, 1.0, e)
	var ra: Vector2 = ch.ra * k
	var rb: Vector2 = ch.rb * k
	var ang: float = -float(ch.time) * (1.57 + 14.4 * e * e) * 0.5
	if maxf(ra.length(), rb.length()) > 2.5:
		var body := _saw_on(hub, ra, rb, ang)
		draw_colored_polygon(body, Color(HOT, 0.25 + 0.65 * e))
		draw_colored_polygon(_saw_on(hub, ra * 0.4, rb * 0.4, 0.0, 0.0), Color(CORE, 0.3 + 0.6 * e))
		body.append(body[0])
		draw_polyline(body, Color(WHITE, 0.3 + 0.6 * e), 0.8 + 0.6 * e, true)
	else:
		draw_circle(hub, 1.6, Color(HOT, 0.6))
	if ch.full or c < 0.05:
		return
	var n := int(floor(10.0 * c))
	for i in n:
		var a: float = TAU * i / 10.0 + float(ch.time) * (1.8 + 12.0 * c * c)
		var p: Vector2 = hub + (ch.ra * cos(a) + ch.rb * sin(a)) * 1.25
		var tw := 0.5 + 0.5 * sin(float(ch.time) * 10.0 + i * 1.9)
		draw_circle(p, (1.0 + 2.0 * c) * (0.6 + 0.4 * tw), _hue(float(i) / 10.0 + float(ch.time) * 0.2, 0.85))
	if c > 0.85:
		var g := (c - 0.85) / 0.15
		var ring := _saw_on(hub, ch.ra * 1.3, ch.rb * 1.3, 0.0, 0.0)
		ring.append(ring[0])
		draw_polyline(ring, Color(WHITE, 0.6 * g), 1.4, true)


# ---- the saw: its light trail, a spectrum halo under it (brighter as the ramp builds), the after-life ring --------------

func _draw_saw_under(s: Dictionary) -> void:
	var w: Array = s.trail
	var r: float = s.ramp
	for i in range(1, w.size()):
		var f := 1.0 - float(i) / w.size()
		draw_line(w[i - 1], w[i], Color(PINK, 0.35 * f), (8.0 + 6.0 * r) * f + 1.0, true)
		draw_line(w[i - 1], w[i], Color(WHITE, 0.5 * f), 2.0 * f + 0.5, true)
	var R := R0 * float(s.size)
	draw_colored_polygon(_ellipse(s.p, R * 1.18, R * 0.95), Color(PINK, 0.12 + 0.16 * r))
	# the spectrum ring: six hue arcs turning with the saw
	for i in 6:
		var a0: float = s.spin * 0.25 + TAU * i / 6.0
		var pts := PackedVector2Array()
		for j in 7:
			var a: float = a0 + TAU / 6.0 * j / 6.0
			pts.append(s.p + Vector2(cos(a) * R * 1.12, sin(a) * R * 0.9))
		draw_polyline(pts, _hue(float(i) / 6.0, 0.35 + 0.45 * r), 1.5 + 1.5 * r, true)
	if s.on:
		draw_circle(s.p, R * 0.28, Color(WHITE, 0.25 + 0.3 * r))
	if s.after:
		# after its first target: a thin ring shows the life left (CUTTER_AFTER_LIFE)
		var left := clampf(float(s.left) / 8.0, 0.0, 1.0)
		var pts2 := PackedVector2Array()
		var n := maxi(2, int(32 * left))
		for j in n + 1:
			var a: float = -PI * 0.5 + TAU * left * j / n
			pts2.append(s.p + Vector2(cos(a) * R * 1.32, sin(a) * R * 1.05))
		draw_polyline(pts2, Color(CYAN, 0.75), 1.6, true)


# the laser saw itself: the Sawblade's tooth outline, lying level (squashed by K like the ground), as light
func _saw_outline(c: Vector2, r: float, spin: float, k := 1.0) -> PackedVector2Array:
	return _saw_on(c, Vector2(r, 0.0), Vector2(0.0, r * K), spin, k)


## The saw outline on a level circle drawn with conjugate radii ra, rb (a circle seen in perspective-free 3/4 view).
func _saw_on(c: Vector2, ra: Vector2, rb: Vector2, spin: float, k := 1.0) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var n: int = TOOTH.size()
	for i in TEETH * n:
		var a: float = spin + TAU * i / (TEETH * n)
		var rr: float = lerpf(1.0, float(TOOTH[i % n]), k)
		pts.append(c + (ra * cos(a) + rb * sin(a)) * rr)
	return pts


func _draw_saw(s: Dictionary) -> void:
	var r: float = s.ramp
	var R := R0 * float(s.size)
	var a := 1.0
	if s.after and float(s.left) < 1.5:
		a = 0.45 + 0.55 * clampf(float(s.left) / 1.5, 0.0, 1.0) # it thins out as its last seconds run down
	var spin: float = -s.spin
	var body := _saw_outline(s.p, R, spin)
	var rim := body.duplicate()
	rim.append(rim[0])
	draw_polyline(rim, Color(DEEP, 0.7 * a), 3.0 + 1.5 * r, true) # a deep magenta edge so it reads on bright boards
	draw_colored_polygon(body, Color(HOT.lerp(CORE, 0.2 * r), 0.9 * a))
	draw_colored_polygon(_saw_outline(s.p, R * 0.78, spin, 0.6), Color(HOT.lerp(CORE, 0.45 + 0.35 * r), (0.5 + 0.3 * r) * a))
	draw_colored_polygon(_ellipse(s.p, R * 0.34, R * 0.34 * K, 20), Color(HOT, 0.75 * a)) # the hub: a ring of light
	draw_colored_polygon(_ellipse(s.p, R * 0.18, R * 0.18 * K, 16), Color(WHITE, (0.55 + 0.35 * r) * a))
	body.append(body[0])
	draw_polyline(body, Color(WHITE, (0.7 + 0.3 * r) * a), 1.0 + 1.2 * r, true) # the white-hot teeth edge


# ---- a cut: sparks ------------------------------------------------------------------------------------------------

func _draw_cut(h: Dictionary) -> void:
	var u: float = h.t / 0.35
	var f: float = 1.0 - u
	var pw := clampf(float(h.pw), 0.7, 1.4) * (0.8 + 0.4 * float(h.size))
	draw_circle(h.p, (6.0 + 14.0 * u) * pw * 0.7, Color(PINK, (0.18 + 0.2 * float(h.ramp)) * f))
	draw_circle(h.p, (4.0 * f + 1.2) * pw, Color(WHITE, 0.85 * f))
	for s in h.sp:
		var v: Vector2 = s.v
		var r0 := 3.0 + 16.0 * u
		var a: Vector2 = h.p + v * r0
		var b: Vector2 = h.p + v * (r0 + s.l * f)
		var col := _hue(float(s.h), 0.95 * f).lerp(Color(WHITE, 0.95 * f), 0.6 * float(h.ramp))
		draw_line(a, b, col, 1.6 + float(h.ramp), true)


func _draw_flash(p: Dictionary) -> void:
	var u: float = p.t / 0.4
	var f := 1.0 - u
	draw_circle(p.p, (6.0 + 8.0 * u) * f + 2.0, Color(WHITE, 0.8 * f))
	for i in 6:
		var a0: float = TAU * i / 6.0 + u
		var pts := PackedVector2Array()
		var r := 10.0 + 26.0 * u
		for j in 7:
			var a: float = a0 + TAU / 6.0 * j / 6.0
			pts.append(p.p + Vector2(cos(a) * r, sin(a) * r * K))
		draw_polyline(pts, _hue(float(i) / 6.0, 0.8 * f), 2.0 * f + 0.5, true)


func _draw_blink(b: Dictionary) -> void:
	var u: float = b.t / 0.3
	var f := 1.0 - u
	var ring := _ellipse(b.p, 8.0 + 16.0 * u, (8.0 + 16.0 * u) * K)
	ring.append(ring[0])
	draw_polyline(ring, Color(CYAN, 0.8 * f), 1.6, true)


func _draw_burst(b: Dictionary) -> void:
	var u: float = b.t / 0.45
	var f := 1.0 - u
	var R := R0 * float(b.size)
	draw_circle(b.p, R * (0.6 + 0.6 * u), Color(PINK, 0.25 * f))
	for s in b.sh:
		var v: Vector2 = s.v
		var a: Vector2 = b.p + v * R * (0.4 + 1.2 * u)
		var e: Vector2 = b.p + v * R * (0.7 + 1.6 * u)
		draw_line(a, e, _hue(float(s.h), 0.9 * f), 2.0 * f + 0.6, true)
