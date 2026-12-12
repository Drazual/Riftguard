## A tower on the board. Path, mastery and fusion effects in the data files change these numbers
## (for example `t.dmg *= 1.2` or `t.chain += 1`).
class_name Tower
extends RefCounted

## Numbers merges keep the stronger value of (the original game's TRAITS list).
const TRAITS := ["splash", "slow", "slow_dur", "chain", "chain_mul", "chain_reach", "multi", "ramp", "surge", "burn", "brittle", "mark", "cluster", "orbital",
	"freeze", "zero", "stun", "prism", "execute", "nova", "echo", "death_blast", "gravity", "time_lock", "shatter", "frostfire", "storm", "chain_blast", "overload",
	"pierce", "sunder", "shred", "mark_spread", "static_amp", "conduct_bonus", "heat_gain", "retain_pct", "phase_lock", "cluster_pct", "boss_bonus", "loot", "leech", "tempo", "hex", "hex_nova", "hypo", "cold_snap", "crush", "b_dmg", "b_rate", "b_range", "b_sunder", "b_gold", "b_overdrive", "b_tempo",
	"b_light", "b_break", "b_rush"]

var type := ""
var c := 0
var r := 0
var x := 0.0
var y := 0.0
var lvl := 1
var dmg := 0.0
var rate := 1.0
var range := 100.0
var support := false
var color := Color.WHITE
var name := ""
var desc := ""
var hybrid := false
var is_super := false
var perfected := false
var parents: PackedStringArray = []
## Path colours of the two towers this one was merged from, stored at merge time.
## Each entry is the 3 colours from PathColors.for_tower of that parent.
## On a hybrid they follow the sorted recipe key (mask A, then mask B). On a super they are the two hybrids,
## the one the merge started from first.
var parent_colors: Array = []
## Colours to put on a reused hybrid model (the first hybrid's parent_colors). Empty on a base tower.
var model_colors: Array = []
var tags: PackedStringArray = []
var fusions: Array = [] # FusionData
var up_start := 0
## Which enemy in range it shoots: "first" (farthest along the path), "strong" (most HP), "close" (nearest the tower) or "last" (nearest the entrance).
var aim := "first"

# Beacon buffs this tower gives (and Rift Beacon path bonuses).
var b_dmg := 0.0
var b_rate := 0.0
var b_range := 0.0
var b_sunder := 0.0
var b_gold := 0.0
var b_overdrive := 0.0
var b_tempo := 0.0
var b_light := 0.0
var b_break := 0.0
var b_rush := 0.0
# Grave Anvil
var press := 0.25
var press_cap := 1.5
var pin := 0.0
var shackle := false
var after := false
var tide := false
var guard := 0.0
var pact := false
var crush_exec := 0.0
var crush := 0.0
# attack traits
var splash := 0.0
var slow := 0.0
var slow_dur := 1.6
var chain := 0.0
var chain_mul := 0.7
var chain_reach := 95.0
var chain_keep := false
var multi := 0.0
var ramp := 0.0
var ramp_max := 5.0
var surge := 0.0
var burn := 0.0
var brittle := 0.0
var mark := 0.0
var cluster := 0.0
var orbital := 0.0
var freeze := 0.0
var zero := 0.0
var stun := 0.0
var prism := 0.0
var execute := 0.0
var nova := 0.0
var echo := 0.0
var death_blast := 0.0
var gravity := 0.0
var time_lock := 0.0
var shatter := 0.0
var frostfire := 0.0
var storm := 0.0
var chain_blast := 0.0
var overload := 0.0
var pierce := 0.0
## Share of enemy armor this tower's hits ignore.
var sunder := 0.0
## Armor its hits cut off (Frost Brittle), for slow_dur seconds.
var shred := 0.0
## Arcane Mark: the mark also lands on enemies within this of the target.
var mark_spread := 0.0
## Tesla Static Charge: every enemy the lightning hits takes +static_amp damage for 2s.
var static_amp := 0.0
## Tesla Conductive: extra jump damage when the jumps already lose nothing (keep).
var conduct_bonus := 0.0
## Prism Laser Heat Sink: extra heat per tick, and the share of heat kept on a retarget (with retain).
var heat_gain := 0.0
var retain_pct := 0.5
## Prism Laser Phase Lock: hits at full heat make the target take +phase_lock damage from towers for 1s.
var phase_lock := 0.0
## Share of the shot each cluster bomblet deals.
var cluster_pct := 0.5
## Extra damage to bosses (a Disc parent's Heavy Edge, carried into merges).
var boss_bonus := 0.0
## Frost Lingering Cold: shoots enemies that aren't slowed yet first.
var spread_slows := false
var loot := 0.0
var leech := 0.0
var tempo := 0.0
var tempo_stacks := 0.0
var hex := 0.0
var hex_nova := 0.0
var hypo := 0.0
var cold_snap := 0.0
var beam := false
## Prism Lance (arcane+laser): a held beam that charges first, then ticks every rate, heating up on one target.
var lance := false
var rime := false # Rimeshard: shard volleys that stack rime, freeze at 5 and shatter
var cryo := false # Rime Cannon: an ice-plasma ball that bursts and leaves a frozen patch
var radial_chain := false # Ion Storm: its blast throws lightning outward to the nearest enemies it missed
var star := false # Starbolt: fast star bolts that burst on impact; every nova_every'th shot is a supernova
var star_n := 0 # Starbolt's shot count (every nova_every'th is a supernova)
var nova_at := -99.0 # shot_at of Starbolt's last supernova (the board plays its supernova clip)
var torch := false # Fusion Torch: Prism Lance's held beam as a plasma torch: pops, and an overheat flare at full heat
var torch_n := 0 # Fusion Torch's beam ticks since its last flare (every TORCH_POP_EVERY'th pops)
var torch_r := 0.0 # Fusion Torch's pop radius (the flare's and the pool's scale with it)
var torch_flare_at := -99.0 # S.time of its last overheat flare (the board vents the model's steam)
var cryo_lance := false # Cryo Lance: a held freezing beam; chill builds on one enemy (stacks / ramp_max) and slows it more
var cryo_lock = null # Cryo Lance: the enemy its beam holds (kept until it dies or leaves range, or the beam jumps)
var cryo_skip = null # Cryo Lance: the enemy it just froze (skipped by the jump while there is another)
var cryo_freeze_at := -99.0 # S.time of its last freeze (the board flashes the model)
var arc_lance := false # Arc Lance: a crackling held beam locked on one enemy; its static meter builds (faster the longer the lock)
var arc_lock = null # Arc Lance: the enemy its beam holds (kept until it dies or leaves range)
var arc_meter_on = null # Arc Lance: the enemy the static meter is on (a new one starts from 0)
var arc_lock_t := 0.0 # Arc Lance: seconds locked on that enemy (speeds up the static fill)
var arc_extra := 0 # Arc Lance: extra discharge branches from the parents' chain upgrades
var arc_discharge_at := -99.0 # S.time of its last discharge (the board flashes the model)
var solar := false # Solar Battery (laser+mortar): charges up, then a sun beam strikes an area; the strike zone drifts slowly
var solar_state := "" # "" idle, "charge", "strike"
var solar_t := 0.0 # seconds in the current state (game time)
var solar_lock = null # the enemy the strike locked on (the tower's priority target when the strike began)
var solar_x := 0.0 # the strike zone's centre (game coords); drifts slowly toward the locked enemy / the crowd
var solar_y := 0.0
var solar_tick := 0.0 # time since the last damage tick of the strike
var solar_target_x := 0.0 # where the charge aims (the priority target when the charge began)
var solar_target_y := 0.0
var thunder := false # Thunder Battery: a long charge, then a very fast lightning ball into a big blast
var glyph := false # Glyph Mortar (arcane+mortar): lobbed rune shell; blast, rune circle, echo blast that marks
var stormsaw := false # Storm Saw (disc+tesla): a charged saw flung at the target that ricochets from enemy to enemy, a cut and a zap on each, then flies home
var saw_away := false # Storm Saw: the saw is out (flying, bouncing or coming home); the next throw waits for it
var saw_hits := 0 # Storm Saw: enemies cut by the current throw
var ripper := false # Rime Ripper (disc+frost): a frozen saw thrown down a straight line to full range, cutting (and slowing) everything on it, then back along the same line
var ripper_away := false # Rime Ripper: the saw is out; the next throw waits for it
var ripper_cuts := 0 # Rime Ripper: cuts by the current throw (both passes)
var ripper_saw := {} # Rime Ripper: the flying saw (Game.ripper_throw / move_ripper); empty while it is home
var cutter := false # Prism Cutter (disc+laser): launches big light saws that home in on a target and keep cutting it, ramping with every consecutive cut
var cutter_saws: Array = [] # Prism Cutter: the saws out (Game.cutter_launch / move_cutter); each keeps its own target, ramp and life
var cutter_n := 0 # Prism Cutter: saws launched (ids)
var ava := false # Avalanche Mortar: an ice boulder lobbed high; it shatters and a snow wave rolls back up the path
var ava_roll := 0.0 # Rolling Avalanche: the snow wave rolls (1 + ava_roll)x as far and pushes (1 + 0.8 ava_roll)x as hard
var lance_state := "" # "" (idle), "charge" (warming up, the first tick waits), "on" (the beam is held)
var lance_wait := 0.0 # charge time left (game time: the clip plays at game speed, whatever speeds the tower up)
## Arcane sparks: after each tick's hit, up to spark_n enemies within spark_r of the target take spark_pct of it.
var spark_n := 0.0
var spark_r := 0.0
var spark_pct := 0.0
var retain := false
var melt := false
var lob := false
var firestorm := false
var salvo := 0.0
var quake_stun := false
# Razor Disc: how many enemies a disc cuts through (bosses count as 3), its size, speed and flight
var disc_hits := 6.0
var disc_r := 15.0
var disc_speed := 300.0
var disc_reach := 440.0
var disc_trail := 0.0
var disc_volley := 0.0
var disc_heavy := false
var disc_boss_bonus := 0.0 # Heavy Edge: extra damage to bosses
var disc_boss_hits := 3 # how many of a disc's hits a boss uses up
var disc_grow := 0.0 # Long Flight: each enemy cut makes the disc this much stronger (up to +40%)
var disc_unbound := false
var disc_scorch := false
var disc_return := false

# state
var stun_t := 0.0
var stun_max := 0.0
var warn_t := 0.0
# a boss curse: less damage, slower attacks or less range, for curse_t seconds
var curse_dmg := 0.0
var curse_rate := 0.0
var curse_range := 0.0
var curse_t := 0.0
# Hero Shrine: buffs to the hero, from its hero-tailored paths
var hero_buff := false
var hb_dmg := 0.0
var hb_rate := 0.0
var hb_armor := 0.0
var hb_regen := 0.0
var hb_cdr := 0.0
var hb_range := 0.0
var hb_block := 0.0
var hb_knock := 0.0
var hb_crit := 0.0
var hb_boss := 0.0
var hb_aura := 0.0
var hb_spell := 0.0
var hb_mana := 0.0
var hb_shield := 0.0
var hb_bruiser := 0.0
var hb_bounce := 0.0
var hb_refund := 0.0 # Second Wind: seconds of ability cooldown back per ability kill (up to 3s a cast)
var hb_flurry := 0.0 # Flurry: every 5th hero attack hits twice
var hb_pierce := 0.0 # Hawkeye: hero crits also hit the next enemy behind
var buff = null # Dictionary or null
var cd := 0.0
var shots := 0
var stacks := 0.0
var spent := 0
var base_cost := 0
var ups := {}
var rk := {}
## Path ids in the order they were first invested. PathColors.for_tower follows this.
var order: Array = []
var free_ups := 0
var dmg_wave := 0.0
var dmg_total := 0.0
var kills := 0
var takedowns := 0
var last_target = null
var shot_at := -99.0
var fired_at := -99.0
var hit_at = null # Vector2 or null
var ascend_t := 0.0
var sp_t := 0.0
var sp_idx := -1


## Points put into a path (used by fusion effects such as Static Web).
func ups_of(id: String) -> int:
	return int(ups.get(id, 0))


func pos() -> Vector2:
	return Vector2(x, y)


func base_types() -> PackedStringArray:
	return parents if parents.size() else PackedStringArray([type])


func duplicate_for_preview() -> Tower:
	var t := Tower.new()
	for p in get_property_list():
		if p.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			var v = get(p.name)
			if v is Dictionary or v is Array:
				v = v.duplicate()
			t.set(p.name, v)
	return t
