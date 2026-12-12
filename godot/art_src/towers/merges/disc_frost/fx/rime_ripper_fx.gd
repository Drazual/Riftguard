class_name RimeRipperFX
extends Node2D
## Rime Ripper (disc+frost) board FX, drawn in 2D on the board's effects layer (board.top), board pixels, like Storm Saw's
## (StormSawFX). One shared node holds every Rime Ripper's effects. Pure visuals: the game owns the throw, the line, the
## cuts, the slow and the damage (Game.ripper_throw / move_ripper).
##
##   fx.set_saw_frames(frames, scale)            # once: the Razor Disc's own "shot" SpriteFrames (the sawblade projectile)
##   fx.charge(key, hub, rx, ry, c, away, time)  # every frame per tower: frost glints on the rim as the crystals grow
##   fx.saw(key, at, dir, back, power)           # every frame while a saw is out: the frozen saw sprite (frost-tinted,
##                                               #   with a cold halo) and the frost wake it drags
##   fx.throw(at, power)                         # the saw leaves the mount: a puff of frost
##   fx.cut(at, dir, back, power)                # a cut: ice shards burst off the enemy and a short frost trail is left on the line
##   fx.catch(at, power)                         # the saw is home: a frost ring on the mount
##   fx.tick(game_dt)                            # step in game time (else it runs on _process)
## Normal blend throughout (additive layers wash out on bright boards).

const K := 0.75 # Board.K: the ground's vertical squash
const ICE := Color(0.62, 0.93, 1.0)
const PALE := Color(0.88, 0.98, 1.0)
const WHITE := Color(1.0, 1.0, 1.0)
const DEEP := Color(0.20, 0.55, 0.85)
const TINT := Color(0.80, 0.97, 1.25) # the saw sprite's frost dressing (modulate)
const TRAIL_T := 0.9 # s a cut's frost trail lasts
const WAKE_N := 10 # wake points the flying saw drags

var driven := false
var frames: SpriteFrames = null
var frame_scale := 1.0
var saws := {} # key -> { sp: AnimatedSprite2D, p, dir, back, pw, wake: [], seen, spin }
var charges := {} # key -> { hub, rx, ry, c, away, time, seen }
var cuts: Array[Dictionary] = []
var trails: Array[Dictionary] = []
var puffs: Array[Dictionary] = []
var catches: Array[Dictionary] = []
var _t := 0.0
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_rng.randomize()


func set_saw_frames(f: SpriteFrames, s: float) -> void:
	frames = f
	frame_scale = s


func charge(key, hub: Vector2, rx: float, ry: float, c: float, away: bool, time := 0.0) -> void:
	charges[key] = { hub = hub, rx = maxf(4.0, rx), ry = maxf(3.0, ry), c = clampf(c, 0.0, 1.0), away = away, time = time, seen = _t }
	queue_redraw()


func clear(key) -> void:
	charges.erase(key)


func saw(key, at: Vector2, dir: Vector2, back: bool, power := 1.0) -> void:
	var s: Dictionary = saws.get(key, {})
	if s.is_empty():
		s = { sp = null, wake = [], spin = _rng.randf() * TAU }
		saws[key] = s
	if (s.sp == null or not is_instance_valid(s.sp)) and frames != null and frames.has_animation("shot"):
		var sp := AnimatedSprite2D.new()
		sp.sprite_frames = frames
		sp.animation = "shot"
		sp.centered = true
		sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		sp.modulate = TINT
		add_child(sp)
		s.sp = sp
	s.p = at
	s.dir = dir
	s.back = back
	s.pw = power
	s.seen = _t
	queue_redraw()


func throw(at: Vector2, power := 1.0) -> void:
	puffs.append({ p = at, t = 0.0, pw = power })
	queue_redraw()


func cut(at: Vector2, dir: Vector2, back: bool, power := 1.0) -> void:
	var sp := []
	for i in 10:
		var a: float = TAU * i / 10 + _rng.randf_range(-0.25, 0.25)
		sp.append({ v = Vector2(cos(a), sin(a) * K) * _rng.randf_range(0.7, 1.2), l = _rng.randf_range(8.0, 18.0) })
	cuts.append({ p = at, t = 0.0, pw = power, sp = sp, back = back })
	# the frost trail: a short icy streak along the saw's line through the enemy, with a few flecks
	var d := dir.normalized() if dir.length() > 0.01 else Vector2.RIGHT
	var fl := []
	for i in 7:
		fl.append({ o = d * _rng.randf_range(-26.0, 26.0) + Vector2(-d.y, d.x) * _rng.randf_range(-7.0, 7.0), r = _rng.randf_range(1.2, 2.6) })
	trails.append({ p = at, d = d, t = 0.0, fl = fl })
	queue_redraw()


func catch(at: Vector2, power := 1.0) -> void:
	catches.append({ p = at, t = 0.0, pw = power })
	queue_redraw()


func busy() -> bool:
	return not (saws.is_empty() and cuts.is_empty() and trails.is_empty() and puffs.is_empty() and catches.is_empty() and charges.is_empty())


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
			# the saw is home (or the tower is gone): drop the sprite
			if s.sp != null and is_instance_valid(s.sp):
				s.sp.queue_free()
			saws.erase(k)
			continue
		if not s.has("p"):
			continue
		s.spin += dt * 24.0
		var w: Array = s.wake
		w.push_front(s.p)
		if w.size() > WAKE_N:
			w.pop_back()
		var sp: AnimatedSprite2D = s.sp
		if sp != null and is_instance_valid(sp):
			sp.position = s.p
			sp.scale = Vector2.ONE * frame_scale
			var n := sp.sprite_frames.get_frame_count("shot")
			sp.frame = posmod(int(s.spin / TAU * n), n)
	for a in [cuts, trails, puffs, catches]:
		for h in a:
			h.t += dt
	cuts = cuts.filter(func(h): return h.t < 0.4)
	trails = trails.filter(func(h): return h.t < TRAIL_T)
	puffs = puffs.filter(func(h): return h.t < 0.35)
	catches = catches.filter(func(h): return h.t < 0.35)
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


func _draw() -> void:
	for tr in trails:
		_draw_trail(tr)
	for k in charges:
		_draw_charge(charges[k])
	for k in saws:
		if saws[k].has("p"):
			_draw_saw(saws[k])
	for c in cuts:
		_draw_cut(c)
	for p in puffs:
		_draw_puff(p)
	for c in catches:
		_draw_catch(c)


# ---- charge: frost glints wink on around the rim as the crystals grow (the crystals themselves are on the model) ------

func _draw_charge(ch: Dictionary) -> void:
	if ch.away or ch.c < 0.05:
		return
	var c: float = ch.c
	var hub: Vector2 = ch.hub
	var n := int(floor(12.0 * c))
	for i in n:
		var a: float = TAU * i / 12.0 + float(ch.time) * (1.57 + 10.0 * c * c)
		var p := hub + Vector2(cos(a) * ch.rx * 1.06, sin(a) * ch.ry * 1.06)
		var tw := 0.5 + 0.5 * sin(float(ch.time) * 9.0 + i * 1.7)
		var r := (1.2 + 2.2 * c) * (0.6 + 0.4 * tw)
		draw_line(p - Vector2(r * 2.0, 0), p + Vector2(r * 2.0, 0), Color(WHITE, 0.55 * tw), 1.0, true)
		draw_line(p - Vector2(0, r * 2.0), p + Vector2(0, r * 2.0), Color(WHITE, 0.55 * tw), 1.0, true)
		draw_circle(p, r, Color(PALE, 0.8))
	if c > 0.85:
		var g := (c - 0.85) / 0.15
		var ring := _ellipse(hub, ch.rx * 1.1, ch.ry * 1.1)
		ring.append(ring[0])
		draw_polyline(ring, Color(ICE, 0.7 * g), 1.6, true)


# ---- the flying saw: a cold halo under the sprite and the frost wake ---------------------------------------------------

func _draw_saw(s: Dictionary) -> void:
	var w: Array = s.wake
	for i in range(1, w.size()):
		var f := 1.0 - float(i) / w.size()
		draw_line(w[i - 1], w[i], Color(ICE, 0.45 * f), 9.0 * f + 1.0, true)
		draw_line(w[i - 1], w[i], Color(WHITE, 0.6 * f), 2.0 * f + 0.5, true)
	var R := 15.0 * clampf(float(s.pw), 0.8, 1.3)
	draw_colored_polygon(_ellipse(s.p, R * 1.5, R * 1.05), Color(ICE, 0.22))
	draw_colored_polygon(_ellipse(s.p, R * 1.15, R * 0.8), Color(PALE, 0.18))
	if s.sp == null or not is_instance_valid(s.sp):
		# no sprite (a board without the Razor Disc art): a plain icy toothed ellipse
		var pts := PackedVector2Array()
		for i in 28:
			var a: float = s.spin + TAU * i / 28
			var rr: float = R if i % 2 == 0 else R * 0.8
			pts.append(s.p + Vector2(cos(a) * rr, sin(a) * rr * 0.62))
		draw_colored_polygon(pts, Color(0.55, 0.75, 0.88))
		draw_circle(s.p, R * 0.2, WHITE)


# ---- a cut: ice shards and a frost streak ------------------------------------------------------------------------------

func _draw_cut(h: Dictionary) -> void:
	var u: float = h.t / 0.4
	var f: float = 1.0 - u
	var pw := clampf(float(h.pw), 0.7, 1.4)
	draw_circle(h.p, (8.0 + 18.0 * u) * pw * 0.7, Color(ICE, 0.25 * f))
	draw_circle(h.p, (5.0 * f + 1.5) * pw, Color(WHITE, 0.85 * f))
	for s in h.sp:
		var v: Vector2 = s.v
		var r0 := 3.0 + 18.0 * u
		var a: Vector2 = h.p + v * r0
		var b: Vector2 = h.p + v * (r0 + s.l * f * 0.8)
		# a shard: a thin pale diamond
		var nrm := Vector2(-v.y, v.x) * 1.6 * f
		draw_colored_polygon(PackedVector2Array([a, (a + b) * 0.5 + nrm, b, (a + b) * 0.5 - nrm]), Color(PALE, 0.95 * f))


func _draw_trail(tr: Dictionary) -> void:
	var u: float = tr.t / TRAIL_T
	var f := 1.0 - u
	var d: Vector2 = tr.d
	var a: Vector2 = tr.p - d * 30.0
	var b: Vector2 = tr.p + d * 30.0
	draw_line(a, b, Color(ICE, 0.35 * f), 10.0 * f + 2.0, true)
	draw_line(a, b, Color(PALE, 0.55 * f), 3.0 * f + 1.0, true)
	for fl in tr.fl:
		draw_circle(tr.p + fl.o + Vector2(0, -6.0 * u), fl.r * f + 0.5, Color(WHITE, 0.8 * f))


func _draw_puff(p: Dictionary) -> void:
	var u: float = p.t / 0.35
	var f := 1.0 - u
	draw_colored_polygon(_ellipse(p.p, 10.0 + 22.0 * u, (10.0 + 22.0 * u) * K), Color(PALE, 0.35 * f))


func _draw_catch(c: Dictionary) -> void:
	var u: float = c.t / 0.35
	var f := 1.0 - u
	var r: float = (8.0 + 24.0 * u) * float(c.pw)
	var ring := _ellipse(c.p, r, r * K)
	ring.append(ring[0])
	draw_polyline(ring, Color(ICE, 0.9 * f), 2.5 * f + 0.5, true)
	draw_polyline(ring, Color(WHITE, 0.6 * f), 1.0, true)
	draw_circle(c.p, 6.0 * f, Color(WHITE, 0.7 * f))
