## Storm Saw (disc+tesla, art_src/towers/merges/disc_tesla) in a real run: Razor Disc and Tesla Coil are merged.
## Checks: the loader finds storm_saw.glb and its tower.json (fx, heat_script, charge_tips), the stats (a long charge,
## DPS = SAW_TRADE x the merge cap), no inherited chain / splash / burn / hex / pierce / ..., the visible charge-up on the
## model (the disc spins up, the posts lean in, the disc is gone while the saw is out), one throw (the saw leaves the mount,
## cuts and zaps up to SAW_BOUNCES + 1 REAL enemies, each at most once, every landing on the enemy it hits, each hop within
## SAW_REACH, then flies home), a target cut down in flight (the saw picks a real enemy or goes home, never empty space),
## moving enemies (the landing leads them), and the damage over time against the merge DPS cap.
## Writes a frame sequence (seq/) for the in-game GIF (STORM_FAR=1: the crowd ~170 px out so the flight shows).
## DISPLAY=:5 godot --path godot --rendering-driver opengl3 --resolution 1600x900 res://tests/storm_saw.tscn -- <out dir>
extends Node

var out := "user://storm_saw"
var fails := 0
var main: Main


func _check(ok: bool, what: String) -> void:
	print(("ok   " if ok else "FAIL ") + what)
	if not ok:
		fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(name: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var im := get_viewport().get_texture().get_image()
	im.resize(int(im.get_width() * 0.8), int(im.get_height() * 0.8), Image.INTERPOLATE_BILINEAR)
	im.save_png(out.path_join("seq").path_join(name + ".png"))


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


## A tough, still enemy at path distance d.
func _enemy(g: Game, d: float, lane := 0, type := "brute"):
	g.spawn(type, d, lane)
	var e = g.S.enemies[g.S.enemies.size() - 1]
	e.max *= 4000.0
	e.hp = e.max
	e.speed = 0.0
	return e


func _clear(g: Game) -> void:
	g.S.spawn_q.clear()
	for e in g.S.enemies:
		e.dead = true
	g.S.enemies = g.S.enemies.filter(func(e): return not e.dead)


func _until(g: Game, cond: Callable, timeout: float) -> bool:
	var t0: float = g.S.time
	while g.S.time - t0 < timeout:
		if cond.call():
			return true
		await get_tree().process_frame
	return cond.call()


func _seen_fx(S, kinds: Dictionary, tw) -> void:
	for f in S.fx:
		if f.get("tw") != tw or f.get("_seen", false):
			continue
		if kinds.has(f.k):
			f._seen = true
			kinds[f.k].append(S.time)


func _model(t: Tower) -> Node:
	var v = t.get_meta("view") if t.has_meta("view") else null
	if v != null and is_instance_valid(v) and v.get("model") != null:
		return v.model
	return null


## Logs the Storm Saw fx events of tower tw once each: [{k, f}]
func _collect(S, log: Array, tw) -> void:
	for f in S.fx:
		if f.get("tw") != tw or f.get("_seen", false):
			continue
		if f.k in ["saw_leg", "saw_hit", "saw_zap", "saw_catch"]:
			f._seen = true
			var c: Dictionary = f.duplicate()
			c.at = S.time
			if f.k == "saw_hit" or f.k == "saw_zap":
				c.alive = f.e != null and not f.e.dead and S.enemies.has(f.e)
				c.epos = f.e.pos() if f.e != null else Vector2.ZERO
			log.append(c)


func _count(log: Array, k: String) -> int:
	return log.filter(func(c): return c.k == k).size()


## Checks one throw's event log against the rules; returns the hit enemies.
func _check_throw(g: Game, t: Tower, log: Array, label: String, max_err := 4.0, hop_tol := 3.0) -> Array:
	var legs := log.filter(func(c): return c.k == "saw_leg")
	var hits := log.filter(func(c): return c.k == "saw_hit")
	var zaps := log.filter(func(c): return c.k == "saw_zap")
	var enemies := []
	for h in hits:
		enemies.append(h.e)
	_check(legs.size() > 0 and legs[0].get("mount", false), "%s: the first flight starts at the mount" % label)
	_check(hits.size() >= 1 and hits.size() <= Game.SAW_BOUNCES + 1, "%s: %d cuts (1 .. %d)" % [label, hits.size(), Game.SAW_BOUNCES + 1])
	var uniq := {}
	for e in enemies:
		uniq[e] = true
	_check(uniq.size() == enemies.size(), "%s: every enemy is cut at most once per throw" % label)
	_check(hits.all(func(h): return h.alive), "%s: every cut lands on a living, real enemy that is in the run" % label)
	_check(hits.all(func(h): return not h.e.fake), "%s: no cut on a fake (decoy) enemy" % label)
	_check(zaps.size() == hits.size(), "%s: every cut is followed by a zap (%d / %d)" % [label, zaps.size(), hits.size()])
	# landing: each cut's flight ended on the enemy it hit (the flight before it in the log)
	var worst := 0.0
	var last_leg = null
	var hop_ok := true
	var prev = null
	var li := 0
	for c in log:
		if c.k == "saw_leg" and not c.get("home", false):
			last_leg = c
		elif c.k == "saw_hit":
			if last_leg != null:
				worst = maxf(worst, Vector2(last_leg.x, last_leg.y).distance_to(c.epos))
				if prev != null and Vector2(last_leg.x0, last_leg.y0).distance_to(prev) > hop_tol:
					hop_ok = false
			prev = c.epos
	print("%s: worst landing error %.1f px" % [label, worst])
	_check(worst <= max_err, "%s: every flight lands on the enemy it cuts (worst %.1f px, max %.0f)" % [label, worst, max_err])
	_check(hop_ok, "%s: every ricochet leaves from the enemy that was just cut (within %.0f px)" % [label, hop_tol])
	var far_hop := 0.0
	for i in range(1, hits.size()):
		far_hop = maxf(far_hop, hits[i - 1].epos.distance_to(hits[i].epos))
	_check(far_hop <= Game.SAW_REACH + 25.0, "%s: every hop is within SAW_REACH (longest %.0f px, reach %.0f; enemies drift a little)" % [label, far_hop, Game.SAW_REACH])
	var home = legs.filter(func(c): return c.get("home", false))
	_check(home.size() == 1 and Vector2(home[0].x, home[0].y).distance_to(Vector2(t.x, t.y)) < 1.0, "%s: one flight home, ending at the tower" % label)
	_check(_count(log, "saw_catch") == 1 and not t.saw_away, "%s: the saw is caught and the tower is free again" % label)
	return enemies


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size():
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out.path_join("seq"))
	get_tree().create_timer(900).timeout.connect(func(): print("TIMEOUT"); get_tree().quit(1))
	for id in Menus.FIRST_TIPS:
		Save.meta.tips[id] = true
	Save.settings.style3d_test = false
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	main.ui.menus.new_run("canal")
	main.ui.menus.start_run("gale", ["disc", "tesla", "frost", "laser"])
	await _frames(10)
	var g := main.game
	var S := g.S
	S.gold = 999999
	g.modal.connect(func(kind, _d):
		if kind == "level_up":
			(func():
				main.ui.close_modal()
				g.pick_offer(0)).call_deferred())
	MergeArt.clear_cache()
	var probe := Tower.new()
	probe.hybrid = true
	probe.type = "disc+tesla"
	var spec := MergeArt.resolve(probe)
	_check(str(spec.get("glb", "")).ends_with("merges/disc_tesla/storm_saw.glb"), "the merge loader finds storm_saw.glb")
	var cfg: Dictionary = spec.get("cfg", {})
	_check(cfg.get("parents", []) == ["disc", "tesla"], "tower.json: parents in recipe-key order (A disc, B tesla)")
	_check(str(cfg.get("fx", "")) != "" and str(cfg.get("heat_script", "")) != "" and (cfg.get("charge_tips", []) as Array).size() == 4, "tower.json: fx (saw / cut / zap / catch), heat_script (charge look) and 4 charge_tips")
	var anims: Dictionary = cfg.get("anims", {})
	_check(anims.keys()[0] == "idle" and anims.has("charge") and anims.has("fire") and anims.has("spawn"), "tower.json: clips idle (first), fire, spawn, charge")
	var spot := g.pos_at(S.map.path_len * 0.5)
	var placed := {}
	for type in ["disc", "tesla"]:
		var best := Vector2i(-1, -1)
		for c in g.build_cells():
			if g.build_problem(c.x, c.y, type) == "" and (best.x < 0 or g.cell_pos(c.x, c.y).distance_to(spot) < g.cell_pos(best.x, best.y).distance_to(spot)):
				best = c
		g.place_tower(best.x, best.y, type)
		placed[type] = S.towers[S.towers.size() - 1]
		spot = g.pos_at(S.map.path_len * 0.55)
	_max(g, placed.disc)
	_max(g, placed.tesla)
	await _frames(3)
	var pa: Tower = placed.disc
	var pb: Tower = placed.tesla
	var cap := 2.6 * maxf(pa.dmg / pa.rate, pb.dmg / pb.rate)
	print("parents: disc %.1f/%.2fs (%.0f dps), tesla %.1f/%.2fs (%.0f dps) -> cap %.1f dps" % [pa.dmg, pa.rate, pa.dmg / pa.rate,
		pb.dmg, pb.rate, pb.dmg / pb.rate, cap])
	g.try_merge(pa, pb)
	await _frames(3)
	var t: Tower = null
	for x: Tower in S.towers:
		if x.hybrid and x.type == "disc+tesla":
			t = x
	_check(t != null, "Razor Disc + Tesla Coil merge into the Storm Saw")
	if t == null:
		_done()
		return
	_check(t.stormsaw, "it is a Storm Saw (ricocheting saw)")
	_check(t.name.contains("Storm Saw"), "its name is Storm Saw (%s)" % t.name)
	var dps := t.dmg / t.rate
	print("SAW MERGED dmg %.1f rate %.2f dps %.1f (cap %.1f, %.2fx) range %.0f splash %.1f chain %.0f pierce %.0f multi %.0f hex %.2f burn %.2f brittle %.2f boss_bonus %.2f" % [
		t.dmg, t.rate, dps, cap, dps / cap, g.t_range(t), t.splash, t.chain, t.pierce, t.multi, t.hex, t.burn, t.brittle, t.boss_bonus])
	_check(absf(dps - cap * Game.SAW_TRADE) < 0.5, "its shot DPS is SAW_TRADE x the merge cap")
	_check(t.rate >= 2.2, "a long charge so the build-up is visible (rate %.2f s)" % t.rate)
	_check(is_zero_approx(t.chain) and is_zero_approx(t.chain_blast) and is_zero_approx(t.splash) and is_zero_approx(t.echo) and is_zero_approx(t.cluster) and is_zero_approx(t.mark),
		"no inherited chain / splash / echo / cluster / mark")
	_check(is_zero_approx(t.burn) and is_zero_approx(t.ramp) and is_zero_approx(t.orbital) and is_zero_approx(t.surge) and is_zero_approx(t.nova) and is_zero_approx(t.storm) and is_zero_approx(t.overload) and is_zero_approx(t.hex) and is_zero_approx(t.hex_nova),
		"no inherited burn / hex / heat ramp / orbital / surge / nova / storm / overload")
	_check(is_zero_approx(t.pierce) and is_zero_approx(t.brittle) and is_zero_approx(t.static_amp) and is_zero_approx(t.multi),
		"no inherited pierce / searing amp / static amp / multi-shot (pierce %.0f brittle %.2f)" % [t.pierce, t.brittle])
	await _unblock(g)
	g.start_wave()
	S.spawn_q.clear()
	await _frames(10)
	var L: float = S.map.path_len
	var ds := []
	var dd := 0.0
	while dd < L:
		var p: Vector2 = g.pos_at(dd, 0)
		ds.append([dd, p.distance_to(Vector2(t.x, t.y))])
		dd += 10.0
	var near_d := -1.0
	var best := 1e9
	for r in ds:
		if r[1] < best:
			best = r[1]
			near_d = r[0]
	print("path point nearest the tower: d=%.0f dist %.0f" % [near_d, best])
	t.aim = "first"
	S.sel = null
	main.ui.close_modal()
	var model := _model(t)
	_check(model != null, "the tower is drawn from its model")
	var spin: Node3D = model.find_child("SawSpin", true, false) if model else null
	var disc: Node3D = model.find_child("Disc", true, false) if model else null
	var hinges := []
	var tips := []
	if model:
		for k in 4:
			hinges.append(model.find_child("ProngHinge%d" % k, true, false))
			tips.append(model.find_child("ProngTip%d" % k, true, false))
	var hub: Node3D = model.find_child("Muzzle", true, false) if model else null
	_check(spin != null and disc != null and hub != null and hinges.all(func(h): return h != null) and tips.all(func(x): return x != null),
		"model nodes: SawSpin, Disc, Muzzle, ProngHinge0..3, ProngTip0..3")
	# ---------- 1. one throw at a cluster of 6 still enemies: the whole charge, flight, ricochets, return ----------
	var crowd := []
	for k in 6:
		crowd.append(_enemy(g, near_d - 70.0 + 28.0 * k))
	var hp0 := []
	for e in crowd:
		hp0.append(e.hp)
	t.cd = maxf(0.01, t.rate * S.mod_tower_rate) # a full charge from here
	var log := []
	var t0: float = S.time
	var w_early := 0.0
	var w_late := 0.0
	var a_prev := -1.0
	var t_prev := S.time
	var lean_max := 0.0
	var rest_q := []
	for h in hinges:
		rest_q.append(h.quaternion if h else Quaternion.IDENTITY)
	var radius0 := -1.0
	var radius1 := 0.0
	var disc_min_away := 9.0
	var disc_back := 0.0
	var caught_t := -1.0
	var seq := 0
	var next_shot: float = S.time
	while S.time - t0 < 14.0:
		await get_tree().process_frame
		_collect(S, log, t)
		var full: float = maxf(0.01, t.rate * S.mod_tower_rate)
		var c := clampf(1.0 - t.cd / full, 0.0, 1.0)
		if spin and spin.has_meta("saw_a") and not t.saw_away:
			var a: float = spin.get_meta("saw_a")
			var dt: float = S.time - t_prev
			if dt > 0.0 and a_prev >= 0.0 and dt < 0.1:
				var w := fposmod(a - a_prev + PI, TAU) - PI
				w /= dt
				if c < 0.15:
					w_early = maxf(w_early, w)
				if c > 0.95:
					w_late = maxf(w_late, w)
			a_prev = a
		t_prev = S.time
		if hub and tips[0] and not t.saw_away:
			var r := 0.0
			for tp in tips:
				var dv: Vector3 = tp.global_position - hub.global_position
				r += Vector2(dv.x, dv.z).length()
			r /= 4.0
			if c < 0.1 and radius0 < 0.0:
				radius0 = r
			if c > 0.95:
				radius1 = maxf(radius1, r) if radius1 > 0.0 else r
				radius1 = minf(radius1, r)
		for k in hinges.size():
			if hinges[k]:
				lean_max = maxf(lean_max, rad_to_deg((rest_q[k] as Quaternion).angle_to(hinges[k].quaternion)))
		if disc:
			if t.saw_away:
				disc_min_away = minf(disc_min_away, disc.scale.x)
			elif caught_t > 0.0 and S.time - caught_t > 0.4:
				disc_back = disc.scale.x
		if _count(log, "saw_catch") > 0 and caught_t < 0.0:
			caught_t = S.time
		if caught_t > 0.0 and S.time - caught_t > 0.5:
			break
		if S.time >= next_shot:
			await _shot("t_%04d" % seq)
			seq += 1
			next_shot += 0.1
	print("charge look: spin %.1f -> %.1f rad/s, posts lean max %.1f deg, tip ring radius %.3f -> %.3f, disc scale while away %.3f, back %.2f" % [w_early, w_late, lean_max, radius0, radius1, disc_min_away, disc_back])
	_check(w_early > 0.5 and w_late > w_early * 4.0, "charge look: the disc spins up (%.1f -> %.1f rad/s)" % [w_early, w_late])
	_check(lean_max > 5.0, "charge look: the posts lean in during the charge (%.1f deg)" % lean_max)
	_check(radius0 > 0.0 and radius1 > 0.0 and radius1 < radius0 - 0.04, "charge look: the post tips close in on the blade (%.3f -> %.3f m from the axis)" % [radius0, radius1])
	_check(disc_min_away < 0.01 and disc_back > 0.95, "the disc is hidden while the saw is out and back once it is caught (%.3f / %.2f)" % [disc_min_away, disc_back])
	var hit_enemies := _check_throw(g, t, log, "throw 1")
	_check(hit_enemies.size() == Game.SAW_BOUNCES + 1, "throw 1: 6 enemies in reach, so the saw cuts %d (SAW_BOUNCES + 1 = %d)" % [hit_enemies.size(), Game.SAW_BOUNCES + 1])
	var lost_ok := true
	var report := []
	for k in crowd.size():
		var e = crowd[k]
		var lost: float = hp0[k] - e.hp
		if hit_enemies.has(e):
			report.append("%.0f" % lost)
			if lost < t.dmg * 0.5 or lost > t.dmg * 1.8:
				lost_ok = false
		elif lost > 0.5:
			lost_ok = false
	print("hp lost by the hit enemies (shot %.1f): %s" % [t.dmg, report])
	_check(lost_ok, "each cut enemy lost about one shot (cut + zap), nobody else was hurt")
	# ---------- 2. the planned target is cut down in flight: the saw takes a real enemy or goes home ----------
	_clear(g)
	await _frames(2)
	var c2 := []
	for k in 5:
		c2.append(_enemy(g, near_d - 50.0 + 28.0 * k))
	t.cd = 0.0
	var log2 := []
	var victim = null
	var t1: float = S.time
	while S.time - t1 < 8.0:
		await get_tree().process_frame
		_collect(S, log2, t)
		var hits_so_far := _count(log2, "saw_hit")
		var legs_so_far := log2.filter(func(c): return c.k == "saw_leg" and not c.get("home", false))
		if victim == null and hits_so_far == 1 and legs_so_far.size() >= 2:
			# the second flight is in the air: its target dies now
			var lg = legs_so_far[legs_so_far.size() - 1]
			var bd := 1e9
			for e in c2:
				var dv: float = e.pos().distance_to(Vector2(lg.x, lg.y))
				if not e.dead and dv < bd:
					bd = dv
					victim = e
			if victim != null:
				victim.dead = true
				S.enemies = S.enemies.filter(func(e): return not e.dead)
		if _count(log2, "saw_catch") > 0:
			break
	_check(victim != null, "retarget: the second flight's target was removed in flight")
	var hits2 := log2.filter(func(c): return c.k == "saw_hit")
	_check(hits2.all(func(h): return h.e != victim and h.alive), "retarget: the dead enemy is never cut; every cut is on a living enemy")
	_check(hits2.size() >= 2, "retarget: the saw picked a new real enemy and kept going (%d cuts)" % hits2.size())
	_check(_count(log2, "saw_catch") == 1 and not t.saw_away, "retarget: the saw still comes home")
	# ---------- 3. moving enemies: the flights lead them ----------
	_clear(g)
	await _frames(2)
	var c3 := []
	for k in 5:
		var e = _enemy(g, near_d - 190.0 + 30.0 * k)
		e.speed = 60.0
		c3.append(e)
	t.cd = 0.0
	var log3 := []
	var t2: float = S.time
	while S.time - t2 < 10.0:
		await get_tree().process_frame
		_collect(S, log3, t)
		if _count(log3, "saw_catch") > 0:
			break
	_check_throw(g, t, log3, "moving", 25.0, 12.0) # a still-walking enemy drifts ~7 px in the 0.12 s between the cut and the next flight
	# ---------- 4. sustained damage vs cap: a crowd of 5 in reach ----------
	_clear(g)
	await _frames(2)
	t.cd = 0.0
	crowd = []
	var crowd_d := near_d - 60.0
	if OS.has_environment("STORM_FAR"): # the GIF run: a crowd ~170 px from the tower so the saw's flights show
		for r in ds:
			if r[1] > 150.0 and r[1] < 190.0 and r[0] < near_d:
				crowd_d = r[0]
	for k in 5:
		crowd.append(_enemy(g, crowd_d + 30.0 * k))
	var scr: Vector2 = main.board.get_global_transform_with_canvas() * Vector2(t.x, Board.SY(t.y)) * 0.8
	print("TOWER_SCREEN %.0f %.0f (frames are 0.8x of the window)" % [scr.x, scr.y])
	seq = 0
	next_shot = S.time
	var d0: float = t.dmg_total
	var run0: float = S.time
	var log4 := []
	while S.time - run0 < 16.0:
		await get_tree().process_frame
		_collect(S, log4, t)
		if S.time >= next_shot:
			await _shot("f_%04d" % seq)
			seq += 1
			next_shot += 1.0 / 10.0
	var dealt: float = t.dmg_total - d0
	var secs: float = S.time - run0
	var throws := log4.filter(func(c): return c.k == "saw_leg" and c.get("mount", false)).size()
	print("traits: hex %.2f hex_nova %.2f burn %.2f orbital %.0f surge %.0f ramp %.2f pierce %.0f" % [t.hex, t.hex_nova, t.burn, t.orbital, t.surge, t.ramp, t.pierce])
	print("crowd: %d throws, %d cuts, %d zaps, %d catches in %.1f s" % [throws, _count(log4, "saw_hit"), _count(log4, "saw_zap"), _count(log4, "saw_catch"), secs])
	print("sustained: dealt %.0f over %.1f s = %.1f dps total = %.2fx cap (%.1f), crowd of 5" % [dealt, secs, dealt / secs, dealt / secs / cap, cap])
	_check(throws >= 4 and _count(log4, "saw_catch") >= throws - 1, "it keeps throwing and catching the saw (%d throws)" % throws)
	_check(log4.filter(func(c): return c.k == "saw_hit").all(func(h): return h.alive), "every cut in the crowd run landed on a living enemy in the run")
	var avg := 0.0
	for k in crowd.size():
		var e = crowd[k]
		print("  crowd %d: lost %.0f hp = %.1f dps = %.2fx cap" % [k, e.max - e.hp, (e.max - e.hp) / secs, (e.max - e.hp) / secs / cap])
		avg += (e.max - e.hp) / secs / cap
	avg /= crowd.size()
	print("average per-enemy damage over %.1f s = %.2fx cap (every enemy in reach is cut once per throw)" % [secs, avg])
	_check(avg > 0.6 and avg < 1.3, "DPS near the cap: %.2fx the merge cap per enemy (0.6..1.3 allowed)" % avg)
	print("frames captured: %d" % seq)
	_done()


func _done() -> void:
	print("STORM SAW DONE fails=%d" % fails)
	get_tree().quit(1 if fails else 0)
