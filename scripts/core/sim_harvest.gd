## Fuel tankers: drive to an oil well, pump crude, haul it to a refinery, get paid.
class_name SimHarvest
extends RefCounted

const MINE_TICKS := 4
const UNLOAD_PER_TICK := 2
const WAIT_TICKS := 30
const CROWD_PENALTY := 40
const UNREACHABLE_PENALTY := 100
const WELL_REACH := 2
const DOCK_REACH := 2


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
			Entity.HarvestState.TO_WELL:
				if e.path.is_empty():
					_arrive_at_well(e)
			Entity.HarvestState.PUMPING:
				_mine(sim, e)
			Entity.HarvestState.TO_REFINERY:
				_to_refinery(sim, e)
			Entity.HarvestState.UNLOADING:
				_unload(sim, e)


## The closest well with oil left; wells other tankers use count as farther away.
static func nearest_well(sim: Sim, from: Vector2i, busy: Dictionary = {}) -> Vector2i:
	var best := Pathing.NO_CELL
	var best_d := 0
	for i in sim.map.oil.size():
		if sim.map.oil[i] <= 0:
			continue
		var c := Vector2i(i % sim.map.width, Fx.div(i, sim.map.width))
		var d := Fx.dist_sq(c, from) + int(busy.get(c, 0)) * CROWD_PENALTY
		if best == Pathing.NO_CELL or d < best_d:
			best = c
			best_d = d
	return best


static func _seek(sim: Sim, e: Entity) -> void:
	if e.cargo >= Rules.HARVESTER_CAPACITY:
		e.harvest_state = Entity.HarvestState.TO_REFINERY
		return
	var start := e.well_cell if sim.map.oil_at(e.well_cell) > 0 else e.center_cell()
	var cell := nearest_well(sim, start, _busy_wells(sim, e))
	if cell == Pathing.NO_CELL:
		if e.cargo > 0:
			e.harvest_state = Entity.HarvestState.TO_REFINERY
		else:
			e.work_ticks = WAIT_TICKS
		return
	e.well_cell = cell
	e.path = SimMovement.plan(sim, e, cell)
	e.harvest_state = Entity.HarvestState.TO_WELL


static func _mine(sim: Sim, e: Entity) -> void:
	e.work_ticks += 1
	if e.work_ticks % MINE_TICKS != 0:
		return
	if sim.map.take_oil(e.well_cell):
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
	var dock_area := Rect2i(refinery.cell, refinery.def.footprint).grow(DOCK_REACH)
	if dock_area.has_point(e.center_cell()):
		e.path.clear()
		e.harvest_state = Entity.HarvestState.UNLOADING
	elif e.path.is_empty():
		e.repath_in -= 1
		if e.repath_in <= 0:
			e.repath_in = WAIT_TICKS
			e.path = SimMovement.plan(sim, e, SimEconomy.exit_cell(refinery))


static func _unload(sim: Sim, e: Entity) -> void:
	var amount := mini(UNLOAD_PER_TICK, e.cargo)
	e.cargo -= amount
	var p := sim.players[e.owner]
	p.credits += Fx.div(amount * Rules.OIL_BARREL_VALUE * sim.tuning.income_percent, 100)
	if e.cargo == 0:
		e.harvest_state = Entity.HarvestState.SEEK


static func _arrive_at_well(e: Entity) -> void:
	var off := (e.center_cell() - e.well_cell).abs()
	if maxi(off.x, off.y) <= WELL_REACH:
		e.harvest_state = Entity.HarvestState.PUMPING
		return
	e.skip_cell = e.well_cell
	e.work_ticks = WAIT_TICKS
	e.harvest_state = Entity.HarvestState.SEEK


static func _busy_wells(sim: Sim, me: Entity) -> Dictionary:
	var busy := {}
	for e: Entity in sim.entities.values():
		if e != me and e.owner == me.owner and e.def.is_harvester and not e.dead:
			busy[e.well_cell] = int(busy.get(e.well_cell, 0)) + 1
	busy[me.skip_cell] = int(busy.get(me.skip_cell, 0)) + UNREACHABLE_PENALTY
	return busy


static func _nearest_refinery(sim: Sim, e: Entity) -> Entity:
	var best: Entity = null
	for b in sim.buildings_of(e.owner):
		if b.def.id != "refinery":
			continue
		if best == null or Fx.dist_sq(b.pos, e.pos) < Fx.dist_sq(best.pos, e.pos):
			best = b
	return best
