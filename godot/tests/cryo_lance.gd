## Cryo Lance (frost+laser) in a real run with the default look: Frost Pylon and Prism Laser are maxed and merged
## freezing beam: chill builds on one target and slows it more the longer it holds; at full chill the target freezes solid
## and takes bonus damage from all towers while frozen, then the beam jumps to the next enemy. Bosses freeze briefly,
## unslowable / unstunnable enemies don't freeze. Also writes a frame sequence (seq/) for the in-game GIF, and measures
## its damage against the merge DPS cap.
## xvfb-run -s "-screen 0 1920x1080x24" godot --path godot --rendering-driver opengl3 --resolution 1600x900 res://tests/cryo_lance.tscn -- <out dir>
extends Node

var out := "user://cryo_lance"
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


func _energy(m: Merge3D, nm: String) -> float:
	var mi := m.model.find_child(nm, true, false) as MeshInstance3D
	if mi == null:
		return -1.0
	var mat := mi.get_active_material(0) as StandardMaterial3D
	return mat.emission_energy_multiplier if mat else -1.0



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
	main.ui.menus.start_run("gale", ["laser", "frost", "mortar", "tesla"])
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
	probe.type = "frost+laser"
	var spec := MergeArt.resolve(probe)
	_check(str(spec.get("glb", "")).ends_with("merges/frost_laser/cryo_lance.glb"), "the merge loader finds cryo_lance.glb")
	var cfg: Dictionary = spec.get("cfg", {})
	_check(cfg.get("beam") == true and float(cfg.get("shot_time", 1)) == 0.0 and cfg.get("muzzle") == "Muzzle", "tower.json: beam, shot_time 0, muzzle by name")
	_check(str(cfg.get("fx", "")) != "" and str(cfg.get("heat_script", "")) != "" and str(cfg.get("beam_fx", "")) != "", "tower.json: beam_fx, heat_script (chill look) and fx")
	var spot := g.pos_at(300.0)
	var placed := {}
	for type in ["laser", "frost"]:
		var best := Vector2i(-1, -1)
		for c in g.build_cells():
			if g.build_problem(c.x, c.y, type) == "" and (best.x < 0 or g.cell_pos(c.x, c.y).distance_to(spot) < g.cell_pos(best.x, best.y).distance_to(spot)):
				best = c
		g.place_tower(best.x, best.y, type)
		placed[type] = S.towers[S.towers.size() - 1]
		spot = g.pos_at(380.0)
	_max(g, placed.laser)
	_max(g, placed.frost)
	await _frames(3)
	var pl: Tower = placed.laser
	var pf: Tower = placed.frost
	var cap := 2.6 * maxf(pl.dmg / pl.rate, pf.dmg / pf.rate)
	print("parents: laser %.1f/%.2fs (%.0f dps), frost %.1f/%.2fs (%.0f dps) slow %.2f -> cap %.0f dps" % [pl.dmg, pl.rate, pl.dmg / pl.rate,
		pf.dmg, pf.rate, pf.dmg / pf.rate, pf.slow, cap])
	g.try_merge(pl, pf)
	await _frames(3)
	var t: Tower = null
	for x: Tower in S.towers:
		if x.hybrid and x.type == "frost+laser":
			t = x
	_check(t != null, "Frost Pylon + Prism Laser merge into the Cryo Lance")
	if t == null:
		_done()
		return
	_check(t.cryo_lance and t.lance and t.beam, "it is a held beam (lance) with the cryo chill")
	_check(is_zero_approx(t.ramp) and is_equal_approx(t.ramp_max, Game.CRYO_CHILL), "chill: %d ticks to the freeze, no damage ramp" % int(t.ramp_max))
	_check(int(t.spark_n) == 0 and is_zero_approx(g.merge_lead(t)), "no arcane sparks, no held shot (merge_lead 0)")
	_check(t.dmg / t.rate <= cap * Game.CRYO_TRADE + 0.01, "own damage %.1f every %.2fs = %.0f dps (cap %.0f x trade %.2f)" % [t.dmg, t.rate, t.dmg / t.rate, cap, Game.CRYO_TRADE])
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
	var crys := m.model.find_child("Crystal", true, false) as Node3D
	var mz := m.model.find_child("Muzzle", true, false) as Node3D
	var yawn := m.model.find_child("Turret", true, false) as Node3D
	var glass := m.model.find_child("FrostGlass", true, false) as MeshInstance3D
	var creep := m.model.find_child("FrostCreep", true, false) as Node3D
	var gm: StandardMaterial3D = glass.get_active_material(0) as StandardMaterial3D if glass else null
	_check(gm != null and gm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and gm.albedo_color.a < 0.5, "the barrel is a frosted glass tube (alpha %.2f)" % (gm.albedo_color.a if gm else -1.0))
	var cg0 := _energy(m, "CrystalGlow")
	var creep0 := creep.scale.z if creep else -1.0
	_check(creep != null and creep0 < 0.1, "no frost on the barrel when cold (creep %.2f)" % creep0)
	if crys and mz and yawn:
		var gp := crys.global_position - yawn.global_position
		var tip_y := crys.global_position.y
		var cmi := crys as MeshInstance3D
		if cmi and cmi.mesh:
			var ab: AABB = cmi.global_transform * cmi.get_aabb()
			tip_y = ab.end.y
		_check(tip_y > mz.global_position.y + 0.3 and Vector2(gp.x, gp.z).length() < 0.3, "the Frost Pylon crystal crowns the turret over the pivot (tip %.2f above the muzzle, %.2f off the pivot)" % [tip_y - mz.global_position.y, Vector2(gp.x, gp.z).length()])
		var mp := mz.global_position - yawn.global_position
		_check(Vector2(mp.x, mp.z).length() < 1.0, "a short barrel: the muzzle is %.2f from the pivot" % Vector2(mp.x, mp.z).length())
	S.hero.x = t.x - 150
	await _unblock(g)
	g.start_wave()
	var toughen := func():
		for e in S.enemies:
			if not e.has_meta("tough"):
				e.set_meta("tough", true)
				e.max *= 200.0
				e.hp = e.max
	get_tree().process_frame.connect(toughen)
	# a small pack on the path near the tower, so the beam has somewhere to jump
	for k in 3:
		g.spawn("brute", S.map.path_len * (0.50 + 0.012 * k))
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
	_check(bm is CryoLanceBeam, "the beam is the Cryo Lance's own (CryoLanceBeam)")
	print("merged traits: chain %.0f (chain_mul %.2f) splash %.1f" % [t.chain, t.chain_mul, t.splash])
	_check(is_zero_approx(t.chain) and is_zero_approx(t.splash), "no inherited chain or splash: the beam holds one enemy")
	# record chill build, slow, freeze, bonus, jump
	var first_t = t.last_target
	var slow_early := -1.0
	var slow_late := -1.0
	var chill_max := 0.0
	var freeze_chill := 0.0
	var creep_max := 0.0
	var cg_max := 0.0
	var freeze_f = null
	var jump_f = null
	var frozen_enemy = null
	var frozen_dur := -1.0
	var vuln_seen := 0.0
	var after_jump_target = null
	var n := 0
	var time0 := S.time
	var dmg0 := t.dmg_total
	var shots0 := t.shots
	var e_at: Vector2 = Vector2(first_t.x, Board.SY(first_t.y)) if first_t != null else at
	var seq_c := at.lerp(e_at, 0.5) + Vector2(0, -12)
	var vs: float = (b.viewport.canvas_transform * b.world.transform).get_scale().x
	var seq_h := Vector2(maxf(120.0, absf(e_at.x - at.x) * 0.5 + 70.0), maxf(90.0, absf(e_at.y - at.y) * 0.5 + 60.0)) * vs
	seq_h = Vector2(maxf(seq_h.x, seq_h.y * 1.6), maxf(seq_h.y, seq_h.x / 1.6))
	var log_rows := []
	var last_log := -1.0
	for i in 1800:
		await get_tree().process_frame
		n += 1
		var ch := g.lance_heat(t)
		chill_max = maxf(chill_max, ch)
		if creep:
			creep_max = maxf(creep_max, creep.scale.z)
		cg_max = maxf(cg_max, _energy(m, "CrystalGlow"))
		if first_t != null and not first_t.dead and t.last_target == first_t and freeze_f == null:
			if ch > 0.15 and ch < 0.4 and slow_early < 0:
				slow_early = first_t.slow
			if ch > 0.8 and slow_late < 0:
				slow_late = first_t.slow
		for f in S.fx:
			if f.get("tw") != t or f.get("_seen", false):
				continue
			if f.k == "cryo_freeze" and freeze_f == null:
				f._seen = true
				freeze_f = f
				f["at"] = S.time
				freeze_chill = 1.0 if t.stacks == 0.0 else g.lance_heat(t)
				frozen_enemy = f.e
				frozen_dur = frozen_enemy.stun_t
				vuln_seen = float(frozen_enemy.vulns.get("cryo", {}).get("amt", 0.0))
				print("freeze at %.2fs: froze=%s dur %.2f stun %.2f cryo vuln %.2f" % [S.time - time0, f.froze, f.dur, frozen_enemy.stun_t, vuln_seen])
				print("  freeze target: type %s unslow %s unstun %s boss %s; wave mode %s fury %s" % [frozen_enemy.type if "type" in frozen_enemy else "?", frozen_enemy.unslow, frozen_enemy.unstun, frozen_enemy.boss, str(S.mode.get("tough", [])), S.fury])
				await _crop("3_freeze", Vector2(frozen_enemy.x, Board.SY(frozen_enemy.y)), Vector2(120, 110), 3)
			elif f.k == "cryo_jump" and jump_f == null:
				f._seen = true
				jump_f = f
				f["at"] = S.time
				print("jump at %.2fs to %s" % [S.time - time0, f.to])
		if freeze_f != null and after_jump_target == null and t.last_target != null and t.last_target != frozen_enemy:
			after_jump_target = t.last_target
		if S.time - last_log > 0.25:
			last_log = S.time
			log_rows.append("%.2f chill %.2f slow %.2f target %s" % [S.time - time0, ch, (t.last_target.slow if t.last_target is Enemy and not t.last_target.dead else -1.0), str(t.last_target.get_instance_id()) if t.last_target != null else "-"])
		await _crop("seq/f_%04d" % n, seq_c, seq_h, 1)
		if jump_f != null and S.time - time0 > 0 and freeze_f != null and n > 0 and S.time - time0 > 6.0:
			break
	for r in log_rows:
		print("  ", r)
	chill_max = maxf(chill_max, freeze_chill)
	_check(chill_max > 0.9, "chill builds on one target (to %.2f)" % chill_max)
	_check(slow_early >= 0 and slow_late > slow_early + 0.1, "the target is slowed more the longer the beam holds (%.2f early -> %.2f near full)" % [slow_early, slow_late])
	_check(creep_max > 0.85, "frost creeps up the barrel with chill (creep %.2f -> %.2f)" % [creep0, creep_max])
	_check(cg_max > cg0 * 2.0, "the crystal on top glows icy blue with chill (energy %.2f -> %.2f)" % [cg0, cg_max])
	_check(freeze_f != null and freeze_f.froze, "at full chill the target freezes solid")
	_check(frozen_dur >= Game.CRYO_FREEZE * 0.8, "frozen for about %.1fs (stun %.2f)" % [Game.CRYO_FREEZE, frozen_dur])
	_check(vuln_seen >= Game.CRYO_BONUS - 0.001, "frozen: +%d%% damage from all towers (vuln %.2f)" % [int(Game.CRYO_BONUS * 100), vuln_seen])
	_check(jump_f != null and after_jump_target != null, "then the beam jumps to the next enemy")
	if jump_f != null and freeze_f != null:
		var gap: float = float(jump_f.get("at", -1.0)) - float(freeze_f.get("at", -1.0))
		print("jump came %.2fs after the freeze" % gap)
		_check(gap >= 0.0 and gap < 0.3, "the jump comes right after the freeze (%.2fs later)" % gap)
	var dps_run := (t.dmg_total - dmg0) / maxf(0.1, S.time - time0)
	print("ticks %d over %.1fs = one every %.3fs (rate %.2f), %.1f damage per tick (tick dmg %.1f)" % [t.shots - shots0, S.time - time0, (S.time - time0) / maxf(1, t.shots - shots0), t.rate, (t.dmg_total - dmg0) / maxf(1, t.shots - shots0), t.dmg])
	print("in the run: %.0f dps (own beam) = %.2fx cap over %.1fs" % [dps_run, dps_run / cap, S.time - time0])
	# bonus damage from another tower while frozen
	t.stun_t = 30.0
	await _frames(3)
	var ee: Enemy = null
	for e in S.enemies:
		if not e.dead:
			ee = e
			break
	if ee:
		ee.stun_t = 3.0
		ee.vulns.erase("cryo")
		var hp0 := ee.hp
		g.damage(ee, 100.0, pf, 1)
		var plain := hp0 - ee.hp
		ee.hp = ee.max
		g.add_vuln(ee, "cryo", Game.CRYO_BONUS, 2.0)
		hp0 = ee.hp
		g.damage(ee, 100.0, pf, 1)
		var boosted := hp0 - ee.hp
		print("100 damage from another tower: plain %.1f, frozen %.1f" % [plain, boosted])
		_check(boosted > plain * 1.2, "a frozen enemy takes bonus damage from other towers (%.1f vs %.1f)" % [boosted, plain])
	# rules: bosses short, unslowable / unstunnable no freeze
	if ee:
		ee.boss = true
		ee.stun_t = 0
		ee.unslow = false
		ee.unstun = false
		g.cryo_lance_freeze(t, ee)
		var bd := ee.stun_t
		ee.boss = false
		ee.stun_t = 0
		ee.unslow = true
		g.cryo_lance_freeze(t, ee)
		var ud := ee.stun_t
		ee.unslow = false
		ee.unstun = true
		g.cryo_lance_freeze(t, ee)
		var sd := ee.stun_t
		ee.unstun = false
		print("freeze lengths: boss %.2f, unslowable %.2f, unstunnable %.2f" % [bd, ud, sd])
		_check(bd > 0 and bd < Game.CRYO_FREEZE * 0.5, "bosses get only a short freeze (%.2fs)" % bd)
		_check(ud == 0 and sd == 0, "unslowable and unstunnable enemies don't freeze")
	t.stun_t = 0.0
	await _frames(30)
	g.sell(t)
	await _frames(4)
	_check(not b.lance_beams.has(t), "sold: its beam goes")
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("5_board.png"))
	_done()


func _done() -> void:
	print("CRYO LANCE DONE fails=%d" % fails)
	get_tree().quit(1 if fails else 0)
