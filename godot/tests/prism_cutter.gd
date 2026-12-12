## Prism Cutter (disc+laser, art_src/towers/merges/disc_laser) in a real run: Razor Disc and Prism Laser are merged.
## Checks: the loader finds prism_cutter.glb and its tower.json (fx, heat_script), the stats (a CUTTER_RATE s launch, shot
## DPS = CUTTER_TRADE x the merge cap, no beam / laser heat ramp), no inherited chain / splash / burn / hex / pierce / prism /
## phase lock / ..., the visible charge-up on the model (a saw of laser light between the yoke's arms grows from a spark,
## spins up and brightens; the launch flare), the launched saw homing in on its target, cuts only on real living enemies in contact (a fake decoy is
## never cut or chased), the ramp (x1.0 .. x2.0, +0.1 a cut) and the size (to +50%), each saw's own ramp, the reset on a new
## enemy, the 30 s first-target cap, the 8 s life after the first target dies (retarget to the nearest, then fade), the
## home-and-fade when nothing is near, at most 2 saws (3 from hybrid level CUTTER_UP_LVL), and the single-target DPS
## (unramped, ramped, 2 saws, 3 saws) against the merge DPS cap.
## Writes frame sequences (seq/) for the in-game GIF: g_ (walkers: homing, ramp growth, retarget, the 8 s life, 2 saws).
## DISPLAY=:5 godot --path godot --rendering-driver opengl3 --resolution 1600x900 res://tests/prism_cutter.tscn -- <out dir>
extends Node

var out := "user://prism_cutter"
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


## A tough enemy (no armor) at path distance d; still unless speed is given.
func _enemy(g: Game, d: float, speed := 0.0, type := "grunt"):
	g.spawn(type, d, 0)
	var e = g.S.enemies[g.S.enemies.size() - 1]
	e.max *= 4000.0
	e.hp = e.max
	e.speed = speed
	return e


func _clear(g: Game) -> void:
	g.S.spawn_q.clear()
	for e in g.S.enemies:
		e.dead = true
	g.S.enemies = g.S.enemies.filter(func(e): return not e.dead)


func _model(t: Tower) -> Node:
	var v = t.get_meta("view") if t.has_meta("view") else null
	if v != null and is_instance_valid(v) and v.get("model") != null:
		return v.model
	return null


## Logs the Prism Cutter fx events of tower tw once each (with the cut enemy's state right after the cut).
func _collect(S, log: Array, tw) -> void:
	for f in S.fx:
		if f.get("tw") != tw or f.get("_seen", false):
			continue
		if f.k in ["cutter_launch", "cutter_cut", "cutter_retarget", "cutter_fade"]:
			f._seen = true
			var c: Dictionary = f.duplicate()
			c.at = S.time
			if f.k == "cutter_cut":
				c.alive = f.e != null and is_instance_valid(f.e) and S.enemies.has(f.e)
				c.fake = f.e.fake
				c.epos = f.e.pos()
				c.er = f.e.r
				c.hp = f.e.hp
				var sw = _saw(tw, f.id)
				c.sx = sw.x if sw else f.x
				c.sy = sw.y if sw else f.y
			log.append(c)


func _saw(t: Tower, id: int):
	for sw in t.cutter_saws:
		if sw.id == id:
			return sw
	return null


func _count(log: Array, k: String, id := -1) -> int:
	return log.filter(func(c): return c.k == k and (id < 0 or c.id == id)).size()


func _cuts(log: Array, id := -1) -> Array:
	return log.filter(func(c): return c.k == "cutter_cut" and (id < 0 or c.id == id))


## Waits until every saw of t is spent (or timeout), then hides the old fx.
func _spent(t: Tower, timeout := 60.0) -> void:
	var S = main.game.S
	var t0: float = S.time
	while not t.cutter_saws.is_empty() and S.time - t0 < timeout:
		await get_tree().process_frame
	for f in S.fx:
		f._seen = true


## Ends every saw of t now (between sections).
func _reset(g: Game, t: Tower) -> void:
	t.cutter_saws.clear()
	_clear(g)
	await _frames(3)
	for f in g.S.fx:
		f._seen = true


## Runs until cond() or timeout s of game time, logging; optional frames.
func _run(S, t: Tower, log: Array, timeout: float, cond: Callable, shots := "", fps := 10.0) -> void:
	var t0: float = S.time
	var seq := 0
	var next_shot: float = S.time
	while S.time - t0 < timeout:
		await get_tree().process_frame
		_collect(S, log, t)
		if cond.call():
			break
		if shots != "" and S.time >= next_shot:
			await _shot("%s_%04d" % [shots, seq])
			seq += 1
			next_shot += 1.0 / fps


## Each saw's damage per second over its cuts in [a, b): (sum of its cuts) / (its cut count x tick) — the steady rate.
## Every cut is on a real enemy that is alive in the run, except that an enemy's last cut may kill it (hp <= 0 after it).
func _landed(log: Array) -> bool:
	var by := {}
	for c in _cuts(log):
		if c.fake:
			return false
		by[c.e] = by.get(c.e, []) + [c]
	for e in by:
		var arr: Array = by[e]
		for i in arr.size():
			var c: Dictionary = arr[i]
			if not c.alive and not (c.hp <= 0.0 and i == arr.size() - 1):
				return false
	return true


func _rate_of(log: Array, id: int, base: float, a: float, b: float) -> float:
	var cs := _cuts(log, id).filter(func(c): return c.at >= a and c.at < b)
	var tot := 0.0
	for c in cs:
		tot += base * float(c.mul)
	return tot / maxf(1e-6, cs.size() * Game.CUTTER_TICK)


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size():
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out.path_join("seq"))
	get_tree().create_timer(1500).timeout.connect(func(): print("TIMEOUT"); get_tree().quit(1))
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
	probe.type = "disc+laser"
	var spec := MergeArt.resolve(probe)
	_check(str(spec.get("glb", "")).ends_with("merges/disc_laser/prism_cutter.glb"), "the merge loader finds prism_cutter.glb")
	var cfg: Dictionary = spec.get("cfg", {})
	_check(cfg.get("parents", []) == ["disc", "laser"], "tower.json: parents in recipe-key order (A disc, B laser)")
	_check(str(cfg.get("fx", "")) != "" and str(cfg.get("heat_script", "")) != "", "tower.json: fx (saws / cuts / launch / fade) and heat_script (charge look)")
	_check(str(cfg.get("yaw", "")) == "Turret" and str(cfg.get("pitch", "")) == "-", "tower.json: the turret turns (yaw Turret), no pitch")
	var anims: Dictionary = cfg.get("anims", {})
	_check(anims.keys()[0] == "idle" and anims.has("charge") and anims.has("fire") and anims.has("spawn"), "tower.json: clips idle (first), fire, spawn, charge")
	_check(DB.recipes["disc+laser"].name == "Prism Cutter", "the recipe is named Prism Cutter")
	var spot := g.pos_at(S.map.path_len * 0.5)
	var placed := {}
	for type in ["disc", "laser"]:
		var best := Vector2i(-1, -1)
		for c in g.build_cells():
			if g.build_problem(c.x, c.y, type) == "" and (best.x < 0 or g.cell_pos(c.x, c.y).distance_to(spot) < g.cell_pos(best.x, best.y).distance_to(spot)):
				best = c
		g.place_tower(best.x, best.y, type)
		placed[type] = S.towers[S.towers.size() - 1]
		spot = g.pos_at(S.map.path_len * 0.55)
	_max(g, placed.disc)
	_max(g, placed.laser)
	await _frames(3)
	var pa: Tower = placed.disc
	var pb: Tower = placed.laser
	var cap := 2.6 * maxf(pa.dmg / pa.rate, pb.dmg / pb.rate)
	print("parents: disc %.1f/%.2fs (%.0f dps), laser %.1f/%.2fs (%.0f dps, ramp %.2f) -> cap %.1f dps" % [pa.dmg, pa.rate, pa.dmg / pa.rate,
		pb.dmg, pb.rate, pb.dmg / pb.rate, pb.ramp, cap])
	g.try_merge(pa, pb)
	await _frames(3)
	var t: Tower = null
	for x: Tower in S.towers:
		if x.hybrid and x.type == "disc+laser":
			t = x
	_check(t != null, "Razor Disc + Prism Laser merge into the Prism Cutter")
	if t == null:
		_done()
		return
	_check(t.cutter and not t.beam and not t.lance and not t.ripper and not t.stormsaw, "it is a Prism Cutter (launched homing saws, not a beam)")
	_check(g.tower_name(t).contains("Prism Cutter"), "its name is Prism Cutter (%s)" % g.tower_name(t))
	var dps := t.dmg / t.rate
	print("CUTTER MERGED dmg %.1f rate %.2f dps %.1f (cap %.1f, %.2fx) range %.0f lvl %d splash %.1f chain %.0f pierce %.0f multi %.0f hex %.2f burn %.2f ramp %.2f prism %.2f phase_lock %.2f brittle %.2f boss_bonus %.2f slow %.2f" % [
		t.dmg, t.rate, dps, cap, dps / cap, g.t_range(t), t.lvl, t.splash, t.chain, t.pierce, t.multi, t.hex, t.burn, t.ramp, t.prism, t.phase_lock, t.brittle, t.boss_bonus, t.slow])
	_check(absf(dps - cap * Game.CUTTER_TRADE) < 0.5, "its shot DPS is CUTTER_TRADE x the merge cap (%.1f vs %.1f)" % [dps, cap * Game.CUTTER_TRADE])
	_check(absf(t.rate - Game.CUTTER_RATE) < 0.01, "a slow %.1f s launch so the charge is visible (rate %.2f s)" % [Game.CUTTER_RATE, t.rate])
	_check(is_zero_approx(t.chain) and is_zero_approx(t.chain_blast) and is_zero_approx(t.splash) and is_zero_approx(t.echo) and is_zero_approx(t.cluster) and is_zero_approx(t.mark),
		"no inherited chain / splash / echo / cluster / mark")
	_check(is_zero_approx(t.burn) and is_zero_approx(t.ramp) and is_zero_approx(t.heat_gain) and is_zero_approx(t.phase_lock) and is_zero_approx(t.prism) and not t.melt and is_zero_approx(t.orbital) and is_zero_approx(t.surge) and is_zero_approx(t.nova) and is_zero_approx(t.storm) and is_zero_approx(t.overload) and is_zero_approx(t.hex) and is_zero_approx(t.hex_nova),
		"no inherited burn / hex / laser heat ramp, heat gain, melt, phase lock, prism split / orbital / surge / nova / storm / overload (the saw ramp replaces the laser's)")
	_check(is_zero_approx(t.pierce) and is_zero_approx(t.brittle) and is_zero_approx(t.static_amp) and is_zero_approx(t.multi),
		"no inherited pierce / searing amp / static amp / multi-shot")
	_check(g.cutter_max(t) == Game.CUTTER_MAX, "%d saws out at once at level %d" % [g.cutter_max(t), t.lvl])
	await _unblock(g)
	g.start_wave()
	S.spawn_q.clear()
	await _frames(10)
	_clear(g)
	var R: float = g.t_range(t)
	var o := Vector2(t.x, t.y)
	var L: float = S.map.path_len
	var ds := []
	var dd := 0.0
	while dd < L:
		ds.append([dd, g.pos_at(dd, 0).distance_to(o)])
		dd += 5.0
	# the target: the furthest path point 110..150 px out (so "first" picks it)
	var d_t := -1.0
	for r in ds:
		if r[1] > 110.0 and r[1] < 150.0:
			d_t = maxf(d_t, r[0])
	print("range %.0f; target point d=%.0f (%.0f px out)" % [R, d_t, g.pos_at(d_t, 0).distance_to(o)])
	t.aim = "first"
	S.sel = null
	main.ui.close_modal()
	var model := _model(t)
	_check(model != null, "the tower is drawn from its model")
	var spin: Node3D = model.find_child("SawSpin", true, false) if model else null
	var gteeth: GeometryInstance3D = model.find_child("LaserSaw", true, false) if model else null
	var gcore: GeometryInstance3D = model.find_child("GlowSawCore", true, false) if model else null
	var hub: Node3D = model.find_child("Core", true, false) if model else null
	_check(spin != null and hub != null and gteeth != null and gcore != null and spin.is_ancestor_of(gteeth) and hub.is_ancestor_of(spin),
		"model nodes: Core > SawSpin > LaserSaw + GlowSawCore (the laser saw between the arms); no prism, no prism glow")
	_check(model != null and model.find_child("GlowPrism", true, false) == null and model.find_child("Prism", true, false) == null, "the prism and its glow are gone from the model")
	var base: float = g.cutter_base(t, t.dmg * S.mod_tower_dmg * g.tower_mode_mul())
	print("a cut's base damage %.2f (%.4f of the shot); fully ramped x%.1f = %.2f" % [base, base / t.dmg, Game.CUTTER_RAMP_MAX, base * Game.CUTTER_RAMP_MAX])
	if args.has("gif"):
		# only the in-game GIF run (frames in seq/)
		await _gif_run(g, S, t, d_t, base)
		_done()
		return
	# ---------- 1. the charge look, the launch, homing, the ramp and size on one still enemy (one saw); a fake decoy ----------
	var e1 = _enemy(g, d_t)
	var decoy = _enemy(g, d_t - 30.0)
	decoy.fake = true
	t.cd = maxf(0.01, t.rate * S.mod_tower_rate) # a full charge from here
	var log := []
	var t0: float = S.time
	var w_early := 0.0
	var w_late := 0.0
	var a_prev := -1.0
	var t_prev := S.time
	var glow_early := 9.0
	var glow_late := 0.0
	var size_early := 9.0
	var size_late := 0.0
	var dist_track := []
	var first_contact := -1.0
	var launched_t := -1.0
	var sizes := []
	while S.time - t0 < 14.0:
		await get_tree().process_frame
		_collect(S, log, t)
		var full: float = maxf(0.01, t.rate * S.mod_tower_rate)
		var c := clampf(1.0 - t.cd / full, 0.0, 1.0)
		if spin and spin.has_meta("pc_a") and launched_t < 0.0:
			var a: float = spin.get_meta("pc_a")
			var dt: float = S.time - t_prev
			if dt > 0.0 and a_prev >= 0.0 and dt < 0.1:
				var w := (fposmod(a - a_prev + PI, TAU) - PI) / dt
				if c < 0.15:
					w_early = maxf(w_early, w)
				if c > 0.95:
					w_late = maxf(w_late, w)
			a_prev = a
			if gteeth:
				var vis := (1.0 - gteeth.transparency) if gteeth.visible else 0.0
				if c > 0.1 and c < 0.15: # (past the launch flash: setting a full charge just above reads as a launch)
					glow_early = minf(glow_early, vis)
					size_early = minf(size_early, spin.scale.x)
				if c > 0.97:
					glow_late = maxf(glow_late, vis)
					size_late = maxf(size_late, spin.scale.x)
		t_prev = S.time
		if launched_t < 0.0 and _count(log, "cutter_launch") > 0:
			launched_t = S.time
			t.cd = 999.0 # one saw in this section
		for sw in t.cutter_saws:
			if sw.id == t.cutter_n:
				dist_track.append(Vector2(sw.x, sw.y).distance_to(e1.pos()))
				sizes.append(sw.size)
				if sw.on and first_contact < 0.0:
					first_contact = S.time
		if _cuts(log).size() >= 14:
			break
	print("charge look: spin %.1f -> %.1f rad/s; laser saw size %.2f -> %.2f, light %.2f -> %.2f" % [w_early, w_late, size_early, size_late, glow_early, glow_late])
	_check(w_early > 0.5 and w_late > w_early * 4.0, "charge look: the laser saw between the arms spins up (%.1f -> %.1f rad/s)" % [w_early, w_late])
	_check(size_early < 0.2 and size_late > 0.95, "charge look: the laser saw grows from a spark to full size (%.2f -> %.2f)" % [size_early, size_late])
	_check(glow_early < 0.45 and glow_late > 0.9, "charge look: the laser saw brightens with the charge (%.2f -> %.2f)" % [glow_early, glow_late])
	_check(_count(log, "cutter_launch") == 1, "one saw launched (%d)" % _count(log, "cutter_launch"))
	var dmin: float = dist_track.min() if dist_track.size() else 1e9
	var dmono := true
	for i in range(1, dist_track.size()):
		if dist_track[i - 1] > 20.0 and dist_track[i] > dist_track[i - 1] + 0.5:
			dmono = false
	print("homing: distance to the target %.0f -> %.0f px; first contact %.2f s after launch" % [dist_track[0] if dist_track.size() else -1.0, dmin, first_contact - launched_t])
	_check(dist_track.size() > 0 and dist_track[0] > 60.0 and dmin < 8.0 and dmono, "homing: the saw closes on its target every frame until it is on it")
	_check(first_contact > 0.0 and first_contact - launched_t < 0.8, "homing: it reaches the target %.0f px out in %.2f s" % [dist_track[0] if dist_track.size() else -1.0, first_contact - launched_t])
	var cs := _cuts(log)
	var muls := cs.map(func(c): return snappedf(c.mul, 0.01))
	print("cuts: %d, ramp %s" % [cs.size(), muls])
	var want := []
	for k in cs.size():
		want.append(snappedf(minf(Game.CUTTER_RAMP_MAX, 1.0 + Game.CUTTER_RAMP * k), 0.01))
	_check(muls == want, "ramp: x1.0, +0.1 a consecutive cut, capped at x%.1f" % Game.CUTTER_RAMP_MAX)
	_check(cs.all(func(c): return c.alive and not c.fake and c.e == e1), "every cut lands on the living, real target (none on the fake decoy)")
	var worst := 0.0
	for c in cs:
		worst = maxf(worst, (c.epos as Vector2).distance_to(Vector2(c.sx, c.sy)) - c.er)
	_check(worst <= Game.CUTTER_R * 1.5 + 0.5, "every cut is where the saw is (worst %.1f px beyond the body)" % worst)
	var hp_ok := true
	var prev_hp: float = e1.max
	for c in cs:
		if absf((prev_hp - c.hp) - base * c.mul) > base * 0.01:
			hp_ok = false
		prev_hp = c.hp
	_check(hp_ok, "each cut takes base x ramp off the target's hp")
	_check(is_equal_approx(decoy.hp, decoy.max), "the fake decoy was never hurt")
	var gaps := []
	for i in range(1, cs.size()):
		gaps.append(cs[i].at - cs[i - 1].at)
	var mean_gap := 0.0
	for x in gaps:
		mean_gap += x / maxf(1, gaps.size())
	_check(absf(mean_gap - Game.CUTTER_TICK) < 0.02, "a cut every %.2f s while in contact (mean %.3f s)" % [Game.CUTTER_TICK, mean_gap])
	var s_last: float = sizes[sizes.size() - 1] if sizes.size() else 0.0
	print("size: %.2f at the start, %.2f fully ramped" % [sizes[0] if sizes.size() else 0.0, s_last])
	_check(sizes.size() and sizes[0] < 1.02 and absf(s_last - (1.0 + Game.CUTTER_GROW)) < 0.03, "size grows with the ramp to +%.0f%% (%.2f)" % [Game.CUTTER_GROW * 100, s_last])
	# DPS: one saw unramped (its first cut's rate) and fully ramped
	var unr1: float = base / Game.CUTTER_TICK
	var ramp1: float = _rate_of(log, t.cutter_n, base, cs[11].at if cs.size() > 12 else 0.0, 1e9)
	print("ONE SAW: unramped %.1f dps = %.2fx cap; fully ramped %.1f dps = %.2fx cap" % [unr1, unr1 / cap, ramp1, ramp1 / cap])
	# ---------- 2. two saws on one enemy: each its own ramp; the 2nd waits a launch; no 3rd; 2-saw DPS ----------
	await _reset(g, t)
	var e2 = _enemy(g, d_t)
	t.cd = 0.0
	var log2 := []
	var st := { both_t = -1.0, third = false, two = false } # (lambdas capture locals by value: shared state lives in a Dictionary)
	await _run(S, t, log2, 25.0, func():
		if t.cutter_saws.size() > Game.CUTTER_MAX:
			st.third = true
		if t.cutter_saws.size() == 2:
			st.two = true
		if st.both_t < 0.0 and t.cutter_saws.size() == 2 and t.cutter_saws.all(func(sw): return sw.mul >= Game.CUTTER_RAMP_MAX - 1e-6):
			st.both_t = S.time
		return st.both_t > 0.0 and S.time - st.both_t > 6.0)
	var both_t: float = st.both_t
	var third: bool = st.third
	var two_seen: bool = st.two
	var ids := []
	for c in log2:
		if c.k == "cutter_launch":
			ids.append(c.id)
	var launches := log2.filter(func(c): return c.k == "cutter_launch")
	print("two saws: launches at %s" % [launches.map(func(c): return snappedf(c.at - launches[0].at, 0.01))])
	_check(two_seen and not third and launches.size() == 2, "two saws out at once, never a third (%d launches in %.0f s)" % [launches.size(), S.time - launches[0].at])
	_check(launches.size() == 2 and absf(launches[1].at - launches[0].at - t.rate * S.mod_tower_rate) < 0.1, "the 2nd saw launches one charge (%.1f s) after the 1st" % (t.rate * S.mod_tower_rate))
	var c2 := _cuts(log2, ids[1]) if ids.size() > 1 else []
	var c1_at_2 := _cuts(log2, ids[0]).filter(func(c): return c2.size() and c.at <= c2[0].at)
	_check(c2.size() > 0 and is_equal_approx(c2[0].mul, 1.0) and c1_at_2.size() and c1_at_2[c1_at_2.size() - 1].mul >= Game.CUTTER_RAMP_MAX - 1e-6,
		"each saw keeps its own ramp: the 2nd starts at x1.0 on the enemy the 1st has at x%.1f" % Game.CUTTER_RAMP_MAX)
	var hp_a: float = e2.hp
	var ta: float = S.time
	var r_a: float = _rate_of(log2, ids[0], base, both_t, 1e9) if ids.size() > 1 else 0.0
	var r_b: float = _rate_of(log2, ids[1], base, both_t, 1e9) if ids.size() > 1 else 0.0
	# the hp-window measurement over the 6 s both were ramped
	var cw := _cuts(log2).filter(func(c): return c.at > both_t)
	var dealt_w := 0.0
	for c in cw:
		dealt_w += base * c.mul
	var t_first: float = cw[0].at if cw.size() else 0.0
	var t_last: float = cw[cw.size() - 1].at if cw.size() else 1.0
	var two_unr := 2.0 * base / Game.CUTTER_TICK
	print("TWO SAWS: unramped %.1f dps = %.2fx cap; fully ramped %.1f + %.1f = %.1f dps = %.3fx cap (window: %d cuts, %.1f hp in %.2f s = %.3fx)" % [
		two_unr, two_unr / cap, r_a, r_b, r_a + r_b, (r_a + r_b) / cap, cw.size(), dealt_w, 6.0, dealt_w / 6.0 / cap])
	_check(absf((r_a + r_b) / cap - 1.0) < 0.01, "2 saws fully ramped on one enemy = %.3fx the merge cap" % ((r_a + r_b) / cap))
	_check(absf(dealt_w / 6.0 / cap - 1.0) < 0.05, "2 saws, hp lost over 6 s = %.3fx the merge cap" % (dealt_w / 6.0 / cap))
	# ---------- 3. the 30 s first-target cap ----------
	var first_launch: float = launches[0].at if launches.size() else S.time
	var log3 := []
	await _run(S, t, log3, 40.0, func(): return _count(log3, "cutter_fade", ids[0]) > 0)
	var fades3 := log3.filter(func(c): return c.k == "cutter_fade" and c.id == ids[0])
	var life3: float = fades3[0].at - first_launch if fades3.size() else -1.0
	print("first-target cap: saw 1 faded %.2f s after its launch, its target alive: %s" % [life3, S.enemies.has(e2)])
	_check(fades3.size() == 1 and absf(life3 - Game.CUTTER_FIRST_LIFE) < 0.1 and S.enemies.has(e2), "a saw on its first target lasts %.0f s (%.2f), then fades" % [Game.CUTTER_FIRST_LIFE, life3])
	# ---------- 4. the first target dies: retarget the nearest real enemy (not the fake), ramp reset, 8 s more ----------
	await _reset(g, t)
	var ea = _enemy(g, d_t)
	ea.max = base * 4.5
	ea.hp = ea.max
	var fk = _enemy(g, d_t - 12.0)
	fk.fake = true
	var eb = _enemy(g, d_t - 40.0)
	var ec = _enemy(g, d_t - 160.0)
	t.cd = 0.0
	var log4 := []
	var st4 := { died = -1.0 }
	await _run(S, t, log4, 4.0, func(): return _count(log4, "cutter_launch") > 0)
	t.cd = 999.0
	var id4: int = t.cutter_n
	await _run(S, t, log4, 20.0, func():
		if st4.died < 0.0 and not S.enemies.has(ea):
			st4.died = S.time
		return _count(log4, "cutter_fade", id4) > 0)
	var died_at: float = st4.died
	var c4 := _cuts(log4, id4)
	var on_a := c4.filter(func(c): return c.e == ea)
	var on_b := c4.filter(func(c): return c.e == eb)
	var f4 := log4.filter(func(c): return c.k == "cutter_fade" and c.id == id4)
	var after: float = f4[0].at - died_at if f4.size() and died_at > 0.0 else -1.0
	print("retarget: %d cuts on the first target (dead at %.2f s), %d on the next; muls on the next %s; faded %.2f s after the first target died" % [
		on_a.size(), died_at - log4[0].at, on_b.size(), on_b.map(func(c): return snappedf(c.mul, 0.01)).slice(0, 4), after])
	_check(died_at > 0.0 and _count(log4, "cutter_retarget", id4) >= 1, "the first target dies and the saw retargets")
	_check(on_b.size() > 0 and c4.all(func(c): return c.e == ea or c.e == eb) and _landed(c4), "it goes to the nearest real enemy (not the fake one, not the far one); every cut on a living one")
	_check(on_b.size() > 0 and is_equal_approx(on_b[0].mul, 1.0), "a new enemy: the ramp starts over at x1.0")
	_check(absf(after - Game.CUTTER_AFTER_LIFE) < 0.1, "after the first target dies the saw lives %.0f s more (%.2f)" % [Game.CUTTER_AFTER_LIFE, after])
	_check(S.enemies.has(eb), "the next target is still alive when the saw fades (it was the life, not the target)")
	# ---------- 5. nothing near after the first target: it goes home and fades ----------
	await _reset(g, t)
	var ed = _enemy(g, d_t)
	ed.max = base * 2.5
	ed.hp = ed.max
	t.cd = 0.0
	var log5 := []
	await _run(S, t, log5, 4.0, func(): return _count(log5, "cutter_launch") > 0)
	t.cd = 999.0
	var id5: int = t.cutter_n
	await _run(S, t, log5, 12.0, func(): return _count(log5, "cutter_fade", id5) > 0)
	await _run(S, t, log5, 1.0, func(): return t.cutter_saws.is_empty()) # its fade-out
	var f5 := log5.filter(func(c): return c.k == "cutter_fade" and c.id == id5)
	print("home: %d cuts, fades %s, saws left %d" % [_cuts(log5, id5).size(), f5.map(func(c): return [snappedf(c.at - log5[0].at, 0.01), c.get("home", false), snappedf(Vector2(c.x, c.y).distance_to(o), 0.1)]), t.cutter_saws.size()])
	_check(f5.size() == 1 and f5[0].get("home", false) and Vector2(f5[0].x, f5[0].y).distance_to(o) < 3.0 and t.cutter_saws.is_empty(),
		"with nothing near, the saw flies home and fades at the tower")
	# ---------- 6. the upgrade: a 3rd saw from hybrid level CUTTER_UP_LVL; 3-saw DPS ----------
	await _reset(g, t)
	var guard := 0
	while t.lvl < Game.CUTTER_UP_LVL and guard < 30:
		var picked = null
		for op in g.tower_options(t):
			if g.path_state(t, op) == "open":
				picked = op
				break
		if picked == null:
			break
		g.level_tower(t, picked)
		guard += 1
	await _frames(3)
	_check(t.lvl >= Game.CUTTER_UP_LVL and g.cutter_max(t) == Game.CUTTER_MAX_UP, "at hybrid level %d (%d) it may have %d saws out" % [Game.CUTTER_UP_LVL, t.lvl, g.cutter_max(t)])
	var cap6: float = t.dmg / t.rate
	var base6: float = g.cutter_base(t, t.dmg * S.mod_tower_dmg * g.tower_mode_mul())
	var e6 = _enemy(g, d_t)
	t.cd = 0.0
	var log6 := []
	var st6 := { all_t = -1.0, over = false }
	await _run(S, t, log6, 30.0, func():
		if t.cutter_saws.size() > Game.CUTTER_MAX_UP:
			st6.over = true
		if st6.all_t < 0.0 and t.cutter_saws.size() == 3 and t.cutter_saws.all(func(sw): return sw.mul >= Game.CUTTER_RAMP_MAX - 1e-6):
			st6.all_t = S.time
		return st6.all_t > 0.0 and S.time - st6.all_t > 3.0)
	var all_t: float = st6.all_t
	var over: bool = st6.over
	var ids6 := log6.filter(func(c): return c.k == "cutter_launch").map(func(c): return c.id)
	var r6 := 0.0
	for id in ids6:
		r6 += _rate_of(log6, id, base6, all_t, 1e9)
	print("THREE SAWS (level %d, shot dps %.1f): unramped %.1f dps = %.2fx; fully ramped %.1f dps = %.3fx the tower's shot dps" % [t.lvl, cap6, 3.0 * base6 / Game.CUTTER_TICK, 3.0 * base6 / Game.CUTTER_TICK / cap6, r6, r6 / cap6])
	_check(ids6.size() == 3 and not over, "three saws out, never a fourth")
	_check(absf(r6 / cap6 - 1.0) < 0.01, "3 saws fully ramped on one enemy = %.3fx the tower's capped DPS" % (r6 / cap6))
	# ---------- 7. the in-game GIF ----------
	await _reset(g, t)
	t.lvl = 1 # back to two saws for the GIF
	await _gif_run(g, S, t, d_t, base)
	_done()


## The in-game GIF: walkers; the first saw homes in on the lead walker, ramps (it grows) and kills it, retargets the next
## one and lives 8 s more (its life ring runs down), then fades; the second saw goes to the last walker; two saws out.
func _gif_run(g: Game, S, t: Tower, d_t: float, base: float) -> void:
	var gw := []
	for k in 5:
		var w = _enemy(g, d_t - 150.0 + 42.0 * k, 26.0)
		w.max = base * (7.0 if k == 4 else 400.0)
		w.hp = w.max
		gw.append(w)
	var scr: Vector2 = main.board.get_global_transform_with_canvas() * Vector2(t.x, Board.SY(t.y))
	print("TOWER_CANVAS %.0f %.0f" % [scr.x, scr.y])
	t.aim = "first"
	t.cd = t.rate * S.mod_tower_rate # a fresh charge: the laser saw forms between the arms before the first launch
	var log7 := []
	var st := { most = 0, flipped = false }
	await _run(S, t, log7, 21.0, func():
		st.most = maxi(st.most, t.cutter_saws.size())
		if not st.flipped and _count(log7, "cutter_launch") > 0:
			st.flipped = true
			t.aim = "last" # the 2nd saw goes to the trailing walker, so both are seen apart
		return false, "g", 21.0)
	t.aim = "first"
	var died7 := gw.filter(func(w): return not S.enemies.has(w)).size()
	var fades := log7.filter(func(c): return c.k == "cutter_fade")
	print("gif run: %d launches, %d cuts, %d retargets, %d fades (at %s s), %d / %d walkers cut down; max saws out %d" % [_count(log7, "cutter_launch"), _cuts(log7).size(),
		_count(log7, "cutter_retarget"), fades.size(), fades.map(func(c): return snappedf(c.at - log7[0].at, 0.1)), died7, gw.size(), st.most])
	_check(_landed(log7), "gif run: every cut landed on a real enemy that was alive (only its last cut may kill it)")
	_check(_count(log7, "cutter_retarget") >= 1 and died7 >= 1 and fades.size() >= 1 and st.most == 2, "gif run: two saws out, a walker cut down, a retarget, a fade after the 8 s")


func _done() -> void:
	print("PRISM CUTTER DONE fails=%d" % fails)
	get_tree().quit(1 if fails else 0)
