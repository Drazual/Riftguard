class_name FusionTorchFX
extends Node2D
## Fusion Torch (laser+plasma) board FX, drawn in 2D on the board's effects layer (board.top), board pixels. Pure
## visuals: the game owns the beam ticks, damage and the pool's zone (Game.torch_tick). One shared node holds every
## Fusion Torch's effects.
##   pop(at, radius, power)               a small plasma blast on the target: hot flash, a ring, molten droplets, smoke
##   flare(at, radius, power)             the overheat flare: white flash, a plasma pillar, a fireball, two shock rings,
##                                        a shower of molten droplets and embers
##   pool(at, radius, dur, power) -> int  the burning plasma pool it leaves: a molten puddle that bubbles and glows
##                                        for `dur` seconds, then cools (orange -> dark red) and fades
##   douse(id), busy(), tick(game_dt)     (after the first tick() it no longer runs on _process: game time drives it)
##   set_ground(layer)                    draw the pools on a layer under the units (Board.low), not over them
## Positions are board px. Ground shapes use the board's ground squash K (0.75).

const K := 0.75
const POP := 0.36
const FLARE := 0.85
const COOL := 0.45 # the pool's last seconds: it cools and fades
const DOUSE := 0.22
const HOT := Color(1.0, 0.96, 0.86) # white-hot
const YEL := Color(1.0, 0.82, 0.42)
const ORA := Color(1.0, 0.54, 0.24) # plasma burn #FF8A3D
const RED := Color(0.78, 0.16, 0.08)
const DARK := Color(0.32, 0.07, 0.05)
const MINT := Color(0.498, 0.878, 0.753) # Fusion Torch #7FE0C0
const SMOKE := Color(0.32, 0.28, 0.30)

var pops: Array = []
var flares: Array = []
var pools: Array = []
var bits: Array = [] # molten droplets, embers and smoke puffs
var _driven := false
var _next_id := 1
var _t := 0.0
var _rng := RandomNumberGenerator.new()
var _glow: Node2D # additive layer: flashes, rings, hot cores
var _ground: Node2D # the pools (on the ground layer once set_ground() is called)
var _ground_glow: Node2D


func _init() -> void:
	z_index = 5
	_rng.seed = 7311
	_glow = Node2D.new()
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_glow.material = add
	_glow.draw.connect(_draw_glow)
	add_child(_glow)
	_ground = Node2D.new()
	_ground.draw.connect(_draw_ground)
	add_child(_ground)
	_ground_glow = Node2D.new()
	var add2 := CanvasItemMaterial.new()
	add2.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_ground_glow.material = add2
	_ground_glow.draw.connect(_draw_ground_glow)
	_ground.add_child(_ground_glow)
	tree_exiting.connect(func():
		if is_instance_valid(_ground) and _ground.get_parent() != self:
			_ground.queue_free())


## The pools go on this layer (under everything standing); it is freed with this node.
func set_ground(layer: Node2D) -> void:
	if layer == null or _ground.get_parent() == layer:
		return
	_ground.get_parent().remove_child(_ground)
	layer.add_child(_ground)


func pop(at: Vector2, radius := 40.0, power := 1.0) -> void:
	pops.append({ p = at, r = radius, t = 0.0, pw = power, rot = _rng.randf() * TAU })
	for i in 6 + int(3 * power):
		_drop(at + Vector2(0, -6), radius * _rng.randf_range(1.6, 2.6), _rng.randf_range(0.25, 0.4), _rng.randf_range(1.4, 2.4) * power)
	bits.append({ k = "smoke", p = at + Vector2(0, -8), v = Vector2(_rng.randf_range(-8, 8), -26), t = 0.0, T = 0.55, s = radius * 0.32, g = 0.0 })


func flare(at: Vector2, radius := 90.0, power := 1.0) -> void:
	var lobes := []
	for i in 7:
		lobes.append({ ang = TAU * i / 7.0 + _rng.randf_range(-0.3, 0.3), d = _rng.randf_range(0.18, 0.34), s = _rng.randf_range(0.28, 0.42) })
	flares.append({ p = at, r = radius, t = 0.0, pw = power, lobes = lobes })
	for i in 16 + int(8 * power):
		_drop(at + Vector2(0, -10), radius * _rng.randf_range(1.6, 2.8), _rng.randf_range(0.35, 0.6), _rng.randf_range(1.8, 3.2) * power)
	for i in 10:
		var ang := -PI / 2 + _rng.randf_range(-0.7, 0.7)
		bits.append({ k = "ember", p = at + Vector2(_rng.randf_range(-0.3, 0.3) * radius, -10), v = Vector2(cos(ang), sin(ang)) * _rng.randf_range(60, 140),
			g = -20.0, t = 0.0, T = _rng.randf_range(0.6, 1.0), s = _rng.randf_range(1.2, 2.2) })
	for i in 3:
		bits.append({ k = "smoke", p = at + Vector2(_rng.randf_range(-0.3, 0.3) * radius, -14), v = Vector2(_rng.randf_range(-14, 14), -34), t = 0.0,
			T = 0.9, s = radius * _rng.randf_range(0.28, 0.38), g = 0.0 })


func pool(at: Vector2, radius := 50.0, dur := 2.5, power := 1.0) -> int:
	var rim := PackedFloat32Array()
	for i in 20:
		rim.append(_rng.randf_range(0.84, 1.06))
	var bub := []
	for i in 7:
		var a := _rng.randf() * TAU
		var d := sqrt(_rng.randf()) * 0.7
		bub.append({ o = Vector2(cos(a), sin(a) * K) * d, ph = _rng.randf(), per = _rng.randf_range(0.5, 0.9), s = _rng.randf_range(0.08, 0.14) })
	var id := _next_id
	_next_id += 1
	pools.append({ id = id, p = at, r = radius, t = 0.0, T = maxf(0.3, dur), pw = power, rim = rim, bub = bub, out = -1.0, ember = 0.0 })
	return id


## The pool goes out early (its zone was removed): a quick hiss of steam and it's gone.
func douse(id: int) -> void:
	for c in pools:
		if c.id == id and c.out < 0:
			c.out = 0.0
			bits.append({ k = "smoke", p = c.p + Vector2(0, -4), v = Vector2(0, -30), t = 0.0, T = 0.5, s = c.r * 0.4, g = 0.0, steam = true })


func busy() -> bool:
	return not (pops.is_empty() and flares.is_empty() and pools.is_empty() and bits.is_empty())


func tick(dt: float) -> void:
	_driven = true
	_step(dt)


func _process(dt: float) -> void:
	if not _driven:
		_step(dt)


func _drop(at: Vector2, sp: float, life: float, size: float) -> void:
	var ang := _rng.randf() * TAU
	bits.append({ k = "drop", p = at, v = Vector2(cos(ang), sin(ang) * K) * sp + Vector2(0, -sp * 0.55), g = 520.0, t = 0.0, T = life, s = size })


func _step(dt: float) -> void:
	if dt <= 0:
		return
	_t += dt
	for i in range(pops.size() - 1, -1, -1):
		pops[i].t += dt
		if pops[i].t >= POP:
			pops.remove_at(i)
	for i in range(flares.size() - 1, -1, -1):
		flares[i].t += dt
		if flares[i].t >= FLARE:
			flares.remove_at(i)
	for i in range(pools.size() - 1, -1, -1):
		var c: Dictionary = pools[i]
		c.t += dt
		if c.out >= 0:
			c.out += dt
			if c.out >= DOUSE:
				pools.remove_at(i)
			continue
		if c.t >= c.T:
			pools.remove_at(i)
			continue
		# a few embers rise off the molten surface
		c.ember += dt
		if c.ember > 0.16 and c.t < c.T - COOL:
			c.ember = 0.0
			var a2 := _rng.randf() * TAU
			bits.append({ k = "ember", p = c.p + Vector2(cos(a2), sin(a2) * K) * c.r * 0.6 * _rng.randf(), v = Vector2(_rng.randf_range(-10, 10), -_rng.randf_range(30, 55)),
				g = 0.0, t = 0.0, T = _rng.randf_range(0.4, 0.7), s = _rng.randf_range(1.0, 1.7) })
	for i in range(bits.size() - 1, -1, -1):
		var b: Dictionary = bits[i]
		b.t += dt
		if b.t >= b.T:
			bits.remove_at(i)
			continue
		b.v.y += b.g * dt
		b.p += b.v * dt
	queue_redraw()
	_glow.queue_redraw()
	_ground.queue_redraw()
	_ground_glow.queue_redraw()


func _draw_ground() -> void:
	for c in pools:
		_draw_pool(c)


func _draw_ground_glow() -> void:
	for c in pools:
		_draw_pool_glow(c)


func _draw() -> void:
	for b in bits:
		var u: float = b.t / b.T
		if b.k == "smoke":
			var col := Color(0.92, 0.93, 0.95) if b.get("steam", false) else SMOKE
			draw_circle(b.p, b.s * (0.6 + 0.8 * u), Color(col, 0.35 * (1.0 - u)))
		elif b.k == "drop":
			var col := YEL.lerp(RED, u)
			draw_circle(b.p, b.s * (1.0 - 0.4 * u), Color(col, 1.0 - u * u))


func _draw_glow() -> void:
	for f in pops:
		_draw_pop(f)
	for f in flares:
		_draw_flare(f)
	for b in bits:
		var u: float = b.t / b.T
		if b.k == "drop":
			_glow.draw_circle(b.p, b.s * 1.8, Color(ORA, 0.35 * (1.0 - u)))
		elif b.k == "ember":
			_glow.draw_circle(b.p, b.s, Color(YEL.lerp(ORA, u), 0.9 * (1.0 - u)))


func _draw_pop(f: Dictionary) -> void:
	var u: float = f.t / POP
	var r: float = f.r
	var pw: float = f.pw
	var p: Vector2 = f.p + Vector2(0, -6)
	# a hot flash that blooms and shrinks
	var fl := (1.0 - u) * (1.0 - u)
	_glow.draw_circle(p, r * (0.25 + 0.35 * _out(u)) * pw, Color(ORA, 0.55 * fl))
	_glow.draw_circle(p, r * (0.14 + 0.16 * _out(u)) * pw, Color(YEL, 0.8 * fl))
	_glow.draw_circle(p, r * 0.08 * pw * (1.0 - u), Color(HOT, 0.95 * fl))
	# the ground ring out to the pop's radius, and a thin mint ring (the recipe colour) just inside it
	_ellipse(_glow, f.p, r * (0.3 + 0.7 * _out(u)), Color(ORA, 0.75 * (1.0 - u)), 2.5 * pw)
	_ellipse(_glow, f.p, r * (0.2 + 0.6 * _out(u)), Color(MINT, 0.45 * (1.0 - u)), 1.2)


func _draw_flare(f: Dictionary) -> void:
	var u: float = f.t / FLARE
	var r: float = f.r
	var pw: float = f.pw
	var p: Vector2 = f.p
	# a white flash first
	if u < 0.12:
		var a := 1.0 - u / 0.12
		_glow.draw_circle(p + Vector2(0, -10), r * 0.7, Color(HOT, 0.55 * a))
	# the plasma pillar: a tall column of white-hot light that thins out
	var pu := clampf(u / 0.45, 0.0, 1.0)
	if pu < 1.0:
		var w := r * 0.26 * (1.0 - pu) * pw
		var h := r * (1.2 + 0.8 * _out(pu))
		_glow.draw_rect(Rect2(p.x - w, p.y - h, w * 2, h), Color(ORA, 0.30 * (1.0 - pu)))
		_glow.draw_rect(Rect2(p.x - w * 0.45, p.y - h * 1.05, w * 0.9, h * 1.05), Color(YEL, 0.45 * (1.0 - pu)))
		_glow.draw_rect(Rect2(p.x - w * 0.15, p.y - h * 1.1, w * 0.3, h * 1.1), Color(HOT, 0.7 * (1.0 - pu)))
	# the fireball: lobes swell and rise, white -> yellow -> orange -> red as it cools
	var fu := clampf(u / 0.75, 0.0, 1.0)
	var rise := Vector2(0, -r * (0.12 + 0.35 * _out(fu)))
	var col := HOT.lerp(YEL, clampf(fu * 3.0, 0.0, 1.0)).lerp(ORA, clampf(fu * 2.0 - 0.5, 0.0, 1.0)).lerp(RED, clampf(fu * 2.0 - 1.0, 0.0, 1.0))
	var a2 := (1.0 - fu) * (1.0 - fu * 0.5)
	_glow.draw_circle(p + rise, r * (0.25 + 0.3 * _out(fu)) * pw, Color(col, 0.55 * a2))
	for l in f.lobes:
		var d: float = l.d
		var o := Vector2(cos(l.ang), sin(l.ang) * K) * r * d * (0.5 + 0.8 * _out(fu))
		_glow.draw_circle(p + rise + o, r * float(l.s) * (0.4 + 0.6 * _out(fu)) * pw, Color(col, 0.35 * a2))
	_glow.draw_circle(p + rise, r * 0.12 * pw * (1.0 - fu), Color(HOT, 0.9 * (1.0 - fu)))
	# two shock rings on the ground out to the flare's radius
	var s1 := clampf(u / 0.35, 0.0, 1.0)
	var s2 := clampf((u - 0.08) / 0.45, 0.0, 1.0)
	if s1 < 1.0:
		_ellipse(_glow, p, r * _out(s1), Color(HOT, 0.85 * (1.0 - s1)), 4.0 * pw)
	if s2 > 0.0 and s2 < 1.0:
		_ellipse(_glow, p, r * (0.2 + 0.85 * _out(s2)), Color(ORA, 0.7 * (1.0 - s2)), 3.0 * pw)
		_ellipse(_glow, p, r * (0.1 + 0.75 * _out(s2)), Color(MINT, 0.35 * (1.0 - s2)), 1.5)


func _pool_shape(c: Dictionary, k: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var rim: PackedFloat32Array = c.rim
	var n := rim.size()
	var grow := _out(clampf(c.t / 0.18, 0.0, 1.0))
	for i in n:
		var a := TAU * i / n
		var w := rim[i] * (1.0 + 0.04 * sin(_t * 3.0 + i * 1.3))
		pts.append(c.p + Vector2(cos(a), sin(a) * K) * c.r * k * w * grow)
	return pts


func _pool_fade(c: Dictionary) -> Array:
	# [alpha, cool 0..1]
	var cool := clampf((c.t - (c.T - COOL)) / COOL, 0.0, 1.0)
	var a := 1.0 - cool * cool
	if c.out >= 0:
		a *= 1.0 - c.out / DOUSE
	return [a, cool]


func _draw_pool(c: Dictionary) -> void:
	var fa := _pool_fade(c)
	var a: float = fa[0]
	var cool: float = fa[1]
	# scorched rim, the molten body (orange -> dark red as it cools) and its brighter middle
	_ground.draw_colored_polygon(_pool_shape(c, 1.04), Color(DARK, 0.42 * a))
	_ground.draw_colored_polygon(_pool_shape(c, 0.9), Color(RED.lerp(DARK, cool), 0.5 * a))
	_ground.draw_colored_polygon(_pool_shape(c, 0.62), Color(ORA.lerp(RED, cool), 0.55 * a))


func _draw_pool_glow(c: Dictionary) -> void:
	var fa := _pool_fade(c)
	var a: float = fa[0] * (1.0 - 0.7 * float(fa[1]))
	var pulse := 0.85 + 0.15 * sin(_t * 7.0 + c.id)
	_ground_glow.draw_colored_polygon(_pool_shape(c, 0.42), Color(YEL, 0.32 * a * pulse))
	_ground_glow.draw_colored_polygon(_pool_shape(c, 0.2), Color(HOT, 0.25 * a * pulse))
	# bubbles swell and pop on the surface
	for b in c.bub:
		var ph := fmod(_t / float(b.per) + float(b.ph), 1.0)
		var q: Vector2 = c.p + (b.o as Vector2) * c.r
		var s: float = b.s * c.r
		if ph < 0.75:
			_ground_glow.draw_circle(q, s * (0.3 + 0.7 * ph / 0.75), Color(YEL, 0.5 * a))
		else:
			var v := (ph - 0.75) / 0.25
			_ellipse(_ground_glow, q, s * (1.0 + 1.2 * v), Color(HOT, 0.55 * a * (1.0 - v)), 1.2)
	# a hot rim where the plasma meets the ground
	_ellipse(_ground_glow, c.p, c.r * 0.92, Color(ORA, 0.45 * a), 2.0)


func _out(u: float) -> float:
	return 1.0 - pow(1.0 - clampf(u, 0.0, 1.0), 3.0)


func _ellipse(on: CanvasItem, c: Vector2, r: float, col: Color, w: float) -> void:
	if r <= 0.5 or col.a <= 0.01:
		return
	var pts := PackedVector2Array()
	for i in 33:
		var a := TAU * i / 32.0
		pts.append(c + Vector2(cos(a), sin(a) * K) * r)
	on.draw_polyline(pts, col, w, true)
