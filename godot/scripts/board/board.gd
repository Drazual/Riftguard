## Draws a run: the baked ground, towers, the hero, enemies, shots and spell effects, plus the overlay
## (ranges, HP bars, rings). The rules live in Game; this only reads its state (S) and turns mouse input
## into Game calls.
##
## The board is pixel art in a 3/4 view. The game logic uses a flat 960x600 field; only the drawing is tilted.
## A 40-unit tile is 32 art pixels wide and 24 tall (K = 0.75). Things standing on the ground stay upright and
## are drawn above their foot point. Everything is drawn into a 768x416 pixel canvas that is scaled up crisply.
class_name Board
extends TextureRect

signal tower_hover(t: Tower, at: Vector2) # t is null when the pointer leaves a tower

const PX := 0.8
const C := 40.0
const COLS := 24
const ROWS := 15
const W := 960.0
const H := 600.0
const TILE := 32
const K := 0.75
const TH := 24
const TOP := 40.0
const BOT := 30.0
const VH := 520.0 # H * K + TOP + BOT
const ART_W := 768
const ART_H := 416
const TURRET_REST := 8 # the facing (of 16, 0 = up the screen) a turret tower starts in: toward the camera
const DISC_R := 15.0 # a Razor Disc's starting radius (Tower.disc_r): its saw shows at the tower blade's size
const SHELL_UP := 0.35 # a mortar shell's flight: rising until this far through it, hidden, then falling from here
const SHELL_DOWN := 0.45
const SHELL_HIGH := 700.0 # how far above the screen it goes (off the top at any zoom)
const FOOT := 9.0 # a tower's base sits this far below its tile's centre on screen
const BEAM_LEN := 29.0
const PAL := { ink = Color("#101223"), deep = Color("#24243D"), dusk = Color("#3B3561"), violet = Color("#625080"), mist = Color("#9B8BA5") }
## Road looks per map theme. The road is drawn pixel by pixel from its centre line, so tiles join without seams.
const PATH_STYLE := {
	sunset = { fill = "#f79b9e", speck = "#f9b3b2", rim = "#d9737f", curb = "#f9e6a2", curbLo = "#f6c177", edge = "#101223", dash = "#9cf4dd" },
	boardwalk = { fill = "#2b2a42", speck = "#3b3561", rim = "#1c1b2e", curb = "#f9e6a2", curbLo = "#e3b98a", edge = "#101223", dash = "#f6c177" },
	reactor = { fill = "#2b2a42", speck = "#3b3561", rim = "#1c1b2e", curb = "#f6c177", curbLo = "#c9905a", edge = "#101223", dash = "#f9e6a2" },
	garden = { fill = "#f9e6a2", speck = "#f0d9e8", rim = "#f6c177", curb = "#3b3561", curbLo = "#24243d", edge = "#101223", stud = "#47d9c5" },
}
## Spell effects (art/fx/spells.tres): the ground line of each effect inside its 128x116 frame.
const FX_GROUND := { fireball = 58, frostburst = 58, stonewall = 92, gust = 58, gfireball = 58, deepfreeze = 84, greatwall = 98, cyclone = 58, torrent = 62,
	meteor = 79, firestorm = 93, quagmire = 72, blizzard = 64, sandstorm = 75, inferno = 87, abszero = 72, runeA = 64, quake = 64, runeB = 60, tempest = 64 }
const FX_FW := 128.0
const FX_FH := 116.0
const FX_W := 115.0 # painted width of a full-size effect, in frame pixels
const WALL_W := 76.0 # a wall's width on the board
## Walls drawn live from a 3D model (Wall3D) instead of the painted frames, by their art name.
const WALL_MODELS := { stonewall = "res://art_src/fx/walls/stone_wall/stone_wall.glb", greatwall = "res://art_src/fx/walls/great_wall/great_wall.glb" }
const HERO_FEET := 43.0
const FACE_COL := [2, 3, 4, 5, 6, 7, 0, 1] # sector (E, SE, S, ... clockwise) to facing
const MAX_BURSTS := 60
## How wide every tower's base shows, in board pixels: TowerData.turret_scale (and sprite_scale, and the beacon's
## size) are set so each base measures this, half a Rift Plaza tile.
const TOWER_BASE := 24.0

var game: Game
var viewport: SubViewport
var world: Node2D
var ground: Sprite2D
var flat: Node2D # ground-plane drawing: world coordinates squashed by K
var low: Node2D # low spell effects, under everything standing
var units: Node2D # towers, the hero, walls and effects, sorted by depth
var wall_views: Array[Dictionary] = [] # live 3D walls: { view: Wall3D, w: the wall, run }, kept while they sink away
var over: Node2D # upright overlay: bars, rings, cores
var top: Node2D # shots, beams, bursts
var spell_frames: SpriteFrames = preload("res://art/fx/spells.tres")
var ground_for = null
var ground_anim: Array[Texture2D] = []
var ground_anim_t := 0.0
var ground_blend := ShaderMaterial.new()
## Tower pictures drawn as clean pixel art on the map's own pixel grid (tower_pixel.gdshader), so they read like the
## painted buildings at every zoom. map_px: render pixels per map pixel at zoom 1 (F / the map's art_scale).
var tower_px := ShaderMaterial.new()
var map_px := 1.0
var frame_no := 0
var tip_tower: Tower = null
var ghost: AnimatedSprite2D = null # the tower being placed, on a free-build map
var shake_t := 0.0
var shake_amt := 0.0
var shake_dur := 0.0
var hero_spr: AnimatedSprite2D = null
var hero_3d: Hero3D = null # heroes with a 3D model (HeroData.model_dir): drawn live over an invisible hero_spr
var beam_layer: BeamLayer = null # Gale's Air Stream beam, over the board
## The unified art style (StyleSettings): every live 3D model on the board drawn by one camera into one low-res layer
## over the 2D world, with cut-outs for the sprites that stand in front. null = the old look (StyleSettings.enabled).
var live: Live3D = null
var crowd := Enemy3D.Crowd.new() # enemies whose type has a 3D model (EnemyData.model_dir), drawn live from it
var hero_state := {}
var hero_bullets: Array[Dictionary] = [] # the hero's bullets in flight: { sp, a, b, t, T, crit }
var hero_flash: AnimatedSprite2D = null
var hero_gun: Sprite2D = null # split-layer heroes: the gun and arms, a child of hero_spr that turns to the target
var bursts := 0
var _tex_cache := {}
## Hand-painted maps (MapScene.art_layout) draw at a higher resolution: F art pixels per base art pixel.
var F := 1
var bg: ColorRect
var art_flat: Node2D # the map's road glints and build pads, on the ground under everything
var art_glow: Sprite2D # the map's neon glow, added over the standing sprites
var zoom := 1.0 # how far the map is zoomed in (1 = the whole map)
var cam := Vector2(ART_W / 2.0, ART_H / 2.0) # the map point in the middle of the view, in art pixels (F = 1)
var panning := false
const ZOOM_MAX := 2.5
var art_sprites: Array[Node] = [] # the map's buildings and props, sorted with the units
const NEON_SHADER := preload("res://scripts/board/map_neon.gdshader")
const GLOW_SHADER := preload("res://scripts/board/map_glow.gdshader")
const GLINT_SHADER := preload("res://scripts/board/map_glints.gdshader")
const PAD_HW := 27.5 # half a build pad's width on the field
const PAD_HH := 21.2 # half its depth


func _ready() -> void:
	viewport = SubViewport.new()
	viewport.size = Vector2i(ART_W, ART_H)
	viewport.transparent_bg = false
	viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)
	bg = ColorRect.new()
	bg.color = PAL.ink
	bg.size = Vector2(ART_W, ART_H)
	viewport.add_child(bg)
	world = Node2D.new()
	world.scale = Vector2(PX, PX)
	viewport.add_child(world)
	ground = Sprite2D.new()
	ground.centered = false
	ground.scale = Vector2(1 / PX, 1 / PX)
	ground_blend.shader = preload("res://scripts/board/ground_blend.gdshader")
	tower_px.shader = preload("res://scripts/board/tower_pixel.gdshader")
	world.add_child(ground)
	art_flat = Node2D.new()
	world.add_child(art_flat)
	flat = _layer("Flat", _draw_flat)
	flat.position = Vector2(0, TOP)
	flat.scale = Vector2(1, K)
	low = Node2D.new()
	world.add_child(low)
	units = Node2D.new()
	units.y_sort_enabled = true
	world.add_child(units)
	art_glow = Sprite2D.new()
	art_glow.centered = false
	art_glow.visible = false
	art_glow.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	var gm := ShaderMaterial.new()
	gm.shader = GLOW_SHADER
	art_glow.material = gm
	world.add_child(art_glow)
	restyle()
	over = _layer("Overlay", _draw_over)
	top = Node2D.new()
	world.add_child(top)
	texture = null # drawn by _draw (fit_scale)
	stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	resized.connect(queue_redraw)
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_STOP


## Turns the unified 3D style on or off (StyleSettings.enabled), or pushes changed style settings into it. Heroes,
## towers and walls already on the board are rebuilt in the new look.
func restyle() -> void:
	var on := StyleSettings.enabled()
	if on and live:
		live.settings = StyleSettings.saved()
		live.rig.settings = live.settings
		live.apply()
		_hero_filter()
		_filter()
		return
	if on == (live != null):
		return
	crowd.clear()
	if live:
		live.queue_free()
		live = null
	if on:
		if not get_viewport().size_changed.is_connected(_filter):
			get_viewport().size_changed.connect(_filter)
		live = Live3D.new(StyleSettings.saved())
		world.add_child(live)
		world.move_child(live, art_glow.get_index() + 1)
		live.set_res(F)
		for sp in art_sprites:
			if is_instance_valid(sp):
				live.cut(sp)
	# rebuild what is drawn live: the hero, the towers' views and the walls
	if hero_3d and is_instance_valid(hero_3d):
		hero_3d.queue_free()
		hero_3d = null
	if hero_spr and is_instance_valid(hero_spr):
		hero_spr.queue_free()
		hero_spr = null
	_drop_beam(true)
	var S := _S()
	if S:
		for t: Tower in S.towers:
			if t.has_meta("view"):
				var v = t.get_meta("view")
				if v and is_instance_valid(v):
					v.queue_free()
				t.remove_meta("view")
		for w in S.walls:
			if w is Dictionary and w.get("_v3") and is_instance_valid(w._v3):
				w._v3.queue_free()
				w.erase("_v3")
	_filter()


const HERO_FILTER := preload("res://scripts/style/hero_filter.gdshader")
## Heroes in the shared pixel world have no picture of their own (the rig draws them). This only remains for a hero
## that still has a private viewport while the style layer is up: palette filter, outline, and a cut-out.
func _hero_filter() -> void:
	if hero_3d == null or not is_instance_valid(hero_3d) or hero_3d.pic == null:
		return
	if live == null:
		hero_3d.pic.material = null
		return
	var m := hero_3d.pic.material as ShaderMaterial
	if m == null:
		m = ShaderMaterial.new()
		m.shader = HERO_FILTER
		hero_3d.pic.material = m
	var st := live.settings
	m.set_shader_parameter("strength", st.palette_strength if st.stylize else 0.0)
	m.set_shader_parameter("keep_accents", st.keep_accents)
	m.set_shader_parameter("outline", st.outline)
	m.set_shader_parameter("outline_color", st.outline_color)
	live.cut(hero_3d.pic, 0.0, 0.0, hero_3d)


func _layer(n: String, fn: Callable) -> Node2D:
	var l := Node2D.new()
	l.name = n
	l.draw.connect(fn)
	world.add_child(l)
	return l


func bind(g: Game) -> void:
	game = g
	game.shake.connect(func(i: float, ms: float):
		if Save.settings.get("shake", true):
			shake_amt = i
			shake_dur = ms / 1000.0
			shake_t = shake_dur)


static func SY(y: float) -> float:
	return TOP + y * K


func _S() -> Run:
	return game.S if game else null


# ---------- input ----------
## A point on the board control -> a point on the flat field.
func to_field(p: Vector2) -> Vector2:
	var s := fit_scale()
	var off := fit_offset()
	var art := _unzoom((p - off) / s)
	var sx := art.x / (PX * F)
	var sy := art.y / (PX * F)
	return Vector2(sx, (sy - TOP) / K)


## How big the board's picture is drawn: the largest fit, so it fills the space it has. With the unified style's
## integer_scale it snaps down to a whole multiple of real screen pixels (square, even pixels) only when that costs
## almost nothing (under 5% of its size); otherwise filling the screen wins.
func fit_scale() -> float:
	var vs := Vector2(ART_W * F, ART_H * F)
	var s := minf(size.x / vs.x, size.y / vs.y)
	if live and live.settings.integer_scale and is_inside_tree():
		var per := _per()
		var whole := floorf(s * per + 0.001)
		if whole >= 1.0 and whole / (s * per) >= 0.95:
			s = whole / per
	return s


## Where the picture's top-left sits in the board control (on a whole screen pixel with integer scaling).
func fit_offset() -> Vector2:
	var vs := Vector2(ART_W * F, ART_H * F)
	var off := (size - vs * fit_scale()) / 2
	if live and live.settings.integer_scale and is_inside_tree():
		off = (off * _per()).floor() / _per()
	return off


## Real screen pixels per canvas unit (the window's canvas_items stretch).
func _per() -> float:
	var win := get_viewport().get_visible_rect().size
	return float(get_tree().root.size.x) / win.x if win.x > 0 else 1.0


func _draw() -> void:
	# drawn here rather than by TextureRect's own stretch, so the picture can sit at a whole multiple (fit_scale)
	if viewport:
		draw_texture_rect(viewport.get_texture(), Rect2(fit_offset(), Vector2(ART_W * F, ART_H * F) * fit_scale()), false)


func _gui_input(ev: InputEvent) -> void:
	var S := _S()
	if S == null or S.hero == null:
		return
	if _zoom_input(ev):
		accept_event()
		return
	if ev is InputEventMouseButton and ev.pressed:
		var p := to_field(ev.position)
		_hide_tip()
		if ev.button_index == MOUSE_BUTTON_RIGHT:
			game.handle_right(p.x, p.y)
		elif ev.button_index == MOUSE_BUTTON_LEFT:
			game.handle_click(p.x, p.y, false)
		accept_event()
	elif ev is InputEventScreenTouch and ev.pressed:
		var p := to_field(ev.position)
		game.handle_click(p.x, p.y, true)
		accept_event()
	elif ev is InputEventMouseMotion:
		var p := to_field(ev.position)
		S.hover = game.cell_at(p.x, p.y)
		S.pointer = p
		var t: Tower = null
		if not S.paused or S.user_pause:
			t = game.pick_tower(S.hover.x, S.hover.y)
		if t:
			tip_tower = t
			tower_hover.emit(t, get_global_mouse_position())
		elif tip_tower:
			_hide_tip()


func _hide_tip() -> void:
	if tip_tower:
		tip_tower = null
		tower_hover.emit(null, Vector2.ZERO)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		var S := _S()
		if S:
			S.hover = null
			S.pointer = null
		_hide_tip()


# ---------- zoom ----------
## The view's transform: the map scaled by `zoom` about `cam`, which sits in the middle of the view.
func _view() -> Transform2D:
	var mid := Vector2(ART_W, ART_H) * F / 2.0
	return Transform2D(0, Vector2(zoom, zoom), 0, mid - cam * F * zoom)


## A point in the view's pixels -> the same point on the unzoomed map, in viewport pixels.
func _unzoom(v: Vector2) -> Vector2:
	return _view().affine_inverse() * v


## Mouse wheel / pinch zooms toward the pointer; middle-drag, or a two-finger trackpad scroll while zoomed, pans.
## Returns true when it used the event.
func _zoom_input(ev: InputEvent) -> bool:
	if ev is InputEventMouseButton:
		if ev.button_index == MOUSE_BUTTON_WHEEL_UP or ev.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if ev.pressed:
				var f: float = ev.factor if ev.factor > 0 else 1.0
				zoom_by(pow(1.15, f) if ev.button_index == MOUSE_BUTTON_WHEEL_UP else pow(1.15, -f), ev.position)
			return true
		if ev.button_index == MOUSE_BUTTON_MIDDLE:
			panning = ev.pressed
			return true
	elif ev is InputEventMouseMotion and panning:
		pan_by(ev.relative)
		return true
	elif ev is InputEventMagnifyGesture:
		zoom_by(ev.factor, ev.position)
		return true
	elif ev is InputEventPanGesture and zoom > 1.0:
		pan_by(-ev.delta * 12.0)
		return true
	return false


## Zooms by `f` keeping the map point under `at` (a point on the board control) where it is.
func zoom_by(f: float, at: Vector2) -> void:
	var s := fit_scale()
	var v := (at - fit_offset()) / s # the pointer, in the view's pixels
	var before := _unzoom(v)
	zoom = clampf(zoom * f, 1.0, ZOOM_MAX)
	var after := _unzoom(v)
	cam += (before - after) / F
	_clamp_cam()


## Moves the view by a drag of `d` board-control pixels.
func pan_by(d: Vector2) -> void:
	var s := fit_scale()
	cam -= d / s / F / zoom
	_clamp_cam()


## Keeps the view on the map.
func _clamp_cam() -> void:
	var half := Vector2(ART_W, ART_H) / (2.0 * zoom)
	cam = cam.clamp(half, Vector2(ART_W, ART_H) - half)


# ---------- per frame ----------
func sync(dt: float) -> void:
	frame_no += 1
	var S := _S()
	if S and S.map and ground_for != S.map:
		bake_ground(S.map)
	_animate_ground(dt)
	if shake_t > 0:
		shake_t -= dt
		var a := shake_amt * ART_W * F * (shake_t / shake_dur if shake_dur > 0 else 0.0)
		viewport.canvas_transform = _view().translated(Vector2(randf_range(-a, a), randf_range(-a, a)))
	else:
		viewport.canvas_transform = _view()
	_sync_tower_px()
	var speed := 0.0
	if S and not S.paused and not S.over:
		speed = S.speed
	_sync_towers(S, speed, dt)
	_sync_merges(S, speed, dt)
	_sync_ghost(S)
	_sync_hero(S, dt, speed)
	_sync_hero_shots(S, dt, speed)
	_sync_enemies(S)
	_sync_shots(S, dt, speed)
	_sync_art(S, speed)
	_reap(units)
	_reap(low)
	if live:
		live.sync_cuts()
	_reap(top)
	flat.queue_redraw()
	over.queue_redraw()


## Removes sprites whose game object went away this frame (a landed shot plays its hit where it landed).
func _reap(layer: Node) -> void:
	for n in layer.get_children():
		if n.has_meta("f") and int(n.get_meta("f")) != frame_no:
			var p = n.get_meta("shot") if n.has_meta("shot") else null
			if p != null and p.done and _S() and _S().hero:
				_burst(p.k, Vector2(p.x, SY(p.y) - body_lift(p.target)), "hit")
			n.queue_free()


func _seen(n: Node) -> void:
	n.set_meta("f", frame_no)


func _frames_of(type: String) -> SpriteFrames:
	var d: TowerData = DB.towers.get(type)
	return d.frames if d else null


func is_sprite_tower(t: Tower) -> bool:
	return not t.hybrid and _frames_of(t.type) != null


func muzzle_lift(t: Tower) -> float:
	var mm = merge_muzzle(t)
	if mm != null:
		return SY(t.y) - (mm as Vector2).y
	var d: TowerData = DB.towers.get(t.type)
	if d == null or d.frames == null:
		return 14.0
	return (d.foot_y - d.muzzle_y) * d.sprite_scale / PX - FOOT


## Where a hybrid or super drawn from its own GLB (Merge3D) shows its Muzzle on the board, or null.
func merge_muzzle(t) -> Variant:
	if not (t is Tower) or not t.hybrid or not t.has_meta("view"):
		return null
	var v = t.get_meta("view")
	if v is MERGE_VIEW and is_instance_valid(v) and v.muzzle != null:
		return v.position + v.muzzle_at() * v.scale
	return null


## Where a named node of a hybrid's own GLB shows on the board (like merge_muzzle), or null.
func merge_point(t, path: String) -> Variant:
	if not (t is Tower) or not t.hybrid or not t.has_meta("view"):
		return null
	var v = t.get_meta("view")
	if v is MERGE_VIEW and is_instance_valid(v):
		var p = v.point_at(path)
		if p != null:
			return v.position + p * v.scale
	return null


func body_lift(e) -> float:
	return e.r * 0.9 - 4 if e is Enemy else 12.0


func _sync_towers(S: Run, speed: float, dt := 0.0) -> void:
	if S == null or S.hero == null:
		return
	for t: Tower in S.towers:
		if not is_sprite_tower(t):
			continue
		var d: TowerData = DB.towers[t.type]
		if d.turret != null:
			_sync_turret(S, t, d, speed, dt)
			continue
		if t.type == "beacon" and BEACON_VIEW.available():
			_sync_beacon(S, t, speed)
			continue
		var s: AnimatedSprite2D = t.get_meta("view") if t.has_meta("view") else null
		if s == null or not is_instance_valid(s):
			s = AnimatedSprite2D.new()
			s.sprite_frames = d.frames
			s.centered = false
			s.scale = Vector2(d.sprite_scale / PX, d.sprite_scale / PX)
			s.set_meta("shot", null)
			s.set_meta("st", t.shot_at)
			s.set_meta("ht", t.fired_at)
			s.animation_finished.connect(func():
				s.play("recover" if s.animation == "attack" else "idle"))
			s.play("idle")
			_pixelate(s, true)
			units.add_child(s)
			t.set_meta("view", s)
			if live:
				live.cut(s)
		_seen(s)
		# the beacon has no shots: it pulses while a wave is on
		if t.support and S.wave_active and S.time - t.fired_at > 3:
			t.shot_at = S.time
			t.fired_at = S.time
			t.hit_at = t.pos()
		s.position = Vector2(t.x, SY(t.y))
		s.offset = Vector2(-24, -d.foot_y + FOOT * PX / d.sprite_scale)
		s.modulate = Color("#666677") if t.stun_t > 0 else (Color("#c9a8ff") if t.curse_t > 0 else Color.WHITE)
		s.speed_scale = speed
		if t.shot_at != s.get_meta("st"):
			s.set_meta("st", t.shot_at)
			if not (s.is_playing() and s.animation == "attack"):
				s.play("attack")
		if t.fired_at != s.get_meta("ht"):
			s.set_meta("ht", t.fired_at)
			if t.hit_at != null and t.type == "mortar":
				_burst(t.type, Vector2(t.hit_at.x, SY(t.hit_at.y)), "hit")
			elif t.type == "anvil" or t.type == "beacon":
				_burst(t.type, Vector2(t.x, SY(t.y) + FOOT - 4), "fx")
		if t.beam:
			_laser_beam(S, t, d)


## The Rift Beacon, live from its 3D model in its own smooth render (Beacon3D): it spins up when placed, keeps its
## idle spin, flashes buff_pulse every time its aura ticks, and its ground ring is the size of its buff range.
## (preloaded, so the board doesn't depend on the editor's class list having picked up the new script)
const BEACON_VIEW := preload("res://scripts/board/beacon_3d.gd")
var beacon_ghost: Node2D = null
func _sync_beacon(S: Run, t: Tower, speed: float) -> void:
	var v = t.get_meta("view") if t.has_meta("view") else null
	if v == null or not is_instance_valid(v) or not v is BEACON_VIEW:
		if v and is_instance_valid(v):
			v.queue_free()
		var b = BEACON_VIEW.new()
		b.scale = Vector2(1 / PX, 1 / PX)
		b.position = Vector2(t.x, SY(t.y) + FOOT)
		units.add_child(b)
		b.setup(low, game.t_range(t))
		_pixelate(b.pic)
		b.set_meta("st", t.shot_at)
		t.set_meta("view", b)
		v = b
	var b = v
	b.set_path_colors(PathTint.colors(t))
	_seen(b)
	# the aura ticks while a wave is on (the game's own beacon pulse, every 3s)
	if t.support and S.wave_active and S.time - t.fired_at > 3:
		t.shot_at = S.time
		t.fired_at = S.time
		t.hit_at = t.pos()
	b.position = Vector2(t.x, SY(t.y) + FOOT)
	b.ring_at = Vector2(t.x, SY(t.y))
	b.set_radius(game.t_range(t))
	b.set_speed(speed)
	b.modulate = Color("#666677") if t.stun_t > 0 else (Color("#c9a8ff") if t.curse_t > 0 else Color.WHITE)
	if t.shot_at != b.get_meta("st"):
		b.set_meta("st", t.shot_at)
		b.pulse()


## A tower rendered from 3D (TowerData.turret): its turret turns to the nearest facing toward its target (a beam's
## target, or where a cannon's last shot went), holds that facing when it has none, and plays its fire clip as it
## shoots.
## Tells the tower shaders where the map's pixel grid is this frame: one map pixel is map_px x zoom render pixels,
## starting at the world's origin (where the map's art is laid out from), so tower pixels line up with the buildings'.
func _sync_tower_px() -> void:
	var v := viewport.canvas_transform
	RenderingServer.global_shader_parameter_set("tower_px_block", map_px * v.get_scale().x)
	RenderingServer.global_shader_parameter_set("tower_px_ofs", v.origin)


## Gives a tower's picture the pixel-art finish on the map's grid (tower_px). `nearest` also samples it unsmoothed,
## as the 1x boards draw plain sprite towers.
func _pixelate(n: CanvasItem, nearest := false) -> void:
	if n == null or n.material != null:
		return
	n.material = tower_px
	if nearest:
		n.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST


func _sync_turret(S: Run, t: Tower, d: TowerData, speed: float, dt := 0.0) -> void:
	if live and Live3D.tower_dir(d) != "":
		_sync_turret_live(S, t, d, speed)
		return
	if live == null and not _turret_spec(d).is_empty():
		_sync_turret_smooth(S, t, d, speed, dt)
		return
	var n := d.turret_muzzle.size()
	var s: AnimatedSprite2D = t.get_meta("view") if t.has_meta("view") else null
	if s == null or not is_instance_valid(s):
		s = AnimatedSprite2D.new()
		s.sprite_frames = d.turret
		s.centered = false
		s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		s.set_meta("st", t.shot_at)
		s.set_meta("face", TURRET_REST * n / 16)
		s.animation_finished.connect(func(): s.play("idle_%d" % s.get_meta("face")))
		s.play("idle_%d" % s.get_meta("face"))
		_pixelate(s)
		units.add_child(s)
		t.set_meta("view", s)
		if live:
			live.cut(s)
	_seen(s)
	var sc := d.turret_scale / PX
	s.scale = Vector2(sc, sc)
	s.position = Vector2(t.x, SY(t.y))
	s.offset = -d.turret_foot + Vector2(0, FOOT / sc)
	s.modulate = Color("#666677") if t.stun_t > 0 else (Color("#c9a8ff") if t.curse_t > 0 else Color.WHITE)
	s.speed_scale = speed
	PathTint.sprite(s, d, t) # path colours on its accent zones, live as paths are bought
	var face: int = s.get_meta("face")
	# the beam's target, or else where the last shot went (a cannon has no held target)
	var e = t.last_target
	var aim = null
	if e != null and not e.dead and S.enemies.has(e):
		aim = Vector2(e.x, e.y)
	elif not t.beam and t.hit_at != null:
		aim = t.hit_at
	if n > 0 and aim != null and t.stun_t <= 0:
		# screen angle from the base to the target, 0 = up the screen, clockwise; it only turns once the target
		# is clearly past the edge of the current facing's sector
		var v := Vector2(aim.x - t.x, SY(aim.y) - SY(t.y))
		if v.length() > 1:
			var sector := TAU / n
			var a := atan2(v.x, -v.y)
			if absf(angle_difference(face * sector, a)) > sector * 0.6:
				face = posmod(roundi(a / sector), n)
	if t.shot_at != s.get_meta("st"):
		s.set_meta("st", t.shot_at)
		if not (s.is_playing() and s.animation.begins_with("fire")):
			s.play("fire_%d" % face)
	if face != s.get_meta("face"):
		s.set_meta("face", face)
		var kind := "fire" if s.animation.begins_with("fire") else "idle"
		var at := s.frame
		var prog := s.frame_progress
		s.play("%s_%d" % [kind, face])
		s.set_frame_and_progress(at, prog)
	if t.beam:
		_laser_beam(S, t, d)


## A Tesla Coil shot (TowerData.shot_up): lightning leaps straight up out of the coil's tip, then a bolt falls from the
## sky onto the target as the shot lands. Two jagged lines each (a wide glow and a white core) that flicker every frame.
const SKY_UP := 0.35 # share of the flight spent going up
func _sky_bolt(p: Dictionary, d: TowerData, lift0: float) -> void:
	var n: Node2D = p.get("_v")
	if n == null or not is_instance_valid(n):
		n = Node2D.new()
		for w in [5.0, 1.6]:
			var l := Line2D.new()
			l.width = w
			l.default_color = d.color.lightened(0.35) if w > 2 else Color.WHITE
			l.joint_mode = Line2D.LINE_JOINT_ROUND
			n.add_child(l)
		n.set_meta("shot", p)
		top.add_child(n)
		p._v = n
		var tw: Tower = p.src
		n.set_meta("from", turret_muzzle_at(tw, d) if d.turret != null and not d.turret_muzzle.is_empty() else Vector2(p.x0, SY(p.y0) - lift0))
	_seen(n)
	var from: Vector2 = n.get_meta("from")
	var to := Vector2(p.x1, SY(p.y1) - body_lift(p.target))
	var u: float = p.u
	var a: Vector2
	var b: Vector2
	if u < SKY_UP:
		# going up: from the tip to well above the screen
		a = from
		b = from + Vector2(0, -360 * ease(u / SKY_UP, 0.5))
	else:
		# coming down on the target from straight above it
		a = Vector2(to.x, to.y - 360)
		b = a.lerp(to, ease((u - SKY_UP) / (1 - SKY_UP), 0.6))
	var pts := PackedVector2Array()
	var seg := 9
	for i in seg + 1:
		var q := float(i) / seg
		var jit := 0.0 if i == 0 or i == seg else randf_range(-7.0, 7.0)
		pts.append(a.lerp(b, q) + Vector2(jit, 0))
	for l: Line2D in n.get_children():
		l.points = pts
	n.modulate.a = 1.0


## A turret tower drawn live in the shared 3D layer (the unified style): its turret turns smoothly to the exact
## angle of its target, its fire clip plays as it shoots, and its shots leave the model's own Muzzle.
func _sync_turret_live(S: Run, t: Tower, d: TowerData, speed: float) -> void:
	var v = t.get_meta("view") if t.has_meta("view") else null
	if v == null or not is_instance_valid(v) or not v is Live3D.LiveTower:
		if v and is_instance_valid(v):
			v.queue_free()
		var lt := Live3D.LiveTower.new()
		lt.position = Vector2(t.x, SY(t.y) + FOOT)
		units.add_child(lt)
		lt.setup(live, Live3D.tower_dir(d), d.turret_scale / PX)
		lt.set_meta("st", t.shot_at)
		t.set_meta("view", lt)
		v = lt
	var s: Live3D.LiveTower = v
	_seen(s)
	s.position = Vector2(t.x, SY(t.y) + FOOT)
	s.set_speed(speed)
	var e = t.last_target
	var aim = null
	if e != null and not e.dead and S.enemies.has(e):
		aim = Vector2(e.x, e.y)
	elif not t.beam and t.hit_at != null:
		aim = t.hit_at
	if aim != null and t.stun_t <= 0:
		s.aim(Vector2(aim.x - t.x, SY(aim.y) - SY(t.y)))
	if t.shot_at != s.get_meta("st"):
		s.set_meta("st", t.shot_at)
		s.shoot()
	s.set_path_colors(PathColors.for_tower(t))
	if t.beam:
		_laser_beam(S, t, d)


## Hybrids and supers with a GLB under art_src/towers/merges draw through the same live turret path.
## No file, or the unified 3D style off: the placeholder plinth stays.
func _sync_merges(S: Run, speed: float, dt: float) -> void:
	if S == null:
		return
	for t: Tower in S.towers:
		if not t.hybrid:
			continue
		var spec := MergeArt.resolve(t)
		if spec.is_empty():
			_clear_merge_view(t)
			continue
		if live == null:
			_sync_merge_smooth(S, t, spec, speed, dt)
			if bool(spec.cfg.get("beam", false)):
				_sync_lance(S, t, spec, speed, dt)
			if spec.cfg.has("heat_node"):
				_rime_heat(t, spec, dt * speed)
		else:
			_sync_merge_live(S, t, spec, speed)
	_sync_lance_sparks(S, speed, dt)
	_sync_ion(S, speed, dt)
	_sync_cryo(S, speed, dt)
	_sync_thunder(S, speed, dt)
	_sync_avalanche(S, speed, dt)
	_sync_glyph(S, speed, dt)
	_sync_stormsaw(S, speed, dt)
	_sync_ripper(S, speed, dt)
	_sync_cutter(S, speed, dt)
	_sync_rime(S, speed, dt)
	_sync_star(S, speed, dt)
	_sync_torch(S, speed, dt)
	_sync_cryo_lance(S, speed, dt)
	_sync_arc_lance(S, speed, dt)
	_sync_solar(S, speed, dt)
	# beams of towers that are gone (sold, merged on) or of a finished run fade out
	for t in lance_beams.keys():
		if S.over or not S.towers.has(t) or not t.lance or t.get_meta("lance_f", -1) != frame_no:
			_lance_off(t)


## Prism Lance's held beam and its look (art from its folder's tower.json: beam_fx, spark_fx, heat_script). The game
## owns the beam's state (Tower.lance_state: charge, then on) and its heat; this draws it from the model's Muzzle to
## the target's chest, plays charge then the fire loop on the model, and heats the model and the clip up with it.
var lance_beams := {} # Tower -> its PrismLanceBeam
var lance_sparks: Node2D = null # one shared PrismLanceSparks for every lance's sparks
var _lance_art := {} # folder -> {beam: PackedScene, sparks: PackedScene, heat: Script}
func _lance_art_of(spec: Dictionary) -> Dictionary:
	var dir := str(spec.glb).get_base_dir()
	if not _lance_art.has(dir):
		var cfg: Dictionary = spec.cfg
		var a := {}
		for k in [["beam", "beam_fx"], ["sparks", "spark_fx"], ["heat", "heat_script"]]:
			var p := dir.path_join(str(cfg.get(k[1], "")))
			a[k[0]] = load(p) if cfg.has(k[1]) and ResourceLoader.exists(p) else null
		_lance_art[dir] = a
	return _lance_art[dir]


func _sync_lance(S: Run, t: Tower, spec: Dictionary, speed: float, dt: float) -> void:
	var v = t.get_meta("view") if t.has_meta("view") else null
	if not (v is MERGE_VIEW) or not is_instance_valid(v):
		_lance_off(t)
		return
	t.set_meta("lance_f", frame_no)
	var art := _lance_art_of(spec)
	var heat := game.lance_heat(t)
	if t.torch and art.heat:
		# Fusion Torch: the rings stay white-hot a moment after the flare resets the heat, and the vents blast steam
		var since := S.time - t.torch_flare_at
		art.heat.apply(v.model, maxf(heat, 1.0 - since / 0.6))
		art.heat.vent(v.model, heat, since, S.time)
	else:
		if t.cryo_lance and t.lance_state == "charge":
			# Cryo Lance: the charge already frosts the back of the barrel and lights the crystal a little
			heat = maxf(heat, CryoLanceChill.CHARGE_CHILL * (1.0 - clampf(t.lance_wait / Game.LANCE_CHARGE, 0.0, 1.0)))
		if t.arc_lance and t.lance_state == "charge":
			# Arc Lance: the charge already wakes a few sparks at the back of the windings
			heat = maxf(heat, ArcLanceStatic.CHARGE_STATIC * (1.0 - clampf(t.lance_wait / Game.LANCE_CHARGE, 0.0, 1.0)))
		if art.heat and t.arc_lance:
			art.heat.apply(v.model, heat, S.time)
		elif art.heat:
			art.heat.apply(v.model, heat)
	var e = t.last_target
	var alive: bool = e != null and not e.dead and S.enemies.has(e)
	var bm = lance_beams.get(t)
	if t.stun_t > 0 or t.lance_state == "" or (not alive and (bm == null or t.lance_state != "on")):
		_lance_off(t)
		return
	v.beam_on()
	if t.lance_state != "on":
		return # still charging: the beam starts when the charge clip is done
	v.ap.speed_scale = art.heat.clip_speed(heat) if art.heat else 1.0
	var from: Vector2 = merge_muzzle(t) if merge_muzzle(t) != null else Vector2(t.x, SY(t.y) - 20)
	# the target just died: the beam holds on the spot until the next tick picks a new one
	var to: Vector2 = Vector2(e.x, SY(e.y) - body_lift(e)) if alive else bm.to
	if alive:
		v.tilt(Vector2(e.x - t.x, e.y - t.y).length())
	if bm == null or not is_instance_valid(bm):
		if art.beam == null:
			return
		bm = art.beam.instantiate()
		top.add_child(bm)
		lance_beams[t] = bm
		t.set_meta("lance_beam", bm)
		bm.start(from, to)
		bm.set_meta("e", e)
	elif bm.get_meta("e") != e:
		bm.retarget(to)
		bm.set_meta("e", e)
	bm.set_ends(from, to)
	bm.heat = heat
	bm.tick(dt * speed)


## The beam fades out and the model goes back to idle (stun, no target, sold, merged, the run's end).
func _lance_off(t: Tower) -> void:
	var bm = lance_beams.get(t)
	if bm != null and is_instance_valid(bm):
		bm.stop(true)
		bm.driven = false # nothing ticks it from here: it fades and frees itself on the engine's clock
	lance_beams.erase(t)
	if t.has_meta("lance_beam"):
		t.remove_meta("lance_beam")
	var v = t.get_meta("view") if t.has_meta("view") else null
	if v is MERGE_VIEW and is_instance_valid(v):
		v.beam_off()


## Arc Lance's discharges (the game's "arc_discharge" fx): a bolt bursts up from the locked target and branches fork to
## the nearby enemies it hit, drawn by one shared ArcLanceFX (its tower.json "fx") on top, stepped in game time.
var arc_lance_fx: Node2D = null
func _sync_arc_lance(S: Run, speed: float, dt: float) -> void:
	if S == null:
		return
	for f: Dictionary in S.fx:
		if f.k != "arc_discharge" or f.get("_b", false):
			continue
		f._b = true
		if arc_lance_fx == null or not is_instance_valid(arc_lance_fx):
			arc_lance_fx = _merge_fx_for(f.tw)
		if arc_lance_fx == null:
			continue
		var to := []
		for o in f.to:
			to.append(o)
		arc_lance_fx.discharge(Vector2(f.x, f.y), to, f.e) # game coords; ArcLanceFX maps them to the board
	if arc_lance_fx != null and is_instance_valid(arc_lance_fx):
		arc_lance_fx.tick(dt * speed)
## Solar Battery (laser+mortar): the model's charge look (SolarBatteryCharge, tower.json heat_script: the mirrors light
## up, focus beams run into the barrel, the mouth becomes a small sun) and the sky beam on the strike zone
## (SolarBatteryFX, tower.json fx). The game owns the states (Tower.solar_state: charge, strike) and the zone.
var solar_fx: Node2D = null
var _solar_heat := {} # folder -> Script
func _sync_solar(S: Run, speed: float, dt: float) -> void:
	if S == null:
		return
	var seen := {}
	for t: Tower in S.towers:
		if not t.hybrid or not t.solar:
			continue
		var spec := MergeArt.resolve(t)
		if spec.is_empty():
			continue
		var dir := str(spec.glb).get_base_dir()
		if not _solar_heat.has(dir):
			var hp := dir.path_join(str(spec.cfg.get("heat_script", "")))
			_solar_heat[dir] = load(hp) if spec.cfg.has("heat_script") and ResourceLoader.exists(hp) else null
		var v = t.get_meta("view") if t.has_meta("view") else null
		var charge := 0.0
		if t.solar_state == "charge":
			charge = clampf(t.solar_t / Game.SOLAR_CHARGE, 0.0, 1.0)
		elif t.solar_state == "strike":
			charge = 1.0
		if _solar_heat[dir] and v is MERGE_VIEW and is_instance_valid(v):
			_solar_heat[dir].apply(v.model, charge, t.solar_state == "strike", S.time)
		if solar_fx == null or not is_instance_valid(solar_fx):
			solar_fx = _merge_fx_for(t)
		if solar_fx == null:
			continue
		seen[t] = true
		if t.solar_state == "strike":
			solar_fx.set_strike(t, Vector2(t.solar_x, t.solar_y), Game.SOLAR_ZONE_R, true)
		elif t.solar_state == "charge":
			solar_fx.set_strike(t, Vector2(t.solar_target_x, t.solar_target_y), Game.SOLAR_ZONE_R, false)
			solar_fx.set_mark(t, Vector2(t.solar_target_x, t.solar_target_y), Game.SOLAR_ZONE_R, charge)
		else:
			solar_fx.clear(t)
	if solar_fx != null and is_instance_valid(solar_fx):
		for t in solar_fx.strikes.keys():
			if not seen.has(t):
				solar_fx.clear(t)
		solar_fx.tick(dt * speed)


## Glyph Mortar (arcane+mortar): the charge look on the model (GlyphMortarCharge, tower.json "heat_script": the petals
## open and the barrel glyphs light up one by one as the cooldown runs down) and the board effects (GlyphMortarFX,
## tower.json "fx": the lobbed rune shell, the impact blast, the rune circle, the echo blast and the glyph marks),
## drawn by one shared node on top, in game time. The game owns the shell, the timing and the damage.
var glyph_fx: Node2D = null
var _glyph_heat := {} # folder -> Script
func _sync_glyph(S: Run, speed: float, dt: float) -> void:
	if S == null:
		return
	for t: Tower in S.towers:
		if not t.hybrid or not t.glyph:
			continue
		var spec := MergeArt.resolve(t)
		if spec.is_empty() or not spec.cfg.has("heat_script"):
			continue
		var dir := str(spec.glb).get_base_dir()
		if not _glyph_heat.has(dir):
			var hp := dir.path_join(str(spec.cfg.get("heat_script", "")))
			_glyph_heat[dir] = load(hp) if ResourceLoader.exists(hp) else null
		var v = t.get_meta("view") if t.has_meta("view") else null
		if _glyph_heat[dir] and v != null and is_instance_valid(v) and v.get("model") != null:
			var full: float = maxf(0.01, t.rate * S.mod_tower_rate)
			var charge := clampf(1.0 - t.cd / full, 0.0, 1.0)
			_glyph_heat[dir].apply(v.model, charge, S.time)
	for f: Dictionary in S.fx:
		if not (f.k in ["glyph_shell", "glyph_blast", "glyph_rune", "glyph_echo", "glyph_mark"]) or f.get("_b", false):
			continue
		f._b = true
		var tw: Tower = f.tw
		if glyph_fx == null or not is_instance_valid(glyph_fx):
			glyph_fx = _merge_fx_for(tw)
		if glyph_fx == null:
			continue
		var at := Vector2(f.get("x", tw.x), SY(f.get("y", tw.y)))
		var spec := MergeArt.resolve(tw)
		if f.k == "glyph_shell":
			var mz = merge_muzzle(tw)
			var lob := float(spec.cfg.get("lob_k", 0.4)) if not spec.is_empty() else 0.4
			glyph_fx.shoot(mz if mz != null else Vector2(tw.x, SY(tw.y) - 40), at, f.flight, f.pw, lob, Vector2(tw.x, SY(tw.y)))
		elif f.k == "glyph_blast":
			glyph_fx.blast(at, f.r, f.pw)
		elif f.k == "glyph_rune":
			glyph_fx.rune(at, f.r, f.secs)
		elif f.k == "glyph_echo":
			glyph_fx.echo(at, f.r, f.pw)
		elif f.k == "glyph_mark":
			var e = f.e
			var where := func():
				if e == null or e.dead or not S.enemies.has(e):
					return null
				return Vector2(e.x, SY(e.y) - 34.0)
			glyph_fx.mark(where, f.secs)
	if glyph_fx != null and is_instance_valid(glyph_fx):
		glyph_fx.tick(dt * speed)


## Storm Saw (disc+tesla): the charge look on the model (StormSawCharge, tower.json "heat_script": the disc spins up, the posts
## lean in, the disc is hidden while the saw is out) and the board effects (StormSawFX, tower.json "fx": arcs from the post
## TIPS crawling onto the blade, the flying saw, the cuts, the zaps, the catch), drawn by one shared node on top, in game
## time. The game owns the throw, the ricochets, the timing and the damage.
var saw_fx: Node2D = null
var _saw_heat := {} # folder -> Script
func _sync_stormsaw(S: Run, speed: float, dt: float) -> void:
	if S == null:
		return
	var seen := {}
	for t: Tower in S.towers:
		if not t.hybrid or not t.stormsaw:
			continue
		var spec := MergeArt.resolve(t)
		if spec.is_empty():
			continue
		var dir := str(spec.glb).get_base_dir()
		if not _saw_heat.has(dir):
			var hp := dir.path_join(str(spec.cfg.get("heat_script", "")))
			_saw_heat[dir] = load(hp) if ResourceLoader.exists(hp) else null
		var v = t.get_meta("view") if t.has_meta("view") else null
		var live: bool = v != null and is_instance_valid(v) and v.get("model") != null
		var full: float = maxf(0.01, t.rate * S.mod_tower_rate)
		var charge := 0.0 if t.saw_away else clampf(1.0 - t.cd / full, 0.0, 1.0)
		if _saw_heat[dir] and live:
			_saw_heat[dir].apply(v.model, charge, S.time, t.saw_away)
		if live and (saw_fx == null or not is_instance_valid(saw_fx)):
			saw_fx = _merge_fx_for(t)
		if live and saw_fx != null:
			var hub = merge_point(t, "Muzzle")
			var front = merge_point(t, "SawRim")
			var side = merge_point(t, "SawRimR")
			var tips := []
			for k in 4:
				var tp = merge_point(t, "ProngTip%d" % k)
				if tp != null:
					tips.append(tp)
			if hub != null and front != null and side != null and tips.size() == 4:
				seen[t] = true
				saw_fx.charge(t, tips, hub, absf(side.x - hub.x), absf(front.y - hub.y), charge, t.saw_away, S.time)
	if saw_fx != null and is_instance_valid(saw_fx):
		for k in saw_fx.charges.keys():
			if not seen.has(k):
				saw_fx.clear(k)
	for f: Dictionary in S.fx:
		if not (f.k in ["saw_leg", "saw_hit", "saw_zap", "saw_catch"]) or f.get("_b", false):
			continue
		f._b = true
		var tw: Tower = f.tw
		if saw_fx == null or not is_instance_valid(saw_fx):
			saw_fx = _merge_fx_for(tw)
		if saw_fx == null:
			continue
		var mount = merge_muzzle(tw)
		if mount == null:
			mount = Vector2(tw.x, SY(tw.y) - 40)
		var at := Vector2(f.get("x", tw.x), SY(f.get("y", tw.y)) - 14.0) # enemies' bodies, not their feet
		if f.k == "saw_leg":
			var a: Vector2 = mount if f.get("mount", false) else Vector2(f.x0, SY(f.y0) - 14.0)
			var home: bool = f.get("home", false)
			saw_fx.leg(a, mount if home else at, f.secs, f.pw, home)
		elif f.k == "saw_hit":
			saw_fx.hit(at, f.pw)
		elif f.k == "saw_zap":
			saw_fx.zap(at, f.pw)
		elif f.k == "saw_catch":
			saw_fx.catch(mount, f.pw)
	if saw_fx != null and is_instance_valid(saw_fx):
		saw_fx.tick(dt * speed)


## Rime Ripper (disc+frost): the charge look on the model (RimeRipperCharge, tower.json "heat_script": frost crystals grow
## one after another around the saw's teeth, the disc spins up, the saw is hidden while it is out) and the board effects
## (RimeRipperFX, tower.json "fx": the thrown saw is the Razor Disc's own projectile sprite with a frost dressing, its frost
## wake, the cuts and their frost trails, the catch), drawn by one shared node on top, in game time. The game owns the
## throw, the line, the cuts, the slow and the damage (Game.ripper_throw / move_ripper).
var ripper_fx: Node2D = null
var _ripper_heat := {} # folder -> Script
func _sync_ripper(S: Run, speed: float, dt: float) -> void:
	if S == null:
		return
	var seen := {}
	for t: Tower in S.towers:
		if not t.hybrid or not t.ripper:
			continue
		var spec := MergeArt.resolve(t)
		if spec.is_empty():
			continue
		var dir := str(spec.glb).get_base_dir()
		if not _ripper_heat.has(dir):
			var hp := dir.path_join(str(spec.cfg.get("heat_script", "")))
			_ripper_heat[dir] = load(hp) if ResourceLoader.exists(hp) else null
		var v = t.get_meta("view") if t.has_meta("view") else null
		var live: bool = v != null and is_instance_valid(v) and v.get("model") != null
		var full: float = maxf(0.01, t.rate * S.mod_tower_rate)
		var charge := 0.0 if t.ripper_away else clampf(1.0 - t.cd / full, 0.0, 1.0)
		if _ripper_heat[dir] and live:
			_ripper_heat[dir].apply(v.model, charge, S.time, t.ripper_away)
		if ripper_fx == null or not is_instance_valid(ripper_fx):
			ripper_fx = _merge_fx_for(t)
			if ripper_fx != null:
				var dd: TowerData = DB.towers.get("disc")
				if dd != null and dd.turret != null and dd.turret.has_animation("shot"):
					ripper_fx.set_saw_frames(dd.turret, dd.turret_scale / PX / float(dd.turret.get_meta("shot_zoom", 1.0)))
		if ripper_fx == null:
			continue
		var mount = merge_muzzle(t)
		if mount == null:
			mount = Vector2(t.x, SY(t.y) - 40)
		if live:
			var hub = merge_point(t, "Muzzle")
			var front = merge_point(t, "SawRim")
			var side = merge_point(t, "SawRimR")
			if hub != null and front != null and side != null:
				seen[t] = true
				ripper_fx.charge(t, hub, absf(side.x - hub.x), absf(front.y - hub.y), charge, t.ripper_away, S.time)
		var rs: Dictionary = t.ripper_saw
		if not rs.is_empty():
			var gx: float = rs.x0 + rs.dx * rs.s
			var gy: float = rs.y0 + rs.dy * rs.s
			var at := Vector2(gx, SY(gy) - 14.0) # knee height, over the enemies' bodies
			var start := Vector2(rs.x0, SY(rs.y0) - 14.0)
			# it leaves from (and comes back to) the saw on the model
			at += (mount - start) * (1.0 - clampf(rs.s / 50.0, 0.0, 1.0))
			ripper_fx.saw(t, at, Vector2(rs.dx, rs.dy * K), rs.back, rs.pw)
	if ripper_fx != null and is_instance_valid(ripper_fx):
		for k in ripper_fx.charges.keys():
			if not seen.has(k):
				ripper_fx.clear(k)
	for f: Dictionary in S.fx:
		if not (f.k in ["rime_throw", "rime_cut", "rime_catch"]) or f.get("_b", false):
			continue
		f._b = true
		var tw: Tower = f.tw
		if ripper_fx == null or not is_instance_valid(ripper_fx):
			ripper_fx = _merge_fx_for(tw)
		if ripper_fx == null:
			continue
		var mount = merge_muzzle(tw)
		if mount == null:
			mount = Vector2(tw.x, SY(tw.y) - 40)
		if f.k == "rime_throw":
			ripper_fx.throw(mount, 1.0)
		elif f.k == "rime_cut":
			var rs2: Dictionary = tw.ripper_saw
			var dv := Vector2(rs2.get("dx", 1.0), rs2.get("dy", 0.0) * K)
			ripper_fx.cut(Vector2(f.x, SY(f.y) - 14.0), dv, f.get("back", false), f.pw)
		elif f.k == "rime_catch":
			ripper_fx.catch(mount, f.pw)
	if ripper_fx != null and is_instance_valid(ripper_fx):
		ripper_fx.tick(dt * speed)


## Prism Cutter (disc+laser): the charge look on the model (PrismCutterCharge, tower.json "heat_script": a saw of laser
## light forms in the open between the yoke's arms, grows, spins up and brightens, a flare at each launch) and the
## board effects (PrismCutterFX, tower.json "fx": each launched saw is a saw of laser light drawn with the Sawblade's own
## tooth outline, growing and brightening with its ramp, with a spectrum halo, a light trail and, after its first target,
## a life ring; the charge glints, the launch flash, the cut sparks, the retarget blink and the fade burst), drawn by one
## shared node on top, in game time. The game owns the saws, their homing, cuts, ramp, size and lifetimes
## (Game.cutter_launch / move_cutter).
var cutter_fx: Node2D = null
var _cutter_heat := {} # folder -> Script
func _sync_cutter(S: Run, speed: float, dt: float) -> void:
	if S == null:
		return
	var seen := {}
	for t: Tower in S.towers:
		if not t.hybrid or not t.cutter:
			continue
		var spec := MergeArt.resolve(t)
		if spec.is_empty():
			continue
		var dir := str(spec.glb).get_base_dir()
		if not _cutter_heat.has(dir):
			var hp := dir.path_join(str(spec.cfg.get("heat_script", "")))
			_cutter_heat[dir] = load(hp) if ResourceLoader.exists(hp) else null
		var v = t.get_meta("view") if t.has_meta("view") else null
		var live: bool = v != null and is_instance_valid(v) and v.get("model") != null
		var full_rate: float = maxf(0.01, t.rate * S.mod_tower_rate)
		var full: bool = game != null and t.cutter_saws.size() >= game.cutter_max(t) # every saw it may have is out: it can't launch
		var charge := 0.0 if full else clampf(1.0 - t.cd / full_rate, 0.0, 1.0)
		if _cutter_heat[dir] and live:
			_cutter_heat[dir].apply(v.model, charge, S.time, full)
		if cutter_fx == null or not is_instance_valid(cutter_fx):
			cutter_fx = _merge_fx_for(t)
		if cutter_fx == null:
			continue
		var mount = merge_point(t, "Core") # the saw charges (and leaves from) the middle of the yoke
		if mount == null:
			mount = Vector2(t.x, SY(t.y) - 40)
		if live:
			var hub = mount
			var top = merge_point(t, "SawRimF")
			var side = merge_point(t, "SawRimR")
			if hub != null and top != null and side != null:
				seen[t] = true
				cutter_fx.charge(t, hub, side - hub, top - hub, charge, full, S.time) # the saw's two rim radii, as drawn
		for sw: Dictionary in t.cutter_saws:
			if sw.fade > 0.0:
				continue
			var at := Vector2(sw.x, SY(sw.y) - 16.0) # knee height, over the enemies' bodies
			# it leaves from the saw's centre on the model: blend from the mount over the first 50 px
			var d0 := Vector2(sw.x, sw.y).distance_to(t.pos())
			if sw.age < 0.6:
				at += (mount - Vector2(t.x, SY(t.y) - 16.0)) * (1.0 - clampf(d0 / 50.0, 0.0, 1.0))
			var ramp := (float(sw.mul) - 1.0) / maxf(0.01, Game.CUTTER_RAMP_MAX - 1.0)
			cutter_fx.saw("%d:%d" % [t.get_instance_id(), sw.id], at, float(sw.size), ramp, bool(sw.on), not sw.first,
				float(sw.life) - float(sw.age), float(sw.pw))
	if cutter_fx != null and is_instance_valid(cutter_fx):
		for k in cutter_fx.charges.keys():
			if not seen.has(k):
				cutter_fx.clear(k)
	for f: Dictionary in S.fx:
		if not (f.k in ["cutter_launch", "cutter_cut", "cutter_retarget", "cutter_fade"]) or f.get("_b", false):
			continue
		f._b = true
		var tw: Tower = f.tw
		if cutter_fx == null or not is_instance_valid(cutter_fx):
			cutter_fx = _merge_fx_for(tw)
		if cutter_fx == null:
			continue
		if f.k == "cutter_launch":
			var mount = merge_point(tw, "Core")
			if mount == null:
				mount = Vector2(tw.x, SY(tw.y) - 40)
			cutter_fx.launch(mount, f.pw)
		elif f.k == "cutter_cut":
			var rr := (float(f.mul) - 1.0) / maxf(0.01, Game.CUTTER_RAMP_MAX - 1.0)
			cutter_fx.cut(Vector2(f.x, SY(f.y) - 16.0), rr, float(f.size), f.pw)
		elif f.k == "cutter_retarget":
			cutter_fx.retarget(Vector2(f.x, SY(f.y) - 16.0))
		elif f.k == "cutter_fade":
			cutter_fx.fade(Vector2(f.x, SY(f.y) - 16.0), float(f.size), f.pw)
	if cutter_fx != null and is_instance_valid(cutter_fx):
		cutter_fx.tick(dt * speed)


## Every lance tick's sparks (the game's "sparks" fx): they burst off the impact and fly to the enemies they hit.
func _sync_lance_sparks(S: Run, speed: float, dt: float) -> void:
	for f: Dictionary in S.fx:
		if f.k != "sparks" or f.get("_b", false):
			continue
		f._b = true
		var tw: Tower = f.tw
		var spec := MergeArt.resolve(tw)
		var art := _lance_art_of(spec) if not spec.is_empty() else {}
		if art.get("sparks") == null:
			continue
		if lance_sparks == null or not is_instance_valid(lance_sparks):
			lance_sparks = art.sparks.instantiate()
			top.add_child(lance_sparks)
		var e = f.e
		var at := Vector2(f.x, SY(f.y) - (body_lift(e) if e is Enemy else 12.0))
		var to: Array[Vector2] = []
		for o in f.to:
			to.append(Vector2(o.x, SY(o.y) - body_lift(o)))
		lance_sparks.burst(at, to, f.heat)
	if lance_sparks != null and is_instance_valid(lance_sparks):
		lance_sparks.tick(dt * speed)


## Ion Storm's shells, blasts and outward lightning (the game's "ion_shell" and "ion_blast" fx), all drawn by one
## shared IonStormFX (its tower.json "fx") on top, stepped in game time so a pause or speed-up holds it in step.
var ion_fx: Node2D = null
func _ion_fx_for(t: Tower) -> Node2D:
	if ion_fx == null or not is_instance_valid(ion_fx):
		ion_fx = _merge_fx_for(t)
	return ion_fx


func _sync_ion(S: Run, speed: float, dt: float) -> void:
	for f: Dictionary in S.fx:
		if (f.k != "ion_shell" and f.k != "ion_blast") or f.get("_b", false):
			continue
		f._b = true
		var tw: Tower = f.tw
		var fx := _ion_fx_for(tw)
		if fx == null:
			continue
		var at := Vector2(f.x, SY(f.y))
		if f.k == "ion_shell":
			var mz = merge_muzzle(tw)
			fx.launch(mz if mz != null else Vector2(tw.x, SY(tw.y) - 40), at, f.flight, Callable(), f.pw)
		else:
			fx.blast(at, f.r, f.pw)
			var to: Array[Vector2] = []
			for o in f.to:
				to.append(Vector2(o.x, SY(o.y) - body_lift(o)))
			if to.size():
				fx.fork(at, to, f.pw)
	if ion_fx != null and is_instance_valid(ion_fx):
		ion_fx.tick(dt * speed)


## Thunder Battery's charge-up glow, lightning balls and blasts (the game's "thunder_charge", "thunder_ball" and
## "thunder_blast" fx), drawn by one shared ThunderBatteryFX (its tower.json "fx") on top, in game time.
var thunder_fx: Node2D = null
func _sync_thunder(S: Run, speed: float, dt: float) -> void:
	for f: Dictionary in S.fx:
		if not (f.k in ["thunder_charge", "thunder_ball", "thunder_blast"]) or f.get("_b", false):
			continue
		f._b = true
		var tw: Tower = f.tw
		if thunder_fx == null or not is_instance_valid(thunder_fx):
			thunder_fx = _merge_fx_for(tw)
		if thunder_fx == null:
			continue
		var at := Vector2(f.get("x", tw.x), SY(f.get("y", tw.y)))
		if f.k == "thunder_charge":
			# the arcs start on the coils' tips (tower.json "charge_tips", nodes that turn with the turret), every frame
			var spec := MergeArt.resolve(tw)
			var tips: Array = spec.cfg.get("charge_tips", []) if not spec.is_empty() else []
			var where := func():
				if not S.towers.has(tw):
					return null
				var mz = merge_muzzle(tw)
				if mz == null:
					return null
				var pts: Array[Vector2] = []
				for n in tips:
					var q = merge_point(tw, str(n))
					if q != null:
						pts.append(q)
				return { at = mz, tips = pts }
			thunder_fx.charge(where, f.secs, f.pw)
		elif f.k == "thunder_ball":
			var mz = merge_muzzle(tw)
			var spec := MergeArt.resolve(tw)
			var lob := float(spec.cfg.get("lob_k", 0.12)) if not spec.is_empty() else 0.12
			thunder_fx.shoot(mz if mz != null else Vector2(tw.x, SY(tw.y) - 40), at, f.flight, f.pw, lob)
		else:
			thunder_fx.blast(at, f.r, f.pw)
	if thunder_fx != null and is_instance_valid(thunder_fx):
		thunder_fx.tick(dt * speed)


## Avalanche Mortar's frost charge, ice boulders, shatters and snow waves (the game's "ava_charge", "ava_boulder",
## "ava_shatter" and "ava_wave" fx), drawn by one shared AvalancheMortarFX (its tower.json "fx") on top, in game time.
## The wave follows the path itself (pos_at on each lane it rolls up), from the impact back toward spawn.
var ava_fx: Node2D = null
func _sync_avalanche(S: Run, speed: float, dt: float) -> void:
	for f: Dictionary in S.fx:
		if not (f.k in ["ava_charge", "ava_boulder", "ava_shatter", "ava_wave"]) or f.get("_b", false):
			continue
		f._b = true
		var tw: Tower = f.tw
		if ava_fx == null or not is_instance_valid(ava_fx):
			ava_fx = _merge_fx_for(tw)
		if ava_fx == null:
			continue
		var at := Vector2(f.get("x", tw.x), SY(f.get("y", tw.y)))
		var spec := MergeArt.resolve(tw)
		if f.k == "ava_charge":
			# the frost streams start on the crown crystals' tips (tower.json "charge_tips", nodes that turn with the turret)
			var tips: Array = spec.cfg.get("charge_tips", []) if not spec.is_empty() else []
			var where := func():
				if not S.towers.has(tw):
					return null
				var mz = merge_muzzle(tw)
				if mz == null:
					return null
				var pts: Array[Vector2] = []
				for n in tips:
					var q = merge_point(tw, str(n))
					if q != null:
						pts.append(q)
				return { at = mz, tips = pts }
			ava_fx.charge(where, f.secs, f.pw)
		elif f.k == "ava_boulder":
			var mz = merge_muzzle(tw)
			var lob := float(spec.cfg.get("lob_k", 0.45)) if not spec.is_empty() else 0.45
			ava_fx.shoot(mz if mz != null else Vector2(tw.x, SY(tw.y) - 40), at, f.flight, f.pw, lob, Vector2(tw.x, SY(tw.y)))
		elif f.k == "ava_shatter":
			ava_fx.shatter(at, f.r, f.pw)
		else:
			for ln in f.lanes:
				var lane := int(ln)
				var point_at := func(d: float) -> Vector2:
					var p: Vector2 = S.map.pos_at(maxf(0.0, d), lane)
					return Vector2(p.x, SY(p.y))
				ava_fx.wave(point_at, f.d0, f.len, f.spd, f.pw)
	if ava_fx != null and is_instance_valid(ava_fx):
		ava_fx.tick(dt * speed)


## Rime Cannon's ice-plasma balls, bursts and frozen patches (the game's "cryo_ball" and "cryo_burst" fx), drawn
## by one shared CryoCannonFX (its tower.json "fx") on top, in game time. A patch whose zone goes early (a reset)
## shatters at once.
var cryo_fx: Node2D = null
var cryo_patches := {} # patch id -> its zone Dictionary
func _sync_cryo(S: Run, speed: float, dt: float) -> void:
	for f: Dictionary in S.fx:
		if (f.k != "cryo_ball" and f.k != "cryo_burst") or f.get("_b", false):
			continue
		f._b = true
		var tw: Tower = f.tw
		if cryo_fx == null or not is_instance_valid(cryo_fx):
			cryo_fx = _merge_fx_for(tw)
			cryo_patches.clear()
		if cryo_fx == null:
			continue
		var at := Vector2(f.x, SY(f.y))
		if f.k == "cryo_ball":
			var mz = merge_muzzle(tw)
			cryo_fx.shoot(mz if mz != null else Vector2(tw.x, SY(tw.y) - 30), at, f.flight, Callable(), f.pw)
		else:
			cryo_fx.burst(at, f.r, f.pw)
			var z: Dictionary = f.zone
			cryo_patches[cryo_fx.patch(at, z.r, z.t, f.pw)] = z
	if cryo_fx == null or not is_instance_valid(cryo_fx):
		return
	for id in cryo_patches.keys():
		var z: Dictionary = cryo_patches[id]
		if z.t <= 0:
			cryo_patches.erase(id) # ran its time: the FX shatters it on its own clock
		elif S == null or not S.zones.has(z):
			cryo_fx.shatter(id)
			cryo_patches.erase(id)
	cryo_fx.tick(dt * speed)


## Rimeshard's shards, rime on enemies, their ice blocks and shatters (the game's "rime_shard" and "rime_shatter" fx
## and each enemy's rime stacks), drawn by one shared RimeshardFX on top, in game time.
var rime_fx: Node2D = null
func _sync_rime(S: Run, speed: float, dt: float) -> void:
	if S == null:
		return
	for f: Dictionary in S.fx:
		if (f.k != "rime_shard" and f.k != "rime_shatter") or f.get("_b", false):
			continue
		f._b = true
		var tw: Tower = f.tw
		if rime_fx == null or not is_instance_valid(rime_fx):
			rime_fx = _merge_fx_for(tw)
		if rime_fx == null:
			continue
		var e: Enemy = f.e
		if f.k == "rime_shard":
			var mz = merge_muzzle(tw)
			rime_fx.shoot(mz if mz != null else Vector2(tw.x, SY(tw.y) - 40), Vector2(e.x, SY(e.y) - body_lift(e)), f.flight, Callable(), f.pw)
		else:
			var to: Array = []
			for o in f.to:
				to.append(Vector2(o.x, SY(o.y) - body_lift(o)))
			rime_fx.shatter(Vector2(f.x, SY(f.y)), e.r * 0.9, f.pw, to, Callable(), e.get_instance_id())
	if rime_fx == null or not is_instance_valid(rime_fx):
		return
	for e: Enemy in S.enemies:
		if e.dead or (e.rime <= 0 and e.rime_frz <= 0):
			if e.has_meta("rime_frz"):
				e.remove_meta("rime_frz")
			continue
		var at := Vector2(e.x, SY(e.y))
		var id := e.get_instance_id()
		if e.rime_frz > 0:
			if not e.has_meta("rime_frz"):
				e.set_meta("rime_frz", true)
				rime_fx.freeze(id, at, e.rime_frz, e.r * 0.9)
			rime_fx.rime(id, at, 5, e.r * 0.9)
		else:
			if e.has_meta("rime_frz"):
				e.remove_meta("rime_frz")
			rime_fx.rime(id, at, e.rime, e.r * 0.9)
	rime_fx.tick(dt * speed)


## Starbolt's star bolts and their bursts (the game's "star_bolt" and "star_burst" fx), drawn by one shared
## StarboltFX on top, in game time.
var star_fx: Node2D = null
func _sync_star(S: Run, speed: float, dt: float) -> void:
	if S == null:
		return
	for f: Dictionary in S.fx:
		if (f.k != "star_bolt" and f.k != "star_burst") or f.get("_b", false):
			continue
		f._b = true
		var tw: Tower = f.tw
		if star_fx == null or not is_instance_valid(star_fx):
			star_fx = _merge_fx_for(tw)
		if star_fx == null:
			continue
		if f.k == "star_bolt":
			var mz = merge_muzzle(tw)
			star_fx.shoot(mz if mz != null else Vector2(tw.x, SY(tw.y) - 40), Vector2(f.x, SY(f.y) - body_lift(f.e)), f.flight, Callable(), f.pw, f.nova)
		elif f.nova:
			star_fx.supernova(Vector2(f.x, SY(f.y)), f.r, f.pw, f.linger, int(game.rime_cfg(tw, "nova_stars", 12)))
		else:
			star_fx.splash(Vector2(f.x, SY(f.y)), f.r, f.pw)
	if star_fx != null and is_instance_valid(star_fx):
		star_fx.tick(dt * speed)


## Fusion Torch's pops, overheat flares and the burning plasma pools they leave (the game's "torch_pop" and
## "torch_flare" fx), drawn by one shared FusionTorchFX (its tower.json "fx") on top, in game time. A pool whose zone
## goes early (a reset) is put out at once.
var torch_fx: Node2D = null
var torch_pools := {} # pool id -> its zone Dictionary
func _sync_torch(S: Run, speed: float, dt: float) -> void:
	if S == null:
		return
	for f: Dictionary in S.fx:
		if (f.k != "torch_pop" and f.k != "torch_flare") or f.get("_b", false):
			continue
		f._b = true
		var tw: Tower = f.tw
		if torch_fx == null or not is_instance_valid(torch_fx):
			torch_fx = _merge_fx_for(tw)
			torch_pools.clear()
			if torch_fx != null:
				torch_fx.set_ground(low) # the pools lie under the towers and enemies
		if torch_fx == null:
			continue
		var at := Vector2(f.x, SY(f.y))
		if f.k == "torch_pop":
			torch_fx.pop(at, f.r, f.pw)
		else:
			torch_fx.flare(at, f.r, f.pw)
			var z: Dictionary = f.zone
			torch_pools[torch_fx.pool(at, z.r, z.t, f.pw)] = z
	if torch_fx == null or not is_instance_valid(torch_fx):
		return
	for id in torch_pools.keys():
		var z: Dictionary = torch_pools[id]
		if z.t <= 0:
			torch_pools.erase(id) # ran its time: the FX lets it cool on its own clock
		elif not S.zones.has(z):
			torch_fx.douse(id)
			torch_pools.erase(id)
	torch_fx.tick(dt * speed)
## Cryo Lance's freezes and jumps (the game's "cryo_freeze" and "cryo_jump" fx), drawn by one shared CryoLanceFX
## (its tower.json "fx") on top, stepped in game time.
var cryo_lance_fx: Node2D = null
func _sync_cryo_lance(S: Run, speed: float, dt: float) -> void:
	if S == null:
		return
	for f: Dictionary in S.fx:
		if (f.k != "cryo_freeze" and f.k != "cryo_jump") or f.get("_b", false):
			continue
		f._b = true
		if cryo_lance_fx == null or not is_instance_valid(cryo_lance_fx):
			cryo_lance_fx = _merge_fx_for(f.tw)
		if cryo_lance_fx == null:
			continue
		if f.k == "cryo_freeze":
			cryo_lance_fx.freeze(Vector2(f.x, SY(f.y)), f.froze, f.dur, f.boss)
		else:
			var o = f.to
			cryo_lance_fx.jump(Vector2(f.x, SY(f.y)), Vector2(o.x, SY(o.y)))
	if cryo_lance_fx != null and is_instance_valid(cryo_lance_fx):
		cryo_lance_fx.tick(dt * speed)


## The glow at Rimeshard's crystal tip (tower.json "heat_node", not keyed by any clip) builds up under sustained fire
## and fades when it stops.
func _rime_heat(t: Tower, spec: Dictionary, gdt: float) -> void:
	var v = t.get_meta("view") if t.has_meta("view") else null
	if not (v is MERGE_VIEW) or not is_instance_valid(v) or v.model == null:
		return
	var n: Node3D = v.get_meta("heat_n") if v.has_meta("heat_n") else null
	if n == null:
		n = v.model.find_child(str(spec.cfg.get("heat_node", "HeatGlow")), true, false)
		if n == null:
			return
		v.set_meta("heat_n", n)
	var heat: float = v.get_meta("heat", 0.0)
	if t.shot_at != v.get_meta("heat_st", -1.0):
		v.set_meta("heat_st", t.shot_at)
		heat = minf(1.0, heat + 0.2)
	heat = maxf(0.0, heat - gdt * 0.35)
	v.set_meta("heat", heat)
	n.scale = Vector3.ONE * lerpf(0.001, 1.0, heat)


## A merge's shared 2D board FX scene (tower.json "fx", next to its GLB), added to top.
var _merge_fx_scene := {} # folder -> PackedScene (or null)
func _merge_fx_for(t: Tower) -> Node2D:
	var spec := MergeArt.resolve(t)
	if spec.is_empty():
		return null
	var dir := str(spec.glb).get_base_dir()
	if not _merge_fx_scene.has(dir):
		var p := dir.path_join(str(spec.cfg.get("fx", "")))
		_merge_fx_scene[dir] = load(p) if spec.cfg.has("fx") and ResourceLoader.exists(p) else null
	if _merge_fx_scene[dir] == null:
		return null
	var n: Node2D = _merge_fx_scene[dir].instantiate()
	top.add_child(n)
	return n


func _clear_merge_view(t: Tower) -> void:
	var v = t.get_meta("view") if t.has_meta("view") else null
	if (v is Live3D.LiveTower or v is MERGE_VIEW) and is_instance_valid(v):
		v.queue_free()
		t.remove_meta("view")
	if t.has_meta("merge_reuse"):
		t.remove_meta("merge_reuse")


func _merge_model(t: Tower) -> bool:
	var v = t.get_meta("view") if t.has_meta("view") else null
	return (v is Live3D.LiveTower or v is MERGE_VIEW) and is_instance_valid(v)


## A merge GLB in its own smooth render (Merge3D), the default look (the shared Live3D layer is the style test's).
## (preloaded, like the beacon's view, so the board doesn't depend on the editor's class list)
const MERGE_VIEW := preload("res://scripts/board/merge_3d.gd")
func _sync_merge_smooth(S: Run, t: Tower, spec: Dictionary, speed: float, dt: float) -> void:
	var v = t.get_meta("view") if t.has_meta("view") else null
	var want := "%s@%s" % [spec.glb, spec.scale]
	if v == null or not is_instance_valid(v) or not v is MERGE_VIEW or str(v.get_meta("glb", "")) != want:
		if v and is_instance_valid(v):
			v.queue_free()
		var m = MERGE_VIEW.new()
		m.scale = Vector2(1 / PX, 1 / PX)
		m.position = Vector2(t.x, SY(t.y) + FOOT)
		if not m.setup(spec):
			m.free()
			if t.has_meta("view"):
				t.remove_meta("view")
			return
		m.set_meta("glb", want)
		m.set_meta("st", t.shot_at)
		_pixelate(m.get_node_or_null("Pic"))
		units.add_child(m)
		if blend():
			MapLight.light(m.vp, blend())
		t.set_meta("view", m)
		v = m
	var s = v
	_seen(s)
	s.position = Vector2(t.x, SY(t.y) + FOOT)
	s.set_speed(speed)
	s.modulate = Color("#666677") if t.stun_t > 0 else (Color("#c9a8ff") if t.curse_t > 0 else Color.WHITE)
	t.set_meta("merge_reuse", spec.reuse)
	s.set_look(spec.colors, spec.body)
	var e = t.last_target
	var aim = null
	if e != null and not e.dead and S.enemies.has(e):
		aim = Vector2(e.x, e.y)
	elif t.hit_at != null:
		aim = t.hit_at
	if aim != null and t.stun_t <= 0:
		s.aim(Vector2(aim.x - t.x, SY(aim.y) - SY(t.y)))
	if t.shot_at != s.get_meta("st"):
		s.set_meta("st", t.shot_at)
		s.shoot(1.0 / game.merge_clip_k(t), "supernova" if t.star and t.nova_at == t.shot_at else "")
	s.tick(dt * speed)


func _sync_merge_live(S: Run, t: Tower, spec: Dictionary, speed: float) -> void:
	var v = t.get_meta("view") if t.has_meta("view") else null
	if v == null or not is_instance_valid(v) or not v is Live3D.LiveTower or str(v.get_meta("glb", "")) != str(spec.glb):
		if v and is_instance_valid(v):
			v.queue_free()
		var lt := Live3D.LiveTower.new()
		lt.position = Vector2(t.x, SY(t.y) + FOOT)
		lt.set_meta("glb", spec.glb)
		units.add_child(lt)
		# tower.json "wide" is the same pixel measure as a base turret; 0.5 is TowerData.turret_scale's default
		var wide := float(spec.cfg.get("wide", 52.0)) * 0.5 / PX
		if not lt.setup_merge(live, str(spec.glb), spec.cfg, wide, float(spec.scale)):
			lt.queue_free()
			if t.has_meta("view"):
				t.remove_meta("view")
			return
		lt.set_meta("st", t.shot_at)
		t.set_meta("view", lt)
		v = lt
	var s: Live3D.LiveTower = v
	_seen(s)
	s.position = Vector2(t.x, SY(t.y) + FOOT)
	s.set_speed(speed)
	t.set_meta("merge_reuse", spec.reuse)
	s.set_merge_look(spec.colors, spec.body)
	var e = t.last_target
	var aim = null
	if e != null and not e.dead and S.enemies.has(e):
		aim = Vector2(e.x, e.y)
	elif t.hit_at != null:
		aim = t.hit_at
	if aim != null and t.stun_t <= 0:
		s.aim(Vector2(aim.x - t.x, SY(aim.y) - SY(t.y)))
	if t.shot_at != s.get_meta("st"):
		s.set_meta("st", t.shot_at)
		s.shoot()


## A turning turret tower drawn live from its own model (Merge3D, in its own smooth render, through the same crisp
## pixel shader as the sprites), so it turns to the exact angle of its target instead of the baked sprite's 16
## facings: {glb, cfg, width} from its art_src folder's tower.json, or {} for a tower that keeps its baked sprite
## (one that doesn't turn, "dirs": 1, like the Tesla Coil and the Hero Shrine, or one with no model).
var _turret_specs := {} # TowerData -> spec
func _turret_spec(d: TowerData) -> Dictionary:
	if _turret_specs.has(d):
		return _turret_specs[d]
	var spec := {}
	var dir := Live3D.tower_dir(d)
	if dir != "":
		var cfg = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("tower.json")))
		if cfg is Dictionary and int(cfg.get("dirs", 16)) > 1 and str(cfg.get("yaw", "")) != "":
			# the baked sprite showed tower.json "wide" frame pixels at turret_scale board pixels each
			spec = { glb = dir.path_join(str(cfg.model)), cfg = cfg, width = float(cfg.get("wide", 52.0)) * d.turret_scale }
	_turret_specs[d] = spec
	return spec


func _sync_turret_smooth(S: Run, t: Tower, d: TowerData, speed: float, dt: float) -> void:
	var spec := _turret_spec(d)
	var v = t.get_meta("view") if t.has_meta("view") else null
	if v == null or not is_instance_valid(v) or not v is MERGE_VIEW:
		if v and is_instance_valid(v):
			v.queue_free()
		var m = MERGE_VIEW.new()
		m.scale = Vector2(1 / PX, 1 / PX)
		m.position = Vector2(t.x, SY(t.y) + FOOT)
		if not m.setup(spec):
			m.free()
			_turret_specs[d] = {} # the model doesn't load: this tower keeps its baked sprite
			if t.has_meta("view"):
				t.remove_meta("view")
			return
		m.set_meta("st", t.shot_at)
		_pixelate(m.get_node_or_null("Pic"))
		units.add_child(m)
		if blend():
			MapLight.light(m.vp, blend())
		t.set_meta("view", m)
		if live:
			live.cut(m)
		v = m
	var s = v
	_seen(s)
	s.position = Vector2(t.x, SY(t.y) + FOOT)
	s.modulate = Color("#666677") if t.stun_t > 0 else (Color("#c9a8ff") if t.curse_t > 0 else Color.WHITE)
	s.set_look([PathTint.colors(t)], Color.WHITE) # path colours on its accent zones, as on the baked sprite
	# the beam's target, or else where the last shot went (a cannon has no held target)
	var e = t.last_target
	var aim = null
	if e != null and not e.dead and S.enemies.has(e):
		aim = Vector2(e.x, e.y)
	elif not t.beam and t.hit_at != null:
		aim = t.hit_at
	if aim != null and t.stun_t <= 0:
		s.aim(Vector2(aim.x - t.x, SY(aim.y) - SY(t.y)))
	if t.shot_at != s.get_meta("st"):
		s.set_meta("st", t.shot_at)
		s.shoot()
	s.tick(dt * speed)
	if t.beam:
		_laser_beam(S, t, d)


## Where a turret tower's beam starts on the board: its muzzle in the facing it shows.
func turret_muzzle_at(t: Tower, d: TowerData) -> Vector2:
	var lv = t.get_meta("view") if t.has_meta("view") else null
	if lv is Live3D.LiveTower and is_instance_valid(lv):
		return lv.muzzle_at()
	if lv is MERGE_VIEW and is_instance_valid(lv) and lv.muzzle != null:
		return lv.position + lv.muzzle_at() * lv.scale
	var s: AnimatedSprite2D = t.get_meta("view") if t.has_meta("view") else null
	var face: int = s.get_meta("face") if s and is_instance_valid(s) else 0
	var sc := d.turret_scale / PX
	var off := -d.turret_foot + Vector2(0, FOOT / sc)
	return Vector2(t.x, SY(t.y)) + (off + d.turret_muzzle[face]) * sc


## On a free-build map, the tower being placed follows the pointer as a ghost: green where it can go (gold if the
## hero has to walk there first), red where it can't.
func _sync_ghost(S: Run) -> void:
	var show := false
	var show_beacon := false
	if S != null and S.hero != null and S.map != null and game.free_build() and S.build != "" and S.hover != null and S.hero.ko <= 0:
		var hv: Vector2i = S.hover
		var fr := _frames_of(S.build)
		if S.build == "beacon" and BEACON_VIEW.available() and game.tower_at(hv.x, hv.y) == null:
			# the Rift Beacon's ghost is its live model, with its aura ring showing the buff range where it would go
			if beacon_ghost == null or not is_instance_valid(beacon_ghost):
				beacon_ghost = BEACON_VIEW.new()
				beacon_ghost.scale = Vector2(1 / PX, 1 / PX)
				units.add_child(beacon_ghost)
				beacon_ghost.setup(low, DB.towers.beacon.range)
			var bp := game.cell_pos(hv.x, hv.y)
			var bok := game.build_problem(hv.x, hv.y, S.build) == ""
			beacon_ghost.position = Vector2(bp.x, SY(bp.y) + FOOT)
			beacon_ghost.ring_at = Vector2(bp.x, SY(bp.y))
			beacon_ghost.modulate = Color(1, 0.35, 0.4, 0.6) if not bok else (Color(0.55, 1, 0.65, 0.75) if game.in_build_range(hv.x, hv.y) else Color(1, 0.85, 0.45, 0.7))
			show_beacon = true
			fr = null
		if fr != null and game.tower_at(hv.x, hv.y) == null:
			if ghost == null:
				ghost = AnimatedSprite2D.new()
				ghost.centered = false
				ghost.scale = Vector2(1 / PX, 1 / PX)
				units.add_child(ghost)
			var d: TowerData = DB.towers[S.build]
			if d.turret != null:
				fr = d.turret
			if ghost.sprite_frames != fr:
				ghost.sprite_frames = fr
				ghost.play("idle_%d" % (TURRET_REST * d.turret_muzzle.size() / 16) if d.turret != null else "idle")
			var p := game.cell_pos(hv.x, hv.y)
			var ok := game.build_problem(hv.x, hv.y, S.build) == ""
			ghost.position = Vector2(p.x, SY(p.y))
			if d.turret != null:
				var sc := d.turret_scale / PX
				ghost.scale = Vector2(sc, sc)
				ghost.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
				ghost.offset = -d.turret_foot + Vector2(0, FOOT / sc)
			else:
				ghost.scale = Vector2(d.sprite_scale / PX, d.sprite_scale / PX)
				ghost.texture_filter = CanvasItem.TEXTURE_FILTER_PARENT_NODE
				ghost.offset = Vector2(-24, -d.foot_y + FOOT * PX / d.sprite_scale)
			ghost.modulate = Color(1, 0.35, 0.4, 0.6) if not ok else (Color(0.55, 1, 0.65, 0.75) if game.in_build_range(hv.x, hv.y) else Color(1, 0.85, 0.45, 0.7))
			show = true
	if ghost != null:
		ghost.visible = show
	if beacon_ghost != null and is_instance_valid(beacon_ghost):
		beacon_ghost.visible = show_beacon


## Piercing Shot's path while it's aimed: a band as wide as what it hits (Game.pierce_line: an enemy is hit when its
## body touches the band), from the hero to where it leaves the visible map, and a ring on each enemy in it.
func _pierce_band(g: Node2D, S: Run, h: Hero) -> void:
	var a := h.ab
	var from := h.pos()
	var u: Vector2 = S.pointer - from
	if u.length() < 1:
		return
	u = u.normalized()
	var w := a.w * (3.0 if a.rail else 1.0)
	# how far until the shot leaves the board's view
	var v := Game.VIEW
	var reach := 4000.0
	if u.x > 0.001:
		reach = minf(reach, (v.end.x - from.x) / u.x)
	elif u.x < -0.001:
		reach = minf(reach, (v.position.x - from.x) / u.x)
	if u.y > 0.001:
		reach = minf(reach, (v.end.y - from.y) / u.y)
	elif u.y < -0.001:
		reach = minf(reach, (v.position.y - from.y) / u.y)
	reach = maxf(reach, 0.0)
	var n := Vector2(-u.y, u.x) * w
	var to := from + u * reach
	var gold := hx(0xffd36e)
	g.draw_colored_polygon(PackedVector2Array([from + n, to + n, to - n, from - n]), ca(gold, 0.3))
	# a dark line under each bright edge, so the band reads on light ground
	for side in [n, -n]:
		_line(g, from + side, to + side, Color(0.08, 0.04, 0.14, 0.6), 4)
		_line(g, from + side, to + side, gold, 2)
	_line(g, from + n, from - n, gold, 2)
	for e: Enemy in game.pierce_line(h, a, S.pointer):
		_ring(g, e.pos(), e.r + 4, hx(0xff5d6c, 0.95), 2)


## Air Strike being aimed by hand: the exact trail it lays (its reach and width, toward the cursor) and a ring on
## every enemy it would catch.
func _strike_band(g: Node2D, S: Run, h: Hero) -> void:
	var a := h.ab
	var from := h.pos()
	var u: Vector2 = S.pointer - from
	if u.length() < 1:
		return
	u = u.normalized()
	var n := Vector2(-u.y, u.x) * a.w
	var to := from + u * a.r
	var wind := hx(0x9af0ff)
	g.draw_colored_polygon(PackedVector2Array([from + n, to + n, to - n, from - n]), ca(wind, 0.28))
	for side in [n, -n]:
		_line(g, from + side, to + side, Color(0.08, 0.04, 0.14, 0.6), 4)
		_line(g, from + side, to + side, wind, 2)
	_line(g, from + n, from - n, wind, 2)
	_line(g, to + n, to - n, wind, 2)
	for e: Enemy in game.strike_line(h, a, S.pointer):
		_ring(g, e.pos(), e.r + 4, hx(0xff5d6c, 0.95), 2)


## The outline of the build spot a tower standing at p fills: the diamond of a map's snap lattice, else the square.
func _snap_shape(p: Vector2) -> PackedVector2Array:
	var S := _S()
	if S.map.snap_lattice:
		var foot := p + Vector2(0, Game.FOOT_DY)
		var ij: Vector2 = S.map.lattice_ij(foot)
		var c: Vector2 = S.map.lattice_pt(roundf(ij.x), roundf(ij.y))
		var ha: Vector2 = S.map.snap_a * 0.47
		var hb: Vector2 = S.map.snap_b * 0.47
		return PackedVector2Array([c - ha - hb, c + ha - hb, c + ha + hb, c - ha + hb])
	var r := _snap_square(p)
	return PackedVector2Array([r.position, Vector2(r.end.x, r.position.y), r.end, Vector2(r.position.x, r.end.y)])


func _outline(g: CanvasItem, pts: PackedVector2Array, col: Color, w: float) -> void:
	var loop := pts.duplicate()
	loop.append(pts[0])
	g.draw_polyline(loop, col, w)


## The grid square a tower standing at p fills on a free-build map: the snap grid square its foot is in (the same
## squares Game.snap_cell picks from), a hair inside the grid lines.
func _snap_square(p: Vector2) -> Rect2:
	var g := Game.BUILD_SNAP
	var mid := Vector2((floorf(p.x / g) + 0.5) * g, (floorf(p.y / g) + 0.5) * g + Game.FOOT_DY)
	var half := g / 2.0 - 1.0
	return Rect2(mid.x - half, mid.y - half, half * 2, half * 2)


## The build mask as a faint green wash over the ground where towers can go (made once per map).
func _build_wash(m: MapInfo) -> ImageTexture:
	if m.has_meta("wash"):
		return m.get_meta("wash")
	var img := Image.create(m.build_w, m.build_h, false, Image.FORMAT_RGBA8)
	for j in m.build_h:
		for i in m.build_w:
			if m.build_mask[j * m.build_w + i] == 0:
				img.set_pixel(i, j, Color(0.37, 0.89, 0.6, 0.22))
	var tex := ImageTexture.create_from_image(img)
	m.set_meta("wash", tex)
	return tex


func _beam_sprite(frames: SpriteFrames) -> AnimatedSprite2D:
	var b := AnimatedSprite2D.new()
	b.sprite_frames = frames
	b.centered = false
	b.offset = Vector2(-24, -25.5)
	b.play("beam")
	top.add_child(b)
	return b


## A beam sprite stretched and turned between two screen points.
func _stretch(b: AnimatedSprite2D, a: Vector2, z: Vector2, width: float) -> void:
	b.position = (a + z) / 2
	b.rotation = (z - a).angle() - PI / 2
	b.scale = Vector2(width / PX, a.distance_to(z) / BEAM_LEN)


## The laser's beam runs from its orb to its target and thickens as it heats up on one target.
func _laser_beam(S: Run, t: Tower, d: TowerData) -> void:
	var e = t.last_target
	var on: bool = e != null and not e.dead and t.stun_t <= 0 and S.time - t.fired_at < 0.35 and S.enemies.has(e)
	if not on or not d.frames.has_animation("beam"):
		return
	# the beam sprite is freed whenever a frame goes by without it, so check before typing it
	var old = t.get_meta("beam") if t.has_meta("beam") else null
	var b: AnimatedSprite2D = old if is_instance_valid(old) else null
	if b == null:
		b = _beam_sprite(d.frames)
		t.set_meta("beam", b)
	_seen(b)
	b.speed_scale = 1.0
	var from := turret_muzzle_at(t, d) if d.turret != null and not d.turret_muzzle.is_empty() else Vector2(t.x, SY(t.y) - muzzle_lift(t))
	_stretch(b, from, Vector2(e.x, SY(e.y) - body_lift(e)), 1 + 0.6 * minf(1, t.stacks / maxf(1, t.ramp_max)))


# The hero walks while moving, fires toward its target and idles otherwise. A hero with a 3D model (HeroData.model_dir)
# is drawn live by Hero3D, turned to the exact angle; a sprite hero uses 8 facings. The facing only
# changes once the direction is clearly past the edge of its sector, so walking along a diagonal never flickers.
# Shooting on the move keeps the legs walking: the hero faces the target and the walk plays backwards when
# it is backing away, so the feet never slide.
func _sync_hero(S: Run, dt: float, speed: float) -> void:
	_sync_grade()
	var h: Hero = S.hero if S else null
	var live3d := h != null and h.data.model_dir != "" # drawn live from its 3D model: no sprite sheet at all
	if h == null or h.ko > 0 or S.over or (h.data.frames == null and not live3d):
		if hero_spr and is_instance_valid(hero_spr):
			hero_spr.visible = false
			if h == null:
				hero_spr.queue_free()
				hero_spr = null
		if hero_3d and is_instance_valid(hero_3d):
			hero_3d.visible = false
			if h == null:
				hero_3d.queue_free()
				hero_3d = null
		# knocked out, gone or the run is over: a beam in flight ends at once
		_drop_beam(h == null)
		return
	# split-layer heroes draw a gun-less body here and the gun as its own layer (see _sync_hero_gun)
	var split: bool = h.data.gun != null and h.data.body_frames != null and h.data.model_dir == ""
	var sf: SpriteFrames = null if live3d else (h.data.body_frames if split else h.data.frames)
	var s := hero_spr
	if s == null or not is_instance_valid(s) or s.sprite_frames != sf or s.get_meta("hero", "") != h.data.id \
			or (live3d and (hero_3d == null or not is_instance_valid(hero_3d))):
		if s and is_instance_valid(s):
			s.queue_free()
		# a 3D hero's anchor is an empty sprite (no sheet): it only carries the position; the live model shows
		s = AnimatedSprite2D.new()
		s.sprite_frames = sf
		s.centered = false
		if not live3d:
			var a: float = h.data.art_scale
			s.scale = Vector2(a / PX, a / PX)
			if a != 1.0:
				s.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
			# frames are 48px (feet on row 43) or bigger with the feet the same distance from the bottom edge
			# (in board pixels, so 10 texture pixels on a 0.5-scale rendered hero)
			var fs := sf.get_frame_texture("idle_4", 0).get_size()
			s.offset = Vector2(-fs.x / 2, -fs.y + (48 - HERO_FEET + 3 * PX) / a)
		s.set_meta("hero", h.data.id)
		units.add_child(s)
		hero_spr = s
		hero_state = { sector = 2, lx = h.x, ly = h.y, move_t = 0.0, fired = h.atk_at, anim = "", shot = false, face = 4, mv = Vector2.ZERO,
			ab_at = h.ab_at, burst_at = h.burst_at, stream_at = h.stream_at }
		s.animation_finished.connect(func(): hero_state.anim = "")
		if not live3d:
			s.play("idle_4")
		if hero_3d and is_instance_valid(hero_3d):
			hero_3d.queue_free()
		hero_3d = null
		_drop_beam(true)
		h.beam_3d = false
		if live3d:
			hero_3d = Hero3D.new()
			hero_3d.scale = Vector2(1 / PX, 1 / PX)
			units.add_child(hero_3d)
			# unified style: the hero stands in the board's one pixel camera with the towers. Off: his own smooth viewport.
			if live:
				hero_3d.setup(h.data.model_dir, 26.0, live.rig, Live3D.PER)
			else:
				hero_3d.setup(h.data.model_dir)
				if blend():
					MapLight.light(hero_3d.vp, blend())
			_hero_filter()
			hero_3d.face(PI / 2, true)
			# Gale's Air Stream: a beam from the shield to the screen edge, drawn over the board (see BeamLayer)
			if BeamLayer.fits(hero_3d):
				beam_layer = BeamLayer.new()
				world.add_child(beam_layer)
				world.move_child(beam_layer, units.get_index() + 1)
				beam_layer.setup(hero_3d, Vector2(W, VH), PX)
				h.beam_3d = true
	var st := hero_state
	s.visible = true
	var mx: float = h.x - st.lx
	var my: float = h.y - st.ly
	st.lx = h.x
	st.ly = h.y
	if Vector2(mx, my).length() > 0.01:
		# how fast it really walks, in board units per game second (smoothed), for the 3D walk's pace
		st.gv = lerpf(st.get("gv", h.speed), Vector2(mx, my).length() / maxf(0.0001, dt * speed), 0.3)
		st.move_t = 0.12
		st.mv = Vector2(mx, my * K).normalized()
	else:
		st.move_t -= dt * speed
	var moving: bool = st.move_t > 0
	# keep facing the target between shots, so walking and shooting doesn't flip back and forth
	var firing := S.time - h.atk_at < maxf(0.25, minf(h.rate, 1.0) + 0.15)
	# the Vanguard turns to the enemy it brings its Shield Slam down on, Gale to the one it blasts with Air Stream
	# (their ability casts, see Game.cast_ability)
	# (Gale holds still on its target through the whole air_beam_cast, so the shield stays on the beam)
	var slamming := h.ab.id in ["slam", "stream"] and S.time - h.ab_at < (1.5 if h.beam_3d else 1.1)
	# face the target while shooting, else the way it's walking (on screen, so the tilt counts)
	var v := Vector2.ZERO
	if slamming and h.ab.id == "stream" and h.stream_dir != Vector2.ZERO:
		v = Vector2(h.stream_dir.x, h.stream_dir.y * K) # Air Strike: the way it was aimed as it cast
	elif firing or slamming or (h.aim_live and not moving):
		v = Vector2(h.aim_x - h.x, (h.aim_y - h.y) * K)
	elif moving:
		v = Vector2(mx, my * K)
	if v != Vector2.ZERO:
		var ang := v.angle()
		var cur: float = st.sector * PI / 4
		var off := absf(fposmod(ang - cur + PI, TAU) - PI)
		if off > PI / 8 + 0.14:
			st.sector = posmod(int(round(ang / (PI / 4))), 8)
	var face: int = FACE_COL[st.sector]
	var shot_now := false
	if h.atk_at != st.fired:
		shot_now = true
		st.fired = h.atk_at
		st.shot = true
		st.kick = 1.0
		if not moving and not split and not live3d:
			st.anim = "fire"
			s.play("fire_%d" % face)
	if moving and st.anim == "fire":
		st.anim = "" # started walking mid-shot: the legs take over
	var want: String = "fire" if st.anim == "fire" else ("walk" if moving else "idle")
	var k := "%s_%d" % [want, face]
	# turning keeps the step it was on, so the walk cycle doesn't restart
	if not live3d and s.animation != k:
		var at := s.frame if String(s.animation).begins_with(want) else 0
		s.play(k)
		s.set_frame_and_progress(mini(at, s.sprite_frames.get_frame_count(k) - 1), 0.0)
	# the walk cycle keeps pace with the hero's real speed; firing keeps up with fast attackers
	var m := 1.0
	if want == "walk":
		m = clampf(h.speed / 145, 0.6, 1.6)
		# backing away from what it's shooting at: step backwards (a 3D hero faces the exact angle, not a sector)
		var faced := v.normalized() if live3d and v != Vector2.ZERO else Vector2.from_angle(st.sector * PI / 4)
		if firing and st.mv.dot(faced) < -0.3:
			m = -m
	elif want == "fire":
		m = maxf(1, 0.25 / maxf(0.05, h.rate))
	s.speed_scale = speed * m
	s.position = Vector2(h.x, SY(h.y) + 0.0005)
	st.face = face
	if hero_3d and is_instance_valid(hero_3d):
		# the live model turns to the exact angle (of the target while shooting), not just the 8 facings
		hero_3d.visible = true
		hero_3d.position = s.position
		hero_3d.place_now()
		if v != Vector2.ZERO:
			hero_3d.face(v.angle())
		if want == "walk":
			# long strides at a steady pace (see Hero3D.move)
			hero_3d.move(st.get("gv", h.speed) * PX, speed, m < 0, firing)
		elif h.ab_at != st.ab_at and hero_3d.ap.has_animation(_ability_clip(h)):
			hero_3d.cast(_ability_clip(h), speed)
		elif h.burst_at != st.burst_at and hero_3d.ap.has_animation("bulwark_burst"):
			hero_3d.cast("bulwark_burst", speed)
		elif h.ab.id == "bulwark" and h.shield_t > 0 and hero_3d.anims.has("hold"):
			# braced behind the Bulwark Shield for as long as it lasts (it keeps hitting, without the swing)
			hero_3d.play("hold", speed)
		elif shot_now and h.data.spells:
			hero_3d.cast(cast_clip(h.cast_key), speed)
		elif shot_now:
			hero_3d.play("fire", speed * m)
		elif want == "fire" or firing or h.aim_live:
			# between shots (and while lining one up) the gun stays raised on the target
			hero_3d.aim()
		elif want == "idle" and hero_3d.anims.has("block") and (h.hold or S.enemies.any(func(e): return e.blocked and not e.dead)):
			# holding position (H) or holding enemies back: braced behind the shield
			hero_3d.play("block", speed)
		else:
			hero_3d.play(want, speed * m)
	if h.ab_at != st.ab_at:
		st.beamed = false
	st.ab_at = h.ab_at
	st.burst_at = h.burst_at
	# Air Strike: the shield slams down once, as air_strike crosses its release (0.60 s in, by the clip's own time, so it
	# lines up with the pose whatever the speed), the trail laid the way it was aimed as it cast and locked there; it
	# blasts after the ability's delay and that sets off the game's hit (Game.strike_blast). The older Air Stream beam
	# (air_beam_cast) works the same way. If the clip didn't play (cast on the move), it goes when the game lets go.
	if beam_layer and is_instance_valid(beam_layer):
		beam_layer.tick(dt * speed)
		if not st.get("beamed", true):
			var clip := _ability_clip(h)
			var rel := float(hero_3d.cfg.get("release", {}).get(clip, 0.4))
			var crossed := hero_3d.ap.current_animation == clip and hero_3d.ap.current_animation_position >= rel
			if crossed or h.stream_at != st.get("stream_at", h.stream_at):
				st.beamed = true
				if clip == "air_strike":
					var a: Ability = h.ab
					beam_layer.strike_at(h.stream_dir, K, a.w, a.dur, func(): game.strike_blast(h, h.strike))
				else:
					var aim := Vector2(h.aim_x - h.x, h.aim_y - h.y)
					beam_layer.fire(aim.normalized() if aim != Vector2.ZERO and crossed else h.stream_dir, K)
	st.stream_at = h.stream_at
	_sync_hero_gun(S, h, s, firing, dt, speed)


## The model clip each ability plays as it is cast (the Vanguard's and Gale's models). Abilities not listed have none.
const ABILITY_CLIP := { slam = "shield_slam", bulwark = "bulwark", whirl = "shield_slam", stream = "bash" }


## This hero's cast clip: Air Strike plays air_strike on a model that has it (the slam lays the trail), else the older
## air_beam_cast (a beam from the shield).
func _ability_clip(h: Hero) -> String:
	if h.ab.id == "stream" and h.beam_3d:
		return "air_strike" if BeamLayer.can_strike(hero_3d) else "air_beam_cast"
	return ABILITY_CLIP.get(h.ab.id, "")


## Ends the beam in flight, and an Air Strike's trail waiting to blast (cancelled: its signal never comes). A knocked
## out Gale's strike still lands on the game's own timer, as abilities always have; `free` (the hero is gone) also
## calls the hit off and removes the layer.
func _drop_beam(free: bool) -> void:
	if beam_layer and is_instance_valid(beam_layer):
		if free and beam_layer.strike and is_instance_valid(beam_layer.strike) and game and game.S and game.S.hero:
			game.cancel_strike(game.S.hero)
		beam_layer.stop()
		if free:
			beam_layer.queue_free()
			beam_layer = null


## The Wizard model's clip for a spell (its runes, e.g. "fire+water"): one element casts cast_<element>, the same
## element twice its _strong version, three (an ultimate) cast_ultimate, and a combination the cast of its first
## element in the element order (rune keys are already in that order).
static func cast_clip(key: String) -> String:
	var els := key.split("+")
	if els.size() >= 3:
		return "cast_ultimate"
	if els.size() == 2 and els[0] == els[1]:
		return "cast_%s_strong" % els[0]
	return "cast_%s" % els[0]


## Split-layer heroes: the body keeps its 8 facings while the gun and arms turn freely to the exact angle of the
## target (along the body's facing when not shooting). The gun sits at the facing's shoulder point, kicks
## back on each shot, flips so it is never upside down, and goes behind the body when aiming up.
func _sync_hero_gun(S: Run, h: Hero, s: AnimatedSprite2D, firing: bool, dt: float, speed: float) -> void:
	var d := h.data
	var g := hero_gun
	if d.gun == null or s.sprite_frames != d.body_frames:
		if g and is_instance_valid(g):
			g.queue_free()
		hero_gun = null
		return
	var st := hero_state
	if g == null or not is_instance_valid(g) or g.get_parent() != s:
		g = Sprite2D.new()
		g.texture = d.gun
		g.centered = false
		g.offset = -d.gun_pivot
		s.add_child(g)
		hero_gun = g
		st.gun_ang = st.sector * PI / 4
	var face: int = st.face
	var sh := Vector2(32, 39)
	if face < d.shoulder.size():
		sh = d.shoulder[face]
	# ride the body's bob: the frame on screen, counted idle frames first, then walk frames
	var sf := s.sprite_frames
	var per := sf.get_frame_count("idle_%d" % face) + sf.get_frame_count("walk_%d" % face)
	var row := s.frame
	if String(s.animation).begins_with("walk"):
		row += sf.get_frame_count("idle_%d" % face)
	var bi := face * per + row
	if bi < d.body_bob.size():
		sh += d.body_bob[bi]
	var base := s.offset + sh
	# not shooting: carry the gun at the facing's low-ready slant, so it only turns when the body does
	var want: float = st.sector * PI / 4
	if face < d.carry.size():
		want = deg_to_rad(d.carry[face])
	var kick: float = st.get("kick", 0.0)
	if kick >= 1.0:
		# a new shot: remember who it was at, so the gun can follow them until the next one
		st.aim_e = null
		var best := 30.0
		for e: Enemy in S.enemies:
			var dd := Vector2(e.x - h.aim_x, e.y - h.aim_y).length()
			if dd < best:
				best = dd
				st.aim_e = e
	if firing:
		var to := Vector2(h.aim_x, SY(h.aim_y) - 12.0)
		var e: Enemy = st.get("aim_e")
		if e != null and is_instance_valid(e) and not e.dead and S.enemies.has(e):
			to = Vector2(e.x, SY(e.y) - body_lift(e))
		var v := to - (s.position + base / PX)
		if v.length() > 1:
			want = v.angle()
	if kick >= 1.0 and firing:
		st.gun_ang = want # the shot leaves along the gun, so snap onto the target as it fires
	else:
		st.gun_ang = lerp_angle(st.gun_ang, want, 1 - exp(-20 * dt * speed))
	var ang: float = st.gun_ang
	g.rotation = ang
	# pointing up or down the screen points into the board's tilt, so the gun looks shorter there
	g.scale = Vector2(lerpf(1.0, K, sin(ang) * sin(ang)), -1 if cos(ang) < -0.01 else 1)
	g.position = base - Vector2.from_angle(ang) * 2.0 * kick
	g.show_behind_parent = sin(ang) < -0.35
	st.kick = maxf(0, kick - dt * speed / 0.09)


const BULLET_SPEED := 750.0 # board units per second
## Rounds drawn pointing right (shot_fx with "bullet", e.g. the Sniper's): they turn to fly at any angle, start at the
## gun tip with their glowing tail growing out of the barrel, fly faster and are drawn smaller than their art.
const ROUND_SPEED := 900.0
const ROUND_SCALE := 0.6
const FLASH_ANIM := ["flash_o", "flash_a", "flash_o", "flash_b", "flash_o", "flash_a", "flash_o", "flash_b"] # by facing


## How long a hero bullet flies: as long as the game takes to land its hit, else by distance at `px_s`.
func _flight(f: Dictionary, v: Vector2, px_s: float) -> float:
	if f.get("flight", 0.0) > 0.0:
		return f.flight
	return maxf(0.02, v.length() / px_s)


## Where the hero's gun tip is on the board right now (its sprite must be placed this frame).
func hero_muzzle(h: Hero) -> Vector2:
	var s := hero_spr
	var g := hero_gun
	if g and is_instance_valid(g) and g.get_parent() == s:
		var tip := (h.data.gun_tip - h.data.gun_pivot) * g.scale
		return s.position + (g.position + tip.rotated(g.rotation)) / PX
	if hero_3d and is_instance_valid(hero_3d):
		return hero_3d.position + hero_3d.tip() / PX
	var face: int = hero_state.get("face", 4)
	var m := Vector2(32, 26)
	if face < h.data.muzzle.size():
		m = h.data.muzzle[face]
	return s.position + (s.offset + m) * h.data.art_scale / PX


## Heroes with bullet sprites (HeroData.shot_fx) fire real bullets instead of the tracer line: each one leaves the
## gun tip, flies at the target in the matching one of 8 directions and bursts there (bigger on a crit). Shooting on
## the move also flashes the muzzle, since the walk frames have no flash of their own.
func _sync_hero_shots(S: Run, dt: float, speed: float) -> void:
	var h: Hero = S.hero if S else null
	var fx: SpriteFrames = h.data.shot_fx if h else null
	if fx == null or S.over:
		for b in hero_bullets:
			if is_instance_valid(b.sp):
				b.sp.queue_free()
		hero_bullets.clear()
		if hero_flash and is_instance_valid(hero_flash):
			hero_flash.queue_free()
		hero_flash = null
		return
	var shown := hero_spr != null and is_instance_valid(hero_spr) and hero_spr.visible
	var rounds := fx.has_animation("bullet")
	for f: Dictionary in S.fx:
		var pierce: bool = f.get("pierce", false) and fx.has_animation("bullet_pierce")
		if f.k != "line" or not (f.get("hero", false) or pierce) or f.get("_b", false):
			continue
		f._b = true
		f.quiet = true # the bullet replaces the tracer
		if not shown:
			continue
		var a := hero_muzzle(h)
		var e: Enemy = f.get("target")
		if e == null:
			for x in S.enemies:
				if x.x == f.x2 and x.y == f.y2:
					e = x
					break
		var b := Vector2(f.x2, SY(f.y2) - (body_lift(e) if e else 12.0))
		var v := b - a
		var dir := posmod(int(round(v.angle() / (PI / 4))), 8)
		var sp := AnimatedSprite2D.new()
		sp.scale = Vector2(1 / PX, 1 / PX)
		sp.position = a
		top.add_child(sp)
		var crit: bool = f.w >= 3 and not pierce
		if rounds:
			var anim := "bullet_pierce" if pierce else ("bullet_crit" if crit and fx.has_animation("bullet_crit") else "bullet")
			sp.sprite_frames = fx
			sp.material = _additive()
			sp.rotation = v.angle()
			sp.scale = Vector2(ROUND_SCALE / PX, ROUND_SCALE / PX)
			# the art's tip is its origin (a few pixels in from the right edge), the tail trails behind it
			var w := fx.get_frame_texture(anim, 0).get_size().x
			sp.offset = Vector2(-w / 2 + 3, 0)
			sp.play(anim)
			hero_bullets.append({ sp = sp, a = a, b = b, t = 0.0, T = _flight(f, v, ROUND_SPEED), crit = crit, pierce = pierce, tail = w * ROUND_SCALE, fresh = true, e = e })
			continue
		if h.data.gun_fx and h.data.gun_fx.has_animation("bullet"):
			sp.sprite_frames = h.data.gun_fx # drawn pointing right: turn it to fly at any angle
			sp.rotation = v.angle()
			sp.play("bullet")
		else:
			sp.sprite_frames = fx
			sp.play("bullet_%d" % FACE_COL[dir])
		hero_bullets.append({ sp = sp, a = a, b = b, t = 0.0, T = _flight(f, v, BULLET_SPEED), crit = f.w >= 3, fresh = true, e = e })
	if hero_state.get("shot", false):
		hero_state.shot = false
		var split := hero_gun != null and is_instance_valid(hero_gun)
		# split-layer heroes with their own flash turn it with the gun
		var turn: bool = split and h.data.gun_fx != null and h.data.gun_fx.has_animation("flash")
		var ff: SpriteFrames = h.data.gun_fx if turn else fx
		var live := hero_3d != null and is_instance_valid(hero_3d)
		var flash_anim: String = "flash" if turn else ("flash_o" if split else FLASH_ANIM[hero_state.face])
		if shown and ff.has_animation(flash_anim) and (split or live or String(hero_spr.animation).begins_with("walk")):
			if hero_flash and is_instance_valid(hero_flash) and hero_flash.sprite_frames != ff:
				hero_flash.queue_free()
			if hero_flash == null or not is_instance_valid(hero_flash) or hero_flash.is_queued_for_deletion():
				hero_flash = AnimatedSprite2D.new()
				hero_flash.sprite_frames = ff
				hero_flash.scale = Vector2(1 / PX, 1 / PX)
				top.add_child(hero_flash)
				var hf := hero_flash
				hf.animation_finished.connect(func(): hf.visible = false)
			hero_flash.visible = true
			hero_flash.rotation = 0.0
			hero_flash.play(flash_anim)
	if hero_flash and is_instance_valid(hero_flash) and hero_flash.visible:
		hero_flash.visible = shown
		if shown:
			hero_flash.position = hero_muzzle(h)
			if hero_flash.animation == &"flash" and hero_gun and is_instance_valid(hero_gun):
				hero_flash.rotation = hero_gun.rotation
		hero_flash.speed_scale = speed
	for i in range(hero_bullets.size() - 1, -1, -1):
		var b: Dictionary = hero_bullets[i]
		var sp: AnimatedSprite2D = b.sp
		if b.get("fresh", false) and shown:
			# the shot's pose only lands on the 3D model this frame, so the round starts from where the tip is now
			b.a = hero_muzzle(h)
		b.erase("fresh")
		# it follows its target, and lands just as the game applies the hit (Game.HERO_SHOT_SPEED)
		var tgt: Enemy = b.get("e")
		if tgt and not tgt.dead:
			b.b = Vector2(tgt.x, SY(tgt.y) - body_lift(tgt))
			if b.has("tail"):
				sp.rotation = (b.b - b.a).angle()
		b.t += dt * speed
		sp.speed_scale = speed
		if b.t < b.T:
			sp.position = b.a.lerp(b.b, b.t / b.T)
			if b.has("tail"):
				# the tail grows out of the barrel instead of poking out behind the hero
				var gone: float = b.a.distance_to(sp.position) * PX
				sp.scale.x = ROUND_SCALE / PX * clampf(gone / b.tail, 0.08, 1.0)
			continue
		sp.queue_free()
		hero_bullets.remove_at(i)
		if bursts < MAX_BURSTS:
			bursts += 1
			var hit := AnimatedSprite2D.new()
			hit.sprite_frames = fx
			hit.scale = Vector2(1 / PX, 1 / PX)
			hit.position = b.b
			hit.speed_scale = speed
			if b.has("tail"):
				hit.material = _additive()
				hit.rotation = (b.b - b.a).angle()
			top.add_child(hit)
			hit.animation_finished.connect(func():
				bursts -= 1
				hit.queue_free())
			var ha := "hit_pierce" if b.get("pierce", false) else ("crit" if b.crit else "hit")
			hit.play(ha if fx.has_animation(ha) else "hit")


var _add_mat: CanvasItemMaterial = null


## Glowing effects add their light to what's under them.
func _additive() -> CanvasItemMaterial:
	if _add_mat == null:
		_add_mat = CanvasItemMaterial.new()
		_add_mat.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	return _add_mat


func _burst(k: String, at: Vector2, anim: String) -> void:
	var S := _S()
	if bursts >= MAX_BURSTS or S == null or S.paused or S.over:
		return
	var d: TowerData = DB.towers.get(k)
	if d == null or d.frames == null or not d.frames.has_animation(anim):
		return
	bursts += 1
	var f := AnimatedSprite2D.new()
	f.sprite_frames = d.frames
	f.centered = false
	f.offset = Vector2(-24, -48 * d.fx_anchor_y)
	f.scale = Vector2(1 / PX, 1 / PX)
	f.position = at
	f.speed_scale = S.speed
	top.add_child(f)
	f.animation_finished.connect(func():
		bursts -= 1
		f.queue_free())
	f.play(anim)


func _sync_shots(S: Run, dt: float, speed: float) -> void:
	if S == null or S.hero == null:
		return
	for b in top.get_children():
		if b is AnimatedSprite2D and not b.has_meta("f"):
			b.speed_scale = speed
	for p in S.proj:
		if p.wait > 0:
			continue
		var d: TowerData = DB.towers.get(p.k)
		if d == null or d.frames == null:
			continue
		var lift0: float = muzzle_lift(p.src) if p.src is Tower else body_lift(p.src)
		if d.shot_up and p.src is Tower:
			_sky_bolt(p, d, lift0)
			continue
		var sp: AnimatedSprite2D = p.get("_v")
		if sp == null or not is_instance_valid(sp):
			sp = AnimatedSprite2D.new()
			if d.turret != null and d.turret.has_animation("shot"):
				# a projectile rendered from the tower's model (the Frost Pylon's ice orb), at the turret's scale
				sp.sprite_frames = d.turret
				sp.centered = true
				sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
				sp.scale = Vector2(d.turret_scale / PX, d.turret_scale / PX)
			else:
				sp.sprite_frames = d.frames
				sp.centered = false
				sp.offset = -d.shot_anchor
				sp.scale = Vector2(1 / PX, 1 / PX)
			sp.animation = "shot"
			sp.set_meta("shot", p)
			top.add_child(sp)
			p._v = sp
		_seen(sp)
		# a turret tower's shot leaves from the muzzle of the facing it shows as it fires
		if not sp.has_meta("from"):
			var tw = p.src
			var td: TowerData = DB.towers.get(tw.type) if tw is Tower else null
			sp.set_meta("from", turret_muzzle_at(tw, td) if td and td.turret != null and not td.turret_muzzle.is_empty() else Vector2(p.x0, SY(p.y0) - lift0))
		var from: Vector2 = sp.get_meta("from")
		# it flies from there to the target's middle, over an arc if the tower lobs it
		var to := Vector2(p.x1, SY(p.y1) - body_lift(p.target))
		var A: float = d.shot_arc * from.distance_to(to)
		sp.position = from.lerp(to, p.u) - Vector2(0, A * sin(PI * p.u))
		if d.shot_turn:
			var v := to - from - Vector2(0, A * PI * cos(PI * p.u))
			sp.rotation = atan2(v.y, v.x) - PI / 2
	# the Chain Laser's short hops between enemies
	var lf := _frames_of("laser")
	if lf:
		for b in S.beams:
			var sp: AnimatedSprite2D = b.get("_v")
			if sp == null or not is_instance_valid(sp):
				sp = _beam_sprite(lf)
				b._v = sp
			_seen(sp)
			sp.speed_scale = maxf(speed, 0.0)
			_stretch(sp, Vector2(b.x0, SY(b.y0) - 10), Vector2(b.e.x, SY(b.e.y) - body_lift(b.e)), 0.7)
	# mortar shells ride their arc, nose along the flight
	for sh in S.shells:
		if not is_sprite_tower(sh.tw) or sh.wait > 0 or sh.done:
			continue
		var d: TowerData = DB.towers[sh.tw.type]
		var sp: AnimatedSprite2D = sh.get("_v")
		if sp == null or not is_instance_valid(sp):
			sp = AnimatedSprite2D.new()
			sp.sprite_frames = d.frames
			sp.animation = "shot"
			sp.centered = false
			sp.offset = -d.shot_anchor
			sp.scale = Vector2(1 / PX, 1 / PX)
			sp.set_meta("lift", muzzle_lift(sh.tw))
			sp.set_meta("x0", sh.x0)
			if d.turret != null and not d.turret_muzzle.is_empty():
				# a 3D mortar's shell leaves from its barrel in the facing it shows
				var m := turret_muzzle_at(sh.tw, d)
				sp.set_meta("x0", m.x)
				sp.set_meta("lift", SY(sh.y0) - m.y)
			top.add_child(sp)
			sh._v = sp
		_seen(sp)
		var lift: float = sp.get_meta("lift")
		var x0: float = sp.get_meta("x0")
		var u: float = sh.t / sh.T
		# straight up out of the barrel and off the top of the screen, a moment out of sight, then straight down
		# onto the target, faster and faster (the sprite's nose points along +y)
		sp.visible = u < SHELL_UP or u > SHELL_DOWN
		if u < SHELL_UP:
			var w := u / SHELL_UP
			sp.position = Vector2(x0, SY(sh.y0) - lift - SHELL_HIGH * w * w)
			sp.rotation = PI
		else:
			var w := clampf((u - SHELL_DOWN) / (1.0 - SHELL_DOWN), 0, 1)
			sp.position = Vector2(sh.x1, SY(sh.y1) - SHELL_HIGH * (1 - w * w))
			sp.rotation = 0.0
	# Razor Discs with a saw rendered from 3D (the "shot" animation of TowerData.turret): it spins flat at knee
	# height, drawn about as wide as what it cuts
	for dk in S.discs:
		if dk.wait > 0 or dk.done:
			continue
		var d: TowerData = DB.towers.get(dk.tw.type)
		if d == null or d.turret == null or not d.turret.has_animation("shot"):
			continue
		var sp: AnimatedSprite2D = dk.get("_v")
		if sp == null or not is_instance_valid(sp):
			sp = AnimatedSprite2D.new()
			sp.sprite_frames = d.turret
			sp.animation = "shot"
			sp.centered = true
			sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
			top.add_child(sp)
			dk._v = sp
			# it leaves from the blade loaded on the tower (the muzzle of the facing it shows), at that height
			var m := turret_muzzle_at(dk.tw, d) if not d.turret_muzzle.is_empty() else Vector2(dk.tw.x, SY(dk.tw.y) - 10)
			sp.set_meta("lift", SY(dk.tw.y) - m.y)
			sp.set_meta("off", m - Vector2(dk.x, SY(dk.y) - (SY(dk.tw.y) - m.y)))
		_seen(sp)
		# the same scale as the tower's own blade (the strip renders it `shot_zoom` times larger), and larger
		# when the disc is (upgrades, the signature)
		var k: float = d.turret_scale / PX / float(d.turret.get_meta("shot_zoom", 1.0)) * dk.r / DISC_R
		sp.scale = Vector2(k, k)
		dk._vr = k * d.turret.get_frame_texture("shot", 0).get_width() * 0.45
		var lift: float = sp.get_meta("lift")
		var off: Vector2 = sp.get_meta("off")
		sp.position = Vector2(dk.x, SY(dk.y) - lift) + off * (1.0 - clampf(dk.flown / 40.0, 0, 1))
		var n := d.turret.get_frame_count("shot")
		sp.frame = posmod(int(dk.spin / TAU * n), n)


# ---------- spell effects ----------
## The frame of a spell effect, from game time (so it pauses and speeds up with the game). null = not started, -1 = over.
func art_frame(S: Run, it: Dictionary):
	var el: float = S.time - it.t0
	var fr: Array = it.get("frames", [0, 1, 2, 3, 4, 5, 6, 7])
	if fr.is_empty():
		fr = [0, 1, 2, 3, 4, 5, 6, 7]
	var fps: float = it.get("fps", 13.0)
	if not fps:
		fps = 13.0
	if el < 0:
		return null
	if it.get("fly", false) or it.get("meteor", false):
		return -1 if el >= it.dur else fr[int(el * 14) % fr.size()]
	var lp = it.get("loop")
	if lp is Vector2i and lp.x >= 0:
		var a: int = lp.x
		var b: int = lp.y
		var t_in := a / fps
		var t_out := (7 - b) / fps
		var end := maxf(it.get("dur", 0.0), t_in + t_out)
		if el >= end:
			return -1
		if el < t_in:
			return int(el * fps)
		if el > end - t_out:
			return mini(7, b + 1 + int((el - (end - t_out)) * fps))
		var seq := []
		for i in range(a, b + 1):
			seq.append(i)
		for i in range(b - 1, a, -1):
			seq.append(i)
		return seq[int((el - t_in) * 8) % seq.size()]
	var i := int(el * fps)
	return -1 if i >= fr.size() else fr[i]


func _fx_sprite(parent: Node) -> AnimatedSprite2D:
	var sp := AnimatedSprite2D.new()
	sp.sprite_frames = spell_frames
	sp.centered = false
	sp.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR # painted effects are scaled to each spell's size, so smooth them
	parent.add_child(sp)
	return sp


## Places a spell-effect sprite: origin (ox, oy) as 0..1 of its frame.
func _fx_place(sp: AnimatedSprite2D, a: String, f: int, origin: Vector2, pos: Vector2, scl: Vector2, rot := 0.0, flip_y := false) -> void:
	sp.animation = a
	sp.frame = f
	sp.offset = -origin * Vector2(FX_FW, FX_FH)
	sp.position = pos
	sp.scale = scl
	sp.rotation = rot
	sp.flip_v = flip_y
	if flip_y:
		sp.offset.y = -(1 - origin.y) * FX_FH


func _sync_art(S: Run, speed := 1.0) -> void:
	if S == null or S.hero == null:
		return
	var keep := []
	for it: Dictionary in S.art:
		var f = art_frame(S, it)
		if typeof(f) == TYPE_INT and f == -1:
			continue
		keep.append(it)
		var a: String = it.a
		if not spell_frames.has_animation(a):
			continue
		var parent: Node = units
		if it.get("fly", false) or it.get("meteor", false) or it.get("beam", false):
			parent = top
		elif it.get("low", false):
			parent = low
		var sp: AnimatedSprite2D = it.get("_v")
		if sp == null or not is_instance_valid(sp):
			sp = _fx_sprite(parent)
			it._v = sp
		_seen(sp)
		if f == null:
			sp.visible = false
			continue
		sp.visible = true
		var tint = it.get("tint")
		sp.modulate = tint if tint is Color else Color.WHITE
		var gy: float = FX_GROUND.get(a, 58) / FX_FH
		# a hero drawn from its 3D model sends bolts and beams from its staff or gun tip
		if (it.get("fly", false) or it.get("beam", false)) and not it.has("from") and hero_3d and is_instance_valid(hero_3d) \
				and S.hero and absf(it.x1 - S.hero.x) < 0.5 and absf(it.y1 - S.hero.y) < 0.5:
			it.from = hero_muzzle(S.hero)
		if it.get("fly", false):
			var q := minf(1, (S.time - it.t0) / it.dur)
			var p0 := _fly_pos(it, q)
			var p1 := _fly_pos(it, minf(1, q + 0.03))
			var ang := (p1 - p0).angle()
			var k: float = 0.45 * it.size
			_fx_place(sp, a, f, Vector2(0.72, 0.5), p0, Vector2(k, k), ang, absf(ang) > PI / 2)
		elif it.get("meteor", false):
			var q := minf(1, (S.time - it.t0) / it.dur)
			var e := q * q
			var sz: float = it.size
			_fx_place(sp, a, f, Vector2(0.78, 0.72), Vector2(it.x - 130 * sz * (1 - e), SY(it.y) - 230 * sz * (1 - e)), Vector2(0.7 * sz, 0.7 * sz))
		elif it.get("beam", false):
			var p0: Vector2 = it.get("from", Vector2(it.x1, SY(it.y1) - 12))
			var p1 := Vector2(it.x2, SY(it.y2) - 4)
			var ang := (p1 - p0).angle()
			var L := p0.distance_to(p1) + 50
			_fx_place(sp, a, f, Vector2(0.5, gy), (p0 + p1) / 2 + Vector2(cos(ang), sin(ang)) * 25, Vector2(maxf(0.6, L / (FX_W - 10)), 1), ang, absf(ang) > PI / 2)
		elif it.has("wall") and WALL_MODELS.has(a):
			sp.visible = false # its 3D model sinks away instead (see _sync_wall_3d)
		elif it.has("wall"):
			var w: Dictionary = it.wall
			var s0 := WALL_W / FX_W
			_fx_place(sp, a, f, Vector2(0.5, gy), Vector2(w.x, SY(w.y)), Vector2(s0 * 0.5 if w.across else s0, s0))
		else:
			var k: float = 2 * it.r / FX_W
			var ang = it.get("ang")
			_fx_place(sp, a, f, Vector2(0.5, 0.5 if ang != null else gy), Vector2(it.x, SY(it.y) + 0.01), Vector2(k, k), ang if ang != null else 0.0, ang != null and absf(ang) > PI / 2)
	S.art = keep
	# walls with a 3D model (WALL_MODELS) are drawn live by Wall3D; when one goes, it sinks (or breaks) away
	for v: Dictionary in wall_views.duplicate():
		var view = v.view
		if not is_instance_valid(view):
			wall_views.erase(v)
		elif v.run != S:
			view.queue_free()
			wall_views.erase(v)
		elif v.w.get("gone", false):
			_seen(view)
			view.set_speed(speed)
			view.finish(v.w.hp <= 0)
	# walls standing on the path: built up over half a second, then held, darkening as they crack
	for w: Dictionary in S.walls:
		var a: String = w.get("art", "stonewall")
		if WALL_MODELS.has(a):
			_sync_wall_3d(S, w, a, speed)
			continue
		if not spell_frames.has_animation(a):
			continue
		var sp: AnimatedSprite2D = w.get("_v")
		if sp == null or not is_instance_valid(sp):
			sp = _fx_sprite(units)
			w._v = sp
		_seen(sp)
		var f := mini(7, int((S.time - w.born) * 16))
		var k := maxf(0, w.hp / w.max)
		var s0 := WALL_W / FX_W
		var shade := 0.7 + 0.3 * k
		var col = w.get("color")
		sp.modulate = (col as Color).lightened(0.25) if col is Color else Color(shade, shade, shade)
		_fx_place(sp, a, f, Vector2(0.5, FX_GROUND.get(a, 92) / FX_FH), Vector2(w.x, SY(w.y)), Vector2(s0 * 0.5 if w.across else s0, s0))


## A wall drawn from its 3D model: placed once, across the path with its front toward the enemies coming, then kept
## on its wear stage (by HP), shaken when hit and tinted like the painted ones.
func _sync_wall_3d(S: Run, w: Dictionary, a: String, speed: float) -> void:
	var v = w.get("_v3")
	if v == null or not is_instance_valid(v):
		var dir := game.wall_front(w)
		var view := Wall3D.new()
		view.scale = Vector2(1 / PX, 1 / PX)
		view.position = Vector2(w.x, SY(w.y))
		units.add_child(view)
		# the turn that puts the model's front (+Z) toward the enemies, through the camera's tilt like Hero3D.face
		var pitch := StyleRig.PITCH if live else Hero3D.PITCH
		var g := Vector2(dir.x, dir.y * K / sin(deg_to_rad(pitch)))
		view.setup(WALL_MODELS[a], atan2(g.x, g.y), live)
		if blend() and view.vp:
			MapLight.light(view.vp, blend())
		w._v3 = view
		w._hp_seen = w.hp
		wall_views.append({ view = view, w = w, run = S })
		v = view
	var view: Wall3D = v
	_seen(view)
	view.set_speed(speed)
	view.set_hp(maxf(0, w.hp / w.max))
	if w.hp < w.get("_hp_seen", w.hp) - 0.5:
		view.hit()
	w._hp_seen = w.hp
	var col = w.get("color")
	view.modulate = (col as Color).lightened(0.25) if col is Color else Color.WHITE


func _fly_pos(it: Dictionary, q: float) -> Vector2:
	var from: Vector2 = it.get("from", Vector2(it.x1, SY(it.y1) - 18))
	return from.lerp(Vector2(it.x2, SY(it.y2)), q) - Vector2(0, 16 * sin(PI * q))


# ---------- drawing helpers ----------
static func ca(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, c.a * a)


static func hx(v: int, a := 1.0) -> Color:
	return Color(((v >> 16) & 255) / 255.0, ((v >> 8) & 255) / 255.0, (v & 255) / 255.0, a)


func _circle(n: CanvasItem, p: Vector2, r: float, col: Color) -> void:
	if r > 0:
		n.draw_circle(p, r, col)


func _ring(n: CanvasItem, p: Vector2, r: float, col: Color, w: float) -> void:
	if r > 0:
		n.draw_arc(p, r, 0, TAU, clampi(int(r * 0.8), 16, 96), col, maxf(w, 1 / PX))


func _arc(n: CanvasItem, p: Vector2, r: float, a0: float, a1: float, col: Color, w: float) -> void:
	if r > 0 and a1 != a0:
		n.draw_arc(p, r, a0, a1, clampi(int(r * absf(a1 - a0) * 0.15), 8, 96), col, maxf(w, 1 / PX))


func _line(n: CanvasItem, a: Vector2, b: Vector2, col: Color, w: float) -> void:
	n.draw_line(a, b, col, maxf(w, 1 / PX))


func _ellipse(n: CanvasItem, p: Vector2, w: float, h: float, col: Color, fill := true, lw := 1.0) -> void:
	var pts := PackedVector2Array()
	for i in 32:
		var a := TAU * i / 32
		pts.append(p + Vector2(cos(a) * w / 2, sin(a) * h / 2))
	if fill:
		n.draw_colored_polygon(pts, col)
	else:
		pts.append(pts[0])
		n.draw_polyline(pts, col, maxf(lw, 1 / PX))


func _rrect_pts(r: Rect2, rad: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	rad = minf(rad, minf(r.size.x, r.size.y) / 2)
	var cs := [r.position + Vector2(r.size.x - rad, rad), r.position + r.size - Vector2(rad, rad), r.position + Vector2(rad, r.size.y - rad), r.position + Vector2(rad, rad)]
	for i in 4:
		for j in 5:
			var a := -PI / 2 + (i + j / 4.0) * PI / 2
			pts.append(cs[i] + Vector2(cos(a), sin(a)) * rad)
	return pts


func _rrect(n: CanvasItem, r: Rect2, rad: float, col: Color, fill := true, w := 1.0) -> void:
	var pts := _rrect_pts(r, rad)
	if fill:
		n.draw_colored_polygon(pts, col)
	else:
		pts.append(pts[0])
		n.draw_polyline(pts, col, maxf(w, 1 / PX))


func _shadow(n: CanvasItem, x: float, y: float, w: float) -> void:
	if blend():
		# the map's painted shadow colour, soft-edged (a wide faint ring around a tighter core)
		_ellipse(n, Vector2(x, y), w * 1.15, w * 0.52, shadow_col(0.35))
		_ellipse(n, Vector2(x, y), w * 0.85, w * 0.38, shadow_col(0.55))
		return
	_ellipse(n, Vector2(x, y), w, w * 0.45, hx(0x101223, 0.6))


## A contact shadow's colour: the map's painted shadow colour with blending on (MapLight), else near-black.
func shadow_col(a: float) -> Color:
	var p := blend()
	if p:
		var c: Color = p.shadow_color
		return Color(c, a * p.shadow_alpha / 0.5)
	return hx(0x101223, a)


var _blend := {}
var _blend_map = null
var grade: ColorRect
## The map's light profile (MapLight) while blending is on, else {} (falsy).
func blend() -> Dictionary:
	var S := _S()
	if not MapLight.enabled() or S == null or S.map == null:
		return {}
	if _blend_map != S.map:
		_blend_map = S.map
		_blend = MapLight.profile(S.map.art if "art" in S.map and S.map.art is Dictionary else {})
	return _blend


## Keeps the board grade (MapLight's third pass) over the world, between the units and the overlays.
func _sync_grade() -> void:
	var p := blend()
	if p.is_empty():
		if grade:
			grade.queue_free()
			grade = null
		return
	if grade == null:
		grade = MapLight.grade_rect(Vector2(W, VH), p)
		world.add_child(grade)
		world.move_child(grade, art_glow.get_index() + 1)
	elif grade.get_meta("map", null) != _blend_map:
		MapLight.set_grade(grade, p)
	grade.set_meta("map", _blend_map)


# ---------- the ground plane (world coordinates, squashed by K) ----------
func _draw_flat() -> void:
	var g := flat
	var S := _S()
	if S == null or S.map == null:
		return
	var base := S.map.base
	var pads := game.has_pads()
	var free := game.free_build()
	if not S.map.free_path: # a hand-painted map draws its own base (the portal)
		_circle(g, base, 26, hx(0x4fd8e8, 0.15))
		_ring(g, base, 18, hx(0x4fd8e8), 2)
	var h := S.hero
	if h == null:
		return
	var hc: Color = h.data.color
	if S.stasis_t > 0:
		_circle(g, S.stasis_at, h.ab.r, hx(0x7fd4ff, 0.08))
		_ring(g, S.stasis_at, h.ab.r, hx(0x7fd4ff, 0.6), 2)
	if S.overclock_t > 0:
		_circle(g, S.overclock_at, h.ab.r, hx(0xb07cff, 0.06))
		_ring(g, S.overclock_at, h.ab.r, hx(0xb07cff, 0.5), 1)
	if h.aura and h.ko <= 0:
		_ring(g, h.pos(), h.aura_range, hx(0xb07cff, 0.12), 1)
	if S.build != "" and h.ko <= 0:
		_circle(g, h.pos(), h.build_range, hx(0x4fd8e8, 0.05))
		_ring(g, h.pos(), h.build_range, hx(0x4fd8e8, 0.35), 1)
		if free: # a faint wash over the ground towers can go on, and the outline of every free grid square they snap to
			g.draw_texture_rect(_build_wash(S.map), Rect2(0, Game.FOOT_DY, S.map.build_w * S.map.build_step, S.map.build_h * S.map.build_step), false)
			var edge := hx(0xffffff, 0.22)
			for c: Vector2i in game.snap_cells():
				if game.tower_at(c.x, c.y) == null:
					_outline(g, _snap_shape(game.cell_pos(c.x, c.y)), edge, 1.0)
		if pads: # outline the free pads: green within reach, gold beyond it
			for i in S.map.pad_centres.size():
				if game.tower_at(i, MapInfo.SPOT_ROW) == null:
					_pad_mark(g, i, hx(0x5fe39a if game.in_build_range(i, MapInfo.SPOT_ROW) else 0xf2c14e, 0.8), false, 1.5)
		if S.hover != null and (not pads or S.hover.x >= 0):
			var hv: Vector2i = S.hover
			var ok := game.build_problem(hv.x, hv.y, S.build) == ""
			var near := ok and game.in_build_range(hv.x, hv.y)
			var hc2 := hx(0xff5d6c if not ok else (0x5fe39a if near else 0xf2c14e), 0.4)
			if pads:
				_pad_mark(g, hv.x, hc2, true)
			elif free: # the new tower's footprint; the tower itself shows as a tinted ghost (_sync_ghost)
				if game.tower_at(hv.x, hv.y) == null:
					var sq := _snap_shape(game.cell_pos(hv.x, hv.y))
					g.draw_colored_polygon(sq, ca(hc2, 0.3))
					_outline(g, sq, ca(hc2, 0.9), 1.5)
			else:
				g.draw_rect(Rect2(hv.x * C, hv.y * C, C, C), hc2)
			if ok and not (free and game.tower_at(hv.x, hv.y) != null):
				var td: TowerData = DB.towers[S.build]
				_ring(g, game.cell_pos(hv.x, hv.y), td.range * (1 + h.tower_range), ca(td.color, 0.4), 1)
	if S.pending_build != null:
		var pb: Dictionary = S.pending_build
		if pads:
			_pad_mark(g, pb.c, ca(DB.towers[pb.type].color, 0.8), false, 2)
		elif free:
			_outline(g, _snap_shape(game.cell_pos(pb.c, pb.r)), ca(DB.towers[pb.type].color, 0.8), 2)
		else:
			g.draw_rect(Rect2(pb.c * C + 4, pb.r * C + 4, C - 8, C - 8), ca(DB.towers[pb.type].color, 0.8), false, 2)
	var show_r: Tower = S.sel if S.sel != null else tip_tower
	if show_r and S.towers.has(show_r):
		_ring(g, show_r.pos(), game.t_range(show_r), ca(show_r.color, 0.5), 1)
	if S.merge_from != null:
		for t: Tower in S.towers:
			if t != S.merge_from and game.merge_problem(S.merge_from, t) == "":
				g.draw_rect(Rect2(t.x - 18, t.y - 18, 36, 36), hx(0xf2c14e, 0.8), false, 2)
	var beacon_col: Color = DB.towers.beacon.color if DB.towers.has("beacon") else Color.WHITE
	for t: Tower in S.towers:
		if t.buff:
			for b in t.buff.get("from", []):
				_line(g, b.pos(), t.pos(), ca(beacon_col, 0.18 + 0.1 * sin(S.time * 4)), 1)
	for t: Tower in S.towers:
		if t.warn_t > 0:
			_rrect(g, Rect2(t.x - 20, t.y - 20, 40, 40), 6, hx(0xff2e4d, 0.25 + 0.25 * sin(S.time * 30)))
		var td: TowerData = DB.towers.get(t.type)
		if td != null and td.turret != null and is_sprite_tower(t):
			# a 3D-rendered turret: a tight contact shadow right under its base, so it sits on the ground
			var f := TOWER_BASE / 21.7 # every tower's base is the same width now, so is its shadow
			var c := Vector2(t.x, t.y + (FOOT - 4 * f) / K)
			_ellipse(g, c, 32 * f, 15 * f / K, shadow_col(0.3))
			_ellipse(g, c, 24 * f, 10 * f / K, shadow_col(0.45))
		else:
			_shadow(g, t.x, t.y + FOOT / K, 42)
		if t == S.sel and (is_sprite_tower(t) or _merge_model(t)):
			_ellipse(g, Vector2(t.x, t.y + 4), 46, 34, t.color, false, 2)
		if game.overclocked(t):
			_rrect(g, Rect2(t.x - 19, t.y - 19, 38, 38), 6, hx(0xb07cff, 0.9), false, 1)
		if t.is_super:
			var pulse := 0.5 + 0.5 * sin(S.time * 5)
			_circle(g, t.pos(), 30 + 4 * pulse, ca(t.color, 0.1 + 0.08 * pulse))
	for c in S.coins:
		_shadow(g, c.x, c.y, 12)
	for e: Enemy in S.enemies:
		if e.shield_aura:
			_ring(g, e.pos(), 70, hx(0xd8b84a, 0.25), 1)
		if e.heal:
			_ring(g, e.pos(), e.r + 6 + 4 * sin(S.time * 5), hx(0x7dffb0, 0.15 + 0.15 * sin(S.time * 5)), 2)
		if e.unslow:
			_line(g, game.pos_at(maxf(0, e.d - 18), e.lane), e.pos(), hx(0x4fa8ff, 0.35), e.r)
		_shadow(g, e.x, e.y + 4 / K, e.r * 2.2)
	if h.tx != null and h.ko <= 0:
		_ring(g, Vector2(h.tx, h.ty), 6, ca(hc, 0.5), 1)
	# Orbital Strike lands on the cursor: show where once it's readied
	if S.strike_ready and h.ko <= 0 and S.pointer != null:
		_ring(g, S.pointer, h.ab.r, hx(0xff5d6c, 0.75), 2)
		_circle(g, S.pointer, h.ab.r, hx(0xff5d6c, 0.08))
	# Piercing Shot being aimed: its exact path (the full width that hits, out to the edge of the map) and a ring on
	# every enemy it would hit
	if S.pierce_aiming and h.ko <= 0 and S.pointer != null:
		if h.ab.id == "stream":
			_strike_band(g, S, h)
		else:
			_pierce_band(g, S, h)
	if S.aim != null:
		var a: Vector2 = S.aim
		var gold := hx(0xffd36e, 0.95)
		_ring(g, a, 10, gold, 2)
		_line(g, a + Vector2(-15, 0), a + Vector2(-5, 0), gold, 2)
		_line(g, a + Vector2(5, 0), a + Vector2(15, 0), gold, 2)
		_line(g, a + Vector2(0, -15), a + Vector2(0, -5), gold, 2)
		_line(g, a + Vector2(0, 5), a + Vector2(0, 15), gold, 2)
	if h.ko <= 0:
		var HX := S.heroics
		if HX.get("wither", 0):
			_circle(g, h.pos(), 90 + 20 * HX.wither, hx(0x7a2e5a, 0.12))
		# (the Wizard's reach also shows while a spell is readied, since it can only cast inside it)
		if h.range < 9999 and (S.hero_sel or (h.data.spells and S.runes.size())):
			# a tinted disc with a dark-backed bright edge, so the reach reads on busy, light maps
			_circle(g, h.pos(), h.range, ca(hc, 0.16))
			_ring(g, h.pos(), h.range, Color(0.06, 0.03, 0.12, 0.7), 8)
			_ring(g, h.pos(), h.range, ca(hc.lightened(0.2), 1.0), 4)
		if h.hold:
			g.draw_rect(Rect2(h.x - 17, h.y - 17, 34, 34), hx(0xf2c14e, 0.9), false, 2)
		_shadow(g, h.x, h.y, 30)
		# a ring on the ground under the hero fills as the ability recharges
		_ring(g, h.pos(), 17, ca(hc, 0.35), 2)
		if h.ab.t > 0:
			_arc(g, h.pos(), 17, -PI / 2, -PI / 2 + TAU * (1 - h.ab.t / h.ab.cd), hx(0xb07cff, 0.7), 2)
		else:
			_ring(g, h.pos(), 17, hx(0xb07cff, 0.9), 2)
	for z: Dictionary in S.zones:
		if z.get("quiet", false):
			continue
		var a := minf(1, z.t / z.T * 1.5)
		var pulse := 0.5 + 0.5 * sin(S.time * 10)
		var zc: Color = z.color
		if z.get("line", false):
			_line(g, Vector2(z.x1, z.y1), Vector2(z.x2, z.y2), ca(zc, 0.22 * a), z.r * 2)
			_line(g, Vector2(z.x1, z.y1), Vector2(z.x2, z.y2), ca(zc, 0.7 * a), 2)
		elif z.get("rad", false):
			# Radiation Field: a glowing green pool with a slow-turning trefoil and specks drifting up out of it
			var c := Vector2(z.x, z.y)
			_circle(g, c, z.r, ca(zc, (0.16 + 0.08 * pulse) * a))
			_circle(g, c, z.r * 0.6, ca(zc, (0.1 + 0.06 * pulse) * a))
			_ring(g, c, z.r, ca(zc, 0.75 * a), 2)
			_ring(g, c, z.r * (0.6 + 0.4 * fmod(S.time * 0.8, 1.0)), ca(zc, 0.35 * a * (1 - fmod(S.time * 0.8, 1.0))), 1)
			var turn := S.time * 0.6
			for i in 3:
				var a0 := turn + i * TAU / 3
				var pts := PackedVector2Array([c])
				for j in 7:
					pts.append(c + Vector2.from_angle(a0 + j * (PI / 3) / 6) * z.r * 0.42)
				g.draw_colored_polygon(pts, ca(hx(0x1b2a10), 0.35 * a))
			_circle(g, c, z.r * 0.09, ca(hx(0x1b2a10), 0.45 * a))
			for i in 6:
				var k := fmod(S.time * 0.7 + i / 6.0, 1.0)
				var ang := i * 2.4
				_circle(g, c + Vector2(cos(ang), sin(ang)) * z.r * (0.25 + 0.6 * fmod(i * 0.37, 1.0)) - Vector2(0, k * 26 / K), 2.5 * (1 - k), ca(hx(0xc8ff9a), 0.8 * a * (1 - k)))
		elif z.get("vortex", false):
			for i in 3:
				_ring(g, Vector2(z.x, z.y), z.r * (1 - fmod(S.time * 1.5 + i / 3.0, 1.0)), ca(zc, 0.8 * a), 2)
			_circle(g, Vector2(z.x, z.y), z.r * 0.3, Color(0, 0, 0, 0.4 * a))
		else:
			_circle(g, Vector2(z.x, z.y), z.r, ca(zc, (0.12 + 0.1 * pulse) * a))
			_ring(g, Vector2(z.x, z.y), z.r, ca(zc, 0.6 * a), 2)
	for e: Enemy in S.enemies:
		if e.taunt_t > 0 and h.ko <= 0:
			_line(g, e.pos(), h.pos(), hx(0xff5d6c, 0.5), 1)
	for e: Enemy in S.enemies:
		if Game.BIG_BOSS.has(e.type) and e.d / S.map.path_len >= 0.75:
			_ring(g, base, 44, hx(0xff2e4d, 0.5 + 0.5 * sin(S.time * 12)), 4)
			break
	for sh: Dictionary in S.shells:
		var u: float = 0.0 if sh.wait > 0 else sh.t / sh.T
		var gp := Vector2(sh.x0 + (sh.x1 - sh.x0) * u, sh.y0 + (sh.y1 - sh.y0) * u)
		_ring(g, Vector2(sh.x1, sh.y1), sh.tw.splash * (1.1 - 0.3 * u), hx(0xff5d6c, 0.25 + 0.4 * u), 1)
		if is_sprite_tower(sh.tw):
			# a 3D mortar's shell drops straight down: its shadow grows on the target as it falls
			if u > SHELL_DOWN:
				var w := (u - SHELL_DOWN) / (1.0 - SHELL_DOWN)
				_circle(g, Vector2(sh.x1, sh.y1), 2 + 4 * w, Color(0, 0, 0, 0.2 + 0.25 * w))
		else:
			_circle(g, gp, 4, Color(0, 0, 0, 0.35))
	# a wall spell readied: the path tile it will lock onto
	if h.cls == "wizard" and S.pointer != null and h.ko <= 0:
		var rr = game.resolve_runes(S.runes)
		if rr != null and rr.spell.delivery == "wall":
			var sp = game.wall_spot(S.pointer.x, S.pointer.y)
			if sp != null:
				g.draw_rect(Rect2(sp.x - C / 2, sp.y - C / 2, C, C), Color(1, 1, 1, 0.22))
				g.draw_rect(Rect2(sp.x - C / 2 + 1, sp.y - C / 2 + 1, C - 2, C - 2), Color(1, 1, 1, 0.65 + 0.35 * sin(S.time * 8)), false, 2)
	for f: Dictionary in S.fx:
		var a: float = f.t / f.T
		if f.get("quiet", false) and (f.k == "orb" or f.k == "line" or f.k == "ring"):
			continue
		if f.k == "pillar":
			_circle(g, Vector2(f.x, f.y), f.w * 2.5, ca(f.color, 0.4 * a))
		elif f.k == "ring":
			var r: float = f.r * (0.15 + 0.85 * a) if f.get("shrink", false) else f.r * (1.2 - a * 0.4)
			if f.get("fill", false):
				_circle(g, Vector2(f.x, f.y), r, ca(f.color, a * 0.2))
			_ring(g, Vector2(f.x, f.y), r, ca(f.color, a), 2)


# ---------- upright overlay (screen coordinates) ----------
func P(x: float, y: float, lift := 0.0) -> Vector2:
	return Vector2(x, SY(y) - lift)


func _draw_over() -> void:
	var o := over
	var S := _S()
	if S == null or S.map == null:
		return
	# the base: a crystal standing on its pad (a hand-painted map has its own)
	var bp := P(S.map.base.x, S.map.base.y)
	if S.map.art.is_empty():
		o.draw_rect(Rect2(bp.x - 5, bp.y - 22, 10, 22), hx(0x101223))
		o.draw_colored_polygon(PackedVector2Array([bp + Vector2(0, -30), bp + Vector2(-6, -14), bp + Vector2(6, -14)]), hx(0x4fd8e8))
		o.draw_colored_polygon(PackedVector2Array([bp + Vector2(-6, -14), bp + Vector2(6, -14), bp + Vector2(0, -4)]), hx(0x4fd8e8))
		o.draw_colored_polygon(PackedVector2Array([bp + Vector2(-1, -27), bp + Vector2(-4, -15), bp + Vector2(0, -15)]), Color(1, 1, 1, 0.6))
	var h := S.hero
	if h == null:
		return
	var hc: Color = h.data.color
	for t: Tower in S.towers:
		var art := is_sprite_tower(t)
		var merge_live := _merge_model(t)
		var tp := P(t.x, t.y)
		if not art and not merge_live:
			# plinth: top face plus a darker front face (hybrids with no GLB, and supers reusing nothing)
			_rrect(o, Rect2(tp.x - 16, tp.y - 8, 32, 18), 5, hx(0x0a0d18))
			_rrect(o, Rect2(tp.x - 16, tp.y - 14, 32, 18), 5, hx(0x141a2e))
			_rrect(o, Rect2(tp.x - 16, tp.y - 14, 32, 24), 5, ca(t.color, 1.0 if t == S.sel else 0.6), false, 2)
		if t == S.drained:
			_line(o, tp + Vector2(-14, -24), tp + Vector2(14, 4), hx(0xff5d6c, 0.9), 2)
		if game.tower_off(t):
			# Burnout or a Power Surge: shut down, a red cross over it
			_line(o, tp + Vector2(-12, -26), tp + Vector2(12, -2), hx(0xff2e4d, 0.95), 3)
			_line(o, tp + Vector2(12, -26), tp + Vector2(-12, -2), hx(0xff2e4d, 0.95), 3)
		elif t == S.lone_tower and game.has_debuff("lonetower"):
			_ring(o, tp + Vector2(0, -6), 24 + 2 * sin(S.time * 4), hx(0xf2c14e, 0.85), 2)
		var cy := tp.y - 12
		var cp := Vector2(tp.x, cy)
		if t.is_super:
			# a pulsing core with its base towers' colours in orbit, and a ring that fills as its next power charges.
			# A live model replaces the core. Orbiting dots stay when that model is a reused hybrid (or there is no model).
			var pulse := 0.5 + 0.5 * sin(S.time * 5)
			var k := 1 - maxf(0, t.sp_t) / maxf(0.01, game.R.super_cooldown)
			if not merge_live:
				_circle(o, cp, 13 + 3 * pulse, ca(t.color, 0.3))
				_circle(o, cp, 8, t.color)
				_circle(o, cp, 3 + pulse, Color(1, 1, 1, 0.9))
			_arc(o, cp, 15, -PI / 2, -PI / 2 + TAU * k, hx(0xf2c14e, 0.9), 2)
			if not merge_live or bool(t.get_meta("merge_reuse", false)):
				for i in t.parents.size():
					var an := S.time * 2.2 + i * TAU / t.parents.size()
					var pc: Color = DB.towers[t.parents[i]].color
					_circle(o, cp + Vector2(cos(an) * 20, sin(an) * 9), 2.5, pc)
			if t.ascend_t > 0:
				_ring(o, cp, 22 + 2 * pulse, hx(0xffd36e, 0.8), 1.5)
		elif t.hybrid and not merge_live:
			_circle(o, cp, 7, t.color)
			_ring(o, cp, 11, ca(t.color, 0.7), 2)
		if t.stun_t > 0:
			if not art and not merge_live:
				_rrect(o, Rect2(tp.x - 16, tp.y - 14, 32, 24), 5, Color(0, 0, 0, 0.45))
			var a0 := S.time * 6
			_arc(o, tp + Vector2(0, -14), 20, a0, a0 + 1.4, Color(1, 1, 1, 0.8), 2)
			_arc(o, tp + Vector2(0, -14), 24, -PI / 2, -PI / 2 + TAU * (t.stun_t / maxf(0.01, t.stun_max if t.stun_max else 1.0)), hx(0xff2e4d, 0.9), 3)
		if t.curse_t > 0:
			_ring(o, tp + Vector2(0, -6), 19 + sin(S.time * 5), hx(0xb07cff, 0.7), 1.5)
		# level pips: small dots under the base, gold then pink past level 5
		for i in t.lvl:
			_circle(o, Vector2(tp.x - 10 + (i % 5) * 5, tp.y + FOOT + 4 + (0 if i >= 5 else 3)), 1.6, hx(0xff6fd8 if i >= 5 else 0xf2c14e))
	for c in S.coins:
		var p := P(c.x, c.y, 6)
		_circle(o, p, 6, hx(0xf2c14e))
		_ring(o, p, 8 + 2 * sin(S.time * 6), Color(1, 1, 1, 0.8), 1)
	for b in S.holes:
		# Event Horizon: a dark core with violet rings spiralling in
		var hp := P(b.x, b.y)
		var fade := clampf(b.t / 0.4, 0.0, 1.0)
		_circle(o, hp, 22 * fade, Color(0.02, 0.0, 0.06, 0.95 * fade))
		for i in 3:
			var k := fmod(S.time * 0.8 + i / 3.0, 1.0)
			_ring(o, hp, lerpf(game.HOLE_R, 24, k) * fade, hx(0x9b5cff, 0.6 * k * fade), 2)
		_ring(o, hp, 24 * fade, hx(0xd0a8ff, 0.9 * fade), 2)
	if S.quest_drop != null:
		# a flag bearer's dropped quest: a little banner on a pole, pulsing, until the hero walks over it
		var qp := P(S.quest_drop.x, S.quest_drop.y)
		var fc := hx(Game.FLAG_COLOR)
		var pulse := 0.5 + 0.5 * sin(S.time * 4)
		_circle(o, qp, 16 + 4 * pulse, ca(fc, 0.18))
		_ring(o, qp, 14 + 4 * pulse, ca(fc, 0.8), 2)
		_line(o, qp, qp + Vector2(0, -26), Color(0.9, 0.9, 1.0), 2)
		o.draw_colored_polygon(PackedVector2Array([qp + Vector2(1, -26), qp + Vector2(15, -21), qp + Vector2(1, -16)]), fc)
	var has_anvil := S.towers.any(func(t): return t.type == "anvil")
	var anvil_col: Color = DB.towers.anvil.color if DB.towers.has("anvil") else Color.WHITE
	var frost_col: Color = DB.towers.frost.color if DB.towers.has("frost") else Color.WHITE
	for e: Enemy in S.enemies:
		if not S.map.art.is_empty():
			continue # a hand-painted map draws each enemy in the depth-sorted layer (_sync_enemies)
		_draw_enemy(o, e, P(e.x, e.y, body_lift(e)), has_anvil, anvil_col, frost_col)
	var hp := P(h.x, h.y, 20)
	var htop := SY(h.y) - 47 # just above the head
	if h.ko > 0:
		_circle(o, hp, 13, hx(0x8d95b8, 0.3))
		_arc(o, hp, 17, -PI / 2, -PI / 2 + TAU * (1 - h.ko / h.respawn), ca(hc, 0.8), 3)
	else:
		var HX := S.heroics
		if h.brace:
			var ready := h.brace_t >= h.brace
			_arc(o, hp, 26, -PI / 2, -PI / 2 + TAU * minf(1, h.brace_t / h.brace), hx(0xffd36e, 0.95) if ready else hx(0x8d95b8, 0.6), 3 if ready else 2)
		if h.shield > 0:
			_circle(o, hp, 28, hx(0x9af0ff, 0.15))
			_arc(o, hp, 28, -PI / 2, -PI / 2 + TAU * h.shield / maxf(1, h.shield_max), hx(0x9af0ff, 0.9), 3)
		if h.od_t > 0:
			_ring(o, hp, 24, hx(0xff6f6f, 0.5 + 0.4 * sin(S.time * 20)), 2)
		if h.stun_t > 0:
			var a0 := S.time * 6
			for i in 3:
				var ang := a0 + i * TAU / 3
				_circle(o, Vector2(hp.x + cos(ang) * 14, htop - 6 + sin(ang) * 4), 2.5, hx(0xffd36e, 0.95))
		if h.weak_t > 0 or h.shred_t > 0 or h.drag_t > 0:
			_ring(o, hp, 21, hx(0xb07cff, 0.6 + 0.3 * sin(S.time * 6)), 1.5)
		o.draw_rect(Rect2(hp.x - 16, htop, 32, 4), Color(0, 0, 0, 0.6))
		o.draw_rect(Rect2(hp.x - 16, htop, 32 * h.hp / h.max_hp, 4), hx(0x5fe39a))
		if h.shield > 0:
			o.draw_rect(Rect2(hp.x - 16, htop, 32 * minf(1, h.shield / h.max_hp), 4), Color(0.37, 0.66, 1.0, 0.6))
		if h.max_mana:
			o.draw_rect(Rect2(hp.x - 16, htop + 5, 32, 3), Color(0, 0, 0, 0.6))
			o.draw_rect(Rect2(hp.x - 16, htop + 5, 32 * h.mana / h.max_mana, 3), hx(0x5fa8ff))
		if HX.get("blades", 0):
			var n: int = HX.blades + 1
			for i in n:
				var ang := S.time * 3 + i * TAU / n
				_circle(o, P(h.x + cos(ang) * 42, h.y + sin(ang) * 42, 10), 5, hx(0xe6e9f5))
		for i in int(HX.get("drone", 0)):
			o.draw_rect(Rect2(hp.x + (-28 if i else 20), htop + 4, 8, 8), hx(0x5fe39a))
	for sh: Dictionary in S.shells:
		if not is_sprite_tower(sh.tw):
			var u: float = 0.0 if sh.wait > 0 else sh.t / sh.T
			var gp := Vector2(sh.x0 + (sh.x1 - sh.x0) * u, sh.y0 + (sh.y1 - sh.y0) * u)
			var arc := minf(140, Vector2(sh.x1 - sh.x0, sh.y1 - sh.y0).length() * 0.4) * sin(PI * u)
			_circle(o, Vector2(gp.x, SY(gp.y) - arc), 5 + 2 * sh.mult, sh.tw.color)
	# Razor Discs spin flat at knee height, with a shadow on the ground under them
	for dk: Dictionary in S.discs:
		if dk.wait > 0:
			continue
		var r: float = dk.r
		o.draw_set_transform(Vector2(dk.x, SY(dk.y)), 0, Vector2(1, 0.45))
		o.draw_circle(Vector2.ZERO, dk.get("_vr", r), Color(0, 0, 0, 0.25))
		if dk.get("_v") != null and is_instance_valid(dk._v): # the 3D saw sprite is drawn instead (_sync_shots)
			o.draw_set_transform(Vector2.ZERO)
			continue
		o.draw_set_transform(Vector2(dk.x, SY(dk.y) - 10), 0, Vector2(1, 0.6))
		for i in 8:
			var a0: float = dk.spin + i * TAU / 8
			o.draw_colored_polygon(PackedVector2Array([Vector2.from_angle(a0) * r * 0.9, Vector2.from_angle(a0) * (r + 5), Vector2.from_angle(a0 + 0.45) * r * 0.9]),
				Color(0.95, 0.98, 1) if i % 2 else hx(0xffe28c))
		o.draw_circle(Vector2.ZERO, r, hx(0xaacee2))
		o.draw_arc(Vector2.ZERO, r, 0, TAU, 24, dk.tw.color, 2)
		o.draw_arc(Vector2.ZERO, r * 0.6, dk.spin, dk.spin + PI * 0.8, 10, Color(1, 1, 1, 0.8), 2)
		o.draw_circle(Vector2.ZERO, r * 0.22, hx(0xff6fd8))
		o.draw_set_transform(Vector2.ZERO)
	# wall HP shows above each wall
	for w: Dictionary in S.walls:
		var k := maxf(0, w.hp / w.max)
		var wt := SY(w.y) - 56
		o.draw_rect(Rect2(w.x - 15, wt, 30, 3), Color(0, 0, 0, 0.6))
		o.draw_rect(Rect2(w.x - 15, wt, 30 * k, 3), hx(0xc8a26a))
	# effect lines are shots and beams at chest height
	for f: Dictionary in S.fx:
		var a: float = f.t / f.T
		if f.get("quiet", false) and (f.k == "orb" or f.k == "line" or f.k == "ring"):
			continue
		var fc: Color = f.get("color", Color.WHITE)
		if f.k == "orb":
			var q := 1 - a
			var p := Vector2(f.x1 + (f.x2 - f.x1) * q, SY(f.y1 + (f.y2 - f.y1) * q) - 18 * (1 - q) - 40 * sin(PI * q) * 0.4)
			_circle(o, p, f.r * 1.8, ca(fc, 0.35))
			_circle(o, p, f.r, fc)
			_circle(o, p, f.r * 0.4, Color(1, 1, 1, 0.9))
		elif f.k == "line":
			var l1: float = f.l1 if f.get("l1") != null else 12.0
			# a merge tower's shot leaves from its model's Muzzle
			var lf = merge_muzzle(f.get("tw"))
			var from: Vector2 = lf if lf != null else Vector2(f.x1, SY(f.y1) - l1)
			_line(o, from, Vector2(f.x2, SY(f.y2) - 12), ca(fc, a), f.w)
		elif f.k == "num":
			# a crit: the damage number pops up over the enemy and floats away
			var q := 1 - a
			var sz := int(24 + 12 * minf(1, q * 6) - 6 * q)
			var p := Vector2(f.x - 60, SY(f.y) - f.r * 2 - 14 - 30 * q)
			var col := ca(fc, minf(1, a * 3.5))
			o.draw_string_outline(Kit.display_bold, p, f.text + "!", HORIZONTAL_ALIGNMENT_CENTER, 120, sz, 6, Color(0.08, 0.04, 0.1, col.a))
			o.draw_string(Kit.display_bold, p, f.text + "!", HORIZONTAL_ALIGNMENT_CENTER, 120, sz, col)
		elif f.k == "pillar":
			# a beam straight down from the sky
			var y := SY(f.y)
			var w: float = f.w * (0.6 + 0.4 * a)
			o.draw_rect(Rect2(f.x - w * 1.6, y - 520, w * 3.2, 520), ca(fc, 0.35 * a))
			o.draw_rect(Rect2(f.x - w / 2, y - 520, w, 520), ca(fc, 0.8 * a))
			o.draw_rect(Rect2(f.x - w / 5, y - 520, w / 2.5, 520), Color(1, 1, 1, a))
		elif f.k == "bolt":
			# jagged lightning from above
			var seed: float = f.get("seed", 0.0)
			var p := Vector2(f.x + sin(seed) * 40, SY(f.y) - 320)
			for i in range(1, 8):
				var q := i / 7.0
				var nx: float = f.x if i == 7 else f.x + sin(seed + i * 7.3) * 26 * (1 - q)
				var np := Vector2(nx, p.y + (SY(f.y) - 8 - (SY(f.y) - 320)) / 7)
				_line(o, p, np, ca(fc, a * 0.6), 4)
				_line(o, p, np, Color(1, 1, 1, a), 1.5)
				p = np


# ---------- the ground, baked once per map ----------
func _tile_image(tex: Texture2D) -> Image:
	if _tex_cache.has(tex):
		return _tex_cache[tex]
	var img := tex.get_image()
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	_tex_cache[tex] = img
	return img


func bake_ground(m: MapInfo) -> void:
	ground_for = m
	zoom = 1.0 # a new map starts zoomed all the way out
	cam = Vector2(ART_W / 2.0, ART_H / 2.0)
	panning = false
	_clear_art()
	if not m.art.is_empty():
		_build_art(m)
		return
	_set_res(1)
	map_px = 1.0
	ground.texture = ImageTexture.create_from_image(make_ground(m))
	ground_anim.clear()
	if m.scene and m.scene.backdrop and m.scene.backdrop_frames.size() > 1:
		for tex in m.scene.backdrop_frames:
			var img := _tile_image(tex)
			if img.get_size() != Vector2i(ART_W, ART_H):
				img = img.duplicate()
				img.resize(ART_W, ART_H, Image.INTERPOLATE_NEAREST)
			ground_anim.append(ImageTexture.create_from_image(img))
		ground.texture = ground_anim[0]
	ground.material = ground_blend if ground_anim.size() > 1 else null


## Animated backdrops run on real time, so the beach keeps moving while the game is paused. They ease from
## the first frame to the last of the span and back, crossfading each neighbouring pair.
func _animate_ground(dt: float) -> void:
	if ground_anim.size() < 2:
		return
	ground_anim_t += dt
	# a hand-painted map's frames take their timing from its layout, a backdrop's from its MapScene
	var L: Dictionary = ground_for.art
	var sc: MapScene = ground_for.scene
	var span := clampi(int(L.get("frames_span", sc.backdrop_span if sc else 2)), 2, ground_anim.size())
	var period := float(L.get("frames_period", sc.backdrop_period if sc else 6.0))
	var p := (0.5 - 0.5 * cos(TAU * ground_anim_t / maxf(period, 0.1))) * (span - 1)
	var i := mini(int(p), span - 2)
	ground.texture = ground_anim[i]
	ground_blend.set_shader_parameter("next_frame", ground_anim[i + 1])
	ground_blend.set_shader_parameter("blend", p - i)


## Draws the board into an image at art resolution: the back wall, the painted tiles, the road, props and
## the platform's front face.
func make_ground(m: MapInfo) -> Image:
	var top := int(TOP * PX)
	if m.scene.backdrop:
		var bd := _tile_image(m.scene.backdrop).duplicate()
		if bd.get_size() != Vector2i(ART_W, ART_H):
			bd.resize(ART_W, ART_H, Image.INTERPOLATE_NEAREST)
		return bd
	var img := Image.create(ART_W, ART_H, false, Image.FORMAT_RGBA8)
	var px := func(x: int, y: int, w: int, h: int, col: Color) -> void:
		img.fill_rect(Rect2i(x, y, w, h), col)
	# back wall: the far edge of the plating rises into a panelled wall
	px.call(0, 0, COLS * TILE, top, PAL.ink)
	for c in COLS:
		var x := c * TILE
		px.call(x + 1, 6, TILE - 2, top - 8, PAL.deep)
		px.call(x + 1, 6, TILE - 2, 1, PAL.dusk)
		px.call(x + 1, 6, 1, top - 8, PAL.dusk)
		px.call(x + 6, 12, TILE - 12, 3, PAL.ink)
		if Hash32.edge(c, 0, 7) < 0.35:
			px.call(x + 8, 13, 4, 1, PAL.violet)
		px.call(x, top - 2, TILE, 2, PAL.ink)
	# painted ground tiles; road tiles get a plain ground tile under the drawn road
	var ts: TileSet = m.ground.tile_set if m.ground else null
	var grounds := [] # [atlas coords, weight]
	var tot := 0.0
	var src: TileSetAtlasSource = null
	if ts and ts.get_source_count():
		src = ts.get_source(ts.get_source_id(0)) as TileSetAtlasSource
		for i in src.get_tiles_count():
			var at := src.get_tile_id(i)
			var td := src.get_tile_data(at, 0)
			if td.get_custom_data("kind") == "ground":
				var wgt = td.get_custom_data("weight") if ts.get_custom_data_layer_by_name("weight") >= 0 else 1.0
				wgt = float(wgt) if wgt else 1.0
				grounds.append([at, wgt])
				tot += wgt
	var tiles_img: Image = _tile_image(src.texture) if src else null
	for r in ROWS:
		for c in COLS:
			var cell := Vector2i(c, r)
			var at := Vector2i(-1, -1)
			if m.ground and m.ground.get_cell_source_id(cell) >= 0:
				at = m.ground.get_cell_atlas_coords(cell)
			if m.path_cells.has(cell) or (at.x >= 0 and m.kind_at(cell) == "path"):
				at = Vector2i(-1, -1)
				if grounds.size():
					var x := Hash32.cell(c, r, 1) * tot
					var g := 0
					while g < grounds.size() - 1 and x > grounds[g][1]:
						x -= grounds[g][1]
						g += 1
					at = grounds[g][0]
			if at.x >= 0 and tiles_img:
				var reg := src.get_tile_texture_region(at)
				img.blit_rect(tiles_img, reg, Vector2i(c * TILE, top + r * TH))
			else:
				px.call(c * TILE, top + r * TH, TILE, TH, PAL.deep)
	# foam where water meets land
	var foam := Color("#9cf4dd")
	for k: Vector2i in m.water_cells:
		var c := k.x
		var r := k.y
		var y := top + r * TH
		var x := c * TILE
		var land := func(dc: int, dr: int) -> bool:
			var n := Vector2i(c + dc, r + dr)
			return n.x >= 0 and n.x < COLS and n.y >= 0 and n.y < ROWS and not m.water_cells.has(n)
		for i in range(0, TILE, 2):
			var w := 1 + (1 if (i * 7 + c * 3) % 5 == 0 else 0)
			if land.call(0, -1):
				px.call(x + i, y + (0 if Hash32.cell(c * TILE + i, r, 4) < 0.5 else 1), 2, w, foam)
			if land.call(0, 1):
				px.call(x + i, y + TH - 1 - (0 if Hash32.cell(c * TILE + i, r, 5) < 0.5 else 1), 2, 1, foam)
		for i in range(0, TH, 2):
			if land.call(-1, 0):
				px.call(x, y + i, 1 + (1 if Hash32.cell(c, r * TH + i, 6) < 0.5 else 0), 2, foam)
			if land.call(1, 0):
				px.call(x + TILE - 1 - (1 if Hash32.cell(c, r * TH + i, 7) < 0.5 else 0), y + i, 2, 2, foam)
	var links := path_links(m)
	_draw_path(img, top, PATH_STYLE.get(m.scene.theme, PATH_STYLE.reactor), links)
	# the spawn gate sits on the first road tile at the board's edge
	var entry_path := "res://assets/maps/%s_entry.png" % m.scene.theme
	if ResourceLoader.exists(entry_path):
		var ent := _tile_image(load(entry_path))
		for k: Vector2i in links:
			if links[k].first:
				img.blend_rect(ent, Rect2i(0, 0, mini(TILE, ent.get_width()), mini(TH, ent.get_height())), Vector2i(k.x * TILE, top + k.y * TH))
	# props, front to back, each with a soft shadow
	if m.props_layer and m.props_layer.tile_set:
		var pts := m.props_layer.tile_set
		var cells: Array = m.prop_cells.keys()
		cells.sort_custom(func(a, b): return a.y < b.y or (a.y == b.y and a.x < b.x))
		for cell: Vector2i in cells:
			var sid := m.props_layer.get_cell_source_id(cell)
			if sid < 0:
				continue
			var ps := pts.get_source(sid) as TileSetAtlasSource
			if ps == null:
				continue
			var pimg := _tile_image(ps.texture)
			var reg := ps.get_tile_texture_region(m.props_layer.get_cell_atlas_coords(cell))
			var used := pimg.get_region(reg).get_used_rect()
			if used.size.x <= 0:
				continue
			var w := used.size.x
			var hh := used.size.y
			_blend_ellipse(img, Vector2(cell.x * TILE + TILE / 2.0, top + (cell.y + 1) * TH - 4), minf(14, w / 2.0), 4, Color(16 / 255.0, 18 / 255.0, 35 / 255.0, 0.45))
			img.blend_rect(pimg, Rect2i(reg.position + used.position, used.size), Vector2i(roundi(cell.x * TILE + (TILE - w) / 2.0), roundi(top + (cell.y + 1) * TH - hh - 2)))
	# front face of the platform, lit along its top edge
	var fy := top + ROWS * TH
	var bot := int(BOT * PX)
	px.call(0, fy, COLS * TILE, bot, PAL.dusk)
	px.call(0, fy, COLS * TILE, 1, PAL.mist)
	px.call(0, fy + 1, COLS * TILE, 1, PAL.violet)
	for c in COLS:
		var x := c * TILE
		px.call(x, fy + 2, 1, bot - 2, PAL.deep)
		px.call(x + 4, fy + 8, TILE - 8, 3, PAL.deep)
		if Hash32.edge(c, 99, 3) < 0.3:
			px.call(x + 6, fy + 9, 3, 1, PAL.mist)
	px.call(0, fy + bot - 3, COLS * TILE, 3, PAL.ink)
	return img


func _blend_ellipse(img: Image, c: Vector2, rx: float, ry: float, col: Color) -> void:
	for y in range(floori(c.y - ry), ceili(c.y + ry) + 1):
		for x in range(floori(c.x - rx), ceili(c.x + rx) + 1):
			if x < 0 or y < 0 or x >= img.get_width() or y >= img.get_height():
				continue
			var dx := (x + 0.5 - c.x) / rx
			var dy := (y + 0.5 - c.y) / ry
			if dx * dx + dy * dy <= 1:
				img.set_pixel(x, y, img.get_pixel(x, y).blend(col))


## Which neighbours each road tile joins (the road enters from off the map and runs on past the base).
func path_links(m: MapInfo) -> Dictionary:
	var out := {}
	if m.path_seq.size() < 2:
		return out
	var seq: Array[Vector2i] = [m.path_seq[0] - (m.path_seq[1] - m.path_seq[0])]
	seq.append_array(m.path_seq)
	var names := { Vector2i(0, -1): "N", Vector2i(1, 0): "E", Vector2i(0, 1): "S", Vector2i(-1, 0): "W" }
	var off := func(v: Vector2i) -> bool: return v.x < 0 or v.y < 0 or v.x >= COLS or v.y >= ROWS
	for i in seq.size():
		var cell: Vector2i = seq[i]
		if off.call(cell):
			continue
		var nb := {}
		for j in [i - 1, i + 1]:
			if j >= 0 and j < seq.size():
				var dname = names.get(seq[j] - cell)
				if dname:
					nb[dname] = true
		if i == seq.size() - 1:
			nb["E" if nb.has("W") else ("W" if nb.has("E") else ("S" if nb.has("N") else "N"))] = true
		var key := ""
		for x in ["N", "E", "S", "W"]:
			if nb.has(x):
				key += x
		out[cell] = { key = key, first = i == 1 and off.call(seq[0]), last = i == seq.size() - 1 }
	return out


func _draw_path(img: Image, top: int, st: Dictionary, links: Dictionary) -> void:
	var col := {}
	for k in st:
		col[k] = Color(st[k])
	var arms := { N = Vector2(0, -1), E = Vector2(1, 0), S = Vector2(0, 1), W = Vector2(-1, 0) }
	var sq := float(TILE) / TH # stretch y so distances are measured on the flat ground
	var R := TILE / 2.0
	for cell: Vector2i in links:
		var c := cell.x
		var r := cell.y
		var dirs: String = links[cell].key
		for v in TH:
			for u in TILE:
				var dx := u + 0.5 - TILE / 2.0
				var dy := (v + 0.5 - TH / 2.0) * sq
				var dist := sqrt(dx * dx + dy * dy)
				var along = null
				for a in dirs:
					var ar: Vector2 = arms[a]
					if dx * ar.x + dy * ar.y < 0:
						continue
					var p := absf(dy if ar.x != 0 else dx)
					if p < dist:
						dist = p
						along = float(c * TILE + u) if ar.x != 0 else (r * TH + v) * sq
				if dist > R:
					continue
				var k := ""
				if dist > R - 1:
					k = "edge"
				elif dist > R - 3:
					k = "curb" if dist > R - 2 else "curbLo"
				elif dist > R - 5:
					k = "rim"
				else:
					k = "speck" if Hash32.cell(c * TILE + u, r * TH + v, 11) < 0.07 else "fill"
					if col.has("dash") and along != null and dist < 1.1 and fposmod(along, 14.0) < 7:
						k = "dash"
				if col.has("stud") and k == "curb" and along != null and fposmod(along, 16.0) < 2:
					k = "stud"
				img.set_pixel(u + c * TILE, v + r * TH + top, col[k])


# ---------- hand-painted maps (MapScene.art_layout) ----------
## Draws the board at F times the base art resolution.
func _set_res(f: int) -> void:
	if F == f and viewport.size == Vector2i(ART_W * f, ART_H * f):
		return
	F = f
	viewport.size = Vector2i(ART_W * F, ART_H * F)
	bg.size = Vector2(ART_W * F, ART_H * F)
	world.scale = Vector2(PX * F, PX * F)
	ground.scale = Vector2(1 / PX, 1 / PX)
	if live:
		live.set_res(F)
	_filter()


## The hi-res board is scaled to the screen smoothly and the pixel-art boards stay crisp; at a whole multiple
## (fit_scale with the unified style) every board is crisp.
func _filter() -> void:
	var whole := live != null and live.settings.integer_scale and is_inside_tree() and is_equal_approx(fmod(fit_scale() * _per(), 1.0), 0.0)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR if F > 1 and not whole else CanvasItem.TEXTURE_FILTER_NEAREST
	queue_redraw()


func _clear_art() -> void:
	for n in art_sprites:
		if is_instance_valid(n):
			n.queue_free()
	art_sprites.clear()
	for n in art_flat.get_children():
		n.queue_free()
	art_glow.visible = false


func _art_material(params: Dictionary) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = NEON_SHADER
	for k in params:
		m.set_shader_parameter(k, params[k])
	return m


## The painted ground, the road glints, the pads, then every building and prop as its own sprite in the
## depth-sorted layer, so towers, enemies and the hero pass behind and in front of them correctly.
## Layout positions are in art pixels at the map's art_scale; the world is that divided by PX * F.
func _build_art(m: MapInfo) -> void:
	var L := m.art
	var a := int(L.get("art_scale", 2))
	# a 1x pixel-art map is still drawn on the 2x board (each of its pixels as 2x2), so heroes, towers and effects
	# keep their full detail instead of being squeezed onto the map's coarse pixels
	_set_res(maxi(a, 2))
	map_px = float(F) / a
	var u := 1.0 / (PX * a) # world units per art pixel
	var period: float = L.get("period", 4.0)
	ground_anim.clear()
	ground.material = null
	ground.texture = load(m.art_dir + L.ground)
	ground.scale = Vector2(u, u) * (float(ART_W * a) / ground.texture.get_width())
	# optional animated ground: frames the same size as `ground`, eased like a backdrop's (frames_span, frames_period)
	for f: String in L.get("ground_frames", []):
		var t = load(m.art_dir + f)
		if t is Texture2D:
			ground_anim.append(t)
	if ground_anim.size() > 1:
		ground.texture = ground_anim[0]
		ground.material = ground_blend
	else:
		ground_anim.clear()
	var gl := Sprite2D.new()
	gl.centered = false
	gl.texture = load(m.art_dir + L.glints)
	gl.scale = Vector2(u, u) * (float(ART_W * a) / gl.texture.get_width())
	var glm := ShaderMaterial.new()
	glm.shader = GLINT_SHADER
	glm.set_shader_parameter("period", period)
	gl.material = glm
	art_flat.add_child(gl)
	art_glow.texture = load(m.art_dir + L.glow)
	art_glow.scale = Vector2(u, u) * (float(ART_W * a) / art_glow.texture.get_width())
	(art_glow.material as ShaderMaterial).set_shader_parameter("period", period)
	art_glow.visible = true
	var shared := _art_material({ period = period })
	# a layout can borrow another map's sprites ("spr": a folder), and a sprite's tex can be a full res:// path
	var spr_dir: String = L.get("spr", m.art_dir + "spr/")
	var i := 0
	for it: Dictionary in L.sprites:
		i += 1
		var sp := Sprite2D.new()
		var tex: String = it.tex
		sp.texture = load(tex if tex.begins_with("res://") else spr_dir + tex)
		sp.centered = false
		# "scale": a sprite painted finer than the map (0.5 = a 2x sprite on a 1x map); tl and key stay in map pixels
		var ss: float = it.get("scale", 1.0)
		sp.scale = Vector2(u, u) * ss
		var tl := Vector2(it.tl[0], it.tl[1])
		match it.kind:
			"pad":
				sp.position = tl * u
				sp.material = _art_material({ period = period, pad_phase = fmod(float(it.pad) / 8.0, 1.0) })
				art_flat.add_child(sp)
				continue
			"palm":
				sp.material = _art_material({ period = period, sway = 0.022, sway_phase = fmod(i * 0.37, 1.0) })
			"portal":
				var rr: Array = it.get("ring_r", [70.0, 66.67])
				sp.material = _art_material({ period = period, ring = Vector2(it.ring[0], it.ring[1]) - tl, ring_r = Vector2(rr[0], rr[1]) })
			_:
				sp.material = shared
		var key: float = it.key
		sp.position = Vector2(tl.x, key) * u
		sp.offset = Vector2(0, (tl.y - key) / ss)
		units.add_child(sp)
		art_sprites.append(sp)
		if live:
			live.cut(sp)


## A build pad's diamond on the ground (field coordinates, drawn on the flat layer).
func _pad_mark(g: CanvasItem, i: int, col: Color, fill: bool, w := 1.0) -> void:
	var S := _S()
	if i < 0 or i >= S.map.pad_centres.size():
		return
	var c: Vector2 = S.map.pad_centres[i]
	var pts := PackedVector2Array([c + Vector2(0, -PAD_HH), c + Vector2(PAD_HW, 0), c + Vector2(0, PAD_HH), c + Vector2(-PAD_HW, 0)])
	if fill:
		g.draw_colored_polygon(pts, col)
	else:
		pts.append(pts[0])
		g.draw_polyline(pts, col, w)

## An enemy's body, its status rings and health bar, around p (the middle of the body).
## top: how tall its 3D model shows (world units) when it has one: the model is its body, so only the rings and the
## health bar are drawn, the bar over its head.
func _draw_enemy(o: CanvasItem, e: Enemy, p: Vector2, has_anvil: bool, anvil_col: Color, frost_col: Color, top := -1.0) -> void:
	var S := _S()
	if e.still_t > 0.5 and has_anvil:
		var n := mini(6, 2 + int(e.still_t))
		for i in n:
			var a := i * 2.4
			_line(o, p, p + Vector2(cos(a), sin(a)) * (e.r + 4 + e.still_t * 3), ca(anvil_col, 0.7), 1.5)
	var al := 0.45 if e.phase else 1.0
	if top < 0:
		_circle(o, p, e.r + 1.25, hx(0x101223, al))
		_circle(o, p, e.r, ca(e.color, al))
		_circle(o, p - Vector2(e.r, e.r) * 0.35, e.r * 0.35, Color(1, 1, 1, 0.15 if e.phase else 0.35))
	var arm := game.armor_of(e, null)
	if arm > 0:
		_ring(o, p, e.r, hx(0xb8c0d8, 0.85), 1 + arm * 8)
	if e.hex_t > 0:
		var a0 := S.time * 4
		_arc(o, p, e.r + 5, a0, a0 + 4, hx(0xb07cff, 0.9), 2)
	if e.stun_t > 0 and not e.unstun:
		_ring(o, p, e.r + 2, Color(1, 1, 1, 0.9), 2)
	elif e.slow:
		_ring(o, p, e.r + 2, ca(frost_col, 0.9), 2)
	if game.is_burning(e):
		_circle(o, p - Vector2(0, e.r), 2.5, hx(0xff8a3d, 0.8))
	if e.fire_t > 0:
		# Fire spell burn: a flickering orange halo
		_ring(o, p, e.r + 1, hx(0xff5d1f, 0.55 + 0.35 * sin(S.time * 18 + e.d)), 2)
	if e.flag:
		# a flag bearer glows and carries a small banner
		var fp := 0.5 + 0.5 * sin(S.time * 5)
		_circle(o, p, e.r + 8 + 3 * fp, hx(0xff4fd8, 0.16 + 0.12 * fp))
		_ring(o, p, e.r + 5, hx(0xff4fd8, 0.9), 2)
		var top_y := -(top * 0.5 + 10 if top >= 0 else e.r + 12)
		_line(o, p + Vector2(e.r * 0.6, 0), p + Vector2(e.r * 0.6, top_y - 6), Color(0.9, 0.9, 1.0), 1.5)
		o.draw_colored_polygon(PackedVector2Array([p + Vector2(e.r * 0.6, top_y - 6), p + Vector2(e.r * 0.6 + 11, top_y - 2), p + Vector2(e.r * 0.6, top_y + 2)]), hx(0xff4fd8))
	if e.boss:
		_ring(o, p, e.r + 4, hx(0xf2c14e), 2)
	elif e.pushback_immune:
		# anchored: a thick dark iron band says it can't be pushed back
		_ring(o, p, e.r + 3, hx(0x3a4256, 0.95), 3)
	if e.mark_t > 0 or e.spot_t > 0:
		_ring(o, p, e.r + 7, hx(0xff2e4d, 0.9), 1.5)
	if e == S.sel_enemy:
		# picked in the side panel: a soft white ring that breathes
		_ring(o, p, e.r + 10, Color(1, 1, 1, 0.55 + 0.35 * sin(S.time * 6)), 2)
	var w := e.r * 2 + 4
	var bar_y := p.y - (top * 0.5 + 4 if top >= 0 else e.r + 7)
	o.draw_rect(Rect2(p.x - w / 2, bar_y, w, 3), Color(0, 0, 0, 0.6))
	o.draw_rect(Rect2(p.x - w / 2, bar_y, w * maxf(0, e.hp / e.max), 3), hx(0x5fe39a))


## On a hand-painted map each enemy is its own node in the depth-sorted layer, at its feet, so buildings
## and props in front of the road hide it.
func _sync_enemies(S: Run) -> void:
	if S == null or S.map == null or S.map.art.is_empty():
		return
	for e: Enemy in S.enemies:
		var n: Node2D = e.get_meta("view") if e.has_meta("view") else null
		if n == null or not is_instance_valid(n):
			n = Node2D.new()
			n.draw.connect(func():
				var R := _S()
				if R == null:
					return
				var has_anvil := R.towers.any(func(t): return t.type == "anvil")
				var anvil_col: Color = DB.towers.anvil.color if DB.towers.has("anvil") else Color.WHITE
				var frost_col: Color = DB.towers.frost.color if DB.towers.has("frost") else Color.WHITE
				var mv := crowd.view_of(e)
				var top := mv.top / PX if mv else -1.0
				_draw_enemy(n, e, Vector2(0, -(top * 0.5 if top >= 0 else body_lift(e))), has_anvil, anvil_col, frost_col, top))
			units.add_child(n)
			e.set_meta("view", n)
		_seen(n)
		n.position = P(e.x, e.y)
		n.queue_redraw()
		# a model enemy is drawn in the live layer itself, so it needs no cut-out
		if live and not Enemy3D.has_model(e.data):
			live.cut(n, e.r + 1.25, body_lift(e))
	var lit := blend()
	crowd.sync(S.enemies, func(e): return P(e.x, e.y), units, live, 0.0 if S.paused or S.over else S.speed,
		get_process_delta_time(), PX, (func(vp): MapLight.light(vp, lit)) if lit else Callable(),
		P(S.hero.x, S.hero.y) if S.hero and S.hero.ko <= 0 else Vector2.INF)
