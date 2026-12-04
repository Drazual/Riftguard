class_name ArcLanceFX
extends Node2D
## Arc Lance (laser+tesla) board FX, drawn in 2D on the board's effects layer (board.top), board pixels. Pure visuals:
## the game owns the static meter, the discharge and its damage (Game.arc_lance_tick / arc_discharge). One shared node
## holds every Arc Lance's effects.
##   discharge(at, to, follow)  the static meter filled: a lightning bolt bursts UP from the target, and one jagged
##                              branch forks from the target to each enemy in `to` (exactly those enemies, already
##                              damaged by the game). No decorative bolts into empty space. `follow` = the locked
##                              target, so the burst stays on it as it walks; each branch follows its enemy too.
##   tick(game_dt)              (after the first tick() it no longer runs on _process: game time drives it)
## The glowing bolts and flashes are drawn on an additive child (_glow) from its own draw signal, because a node may
## only draw on itself inside _draw().
const K := 0.75 # board y squash (isometric ground)
const BLUE := Color(0.45, 0.72, 1.0)
const VIOLET := Color(0.66, 0.55, 1.0)
const WHITE := Color(0.94, 0.97, 1.0)
const LIFE := 0.5 # s the discharge crackles
const UP := 46.0 # px the burst bolt rises (straight up from the target; not a branch)
const BOARD_K := 0.75 # Board.K / Board.TOP: game coords -> board pixels
const BOARD_TOP := 40.0


static func _b(p: Vector2) -> Vector2:
	return Vector2(p.x, BOARD_TOP + p.y * BOARD_K)


## Chest height of an enemy on the board (same idea as Board.body_lift), so a branch ends on the body, not the ground.
static func _lift(e) -> float:
	if e != null and is_instance_valid(e) and e.get("r") != null:
		return e.r * 0.9 - 4.0
	return 12.0


static func _chest(p: Vector2, e = null) -> Vector2:
	return _b(p) - Vector2(0, _lift(e))

var bursts: Array = []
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


## `to` must be the same enemies the game just damaged (arc_branch_targets). One bolt each; no padding.
func discharge(at: Vector2, to: Array, follow = null) -> void:
	var br := []
	for o in to:
		if o == null or not is_instance_valid(o) or o.dead:
			continue
		br.append({ e = o, at = Vector2(o.x, o.y), seed = _rng.randf_range(0.0, 100.0) })
	bursts.append({ at = at, e = follow, t = 0.0, br = br, seed = _rng.randf_range(0.0, 100.0) })
	queue_redraw()
	_glow.queue_redraw()


func busy() -> bool:
	return not bursts.is_empty()


## The branches currently on screen: each {e, from, at} is a real enemy the bolt is tracking (game coords).
func branch_ends() -> Array:
	var out := []
	for b in bursts:
		for r in b.br:
			if r.e != null and is_instance_valid(r.e):
				out.append({ e = r.e, from = b.at, at = r.at })
	return out


func tick(dt: float) -> void:
	_driven = true
	_step(dt)


func _process(dt: float) -> void:
	if not _driven:
		_step(dt)


func _step(dt: float) -> void:
	for b in bursts:
		b.t += dt
		if b.e != null and is_instance_valid(b.e) and not b.e.dead:
			b.at = Vector2(b.e.x, b.e.y)
		for r in b.br:
			if r.e != null and is_instance_valid(r.e) and not r.e.dead:
				r.at = Vector2(r.e.x, r.e.y)
	bursts = bursts.filter(func(b): return b.t < LIFE)
	queue_redraw()
	_glow.queue_redraw()


## A jagged lightning polyline from a to b; `seed` picks the shape (change it to re-jitter).
func _bolt(a: Vector2, b: Vector2, seed: float, amp: float, n := 9) -> PackedVector2Array:
	var pts := PackedVector2Array()
	var d := b - a
	if d.length() < 0.001:
		pts.append(a)
		pts.append(b)
		return pts
	var side := Vector2(-d.y, d.x).normalized()
	for i in n + 1:
		var u := float(i) / n
		var off := 0.0
		if i > 0 and i < n:
			off = (sin(seed * 12.9898 + i * 78.233) * 43758.5453)
			off = (off - floor(off)) * 2.0 - 1.0
		pts.append(a + d * u + side * off * amp * sin(u * PI))
	return pts


func _bolt_col(ci: CanvasItem, pts: PackedVector2Array, a: float, w: float) -> void:
	if pts.size() < 2:
		return
	ci.draw_polyline(pts, Color(BLUE, 0.22 * a), w * 2.6, true)
	ci.draw_polyline(pts, Color(VIOLET, 0.45 * a), w * 1.6, true)
	ci.draw_polyline(pts, Color(WHITE, 0.95 * a), w, true)


## The normal-blend ground ring of static under the target.
func _draw() -> void:
	for b in bursts:
		var u := clampf(b.t / LIFE, 0.0, 1.0)
		var a := 1.0 - u * u
		draw_set_transform(_b(b.at) + Vector2(0, 4), 0.0, Vector2(1, K))
		draw_arc(Vector2.ZERO, 14.0 + 26.0 * u, 0, TAU, 32, Color(BLUE, 0.6 * a), 2.0)
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## The additive part: a bolt bursting straight up out of the target (the discharge itself), and one branch to each
## enemy the game just hit. No decorative side forks into empty space.
func _draw_glow() -> void:
	for b in bursts:
		var at: Vector2 = _chest(b.at, b.e)
		var u := clampf(b.t / LIFE, 0.0, 1.0)
		var a := 1.0 - u * u
		var fr := floorf(b.t * 24.0)
		# burst bolt straight up out of the locked target (this is the discharge, not a branch)
		var top: Vector2 = at - Vector2(0, UP * (0.5 + 0.5 * minf(1.0, b.t / 0.06)))
		_bolt_col(_glow, _bolt(at, top, b.seed + fr, 7.0), a, 1.8)
		_glow.draw_circle(at, 15.0 * (1.0 - 0.5 * u), Color(BLUE, 0.25 * a))
		_glow.draw_circle(at, 6.0 * (1.0 - 0.4 * u), Color(WHITE, 0.6 * a))
		# one branch from the target to each nearby enemy that took the branch damage; the tip follows it
		for r in b.br:
			if r.e == null or not is_instance_valid(r.e):
				continue
			var to: Vector2 = _chest(r.at, r.e)
			_bolt_col(_glow, _bolt(at, to, r.seed + fr, 9.0, 11), a, 1.7)
			_glow.draw_circle(to, 7.0 * (1.0 - u) + 3.0, Color(VIOLET, 0.35 * a))
			_glow.draw_circle(to, 3.0, Color(WHITE, 0.8 * a))
