## Rime Ripper (disc+frost, art_src/towers/merges/disc_frost) in a real run: Razor Disc and Frost Pylon are merged.
## Checks: the loader finds rime_ripper.glb and its tower.json (fx, heat_script), the stats (a 2.4 s charge, DPS = RIPPER_TRADE x
## the merge cap, a slow of at least RIPPER_SLOW for RIPPER_SLOW_DUR), no inherited chain / splash / burn / hex / pierce /
## shatter / frostfire / ..., the visible charge-up on the model (the frost crystals grow around the teeth, the disc spins up,
## the saw is gone while it is out), one throw down a line (every REAL enemy on the line is cut once going out and once
## coming back, every cut is where the saw is, nobody off the line is touched, the saw comes home), the slow on every cut,
## walking enemies, the single-target damage over both passes against the merge DPS cap, and a crowd on the line.
## Writes frame sequences (seq/) for the in-game GIF: t_ (the first throw) and g_ (walking enemies: pierce, return, slow).
## DISPLAY=:5 godot --path godot --rendering-driver opengl3 --resolution 1600x900 res://tests/rime_ripper.tscn -- <out dir>
extends Node

var out := "user://rime_ripper"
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


## Logs the Rime Ripper fx events of tower tw once each (with the cut enemy's state at that moment).
func _collect(S, log: Array, tw) -> void:
	for f in S.fx:
		if f.get("tw") != tw or f.get("_seen", false):
			continue
		if f.k in ["rime_throw", "rime_cut", "rime_catch"]:
			f._seen = true
			var c: Dictionary = f.duplicate()
			c.at = S.time
			if f.k == "rime_cut":
				c.alive = f.e != null and not f.e.dead and S.enemies.has(f.e)
				c.epos = f.e.pos()
				c.er = f.e.r
				c.slow = f.e.slow
				c.slow_t = f.e.slow_t
				c.hp = f.e.hp
				c.vuln = g_vuln(f.e)
			log.append(c)


func g_vuln(e) -> float:
	return main.game.vuln_of(e, true) if main and main.game else 0.0


func _count(log: Array, k: String) -> int:
	return log.filter(func(c): return c.k == k).size()


func _seg_d(p: Vector2, a: Vector2, b: Vector2) -> float:
	var v := b - a
	var k := clampf((p - a).dot(v) / maxf(1e-6, v.length_squared()), 0.0, 1.0)
	return p.distance_to(a + v * k)


## Runs until the saw is caught (or timeout s); returns the log.
func _one_throw(S, t: Tower, timeout := 8.0, shots := "") -> Array:
	var log := []
	var t0: float = S.time
	var seq := 0
	var next_shot: float = S.time
	while S.time - t0 < timeout:
		await get_tree().process_frame
		_collect(S, log, t)
		if _count(log, "rime_catch") > 0:
			break
		if shots != "" and S.time >= next_shot:
			await _shot("%s_%04d" % [shots, seq])
			seq += 1
			next_shot += 0.1
	return log


## Checks one throw's log: the line, the two passes, the cuts on real enemies where the saw is, the catch.
## Returns { out = [enemies], back = [enemies] }.
## Waits until the saw is home (a section must not start with the previous section's saw still on its line).
func _home(t: Tower) -> void:
	var guard := 0
	while t.ripper_away and guard < 600:
		await get_tree().process_frame
		guard += 1
	# the previous section's fx are not this section's
	for f in main.game.S.fx:
		f._seen = true


func _check_throw(g: Game, t: Tower, log: Array, label: String) -> Dictionary:
	var throws := log.filter(func(c): return c.k == "rime_throw")
	var cuts := log.filter(func(c): return c.k == "rime_cut")
	_check(throws.size() == 1, "%s: one throw (%d)" % [label, throws.size()])
	if throws.is_empty():
		return { out = [], back = [] }
	var th: Dictionary = throws[0]
	var a := Vector2(th.x0, th.y0)
	var b := Vector2(th.x, th.y)
	_check(a.distance_to(Vector2(t.x, t.y)) < 1.0, "%s: the saw leaves from the tower" % label)
	_check(a.distance_to(b) >= g.t_range(t) - 1.0, "%s: the line runs out to the tower's full range (%.0f px, range %.0f)" % [label, a.distance_to(b), g.t_range(t)])
	var outs := cuts.filter(func(c): return not c.back)
	var backs := cuts.filter(func(c): return c.back)
	var first_back := 1e9
	var last_out := -1.0
	for c in outs:
		last_out = maxf(last_out, c.at)
	for c in backs:
		first_back = minf(first_back, c.at)
	_check(outs.is_empty() or backs.is_empty() or last_out <= first_back, "%s: every outward cut comes before the return cuts" % label)
	_check(cuts.all(func(c): return c.alive and not c.e.fake), "%s: every cut lands on a living, real enemy that is in the run" % label)
	var worst := 0.0
	var worst_line := 0.0
	for c in cuts:
		worst = maxf(worst, (c.epos as Vector2).distance_to(Vector2(c.sx, c.sy)) - c.er)
		worst_line = maxf(worst_line, _seg_d(c.epos, a, b) - c.er)
	print("%s: %d out, %d back; worst cut: %.1f px from the saw (beyond the body), %.1f px from the line" % [label, outs.size(), backs.size(), worst, worst_line])
	_check(worst <= Game.RIPPER_WIDTH + 14.0, "%s: every cut is where the saw is (worst %.1f px beyond the body; width %.0f + one frame's travel)" % [label, worst, Game.RIPPER_WIDTH])
	_check(worst_line <= Game.RIPPER_WIDTH + 0.5, "%s: every cut is on the line (worst %.1f px)" % [label, worst_line])
	var uo := {}
	for c in outs:
		uo[c.e] = uo.get(c.e, 0) + 1
	var ub := {}
	for c in backs:
		ub[c.e] = ub.get(c.e, 0) + 1
	_check(uo.values().all(func(n): return n == 1) and ub.values().all(func(n): return n == 1), "%s: each enemy is cut at most once per pass" % label)
	_check(_count(log, "rime_catch") == 1 and not t.ripper_away and t.ripper_saw.is_empty(), "%s: the saw comes home and the tower is free again" % label)
	return { out = uo.keys(), back = ub.keys(), a = a, b = b, cuts = cuts }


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
	probe.type = "disc+frost"
	var spec := MergeArt.resolve(probe)
	_check(str(spec.get("glb", "")).ends_with("merges/disc_frost/rime_ripper.glb"), "the merge loader finds rime_ripper.glb")
	var cfg: Dictionary = spec.get("cfg", {})
	_check(cfg.get("parents", []) == ["disc", "frost"], "tower.json: parents in recipe-key order (A disc, B frost)")
	_check(str(cfg.get("fx", "")) != "" and str(cfg.get("heat_script", "")) != "", "tower.json: fx (saw / cuts / trails / catch) and heat_script (charge look)")
	var anims: Dictionary = cfg.get("anims", {})
	_check(anims.keys()[0] == "idle" and anims.has("charge") and anims.has("fire") and anims.has("spawn"), "tower.json: clips idle (first), fire, spawn, charge")
	_check(DB.recipes["disc+frost"].name == "Rime Ripper", "the recipe is named Rime Ripper")
	var spot := g.pos_at(S.map.path_len * 0.5)
	var placed := {}
	for type in ["disc", "frost"]:
		var best := Vector2i(-1, -1)
		for c in g.build_cells():
			if g.build_problem(c.x, c.y, type) == "" and (best.x < 0 or g.cell_pos(c.x, c.y).distance_to(spot) < g.cell_pos(best.x, best.y).distance_to(spot)):
				best = c
		g.place_tower(best.x, best.y, type)
		placed[type] = S.towers[S.towers.size() - 1]
		spot = g.pos_at(S.map.path_len * 0.55)
	_max(g, placed.disc)
	_max(g, placed.frost)
	await _frames(3)
	var pa: Tower = placed.disc
	var pb: Tower = placed.frost
	var cap := 2.6 * maxf(pa.dmg / pa.rate, pb.dmg / pb.rate)
	print("parents: disc %.1f/%.2fs (%.0f dps), frost %.1f/%.2fs (%.0f dps, slow %.2f for %.1fs) -> cap %.1f dps" % [pa.dmg, pa.rate, pa.dmg / pa.rate,
		pb.dmg, pb.rate, pb.dmg / pb.rate, pb.slow, pb.slow_dur, cap])
	g.try_merge(pa, pb)
	await _frames(3)
	var t: Tower = null
	for x: Tower in S.towers:
		if x.hybrid and x.type == "disc+frost":
			t = x
	_check(t != null, "Razor Disc + Frost Pylon merge into the Rime Ripper")
	if t == null:
		_done()
		return
	_check(t.ripper and not t.stormsaw and not t.rime, "it is a Rime Ripper (out-and-back frozen saw)")
	_check(t.name.contains("Rime Ripper") or g.tower_name(t).contains("Rime Ripper"), "its name is Rime Ripper (%s)" % g.tower_name(t))
	var dps := t.dmg / t.rate
	print("RIPPER MERGED dmg %.1f rate %.2f dps %.1f (cap %.1f, %.2fx) range %.0f slow %.2f for %.1fs splash %.1f chain %.0f pierce %.0f multi %.0f hex %.2f burn %.2f brittle %.2f shatter %.2f frostfire %.2f shred %.2f boss_bonus %.2f freeze %.2f" % [
		t.dmg, t.rate, dps, cap, dps / cap, g.t_range(t), t.slow, t.slow_dur, t.splash, t.chain, t.pierce, t.multi, t.hex, t.burn, t.brittle, t.shatter, t.frostfire, t.shred, t.boss_bonus, t.freeze])
	_check(absf(dps - cap * Game.RIPPER_TRADE) < 0.5, "its shot DPS is RIPPER_TRADE x the merge cap (%.1f vs %.1f)" % [dps, cap * Game.RIPPER_TRADE])
	_check(absf(t.rate - Game.RIPPER_CHARGE) < 0.01, "a %.1f s charge so the crystals visibly grow (rate %.2f s)" % [Game.RIPPER_CHARGE, t.rate])
	_check(t.slow >= Game.RIPPER_SLOW - 1e-4 and t.slow_dur >= Game.RIPPER_SLOW_DUR - 1e-4, "it keeps the Frost slow: %.0f%% for %.1f s (at least %.0f%% for %.1f s)" % [t.slow * 100, t.slow_dur, Game.RIPPER_SLOW * 100, Game.RIPPER_SLOW_DUR])
	_check(is_zero_approx(t.chain) and is_zero_approx(t.chain_blast) and is_zero_approx(t.splash) and is_zero_approx(t.echo) and is_zero_approx(t.cluster) and is_zero_approx(t.mark),
		"no inherited chain / splash / echo / cluster / mark")
	_check(is_zero_approx(t.burn) and is_zero_approx(t.ramp) and is_zero_approx(t.orbital) and is_zero_approx(t.surge) and is_zero_approx(t.nova) and is_zero_approx(t.storm) and is_zero_approx(t.overload) and is_zero_approx(t.hex) and is_zero_approx(t.hex_nova),
		"no inherited burn / hex / heat ramp / orbital / surge / nova / storm / overload")
	_check(is_zero_approx(t.pierce) and is_zero_approx(t.brittle) and is_zero_approx(t.static_amp) and is_zero_approx(t.multi),
		"no inherited pierce / searing amp / static amp / multi-shot")
	_check(is_zero_approx(t.shatter) and is_zero_approx(t.frostfire) and is_zero_approx(t.shred) and is_zero_approx(t.crush) and is_zero_approx(t.execute) and is_zero_approx(t.sunder) and is_zero_approx(t.death_blast),
		"no inherited shatter / frostfire / shred / crush / execute / sunder / death blast (bonus damage the cap never counted)")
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
	var cry := []
	if model:
		for k in 12:
			cry.append(model.find_child("FrostCrystal%d" % k, true, false))
	var hub: Node3D = model.find_child("Muzzle", true, false) if model else null
	_check(spin != null and hub != null and cry.all(func(x): return x != null), "model nodes: SawSpin, Muzzle, FrostCrystal0..11")
	# ---------- 1. one throw: three still enemies on the line, three off it ----------
	var tp: Vector2 = g.pos_at(d_t, 0)
	var dir := (tp - o).normalized()
	var line_b := o + dir * R
	var on := []
	for k in [-12.0, 0.0, 12.0]:
		on.append(_enemy(g, d_t + k))
	var off := []
	var last_d := -1e9
	for r in ds:
		if off.size() >= 3:
			break
		var p: Vector2 = g.pos_at(r[0], 0)
		if r[0] < d_t - 40.0 and r[1] < R * 0.9 and _seg_d(p, o, line_b) > 70.0 and r[0] - last_d > 30.0:
			off.append(_enemy(g, r[0]))
			last_d = r[0]
	print("section 1: %d on the line, %d off it" % [on.size(), off.size()])
	var hp0 := {}
	for e in on + off:
		hp0[e] = e.hp
	t.cd = maxf(0.01, t.rate * S.mod_tower_rate) # a full charge from here
	var log := []
	var t0: float = S.time
	var w_early := 0.0
	var w_late := 0.0
	var a_prev := -1.0
	var t_prev := S.time
	var cry_early := 9.0
	var cry_mid := []
	var cry_late := 9.0
	var spin_away := 9.0
	var spin_back := 0.0
	var caught_t := -1.0
	var seq := 0
	var next_shot: float = S.time
	while S.time - t0 < 14.0:
		await get_tree().process_frame
		_collect(S, log, t)
		var full: float = maxf(0.01, t.rate * S.mod_tower_rate)
		var c := clampf(1.0 - t.cd / full, 0.0, 1.0)
		if spin and spin.has_meta("rr_a") and not t.ripper_away:
			var a: float = spin.get_meta("rr_a")
			var dt: float = S.time - t_prev
			if dt > 0.0 and a_prev >= 0.0 and dt < 0.1:
				var w := (fposmod(a - a_prev + PI, TAU) - PI) / dt
				if c < 0.15:
					w_early = maxf(w_early, w)
				if c > 0.95:
					w_late = maxf(w_late, w)
			a_prev = a
		t_prev = S.time
		if cry.size() == 12 and cry[0] and not t.ripper_away and caught_t < 0.0:
			var mean := 0.0
			for cr in cry:
				mean += cr.scale.x / 12.0
			if c < 0.05:
				cry_early = minf(cry_early, mean)
			if c > 0.45 and c < 0.55 and cry_mid.is_empty():
				for cr in cry:
					cry_mid.append(cr.scale.x)
			if c > 0.995:
				cry_late = minf(cry_late, mean)
		if spin:
			if t.ripper_away:
				spin_away = minf(spin_away, spin.scale.x)
			elif caught_t > 0.0 and S.time - caught_t > 0.4:
				spin_back = spin.scale.x
		if _count(log, "rime_catch") > 0 and caught_t < 0.0:
			caught_t = S.time
		if caught_t > 0.0 and S.time - caught_t > 0.5:
			break
		if S.time >= next_shot:
			await _shot("t_%04d" % seq)
			seq += 1
			next_shot += 0.1
	var grown := cry_mid.filter(func(x): return x > 0.9).size()
	var none := cry_mid.filter(func(x): return x < 0.05).size()
	print("charge look: spin %.1f -> %.1f rad/s; crystals mean scale %.3f at the start, mid-charge %d full / %d not yet, %.3f at full charge; saw scale while away %.3f, back %.2f" % [
		w_early, w_late, cry_early, grown, none, cry_late, spin_away, spin_back])
	_check(w_early > 0.5 and w_late > w_early * 4.0, "charge look: the disc spins up (%.1f -> %.1f rad/s)" % [w_early, w_late])
	_check(cry_early < 0.05 and cry_late > 0.98, "charge look: the frost crystals grow from nothing to full size (%.3f -> %.3f)" % [cry_early, cry_late])
	_check(grown >= 2 and none >= 2, "charge look: mid-charge the ring is half grown, one crystal after another (%d full, %d not yet)" % [grown, none])
	_check(spin_away < 0.01 and spin_back > 0.95, "the saw (disc and crystals) is hidden while it is out and back once it is caught (%.3f / %.2f)" % [spin_away, spin_back])
	var r1 := _check_throw(g, t, log, "throw 1")
	var on_line := []
	for e in on + off:
		if _seg_d(e.pos(), r1.get("a", o), r1.get("b", line_b)) <= Game.RIPPER_WIDTH + e.r:
			on_line.append(e)
	print("throw 1: %d enemies within the saw's width of its line" % on_line.size())
	_check(on_line.size() >= 3, "throw 1: the line runs through the target cluster (%d enemies on it)" % on_line.size())
	var same := func(arr: Array) -> bool:
		return arr.size() == on_line.size() and on_line.all(func(e): return arr.has(e))
	_check(same.call(r1.out), "throw 1: every enemy on the line is cut going out (%d / %d), nobody else" % [r1.out.size(), on_line.size()])
	_check(same.call(r1.back), "throw 1: every enemy on the line is cut again coming back (%d / %d), nobody else" % [r1.back.size(), on_line.size()])
	var lost_ok := true
	var report := []
	# a fresh enemy: the outward cut is unchilled, the return cut chilled (+FROST_CHILL)
	var want1: float = t.dmg * (Game.RIPPER_OUT + Game.RIPPER_BACK * (1.0 + Game.FROST_CHILL))
	for e in on + off:
		var lost: float = hp0[e] - e.hp
		if on_line.has(e):
			report.append("%.0f" % lost)
			if absf(lost - want1) > t.dmg * 0.02:
				lost_ok = false
		elif lost > 0.5:
			lost_ok = false
	print("hp lost by the enemies on the line (shot %.1f, expected %.1f): %s" % [t.dmg, want1, report])
	_check(lost_ok, "each fresh enemy on the line lost %.1f%% + %.1f%% x 1.1 (chilled by the first cut) = %.0f%% of a shot over the two passes, nobody off the line was hurt" % [Game.RIPPER_OUT * 100, Game.RIPPER_BACK * 100, want1 / t.dmg * 100])
	var slow_ok := true
	for c in r1.get("cuts", []):
		if c.slow < minf(0.85, t.slow) - 1e-3 or c.slow_t < t.slow_dur - 0.05:
			slow_ok = false
	_check(slow_ok, "every cut slows its enemy by %.0f%% for %.1f s" % [t.slow * 100, t.slow_dur])
	await _home(t)
	# ---------- 2. walking enemies: the saw leads the target, the line cuts them out and back ----------
	_clear(g)
	await _frames(2)
	var walkers := []
	for k in 4:
		walkers.append(_enemy(g, d_t - 60.0 + 22.0 * k, 52.0))
	t.cd = 0.0
	var log2: Array = await _one_throw(S, t)
	var r2 := _check_throw(g, t, log2, "walking")
	_check(r2.out.size() >= 1 and r2.back.size() >= 1, "walking: the saw cuts walkers going out (%d) and coming back (%d)" % [r2.out.size(), r2.back.size()])
	var aimed: Enemy = null
	for e in walkers:
		if aimed == null or e.d > aimed.d:
			aimed = e
	_check(r2.out.has(aimed) and r2.back.has(aimed), "walking: the lead puts the line on the target it was thrown at, both ways")
	await _home(t)
	# ---------- 3. single target: the damage over both passes against the cap ----------
	_clear(g)
	await _frames(2)
	var lone = _enemy(g, d_t)
	t.cd = 0.0
	# steady play: measured from the 2nd throw (the first cut on a fresh enemy is unchilled) over n full cycles
	var n_cycles := 6
	var log3 := []
	var at3 := []
	var hp3 := []
	while at3.size() < n_cycles + 2:
		await get_tree().process_frame
		_collect(S, log3, t)
		var th := log3.filter(func(c): return c.k == "rime_throw")
		while at3.size() < th.size():
			at3.append(th[at3.size()].at)
			hp3.append(lone.hp)
	var secs1: float = at3[n_cycles + 1] - at3[1]
	var cuts1 := log3.filter(func(c): return c.k == "rime_cut" and c.at > at3[1] and c.at < at3[n_cycles + 1])
	var dealt1: float = hp3[1] - hp3[n_cycles + 1]
	print("single target: %d throws, %d cuts (%d out, %d back) in %.2f s (%.3f s a throw); lost %.0f hp = %.1f dps = %.2fx cap (%.1f); %.3f shots a throw" % [n_cycles, cuts1.size(),
		cuts1.filter(func(c): return not c.back).size(), cuts1.filter(func(c): return c.back).size(), secs1, secs1 / n_cycles, dealt1, dealt1 / secs1, dealt1 / secs1 / cap, cap, dealt1 / n_cycles / t.dmg])
	_check(cuts1.size() == 2 * n_cycles, "single target: cut once out and once back on every throw (%d cuts / %d throws)" % [cuts1.size(), n_cycles])
	_check(absf(dealt1 / n_cycles / t.dmg - 1.0) < 0.01, "single target: one shot a throw over both passes (%.3f)" % (dealt1 / n_cycles / t.dmg))
	_check(absf(dealt1 / secs1 / cap - Game.RIPPER_TRADE) < 0.03, "single-target DPS over both passes = %.2fx the merge cap" % (dealt1 / secs1 / cap))
	await _home(t)
	# ---------- 4. a crowd of 5 on the line ----------
	_clear(g)
	await _frames(2)
	var crowd := []
	for k in [-24.0, -12.0, 0.0, 12.0, 24.0]:
		crowd.append(_enemy(g, d_t + k))
	t.cd = 0.0
	var log4 := []
	var at4 := []
	var hp4 := []
	while at4.size() < 6:
		await get_tree().process_frame
		_collect(S, log4, t)
		var th := log4.filter(func(c): return c.k == "rime_throw")
		while at4.size() < th.size():
			at4.append(th[at4.size()].at)
			hp4.append(crowd.map(func(e): return e.hp))
	var secs4: float = at4[5] - at4[1]
	var hpc: Array = hp4[1]
	var hpe: Array = hp4[5]
	var tot := 0.0
	var hit_n := 0
	var line0 := []
	var prev0: float = hpc[0]
	for c in log4:
		if c.k == "rime_cut" and c.e == crowd[0] and c.at > at4[1] and c.at < at4[5]:
			line0.append("%s%.0f(v%.2f)" % ["b" if c.back else "o", prev0 - c.hp, c.vuln])
			prev0 = c.hp
	print("crowd 0 cuts (throws 2..5): %s" % " ".join(line0))
	for k in crowd.size():
		var lost: float = hpc[k] - hpe[k]
		tot += lost
		if lost > 0.5:
			hit_n += 1
		print("  crowd %d: lost %.0f hp = %.1f dps = %.2fx cap" % [k, lost, lost / secs4, lost / secs4 / cap])
	print("crowd of 5 on the line: %d hit, total %.1f dps = %.2fx cap; per enemy hit %.2fx cap" % [hit_n, tot / secs4, tot / secs4 / cap, tot / secs4 / cap / maxf(1, hit_n)])
	_check(hit_n == 5 and absf(tot / secs4 / cap / 5.0 - 1.0) < 0.04, "crowd: all 5 on the line cut both ways, %.2fx the cap each" % (tot / secs4 / cap / 5.0))
	_check(log4.filter(func(c): return c.k == "rime_cut").all(func(c): return c.alive), "crowd: every cut landed on a living enemy in the run")
	await _home(t)
	# ---------- 5. the in-game GIF: walkers along the path, two throws (pierce, return, slow) ----------
	_clear(g)
	await _frames(2)
	var gw := []
	for k in 5:
		gw.append(_enemy(g, d_t - 150.0 + 26.0 * k, 52.0))
	var scr: Vector2 = main.board.get_global_transform_with_canvas() * Vector2(t.x, Board.SY(t.y)) * 0.8
	print("TOWER_SCREEN %.0f %.0f (frames are 0.8x of the window)" % [scr.x, scr.y])
	t.cd = 1.0
	var log5 := []
	var t5: float = S.time
	seq = 0
	next_shot = S.time
	var slowed := 0
	while S.time - t5 < 6.5:
		await get_tree().process_frame
		_collect(S, log5, t)
		if S.time >= next_shot:
			await _shot("g_%04d" % seq)
			seq += 1
			next_shot += 1.0 / 15.0
	for e in gw:
		if e.slow > 0.3:
			slowed += 1
	print("gif run: %d throws, %d cuts, %d catches, %d / %d walkers slowed at the end; %d frames" % [_count(log5, "rime_throw"), _count(log5, "rime_cut"), _count(log5, "rime_catch"), slowed, gw.size(), seq])
	_check(log5.filter(func(c): return c.k == "rime_cut").all(func(c): return c.alive), "gif run: every cut landed on a living enemy in the run")
	_done()


func _done() -> void:
	print("RIME RIPPER DONE fails=%d" % fails)
	get_tree().quit(1 if fails else 0)
