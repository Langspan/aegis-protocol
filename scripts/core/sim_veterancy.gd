## Unit veterancy: XP from kills (by victim cost), 3 promotion ranks with modest
## damage, armor and fire-rate bonuses, and slow elite self-healing.
class_name SimVeterancy
extends RefCounted

const MAX_RANK := 3
const RANK_NAMES: Array[String] = ["", "Veteran", "Hardened", "Elite"]
const CHEVRONS: Array[String] = ["", "^", "^^", "^^^"]
const DAMAGE_PCT: Array[int] = [100, 108, 116, 124]
const ARMOR_BONUS: Array[int] = [0, 4, 8, 12]
const TAKEN_PCT: Array[int] = [100, 96, 92, 88]
const RELOAD_PCT: Array[int] = [100, 95, 90, 85]
const ELITE_HEAL_INTERVAL := 30
const ELITE_HEAL_PCT := 2


## XP awarded for destroying `victim`, based on its unit/building cost.
static func xp_for_kill(victim: Entity) -> int:
	if victim == null or victim.def == null:
		return 0
	if victim.def.batch_size > 1:
		return maxi(Fx.div(victim.def.cost, victim.def.batch_size), 50)
	if victim.def.cost > 0:
		return victim.def.cost
	if victim.def.id == "construction_yard":
		return 1500
	if victim.def.is_super_bomber:
		return 2000
	return 200


## Cumulative XP required for a unit of `def` to reach `rank` (1..MAX_RANK).
static func xp_threshold(def: EntityDef, rank: int) -> int:
	if def == null or rank <= 0:
		return 0
	var r1 := 1000
	if def.category == EntityDef.Category.INFANTRY:
		r1 = 300
	elif def.armor == EntityDef.Armor.LIGHT:
		r1 = 600
	match rank:
		1:
			return r1
		2:
			return Fx.div(r1 * 24, 10)
		_:
			return Fx.div(r1 * 45, 10)


static func rank_for_xp(def: EntityDef, xp: int) -> int:
	for r: int in range(MAX_RANK, 0, -1):
		if xp >= xp_threshold(def, r):
			return r
	return 0


static func rank_name(rank: int) -> String:
	return RANK_NAMES[clampi(rank, 0, MAX_RANK)]


static func chevron_text(rank: int) -> String:
	return CHEVRONS[clampi(rank, 0, MAX_RANK)]


static func format_rank_line(e: Entity) -> String:
	if e.vet_rank > 0:
		var chev := chevron_text(e.vet_rank)
		var rname := rank_name(e.vet_rank)
		var next_xp := xp_threshold(e.def, e.vet_rank + 1)
		var xp_part := "MAX" if e.vet_rank >= MAX_RANK else "XP %d/%d" % [e.xp, next_xp]
		return "Rank: %s %s (%s)" % [chev, rname, xp_part]
	if e.xp > 0:
		return "XP %d / %d" % [e.xp, xp_threshold(e.def, 1)]
	return ""


static func format_armor_line(e: Entity, armor_label: String) -> String:
	var eff := effective_armor(e)
	var bonus := eff - e.def.armor_value
	if bonus > 0:
		return "Cost $%d | Armor %d (+%d %s)" % [e.def.cost, eff, bonus, armor_label]
	return "Cost $%d | Armor %d (%s)" % [e.def.cost, e.def.armor_value, armor_label]


static func weapon_damage_for(e: Entity, w: WeaponDef) -> int:
	if e.vet_rank <= 0:
		return w.damage
	var pct := DAMAGE_PCT[clampi(e.vet_rank, 0, MAX_RANK)]
	return Fx.div(w.damage * pct, 100)


static func weapon_cycle_for(e: Entity, w: WeaponDef) -> int:
	var eff_reload := effective_reload(e, w.reload_ticks)
	return maxi(eff_reload + maxi(w.burst - 1, 0) * w.burst_ticks, 1)


static func effective_armor(e: Entity) -> int:
	return e.def.armor_value + ARMOR_BONUS[clampi(e.vet_rank, 0, MAX_RANK)]


static func effective_reload(e: Entity, base_reload: int) -> int:
	var pct := RELOAD_PCT[clampi(e.vet_rank, 0, MAX_RANK)]
	return maxi(Fx.div(base_reload * pct, 100), 1)


## Applies attacker's rank damage bonus and target's rank armor damage reduction.
static func scale_damage(amount: int, attacker: Entity, target: Entity) -> int:
	if amount <= 0:
		return 0
	var atk_rank := clampi(attacker.vet_rank, 0, MAX_RANK) if attacker != null else 0
	var def_rank := clampi(target.vet_rank, 0, MAX_RANK) if target != null else 0
	if atk_rank == 0 and def_rank == 0:
		return amount
	var scaled := Fx.div(amount * DAMAGE_PCT[atk_rank] * TAKEN_PCT[def_rank], 10000)
	return maxi(scaled, 1)


static func award_kill(sim: Sim, killer: Entity, victim: Entity) -> void:
	if killer == null or victim == null or killer.dead or killer.is_building():
		return
	if killer.owner < 0 or victim.owner < 0 or not sim.are_enemies(killer.owner, victim.owner):
		return
	killer.xp += xp_for_kill(victim)
	var next_rank := rank_for_xp(killer.def, killer.xp)
	if next_rank > killer.vet_rank:
		killer.vet_rank = next_rank
		var ev := {
			"type": "promoted",
			"id": killer.id,
			"player": killer.owner,
			"rank": killer.vet_rank,
			"pos": killer.pos,
		}
		sim.events.append(ev)


## Slowly self-heals Elite (rank 3) units.
static func step(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if e.dead or e.is_building() or e.vet_rank < MAX_RANK:
			continue
		if e.hp >= e.def.max_hp:
			e.vet_heal_ticks = 0
			continue
		e.vet_heal_ticks += 1
		if e.vet_heal_ticks >= ELITE_HEAL_INTERVAL:
			e.vet_heal_ticks = 0
			var heal := maxi(Fx.div(e.def.max_hp * ELITE_HEAL_PCT, 100), 2)
			e.hp = mini(e.hp + heal, e.def.max_hp)
