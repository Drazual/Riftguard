## The words the panels and tooltips show: what a tower does, "current -> new" previews, ability texts.
class_name UiText
extends RefCounted

const ROLE_LEVEL := {
	offensive = "+2% damage, +1% range, +1.5% attack speed",
	defensive = "+3% max HP, +2 armor, +0.2% of max HP as regen per second",
	support = "+1% range and aura reach, +1% XP gain",
	special = "+4% spell damage, +3 max mana, +0.15 mana per second",
}
const CATEGORIES := [["offensive", "Offensive"], ["defensive", "Defensive"], ["support", "Support"], ["special", "Special"]]


static func pct(v: float) -> String:
	return str(int(round(v * 100))) + "%"


static func f0(v: float) -> String:
	return str(int(round(v)))


static func f1(v: float) -> String:
	return "%.1f" % v


static func f2(v: float) -> String:
	return "%.2f" % v


static func block_text(n: int) -> String:
	return "All" if n >= Game.ALL_BLOCK else str(n)


static func main_effect(k: String) -> String:
	return "slow strength" if k == "frost" else ("damage buff" if k == "beacon" else ("hero buffs" if k == "shrine" else "damage"))


# ---------- what a tower does ----------
static func traits(g: Game, t: Tower) -> Array:
	var S := g.S
	var who: String = { first = "closest to your base", last = "nearest the entrance", strong = "with the most HP", close = "nearest this tower" }.get(t.aim, "closest to your base")
	var out := ["Shoots the enemy " + who + (", plus %d more at once." % int(t.multi) if t.multi else ".")]
	if t.splash: out.append("Explodes on hit, damaging all enemies within %s." % f0(t.splash))
	if t.slow: out.append("Slows enemies by %d%% for %ss." % [int(round(minf(0.85, t.slow + S.mod_slow) * 100)), f1(t.slow_dur if t.slow_dur else 1.6)])
	if t.chain:
		var keep: bool = (S.sig.get("tesla", false) and t.base_types().has("tesla")) or t.chain_keep
		var jd := (1.0 + t.conduct_bonus) if keep else (t.chain_mul if t.chain_mul else 0.7)
		out.append("Lightning jumps to %d more enemies at %s damage%s." % [int(t.chain), pct(jd), "" if keep or t.base_types().has("tesla") else ", less each jump"])
	if t.burn: out.append("Burns enemies for %s of hit damage over 2s (stacks up to %d times)." % [pct(t.burn), Game.BURN_STACKS])
	if t.ramp and not t.beam: out.append("Gains +%s damage per hit in a row on the same enemy (5 stacks)." % pct(t.ramp))
	if t.surge: out.append("Every %dth shot deals triple damage." % int(t.surge))
	if t.brittle: out.append("Hit enemies take +%s damage from everything." % pct(t.brittle))
	if t.shred: out.append("Hits cut %s of enemy armor." % pct(t.shred))
	if t.mark: out.append("Marks enemies to take +%s damage for 2s%s." % [pct(t.mark), (", spreading to enemies within %s" % f0(t.mark_spread)) if t.mark_spread else ""])
	if t.static_amp: out.append("Enemies hit by its lightning take +%s damage from everything for 2s." % pct(t.static_amp))
	if t.phase_lock: out.append("At full heat its target takes +%s damage from all towers for 1s." % pct(t.phase_lock))
	if t.boss_bonus: out.append("Deals +%s damage to bosses." % pct(t.boss_bonus))
	if t.disc_boss_bonus or t.disc_heavy: out.append("Discs deal +%s damage to bosses." % pct(t.disc_boss_bonus + (0.5 if t.disc_heavy else 0.0)))
	if t.disc_grow: out.append("Each enemy a disc cuts makes it %s stronger (up to +40%%)." % pct(t.disc_grow))
	if t.spread_slows: out.append("Shoots enemies that aren't slowed yet first.")
	if t.cluster: out.append("Throws %d bomblets per shot for %s damage." % [int(t.cluster), pct(t.cluster_pct)])
	if t.orbital: out.append("Every %dth shot is a huge triple-damage blast." % int(t.orbital))
	if t.freeze: out.append("Every %dth shot freezes enemies for 1.2s (bosses 0.4s)." % int(t.freeze))
	if t.zero: out.append("Constantly slows every enemy in range by %s (unslowable enemies %s)." % [pct(t.zero), pct(t.zero * 0.5)])
	if t.beam: out.append("Beam heat: +%s damage per tick on the same target, up to %d ticks (+%s).%s%s%s" % [pct(t.ramp), int(t.ramp_max), pct(t.ramp * t.ramp_max),
		(" Heats up %s faster." % pct(t.heat_gain)) if t.heat_gain else "", " +50% damage at full heat." if t.melt else "",
		(" Keeps %s of its heat when switching." % pct(t.retain_pct)) if t.retain else ""])
	if t.lance and t.spark_n: out.append("Arcane sparks: each tick, %d nearby enemies (one more at half heat%s) take %s of its damage." % [int(t.spark_n),
		(", +%d from Prism Split" % int(round(t.prism))) if t.prism else "", pct(t.spark_pct)])
	if t.rime: out.append("Volleys of %d ice shards, %s of the shot each. 5 rime freezes an enemy for 0.6s, then it shatters for %s and splinters into 3 nearby enemies." % [1 + int(t.multi), pct(g.rime_share(1 + int(t.multi))), pct(1.2)])
	if t.cryo: out.append("Each burst leaves a frozen patch for 1.6s that slows by %s and deals %s of the shot per second, then shatters for %s." % [pct(t.slow), pct(0.2), pct(0.25)])
	if t.glyph: out.append("Charges up (the petals open, rune glyphs light up the barrel one by one), then lobs a rune shell that blasts for %s of the shot within %s px and leaves a magenta rune circle. %.0f s later the rune detonates again (echo blast, %s of the shot), and enemies caught in the echo are marked: +%s damage from all towers for %.0f s." % [
		pct(Game.GLYPH_IMPACT), f0(maxf(t.splash, Game.GLYPH_SPLASH)), Game.GLYPH_ECHO_DELAY, pct(Game.GLYPH_ECHO), pct(Game.GLYPH_MARK), Game.GLYPH_MARK_T])
	if t.stormsaw: out.append("Charges for a while (the disc spins up, arcs from the post tips crawl onto the blade until it glows), then flings the saw: it cuts the target for %s of the shot, takes a short zap for %s, then ricochets to the nearest enemy it has not cut within %s px, up to %d times, before flying back to its mount. One cut per enemy per throw." % [
		pct(Game.SAW_CUT), pct(Game.SAW_ZAP), f0(Game.SAW_REACH), Game.SAW_BOUNCES])
	if t.ripper: out.append("Charges for a while (a ring of frost crystals grows along the saw's teeth), then throws the frozen saw in a straight line toward the target, out to full range: it cuts every enemy on the line for %s of the shot, then flies back along the same line and cuts them all again for %s (each cut chills: +10%% from towers, so about half a shot per pass). Every cut slows by %s for %.1fs and leaves a frost trail." % [
		pct(Game.RIPPER_OUT), pct(Game.RIPPER_BACK), pct(t.slow), t.slow_dur])
	if t.cutter: out.append("Charges a saw of laser light between its yoke's arms (it grows and spins up), then launches it: a big light saw that homes in on the target and cuts it every %.2fs for %s of the shot. Every consecutive cut on the same enemy hits harder (up to %s) and grows the saw (up to +%s); a new enemy starts over. A saw lasts up to %.0fs on its first target; once that target dies it seeks the nearest enemy and lasts %.0fs more. Up to %d saws out at once (%d from level %d); each keeps its own ramp." % [
		Game.CUTTER_TICK, pct(g.cutter_base(t, 1.0)), pct(g.cutter_base(t, 1.0) * Game.CUTTER_RAMP_MAX), pct(Game.CUTTER_GROW), Game.CUTTER_FIRST_LIFE, Game.CUTTER_AFTER_LIFE, g.cutter_max(t), Game.CUTTER_MAX_UP, Game.CUTTER_UP_LVL])
	if t.ava: out.append("Grows an ice boulder and lobs it high; it shatters for a heavy %s slow, and a snow wave rolls %d px back up the path, pushing enemies back up to %d px (bosses barely) and slowing them." % [pct(g.AVA_SLOW), int(round(g.AVA_WAVE_LEN * (1 + t.ava_roll))), int(round(g.AVA_PUSH * (1 + 0.8 * t.ava_roll)))])
	if t.torch: out.append("Every %dth tick pops a blast for %s of it within %s. At full heat it fires an overheat flare (%s of the tick within %s) that leaves burning plasma for %.1fs, then the heat resets." % [
		Game.TORCH_POP_EVERY, pct(Game.TORCH_POP_PCT), f0(t.torch_r), pct(Game.TORCH_FLARE_MUL), f0(t.torch_r * Game.TORCH_FLARE_R), Game.TORCH_POOL_T])
	if t.cryo_lance: out.append("Holds a freezing beam on one enemy: its chill builds a tick at a time (%d ticks to full) and slows it from %s up to %s. At full chill the enemy freezes solid for %.1fs (bosses %.1fs) and takes %s more damage from all towers while frozen, then the beam jumps to the next enemy. Enemies that can't be slowed or stunned can't be frozen." % [
		int(t.ramp_max), pct(Game.CRYO_SLOW_MIN), pct(Game.CRYO_SLOW_MAX), Game.CRYO_FREEZE, Game.CRYO_FREEZE * Game.CRYO_BOSS, pct(Game.CRYO_BONUS)])
	if t.arc_lance: out.append("Holds a crackling electric beam on one enemy and builds static on it (%d points to full); the longer it stays locked on, the faster the static fills (+%d%% a second, up to %sx). When it fills, a lightning bolt bursts from the target for %sx the tick and branches to up to %d nearby enemies (up to %d with branch upgrades) within %s for %sx the tick each, then the static resets and the beam keeps hitting." % [
		int(t.ramp_max), int(round(Game.ARC_LOCK_GAIN * 100)), str(Game.ARC_LOCK_MAX), str(Game.ARC_DISCHARGE), mini(Game.ARC_BRANCH_MAX, Game.ARC_BRANCHES + t.arc_extra), Game.ARC_BRANCH_MAX, f0(Game.ARC_BRANCH_R), str(Game.ARC_BRANCH_PCT)])
	if t.solar: out.append("Charges for %.1f s, then a wide sun beam strikes down on a target area (%s px radius) and hits every enemy in it every %.2f s for %s of its DPS. The zone drifts slowly (%s px/s) after its target. A strike lasts at least %.0f s; after that it keeps going while the tower's priority target stays the same, and ends (recharge, new area) when that target changes or the zone empties. Massive range." % [
		Game.SOLAR_CHARGE, f0(Game.SOLAR_ZONE_R), Game.SOLAR_TICK, pct(Game.SOLAR_TICK_DMG), f0(Game.SOLAR_TRACK), Game.SOLAR_MIN])
	if t.thunder: out.append("Its coils charge a ball of lightning, then fires it very fast into a big lightning blast (charges longer than other merges).")
	if t.radial_chain and t.chain: out.append("Each blast throws lightning out to the %d nearest enemies it missed, for %s of the shot." % [int(t.chain), pct(t.chain_mul)])
	if t.lob: out.append("Lobs shells up to %s away; they land a moment later.%s%s%s" % [f0(g.t_range(t)), (" A second shell follows for %s." % pct(t.salvo)) if t.salvo else "",
		" Leaves burning ground." if t.firestorm else "", " Every 3rd shell stuns." if t.quake_stun else ""])
	if t.hypo: out.append("Hits add chill stacks; at %d stacks the enemy freezes for 0.8s (bosses 0.3s)%s" % [int(t.hypo), " and the freeze bursts to enemies within 70." if t.cold_snap else "."])
	if t.stun: out.append("Lightning jumps have a %s chance to stun for 0.5s (bosses 0.2s)." % pct(t.stun))
	if t.prism: out.append("Hits split to %s nearby enemies for 40%% damage." % f0(t.prism))
	if t.execute: out.append("Finishes non-boss enemies below %s HP." % pct(t.execute))
	if t.nova: out.append("Every 6th shot blasts everything in range for %s damage." % pct(t.nova))
	if t.echo: out.append("Shots echo for %s damage." % pct(t.echo))
	if t.death_blast: out.append("Kills explode for %s of max HP." % pct(t.death_blast))
	if t.gravity: out.append("Every 5th shot drags enemies %s back." % f0(t.gravity))
	if t.time_lock: out.append("Every 8th shot stuns everything in range for %ss." % f2(t.time_lock))
	if t.shatter: out.append("Stunned enemies take +%s damage from it." % pct(t.shatter))
	if t.frostfire: out.append("Slowed enemies burn for %s of each hit over 2s (stacks up to %d times)." % [pct(t.frostfire), Game.BURN_STACKS])
	if t.storm: out.append("Every 4th shot calls lightning on %s enemies." % f0(t.storm))
	if t.chain_blast: out.append("Lightning jumps explode for %s damage." % pct(t.chain_blast))
	if t.overload: out.append("Every 10th shot deals +%s damage and stuns." % pct(t.overload))
	if t.pierce: out.append("Shots pierce %s enemies behind the target." % f0(t.pierce))
	if t.sunder: out.append("Ignores %s armor." % pct(t.sunder))
	if t.loot: out.append("Kills drop +%s gold." % f0(t.loot))
	if t.leech: out.append("Kills heal your hero %s HP." % f0(t.leech))
	if t.tempo: out.append("Each shot speeds up the next by %s (5 stacks)." % pct(t.tempo))
	if t.hex: out.append("Brands enemies: every second they pulse %s of all damage they took to themselves and enemies within 60." % pct(t.hex))
	if t.hex_nova: out.append("Branded enemies explode on death for %s of the damage they took." % pct(t.hex_nova))
	if t.buff:
		var bf: Dictionary = t.buff
		out.append("Beacon buff: +%s damage%s%s%s." % [pct(bf.dmg), (", +%s fire rate" % pct(bf.rate)) if bf.rate else "", (", +%s range" % pct(bf.range)) if bf.range else "",
			(", ignores %s armor" % pct(bf.sunder)) if bf.sunder else ""])
	return out


static func support_traits(g: Game, t: Tower) -> Array:
	var out := ["Buffs every tower within %s. Buffed towers deal +%s damage." % [f0(g.t_range(t)), pct(t.b_dmg)]]
	if t.b_rate: out.append("Buffed towers fire %s faster." % pct(t.b_rate))
	if t.b_range: out.append("Buffed towers get +%s range." % pct(t.b_range))
	if t.b_sunder: out.append("Buffed towers ignore %s armor." % pct(t.b_sunder))
	if t.b_gold: out.append("Kills by buffed towers give +%s gold." % pct(t.b_gold))
	if t.b_overdrive: out.append("Overdrive: buffed towers crit 10% of the time for triple damage.")
	if t.b_tempo: out.append("Tempo Link: every 10s, buffed towers fire twice as fast for 3s.")
	if t.b_light: out.append("Lighthouse: buffed towers hit enemies within twice their range.")
	if t.b_break: out.append("Armor Break: hits from buffed towers strip 15% armor for 3s (up to 45%).")
	if t.b_rush: out.append("Gold Rush: kills by buffed towers can drop 25 gold coins (they fly to you after 3s).")
	if g.S:
		var n := 0
		for x in g.S.towers:
			if x.buff and (x.buff.get("from", []) as Array).has(t):
				n += 1
		out.append("Buffing %d tower(s)." % n)
	return out


static func anvil_traits(g: Game, t: Tower) -> Array:
	var out := ["Slams every %ss, hitting every enemy within %s. Moving enemies take 30%%." % [f1(t.rate * g.S.mod_tower_rate), f0(g.t_range(t))],
		"Stopped enemies (blocked, stunned, frozen) take +%s more per second stopped, up to +%s." % [pct(t.press), pct(t.press_cap)]]
	if t.pin: out.append("Holds stopped enemies in place %ss longer (not again for 2s after a pin ends)." % f1(t.pin))
	if t.guard: out.append("Your hero takes %s less damage from enemies it blocks in range." % pct(t.guard))
	if t.crush_exec: out.append("Crushes stopped enemies below %s HP." % pct(t.crush_exec))
	if t.shackle: out.append("Every 4th slam roots everything in range for 1s.")
	if t.after: out.append("Each slam has a 50% aftershock.")
	if t.tide: out.append("Pressure fades over 3s instead of resetting; enemies slammed at full pressure take +15% damage for 1.5s.")
	if t.pact: out.append("Slams 50% faster while any enemy in range is stopped.")
	if t.buff: out.append("Beacon buff: +%s damage." % pct(t.buff.dmg))
	return out


static func tower_traits(g: Game, t: Tower) -> Array:
	var out: Array = shrine_traits(g, t) if t.hero_buff else (support_traits(g, t) if t.support else (anvil_traits(g, t) if t.type == "anvil" else traits(g, t)))
	if t.curse_t > 0 and t.hero_buff:
		out.push_front("Cursed by a boss: its hero buffs are %s weaker for %ss." % [pct(maxf(t.curse_dmg, maxf(t.curse_rate, t.curse_range))), f1(t.curse_t)])
	elif t.curse_t > 0:
		var what := "deals %s less damage" % pct(t.curse_dmg) if t.curse_dmg else ("attacks %s slower" % pct(t.curse_rate) if t.curse_rate else "has %s less range" % pct(t.curse_range))
		out.push_front("Cursed by a boss: %s for %ss." % [what, f1(t.curse_t)])
	return out


## Hero Shrine: what it gives the hero right now.
static func shrine_traits(_g: Game, t: Tower) -> Array:
	var out := ["Buffs your hero anywhere on the map: +%s damage, %s less damage taken." % [pct(t.hb_dmg), pct(t.hb_armor)]]
	if t.hb_rate: out.append("Your hero attacks %s faster." % pct(t.hb_rate))
	if t.hb_cdr: out.append("Your hero’s ability recharges %s faster." % pct(t.hb_cdr))
	if t.hb_regen: out.append("Your hero heals %s of max HP per second." % pct(t.hb_regen))
	if t.hb_range: out.append("Your hero’s attacks reach %s farther." % pct(t.hb_range))
	if t.hb_crit: out.append("Your hero gets +%s crit chance." % pct(t.hb_crit))
	if t.hb_boss: out.append("Your hero deals +%s damage to bosses." % pct(t.hb_boss))
	if t.hb_aura: out.append("Your hero’s tower aura is %s stronger." % pct(t.hb_aura))
	if t.hb_spell: out.append("Your spells deal +%s damage." % pct(t.hb_spell))
	if t.hb_mana: out.append("Your mana refills %s faster." % pct(t.hb_mana))
	if t.hb_knock: out.append("Knockback is %s stronger." % pct(t.hb_knock))
	if t.hb_block: out.append("In Bruiser Form, Gale holds %d more enemies." % int(t.hb_block))
	if t.hb_shield: out.append("Every 12s of a wave, your hero gets a shield worth %s of max HP." % pct(t.hb_shield))
	if t.hb_bruiser: out.append("Bruiser Form: Gale hits far harder but holds 6 enemies instead of all.")
	if t.hb_refund: out.append("Second Wind: each kill by your hero's ability gives back %ss of its cooldown (up to 3s a cast)." % f1(t.hb_refund))
	if t.hb_flurry: out.append("Flurry: every 5th attack by your hero hits twice.")
	if t.hb_pierce: out.append("Hawkeye: your hero's crits also hit the next enemy behind the target.")
	if t.stun_t > 0: out.append("Stunned: no hero buffs until it recovers.")
	return out


static func bullets(lines: Array, col := Kit.MUTED) -> String:
	var out := ""
	for l in lines:
		out += Kit.c("• ", Kit.LINE.lightened(0.3)) + Kit.c(l, col) + "\n"
	return out.strip_edges()


static func dmg_with_buff(g: Game, t: Tower) -> String:
	var d := t.dmg * g.S.mod_tower_dmg
	if t.buff:
		return "%s → %s %s" % [f0(d), f0(d * (1 + t.buff.dmg)), Kit.c("(Beacon)", Kit.MUTED)]
	return f0(d)


static func build_tip(g: Game, k: String) -> String:
	var d: TowerData = DB.towers[k]
	var t := g.new_tower(k, 0, 0)
	var s := Kit.b(d.name) + "  " + Kit.c("%d gold" % g.tower_cost(k), Kit.GOLD) + "\n" + Kit.c(DB.tx("tower:" + k, d.info), Kit.MUTED) + "\n"
	if d.hero_buff:
		s += Kit.c("Hero +%s damage · %s less damage taken · works anywhere on the map" % [pct(t.hb_dmg), pct(t.hb_armor)], Kit.TEXT) + "\n"
	else:
		s += Kit.c(("Buff +" + pct(t.b_dmg)) if d.support else ("Damage %s · %s shots/s" % [f0(t.dmg), f2(1 / d.rate)]), Kit.TEXT) + Kit.c(" · Range %s" % f0(d.range), Kit.TEXT) + "\n"
	if not DB.is_simple() and not d.hero_buff:
		var tr := tower_traits(g, t) if (d.support or k == "anvil") else traits(g, t).slice(1)
		if tr.size():
			s += bullets(tr) + "\n"
	s += Kit.c("Buying one raises its price 50% and every other tower's 15%.", Kit.MUTED) + "\n"
	if g.S.sig.get(k, false):
		s += Kit.c("Signature: %s. %s" % [d.signature_name, DB.tx("sig:" + k, d.signature_desc)], Kit.PINK) + "\n"
	var names := []
	for p in g.tower_paths(k):
		names.append(Kit.c("■", PathColors.of_path(p)) + " " + p.name)
	s += Kit.c("Paths: %s. Pick up to %d of them as it levels to %d." % [", ".join(names), DB.rules.path_limit, DB.rules.max_level], Kit.MUTED)
	return s


static func tower_tip(g: Game, t: Tower) -> String:
	var S := g.S
	var ups := []
	var opts := g.tower_options(t)
	for id in t.order:
		for u in opts:
			if u.id == id:
				ups.append("%s %s %d/%d" % [Kit.c("■", PathColors.for_path(t, id)), u.name, t.ups_of(id), g.path_max()])
	var kind := " · Super" if t.is_super else (" · Hybrid" if t.hybrid else "")
	var s := Kit.b(g.tower_name(t)) + "  " + Kit.c("Lv %d/%d%s" % [t.lvl, DB.rules.max_level, kind], Kit.GOLD) + "\n"
	if t == S.drained:
		s += Kit.c("Drained: half damage this wave.", Kit.DANGER) + "\n"
	s += Kit.c(g.tower_blurb(t), Kit.MUTED) + "\n"
	s += Kit.c("Damage dealt: %d total, %d this wave · Kills: %d · Takedowns: %d" % [int(round(t.dmg_total)), int(round(t.dmg_wave)), t.kills, t.takedowns], Kit.MUTED) + "\n"
	s += (("Buff +" + pct(t.b_dmg)) if t.support else ("Damage %s · %s shots/s" % [dmg_with_buff(g, t), f2(1 / (t.rate * S.mod_tower_rate))])) + " · Range " + f0(g.t_range(t))
	if not DB.is_simple():
		s += "\n" + bullets(tower_traits(g, t))
	if ups.size():
		s += "\n" + Kit.c("Paths: " + ", ".join(ups), Kit.MUTED)
	return s


# ---------- "current -> new" previews ----------
static func fmt(v: float, k: String) -> String:
	match k:
		"p": return str(int(round(v * 100))) + "%"
		"s": return "%.1fs" % v
		"r": return "%.2f/s" % v
		"x": return "%.1f×" % v
	if absf(v) >= 10 or absf(v - round(v)) < 0.05:
		return str(int(round(v)))
	return "%.1f" % v


static func hero_stats(g: Game, h: Hero) -> Array:
	if g:
		g.sync_aura(h)
	var a := h.ab
	var an := a.name if a else ""
	return [
		["Damage", h.dmg, "n"], ["Attacks", 1 / h.rate, "r"], ["Max HP", h.max_hp, "n"], ["Armor", h.armor, "n"], ["Damage blocked by armor", h.armor_cut(), "p"], ["Regen/s", h.regen, "n"],
		["Crit chance", h.crit, "p"], ["Crit damage", h.crit_dmg, "p"], ["Bounces", h.bounce, "n"], ["Bounce damage kept", h.bounce_keep, "p"], ["Range", minf(9999, h.range), "n"],
		["Move speed", h.speed, "n"], ["Blocks", mini(h.block, Game.ALL_BLOCK - 1), "n"], ["Respawn", h.respawn, "s"], ["Build range", h.build_range, "n"],
		["Tower aura", h.aura, "p"], ["Aura reach", h.aura_range, "n"], ["Aura slow", h.aura_slow, "p"], ["Heal per kill", h.siphon, "n"],
		["Hero kill gold", h.bounty, "n"], ["Kill gold (all)", h.tithe, "n"], ["Thorns/s", h.thorns_dps(), "n"],
		["Momentum per kill", h.momentum, "p"], ["Free level-ups near you", h.rapid, "n"], ["Spotter", h.spotter, "p"], ["Boss damage", h.headhunter, "p"],
		["Interest", h.interest, "p"], ["XP gain", h.xp_gain, "p"], ["Brace time", h.brace, "s"], ["Extra hits", h.pierce, "n"], ["Tower range", h.tower_range, "p"],
		["Tower build cost", h.cost_mul, "p"], ["Level-up cost", h.lvl_mul, "p"], ["Merge cost", h.merge_mul, "p"], ["Boss stun reduction", minf(0.8, h.grounded), "p"],
		["Execute below", h.execute, "p"], ["Armor penetration", h.armor_pen, "n"], ["Enemy armor ignored", h.pen_cut(), "p"], ["Max mana", h.max_mana, "n"], ["Mana/s", h.mana_regen, "n"], ["Spell damage", h.spell, "p"], ["Spell size", h.spell_r, "p"],
		["Spell cost", h.spell_cost, "p"],
		[an + " damage", a.dmg if a else 0.0, "n"], [an + " cooldown", a.cd if a else 0.0, "s"], [an + " radius", a.r if a else 0.0, "n"],
		[an + " stun", a.stun if a else 0.0, "s"], [an + " duration", a.dur if a else 0.0, "s"], [an + " speed-up", a.power if a else 0.0, "p"], [an + " damage", a.mult if a else 0.0, "x"],
	]


static func run_stats(g: Game) -> Array:
	var S := g.S
	return [
		["All tower damage", S.mod_tower_dmg, "p"], ["All tower fire rate", 1 / S.mod_tower_rate, "p"], ["Kill gold", S.mod_gold, "p"],
		["Base HP", S.lives, "n"], ["Gold", S.gold, "n"], ["Paths per tower", g.path_limit(), "n"], ["Free tower upgrades", S.free_levels, "n"],
		["Tower boss damage", S.mod_boss_dmg, "p"], ["Hero upgrades to pick", S.pending_levels, "n"], ["Hit slow", S.mod_all_slow, "p"], ["Hit burn", S.mod_all_burn, "p"],
		["Enemy HP", S.mod_enemy_hp, "p"], ["Enemy speed", S.mod_enemy_speed, "p"],
	]


static func tower_stats(g: Game, t: Tower) -> Array:
	var S := g.S
	return [
		["Damage", 0.0 if t.support else t.dmg * S.mod_tower_dmg, "n"], ["Shots", 0.0 if t.support else 1 / (t.rate * S.mod_tower_rate), "r"], ["Range", t.range * (1 + S.hero.tower_range), "n"],
		["Blast radius", t.splash, "n"], ["Slow", t.slow, "p"], ["Slow time", t.slow_dur, "s"], ["Jumps", t.chain, "n"], ["Jump power", t.chain_mul, "p"],
		["Jump reach", t.chain_reach, "n"], ["Extra targets", t.multi, "n"], ["Damage per hit in a row", t.ramp, "p"], ["Max heat stacks", t.ramp_max if t.beam else 0.0, "n"], ["Triple shot every", t.surge, "n"],
		["Burn", t.burn, "p"], ["Brittle", t.brittle, "p"], ["Armor cut", t.shred, "p"], ["Mark", t.mark, "p"], ["Mark spread", t.mark_spread, "n"],
		["Static charge", t.static_amp, "p"], ["Bomblets", t.cluster, "n"], ["Bomblet damage", t.cluster_pct if t.cluster else 0.0, "p"], ["Huge blast every", t.orbital, "n"],
		["Heat gain", t.heat_gain, "p"], ["Phase lock", t.phase_lock, "p"], ["Boss damage", t.boss_bonus + t.disc_boss_bonus + (0.5 if t.disc_heavy else 0.0), "p"],
		["Freeze every", t.freeze, "n"], ["Chill stacks to freeze", t.hypo, "n"], ["Aura slow", t.zero, "p"], ["Stun chance", t.stun, "p"], ["Prism splits", t.prism, "n"], ["Execute below", t.execute, "p"],
		["Nova", t.nova, "p"], ["Echo", t.echo, "p"], ["Death blast", t.death_blast, "p"], ["Drag back", t.gravity, "n"], ["Time lock", t.time_lock, "s"],
		["Shatter", t.shatter, "p"], ["Frostfire", t.frostfire, "p"], ["Storm bolts", t.storm, "n"], ["Ion burst", t.chain_blast, "p"], ["Overload", t.overload, "p"],
		["Pierce", t.pierce, "n"], ["Armor pierce", t.sunder, "p"], ["Kill gold", t.loot, "n"], ["Kill heal", t.leech, "n"], ["Tempo", t.tempo, "p"], ["Hex pulse", t.hex, "p"], ["Hex Nova", t.hex_nova, "p"],
		["Buff damage", t.b_dmg if t.support else 0.0, "p"], ["Buff fire rate", t.b_rate, "p"], ["Buff range", t.b_range, "p"], ["Armor ignored", t.b_sunder, "p"],
		["Buff kill gold", t.b_gold, "p"], ["Pressure per second", t.press if t.type == "anvil" else 0.0, "p"], ["Pressure cap", t.press_cap if t.type == "anvil" else 0.0, "p"],
		["Pin", t.pin, "s"], ["Hero damage taken", 1 - t.guard if t.type == "anvil" else 0.0, "p"], ["Crush below", t.crush_exec, "p"],
		["Enemies per disc", t.disc_hits if t.type == "disc" and not t.disc_unbound else 0.0, "n"], ["Disc size", t.disc_r if t.type == "disc" else 0.0, "n"],
		["Disc flight", t.disc_reach if t.type == "disc" and not t.disc_unbound else 0.0, "n"], ["Trail: damage taken", t.disc_trail, "p"],
		["Discs per throw", 1 + t.disc_volley if t.disc_volley else 0.0, "n"], ["Disc growth per cut", t.disc_grow, "p"],
	]


static func delta_text(a: Array, b: Array, name: String) -> String:
	var out := []
	for i in a.size():
		var v := float(a[i][1])
		var w := float(b[i][1])
		var k: String = a[i][2]
		if absf(v - w) > 1e-9 and fmt(v, k) != fmt(w, k):
			out.append("%s %s → %s" % [a[i][0], fmt(v, k), fmt(w, k)])
	return " · ".join(out) if out.size() else "New: " + name


## Runs an upgrade on copies of the hero and run numbers and reports what changed.
static func preview_run(g: Game, apply: Callable, name: String) -> String:
	var S := g.S
	var keep_h := S.hero
	var keep := S.copy_mods()
	var before := hero_stats(g, S.hero) + run_stats(g)
	S.hero = keep_h.copy()
	apply.call()
	var after := hero_stats(g, S.hero) + run_stats(g)
	S.hero = keep_h
	S.restore_mods(keep)
	return delta_text(before, after, name)


static func preview_level(g: Game, t: Tower, o: Dictionary) -> String:
	var before := tower_stats(g, t)
	var res := g.preview_level(t, o)
	var txt := delta_text(before, tower_stats(g, res.tower), o.name)
	if res.mastered:
		txt += " · New: " + o.path.mastery_name
	return txt


# ---------- the hero's ability ----------
static func ability_text(g: Game, h: Hero) -> String:
	if h.data and h.data.spells:
		var keys := []
		if g and g.S and g.S.hero == h and not g.S.over:
			for k in g.S.rune_keys:
				keys.append("%s (%s)" % [k.to_upper(), DB.elements[g.S.rune_keys[k]].name.to_lower()])
		else:
			var load := Progress.wiz_loadout()
			for i in load.size():
				keys.append("%s (%s)" % [Progress.SLOT_KEYS[i].to_upper(), DB.elements[load[i]].name.to_lower()])
		return ("Ready elements with %s, then left-click to cast at the cursor. Same element twice: a stronger spell. Two elements: a combination spell. Three of an element mastered to level %d: its ultimate. "
			+ "Elements you cast rest for %ss. Spells cost mana, which flows only during waves; clearing a wave refills 30%% of it.") % [", ".join(keys), DB.rules.triple_at, f1t(DB.rules.element_rest)]
	var t := ab_text(h.ab)
	if t != "" and h.data and h.data.category == "defensive" and h.ab.id != "bulwark":
		t += " Its damage grows with your max HP (+%d now)." % int(round(h.max_hp * DB.rules.tank_ability_hp))
	return t


static func ab_text(a: Ability) -> String:
	if a == null or a.id == "":
		return ""
	var t: String
	if DB.is_simple() and DB.simple_texts.has("ability:" + a.id):
		t = DB.simple_texts["ability:" + a.id]
	else:
		t = Fx.text(a.desc, { a = a })
	if a.id == "strike":
		t += " Press once to show where it lands, then click or press again to fire."
	return t


static func f1t(v: float) -> String:
	return ("%.1f" % v).trim_suffix(".0")


static func ability_tip(g: Game, h: Hero) -> String:
	var a := h.ab
	if h.data and h.data.spells:
		return Kit.b("Spellcraft") + "\n" + Kit.c(ability_text(g, h), Kit.MUTED) + "\n" + Kit.c("Esc clears readied runes. Right-click or left-click empty ground to move.", Kit.MUTED)
	var rows := []
	match a.id:
		"slam": rows = [["Full hit", f0(g.slam_dmg(h, a)) + (" ×%d" % a.targets if a.targets > 1 else "")], ["Stun", f1(a.stun) + "s"], ["Shockwave", f1(a.reach * (1.5 if a.magnet else 1.0) / 40.0) + " squares"], ["Slow", pct(a.slow) + " for " + f1(a.slow_t) + "s"], ["Shield", "%s + %s per hit" % [f0(a.shield), f0(a.shield_per)]]]
		"nova": rows = [["Damage", f0(a.dmg)], ["Radius", f0(a.r)]]
		"overclock": rows = [["Radius", f0(a.r)], ["Towers fire faster", pct(a.power)], ["Lasts", f1(a.dur) + "s"]]
		"bulwark": rows = [["Shield", f0(a.dmg * 5 * (1.5 if a.overflow else 1.0))], ["Burst", f0(a.dmg) + " + 60% soaked"], ["Lasts", f1(a.dur) + "s"]]
		"overdrive": rows = [["Attack speed", "+" + pct(a.power)], ["Lasts", f1(a.dur) + "s"]]
		"strike": rows = [["Damage", ("%s (%s× hero damage)" % [f0(h.dmg * a.mult), f1(a.mult)]) if h.dmg else f1(a.mult) + "× hero damage"], ["Radius", f0(a.r)]]
		"stasis": rows = [["Radius", f0(a.r)], ["Slow", pct(minf(0.85, a.power * 0.75))], ["Lasts", f1(a.dur) + "s"]]
		"pierce": rows = [["Damage per enemy", ("%s (%s× hero damage)" % [f0(h.dmg * a.mult), f1(a.mult)]) if h.dmg else f1(a.mult) + "× hero damage"], ["Width", f0(a.w * (3.0 if a.rail else 1.0))]]
	rows.append(["Cooldown", f1(a.cd) + "s"])
	var s := Kit.b(a.name) + "  " + Kit.c("Q", Kit.GOLD) + "\n" + Kit.c(ab_text(a), Kit.MUTED)
	if not DB.is_simple():
		s += "\n" + " · ".join(rows.map(func(r): return "%s: %s" % [r[0], Kit.b(r[1])]))
	var mods := mods_of(h)
	for m in mods:
		s += "\n" + Kit.c(m.name + ":", Kit.PINK) + " " + Kit.c(DB.tx("mod:" + m.id, m.desc), Kit.MUTED)
	var extra := ""
	match a.id:
		"pierce": extra = "Hold Q to see exactly where it will go and who it will hit, and let go to fire at the cursor (or click this button, then click the map). Press F to set an aim point for when it fires on its own; press F on the point to clear it."
		"strike": extra = "Point at the map and press Q: the strike lands on your cursor."
	if extra != "":
		s += "\n" + Kit.c(extra, Kit.MUTED)
	return s


static func mods_of(h: Hero) -> Array:
	var out := []
	for m in DB.rules.ability_mods.items:
		if h.ab and h.ab.has_mod(m.id):
			out.append(m)
	return out


# ---------- mastery ----------
static func mastery_box(kind: String, k: String) -> Control:
	var m := Progress.mastery_of(kind, k)
	var fill := minf(1, float(m.kills - m.prev) / maxf(1, m.next - m.prev)) if m.next > 0 else 1.0
	var note := ""
	if m.capped:
		note = "Capped at %d: beat %s with %s to keep leveling." % [m.cap, DB.maps[m.next_map].scene.map_name if m.next_map != "" else "", "this tower built" if kind == "towers" else "this hero"]
	elif m.next > 0:
		if kind != "heroes":
			var left: int = m.next - m.kills
			note = "%d more kill%s to level %d." % [left, "" if left == 1 else "s", m.lvl + 1]
		else:
			var cat: String = DB.heroes[k].category
			var left := int(ceil(m.next * Progress.ROLE_PER[cat] - Progress.hero_stat(k)))
			note = ("%d more damage blocked to level %d." % [left, m.lvl + 1]) if cat == "defensive" else ("%d more %s%s to level %d." % [left, {offensive = "kill", support = "assisted kill", special = "kill"}[cat], "" if left == 1 else "s", m.lvl + 1])
	else:
		note = "Max mastery."
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", Kit.box_style(Color(0, 0, 0, 0), Kit.LINE, 1, 8, 8))
	var v := Kit.vbox(4)
	p.add_child(v)
	var top := Kit.hbox()
	top.add_child(Kit.label("Mastery %d" % m.lvl, 15, Kit.GOLD, Kit.display))
	top.add_child(Kit.spacer())
	top.add_child(Kit.label("Cap %d/%d" % [m.cap, DB.rules.mastery_max], 13, Kit.MUTED))
	v.add_child(top)
	v.add_child(Kit.meter(fill, Kit.GOLD, 8))
	v.add_child(Kit.muted(note))
	return p


static func hero_mastery_text(k: String) -> String:
	if DB.heroes[k].spells:
		var best := 0
		for el in DB.el_order:
			best = maxi(best, Progress.el_mastery(el).lvl)
		return "Best element mastery %d" % best
	return "Mastery %d" % Progress.mastery_of("heroes", k).lvl


# ---------- menu upgrades ----------
static func meta_cost(def: UpgradeData, r: int) -> int:
	return int(Fx.value(def.cost, { r = r }, 0))


static func meta_delta(def: UpgradeData, key: String, id: String, r: int) -> String:
	if def.stat_label != "":
		return "%s %s → %s" % [def.stat_label, Fx.text(def.stat_value, { r = r }), Fx.text(def.stat_value, { r = r + 1 })]
	if key == "hero":
		var a := Hero.make(id, Vector2(400, 300))
		var b := Hero.make(id, Vector2(400, 300))
		if r:
			Fx.run(def.effect, { h = a, run = null, r = r })
		Fx.run(def.effect, { h = b, run = null, r = r + 1 })
		return delta_text(hero_stats(null, a), hero_stats(null, b), def.name)
	return Fx.text(def.desc, { r = r + 1 })
