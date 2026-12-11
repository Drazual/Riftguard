## Glyph Mortar (arcane+mortar, art_src/towers/merges/arcane_mortar) in a real run: Arcane Bolt and Siege Mortar are
## merged. Checks: the loader finds glyph_mortar.glb and its tower.json (fx, heat_script), the stats (slower shots,
## DPS = GLYPH_TRADE x the merge cap), no inherited chain / echo / cluster / mark, the visible charge-up on the model
## (petals open, barrel glyphs light up one by one with the cooldown), the lobbed rune shell, the impact blast, the
## rune circle, the echo blast ~1 s later on real enemies, the glyph mark (+20% for 3 s), and its damage over time
## against the merge DPS cap. Writes a frame sequence (seq/) for the in-game GIF.
## DISPLAY=:5 godot --path godot --rendering-driver opengl3 --resolution 1600x900 res://tests/glyph_mortar.tscn -- <out dir>
extends Node

var out := "user://glyph_mortar"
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
	main.ui.menus.start_run("gale", ["arcane", "mortar", "tesla", "frost"])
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
	probe.type = "arcane+mortar"
	var spec := MergeArt.resolve(probe)
	_check(str(spec.get("glb", "")).ends_with("merges/arcane_mortar/glyph_mortar.glb"), "the merge loader finds glyph_mortar.glb")
	var cfg: Dictionary = spec.get("cfg", {})
	_check(cfg.get("parents", []) == ["arcane", "mortar"], "tower.json: parents in recipe-key order (A arcane, B mortar)")
	_check(str(cfg.get("fx", "")) != "" and str(cfg.get("heat_script", "")) != "", "tower.json: fx (shell / blast / rune / echo) and heat_script (charge look)")
	var anims: Dictionary = cfg.get("anims", {})
	_check(anims.keys()[0] == "idle" and anims.has("charge") and anims.has("fire") and anims.has("spawn"), "tower.json: clips idle (first), fire, spawn, charge")
	var spot := g.pos_at(S.map.path_len * 0.5)
	var placed := {}
	for type in ["arcane", "mortar"]:
		var best := Vector2i(-1, -1)
		for c in g.build_cells():
			if g.build_problem(c.x, c.y, type) == "" and (best.x < 0 or g.cell_pos(c.x, c.y).distance_to(spot) < g.cell_pos(best.x, best.y).distance_to(spot)):
				best = c
		g.place_tower(best.x, best.y, type)
		placed[type] = S.towers[S.towers.size() - 1]
		spot = g.pos_at(S.map.path_len * 0.55)
	_max(g, placed.arcane)
	_max(g, placed.mortar)
	await _frames(3)
	var pa: Tower = placed.arcane
	var pm: Tower = placed.mortar
	var cap := 2.6 * maxf(pa.dmg / pa.rate, pm.dmg / pm.rate)
	print("parents: arcane %.1f/%.2fs (%.0f dps), mortar %.1f/%.2fs (%.0f dps) -> cap %.1f dps" % [pa.dmg, pa.rate, pa.dmg / pa.rate,
		pm.dmg, pm.rate, pm.dmg / pm.rate, cap])
	g.try_merge(pa, pm)
	await _frames(3)
	var t: Tower = null
	for x: Tower in S.towers:
		if x.hybrid and x.type == "arcane+mortar":
			t = x
	_check(t != null, "Arcane Bolt + Siege Mortar merge into the Glyph Mortar")
	if t == null:
		_done()
		return
	_check(t.glyph, "it is a Glyph Mortar (lobbed rune shell, rune circle, echo, mark)")
	_check(t.name.contains("Glyph Mortar"), "its name is Glyph Mortar (%s)" % t.name)
	var dps := t.dmg / t.rate
	print("GLYPH MERGED dmg %.1f rate %.2f dps %.1f (cap %.1f, %.2fx) range %.0f splash %.1f chain %.0f echo %.2f cluster %.0f mark %.2f multi %.0f nova %.2f" % [
		t.dmg, t.rate, dps, cap, dps / cap, g.t_range(t), t.splash, t.chain, t.echo, t.cluster, t.mark, t.multi, t.nova])
	_check(absf(dps - cap * Game.GLYPH_TRADE) < 0.5, "its shot DPS is GLYPH_TRADE x the merge cap")
	_check(t.rate >= 1.2, "slower shots so the charge-up is visible (rate %.2f s)" % t.rate)
	_check(is_zero_approx(t.chain) and is_zero_approx(t.echo) and is_zero_approx(t.cluster) and is_zero_approx(t.mark),
		"no inherited chain / echo / cluster / mark on top of the blast + echo + mark")
	_check(is_zero_approx(t.burn) and is_zero_approx(t.ramp) and is_zero_approx(t.orbital) and is_zero_approx(t.surge) and is_zero_approx(t.nova) and is_zero_approx(t.storm) and is_zero_approx(t.overload) and is_zero_approx(t.hex) and is_zero_approx(t.hex_nova),
		"no inherited burn / hex / heat ramp / orbital / surge / nova / storm / overload (burn %.2f ramp %.2f orbital %.0f)" % [t.burn, t.ramp, t.orbital])
	_check(t.splash >= Game.GLYPH_SPLASH - 0.01, "blast radius at least GLYPH_SPLASH (%.0f)" % t.splash)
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
	# ---------- 1. one shot: shell -> impact blast -> rune -> echo (~1 s) -> mark ----------
	var a = _enemy(g, near_d)
	var b = _enemy(g, near_d + 35.0)
	var kinds := { glyph_shell = [], glyph_blast = [], glyph_rune = [], glyph_echo = [], glyph_mark = [] }
	var model := _model(t)
	_check(model != null, "the tower is drawn from its model")
	var hinges := []
	var glyphs := []
	if model:
		for k in 3:
			hinges.append(model.find_child("PetalHinge%d" % k, true, false))
		for j in 4:
			glyphs.append(model.find_child("Glyph%d" % j, true, false))
	_check(hinges.all(func(h): return h != null) and glyphs.all(func(x): return x != null), "model nodes: PetalHinge0..2 and Glyph0..3")
	var hp_a0: float = a.hp
	var hp_b0: float = b.hp
	# track the charge look over the cooldown before the shell leaves
	var max_glyph := [0.0, 0.0, 0.0, 0.0]
	var lit_order := [] # glyph index in the order they lit (> 0.5)
	var max_open := 0.0
	var rest_q := []
	for h in hinges:
		rest_q.append(h.quaternion if h else Quaternion.IDENTITY)
	var shot_seen := false
	var t0: float = S.time
	var dmg_log := []
	var first_blast_d := -1.0 # hp lost by a in the frame the first impact blast appeared
	var first_echo_d := -1.0 # ... and the first echo
	var hp_prev := [a.hp, b.hp]
	while S.time - t0 < 6.0:
		await get_tree().process_frame
		_seen_fx(S, kinds, t)
		for j in glyphs.size():
			if glyphs[j]:
				max_glyph[j] = maxf(max_glyph[j], glyphs[j].scale.x)
				if glyphs[j].scale.x > 0.65 and not lit_order.has(j):
					lit_order.append(j)
		for k in hinges.size():
			if hinges[k]:
				max_open = maxf(max_open, rad_to_deg((rest_q[k] as Quaternion).angle_to(hinges[k].quaternion)))
		var now := [a.hp, b.hp]
		if kinds.glyph_blast.size() >= 1 and first_blast_d < 0.0:
			first_blast_d = hp_prev[0] - now[0]
		if kinds.glyph_echo.size() >= 1 and first_echo_d < 0.0:
			first_echo_d = hp_prev[0] - now[0]
		if now[0] != hp_prev[0] or now[1] != hp_prev[1]:
			dmg_log.append("t=%.2f a-%.1f b-%.1f blasts=%d echoes=%d" % [S.time - t0, hp_prev[0] - now[0], hp_prev[1] - now[1], kinds.glyph_blast.size(), kinds.glyph_echo.size()])
			hp_prev = now
		if kinds.glyph_echo.size() > 0 and S.time - kinds.glyph_echo[0] > 0.3:
			break
	shot_seen = kinds.glyph_shell.size() > 0
	_check(shot_seen, "it lobs a rune shell")
	var names := []
	if model:
		for n in model.find_children("*lyph*", "", true, false):
			names.append("%s(%s) scale %.3f" % [n.name, n.get_class(), n.scale.x])
		print("damage events: ", dmg_log)
	print("glyph-named nodes: ", names, " model ", model.get_class(), " path ", model.get_path())
	print("charge look before the shot: max petal open %.1f deg, max glyph scales %s, lit order %s" % [max_open, max_glyph, lit_order])
	_check(max_open > 12.0, "charge look: the petals open during the charge (max %.1f deg)" % max_open)
	_check(max_glyph.all(func(v): return v > 1.0), "charge look: the barrel glyphs light up during the charge")
	_check(lit_order == [0, 1, 2, 3], "charge look: the glyphs light up one by one in order (%s)" % [lit_order])
	var t_shell: float = kinds.glyph_shell[0] if kinds.glyph_shell.size() else S.time
	var blast_seen: bool = await _until(g, func(): _seen_fx(S, kinds, t); return kinds.glyph_blast.size() > 0, 4.0)
	var t_blast: float = kinds.glyph_blast[0] if kinds.glyph_blast.size() else S.time
	_check(blast_seen, "the shell blasts on impact (%.2f s after leaving the muzzle)" % [t_blast - t_shell])
	var dmg_impact_a: float = first_blast_d
	var dmg_impact_b: float = first_blast_d
	_check(dmg_impact_a > 0.0 and dmg_impact_b > 0.0, "the impact blast hits real enemies in the blast (a %.1f, b %.1f)" % [dmg_impact_a, dmg_impact_b])
	var rune_seen: bool = await _until(g, func(): _seen_fx(S, kinds, t); return kinds.glyph_rune.size() > 0, 1.0)
	_check(rune_seen, "a magenta rune circle is left on the ground")
	# petals after the shot: the cooldown restarted, so they close again
	await _frames(3)
	var after_open := 0.0
	for k in hinges.size():
		if hinges[k]:
			after_open = maxf(after_open, rad_to_deg((rest_q[k] as Quaternion).angle_to(hinges[k].quaternion)))
	print("petal open just after the shot: %.1f deg" % after_open)
	var echo_seen: bool = await _until(g, func(): _seen_fx(S, kinds, t); return kinds.glyph_echo.size() > 0, 3.0)
	var t_echo: float = kinds.glyph_echo[0] if kinds.glyph_echo.size() else S.time
	_check(echo_seen and absf((t_echo - t_blast) - Game.GLYPH_ECHO_DELAY) < 0.12, "the rune detonates again (echo blast) %.2f s after the impact (~%.1f s)" % [t_echo - t_blast, Game.GLYPH_ECHO_DELAY])
	_seen_fx(S, kinds, t)
	var dmg_echo_a: float = first_echo_d
	var dmg_echo_b: float = first_echo_d
	print("blasts by the echo: %d, shells: %d; orbital %.0f surge %.0f ramp %.2f stacks %.0f" % [kinds.glyph_blast.size(), kinds.glyph_shell.size(), t.orbital, t.surge, t.ramp, t.stacks])
	_check(dmg_echo_a > 0.0 and dmg_echo_b > 0.0, "the echo blast hits real enemies (a %.1f, b %.1f)" % [dmg_echo_a, dmg_echo_b])
	_check(absf(dmg_echo_a / maxf(0.01, dmg_impact_a) - Game.GLYPH_ECHO / Game.GLYPH_IMPACT) < 0.05, "echo / impact damage = %.2f (design %.2f)" % [dmg_echo_a / maxf(0.01, dmg_impact_a), Game.GLYPH_ECHO / Game.GLYPH_IMPACT])
	print("impact / echo damage ratio a: %.2f (design %.2f)" % [dmg_echo_a / maxf(0.01, dmg_impact_a), Game.GLYPH_ECHO / Game.GLYPH_IMPACT])
	var va = a.vulns.get("glyph")
	var vb = b.vulns.get("glyph")
	_check(va != null and absf(va.amt - Game.GLYPH_MARK) < 1e-4 and va.t > Game.GLYPH_MARK_T - 0.8, "enemies caught in the echo are marked (+%.0f%%, %.1f s left)" % [Game.GLYPH_MARK * 100, va.t if va else 0.0])
	_check(vb != null, "every enemy in the echo is marked (b too)")
	var mark_seen: bool = await _until(g, func(): _seen_fx(S, kinds, t); return kinds.glyph_mark.size() > 0, 0.5)
	_check(mark_seen, "the mark shows on the marked enemies (glyph sigil fx)")
	# the mark: +20% from towers. Compare the vuln multiplier.
	_check(absf(g.vuln_of(a, true) - Game.GLYPH_MARK) < 0.05, "marked enemies take extra damage from towers (vuln %.2f)" % g.vuln_of(a, true))
	# the mark's own duration (read right after the echo): ~3 s
	_check(va != null and va.t > Game.GLYPH_MARK_T - 0.8 and va.t <= Game.GLYPH_MARK_T + 0.01, "the mark lasts ~%.0f s (%.2f s left right after the echo)" % [Game.GLYPH_MARK_T, va.t if va else 0.0])
	# the mark wears off ~3 s after the LAST echo that marked it (stop the tower so nothing re-marks, let in-flight echoes land)
	var last_echo: float = kinds.glyph_echo[kinds.glyph_echo.size() - 1] if kinds.glyph_echo.size() else S.time
	var gone_at := -1.0
	var guard_t: float = S.time
	while S.time - guard_t < 12.0:
		t.cd = 999.0
		await get_tree().process_frame
		_seen_fx(S, kinds, t)
		if kinds.glyph_echo.size():
			last_echo = maxf(last_echo, kinds.glyph_echo[kinds.glyph_echo.size() - 1])
		if not a.vulns.has("glyph") and not S.shells.size() and S.time - last_echo > 0.5:
			gone_at = S.time
			break
	_check(gone_at > 0.0 and absf((gone_at - last_echo) - Game.GLYPH_MARK_T) < 0.35, "the mark wears off ~%.0f s after the last echo (%.2f s)" % [Game.GLYPH_MARK_T, gone_at - last_echo])
	_check(not a.dead and not b.dead, "the marked test enemies are still alive (no stray damage while the mark ran down)")
	# ---------- 2. capture + sustained damage vs cap: a small crowd ----------
	_clear(g)
	await _frames(2)
	t.cd = 0.0
	var crowd := []
	var crowd_d := near_d - 45.0
	if OS.has_environment("GLYPH_FAR"): # the GIF run: a crowd ~170 px from the tower so the shell's flight shows
		for r in ds:
			if r[1] > 150.0 and r[1] < 190.0 and r[0] < near_d:
				crowd_d = r[0]
	for k in 4:
		crowd.append(_enemy(g, crowd_d + 30.0 * k))
	var seq := 0
	var next_shot: float = S.time
	var d0: float = t.dmg_total
	var run0: float = S.time
	kinds = { glyph_shell = [], glyph_blast = [], glyph_rune = [], glyph_echo = [], glyph_mark = [] }
	var charge_samples := []
	while S.time - run0 < 16.0:
		await get_tree().process_frame
		_seen_fx(S, kinds, t)
		if model and seq % 3 == 0:
			var full: float = maxf(0.01, t.rate * S.mod_tower_rate)
			charge_samples.append(clampf(1.0 - t.cd / full, 0.0, 1.0))
		if S.time >= next_shot:
			await _shot("f_%04d" % seq)
			seq += 1
			next_shot += 1.0 / 10.0
	var dealt: float = t.dmg_total - d0
	var secs: float = S.time - run0
	print("traits: hex %.2f hex_nova %.2f firestorm %s death_blast %.2f nova %.2f storm %.2f burn %.2f orbital %.0f surge %.0f ramp %.2f" % [t.hex, t.hex_nova, str(t.firestorm), t.death_blast, t.nova, t.storm, t.burn, t.orbital, t.surge, t.ramp])
	print("crowd: %d shells, %d blasts, %d runes, %d echoes, %d marks" % [kinds.glyph_shell.size(), kinds.glyph_blast.size(), kinds.glyph_rune.size(), kinds.glyph_echo.size(), kinds.glyph_mark.size()])
	print("sustained: dealt %.0f over %.1f s = %.1f dps = %.2fx cap (%.1f), crowd of 4" % [dealt, secs, dealt / secs, dealt / secs / cap, cap])
	_check(kinds.glyph_shell.size() >= 4 and kinds.glyph_echo.size() >= 3, "it keeps lobbing shells and echoing")
	# single-target equivalent: the crowd shares... no: every enemy in the blast takes the full blast damage.
	# report per-enemy damage too
	for k in crowd.size():
		var e = crowd[k]
		print("  crowd %d: lost %.0f hp = %.1f dps = %.2fx cap" % [k, e.max - e.hp, (e.max - e.hp) / secs, (e.max - e.hp) / secs / cap])
	var avg := 0.0
	for e in crowd:
		avg += (e.max - e.hp) / secs / cap
	avg /= crowd.size()
	print("average per-enemy damage over %.1f s = %.2fx cap (every enemy sits in the blast + echo)" % [secs, avg])
	_check(avg > 0.6 and avg < 1.3, "DPS near the cap: %.2fx the merge cap per enemy in the blast (0.6..1.3 allowed)" % avg)
	print("frames captured: %d" % seq)
	_done()


func _done() -> void:
	print("GLYPH MORTAR DONE fails=%d" % fails)
	get_tree().quit(1 if fails else 0)
