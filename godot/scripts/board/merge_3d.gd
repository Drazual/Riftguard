class_name Merge3D
extends Node2D
## A hybrid or super tower drawn live from its own GLB (art_src/towers/merges/<key>/, found by MergeArt) in its own
## smooth render, like Beacon3D, Hero3D and Wall3D. This is the default look: the shared low-res layer (Live3D) is
## only used when the old unified-style test is on.
## The turret turns smoothly to any angle toward its target, `spawn` plays when it is built and then `idle` loops,
## `fire` plays on every shot, and the two accent masks paint the parents' path colours onto it (docs/merge-art.md,
## the delivery's CLAUDE_NOTES.md): mask A is the first parent's paths, mask B the second's, R trim, G glow, B detail.
## Pure visuals: the game owns aiming, shooting and the colours.
## Base turret towers draw through it too (Board._sync_turret_smooth), from their own art_src/towers/<folder>/tower.json,
## so they turn to the exact angle of their target instead of snapping between baked facings. Their spec adds
## "width" (board pixels the whole model shows across facing the camera, the baked sprite's tower.json "wide" at its
## turret_scale) and "body" = null (no recipe tint); their tower.json's base_yaw, idle_make, muzzle_scale and
## fire_times/fire_time are honoured the way tools/render_tower.gd bakes them.

const PITCH := Hero3D.PITCH
const Q := 2 # rendered at 2x board pixels, drawn at half size
const TURRET_SCALE := 0.5 # tower.json "wide" is measured like a base turret's, at TowerData.turret_scale's default
## How far the plain body moves toward the recipe colour (the notes' "light tint"; the masked zones keep the paths)
const BODY := 0.2
const SHADER := """
shader_type spatial;
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D orm_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D emission_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool has_normal = false;
uniform bool has_orm = false;
uniform bool has_emission = false;
uniform float emission_energy = 3.0;
// the masks are data (no source_color), in the atlas's UV
uniform sampler2D mask_a : filter_linear, repeat_enable;
uniform sampler2D mask_b : filter_linear, repeat_enable;
uniform bool use_a = false;
uniform bool use_b = false;
uniform vec4 a_trim : source_color = vec4(1.0);
uniform vec4 a_glow : source_color = vec4(1.0);
uniform vec4 a_detail : source_color = vec4(1.0);
uniform vec4 b_trim : source_color = vec4(1.0);
uniform vec4 b_glow : source_color = vec4(1.0);
uniform vec4 b_detail : source_color = vec4(1.0);
uniform vec4 recipe : source_color = vec4(1.0);
uniform float body_mix = 0.2;
uniform float glow_energy = 2.0;
void fragment() {
	vec3 base = texture(albedo_tex, UV).rgb;
	vec4 a = use_a ? texture(mask_a, UV) : vec4(0.0);
	vec4 b = use_b ? texture(mask_b, UV) : vec4(0.0);
	// a zone keeps a shade of the texel under it, so the paint still has the model's detail
	float sh = 0.30 + 1.25 * dot(base, vec3(0.2126, 0.7152, 0.0722));
	vec3 c = mix(base, base * recipe.rgb, body_mix);
	// a zone colour's alpha says whether it is painted (a base tower's path not bought yet keeps the model's own)
	a *= vec4(a_trim.a, a_glow.a, a_detail.a, 1.0);
	b *= vec4(b_trim.a, b_glow.a, b_detail.a, 1.0);
	c = mix(c, a_trim.rgb * sh, a.r);
	c = mix(c, b_trim.rgb * sh, b.r);
	c = mix(c, a_detail.rgb * sh, a.b);
	c = mix(c, b_detail.rgb * sh, b.b);
	c = mix(c, a_glow.rgb * sh, a.g);
	c = mix(c, b_glow.rgb * sh, b.g * (1.0 - 0.5 * a.g)); // the shared core: half and half
	ALBEDO = c;
	if (has_normal) {
		NORMAL_MAP = texture(normal_tex, UV).rgb;
	}
	if (has_orm) {
		vec3 orm = texture(orm_tex, UV).rgb;
		ROUGHNESS = orm.g;
		METALLIC = orm.b;
	} else {
		ROUGHNESS = 0.6;
	}
	// the glow zones' path colours replace the baked emission there; baked glow elsewhere stays
	float glow_cover = clamp(max(a.g, b.g), 0.0, 1.0);
	vec3 baked = has_emission ? texture(emission_tex, UV).rgb * emission_energy : vec3(0.0);
	EMISSION = baked * (1.0 - glow_cover) + (a.g * a_glow.rgb + b.g * b_glow.rgb * (1.0 - 0.5 * a.g)) * glow_energy;
}
"""

var vp: SubViewport
var cam: Camera3D
var model: Node3D
var yaw_node: Node3D
var pitch_node: Node3D
var muzzle: Node3D
var ap: AnimationPlayer
var cfg := {}
var glb := ""
var idle := ""
var fire := ""
var box := Vector2(120, 120) # the viewport, in board pixels
var foot := Vector2(60, 100) # where the model's base centre lands in it
var yaw := 0.0
var want_yaw := 0.0
var mats: Array[ShaderMaterial] = [] # the body's recolour materials (one set per tower)
var mask_a: Texture2D
var mask_b: Texture2D
var _upp := 0.0 # model metres per board pixel
var _sig := ""
var beam := false # tower.json "beam": a held beam (Prism Lance): charge, then fire loops until the beam stops
var charge := ""
var tilt_aim := 0.0 # the Gun's rest pitch (tower.json "aim"); a beam tilts from it toward the target
var driven := false # stepped by the board in game time (tick), not by the engine's clock
var base_yaw := 0.0 # radians the whole model is turned (tower.json base_yaw); the turret's aim is turned back by it
var muzzle_rest := Vector3.ONE
var muzzle_scale := 1.0 # tower.json muzzle_scale: the Muzzle (and the effects under it) scaled up after every pose
var made := {} # tower.json idle_make: node -> { scale: [lo, hi] } / { move: Vector3 }, played over idle_time
var made_rest := {} # node -> [position, scale] at rest
var idle_time := 2.4
var idle_t := 0.0
var fire_from := 0.0 # tower.json fire_times: where in the fire clip a shot starts, and how fast it plays
var fire_speed := 1.0
var lift := 0.0 # board pixels the picture is raised: a base turret's lowest pixel (not its centre) stands on its foot


## spec: MergeArt.resolve(t). False when the model does not load (the board keeps the plinth).
func setup(spec: Dictionary) -> bool:
	glb = str(spec.get("glb", ""))
	model = MergeArt.instantiate(glb)
	if model == null:
		return false
	cfg = (spec.get("cfg", {}) as Dictionary).duplicate(true)
	base_yaw = deg_to_rad(float(cfg.get("base_yaw", 0.0)))
	model.rotation.y = base_yaw
	var p := deg_to_rad(PITCH)
	_upp = 1.8 * cos(p) / 26.0 # the heroes' scale: a 1.8 m hero is 26 board pixels tall
	yaw_node = _node(str(cfg.get("yaw", "")), ["Yaw", "Turret"])
	pitch_node = _node(str(cfg.get("pitch", "")), ["Pitch", "Gun", "Barrel"])
	muzzle = _node(str(cfg.get("muzzle", "")), ["Muzzle", "BuffPoint"])
	ap = model.find_child("AnimationPlayer", true, false) as AnimationPlayer
	# size: tower.json "wide" (board pixels like a base turret's) across the model's footprint, the parts that
	# don't turn; the box fits the gun turned any way
	var rest := _bounds(model, yaw_node, false)
	var full := _bounds(model, null, true)
	var foot_w := maxf(rest.size.x, 0.2) if rest.size != Vector3.ZERO else maxf(full.size.x, 0.2)
	var wide := float(cfg.get("wide", 52.0)) * TURRET_SCALE * float(spec.get("scale", 1.0))
	var s := wide * _upp / foot_w
	var ext := Vector3.ZERO
	if spec.has("width"):
		# a base turret: the whole model (turret facing the camera, the way it was baked) across `width` pixels
		ext = _extent(model, p)
		s = float(spec.width) * _upp / maxf(ext.x, 0.05)
	model.scale = Vector3.ONE * s
	var reach := 0.0
	for x in [full.position.x, full.end.x]:
		for z in [full.position.z, full.end.z]:
			reach = maxf(reach, Vector2(x, z).length())
	var k := s / _upp # board pixels per model metre
	var h := full.end.y * 1.2 # headroom over the top for effects that reach past the mesh (bolts, charge rings, recoil)
	box = Vector2(ceilf(2 * reach * k + 10), ceilf((h * cos(p) + 2 * reach * sin(p)) * k + 10))
	foot = Vector2(box.x / 2, box.y - reach * sin(p) * k - 5)
	lift = ext.y * k
	vp = SubViewport.new()
	vp.size = Vector2i(box * Q)
	vp.transparent_bg = true
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	Hero3D.clean_light(vp)
	cam = Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.rotation = Vector3(-p, 0, 0)
	cam.size = box.y * _upp
	cam.position = Vector3(0, sin(p), cos(p)) * 20.0
	cam.position += Vector3(0, cos(p), -sin(p)) * (foot.y - box.y / 2) * _upp
	cam.position += Vector3.RIGHT * -(foot.x - box.x / 2) * _upp
	cam.near = 0.1
	cam.far = 60.0
	vp.add_child(cam)
	cam.current = true
	vp.add_child(model)
	_recolour_body()
	mask_a = MergeArt.load_mask(glb, "_accent_mask.png", model, "accent_mask")
	mask_b = MergeArt.load_mask(glb, "_accent_mask_b.png", model, "accent_mask_b")
	if pitch_node and cfg.has("aim"):
		pitch_node.rotation.x = float(cfg.aim)
		tilt_aim = float(cfg.aim)
	if muzzle:
		muzzle_rest = muzzle.scale
		muzzle_scale = float(cfg.get("muzzle_scale", 1.0))
	_arm_made()
	_arm_clips()
	_turn_now()
	var pic := Sprite2D.new()
	pic.name = "Pic"
	pic.texture = vp.get_texture()
	pic.centered = false
	pic.scale = Vector2.ONE / Q
	pic.position = -foot - Vector2(0, lift)
	pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	add_child(pic)
	return true


## A node by tower.json path (from the model root), else the first of these names anywhere in it. "-": none.
func _node(path: String, names: Array) -> Node3D:
	if path == "-":
		return null # tower.json says this tower has no such node (a tower that doesn't aim)
	if path != "":
		var n := model.get_node_or_null(NodePath(path))
		if n == null:
			n = model.find_child(path.get_file(), true, false)
		if n is Node3D:
			return n
	for nm in names:
		var f := model.find_child(String(nm), true, false)
		if f is Node3D:
			return f
	return null


## How a model shows at rest with base_yaw applied, in its own unscaled units: [how wide it is across the screen,
## how far its lowest point on the screen sits below its origin]. From the textured meshes' vertices (glows and
## effects don't count, as for the footprint), the way the baker measures a turret's rendered silhouette.
func _extent(root: Node3D, p: float) -> Vector3:
	var lo := INF
	var hi := -INF
	var drop := 0.0
	var turn := Basis(Vector3.UP, base_yaw)
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n
		if mi.mesh == null:
			continue
		var m := mi.get_active_material(0) as StandardMaterial3D if mi.mesh.get_surface_count() > 0 else null
		if m and m.albedo_texture == null:
			continue
		var xf := Transform3D.IDENTITY
		var at: Node = mi
		while at and at != root:
			xf = (at as Node3D).transform * xf
			at = at.get_parent()
		xf = Transform3D(turn, Vector3.ZERO) * xf
		for si in mi.mesh.get_surface_count():
			var arr := mi.mesh.surface_get_arrays(si)
			if arr.is_empty() or arr[Mesh.ARRAY_VERTEX] == null:
				continue
			for v: Vector3 in arr[Mesh.ARRAY_VERTEX]:
				var w := xf * v
				lo = minf(lo, w.x)
				hi = maxf(hi, w.x)
				drop = maxf(drop, w.z * sin(p) - w.y * cos(p)) # screen-down from the origin, the camera tilted p
	return Vector3(hi - lo if hi > lo else 0.0, drop, 0.0)


## tower.json idle_make: motion the baker adds to an idle that only turns the turret (a glow breathing, a bob).
func _arm_made() -> void:
	idle_time = float(cfg.get("idle_time", 2.4))
	var mk = cfg.get("idle_make", {})
	if not mk is Dictionary:
		return
	for path in mk:
		var n := model.get_node_or_null(NodePath(str(path))) as Node3D
		if n == null:
			continue
		var m: Dictionary = mk[path]
		made[n] = m
		made_rest[n] = [n.position, n.scale]


## The made idle motion at idle_t (the same curves the baker keys: scale eases lo -> hi -> lo, a move bobs out and
## back along a sine), on top of whatever the clips posed.
func _apply_made() -> void:
	if made.is_empty():
		return
	var ph := TAU * fmod(idle_t, idle_time) / idle_time
	for n: Node3D in made:
		var m: Dictionary = made[n]
		if m.has("scale"):
			n.scale = Vector3.ONE * lerpf(float(m.scale[0]), float(m.scale[1]), 0.5 - 0.5 * cos(ph))
		if m.has("move"):
			var r: Vector3 = made_rest[n][0]
			n.position = r + Vector3(m.move[0], m.move[1], m.move[2]) * sin(ph)


## The model's mesh bounds at rest, in its own unscaled space. With skip set, parts under that node are left out.
func _bounds(root: Node3D, skip: Node, fx_too: bool) -> AABB:
	var out := AABB()
	var first := true
	for n in root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n
		if skip and (mi == skip or skip.is_ancestor_of(mi)):
			continue
		if not fx_too and mi.mesh and mi.mesh.get_surface_count() > 0:
			var m := mi.get_active_material(0) as StandardMaterial3D
			if m and m.albedo_texture == null:
				continue # glow and effect meshes (no texture) don't count toward the footprint
		var xf := Transform3D.IDENTITY
		var at: Node = mi
		while at and at != root:
			xf = (at as Node3D).transform * xf
			at = at.get_parent()
		var bb := xf * mi.get_aabb()
		out = bb if first else out.merge(bb)
		first = false
	return out


## The textured body material becomes one recolour material per tower (the effect materials keep their own).
func _recolour_body() -> void:
	var sh := Shader.new()
	sh.code = SHADER
	var made := {}
	for n in model.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var src := mi.get_active_material(i) as StandardMaterial3D
			if src == null or src.albedo_texture == null:
				continue
			if not made.has(src):
				var m := ShaderMaterial.new()
				m.shader = sh
				m.set_shader_parameter("albedo_tex", src.albedo_texture)
				if src.normal_enabled and src.normal_texture:
					m.set_shader_parameter("normal_tex", src.normal_texture)
					m.set_shader_parameter("has_normal", true)
				var orm: Texture2D = src.roughness_texture if src.roughness_texture else src.metallic_texture
				if orm:
					m.set_shader_parameter("orm_tex", orm)
					m.set_shader_parameter("has_orm", true)
				if src.emission_enabled and src.emission_texture:
					m.set_shader_parameter("emission_tex", src.emission_texture)
					m.set_shader_parameter("has_emission", true)
					m.set_shader_parameter("emission_energy", src.emission_energy_multiplier)
				m.set_shader_parameter("body_mix", BODY)
				made[src] = m
				mats.append(m)
			mi.set_surface_override_material(i, made[src])


func _arm_clips() -> void:
	if ap == null:
		return
	var anims: Dictionary = cfg.get("anims", {}) if cfg.get("anims") is Dictionary else {}
	idle = str(anims.get("idle", "idle"))
	fire = str(anims.get("fire", "fire"))
	if not ap.has_animation(fire):
		fire = "attack" if ap.has_animation("attack") else ""
	if not ap.has_animation(idle):
		idle = ""
	# the game turns and tilts the gun: any clip keys on those nodes are dropped
	var own := [model.get_path_to(yaw_node) if yaw_node else NodePath("-"), model.get_path_to(pitch_node) if pitch_node else NodePath("-")]
	for lib_name in ap.get_animation_library_list():
		var lib := ap.get_animation_library(lib_name).duplicate(true) as AnimationLibrary
		ap.remove_animation_library(lib_name)
		ap.add_animation_library(lib_name, lib)
		for a in lib.get_animation_list():
			var anim := lib.get_animation(a)
			for ti in range(anim.get_track_count() - 1, -1, -1):
				var path := String(anim.track_get_path(ti)).get_slice(":", 0)
				if path == String(own[0]) or path == String(own[1]):
					anim.remove_track(ti)
	if idle != "":
		ap.get_animation(idle).loop_mode = Animation.LOOP_LINEAR
	beam = bool(cfg.get("beam", false))
	charge = str(anims.get("charge", "charge")) if beam else ""
	if charge != "" and not ap.has_animation(charge):
		charge = ""
	if beam and fire != "":
		ap.get_animation(fire).loop_mode = Animation.LOOP_LINEAR
	# tower.json fire_times: the baked fire frames run from the first time to the last over fire_time
	var ft = cfg.get("fire_times", [])
	if fire != "" and ft is Array and ft.size() > 1 and cfg.has("fire_time"):
		fire_from = float(ft[0])
		fire_speed = (float(ft[ft.size() - 1]) - fire_from) / maxf(float(cfg.fire_time), 0.01)
	ap.animation_finished.connect(func(n: StringName):
		# a beam's charge runs straight into its held fire loop (queue() isn't relied on: finished fires anyway)
		if beam and String(n) == charge and fire != "":
			ap.play(fire)
		elif String(n) != idle and idle != "":
			ap.play(idle))
	var spawn := str(anims.get("spawn", "spawn"))
	if ap.has_animation(spawn):
		ap.play(spawn)
	elif idle != "":
		ap.play(idle)


## The parents' path colours: [parent A's three, parent B's three]; recipe: the merge's own colour (body tint).
func set_look(parent_cols: Array, recipe: Color) -> void:
	var a := _triplet(parent_cols[0] if parent_cols.size() > 0 and parent_cols[0] is Array else [], recipe)
	var b := _triplet(parent_cols[1] if parent_cols.size() > 1 and parent_cols[1] is Array else [], recipe)
	var sig := "%s|%s|%s" % [a, b, recipe]
	if sig == _sig:
		return
	_sig = sig
	for m in mats:
		m.set_shader_parameter("use_a", mask_a != null)
		m.set_shader_parameter("use_b", mask_b != null)
		if mask_a:
			m.set_shader_parameter("mask_a", mask_a)
		if mask_b:
			m.set_shader_parameter("mask_b", mask_b)
		m.set_shader_parameter("a_trim", a[0])
		m.set_shader_parameter("a_glow", a[1])
		m.set_shader_parameter("a_detail", a[2])
		m.set_shader_parameter("b_trim", b[0])
		m.set_shader_parameter("b_glow", b[1])
		m.set_shader_parameter("b_detail", b[2])
		m.set_shader_parameter("recipe", recipe)


func _triplet(cols: Array, fallback: Color) -> Array[Color]:
	var out: Array[Color] = []
	for c in cols:
		if c is Color and out.size() < 3:
			out.append(c)
	while out.size() < 3:
		out.append(fallback)
	return out


## Turns toward a direction on the board as drawn (x right, y down the screen).
func aim(screen: Vector2) -> void:
	if screen.length() < 1:
		return
	var g := Vector2(screen.x, screen.y / sin(deg_to_rad(PITCH)))
	want_yaw = atan2(g.x, g.y)


## speed > 1 plays the fire clip faster, for a tower that shoots more often than the clip is long (Game.merge_clip_k).
## clip: another fire clip by its tower.json "anims" key (Starbolt's "supernova"); the plain fire clip if it has none.
func shoot(speed := 1.0, clip := "") -> void:
	if beam:
		return # a beam's ticks leave the clip alone (beam_on / beam_off drive it)
	var c := fire
	if clip != "" and ap:
		var anims: Dictionary = cfg.get("anims", {}) if cfg.get("anims") is Dictionary else {}
		var n := str(anims.get(clip, ""))
		if n != "" and ap.has_animation(n):
			c = n
	if ap and c != "":
		ap.stop()
		if c == fire and fire_from > 0.0:
			ap.play(c, -1, maxf(1.0, speed) * fire_speed)
			ap.seek(fire_from, true)
		else:
			ap.play(c, -1, maxf(1.0, speed))


## The beam warms up: the charge clip plays (once per lock; ticks and retargets don't restart it).
func beam_on() -> void:
	if ap == null or not beam:
		return
	var cur := String(ap.current_animation)
	if cur == charge or cur == fire:
		return
	if charge != "":
		ap.play(charge)
	elif fire != "":
		ap.play(fire)


## The beam drops: back to idle with a short cross-fade (fire's first frame is lit, not the idle pose).
func beam_off() -> void:
	if ap == null or not beam:
		return
	var cur := String(ap.current_animation)
	if (cur == charge or cur == fire) and idle != "":
		ap.play(idle, 0.15)
	ap.speed_scale = 1.0


## A beam tilts its Gun a little with the target's distance (board pixels): up for far, down for near.
func tilt(dist: float) -> void:
	if pitch_node == null or not beam:
		return
	var want := tilt_aim + clampf((dist - 110.0) / 400.0, -0.12, 0.16) * -1.0
	pitch_node.rotation.x = lerpf(pitch_node.rotation.x, want, 0.2)


func set_speed(s: float) -> void:
	if ap and not driven:
		ap.speed_scale = s


## The board steps the model in game time (dt already scaled by the game's speed, 0 while paused), so the fire
## clip's shot moment lines up with the game's held shot (Game.merge_lead) even when frames run slow.
func tick(game_dt: float) -> void:
	if not driven:
		driven = true
		if ap:
			ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
			ap.speed_scale = 1.0
	if ap and game_dt > 0:
		ap.advance(game_dt)
	idle_t += game_dt
	_turn(game_dt)


## Where the muzzle shows, in this node's units (board pixels from the tower's base), for shots and flashes.
func muzzle_at() -> Vector2:
	if muzzle == null or cam == null:
		return Vector2.ZERO
	return cam.unproject_position(muzzle.global_position) / Q - foot - Vector2(0, lift)


## Where any named node of the model shows (like muzzle_at), e.g. Thunder Battery's coil tips; null if it has none.
var _points := {} # node name -> Node3D (or null)
func point_at(path: String) -> Variant:
	if model == null or cam == null:
		return null
	if not _points.has(path):
		_points[path] = _node(path, [])
	var n: Node3D = _points[path]
	if n == null:
		return null
	return cam.unproject_position(n.global_position) / Q - foot - Vector2(0, lift)


func _process(dt: float) -> void:
	if not driven:
		idle_t += dt * (ap.speed_scale if ap else 1.0)
		_turn(dt * (ap.speed_scale if ap else 1.0))


func _turn(dt: float) -> void:
	_apply_made()
	if muzzle and muzzle_scale != 1.0:
		muzzle.scale = muzzle_rest * muzzle_scale
	if yaw_node == null or dt <= 0:
		return
	yaw = lerp_angle(yaw, want_yaw, 1.0 - exp(-10.0 * dt))
	yaw_node.rotation.y = yaw - base_yaw


## Snaps the turret to want_yaw at once (a new tower starts facing where it should, not turning into it).
func _turn_now() -> void:
	yaw = want_yaw
	if yaw_node:
		yaw_node.rotation.y = yaw - base_yaw
	_apply_made()
