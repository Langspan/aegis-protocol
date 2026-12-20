## Infantry transport (boarding, unloading, carrier death), Repair Depot vehicle
## healing, building self-repair and building selling.
class_name SimSupport
extends RefCounted

const BOARD_REACH := 1400
const BOARD_REPATH_TICKS := 10
const REPAIR_INTERVAL := 5
const REPAIR_HP_PER_STEP := 15


static func can_board(unit: Entity, carrier: Entity) -> bool:
	return (
		unit != null
		and carrier != null
		and not unit.dead
		and not carrier.dead
		and unit != carrier
		and unit.owner == carrier.owner
		and unit.def.category == EntityDef.Category.INFANTRY
		and carrier.def.carry_capacity > 0
		and carrier.passengers.size() < carrier.def.carry_capacity
	)


static func step(sim: Sim) -> void:
	for id: int in sim.entities.keys():
		if not sim.entities.has(id):
			continue
		var e: Entity = sim.entities[id]
		if e.dead or e.order != Entity.Order.BOARD:
			continue
		_step_boarding(sim, e)
	if sim.tick % REPAIR_INTERVAL == 0:
		_step_depots(sim)
		_step_building_repairs(sim)


static func unload(sim: Sim, carrier: Entity) -> void:
	if carrier.passengers.is_empty():
		return
	var drop := _drop_cell(sim, carrier)
	if drop == Pathing.NO_CELL:
		sim.events.append({"type": "cant_unload", "player": carrier.owner})
		return
	var taken := {}
	var released: Array[Entity] = []
	for p: Entity in carrier.passengers:
		var cell := _next_drop_cell(sim, drop, taken)
		if cell == Pathing.NO_CELL:
			cell = drop
		taken[cell] = true
		p.pos = Fx.cell_center(cell)
		p.prev_pos = p.pos
		p.order = Entity.Order.IDLE
		p.target_id = -1
		p.path.clear()
		p.dead = false
		sim.entities[p.id] = p
		released.append(p)
		sim.events.append(
			{"type": "unloaded", "id": p.id, "carrier": carrier.id, "player": carrier.owner}
		)
	for p: Entity in released:
		carrier.passengers.erase(p)


static func kill_passengers(sim: Sim, carrier: Entity) -> void:
	if carrier.passengers.is_empty():
		return
	for p: Entity in carrier.passengers:
		if not p.dead:
			p.hp = 0
			p.dead = true
			p.pos = carrier.pos
			sim.events.append(
				{"type": "destroyed", "id": p.id, "pos": carrier.pos, "def": p.def.id}
			)
	carrier.passengers.clear()


static func sell(sim: Sim, player: int, building: Entity) -> void:
	if (
		building == null
		or building.dead
		or not building.is_building()
		or building.owner != player
		or building.def.income_amount > 0
	):
		return
	var refund := Fx.div(building.def.cost, 2)
	sim.players[player].credits += refund
	building.repairing = false
	building.dead = true
	var ev := {
		"type": "sold",
		"id": building.id,
		"player": player,
		"def": building.def.id,
		"refund": refund,
	}
	sim.events.append(ev)


static func toggle_repair(building: Entity) -> void:
	if building == null or building.dead or not building.is_building():
		return
	if building.hp >= building.def.max_hp:
		building.repairing = false
		return
	building.repairing = not building.repairing


static func _step_boarding(sim: Sim, e: Entity) -> void:
	var carrier := sim.get_entity(e.target_id)
	if not can_board(e, carrier):
		e.order = Entity.Order.IDLE
		e.target_id = -1
		e.path.clear()
		return
	if Fx.dist_sq(e.pos, carrier.pos) <= BOARD_REACH * BOARD_REACH:
		e.order = Entity.Order.IDLE
		e.target_id = -1
		e.path.clear()
		carrier.passengers.append(e)
		sim.entities.erase(e.id)
		sim.events.append({"type": "boarded", "id": e.id, "carrier": carrier.id, "player": e.owner})
		return
	e.repath_in -= 1
	if e.repath_in <= 0:
		e.path = SimMovement.plan(sim, e, carrier.center_cell())
		e.repath_in = BOARD_REPATH_TICKS


static func _step_depots(sim: Sim) -> void:
	for depot: Entity in sim.entities.values():
		if depot.dead or not depot.def.is_repair_depot:
			continue
		var patient := _depot_target(sim, depot)
		if patient != null:
			_heal_step(sim, patient, sim.players[depot.owner])


static func _depot_target(sim: Sim, depot: Entity) -> Entity:
	var pad := Rect2i(depot.cell, depot.def.footprint)
	var near := pad.grow(1)
	var best: Entity = null
	var best_score := 0
	for u: Entity in sim.entities.values():
		if (
			u.dead
			or u.is_building()
			or u.owner != depot.owner
			or u.def.category != EntityDef.Category.VEHICLE
			or u.hp >= u.def.max_hp
		):
			continue
		var c := u.center_cell()
		if not near.has_point(c):
			continue
		var on_pad := 0 if pad.has_point(c) else 100000
		var score := on_pad + Fx.dist(depot.pos, u.pos)
		if best == null or score < best_score:
			best = u
			best_score = score
	return best


static func _step_building_repairs(sim: Sim) -> void:
	for b: Entity in sim.entities.values():
		if b.dead or not b.is_building() or not b.repairing:
			continue
		if b.hp >= b.def.max_hp:
			b.repairing = false
			continue
		_heal_step(sim, b, sim.players[b.owner])
		if b.hp >= b.def.max_hp:
			b.repairing = false


static func _heal_step(sim: Sim, target: Entity, p: PlayerState) -> bool:
	var step_hp := mini(REPAIR_HP_PER_STEP, target.def.max_hp - target.hp)
	if step_hp <= 0:
		return false
	var base_cost := maxi(target.def.cost, 400)
	var step_cost := maxi(Fx.div(base_cost * step_hp, maxi(target.def.max_hp * 2, 1)), 1)
	if p.credits < step_cost:
		return false
	p.credits -= step_cost
	target.hp += step_hp
	if target.hp >= target.def.max_hp:
		sim.events.append({"type": "repaired", "id": target.id, "player": p.id})
	return true


static func _drop_cell(sim: Sim, carrier: Entity) -> Vector2i:
	var center := carrier.center_cell()
	if not carrier.def.is_air():
		for c: Vector2i in Pathing.ring(center, 1):
			if sim.pathing.is_walkable(c):
				return c
		return center if sim.pathing.is_walkable(center) else Pathing.NO_CELL
	if sim.pathing.is_walkable(center):
		return center
	for c: Vector2i in Pathing.ring(center, 1):
		if sim.pathing.is_walkable(c):
			return c
	return Pathing.NO_CELL


static func _next_drop_cell(sim: Sim, drop: Vector2i, taken: Dictionary) -> Vector2i:
	if sim.pathing.is_walkable(drop) and not taken.has(drop):
		return drop
	return sim.pathing.nearest_walkable(drop, taken)
