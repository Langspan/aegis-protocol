## Infantry and tier-3 specialist choices and targeting for AiController.
class_name AiSpecials
extends RefCounted


static func pick_infantry(sim: Sim, p: PlayerState, pid: int, enemy_air: bool) -> String:
	var base := Rules.base_faction_of(p.faction)
	if (
		p.owned.get("tech_center", 0) > 0
		and _count_specialists(sim, p, pid) == 0
		and p.credits > 1200
		and sim.rng.randi_range(0, 5) == 0
	):
		return "delta" if base == "usa" else ("quds_commando" if base == "iran" else "spetsnaz")
	if SimDerricks.ai_wants_engineer(sim, p, pid) and sim.rng.randi_range(0, 1) == 0:
		return "engineer"
	var roll := sim.rng.randi_range(0, 3)
	if roll == 0:
		return Rules.resolve_def_id(p.faction, "rocket_soldier")
	if roll == 1 and enemy_air:
		return Rules.resolve_def_id(p.faction, "aa_soldier")
	if roll == 2 and p.owned.get("radar", 0) > 0 and p.credits > 800:
		return Rules.resolve_def_id(p.faction, "sniper")
	var choice := Rules.resolve_def_id(p.faction, "rifleman")
	if base == "iran" and sim.rng.randi_range(0, 1) == 0:
		choice = "basij_militia"
	return choice


static func command(sim: Sim, pid: int, strike: Entity, cmds: Array[Command]) -> void:
	SimDerricks.ai_command_engineers(sim, pid, cmds)
	if not AiDifficulty.can_air_strike(sim):
		return
	for u in sim.units_of(pid):
		if u.order != Entity.Order.IDLE:
			continue
		var target: Entity = null
		if u.def.is_demolition:
			target = strike
		elif u.def.is_infiltrator:
			target = _infiltrate_target(sim, pid)
		if target != null:
			var cmd := Command.make(Command.Type.ATTACK, pid, [u.id])
			cmd.target_id = target.id
			cmds.append(cmd)


static func _count_specialists(sim: Sim, p: PlayerState, pid: int) -> int:
	var count := 0
	for u in sim.units_of(pid):
		if u.def.is_demolition or u.def.is_infiltrator:
			count += 1
	for id: String in p.queue(EntityDef.Category.INFANTRY):
		var def := Rules.get_def(id)
		if def.is_demolition or def.is_infiltrator:
			count += 1
	return count


static func _infiltrate_target(sim: Sim, pid: int) -> Entity:
	var power: Entity = null
	for e: Entity in sim.entities.values():
		if e.dead or not sim.are_enemies(pid, e.owner):
			continue
		if not sim.fog.is_entity_known(pid, e, sim):
			continue
		if e.def.id == "refinery":
			return e
		if e.def.id == "power_plant" and power == null:
			power = e
	return power
