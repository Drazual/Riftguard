## Everything about the run in progress. Upgrades in the data files can change the public numbers here
## (for example `run.mod_tower_dmg += 0.15` or `run.lives += 6`).
class_name Run
extends RefCounted

var map: MapInfo
var map_id := ""
## The Test Room: endless gold and base HP, every tower, no waves (enemies come from its spawn panel), nothing saved.
var test := false
var test_els: Array = [] # the Wizard's elements in the Test Room (any element, unlocked or not)
var gold := 150.0
var tower_bonus := 0.0 # extra damage for every tower, won from Challenge waves
var lives := 20
var start_lives := 20
var boss_kills := 0
var log: Array = []
var ws = null # this wave's log entry (Dictionary)
var drained = null # Tower
var holes: Array = [] # Event Horizon black holes: { x, y, t, tick }
var avalanches: Array = [] # Avalanche Mortar snow waves: { t, d0, lane, front, end, spd, push, all, hit }
var lone_tower = null # Tower: Lone Tower's pick, the only tower that deals damage this wave
var top_tower = null # Tower: last wave's top damage dealer (Burnout shuts it down)
var recent_mods: Array = [] # the modifiers the last few wave choices offered, so they rarely repeat
## Flag bearers: this wave's flag bearer still to come (spawns until it appears), the quest it dropped (on the ground
## until the hero picks it up: { x, y }), and the quest taken on ({ id, name, rule, need, done, from, reward, penalty }).
var flag_in := -1
var quest_drop = null
var quest = null
var quest_offer = null
var boons := {}
var pending_boon := ""
var ion_t := 6.0
var shrine := {} # Hero Shrine buffs to the hero, summed (see Game.sb)
var shrine_t := 4.0
var strike_ready := false # Orbital Strike: readied, fires on the next press
var pierce_aiming := false # Piercing Shot: being aimed (Q held, or its button clicked); the board shows its exact path
var pierce_click := false # aimed from the button: the next click on the map fires it (Q held fires on release instead)
var pierce_at = null # Vector2 or null: where the shot being fired was aimed, over the aim point and the lead enemy
var wiz_pushes := 0 # enemies the Wizard pushed back this run (toward the secret unlock)
var pending_secret := ""
var boss_proof := false # Heart of the Rift: bosses can't stun or curse towers
var wave := 0
var wave_active := false
var spawn_q: Array = []
var lane_next := 0 # the lane the next new enemy takes, on maps with more than one entry
var spawn_t := 0.0
var interval := 0.9
var last_spawn_t := 0.0 # when this wave's last enemy came in
var fury := false # the wave ran too long: the enemies left can't be held up any more
var enemies: Array = [] # Enemy
var towers: Array = [] # Tower
var fx: Array = [] # Dictionary
var sel = null # Tower
## The enemy clicked on, shown in the side panel until it dies or something else is picked.
var sel_enemy = null # Enemy
## The hero is selected (clicked): shows its attack range.
var hero_sel := false
var build := ""
var merge_from = null
var pending_build = null # {c, r, type}
var pending_cast = null # {runes, x, y}: the Wizard walks into range of a spell cast out of reach, then casts it
var paused := true
var user_pause := false
var over := false
var speed := 1
var pending_levels := 0
var reward_picks := 0 # how many of pending_levels are free picks from a Challenge, Legendary or Secret wave reward
var pending_heroic := 0
var hover = null # Vector2i
var rerolls := 2
var time := 0.0
var mode := { kind = "normal", name = "Normal" }
var relics: Array = [] # UpgradeData
var picks: Array = [] # offers
var heroics := {}
var overclock_t := 0.0
var overclock_at := Vector2.ZERO
var stasis_t := 0.0
var stasis_at := Vector2.ZERO
var time_stop_t := 25.0
var echoes: Array = []
var zones: Array = []
var walls: Array = []
var art: Array = []
var runes: Array = []
var rune_keys := {}
var delayed: Array = []
var shells: Array = []
## Razor Disc projectiles in flight.
var discs: Array = []
var proj: Array = []
var beams: Array = []
var kills := { hero = 0, towers = {} }
var takedowns := { hero = 0, towers = {} }
var built := {}
var bought := {}
var blocked := 0.0
var assists := 0
var cores := 0
var specials := {}
var second_chance := false
var boss_warned := false
var pointer = null # Vector2 or null
var aim = null # Vector2 or null
var coins: Array = []
var loadout: Array = []
var sig := {}
var path_bonus := 0
var free_levels := 0
var need_shop := false
var need_choice := false
var shops := 0
var req_failed := false
var req_limit := 0.0
var lose_reason := ""
var one_shot_ready := false
var tide := false
var drone_cd := 0.0
var el_cd := {}
var el_mana := {}
var triples: PackedStringArray = []
var hero: Hero
# run-wide modifiers
var mod_tower_dmg := 1.0
var mod_slow := 0.0
var mod_gold := 1.0
var mod_tower_rate := 1.0
var mod_enemy_hp := 1.0
var mod_enemy_speed := 1.0
var mod_phoenix := false
var mod_all_slow := 0.0
var mod_all_burn := 0.0
var mod_boss_dmg := 0.0


## Rift Crown: every tower you own gains 2 free levels of damage.
func crown() -> void:
	for t in towers:
		t.dmg *= 1.6


## Hero mastery unlocks: start the run owning a heroic power at rank r (or keep a higher rank already owned).
func grant_heroic(id: String, r := 1) -> void:
	heroics[id] = maxi(r, int(heroics.get(id, 0)))


## A copy for "current -> new" previews of upgrades.
func copy_mods() -> Dictionary:
	var out := {}
	for k in ["gold", "lives", "path_bonus", "free_levels", "pending_levels", "mod_tower_dmg", "mod_slow", "mod_gold", "mod_tower_rate", "mod_enemy_hp",
			"mod_enemy_speed", "mod_phoenix", "mod_all_slow", "mod_all_burn", "mod_boss_dmg"]:
		out[k] = get(k)
	return out


func restore_mods(d: Dictionary) -> void:
	for k in d:
		set(k, d[k])
