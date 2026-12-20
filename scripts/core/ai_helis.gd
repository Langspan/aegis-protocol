## Helipad building, attack helicopter training and vehicle-hunting logic for AiController.
class_name AiHelis
extends RefCounted


static func next_structure(p: PlayerState, style: String = "") -> String:
	var resolved := style if style != "" else p.ai_personality
	var want_now: bool = int(p.owned.get("airfield", 0)) > 0 or AiPersonality.fast_air(resolved)
	if (
		want_now
		and int(p.owned.get("helipad", 0)) == 0
		and p.meets_requirements(Rules.get_def("helipad"))
	):
		return "helipad"
	return ""


static func needs_heli(sim: Sim, player_id: int, p: PlayerState) -> bool:
	if p.owned.get("helipad", 0) == 0:
		return false
	var queued := SimEconomy.queued_for(p.queue(EntityDef.Category.AIRCRAFT), "helipad")
	return SimHeli.free_docks(sim, player_id, queued) > 0


static func train(sim: Sim, player_id: int, p: PlayerState, cmds: Array[Command]) -> void:
	if not needs_heli(sim, player_id, p):
		return
	var helis: Array[String] = []
	for def: EntityDef in Rules.buildable_for(p.faction, "helipad"):
		if def.is_heli() and def.has_weapon() and p.meets_requirements(def):
			helis.append(def.id)
	if helis.is_empty():
		return
	var chosen := helis[0] if helis.size() == 1 else helis[sim.rng.randi_range(0, helis.size() - 1)]
	var cmd := Command.make(Command.Type.QUEUE, player_id)
	cmd.def_id = chosen
	cmds.append(cmd)


## Ready helicopters hunt enemy vehicles, falling back to ground targets if none exist.
static func command(sim: Sim, player_id: int, base_cell: Vector2i, cmds: Array[Command]) -> void:
	if not AiDifficulty.can_air_strike(sim):
		return
	SimTransport.ai_step(sim, player_id, base_cell, cmds)
	var ready: Array[int] = []
	for u in sim.units_of(player_id):
		if not u.def.is_heli() or not u.def.has_weapon():
			continue
		var armed_dock := u.air_state == Entity.AirState.DOCKED and u.ammo >= u.def.max_ammo
		var idle_air := (
			u.air_state == Entity.AirState.OUTBOUND and u.order == Entity.Order.IDLE and u.ammo > 0
		)
		if armed_dock or idle_air:
			ready.append(u.id)
	if ready.is_empty():
		return
	var target := _target(sim, player_id, base_cell)
	if target != null:
		var cmd := Command.make(Command.Type.ATTACK, player_id, ready)
		cmd.target_id = target.id
		cmds.append(cmd)
		return
	# WHY: patrol flank corridors first to hunt armor/expansions before diving over main-base AA.
	var scout := sim.fog.next_scout_cell(sim, player_id, base_cell, true, 2)
	if scout != Pathing.NO_CELL:
		cmds.append(Command.make(Command.Type.ATTACK_MOVE, player_id, ready, scout))


static func _target(sim: Sim, player_id: int, base_cell: Vector2i) -> Entity:
	var base := Fx.cell_center(base_cell)
	var best: Entity = null
	var best_score := 0
	for e: Entity in sim.entities.values():
		if (
			e.dead
			or e.def.is_air()
			or not sim.are_enemies(player_id, e.owner)
			or not sim.fog.is_entity_known(player_id, e, sim)
		):
			continue
		var dist := Fx.dist(base, e.pos)
		var tier := 2
		if not e.is_building() and e.def.category == EntityDef.Category.VEHICLE:
			tier = 0 if e.def.has_weapon() else 1
		var score := tier * 100000 + dist
		if best == null or score < best_score:
			best = e
			best_score = score
	return best
