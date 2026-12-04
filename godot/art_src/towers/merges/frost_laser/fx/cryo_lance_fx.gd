class_name CryoLanceFX
extends Node2D
## Cryo Lance (frost+laser) board FX, drawn in 2D on the board's effects layer (board.top), board pixels. Pure visuals:
## the game owns the chill, the freeze, the bonus damage and the jump (Game.cryo_lance_tick). One shared node holds
## every Cryo Lance's effects.
##   freeze(at, froze, dur, boss)   the enemy freezes solid: ice spikes shoot up round it and an ice shell closes over
##                                 it, then the shell stays while it is frozen (dur) and cracks apart
##   jump(from, to)                the beam jumps: a bright icy flash at the old target and frost sparkles along the hop
##   tick(game_dt)                 (after the first tick() it no longer runs on _process: game time drives it)
const K := 0.75
const ICE := Color(0.62, 0.88, 1.0)
const DEEP := Color(0.30, 0.62, 0.95)
const WHITE := Color(0.93, 0.98, 1.0)
const CLOSE := 0.18 # s for the shell to close

var freezes: Array = []
var jumps: Array = []
var _driven := false
var _rng := RandomNumberGenerator.new()
var _glow: Node2D


func _init() -> void:
	_glow = Node2D.new()
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = add
	_glow.draw.connect(_draw_glow)
	add_child(_glow)


func freeze(at: Vector2, froze: bool, dur: float, boss: bool) -> void:
	var spikes := []
	var n := 7 if not boss else 9
	for i in n:
		var a := TAU * (i + _rng.randf_range(-0.2, 0.2)) / n
		spikes.append({ a = a, h = _rng.randf_range(10.0, 17.0) * (1.3 if boss else 1.0), w = _rng.randf_range(3.5, 6.0) })
	freezes.append({ at = at, t = 0.0, froze = froze, dur = maxf(dur, 0.35), boss = boss, spikes = spikes })
	queue_redraw()


func jump(from: Vector2, to: Vector2) -> void:
	var bits := []
	for i in 9:
		bits.append({ u = _rng.randf(), o = _rng.randf_range(-7.0, 7.0), s = _rng.randf_range(1.5, 3.0) })
	jumps.append({ from = from, to = to, t = 0.0, bits = bits })
	queue_redraw()


func busy() -> bool:
	return not freezes.is_empty() or not jumps.is_empty()


func tick(dt: float) -> void:
	_driven = true
	_step(dt)


func _process(dt: float) -> void:
	if not _driven:
		_step(dt)


func _step(dt: float) -> void:
	for f in freezes:
		f.t += dt
	freezes = freezes.filter(func(f): return f.t < f.dur + 0.3)
	for j in jumps:
		j.t += dt
	jumps = jumps.filter(func(j): return j.t < 0.35)
	queue_redraw()
	_glow.queue_redraw()


func _spike(ci: CanvasItem, base: Vector2, a: float, h: float, w: float, k: float, alpha: float) -> void:
	var dir := Vector2(cos(a), sin(a) * K)
	var side := Vector2(-dir.y, dir.x).normalized()
	var tip := base + dir * h * k
	var pts := PackedVector2Array([base - side * w * 0.5, tip, base + side * w * 0.5])
	ci.draw_colored_polygon(pts, Color(ICE, 0.75 * alpha))
	ci.draw_line(base, tip, Color(WHITE, 0.8 * alpha), 1.0)


func _draw() -> void:
	for f in freezes:
		var at: Vector2 = f.at
		var k := clampf(f.t / CLOSE, 0.0, 1.0)
		k = 1.0 - pow(1.0 - k, 3.0)
		var fade := 1.0 - clampf((f.t - f.dur) / 0.3, 0.0, 1.0)
		var a := fade * (1.0 if f.froze else 0.45)
		var r := 15.0 if not f.boss else 24.0
		# ground frost ring
		draw_set_transform(at + Vector2(0, 6), 0.0, Vector2(1, K))
		draw_circle(Vector2.ZERO, r * (0.6 + 0.4 * k), Color(ICE, 0.18 * a))
		draw_arc(Vector2.ZERO, r * (0.6 + 0.4 * k), 0, TAU, 32, Color(WHITE, 0.5 * a), 1.5)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		for s in f.spikes:
			var base := at + Vector2(cos(s.a), sin(s.a) * K) * r * 0.8 + Vector2(0, 6)
			_spike(self, base, s.a - PI / 2 if sin(s.a) < 0 else s.a + PI / 2, s.h, s.w, k, a)
		if f.froze:
			# the ice shell over the enemy: a clear faceted ice-blue crystal (the enemy stays visible inside), with a
			# bright rim and a few facet lines
			var c := at - Vector2(0, 14)
			var rr := r * 0.95 * (0.7 + 0.3 * k)
			var pts := PackedVector2Array()
			var n := 8
			for i in n:
				var an := TAU * i / n - PI / 2 + 0.2
				pts.append(c + Vector2(cos(an) * rr, sin(an) * rr * 1.22))
			draw_colored_polygon(pts, Color(DEEP, 0.16 * a))
			var loop := pts.duplicate(); loop.append(pts[0])
			draw_polyline(loop, Color(WHITE, 0.85 * a), 1.5)
			for i in range(0, n, 2):
				draw_line(c + (pts[i] - c) * 0.35, pts[i], Color(WHITE, 0.35 * a), 1.0)
			if f.t > f.dur: # cracking apart
				var u := clampf((f.t - f.dur) / 0.3, 0.0, 1.0)
				for i in 5:
					var an := TAU * i / 5 + 0.4
					var p0 := c + Vector2(cos(an), sin(an)) * r * 0.2
					var p1 := c + Vector2(cos(an + 0.3), sin(an + 0.3)) * r * (0.5 + 0.6 * u)
					draw_line(p0, p1, Color(WHITE, 0.8 * (1 - u)), 1.0)


func _draw_glow() -> void:
	for f in freezes:
		if f.t < 0.25:
			var u: float = f.t / 0.25
			_glow.draw_circle(f.at - Vector2(0, 12), (6.0 + 14.0 * u), Color(ICE, 0.45 * (1 - u)))
	for j in jumps:
		var u: float = clampf(j.t / 0.35, 0.0, 1.0)
		_glow.draw_circle(j.from - Vector2(0, 12), 8.0 + 14.0 * (1 - u), Color(ICE, 0.6 * (1 - u)))
		_glow.draw_circle(j.to - Vector2(0, 12), 6.0 + 10.0 * u, Color(WHITE, 0.5 * (1 - u)))
		var d: Vector2 = j.to - j.from
		var n := Vector2(-d.y, d.x).normalized()
		for b in j.bits:
			var p: Vector2 = j.from.lerp(j.to, b.u) + n * b.o - Vector2(0, 12)
			var tw := sin(PI * clampf(u * 1.3 - b.u * 0.3, 0.0, 1.0))
			_glow.draw_circle(p, b.s * tw, Color(WHITE, 0.8 * tw))
