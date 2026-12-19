## Harvesters: find ore, mine it, bring it to a refinery, get paid.
class_name SimHarvest
extends RefCounted

const MINE_TICKS := 4
const UNLOAD_PER_TICK := 2
const WAIT_TICKS := 30
const ARRIVE_DIST := 150


static func step(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if e.dead or not e.def.is_harvester or e.order != Entity.Order.HARVEST:
			continue
		if e.work_ticks > 0 and e.harvest_state == Entity.HarvestState.SEEK:
			e.work_ticks -= 1
			continue
		match e.harvest_state:
			Entity.HarvestState.SEEK:
				_seek(sim, e)
			Entity.HarvestState.TO_ORE:
				if e.path.is_empty():
					var arrived := e.center_cell() == e.ore_cell
					e.harvest_state = (
						Entity.HarvestState.MINING if arrived else Entity.HarvestState.SEEK
					)
			Entity.HarvestState.MINING:
				_mine(sim, e)
			Entity.HarvestState.TO_REFINERY:
				_to_refinery(sim, e)
			Entity.HarvestState.UNLOADING:
				_unload(sim, e)


static func nearest_ore(sim: Sim, from: Vector2i) -> Vector2i:
	var best := Pathing.NO_CELL
	var best_d := 0
	for i in sim.map.ore.size():
		if sim.map.ore[i] <= 0:
			continue
		var c := Vector2i(i % sim.map.width, Fx.div(i, sim.map.width))
		var d := Fx.dist_sq(c, from)
		if best == Pathing.NO_CELL or d < best_d:
			best = c
			best_d = d
	return best


static func _seek(sim: Sim, e: Entity) -> void:
	if e.cargo >= Rules.HARVESTER_CAPACITY:
		e.harvest_state = Entity.HarvestState.TO_REFINERY
		return
	var start := e.ore_cell if sim.map.ore_at(e.ore_cell) > 0 else e.center_cell()
	var cell := nearest_ore(sim, start)
	if cell == Pathing.NO_CELL:
		if e.cargo > 0:
			e.harvest_state = Entity.HarvestState.TO_REFINERY
		else:
			e.work_ticks = WAIT_TICKS
		return
	e.ore_cell = cell
	e.path = SimMovement.plan(sim, e, cell)
	e.harvest_state = Entity.HarvestState.TO_ORE


static func _mine(sim: Sim, e: Entity) -> void:
	e.work_ticks += 1
	if e.work_ticks % MINE_TICKS != 0:
		return
	if sim.map.take_ore(e.ore_cell):
		e.cargo += 1
	else:
		e.harvest_state = Entity.HarvestState.SEEK
		return
	if e.cargo >= Rules.HARVESTER_CAPACITY:
		e.work_ticks = 0
		e.harvest_state = Entity.HarvestState.TO_REFINERY


static func _to_refinery(sim: Sim, e: Entity) -> void:
	var refinery := _nearest_refinery(sim, e)
	if refinery == null:
		return
	var dock := SimEconomy.exit_cell(refinery)
	var off := (e.center_cell() - dock).abs()
	if e.path.is_empty() and maxi(off.x, off.y) <= 1:
		e.harvest_state = Entity.HarvestState.UNLOADING
	elif e.path.is_empty():
		e.path = SimMovement.plan(sim, e, dock)
		if e.path.is_empty():
			e.harvest_state = Entity.HarvestState.UNLOADING


static func _unload(sim: Sim, e: Entity) -> void:
	var amount := mini(UNLOAD_PER_TICK, e.cargo)
	e.cargo -= amount
	var p := sim.players[e.owner]
	p.credits += Fx.div(amount * Rules.ORE_BUNDLE_VALUE * sim.tuning.income_percent, 100)
	if e.cargo == 0:
		e.harvest_state = Entity.HarvestState.SEEK


static func _nearest_refinery(sim: Sim, e: Entity) -> Entity:
	var best: Entity = null
	for b in sim.buildings_of(e.owner):
		if b.def.id != "refinery":
			continue
		if best == null or Fx.dist_sq(b.pos, e.pos) < Fx.dist_sq(best.pos, e.pos):
			best = b
	return best
