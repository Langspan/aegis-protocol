## Attack helicopters: park and rearm at a helipad, hover freely over terrain,
## stay over targets while firing missiles, and return home when out of ammo.
class_name SimHeli
extends RefCounted

const REARM_TICKS := 15


static func step(sim: Sim) -> void:
	for e: Entity in sim.entities.values():
		if e.dead or not e.def.is_heli():
			continue
		var home := _home(sim, e)
		match e.air_state:
			Entity.AirState.DOCKED:
				_docked(e, home)
			Entity.AirState.OUTBOUND:
				if e.def.max_ammo > 0 and e.ammo <= 0:
					recall(e)
			Entity.AirState.RETURNING:
				_returning(sim, e, home)


## Consumes one missile and sends the helicopter home to rearm when empty.
static func on_fired(e: Entity) -> void:
	if e.def.max_ammo <= 0:
		return
	e.ammo = maxi(e.ammo - 1, 0)
	if e.ammo <= 0:
		recall(e)


static func recall(e: Entity) -> void:
	if e.air_state == Entity.AirState.DOCKED:
		return
	e.air_state = Entity.AirState.RETURNING
	e.order = Entity.Order.IDLE
	e.target_id = -1
	e.path.clear()
	e.engaged = false


## True when `cell` falls inside this helicopter's home helipad (or any own helipad).
static func is_home_cell(sim: Sim, e: Entity, cell: Vector2i) -> bool:
	var home := sim.get_entity(e.home_id)
	if home != null and home.owner == e.owner:
		if Rect2i(home.cell, home.def.footprint).has_point(cell):
			return true
	for b in sim.buildings_of(e.owner):
		if b.def.id == e.def.produced_by and Rect2i(b.cell, b.def.footprint).has_point(cell):
			return true
	return false


## Gives a helicopter a home helipad with a free parking spot. False if none is free.
static func park(sim: Sim, e: Entity) -> bool:
	for b in sim.buildings_of(e.owner):
		if b.def.id != e.def.produced_by or b.def.docks <= 0:
			continue
		var used := {}
		for u in sim.units_of(e.owner):
			if u != e and u.home_id == b.id:
				used[u.dock] = true
		for d in b.def.docks:
			if not used.has(d):
				e.home_id = b.id
				e.dock = d
				return true
	e.home_id = -1
	return false


## Spare helipad spots for a player, minus helicopters still being built.
static func free_docks(sim: Sim, player: int, queued: int) -> int:
	var total := 0
	for b in sim.buildings_of(player):
		if b.def.id == "helipad":
			total += b.def.docks
	for u in sim.units_of(player):
		total -= 1 if (u.def.is_heli() and u.def.max_ammo > 0) else 0
	return total - queued


static func dock_pos(home: Entity) -> Vector2i:
	return home.pos


static func _home(sim: Sim, e: Entity) -> Entity:
	if e.def.max_ammo <= 0:
		return null
	var home := sim.get_entity(e.home_id)
	if home == null or home.owner != e.owner:
		park(sim, e)
		home = sim.get_entity(e.home_id)
		if home == null and e.air_state == Entity.AirState.DOCKED:
			e.air_state = Entity.AirState.OUTBOUND if e.ammo > 0 else Entity.AirState.RETURNING
	return home


static func _docked(e: Entity, home: Entity) -> void:
	if home == null:
		return
	e.pos = dock_pos(home)
	e.facing = Vector2i(0, 1)
	e.path.clear()
	e.target_id = -1
	if e.ammo >= e.def.max_ammo:
		return
	e.work_ticks += 1
	if e.work_ticks >= REARM_TICKS:
		e.work_ticks = 0
		e.ammo += 1


static func _returning(sim: Sim, e: Entity, home: Entity) -> void:
	if home == null:
		return
	var spot := dock_pos(home)
	var edge := Vector2i(sim.map.width, sim.map.height) * Fx.ONE - Vector2i.ONE
	var moved := Fx.step_toward(e.pos, spot.clamp(Vector2i.ZERO, edge), e.def.speed)
	if moved != e.pos:
		e.facing = moved - e.pos
	e.pos = moved
	if e.pos == spot:
		e.air_state = Entity.AirState.DOCKED
		e.order = Entity.Order.IDLE
		e.target_id = -1
		e.path.clear()
		e.work_ticks = 0
