## The Avalanche Mortar (art_src/towers/merges/frost_mortar) in a real run. A maxed Frost + Mortar merge checks the
## stats (it trades damage for control: AVA_TRADE x the capped DPS) and its own path (Rolling Avalanche). The wave's
## pushes are checked on a grunt, a boss (only nudged), an anchored enemy and during the wave's fury (only slowed).
## Then in a real wave: it charges, lobs, shatters, and the snow wave pushes enemies back up the
## path. Crops of the charge are saved.
## xvfb-run -s "-screen 0 1920x1080x24" godot --path godot --rendering-driver opengl3 --resolution 1600x900 res://tests/avalanche_mortar.tscn -- <out dir>
extends Node

var out := "user://avalanche_mortar"
var fails := 0
var main: Main


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _crop(name: String, at: Vector2, half: Vector2, z: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var b := main.board
	var bi := b.viewport.get_texture().get_image()
	var c: Vector2 = b.viewport.canvas_transform * (b.world.transform * at)
	var r := Rect2i(Vector2i(c - half), Vector2i(half * 2)).intersection(Rect2i(Vector2i.ZERO, bi.get_size()))
	var img := bi.get_region(r)
	img.resize(img.get_width() * z, img.get_height() * z, Image.INTERPOLATE_LANCZOS)
	img.save_png(out.path_join(name + ".png"))


func _max(g: Game, t: Tower) -> void:
	var guard := 0
	while t.lvl < g.R.max_level and guard < 20:
		var picked = null
		for o in g.tower_options(t):
			if g.path_state(t, o) == "open":
				picked = o
				break
		if picked == null:
			break
		g.level_tower(t, picked)
		guard += 1


func _unblock(g: Game) -> void:
	for i in 30:
		main.ui.close_modal()
		if g.S.pending_boon != "":
			g.take_boon()
		if g.S.paused and g.wave_opts.size() > 0:
			g.choose_mode(0)
		await get_tree().process_frame


func _place(g: Game, type: String, d: float) -> Tower:
	var spot := g.pos_at(d)
	var best := Vector2i(-1, -1)
	for c in g.build_cells():
		if g.build_problem(c.x, c.y, type) == "" and (best.x < 0 or g.cell_pos(c.x, c.y).distance_to(spot) < g.cell_pos(best.x, best.y).distance_to(spot)):
			best = c
	g.place_tower(best.x, best.y, type)
	return g.S.towers[g.S.towers.size() - 1]


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size():
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out)
	get_tree().create_timer(400).timeout.connect(func(): print("TIMEOUT"); get_tree().quit(1))
	for id in Menus.FIRST_TIPS:
		Save.meta.tips[id] = true
	Save.settings.style3d_test = false
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	main.ui.menus.new_run("canal")
	main.ui.menus.start_run("gale", ["frost", "mortar", "tesla", "arcane"])
	await _frames(10)
	var g := main.game
	var S := g.S
	S.gold = 999999
	g.modal.connect(func(kind, _d):
		if kind == "level_up":
			(func():
				main.ui.close_modal()
				g.pick_offer(0)).call_deferred())
	# ---- maxed parents (merging needs them): stats, the trade, its own path
	var f1 := _place(g, "frost", 300.0)
	var m1 := _place(g, "mortar", 380.0)
	_max(g, f1)
	_max(g, m1)
	await _frames(4)
	var cap := 2.6 * maxf(f1.dmg / f1.rate, m1.dmg / m1.rate)
	g.try_merge(f1, m1)
	await _frames(3)
	var am: Tower = null
	for t: Tower in S.towers:
		if t.hybrid and t.ava:
			am = t
	_check(am != null, "Frost + Mortar merge into the Avalanche Mortar")
	if am == null:
		_done()
		return
	print("AVA MERGED dmg %.1f rate %.2f dps %.1f (cap %.1f) range %.0f splash %.1f slow %.2f" % [am.dmg, am.rate, am.dmg / am.rate, cap, g.t_range(am), am.splash, am.slow])
	_check(absf(am.dmg / am.rate - cap * g.AVA_TRADE) < 0.5, "its DPS is AVA_TRADE x the merge cap (it trades damage for control)")
	_check(am.fusions.size() == 5 and am.fusions.any(func(f): return f.id == "avalanche"), "Rolling Avalanche is one of its 5 paths")
	var picks: Array = g.pick_fusions(["slow", "burst", "power"], "x", [])
	_check(not picks.any(func(f): return f.id == "avalanche"), "Rolling Avalanche never comes up for other merges")
	var ra: FusionData = g.fusion_by_id("avalanche")
	var o := {}
	for op in g.tower_options(am):
		if op.id == "avalanche":
			o = op
	_check(not o.is_empty(), "Rolling Avalanche is offered on it")
	if not o.is_empty():
		g.level_tower(am, o)
		_check(absf(am.ava_roll - 0.3) < 1e-4, "one point of Rolling Avalanche: the wave rolls 30%% farther (ava_roll %.2f)" % am.ava_roll)
	print("AVA +1 ROLL dmg %.1f rate %.2f splash %.1f roll %.2f" % [am.dmg, am.rate, am.splash, am.ava_roll])
	# ---- the wave's pushes, on one enemy each
	g.start_wave()
	await _frames(2)
	S.spawn_q = []
	for e in S.enemies:
		e.dead = true
	g.spawn("grunt", 300.0)
	var e: Enemy = S.enemies[S.enemies.size() - 1]
	var d0 := e.d
	g.ava_push(e, 36.0)
	for i in 20:
		S.paused = false
		await get_tree().physics_frame
	print("grunt pushed: push_t %.2f spd %.0f slow %.2f d %.1f -> %.1f" % [e.push_t, e.push_spd, e.slow, d0, e.d])
	_check(e.slow >= g.AVA_WAVE_SLOW - 1e-4 and e.push_spd > 0, "a grunt the wave reaches is slowed and pushed back")
	e.dead = true
	g.spawn("grunt", 300.0)
	var b: Enemy = S.enemies[S.enemies.size() - 1]
	b.boss = true
	b.pushback_immune = true
	var bd := b.d
	g.ava_push(b, 36.0)
	_check(absf((bd - b.d) - 36.0 * g.AVA_BOSS_PUSH) < 0.01, "a boss is only nudged (%.1f px of 36)" % (bd - b.d))
	b.push_n = 0
	b.push_at = -99.0
	S.fury = true
	bd = b.d
	g.ava_push(b, 36.0)
	_check(b.d == bd, "during the wave's fury nothing is pushed, not even a nudge")
	S.fury = false
	b.boss = false
	bd = b.d
	g.ava_push(b, 36.0)
	_check(b.d == bd and b.push_t <= 0.0, "an unpushable enemy is only slowed")
	b.dead = true
	S.spawn_q = []
	await _frames(2)
	# ---- in a real wave
	print("AVA MAX dmg %.1f rate %.2f range %.0f splash %.1f slow %.2f roll %.2f lead %.2f" % [am.dmg, am.rate, g.t_range(am), am.splash, am.slow, am.ava_roll, g.merge_lead(am)])
	await _unblock(g)
	var at := Vector2(am.x, Board.SY(am.y))
	S.hero.x = am.x - 160
	get_tree().process_frame.connect(func():
		for en in S.enemies:
			if not en.has_meta("tough"):
				en.set_meta("tough", true)
				en.max *= 30.0
				en.hp = en.max)
	await _unblock(g)
	g.start_wave()
	var n := { ava_charge = 0, ava_boulder = 0, ava_shatter = 0, ava_wave = 0 }
	var shots := 0
	var pushed := {}
	var last_d := {}
	for i in 1800:
		await get_tree().process_frame
		for en in S.enemies:
			if last_d.has(en) and en.d < last_d[en] - 0.5 and en.push_t > 0:
				pushed[en] = true
			last_d[en] = en.d
		for f in S.fx:
			if f.get("tw") != am or f.get("_seen", false):
				continue
			f._seen = true
			n[f.k] = n.get(f.k, 0) + 1
			if f.k == "ava_charge" and shots < 3:
				shots += 1
				await get_tree().create_timer(f.secs * 0.75).timeout
				await _crop("charge_%d" % shots, at, Vector2(70, 80), 4)
		if shots >= 3 and n.ava_wave >= 3 and pushed.size() >= 2:
			break
	print("fx %s; enemies pushed back by the wave: %d" % [n, pushed.size()])
	_check(n.ava_charge > 0 and n.ava_boulder > 0 and n.ava_shatter > 0 and n.ava_wave > 0, "it charges, lobs its boulder, shatters and sends the snow wave")
	_check(pushed.size() > 0, "the snow wave pushes enemies back up the path")
	_done()


func _done() -> void:
	print("AVALANCHE DONE fails=%d" % fails)
	get_tree().quit(1 if fails else 0)
