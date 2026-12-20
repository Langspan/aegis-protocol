## Power, production queues and building placement.
class_name SimEconomy
extends RefCounted

const QUEUES: Array[int] = [
	EntityDef.Category.STRUCTURE,
	EntityDef.Category.INFANTRY,
	EntityDef.Category.VEHICLE,
	EntityDef.Category.AIRCRAFT,
]
const OIL_SEEP_TICKS := 450


static func step(sim: Sim) -> void:
	for p in sim.players:
		if p.defeated:
			continue
		for category in QUEUES:
			_advance(sim, p, category)
		if p.blackout_ticks > 0:
			p.blackout_ticks -= 1
	if sim.tuning.oil_seeps == 1 and sim.tick > 0 and sim.tick % OIL_SEEP_TICKS == 0:
		sim.map.seep_oil()
	SimDerricks.step_income(sim)


static func refresh_owned(sim: Sim) -> void:
	for p in sim.players:
		p.owned.clear()
		p.power_made = 0
		p.power_used = 0
	for e: Entity in sim.entities.values():
		if not e.is_building() or e.dead or e.owner < 0:
			continue
		var p := sim.players[e.owner]
		p.owned[e.def.id] = p.owned.get(e.def.id, 0) + 1
		if e.def.power > 0:
			p.power_made += e.def.power
		else:
			p.power_used -= e.def.power


static func enqueue(sim: Sim, player: int, def_id: String) -> void:
	var def := Rules.get_def(def_id)
	var p := sim.players[player]
	if def == null or def.produced_by == "" or not p.meets_requirements(def):
		return
	var category := Rules.queue_of(def)
	var q := p.queue(category)
	if category == EntityDef.Category.STRUCTURE and (not q.is_empty() or p.ready_structure != ""):
		return
	if def.is_jet() and SimAir.free_docks(sim, player, queued_for(q, "airfield")) <= 0:
		sim.events.append({"type": "no_dock", "player": player})
		return
	if (
		def.is_heli()
		and def.max_ammo > 0
		and SimHeli.free_docks(sim, player, queued_for(q, "helipad")) <= 0
	):
		sim.events.append({"type": "no_dock", "player": player})
		return
	if q.size() < PlayerState.MAX_QUEUE:
		q.append(def_id)


static func queued_for(q: Array, producer: String) -> int:
	var count := 0
	for id: String in q:
		var def := Rules.get_def(id)
		if def.produced_by == producer and (not def.is_heli() or def.max_ammo > 0):
			count += 1
	return count


static func cancel(sim: Sim, player: int, def_id: String) -> void:
	var p := sim.players[player]
	if p.ready_structure == def_id:
		p.credits += Rules.get_def(def_id).cost
		p.ready_structure = ""
		return
	var def := Rules.get_def(def_id)
	if def == null:
		return
	var category := Rules.queue_of(def)
	var q := p.queue(category)
	var at := q.rfind(def_id)
	if at < 0:
		return
	if at == 0:
		p.credits += p.paid.get(category, 0)
		p.paid[category] = 0
		p.progress[category] = 0
	q.remove_at(at)


static func place(sim: Sim, player: int, def_id: String, cell: Vector2i) -> void:
	var p := sim.players[player]
	var def := Rules.get_def(def_id)
	if p.ready_structure != def_id or def == null:
		return
	if not sim.pathing.can_place(def, cell, sim.buildings_of(player), sim.fog, player):
		sim.events.append({"type": "cant_place", "player": player})
		return
	p.ready_structure = ""
	var b := sim.spawn_building(def_id, player, cell)
	if def.free_unit != "":
		sim.spawn_unit(def.free_unit, player, exit_cell(b))


static func exit_cell(b: Entity) -> Vector2i:
	return b.cell + Vector2i(Fx.div(b.def.footprint.x, 2), b.def.footprint.y)


static func _advance(sim: Sim, p: PlayerState, category: int) -> void:
	var id := p.front(category)
	if id == "" or (category == EntityDef.Category.STRUCTURE and p.ready_structure != ""):
		return
	var def := Rules.get_def(id)
	if not p.meets_requirements(def):
		return
	var total := maxi(def.build_ticks, 1) * 100
	var rate := sim.tuning.build_speed_percent
	var producers := maxi(int(p.owned.get(def.produced_by, 1)), 1)
	if producers > 1:
		# WHY: extra factories speed up production (classic RTS macro reward for expanding).
		var step_bonus := 25 if category == EntityDef.Category.STRUCTURE else 50
		var cap_pct := 150 if category == EntityDef.Category.STRUCTURE else 250
		rate = Fx.div(rate * mini(100 + (producers - 1) * step_bonus, cap_pct), 100)
	if p.low_power():
		rate = Fx.div(rate, 2)
	var next := mini(p.progress.get(category, 0) + rate, total)
	var owed: int = Fx.div(def.cost * next, total) - p.paid.get(category, 0)
	if owed > p.credits:
		return
	p.credits -= owed
	p.paid[category] = p.paid.get(category, 0) + owed
	p.progress[category] = next
	if next < total:
		return
	p.queue(category).pop_front()
	p.progress[category] = 0
	p.paid[category] = 0
	if category == EntityDef.Category.STRUCTURE:
		p.ready_structure = id
		sim.events.append({"type": "ready", "player": p.id, "def": id})
	else:
		_deliver(sim, p, def)


static func _deliver(sim: Sim, p: PlayerState, def: EntityDef) -> void:
	var producer: Entity = null
	for b in sim.buildings_of(p.id):
		if b.def.id == def.produced_by:
			producer = b
			break
	if producer == null:
		return
	var count := maxi(def.batch_size, 1)
	var base_cell := exit_cell(producer)
	for i: int in count:
		var u := sim.spawn_unit(def.id, p.id, base_cell)
		if count > 1:
			u.pos = Fx.cell_center(base_cell) + SimGeran.swarm_offset(i)
			u.prev_pos = u.pos
		(
			sim
			. events
			. append(
				{
					"type": "trained",
					"player": p.id,
					"id": u.id,
					"def": def.id,
					"producer": producer.def.id,
					"producer_id": producer.id,
					"pos": u.pos,
					"batch_index": i,
					"batch_size": count,
				}
			)
		)
		if def.is_jet():
			u.ammo = def.max_ammo
			if SimAir.park(sim, u):
				u.pos = SimAir.dock_pos(sim.get_entity(u.home_id), u.dock)
				u.prev_pos = u.pos
			continue
		if def.is_heli():
			u.ammo = def.max_ammo
			if def.max_ammo > 0 and SimHeli.park(sim, u):
				u.air_state = Entity.AirState.DOCKED
				u.pos = SimHeli.dock_pos(sim.get_entity(u.home_id))
				u.prev_pos = u.pos
				continue
			if producer.rally != Pathing.NO_CELL:
				SimOrders.move(sim, u, producer.rally, Entity.Order.MOVE)
			continue
		if producer.rally != Pathing.NO_CELL and not def.is_harvester:
			SimOrders.move(sim, u, producer.rally, Entity.Order.ATTACK_MOVE)
	if def.is_kamikaze:
		sim.events.append({"type": "geran_launch", "player": p.id, "pos": producer.pos})
