## Turns Commands into entity orders. Validates everything, because in
## multiplayer a Command may come from someone else's machine.
class_name SimOrders
extends RefCounted


static func apply(sim: Sim, cmd: Command) -> void:
	match cmd.type:
		Command.Type.QUEUE:
			SimEconomy.enqueue(sim, cmd.player, cmd.def_id)
		Command.Type.CANCEL:
			SimEconomy.cancel(sim, cmd.player, cmd.def_id)
		Command.Type.PLACE:
			SimEconomy.place(sim, cmd.player, cmd.def_id, cmd.cell)
		Command.Type.STRIKE:
			SimStrikes.launch(sim, cmd.player, cmd.def_id, cmd.cell)
		_:
			_unit_command(sim, cmd)


static func _unit_command(sim: Sim, cmd: Command) -> void:
	var units := _owned_units(sim, cmd)
	if units.is_empty():
		return
	var spots := _formation(sim, cmd.cell, units.size())
	for i in units.size():
		var u := units[i]
		if SimEw.is_jammed(u):
			sim.events.append({"type": "unit_jammed", "id": u.id, "player": u.owner})
			continue
		if u.def.is_super_bomber:
			continue
		if u.def.is_jet():
			_jet_command(sim, u, cmd)
			continue
		if u.def.is_heli():
			_heli_command(sim, u, cmd, spots[i])
			continue
		match cmd.type:
			Command.Type.MOVE, Command.Type.ATTACK_MOVE:
				var order := Entity.Order.MOVE
				if cmd.type == Command.Type.ATTACK_MOVE:
					order = Entity.Order.ATTACK_MOVE
				move(sim, u, spots[i], order)
			Command.Type.ATTACK:
				_attack(sim, u, cmd.target_id)
			Command.Type.STOP:
				stop(u)
			Command.Type.DEPLOY:
				_deploy(sim, u)
			Command.Type.HARVEST:
				if u.def.is_harvester:
					u.order = Entity.Order.HARVEST
					u.well_cell = cmd.cell
					u.harvest_state = Entity.HarvestState.TO_WELL
					u.path = sim.pathing.find_path(u.center_cell(), cmd.cell)
			Command.Type.SET_RALLY:
				if u.is_building():
					u.rally = cmd.cell
			Command.Type.BOARD:
				_board(sim, u, cmd.target_id)
			Command.Type.UNLOAD:
				SimSupport.unload(sim, u)
			Command.Type.SELL:
				SimSupport.sell(sim, cmd.player, u)
			Command.Type.REPAIR:
				SimSupport.toggle_repair(u)


## Jets only take strike orders; anything else (move, stop) sends them home.
static func _jet_command(sim: Sim, u: Entity, cmd: Command) -> void:
	var target := sim.get_entity(cmd.target_id)
	if cmd.type == Command.Type.ATTACK and target != null:
		if not SimAir.launch(sim, u, target):
			sim.events.append({"type": "not_ready", "player": u.owner})
	elif cmd.type == Command.Type.MOVE or cmd.type == Command.Type.STOP:
		SimAir.recall(u)


## Helicopters hover freely when armed, and return to their helipad when empty.
static func _heli_command(sim: Sim, u: Entity, cmd: Command, spot: Vector2i) -> void:
	if cmd.type == Command.Type.HOT_DROP:
		SimTransport.order_drop(sim, u, spot)
		return
	SimTransport.cancel_drop(sim, u.id)
	if cmd.type == Command.Type.DEPLOY or cmd.type == Command.Type.UNLOAD:
		if u.def.carry_capacity > 0:
			SimSupport.unload(sim, u)
		return
	if cmd.type == Command.Type.STOP:
		if u.air_state == Entity.AirState.OUTBOUND:
			stop(u)
		elif u.air_state == Entity.AirState.RETURNING and (u.def.max_ammo == 0 or u.ammo > 0):
			u.air_state = Entity.AirState.OUTBOUND
			stop(u)
		return
	if (
		u.def.max_ammo > 0
		and cmd.type == Command.Type.MOVE
		and SimHeli.is_home_cell(sim, u, cmd.cell)
	):
		SimHeli.recall(u)
		return
	if u.def.max_ammo > 0 and u.ammo <= 0:
		sim.events.append({"type": "not_ready", "player": u.owner})
		SimHeli.recall(u)
		return
	if cmd.type == Command.Type.MOVE or cmd.type == Command.Type.ATTACK_MOVE:
		var order := (
			Entity.Order.ATTACK_MOVE if cmd.type == Command.Type.ATTACK_MOVE else Entity.Order.MOVE
		)
		u.air_state = Entity.AirState.OUTBOUND
		move(sim, u, spot, order)
	elif cmd.type == Command.Type.ATTACK:
		var target := sim.get_entity(cmd.target_id)
		if target != null and u.def.can_hit(target.def) and sim.are_enemies(u.owner, target.owner):
			u.air_state = Entity.AirState.OUTBOUND
			_attack(sim, u, cmd.target_id)


static func move(sim: Sim, u: Entity, cell: Vector2i, order: Entity.Order) -> void:
	if u.deployed:
		u.deployed = false
	u.order = order
	u.target_id = -1
	u.goal = cell
	u.path = SimMovement.plan(sim, u, cell)


static func stop(u: Entity) -> void:
	u.order = Entity.Order.HARVEST if u.def.is_harvester else Entity.Order.IDLE
	u.path.clear()
	u.target_id = -1


static func _attack(sim: Sim, u: Entity, target_id: int) -> void:
	var target := sim.get_entity(target_id)
	if target == null:
		return
	var enemy := sim.are_enemies(u.owner, target.owner)
	if u.def.is_engineer and target.is_building():
		u.order = Entity.Order.CAPTURE
	elif enemy and u.def.is_demolition and target.is_building():
		u.order = Entity.Order.CAPTURE
	elif enemy and u.def.is_infiltrator and SimCombat.can_infiltrate(target):
		u.order = Entity.Order.CAPTURE
	elif enemy and u.def.can_hit(target.def):
		u.order = Entity.Order.ATTACK
	else:
		return
	u.target_id = target_id
	u.repath_in = 0


static func _board(sim: Sim, u: Entity, target_id: int) -> void:
	var carrier := sim.get_entity(target_id)
	if not SimSupport.can_board(u, carrier):
		return
	u.order = Entity.Order.BOARD
	u.target_id = target_id
	u.repath_in = 0


static func _deploy(sim: Sim, u: Entity) -> void:
	if u.def.ew_radius > 0:
		SimEw.toggle_deploy(sim, u)
		return
	if u.def.carry_capacity > 0:
		SimSupport.unload(sim, u)
		return
	if u.def.deploys_to == "":
		return
	var def := Rules.get_def(u.def.deploys_to)
	var top_left := (
		u.center_cell() - Vector2i(Fx.div(def.footprint.x, 2), Fx.div(def.footprint.y, 2))
	)
	for y in def.footprint.y:
		for x in def.footprint.x:
			var c := top_left + Vector2i(x, y)
			if (
				not sim.pathing.is_walkable(c)
				or sim.pathing.building_at.has(c)
				or sim.map.oil_at(c) > 0
			):
				sim.events.append({"type": "cant_deploy", "player": u.owner})
				return
	u.dead = true
	sim.spawn_building(u.def.deploys_to, u.owner, top_left)


static func _owned_units(sim: Sim, cmd: Command) -> Array[Entity]:
	var out: Array[Entity] = []
	for id in cmd.unit_ids:
		var e := sim.get_entity(id)
		var wants_building := (
			cmd.type == Command.Type.SET_RALLY
			or cmd.type == Command.Type.SELL
			or cmd.type == Command.Type.REPAIR
		)
		if e != null and e.owner == cmd.player and e.is_building() == wants_building:
			out.append(e)
	return out


## Distinct walkable target cells around `center`, one per unit.
static func _formation(sim: Sim, center: Vector2i, count: int) -> Array[Vector2i]:
	var taken := {}
	var out: Array[Vector2i] = []
	for i in count:
		var c := sim.pathing.nearest_walkable(center, taken)
		if c == Pathing.NO_CELL:
			c = center
		taken[c] = true
		out.append(c)
	return out
