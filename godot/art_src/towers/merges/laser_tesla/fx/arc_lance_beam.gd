class_name ArcLanceBeam
extends Node2D
## Arc Lance's held electric beam (the same API as PrismLanceBeam; Board._sync_lance drives it), drawn on the board in
## 2D from the model's Muzzle (Board.merge_muzzle) to the target. A crackling lightning bolt: a jagged white-blue core
## that re-jitters many times a second, a violet-blue glow around it and small sparks jumping off it.
## The beam grows with the locked target's static meter (`heat` = stacks / ramp_max): thin and dim at 0, steadily
## thicker, brighter and more restless as it fills, peaking just before a discharge, then snapping back thin when the
## meter resets. WIDTH_HOT is SUGGESTED (~2.5–3× at full). Pure visuals: the game owns targets, the meter, discharges
## and damage.
##
##   var b := ARC_BEAM.instantiate()   # res://art_src/towers/merges/laser_tesla/fx/arc_lance_beam.tscn
##   board.top.add_child(b)
##   b.start(muzzle, target)
##   every frame: b.set_ends(muzzle, target); b.heat = t.stacks / t.ramp_max; b.tick(game_dt)
##   b.stop()

signal faded

const SHADER := preload("res://art_src/towers/merges/laser_tesla/fx/arc_lance_beam.gdshader")
const WIDTH_HOT := 2.7 # SUGGESTED: width at full static, as a multiple of the cold beam
const QUAD_WIDE := 4.0
const GROW := 0.09 # s for the front to reach the target
const FADE := 0.12 # s to fade out after stop()

@export_range(0.0, 1.0) var heat := 0.0
@export var width_px := 7.0 # the core's glow width at static 0; the quad is QUAD_WIDE times wider for the bolt's jitter
var from := Vector2.ZERO
var to := Vector2(100, 0)
var on := false
## Stepped by the game (tick) instead of the engine's clock, so it pauses and speeds up with the game.
var driven := false

var _t := 0.0
var _grow := 0.0
var _fade := 0.0
var _free_after := false
var _mesh: MeshInstance2D
var _mat: ShaderMaterial
var _caps: Node2D
var _rng := RandomNumberGenerator.new()


func _init() -> void:
	_mesh = MeshInstance2D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	_mesh.mesh = q
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mesh.material = _mat
	add_child(_mesh)
	_caps = Node2D.new()
	var add := CanvasItemMaterial.new()
	add.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	_caps.material = add
	_caps.draw.connect(_draw_caps)
	add_child(_caps)
	visible = false


func start(a: Vector2, b: Vector2) -> void:
	from = a
	to = b
	on = true
	_grow = 0.0
	_fade = 1.0
	visible = true
	_apply()


## A new target while the beam is on: the front runs out again (the heat is the game's to reset).
func retarget(b: Vector2) -> void:
	to = b
	_grow = 0.0


func set_ends(a: Vector2, b: Vector2) -> void:
	from = a
	to = b


func stop(free_after := false) -> void:
	on = false
	_free_after = free_after


func tick(dt: float) -> void:
	driven = true
	_step(dt)


func _process(dt: float) -> void:
	if not driven:
		_step(dt)


func _step(dt: float) -> void:
	if not visible:
		return
	_t += dt
	if on:
		_grow = minf(1.0, _grow + dt / GROW)
	else:
		_fade -= dt / FADE
		if _fade <= 0.0:
			_fade = 0.0
			visible = false
			faded.emit()
			if _free_after:
				queue_free()
			return
	_apply()


## The beam's colour at a static level (electric blue -> violet-blue -> white-blue when full), for matching effects.
static func heat_color(h: float) -> Color:
	var low := Color(0.45, 0.75, 1.0)
	var mid := Color(0.62, 0.58, 1.0)
	var full := Color(0.88, 0.92, 1.0)
	return low.lerp(mid, h * 2.0) if h < 0.5 else mid.lerp(full, h * 2.0 - 1.0)


## The beam's current visual width in board pixels (grows with heat; used by the in-game test).
func visual_width() -> float:
	return _width()


func _width() -> float:
	return width_px * (1.0 + (WIDTH_HOT - 1.0) * clampf(heat, 0.0, 1.0))


func _apply() -> void:
	var d := to - from
	var full := d.length()
	var l := maxf(0.5, full * _grow)
	var dir := d / full if full > 0.001 else Vector2.RIGHT
	_mesh.position = from + dir * l * 0.5
	_mesh.rotation = dir.angle()
	_mesh.scale = Vector2(l, _width() * QUAD_WIDE)
	_mat.set_shader_parameter("heat", clampf(heat, 0.0, 1.0))
	_mat.set_shader_parameter("t", _t)
	_mat.set_shader_parameter("length_px", l)
	_mat.set_shader_parameter("fade", _fade)
	_caps.queue_redraw()


func _draw_caps() -> void:
	var h := clampf(heat, 0.0, 1.0)
	var c := heat_color(h)
	var fl := 1.0 + (0.12 + 0.28 * h) * sin(_t * 61.0)
	var a := _fade
	# the muzzle: a small electric glow that swells with the static
	var r0 := (2.0 + 5.0 * h) * fl
	_caps.draw_circle(from, r0 * 1.5, Color(c, (0.12 + 0.16 * h) * a))
	_caps.draw_circle(from, r0, Color(c.lerp(Color.WHITE, 0.25 + 0.35 * h), (0.4 + 0.25 * h) * a))
	_caps.draw_circle(from, r0 * 0.4, Color(0.95, 0.97, 1.0, (0.55 + 0.35 * h) * a))
	if _grow < 1.0:
		return
	# the impact: crackling static on the target, small arcs flicking out, more of them as the meter fills
	var r1 := (3.0 + 7.0 * h) * fl
	_caps.draw_circle(to, r1 * 1.6, Color(c, (0.12 + 0.14 * h) * a))
	_caps.draw_circle(to, r1, Color(c, (0.28 + 0.22 * h) * a))
	_caps.draw_circle(to, r1 * 0.45, Color(0.95, 0.97, 1.0, (0.65 + 0.3 * h) * a))
	var fr := floorf(_t * (18.0 + 16.0 * h))
	var n := 2 + int(round(8.0 * h))
	for i in n:
		var seed := fr * 7.0 + i * 13.0
		var ang := fmod(seed * 2.39996, TAU)
		var ln := r1 * (1.1 + 1.8 * fmod(seed * 0.37, 1.0))
		var p0 := to + Vector2.from_angle(ang) * r1 * 0.5
		var mid := to + Vector2.from_angle(ang + (fmod(seed * 0.71, 1.0) - 0.5) * 0.8) * ln * 0.6
		var p1 := to + Vector2.from_angle(ang) * ln
		_caps.draw_polyline(PackedVector2Array([p0, mid, p1]), Color(c.lerp(Color.WHITE, 0.5), (0.55 + 0.3 * h) * a), 1.0 + 0.6 * h)
	# sparks jumping off the bolt itself, more of them (and longer) as the meter fills
	var d := to - from
	var side := Vector2(-d.y, d.x).normalized() if d.length() > 1.0 else Vector2.UP
	var n_side := 1 + int(round(7.0 * h))
	for i in n_side:
		var seed := fr * 11.0 + i * 19.0
		var u := 0.12 + 0.76 * fmod(seed * 0.173, 1.0)
		var p := from.lerp(to, u)
		var sgn := 1.0 if fmod(seed * 0.31, 1.0) > 0.5 else -1.0
		var ln2 := (4.0 + 12.0 * h) * (0.5 + fmod(seed * 0.47, 1.0))
		var mid2 := p + side * sgn * ln2 * 0.55 + d.normalized() * (fmod(seed * 0.61, 1.0) - 0.5) * 6.0
		var p1b := p + side * sgn * ln2
		_caps.draw_polyline(PackedVector2Array([p, mid2, p1b]), Color(c.lerp(Color.WHITE, 0.45), (0.4 + 0.4 * h) * a), 0.9 + 0.5 * h)
