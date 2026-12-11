class_name SolarBatteryFX
extends Node2D
## Solar Battery (laser+mortar) board FX, drawn in 2D on the board's effects layer (board.top), board pixels. Pure
## visuals: the game owns the charge, the strike, the zone and its damage (Game.solar_step). One shared node holds every
## Solar Battery's strike.
##   set_strike(t, centre, r, on, fade)  the sun beam: a wide column of sunlight coming straight DOWN from the sky onto
##                                      the strike zone, with a bright ground circle (radius r, game px) showing the
##                                      area it hits. `on` false fades it out (after the strike ends).
##   set_mark(t, centre, r, k)          while charging: a faint targeting circle on the ground where the strike will land
##                                      (k = charge progress 0..1).
##   tick(game_dt)                      (after the first tick() it no longer runs on _process: game time drives it)
## The ground circles and the beam column are drawn in this node (normal blend): on the bright pink Ocean Drive ground
## additive layers wash out to flat white.
const K := 0.75 # board y squash (isometric ground)
const BOARD_TOP := 40.0
const SKY := 900.0 # px the beam column rises above the ground (off the top of the screen)
const GOLD := Color(1.0, 0.78, 0.36)
const SUN := Color(1.0, 0.93, 0.7)
const WHITE := Color(1.0, 0.99, 0.94)


static func _b(p: Vector2) -> Vector2:
	return Vector2(p.x, BOARD_TOP + p.y * K)

var strikes := {} # Tower -> {at: Vector2 (game), r, on, a (alpha), mark}
var _driven := false
var _time := 0.0


func set_strike(t, centre: Vector2, r: float, on: bool) -> void:
	var s: Dictionary = strikes.get(t, { at = centre, r = r, on = false, a = 0.0, mark = 0.0 })
	s.at = centre
	s.r = r
	s.on = on
	s.mark = 0.0
	strikes[t] = s


func set_mark(t, centre: Vector2, r: float, k: float) -> void:
	var s: Dictionary = strikes.get(t, { at = centre, r = r, on = false, a = 0.0, mark = 0.0 })
	s.mark = k
	if not s.on:
		s.at = centre
		s.r = r
	strikes[t] = s


func clear(t) -> void:
	if strikes.has(t):
		strikes[t].on = false
		strikes[t].mark = 0.0


func tick(dt: float) -> void:
	_driven = true
	_step(dt)


func _process(dt: float) -> void:
	if not _driven:
		_step(dt)


func _step(dt: float) -> void:
	_time += dt
	for t in strikes.keys():
		var s: Dictionary = strikes[t]
		var want := 1.0 if s.on else 0.0
		s.a = move_toward(s.a, want, dt / (0.12 if s.on else 0.35))
		if not s.on and s.a <= 0.0 and s.mark <= 0.0:
			strikes.erase(t)
	queue_redraw()


func _ellipse(ci: CanvasItem, c: Vector2, r: float, col: Color, w: float) -> void:
	ci.draw_set_transform(c, 0.0, Vector2(1, K))
	ci.draw_arc(Vector2.ZERO, r, 0, TAU, 64, col, w, true)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _fill_ellipse(ci: CanvasItem, c: Vector2, r: float, col: Color) -> void:
	ci.draw_set_transform(c, 0.0, Vector2(1, K))
	ci.draw_circle(Vector2.ZERO, r, col)
	ci.draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## Ground: the strike circle (visible area) and the charging target mark.
func _draw() -> void:
	for t in strikes:
		var s: Dictionary = strikes[t]
		var c := _b(s.at)
		if s.a > 0.0:
			_beam_column(c, s.r, s.a)
			_fill_ellipse(self, c, s.r, Color(1.0, 0.72, 0.28, 0.30 * s.a))
			_ellipse(self, c, s.r + 2.0, Color(0.95, 0.55, 0.15, 0.55 * s.a), 5.0)
			_ellipse(self, c, s.r, Color(1.0, 0.86, 0.5, 0.95 * s.a), 3.0)
			_ellipse(self, c, s.r * 0.94, Color(1.0, 0.97, 0.85, 0.55 * s.a), 1.5)
		elif s.mark > 0.0:
			var k: float = s.mark
			_ellipse(self, c, s.r, Color(1.0, 0.85, 0.5, 0.25 + 0.45 * k), 1.5 + 1.5 * k)
			_ellipse(self, c, s.r * (1.0 - 0.6 * k), Color(1.0, 0.92, 0.7, 0.5 * k), 1.5)


## The sun beam column striking straight down from the sky. Normal blend (not additive): the Ocean Drive ground is
## bright pink, and additive layers on it wash out to flat white.
func _beam_column(c: Vector2, r: float, a: float) -> void:
	var top := c - Vector2(0, SKY)
	var rw: float = r * 0.95
	# bands across the width: deep orange edges -> gold -> warm white core (each band a vertical strip)
	var bands := [
		[-1.15, 1.15, Color(0.98, 0.50, 0.08, 0.30)],
		[-0.95, 0.95, Color(1.0, 0.62, 0.12, 0.38)],
		[-0.70, 0.70, Color(1.0, 0.74, 0.22, 0.45)],
		[-0.45, 0.45, Color(1.0, 0.85, 0.38, 0.50)],
		[-0.22, 0.22, Color(1.0, 0.95, 0.70, 0.60)],
	]
	for b in bands:
		var l: float = b[0]
		var rr: float = b[1]
		var col: Color = b[2]
		var q := PackedVector2Array([
			Vector2(c.x + l * rw * 1.2, top.y), Vector2(c.x + rr * rw * 1.2, top.y),
			Vector2(c.x + rr * rw, c.y), Vector2(c.x + l * rw, c.y)])
		draw_colored_polygon(q, Color(col, col.a * a))
	# shimmering light streaks running down the column
	for i in 5:
		var ph := fmod(_time * 0.9 + i * 0.2, 1.0)
		var x := c.x + (i - 2) * rw * 0.36
		var y0 := lerpf(top.y, c.y, ph)
		draw_line(Vector2(x, y0), Vector2(x, minf(c.y, y0 + 140.0)), Color(1.0, 0.98, 0.85, 0.55 * a), 3.0, true)
	# the impact: bright pool on the ground
	_fill_ellipse(self, c, r * 0.7, Color(1.0, 0.80, 0.35, 0.28 * a))
	_fill_ellipse(self, c, r * 0.35, Color(1.0, 0.95, 0.75, 0.35 * a))
