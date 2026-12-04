## Arc Lance (laser+tesla) in a real run with the default look: Prism Laser and Tesla Coil are maxed and merged. A
## crackling electric beam locks onto one enemy and builds a static meter on it (faster the longer it holds); when the
## meter fills, a lightning bolt bursts from the target and branches to up to 4 nearby enemies while the beam keeps
## hitting. Writes a frame sequence (seq/) for the in-game GIF and measures its damage against the merge DPS cap.
## DISPLAY=:5 godot --path godot --rendering-driver opengl3 --resolution 1600x900 res://tests/arc_lance.tscn -- <out dir>
extends Node

var out := "user://arc_lance"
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
	print("paused=", g.S.paused)


func _lit(m: Merge3D, nm: String) -> float:
	var s := m.model.find_child(nm, true, false) as Node3D
	return s.scale.x if s else -1.0


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size():
		out = args[0]
	DirAccess.make_dir_recursive_absolute(out.path_join("seq"))
	get_tree().create_timer(300).timeout.connect(func(): print("TIMEOUT"); get_tree().quit(1))
	for id in Menus.FIRST_TIPS:
		Save.meta.tips[id] = true
	Save.settings.style3d_test = false
	main = (load("res://scenes/main.tscn") as PackedScene).instantiate()
	add_child(main)
	main.ui.menus.new_run("canal")
	main.ui.menus.start_run("gale", ["laser", "tesla", "mortar", "frost"])
	await _frames(10)
	var g := main.game
	var S := g.S
	var b := main.board
	S.gold = 999999
	g.modal.connect(func(kind, _d):
		if kind == "level_up":
			(func():
				main.ui.close_modal()
				g.pick_offer(0)).call_deferred())
	MergeArt.clear_cache()
	var probe := Tower.new()
	probe.hybrid = true
	probe.type = "laser+tesla"
	var spec := MergeArt.resolve(probe)
	_check(str(spec.get("glb", "")).ends_with("merges/laser_tesla/arc_lance.glb"), "the merge loader finds arc_lance.glb")
	var cfg: Dictionary = spec.get("cfg", {})
	_check(cfg.get("beam") == true and float(cfg.get("shot_time", 1)) == 0.0 and cfg.get("muzzle") == "Muzzle", "tower.json: beam, shot_time 0, muzzle by name")
	_check(str(cfg.get("fx", "")) != "" and str(cfg.get("heat_script", "")) != "" and str(cfg.get("beam_fx", "")) != "", "tower.json: beam_fx, heat_script (static look) and fx")
	_check(cfg.get("parents", []) == ["laser", "tesla"], "tower.json: parents in recipe-key order (A laser, B tesla)")
	var spot := g.pos_at(300.0)
	var placed := {}
	for type in ["laser", "tesla"]:
		var best := Vector2i(-1, -1)
		for c in g.build_cells():
			if g.build_problem(c.x, c.y, type) == "" and (best.x < 0 or g.cell_pos(c.x, c.y).distance_to(spot) < g.cell_pos(best.x, best.y).distance_to(spot)):
				best = c
		g.place_tower(best.x, best.y, type)
		placed[type] = S.towers[S.towers.size() - 1]
		spot = g.pos_at(380.0)
	_max(g, placed.laser)
	_max(g, placed.tesla)
	await _frames(3)
	var pl: Tower = placed.laser
	var pt: Tower = placed.tesla
	var cap := 2.6 * maxf(pl.dmg / pl.rate, pt.dmg / pt.rate)
	print("parents: laser %.1f/%.2fs (%.0f dps) chain %.0f, tesla %.1f/%.2fs (%.0f dps) chain %.0f -> cap %.0f dps" % [pl.dmg, pl.rate, pl.dmg / pl.rate, pl.chain,
		pt.dmg, pt.rate, pt.dmg / pt.rate, pt.chain, cap])
	g.try_merge(pl, pt)
	await _frames(3)
	var t: Tower = null
	for x: Tower in S.towers:
		if x.hybrid and x.type == "laser+tesla":
			t = x
	_check(t != null, "Prism Laser + Tesla Coil merge into the Arc Lance")
	if t == null:
		_done()
		return
	_check(t.arc_lance and t.lance and t.beam, "it is a held beam (lance) with the static meter")
	_check(is_zero_approx(t.ramp) and is_equal_approx(t.ramp_max, Game.ARC_STATIC), "static: %d points to a discharge, no damage ramp" % int(t.ramp_max))
	_check(int(t.spark_n) == 0, "no arcane sparks")
	print("merged traits: chain %.0f splash %.1f -> branches %d (extra %d)" % [t.chain, t.splash, g.arc_branches(t), t.arc_extra])
	_check(is_zero_approx(t.chain) and is_zero_approx(t.splash), "no inherited chain or splash on the beam (chain -> discharge branches)")
	_check(t.dmg / t.rate <= cap + 0.01, "own beam %.1f every %.2fs = %.0f dps (cap %.0f)" % [t.dmg, t.rate, t.dmg / t.rate, cap])
	await _unblock(g)
	var v = t.get_meta("view") if t.has_meta("view") else null
	_check(v is Merge3D and (v as Merge3D).beam, "drawn from its GLB in its own render, as a beam model")
	if not v is Merge3D:
		_done()
		return
	var m: Merge3D = v
	await get_tree().create_timer(1.6).timeout
	_check(m.ap.current_animation == "idle", "idle after spawn")
	var at := Vector2(t.x, Board.SY(t.y))
	await _crop("0_idle", at, Vector2(100, 110), 3)
	var names := []
	for c in m.model.find_children("*", "MeshInstance3D", true, false):
		names.append(c.name)
	print("model meshes: ", names)
	var aps := m.model.find_children("*", "AnimationPlayer", true, false)
	for apx in aps:
		print("clips: ", (apx as AnimationPlayer).get_animation_list())
	for x: Tower in S.towers:
		print("tower ", x.type, " hybrid ", x.hybrid, " at ", Vector2(x.x, x.y))
	print("t at ", Vector2(t.x, t.y))
	var crown := m.model.find_child("CoilTop", true, false) as Node3D
	var mz := m.model.find_child("Muzzle", true, false) as Node3D
	var yawn := m.model.find_child("Turret", true, false) as Node3D
	var wg0 := _lit(m, "WindGlow0")
	var cs0 := _lit(m, "CrownSpark0")
	_check(wg0 < 0.05 and cs0 < 0.05, "no sparks on the windings or crown at static 0 (%.3f / %.3f)" % [wg0, cs0])
	if crown and mz and yawn:
		var gp := crown.global_position - yawn.global_position
		var tip_y := crown.global_position.y
		var cmi := crown as MeshInstance3D
		if cmi and cmi.mesh:
			var ab: AABB = cmi.global_transform * cmi.get_aabb()
			tip_y = ab.end.y
		_check(tip_y > mz.global_position.y + 0.3 and Vector2(gp.x, gp.z).length() < 0.35, "the Tesla crown crowns the turret over the pivot (tip %.2f above the muzzle, %.2f off the pivot)" % [tip_y - mz.global_position.y, Vector2(gp.x, gp.z).length()])
		var mp := mz.global_position - yawn.global_position
		_check(Vector2(mp.x, mp.z).length() < 1.0, "a short barrel: the muzzle is %.2f from the pivot" % Vector2(mp.x, mp.z).length())
	await _branch_cases(g, b, t)
	S.hero.x = t.x - 150
	await _unblock(g)
	g.start_wave()
	var solo := OS.get_cmdline_user_args().has("solo")
	var toughen := func():
		for e in S.enemies:
			if not e.has_meta("tough"):
				e.set_meta("tough", true)
				e.max *= 400.0
				e.hp = e.max
	get_tree().process_frame.connect(toughen)
	for k in (1 if solo else 8):
		g.spawn("brute", S.map.path_len * (0.50 + 0.002 * k))
		var ne = S.enemies[S.enemies.size() - 1]
		# (not stunned: stunned enemies take Crush bonus damage)
		ne.speed = 0.0
	var charged := false
	for i in 900:
		await get_tree().process_frame
		if t.lance_state == "charge":
			charged = true
			break
	_check(charged, "the first lock starts the charge")
	await _frames(2)
	_check(m.ap.current_animation == "charge", "the charge clip plays")
	var on := false
	for i in 120:
		await get_tree().process_frame
		if b.lance_beams.has(t):
			on = true
			break
	_check(on, "the beam starts when the charge is done")
	await _frames(3)
	_check(m.ap.current_animation == "fire", "the fire loop holds while the beam is on")
	var bm = b.lance_beams.get(t)
	_check(bm is ArcLanceBeam, "the beam is the Arc Lance's own (ArcLanceBeam)")
	# pack the other brutes around the locked target (by path distance, so the stepper keeps them there)
	# so every discharge has real nearby enemies to branch to
	var locked = t.arc_lock
	if locked != null and not solo:
		var ni := 0
		for e2 in S.enemies:
			if e2 == locked or e2.dead:
				continue
			e2.d = locked.d + 16.0 * (ni + 1)
			e2.lane = locked.lane
			var p2: Vector2 = g.pos_at(e2.d, e2.lane)
			e2.x = p2.x
			e2.y = p2.y
			ni += 1
	var st_max := 0.0
	var wg_max := 0.0
	var cs_max := 0.0
	var discharges := []
	var n := 0
	var time0 := S.time
	var dmg0 := t.dmg_total
	var ehp0 := {}
	for e in S.enemies:
		ehp0[e.get_instance_id()] = e.hp
	var shots0 := t.shots
	var e_at: Vector2 = Vector2(locked.x, Board.SY(locked.y)) if locked != null else at
	var seq_c := at.lerp(e_at, 0.5) + Vector2(0, -12)
	var vs: float = (b.viewport.canvas_transform * b.world.transform).get_scale().x
	var seq_h := Vector2(maxf(120.0, absf(e_at.x - at.x) * 0.5 + 70.0), maxf(90.0, absf(e_at.y - at.y) * 0.5 + 60.0)) * vs
	seq_h = Vector2(maxf(seq_h.x, seq_h.y * 1.6), maxf(seq_h.y, seq_h.x / 1.6))
	var log_rows := []
	var last_log := -1.0
	var lock_kept := true
	var w_lo := 99.0
	var w_hi := 0.0
	var lo_h := 1.0
	var hi_h := 0.0
	var w_after := 99.0
	for i in 1800:
		await get_tree().process_frame
		n += 1
		var st := g.lance_heat(t)
		st_max = maxf(st_max, st)
		if bm is ArcLanceBeam:
			var w: float = bm.visual_width()
			if st < lo_h:
				lo_h = st
				w_lo = w
			if st > hi_h:
				hi_h = st
				w_hi = w
			if discharges.size() > 0 and st < 0.12:
				w_after = minf(w_after, w)
		for k in 5:
			wg_max = maxf(wg_max, _lit(m, "WindGlow%d" % k))
		if n % 30 == 0:
			var art := b._lance_art_of(spec)
			var wg := m.model.find_child("WindGlow0", true, false)
			var all_wg := m.model.find_children("WindGlow*", "", true, false).map(func(x): return "%s#%d:%s" % [x.name, x.get_instance_id(), str(x.scale)])
			if t.arc_lock != null:
				var e0 = t.arc_lock
				var vlist := []
				for k in e0.vulns:
					vlist.append("%s=%.2f/%.1f" % [k, e0.vulns[k].amt, e0.vulns[k].t])
				print("dbg tower dmg %.1f rate %.2f buff %s static_amp %.2f crush %s mark %.2f | target vulns %s armor %s" % [t.dmg, t.rate, str(t.buff), t.static_amp, str(t.get("crush")), t.mark, str(vlist), str(e0.get("armor"))])
			print("dbg wg all ", all_wg)
			print("dbg n=%d static %.2f heat_script=%s lance_f=%s frame=%s wg0=%s sc=%s meta=%s" % [n, st, str(art.heat), str(t.get_meta("lance_f", -1)), str(b.frame_no), str(wg), str(wg.scale) if wg else "-", str(wg.has_meta("base_scale")) if wg else "-"])
		for k in 4:
			cs_max = maxf(cs_max, _lit(m, "CrownSpark%d" % k))
		for f in S.fx:
			if f.get("tw") != t or f.get("_seen", false) or f.k != "arc_discharge":
				continue
			f._seen = true
			discharges.append({ at = S.time - time0, lock = f.lock, n = f.to.size(), e = f.e })
			print("discharge %d at %.2fs: lock %.2fs, %d branches" % [discharges.size(), S.time - time0, f.lock, f.to.size()])
			if discharges.size() == 1:
				await _crop("3_discharge", Vector2(f.e.x, Board.SY(f.e.y)), Vector2(140, 110), 3)
		if locked != null and not locked.dead and t.arc_lock != locked:
			lock_kept = false
		if S.time - last_log > 0.25:
			last_log = S.time
			log_rows.append("%.2f static %.2f lock %.2fs fill x%.2f target %s" % [S.time - time0, st, t.arc_lock_t, g.arc_fill_speed(t), str(t.arc_lock.get_instance_id()) if t.arc_lock != null else "-"])
		await _crop("seq/f_%04d" % n, seq_c, seq_h, 1)
		if discharges.size() >= 4 and S.time - time0 > 5.0 and not solo:
			break
		if S.time - time0 > 10.0:
			break
	for r in log_rows:
		print("  ", r)
	_check(st_max > 0.9, "static builds on the locked target (to %.2f)" % st_max)
	var grow := w_hi / maxf(w_lo, 0.01)
	_check(bm is ArcLanceBeam and bm.WIDTH_HOT >= 2.45 and bm.WIDTH_HOT <= 3.1, "the beam's full width is about 2.5–3× its cold width (SUGGESTED, x%.2f)" % (bm.WIDTH_HOT if bm is ArcLanceBeam else 0.0))
	_check(hi_h > 0.8 and grow >= 2.0, "the beam grows with the static meter (%.1f px at %.2f -> %.1f px at %.2f, x%.2f)" % [w_lo, lo_h, w_hi, hi_h, grow])
	_check(w_after < 90.0 and w_after <= w_lo * 1.25, "the beam snaps back thin after a discharge (%.1f px after, cold %.1f)" % [w_after, w_lo])
	_check(discharges.size() >= 2, "%d discharges in the run" % discharges.size())
	var br_ok := discharges.size() > 0 and discharges.all(func(d): return d.n >= 0 and d.n <= g.arc_branches(t))  # 0 is fine when nobody is nearby
	br_ok = discharges.any(func(d): return d.n >= 3) and br_ok
	_check(br_ok, "(at least one with 3+) each discharge branches to 0..%d nearby enemies (%s)" % [g.arc_branches(t), str(discharges.map(func(d): return d.n))])
	# per locked enemy: time between consecutive discharges while the same enemy is locked
	var per := {}
	for i in discharges.size():
		var id = discharges[i].e.get_instance_id() if discharges[i].e != null else 0
		if not per.has(id):
			per[id] = []
		per[id].append(discharges[i])
	var faster := false
	var same_lock := false
	for id in per:
		var ds: Array = per[id]
		if ds.size() >= 2:
			same_lock = true
			var g0: float = ds[1].at - ds[0].at
			var g1: float = ds[-1].at - ds[-2].at
			print("locked enemy %s: %d discharges, lock %.2fs -> %.2fs, gap %.2fs -> %.2fs" % [str(id), ds.size(), ds[0].lock, ds[-1].lock, g0, g1])
			if g1 < g0 - 0.05 and ds[-1].lock > ds[0].lock:
				faster = true
	_check(same_lock, "the beam stays locked on the same enemy across discharges")
	_check(faster, "longer lock-on = more frequent discharges")
	_check(wg_max > 0.8, "sparks crawl up the windings as the static fills (front bead %.2f)" % wg_max)
	_check(cs_max > 0.5, "the Tesla crown crackles as the static fills (spark %.2f)" % cs_max)
	var lost := 0.0
	var nlost := 0
	for e in S.enemies:
		var id = e.get_instance_id()
		if ehp0.has(id):
			lost += ehp0[id] - e.hp
			nlost += 1
	print("enemy hp lost on still-alive enemies: %.0f over %d; tower dmg_total delta %.0f" % [lost, nlost, t.dmg_total - dmg0])
	var dps_run := (t.dmg_total - dmg0) / maxf(0.1, S.time - time0)
	print("ticks %d over %.1fs = one every %.3fs (rate %.2f), %.1f damage per tick (tick dmg %.1f)" % [t.shots - shots0, S.time - time0, (S.time - time0) / maxf(1, t.shots - shots0), t.rate, (t.dmg_total - dmg0) / maxf(1, t.shots - shots0), t.dmg])
	print("in the run: %.0f dps (beam + discharges) = %.2fx cap over %.1fs" % [dps_run, dps_run / cap, S.time - time0])
	_check(dps_run <= cap * 1.05, "run damage within the merge DPS cap (%.2fx)" % (dps_run / cap))
	t.stun_t = 30.0
	await _frames(30)
	g.sell(t)
	await _frames(4)
	_check(not b.lance_beams.has(t), "sold: its beam goes")
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("5_board.png"))
	_done()


## Place a stopped, toughened brute at an exact game position (for the branch-count cases).
func _put(g: Game, x: float, y: float) -> Enemy:
	g.spawn("brute", maxf(0.0, g.S.map.path_len * 0.5))
	var e: Enemy = g.S.enemies[g.S.enemies.size() - 1]
	e.x = x
	e.y = y
	e.speed = 0.0
	e.max *= 400.0
	e.hp = e.max
	e.set_meta("tough", true)
	return e


func _wipe(g: Game) -> void:
	for e in g.S.enemies:
		e.dead = true
		e.hp = 0.0
	g.S.enemies = g.S.enemies.filter(func(e): return not e.dead)


func _sync_fx(b: Board, g: Game) -> void:
	b._sync_arc_lance(g.S, 1.0, 0.0)
	# clear spent fx so a later discharge isn't skipped (_b already true)
	for f in g.S.fx:
		if f.get("k") == "arc_discharge":
			f.t = 0.0


## Controlled discharges at 0, 1, 4 and 6+ nearby enemies: every drawn branch ends on a real enemy that took the
## branch damage; untargetable / underground / out-of-range enemies are skipped; the bolt follows a moving enemy.
func _branch_cases(g: Game, b: Board, t: Tower) -> void:
	_check(g.arc_branches(t) >= 4, "the tower can branch to at least 4 nearby enemies (%d)" % g.arc_branches(t))
	print("branch cap for this tower: %d (extra %d)" % [g.arc_branches(t), t.arc_extra])
	# 0 nearby (one far away): no branch bolts, the far one is not hit
	await _branch_case(g, b, t, "0 nearby", 0, 1, 0, 0, "")
	# 1 nearby
	await _branch_case(g, b, t, "1 nearby", 1, 0, 0, 1, "")
	# 4 nearby, plus one untargetable and one underground in range (must be ignored)
	await _branch_case(g, b, t, "4 nearby", 4, 1, 2, 4, "")
	# 8 nearby: only arc_branches() bolts (6 when chain upgrades converted to extra branches, else 4)
	var want6 := g.arc_branches(t)
	await _branch_case(g, b, t, "6+ nearby", 8, 0, 0, want6, "")
	_wipe(g)
	# leftover discharge FX would otherwise draw over the later real-run capture
	if b.arc_lance_fx != null and is_instance_valid(b.arc_lance_fx):
		b.arc_lance_fx.bursts.clear()
		b.arc_lance_fx.queue_redraw()


func _branch_case(g: Game, b: Board, t: Tower, label: String, n_near: int, n_far: int, n_blocked: int, expect: int, _unused: String) -> void:
	_wipe(g)
	if b.arc_lance_fx != null and is_instance_valid(b.arc_lance_fx):
		b.arc_lance_fx.bursts.clear()
	var tx := t.x + 40.0
	var ty := t.y
	var target := _put(g, tx, ty)
	var near: Array = []
	for i in n_near:
		var ang := (float(i) + 0.5) * TAU / float(maxi(n_near, 1))
		near.append(_put(g, tx + cos(ang) * 80.0, ty + sin(ang) * 80.0))
	var far: Array = []
	for i in n_far:
		far.append(_put(g, tx + 400.0, ty + 10.0 * i))
	var blocked: Array = []
	for i in n_blocked:
		var e := _put(g, tx + 50.0, ty + 40.0 + 16.0 * i)
		if i % 2 == 0:
			e.set_meta("untargetable", true)
		else:
			e.set_meta("underground", true)
		blocked.append(e)
	var hp0 := {}
	for e in g.S.enemies:
		hp0[e.get_instance_id()] = e.hp
	g.arc_discharge(t, target, t.dmg)
	_sync_fx(b, g)
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var fx = b.arc_lance_fx
	_check(fx != null and is_instance_valid(fx), "%s: the discharge FX node is on the board" % label)
	var ends: Array = fx.branch_ends() if fx != null and is_instance_valid(fx) else []
	# only the latest burst (we cleared earlier)
	_check(ends.size() == expect, "%s: drew %d branch bolt(s), want %d (no empty-space forks)" % [label, ends.size(), expect])
	var seen := {}
	for r in ends:
		var e = r.e
		_check(near.has(e), "%s: a drawn branch ends on a real nearby enemy, not empty space" % label)
		_check(hp0.has(e.get_instance_id()) and hp0[e.get_instance_id()] - e.hp > 0.5, "%s: that enemy took the branch damage" % label)
		_check(Vector2(e.x, e.y).distance_to(r.at) < 0.51, "%s: the bolt's endpoint is on that enemy (err %.2f)" % [label, Vector2(e.x, e.y).distance_to(r.at)])
		_check(Vector2(target.x, target.y).distance_to(r.from) < 0.51, "%s: the bolt starts at the beam's target" % label)
		seen[e.get_instance_id()] = true
	for e in far:
		_check(is_equal_approx(hp0[e.get_instance_id()], e.hp), "%s: an out-of-range enemy was not hit" % label)
		_check(not seen.has(e.get_instance_id()), "%s: no bolt was drawn to an out-of-range enemy" % label)
	for e in blocked:
		_check(is_equal_approx(hp0[e.get_instance_id()], e.hp), "%s: an untargetable/underground enemy was not hit" % label)
		_check(not seen.has(e.get_instance_id()), "%s: no bolt was drawn to an untargetable/underground enemy" % label)
	_check(hp0[target.get_instance_id()] - target.hp > 0.5, "%s: the locked target took the discharge" % label)
	if ends.size() > 0:
		var mover = ends[0].e
		mover.x += 25.0
		mover.y += 12.0
		fx.tick(0.016)
		var followed := false
		var ferr := 99.0
		for r2 in fx.branch_ends():
			if r2.e == mover:
				ferr = Vector2(mover.x, mover.y).distance_to(r2.at)
				followed = ferr < 0.51
				break
		_check(followed, "%s: the bolt follows the enemy as it moves (err %.2f)" % [label, ferr])
	print("branch case %s: drew %d, expected %d" % [label, ends.size(), expect])


func _done() -> void:
	print("ARC LANCE DONE fails=%d" % fails)
	get_tree().quit(1 if fails else 0)
