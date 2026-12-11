## Solar Battery (laser+mortar) in a real run: Prism Laser and Mortar are merged. The mirror ring charges up, then a wide
## sun beam strikes down onto a target area. Checks: massive range, charge -> strike, the 5 s minimum, the strike going
## on while the priority target is unchanged, the end (and recharge) when the priority target changes after 5 s, the
## recharge when the zone is empty, slow tracking of the zone, every enemy in the zone taking the ticks, and its damage
## against the merge DPS cap. Writes a frame sequence (seq/) for the in-game GIF.
## DISPLAY=:5 godot --path godot --rendering-driver opengl3 --resolution 1600x900 res://tests/solar_battery.tscn -- <out dir>
extends Node

var out := "user://solar_battery"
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


## A tough, still enemy at path distance d (tough: it survives the whole test).
func _enemy(g: Game, d: float, lane := 0, type := "brute"):
	g.spawn(type, d, lane)
	var e = g.S.enemies[g.S.enemies.size() - 1]
	e.max *= 4000.0
	e.hp = e.max
	e.speed = 0.0
	return e


func _move(g: Game, e, d: float) -> void:
	e.d = d
	var p: Vector2 = g.pos_at(d, e.lane)
	e.x = p.x
	e.y = p.y


func _clear(g: Game) -> void:
	g.S.spawn_q.clear()
	for e in g.S.enemies:
		e.dead = true
	g.S.enemies = g.S.enemies.filter(func(e): return not e.dead)


## Wait (frames) until cond() or timeout seconds of game time.
func _until(g: Game, cond: Callable, timeout: float) -> bool:
	var t0: float = g.S.time
	while g.S.time - t0 < timeout:
		if cond.call():
			return true
		await get_tree().process_frame
	return cond.call()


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
	main.ui.menus.start_run("gale", ["laser", "mortar", "tesla", "frost"])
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
	probe.type = "laser+mortar"
	var spec := MergeArt.resolve(probe)
	_check(str(spec.get("glb", "")).ends_with("merges/laser_mortar/solar_battery.glb"), "the merge loader finds solar_battery.glb")
	var cfg: Dictionary = spec.get("cfg", {})
	_check(cfg.get("parents", []) == ["laser", "mortar"], "tower.json: parents in recipe-key order (A laser, B mortar)")
	_check(str(cfg.get("fx", "")) != "" and str(cfg.get("heat_script", "")) != "", "tower.json: fx (sky beam) and heat_script (charge look)")
	var spot := g.pos_at(S.map.path_len * 0.5)
	var placed := {}
	for type in ["laser", "mortar"]:
		var best := Vector2i(-1, -1)
		for c in g.build_cells():
			if g.build_problem(c.x, c.y, type) == "" and (best.x < 0 or g.cell_pos(c.x, c.y).distance_to(spot) < g.cell_pos(best.x, best.y).distance_to(spot)):
				best = c
		g.place_tower(best.x, best.y, type)
		placed[type] = S.towers[S.towers.size() - 1]
		spot = g.pos_at(S.map.path_len * 0.55)
	_max(g, placed.laser)
	_max(g, placed.mortar)
	await _frames(3)
	var pl: Tower = placed.laser
	var pm: Tower = placed.mortar
	var cap := 2.6 * maxf(pl.dmg / pl.rate, pm.dmg / pm.rate)
	print("parents: laser %.1f/%.2fs (%.0f dps) range %.0f, mortar %.1f/%.2fs (%.0f dps) range %.0f -> cap %.0f dps" % [pl.dmg, pl.rate, pl.dmg / pl.rate, pl.range,
		pm.dmg, pm.rate, pm.dmg / pm.rate, pm.range, cap])
	g.try_merge(pl, pm)
	await _frames(3)
	var t: Tower = null
	for x: Tower in S.towers:
		if x.hybrid and x.type == "laser+mortar":
			t = x
	_check(t != null, "Prism Laser + Mortar merge into the Solar Battery")
	if t == null:
		_done()
		return
	_check(t.solar, "it is a Solar Battery (charge -> area strike)")
	_check(t.range >= 2.0 * 320.0 - 0.1, "massive range: %.0f (2x the Mortar's 320 = 640)" % t.range)
	_check(is_zero_approx(t.splash) and is_zero_approx(t.chain), "no inherited splash / chain on top of the area ticks (splash %.0f chain %.0f)" % [t.splash, t.chain])
	await _unblock(g)
	g.start_wave()
	S.spawn_q.clear() # only the test's own enemies
	await _frames(5)
	print("path len %.0f, tower at %s" % [S.map.path_len, Vector2(t.x, t.y)])
	t.aim = "first"
	# ---------- find path distances: near the tower, and one just outside the zone but in range ----------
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
	# ---------- 1. range: an enemy beyond the mortar's range (320) but within 640 ----------
	var far_d := -1.0
	for r in ds:
		if r[1] > 360.0 and r[1] < 600.0:
			far_d = r[0]
			break
	_check(far_d >= 0.0, "the map has a path point 360..600 px from the tower for the range check")
	if far_d >= 0.0:
		var fe = _enemy(g, far_d)
		var fd: float = Vector2(fe.x, fe.y).distance_to(Vector2(t.x, t.y))
		var got: bool = await _until(g, func(): return t.solar_state == "strike", 4.0)
		_check(got and g.solar_in_zone(t).has(fe), "range: an enemy %.0f px away (beyond the Mortar's 320) is struck" % fd)
		_clear(g)
		t.solar_state = ""
		await _frames(3)
	# ---------- 2. charge -> strike, 5 s minimum, extension while the priority target is unchanged ----------
	var a = _enemy(g, near_d + 30.0) # further along the path: "first"
	var b = _enemy(g, near_d)
	var charged: bool = await _until(g, func(): return t.solar_state == "charge", 3.0)
	_check(charged, "an enemy in range starts the charge-up")
	var tc: float = S.time
	var struck: bool = await _until(g, func(): return t.solar_state == "strike", 4.0)
	_check(struck, "the strike begins after the charge (%.2f s, charge %.1f s)" % [S.time - tc, Game.SOLAR_CHARGE])
	var ts: float = S.time
	var lock0 = t.solar_lock
	_check(lock0 == a, "the strike locks on the priority target (first)")
	var hp_a0: float = a.hp
	var hp_b0: float = b.hp
	# record zone movement and state over 9 s with the priority target unchanged
	var end_at := -1.0
	var states := []
	while S.time - ts < 9.0:
		await get_tree().process_frame
		if t.solar_state != "strike" and end_at < 0.0:
			end_at = S.time - ts
			break
	_check(end_at < 0.0, "priority target unchanged and in the zone: the strike keeps going past 5 s (checked to 9 s)")
	_check(t.solar_lock == lock0, "the lock is still the same enemy")
	_check(hp_a0 - a.hp > 0.0 and hp_b0 - b.hp > 0.0, "every enemy in the zone takes damage (a %.0f, b %.0f)" % [hp_a0 - a.hp, hp_b0 - b.hp])
	# ---------- 3. priority change after 5 s: the strike ends and the tower recharges ----------
	t.aim = "last" # the priority target becomes b (behind a on the path)
	var t_ch: float = S.time
	var ended: bool = await _until(g, func(): return t.solar_state != "strike", 2.0)
	_check(ended, "priority target changed after 5 s: the strike ends (after %.2f s)" % [S.time - t_ch])
	var recharged: bool = await _until(g, func(): return t.solar_state == "charge", 1.0)
	_check(recharged, "then the tower charges up again")
	var restrike: bool = await _until(g, func(): return t.solar_state == "strike", 3.0)
	print("section3: state ", t.solar_state, " lock==a ", t.solar_lock == a, " lock==b ", t.solar_lock == b, " a.d ", a.d, " b.d ", b.d, " aim ", t.aim, " prio==a ", g.solar_priority(t) == a, " prio==b ", g.solar_priority(t) == b, " zone ", Vector2(t.solar_x, t.solar_y), " a ", Vector2(a.x, a.y), " b ", Vector2(b.x, b.y))
	_check(restrike and t.solar_lock == b, "and strikes the new area on the new priority target")
	ts = S.time
	# ---------- 4. priority change BEFORE 5 s: the strike goes on (5 s minimum) ----------
	await _until(g, func(): return t.solar_t > 1.0, 3.0)
	t.aim = "first" # the priority target is a again
	var early := false
	while t.solar_state == "strike" and t.solar_t < 4.9:
		await get_tree().process_frame
	early = t.solar_state != "strike"
	_check(not early, "priority target changed before 5 s: the strike does not switch early (5 s minimum)")
	var sw: bool = await _until(g, func(): return t.solar_state != "strike", 2.0)
	_check(sw, "after 5 s it ends because the priority target changed (strike length %.2f s)" % [S.time - ts])
	await _until(g, func(): return t.solar_state == "strike", 4.0)
	_check(t.solar_state == "strike" and t.solar_lock == a, "recharged and struck the new priority target")
	ts = S.time
	# ---------- 5. zone empty before 5 s: keeps going to 5 s, then recharges ----------
	await _until(g, func(): return t.solar_t > 1.5, 3.0)
	_clear(g)
	var c = _enemy(g, near_d)   # a new enemy... move it far from the zone, still in range
	# put it on the path far away from the zone centre
	var far2 := -1.0
	for r in ds:
		var p: Vector2 = g.pos_at(r[0], 0)
		if p.distance_to(Vector2(t.solar_x, t.solar_y)) > 250.0 and r[1] < 600.0:
			far2 = r[0]
			break
	if far2 >= 0.0:
		_move(g, c, far2)
	var empty_end := -1.0
	while S.time - ts < 8.0:
		await get_tree().process_frame
		if t.solar_state != "strike":
			empty_end = t.solar_t
			break
	var strike_len: float = S.time - ts
	_check(empty_end >= 0.0, "zone empty: the strike ends (strike %.2f s)" % strike_len)
	_check(strike_len >= 4.95, "zone empty before 5 s: it still lasts at least 5 s (%.2f s)" % strike_len)
	_check(strike_len <= 5.3, "zone empty: it ends soon after 5 s (%.2f s)" % strike_len)
	var rc: bool = await _until(g, func(): return t.solar_state == "charge", 1.0)
	_check(rc, "zone empty: the tower recharges for the new area")
	await _until(g, func(): return t.solar_state == "strike", 4.0)
	_check(t.solar_state == "strike", "and strikes the new area")
	# ---------- 6. slow tracking + capture: a walking enemy, then the priority target changes to another crowd ----------
	_clear(g)
	await _frames(2)
	t.solar_state = ""
	t.aim = "first"
	S.sel = null # close the inspector panel so the whole board shows in the capture
	main.ui.close_modal()
	var w = _enemy(g, near_d + 60.0)
	await _until(g, func(): return t.solar_state == "strike", 4.0)
	var seq := 0
	var zprev := Vector2(t.solar_x, t.solar_y)
	var zpath := 0.0 # total distance the zone drifted
	var next_shot: float = S.time
	var dmg0: float = t.dmg_total
	var run0: float = S.time
	var z0 := Vector2(t.solar_x, t.solar_y)
	var d_start: float = w.d
	var tw0: float = S.time
	var max_step := 0.0
	var prev_z := z0
	var switched := false
	var switch_at := -1.0
	var crowd := []
	var ended_after_switch := -1.0
	var restruck := -1.0
	# walk w backwards along the path (toward the start) at 45 px/s
	while S.time - tw0 < 14.0:
		await get_tree().process_frame
		var el: float = S.time - tw0
		if el < 3.0:
			_move(g, w, d_start - 45.0 * el)
		if el >= 6.0 and not switched:
			switched = true
			# a new crowd further along the path (closer to the exit): "first" picks it
			for k in 3:
				crowd.append(_enemy(g, minf(L - 20.0, w.d + 260.0 + 25.0 * k)))
			switch_at = el
		if switched and ended_after_switch < 0.0 and t.solar_state != "strike":
			ended_after_switch = el
		if ended_after_switch >= 0.0 and restruck < 0.0 and t.solar_state == "strike" and crowd.has(t.solar_lock):
			restruck = el
		var z := Vector2(t.solar_x, t.solar_y)
		if el < 3.0:
			max_step = maxf(max_step, z.distance_to(prev_z) / maxf(get_process_delta_time() * S.speed, 0.001))
		prev_z = z
		zpath += z.distance_to(zprev)
		zprev = z
		if S.time >= next_shot:
			await _shot("f_%04d" % seq)
			seq += 1
			next_shot += 1.0 / 10.0
	var moved := Vector2(t.solar_x, t.solar_y).distance_to(z0)
	_check(zpath > 30.0, "slow tracking: the zone drifts after the walking enemy / the new crowd (drifted %.0f px in total)" % zpath)
	_check(max_step <= Game.SOLAR_TRACK * 1.25 + 1.0, "tracking is slow: zone speed max %.0f px/s (limit %.0f)" % [max_step, Game.SOLAR_TRACK])
	_check(ended_after_switch >= 0.0, "a new priority target (a crowd further along): the strike ends (at %.2f s)" % ended_after_switch)
	_check(restruck >= 0.0, "then it recharges and strikes the new crowd (at %.2f s)" % restruck)
	var dealt: float = t.dmg_total - dmg0
	var secs: float = S.time - run0
	print("tracking/capture: zone moved %.0f px total; dealt %.0f over %.1f s = %.0f dps = %.2fx cap (%.0f), incl. recharge downtime" % [moved, dealt, secs, dealt / secs, dealt / secs / cap, cap])
	print("frames captured: %d" % seq)
	_done()


func _done() -> void:
	print("SOLAR BATTERY DONE fails=%d" % fails)
	get_tree().quit(1 if fails else 0)
