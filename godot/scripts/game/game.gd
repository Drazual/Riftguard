## The rules of a run: waves, enemies, towers, the hero, abilities, spells, upgrades and rewards.
## The numbers live in the data files (res://data); this script is what they plug into.
## The board (board.gd) draws the state and the UI (ui/*.gd) shows it; both listen to the signals below.
class_name Game
extends Node

signal toast(msg: String)
signal changed(what: String) # build_bar, inspector, hero, codex, enemy_codex, mode, runes
signal modal(kind: String, data: Dictionary) # level_up, boon, heroic, shop, wave_choice, end
signal shake(intensity: float, ms: float)

const W := 960.0
const H := 600.0
const C := 40.0
const COLS := 24
const ROWS := 15
const ALL_BLOCK := 999
const SLOT_KEYS := ["q", "w", "e", "r"]
const SHOT_SPEED := 800.0
## Merge traits that count "every Nth shot": a merge keeps the smaller (better) non-zero value of its parents.
const CADENCE_TRAITS := ["surge", "orbital", "freeze", "hypo"]
## Burn stacks one tower can keep on one enemy (each hit adds one, 2s each).
const BURN_STACKS := 3
const ATK_FPS := 24.0
const BOSS_CORES := { knight = 1, warden = 2, tyrant = 5 }
const BIG_BOSS := { tyrant = true }
const SHRINE_KEYS := ["dmg", "rate", "armor", "regen", "cdr", "range", "block", "knock", "crit", "boss", "aura", "spell", "mana", "shield", "bruiser",
	"refund", "flurry", "pierce"]
const SECOND_WIND_MAX := 3.0 # seconds of cooldown one ability cast can win back with Second Wind

var S: Run = null
var _spilling := false
var _fire_ctx := false # true while Fire-element spell damage is landing, so it sets enemies alight
var _ab_ctx = null # while the hero's ability (and what it schedules) is landing: { left = seconds of Second Wind refund left }
var R: GameRules
var max_wave := 20
var rng := RandomNumberGenerator.new()
var held := {} # movement keys held
var key_move := true


func _ready() -> void:
	R = DB.rules
	key_move = bool(Save.settings.get("keys", true))


static func col(x: int) -> Color:
	return Color.hex((x << 8) | 0xff)


func rnd() -> float:
	return randf()


func pick(arr: Array):
	return null if arr.is_empty() else arr[randi() % arr.size()]


func shuffle(arr: Array) -> Array:
	arr.shuffle()
	return arr


func say(msg: String) -> void:
	toast.emit(msg)


func refresh(what: String) -> void:
	changed.emit(what)


func sfx(name: String) -> void:
	Sound.play(name)


func do_shake(intensity: float, ms: float) -> void:
	shake.emit(intensity, ms)


func pct(v: float) -> String:
	return str(int(round(v * 100))) + "%"


# ---------- effects ----------
func ring(x: float, y: float, r: float, color, t: float, fill := false, more := {}) -> Dictionary:
	var f := { k = "ring", x = x, y = y, r = r, color = _c(color), t = t, T = t, fill = fill }
	f.merge(more, true)
	S.fx.append(f)
	return f


func line(x1: float, y1: float, x2: float, y2: float, color, t: float, w: float, more := {}) -> Dictionary:
	var f := { k = "line", x1 = x1, y1 = y1, x2 = x2, y2 = y2, color = _c(color), t = t, T = t, w = w }
	f.merge(more, true)
	S.fx.append(f)
	return f


func fx_add(f: Dictionary) -> void:
	if f.has("color"):
		f.color = _c(f.color)
	if not f.has("T"):
		f.T = f.t
	S.fx.append(f)


func later(secs: float, fn: Callable) -> void:
	if _fire_ctx:
		var g := fn
		fn = func(): _as_fire(g)
	if _ab_ctx != null:
		var ctx = _ab_ctx
		var g2 := fn
		fn = func(): _as_ability(ctx, g2)
	S.delayed.append({ at = S.time + secs, fn = fn })


## Runs fn as part of a hero ability cast (its kills refund cooldown with the Shrine's Second Wind).
func _as_ability(ctx, fn: Callable):
	var was = _ab_ctx
	_ab_ctx = ctx
	var out = fn.call()
	_ab_ctx = was
	return out


## Runs fn with Fire spell damage switched on (it sets enemies burning).
func _as_fire(fn: Callable):
	var was := _fire_ctx
	_fire_ctx = true
	var out = fn.call()
	_fire_ctx = was
	return out


## Fire spells burn: a share of max HP per second for a few seconds. A new hit refreshes it, it never stacks.
func fire_burn(e: Enemy) -> void:
	e.fire_t = R.fire_burn_time
	e.fire_pct = R.fire_burn_pct * (R.fire_burn_boss if e.boss else 1.0)


func zone(z: Dictionary) -> Dictionary:
	if z.has("color"):
		z.color = _c(z.color)
	if not z.has("T"):
		z.T = z.t
	if _fire_ctx:
		z.fire = true
	for k in ["dps", "slow", "brk", "end_freeze", "vuln", "end_dmg"]:
		if not z.has(k):
			z[k] = 0.0
	S.zones.append(z)
	return z


# ---------- lookups ----------
func map() -> MapInfo:
	return S.map


func pos_at(d: float, lane := 0) -> Vector2:
	return S.map.pos_at(d, lane)


func tower_data(t) -> TowerData:
	return DB.towers.get(t.type if t is Tower else t)


func hero_cat() -> String:
	return S.hero.data.category


func rank(obj, id: String) -> int:
	return Save.rank(obj, id)


func map_price() -> float:
	return S.map.scene.price


func has_tough(id: String) -> bool:
	return S != null and S.mode.has("tough") and (S.mode.tough as Array).has(id)


## A handicap of this wave's mode (Weakened, Benched, Lone Tower and the like).
func has_debuff(id: String) -> bool:
	return S != null and S.mode.has("debuffs") and (S.mode.debuffs as Array).has(id)


func in_range(x: float, y: float, r: float) -> Array:
	var out := []
	var r2 := r * r
	for e in S.enemies:
		if not e.dead and (e.x - x) * (e.x - x) + (e.y - y) * (e.y - y) <= r2:
			out.append(e)
	return out


func by_d_desc(a, b) -> bool:
	return a.d > b.d


const AIMS := ["first", "last", "strong", "close"]
const AIM_NAMES := { first = "First", last = "Last", strong = "Strongest", close = "Closest" }


## Orders the enemies in a tower's range by its targeting choice, best target first.
func sort_targets(t: Tower, list: Array) -> void:
	sort_by_aim(t.aim, t.x, t.y, list)


## Orders enemies for a targeting choice (first, last, strong, close) seen from x, y.
func sort_by_aim(aim: String, x: float, y: float, list: Array) -> void:
	match aim:
		"strong":
			list.sort_custom(func(a, b): return a.hp > b.hp or (a.hp == b.hp and a.d > b.d))
		"close":
			list.sort_custom(func(a, b): return hyp(a.x - x, a.y - y) < hyp(b.x - x, b.y - y))
		"last":
			list.sort_custom(func(a, b): return a.d < b.d)
		_:
			list.sort_custom(by_d_desc)


## Cryo Lance holds its beam on one enemy (cryo_lock) until it dies or leaves range; after a freeze the beam jumps
## (cryo_lance_jump) to the next enemy in the tower's own order, skipping the one it froze if there is another.
func cryo_pick(t: Tower, list: Array):
	if t.cryo_lock != null and list.has(t.cryo_lock):
		return t.cryo_lock
	for o in list:
		if o != t.cryo_skip:
			return o
	return list[0] if list.size() else null


func set_aim(t: Tower, aim: String) -> void:
	t.aim = aim
	refresh("inspector")


## The Sniper picks its target the same way towers do.
func set_hero_aim(aim: String) -> void:
	S.hero.target = aim
	refresh("hero")


## T: the selected tower (or, with none selected, the Sniper) moves to its next targeting choice.
func cycle_aim() -> void:
	var t: Tower = S.sel if S else null
	if (t == null or not S.towers.has(t)) and S and S.hero and S.hero.cls == "sniper":
		set_hero_aim(AIMS[(AIMS.find(S.hero.target) + 1) % AIMS.size()])
		say("Sniper targets: %s" % AIM_NAMES[S.hero.target])
		return
	if t == null or not S.towers.has(t) or t.support or t.hero_buff:
		return
	set_aim(t, AIMS[(AIMS.find(t.aim) + 1) % AIMS.size()])
	say("%s targets: %s" % [tower_name(t), AIM_NAMES[t.aim]])


func live_enemies() -> Array:
	return S.enemies.filter(func(e): return not e.dead)


# ---------- a new run ----------
func new_run(map_id: String) -> void:
	var m: MapInfo = DB.maps[map_id]
	var G: Dictionary = Save.meta.global
	S = Run.new()
	S.map = m
	S.map_id = map_id
	S.gold = (m.scene.start_gold if m.scene.start_gold > 0 else R.start_gold) + 15 * rank(G, "gold")
	S.lives = R.start_lives + int(round(1.5 * rank(G, "lives")))
	S.start_lives = S.lives
	S.rerolls = R.rerolls + rank(G, "reroll")
	S.specials = Save.meta.specials.duplicate()
	S.second_chance = bool(S.specials.get("second", false))
	S.mod_enemy_hp = m.scene.enemy_hp
	S.loadout = Array(DB.tower_order).slice(0, R.loadout_size)
	max_wave = m.scene.waves


func start_run(hero_id: String, towers: Array) -> void:
	if not S.test:
		Save.meta.loadout = { hero = hero_id, towers = towers.duplicate() }
		Save.save_meta()
	S.loadout = towers.duplicate()
	S.sig = {}
	for k in towers:
		if Save.tower_meta(k).get("sig", 0):
			S.sig[k] = true
	setup_hero(hero_id)
	for w in ["build_bar", "inspector", "codex", "enemy_codex", "hero"]:
		refresh(w)
	say(S.hero.data.name + " ready. Build towers, then start the wave.")


## Makes the run's hero: its menu upgrades, Specials and (for the Wizard) its spell keys. `ab` picks the ability
## (null: the one equipped in the Heroes menu); `at` puts it somewhere other than its start spot.
func setup_hero(hero_id: String, ab: AbilityData = null, at = null) -> void:
	S.hero = Hero.make(hero_id, S.map.base)
	if ab:
		S.hero.ab = Ability.from_data(ab)
	if S.map.hero_spawn != null:
		S.hero.x = S.map.hero_spawn.x
		S.hero.y = S.map.hero_spawn.y
	if at is Vector2:
		S.hero.x = at.x
		S.hero.y = at.y
	apply_hero_meta(S.hero)
	apply_specials(S.hero)
	S.hero.base_dmg = S.hero.dmg
	S.hero.base_spell = S.hero.spell
	S.hero.base_rate = S.hero.rate
	S.hero.ab.base_dmg = S.hero.ab.dmg
	S.paused = false
	if S.hero.data.spells:
		var load := wiz_loadout()
		var h := S.hero
		S.rune_keys = {}
		for i in load.size():
			S.rune_keys[SLOT_KEYS[i]] = load[i]
		S.triples = PackedStringArray(load.filter(can_triple))
		var text := ""
		for k in spells_for(load, S.triples):
			text += " " + spell_desc(k, book_hero(), 1.0).to_lower()
		h.els = PackedStringArray(load)
		var push_re := RegEx.create_from_string("push|blow|hurl|drag|back along")
		h.can = { freeze = text.contains("freez"), wall = text.contains("wall"), push = push_re.search(text) != null }


# ---------- the Test Room ----------
const TEST_GOLD := 999999.0
const TEST_LIVES := 9999


## A sandbox run on the Test Room map: every tower, endless gold and base HP, and no waves. Enemies come from
## test_spawn (the Test Room panel), and nothing it does is saved.
func start_test_room(hero_id: String) -> void:
	new_run(DB.TEST_MAP)
	S.test = true
	S.gold = TEST_GOLD
	S.lives = TEST_LIVES
	S.start_lives = TEST_LIVES
	S.test_els = Progress.wiz_loadout()
	max_wave = 99
	S.wave = 1
	S.interval = 0.5
	S.wave_active = true # so cooldowns, auras and boss powers run as in a wave; the wave never ends on its own
	start_run(hero_id, Array(DB.tower_order))
	S.pending_levels = 0
	say("Test Room. Spawn enemies from the panel on the left. Gold and base HP never run out.")


## Queues `count` enemies of a type. They walk in one after another, `gap` seconds apart, with the HP of wave `wave`.
func test_spawn(type: String, count: int, wave: int, gap: float) -> void:
	if S == null or not S.test or not DB.enemies.has(type):
		return
	S.wave = clampi(wave, 1, 99)
	S.interval = clampf(gap, 0.05, 5.0)
	for i in clampi(count, 1, 1000):
		S.spawn_q.append(type)
	S.spawn_t = minf(S.spawn_t, 0.1)
	refresh("build_bar")


## Removes every enemy on the board and in the queue, without rewards.
func test_clear() -> void:
	if S == null or not S.test:
		return
	S.spawn_q.clear()
	for e in S.enemies:
		e.dead = true
	S.enemies = []
	S.shells = []
	S.discs = []
	S.proj = []
	say("Enemies cleared.")


## Swaps the hero for another one (or the same one with its other ability), where the old one stood.
## `alt` takes the hero's second ability. The Wizard uses S.test_els for its elements.
func test_swap_hero(hero_id: String, alt: bool) -> void:
	if S == null or not S.test or not DB.heroes.has(hero_id):
		return
	S.build = ""
	S.merge_from = null
	S.pending_build = null
	S.strike_ready = false
	S.pierce_aiming = false
	S.pierce_click = false
	S.pending_cast = null
	S.runes = []
	S.hero_sel = false
	var old := S.hero
	var at = old.pos() if old and old.ko <= 0 else null
	var d: HeroData = DB.heroes[hero_id]
	setup_hero(hero_id, d.alt if alt and d.alt else d.ability, at)
	S.pending_levels = 0
	for w in ["build_bar", "inspector", "codex", "hero", "runes"]:
		refresh(w)
	say(d.name + (" · " + S.hero.ab.name if not d.spells else "") + " ready.")


## The Test Room: refills the ability (and the Wizard's mana and walls) at once.
func test_ready_ability() -> void:
	if S == null or not S.test:
		return
	var h := S.hero
	h.ab.t = 0
	h.mana = h.max_mana
	h.wall_charges = maxi(h.wall_charges, DB.rules.wall_charges)
	h.hp = h.max_hp
	refresh("build_bar")


func apply_hero_meta(h: Hero) -> void:
	var M: Dictionary = Save.hero_meta(h.cls)
	for def in h.data.meta:
		var r := rank(M, def.id)
		if r:
			Fx.run(def.effect, { h = h, run = S, r = r })
	for p in Progress.hero_perks(h.cls):
		if p.open:
			Fx.run(p.perk.effect, { h = h, run = S })
	h.hp = h.max_hp
	h.respawn *= 1 - 0.05 * rank(Save.meta.global, "recovery")
	var vet := rank(Save.meta.global, "vet")
	S.pending_levels += int(floor((vet + 2) / 3.0))
	h.xp_gain += 0.04 * vet


func give_unique(id: String) -> void:
	var u: UpgradeData = R.uniques.find(id)
	if u == null:
		return
	Fx.run(u.effect, { h = S.hero, run = S, m = u.m })
	S.picks.append({ perk = u, list = "unique", rarity = DB.rar.legendary, demonic = false, m = u.m })


## Owned, and for this run's hero and ability.
func special_on(id: String) -> bool:
	var x: UpgradeData = R.specials.find(id)
	return x != null and S.specials.get(id, false) and (x.hero == "" or x.hero == S.hero.cls) and (x.ability == "" or x.ability == S.hero.ab.id)


func apply_specials(h: Hero) -> void:
	var sp := S.specials
	# A hero's specials work only for that hero, and an ability's only when that ability is the one picked.
	for x: UpgradeData in R.specials.items:
		if x.hero == "" or not special_on(x.id):
			continue
		for id in x.gives:
			give_unique(id)
		Fx.run(x.effect, { h = h, run = S, m = x.m })
	if special_on("bulwarkS"):
		h.unbreak_max = 2
		h.unbreak_left = 2
	if sp.get("sovereign", false):
		var pool := R.uniques.items.filter(func(x): return x.rarity == "legendary" and x.pool == h.cls and (x.ability == "" or x.ability == h.ab.id) and not owns(x.id))
		var u = pick(pool)
		if u:
			give_unique(u.id)
	h.hp = h.max_hp


# ---------- prices ----------
func count_type(type: String) -> int:
	var n := 0
	for t in S.towers:
		if t.type == type or t.parents.has(type):
			n += 1
	return n


func tower_cost(type: String) -> int:
	var mine: int = S.bought.get(type, 0)
	var all := 0
	for k in S.bought:
		all += S.bought[k]
	return int(round(DB.towers[type].cost * pow(R.own_price_growth, mine) * pow(R.other_price_growth, all - mine) * S.hero.cost_mul * map_price()))


func path_max() -> int:
	return R.path_max


## The point that unlocks a path's mastery: its last point, or the 3rd with the Oracle (the 4th still adds its rank).
func mastery_at() -> int:
	return 3 if S and S.hero and S.hero.cls == "oracle" else R.path_max


func path_limit() -> int:
	return R.path_limit + S.path_bonus


func level_cost(t: Tower, opt) -> int:
	if S.free_levels > 0 or t.free_ups > 0:
		return 0
	var n := t.ups_of(opt.id) if opt else 0
	var base: float
	if t.hybrid:
		base = t.up_start * (1 + 0.3 * n) * R.hybrid_level_price
	else:
		var mult := R.oracle_level_cost_mult if S.hero.cls == "oracle" else R.level_cost_mult # the Oracle pays more for its early masteries
		base = t.base_cost * mult * (n + 1) * DB.towers[t.type].level_price
	return int(round(base * R.level_cost_extra * S.hero.lvl_mul * (1 - 0.025 * rank(Save.meta.tower_global, "cost")) * map_price()))


func hybrid_up_start(parents: PackedStringArray, sup: bool) -> int:
	var m := 0
	for k in parents:
		m = maxi(m, DB.towers[k].cost)
	return int(round(2 * (R.max_level - 1) * m * (1.5 if sup else 1.0)))


func merge_cost(t) -> int:
	if t and t.hybrid:
		return R.super_cost
	return int(round(R.merge_cost * S.hero.merge_mul * map_price()))


func t_range(t: Tower) -> float:
	var b := 1.0
	if t.buff:
		b = (1 + t.buff.range) * (2.0 if t.buff.light else 1.0)
	return t.range * (1 + S.hero.tower_range) * b * (1 - t.curse_range if t.curse_t > 0 else 1.0) * (R.short_range if has_debuff("short") else 1.0) * (R.lone_pick_range if t == S.lone_tower and has_debuff("lonetower") else 1.0)


func tower_name(t: Tower) -> String:
	if t.name != "":
		return t.name
	if t.hybrid:
		return DB.recipes[t.type].name
	return DB.towers[t.type].name


func tower_blurb(t: Tower) -> String:
	if t.is_super:
		return DB.tx("super:" + "+".join(t.parents), t.desc)
	if t.hybrid:
		return DB.tx("recipe:" + t.type, DB.recipes[t.type].desc)
	return DB.tx("tower:" + t.type, DB.towers[t.type].info)


func tower_kind(t: Tower) -> String:
	return "Super " if t.is_super else "Hybrid " if t.hybrid else ""


func level_key(t: Tower) -> String:
	if not t.hybrid and DB.towers.has(t.type):
		return DB.towers[t.type].level_bonus
	return "hybrid"


func level_text(t: Tower) -> String:
	var k := level_key(t)
	return _dot(DB.tx("level:" + k, R.get("level_%s_text" % k)))


func ascend_text(t: Tower) -> String:
	var k := level_key(t)
	return _dot(DB.tx("ascend:" + k, R.get("ascend_%s_text" % k)))


func _dot(s: String) -> String:
	return s if s.ends_with(".") or s.ends_with("!") else s + "."


func owns(id: String) -> bool:
	for p in S.picks:
		if p.perk.id == id:
			return true
	return false


func wiz_loadout() -> Array:
	if S and S.test and S.test_els.size():
		return S.test_els
	return Progress.wiz_loadout()


func can_triple(el) -> bool:
	return Progress.can_triple(el)


func spells_for(els: Array, triples = null) -> Array:
	return Progress.spells_for(els, triples)


func book_hero() -> Hero:
	return Progress.book_hero()


func spell_desc(key: String, h: Hero, p: float) -> String:
	return Progress.spell_desc(key, h, p, wave_no())


## The wave, as a wave of the first map (level_of), for things that grow with the waves (wall HP).
func wave_no() -> int:
	return int(round(level_of(S.wave))) if S and S.wave else 1


# ---------- small helpers ----------
func _c(v) -> Color:
	return v if v is Color else col(int(v))


func dist(a, b) -> float:
	return Vector2(a.x - b.x, a.y - b.y).length()


func hyp(x: float, y: float) -> float:
	return sqrt(x * x + y * y)


func tower_mode_mul() -> float:
	return (R.lone_tower if has_debuff("lone") else 1.0) * (R.weak_tower if has_debuff("weak") else 1.0) * (1 + S.tower_bonus)


## Lone Tower: the one tower that deals damage this wave. If it's gone (sold or merged), the next tower to land a hit
## takes over.
func lone_pick() -> Tower:
	if not has_debuff("lonetower"):
		return null
	if S.lone_tower != null and not S.towers.has(S.lone_tower):
		S.lone_tower = null
	return S.lone_tower


## Burnout and Power Surges: towers that can't act right now.
func tower_off(t: Tower) -> bool:
	if has_debuff("burnout") and S.mode.get("off") == t:
		return true
	return has_debuff("surges") and S.wave_active and fmod(S.time, R.surge_every) >= R.surge_every - R.surge_off


func hero_dmg() -> float:
	var h := S.hero
	var base := h.dmg + (h.max_hp * R.tank_attack_hp if h.data.category == "defensive" else 0.0)
	return base * (R.lone_hero if has_debuff("lone") else 1.0) * (R.exhausted_hero if has_debuff("exhausted") else 1.0) * (1 + sb("dmg")) * (1 - h.weak if h.weak_t > 0 else 1.0)


## A Hero Shrine buff to the hero (dmg, rate, armor, regen, cdr, range, block, knock, crit, boss, aura, spell, mana, shield).
func sb(k: String) -> float:
	return S.shrine.get(k, 0.0) if S else 0.0


## A tank's ability damage: the ability's own number plus a small share of the hero's max HP.
func ab_dmg(h: Hero, a: Ability) -> float:
	return a.dmg + (h.max_hp * R.tank_ability_hp if h.data.category == "defensive" else 0.0)


## The part of the field the board shows: Board.W wide, and the board's VH screen pixels tall with the ground squashed
## by K under a TOP margin. Heroes never shoot at enemies outside it (paths start and end off the edge).
const VIEW := Rect2(0, -40.0 / 0.75, 960, 520.0 / 0.75)
func in_view(e) -> bool:
	return VIEW.has_point(Vector2(e.x, e.y))


func hero_range(h: Hero) -> float:
	return h.range if h.range >= 9999 else h.range * (1 + sb("range")) * (R.short_range if has_debuff("short") else 1.0)


func spell_pow(h: Hero) -> float:
	return h.spell * (R.lone_hero if has_debuff("lone") else 1.0) * (R.exhausted_hero if has_debuff("exhausted") else 1.0) * (1 + sb("spell"))


func is_sprite_tower(t: Tower) -> bool:
	return not t.hybrid and DB.towers.has(t.type) and DB.towers[t.type].sheet != null


func fire_lead(t: Tower) -> float:
	if not is_sprite_tower(t):
		return 0.0
	var d: TowerData = DB.towers[t.type]
	if d.turret != null and d.turret.has_animation("fire_0"):
		return d.fire_frame / maxf(1.0, d.turret.get_animation_speed("fire_0"))
	return d.fire_frame / ATK_FPS


## Prism Lance: how long the beam warms up from idle before its first tick (its model's charge clip), and its sparks.
const LANCE_CHARGE := 0.3
const LANCE_SPARKS := 2
const LANCE_SPARK_R := 90.0
const LANCE_SPARK_PCT := 0.35
## Fusion Torch (laser+plasma): Prism Lance's held beam (charge, then a tick every rate, heat on one target) as a thick
## plasma torch. Every TORCH_POP_EVERY'th tick pops a small blast on the target; at full heat it fires one overheat
## flare (a big blast that leaves a short burning plasma pool), then the heat resets and builds again.
## SUGGESTED tuning (balanced in tests/fusion_torch.gd against the 2.6x merge DPS cap and Prism Lance).
const TORCH_RATE := 1.5 # x the merged rate: slower, heavier ticks than Prism Lance's
const TORCH_RAMP := 0.07 # +7% a tick on one enemy
const TORCH_HEAT := 12.0 # ticks of heat to the flare (3.6 s on one enemy unupgraded)
const TORCH_TRADE := 0.6 # x the capped damage (pops, the flare and the pool are paid for out of the beam)
const TORCH_POP_EVERY := 4
const TORCH_POP_PCT := 0.6 # of the tick, to everything in the pop's radius (the target too)
const TORCH_POP_R := 0.5 # x the Plasma Cannon's splash it inherits (36..60 px)
const TORCH_FLARE_MUL := 4.0 # x the full-heat tick, to everything in the flare's radius
const TORCH_FLARE_R := 1.8 # x the pop radius
const TORCH_POOL_R := 0.85 # x the pop radius
const TORCH_POOL_T := 2.5
const TORCH_POOL_DPS := 0.35 # x the tower's own damage per second, unheated and unbuffed (its own zones never stack)
## Cryo Lance (frost+laser): a held freezing beam (Prism Lance's charge, then a tick every rate). On one enemy the chill
## builds a step a tick (stacks / CRYO_CHILL, full in 2 s); every tick slows that enemy more the longer the beam holds.
## At full chill the enemy freezes solid for a moment and takes bonus damage from all towers while frozen (add_vuln
## "cryo"), then the beam jumps to the next enemy in range and the chill starts again. Bosses freeze briefly; unslowable
## enemies (and the Unshakable wave) can't be frozen, and unstunnable ones (Wraith) too.
## SUGGESTED tuning (support tower: balanced in tests/cryo_lance.gd against the 2.6x merge DPS cap).
const CRYO_CHILL := 10.0 # ticks of chill to the freeze (2.0 s on one enemy)
const CRYO_SLOW_MIN := 0.15 # slow on the first tick on an enemy
const CRYO_SLOW_MAX := 0.6 # slow at full chill
const CRYO_FREEZE := 1.2 # s frozen solid
const CRYO_BOSS := 0.35 # x the freeze on bosses
const CRYO_BONUS := 0.35 # frozen enemies take this much more damage from all towers
const CRYO_TRADE := 0.55 # x the capped damage: a support tower, the freeze and its bonus pay the rest


## Arc Lance (laser+tesla): Prism Lance's held beam as a crackling electric beam locked on one enemy. The beam builds a
## static meter on that enemy (stacks / ramp_max, the laser's heat stack). The longer it stays locked on the same enemy,
## the faster the meter fills. When the meter fills, a lightning bolt bursts from the enemy and branches to up to
## ARC_BRANCHES nearby enemies (plus the Tesla's inherited chain jumps, converted to branches), then the meter resets
## and the lock goes on. The beam itself never ramps its damage and has no chain or splash of its own on every tick.
## SUGGESTED tuning (balanced in tests/arc_lance.gd against the 2.6x merge DPS cap).
const ARC_STATIC := 10.0 # static meter: points to a discharge
const ARC_LOCK_GAIN := 0.25 # +25% fill speed per second locked on the same enemy
const ARC_LOCK_MAX := 2.0 # fill speed tops out at 2x (after 4 s locked on)
const ARC_BRANCHES := 4 # branches of the discharge
const ARC_BRANCH_MAX := 6 # branches cap (Tesla / laser chain upgrades add branches)
const ARC_BRANCH_R := 150.0 # px from the target a branch can reach
const ARC_DISCHARGE := 0.6 # the discharge itself, on the target, x a beam tick
const ARC_BRANCH_PCT := 0.2 # each branch x a beam tick
const ARC_TRADE := 0.52 # x the capped beam damage: the discharges pay the rest


## Solar Battery (laser+mortar): the mirror ring charges up, then a wide sun beam strikes down onto a target AREA. Every
## SOLAR_TICK seconds everything in the zone takes a tick of damage. The zone slowly drifts (SOLAR_TRACK px/s) to follow
## the locked enemy (the tower's priority target when the strike began) while it lives and stays in the zone, otherwise
## the crowd in the zone. A strike lasts at least SOLAR_MIN seconds. After that it keeps going while the tower's priority
## target (first / last / strong / close, among the enemies in range) is still the locked enemy and that enemy is still
## in the zone. When the priority target changes after 5 s, or no enemy is left in the zone, the beam ends and the tower
## charges up again for the new area. Massive range: SOLAR_RANGE. SUGGESTED tuning (balanced in tests/solar_battery.gd
## against the 2.6x merge DPS cap).
const SOLAR_RANGE := 640.0 # 2x the Siege Mortar's 320 (the merge range formula alone would give 276)
const SOLAR_CHARGE := 1.2 # s of charge-up before a strike
const SOLAR_MIN := 5.0 # s a strike lasts at least
const SOLAR_ZONE_R := 85.0 # px radius of the strike zone (the Mortar's splash is 60)
const SOLAR_TRACK := 35.0 # px/s the zone drifts toward what it follows (slow)
const SOLAR_TICK := 0.25 # s between damage ticks
const SOLAR_TICK_DMG := 0.35 # x the tower's DPS (= dmg / rate, at the cap 660) per second for each enemy in the zone
const SOLAR_TRADE := 1.0 # x the capped damage (tuned in tests)


## The Solar Battery's DPS budget: its damage per "shot" over its rate (the faster parent's rate, so the per-shot damage
## alone would be tiny). Capped by the merge cap like every merge.
func solar_dps(t: Tower) -> float:
	return t.dmg / maxf(t.rate, 0.01)


## Solar Battery: enemies the tower may pick / hit (alive, real, not untargetable / underground: those flags are reserved,
## current main has none, but they must be skipped if they're added).
func solar_ok(e: Enemy) -> bool:
	if e == null or e.dead or e.fake:
		return false
	if e.get("untargetable") or e.get("underground"):
		return false
	if e.get_meta("untargetable", false) or e.get_meta("underground", false):
		return false
	return true


## The tower's priority target among the enemies in its (massive) range, by its targeting choice.
func solar_priority(t: Tower):
	var list := in_range(t.x, t.y, t_range(t)).filter(func(e): return solar_ok(e))
	sort_targets(t, list)
	return list[0] if list.size() else null


func solar_in_zone(t: Tower) -> Array:
	return S.enemies.filter(func(e): return solar_ok(e) and hyp(e.x - t.solar_x, e.y - t.solar_y) <= SOLAR_ZONE_R + e.r)


func _solar_start_charge(t: Tower, p) -> void:
	t.solar_state = "charge"
	t.solar_t = 0.0
	t.solar_lock = p
	t.solar_target_x = p.x
	t.solar_target_y = p.y
	fx_add({ k = "solar_charge", tw = t, t = SOLAR_CHARGE, quiet = true })


func _solar_start_strike(t: Tower) -> void:
	var p = t.solar_lock
	if p != null and solar_ok(p):
		t.solar_x = p.x
		t.solar_y = p.y
	else:
		t.solar_x = t.solar_target_x
		t.solar_y = t.solar_target_y
	t.solar_state = "strike"
	t.solar_t = 0.0
	t.solar_tick = 0.0
	t.shot_at = S.time
	fx_add({ k = "solar_strike", tw = t, x = t.solar_x, y = t.solar_y, t = 0.5, quiet = true })


## Solar Battery's own step (it never fires normal shots).
func solar_step(t: Tower, dt: float) -> void:
	var p = solar_priority(t)
	match t.solar_state:
		"charge":
			if t.solar_lock == null or not solar_ok(t.solar_lock) or hyp(t.solar_lock.x - t.x, t.solar_lock.y - t.y) > t_range(t):
				if p == null:
					t.solar_state = ""
					return
				t.solar_lock = p
			t.solar_target_x = t.solar_lock.x
			t.solar_target_y = t.solar_lock.y
			t.solar_t += dt
			if t.solar_t >= SOLAR_CHARGE:
				_solar_start_strike(t)
		"strike":
			t.solar_t += dt
			# slow tracking: the locked enemy while it lives and is in the zone, else the crowd in the zone
			var inside := solar_in_zone(t)
			var goal := Vector2.INF
			var lock = t.solar_lock
			if lock != null and solar_ok(lock) and inside.has(lock):
				goal = Vector2(lock.x, lock.y)
			elif inside.size():
				var c := Vector2.ZERO
				for e in inside:
					c += Vector2(e.x, e.y)
				goal = c / inside.size()
			if goal != Vector2.INF:
				var d := goal - Vector2(t.solar_x, t.solar_y)
				var step := SOLAR_TRACK * dt
				if d.length() <= step:
					t.solar_x = goal.x
					t.solar_y = goal.y
				else:
					var n := d.normalized() * step
					t.solar_x += n.x
					t.solar_y += n.y
			# damage ticks on everything in the zone
			t.solar_tick += dt
			while t.solar_tick >= SOLAR_TICK:
				t.solar_tick -= SOLAR_TICK
				for e in solar_in_zone(t):
					apply_hit(t, e, solar_dps(t) * SOLAR_TICK_DMG * SOLAR_TICK)
			# end of the strike: never before SOLAR_MIN; then when the zone is empty, or the priority target changed
			if t.solar_t >= SOLAR_MIN:
				inside = solar_in_zone(t)
				var lock_ok: bool = lock != null and solar_ok(lock) and inside.has(lock)
				if inside.is_empty() or not lock_ok or p != lock:
					t.solar_state = ""
					fx_add({ k = "solar_end", tw = t, x = t.solar_x, y = t.solar_y, t = 0.4, quiet = true })
					if p != null:
						_solar_start_charge(t, p)
		_:
			if p != null:
				_solar_start_charge(t, p)



## A merge tower drawn from its own model fires at the shot moment of its fire clip (tower.json "shot_time"), so a
## charge-up shows before the shot leaves (the Bombard's plasma charge). 0 for everything else.
func merge_lead(t: Tower) -> float:
	if not t.hybrid:
		return 0.0
	var spec := MergeArt.resolve(t)
	if spec.is_empty():
		return 0.0
	return maxf(0.0, float((spec.cfg as Dictionary).get("shot_time", 0.0))) * merge_clip_k(t)


## A merge that shoots more often than its fire clip is long (an upgraded Rime Cannon fires every 0.44 s; its clip is
## 0.85 s) plays the clip faster, by 1/k, so each charge finishes before the next one starts. Its shot moment moves
## up with it (merge_lead). 1 when the clip fits.
func merge_clip_k(t: Tower) -> float:
	if not t.hybrid:
		return 1.0
	var spec := MergeArt.resolve(t)
	if spec.is_empty():
		return 1.0
	var ft := float((spec.cfg as Dictionary).get("fire_time", 0.0))
	if ft <= 0:
		return 1.0
	return clampf(0.92 * t.rate * S.mod_tower_rate / ft, 0.25, 1.0)


func overclocked(t: Tower) -> bool:
	return S.overclock_t > 0 and S.overclock_at.distance_to(t.pos()) <= S.hero.ab.r


func near_aura(t: Tower) -> bool:
	var h := S.hero
	return h.ko <= 0 and h.pos().distance_to(t.pos()) <= h.aura_range


## The Oracle's aura covers exactly its build range: anything that grows one grows the other.
func sync_aura(h: Hero) -> void:
	if h.cls == "oracle":
		h.aura_range = maxf(h.aura_range, h.build_range)
		h.build_range = h.aura_range


func cores_for(type: String) -> int:
	if type == "tyrant" and S.map.scene.tyrant_cores:
		return S.map.scene.tyrant_cores
	return BOSS_CORES.get(type, 0)


## force_half: an unslowable enemy still takes half of it (Absolute Zero).
func slow_enemy(e: Enemy, amt: float, dur := 1.6, force_half := false) -> void:
	if has_tough("unslow"):
		return # Unshakable: no slow works at all this wave
	if e.unslow:
		if not force_half:
			return
		amt *= 0.5
	e.slow = minf(0.85, maxf(e.slow, (amt + S.mod_slow) * (0.5 if e.steady else 1.0)))
	e.slow_t = maxf(e.slow_t, dur if dur else 1.6)


func seg_dist(px: float, py: float, z: Dictionary) -> float:
	var vx: float = z.x2 - z.x1
	var vy: float = z.y2 - z.y1
	var l := vx * vx + vy * vy
	if l == 0:
		l = 1
	var k := clampf(((px - z.x1) * vx + (py - z.y1) * vy) / l, 0, 1)
	return hyp(px - z.x1 - k * vx, py - z.y1 - k * vy)


# ---------- combat ----------
## Armor: % damage taken off, capped. Shieldbearers add to it; Sunder, Armor Break and shred (Frost Brittle, supers,
## Expose) cut it. Brittle itself only makes the enemy take more damage (see damage()).
## pen: the share of the armor the hit ignores (the hero's armor penetration, Hero.pen_cut).
func armor_of(e: Enemy, src, pen := 0.0) -> float:
	var a := e.armor + e.aura_armor - (e.brk if e.brk_t > 0 else 0.0) - (e.shred if e.shred_t > 0 else 0.0)
	if src is Tower:
		a -= src.sunder + (src.buff.sunder if src.buff else 0.0)
	return clampf(a, 0, R.boss_armor_cap if e.boss else R.armor_cap) * (1.0 - pen)


## src: the Tower that dealt it, or null for the hero and spells.
## pierce: 0 normal, 1 ignores armor (burns, zones, executes), 2 = Hex Brand pulse (ignores armor and doesn't feed the brand).
## crit: a critical hit, shown as a number popping up over the enemy. pen: the share of armor it ignores.
func damage(e: Enemy, amt: float, src = null, pierce := 0, crit := false, pen := 0.0) -> void:
	if e.dead:
		return
	var tw: bool = src is Tower
	if has_debuff("lonetower"):
		# Lone Tower: only the picked tower hurts enemies (the others still slow, stun and debuff)
		if not tw:
			return
		var lp := lone_pick()
		if lp == null:
			S.lone_tower = src
			lp = src
		if src != lp:
			return
		amt *= R.lone_pick_dmg
	amt *= 1 + (e.mark if e.mark_t > 0 else 0.0) + (e.brittle if e.brittle_t > 0 else 0.0) + (e.spot if e.spot_t > 0 and tw else 0.0) + (S.mod_boss_dmg if e.boss and tw else 0.0) + vuln_of(e, tw)
	if tw and src.curse_t > 0:
		amt *= 1 - src.curse_dmg
	if not pierce:
		amt *= 1 - armor_of(e, src, pen)
	var dealt := minf(amt, e.hp)
	if crit:
		fx_add({ k = "num", x = e.x + randf_range(-8, 8), y = e.y, text = UiText.f0(amt), color = 0xffd36e, t = 1.3, r = e.r })
	if pierce != 2:
		e.taken += dealt
	if tw:
		src.dmg_wave += dealt
		src.dmg_total += dealt
	elif S.ws:
		S.ws.hero_dmg += dealt
	# everything that hurt this enemy gets a takedown when it dies; whatever lands the final hit also gets the kill
	if dealt > 0:
		e.hit_by[src if tw else "hero"] = true
	e.hp -= amt
	if _fire_ctx and not tw and amt > 0 and e.hp > 0:
		fire_burn(e)
	var h := S.hero
	if not tw and h.lifesteal and dealt > 0 and h.ko <= 0:
		h.hp = minf(h.max_hp, h.hp + dealt * h.lifesteal)
	if e.hp <= 0:
		var spill := -e.hp
		_kill(e, src)
		# Overkill: what a hero hit had left over moves on to the nearest enemy
		if not tw and h.overkill and spill > 1 and not _spilling:
			var next: Enemy = null
			for o in in_range(e.x, e.y, 120):
				if not o.dead and (next == null or hyp(o.x - e.x, o.y - e.y) < hyp(next.x - e.x, next.y - e.y)):
					next = o
			if next:
				_spilling = true
				line(e.x, e.y, next.x, next.y, 0xff8a3d, 0.15, 2)
				damage(next, spill, null, 1)
				_spilling = false


func _kill(e: Enemy, src) -> void:
	e.dead = true
	var h := S.hero
	if e.flag:
		S.quest_drop = { x = e.x, y = e.y }
		ring(e.x, e.y, 60, FLAG_COLOR, 0.8, true)
		say("The flag bearer dropped a quest! Send your hero to pick it up.")
		sfx("level")
	var by_hero: bool = not (src is Tower)
	# Second Wind (Hero Shrine): a kill by the hero's ability takes time off its cooldown, up to 3s a cast
	if by_hero and _ab_ctx != null and sb("refund") > 0 and _ab_ctx.left > 0:
		var back := minf(sb("refund"), _ab_ctx.left)
		_ab_ctx.left -= back
		h.ab.t = maxf(0.0, h.ab.t - back)
	# Bounty Sigil and War Tithe add a share of the enemy's own gold, so they grow with the game instead of doubling it early.
	var g: float = 0.0 if has_debuff("poor") else e.gold * (S.mod_gold + (h.bounty if by_hero else 0.0) + h.tithe)
	if not by_hero and src.buff and src.buff.gold:
		g *= 1 + src.buff.gold
	if not by_hero and src.buff and src.buff.rush and randf() < 0.08:
		S.coins.append({ x = e.x, y = e.y, t = 0.0 })
	if S.heroics.get("goldrush", 0) and randf() < 0.08 * S.heroics.goldrush:
		g += 15
		ring(e.x, e.y, 14, 0xf2c14e, 0.5, true)
	S.gold += g
	h.xp += e.gold * (1 + h.xp_gain)
	if S.ws:
		S.ws.kills += 1
		S.ws.gold += g
	if by_hero:
		S.kills.hero += 1
	else:
		src.kills += 1
		for k in src.base_types():
			S.kills.towers[k] = S.kills.towers.get(k, 0) + 1
		# support mastery: kills by towers the hero is boosting (inside its aura or its field)
		if hero_cat() == "support" and (near_aura(src) or overclocked(src)):
			S.assists += 1
	for u in e.hit_by:
		if u is String:
			S.takedowns.hero += 1
			continue
		u.takedowns += 1
		if S.towers.has(u):
			for k in u.base_types():
				S.takedowns.towers[k] = S.takedowns.towers.get(k, 0) + 1
	if e.split:
		for i in e.split:
			spawn("runner", maxf(0, e.d - 8 + 16 * i), e.lane)
	if e.hex_t > 0 and e.hex_nova:
		var boom := e.taken * e.hex_nova
		ring(e.x, e.y, 80, 0xb07cff, 0.45, true)
		for o in in_range(e.x, e.y, 80):
			damage(o, boom, e.hex_src, 2)
	if e.boss:
		S.boss_kills += 1
		S.cores += cores_for(e.type)
		ring(e.x, e.y, 80, 0xff6fd8, 0.9, true)
		do_shake(0.012, 350)
	# tanks heal only from their own takedowns: enemies they hit or were holding when it died
	if h.siphon and h.ko <= 0 and (hero_cat() != "defensive" or e.hit_by.has("hero") or e.blocked):
		h.hp = minf(h.max_hp, h.hp + h.siphon)
	if by_hero:
		if h.momentum:
			h.mom_stacks = mini(10, h.mom_stacks + 1)
			h.mom_t = 4
		if h.od_t > 0 and h.ab.bloodrush and h.od_bonus < 4:
			h.od_t += 0.4
			h.od_bonus += 0.4
		if special_on("oneshot") and h.brace:
			h.brace_t = maxf(h.brace_t, h.brace * 0.5)
		if special_on("dancer"):
			h.dance_kills += 1
			if h.dance_kills % 8 == 0:
				later(0.05, func(): if S.hero.ko <= 0: cast_ability(true))
	while h.xp >= h.next:
		level_hero(h)
	sfx("kill")
	if not by_hero:
		if src.loot:
			S.gold += src.loot
		if src.leech and h.ko <= 0:
			h.hp = minf(h.max_hp, h.hp + src.leech)
			h.xp += 1
		if src.death_blast:
			ring(e.x, e.y, 55, 0xff8a3d, 0.25, true)
			for o in in_range(e.x, e.y, 55):
				damage(o, e.max * src.death_blast, src)
	if e.boss:
		var n := cores_for(e.type)
		if e.type != "tyrant":
			S.pending_heroic += 1
		say(e.data.name + " defeated! +" + str(n) + " Boss Core" + ("s" if n > 1 else "") + (" and a heroic power." if e.type != "tyrant" else "."))
	ring(e.x, e.y, e.r + 6, e.color, 0.3)


func level_hero(h: Hero) -> void:
	h.xp -= h.next
	h.lvl += 1
	h.next = roundf(h.next * R.hero_xp_growth)
	S.pending_levels += 1
	var code = R.get("level_" + h.data.category)
	if code is String:
		Fx.run(code, { h = h, run = S })


## A timed "takes +amt damage" debuff under `key` (Static Charge, Phase Lock, Crushing Tide): the stronger one per key
## counts, and towers_only ones only add to tower damage.
func add_vuln(e: Enemy, key: String, amt: float, dur: float, towers_only := true) -> void:
	var v = e.vulns.get(key)
	if v and v.t > 0 and v.amt > amt:
		v.t = maxf(v.t, dur)
		return
	e.vulns[key] = { amt = amt, t = dur if not v or v.amt < amt else maxf(v.t, dur), tw = towers_only }


func vuln_of(e: Enemy, tw: bool) -> float:
	var sum := 0.0
	for k in e.vulns:
		var v: Dictionary = e.vulns[k]
		if v.t > 0 and (tw or not v.tw):
			sum += v.amt
	return sum


## A tower burn on `e`: dps for 2s, up to BURN_STACKS stacks per source tower (a new one replaces the weakest).
func add_burn(e: Enemy, dps: float, src) -> void:
	var mine := []
	for b in e.burns:
		if b.src == src:
			mine.append(b)
	if mine.size() >= BURN_STACKS:
		var low: Dictionary = mine[0]
		for b in mine:
			if b.dps < low.dps or b.dps == low.dps and b.t < low.t:
				low = b
		if low.dps > dps:
			return
		e.burns.erase(low)
	e.burns.append({ dps = dps, t = 2.0, src = src })


func is_burning(e: Enemy) -> bool:
	return e.burn_t > 0 or not e.burns.is_empty()


## Cuts `amt` armor for `dur` seconds (the stronger cut wins, the timer only grows).
func shred_enemy(e: Enemy, amt: float, dur: float) -> void:
	e.shred = maxf(e.shred if e.shred_t > 0 else 0.0, amt)
	e.shred_t = maxf(e.shred_t, dur)


const FROST_CHILL := 0.1 # enemies a Frost Pylon (or a merge with one) hits take this much more damage from towers


## One hit from a tower. aura_slow: the Oracle's Chilling Presence for towers in its aura.
func apply_hit(t: Tower, e: Enemy, dmg: float, frz := false, aura_slow := 0.0) -> void:
	if t.shatter and e.stun_t > 0:
		dmg *= 1 + t.shatter
	if t.crush and (e.stun_t > 0 or e.blocked or e.taunt_t > 0):
		dmg *= 1 + t.crush
	var pierce := 0
	if t.execute and not e.boss and (e.hp - dmg) / e.max <= t.execute:
		dmg = e.hp + 1
		pierce = 1
	if t.boss_bonus and e.boss:
		dmg *= 1 + t.boss_bonus
	if t.frostfire and e.slow_t > 0:
		add_burn(e, dmg * t.frostfire / 2, t)
	if t.frostfire and is_burning(e):
		slow_enemy(e, minf(0.5, t.frostfire / 3), 1)
	if S.mod_all_slow:
		slow_enemy(e, S.mod_all_slow, 1.2)
	if S.mod_all_burn:
		e.burn_dps = maxf(e.burn_dps, dmg * S.mod_all_burn / 2)
		e.burn_t = 2
		e.burn_src = t
	damage(e, dmg, t, pierce)
	if t.slow:
		slow_enemy(e, t.slow, t.slow_dur)
	if t.base_types().has("frost"):
		add_vuln(e, "chill", FROST_CHILL, t.slow_dur if t.slow_dur else 1.6) # Frost's own payoff: chilled enemies take more from towers
	if t.brittle:
		e.brittle = maxf(e.brittle, t.brittle)
		e.brittle_t = maxf(e.brittle_t, t.slow_dur if t.slow_dur else 1.6)
	if t.shred:
		shred_enemy(e, t.shred, t.slow_dur if t.slow_dur else 1.6)
	if t.static_amp:
		add_vuln(e, "static", t.static_amp, 2.0)
	var hx := t.hex
	if not hx and S.sig.get("arcane", false) and t.base_types().has("arcane") and t.shots % 5 == 0:
		hx = 0.02
	if hx:
		e.hex = maxf(e.hex, hx)
		e.hex_t = 4
		e.hex_src = t
		e.hex_nova = maxf(e.hex_nova, t.hex_nova)
	if t.buff and t.buff.brk:
		e.brk = minf(0.45, (e.brk if e.brk_t > 0 else 0.0) + 0.15)
		e.brk_t = 3
	if t.mark:
		e.mark = maxf(e.mark, t.mark)
		e.mark_t = 2
		if t.mark_spread:
			for o in in_range(e.x, e.y, t.mark_spread):
				if o != e:
					o.mark = maxf(o.mark if o.mark_t > 0 else 0.0, t.mark)
					o.mark_t = maxf(o.mark_t, 2)
	if t.burn:
		add_burn(e, dmg * t.burn / 2, t)
	if frz:
		e.stun_t = maxf(e.stun_t, 0.4 if e.boss else 1.2)
	if t.hypo and not e.dead:
		e.chill += 1
		if e.chill >= t.hypo:
			e.chill = 0
			e.stun_t = maxf(e.stun_t, 0.3 if e.boss else 0.8)
			ring(e.x, e.y, e.r + 8, 0xdff6ff, 0.45, true)
			if t.cold_snap:
				for o in in_range(e.x, e.y, 70):
					if o != e:
						o.stun_t = maxf(o.stun_t, 0.2 if o.boss else 0.5)
				ring(e.x, e.y, 70, 0x9fe6ff, 0.5, true)
	if aura_slow:
		slow_enemy(e, aura_slow, 1)


## Shots fly in game time, so the hit lands exactly when the projectile reaches its target.
func launch_shot(k: String, from: Vector2, target, wait: float, on_hit: Callable, src = null) -> void:
	if S.proj.size() >= 300:
		on_hit.call()
		return
	S.proj.append({ k = k, x = from.x, y = from.y, x0 = from.x, y0 = from.y, target = target, x1 = target.x, y1 = target.y, t = 0.0, T = 0.0, u = 0.0,
		wait = wait, on_hit = on_hit, src = src, done = false })


func move_shots(dt: float) -> void:
	for p in S.proj:
		if p.wait > 0:
			p.wait -= dt
			if p.wait > 0:
				continue
		if not p.T:
			p.T = maxf(0.05, hyp(p.target.x - p.x0, p.target.y - p.y0) / SHOT_SPEED)
		p.t += dt
		if not p.target.dead:
			p.x1 = p.target.x
			p.y1 = p.target.y
		var u := minf(1.0, p.t / p.T)
		p.u = u
		p.x = p.x0 + (p.x1 - p.x0) * u
		p.y = p.y0 + (p.y1 - p.y0) * u
		if u >= 1:
			p.done = true
			p.on_hit.call()
	S.proj = S.proj.filter(func(p): return not p.done)


func fire(t: Tower, targets: Array, mult := 1.0) -> void:
	var h := S.hero
	var oc := overclocked(t)
	t.shots += 1
	if not t.lob:
		t.shot_at = S.time
	t.fired_at = S.time
	t.hit_at = Vector2(targets[0].x, targets[0].y) if targets.size() else null
	var dmg := t.dmg * mult * S.mod_tower_dmg * tower_mode_mul()
	var aura := h.aura > 0 and near_aura(t)
	if aura:
		dmg *= 1 + h.aura * (1 + sb("aura"))
	if t.buff:
		dmg *= 1 + t.buff.dmg
		if t.buff.overdrive and randf() < 0.1:
			dmg *= 3
	if t.surge and t.shots % int(t.surge) == 0:
		dmg *= 3
	var over := t.overload > 0 and t.shots % 10 == 0
	if over:
		dmg *= 1 + t.overload
	var big := t.orbital > 0 and t.shots % int(t.orbital) == 0
	var frz := t.freeze > 0 and t.shots % int(t.freeze) == 0
	if t == S.drained:
		dmg *= 0.5
	if not t.beam:
		sfx("boom" if t.splash else "shot")
	var aslow := h.aura_slow if aura else 0.0
	var art := is_sprite_tower(t)
	var nova := false
	if t.star:
		t.star_n += 1
		nova = t.star_n % maxi(1, int(rime_cfg(t, "nova_every", STAR_NOVA_EVERY))) == 0
		if nova:
			t.nova_at = t.shot_at
	for target in targets:
		var d := dmg
		if t.cryo_lance:
			# the chill builds a step a tick on the enemy the beam holds; a new enemy starts cold
			if t.last_target != target:
				t.stacks = 0.0
				t.last_target = target
			t.stacks = minf(t.ramp_max, t.stacks + 1.0)
		if t.arc_lance:
			# the static meter is built in arc_lance_tick (fill grows with the lock time); no damage ramp
			pass
		elif t.ramp:
			if t.last_target == target:
				t.stacks = minf(t.ramp_max if t.ramp_max else 5.0, t.stacks + (2 if t.beam and S.sig.get("laser", false) else 1) * (1 + t.heat_gain))
			else:
				t.stacks = floorf(t.stacks * t.retain_pct) if t.retain else 0.0
				t.last_target = target
			d *= 1 + t.ramp * t.stacks
			if t.stacks >= t.ramp_max:
				if t.melt:
					d *= 1.5
				if t.phase_lock and target is Enemy:
					add_vuln(target, "phase", t.phase_lock, 1.0)
		var splash := t.splash * (2 if big else 1)
		if big:
			d *= 3
		# Everything the shot does happens when it lands: sprite towers fire a projectile and the hit waits for it.
		var land := func(): _land(t, target, d, splash, big, frz, over, oc, aslow, art)
		var lead := merge_lead(t) if not art and not t.beam and not t.lob else 0.0
		if lead > 0:
			# a merge model charges first: the shot leaves, and lands, at its fire clip's shot moment
			if t.thunder and target == targets[0]:
				fx_add({ k = "thunder_charge", tw = t, secs = lead, pw = ion_power(d), t = lead, quiet = true })
			if t.ava and target == targets[0]:
				fx_add({ k = "ava_charge", tw = t, secs = lead, pw = ion_power(d), t = lead, quiet = true })
			later(lead, func():
				if not S.towers.has(t):
					return
				if t.radial_chain and target is Enemy:
					ion_shell(t, target, d, splash, big, frz, over, oc, aslow)
				elif t.cryo and target is Enemy:
					cryo_ball(t, target, d, splash, big, frz, over, oc, aslow)
				elif t.thunder and target is Enemy:
					thunder_ball(t, target, d, splash, big, frz, over, oc, aslow)
				elif t.ava and target is Enemy:
					ava_boulder(t, target, d, splash, big, frz, over, oc, aslow)
				elif t.glyph and target is Enemy:
					glyph_shell(t, target, d, splash, big, frz, over, oc, aslow)
				elif t.stormsaw and target is Enemy:
					stormsaw_throw(t, target, d, frz, aslow)
				elif t.ripper and target is Enemy:
					ripper_throw(t, target, d, frz, aslow)
				elif t.cutter and target is Enemy:
					cutter_launch(t, target, d, frz, aslow)
				elif t.rime and target is Enemy:
					rime_shard(t, target, d, d / maxf(0.01, mult), splash, big, frz, over, oc, aslow)
				elif t.star and target is Enemy:
					star_bolt(t, target, d, splash, big, frz, over, oc, aslow, nova)
				else:
					line(t.x, t.y, target.x, target.y, t.color, 0.12, 3, { tw = t })
					land.call())
			continue
		if not art and t.beam and not t.lance:
			line(t.x, t.y, target.x, target.y, Color.WHITE if t.stacks >= t.ramp_max else t.color, 0.22, 2 + t.stacks * 0.2, { tw = t })
		elif not art and not t.lob and not t.glyph and not t.stormsaw and not t.ripper and not t.cutter:
			line(t.x, t.y, target.x, target.y, t.color, 0.12, 3 if t.hybrid else 2, { tw = t })
		if t.glyph and not art and target is Enemy:
			# Glyph Mortar: the lobbed rune shell (it blasts, leaves a rune, and the rune echoes)
			glyph_shell(t, target, d, splash, big, frz, over, oc, aslow)
		elif t.stormsaw and not art and target is Enemy:
			# Storm Saw: the charged saw is flung; it cuts and zaps the target, ricochets, and comes home
			stormsaw_throw(t, target, d, frz, aslow)
		elif t.ripper and not art and target is Enemy:
			# Rime Ripper: the frozen saw is thrown down a straight line, out to full range and back along it
			ripper_throw(t, target, d, frz, aslow)
		elif t.cutter and not art and target is Enemy:
			# Prism Cutter: a big light saw is launched; it homes in on the target and keeps cutting it
			cutter_launch(t, target, d, frz, aslow)
		elif art and not t.beam and not t.lob and not (target is Dictionary):
			launch_shot(t.type, t.pos(), target, fire_lead(t), land, t)
		else:
			land.call()
	if oc and h.ab.prism_f:
		var extra = null
		for e in in_range(t.x, t.y, t_range(t)):
			if not targets.has(e):
				extra = e
				break
		if extra:
			apply_hit(t, extra, dmg * 0.7, false, aslow)
			line(t.x, t.y, extra.x, extra.y, 0xff6fd8, 0.15, 3)


## Cryo Lance, after each beam tick's hit: the enemy is slowed more the fuller the chill (CRYO_SLOW_MIN..MAX; the
## usual slow rules: Unshakable blocks it, unslowable and steady enemies take less or none). At full chill it freezes
## solid (unless it can't be slowed or stunned), takes CRYO_BONUS more from all towers while frozen, and the beam jumps.
func cryo_lance_tick(t: Tower, e: Enemy) -> void:
	if e.dead:
		return
	var chill := lance_heat(t)
	slow_enemy(e, lerpf(CRYO_SLOW_MIN, CRYO_SLOW_MAX, chill), 0.6)
	if t.stacks >= t.ramp_max:
		cryo_lance_freeze(t, e)


func cryo_can_freeze(e: Enemy) -> bool:
	return not e.unslow and not e.unstun and not has_tough("unslow")


func cryo_lance_freeze(t: Tower, e: Enemy) -> void:
	var froze := cryo_can_freeze(e)
	var dur := 0.0
	if froze:
		dur = CRYO_FREEZE * (CRYO_BOSS if e.boss else 1.0)
		e.stun_t = maxf(e.stun_t, dur)
		add_vuln(e, "cryo", CRYO_BONUS, dur)
	t.cryo_freeze_at = S.time
	fx_add({ k = "cryo_freeze", tw = t, x = e.x, y = e.y, e = e, dur = dur, froze = froze, boss = e.boss, t = maxf(0.5, dur), quiet = true })
	cryo_lance_jump(t, e)


## The beam jumps: to the next enemy in range in the tower's own order, not the one it just froze (unless it is the
## only one). No charge on the jump (the beam stays on); the chill starts again on the new enemy.
func cryo_lance_jump(t: Tower, e: Enemy) -> void:
	t.cryo_skip = e
	var list := in_range(t.x, t.y, t_range(t))
	sort_targets(t, list)
	var nxt = null
	for o in list:
		if o != e:
			nxt = o
			break
	t.cryo_lock = nxt if nxt != null else e
	if nxt != null:
		fx_add({ k = "cryo_jump", tw = t, x = e.x, y = e.y, e = e, to = nxt, t = 0.35, quiet = true })
	t.stacks = 0.0
	t.last_target = t.cryo_lock
## Arc Lance: the enemy the beam holds. Kept while it lives and stays in range; otherwise the tower's own order.
func arc_pick(t: Tower, list: Array):
	if t.arc_lock != null and list.has(t.arc_lock):
		return t.arc_lock
	return list[0] if list.size() else null


## Arc Lance's static fill speed: 1 + ARC_LOCK_GAIN per second locked on the same enemy, up to ARC_LOCK_MAX.
func arc_fill_speed(t: Tower) -> float:
	return minf(ARC_LOCK_MAX, 1.0 + ARC_LOCK_GAIN * t.arc_lock_t)


func arc_branches(t: Tower) -> int:
	return mini(ARC_BRANCH_MAX, ARC_BRANCHES + t.arc_extra)


## A nearby enemy the discharge may branch to: alive, not the locked target, and not untargetable / underground
## (those flags are reserved: current main has none, but a branch must never pick one if they're added).
func arc_can_branch(from: Enemy, o: Enemy) -> bool:
	if o == null or o == from or o.dead or o.fake:
		return false
	if o.get("untargetable") or o.get("underground"):
		return false
	if o.get_meta("untargetable", false) or o.get_meta("underground", false):
		return false
	return true


## The nearest arc_branches() enemies within ARC_BRANCH_R of the locked target, the ones the discharge actually hits.
func arc_branch_targets(t: Tower, e: Enemy) -> Array:
	var near := in_range(e.x, e.y, ARC_BRANCH_R).filter(func(o): return arc_can_branch(e, o))
	near.sort_custom(func(p, q): return hyp(p.x - e.x, p.y - e.y) < hyp(q.x - e.x, q.y - e.y))
	return near.slice(0, arc_branches(t))


## Arc Lance, after each beam tick's hit: the static meter builds on the locked enemy (faster the longer the lock), and
## when it fills a lightning bolt bursts from that enemy and branches to up to arc_branches() nearby enemies.
func arc_lance_tick(t: Tower, e: Enemy, d: float) -> void:
	if t.arc_meter_on != e:
		# a new locked enemy: its static starts from 0
		t.arc_meter_on = e
		t.stacks = 0.0
	t.last_target = e
	t.stacks = minf(t.ramp_max, t.stacks + arc_fill_speed(t) * (1.0 + t.heat_gain))
	if t.stacks >= t.ramp_max - 1e-4:
		arc_discharge(t, e, d)


func arc_discharge(t: Tower, e: Enemy, d: float) -> void:
	t.stacks = 0.0
	t.arc_discharge_at = S.time
	# only real, hittable nearby enemies — one bolt and one hit each, never a random or empty-space fork
	var to: Array = arc_branch_targets(t, e)
	if not e.dead:
		apply_hit(t, e, d * ARC_DISCHARGE, false, 0.0)
	for o in to:
		apply_hit(t, o, d * ARC_BRANCH_PCT, false, 0.0)
	fx_add({ k = "arc_discharge", tw = t, x = e.x, y = e.y, e = e, to = to, lock = t.arc_lock_t, t = 0.4, quiet = true })


## Prism Lance's arcane sparks off one beam tick: up to spark_n enemies (one more at half heat, and Prism Split's
## extra targets on top) within spark_r of the target, nearest first, each take spark_pct of the tick's damage at
## once. The board draws them flying there (an fx "sparks" entry).
func lance_sparks(t: Tower, target, d: float, hits: Array, aslow: float) -> void:
	var heat := lance_heat(t)
	var n := int(t.spark_n) + (1 if heat >= 0.5 else 0) + int(round(t.prism))
	if n <= 0 or t.spark_pct <= 0:
		return
	var near := in_range(target.x, target.y, t.spark_r).filter(func(o): return o != target and not hits.has(o))
	near.sort_custom(func(p, q): return hyp(p.x - target.x, p.y - target.y) < hyp(q.x - target.x, q.y - target.y))
	near = near.slice(0, n)
	if near.is_empty():
		return
	for o in near:
		apply_hit(t, o, d * t.spark_pct, false, aslow)
	fx_add({ k = "sparks", tw = t, x = target.x, y = target.y, e = target, to = near.duplicate(), heat = heat, t = 0.3, quiet = true })


## Fusion Torch, after each beam tick's hit: every TORCH_POP_EVERY'th tick a small blast pops on the target; at full
## heat the overheat flare (a big blast, and a burning plasma pool under it), then the heat resets. The board draws
## them from the "torch_pop" and "torch_flare" fx and vents the model's steam (Tower.torch_flare_at).
func torch_tick(t: Tower, target, d: float, aslow: float) -> void:
	t.torch_n += 1
	var pw := ion_power(d)
	if t.stacks >= t.ramp_max:
		var r := t.torch_r * TORCH_FLARE_R
		for e in in_range(target.x, target.y, r):
			apply_hit(t, e, d * TORCH_FLARE_MUL, false, aslow)
		# the pool: one zone of this tower's (its own zones never stack on an enemy), from its plain damage per second
		var z := zone({ x = target.x, y = target.y, r = t.torch_r * TORCH_POOL_R, t = TORCH_POOL_T,
			dps = t.dmg * S.mod_tower_dmg / maxf(0.05, t.rate) * TORCH_POOL_DPS, color = col(0xff8a3d), src = t, quiet = true })
		fx_add({ k = "torch_flare", tw = t, x = target.x, y = target.y, r = r, pw = pw * 1.3, zone = z, t = 0.8, quiet = true })
		do_shake(0.006, 160)
		sfx("boom")
		t.stacks = 0.0
		t.torch_n = 0
		t.torch_flare_at = S.time
	elif t.torch_n % TORCH_POP_EVERY == 0:
		for e in in_range(target.x, target.y, t.torch_r):
			apply_hit(t, e, d * TORCH_POP_PCT, false, aslow)
		fx_add({ k = "torch_pop", tw = t, x = target.x, y = target.y, r = t.torch_r, pw = pw, t = 0.4, quiet = true })


## Ion Storm: at its fire clip's shot moment a shell leaves the barrel straight up, then falls on where the target
## will be (led along the path like the mortar's shells) and blasts there, throwing lightning outward. The board
## draws it from the "ion_shell" and "ion_blast" fx; the game owns the timing and the damage.
const ION_FLIGHT := 0.6
const ION_FORK_TRAVEL := 0.06 # a fork's bolt reaches its enemy this long after the blast (IonStormFX.FORK_TRAVEL)
const ION_FORK_STAGGER := 0.02 # and each next fork a little later
func ion_flight(t: Tower) -> float:
	var spec := MergeArt.resolve(t)
	return maxf(0.2, float((spec.cfg as Dictionary).get("shell_flight", ION_FLIGHT))) if not spec.is_empty() else ION_FLIGHT


func ion_power(d: float) -> float:
	return clampf(d / 72.0, 0.75, 1.5)


func ion_shell(t: Tower, e: Enemy, d: float, splash: float, big: bool, frz: bool, over: bool, oc: bool, aslow: float) -> void:
	var T := ion_flight(t)
	var lead := 0.0 if e.dead or e.stun_t > 0 or e.blocked else e.speed * (1 - e.slow) * T
	var p := pos_at(minf(S.map.path_len, e.d + lead), e.lane)
	t.hit_at = p
	fx_add({ k = "ion_shell", tw = t, x = p.x, y = p.y, flight = T, pw = ion_power(d), t = T + 0.05, quiet = true })
	later(T, func():
		if not S.towers.has(t):
			return
		_land(t, { x = p.x, y = p.y, d = -1.0, dead = false, fake = true }, d, splash, big, frz, over, oc, aslow, false)
		do_shake(0.004, 110))


## Rimeshard: each volley throws 1 + multi ice shards (3 to start, up to 6 with Splintering Volley) from the crystal
## tip at shard_speed (tower.json, board px/s), one per target; with fewer enemies than shards the spare ones double up
## on the front-most (2 at most each). The volley's total is d x (1.65 + 0.2 per shard past 3), split evenly. Every
## shard slows (apply_hit) and adds a rime stack; at rime_max the enemy freezes for freeze_time (bosses 0.3x), then
## shatters for 1.2 x d and throws 3 arcane splinters (0.25 x d and +1 rime each) at the nearest enemies within 90.
## Stacks clear rime_decay s after the last one. The board draws it from the "rime_shard" and "rime_shatter" fx and
## each enemy's rime; the game owns the timing and the damage.
const RIME_SPEED := 1100.0
const RIME_MAX := 5
const RIME_DECAY := 3.0
const RIME_FREEZE := 0.6
const RIME_SHATTER := 1.2
const RIME_SPLINTERS := 3
const RIME_SPLINTER_R := 90.0
const RIME_SPLINTER := 0.25
const RIME_SPLINTER_SPEED := 520.0 # RimeshardFX.SPLINTER_SPEED
func rime_cfg(t: Tower, key: String, def: float) -> float:
	var spec := MergeArt.resolve(t)
	return float((spec.cfg as Dictionary).get(key, def)) if not spec.is_empty() else def


## Each shard's share of the shot: the volley's total, d x (1.65 + 0.2 per shard past 3), split evenly.
func rime_share(shards: int) -> float:
	return (1.65 + 0.2 * (shards - 3)) / maxf(1, shards)


## Who a volley's shards go to: one each, front-most first, then spares double up on the front-most (2 at most).
func rime_volley(targets: Array, shards: int) -> Array:
	var out := targets.slice(0, shards)
	var i := 0
	while out.size() < shards and i < targets.size():
		out.append(targets[i])
		i += 1
	return out


func rime_shard(t: Tower, e: Enemy, d: float, full: float, splash: float, big: bool, frz: bool, over: bool, oc: bool, aslow: float) -> void:
	var speed := maxf(100.0, rime_cfg(t, "shard_speed", RIME_SPEED))
	var flight := maxf(0.04, Vector2(e.x - t.x, (e.y - t.y) * 0.75 + 40.0).length() / speed)
	fx_add({ k = "rime_shard", tw = t, e = e, flight = flight, pw = clampf(full / 42.0, 0.75, 1.5), t = flight + 0.05, quiet = true })
	later(flight, func():
		if e.dead:
			return
		_land(t, e, d, splash, big, frz, over, oc, aslow, false)
		if not e.dead:
			add_rime(t, e, full))


## Starbolt (arcane+plasma): at the fire clip's shot moment a fast magenta star bolt leaves the star at bolt_speed
## (tower.json, board px/s) and bursts where it lands (the plasma splash). Every nova_every'th shot is a supernova:
## nova_dmg x damage over nova_splash x the splash radius, tiny stars falling around it, and (nova_linger > 0) a
## faint star field left behind for nova_linger s doing nova_linger_dps x the hit per second. The board draws it
## from the "star_bolt" and "star_burst" fx; the game owns the timing and the damage. (Numbers SUGGESTED.)
const STAR_SPEED := 950.0
const STAR_NOVA_EVERY := 4
const STAR_NOVA_DMG := 1.4
const STAR_NOVA_SPLASH := 1.8
const STAR_NOVA_LINGER := 1.2
const STAR_NOVA_LINGER_DPS := 0.15
func star_bolt(t: Tower, e: Enemy, d: float, splash: float, big: bool, frz: bool, over: bool, oc: bool, aslow: float, nova: bool) -> void:
	var speed := maxf(100.0, rime_cfg(t, "bolt_speed", STAR_SPEED))
	var T := maxf(0.04, Vector2(e.x - t.x, (e.y - t.y) * 0.75 + 40.0).length() / speed)
	var lead := 0.0 if e.dead or e.stun_t > 0 or e.blocked else e.speed * (1 - e.slow) * T
	var p := pos_at(minf(S.map.path_len, e.d + lead)) if lead > 0 else Vector2(e.x, e.y)
	var pw := clampf(d / 72.0, 0.75, 1.5)
	if nova:
		d *= rime_cfg(t, "nova_dmg", STAR_NOVA_DMG)
		splash *= rime_cfg(t, "nova_splash", STAR_NOVA_SPLASH)
	fx_add({ k = "star_bolt", tw = t, e = e, x = p.x, y = p.y, flight = T, pw = pw, nova = nova, t = T + 0.05, quiet = true })
	later(T, func():
		if not S.towers.has(t):
			return
		# lands on the enemy if it's still there, else where it was headed
		var at = e if not e.dead and Vector2(e.x - p.x, e.y - p.y).length() < splash + e.r else { x = p.x, y = p.y, d = -1.0, dead = false, fake = true }
		_land(t, at, d, splash, big, frz, over, oc, aslow, false)
		var linger := rime_cfg(t, "nova_linger", STAR_NOVA_LINGER) if nova else 0.0
		if linger > 0:
			zone({ x = at.x, y = at.y, r = splash * 0.75, t = linger, dps = d * rime_cfg(t, "nova_linger_dps", STAR_NOVA_LINGER_DPS), color = col(0xff6fd8), src = t, quiet = true })
		fx_add({ k = "star_burst", tw = t, x = at.x, y = at.y, r = splash, pw = pw, nova = nova, linger = linger, t = 0.6, quiet = true })
		if nova:
			do_shake(0.003, 90))


## One rime stack on e from t (a shard or a splinter); the rime_max'th freezes it.
func add_rime(t: Tower, e: Enemy, full: float) -> void:
	if e.dead or e.rime_frz > 0:
		return
	e.rime += 1
	e.rime_t = 0.0
	e.rime_src = t
	e.rime_full = full
	if e.rime >= int(rime_cfg(t, "rime_max", RIME_MAX)):
		var dur := rime_cfg(t, "freeze_time", RIME_FREEZE) * (0.3 if e.boss else 1.0)
		e.rime_frz = dur
		e.stun_t = maxf(e.stun_t, dur)


## The freeze ends: the ice shatters on e for 1.2 x the shot, and arcane splinters hop to the nearest enemies.
func rime_shatter(e: Enemy) -> void:
	var t = e.rime_src
	var full := e.rime_full
	e.rime = 0
	e.rime_t = 0.0
	e.rime_frz = 0.0
	if not (t is Tower) or not S.towers.has(t):
		return
	var near := in_range(e.x, e.y, RIME_SPLINTER_R).filter(func(o): return o != e and o.rime_frz <= 0)
	near.sort_custom(func(p, q): return hyp(p.x - e.x, p.y - e.y) < hyp(q.x - e.x, q.y - e.y))
	near = near.slice(0, RIME_SPLINTERS)
	fx_add({ k = "rime_shatter", tw = t, x = e.x, y = e.y, e = e, to = near.duplicate(), pw = clampf(full / 42.0, 0.75, 1.5), t = 0.45, quiet = true })
	apply_hit(t, e, full * RIME_SHATTER)
	for o in near:
		var flight := maxf(0.05, hyp(o.x - e.x, (o.y - e.y) * 0.75) / RIME_SPLINTER_SPEED)
		later(flight, func():
			if o.dead or o.rime_frz > 0 or not S.towers.has(t):
				return
			apply_hit(t, o, full * RIME_SPLINTER)
			if not o.dead:
				add_rime(t, o, full))


## Rime Cannon: at its fire clip's shot moment the ice-plasma ball leaves the crown at shell_speed (tower.json, board
## px/s), lands on where the target will be (led like the mortar's shells), bursts (splash, and the slow on every hit),
## and leaves a frozen patch that slows and hurts whatever walks on it, then shatters for a last burst of shards.
## The board draws it from the "cryo_ball" and "cryo_burst" fx; the game owns the timing and the damage.
const CRYO_SPEED := 650.0
const CRYO_PATCH_T := 1.6
const CRYO_PATCH_R := 0.9 # of the splash
const CRYO_PATCH_DPS := 0.2 # of the shot, per second
const CRYO_SHATTER := 0.25 # of the shot, when the patch ends
func cryo_cfg(t: Tower, key: String, def: float) -> float:
	var spec := MergeArt.resolve(t)
	return float((spec.cfg as Dictionary).get(key, def)) if not spec.is_empty() else def


func cryo_ball(t: Tower, e: Enemy, d: float, splash: float, big: bool, frz: bool, over: bool, oc: bool, aslow: float) -> void:
	var speed := maxf(100.0, cryo_cfg(t, "shell_speed", CRYO_SPEED))
	# board px: the ground is squashed by K and the ball leaves the crown, about 30 px up
	var px := func(p: Vector2) -> float: return Vector2(p.x - t.x, (p.y - t.y) * 0.75 + 30.0).length()
	var flight := maxf(0.08, px.call(e.pos()) / speed)
	var lead := 0.0 if e.dead or e.stun_t > 0 or e.blocked else e.speed * (1 - e.slow) * flight
	var p := pos_at(minf(S.map.path_len, e.d + lead), e.lane)
	flight = maxf(0.08, px.call(p) / speed)
	t.hit_at = p
	var pw := ion_power(d)
	fx_add({ k = "cryo_ball", tw = t, x = p.x, y = p.y, flight = flight, pw = pw, t = flight + 0.05, quiet = true })
	later(flight, func():
		if not S.towers.has(t):
			return
		_land(t, { x = p.x, y = p.y, d = -1.0, dead = false, fake = true }, d, splash, big, frz, over, oc, aslow, false)
		var pt := cryo_cfg(t, "patch_time", CRYO_PATCH_T)
		var z := zone({ x = p.x, y = p.y, r = splash * CRYO_PATCH_R, t = pt, dps = d * CRYO_PATCH_DPS, slow = t.slow,
			end_dmg = d * CRYO_SHATTER, vuln = t.brittle, color = col(0xe0e6ff), src = t, quiet = true })
		fx_add({ k = "cryo_burst", tw = t, x = p.x, y = p.y, r = splash, pw = pw, zone = z, t = 0.4, quiet = true }))


## Thunder Battery: three small coils charge a ball of lightning at the mortar's mouth for the whole fire clip (its
## shot_time, 0.85 s unupgraded), then the mortar fires it very fast (tower.json "bolt_speed", board px/s) on a low,
## short lob at where the target will be (led like the mortar's shells). It lands in a big blast (THUNDER_SPLASH x the
## splash) with a lightning crackle; Tesla's chain still hops on from the blast. Slower and heavier than a plain
## merge (THUNDER_RATE / THUNDER_DMG keep its DPS a bit under), with a much bigger radius. The board draws it from
## the "thunder_ball" and "thunder_blast" fx; the game owns the timing and the damage.
## SUGGESTED tuning: the multipliers below and bolt_speed / lob_k in tower.json.
const THUNDER_SPEED := 1500.0
const THUNDER_RATE := 1.8 # x the merged rate (a slower, longer charge)
const THUNDER_DMG := 1.7 # x the merged damage (DPS 1.7 / 1.8 = 0.94x, still under the 2.6x merge cap)
const THUNDER_SPLASH := 1.4 # x the merged splash (the big AoE)
func thunder_ball(t: Tower, e: Enemy, d: float, splash: float, big: bool, frz: bool, over: bool, oc: bool, aslow: float) -> void:
	var speed := maxf(200.0, cryo_cfg(t, "bolt_speed", THUNDER_SPEED))
	# board px: the ground is squashed by K and the ball leaves the mortar's mouth, about 40 px up
	var px := func(p: Vector2) -> float: return Vector2(p.x - t.x, (p.y - t.y) * 0.75 + 40.0).length()
	var flight := maxf(0.06, px.call(e.pos()) / speed)
	var lead := 0.0 if e.dead or e.stun_t > 0 or e.blocked else e.speed * (1 - e.slow) * flight
	var p := pos_at(minf(S.map.path_len, e.d + lead), e.lane)
	flight = maxf(0.06, px.call(p) / speed)
	t.hit_at = p
	var pw := ion_power(d) * (1.3 if big else 1.0)
	fx_add({ k = "thunder_ball", tw = t, x = p.x, y = p.y, flight = flight, pw = pw, t = flight + 0.05, quiet = true })
	later(flight, func():
		if not S.towers.has(t):
			return
		_land(t, { x = p.x, y = p.y, d = -1.0, dead = false, fake = true }, d, splash, big, frz, over, oc, aslow, false)
		fx_add({ k = "thunder_blast", tw = t, x = p.x, y = p.y, r = splash, pw = pw, t = 0.6, quiet = true })
		do_shake(0.005, 120))


## Avalanche Mortar: the crown crystals pour frost into the mouth while an ice boulder grows there for the whole fire
## clip (its shot_time, 1.05 s unupgraded), then the mortar lobs it on a high, heavy arc (tower.json "lob_flight" +
## distance / "lob_speed" seconds) at where the target will be (led like the mortar's shells). It shatters for the
## splash (AVA_SPLASH x the merged splash) with a heavy slow on every hit, and a snow wave rolls back UP the path
## from the impact toward spawn: AVA_WAVE_LEN px at AVA_WAVE_SPEED px/s. Every enemy the wave's front passes is pushed
## back AVA_PUSH px (wearing off like spell pushes), and slowed; bosses are only nudged (AVA_BOSS_PUSH of it), and
## anything that can't be pushed (anchored, the wave's fury, pushback_immune) is only slowed. Rolling Avalanche (its
## own path, "avalanche") makes the wave longer and stronger. It trades damage for control: slower shots
## (AVA_RATE), and AVA_TRADE x the capped damage. The board draws it from the "ava_charge", "ava_boulder",
## "ava_shatter" and "ava_wave" fx; the game owns the timing, the damage and the pushes.
## SUGGESTED tuning: everything below, and lob_flight / lob_speed / lob_k in tower.json.
const AVA_RATE := 2.0 # x the merged rate (a long charge: 0.9 s -> 1.8 s at level 1)
const AVA_SPLASH := 1.15 # x the merged splash (min 60 first)
const AVA_TRADE := 0.8 # x the damage after the DPS cap: 80% of a plain merge's DPS, paid for the slow and the push
const AVA_SLOW := 0.5 # the shatter's heavy slow (on top of Frost's own slow on the hit; the stronger one wins)
const AVA_SLOW_T := 2.2
const AVA_WAVE_LEN := 110.0 # px of path the wave rolls back over, x (1 + ava_roll)
const AVA_WAVE_SPEED := 300.0
const AVA_PUSH := 36.0 # px each enemy is pushed back, x (1 + 0.8 x ava_roll), worn like spell pushes
const AVA_PUSH_T := 0.25 # the push plays out over this long
const AVA_BOSS_PUSH := 0.15 # bosses: this share of the push, as a nudge
const AVA_WAVE_SLOW := 0.3
const AVA_WAVE_SLOW_T := 1.5


## Glyph Mortar (arcane+mortar): the petals open and the rune glyphs light up one by one while it charges (over its
## cooldown, drawn on the model by GlyphMortarCharge). At the end of the charge it lobs a rune shell (tower.json
## "lob_flight" + distance / "lob_speed" seconds) at where the target will be. The shell blasts on impact
## (GLYPH_IMPACT x the shot) and leaves a magenta rune circle on the ground. GLYPH_ECHO_DELAY s later the rune
## detonates again (the echo blast, GLYPH_ECHO x the shot), and every enemy caught in the echo is marked with a glyph:
## it takes GLYPH_MARK more damage from all towers for GLYPH_MARK_T s. It charges longer than a plain merge (GLYPH_RATE)
## so the charge-up is visible, and trades a little damage below the cap (GLYPH_TRADE) for the mark.
## The parents' chain, echo, cluster, mark, burn, heat ramp, hex, orbital, surge, nova, storm, overload and pierce are stripped: the blast, the echo and the mark are the whole design.
## SUGGESTED tuning: everything below, and lob_flight / lob_speed / lob_k in tower.json.
const GLYPH_RATE := 3.0 # x the merged rate (0.5 s -> 1.5 s at level 1: a visible charge-up)
const GLYPH_SPLASH := 65.0 # px radius of the impact blast and of the rune circle / echo
const GLYPH_IMPACT := 0.6 # x the shot at the impact blast
const GLYPH_ECHO := 0.4 # x the shot at the echo blast
const GLYPH_ECHO_DELAY := 1.0 # s between the impact and the echo
const GLYPH_MARK := 0.2 # enemies caught in the echo take +20% from all towers
const GLYPH_MARK_T := 3.0 # s the glyph mark lasts
const GLYPH_TRADE := 0.9 # x the capped damage


func glyph_shell(t: Tower, e: Enemy, d: float, splash: float, big: bool, frz: bool, over: bool, oc: bool, aslow: float) -> void:
	var base := maxf(0.2, cryo_cfg(t, "lob_flight", 0.5))
	var speed := maxf(200.0, cryo_cfg(t, "lob_speed", 900.0))
	var px := func(p: Vector2) -> float: return Vector2(p.x - t.x, (p.y - t.y) * 0.75).length()
	var flight: float = base + px.call(e.pos()) / speed
	var lead: float = 0.0 if e.dead or e.stun_t > 0 or e.blocked else e.speed * (1 - e.slow) * flight
	var p := pos_at(minf(S.map.path_len, e.d + lead), e.lane)
	flight = base + px.call(p) / speed
	t.hit_at = p
	var r := maxf(splash, GLYPH_SPLASH) * (2.0 if big else 1.0)
	var pw := ion_power(d)
	fx_add({ k = "glyph_shell", tw = t, x = p.x, y = p.y, flight = flight, pw = pw, t = flight + 0.05, quiet = true })
	later(flight, func():
		if not S.towers.has(t):
			return
		glyph_blast(t, p, r, d * GLYPH_IMPACT, frz, aslow)
		fx_add({ k = "glyph_blast", tw = t, x = p.x, y = p.y, r = r, pw = pw, t = 0.6, quiet = true })
		fx_add({ k = "glyph_rune", tw = t, x = p.x, y = p.y, r = r, secs = GLYPH_ECHO_DELAY, t = GLYPH_ECHO_DELAY + 0.05, quiet = true })
		do_shake(0.005, 120)
		later(GLYPH_ECHO_DELAY, func():
			if not S.towers.has(t):
				return
			var hit := glyph_blast(t, p, r, d * GLYPH_ECHO, false, aslow)
			for o in hit:
				if not o.dead:
					add_vuln(o, "glyph", GLYPH_MARK, GLYPH_MARK_T)
					fx_add({ k = "glyph_mark", tw = t, e = o, secs = GLYPH_MARK_T, t = GLYPH_MARK_T, quiet = true })
			fx_add({ k = "glyph_echo", tw = t, x = p.x, y = p.y, r = r, pw = pw, t = 0.7, quiet = true })
			do_shake(0.004, 100)))


## One blast of the Glyph Mortar at p (game coords): every real enemy in r takes dmg. Returns the enemies hit.
func glyph_blast(t: Tower, p: Vector2, r: float, dmg: float, frz := false, aslow := 0.0) -> Array:
	var hit := []
	for o in in_range(p.x, p.y, r):
		if o.dead or o.fake:
			continue
		apply_hit(t, o, dmg, frz, aslow)
		hit.append(o)
	return hit
func ava_boulder(t: Tower, e: Enemy, d: float, splash: float, big: bool, frz: bool, over: bool, oc: bool, aslow: float) -> void:
	var base := maxf(0.2, cryo_cfg(t, "lob_flight", 0.55))
	var speed := maxf(200.0, cryo_cfg(t, "lob_speed", 900.0))
	var px := func(p: Vector2) -> float: return Vector2(p.x - t.x, (p.y - t.y) * 0.75).length()
	var flight: float = base + px.call(e.pos()) / speed
	var lead: float = 0.0 if e.dead or e.stun_t > 0 or e.blocked else e.speed * (1 - e.slow) * flight
	var d0 := minf(S.map.path_len, e.d + lead)
	var lane := e.lane
	var p := pos_at(d0, lane)
	flight = base + px.call(p) / speed
	t.hit_at = p
	var pw := ion_power(d) * (1.3 if big else 1.0)
	fx_add({ k = "ava_boulder", tw = t, x = p.x, y = p.y, flight = flight, pw = pw, t = flight + 0.05, quiet = true })
	later(flight, func():
		if not S.towers.has(t):
			return
		_land(t, { x = p.x, y = p.y, d = -1.0, dead = false, fake = true }, d, splash, big, frz, over, oc, aslow, false)
		for o in in_range(p.x, p.y, splash):
			slow_enemy(o, AVA_SLOW, AVA_SLOW_T)
		fx_add({ k = "ava_shatter", tw = t, x = p.x, y = p.y, r = splash, pw = pw, t = 0.6, quiet = true })
		ava_wave(t, d0, lane, pw)
		do_shake(0.006, 140))


## Storm Saw (disc+tesla): the Sawblade disc hovers inside a ring of Tesla posts. While it charges (over its cooldown, drawn
## on the model by StormSawCharge and on the board by StormSawFX) the disc spins faster, the posts lean in and arcs from the
## post TIPS crawl onto the blade until it glows. Then the saw is flung: it cuts the target (SAW_CUT of the shot) and takes a
## short zap (SAW_ZAP, SAW_ZAP_DELAY later), ricochets to the nearest enemy it has not cut yet (within SAW_REACH, SAW_BOUNCES
## times), and after the last one flies back to its mount. Every hit lands on a real enemy (a target cut down on the way is
## swapped for the nearest fresh one; with none left the saw goes home). Each enemy is cut at most once per throw, so one
## enemy takes one shot per cooldown, exactly like any merge, and a crowd of up to SAW_BOUNCES + 1 shares the throw.
## The tower waits for the saw to be home before the next throw. It charges longer than a plain merge (SAW_RATE) so the
## charge-up shows and the saw has time to come back; SAW_TRADE trims the capped damage a little.
## The parents' chain, splash, burn, hex, brittle, static, ramp, orbital, surge, nova, storm, overload, pierce, echo, cluster,
## mark and multi are stripped: the DPS cap never counted them, and the bounces are the whole design.
## SUGGESTED tuning: everything below, and "saw_speed" / "shot_time" in tower.json.
const SAW_RATE := 3.0 # x the merged rate (a long charge: the disc spins up, the arcs crawl on)
const SAW_BOUNCES := 4 # ricochets after the first cut (so up to 5 enemies per throw)
const SAW_REACH := 150.0 # px the saw can ricochet from one enemy to the next
const SAW_SPEED := 1100.0 # px/s the saw flies
const SAW_MIN_LEG := 0.07 # s, the shortest flight between two enemies
const SAW_CUT := 0.7 # x the shot as the cut
const SAW_ZAP := 0.3 # x the shot as the short zap that follows the cut
const SAW_ZAP_DELAY := 0.12 # s the saw bites in before the zap
const SAW_TRADE := 1.0 # x the capped damage


## Throws the saw at e (the tower's target): d is the shot (the cut and the zap are shares of it).
func stormsaw_throw(t: Tower, e: Enemy, d: float, frz: bool, aslow: float) -> void:
	t.saw_away = true
	t.saw_hits = 0
	t.hit_at = e.pos()
	stormsaw_leg(t, null, e, d, frz, aslow, {}, SAW_BOUNCES, ion_power(d))


## One flight of the saw from `from` (game coords; null = the mount) to enemy e, then the cut, the zap and the next flight.
func stormsaw_leg(t: Tower, from, e: Enemy, d: float, frz: bool, aslow: float, hit: Dictionary, left: int, pw: float) -> void:
	var origin: Vector2 = from if from is Vector2 else t.pos()
	var secs := maxf(SAW_MIN_LEG, origin.distance_to(e.pos()) / SAW_SPEED)
	var lead := 0.0 if e.dead or e.stun_t > 0 or e.blocked else e.speed * (1 - e.slow) * secs
	var p := pos_at(minf(S.map.path_len, e.d + lead), e.lane)
	secs = maxf(SAW_MIN_LEG, origin.distance_to(p) / SAW_SPEED)
	fx_add({ k = "saw_leg", tw = t, mount = from == null, x0 = origin.x, y0 = origin.y, x = p.x, y = p.y, secs = secs, pw = pw, t = secs + 0.05, quiet = true })
	later(secs, func():
		if not S.towers.has(t):
			return
		var tgt: Enemy = e
		if tgt.dead or tgt.fake or not S.enemies.has(tgt) or hit.has(tgt):
			# cut down on the way: the nearest fresh enemy to where the saw is takes its place; none left, it goes home
			tgt = stormsaw_next(p, hit)
			if tgt == null:
				stormsaw_home(t, p, pw)
			else:
				stormsaw_leg(t, p, tgt, d, frz, aslow, hit, left, pw)
			return
		hit[tgt] = true
		t.saw_hits += 1
		var at := tgt.pos()
		t.hit_at = at
		apply_hit(t, tgt, d * SAW_CUT, frz and t.saw_hits == 1, aslow)
		fx_add({ k = "saw_hit", tw = t, e = tgt, x = at.x, y = at.y, pw = pw, t = 0.5, quiet = true })
		do_shake(0.002, 60)
		later(SAW_ZAP_DELAY, func():
			if not S.towers.has(t):
				return
			var here := tgt.pos()
			if not tgt.dead:
				apply_hit(t, tgt, d * SAW_ZAP, false, aslow)
			fx_add({ k = "saw_zap", tw = t, e = tgt, x = here.x, y = here.y, pw = pw, t = 0.5, quiet = true })
			var nxt: Enemy = stormsaw_next(here, hit) if left > 0 else null
			if nxt == null:
				stormsaw_home(t, here, pw)
			else:
				stormsaw_leg(t, here, nxt, d, frz, aslow, hit, left - 1, pw)))


## The nearest living, real enemy within SAW_REACH of p that this throw has not cut yet (null: none).
func stormsaw_next(p: Vector2, hit: Dictionary) -> Enemy:
	var best: Enemy = null
	var bd := 1e9
	for o in in_range(p.x, p.y, SAW_REACH):
		if o.dead or o.fake or hit.has(o):
			continue
		var dd := hyp(o.x - p.x, o.y - p.y)
		if dd < bd:
			bd = dd
			best = o
	return best


## The saw flies back from p to its mount; the tower may throw again once it is home.
func stormsaw_home(t: Tower, p: Vector2, pw: float) -> void:
	var secs := maxf(0.12, p.distance_to(t.pos()) / SAW_SPEED)
	fx_add({ k = "saw_leg", tw = t, mount = false, home = true, x0 = p.x, y0 = p.y, x = t.x, y = t.y, secs = secs, pw = pw, t = secs + 0.05, quiet = true })
	later(secs, func():
		if not S.towers.has(t):
			return
		t.saw_away = false
		fx_add({ k = "saw_catch", tw = t, x = t.x, y = t.y, pw = pw, t = 0.4, quiet = true }))


const RIPPER_CHARGE := 2.4 # s per throw (the merged rate is set to this; damage scales with it, then the cap trims it)
const RIPPER_SPEED := 700.0 # px/s the saw flies (out and back)
const RIPPER_WIDTH := 20.0 # px: the saw's half-width; an enemy is cut when its body comes within this of the saw's line
# x the shot per enemy per pass. Every cut chills (Frost's +10% from towers, for the slow's duration, longer than a throw
# cycle), so in steady play both cuts land on a chilled enemy: 2 x 0.5 / 1.1 x 1.1 = one shot per enemy per throw.
# (The very first cut on a fresh enemy is unchilled: that throw deals 0.95 of a shot.)
const RIPPER_OUT := 0.5 / (1.0 + FROST_CHILL)
const RIPPER_BACK := 0.5 / (1.0 + FROST_CHILL)
const RIPPER_SLOW := 0.35 # the least slow each cut applies (the Frost Pylon's own, larger, slow carries over)
const RIPPER_SLOW_DUR := 2.0 # s, the least slow duration
const RIPPER_TRADE := 1.0 # x the capped damage


## Throws the frozen saw at e: a straight line from the tower toward where e will be, out to the tower's full range.
## d is the shot: each enemy the line crosses takes RIPPER_OUT of it going out and RIPPER_BACK coming back.
func ripper_throw(t: Tower, e: Enemy, d: float, frz: bool, aslow: float) -> void:
	if t.ripper_away:
		return # one saw: it is still out
	var o := t.pos()
	var secs := o.distance_to(e.pos()) / RIPPER_SPEED
	var lead := 0.0 if e.dead or e.stun_t > 0 or e.blocked else e.speed * (1 - e.slow) * secs
	var p := pos_at(minf(S.map.path_len, e.d + lead), e.lane)
	var dir := (p - o).normalized() if p.distance_to(o) > 1.0 else Vector2.RIGHT
	var length := maxf(t_range(t), o.distance_to(p))
	t.ripper_away = true
	t.ripper_cuts = 0
	t.hit_at = p
	t.ripper_saw = { x0 = o.x, y0 = o.y, dx = dir.x, dy = dir.y, len = length, s = 0.0, back = false, hit = {}, d = d, frz = frz,
		aslow = aslow, pw = ion_power(d) }
	fx_add({ k = "rime_throw", tw = t, x0 = o.x, y0 = o.y, x = o.x + dir.x * length, y = o.y + dir.y * length,
		secs = length / RIPPER_SPEED, t = 2.0 * length / RIPPER_SPEED + 0.1, quiet = true })


## The thrown saws: each slides along its line (out, then back), cutting every real enemy it passes once per pass.
func move_ripper(dt: float) -> void:
	for t: Tower in S.towers:
		if not t.ripper or t.ripper_saw.is_empty():
			continue
		var rs: Dictionary = t.ripper_saw
		var s0: float = rs.s
		var s1: float = maxf(0.0, s0 - RIPPER_SPEED * dt) if rs.back else minf(rs.len, s0 + RIPPER_SPEED * dt)
		rs.s = s1
		var z := { x1 = rs.x0 + rs.dx * s0, y1 = rs.y0 + rs.dy * s0, x2 = rs.x0 + rs.dx * s1, y2 = rs.y0 + rs.dy * s1 }
		var cuts: Array = []
		for e: Enemy in S.enemies:
			if e.dead or e.fake or rs.hit.has(e):
				continue
			if seg_dist(e.x, e.y, z) <= RIPPER_WIDTH + e.r:
				cuts.append(e)
		# nearer the saw's start of this step first
		cuts.sort_custom(func(a, b): return hyp(a.x - z.x1, a.y - z.y1) < hyp(b.x - z.x1, b.y - z.y1))
		for e: Enemy in cuts:
			rs.hit[e] = true
			t.ripper_cuts += 1
			t.hit_at = e.pos()
			apply_hit(t, e, rs.d * (RIPPER_BACK if rs.back else RIPPER_OUT), rs.frz and t.ripper_cuts == 1, rs.aslow)
			slow_enemy(e, maxf(t.slow, RIPPER_SLOW), maxf(t.slow_dur, RIPPER_SLOW_DUR))
			fx_add({ k = "rime_cut", tw = t, e = e, x = e.x, y = e.y, sx = z.x2, sy = z.y2, back = rs.back, pw = rs.pw, t = 0.5, quiet = true })
		if not rs.back and s1 >= rs.len - 0.01:
			rs.back = true
			rs.hit = {} # a fresh pass: everything on the line is cut again on the way back
		elif rs.back and s1 <= 0.0:
			t.ripper_saw = {}
			t.ripper_away = false
			fx_add({ k = "rime_catch", tw = t, x = t.x, y = t.y, pw = rs.pw, t = 0.4, quiet = true })


const CUTTER_RATE := 5.0 # s per launch: slow, it's a strong attack (SUGGESTED; the merged rate is set to this; the shot
# scales with it, then the cap trims it. The cap is a DPS budget, so a cut's base damage doesn't change with the rate)
const CUTTER_SPEED := 320.0 # px/s the saw homes at (SUGGESTED)
const CUTTER_R := 16.0 # px: the saw's cutting radius at size 1; it cuts an enemy whose body comes within this (x size)
const CUTTER_TICK := 0.25 # s between cuts while the saw is on its target (SUGGESTED)
const CUTTER_RAMP := 0.1 # + base damage per consecutive cut on the same enemy (SUGGESTED)
const CUTTER_RAMP_MAX := 2.0 # x base damage, fully ramped (+100%) (SUGGESTED; 11th consecutive cut)
const CUTTER_GROW := 0.5 # + size, fully ramped (+50%) (SUGGESTED; grows with the ramp)
const CUTTER_FIRST_LIFE := 30.0 # s a saw may stay on its first target (SUGGESTED)
const CUTTER_AFTER_LIFE := 8.0 # s a saw lives after its first target dies or is lost (SUGGESTED)
const CUTTER_SEEK := 260.0 # px around the saw it looks for its next target (SUGGESTED)
const CUTTER_MAX := 2 # saws out at once (SUGGESTED)
const CUTTER_MAX_UP := 3 # saws out at once from CUTTER_UP_LVL (SUGGESTED)
const CUTTER_UP_LVL := 7 # the hybrid level (Tower.lvl, 1..max_level) that adds a saw (SUGGESTED)
const CUTTER_FADE := 0.35 # s a spent saw takes to fade
const CUTTER_TRADE := 1.0 # x the capped damage


## How many saws a Prism Cutter may have out at once.
func cutter_max(t: Tower) -> int:
	return CUTTER_MAX_UP if t.lvl >= CUTTER_UP_LVL else CUTTER_MAX


## A cut's base damage (before the ramp): with every allowed saw out and fully ramped on one enemy, the tower deals
## exactly its capped DPS (d per launch cycle): saws x CUTTER_RAMP_MAX x base / CUTTER_TICK = d / rate.
func cutter_base(t: Tower, d: float) -> float:
	return d * CUTTER_TICK / (CUTTER_RAMP_MAX * float(cutter_max(t)) * maxf(0.01, t.rate * S.mod_tower_rate))


## Launches a big light saw at e from the laser saw charged between the yoke's arms. d is the shot (fire()'s damage for this launch).
func cutter_launch(t: Tower, e: Enemy, d: float, frz: bool, aslow: float) -> void:
	if t.cutter_saws.size() >= cutter_max(t):
		return
	var o := t.pos()
	t.cutter_n += 1
	t.hit_at = e.pos()
	var sw := { id = t.cutter_n, x = o.x, y = o.y, tgt = e, first = true, age = 0.0, life = CUTTER_FIRST_LIFE, n = 0,
		tick = CUTTER_TICK, base = cutter_base(t, d), mul = 1.0, size = 1.0, on = false, home = false, fade = 0.0,
		frz = frz, aslow = aslow, pw = ion_power(d), orbit = float(t.cutter_n % 4) * PI * 0.5, hits = 0, dealt = 0.0 }
	t.cutter_saws.append(sw)
	fx_add({ k = "cutter_launch", tw = t, id = sw.id, x = o.x, y = o.y, pw = sw.pw, t = 0.5, quiet = true })


## The nearest real enemy to (x, y) within r, or null.
func cutter_seek(x: float, y: float, r: float) -> Enemy:
	var best: Enemy = null
	var bd := r
	for e: Enemy in S.enemies:
		if e.dead or e.fake or e.hp <= 0:
			continue
		var dd := hyp(e.x - x, e.y - y)
		if dd <= bd:
			bd = dd
			best = e
	return best


## The launched saws: each homes in on its target and cuts it every CUTTER_TICK while in contact; consecutive cuts on the
## same enemy ramp its damage (to CUTTER_RAMP_MAX) and its size (to +CUTTER_GROW); a new enemy starts the ramp over.
## On its first target a saw lasts up to CUTTER_FIRST_LIFE; once that target dies or is lost it seeks the nearest enemy
## and lives CUTTER_AFTER_LIFE more (heading home if nothing is near), then fades. Each saw keeps its own ramp.
func move_cutter(dt: float) -> void:
	for t: Tower in S.towers:
		if not t.cutter or t.cutter_saws.is_empty():
			continue
		var keep: Array = []
		for sw: Dictionary in t.cutter_saws:
			if sw.fade > 0.0:
				sw.fade += dt
				if sw.fade < CUTTER_FADE:
					keep.append(sw)
				continue
			sw.age += dt
			var e = sw.tgt
			var lost: bool = e == null or not is_instance_valid(e) or e.dead or e.fake or e.hp <= 0 or not S.enemies.has(e)
			if lost:
				sw.tgt = null
				sw.on = false
				if sw.first:
					# the first target is gone: the saw has CUTTER_AFTER_LIFE left from now
					sw.first = false
					sw.life = sw.age + CUTTER_AFTER_LIFE
				e = cutter_seek(sw.x, sw.y, CUTTER_SEEK)
				if e != null:
					sw.tgt = e
					sw.n = 0 # a different enemy: the ramp starts over
					sw.mul = 1.0
					sw.home = false
					fx_add({ k = "cutter_retarget", tw = t, id = sw.id, x = sw.x, y = sw.y, t = 0.4, quiet = true })
				else:
					sw.home = true
			if sw.age >= sw.life:
				sw.fade = 0.0001
				fx_add({ k = "cutter_fade", tw = t, id = sw.id, x = sw.x, y = sw.y, size = sw.size, pw = sw.pw, t = 0.5, quiet = true })
				keep.append(sw)
				continue
			sw.size = lerpf(sw.size, 1.0 + CUTTER_GROW * (sw.mul - 1.0) / (CUTTER_RAMP_MAX - 1.0), minf(1.0, dt * 8.0))
			if sw.home:
				# nothing to cut nearby: it drifts back to the tower and fades there
				var to := t.pos() - Vector2(sw.x, sw.y)
				var st := CUTTER_SPEED * dt
				if to.length() <= st + 2.0:
					sw.x = t.x
					sw.y = t.y
					sw.fade = 0.0001
					fx_add({ k = "cutter_fade", tw = t, id = sw.id, x = sw.x, y = sw.y, size = sw.size, pw = sw.pw, home = true, t = 0.5, quiet = true })
				else:
					sw.x += to.x / to.length() * st
					sw.y += to.y / to.length() * st
				keep.append(sw)
				continue
			# home in: aim a little off the enemy's centre (each saw its own side) so two saws on one enemy don't overlap
			var ang: float = sw.orbit + sw.age * 3.0
			var reach: float = CUTTER_R * sw.size + e.r
			var goal: Vector2 = e.pos() + Vector2(cos(ang), sin(ang)) * minf(6.0, e.r * 0.5)
			var dv: Vector2 = goal - Vector2(sw.x, sw.y)
			var step := CUTTER_SPEED * dt
			if dv.length() <= step:
				sw.x = goal.x
				sw.y = goal.y
			else:
				sw.x += dv.x / dv.length() * step
				sw.y += dv.y / dv.length() * step
			sw.on = hyp(e.x - sw.x, e.y - sw.y) <= reach
			# the cut clock: in contact it runs freely (the overshoot carries, so the cut rate is exact at any frame rate);
			# off contact it only fills up to one tick (the first touch cuts at once)
			sw.tick = sw.tick + dt if sw.on else minf(CUTTER_TICK, sw.tick + dt)
			if sw.on and sw.tick >= CUTTER_TICK:
				sw.tick = minf(sw.tick - CUTTER_TICK, CUTTER_TICK)
				sw.mul = minf(CUTTER_RAMP_MAX, 1.0 + CUTTER_RAMP * sw.n)
				sw.n += 1
				sw.hits += 1
				var cut: float = sw.base * sw.mul
				sw.dealt += cut
				t.hit_at = e.pos()
				apply_hit(t, e, cut, sw.frz and sw.hits == 1, sw.aslow)
				fx_add({ k = "cutter_cut", tw = t, id = sw.id, e = e, x = e.x, y = e.y, mul = sw.mul, size = sw.size, pw = sw.pw, t = 0.4, quiet = true })
			keep.append(sw)
		t.cutter_saws = keep


## Starts the snow wave from d0 on lane: it rolls back toward spawn (on every lane once it's behind the point where
## the lanes join, if it started past it).
func ava_wave(t: Tower, d0: float, lane: int, pw := 1.0) -> void:
	var roll := maxf(0.0, t.ava_roll)
	var length := AVA_WAVE_LEN * (1.0 + roll)
	var w := { t = t, d0 = d0, lane = lane, front = d0, end = maxf(MapInfo.C, d0 - length), spd = AVA_WAVE_SPEED,
		push = AVA_PUSH * (1.0 + 0.8 * roll), all = d0 >= S.map.merge_d and S.map.lane_count() > 1, hit = {} }
	S.avalanches.append(w)
	var lanes := [lane]
	if w.all:
		lanes = range(S.map.lane_count())
	fx_add({ k = "ava_wave", tw = t, d0 = d0, lanes = lanes, len = d0 - w.end, spd = w.spd, pw = pw, t = (d0 - w.end) / w.spd + 0.4, quiet = true })


func _avalanche_step(dt: float) -> void:
	for w in S.avalanches:
		var prev: float = w.front
		w.front = maxf(w.end, w.front - w.spd * dt)
		for e: Enemy in S.enemies:
			if e.dead or w.hit.has(e) or e.d < MapInfo.C:
				continue # (an enemy still walking in from off the map is out of reach)
			if e.lane != w.lane and not w.all:
				continue
			if e.d > w.d0 + 12.0 or e.d < w.front - 6.0:
				continue
			w.hit[e] = true
			ava_push(e, w.push)
		w.done = w.front <= w.end and prev <= w.end
	S.avalanches = S.avalanches.filter(func(w): return not w.done)


## One enemy caught by the wave: pushed back along the path (worn off like a spell's push), bosses only nudged,
## the unpushable just slowed.
func ava_push(e: Enemy, push: float) -> void:
	slow_enemy(e, AVA_WAVE_SLOW, AVA_WAVE_SLOW_T)
	if S.time - e.push_at > R.push_wear_time:
		e.push_n = 0
	var amt := push * pow(R.push_wear, e.push_n)
	if not e.pushback_immune:
		e.push_n += 1
		e.push_at = S.time
		if not (e.push_t > 0):
			e.push_spd = 0
		e.push_t = maxf(e.push_t, AVA_PUSH_T)
		e.push_spd = maxf(e.push_spd, amt / AVA_PUSH_T)
	elif e.boss and not S.fury and not e.data.pushback_immune and not has_tough("anchored"):
		e.push_n += 1
		e.push_at = S.time
		e.d = back_d(e, amt * AVA_BOSS_PUSH)


## Ion Storm's lightning: forks straight out from the blast to the nearest enemies it missed (no hop-to-hop and no
## falloff), out to the splash plus the chain's reach (145 px unupgraded), each for chain_mul of the shot (all of it with Tesla's Overcharge or chain_keep), with chain_blast and
## the Overload stun on each like a normal chain.
func ion_forks(t: Tower, at, d: float, splash: float, hits: Array, n: int, aslow: float) -> void:
	var keep: bool = (S.sig.get("tesla", false) and t.base_types().has("tesla")) or t.chain_keep
	var hd := d * (1.0 if keep else t.chain_mul)
	var near := in_range(at.x, at.y, splash + t.chain_reach).filter(func(o): return not hits.has(o))
	near.sort_custom(func(p, q): return hyp(p.x - at.x, p.y - at.y) < hyp(q.x - at.x, q.y - at.y))
	near = near.slice(0, n)
	fx_add({ k = "ion_blast", tw = t, x = at.x, y = at.y, r = splash, to = near.duplicate(), pw = ion_power(d), t = 0.5, quiet = true })
	for i in near.size():
		var o: Enemy = near[i]
		later(ION_FORK_TRAVEL + ION_FORK_STAGGER * i, func():
			if o.dead:
				return
			apply_hit(t, o, hd, false, aslow)
			if t.chain_blast:
				for q in in_range(o.x, o.y, 40):
					if q != o:
						damage(q, hd * t.chain_blast, t)
			if t.stun and randf() < t.stun:
				o.stun_t = maxf(o.stun_t, 0.6))


## How hot Prism Lance's beam is, 0..1 (its heat stacks over the most it can hold).
func lance_heat(t: Tower) -> float:
	return clampf(t.stacks / maxf(1.0, t.ramp_max), 0.0, 1.0)


## A shot landing. target is an Enemy, or a Dictionary {x, y, d, dead, fake} for a mortar shell's landing spot.
func _land(t: Tower, target, d: float, splash: float, big: bool, frz: bool, over: bool, oc: bool, aslow: float, art: bool) -> void:
	var h := S.hero
	var fake: bool = target is Dictionary
	var hits: Array = in_range(target.x, target.y, splash) if splash else ([] if fake else [target])
	if splash and not t.radial_chain and not t.cryo and not t.star and not t.thunder and not t.ava:
		if not t.glyph:
			ring(target.x, target.y, splash, t.color, 0.25, big)
	if splash and S.sig.get("plasma", false) and t.base_types().has("plasma"):
		zone({ x = target.x, y = target.y, r = splash * 0.7, t = 2.0, dps = d * 0.25, color = col(0xff8a3d), src = t })
	for e in hits:
		apply_hit(t, e, d, frz, aslow)
		if over:
			e.stun_t = maxf(e.stun_t, 0.5)
	if t.torch and not fake:
		torch_tick(t, target, d, aslow)
	if t.cryo_lance and not fake and target is Enemy:
		cryo_lance_tick(t, target)
	if t.arc_lance and not fake and target is Enemy:
		arc_lance_tick(t, target, d)
	if t.lance and not fake:
		lance_sparks(t, target, d, hits, aslow)
	elif t.prism:
		var n := 0
		for o in in_range(target.x, target.y, 90):
			if hits.has(o):
				continue
			if n >= int(round(t.prism)):
				break
			n += 1
			line(target.x, target.y, o.x, o.y, t.color, 0.12, 1)
			apply_hit(t, o, d * 0.4, false, aslow)
	if t.pierce:
		var behind := S.enemies.filter(func(e): return not e.dead and (fake or e != target) and e.d < target.d and e.d > target.d - 140 and S.map.same_road(e.lane, e.d, target.lane, target.d))
		behind.sort_custom(by_d_desc)
		for o in behind.slice(0, int(round(t.pierce))):
			apply_hit(t, o, d * 0.6, false, aslow)
	if t.gravity and t.shots % 5 == 0:
		for e in in_range(target.x, target.y, 60):
			if not e.pushback_immune:
				e.d = back_d(e, t.gravity)
		ring(target.x, target.y, 60, 0x9a7cff, 0.3)
	if t.echo and not fake:
		S.echoes.append({ t = t, target = target, d = d * t.echo, at = S.time + 0.25, aslow = aslow })
	if t.cluster:
		var near := in_range(target.x, target.y, 90).filter(func(e): return fake or e != target)
		near.shuffle()
		var cr := (t.splash if t.splash else 30.0) * 0.6
		for n in near.slice(0, int(t.cluster)):
			ring(n.x, n.y, cr, t.color, 0.2)
			for e in in_range(n.x, n.y, cr):
				apply_hit(t, e, d * t.cluster_pct, false, aslow)
	var chain_n := int(t.chain) + (1 if oc and h.ab.chrono else 0)
	if t.radial_chain:
		ion_forks(t, target, d, splash, hits, chain_n, aslow)
	elif chain_n:
		var keep: bool = (S.sig.get("tesla", false) and t.base_types().has("tesla")) or t.chain_keep
		var hit := {}
		for e in hits:
			hit[e] = true
		var from = target
		# (Conductive: when the jumps already lose nothing, they hit harder instead)
		var cd := d * ((1.0 + t.conduct_bonus) if keep else t.chain_mul)
		var wait := 0.0
		for i in chain_n:
			var best = null
			var bd := t.chain_reach
			for e in S.enemies:
				if e.dead or hit.has(e):
					continue
				var dd := hyp(e.x - from.x, e.y - from.y)
				if dd < bd:
					bd = dd
					best = e
			if best == null:
				break
			var n: Enemy = best
			var hd := cd
			var jump := func():
				apply_hit(t, n, hd, false, aslow)
				if t.chain_blast:
					for o in in_range(n.x, n.y, 40):
						if o != n:
							damage(o, hd * t.chain_blast, t)
				if t.stun and randf() < t.stun:
					n.stun_t = maxf(n.stun_t, 0.2 if n.boss else 0.5)
			if art and t.beam:
				if S.beams.size() < 60:
					S.beams.append({ x0 = from.x, y0 = from.y, e = n, t = 0.22 })
				jump.call()
			elif art:
				launch_shot(t.type, Vector2(from.x, from.y), n, wait, jump, from)
				wait += bd / SHOT_SPEED
			else:
				line(from.x, from.y, n.x, n.y, t.color, 0.15, 1.5)
				jump.call()
			hit[n] = true
			from = n
			# each hop loses a little more, except a Tesla's own lightning (it only loses the flat chain_mul)
			if not keep and not t.base_types().has("tesla"):
				cd *= 0.85


## Siege Mortar: shells go straight up out of sight and come down fast on where the target will be (leading it
## along the path), and blast on landing. Every shell takes the same short time, however far it goes, so the lead
## stays accurate.
const SHELL_TIME := 0.8
func lob_shell(t: Tower, e: Enemy, mult: float) -> void:
	var wait := fire_lead(t)
	var T := SHELL_TIME / (1.4 if S.sig.get("mortar", false) else 1.0)
	var lead := 0.0 if e.stun_t > 0 or e.blocked else e.speed * (1 - e.slow) * (T + wait)
	var p := pos_at(minf(S.map.path_len, e.d + lead), e.lane)
	t.shot_at = S.time
	t.hit_at = p # a 3D mortar turns toward where the shell will land
	S.shells.append({ tw = t, x0 = t.x, y0 = t.y, x1 = p.x, y1 = p.y, t = 0.0, T = T, mult = mult, wait = wait, done = false })


func land_shell(sh: Dictionary) -> void:
	var t: Tower = sh.tw
	if not S.towers.has(t):
		return
	var spot := { x = sh.x1, y = sh.y1, d = -1.0, dead = false, fake = true }
	var keep := t.splash
	if S.sig.get("mortar", false):
		t.splash *= 1.2
	fire(t, [spot], sh.mult)
	var r := t.splash * (2.0 if t.orbital and t.shots % int(t.orbital) == 0 else 1.0)
	t.splash = keep
	if t.firestorm:
		zone({ x = spot.x, y = spot.y, r = r * 0.8, t = 3.0, dps = t.dmg * S.mod_tower_dmg * 0.25, color = col(0xff8a3d), src = t })
	if t.quake_stun and t.shots % 3 == 0:
		for e in in_range(spot.x, spot.y, r):
			e.stun_t = maxf(e.stun_t, 0.3 if e.boss else 0.8)
		ring(spot.x, spot.y, r + 15, 0xfff0a0, 0.5)
	do_shake(0.004, 110)


## Razor Disc: throws a big spinning disc in a straight line at where the enemy will be. It cuts through every
## enemy it touches until it has used its hits (a boss uses 3), then stops, or flies back with Boomerang.
## Returns the direction thrown, so a volley can follow the same line.
func throw_disc(t: Tower, e, mult := 1.0, dir = null, hits := -1) -> Vector2:
	var sig: bool = S.sig.get("disc", false) and t.base_types().has("disc")
	if dir == null:
		var T: float = hyp(e.x - t.x, e.y - t.y) / t.disc_speed
		var lead: float = 0.0 if e.stun_t > 0 or e.blocked else e.speed * (1 - e.slow) * T
		var aim: Vector2 = pos_at(minf(S.map.path_len, e.d + lead), e.lane) - t.pos()
		dir = (aim if aim.length() > 1 else Vector2(e.x - t.x, e.y - t.y)).normalized()
	var dmg := t.dmg * mult * S.mod_tower_dmg * tower_mode_mul()
	if t.buff:
		dmg *= 1 + t.buff.dmg
	if S.hero.aura > 0 and near_aura(t):
		dmg *= 1 + S.hero.aura * (1 + sb("aura"))
	if t == S.drained:
		dmg *= 0.5
	var n := float(hits) if hits > 0 else t.disc_hits + (3 if sig else 0)
	t.shots += 1
	t.shot_at = S.time
	t.fired_at = S.time
	t.hit_at = t.pos() + dir * 80.0 # a 3D Razor Disc turns its launcher along the throw
	sfx("shot")
	S.discs.append({ tw = t, x = t.x, y = t.y, dir = dir, speed = t.disc_speed, r = t.disc_r * (1.25 if sig else 1.0), dmg = dmg,
		base = dmg, hits = n, left = 1e9 if t.disc_unbound else n, hit = {}, flown = 0.0, reach = t.disc_reach, back = false, spin = randf() * TAU,
		tx = t.x, ty = t.y, wait = fire_lead(t), done = false })
	return dir


func move_discs(dt: float) -> void:
	for dk in S.discs:
		var t: Tower = dk.tw
		if not S.towers.has(t):
			dk.done = true
			continue
		if dk.wait > 0:
			dk.wait -= dt
			continue
		var step: float = dk.speed * dt
		if dk.back:
			var to := t.pos() - Vector2(dk.x, dk.y)
			if to.length() <= step:
				dk.done = true
				continue
			dk.dir = to.normalized()
		dk.x += dk.dir.x * step
		dk.y += dk.dir.y * step
		dk.flown += step
		dk.spin += dt * 20
		if t.disc_trail and hyp(dk.x - dk.tx, dk.y - dk.ty) >= 30:
			zone({ line = true, x1 = dk.tx, y1 = dk.ty, x2 = dk.x, y2 = dk.y, x = (dk.tx + dk.x) / 2, y = (dk.ty + dk.y) / 2, r = dk.r * 0.7,
				t = 4.0 if t.disc_scorch else 2.0, dps = t.dmg * S.mod_tower_dmg * 0.35 if t.disc_scorch else 0.0, vuln = t.disc_trail,
				color = col(0xff8a3d), src = t })
			dk.tx = dk.x
			dk.ty = dk.y
		for e in S.enemies:
			if dk.left <= 0:
				break
			if e.dead or dk.hit.has(e) or hyp(e.x - dk.x, e.y - dk.y) > dk.r + e.r:
				continue
			dk.hit[e] = true
			dk.left -= t.disc_boss_hits if e.boss else 1
			if t.disc_trail:
				e.brittle = maxf(e.brittle, t.disc_trail)
				e.brittle_t = maxf(e.brittle_t, 2.0)
			apply_hit(t, e, dk.dmg * ((1.0 + t.disc_boss_bonus + (0.5 if t.disc_heavy else 0.0)) if e.boss else 1.0))
			# Long Flight: every cut makes this disc a little stronger (up to +40%)
			if t.disc_grow:
				dk.dmg = minf(dk.base * 1.4, dk.dmg * (1 + t.disc_grow))
			ring(e.x, e.y, e.r + 6, t.color, 0.15)
		var off: bool = dk.x < -30 or dk.x > W + 30 or dk.y < -30 or dk.y > H + 30
		if dk.left <= 0 or off or (not dk.back and not t.disc_unbound and dk.flown >= dk.reach):
			if t.disc_return and not dk.back:
				dk.back = true
				dk.left = 1e9 if t.disc_unbound else dk.hits
				dk.hit = {}
			elif not dk.back or dk.left <= 0:
				dk.done = true
	S.discs = S.discs.filter(func(dk): return not dk.done)


## Effects that trigger once per shot rather than per target.
func shot_effects(t: Tower, dmg: float) -> void:
	var R_ := t_range(t)
	if t.nova and t.shots % 6 == 0:
		for e in in_range(t.x, t.y, R_):
			apply_hit(t, e, dmg * t.nova)
		ring(t.x, t.y, R_, t.color, 0.3)
	if t.time_lock and t.shots % 8 == 0:
		for e in in_range(t.x, t.y, R_):
			e.stun_t = maxf(e.stun_t, t.time_lock)
		ring(t.x, t.y, R_, 0xb07cff, 0.3, true)
	if t.storm and t.shots % 4 == 0:
		var list := in_range(t.x, t.y, R_)
		list.shuffle()
		for e in list.slice(0, int(round(t.storm))):
			apply_hit(t, e, dmg * 0.8)
			line(e.x, e.y - 200, e.x, e.y, 0x8affff, 0.2, 2)


## How strong a Beacon's buff is, to pick the strongest one in reach. Gold (Tithe) doesn't count: a gold Beacon
## mustn't take a tower's damage buff away.
func beacon_power(b: Tower) -> float:
	return b.b_dmg + b.b_rate + 0.5 * b.b_sunder + 0.25 * b.b_range


## Rift Beacon: each tower takes the strongest Beacon in reach (two with Twin Signal).
func compute_buffs() -> void:
	S.shrine = {}
	for b in S.towers:
		if b.hero_buff and not (b.stun_t > 0) and not tower_off(b):
			# a boss curse on the Shrine weakens what it gives the hero
			var cut := 1.0 - (maxf(b.curse_dmg, maxf(b.curse_rate, b.curse_range)) if b.curse_t > 0 else 0.0)
			for k in SHRINE_KEYS:
				var v := float(b.get("hb_" + k))
				S.shrine[k] = S.shrine.get(k, 0.0) + (v if k == "bruiser" or k == "block" else v * cut)
	var beacons := S.towers.filter(func(b): return (b.support or b.b_dmg > 0) and not b.hero_buff and not (b.stun_t > 0) and not tower_off(b))
	for t in S.towers:
		t.buff = null
		if t.support or t.hero_buff or beacons.is_empty():
			continue
		var near := beacons.filter(func(b): return b != t and b.pos().distance_to(t.pos()) <= t_range(b))
		if near.is_empty():
			continue
		near.sort_custom(func(a, b): return beacon_power(a) > beacon_power(b))
		near = near.slice(0, 2 if S.sig.get("beacon", false) else 1)
		var f := { dmg = 0.0, rate = 0.0, range = 0.0, sunder = 0.0, gold = 0.0, overdrive = false, tempo = false, light = false, brk = false, rush = false, from = near }
		for b in near:
			f.dmg += b.b_dmg
			f.rate += b.b_rate
			f.range += b.b_range
			f.sunder += b.b_sunder
			f.gold += b.b_gold
			f.overdrive = f.overdrive or b.b_overdrive > 0
			f.tempo = f.tempo or (b.b_tempo > 0 and fmod(S.time, 10.0) < 3)
			f.light = f.light or b.b_light > 0
			f.brk = f.brk or b.b_break > 0
			f.rush = f.rush or b.b_rush > 0
		t.buff = f


## Grave Anvil: crushes enemies that aren't moving; moving ones take 30%.
func anvil_slam(t: Tower, area: Array, mult: float) -> void:
	var h := S.hero
	t.shots += 1
	t.fired_at = S.time
	t.hit_at = t.pos()
	var base := t.dmg * S.mod_tower_dmg * mult * tower_mode_mul()
	if h.aura and near_aura(t):
		base *= 1 + h.aura * (1 + sb("aura"))
	if t.buff:
		base *= 1 + t.buff.dmg
		if t.buff.overdrive and randf() < 0.1:
			base *= 3
	if t == S.drained:
		base *= 0.5
	var hits := area.duplicate()
	if S.sig.get("anvil", false):
		for o in S.enemies:
			if o.dead or area.has(o):
				continue
			for e in area:
				if absf(o.d - e.d) <= 80 and S.map.same_road(o.lane, o.d, e.lane, e.d):
					hits.append(o)
					ring(o.x, o.y, 14, t.color, 0.25)
					break
	for e in hits:
		var stopped: bool = e.stun_t > 0 or e.blocked or e.taunt_t > 0
		var d := base * (1 + minf(t.press_cap, t.press * e.still_t) if stopped else 0.3)
		if stopped and t.crush_exec and not e.boss and (e.hp - d) / e.max <= t.crush_exec:
			damage(e, e.hp + 1, t, 1)
			ring(e.x, e.y, e.r + 10, 0xffffff, 0.4, true)
			continue
		apply_hit(t, e, d)
		# Crushing Tide: slammed at full pressure, it takes more damage for a moment
		if t.tide and t.press * e.still_t >= t.press_cap:
			add_vuln(e, "crush", 0.15, 1.5)
		# Pin: can't pin the same enemy again until 2s after its last pin ended
		if stopped and t.pin and e.pin_cd <= 0:
			var pin_time := t.pin / 2 if e.boss else t.pin
			e.stun_t = maxf(e.stun_t, pin_time)
			e.pin_cd = pin_time + 2.0
	if t.shackle and t.shots % 4 == 0:
		for e in hits:
			e.stun_t = maxf(e.stun_t, 0.5 if e.boss else 1.0)
		ring(t.x, t.y, t_range(t) + 10, 0x9a7cff, 0.5)
	ring(t.x, t.y, t_range(t), t.color, 0.35, true)
	if mult >= 1:
		do_shake(0.002, 90)
	sfx("boom")
	if t.after and mult >= 1:
		later(0.5, func():
			if not S.towers.has(t):
				return
			var a := in_range(t.x, t.y, t_range(t))
			if a.size():
				anvil_slam(t, a, 0.5))


func super_power(t: Tower) -> bool:
	var R_ := t_range(t)
	var area := in_range(t.x, t.y, R_)
	if area.is_empty():
		return false
	t.sp_idx = (t.sp_idx + 1) % t.parents.size()
	var k: String = t.parents[t.sp_idx]
	var d: float = t.dmg * S.mod_tower_dmg * (1 + t.buff.dmg if t.buff else 1.0)
	var hit := func(list: Array, m: float, each = null):
		for e in list:
			damage(e, d * m, t)
			if not e.dead and each:
				each.call(e)
	match k:
		"arcane":
			hit.call(area, 6.0, func(e):
				if not e.pushback_immune:
					if not (e.push_t > 0):
						e.push_spd = 0
					e.push_t = maxf(e.push_t, 1.5)
					e.push_spd = maxf(e.push_spd, 120)
				e.brittle = maxf(e.brittle, 0.3)
				e.brittle_t = maxf(e.brittle_t, 5)
				shred_enemy(e, 1.0, 5))
			for i in 3:
				ring(t.x, t.y, R_ * (1 - i * 0.25), 0xb07cff, 0.7 + i * 0.15, true, { shrink = true })
			do_shake(0.012, 300)
		"plasma":
			hit.call(area, 10.0)
			zone({ x = t.x, y = t.y, r = R_ * 0.7, t = 4.0, dps = d * 0.8, color = col(0xff7a3d) })
			ring(t.x, t.y, R_, 0xff7a3d, 0.8, true)
			ring(t.x, t.y, R_ * 0.6, 0xffffff, 0.5, true)
			ring(t.x, t.y, R_ * 1.1, 0xffd36e, 1.1)
			do_shake(0.025, 450)
			sfx("boom")
		"frost":
			hit.call(area, 1.0, func(e):
				e.stun_t = maxf(e.stun_t, 0.8 if e.boss else 2.5)
				e.brittle = maxf(e.brittle, 0.4)
				e.brittle_t = maxf(e.brittle_t, 5)
				shred_enemy(e, 1.0, 5)
				ring(e.x, e.y, e.r + 8, 0xdff6ff, 0.8, true))
			ring(t.x, t.y, R_, 0x9fe6ff, 1.0, true)
			ring(t.x, t.y, R_ * 0.5, 0xffffff, 0.6, true)
			do_shake(0.01, 250)
		"tesla":
			for i in 12:
				later(i * 0.07, func():
					var live := in_range(t.x, t.y, R_)
					if live.is_empty():
						return
					var e: Enemy = pick(live)
					damage(e, d * 5, t)
					if not e.dead:
						e.stun_t = maxf(e.stun_t, 0.15 if e.boss else 0.4)
					fx_add({ k = "bolt", x = e.x, y = e.y, color = col(0x9cf4dd), t = 0.3, seed = randf() * 1000 })
					ring(e.x, e.y, 26, 0x9cf4dd, 0.3, true))
			do_shake(0.01, 700)
		"beacon":
			for o in S.towers:
				if o.pos().distance_to(t.pos()) <= 260:
					o.ascend_t = 6
					fx_add({ k = "pillar", x = o.x, y = o.y, w = 8.0, color = col(0xffd36e), t = 0.8 })
			ring(t.x, t.y, 260, 0xffd36e, 1.0, true)
		"anvil":
			hit.call(area, 8.0, func(e): e.stun_t = maxf(e.stun_t, 0.5 if e.boss else 1.5))
			for i in 3:
				later(i * 0.15, func(): ring(t.x, t.y, R_ * (0.5 + i * 0.3), 0xc8a26a, 0.6, true))
			do_shake(0.035, 500)
			sfx("boom")
		"laser":
			var top: Enemy = area[0]
			for e in area:
				if e.hp > top.hp:
					top = e
			damage(top, d * 30, t)
			hit.call(in_range(top.x, top.y, 70).filter(func(e): return e != top), 8.0)
			fx_add({ k = "pillar", x = top.x, y = top.y, w = 16.0, color = col(0xff6fa0), t = 0.9 })
			ring(top.x, top.y, 70, 0xff6fa0, 0.7, true)
			do_shake(0.02, 300)
		"disc":
			for i in 8:
				throw_disc(t, null, 3.0, Vector2.from_angle(i * TAU / 8 + randf() * 0.3), 10)
			ring(t.x, t.y, 60, 0x8cf0ff, 0.6, true)
			do_shake(0.012, 300)
		"mortar":
			for i in 10:
				later(0.3 + i * 0.12, func():
					var live := in_range(t.x, t.y, R_)
					var x: float
					var y: float
					if live.size():
						var e: Enemy = pick(live)
						x = e.x + (randf() - 0.5) * 30
						y = e.y + (randf() - 0.5) * 30
					else:
						var a := randf() * TAU
						var rr := randf() * R_ * 0.8
						x = t.x + cos(a) * rr
						y = t.y + sin(a) * rr
					hit.call(in_range(x, y, 60), 4.0)
					line(x - 80, y - 420, x, y, 0xffb35c, 0.2, 6, { l1 = 0 })
					ring(x, y, 60, 0xff8a3d, 0.5, true)
					do_shake(0.006, 100))
	ring(t.x, t.y, 34, t.color, 0.5, true)
	return true


# ---------- the hero's ability ----------
## auto: cast by Sunforge, which skips Orbital Strike's ready-then-fire step.
func use_ability(auto := false) -> void:
	var h := S.hero if S else null
	if h == null or h.ko > 0 or h.ab.t > 0 or S.over or S.paused or h.data.spells or h.stun_t > 0:
		return
	if has_debuff("silenced"):
		if not auto:
			say("Silenced: your hero's ability can't be used this wave.")
		return
	var a := h.ab
	if a.id == "pierce" and pierce_goal() == null:
		say("No target for " + a.name + ". Press F to set an aim point.")
		return
	if a.id == "strike" and S.pointer == null and S.aim == null and live_enemies().is_empty():
		say("No target for " + a.name + ".")
		return
	# with an aim point set, Piercing Shot holds fire (and keeps its charge) until an enemy is on its line
	if a.id == "pierce" and S.pierce_at == null and not pierce_cursor() and S.aim != null and pierce_line(h, a, S.aim).is_empty():
		say("No enemy on the aim line yet. Piercing Shot holds its fire.")
		return
	# Orbital Strike: the first press readies it and shows the blast, the second fires at the cursor
	if a.id == "strike" and not auto and not S.strike_ready:
		S.strike_ready = true
		say("Orbital Strike ready: press Q again or click to fire at the cursor. Esc cancels.")
		refresh("build_bar")
		return
	S.strike_ready = false
	a.t = a.cd
	quest_break("ability")
	cast_ability(false)


## Runs the ability's effect. Free casts (Blade Dancer) don't touch the cooldown.
func cast_ability(_free: bool) -> void:
	_as_ability({ left = SECOND_WIND_MAX }, func(): _cast_ability(_free))


func _cast_ability(_free: bool) -> void:
	var h := S.hero
	var a := h.ab
	if a.id == "pierce":
		piercing_shot(h, a)
		return
	sfx("ability")
	# an ability with a cast animation (the Vanguard's and Gale's) lands at its release moment in the clip, not at
	# once; it is lost if the hero is knocked out first
	if a.release > 0:
		h.ab_at = S.time
		var at := h.pos()
		var goal = null
		if a.id == "slam":
			# the shield comes down just ahead of the hero, toward the nearest enemy it can reach (else straight on)
			var near := in_range(h.x, h.y, a.r)
			near.sort_custom(func(p, q): return hyp(p.x - h.x, p.y - h.y) < hyp(q.x - h.x, q.y - h.y))
			goal = near[0] if near.size() else null
		elif a.id == "stream":
			# Air Strike needs no target: it goes where it's aimed (the cursor, the aim point, else the lead enemy in reach)
			at = h.pos() + strike_aim(h, a) * a.r
			h.stream_dir = strike_aim(h, a) # locked as it casts: Gale turns to it and the slam lays the trail that way
		if goal != null:
			h.aim_x = goal.x
			h.aim_y = goal.y
			at = goal.pos()
		var dir := (at - h.pos()).normalized() if at != h.pos() else Vector2.ZERO
		later(a.release, func():
			if S.hero == h and h.ko <= 0 and not S.over:
				_ability_effect(h, a, dir))
		return
	_ability_effect(h, a, Vector2.ZERO)


## What the ability does as it lands. dir: the way the hero faced as it cast (Shield Slam lands that far ahead).
func _ability_effect(h: Hero, a: Ability, dir: Vector2) -> void:
	match a.id:
		"slam":
			slam(h, a, 1.0, h.pos() + dir * SLAM_AHEAD if dir != Vector2.ZERO else null)
		"nova":
			rift_nova(h, a)
		"bulwark":
			bulwark_shield(h, a)
		"overdrive":
			h.od_t = a.dur
			h.od_bonus = 0
			ring(h.x, h.y, 60, 0xff6f6f, 0.6, true)
			do_shake(0.004, 120)
		"strike":
			orbital_strike(h, a)
		"whirl":
			whirlwind(h, a)
		"stream":
			air_stream(h, a, dir)
		"stasis":
			S.stasis_t = a.dur
			S.stasis_at = h.pos()
			if a.anchor:
				for e in in_range(h.x, h.y, a.r):
					e.stun_t = maxf(e.stun_t, 0.5 if e.boss else 1.5)
			ring(h.x, h.y, a.r, 0x7fd4ff, 0.7, true)
		_:
			S.overclock_t = a.dur
			S.overclock_at = h.pos()
			ring(h.x, h.y, a.r, 0xb07cff, 0.6, true)


func bulwark_shield(h: Hero, a: Ability) -> void:
	h.shield = a.dmg * 5 * (1.5 if a.overflow else 1.0)
	h.shield_max = h.shield
	h.shield_t = a.dur
	h.soaked = 0
	ring(h.x, h.y, 34, 0x9af0ff, 0.6, true)
	do_shake(0.004, 120)


## Adds to the hero's shield (Gale's abilities, the Hero Shrine). Only the Bulwark Shield bursts when it ends.
func give_shield(h: Hero, amt: float, dur: float) -> void:
	if amt <= 0:
		return
	h.shield += amt
	h.shield_max = maxf(h.shield_max if h.shield_t > 0 else 0.0, h.shield)
	h.shield_t = maxf(h.shield_t, dur)
	ring(h.x, h.y, 30, 0x9af0ff, 0.4, true)


## Gale: a spinning strike that throws nearby enemies far back along the path and shields the hero.
func whirlwind(h: Hero, a: Ability) -> void:
	var x := h.x
	var y := h.y
	for e in in_range(x, y, a.r):
		damage(e, ab_dmg(h, a))
		if e.dead:
			continue
		push_back(e, 0.6, a.power * (1 + sb("knock")), h)
		e.stun_t = maxf(e.stun_t, a.stun * (0.5 if e.boss else 1.0))
		if h.knock_slow:
			slow_enemy(e, h.knock_slow, 2.0)
	give_shield(h, h.max_hp * a.mult, a.dur)
	for i in 3:
		later(0.08 * i, func(): ring(x, y, a.r * (0.5 + 0.25 * i), 0xd8f6ff, 0.3))
	ring(x, y, a.r, 0x9af0ff, 0.45, true)
	do_shake(0.006, 180)


## Gale: a beam of wind toward the lead enemy. After a moment every enemy it caught is stunned and hit,
## and the hero gains a shield worth a share of the damage dealt.
## Air Stream's target: the enemy furthest along the path (a boss first) within its reach, on screen. None: it can't
## be cast.
func stream_target(h: Hero, a: Ability) -> Enemy:
	var best: Enemy = null
	for e in in_range(h.x, h.y, a.r).filter(in_view):
		if best == null or (e.boss and not best.boss) or (e.boss == best.boss and e.d > best.d):
			best = e
	return best


## Where Gale aims Air Strike: where it was just aimed by hand (held Q / its button), else the cursor, else the aim
## point (F), else the lead enemy in reach, else straight on the way it faces. It needs no target: it can always be
## cast and aimed.
func strike_aim(h: Hero, a: Ability) -> Vector2:
	var at = S.pierce_at if S.pierce_at != null else (S.pointer if S.pointer != null else S.aim)
	if at == null:
		var goal := stream_target(h, a)
		at = goal.pos() if goal != null else null
	if at != null and (at as Vector2).distance_to(h.pos()) > 1.0:
		return ((at as Vector2) - h.pos()).normalized()
	var face := Vector2(h.aim_x - h.x, h.aim_y - h.y)
	return face.normalized() if face.length() > 1.0 else Vector2.RIGHT


## Air Strike lets go (0.60s into air_strike, Gale.release): the shield slams down and lays a wind trail a.r long the
## way it was aimed as it cast (locked). Enemies on it are pushed back at once; after a.dur the whole trail blasts
## (strike_blast): damage and stun to every enemy on it, and a shield from what that dealt. The board's 3D effect
## sets the blast off (its blast_triggered) when Gale is drawn live; otherwise the game's own timer does.
func air_stream(h: Hero, a: Ability, dir := Vector2.ZERO) -> void:
	if dir == Vector2.ZERO:
		dir = strike_aim(h, a)
	var ux := dir.x
	var uy := dir.y
	var x1 := h.x
	var y1 := h.y
	var x2 := h.x + ux * a.r
	var y2 := h.y + uy * a.r
	var caught := _on_strike(x1, y1, ux, uy, a)
	h.stream_at = S.time
	h.stream_dir = Vector2(ux, uy)
	if not h.beam_3d:
		line(x1, y1, x2, y2, 0xd8f6ff, a.dur, a.w * 2)
		line(x1, y1, x2, y2, 0x9af0ff, a.dur, a.w * 0.7)
	if a.downdraft:
		zone({ line = true, x = x1, y = y1, x1 = x1, y1 = y1, x2 = x2, y2 = y2, r = a.w, t = 3.0, slow = 0.5, color = 0xd8f6ff })
	for e in caught:
		push_back(e, 0.25, 140 * (1 + sb("knock")), h)
		ring(e.x, e.y, e.r + 6, 0xd8f6ff, a.dur)
	var st := { x1 = x1, y1 = y1, ux = ux, uy = uy, caught = caught, done = false, run = S, a = a }
	h.strike = st
	# the board's effect sets it off on its own blast; this timer is the fallback (no live model, or the effect couldn't
	# show), a little later so the effect's blast wins when there is one. It only ever goes off once (st.done).
	later(a.dur + (1.0 if h.beam_3d else 0.0), func(): strike_blast(h, st))


## Enemies Air Strike would catch if it were cast toward goal now (the held-aim preview).
func strike_line(h: Hero, a: Ability, goal: Vector2) -> Array:
	var u := goal - h.pos()
	if u.length() < 1:
		return []
	u = u.normalized()
	return _on_strike(h.x, h.y, u.x, u.y, a)


## Enemies on Air Strike's trail from (x1, y1) along (ux, uy).
func _on_strike(x1: float, y1: float, ux: float, uy: float, a: Ability) -> Array:
	return S.enemies.filter(func(e):
		if e.dead:
			return false
		var along: float = (e.x - x1) * ux + (e.y - y1) * uy
		var off: float = absf((e.x - x1) * uy - (e.y - y1) * ux)
		return along > -10 and along <= a.r and off <= a.w + e.r)


## Air Strike's whole trail blasts, once: every enemy on it now, or caught by the slam, takes the damage and the stun;
## Gale gains a shield from what it dealt. st: the strike from air_stream (null or done: nothing happens).
func strike_blast(h: Hero, st) -> void:
	if st == null or st.done or st.run != S or S.over:
		return
	st.done = true
	var a: Ability = st.a
	var hits: Array = st.caught.duplicate()
	for e in _on_strike(st.x1, st.y1, st.ux, st.uy, a):
		if not hits.has(e):
			hits.append(e)
	var dealt := 0.0
	for e in hits:
		if e.dead:
			continue
		var before: float = e.hp
		damage(e, ab_dmg(h, a))
		dealt += before - maxf(0.0, e.hp)
		if not e.dead:
			e.stun_t = maxf(e.stun_t, a.stun * (0.5 if e.boss else 1.0))
		ring(e.x, e.y, e.r + 10, 0x9af0ff, 0.35, true)
	if not h.beam_3d:
		line(st.x1, st.y1, st.x1 + st.ux * a.r, st.y1 + st.uy * a.r, 0xffffff, 0.15, a.w)
	do_shake(0.006, 160)
	if S.hero.ko <= 0:
		give_shield(S.hero, dealt * a.mult, 6.0)


## Drops a pending Air Strike blast (the effect was cancelled: the hero's model is gone, the run is over).
func cancel_strike(h: Hero) -> void:
	if h and h.strike != null:
		h.strike.done = true
		h.strike = null


func end_shield(h: Hero) -> void:
	var a := h.ab
	if a.id != "bulwark":
		h.shield = 0
		h.shield_t = 0
		h.soaked = 0
		return
	# the burst is its own base damage plus 60% of what the shield really soaked (not the hero's max HP)
	var dmg := a.dmg + h.soaked * 0.6
	h.burst_at = S.time
	for e in in_range(h.x, h.y, a.r):
		damage(e, dmg)
	if a.overflow and h.shield > 0:
		h.hp = minf(h.max_hp, h.hp + h.shield)
	ring(h.x, h.y, a.r, 0x9af0ff, 0.45, true)
	do_shake(0.006, 160)
	h.shield = 0
	h.shield_t = 0
	h.soaked = 0


## Damage to the hero goes through the Bulwark Shield first.
func hurt_hero(h: Hero, loss: float) -> void:
	loss *= (1 - minf(0.5, sb("armor"))) * (1 + h.shred if h.shred_t > 0 else 1.0)
	if h.shield > 0:
		var soak := minf(h.shield, loss)
		h.shield -= soak
		h.soaked += soak
		loss -= soak
		if h.shield <= 0:
			end_shield(h)
	if h.mana_shield and h.mana > 0 and loss > 0:
		var soak2 := minf(h.mana * 2, loss)
		h.mana -= soak2 / 2
		loss -= soak2
	if h.aegis and loss > 0:
		h.debt += loss # paid off over 4 seconds in update()
		loss = 0
	h.hp -= loss
	if S.heroics.get("retribution", 0):
		h.ret_store += loss


func toughest() -> Enemy:
	var best: Enemy = null
	for e in S.enemies:
		if e.dead:
			continue
		if best == null or (e.boss and not best.boss) or (e.boss == best.boss and e.hp > best.hp):
			best = e
	return best


func orbital_strike(h: Hero, a: Ability) -> void:
	var tough := toughest()
	var at = null
	if S.pointer != null:
		at = Vector2(clampf(S.pointer.x, 0, W), clampf(S.pointer.y, 0, H))
	elif S.aim != null:
		at = S.aim
	elif tough:
		at = tough.pos()
	if at == null:
		return
	sfx("snipe")
	line(at.x, 0, at.x, at.y, 0xffd36e, 0.8, 2)
	ring(at.x, at.y, a.r, 0xff5d6c, 0.8)
	var boom := func(x: float, y: float, r: float, mult: float):
		for e in in_range(x, y, r):
			var cm := ab_crit_mul(h)
			damage(e, hero_dmg() * a.mult * mult * (1 + h.headhunter if e.boss else 1.0) * cm, null, 0, cm > 1)
		line(x, 0, x, y, 0xffffff, 0.25, 10 * mult)
		ring(x, y, r, 0xffd36e, 0.5, true)
		if a.scorch:
			zone({ x = x, y = y, r = r * 0.8, t = 4.0, dps = hero_dmg() * 0.3, color = 0xff8a3d })
		if h.black_hole and mult >= 1.0:
			open_black_hole(x, y)
		if a.rad_t > 0 and mult >= 1.0:
			# Radiation Field: a glowing patch that keeps burning and slowing whatever walks through it
			zone({ x = x, y = y, r = r * 0.9, t = a.rad_t, dps = hero_dmg() * a.rad_dps, slow = 0.3, color = 0x7dff4a, rad = true })
	later(0.8, func():
		boom.call(at.x, at.y, a.r, 1.0)
		do_shake(0.014, 280)
		sfx("boom")
		if a.carpet:
			for i in 3:
				var ang := randf() * TAU
				var dd := a.r * 0.9
				later(0.15 * (i + 1), func(): boom.call(at.x + cos(ang) * dd, at.y + sin(ang) * dd, a.r * 0.7, 0.5)))


## How far ahead of the Vanguard's feet its Shield Slam lands (the model's SlamPoint, 0.8 m in front of a 1.9 m hero).
const SLAM_AHEAD := 14.0

## Shield Slam's full hit: its own damage plus a share of the hero's armor (100 armor + 100 at the start).
func slam_dmg(h: Hero, a: Ability) -> float:
	return a.dmg + h.armor * a.armor_mul


## Which way along the path Shield Slam's shockwave runs from distance d: away from the hero, so it carries on
## through the enemies coming at it (-1 toward the spawn, +1 toward the base).
func _slam_way(h: Hero, d: float, lane := 0) -> float:
	var back := pos_at(maxf(0.0, d - 12.0), lane)
	var on := pos_at(minf(S.map.path_len, d + 12.0), lane)
	return -1.0 if hyp(back.x - h.x, back.y - h.y) >= hyp(on.x - h.x, on.y - h.y) else 1.0


## Stun or slow from Shield Slam: bosses get half as long.
func _slam_t(e: Enemy, t: float) -> float:
	return t * (0.5 if e.boss else 1.0)


## at: where the shield hits the ground (the hero's feet if not given). The nearest enemies there (a.targets of
## them) take the full hit and are stunned; then a shockwave runs a.reach on down the path, hitting everything else
## for half and slowing it. The hero gains a shield: a base amount plus more for every enemy hit.
func slam(h: Hero, a: Ability, mult: float, at = null) -> void:
	var x: float = at.x if at != null else h.x
	var y: float = at.y if at != null else h.y
	var full := slam_dmg(h, a) * mult
	var reach := a.reach * (1.5 if a.magnet else 1.0) * mult
	# the full hit: the enemies nearest the shield, within the slam's reach of the hero
	var front := in_range(h.x, h.y, a.r)
	front.sort_custom(func(p, q): return hyp(p.x - x, p.y - y) < hyp(q.x - x, q.y - y))
	front = front.slice(0, maxi(1, a.targets))
	var hit := {}
	for e in front:
		hit[e] = true
		damage(e, full)
		e.stun_t = maxf(e.stun_t, _slam_t(e, a.stun * mult))
		ring(e.x, e.y, 22, 0xffffff, 0.3, true)
	ring(x, y, 30, 0x5fe39a, 0.4, true)
	do_shake(0.012 if mult >= 1 else 0.007, 220)
	# the shockwave starts at the furthest enemy it slammed (else where the shield landed) and runs away from the hero
	var sp := S.map.near_spot(Vector2(x, y))
	var d0: float = sp.d
	var ln: int = sp.lane
	if front.size():
		d0 = front[0].d
		ln = front[0].lane
		var way0 := _slam_way(h, d0, ln)
		for e in front:
			if S.map.same_road(e.lane, e.d, ln, d0):
				d0 = minf(d0, e.d) if way0 < 0 else maxf(d0, e.d)
	var way := _slam_way(h, d0, ln)
	var swept := [0]
	var steps := 8
	for i in steps:
		var lo := reach * i / steps
		var hi := reach * (i + 1) / steps
		later(0.05 * (i + 1), func():
			if S.over:
				return
			var a_d := d0 + way * lo
			var b_d := d0 + way * hi
			var dmin := minf(a_d, b_d) - 6.0
			var dmax := maxf(a_d, b_d) + 6.0
			for e in S.enemies:
				if e.dead or hit.has(e) or e.d < dmin or e.d > dmax or not S.map.same_road(e.lane, e.d, ln, e.d):
					continue
				hit[e] = true
				swept[0] += 1
				damage(e, full * 0.5)
				slow_enemy(e, a.slow, _slam_t(e, a.slow_t * mult))
				if a.magnet and not e.pushback_immune:
					e.d = back_d(e, 50)
			var p := pos_at(clampf(b_d, 0.0, S.map.path_len), ln)
			ring(p.x, p.y, 26, 0x9af0ff, 0.35, true)
			if i == steps - 1 and S.hero == h and h.ko <= 0:
				give_shield(h, swept[0] * a.shield_per * mult, a.dur))
	# the shield: the base amount plus the enemies the full hit landed on (the shockwave's are added as it ends)
	if h.ko <= 0:
		give_shield(h, (a.shield + front.size() * a.shield_per) * mult, a.dur)
	if mult < 1:
		return
	if a.rings:
		for i in 3:
			later(0.18 * (i + 1), func():
				var rr := 100.0 * (1.3 + 0.3 * i)
				for e in in_range(x, y, rr):
					damage(e, full * 0.4)
					if not e.pushback_immune:
						e.d = back_d(e, 20)
				ring(x, y, rr, 0x9af0ff, 0.35))
	if a.molten:
		zone({ x = x, y = y, r = 80.0, t = 4.0, dps = a.dmg * 0.6, slow = 0.35, color = 0xff8a3d })
	if a.echo:
		later(1.0, func(): if S.hero == h and h.ko <= 0: slam(h, a, 0.5, Vector2(x, y)))


func _nova_blast(a: Ability, x: float, y: float, r: float, dmg: float, depth: int) -> void:
	var hit := in_range(x, y, r)
	for e in hit:
		damage(e, dmg)
	ring(x, y, r, 0xff6fd8 if depth else 0xb07cff, 0.45, true)
	if a.chain_n and depth < 3:
		for e in hit:
			if e.dead:
				var ex: float = e.x
				var ey: float = e.y
				later(0.12, func(): _nova_blast(a, ex, ey, 55, dmg * 0.5, depth + 1))


## Rift Nova hits for its damage times how much the hero's own damage has grown (upgrades, shrines, Overdrive's
## crits aside), so it keeps up with the hero instead of staying at its base number.
func nova_dmg(h: Hero, a: Ability) -> float:
	return a.dmg * hero_dmg() / maxf(1.0, h.data.dmg)


func rift_nova(h: Hero, a: Ability) -> void:
	var nd := nova_dmg(h, a)
	if a.dash and S.pointer != null:
		var dx: float = S.pointer.x - h.x
		var dy: float = S.pointer.y - h.y
		var d := hyp(dx, dy)
		if d == 0:
			d = 1
		var len := minf(220, d)
		var nx := h.x + dx / d * len
		var ny := h.y + dy / d * len
		for i in 6:
			zone({ x = h.x + (nx - h.x) * i / 5.0, y = h.y + (ny - h.y) * i / 5.0, r = 26.0, t = 3.0, dps = nd * 0.5, color = 0xff6f6f })
		line(h.x, h.y, nx, ny, 0xffffff, 0.3, 6)
		h.x = nx
		h.y = ny
		h.tx = null
	if a.hole:
		var x := h.x
		var y := h.y
		for e in in_range(x, y, a.r):
			e.stun_t = maxf(e.stun_t, 1.5)
		zone({ x = x, y = y, r = a.r, t = 1.5, color = 0x9a7cff, vortex = true })
		later(1.5, func():
			_nova_blast(a, x, y, a.r, nd * 1.5, 0)
			do_shake(0.015, 300)
			sfx("boom"))
	else:
		_nova_blast(a, h.x, h.y, a.r, nd, 0)
		do_shake(0.006, 180)
	if a.twin:
		var tough: Enemy = null
		for e in S.enemies:
			if not e.dead and (tough == null or e.hp > tough.hp):
				tough = e
		if tough:
			later(0.25, func(): _nova_blast(a, tough.x, tough.y, a.r * 0.8, nd, 0))


## Enemies a shot from the hero toward goal would pass through.
func pierce_line(h: Hero, a: Ability, goal) -> Array:
	var dx: float = goal.x - h.x
	var dy: float = goal.y - h.y
	var len := hyp(dx, dy)
	if len == 0:
		len = 1
	var ux := dx / len
	var uy := dy / len
	var w := a.w * (3.0 if a.rail else 1.0)
	return S.enemies.filter(func(e):
		if e.dead or not in_view(e):
			return false
		var along: float = (e.x - h.x) * ux + (e.y - h.y) * uy
		var off: float = absf((e.x - h.x) * uy - (e.y - h.y) * ux)
		return along > 0 and off <= w + e.r)


## Critical Payload: ability hits roll for a crit like normal attacks.
func ab_crit_mul(h: Hero) -> float:
	if h.ab_crit and randf() < h.crit + sb("crit"):
		return h.crit_dmg
	return 1.0


## Piercing Shot can follow the cursor instead of the aim point (a setting).
func pierce_cursor() -> bool:
	return bool(Save.settings.get("pierce_cursor", false))


## Where Piercing Shot fires: where it was just aimed (held Q / its button), else the cursor (in cursor mode), else the
## aim point, else the lead enemy.
func pierce_goal():
	if S.pierce_at != null:
		return S.pierce_at
	if pierce_cursor() and S.pointer != null:
		return S.pointer
	if S.aim != null:
		return S.aim
	return lead_enemy()


func lead_enemy() -> Enemy:
	var best: Enemy = null
	for e in S.enemies:
		if e.dead:
			continue
		if best == null or (e.boss and not best.boss) or (e.boss == best.boss and e.d > best.d):
			best = e
	return best


## Abilities aimed by hand (locked fire): the Sniper's Piercing Shot and Gale's Air Strike.
func held_aim(h: Hero) -> bool:
	return h != null and (h.ab.id == "pierce" or h.ab.id == "stream")


## Piercing Shot and Air Strike are aimed by hand: holding Q (or clicking its button) shows the exact path to the
## cursor and who it will hit, and letting go of Q (or clicking the map) fires it there. Returns false when the
## hero has neither.
func pierce_aim_start(click := false) -> bool:
	var h := S.hero if S else null
	if not held_aim(h):
		return false
	if h.ko > 0 or h.ab.t > 0 or S.over or S.paused or h.stun_t > 0:
		use_ability() # says why it can't fire
		return true
	S.pierce_aiming = true
	S.pierce_click = click
	if click:
		say("Aim %s: click the map to fire. Esc cancels." % h.ab.name)
	refresh("build_bar")
	return true


## Fires the Piercing Shot or Air Strike being aimed at (x, y) (the cursor when Q is let go), or at the usual goal off the map.
func pierce_aim_fire(at = null) -> void:
	if not S.pierce_aiming:
		return
	S.pierce_aiming = false
	S.pierce_click = false
	S.pierce_at = at if at != null else S.pointer
	use_ability()
	S.pierce_at = null
	refresh("build_bar")


func piercing_shot(h: Hero, a: Ability) -> void:
	var lead := lead_enemy()
	var goal = pierce_goal()
	if goal == null:
		return
	var dx: float = goal.x - h.x
	var dy: float = goal.y - h.y
	var len := hyp(dx, dy)
	if len == 0:
		len = 1
	var ux := dx / len
	var uy := dy / len
	var w := a.w * (3.0 if a.rail else 1.0)
	var base := hero_dmg() * a.mult
	var hit := pierce_line(h, a, goal)
	var kills := 0
	for e in hit:
		var cm := ab_crit_mul(h)
		var d := base * (1 + h.headhunter if e.boss else 1.0) * cm
		var ex: bool = a.exec_r and not e.boss and (e.hp - d) / e.max <= 0.3
		if ex:
			d = e.hp + 1
		damage(e, d, null, 1 if ex else 0, cm > 1 and not ex)
		if e.dead:
			kills += 1
		if a.cluster:
			for o in in_range(e.x, e.y, 50):
				if o != e:
					damage(o, base * 0.4)
			ring(e.x, e.y, 50, 0xffb35d, 0.3, true)
	if h.black_hole:
		var mid := Vector2(goal.x, goal.y)
		if hit.size():
			mid = Vector2.ZERO
			for e in hit:
				mid += e.pos()
			mid /= hit.size()
		open_black_hole(mid.x, mid.y)
	var ex2 := h.x + ux * 2000
	var ey2 := h.y + uy * 2000
	line(h.x, h.y, ex2, ey2, 0xffd36e, 0.35, 14 if a.rail else 4, { pierce = true })
	if a.rail:
		zone({ line = true, x = h.x, y = h.y, x1 = h.x, y1 = h.y, x2 = ex2, y2 = ey2, r = w, t = 3.0, dps = hero_dmg() * 0.4, color = 0xffd36e })
	if a.bounce:
		var from = lead
		if hit.size():
			from = hit[0]
			for e in hit:
				if e.d > from.d:
					from = e
		if from == null:
			from = goal
		var done := {}
		for e in hit:
			done[e] = true
		for i in 5:
			var n: Enemy = null
			var nd := INF
			for e in S.enemies:
				if e.dead or done.has(e):
					continue
				var dd := hyp(e.x - from.x, e.y - from.y)
				if dd < nd:
					nd = dd
					n = e
			if n == null:
				break
			line(from.x, from.y, n.x, n.y, 0xffd36e, 0.3, 3)
			damage(n, base * 0.6)
			done[n] = true
			from = n
	if a.exec_r and kills:
		a.t = maxf(0, a.t - a.cd * minf(0.4, 0.1 * kills))
	do_shake(0.012 if a.rail else 0.005, 200)
	sfx("snipe")


func overcharge_burst() -> void:
	var at := S.overclock_at
	var h := S.hero
	for t in S.towers:
		if at.distance_to(t.pos()) <= h.ab.r:
			var list := in_range(t.x, t.y, t_range(t))
			if list.is_empty():
				continue
			list.sort_custom(by_d_desc)
			var e: Enemy = list[0]
			apply_hit(t, e, t.dmg * S.mod_tower_dmg * 3)
			line(t.x, t.y, e.x, e.y, 0xffffff, 0.3, 5)
			ring(e.x, e.y, 30, 0xb07cff, 0.4, true)
	do_shake(0.01, 250)
	sfx("boom")


# ---------- the Wizard's spells ----------
func freeze_for(e: Enemy, s: float, h: Hero) -> float:
	return s * 0.3 if e.boss else s + h.freeze_bonus


func freeze_enemy(e: Enemy, s: float, h: Hero) -> void:
	e.stun_t = maxf(e.stun_t, freeze_for(e, s, h))
	ring(e.x, e.y, e.r + 6, 0xdff6ff, 0.5, true)


func push_back(e: Enemy, dur: float, spd: float, h: Hero) -> void:
	if e.pushback_immune:
		return
	if h.cls == "wizard" and not e.dead:
		_wizard_push()
	if not (e.push_t > 0):
		e.push_spd = 0
	e.push_t = maxf(e.push_t, (0.35 if e.boss else 1.0) * dur * h.push_bonus)
	e.push_spd = maxf(e.push_spd, spd)
	# Tailwind: enemies Gale knocks back take more damage from towers for a moment
	if h.cls == "gale":
		e.spot = maxf(e.spot if e.spot_t > 0 else 0.0, R.tailwind)
		e.spot_t = maxf(e.spot_t, R.tailwind_time)


const HOLE_TIME := 3.0
const HOLE_R := 150.0
const HOLE_SHRED := 0.3
## Event Horizon: a black hole that, every quarter second for HOLE_TIME, drags the enemies within HOLE_R toward its
## middle (along the path; bosses a third of the way, anything that can't be pushed back stays put) and strips
## HOLE_SHRED of their armor for a few seconds.
func open_black_hole(x: float, y: float) -> void:
	S.holes.append({ x = x, y = y, t = HOLE_TIME, tick = 0.0 })
	ring(x, y, HOLE_R, 0x9b5cff, 0.6, true)


func _holes_step(dt: float) -> void:
	for b in S.holes:
		b.t -= dt
		b.tick -= dt
		if b.tick > 0:
			continue
		b.tick = 0.25
		var at := Vector2(b.x, b.y)
		for e in in_range(b.x, b.y, HOLE_R):
			shred_enemy(e, HOLE_SHRED, 3.0)
			e.pull_n = 0 # the hole doesn't wear off like a spell's pull
			pull_enemy(e, at, S.hero)
	S.holes = S.holes.filter(func(b): return b.t > 0)


const PULL_TIME := 0.3
## Air and earth spells clump enemies: each one hit slides along the path to the point of it nearest the spell's middle
## (looking a little way back and ahead of where it is), over PULL_TIME, then walks on. Bosses come a third of the way.
func pull_enemy(e: Enemy, at: Vector2, h: Hero) -> void:
	if e.pushback_immune or e.dead:
		return
	var best := e.d
	var bd := INF
	var reach := 260.0
	var d := maxf(MapInfo.C, e.d - reach)
	while d <= minf(S.map.path_len, e.d + reach):
		var q := pos_at(d, e.lane)
		var dd := q.distance_squared_to(at)
		if dd < bd:
			bd = dd
			best = d
		d += 4.0
	# Pulls wear off like pushes, so recasting on the same spot can't hold a group in place.
	if S.time - e.pull_at > R.push_wear_time:
		e.pull_n = 0
	var to := lerpf(e.d, best, (0.35 if e.boss else 1.0) * pow(R.push_wear, e.pull_n))
	e.pull_n += 1
	e.pull_at = S.time
	if absf(to - e.d) < 1.0:
		return
	e.pull_to = to
	e.pull_t = PULL_TIME
	e.pull_spd = absf(to - e.d) / PULL_TIME
	if h.cls == "wizard":
		_wizard_push() # moving enemies with spells counts toward Gale


## A spell's push-back wears off: each push on the same enemy within R.push_wear_time seconds is R.push_wear as long.
func spell_push(e: Enemy, dur: float, spd: float, h: Hero) -> void:
	if S.time - e.push_at > R.push_wear_time:
		e.push_n = 0
	push_back(e, dur * pow(R.push_wear, e.push_n), spd, h)
	e.push_n += 1
	e.push_at = S.time


## Moves an enemy back along the path, but never off the map: it stops on the first road tile
## (one still walking in from off the map isn't moved).
func back_d(e: Enemy, amt: float) -> float:
	return maxf(minf(e.d, MapInfo.C), e.d - amt)


func hit_area(x: float, y: float, r: float, dmg: float, each = null) -> void:
	for e in in_range(x, y, r):
		damage(e, dmg)
		if not e.dead and each:
			each.call(e)


func root_enemy(e: Enemy, s: float) -> void:
	e.stun_t = maxf(e.stun_t, s * 0.3 if e.boss else s)


func heal_hero(h: Hero, f: float) -> void:
	if h.ko <= 0:
		h.hp = minf(h.max_hp, h.hp + h.max_hp * f)
		ring(h.x, h.y, 24, 0x7dffb0, 0.5, true)


## Lightning that starts at the enemy nearest (x, y) and jumps to the nearest enemy it hasn't hit yet.
func chain_zap(h: Hero, x: float, y: float, jumps: int, dmg: float, color, each = null) -> void:
	var near := in_range(x, y, 80 * h.spell_r)
	var cur: Enemy = null
	for e in near:
		if cur == null or hyp(e.x - x, e.y - y) < hyp(cur.x - x, cur.y - y):
			cur = e
	var from = h.pos()
	var hit := {}
	var i := 0
	while cur and i <= jumps:
		hit[cur] = true
		line(from.x, from.y, cur.x, cur.y, color, 0.25, 3)
		damage(cur, dmg)
		if not cur.dead and each:
			each.call(cur)
		from = cur
		var nxt: Enemy = null
		var nd := 110.0
		for e in S.enemies:
			if e.dead or hit.has(e):
				continue
			var dd := hyp(e.x - from.x, e.y - from.y)
			if dd <= nd:
				nd = dd
				nxt = e
		cur = nxt
		i += 1


## A beam from the staff through (x, y): everything within w of the line, up to len long.
func line_hit(h: Hero, x: float, y: float, len: float, w: float, dmg: float, color, each = null) -> void:
	var dx := x - h.x
	var dy := y - h.y
	var d := hyp(dx, dy)
	if d == 0:
		d = 1
	var z := { x1 = h.x, y1 = h.y, x2 = h.x + dx / d * len, y2 = h.y + dy / d * len }
	for e in S.enemies:
		if not e.dead and seg_dist(e.x, e.y, z) <= w + e.r:
			damage(e, dmg)
			if not e.dead and each:
				each.call(e)
	line(z.x1, z.y1, z.x2, z.y2, color, 0.35, w * 0.8)
	line(z.x1, z.y1, z.x2, z.y2, 0xffffff, 0.25, 2)


## Lightning bolts on random enemies inside a circle, one every gap seconds.
func strikes(x: float, y: float, r: float, n: int, gap: float, dmg: float, each = null) -> void:
	for i in n:
		later(i * gap, func():
			var live := in_range(x, y, r)
			if live.is_empty():
				return
			var e: Enemy = pick(live)
			damage(e, dmg)
			if not e.dead and each:
				each.call(e)
			fx_add({ k = "bolt", x = e.x, y = e.y, color = 0x9cf4dd, t = 0.25, seed = randf() * 1000 }))


func burn_ground(x: float, y: float, r: float, t: float, dps: float, color = 0xff8a3d) -> void:
	zone({ x = x, y = y, r = r, t = t, dps = dps, color = color })


## The point on the path nearest (x, y), as a path distance, if it's within reach (else -1).
func path_point_near(x: float, y: float, reach: float) -> float:
	var sp := S.map.near_spot(Vector2(x, y))
	return sp.d if sp.dist < reach else -1.0


## Walls lock onto the grid: the centre of the path tile nearest the cursor.
func wall_spot(x: float, y: float):
	if S.map.free_path:
		# a hand-painted road has no tiles: lock onto the nearest point of the road
		var sp := S.map.near_spot(Vector2(x, y))
		if sp.dist > 140:
			return null
		var d0: float = sp.d
		var ln: int = sp.lane
		var p0 := pos_at(d0, ln)
		var a0 := pos_at(maxf(0, d0 - 6), ln)
		var b0 := pos_at(minf(S.map.path_len, d0 + 6), ln)
		return { d = d0, lane = ln, x = p0.x, y = p0.y, across = absf(b0.x - a0.x) > absf(b0.y - a0.y) }
	var best = null
	var bd := 140.0
	for cell in S.map.path_cells:
		var cx: float = cell.x * C + C / 2
		var cy: float = cell.y * C + C / 2
		var dd := hyp(cx - x, cy - y)
		if dd < bd:
			bd = dd
			best = Vector2(cx, cy)
	if best == null:
		return null
	var d := path_point_near(best.x, best.y, 30)
	if d < 0:
		return null
	var a := pos_at(maxf(0, d - 6))
	var b := pos_at(minf(S.map.path_len, d + 6))
	return { d = d, x = best.x, y = best.y, across = absf(b.x - a.x) > absf(b.y - a.y) }


## When a slamming wall (the Great Wall) hits the ground after it is raised, and how far in front of it.
const WALL_SLAM_AT := 0.85
const WALL_SLAM_AHEAD := 16.0


## The way a wall faces: along the path toward the enemies coming (they walk toward higher d).
func wall_front(w: Dictionary) -> Vector2:
	# a short look either side, so a wall at a bend faces along the piece of road it stands on
	var a := pos_at(maxf(0, w.d - 3), w.get("lane", 0))
	var b := pos_at(minf(S.map.path_len, w.d + 3), w.get("lane", 0))
	return (a - b).normalized() if a != b else Vector2.LEFT


## Seconds for one wall charge to come back.
func wall_recharge_time(h: Hero) -> float:
	return maxf(R.wall_recharge_min, R.wall_recharge * h.wall_cd_mul)


## Walls stand until they're destroyed (dur is unused). cost: the wall charges it takes.
func raise_wall(h: Hero, x: float, y: float, hp: float, _dur: float, pow: float, slam_dmg: float, more := {}, cost := 1) -> bool:
	if h.wall_charges < cost:
		return false
	var p = wall_spot(x, y)
	if p == null:
		return false
	h.wall_charges -= cost
	var dur := INF
	var w := { d = p.d, lane = p.get("lane", 0), x = p.x, y = p.y, across = p.across, hp = hp * h.wall_bonus, max = hp * h.wall_bonus, t = dur, T = dur,
		art = "greatwall" if slam_dmg else "stonewall", born = S.time, thorns = 0.0, color = null }
	w.merge(more, true)
	S.walls.append(w)
	if slam_dmg:
		# the Great Wall comes down 0.85s into its rise (its model's spawn clip), once, at its front base: a step
		# toward the enemies coming
		var at := Vector2(p.x, p.y) + wall_front(w) * WALL_SLAM_AHEAD
		later(WALL_SLAM_AT, func():
			hit_area(at.x, at.y, 45, slam_dmg * pow, func(e): e.stun_t = maxf(e.stun_t, 0.3 if e.boss else 1.0))
			ring(at.x, at.y, 45, 0xf2c14e, 0.4, true)
			do_shake(0.006, 140))
	do_shake(0.004, 120)
	return true


func flight(h: Hero, x: float, y: float) -> float:
	return maxf(0.12, hyp(x - h.x, y - h.y) / 650)


## A fireball flies from the staff to the target, then bursts.
func launch(h: Hero, x: float, y: float, color, size: float, land: Callable) -> void:
	var T := flight(h, x, y)
	fx_add({ k = "orb", x1 = h.x, y1 = h.y, x2 = x, y2 = y, r = size, color = color, t = T })
	later(T, land)


## What one enemy hit by a spell gets: freezes, stuns, roots, push-back, poison, exposure, armor break.
func _spell_each(sp: SpellData, h: Hero, p: float, push_only := [], at := Vector2.INF):
	var any := sp.freeze or sp.stun or sp.root or sp.push or sp.pull or sp.poison_dps or sp.expose or sp.armor_break
	if not any:
		return null
	return func(e: Enemy):
		if sp.freeze:
			freeze_enemy(e, sp.freeze, h)
		if sp.stun:
			e.stun_t = maxf(e.stun_t, sp.stun_boss if e.boss else sp.stun)
		if sp.root:
			root_enemy(e, sp.root)
		if sp.push and (push_only.is_empty() or push_only.has(e)):
			spell_push(e, sp.push, sp.push_speed, h)
		if sp.pull and at != Vector2.INF:
			pull_enemy(e, at, h)
		if sp.poison_dps:
			e.burn_t = maxf(e.burn_t, sp.poison_time)
			e.burn_dps = maxf(e.burn_dps, sp.poison_dps * p)
		if sp.expose:
			e.brittle = maxf(e.brittle, sp.expose)
			e.brittle_t = maxf(e.brittle_t, sp.expose_time)
			shred_enemy(e, 1.0, sp.expose_time)
		if sp.armor_break:
			e.brk = maxf(e.brk, sp.armor_break)
			e.brk_t = maxf(e.brk_t, sp.armor_break_time)


## The blast of an area spell at (x, y): damage, effects, burning ground, the ring and the shake.
func _spell_burst(sp: SpellData, h: Hero, x: float, y: float, p: float) -> void:
	var r := sp.r * h.spell_r
	var push_only := []
	if sp.push and sp.push_max > 0:
		push_only = in_range(x, y, r)
		push_only.sort_custom(func(a, b): return hyp(a.x - x, a.y - y) < hyp(b.x - x, b.y - y))
		push_only = push_only.slice(0, sp.push_max)
	var each = _spell_each(sp, h, p, push_only, Vector2(x, y))
	if sp.dmg or each:
		hit_area(x, y, r, sp.dmg * p, each)
	if sp.burn_time:
		burn_ground(x, y, r * sp.burn_r, sp.burn_time, sp.burn_dps * p, sp.burn_color if sp.burn_color.a > 0 else col(0xff8a3d))
	if sp.ring_time:
		ring(x, y, r, sp.color, sp.ring_time, sp.ring_fill, { shrink = sp.ring_shrink })
	if sp.shake:
		do_shake(sp.shake, 200 + sp.shake * 15000)
	if sp.boom:
		sfx("boom")


## Casts a spell at (x, y) with power p. Returns false when it can't be cast there (walls off the path).
func cast_spell(key: String, h: Hero, x: float, y: float, p: float) -> bool:
	if not _fire_ctx and Array(key.split("+")).has("fire"):
		return _as_fire(func(): return cast_spell(key, h, x, y, p))
	var sp: SpellData = DB.spells[key]
	var r := sp.r * h.spell_r
	var each = _spell_each(sp, h, p, [], Vector2(x, y))
	match sp.delivery:
		"launch":
			launch(h, x, y, sp.color, sp.size, func(): _spell_burst(sp, h, x, y, p))
		"delayed":
			ring(x, y, r, 0xff5d3d, sp.delay)
			later(sp.delay, func():
				_spell_burst(sp, h, x, y, p)
				line(x - 60, y - 400, x, y, 0xff9a3d, 0.25, 10))
		"map":
			for e in live_enemies():
				damage(e, sp.dmg * p)
				if not e.dead and each:
					each.call(e)
			ring(x, y, sp.r, sp.color, sp.ring_time, true)
			if sp.shake:
				do_shake(sp.shake, 300)
		"chain":
			chain_zap(h, x, y, sp.jumps, sp.dmg * p, sp.color, each)
		"line":
			line_hit(h, x, y, sp.length, sp.width, sp.dmg * p, sp.color, each)
		"strikes":
			strikes(x, y, r, sp.count, sp.gap, sp.dmg * p, each)
			ring(x, y, r, sp.color, sp.ring_time, false)
			if sp.shake:
				do_shake(sp.shake, 800)
		"toughest":
			var list := live_enemies()
			list.sort_custom(func(a, b): return a.hp > b.hp)
			for i in mini(sp.count, list.size()):
				var e: Enemy = list[i]
				later(i * sp.gap, func():
					if e.dead:
						return
					damage(e, sp.dmg * p)
					fx_add({ k = "pillar", x = e.x, y = e.y, w = 12.0, color = sp.color, t = 0.7 })
					ring(e.x, e.y, 40, sp.color, 0.5, true)
					do_shake(sp.shake, 120))
		"divine":
			var near := in_range(x, y, r)
			if near.is_empty():
				return true
			var top: Enemy = near[0]
			for e in near:
				if e.hp > top.hp:
					top = e
			damage(top, sp.dmg * p)
			fx_add({ k = "pillar", x = top.x, y = top.y, w = 10.0, color = sp.color, t = 0.5 })
			chain_zap(h, top.x, top.y, sp.jumps, sp.dmg * p * 0.5, sp.color)
		"wall":
			var more := {}
			if sp.wall_thorns:
				more.thorns = sp.wall_thorns * p
			if sp.wall_color.a > 0:
				more.color = sp.wall_color
			return raise_wall(h, x, y, sp.wall_hp + sp.wall_hp_per_wave * wave_no(), sp.wall_time, p, sp.wall_slam, more, sp.wall_cost)
		"zone":
			if sp.heal:
				heal_hero(h, sp.heal)
			zone({ x = x, y = y, r = r, t = sp.zone_time, dps = sp.zone_dps * p, slow = sp.zone_slow, color = sp.color, vortex = sp.zone_vortex,
				end_freeze = sp.zone_end_freeze, brk = sp.zone_break })
			if sp.implode_dmg:
				later(sp.zone_time, func():
					hit_area(x, y, r, sp.implode_dmg * p)
					ring(x, y, r, 0xb07cff, 0.6, true, { shrink = true })
					do_shake(0.01, 200))
		_: # area
			_spell_burst(sp, h, x, y, p)
			if sp.zone_time:
				zone({ x = x, y = y, r = r, t = sp.zone_time, dps = sp.zone_dps * p, slow = sp.zone_slow, color = sp.color, vortex = sp.zone_vortex,
					end_freeze = sp.zone_end_freeze, brk = sp.zone_break })
			if sp.heal:
				heal_hero(h, sp.heal)
			if sp.pillar:
				fx_add({ k = "pillar", x = x, y = y, w = 10.0, color = sp.color, t = 0.5 })
			if sp.fx_strikes:
				strikes(x, y, r, sp.fx_strikes, sp.fx_strike_gap, 0)
	return true


## Marks the circles and lines a spell draws as stand-ins, hidden under its painted effect.
func quietly(fn: Callable):
	var f0 := S.fx.size()
	var z0 := S.zones.size()
	var d0 := S.delayed.size()
	var out = fn.call()
	for i in range(f0, S.fx.size()):
		S.fx[i].quiet = true
	for i in range(z0, S.zones.size()):
		S.zones[i].quiet = true
	for i in range(d0, S.delayed.size()):
		var d: Dictionary = S.delayed[i]
		var g: Callable = d.fn
		d.fn = func(): quietly(g)
	return out


## Queues the painted effect of a spell (fx_spells.png) for the board to draw.
func spell_art(key: String, h: Hero, x: float, y: float) -> void:
	var sp: SpellData = DB.spells[key]
	if sp.art == "":
		return
	var r := (sp.art_r if sp.art_r else 60.0) * h.spell_r
	var base := { a = sp.art, x = x, y = y, r = r, tint = sp.art_tint, low = sp.art_low, fps = sp.art_fps }
	var area := func(at: float, more := {}):
		var it := base.duplicate()
		it.t0 = at
		if sp.art_dur:
			it.dur = sp.art_dur
			it.loop = sp.art_loop
		it.merge(more, true)
		S.art.append(it)
	if sp.art_mode == "fly":
		var T := flight(h, x, y)
		var fa := sp.art_fly if sp.art_fly != "" else sp.art
		S.art.append({ a = fa, fly = true, frames = (Array(sp.art_fly_frames) if sp.art_fly == "" else [0, 1, 2]), x1 = h.x, y1 = h.y, x2 = x, y2 = y,
			t0 = S.time, dur = T, tint = sp.art_tint, size = minf(1.3, 0.5 + r / 200) })
		area.call(S.time + T, { frames = Array(sp.art_hit_frames) } if sp.art_hit_frames.size() else {})
	elif sp.art_mode == "meteor":
		S.art.append({ a = sp.art, meteor = true, frames = [0, 1, 2], x = x, y = y, t0 = S.time, dur = 0.7, size = r / 95, tint = sp.art_tint })
		area.call(S.time + 0.7, { frames = [3, 4, 5, 6, 7], fps = 11.0 })
	elif sp.art_mode == "beam":
		S.art.append({ a = sp.art, beam = true, x1 = h.x, y1 = h.y, x2 = x, y2 = y, t0 = S.time, fps = 16.0, tint = sp.art_tint })
	else:
		area.call(S.time, { ang = atan2((y - h.y) * 0.75, x - h.x) } if sp.art_turn else {})


## What the readied runes cast: { key, spell, mana } or null.
func resolve_runes(runes: Array):
	if runes.is_empty():
		return null
	var key := Progress.spell_key(runes)
	if not DB.spells.has(key):
		return null
	return { key = key, spell = DB.spells[key], mana = DB.spells[key].mana }


## Two runes are kept (the oldest drops off); a third only when all three are one element mastered to level 10.
## An element just cast rests for 2 seconds before it can be readied again.
func ready_rune(k: String) -> void:
	var h := S.hero if S else null
	if h == null or h.ko > 0 or S.over or not S.rune_keys.has(k):
		return
	var el: String = S.rune_keys[k]
	if S.time < S.el_cd.get(el, 0.0):
		return
	var rr: Array = S.runes.duplicate()
	rr.append(el)
	rr = rr.slice(-3)
	if not (rr.size() == 3 and rr.all(func(x): return x == el) and S.triples.has(el)):
		rr = rr.slice(-2)
	S.runes = rr
	sfx("click")
	refresh("runes")


func el_boost(h: Hero, key: String) -> float:
	var m := 1.0
	var seen := {}
	for e in key.split("+"):
		if not seen.has(e):
			seen[e] = true
			m *= float(h.el_pow.get(e, 1.0))
	return m


func cast_runes(x: float, y: float) -> void:
	var h := S.hero
	var r = resolve_runes(S.runes)
	if r == null or h.ko > 0 or S.over or S.paused:
		return
	if (has_debuff("benched") or has_debuff("lonetower")):
		say("Benched: your hero can’t attack or cast spells this wave.")
		return
	if S.time < h.cast_t:
		return
	# the Wizard's range is how far it can cast: cast out of reach, it walks into range first, then casts
	var reach := hero_range(h)
	var d := hyp(x - h.x, y - h.y)
	if d > reach:
		if h.hold:
			say("Out of casting range, and your hero is holding position (H).")
			return
		var stop := reach * 0.9
		h.tx = clampf(x + (h.x - x) / d * stop, 10, W - 10)
		h.ty = clampf(y + (h.y - y) / d * stop, 10, H - 10)
		S.pending_build = null
		S.pending_cast = { runes = S.runes.duplicate(), x = x, y = y }
		return
	S.pending_cast = null
	var mana: float = r.mana * h.spell_cost
	if r.spell.delivery == "wall" and h.wall_charges < r.spell.wall_cost:
		say(("No wall charges left" if h.wall_charges < 1 else "%s needs %d wall charges" % [r.spell.name, r.spell.wall_cost]) + ": next one in %ds." % ceili(wall_recharge_time(h) - h.wall_t))
		return
	if h.mana < mana:
		say("Not enough mana for %s (%d needed)." % [r.spell.name, ceili(mana)])
		return
	var p := spell_pow(h) * el_boost(h, r.key)
	var key: String = r.key
	var painted: bool = r.spell.art != ""
	var f0 := S.fx.size()
	var z0 := S.zones.size()
	var w0 := S.walls.size()
	var cast := func(): return cast_spell(key, h, x, y, p)
	var ok = quietly(cast) if painted else cast.call()
	if ok == false:
		say("Walls go on the path: point at a path tile to raise one.")
		return
	spell_art(key, h, x, y)
	# spells without painted art always mark where they landed, even when they found nothing to hit
	if not painted and S.fx.size() == f0 and S.zones.size() == z0 and S.walls.size() == w0:
		ring(x, y, 40 * h.spell_r, DB.elements[S.runes[0]].color, 0.45, true)
	if h.free_cast and randf() < h.free_cast:
		ring(h.x, h.y, 26, 0x5fa8ff, 0.4, true)
		say("Archmage: that spell was free!")
	else:
		h.mana -= mana
	var seen := {}
	for el in S.runes:
		if seen.has(el):
			continue
		seen[el] = true
		S.el_cd[el] = S.time + R.element_rest
		S.el_mana[el] = S.el_mana.get(el, 0.0) + mana
	h.cast_t = S.time + 0.3
	h.aim_x = x
	h.aim_y = y
	h.atk_at = S.time
	h.cast_key = key
	h.casts += 1
	if h.echo and h.casts % int(h.echo) == 0:
		later(0.4, func():
			if h.ko > 0:
				return
			var again := func(): return cast_spell(key, h, x, y, p * 0.6)
			if (quietly(again) if painted else again.call()) != false:
				spell_art(key, h, x, y)
				say("Arcane Echo!"))
	sfx("ability")
	S.runes = []
	refresh("runes")


## Walls: enemies walking into one stop and batter it.
func wall_ahead(e: Enemy, step: float):
	for w in S.walls:
		if w.hp > 0 and e.d < w.d and e.d + step >= w.d - e.r and S.map.same_road(e.lane, e.d, w.get("lane", 0), w.d):
			return w
	return null


const WALL_BLAST_R := 70.0

func update_walls(dt: float) -> void:
	for w in S.walls:
		w.t -= dt
		if w.thorns:
			for e in in_range(w.x, w.y, 36):
				damage(e, w.thorns * dt)
		if w.t <= 0 or w.hp <= 0:
			w.gone = true
			# Volatile Walls: a wall that's destroyed explodes (grows with spell damage)
			var hb := S.hero
			if w.hp <= 0 and hb and hb.wall_blast > 0:
				hit_area(w.x, w.y, WALL_BLAST_R, w.max * hb.wall_blast * spell_pow(hb))
				ring(w.x, w.y, WALL_BLAST_R, 0xff9a3d, 0.45, true)
				do_shake(0.006, 160)
			S.art.append({ a = w.art, wall = w, frames = [7, 6, 5, 4, 3, 2, 1, 0], x = w.x, y = w.y, t0 = S.time, fps = 20.0, tint = w.color if w.color != null else Color.WHITE })
	S.walls = S.walls.filter(func(w): return not w.get("gone", false))


# ---------- waves ----------
func boss_for(n: int) -> String:
	if n == max_wave:
		return "tyrant"
	if n % R.warden_every == 0:
		return "warden"
	if n % R.knight_every == 0:
		return "knight"
	return ""


func first_wave_of(k: String) -> int:
	return DB.enemies[k].first_wave - S.map.scene.early_specials


const LEVEL_EASE := 1.5
## How tough wave n is, as a wave of the first map (MapScene.start_level and end_level): the first map's waves play
## at their own number; later maps start tougher and climb to their own end.
func level_of(n: int) -> float:
	var sc: MapScene = S.map.scene if S and S.map else null
	if sc == null or S.test or (sc.start_level <= 1.0 and sc.end_level <= 0.0):
		return float(n)
	var last := maxi(2, sc.waves)
	var end := sc.end_level if sc.end_level > 0 else float(last)
	# eased in (LEVEL_EASE): the first waves climb slowly while the build is small, the later ones faster
	var lv := sc.start_level + (end - sc.start_level) * pow(clampf(float(n - 1) / (last - 1), 0.0, 1.0), LEVEL_EASE)
	# the opening waves ramp up from a softer start (R.open_level), back on the curve after R.open_waves
	if n <= R.open_waves:
		lv = lerpf(sc.start_level * R.open_level, lv, float(n - 1) / R.open_waves)
	return lv


## When special enemy k can first come on this map, as { wave = the wave it is introduced on (0: whenever the
## level allows), never = true if a later map introduces it }. Off the map list (the Test Room), all of them can.
func special_intro(k: String) -> Dictionary:
	var i := DB.map_order.find(S.map_id)
	if i < 0 or S.test:
		return { wave = 0 }
	for j in DB.map_order.size():
		var sc: MapScene = DB.maps[DB.map_order[j]].scene
		var at := sc.new_enemies.find(k)
		if at < 0:
			continue
		if j < i:
			return { wave = 0 }
		if j == i:
			return { wave = sc.new_enemy_waves[at] if at < sc.new_enemy_waves.size() else 1 }
		return { never = true }
	return { wave = 0 } # no map introduces it: it comes on the usual schedule


func make_wave(n: int, mode: Dictionary) -> Array:
	var q: Array = []
	var lv := level_of(n)
	var L := int(round(lv))
	# past R.count_cap a wave doesn't get longer, its enemies get bigger: Grunts give way to Brutes (and HP climbs)
	var C := mini(L, R.count_cap)
	var swap := maxi(0, L - R.count_cap)
	var grunts := R.grunts_base + C * R.grunts_per_wave
	var big := mini(swap, int(grunts * 0.75 / R.big_swap))
	for i in grunts - big * R.big_swap:
		q.append("grunt")
	if L >= R.runners_from:
		for i in C * R.runners_per_wave:
			q.append("runner")
	if L >= R.brutes_from:
		# the first Warden comes with a lighter Brute pack
		var brutes := C - 2 if n != R.warden_every or L != n else int(round((C - 2) * R.first_warden_brutes))
		for i in brutes + big:
			q.append("brute")
	# Special enemies join from their first wave (earlier on some maps) and grow every 2 waves. A special a map brings
	# in for the first time joins on its own wave there (see special_intro) and grows from that wave. Once more than 3
	# are available, each wave brings 2 or 3 of them so waves feel different.
	var since := {} # special -> waves of growth
	for k in DB.special_enemies:
		var intro := special_intro(k)
		if intro.get("never", false):
			continue
		if intro.wave > 0:
			if n >= intro.wave:
				since[k] = mini(n - intro.wave, maxi(0, R.count_cap - first_wave_of(k)))
		elif L >= first_wave_of(k):
			since[k] = C - first_wave_of(k) if C >= first_wave_of(k) else 0
	var open := since.keys()
	var types := open
	if open.size() > 3:
		types = open.duplicate()
		types.shuffle()
		types = types.slice(0, 2 if randf() < 0.5 else 3)
	for k in types:
		for i in DB.enemies[k].per_wave * (1 + int(floor(since[k] / 2.0))):
			q.append(k)
	var tough: Array = mode.get("tough", [])
	if tough.has("horde"):
		q += q.slice(0, int(round(q.size() * R.tough_horde)))
	if tough.has("swarm"):
		q += q.duplicate()
	if tough.has("iron"):
		var nb := maxi(6, int(round(q.size() * R.iron_share)))
		q = []
		for i in nb:
			q.append("brute")
	if tough.has("escort"):
		q += ["knight", "knight"]
	q.shuffle()
	var boss := boss_for(n)
	if boss != "":
		q.append(boss)
		if L >= R.late_knight_from:
			for i in R.late_knights:
				q.append("knight") # late boss waves bring Rift Knights too
	return q


## Hard pays more gold the tougher its buff is. Challenge pays more gold the more (and tougher) modifiers it stacks,
## plus a free hero upgrade or a lasting tower buff. Legendary and Secret waves pay a relic, a free hero upgrade and
## a lot of gold, only if the requirement is met. Normal (once wave choices start) pays R.normal_reward_share.
const CHALLENGE_TOWER_BUFF := 0.1 # a Challenge wave's tower reward: every tower deals this much more, for the run


func wave_gold(n: int) -> int:
	return int(round(20 + 4 * level_of(n)))


## pts: how hard the wave's modifiers are, summed (each modifier's pts in tough.tres / challenges.tres).
func wave_reward(n: int, kind: String, tower_buff := false, pts := 0):
	if kind == "normal":
		var ng := int(round(wave_gold(n) * R.normal_reward_share))
		return { gold = ng, perk = false, relic = null, label = "+%d gold" % ng }
	var owned := {}
	for r in S.relics:
		owned[r.id] = true
	if kind == "legendary" or kind == "secret":
		var src: UpgradeList = R.secret_relics if kind == "secret" else R.legendary_relics
		var pool := src.items.filter(func(r): return r.repeat or not owned.has(r.id))
		var relic: UpgradeData = pick(pool) if pool.size() else R.relics.find("repair")
		var g := (120 + 8 * n) if kind == "secret" else (150 + 14 * n)
		return { gold = g, relic = relic, perk = true, label = "%s relic: %s (%s), +%d gold and a free hero upgrade" % [DB.rar[kind].name, relic.name, relic_desc(relic).trim_suffix("."), g] }
	if kind == "hard":
		var hg := int(round(wave_gold(n) * (0.75 + 0.25 * maxi(1, pts))))
		return { gold = hg, perk = false, relic = null, label = "+%d gold" % hg }
	var gold := int(round(wave_gold(n) * (0.6 + 0.3 * maxi(2, pts))))
	if tower_buff:
		return { gold = gold, perk = false, relic = null, tower_buff = CHALLENGE_TOWER_BUFF,
			label = "+%d gold and +%d%% damage for every tower for the rest of the run" % [gold, int(round(CHALLENGE_TOWER_BUFF * 100))] }
	return { gold = gold, perk = true, relic = null, label = "+%d gold and a free hero upgrade" % gold }


func relic_desc(r: UpgradeData) -> String:
	return DB.tx("relic:" + r.id, r.desc)


## The text for a mode's rules: enemy buffs, handicaps and the goal. Each: { k, name, rule }.
func mode_lines(m: Dictionary) -> Array:
	var out := []
	for id in m.get("tough", []):
		var t: UpgradeData = R.tough.find(id)
		out.append({ k = "tough", name = t.name, rule = DB.tx("tough:" + id, t.desc) })
	for id in m.get("debuffs", []):
		var c: UpgradeData = R.challenges.find(id)
		var rule := DB.tx("challenge:" + c.id, c.desc)
		if id == "burnout" and m.get("off") != null:
			rule = "Your %s did the most damage last wave, so it's shut down for this one." % tower_name(m.off)
		elif id == "lonetower" and m.has("opts_n"):
			rule += " You pick the tower after choosing."
		out.append({ k = "debuff", name = c.name, rule = rule })
	if m.get("gilded", false):
		out.append({ k = "debuff", name = "Gilded", rule = "Golden enemies with double HP. Every kill drops triple gold." })
	if m.get("req", "") != "":
		var q: UpgradeData = R.requirements.find(m.req)
		out.append({ k = "req", name = q.name, rule = DB.tx("req:" + q.id, q.desc) })
	return out


var wave_opts: Array = []
## Modifiers that never come together: each list holds ones that overlap or would stack into something unplayable.
const MOD_CLASH := [["lone", "lonetower", "benched", "exhausted"], ["weak", "lone", "lonetower"], ["burnout", "lonetower"],
	["swarm", "horde", "iron"], ["speed", "rush"], ["silenced", "lonetower"]]


## Whether a modifier can come up this wave (Lone Tower needs towers to pick from, Burnout needs last wave's top tower).
func mod_ok(id: String) -> bool:
	match id:
		"lonetower":
			return S.towers.filter(func(t): return not t.hero_buff and not t.support).size() >= 2
		"burnout":
			return S.top_tower != null and S.towers.has(S.top_tower) and S.towers.size() >= 3
		"silenced", "benched", "exhausted":
			return true
	return true


func _clashes(id: String, have: Array) -> bool:
	for g in MOD_CLASH:
		if g.has(id) and have.any(func(o): return o != id and g.has(o)):
			return true
	return false


## Picks `count` modifiers from the enemy buffs ("tough"), the handicaps ("debuff") or both ("any"), none of them in
## `taken` (already on another card) or clashing with each other. Ones offered in recent wave choices are much less
## likely, so they rarely repeat. Returns { tough, debuffs, pts }.
func pick_mods(side: String, count: int, taken: Array) -> Dictionary:
	var out := { tough = [], debuffs = [], pts = 0 }
	var have := []
	for i in count:
		var pool := []
		if side != "debuff":
			pool += R.tough.items.map(func(u): return [u, "tough"])
		if side != "tough":
			pool += R.challenges.items.map(func(u): return [u, "debuffs"])
		pool = pool.filter(func(x): return not taken.has(x[0].id) and not have.has(x[0].id) and mod_ok(x[0].id) and not _clashes(x[0].id, have))
		if pool.is_empty():
			break
		var total := 0.0
		var ws := []
		for x in pool:
			var w := R.repeat_weight if S.recent_mods.has(x[0].id) else 1.0
			ws.append(w)
			total += w
		var roll := randf() * total
		var at := 0
		for j in ws.size():
			roll -= ws[j]
			if roll <= 0:
				at = j
				break
		var u: UpgradeData = pool[at][0]
		(out[pool[at][1]] as Array).append(u.id)
		out.pts += u.pts
		have.append(u.id)
	return out


func offer_wave_choice() -> void:
	var n := S.wave + 1
	var taken := []
	# Hard: exactly one enemy buff
	var hm := pick_mods("tough", 1, taken)
	taken += hm.tough
	var hard: Dictionary = { kind = "hard", name = "Hard", tough = hm.tough, reward = wave_reward(n, "hard", false, hm.pts) }
	# Challenge: several modifiers, enemy buffs and handicaps in any mix
	var cn := R.challenge_mods + (1 if n >= R.challenge_third_from and randf() < R.challenge_third else 0)
	var cm := pick_mods("any", cn, taken)
	taken += cm.tough + cm.debuffs
	var chal: Dictionary = { kind = "challenge", name = "Challenge", tough = cm.tough, debuffs = cm.debuffs,
		reward = wave_reward(n, "challenge", randf() < 0.5, cm.pts) }
	wave_opts = [{ kind = "normal", name = "Normal", reward = wave_reward(n, "normal") }, hard, chal]
	var roll := randf()
	if roll < R.secret_chance:
		var req: UpgradeData = pick(R.requirements.items)
		wave_opts[2] = { kind = "secret", rarity = "secret", name = "Secret: Gilded Breach", gilded = true, hp_mul = 2.0, req = req.id, reward = wave_reward(n, "secret") }
	elif roll < R.secret_chance + R.legendary_chance:
		# Legendary: two handicaps, two enemy buffs and a goal, for a relic
		var req: UpgradeData = pick(R.requirements.items)
		var ld := pick_mods("debuff", 2, taken)
		var lt := pick_mods("tough", 2, taken + ld.debuffs)
		wave_opts[2] = { kind = "legendary", rarity = "legendary", name = "Legendary: " + req.name, debuffs = ld.debuffs, tough = lt.tough, req = req.id,
			reward = wave_reward(n, "legendary") }
	for o in wave_opts:
		if (o.get("debuffs", []) as Array).has("burnout"):
			o.off = S.top_tower
		if (o.get("debuffs", []) as Array).has("lonetower"):
			o.opts_n = true
		for id in o.get("tough", []) + o.get("debuffs", []):
			S.recent_mods.append(id)
	S.recent_mods = S.recent_mods.slice(maxi(0, S.recent_mods.size() - R.recent_mods))
	S.paused = true
	modal.emit("wave_choice", { n = n, boss = boss_for(n) != "", opts = wave_opts })


func choose_mode(i: int) -> void:
	S.mode = wave_opts[i]
	S.mode.erase("opts_n")
	S.paused = false
	S.lone_tower = null
	if has_debuff("lonetower"):
		# the top damage tower is picked to start with; the window lets the player choose another
		var cands := lone_candidates()
		cands.sort_custom(func(a, b): return a.dmg_total > b.dmg_total)
		S.lone_tower = cands[0] if cands.size() else null
		modal.emit("lone_pick", { towers = cands })
	refresh("build_bar")
	refresh("mode")
	say(S.mode.name + " chosen. Build up, then start the wave.")


## The towers Lone Tower can pick: any that attack.
func lone_candidates() -> Array:
	return S.towers.filter(func(t): return not t.hero_buff and not t.support)


func set_lone_tower(t: Tower) -> void:
	if has_debuff("lonetower") and S.towers.has(t):
		S.lone_tower = t
		say("Lone Tower: %s is your only damage this wave." % tower_name(t))
		refresh("mode")


func start_wave() -> void:
	if S and S.test:
		return
	# a reward or choice still waiting to open (a hero upgrade, the wave choice, the shop) comes first
	if S.wave_active or S.over or S.paused or S.pending_levels > 0 or S.need_choice or S.need_shop or S.pending_heroic > 0 or S.pending_boon != "":
		return
	S.wave += 1
	S.spawn_q = make_wave(S.wave, S.mode)
	S.spawn_t = 0.3
	roll_flag_bearer()
	if S.quest != null and S.quest.id == "hardline" and S.wave >= S.quest.from and S.mode.get("kind", "normal") == "normal":
		quest_fail("you took a Normal wave")
	# an enemy type the player has never had introduced gets a window about it as its wave starts (the UI pauses)
	var fresh := []
	for ed: EnemyData in R.enemies:
		if S.spawn_q.has(ed.id) and not Save.meta.intro.get(ed.id, false):
			fresh.append(ed.id)
	S.interval = maxf(R.spawn_gap_min, R.spawn_gap_start - level_of(S.wave) * R.spawn_gap_per_wave) * (0.6 if has_tough("swarm") else 1.0) * (0.5 if has_tough("rush") else 1.0)
	S.wave_active = true
	S.fury = false
	S.hero.unbreak_left = S.hero.unbreak_max
	S.boss_warned = false
	S.one_shot_ready = special_on("oneshot")
	S.ws = { wave = S.wave, mode = S.mode.name, lives_lost = 0, kills = 0, gold = 0.0, hero_dmg = 0.0, hero_kos = 0, start = S.time, enemies = S.spawn_q.size() }
	# Against the Clock: time to spawn everything, plus 20s (plus 50s with a boss).
	S.req_failed = false
	S.req_limit = round(S.spawn_q.size() * S.interval + (50 if boss_for(S.wave) != "" else 20)) if S.mode.get("req", "") == "timed" else 0.0
	var b := boss_for(S.wave)
	var msg = { knight = "A Rift Knight leads this wave.", warden = "The Rift Warden approaches.", tyrant = "Final wave. The Rift Tyrant is coming." }.get(b)
	say(msg if msg else "Wave %d incoming." % S.wave)
	sfx("boss" if msg else "wave")
	refresh("build_bar")
	refresh("mode")
	if fresh.size() and not Save.meta.tips.get("enemies", false): # turned off from the window itself
		modal.emit("enemy_intro", { types = fresh, wave = S.wave })


## The wave has dragged on (a hero holding a group it can't kill, say): the enemies left shrug off blocks, push-backs
## and stuns and head for the base, so every wave ends.
func rift_fury() -> void:
	S.fury = true
	for e in S.enemies:
		e.unblockable = true
		e.pushback_immune = true
		e.unstun = true
		e.push_t = 0.0
		e.pull_t = 0.0
		e.taunt_t = 0.0
	say("The rift grows restless: the enemies left break through!")


func close_wave_log(cleared: bool) -> void:
	if S.ws == null:
		return
	var towers := S.towers.map(func(t): return { name = tower_name(t) + " L" + str(t.lvl), dmg = int(round(t.dmg_wave)) })
	towers.sort_custom(func(a, b): return a.dmg > b.dmg)
	var tower_dmg := 0.0
	for t in S.towers:
		tower_dmg += t.dmg_wave
	S.ws.merge({ cleared = cleared, seconds = int(round(S.time - S.ws.start)), tower_dmg = int(round(tower_dmg)), hero_dmg = int(round(S.ws.hero_dmg)), gold = int(round(S.ws.gold)),
		gold_bank = int(floor(S.gold)), hero_lvl = S.hero.lvl, tower_count = S.towers.size(), towers = towers }, true)
	S.log.append(S.ws)
	S.ws = null


func apply_relic(r: UpgradeData) -> void:
	Fx.run(r.effect, { run = S, h = S.hero })
	if not r.repeat:
		S.relics.append(r)


func end_wave() -> void:
	S.wave_active = false
	var hh := S.hero
	hh.debt = 0.0 # Aegis Core: pending damage is forgiven
	if hh.max_mana:
		hh.mana = minf(hh.max_mana, hh.mana + hh.max_mana * R.wave_mana_refill)
	if S.map.scene.drain and S.towers.size():
		var top: Tower = S.towers[0]
		for t in S.towers:
			if t.dmg_wave > top.dmg_wave:
				top = t
		S.drained = top if top.dmg_wave else null
	close_wave_log(true)
	S.top_tower = null
	for t in S.towers:
		if t.dmg_wave > 0 and (S.top_tower == null or t.dmg_wave > S.top_tower.dmg_wave):
			S.top_tower = t
	for t in S.towers:
		t.dmg_wave = 0
	var bonus := int(round(R.wave_gold_base + R.wave_gold_per_wave * level_of(S.wave)))
	S.gold += bonus
	var msgs := ["+%d gold" % bonus]
	if S.coins.size():
		S.gold += 25 * S.coins.size()
		msgs.append("+%d from coins" % (25 * S.coins.size()))
		S.coins = []
	if S.hero.interest:
		var i := int(round(S.gold * minf(R.interest_cap, S.hero.interest)))
		S.gold += i
		msgs.append("+%d interest" % i)
	var r = S.mode.get("reward")
	if r and S.req_failed:
		msgs.append("challenge failed, no reward")
	elif r:
		S.gold += r.gold
		msgs.append("+%d reward gold" % r.gold)
		if r.perk:
			S.pending_levels += 1
			S.reward_picks += 1
			msgs.append("a free hero upgrade")
		if r.relic:
			apply_relic(r.relic)
			msgs.append(r.relic.name)
		if r.get("tower_buff", 0.0) > 0:
			S.tower_bonus += r.tower_buff
			msgs.append("+%d%% tower damage" % int(round(r.tower_buff * 100)))
	quest_wave_end(msgs)
	if S.wave >= max_wave:
		end_run(true)
		return
	say("Wave %d cleared: %s.%s" % [S.wave, ", ".join(msgs), (" " + tower_name(S.drained) + " is drained next wave.") if S.drained else ""])
	S.mode = { kind = "normal", name = "Normal" }
	S.lone_tower = null
	S.req_failed = false
	refresh("build_bar")
	refresh("hero")
	refresh("mode")
	if S.wave >= R.choice_from:
		S.need_choice = true
	if S.wave % R.shop_every == 0:
		S.need_shop = true
	# a free hero upgrade from the wave reward opens its pick right away
	if S.pending_levels > 0 and not S.user_pause:
		show_level_up()


func fail_req(why: String) -> void:
	if S.req_failed or S.mode.get("req", "") == "" or not S.wave_active:
		return
	S.req_failed = true
	say("Challenge failed: " + why + ". No reward this wave.")
	sfx("leak")
	refresh("mode")


# ---------- flag bearers and their quests ----------
const FLAG_COLOR := 0xff4fd8
const QUEST_PICKUP := 28.0
## Multi-wave quests a flag bearer drops. need: waves to see through (never one, so no quest is done in a wave).
## rule takes the wave count (and Hoarder's gold). Breaking a quest's rule fails it on the spot.
const QUESTS := {
	flawless = { name = "Unbroken", rule = "Lose no base HP for %d waves.", need = 4 },
	noupgrade = { name = "Hands Off", rule = "Don't level up or merge towers for %d waves.", need = 3 },
	nobuild = { name = "No New Ground", rule = "Don't build any towers for %d waves.", need = 5 },
	miser = { name = "Miser", rule = "Don't spend any gold for %d waves.", need = 3 },
	noability = { name = "Restraint", rule = "Don't use your hero's ability for %d waves.", need = 4 },
	standing = { name = "Still Standing", rule = "Don't let your hero get knocked out for %d waves.", need = 4 },
	hardline = { name = "Hard Line", rule = "Take a Hard, Challenge or rarer wave for each of the next %d waves.", need = 3 },
	hoarder = { name = "Hoarder", rule = "End each of the next %d waves with at least %d gold.", need = 3 },
}
## What breaks each quest (see quest_break).
const QUEST_BREAKS := { flawless = "leak", noupgrade = "upgrade", nobuild = "build", miser = "spend", noability = "ability", standing = "ko" }


## As a wave starts: about one wave in 20 has a flag bearer (never in the first map's first waves, never while a quest
## is waiting or running, and not so late that a quest couldn't be finished).
func roll_flag_bearer() -> void:
	S.flag_in = -1
	if S.test or S.quest != null or S.quest_drop != null or S.quest_offer != null or max_wave - S.wave < 4:
		return
	if DB.map_order.find(S.map_id) <= 0 and S.wave < R.flag_from_wave:
		return
	if randf() >= R.flag_chance:
		return
	var q := S.spawn_q.size()
	S.flag_in = randi_range(int(q * 0.2), maxi(int(q * 0.2), int(q * 0.7)))


## A flag bearer: a tougher, richer, glowing version of its kind.
func make_flag_bearer(e: Enemy) -> void:
	S.flag_in = -1
	e.flag = true
	e.hp *= R.flag_hp
	e.max = e.hp
	e.armor = minf(0.85, e.armor + R.flag_armor)
	e.gold *= R.flag_gold
	e.r *= 1.2
	e.color = col(FLAG_COLOR)
	say("A flag bearer joins the wave! Kill it for a quest.")


## The hero walked over a dropped quest: offer it (accept or throw it away). The window pauses the game.
func pick_up_quest() -> void:
	S.quest_drop = null
	S.quest_offer = make_quest()
	sfx("level")
	modal.emit("quest", S.quest_offer)


func make_quest() -> Dictionary:
	var ids := QUESTS.keys().filter(func(k):
		if QUESTS[k].need > max_wave - S.wave:
			return false
		if k == "hardline":
			return S.wave >= R.choice_from
		if k == "noability":
			return not S.hero.data.spells
		return true)
	if ids.is_empty():
		ids = ["miser"]
	var id: String = ids[randi() % ids.size()]
	var qd: Dictionary = QUESTS[id]
	var n := S.wave + 1
	var q := { id = id, name = qd.name, need = qd.need, done = 0, from = n }
	if id == "hoarder":
		q.gold = int(round(maxf(200.0, wave_gold(n) * 6) / 10.0)) * 10
		q.rule = qd.rule % [qd.need, q.gold]
	else:
		q.rule = qd.rule % qd.need
	var rewards := [
		{ k = "gold", v = wave_gold(n) * 5, label = "+%d gold" % (wave_gold(n) * 5) },
		{ k = "upgrades", v = 2, label = "2 free hero upgrades" },
		{ k = "towers", v = 0.12, label = "+12% damage for every tower for the rest of the run" },
	]
	var owned := S.relics.map(func(r): return r.id)
	var relics := R.relics.items.filter(func(r): return r.repeat or not owned.has(r.id))
	if relics.size():
		var r: UpgradeData = pick(relics)
		rewards.append({ k = "relic", v = r, label = "a relic: %s (%s)" % [r.name, relic_desc(r).trim_suffix(".")] })
	var penalties := [
		{ k = "gold", v = 0.4, label = "lose 40% of your gold" },
		{ k = "lives", v = 5, label = "lose 5 base HP" },
		{ k = "towers", v = 0.08, label = "-8% damage for every tower for the rest of the run" },
	]
	q.reward = rewards[randi() % rewards.size()]
	q.penalty = penalties[randi() % penalties.size()]
	return q


## From the quest window: take the offered quest on, or throw it away.
func answer_quest(accept: bool) -> void:
	var q = S.quest_offer
	S.quest_offer = null
	if q == null:
		return
	if accept:
		q.from = S.wave + 1 # it counts from the next wave to start
		S.quest = q
		say("Quest accepted: %s. %s" % [q.name, q.rule])
	else:
		say("Quest discarded.")
	refresh("mode")


## Something that breaks a quest's rule happened ("leak", "upgrade", "build", "spend", "ability", "ko").
func quest_break(kind: String) -> void:
	if S == null or S.test or S.quest == null:
		return
	if QUEST_BREAKS.get(S.quest.id, "") != kind:
		return
	if (kind == "leak" or kind == "ko") and S.wave < S.quest.from:
		return # those only count during the quest's own waves
	quest_fail({ leak = "you lost base HP", upgrade = "you levelled up a tower", build = "you built a tower", spend = "you spent gold",
		ability = "you used your ability", ko = "your hero was knocked out" }[kind])


func quest_fail(why: String) -> void:
	var q = S.quest
	if q == null:
		return
	S.quest = null
	var p: Dictionary = q.penalty
	match p.k:
		"gold":
			S.gold = floorf(S.gold * (1.0 - p.v))
		"lives":
			S.lives = maxi(1, S.lives - int(p.v))
		"towers":
			S.tower_bonus -= p.v
	say("Quest failed: %s. %s." % [why, p.label.substr(0, 1).to_upper() + p.label.substr(1)])
	sfx("leak")
	refresh("hud")
	refresh("mode")


## At the end of each wave: Hoarder checks the bank, and a quest that has seen its waves through pays out.
func quest_wave_end(msgs: Array) -> void:
	var q = S.quest
	if q == null or S.wave < q.from:
		return
	if q.id == "hoarder" and S.gold < q.gold:
		quest_fail("you ended a wave under %d gold" % q.gold)
		return
	q.done += 1
	if q.done < q.need:
		refresh("mode")
		return
	S.quest = null
	var r: Dictionary = q.reward
	match r.k:
		"gold":
			S.gold += r.v
		"upgrades":
			S.pending_levels += r.v
			S.reward_picks += r.v
		"towers":
			S.tower_bonus += r.v
		"relic":
			apply_relic(r.v)
	msgs.append("quest complete: " + r.label)
	sfx("level")
	refresh("mode")


## at_d >= 0: spawn partway along the path (Splitter pieces, boss summons), on `lane` (theirs). A new enemy at the
## start takes the map's lanes in turn.
## How much an enemy's base HP is multiplied by on wave n (before the wave's own rules: Hard, Challenge and the like).
## Enemies get much tougher each wave; bosses also scale with the wave they lead.
func hp_scale(d: EnemyData, n: int) -> float:
	var w := level_of(n) - 1
	var scale := (1 + R.boss_hp_growth * maxf(0, w - 4)) * R.boss_hp_mult if d.boss else 1 + R.hp_growth_a * w + R.hp_growth_b * w * w
	return scale * S.mod_enemy_hp * R.enemy_hp_mult


func spawn(type: String, at_d := -1.0, lane := -1) -> void:
	if lane < 0:
		lane = S.lane_next % S.map.lane_count()
		S.lane_next += 1
	var d: EnemyData = DB.enemies[type]
	var m := S.mode
	var scale := hp_scale(d, S.wave)
	if has_tough("hp"):
		scale *= R.tough_hp
	scale *= float(m.get("hp_mul", 1.0))
	if has_tough("swarm"):
		scale *= R.swarm_hp
	if has_tough("anchored"):
		scale *= R.anchored_hp
	var speed := d.speed * S.mod_enemy_speed * (R.rush_speed if has_tough("rush") else 1.0) * (R.tough_speed if has_tough("speed") else 1.0)
	var at := maxf(0, at_d)
	var p := pos_at(at, lane)
	if not S.test and not Save.meta.seen.get(type, false):
		Save.meta.seen[type] = true
		Save.save_meta()
		refresh("enemy_codex")
		say("New enemy: " + d.name + ". " + DB.tx("enemy:" + type, d.info))
	var e := Enemy.new()
	e.type = type
	e.data = d
	e.boss = d.boss
	e.hp = d.hp * scale
	e.max = e.hp
	e.speed = speed
	e.d = at
	e.lane = lane
	e.x = p.x if at_d >= 0 else p.x - 30
	e.y = p.y
	e.armor = d.armor + S.map.scene.armor_bonus if d.armor else 0.0
	if has_tough("armor"):
		e.armor = minf(0.85, maxf(e.armor * 2, R.tough_armor))
	e.regen = R.tough_regen if has_tough("regen") else 0.0
	e.steady = has_tough("steady")
	e.unslow = d.unslow or has_tough("unslow")
	e.unstun = d.unstun or has_tough("unstun")
	e.unblockable = d.unblockable or has_tough("ghost")
	e.pushback_immune = d.pushback_immune or d.boss or has_tough("anchored")
	e.phase = d.phase
	e.split = d.split if d.split or d.boss or at_d >= 0 or not has_tough("brood") else 2
	e.heal = d.heal
	e.shield_aura = d.shield_aura
	e.gold = d.gold * (3 if m.get("gilded", false) else 1)
	e.lives = d.lives
	e.atk = d.atk
	e.r = d.radius
	e.color = col(0xf2c14e) if m.get("gilded", false) else d.color
	if d.boss and d.power_every:
		e.pow_t = d.power_every * 0.6
	if at_d < 0 and S.flag_in >= 0:
		if S.flag_in == 0 and not d.boss:
			make_flag_bearer(e)
		elif S.flag_in > 0:
			S.flag_in -= 1
	if S.fury: # anything that shows up after the wave turned restless (a split, a summon) breaks through too
		e.unblockable = true
		e.pushback_immune = true
		e.unstun = true
	S.enemies.append(e)


## Boss powers. Targeted towers flash red for 1s before the stun lands.
func boss_act(e: Enemy, dt: float) -> void:
	var p := e.data
	if p.power_every:
		if e.stun_t <= 0:
			e.pow_t -= dt
		if e.pow_t <= 0:
			e.pow_t = p.power_every
			boss_power(e, p)
	if e.type == "warden":
		var steps := [0.75, 0.5, 0.25]
		while e.summons < 3 and e.hp / e.max <= steps[e.summons]:
			e.summons += 1
			for i in 4:
				spawn("grunt", maxf(0, e.d - 15 - 12 * i), e.lane)
			ring(e.x, e.y, 70, 0xff2e4d, 0.6, true)
			do_shake(0.006, 200)
			say("The Rift Warden tears open a rift!")
	if e.type == "tyrant" and not e.enraged and e.hp / e.max <= 0.5:
		e.enraged = true
		e.speed *= 1.3
		e.color = Color(1, 0, 0)
		for i in 2:
			spawn("bastion", maxf(0, e.d - 25 - 20 * i), e.lane)
		ring(e.x, e.y, 140, 0xff0000, 0.9, true)
		do_shake(0.02, 500)
		sfx("boss")
		say("The Rift Tyrant is enraged! +30% speed, and 2 Bastions join it.")


func boss_power(e: Enemy, p: EnemyData) -> void:
	var live := [] if S.boss_proof else S.towers.filter(func(t): return not (t.stun_t > 0) and not (t.warn_t > 0))
	var targets: Array
	if p.power_nearest:
		targets = live.filter(func(t): return hyp(t.x - e.x, t.y - e.y) <= 260)
		targets.sort_custom(func(a, b): return hyp(a.x - e.x, a.y - e.y) < hyp(b.x - e.x, b.y - e.y))
		targets = targets.slice(0, maxi(1, p.power_towers))
	else:
		live.shuffle()
		targets = live.slice(0, p.power_towers)
	for t in targets:
		t.warn_t = 1
		line(e.x, e.y, t.x, t.y, 0xff2e4d, 1.0, 2)
		later(1.0, func():
			t.warn_t = 0
			if not S.towers.has(t):
				return
			t.stun_t = maxf(t.stun_t, p.power_stun * (1 - minf(0.8, S.hero.grounded)))
			t.stun_max = t.stun_t
			curse_tower(t, p)
			ring(t.x, t.y, 26, 0xff2e4d, 0.4, true))
	var h := S.hero
	var hits_hero: bool = (p.power_hero_stun > 0 or p.power_hero_curse != "none") and h.ko <= 0 \
		and (p.power_hero_reach <= 0 or hyp(h.x - e.x, h.y - e.y) <= p.power_hero_reach)
	if hits_hero:
		line(e.x, e.y, h.x, h.y, 0xb07cff, 1.0, 2)
		ring(h.x, h.y, 30, 0xb07cff, 1.0)
		later(1.0, func():
			if h.ko > 0:
				return
			if p.power_hero_stun > 0:
				h.stun_t = maxf(h.stun_t, p.power_hero_stun * (1 - minf(0.8, h.grounded)))
				h.tx = null
			curse_hero(h, p)
			ring(h.x, h.y, 34, 0xb07cff, 0.5, true))
	if p.power_roar:
		# the roar shakes the board; the hero is held by the stun above, never thrown back
		do_shake(0.014, 450)
		sfx("boss")
		ring(e.x, e.y, 220, 0xff2e4d, 0.7)
	if targets.size() or p.power_roar or hits_hero:
		say(p.name + ": " + p.power_name + "!")


func curse_tower(t: Tower, p: EnemyData) -> void:
	if p.power_tower_curse == "none" or p.power_curse_dur <= 0:
		return
	t.curse_dmg = 0.0
	t.curse_rate = 0.0
	t.curse_range = 0.0
	t.set("curse_" + { weaken = "dmg", jam = "rate", blind = "range" }[p.power_tower_curse], p.power_tower_curse_amt)
	t.curse_t = maxf(t.curse_t, p.power_curse_dur)


func curse_hero(h: Hero, p: EnemyData) -> void:
	if p.power_hero_curse == "none" or p.power_curse_dur <= 0:
		return
	var k: String = { shred = "shred", weaken = "weak", drag = "drag" }[p.power_hero_curse]
	h.set(k, p.power_hero_curse_amt)
	h.set(k + "_t", maxf(h.get(k + "_t"), p.power_curse_dur))


## The secret unlock: Gale opens once the Wizard has pushed enough enemies back, counting every run.
func _wizard_push() -> void:
	S.wiz_pushes += 1
	if Progress.hero_open("gale"):
		return
	if int(Save.meta.get("wiz_pushes", 0)) + S.wiz_pushes >= R.gale_unlock_pushes:
		Save.meta.wiz_pushes = int(Save.meta.get("wiz_pushes", 0)) + S.wiz_pushes
		S.wiz_pushes = 0
		Save.meta.secret_heroes["gale"] = true
		Save.save_meta()
		S.pending_secret = "gale"


## Hero Shrine extras: a shield every 12s of a wave, and Gale's Bruiser Form once the Bruiser path is maxed.
func _shrine_step(h: Hero, dt: float) -> void:
	if sb("bruiser") > 0 and h.cls == "gale" and not h.bruiser:
		h.bruiser_form()
		ring(h.x, h.y, 80, 0xff8a3d, 0.8, true)
		do_shake(0.01, 250)
		say("Bruiser Form! Gale hits far harder and holds %d enemies at once." % h.block)
		refresh("hero")
	if sb("shield") <= 0 or not S.wave_active or h.ko > 0:
		return
	S.shrine_t -= dt
	if S.shrine_t <= 0:
		S.shrine_t = 12.0
		give_shield(h, h.max_hp * sb("shield"), 6.0)


## Second Chance: the current wave starts over instead of the run ending.
func restart_wave(reason: String) -> void:
	S.second_chance = false
	S.enemies = []
	S.zones = []
	S.delayed = []
	S.echoes = []
	S.shells = []
	S.discs = []
	S.proj = []
	S.spawn_q = make_wave(S.wave, S.mode)
	S.spawn_t = 1.5
	S.lives = maxi(S.lives, 10)
	S.boss_warned = false
	for t in S.towers:
		t.warn_t = 0
		t.stun_t = 0
	ring(S.map.base.x, S.map.base.y, 220, 0xf2c14e, 1.2, true)
	do_shake(0.015, 500)
	say(reason + ". Second Chance: the wave starts over!")
	sfx("boss")


func knock_out(h: Hero) -> void:
	if h.unbreakable and h.unbreak_left > 0:
		h.unbreak_left -= 1
		h.hp = h.max_hp
		ring(h.x, h.y, 90, 0x5fe39a, 0.7, true)
		do_shake(0.01, 250)
		say("Unbreakable! Back to full HP.")
		return
	h.hp = 0
	h.ko = h.respawn
	h.tx = null
	S.pending_build = null
	if S.ws:
		S.ws.hero_kos += 1
	if S.mode.get("req", "") == "alive":
		fail_req("your hero was knocked out")
	quest_break("ko")
	h.shield = 0
	h.shield_t = 0
	h.od_t = 0
	h.stun_t = 0
	h.debt = 0.0
	S.strike_ready = false
	S.pierce_aiming = false
	S.pierce_click = false
	# Respawning at the base with Hold on would pin the hero there, so Hold always turns off.
	if h.hold:
		h.hold = false
		refresh("build_bar")
	if S.heroics.get("phoenix", 0):
		h.ko = 2
		for e in in_range(h.x, h.y, 150):
			damage(e, 150 * S.heroics.phoenix)
		ring(h.x, h.y, 150, 0xff8a3d, 0.6, true)
	say("Hero knocked out. Back in %ds." % ceili(h.ko))


# ---------- the main loop ----------
## Advances the run by dt seconds of real time (the game speed is applied here). Called every frame by the board.
func update(dt: float) -> void:
	if S == null or S.paused or S.over or S.hero == null:
		return
	sync_aura(S.hero)
	if S.pending_secret != "":
		S.paused = true
		modal.emit("secret", { hero = S.pending_secret })
		S.pending_secret = ""
		return
	if S.pending_boon != "":
		show_boon()
		return
	if S.pending_heroic > 0:
		show_heroic()
		return
	if S.pending_levels > 0:
		show_level_up()
		return
	if S.need_shop:
		show_shop()
		return
	if S.need_choice:
		S.need_choice = false
		offer_wave_choice()
		return
	if S.test:
		S.gold = maxf(S.gold, TEST_GOLD)
		S.lives = TEST_LIVES
	dt *= S.speed
	S.time += dt
	if S.req_limit and S.wave_active and S.ws and not S.req_failed and S.time - S.ws.start > S.req_limit:
		fail_req("time ran out")
	var h := S.hero
	var HX := S.heroics

	if S.wave_active:
		S.spawn_t -= dt
		if S.spawn_t <= 0 and S.spawn_q.size():
			spawn(S.spawn_q.pop_front())
			S.spawn_t = S.interval
			S.last_spawn_t = S.time
		if not S.fury and S.spawn_q.is_empty() and S.enemies.size() and S.time - S.last_spawn_t > R.wave_fury_after and not S.test:
			rift_fury()
		if S.spawn_q.is_empty() and S.enemies.is_empty() and not S.test:
			end_wave()
			return
	if S.overclock_t > 0:
		if h.ab.mobile:
			S.overclock_at = h.pos()
		S.overclock_t -= dt
		if S.overclock_t <= 0 and h.ab.burst:
			overcharge_burst()
	if h.mom_t > 0:
		h.mom_t -= dt
		if h.mom_t <= 0:
			h.mom_stacks = 0
	if h.shield_t > 0:
		h.shield_t -= dt
		if h.shield_t <= 0:
			end_shield(h)
	if h.od_t > 0:
		h.od_t -= dt
	if h.debt > 0 and h.ko <= 0:
		var pay := minf(h.debt, maxf(h.debt / 4.0, 5.0) * dt)
		h.debt -= pay
		h.hp -= pay
	if S.stasis_t > 0 and h.ab.follow_s and h.ko <= 0:
		S.stasis_at = h.pos()
	for k in ["weak_t", "shred_t", "drag_t"]:
		if h.get(k) > 0:
			h.set(k, h.get(k) - dt)
	_shrine_step(h, dt)
	if S.stasis_t > 0:
		S.stasis_t -= dt
	if HX.get("timestop", 0) and S.wave_active:
		S.time_stop_t -= dt
		if S.time_stop_t <= 0:
			S.time_stop_t = 25
			for e in S.enemies:
				e.stun_t = maxf(e.stun_t, 1 + HX.timestop)
			say("Time Stop!")

	if h.ko > 0:
		h.ko -= dt
		if h.ko <= 0:
			h.ko = 0
			h.hp = h.max_hp
			h.x = S.map.base.x - 40
			h.y = S.map.base.y
			h.tx = null
			say("Your hero is back.")
	else:
		_hero_step(h, HX, dt)
	if h.ab.t > 0 and S.wave_active:
		h.ab.t = maxf(0, h.ab.t - dt * (1 + sb("cdr")))
	elif h.auto_cast and h.ko <= 0 and S.enemies.size() and not h.data.spells and h.ab.t <= 0:
		var go := true
		if h.ab.id in ["slam", "nova", "stasis", "whirl"]:
			go = in_range(h.x, h.y, h.ab.r).size() > 0
		elif h.ab.id == "pierce" and pierce_goal() != null:
			go = pierce_line(h, h.ab, pierce_goal()).size() > 0
		elif h.ab.id == "stream":
			var lead := lead_enemy()
			go = lead != null and hyp(lead.x - h.x, lead.y - h.y) <= h.ab.r
		if go:
			use_ability(true)
	if _enemies_step(h, dt):
		return
	if h.ko <= 0 and h.hp <= 0:
		knock_out(h)
	if not S.boss_warned:
		for e in S.enemies:
			if not e.dead and BIG_BOSS.has(e.type) and e.d / S.map.path_len >= 0.75:
				S.boss_warned = true
				say("Boss approaching your base! If it gets through, the run is lost.")
				sfx("boss")
				break
	# a tower's own zones (fire trails, burning ground, ice patches) don't stack: an enemy takes the damage of only the
	# strongest one per tower each frame (zones are visited strongest first)
	var ticked := {}
	var zs := S.zones.duplicate()
	zs.sort_custom(func(a, b): return float(a.get("dps", 0.0)) > float(b.get("dps", 0.0)))
	for z in zs:
		z.t -= dt
		if z.dps or z.slow or z.vuln:
			for e in S.enemies:
				if e.dead:
					continue
				if z.get("line", false):
					if seg_dist(e.x, e.y, z) > z.r + e.r:
						continue
				elif hyp(e.x - z.x, e.y - z.y) > z.r:
					continue
				var zsrc = z.get("src")
				var once: bool = z.dps and zsrc is Tower
				if once and ticked.has([zsrc, e]):
					pass
				elif z.dps:
					if once:
						ticked[[zsrc, e]] = true
					if z.get("fire", false):
						_as_fire(func(): damage(e, z.dps * dt, z.get("src"), 1))
					else:
						damage(e, z.dps * dt, z.get("src"), 1)
				if z.slow:
					slow_enemy(e, z.slow, 0.3)
				if z.brk and not e.dead:
					e.brk = maxf(e.brk, z.brk)
					e.brk_t = maxf(e.brk_t, 0.3)
				if z.vuln and not e.dead:
					e.brittle = maxf(e.brittle, z.vuln)
					e.brittle_t = maxf(e.brittle_t, 2.0)
		if z.end_freeze and z.t <= 0:
			for e in in_range(z.x, z.y, z.r):
				freeze_enemy(e, z.end_freeze, h)
		if z.end_dmg and z.t <= 0:
			# the Rime Cannon's ice patch shatters: a last burst of shards on whatever is still on it
			for e in in_range(z.x, z.y, z.r):
				damage(e, z.end_dmg, z.get("src"), 1)
	if S.walls.size():
		update_walls(dt)
	S.zones = S.zones.filter(func(z): return z.t > 0)
	var due := S.delayed.filter(func(d): return S.time >= d.at)
	S.delayed = S.delayed.filter(func(d): return S.time < d.at)
	for d in due:
		if S.over:
			break
		d.fn.call()
	for sh in S.shells:
		if sh.wait > 0:
			sh.wait -= dt
			continue
		sh.t += dt
		if sh.t >= sh.T:
			sh.done = true
			land_shell(sh)
	move_shots(dt)
	S.shells = S.shells.filter(func(sh): return not sh.done)
	move_discs(dt)
	move_ripper(dt)
	move_cutter(dt)
	_towers_step(h, dt)
	# Gold Rush coins: the hero picks them up, and any left after 3s collect themselves
	for c in S.coins:
		c.t += dt
		if not c.get("got", false) and (c.t >= 3.0 or h.ko <= 0 and hyp(c.x - h.x, c.y - h.y) <= 30):
			c.got = true
			S.gold += 25
			ring(c.x, c.y, 20, 0xf2c14e, 0.4, true)
			sfx("kill")
	S.coins = S.coins.filter(func(c): return not c.get("got", false))
	if S.holes.size():
		_holes_step(dt)
	if S.avalanches.size():
		_avalanche_step(dt)
	if S.quest_drop != null and h.ko <= 0 and hyp(S.quest_drop.x - h.x, S.quest_drop.y - h.y) <= QUEST_PICKUP:
		pick_up_quest()
	for ec in S.echoes:
		if S.time >= ec.at:
			ec.done = true
			if not ec.target.dead:
				apply_hit(ec.t, ec.target, ec.d, false, ec.aslow)
				ring(ec.target.x, ec.target.y, 8, ec.t.color, 0.15)
	S.echoes = S.echoes.filter(func(ec): return not ec.get("done", false))
	S.enemies = S.enemies.filter(func(e): return not e.dead)
	for f in S.fx:
		f.t -= dt
	S.fx = S.fx.filter(func(f): return f.t > 0)
	for b in S.beams:
		b.t -= dt
	S.beams = S.beams.filter(func(b): return b.t > 0)


func _hero_step(h: Hero, HX: Dictionary, dt: float) -> void:
	# a boss stun freezes the hero in place: no moving, attacking or healing
	if h.stun_t > 0:
		h.stun_t -= dt
		return
	var kx := (1 if held.get("right", false) else 0) - (1 if held.get("left", false) else 0)
	var ky := (1 if held.get("down", false) else 0) - (1 if held.get("up", false) else 0)
	if key_move and (kx or ky) and not h.hold and h.cls != "wizard":
		var n := hyp(kx, ky)
		var step := h.speed * dt * (1 - h.drag if h.drag_t > 0 else 1.0)
		h.x = clampf(h.x + kx / n * step, 10, W - 10)
		h.y = clampf(h.y + ky / n * step, 10, H - 10)
		h.tx = null
		S.pending_build = null
	elif h.tx != null:
		var dx: float = h.tx - h.x
		var dy: float = h.ty - h.y
		var dd := hyp(dx, dy)
		var step := h.speed * dt * (1 - h.drag if h.drag_t > 0 else 1.0)
		if dd <= step:
			h.x = h.tx
			h.y = h.ty
			h.tx = null
		else:
			h.x += dx / dd * step
			h.y += dy / dd * step
	# a spell cast out of reach goes off once the Wizard has walked into range (with the runes it was cast with)
	var pc = S.pending_cast
	if pc and hyp(pc.x - h.x, pc.y - h.y) <= hero_range(h):
		S.pending_cast = null
		h.tx = null
		S.runes = pc.runes
		cast_runes(pc.x, pc.y)
		if S.runes.size():
			S.runes = [] # it couldn't go off (no mana, cooling down...): don't leave it readied
			refresh("runes")
	var pb = S.pending_build
	if pb and cell_pos(pb.c, pb.r).distance_to(Vector2(h.x, h.y)) <= h.build_range:
		S.pending_build = null
		h.tx = null
		var why := build_problem(pb.c, pb.r, pb.type)
		if why != "":
			say(why)
		else:
			place_tower(pb.c, pb.r, pb.type)
	# No healing between waves, so waiting it out isn't free. Mana only flows during a wave.
	if S.wave_active:
		h.hp = minf(h.max_hp, h.hp + (h.regen + h.max_hp * sb("regen")) * dt)
	if h.max_mana and S.wave_active:
		h.mana = minf(h.max_mana, h.mana + h.mana_regen * (1 + sb("mana")) * dt)
	# Wall charges come back one at a time while below the cap (like mana, only during a wave).
	if h.data.spells and S.wave_active and h.wall_charges < R.wall_charges:
		h.wall_t += dt
		if h.wall_t >= wall_recharge_time(h):
			h.wall_t = 0.0
			h.wall_charges += 1
			refresh("runes")
	elif h.wall_charges >= R.wall_charges:
		h.wall_t = 0.0
	h.cd -= dt
	# Sniper: has to stand still for h.brace seconds before it can shoot.
	if h.brace:
		h.brace_t = minf(h.brace, h.brace_t + dt) if h.x == h.px and h.y == h.py else 0.0
	h.px = h.x
	h.py = h.y
	h.aim_live = false
	if h.brace and h.brace_t > 0 and h.range > 0:
		# while bracing, keep aiming at the enemy it will shoot, so it is already turned to it when the shot goes
		var aimed := in_range(h.x, h.y, hero_range(h)).filter(in_view)
		if aimed.size():
			sort_by_aim(h.target, h.x, h.y, aimed)
			h.aim_x = aimed[0].x
			h.aim_y = aimed[0].y
			h.aim_live = true
	# (a spell caster's range is how far it can cast: it never auto-attacks)
	if h.cd <= 0 and (not h.brace or h.brace_t >= h.brace) and not (has_debuff("benched") or has_debuff("lonetower")) and h.range > 0 and not h.data.spells:
		var inr := in_range(h.x, h.y, hero_range(h)).filter(in_view)
		if h.cls == "sniper":
			sort_by_aim(h.target, h.x, h.y, inr)
		else:
			inr.sort_custom(by_d_desc)
		if inr.size():
			_hero_attack(h, HX, inr)
	if HX.get("blades", 0):
		var nb: int = HX.blades + 1
		for i in nb:
			var ang := S.time * 3 + i * TAU / nb
			for e in in_range(h.x + cos(ang) * 42, h.y + sin(ang) * 42, 14):
				damage(e, 20 * HX.blades * dt)
	if h.boon_vent:
		for e in in_range(h.x, h.y, 80):
			damage(e, h.boon_vent * dt)
			slow_enemy(e, 0.15, 0.3)
	if h.boon_ion and S.enemies.size():
		S.ion_t -= dt
		if S.ion_t <= 0:
			S.ion_t = h.boon_ion
			var list := S.enemies.duplicate()
			list.shuffle()
			for e in list.slice(0, 4):
				damage(e, 60 + 2 * hero_dmg())
				line(e.x, 0, e.x, e.y, 0xffd36e, 0.2, 3)
	if HX.get("retribution", 0) and S.wave_active:
		h.ret_t -= dt
		var near := in_range(h.x, h.y, 110) if h.ret_t <= 0 else []
		if near.size():
			var dmg: float = 20 * HX.retribution + h.ret_store * 0.3 * HX.retribution
			for e in near:
				damage(e, dmg)
			ring(h.x, h.y, 110, 0x5fe39a, 0.4, true)
			if dmg > 80:
				do_shake(0.004, 120)
			h.ret_t = 4
			h.ret_store = 0
	if HX.get("barrage", 0) and S.wave_active:
		h.barrage_t -= dt
		var reach := minf(h.range, 400)
		var pool := in_range(h.x, h.y, reach + 60) if h.barrage_t <= 0 else []
		if pool.size():
			h.barrage_t = 5
			var n: int = 2 + 2 * HX.barrage
			var per: float = hero_dmg() * 1.5 + 10 * HX.barrage
			for i in n:
				later(0.08 * i, func():
					var live := S.enemies.filter(func(e): return not e.dead and hyp(e.x - h.x, e.y - h.y) <= reach + 120)
					if live.is_empty():
						return
					var e: Enemy = pick(live)
					line(h.x, h.y, e.x, e.y, 0xff6fd8, 0.18, 2)
					ring(e.x, e.y, 14, 0xff6fd8, 0.25, true)
					damage(e, per))
	if HX.get("wither", 0):
		for e in in_range(h.x, h.y, 90 + 20 * HX.wither):
			damage(e, 10 * HX.wither * dt)
			slow_enemy(e, 0.2, 0.3)
	if HX.get("drone", 0):
		S.drone_cd -= dt
		if S.drone_cd <= 0:
			var ts := in_range(h.x, h.y, 150)
			ts.sort_custom(by_d_desc)
			ts = ts.slice(0, HX.drone)
			if ts.size():
				S.drone_cd = 0.6
				for i in ts.size():
					var t: Enemy = ts[i]
					damage(t, 10 + 8 * HX.drone)
					line(h.x + (-22 if i else 22), h.y - 22, t.x, t.y, 0x5fe39a, 0.1, 1.5)


func _hero_attack(h: Hero, HX: Dictionary, inr: Array) -> void:
	h.cd = 1 / (1 / h.rate + h.momentum * h.mom_stacks / h.base_rate) / (1 + h.ab.power if h.od_t > 0 else 1.0) / (1 + sb("rate")) / (1 - h.drag if h.drag_t > 0 else 1.0)
	h.attacks += 1
	sfx("snipe" if h.brace else "shot")
	var ts := inr if h.data.cleave or (h.bullet_storm and h.attacks % int(h.bullet_storm) == 0) else inr.slice(0, 1 + int(h.multi) + (2 if h.od_t > 0 and h.ab.afterimg else 0))
	for t in ts:
		var crit := randf() < h.crit + sb("crit") or (h.deadeye and h.attacks % int(h.deadeye) == 0)
		var dmg := hero_dmg() * (h.crit_dmg if crit else 1.0)
		if t == ts[0]:
			h.aim_x = t.x
			h.aim_y = t.y
			h.atk_at = S.time
		if t.boss and (h.headhunter or sb("boss")):
			dmg *= 1 + h.headhunter + sb("boss")
		if S.one_shot_ready:
			dmg *= 10
			S.one_shot_ready = false
			ring(t.x, t.y, 46, 0xffffff, 0.6, true)
			do_shake(0.012, 250)
			say("One Shot!")
		if h.boon_rail and h.attacks % int(h.boon_rail) == 0:
			dmg *= 4
		# a hero that fires real bullets (shot_fx) hits when the bullet gets there, not the moment it shoots
		var flight := hyp(t.x - h.x, t.y - h.y) / (h.data.shot_speed if h.data.shot_speed > 0 else HERO_SHOT_SPEED) if h.data and h.data.shot_fx else 0.0
		if h.data and h.data.hit_time > 0:
			# a melee swing (the Vanguard's punch) lands partway into its animation, once, if the target is still
			# alive and within reach by then
			var reach := hero_range(h)
			later(h.data.hit_time, func():
				if t.dead or h.ko > 0 or S.hero != h or hyp(t.x - h.x, t.y - h.y) > reach + t.r + 10:
					return
				ring(t.x, t.y, t.r + 6, 0xffffff if crit else 0x9af0ff, 0.2)
				_hero_hit(h, HX, t, dmg, crit))
			continue
		line(h.x, h.y, t.x, t.y, 0xffffff if crit else 0xf2c14e, 0.1, 3 if crit else 2, { l1 = 22, hero = true, flight = flight, target = t })
		if flight > 0:
			later(flight, func():
				if not t.dead:
					_hero_hit(h, HX, t, dmg, crit))
		else:
			_hero_hit(h, HX, t, dmg, crit)


## What one of the hero's shots does to `t` when it lands.
func _hero_hit(h: Hero, HX: Dictionary, t: Enemy, dmg: float, crit: bool) -> void:
	var ex: bool = h.execute and not t.boss and (t.hp - dmg) / t.max <= h.execute
	if ex:
		dmg = t.hp + 1
	damage(t, dmg, null, 1 if ex else 0, crit and not ex, h.pen_cut())
	# Flurry (Hero Shrine): every 5th attack hits twice
	if sb("flurry") > 0 and h.attacks % 5 == 0 and not t.dead:
		damage(t, dmg, null, 0, crit, h.pen_cut())
	# Hawkeye (Hero Shrine): a crit also hits the next enemy behind the target
	if sb("pierce") > 0 and crit:
		var behind = null
		var bd := 70.0
		var far := hyp(t.x - h.x, t.y - h.y)
		for o in S.enemies:
			if o == t or o.dead or hyp(o.x - h.x, o.y - h.y) <= far:
				continue
			var dd := hyp(o.x - t.x, o.y - t.y)
			if dd < bd:
				bd = dd
				behind = o
		if behind:
			damage(behind, dmg, null, 0, true, h.pen_cut())
			line(t.x, t.y, behind.x, behind.y, 0xffffff, 0.1, 2)
	if h.knock and not t.dead:
		# Gale: every hit shoves the enemy back a little (bosses barely move)
		push_back(t, 0.15, h.knock * (1 + sb("knock")) / 0.15, h)
		if h.knock_slow:
			slow_enemy(t, h.knock_slow, 2.0)
	if h.shot_stun:
		t.stun_t = maxf(t.stun_t, 0.2 if t.boss else h.shot_stun)
	if h.spotter:
		t.spot = maxf(t.spot, h.spotter)
		t.spot_t = 3
	if HX.get("marked", 0) and h.attacks % 5 == 0:
		t.mark = maxf(t.mark, 0.2 * HX.marked)
		t.mark_t = 4
		ring(t.x, t.y, t.r + 12, 0xff2e4d, 0.5)
	if HX.get("ricochet", 0):
		var from: Enemy = t
		var done := { t: true }
		for i in HX.ricochet:
			var n: Enemy = null
			for e in in_range(from.x, from.y, 160):
				if not done.has(e):
					n = e
					break
			if n == null:
				break
			damage(n, dmg * 0.5)
			line(from.x, from.y, n.x, n.y, 0xffd36e, 0.15, 2)
			done[n] = true
			from = n
	if h.bounce:
		var from: Enemy = t
		var done := { t: true }
		var bd := dmg
		for i in int(h.bounce):
			var n: Enemy = null
			for e in in_range(from.x, from.y, 160):
				if not done.has(e) and (n == null or hyp(e.x - from.x, e.y - from.y) < hyp(n.x - from.x, n.y - from.y)):
					n = e
			if n == null:
				break
			bd *= h.bounce_keep
			damage(n, bd)
			line(from.x, from.y, n.x, n.y, 0xf2c14e, 0.12, 1.5)
			done[n] = true
			from = n
	if h.pierce:
		for o in in_range(t.x, t.y, 60).filter(func(e): return e != t).slice(0, int(h.pierce)):
			damage(o, dmg * 0.5)
	if h.boon_slow:
		slow_enemy(t, h.boon_slow, 1.2)
	if h.boon_splash:
		for o in in_range(t.x, t.y, 45):
			if o != t:
				damage(o, dmg * h.boon_splash)
		ring(t.x, t.y, 45, 0xff6fd8, 0.2)
	if h.boon_chain:
		for o in in_range(t.x, t.y, 100).filter(func(e): return e != t).slice(0, int(h.boon_chain)):
			damage(o, dmg * 0.5)
			slow_enemy(o, 0.3, 1.2)
			line(t.x, t.y, o.x, o.y, 0x9af0ff, 0.12, 1)
	if HX.get("chainstrike", 0):
		for o in in_range(t.x, t.y, 100).filter(func(e): return e != t).slice(0, 1 + HX.chainstrike):
			damage(o, dmg * 0.6)
			line(t.x, t.y, o.x, o.y, 0xf2c14e, 0.12, 1)


## Moves and hurts every enemy. Returns true when the run ended or the wave restarted.
func _enemies_step(h: Hero, dt: float) -> bool:
	var blocking := 0
	var order := S.enemies.duplicate()
	order.sort_custom(by_d_desc)
	var tank := hero_cat() == "defensive"
	for e in order:
		e.blocked = false
		e.aura_armor = 0
		if e.unblockable:
			continue # Wraiths can't be held up at all
		if e.phase and not tank:
			continue # Phantoms walk through every hero except Defensive ones
		if h.ko <= 0 and blocking < h.block + int(sb("block")) and hyp(e.x - h.x, e.y - h.y) <= e.r + 14:
			e.blocked = true
			blocking += 1
	for sb in S.enemies:
		if sb.shield_aura and not sb.dead:
			for o in in_range(sb.x, sb.y, 70):
				if o != sb:
					o.aura_armor += sb.shield_aura
	var anvils := S.towers.filter(func(t): return t.type == "anvil" and not (t.stun_t > 0))
	S.tide = anvils.any(func(t): return t.tide)
	for e in S.enemies:
		if e.dead:
			continue
		if e.unstun:
			e.stun_t = 0.0 # every stun slides off it
		if e.slow_t > 0:
			e.slow_t -= dt
			if e.slow_t <= 0:
				e.slow = 0
		if e.brittle_t > 0:
			e.brittle_t -= dt
			if e.brittle_t <= 0:
				e.brittle = 0
		if e.brk_t > 0:
			e.brk_t -= dt
		if e.shred_t > 0:
			e.shred_t -= dt
			if e.shred_t <= 0:
				e.shred = 0.0
		if e.boss:
			boss_act(e, dt)
		if e.regen and e.hp < e.max:
			e.hp = minf(e.max, e.hp + e.max * e.regen * dt)
		if e.heal:
			e.heal_t -= dt
			if e.heal_t <= 0:
				e.heal_t = 1
				var near := in_range(e.x, e.y, 70).filter(func(o): return o != e and not o.boss and o.hp < o.max)
				for o in near:
					o.hp = minf(o.max, o.hp + o.max * e.heal)
				if near.size():
					ring(e.x, e.y, 70, 0x7dffb0, 0.4)
		if e.hex_t > 0:
			e.hex_t -= dt
			e.hex_tick -= dt
			if e.hex_tick <= 0:
				e.hex_tick = 1
				var pulse: float = e.taken * e.hex
				if pulse > 0:
					for o in in_range(e.x, e.y, 60):
						damage(o, pulse, e.hex_src, 2)
					ring(e.x, e.y, 60, 0xb07cff, 0.35, true)
				if e.dead:
					continue
		# Deep Freeze (Frost signature): slowed for 3s straight freezes solid for 1s.
		if S.sig.get("frost", false):
			if e.slow_t > 0:
				e.slowed_for += dt
				if e.slowed_for >= 3:
					e.slowed_for = 0
					e.stun_t = maxf(e.stun_t, 1)
					ring(e.x, e.y, e.r + 8, 0xdff6ff, 0.5, true)
			else:
				e.slowed_for = 0
		# Grave Anvil pressure: time spent not moving.
		# (with Crushing Tide it fades out over exactly 3s once it moves again, instead of resetting)
		if e.stun_t > 0 or e.blocked or e.taunt_t > 0:
			e.still_t += dt
			e.still_peak = 0.0
		elif S.tide and e.still_t > 0:
			if e.still_peak <= 0:
				e.still_peak = e.still_t
			e.still_t = maxf(0, e.still_t - e.still_peak / 3.0 * dt)
		else:
			e.still_t = 0.0
			e.still_peak = 0.0
		if e.walled_t > 0:
			e.walled_t -= dt
		if e.pin_cd > 0:
			e.pin_cd -= dt
		if e.mark_t > 0:
			e.mark_t -= dt
		for k in e.vulns.keys():
			e.vulns[k].t -= dt
			if e.vulns[k].t <= 0:
				e.vulns.erase(k)
		if e.spot_t > 0:
			e.spot_t -= dt
		if S.stasis_t > 0 and e.pos().distance_to(S.stasis_at) <= h.ab.r:
			slow_enemy(e, minf(0.85, h.ab.power * 0.75), 0.3)
			if h.ab.shatter_s:
				e.mark = maxf(e.mark, 0.25)
				e.mark_t = maxf(e.mark_t, 0.3)
		if S.overclock_t > 0 and h.ab.chrono and e.pos().distance_to(S.overclock_at) <= h.ab.r:
			slow_enemy(e, 0.3, 0.3)
		if e.burn_t > 0:
			e.burn_t -= dt
			damage(e, e.burn_dps * dt, e.burn_src, 1)
			if e.dead:
				continue
		if not e.burns.is_empty():
			for b in e.burns.duplicate():
				b.t -= dt
				damage(e, b.dps * dt, b.src, 1)
				if e.dead:
					break
			if e.dead:
				continue
			e.burns = e.burns.filter(func(b): return b.t > 0)
		if e.fire_t > 0:
			e.fire_t -= dt
			damage(e, e.max * e.fire_pct * dt, null, 1)
			if e.dead:
				continue
		if e.rime_frz > 0:
			e.rime_frz -= dt
			if e.rime_frz <= 0:
				rime_shatter(e)
				if e.dead:
					continue
		elif e.rime > 0:
			e.rime_t += dt
			if e.rime_t >= (rime_cfg(e.rime_src, "rime_decay", RIME_DECAY) if e.rime_src is Tower else RIME_DECAY):
				e.rime = 0
		if S.overclock_t > 0 and h.time_warp and e.pos().distance_to(S.overclock_at) <= h.ab.r:
			slow_enemy(e, h.time_warp, 0.3)
		if e.pull_t > 0 and not e.pushback_immune:
			e.pull_t -= dt
			if e.stun_t > 0:
				e.stun_t -= dt
			e.d = move_toward(e.d, e.pull_to, e.pull_spd * dt)
			if absf(e.d - e.pull_to) < 0.5:
				e.pull_t = 0.0
		elif e.push_t > 0 and not e.pushback_immune:
			e.push_t -= dt
			if e.stun_t > 0:
				e.stun_t -= dt
			e.d = back_d(e, e.push_spd * dt)
		elif e.stun_t > 0:
			e.stun_t -= dt
		elif e.taunt_t > 0 and h.ko <= 0:
			e.taunt_t -= dt
			hurt_hero(h, e.atk * (1 - h.armor_cut()) * dt * 0.5)
			S.blocked += e.atk * dt * 0.5
			if h.thorns_dps() > 0:
				damage(e, h.thorns_dps() * dt)
		elif e.blocked:
			var guard := 0.0
			for t in anvils:
				if t.guard and hyp(t.x - e.x, t.y - e.y) <= t_range(t):
					guard = maxf(guard, t.guard)
			hurt_hero(h, e.atk * (1 - h.armor_cut()) * (1 - minf(0.6, guard)) * dt)
			S.blocked += e.atk * dt # defensive mastery: damage held off the base
			if h.shield > 0 and h.ab.spiked:
				damage(e, 40 * dt)
			if h.thorns_dps() > 0:
				damage(e, h.thorns_dps() * dt)
		else:
			# Stone walls stop enemies (Phantoms drift through) and take their attacks
			var step: float = e.speed * (1 - e.slow) * dt
			var wall = wall_ahead(e, step) if not e.phase and not e.unblockable and S.walls.size() else null
			if wall:
				e.d = maxf(e.d, wall.d - e.r)
				e.walled_t = 0.2
				wall.hp -= e.atk * dt
				if h.wall_dmg:
					damage(e, h.wall_dmg * spell_pow(h) * dt)
				e.still_t += dt
			else:
				e.d += step
			if e.d >= S.map.path_len:
				if _leak(e):
					return true
				continue
		if not e.dead:
			var p := pos_at(e.d, e.lane)
			e.x = p.x
			e.y = p.y
	return false


## An enemy reached the base. Returns true when that ended the run or restarted the wave.
func _leak(e: Enemy) -> bool:
	e.dead = true
	sfx("leak")
	var big := BIG_BOSS.has(e.type)
	ring(S.map.base.x, S.map.base.y, 120 if big else 30, 0xff5d6c, 0.6, e.boss)
	do_shake(0.02 if e.boss else 0.004, 450 if e.boss else 120)
	if S.test: # the Test Room's base never falls
		return false
	# The Tyrant ends the run if it gets through, whatever saves the base otherwise (Phoenix Core, Second Chance);
	# other bosses cost their lives in base HP.
	if big:
		S.lose_reason = "The " + e.data.name + " broke through your base."
		S.lives = 0
		end_run(false)
		return true
	var lost := e.lives * (2 if has_debuff("fragile") else 1)
	S.lives -= lost
	if S.ws:
		S.ws.lives_lost += lost
	quest_break("leak")
	if S.mode.get("req", "") == "last" and S.wave_active:
		S.lose_reason = "Last Stand: an enemy got through."
		S.lives = 0
		end_run(false)
		return true
	if S.mode.get("req", "") == "flawless":
		fail_req("you lost base HP")
	if S.lives <= 0 and S.mod_phoenix:
		S.mod_phoenix = false
		S.lives = 10
		say("Phoenix Core saved your base!")
	if S.lives <= 0 and S.second_chance:
		restart_wave("Your base was about to fall")
		return true
	if S.lives <= 0:
		S.lives = 0
		end_run(false)
		return true
	refresh("hud")
	return false


func _towers_step(h: Hero, dt: float) -> void:
	var conductor: bool = special_on("conductor")
	compute_buffs()
	for t in S.towers:
		if t.arc_lance and t.arc_lock != null and t.lance_state == "on":
			# longer lock-on = faster static fill (arc_fill_speed)
			t.arc_lock_t += dt
		if t.curse_t > 0:
			t.curse_t -= dt
		if t.stun_t > 0:
			t.stun_t -= dt
			t.lance_state = ""
			continue
		if tower_off(t):
			t.lance_state = ""
			continue
		if t.support or t.hero_buff:
			continue
		if t.solar:
			solar_step(t, dt)
			continue
		if t.zero:
			for e in in_range(t.x, t.y, t_range(t)):
				slow_enemy(e, t.zero, 0.2, true)
		var spd := 1 + h.ab.power if overclocked(t) else 1 + h.ab.power * 0.5 if conductor else 1.0
		if h.ab.haste and S.stasis_t > 0 and S.stasis_at.distance_to(t.pos()) <= h.ab.r:
			spd *= 1 + h.ab.haste
		if t.ascend_t > 0:
			t.ascend_t -= dt
			spd *= 2
		if t.is_super:
			t.sp_t -= dt * spd
			if t.sp_t <= 0:
				t.sp_t = R.super_cooldown if super_power(t) else 0.25
		if t.buff:
			spd *= (1 + t.buff.rate) * (2.0 if t.buff.tempo else 1.0)
		if t.curse_t > 0:
			spd *= 1 - t.curse_rate
		if has_debuff("jammed"):
			spd *= R.jam_rate
		if t == S.lone_tower and has_debuff("lonetower"):
			spd *= R.lone_pick_rate
		# Bulwark Pact: faster while anything in range is stopped (blocked, stunned, frozen, taunted or walled)
		if t.pact and S.enemies.any(func(e): return (e.stun_t > 0 or e.blocked or e.taunt_t > 0 or e.walled_t > 0) and not e.dead and hyp(e.x - t.x, e.y - t.y) <= t_range(t)):
			spd *= 1.5
		if t.lance:
			# the beam drops when nothing is in range: heat bleeds off, and the next lock warms up again
			var any := not in_range(t.x, t.y, t_range(t)).is_empty()
			if t.lance_state != "" and not any:
				t.lance_state = ""
			if t.lance_state == "":
				# idle heat bleeds off (Heat Sink's mastery keeps it)
				if not t.retain:
					t.stacks = maxf(0.0, t.stacks - dt * 5.0)
				if not any:
					continue
				# acquiring from idle: the charge plays and the first tick waits for it (no charge on a retarget)
				var first := in_range(t.x, t.y, t_range(t))
				sort_targets(t, first)
				if t.cryo_lance:
					t.cryo_lock = cryo_pick(t, first)
					first = [t.cryo_lock] + first.filter(func(o): return o != t.cryo_lock)
				if t.arc_lance:
					t.arc_lock = arc_pick(t, first)
					first = [t.arc_lock] + first.filter(func(o): return o != t.arc_lock)
				t.lance_state = "charge"
				t.lance_wait = LANCE_CHARGE
				if t.last_target != first[0]:
					t.stacks = floorf(t.stacks * t.retain_pct) if t.retain else 0.0
				t.last_target = first[0]
				continue
			if t.lance_state == "charge":
				t.lance_wait -= dt
				if t.lance_wait > 0:
					continue
				t.lance_state = "on"
				t.cd = 0.0
		t.cd -= dt * spd
		if t.cd > 0:
			continue
		if t.stormsaw and t.saw_away:
			continue # the next throw waits for the saw to come home
		if t.ripper and t.ripper_away:
			continue # Rime Ripper: the next throw waits for the saw to come home
		if t.cutter and t.cutter_saws.size() >= cutter_max(t):
			continue # Prism Cutter: every saw it may have is out; the next launch waits for one to end
		if t.type == "anvil":
			# the hammer winds up, and the slam lands on the animation's impact frame
			if in_range(t.x, t.y, t_range(t)).size():
				t.cd = t.rate * S.mod_tower_rate
				t.shot_at = S.time
				later(fire_lead(t), func():
					if not S.towers.has(t) or t.stun_t > 0:
						return
					var a := in_range(t.x, t.y, t_range(t))
					if a.size():
						anvil_slam(t, a, 1.0))
			continue
		var targets := in_range(t.x, t.y, t_range(t))
		sort_targets(t, targets)
		if t.cryo_lance:
			t.cryo_lock = cryo_pick(t, targets)
			if t.cryo_lock != null:
				targets = [t.cryo_lock] + targets.filter(func(o): return o != t.cryo_lock)
		if t.arc_lance:
			var prev = t.arc_lock
			t.arc_lock = arc_pick(t, targets)
			if t.arc_lock != prev:
				t.arc_lock_t = 0.0
			else:
				t.arc_lock_t += dt
			if t.arc_lock != null:
				targets = [t.arc_lock] + targets.filter(func(o): return o != t.arc_lock)
		if t.spread_slows:
			# Lingering Cold: enemies that aren't slowed yet come first (in the tower's own order)
			targets = targets.filter(func(o): return o.slow_t <= 0) + targets.filter(func(o): return o.slow_t > 0)
		targets = targets.slice(0, 1 + int(t.multi))
		if t.type == "disc":
			if targets.size():
				t.cd = t.rate * S.mod_tower_rate
				for e in targets:
					var dir := throw_disc(t, e)
					for i in int(t.disc_volley):
						later(0.18 * (i + 1), func(): if S.towers.has(t): throw_disc(t, null, 1.0, dir))
			continue
		if t.lob:
			if targets.size():
				t.cd = t.rate * S.mod_tower_rate
				for e in targets:
					lob_shell(t, e, 1.0)
					if t.salvo:
						later(0.35, func(): if not e.dead: lob_shell(t, e, t.salvo))
			continue
		if targets.size() and t.rime:
			t.cd = t.rate * S.mod_tower_rate
			var vol := rime_volley(targets, 1 + int(t.multi))
			fire(t, vol, rime_share(1 + int(t.multi)))
			shot_effects(t, t.dmg * S.mod_tower_dmg)
			continue
		if targets.size():
			if t.tempo:
				t.tempo_stacks = minf(5, t.tempo_stacks + 1)
			t.cd = t.rate * S.mod_tower_rate * (1 - t.tempo * t.tempo_stacks)
			fire(t, targets)
			shot_effects(t, t.dmg * S.mod_tower_dmg)
		else:
			t.tempo_stacks = 0


# ---------- hero upgrade offers ----------
func roll_rarity() -> Dictionary:
	var G: Dictionary = Save.meta.global
	var luck := (1 + 0.04 * rank(G, "luck")) * (1 + 0.08 * rank(G, "fortune"))
	var ws := []
	var total := 0.0
	for x in DB.rarities:
		var w: float = x.w * (1 - 0.04 * rank(G, "fortune")) if x.id == "common" else x.w * luck
		ws.append(w)
		total += w
	var r := randf() * total
	for i in DB.rarities.size():
		r -= ws[i]
		if r < 0:
			return DB.rarities[i]
	return DB.rarities[0]


## The rarities past Legendary, rarest first: each offers its own game-changers, falling back to the next tier down.
const SECRET_TIERS := ["developer", "secret_legendary", "secret_mythic", "secret"]


## Developer upgrades need the run's hero at max mastery.
func dev_ok() -> bool:
	return Progress.mastery_of("heroes", S.hero.cls).lvl >= R.mastery_max


## Gold upgrades only show up from R.gold_from_wave on, so an early one can't snowball the whole run.
## Tank heroes don't get hero damage upgrades, except Gale once it is in Bruiser Form. Bruiser-only upgrades
## (Gale holding more enemies) wait for Bruiser Form too.
func dmg_ok(p: UpgradeData) -> bool:
	if p.bruiser_only and not S.hero.bruiser:
		return false
	return not p.hero_damage or S.hero.data.category != "defensive" or S.hero.bruiser


func gold_ok(p: UpgradeData) -> bool:
	return not p.gold or S.wave >= R.gold_from_wave


func _min_ok(p: UpgradeData, rarity: Dictionary) -> bool:
	return p.min_rarity == "any" or p.min_rarity == "" or rarity.mult >= DB.rar[p.min_rarity].mult


func make_offer(perk: UpgradeData, list: String, rarity: Dictionary, demonic: bool) -> Dictionary:
	var o := { perk = perk, list = list, rarity = rarity, demonic = false, m = perk.m, curse = null, k = 0.0 }
	if list != "perk":
		return o # uniques and ability upgrades have fixed effects and are never Demonic
	o.m = perk.m * rarity.mult * (2 if demonic else 1)
	if demonic:
		o.demonic = true
		o.curse = pick(R.curses.items)
		o.k = rarity.mult * (0.5 if S.specials.get("pact", false) else 1.0)
	return o


const BOUNCE_MAX := 8

## Two slots from your hero's own pool, one shared slot (upgrades for every hero, or for heroes of your category).
## Common to Rare slots offer stat upgrades, stronger at higher rarity. Mythic and Legendary slots never do: they offer
## upgrades that change how you play (ability upgrades and game-changers), and Secret slots the secret ones.
## Upgrades you already own show up more often.
func roll_perks() -> Array:
	var h := S.hero
	var cat := hero_cat()
	var out := []
	# Each upgrade's own weight (some, like hero range, come up less often), tripled once you own it.
	var weighted := func(list: Array) -> UpgradeData:
		var total := 0.0
		for p in list:
			total += p.weight * (3.0 if owns(p.id) else 1.0)
		var roll := randf() * total
		for p in list:
			roll -= p.weight * (3.0 if owns(p.id) else 1.0)
			if roll < 0:
				return p
		return list.back() if list.size() else null
	var shared := func(p: UpgradeData) -> bool: return p.pool == "any" or p.pool == cat or p.also_pools.has(cat)
	var mine := func(p: UpgradeData) -> bool: return p.pool == h.cls or p.also_pools.has(h.cls) or shared.call(p)
	# Once Ricochet keeps 100% damage, Extra Bounce only comes in Mythic and higher slots (below), and neither shows at the bounce cap.
	var maxed: bool = h.bounce_keep >= 0.999
	# Wizard upgrades only come for what this run's elements can do; the Wizard never sees attack speed.
	var allowed := func(p: UpgradeData) -> bool:
		return not (p.attack_speed and h.data.spells) and dmg_ok(p) and (p.element == "" or h.els.has(p.element)) and (p.needs == "" or h.can.get(p.needs, false)) and (p.after == "" or owns(p.after)) \
			and (p.kind != "bounce" or not maxed or (p.id != "bounces" and h.bounce < BOUNCE_MAX))
	var fits := func(p: UpgradeData) -> bool: return allowed.call(p) and (p.id != "critdmg" or h.crit > 0)
	var ab_ok := func(p: UpgradeData) -> bool: return p.ability == "" or p.ability == h.ab.id
	# The third slot can be a tower upgrade (cheaper level-ups, range, merges) for any hero, more often the more
	# of them you already took, so a run leans toward the hero or the towers depending on what it gets.
	var towers_taken := S.picks.filter(func(x): return x.perk.pool == "tower").size()
	var tower_chance := minf(R.tower_slot_max, R.tower_slot_base + R.tower_slot_lean * towers_taken)
	var slots := ["hero", "hero", "tower" if randf() < tower_chance else ("hero" if randf() < 0.3 else "shared")]
	if towers_taken >= 3 and randf() < R.tower_slot_lean * 2:
		slots[0] = "tower"
	slots.shuffle()
	var slot_ok := func(p: UpgradeData, slot: String) -> bool:
		match slot:
			"hero": return p.pool == h.cls
			"tower": return p.pool == "tower"
		return shared.call(p)
	for slot in slots:
		var rarity := roll_rarity()
		var demonic := randf() < R.demonic_chance
		var taken := {}
		var kinds := {}
		for o in out:
			taken[o.perk.id] = true
			kinds[o.perk.kind] = true
		var fresh := func(p: UpgradeData) -> bool: return not taken.has(p.id) and not kinds.has(p.kind)
		var perk: UpgradeData = null
		var list := "perk"
		var rar := rarity
		if SECRET_TIERS.has(rarity.id):
			# Developer upgrades are only for a hero at max mastery; anyone else gets a Secret Legendary roll instead.
			var tier: String = rarity.id if rarity.id != "developer" or dev_ok() else "secret_legendary"
			for t in SECRET_TIERS.slice(SECRET_TIERS.find(tier)):
				perk = pick(R.uniques.items.filter(func(u): return u.rarity == t and ab_ok.call(u) and dmg_ok(u) and not owns(u.id) and fresh.call(u) and gold_ok(u)))
				if perk:
					list = "unique"
					rar = DB.rar[t]
					break
			if perk == null:
				list = "perk"
				rar = DB.rar.legendary
		if perk == null and rar.mult >= DB.rar.mythic.mult:
			# game-changers: this tier first, then the other one, then a Rare stat upgrade
			var tiers := ["legendary", "mythic"] if rar.id == "legendary" else ["mythic", "legendary"]
			for tier in tiers:
				var uniq := R.uniques.items.filter(func(u): return u.rarity == tier and mine.call(u) and ab_ok.call(u) and allowed.call(u) and not owns(u.id) and fresh.call(u) and gold_ok(u))
				var mods := R.ability_mods.items.filter(func(m): return m.pool == h.cls and m.ability == h.ab.id and (m.min_rarity == "legendary") == (tier == "legendary") \
					and not h.ab.has_mod(m.id) and fresh.call(m))
				var both := uniq + mods
				if maxed and h.bounce < BOUNCE_MAX:
					both += R.perks.items.filter(func(p): return p.id == "bounces" and mine.call(p) and owns(p.after) and fresh.call(p))
				if both.size():
					perk = pick(both)
					list = "mod" if mods.has(perk) else ("unique" if uniq.has(perk) else "perk")
					rar = DB.rar[tier]
					break
			if perk == null:
				rar = DB.rar.rare
		if perk == null:
			var pool := func(p: UpgradeData) -> bool: return slot_ok.call(p, slot) and ab_ok.call(p) and fits.call(p) and _min_ok(p, rar)
			# If every kind in this pool is already on offer, fall back to anything not already shown.
			perk = weighted.call(R.perks.items.filter(func(p): return pool.call(p) and fresh.call(p)))
			if perk == null:
				perk = weighted.call(R.perks.items.filter(func(p): return (shared.call(p) if slot == "hero" else p.pool == h.cls) and ab_ok.call(p) and allowed.call(p) and fresh.call(p)))
			if perk == null:
				perk = pick(R.perks.items.filter(func(p): return (pool.call(p) or shared.call(p)) and allowed.call(p) and not taken.has(p.id)))
		if perk:
			var o := make_offer(perk, list, rar, demonic and list == "perk")
			# A game-changer takes the slot of a stat upgrade, so it also brings a Rare one and is never a step down.
			if list != "perk":
				var stat: UpgradeData = pick(R.perks.items.filter(func(p): return slot_ok.call(p, slot) and ab_ok.call(p) and fits.call(p) \
					and _min_ok(p, DB.rar.rare) and not taken.has(p.id)))
				if stat == null:
					stat = pick(R.perks.items.filter(func(p): return (p.pool == h.cls or shared.call(p)) and ab_ok.call(p) and fits.call(p)))
				if stat:
					o["bonus"] = make_offer(stat, "perk", DB.rar.rare, false)
			out.append(o)
	return out


func perk_key(o: Dictionary) -> String:
	return { mod = "mod:", unique = "unique:", perk = "perk:" }[o.list] + o.perk.id


func perk_desc(o: Dictionary) -> String:
	return DB.tx(perk_key(o), Fx.text(o.perk.desc, { h = S.hero, run = S, m = o.m }))


func curse_desc(o: Dictionary) -> String:
	return DB.tx("curse:" + o.curse.id, Fx.text(o.curse.desc, { k = o.k, run = S, h = S.hero }))


## The tooltip for every copy of one upgrade the hero owns: the effect once, with all copies added together
## (three "+20% of your base hero damage" read "+60%"), then how many copies of which rarity, then the curses.
func stacked_perk_desc(list: Array) -> String:
	var o: Dictionary = list[0]
	var p: UpgradeData = o.perk
	var text: String
	if list.size() == 1:
		text = perk_desc(o)
	elif p.id == "bounce": # its text reads the hero's current ricochet, so describe where the copies left it
		var h := S.hero
		var n := int(round(h.bounce))
		text = "Ricochets bounce %d time%s and keep %s of their damage each bounce." % [n, "" if n == 1 else "s", pct(h.bounce_keep)]
	else:
		var m := stacked_value(p.effect, "m", list.map(func(x): return float(x.m)))
		text = DB.tx(perk_key(o), Fx.text(p.desc, { h = S.hero, run = S, m = m }))
	if list.size() > 1:
		var counts := {}
		var names := []
		for x in list:
			if not counts.has(x.rarity.name):
				counts[x.rarity.name] = 0
				names.append(x.rarity.name)
			counts[x.rarity.name] += 1
		text += "\n[color=#%s]Stacked ×%d: %s[/color]" % [Kit.MUTED.to_html(false), list.size(),
			", ".join(names.map(func(n): return "%d %s" % [counts[n], n]))]
	# Demonic copies each bring a curse; the same curse more than once is added up the same way
	var curses := {}
	var curse_order := []
	for x in list:
		if x.demonic and x.curse:
			if not curses.has(x.curse.id):
				curses[x.curse.id] = []
				curse_order.append(x.curse.id)
			curses[x.curse.id].append(x)
	for id in curse_order:
		var cl: Array = curses[id]
		var c: UpgradeData = cl[0].curse
		var k := stacked_value(c.effect, "k", cl.map(func(x): return float(x.k)))
		text += "\nCurse: " + DB.tx("curse:" + c.id, Fx.text(c.desc, { k = k, run = S, h = S.hero })) + (" (×%d)" % cl.size() if cl.size() > 1 else "")
	return text


## What several copies of an effect add up to, as one value of `v` (the effect's m or k). Most effects just
## add up. Ones that multiply (`x *= 1 + m`, `x *= 1 - m`) compound, and "max(1, round(m))" counts each copy as
## at least one, so the total is worked out the way the effects really landed.
static func stacked_value(effect: String, v: String, vals: Array) -> float:
	var uses := []
	var word := RegEx.create_from_string("\\b%s\\b" % v)
	for line in effect.replace(";", "\n").split("\n"):
		if word.search(line):
			uses.append(line)
	var all_match := func(re: RegEx) -> bool:
		if uses.is_empty():
			return false
		for line in uses:
			if not re.search(line):
				return false
		return true
	var total := 0.0
	if all_match.call(RegEx.create_from_string("max\\(1, round\\(%s\\)\\)" % v)):
		for x in vals:
			total += max(1.0, round(x))
		return total
	var grow := RegEx.create_from_string("\\*=? \\(?1 \\+ (?:([\\d.]+) \\* )?%s\\b(?! [*/])" % v)
	if all_match.call(grow):
		var gm := grow.search(uses[0])
		var coef := float(gm.get_string(1)) if gm.get_string(1) != "" else 1.0
		var f := 1.0
		for x in vals:
			f *= 1.0 + coef * x
		return (f - 1.0) / coef
	var shrink := RegEx.create_from_string("\\*=? \\(?1 - (?:min\\(([\\d.]+), )?(?:([\\d.]+) \\* )?%s\\b(?! [*/])" % v)
	if all_match.call(shrink):
		var mm := shrink.search(uses[0])
		var cap := float(mm.get_string(1)) if mm.get_string(1) != "" else 1.0
		var coef := float(mm.get_string(2)) if mm.get_string(2) != "" else 1.0
		var f := 1.0
		for x in vals:
			f *= 1.0 - min(cap, coef * x)
		return (1.0 - f) / coef
	for x in vals:
		total += x
	return total


func pool_name(o: Dictionary) -> String:
	var p: UpgradeData = o.perk
	if o.list == "mod":
		return S.hero.ab.name + " upgrade"
	if p.pool == "any":
		return "Shared"
	if DB.heroes.has(p.pool):
		return DB.heroes[p.pool].name
	return p.pool.capitalize()


func owned_count(id: String) -> int:
	return S.picks.filter(func(x): return x.perk.id == id).size()


func apply_offer(o: Dictionary) -> void:
	Fx.run(o.perk.effect, { h = S.hero, run = S, m = o.m })
	if o.get("bonus"):
		apply_offer(o.bonus)


var offers: Array = []


func show_level_up(reroll := false) -> void:
	S.paused = true
	if not reroll:
		sfx("level")
	offers = roll_perks()
	modal.emit("level_up", { offers = offers, lvl = S.hero.lvl, rerolls = S.rerolls, reward = S.reward_picks > 0 })


func reroll_offers() -> void:
	if S.rerolls > 0:
		S.rerolls -= 1
		show_level_up(true)


func pick_offer(i: int) -> void:
	var o: Dictionary = offers[i]
	var h := S.hero
	apply_offer(o)
	if o.demonic:
		Fx.run(o.curse.effect, { run = S, h = h, k = o.k })
	S.picks.append(o)
	if o.get("bonus"):
		S.picks.append(o.bonus)
	if o.list == "mod":
		ring(h.x, h.y, 60, 0xff6fd8, 0.8, true)
		say(h.ab.name + " upgraded: " + o.perk.name + "!")
	elif o.rarity.id != "common" or o.demonic:
		say(("Demonic " if o.demonic else "") + o.rarity.name + " upgrade: " + o.perk.name + "!")
	S.pending_levels -= 1
	S.reward_picks = maxi(0, S.reward_picks - 1)
	S.paused = false
	refresh("build_bar")
	refresh("hero")


func show_boon() -> void:
	S.paused = true
	var rec: RecipeData = DB.recipes[S.pending_boon]
	modal.emit("boon", { recipe = rec, desc = DB.tx("boon:" + rec.key, rec.boon_desc) })


func take_boon() -> void:
	var rec: RecipeData = DB.recipes[S.pending_boon]
	Fx.run(rec.boon_effect, { h = S.hero, run = S })
	S.boons[rec.key] = true
	S.pending_boon = ""
	S.paused = false
	refresh("hero")
	say("Awakened: " + rec.boon_name + ".")


var heroic_fresh: Array = []
var heroic_owned: Array = []


func heroic_desc(x: UpgradeData, r: int) -> String:
	return Fx.text(x.desc, { r = r })


## After a boss: 3 new heroic powers, plus options to rank up ones you own (up to rank 3).
func show_heroic() -> void:
	S.paused = true
	var fresh := R.heroics.items.filter(func(x): return gold_ok(x) and not S.heroics.get(x.id, 0) and (x.heroes.is_empty() or x.heroes.has(S.hero.cls)))
	fresh.shuffle()
	heroic_fresh = fresh.slice(0, 3)
	var owned := R.heroics.items.filter(func(x): return S.heroics.get(x.id, 0) and S.heroics[x.id] < 3)
	owned.shuffle()
	heroic_owned = owned.slice(0, 4 - heroic_fresh.size())
	if heroic_fresh.is_empty() and heroic_owned.is_empty():
		S.pending_heroic -= 1
		S.gold += 250
		S.paused = false
		say("Every heroic power is maxed, so the boss dropped 250 gold instead.")
		return
	modal.emit("heroic", { fresh = heroic_fresh, owned = heroic_owned })


func pick_heroic(x: UpgradeData) -> void:
	S.heroics[x.id] = S.heroics.get(x.id, 0) + 1
	S.pending_heroic -= 1
	S.paused = false
	refresh("hero")
	say("Heroic power: %s rank %d." % [x.name, S.heroics[x.id]])


# ---------- the boss shop ----------
var shop_items: Array = []
var shop_free := false
var shop_demonic := false


func show_shop() -> void:
	S.need_shop = false
	S.paused = true
	S.shops += 1
	shop_demonic = randf() < (0.1 if S.specials.get("pact", false) else 0.01)
	var scale := 1 + level_of(S.wave) / 20.0
	shop_free = bool(S.specials.get("bazaar", false))
	var list := R.shop.items.filter(dmg_ok)
	list.shuffle()
	shop_items = []
	var i := 0
	for it in list.slice(0, 9 if shop_free else 6):
		var dem := shop_demonic and i % 2 == 0
		shop_items.append({ it = it, dem = dem, m = it.m * (2 if dem else 1), cost = int(round(it.price * scale * map_price() / 10)) * 10,
			curse = pick(R.curses.items) if dem else null, k = 1.5 if S.specials.get("pact", false) else 3.0, sold = false })
		i += 1
	modal.emit("shop", { items = shop_items, demonic = shop_demonic })


func shop_price(x: Dictionary) -> int:
	return 0 if shop_free else x.cost


func shop_desc(x: Dictionary) -> String:
	return DB.tx("shop:" + x.it.id, Fx.text(x.it.desc, { m = x.m, run = S, h = S.hero }))


func buy(i: int) -> void:
	var x: Dictionary = shop_items[i]
	var price := shop_price(x)
	if x.sold or S.gold < price:
		return
	if price > 0:
		quest_break("spend")
	S.gold -= price
	x.sold = true
	shop_free = false
	Fx.run(x.it.effect, { m = x.m, run = S, h = S.hero })
	if x.curse:
		Fx.run(x.curse.effect, { k = x.k, run = S, h = S.hero })
	say("Bought " + x.it.name + ".")
	sfx("level")
	refresh("hero")
	modal.emit("shop", { items = shop_items, demonic = shop_demonic })


func leave_shop() -> void:
	S.paused = false
	refresh("build_bar")
	refresh("hero")


# ---------- building ----------
func tower_at(c: int, r: int) -> Tower:
	for t in S.towers:
		if t.c == c and t.r == r:
			return t
	return null


## Towers stand up out of their tile, so pointing at the top of one (the tile above it) picks it too.
func pick_tower(c: int, r: int) -> Tower:
	var t := tower_at(c, r)
	if t or has_pads() or free_build():
		return t
	if not S.map.path_cells.has(Vector2i(c, r)):
		return tower_at(c, r + 1)
	return null


func in_build_range(c: int, r: int) -> bool:
	var h := S.hero
	return cell_pos(c, r).distance_to(Vector2(h.x, h.y)) <= h.build_range


## A hand-painted map has build pads instead of the grid: pad i is the cell (i, MapInfo.SPOT_ROW).
func has_pads() -> bool:
	return S != null and S.map != null and not S.map.spots.is_empty()


## A map with a build mask: towers go anywhere it allows, not on pads or grid tiles.
func free_build() -> bool:
	return S != null and S.map != null and S.map.free_build


const TOWER_GAP := 36.0 # on a free-build map, the closest two towers can stand (field units)
const FOOT_DY := 12.0 # a tower's foot on the ground sits this far below where it stands (Board.FOOT / Board.K)
const BUILD_SNAP := 40.0 # on a free-build map, new towers snap to a grid this wide (a bit over TOWER_GAP)
## How fast heroes with real bullets (HeroData.shot_fx) shoot, in board units a second: their hits land on arrival.
const HERO_SHOT_SPEED := 900.0


## The build cell of the grid point nearest to where a tower would stand at (x, y) on a free-build map.
func snap_cell(x: float, y: float) -> Vector2i:
	var st: float = S.map.build_step
	if S.map.snap_lattice: # the diamond under the foot; the tower stands FOOT_DY above its centre
		var ij: Vector2 = S.map.lattice_ij(Vector2(x, y + FOOT_DY))
		var p: Vector2 = S.map.lattice_pt(roundf(ij.x), roundf(ij.y)) - Vector2(0, FOOT_DY)
		return Vector2i(floori(p.x / st), floori(p.y / st))
	var sx := (floorf(x / BUILD_SNAP) + 0.5) * BUILD_SNAP
	var sy := (floorf(y / BUILD_SNAP) + 0.5) * BUILD_SNAP
	return Vector2i(floori(sx / st), floori(sy / st))


## Every snap point on a free-build map where a tower could go (open ground), as build cells. Cached per map.
func snap_cells() -> Array:
	if S.map.has_meta("snap_cells"):
		return S.map.get_meta("snap_cells")
	var out := []
	if S.map.snap_lattice:
		var w: float = S.map.build_w * S.map.build_step
		var h: float = S.map.build_h * S.map.build_step
		var lo := Vector2(INF, INF)
		var hi := Vector2(-INF, -INF)
		for corner in [Vector2(0, 0), Vector2(w, 0), Vector2(0, h), Vector2(w, h)]:
			var ij: Vector2 = S.map.lattice_ij(corner)
			lo = lo.min(ij)
			hi = hi.max(ij)
		for i in range(floori(lo.x) - 1, ceili(hi.x) + 2):
			for j in range(floori(lo.y) - 1, ceili(hi.y) + 2):
				var p: Vector2 = S.map.lattice_pt(i, j) - Vector2(0, FOOT_DY)
				if p.x < 0 or p.y < 0 or p.x >= w or p.y >= h:
					continue
				var c := Vector2i(floori(p.x / S.map.build_step), floori(p.y / S.map.build_step))
				if S.map.build_code(cell_pos(c.x, c.y)) == 0:
					out.append(c)
		S.map.set_meta("snap_cells", out)
		return out
	var y := BUILD_SNAP / 2
	while y < S.map.build_h * S.map.build_step:
		var x := BUILD_SNAP / 2
		while x < S.map.build_w * S.map.build_step:
			var c := snap_cell(x, y)
			if S.map.build_code(cell_pos(c.x, c.y)) == 0:
				out.append(c)
			x += BUILD_SNAP
		y += BUILD_SNAP
	S.map.set_meta("snap_cells", out)
	return out


## Where a tower on this cell (or pad) stands.
func cell_pos(c: int, r: int) -> Vector2:
	if r == MapInfo.SPOT_ROW and c >= 0 and c < S.map.spots.size():
		return S.map.spots[c]
	if free_build():
		var st: float = S.map.build_step
		var p := Vector2((c + 0.5) * st, (r + 0.5) * st)
		if S.map.snap_lattice: # exactly over its diamond's centre, not just the mask cell holding it
			var ij: Vector2 = S.map.lattice_ij(p + Vector2(0, FOOT_DY))
			return S.map.lattice_pt(roundf(ij.x), roundf(ij.y)) - Vector2(0, FOOT_DY)
		return p
	return Vector2(c * C + C / 2, r * C + C / 2)


## Every place a tower could go on this map (the pads, or the grid cells next to the path), for bots and tests.
func build_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	if free_build() and S.map.snap_lattice: # the diamond grid's open spots
		for c in snap_cells():
			out.append(c)
		return out
	if free_build(): # a sample of the open ground, every 20 units
		var st: float = S.map.build_step
		var y := 10.0
		while y < S.map.build_h * st:
			var x := 10.0
			while x < S.map.build_w * st:
				if S.map.build_code(Vector2(x, y)) == 0:
					out.append(Vector2i(floori(x / st), floori(y / st)))
				x += 20.0
			y += 20.0
		return out
	if has_pads():
		for i in S.map.spots.size():
			out.append(Vector2i(i, MapInfo.SPOT_ROW))
		return out
	for cell in S.map.path_cells:
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 1), Vector2i(-1, -1)]:
			var c: Vector2i = cell + d
			if not out.has(c):
				out.append(c)
	return out


## The pad under (x, y), or the pad of a tower whose body is there; (-1, SPOT_ROW) when there's none.
func pad_at(x: float, y: float) -> Vector2i:
	var best := -1
	var bd := INF
	for i in S.map.pad_centres.size():
		var pc: Vector2 = S.map.pad_centres[i]
		var dx := absf(x - pc.x)
		var dy := y - pc.y
		var on_pad := dx / 32.0 + absf(dy) / 25.0 <= 1.0
		var on_tower := dx <= 22 and dy <= 0 and dy >= -80 and tower_at(i, MapInfo.SPOT_ROW) != null
		if on_pad or on_tower:
			var dd := dx + absf(dy) * (1.0 if on_pad else 2.0)
			if dd < bd:
				bd = dd
				best = i
	return Vector2i(best, MapInfo.SPOT_ROW)


## The tower whose body is at (x, y) on a free-build map (towers stand up the screen from their foot).
func tower_body_at(x: float, y: float) -> Tower:
	var best: Tower = null
	var bd := INF
	for t: Tower in S.towers:
		var dx := absf(x - t.x)
		var dy := y - t.y
		if dx <= 22 and dy <= 14 and dy >= -80:
			var dd := dx + absf(dy - 4) * 0.5
			if dd < bd:
				bd = dd
				best = t
	return best


func build_problem(c: int, r: int, type: String) -> String:
	if has_debuff("lockdown"):
		return "Lockdown: no building until the wave ends."
	var k := Vector2i(c, r)
	if free_build():
		var p := cell_pos(c, r)
		match S.map.build_code(p):
			1:
				return "Too close to the road."
			2:
				return "Something is in the way."
			3:
				return "That's the edge of the map. Build inside it."
		for t: Tower in S.towers:
			if Vector2(t.x, t.y).distance_to(p) < TOWER_GAP:
				return "Too close to another tower."
	elif has_pads():
		if r != MapInfo.SPOT_ROW or c < 0 or c >= S.map.spots.size():
			return "Build towers on the glowing pads."
	elif c < 0 or r < 0 or c >= COLS or r >= ROWS:
		return "Out of bounds."
	if S.map.path_cells.has(k):
		return "You can’t build on the path."
	if S.map.blocked.has(k):
		return "You can’t build on water." if S.map.water_cells.has(k) else "Something is in the way."
	if tower_at(c, r):
		return "That tile is taken."
	if S.hero.ko > 0:
		return "Your hero is knocked out."
	if S.gold < tower_cost(type):
		return "Not enough gold."
	if DB.towers[type].hero_buff and S.towers.any(func(t): return t.hero_buff):
		return "You can only have one Hero Shrine."
	return ""


func new_tower(type: String, c: int, r: int) -> Tower:
	var d: TowerData = DB.towers[type]
	var G: Dictionary = Save.meta.tower_global
	var main := 1 + 0.04 * rank(G, "main")
	var t := Tower.new()
	t.type = type
	t.c = c
	t.r = r
	var at := cell_pos(c, r)
	t.x = at.x
	t.y = at.y
	# the all-tower upgrades: main effect, range and attack speed (cheaper level-ups are in level_cost)
	t.dmg = d.dmg * (1.0 if type == "frost" else main)
	t.rate = d.rate / (1 + 0.02 * rank(G, "speed"))
	t.range = d.range * (1 + 0.02 * rank(G, "range"))
	t.support = d.support
	t.b_dmg = 0.15 * main if d.support and not d.hero_buff else 0.0
	t.hero_buff = d.hero_buff
	if d.hero_buff:
		t.hb_dmg = 0.1 * main
		t.hb_armor = 0.05
	t.splash = d.splash
	t.slow = minf(0.85, d.slow * (main if type == "frost" else 1.0))
	t.chain = d.chain
	t.ramp = 0.08 if d.beam else 0.0
	t.beam = d.beam
	t.ramp_max = 20.0 if d.beam else 5.0
	t.lob = d.lob
	t.disc_reach = d.range * 2.2
	t.color = d.color
	t.base_cost = d.cost
	return t


func place_tower(c: int, r: int, type: String) -> void:
	var cost := tower_cost(type)
	var t := new_tower(type, c, r)
	var h := S.hero
	quest_break("build")
	if cost > 0:
		quest_break("spend")
	S.gold -= cost
	t.spent = cost
	S.towers.append(t)
	S.built[type] = true
	S.bought[type] = S.bought.get(type, 0) + 1
	t.free_ups = (2 if S.specials.get("foundry", false) else 0) + (int(h.rapid) if h.rapid and hyp(h.x - t.x, h.y - t.y) <= h.aura_range else 0) + h.free_build
	if t.free_ups:
		ring(t.x, t.y, 30, 0xb07cff, 0.5, true)
	# one click, one tower: let go of the build pick so a second click can't place another by accident
	S.build = ""
	sfx("click")
	refresh("build_bar")
	refresh("inspector")


func sell_value(t: Tower) -> int:
	return int(floor(t.spent * R.sell_rate))


func sell(t: Tower) -> void:
	if t == null or not S.towers.has(t):
		return
	var v := sell_value(t)
	S.gold += v
	S.towers.erase(t)
	if S.sel == t:
		S.sel = null
	if S.drained == t:
		S.drained = null
	if S.lone_tower == t:
		S.lone_tower = null
	say("Sold %s for %d gold." % [tower_name(t), v])
	sfx("click")
	refresh("inspector")
	refresh("build_bar")


# ---------- levels and paths ----------
## A path option: { id, name, desc, tag, path (TowerPath) or fusion (FusionData), m }.
func tower_options(t: Tower) -> Array:
	var out := []
	if t.hybrid:
		var m := 1.5 if t.is_super else 1.0
		for f in t.fusions:
			out.append({ id = f.id, name = ("Ascended " if m > 1 else "") + f.name, fusion = f, path = null, m = m,
				desc = Fx.text(f.desc, { r = 1, m = m }) + " Grows with each point, plus +8% damage per point." })
	else:
		for p in tower_paths(t.type):
			out.append({ id = p.id, name = p.name, path = p, fusion = null, m = 1.0, desc = DB.tx("path:" + t.type + ":" + p.id, p.desc) })
	return out


func path_desc(o: Dictionary) -> String:
	if o.fusion and DB.is_simple() and DB.simple_texts.has("fusion:" + o.id):
		return DB.simple_texts["fusion:" + o.id] + " Also hits harder."
	return o.desc


func path_state(t: Tower, o: Dictionary) -> String:
	var n := t.ups_of(o.id)
	if n >= path_max():
		return "maxed"
	if not n and t.order.size() >= path_limit():
		return "locked"
	return "open"


func _rank_up(t: Tower, o: Dictionary, r: int) -> void:
	if o.fusion:
		Fx.run(o.fusion.effect, { t = t, m = o.m })
		t.dmg *= 1.08
	else:
		Fx.run(o.path.effect, { t = t, rank = r })


## The stat changes of one level-up (shared by the real level-up and the "current -> new" preview).
func apply_level(t: Tower, o: Dictionary) -> Dictionary:
	t.lvl += 1
	var lk := level_key(t)
	Fx.run(R.get("level_" + lk), { t = t })
	if not t.ups.has(o.id):
		t.order.append(o.id)
	var pts := t.ups_of(o.id) + 1
	t.ups[o.id] = pts
	var mx := path_max()
	var target := pts
	for r in range(int(t.rk.get(o.id, 0)) + 1, target + 1):
		_rank_up(t, o, r)
	t.rk[o.id] = target
	var mastered: bool = pts == mastery_at() and o.path != null and o.path.mastery_effect != ""
	if mastered:
		Fx.run(o.path.mastery_effect, { t = t })
	if t.lvl == R.max_level:
		Fx.run(R.get("ascend_" + lk), { t = t })
	return { pts = pts, max = mx, mastered = mastered }


## A tower's 5 paths. The Hero Shrine's depend on the hero: it uses the set made for this run's hero.
func tower_paths(type: String) -> Array:
	var d: TowerData = DB.towers[type]
	if d.hero_paths.size() and S and S.hero:
		var fallback = null
		for ps in d.hero_paths:
			if ps.hero == S.hero.cls:
				return ps.paths
			if ps.hero == "":
				fallback = ps
		if fallback:
			return fallback.paths
	return d.paths


func form_key(t: Tower) -> String:
	var paths: Array = tower_paths(t.type)
	var idx := []
	for id in t.order:
		for i in paths.size():
			if paths[i].id == id:
				idx.append(i)
	idx.sort()
	return "".join(idx.map(func(i): return str(i)))


## Form name once a tower has 3 paths. Falls back to adjective + noun + "of <title>" for a combination without a name.
func form_name(t: Tower) -> String:
	var d: TowerData = DB.towers[t.type]
	var named = d.form_names.get(form_key(t))
	if named:
		return named
	var paths := []
	for id in t.order:
		for p in tower_paths(t.type):
			if p.id == id:
				paths.append(p)
	paths.sort_custom(func(a, b):
		var ua := t.ups_of(a.id)
		var ub := t.ups_of(b.id)
		return ua > ub if ua != ub else t.order.find(a.id) < t.order.find(b.id))
	var s: String = paths[0].adjective + " " + (paths[1].noun if paths.size() > 1 else d.name)
	if paths.size() > 2:
		s += " of " + paths[2].title
	if paths.size() > 3:
		s += " and " + paths[3].title
	return s


func discover_form(t: Tower) -> void:
	if t.hero_buff:
		return # its paths change with the hero, so its forms stay out of the codex
	var id := t.type + ":" + form_key(t)
	if not Save.meta.forms.get(id, false):
		Save.meta.forms[id] = true
		Save.save_meta()
		ring(t.x, t.y, 70, 0xfff0a0, 0.9, true)


func level_tower(t: Tower, o: Dictionary) -> void:
	var lc := level_cost(t, o)
	if S.gold < lc or t.lvl >= R.max_level or path_state(t, o) != "open":
		return
	if has_debuff("lockdown"):
		say("Lockdown: no level-ups until the wave ends.")
		return
	quest_break("upgrade")
	if lc > 0:
		quest_break("spend")
	if t.free_ups > 0:
		t.free_ups -= 1
	elif S.free_levels > 0:
		S.free_levels -= 1
	S.gold -= lc
	t.spent += lc
	var res := apply_level(t, o)
	var old := tower_name(t)
	# Once a tower has 3 paths it takes the name of that combination (and renames if a 4th or 5th is added).
	if not t.hybrid and t.order.size() >= 3:
		t.name = form_name(t)
		discover_form(t)
	var msg := "%s reached level %d: %s %d/%d" % [tower_name(t), t.lvl, o.name, res.pts, res.max]
	if tower_name(t) != old:
		msg = old + " became the " + tower_name(t) + "!"
		ring(t.x, t.y, 50, t.color, 0.7, true)
		sfx("level")
	if res.mastered:
		msg += ", mastered: " + o.path.mastery_name
	if t.lvl == R.max_level:
		if not t.hybrid:
			t.name = form_name(t)
			discover_form(t)
		else:
			t.perfected = true
		msg = tower_name(t) + (" is perfected" if t.hybrid else " ascended") + " at level %d!" % R.max_level
		sfx("level")
	else:
		sfx("click")
	say(_dot(msg))
	refresh("inspector")
	refresh("build_bar")


## A copy of the tower with one more level in this path, for "current -> new" previews.
func preview_level(t: Tower, o: Dictionary) -> Dictionary:
	var c := t.duplicate_for_preview()
	var keep := S.free_levels
	var res := apply_level(c, o)
	S.free_levels = keep
	return { tower = c, mastered = res.mastered }


# ---------- merging ----------
## Why two towers can't merge, or "" if they can.
func merge_problem(a: Tower, b: Tower) -> String:
	if has_debuff("lockdown"):
		return "Lockdown: no merging until the wave ends."
	if a.hero_buff or b.hero_buff:
		return "The Hero Shrine can’t be merged."
	if a.is_super or b.is_super:
		return "Super towers are already fully merged."
	if a.lvl < R.max_level or b.lvl < R.max_level:
		return "Both towers need to be level %d." % R.max_level
	if a.hybrid != b.hybrid:
		return "Merge two basic towers into a hybrid, or two hybrids into a super tower."
	if not a.hybrid and a.type == b.type:
		return "Merge two different tower types."
	return ""


func fusion_by_id(id: String) -> FusionData:
	for f in DB.fusions:
		if f.id == id:
			return f
	return null


## The tags a tower brings into a merge: its element plus the paths it actually chose.
func tower_tags(t: Tower) -> Array:
	var out := []
	if t.hybrid:
		out += Array(t.tags)
		for id in t.order:
			var f := fusion_by_id(id)
			if f:
				out += Array(f.tags)
		return out
	var d: TowerData = DB.towers[t.type]
	out.append(d.element_tag)
	for id in t.order:
		for p in tower_paths(t.type):
			if p.id == id:
				for i in t.ups_of(id):
					out.append(p.tag)
	return out


static func hash_str(s: String) -> int:
	var h := 2166136261
	for ch in s.to_utf8_buffer():
		h = ((h ^ ch) * 16777619) & 0xffffffff
	return h


func pick_fusions(tags: Array, seed: String, exclude: Array) -> Array:
	var scored := []
	for f in DB.fusions:
		if exclude.has(f.id) or f.id in ["splinter", "avalanche"]: # Rimeshard's and Avalanche Mortar's own (added in try_merge)
			continue
		var s := 0
		for k in f.tags:
			s += tags.count(k)
		scored.append({ f = f, score = s * 1000 + hash_str(seed + f.id) % 1000 })
	scored.sort_custom(func(a, b): return a.score > b.score)
	return scored.slice(0, 5).map(func(x): return x.f)


func super_text(parents: Array) -> String:
	var parts := []
	for k in parents:
		var d: TowerData = DB.towers[k]
		parts.append("%s: %s." % [d.super_power_name, d.super_power_desc])
	return " ".join(parts)


func try_merge(a: Tower, b: Tower) -> void:
	S.merge_from = null
	var why := merge_problem(a, b)
	var cost := merge_cost(a)
	if why != "":
		say(why)
		refresh("inspector")
		return
	if S.gold < cost:
		say("Merging costs %d gold." % cost)
		refresh("inspector")
		return
	quest_break("upgrade")
	if cost > 0:
		quest_break("spend")
	S.gold -= cost
	var tags := tower_tags(a) + tower_tags(b)
	# A merged tower always shoots: it drops the beam, the lobbed shells and the Beacon's no-attack role, and keeps
	# what those gave it as traits (heat, splash, the buff). A Siege Mortar's reach is only partly kept.
	var m := Tower.new()
	m.c = b.c
	m.r = b.r
	m.x = b.x
	m.y = b.y
	m.spent = a.spent + b.spent + cost
	m.base_cost = a.base_cost + b.base_cost
	m.range = minf(maxf(a.range, b.range) * 1.1, minf(a.range, b.range) * 1.6)
	m.tags = PackedStringArray(tags)
	m.ramp_max = maxf(10.0 if a.beam or b.beam else 5.0, maxf(a.ramp_max if not a.beam else 0.0, b.ramp_max if not b.beam else 0.0))
	m.hybrid = true
	m.aim = b.aim if b.aim != "first" else a.aim
	m.dmg_total = a.dmg_total + b.dmg_total
	m.kills = a.kills + b.kills
	var key := ""
	var label: String
	if a.hybrid:
		var ps := {}
		for k in Array(a.parents) + Array(b.parents):
			ps[k] = true
		var parents := ps.keys()
		parents.sort()
		var info: RecipeData = DB.recipes.get("+".join(parents))
		var recipe: RecipeData = DB.recipes[a.type]
		label = info.name if info else "Prime " + recipe.name
		m.type = a.type
		m.is_super = true
		m.parents = PackedStringArray(parents)
		m.name = label
		m.color = info.color if info else recipe.color
		m.desc = (info.desc if info else "Two " + recipe.name + "s fused into one. " + recipe.desc) + " Its paths are ascended versions of fusion effects its hybrids never used. Every %ds it unleashes its next signature power. " % int(R.super_cooldown) + super_text(parents)
		m.fusions = pick_fusions(tags, "+".join(parents) + ",".join(a.order) + ",".join(b.order), a.order + b.order)
		m.dmg = maxf(a.dmg, b.dmg) * 2.5
		m.rate = minf(a.rate, b.rate) * 0.75
		m.sp_t = 1.5
	else:
		var pk := [a.type, b.type]
		pk.sort()
		key = "+".join(pk)
		var rec: RecipeData = DB.recipes[key]
		var fa := a.name.split(" ")[0] if a.name != "" else ""
		label = (fa + " " if fa != "" else "") + rec.name
		m.type = key
		m.parents = PackedStringArray([a.type, b.type])
		m.color = rec.color
		m.name = label
		m.desc = rec.desc + " Fused from %s and %s, so its paths come from what they used." % [tower_name(a), tower_name(b)]
		m.fusions = pick_fusions(tags, key + ",".join(a.order) + ",".join(b.order), [])
		if key == "arcane+frost":
			# Rimeshard always offers Splintering Volley (its own path: the volley grows)
			var sv := fusion_by_id("splinter")
			if sv and not m.fusions.has(sv):
				m.fusions = m.fusions.slice(0, 4) + [sv]
		if key == "frost+mortar":
			# Avalanche Mortar always offers Rolling Avalanche (its own path: the snow wave grows)
			var ra := fusion_by_id("avalanche")
			if ra and not m.fusions.has(ra):
				m.fusions = m.fusions.slice(0, 4) + [ra]
		m.dmg = maxf(a.dmg, b.dmg) * 1.5
		m.rate = minf(a.rate, b.rate)
	_store_parent_colors(m, a, b)
	m.up_start = hybrid_up_start(m.parents, m.is_super)
	for k in Tower.TRAITS:
		m.set(k, maxf(float(a.get(k)), float(b.get(k))))
	# "every Nth shot" counters: lower is better, and 0 means the parent doesn't have it
	for k in CADENCE_TRAITS:
		var va := float(a.get(k))
		var vb := float(b.get(k))
		m.set(k, minf(va, vb) if va > 0 and vb > 0 else maxf(va, vb))
	m.spread_slows = a.spread_slows or b.spread_slows
	m.chain_keep = a.chain_keep or b.chain_keep
	m.retain = a.retain or b.retain
	m.melt = a.melt or b.melt
	m.shackle = a.shackle or b.shackle
	m.after = a.after or b.after
	m.tide = a.tide or b.tide
	m.pact = a.pact or b.pact
	m.firestorm = a.firestorm or b.firestorm
	m.quake_stun = a.quake_stun or b.quake_stun
	m.press = maxf(a.press, b.press)
	m.press_cap = maxf(a.press_cap, b.press_cap)
	m.pin = maxf(a.pin, b.pin)
	m.guard = maxf(a.guard, b.guard)
	m.crush_exec = maxf(a.crush_exec, b.crush_exec)
	m.salvo = maxf(a.salvo, b.salvo)
	m.hex_nova = maxf(a.hex_nova, b.hex_nova)
	if m.parents.has("anvil"):
		m.crush = maxf(m.crush, 0.5)
	# Prism Lance keeps the laser's beam: a steady beam that heats up on one enemy, with arcane sparks off each tick
	# Ion Storm fires a shell straight up that falls on the target, and its blast forks lightning outward
	# Rime Cannon fires an ice-plasma ball that bursts and leaves a frozen patch of ice spikes
	# Rimeshard throws a volley of ice shards (3 to start) that stack rime, freeze at 5 and shatter
	if not m.is_super and m.type == "arcane+frost":
		m.rime = true
		m.multi = maxf(m.multi, 2.0)
	if not m.is_super and m.type == "frost+plasma":
		m.cryo = true
	if not m.is_super and m.type == "arcane+plasma":
		m.star = true
	if not m.is_super and m.type == "plasma+tesla":
		m.radial_chain = true
	# Thunder Battery charges longer and hits harder and wider (applied before the DPS cap; its DPS goes down a bit)
	if not m.is_super and m.type == "mortar+tesla":
		m.thunder = true
		m.rate *= THUNDER_RATE
		m.dmg *= THUNDER_DMG
		m.splash = maxf(m.splash, 40.0) * THUNDER_SPLASH
	# Avalanche Mortar charges longer and lands wider; it gives up some damage below for the slow and the snow wave
	if not m.is_super and m.type == "frost+mortar":
		m.ava = true
		m.rate *= AVA_RATE
		m.splash = maxf(m.splash, 60.0) * AVA_SPLASH
	# Glyph Mortar: a visible charge-up (slower shots), then a lobbed rune shell that blasts, leaves a rune and echoes
	if not m.is_super and m.type == "arcane+mortar":
		m.glyph = true
		m.rate *= GLYPH_RATE
		m.splash = maxf(m.splash, GLYPH_SPLASH)
	# Storm Saw: a long charge (the disc spins up, arcs crawl onto it), then a saw that ricochets from enemy to enemy
	if not m.is_super and m.type == "disc+tesla":
		m.stormsaw = true
		m.rate *= SAW_RATE
		m.dmg *= SAW_RATE # a slower, heavier shot: the same DPS (the cap below trims it to 1x)
	# Rime Ripper: a charge (frost crystals grow along the teeth), then a frozen saw thrown down a line and back along it
	if not m.is_super and m.type == "disc+frost":
		m.ripper = true
		var rk := RIPPER_CHARGE / maxf(0.01, m.rate)
		m.rate *= rk
		m.dmg *= rk # a slower, heavier shot: the same DPS (the cap below trims it to 1x)
		m.slow = maxf(m.slow, RIPPER_SLOW)
		m.slow_dur = maxf(m.slow_dur, RIPPER_SLOW_DUR)
	# Prism Cutter: a slow launch (a saw of laser light forms between the yoke's arms, grows and spins up), then a big light saw that
	# homes in on its target and keeps cutting it, harder and bigger with every consecutive cut
	if not m.is_super and m.type == "disc+laser":
		m.cutter = true
		var ck := CUTTER_RATE / maxf(0.01, m.rate)
		m.rate *= ck
		m.dmg *= ck # a slower, heavier launch: the same DPS (the cap below trims it to 1x)
	if not m.is_super and m.type == "arcane+laser":
		m.beam = true
		m.lance = true
		m.ramp = 0.08 # the laser's heat: +8% a tick on one enemy (Arcane's bolt heat doesn't carry onto a beam)
		m.ramp_max = 10.0
		m.spark_n = LANCE_SPARKS
		m.spark_r = LANCE_SPARK_R
		m.spark_pct = LANCE_SPARK_PCT
	# Fusion Torch: the same held beam, slower heavier ticks; the Plasma Cannon's splash becomes its pop radius
	if not m.is_super and m.type == "laser+plasma":
		m.beam = true
		m.lance = true
		m.torch = true
		m.ramp = TORCH_RAMP
		m.ramp_max = TORCH_HEAT
		m.spark_n = 0
		m.rate *= TORCH_RATE
		m.torch_r = clampf(m.splash * TORCH_POP_R, 36.0, 60.0)
		m.splash = 0.0
	# Cryo Lance: the laser's held beam as a freezing beam; chill (not heat) builds on one enemy
	if not m.is_super and m.type == "frost+laser":
		m.beam = true
		m.lance = true
		m.cryo_lance = true
		m.ramp = 0.0
		m.ramp_max = CRYO_CHILL
		m.spark_n = 0
		m.slow = 0.0 # its slow grows with the chill instead (cryo_lance_tick)
	# Arc Lance: the laser's held beam as a crackling electric beam locked on one enemy; the static meter is the laser's
	# heat stack, but it doesn't ramp the beam's damage (the discharges are its payoff)
	if not m.is_super and m.type == "laser+tesla":
		m.beam = true
		m.lance = true
		m.arc_lance = true
		m.ramp = 0.0
		m.ramp_max = ARC_STATIC
		m.spark_n = 0
	# Solar Battery: charges up, then a sun beam strikes a target area and slowly tracks; massive range
	if not m.is_super and m.type == "laser+mortar":
		m.solar = true
		m.range = SOLAR_RANGE
	# a hybrid fires normal shots, so the Razor Disc's cutting lives on as pierce
	# (more with Long Flight), Searing Path carries over as a damage-taken amp on hit, and Heavy Edge as a boss bonus
	if m.parents.has("disc"):
		m.pierce = maxf(m.pierce, 3)
		for dp: Tower in [a, b]:
			if dp.type != "disc":
				continue
			m.pierce = maxf(m.pierce, 3 + floorf((dp.disc_hits - 6) / 2))
			m.brittle = maxf(m.brittle, dp.disc_trail)
			m.boss_bonus = maxf(m.boss_bonus, dp.disc_boss_bonus + (0.5 if dp.disc_heavy else 0.0))
	# Fast + heavy parents would otherwise get the big hit at the fast rate: keep damage per second within 2.6x
	# the stronger parent's (6x for supers).
	var dps_cap := (6.0 if m.is_super else 2.6) * maxf(a.dmg / a.rate, b.dmg / b.rate)
	if m.dmg / m.rate > dps_cap:
		m.dmg = dps_cap * m.rate
	if m.ava:
		m.dmg *= AVA_TRADE
	if m.glyph:
		m.dmg *= GLYPH_TRADE
	if m.stormsaw:
		m.dmg *= SAW_TRADE
	if m.ripper:
		m.dmg *= RIPPER_TRADE
	if m.cutter:
		m.dmg *= CUTTER_TRADE
	if m.torch:
		m.dmg *= TORCH_TRADE
	if m.cryo_lance:
		m.dmg *= CRYO_TRADE
	if m.arc_lance:
		m.dmg *= ARC_TRADE
	if m.solar:
		m.dmg *= SOLAR_TRADE
	if not m.dmg:
		m.dmg = maxf(maxf(a.dmg, b.dmg), 10)
	if m.chain:
		m.chain += 1
	if m.glyph:
		# the shell's blast + echo + mark are the whole design: the parents' chain jumps, extra echoes, clusters and
		# inherited marks would stack on top and push it over the merge cap
		m.chain = 0.0
		m.echo = 0.0
		m.cluster = 0.0
		m.mark = 0.0
		# damage multipliers / extra hits the DPS cap never saw (a maxed parent can carry them): they would compound
		# on every blast and echo (the first test run measured 99x the cap: Burn stacks on ramped, tripled hits, then Hex pulses feeding on themselves)
		m.burn = 0.0
		m.ramp = 0.0
		m.orbital = 0.0
		m.surge = 0.0
		m.nova = 0.0
		m.storm = 0.0
		m.overload = 0.0
		m.pierce = 0.0
		m.hex = 0.0 # Arcane's Hex pulses the damage an enemy has taken onto its neighbours every second: that feeds on itself in a crowd
		m.hex_nova = 0.0
	if m.stormsaw:
		# the cut and the zap on each ricochet are the whole design: the parents' chain jumps, splash, burn, hex, extra
		# amps and bonus hits the DPS cap never counted would stack on every bounce (see GLYPH above for what that does)
		m.chain = 0.0
		m.chain_blast = 0.0
		m.splash = 0.0
		m.echo = 0.0
		m.cluster = 0.0
		m.mark = 0.0
		m.burn = 0.0
		m.ramp = 0.0
		m.orbital = 0.0
		m.surge = 0.0
		m.nova = 0.0
		m.storm = 0.0
		m.overload = 0.0
		m.pierce = 0.0
		m.hex = 0.0
		m.hex_nova = 0.0
		m.brittle = 0.0 # Searing Path's damage-taken amp
		m.static_amp = 0.0 # Static Charge's amp
		m.multi = 0.0 # one saw at a time
	if m.ripper:
		# the out-and-back cut (and its slow) is the whole design: the parents' chain jumps, splash, burn, hex, extra amps
		# and bonus-damage traits the DPS cap never counted would land twice on everything on the line
		m.chain = 0.0
		m.chain_blast = 0.0
		m.splash = 0.0
		m.echo = 0.0
		m.cluster = 0.0
		m.mark = 0.0
		m.burn = 0.0
		m.ramp = 0.0
		m.orbital = 0.0
		m.surge = 0.0
		m.nova = 0.0
		m.storm = 0.0
		m.overload = 0.0
		m.pierce = 0.0
		m.hex = 0.0
		m.hex_nova = 0.0
		m.brittle = 0.0 # Searing Path's damage-taken amp
		m.static_amp = 0.0
		m.multi = 0.0 # one saw at a time
		m.shatter = 0.0 # Frost's Shatter: bonus damage on frozen enemies (the outward cut can freeze, the return would cash it)
	if m.cutter:
		# the homing saw's cuts and their ramp are the whole design: the Prism Laser's heat ramp is replaced by the saw's own
		# (CUTTER_RAMP_MAX); the parents' chain jumps, splash, burn, hex, extra amps, every-Nth-shot bonuses, the laser's
		# prism splits / phase lock and the disc's pierce the DPS cap never counted would land on every cut
		m.chain = 0.0
		m.chain_blast = 0.0
		m.splash = 0.0
		m.echo = 0.0
		m.cluster = 0.0
		m.mark = 0.0
		m.burn = 0.0
		m.ramp = 0.0
		m.ramp_max = 0.0
		m.heat_gain = 0.0
		m.phase_lock = 0.0
		m.melt = false
		m.retain = false
		m.prism = 0.0
		m.spark_n = 0
		m.orbital = 0.0
		m.surge = 0.0
		m.nova = 0.0
		m.storm = 0.0
		m.overload = 0.0
		m.pierce = 0.0
		m.hex = 0.0
		m.hex_nova = 0.0
		m.brittle = 0.0 # Searing Path's damage-taken amp
		m.static_amp = 0.0
		m.multi = 0.0 # one target per launch; the saw limit (cutter_max) is the volley
		m.beam = false
		m.lance = false
		m.crush = 0.0
		m.execute = 0.0
		m.frostfire = 0.0 # Frostfire: burns on slowed enemies (every return cut lands on a slowed enemy)
		m.shred = 0.0 # armor shred: a damage amp the cap never saw
		m.sunder = 0.0
		m.death_blast = 0.0
	if m.cryo_lance:
		# The Cryo Lance's beam holds one enemy (its own jump comes at full chill), and the parent's chain is a beam that
		# jumps to more enemies: drop it, and the parent's splash, so its damage stays a support tower's against the cap.
		m.chain = 0.0
		m.splash = 0.0
	if m.arc_lance:
		# The Arc Lance's beam holds one enemy; the parents' chain (Tesla's jumps, the laser's Chain Laser) would jump the
		# beam every tick and stack on top of the discharge. It becomes extra branches of the discharge instead (capped),
		# and the parents' splash is dropped.
		m.arc_extra = clampi(int(round(m.chain)) - 1, 0, ARC_BRANCH_MAX - ARC_BRANCHES)
		m.chain = 0.0
		m.splash = 0.0
		m.static_amp = 0.0 # Tesla's Static Charge amp on top of the discharges pushed the run over the cap
	if m.solar:
		# the strike already hits every enemy in its zone each tick: the parents' splash / chain would stack on top
		m.splash = 0.0
		m.chain = 0.0
	if m.is_super:
		m.multi += 2
		do_shake(0.03, 600)
		for i in 4:
			ring(b.x, b.y, 50 + 40 * i, Color.WHITE if i % 2 else m.color, 0.6 + 0.2 * i, true)
		fx_add({ k = "pillar", x = b.x, y = b.y, w = 20.0, color = m.color, t = 1.2 })
	var bi := S.towers.find(b)
	S.towers[bi] = m
	S.towers.erase(a)
	if S.drained == a or S.drained == b:
		S.drained = null
	if S.lone_tower == a or S.lone_tower == b:
		S.lone_tower = m
	if S.mode.get("off") == a or S.mode.get("off") == b:
		S.mode.off = m
	ring(b.x, b.y, 60 if m.is_super else 40, m.color, 0.6, true)
	if key != "":
		var is_new: bool = not Save.codex.get(key, false)
		Save.codex[key] = true
		Save.save_codex()
		say(("New recipe: " if is_new else "Merged into ") + label + "!")
		if rec_has_boon(key) and not S.boons.get(key, false) and randf() < 0.35:
			S.pending_boon = key
	else:
		say("Super merge: " + label + "!")
	sfx("level")
	S.sel = m
	refresh("inspector")
	refresh("codex")
	refresh("build_bar")


func rec_has_boon(key: String) -> bool:
	return DB.recipes.has(key) and DB.recipes[key].boon_effect != ""


## The accent colours a merge model paints with. A hybrid stores its two base towers in recipe-key order
## (mask A is the earlier id). A super stores the two hybrids (the one the merge started from, then the other)
## and keeps that first hybrid's colours for when it reuses the hybrid's model.
func _store_parent_colors(m: Tower, a: Tower, b: Tower) -> void:
	if a.hybrid:
		m.parent_colors = [PathColors.for_tower(a), PathColors.for_tower(b)]
		m.model_colors = a.parent_colors.duplicate(true)
	else:
		var keys := [a.type, b.type]
		keys.sort()
		var pair := []
		for k in keys:
			pair.append(PathColors.for_tower(a if a.type == k else b))
		m.parent_colors = pair
		m.model_colors = pair


# ---------- the end of a run ----------
func hero_run_stat() -> int:
	var c := hero_cat()
	return int(round(S.blocked if c == "defensive" else S.assists if c == "support" else S.kills.hero))


func end_run(won: bool, quit := false) -> void:
	S.over = true
	refresh("mode")
	if S.test: # nothing from the Test Room is saved
		return
	close_wave_log(won)
	var M := Save.meta
	var sc: MapScene = S.map.scene
	var cleared: int = max_wave if won else (S.wave - 1 if S.wave_active else S.wave)
	var shards := int(round((cleared * R.shards_per_wave + S.boss_kills * R.shards_per_boss + (R.shards_for_win if won else 0)) * sc.shard_mult))
	M.shards += shards
	M.cores = int(M.get("cores", 0)) + S.cores
	var cls := S.hero.cls
	M.played[cls] = int(M.played.get(cls, 0)) + 1
	M.wiz_pushes = int(M.get("wiz_pushes", 0)) + S.wiz_pushes
	S.wiz_pushes = 0
	# kills and wins feed mastery: report what moved
	var el_was := []
	for el in S.el_mana:
		el_was.append([el, Progress.el_mastery(el).lvl])
	for el in S.el_mana:
		M.el_stat[el] = float(M.el_stat.get(el, 0)) + S.el_mana[el] / 10.0
	var was := []
	if not S.hero.data.spells:
		was.append(["heroes", cls, Progress.mastery_of("heroes", cls).lvl])
	for k in DB.tower_order:
		if S.kills.towers.get(k, 0) or S.built.get(k, false):
			was.append(["towers", k, Progress.mastery_of("towers", k).lvl])
	M.hero_stat[cls] = Progress.hero_stat(cls) + hero_run_stat()
	M.kills.heroes[cls] = int(M.kills.heroes.get(cls, 0)) + S.kills.hero
	for k in S.kills.towers:
		M.kills.towers[k] = int(M.kills.towers.get(k, 0)) + S.kills.towers[k]
	M.takedowns.heroes[cls] = int(M.takedowns.heroes.get(cls, 0)) + S.takedowns.hero
	for k in S.takedowns.towers:
		M.takedowns.towers[k] = int(M.takedowns.towers.get(k, 0)) + S.takedowns.towers[k]
	if won:
		if not (M.wins.heroes.get(cls) is Dictionary):
			M.wins.heroes[cls] = {}
		M.wins.heroes[cls][S.map_id] = true
		for k in S.built:
			if not (M.wins.towers.get(k) is Dictionary):
				M.wins.towers[k] = {}
			M.wins.towers[k][S.map_id] = true
	var mastery := []
	for w in was:
		var now: int = Progress.mastery_of(w[0], w[1]).lvl
		if now > w[2]:
			var opened: Array = Progress.hero_perks(w[1], now).filter(func(p): return p.at > w[2] and p.open).map(func(p): return p.perk.name) if w[0] == "heroes" else []
			mastery.append({ name = DB.heroes[w[1]].name if w[0] == "heroes" else DB.towers[w[1]].name, a = w[2], b = now, color = null, perks = ", ".join(opened) })
	for w in el_was:
		var now: int = Progress.el_mastery(w[0]).lvl
		if now > w[1]:
			mastery.append({ name = DB.elements[w[0]].name, a = w[1], b = now, color = DB.elements[w[0]].color,
				triple = w[1] < R.triple_at and now >= R.triple_at })
	var best = M.best.get(S.map_id)
	var locked_songs := Sound.songs.filter(func(x): return not Sound.song_open(x))
	var locked_maps := Array(DB.map_order).filter(func(k): return not Save.map_unlocked(k))
	if best == null or cleared > best.wave or (won and not best.won):
		M.best[S.map_id] = { wave = cleared, won = won or (best != null and best.won) }
	var new_songs := locked_songs.filter(func(x): return Sound.song_open(x))
	var new_maps := locked_maps.filter(func(k): return Save.map_unlocked(k))
	if new_songs.size() and Save.settings.get("playlist") is Array:
		for x in new_songs:
			Save.settings.playlist.append(x.id)
		Save.save_settings()
	var top: Tower = null
	for t in S.towers:
		if top == null or t.dmg_total > top.dmg_total:
			top = t
	M.runs.append({ date = Time.get_datetime_string_from_system(true), map = S.map_id, hero = cls, wave = S.wave, won = won, shards = shards, cores = S.cores,
		lives_lost = S.start_lives - S.lives, hero_lvl = S.hero.lvl, top = tower_name(top) + " L" + str(top.lvl) if top else "",
		upgrades = S.picks.map(func(o): return ("Demonic " if o.demonic else "") + o.rarity.name + " " + o.perk.name), heroics = S.heroics.duplicate(),
		relics = S.relics.map(func(r): return r.name), boons = S.boons.keys().map(func(k): return DB.recipes[k].boon_name), waves = S.log,
		ability = "Spellcraft" if S.hero.data.spells else S.hero.ab.name, kills_hero = S.kills.hero, kills_towers = _sum(S.kills.towers.values()),
		takedowns = S.takedowns.hero, blocked = int(round(S.blocked)), run_seconds = int(round(S.time)),
		towers = S.towers.map(func(t): return { name = tower_name(t) + " L" + str(t.lvl), dmg = int(round(t.dmg_total)), kills = t.kills }) })
	M.runs = M.runs.slice(-25)
	Save.save_meta()
	modal.emit("end", { won = won, quit = quit, shards = shards, cores = S.cores, mastery = mastery, new_songs = new_songs, new_maps = new_maps, cleared = cleared })


func _sum(xs: Array) -> float:
	var n := 0.0
	for x in xs:
		n += float(x)
	return n


# ---------- player actions (mouse and keys) ----------
func cell_at(x: float, y: float) -> Vector2i:
	if free_build(): # the tower under the pointer, else the spot a new tower would stand on
		if S.build != "": # placing: the open spot under the pointer wins over the tall body of a tower in front of it,
			# so a spot boxed in by towers below and beside it (their bodies cover it on screen) can still be built on
			var spot := snap_cell(x, y - FOOT_DY)
			if tower_at(spot.x, spot.y) == null and S.map.build_code(cell_pos(spot.x, spot.y)) == 0:
				return spot
		var t := tower_body_at(x, y)
		if t:
			return Vector2i(t.c, t.r)
		return snap_cell(x, y - FOOT_DY) # the pointer marks the new tower's foot, snapped to the build grid
	if has_pads():
		return pad_at(x, y)
	return Vector2i(floori(x / C), floori(y / C))


func cancel_placing() -> bool:
	if S.pierce_aiming:
		S.pierce_aiming = false
		S.pierce_click = false
		say("%s put away." % S.hero.ab.name)
		refresh("build_bar")
		return true
	if S.strike_ready:
		S.strike_ready = false
		say("Orbital Strike put away.")
		refresh("build_bar")
		return true
	if S.build == "" and S.merge_from == null and S.pending_build == null:
		return false
	S.build = ""
	S.merge_from = null
	S.pending_build = null
	say("Cancelled.")
	refresh("build_bar")
	refresh("inspector")
	return true


## Hold position (H): tanks and the Sniper can lock themselves in place so a stray click never moves them.
## Tanks also snap to the middle of the nearest path tile, so they block cleanly.
func can_hold() -> bool:
	return S.hero.data.category == "defensive" or S.hero.cls == "sniper"


## The centre of the path tile nearest (x, y), or null when no path tile is within reach.
func path_tile_near(x: float, y: float, reach: float):
	if S.map.free_path:
		var sp := S.map.near_spot(Vector2(x, y))
		return pos_at(sp.d, sp.lane) if sp.dist < reach else null
	var best = null
	var bd := reach
	for cell in S.map.path_cells:
		var p := Vector2(cell.x * C + C / 2, cell.y * C + C / 2)
		var dd := hyp(p.x - x, p.y - y)
		if dd < bd:
			bd = dd
			best = p
	return best


func toggle_hold() -> void:
	var h := S.hero
	if S.over or not can_hold():
		return
	h.hold = not h.hold
	h.tx = null
	S.pending_build = null
	held.clear()
	if h.hold and h.data.category == "defensive" and h.ko <= 0:
		var spot = path_tile_near(h.x, h.y, 90)
		if spot != null:
			h.x = spot.x
			h.y = spot.y
			ring(h.x, h.y, 22, 0x5fe39a, 0.35)
	say("Holding position: your hero won’t move until you press H again." if h.hold else "Your hero can move again.")
	refresh("build_bar")
	refresh("hero")


## Aim point (F): Piercing Shot always fires toward it. Press F near it again to clear it.
func toggle_aim() -> void:
	var h := S.hero
	if S.over or h.cls != "sniper":
		return
	if pierce_cursor():
		say("Piercing Shot follows your cursor. Switch to aim points in Settings.")
		return
	var p = S.pointer
	if S.aim != null and (p == null or (p as Vector2).distance_to(S.aim) < 30):
		S.aim = null
		say("Aim point cleared: Piercing Shot aims at the lead enemy.")
	elif p != null:
		S.aim = p
		say("Aim point set: Piercing Shot fires toward it. Press F on it to clear.")
	else:
		say("Point at the board, then press F to set an aim point.")
		return
	refresh("build_bar")


func move_hero(x: float, y: float) -> void:
	if S.hero.ko > 0:
		return
	if S.hero.hold:
		say("Holding position. Press H to move again.")
		return
	S.pending_build = null
	S.pending_cast = null
	S.hero.tx = clampf(x, 10, W - 10)
	S.hero.ty = clampf(y, 10, H - 10)


func handle_right(x: float, y: float) -> void:
	if S.paused or S.over:
		return
	if cancel_placing():
		return
	move_hero(x, y)


func handle_click(x: float, y: float, touch := false) -> void:
	var cell := cell_at(x, y)
	if S.over or (S.paused and not S.user_pause):
		return
	var t: Tower = tower_at(cell.x, cell.y) if S.build != "" else pick_tower(cell.x, cell.y)
	if S.merge_from != null:
		if t and t != S.merge_from:
			try_merge(S.merge_from, t)
		else:
			S.merge_from = null
			say("Merge cancelled.")
			refresh("inspector")
		return
	if S.strike_ready and S.build == "" and not S.user_pause:
		S.pointer = Vector2(x, y)
		use_ability()
		return
	if S.pierce_aiming and S.pierce_click and S.build == "":
		pierce_aim_fire(Vector2(x, y))
		return
	# the Wizard casts its readied runes at the cursor
	if S.hero.cls == "wizard" and S.runes.size() and S.build == "" and not S.user_pause:
		cast_runes(x, y)
		return
	if t:
		S.sel = t
		S.hero_sel = false
		S.sel_enemy = null
		S.build = ""
		S.pending_build = null
		refresh("build_bar")
		refresh("inspector")
		return
	# clicking the hero selects it, which shows its attack range; clicking anywhere else lets go
	var on_hero := S.build == "" and hero_hit(x, y)
	S.hero_sel = on_hero and not S.hero_sel
	if on_hero:
		S.sel_enemy = null
		if S.sel != null:
			S.sel = null
			refresh("inspector")
		return
	# clicking an enemy shows what it is in the side panel
	var foe: Enemy = enemy_hit(x, y) if S.build == "" else null
	S.sel_enemy = foe
	if foe:
		if S.sel != null:
			S.sel = null
			refresh("inspector")
		return
	if S.build != "":
		var why := build_problem(cell.x, cell.y, S.build)
		if why != "":
			say(why)
			return
		if in_build_range(cell.x, cell.y):
			place_tower(cell.x, cell.y, S.build)
			return
		if S.user_pause:
			say("Out of build range, and your hero can't walk there while paused.")
			return
		var h := S.hero
		var cx := cell_pos(cell.x, cell.y).x
		var cy := cell_pos(cell.x, cell.y).y
		var d := maxf(0.01, hyp(h.x - cx, h.y - cy))
		var stop := h.build_range * 0.8
		if h.hold:
			say("Out of build range, and your hero is holding position (H).")
			return
		h.tx = cx + (h.x - cx) / d * stop
		h.ty = cy + (h.y - cy) / d * stop
		S.pending_build = { c = cell.x, r = cell.y, type = S.build }
		S.build = "" # the hero walks over to build this one; a second click shouldn't queue another
		refresh("build_bar")
		refresh("inspector")
		return
	if S.sel != null:
		S.sel = null
		refresh("inspector")
	if (touch or S.hero.cls == "wizard") and not S.user_pause:
		move_hero(x, y)


## The hero stands upright, so its body reaches up the screen from the spot it stands on.
func hero_hit(x: float, y: float) -> bool:
	var h := S.hero
	return h.ko <= 0 and absf(x - h.x) <= 20 and h.y - y >= -14 and h.y - y <= 55


## The live enemy under (x, y), nearest first. Bodies float a little above the path, like on the board.
func enemy_hit(x: float, y: float) -> Enemy:
	var best: Enemy = null
	var bd := INF
	for e: Enemy in S.enemies:
		if e.dead or e.fake:
			continue
		var dd := hyp(x - e.x, y - (e.y - (e.r * 0.9 - 4)))
		if dd <= e.r + 8 and dd < bd:
			bd = dd
			best = e
	return best


func select_build(k: String) -> void:
	if S.over or (S.paused and not S.user_pause):
		return
	if S.build == k:
		S.build = ""
	elif S.gold >= tower_cost(k):
		S.build = k
		S.sel = null
		S.hero_sel = false
		S.sel_enemy = null
		S.merge_from = null
	refresh("build_bar")
	refresh("inspector")


func toggle_pause() -> void:
	if S == null or S.hero == null or S.over:
		return
	S.user_pause = not S.user_pause
	S.paused = S.user_pause
	# towers can still be built, levelled, merged and sold while paused; the hero just can't walk off to build
	S.pending_build = null
	refresh("build_bar")


func sell_selected() -> void:
	if S.sel == null:
		return
	sell(S.sel)


## Escape inside a run: unpause, drop readied runes, then clear the build or selection. Returns false when there was nothing to back out of.
func esc_step() -> bool:
	if S.pierce_aiming:
		cancel_placing()
	elif S.user_pause:
		toggle_pause()
	elif S.runes.size():
		S.runes = []
		refresh("runes")
	elif S.build != "" or S.merge_from != null or S.sel != null or S.pending_build != null or S.hero_sel or S.sel_enemy != null:
		S.hero_sel = false
		S.sel_enemy = null
		S.build = ""
		S.merge_from = null
		S.sel = null
		S.pending_build = null
		refresh("build_bar")
		refresh("inspector")
	else:
		return false
	return true
