## Fusion Torch (laser+plasma) in a real run with the default look: Prism Laser and Plasma Cannon are maxed and merged
## into Prism Lance's held beam as a thick plasma torch: it charges, then ticks from the model's Muzzle and heats up on
## one target (mint -> orange -> white-hot, wider; the reactor rings and vents heat with it). Every 4th tick pops a
## small blast on the target; at full heat it fires the overheat flare (the vents blast steam), leaves a burning plasma
## pool (one zone of the tower's: its own zones never stack), and the heat resets. Also writes a frame sequence of the
## heat build, pops, flare and pool (seq/) for the in-game GIF, and measures its damage against the merge DPS cap.
## xvfb-run -s "-screen 0 1920x1080x24" godot --path godot --rendering-driver opengl3 --resolution 1600x900 res://tests/fusion_torch.tscn -- <out dir>
extends Node

var out := "user://fusion_torch"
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
	main.ui.menus.start_run("gale", ["laser", "plasma", "mortar", "frost"])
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
	probe.type = "laser+plasma"
	var spec := MergeArt.resolve(probe)
	_check(str(spec.get("glb", "")).ends_with("merges/laser_plasma/fusion_torch.glb"), "the merge loader finds fusion_torch.glb")
	var cfg: Dictionary = spec.get("cfg", {})
	_check(cfg.get("beam") == true and float(cfg.get("shot_time", 1)) == 0.0 and cfg.get("muzzle") == "Muzzle", "tower.json: beam, shot_time 0, muzzle by name")
	_check(str(cfg.get("fx", "")) != "" and str(cfg.get("heat_script", "")) != "" and str(cfg.get("beam_fx", "")) != "", "tower.json: beam_fx, heat_script and fx")
	var spot := g.pos_at(300.0)
	var placed := {}
	for type in ["laser", "plasma"]:
		var best := Vector2i(-1, -1)
		for c in g.build_cells():
			if g.build_problem(c.x, c.y, type) == "" and (best.x < 0 or g.cell_pos(c.x, c.y).distance_to(spot) < g.cell_pos(best.x, best.y).distance_to(spot)):
				best = c
		g.place_tower(best.x, best.y, type)
		placed[type] = S.towers[S.towers.size() - 1]
		spot = g.pos_at(380.0)
	_max(g, placed.laser)
	_max(g, placed.plasma)
	await _frames(3)
	var pl: Tower = placed.laser
	var pp: Tower = placed.plasma
	var cap := 2.6 * maxf(pl.dmg / pl.rate, pp.dmg / pp.rate)
	print("parents: laser %.1f/%.2fs (%.0f dps) splash %.0f, plasma %.1f/%.2fs (%.0f dps) splash %.0f -> cap %.0f dps" % [pl.dmg, pl.rate, pl.dmg / pl.rate, pl.splash,
		pp.dmg, pp.rate, pp.dmg / pp.rate, pp.splash, cap])
	g.try_merge(pl, pp)
	await _frames(3)
	var t: Tower = null
	for x: Tower in S.towers:
		if x.hybrid and x.type == "laser+plasma":
			t = x
	_check(t != null, "Prism Laser + Plasma Cannon merge into the Fusion Torch")
	if t == null:
		_done()
		return
	_check(t.torch and t.lance and t.beam, "it is a held beam (lance) with the torch's pops and flare")
	_check(is_equal_approx(t.ramp, Game.TORCH_RAMP) and is_equal_approx(t.ramp_max, Game.TORCH_HEAT), "heat: +%d%% a tick, %d ticks to the flare" % [int(round(t.ramp * 100)), int(t.ramp_max)])
	_check(int(t.spark_n) == 0 and is_zero_approx(t.splash) and t.torch_r >= 32.0, "no arcane sparks and no splash on every tick; pop radius %.0f px" % t.torch_r)
	_check(is_zero_approx(g.merge_lead(t)), "no held shot (merge_lead 0)")
	_check(t.dmg / t.rate <= cap * Game.TORCH_TRADE + 0.01, "base damage %.1f every %.2fs = %.0f dps (cap %.0f x trade %.2f)" % [t.dmg, t.rate, t.dmg / t.rate, cap, Game.TORCH_TRADE])
	# one heat cycle on one enemy, worked out from the numbers: ticks k = 1..N at (1 + ramp k); every 4th pops; the Nth flares + pool
	var N := int(t.ramp_max)
	var cyc := 0.0
	for k in range(1, N + 1):
		var dk := t.dmg * (1.0 + t.ramp * k)
		cyc += dk
		if k == N:
			cyc += dk * Game.TORCH_FLARE_MUL
		elif k % Game.TORCH_POP_EVERY == 0:
			cyc += dk * Game.TORCH_POP_PCT
	cyc += t.dmg / t.rate * Game.TORCH_POOL_DPS * Game.TORCH_POOL_T
	var st_dps := cyc / (N * t.rate)
	print("single target over a heat cycle: %.0f dps = %.2fx the merge cap (Prism Lance at full heat: 1.80x)" % [st_dps, st_dps / cap])
	_check(st_dps <= cap * 1.8, "one-target damage over a heat cycle stays under Prism Lance's full-heat 1.8x cap (%.2fx)" % (st_dps / cap))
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
	await _crop("0_idle", at, Vector2(90, 80), 4)
	var ring0 := _energy(m, "RingGlow0")
	var vent0 := _energy(m, "VentGlow0")
	# v1.1 shape: a short clear tube with a plasma core, the gem crowning the turret over the yaw pivot
	var core := m.model.find_child("Core", true, false) as Node3D
	var glass := m.model.find_child("TubeGlass", true, false) as MeshInstance3D
	var gem := m.model.find_child("Gem", true, false) as Node3D
	var mz := m.model.find_child("Muzzle", true, false) as Node3D
	var yawn := m.model.find_child("Turret", true, false) as Node3D
	var gm: StandardMaterial3D = glass.get_active_material(0) as StandardMaterial3D if glass else null
	_check(gm != null and gm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and gm.albedo_color.a < 0.5, "the barrel is a clear glass tube (alpha %.2f)" % (gm.albedo_color.a if gm else -1.0))
	var core0 := core.scale.z if core else 0.0
	var core_e0 := _energy(m, "Core")
	_check(core != null and core0 < 0.3, "the plasma core sits low in the tube when cold (fill %.2f)" % core0)
	if gem and mz and yawn:
		var gp := gem.global_position - yawn.global_position
		var mp := mz.global_position - yawn.global_position
		_check(gem.global_position.y > mz.global_position.y + 0.15 and Vector2(gp.x, gp.z).length() < 0.25, "the gem crowns the turret over the pivot (%.2f above the muzzle, %.2f off the pivot)" % [gem.global_position.y - mz.global_position.y, Vector2(gp.x, gp.z).length()])
		_check(Vector2(mp.x, mp.z).length() < 1.2, "a short barrel: the muzzle is %.2f from the pivot (v1: 1.62)" % Vector2(mp.x, mp.z).length())
	S.hero.x = t.x - 150
	await _unblock(g)
	g.start_wave()
	var toughen := func():
		for e in S.enemies:
			if not e.has_meta("tough"):
				e.set_meta("tough", true)
				e.max *= 80.0
				e.hp = e.max
	get_tree().process_frame.connect(toughen)
	var charged := false
	for i in 900:
		await get_tree().process_frame
		if t.lance_state == "charge":
			charged = true
			break
	_check(charged, "the first lock starts the charge")
	await _frames(2)
	_check(m.ap.current_animation == "charge", "the charge clip plays")
	await _crop("1_charging", at, Vector2(120, 110), 3)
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
	_check(bm is FusionTorchBeam, "the beam is the torch's own (FusionTorchBeam)")
	var w0: float = bm._width() if bm else 0.0
	await _crop("2_beam_cold", at, Vector2(200, 150), 2)
	# heat, pops, the flare and the pool, recorded as a frame sequence
	var pops := 0
	var pop_hp_ok := true
	var flare = null
	var flare_time := -1.0
	var hot_seen := 0.0
	var ring_hot := 0.0
	var vent_hot := 0.0
	var wide_hot := 0.0
	var core_full := 0.0
	var heat_after := -1.0
	var core_hot := 0.0
	var older := {}
	var before := {}
	var n := 0
	var dmg0 := t.dmg_total
	var time0 := S.time
	var hot_shot := false
	# the sequence's frame: the tower and its target, from the first lock
	var e_at: Vector2 = Vector2(t.last_target.x, Board.SY(t.last_target.y)) if t.last_target != null else at
	var seq_c := at.lerp(e_at, 0.5) + Vector2(0, -12)
	var vs: float = (b.viewport.canvas_transform * b.world.transform).get_scale().x # viewport px per board px
	var seq_h := Vector2(maxf(150.0, absf(e_at.x - at.x) * 0.5 + 70.0), maxf(110.0, absf(e_at.y - at.y) * 0.5 + 70.0)) * vs
	print("seq frame: centre %s, half %s (x%.2f)" % [seq_c, seq_h, vs])
	for i in 1400:
		older = before
		before = {}
		for e in S.enemies:
			before[e] = e.hp
		await get_tree().process_frame
		n += 1
		for f in S.fx:
			if f.get("tw") != t or f.get("_seen", false):
				continue
			if f.k == "torch_pop":
				f._seen = true
				pops += 1
				for e in g.in_range(f.x, f.y, f.r * 0.8):
					if older.has(e) and e.hp >= older[e] and not e.dead:
						pop_hp_ok = false
			elif f.k == "torch_flare" and flare == null:
				f._seen = true
				flare = f
				flare_time = S.time
				print("flare at %.2fs: r %.0f, stacks now %.0f" % [S.time - time0, f.r, t.stacks])
		bm = b.lance_beams.get(t)
		if bm and is_instance_valid(bm):
			if bm.heat > hot_seen:
				hot_seen = bm.heat
				wide_hot = maxf(wide_hot, bm._width())
		ring_hot = maxf(ring_hot, _energy(m, "RingGlow0"))
		vent_hot = maxf(vent_hot, _energy(m, "VentGlow0"))
		if core:
			core_full = maxf(core_full, core.scale.z)
		core_hot = maxf(core_hot, _energy(m, "Core"))
		if not hot_shot and g.lance_heat(t) >= 0.9:
			hot_shot = true
			await _crop("3_hot_model", at, Vector2(90, 80), 4)
		await _crop("seq/f_%04d" % n, seq_c, seq_h, 1)
		if flare != null and heat_after < 0.0 and S.time - flare_time > 0.3:
			heat_after = g.lance_heat(t)
		if flare != null and S.time - flare_time > 2.7:
			break
	_check(hot_seen > 0.85, "heat builds on one target (to %.2f)" % hot_seen)
	_check(wide_hot > w0 * 1.3, "the torch widens as it heats (%.1f -> %.1f px)" % [w0, wide_hot])
	var cold := FusionTorchBeam.heat_color(0.0)
	var hc := FusionTorchBeam.heat_color(1.0)
	_check(cold.g > 0.8 and hc.r > 0.95 and hc.g > 0.85, "colour runs mint -> orange -> white-hot (%s -> %s)" % [cold, hc])
	_check(ring_hot > ring0 * 2.0, "the reactor rings burn brighter with heat (energy %.2f -> %.2f)" % [ring0, ring_hot])
	_check(core_full > 0.85, "the plasma core fills the tube as it heats (fill %.2f -> %.2f)" % [core0, core_full])
	_check(core_hot > core_e0 * 2.0, "and burns brighter, orange -> white-hot (energy %.2f -> %.2f)" % [core_e0, core_hot])
	_check(vent_hot > vent0 * 4.0, "the vents glow at high heat (energy %.2f -> %.2f)" % [vent0, vent_hot])
	_check(pops >= 2, "every 4th tick pops a blast on the target (%d pops)" % pops)
	_check(pop_hp_ok, "the pops hurt what's in their radius")
	_check(flare != null, "at full heat it fires the overheat flare")
	if flare != null:
		var z: Dictionary = flare.zone
		_check(z.get("src") == t and z.dps > 0 and z.get("quiet", false) and is_equal_approx(float(z.T), Game.TORCH_POOL_T), "the flare leaves a burning pool: one zone of the tower's (%.0f px, %.1fs, %.1f dps)" % [z.r, z.T, z.dps])
		_check(flare.r > t.torch_r * 1.5, "the flare is much bigger than a pop (%.0f vs %.0f px)" % [flare.r, t.torch_r])
	var dps_run := (t.dmg_total - dmg0) / maxf(0.1, S.time - time0)
	print("in the run: %.0f dps (all targets, pops, flare, pool) = %.2fx cap over %.1fs" % [dps_run, dps_run / cap, S.time - time0])
	# steam: at the flare the vents blast it, then it settles
	var st := m.model.find_child("Steam0", true, false) as Node3D
	_check(st != null, "the model has its steam plumes")
	_check(t.torch_flare_at > 0 and heat_after >= 0.0 and heat_after < 0.5, "the heat reset after the flare (%.2f, 0.3s later)" % heat_after)
	# force a second flare right now and look at the steam blast on the model
	if bm and is_instance_valid(bm) and t.last_target != null and not t.last_target.dead:
		t.stacks = t.ramp_max
		g.torch_tick(t, t.last_target, t.dmg, 0.0)
		await _frames(6)
		var s1 := st.scale.x if st else 0.0
		await _crop("4_flare_steam", at, Vector2(90, 80), 4)
		_check(s1 > 0.5, "the vents blast steam at the flare (scale %.2f)" % s1)
		await get_tree().create_timer(1.4).timeout
		_check(st.scale.x < 0.5, "and it settles (%.2f)" % st.scale.x)
	# the pool respects the stacking rule: two of this tower's pools on an enemy hurt like one
	t.stun_t = 5.0
	await _frames(4)
	var e2: Enemy = null
	for e in S.enemies:
		if not e.dead:
			e2 = e
			break
	if e2:
		for z in S.zones.duplicate():
			if z.get("src") == t:
				S.zones.erase(z)
		var dps := t.dmg / t.rate * Game.TORCH_POOL_DPS
		var loss := []
		for count in [1, 2]:
			for e in S.enemies:
				e.stun_t = 3.0 # nobody walks in or out while it's measured
			for k in count:
				g.zone({ x = e2.x, y = e2.y, r = 10.0, t = 1.0, dps = dps, color = Game.col(0xff8a3d), src = t, quiet = true })
			e2.hp = e2.max
			var t0 := S.time
			var d0 := t.dmg_total # only what this tower deals (the hero may be hitting it too)
			await get_tree().create_timer(0.5).timeout
			loss.append((t.dmg_total - d0) / maxf(0.01, S.time - t0))
			for z in S.zones.duplicate():
				if z.get("src") == t:
					S.zones.erase(z)
		print("pool damage on one enemy: one pool %.1f/s, two pools %.1f/s" % [loss[0], loss[1]])
		_check(loss[0] > 0 and loss[1] < loss[0] * 1.2, "two of its pools don't stack (%.1f vs %.1f per s)" % [loss[0], loss[1]])
	t.stun_t = 0.0
	# sell: the beam goes with the tower
	await _frames(30)
	g.sell(t)
	await _frames(4)
	_check(not b.lance_beams.has(t), "sold: its beam goes")
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("5_board.png"))
	_done()


func _done() -> void:
	print("FUSION TORCH DONE fails=%d" % fails)
	get_tree().quit(1 if fails else 0)
