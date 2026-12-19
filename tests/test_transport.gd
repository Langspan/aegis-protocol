## Infantry transports (IFV, Transport Helicopter), Repair Depot and building repair/sell.
extends TestCase


func _clear_units(sim: Sim) -> void:
	for pid in sim.players.size():
		if SimHelpers.first_building(sim, pid, "construction_yard") == null:
			SimHelpers.deploy_mcv(sim, pid)
	for e: Entity in sim.entities.values():
		if not e.is_building():
			e.dead = true
	sim.step()


func _board(sim: Sim, player: int, squad: Entity, carrier: Entity) -> void:
	var cmd := Command.make(Command.Type.BOARD, player, [squad.id])
	cmd.target_id = carrier.id
	SimHelpers.issue(sim, cmd)


func _train_unit(sim: Sim, player: int, def_id: String) -> Entity:
	var before := {}
	for u: Entity in sim.units_of(player):
		before[u.id] = true
	var cmd := Command.make(Command.Type.QUEUE, player)
	cmd.def_id = def_id
	SimHelpers.issue(sim, cmd)
	for i in 400:
		for u: Entity in sim.units_of(player):
			if u.def.id == def_id and not before.has(u.id):
				return u
		sim.step()
	return null


func _open_cell(sim: Sim, near: Vector2i) -> Vector2i:
	return sim.pathing.nearest_walkable(near)


func test_squad_boards_ifv_rides_and_unloads_elsewhere() -> void:
	var ifv_def := Rules.get_def("ifv")
	check_eq(ifv_def.carry_capacity, 1, "IFV carries one squad")
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var start := _open_cell(sim, Vector2i(18, 48))
	var dest := _open_cell(sim, Vector2i(30, 48))
	var ifv := sim.spawn_unit("ifv", 0, start)
	var squad := sim.spawn_unit("rifleman", 0, _open_cell(sim, start + Vector2i(3, 0)))
	var extra := sim.spawn_unit("rifleman", 0, _open_cell(sim, start + Vector2i(4, 0)))
	_board(sim, 0, squad, ifv)
	SimHelpers.run(sim, 120)
	check_eq(ifv.passengers.size(), 1, "squad boarded the IFV")
	check(sim.get_entity(squad.id) == null, "boarded squad is hidden from the map")
	check(not squad.dead, "boarded squad is alive inside the carrier")
	_board(sim, 0, extra, ifv)
	SimHelpers.run(sim, 60)
	check_eq(ifv.passengers.size(), 1, "full IFV rejects a second squad")
	check(sim.get_entity(extra.id) == extra, "second squad stays on the map")
	SimHelpers.issue(sim, Command.make(Command.Type.MOVE, 0, [ifv.id], dest))
	SimHelpers.run(sim, 220)
	check(Fx.dist(ifv.pos, Fx.cell_center(dest)) <= 2 * Fx.ONE, "IFV drove to destination")
	SimHelpers.issue(sim, Command.make(Command.Type.DEPLOY, 0, [ifv.id]))
	check_eq(ifv.passengers.size(), 0, "IFV unloaded via DEPLOY (D)")
	check(sim.get_entity(squad.id) == squad, "squad returned to the map")
	check(Fx.dist(squad.pos, ifv.pos) <= 2 * Fx.ONE, "squad unloaded next to the IFV")
	check(Fx.dist(squad.pos, Fx.cell_center(start)) > 8 * Fx.ONE, "squad arrived elsewhere")


func test_passengers_die_with_carrier() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	_clear_units(sim)
	var spot := _open_cell(sim, Vector2i(20, 48))
	var ifv := sim.spawn_unit("ifv", 0, spot)
	var squad := sim.spawn_unit("rocket_soldier", 0, _open_cell(sim, spot + Vector2i(1, 0)))
	_board(sim, 0, squad, ifv)
	SimHelpers.run(sim, 60)
	check_eq(ifv.passengers.size(), 1, "squad boarded before combat")
	var tank := sim.spawn_unit("t90m", 1, _open_cell(sim, spot + Vector2i(3, 0)))
	var attack := Command.make(Command.Type.ATTACK, 1, [tank.id])
	attack.target_id = ifv.id
	SimHelpers.issue(sim, attack)
	SimHelpers.run(sim, 400)
	check(ifv.dead, "enemy tank destroyed the IFV")
	check(squad.dead, "passenger squad died with the carrier")
	check(sim.get_entity(squad.id) == null, "dead passenger is not on the map")
	check(ifv.passengers.is_empty(), "carrier passenger list cleared on death")


func test_transport_heli_flies_squad_over_ridge() -> void:
	var def := Rules.get_def("transport_heli")
	check_eq(def.name_for("usa"), "UH-60 Black Hawk", "US transport heli name")
	check_eq(def.name_for("russia"), "Mi-8", "Russian transport heli name")
	check_eq(def.carry_capacity, 1, "transport heli carries one squad")
	check(def.is_heli(), "transport heli hovers like a helicopter")
	for id: String in ["transport_heli", "repair_depot"]:
		var model := ModelLibrary.build(Rules.get_def(id))
		check(model.get_child_count() > 0, "%s built a 3D model" % id)
		model.free()
	ModelLibrary.clear_cache()
	var sim := SimHelpers.new_match(7, [false, false])
	sim.players[0].credits = 60000
	SimHelpers.deploy_mcv(sim, 0)
	for id: String in ["power_plant", "power_plant", "refinery", "radar", "helipad"]:
		SimHelpers.build(sim, 0, id)
	var attack_heli := _train_unit(sim, 0, "attack_heli")
	check(attack_heli != null, "attack heli trained on the helipad")
	var transport := _train_unit(sim, 0, "transport_heli")
	check(transport != null, "transport heli trains even when attack heli uses the dock")
	_clear_units(sim)
	for y in sim.map.height:
		for x in range(30, 34):
			var c := Vector2i(x, y)
			sim.map.terrain[sim.map.index(c)] = MapData.Terrain.ROCK
			sim.pathing.astar.set_point_solid(c, true)
	var west := _open_cell(sim, Vector2i(26, 32))
	var east := _open_cell(sim, Vector2i(37, 32))
	var ground_path := sim.pathing.find_path(west, east)
	check(
		ground_path.is_empty() or ground_path[ground_path.size() - 1] != east,
		"rock ridge blocks ground units from crossing"
	)
	var heli := sim.spawn_unit("transport_heli", 0, west)
	var squad := sim.spawn_unit("rifleman", 0, _open_cell(sim, west + Vector2i(-2, 0)))
	_board(sim, 0, squad, heli)
	SimHelpers.run(sim, 100)
	check_eq(heli.passengers.size(), 1, "squad boarded the transport heli")
	SimHelpers.issue(sim, Command.make(Command.Type.MOVE, 0, [heli.id], east))
	SimHelpers.run(sim, 160)
	check(Fx.dist(heli.pos, Fx.cell_center(east)) <= 2 * Fx.ONE, "transport heli crossed the ridge")
	SimHelpers.issue(sim, Command.make(Command.Type.UNLOAD, 0, [heli.id]))
	check_eq(heli.passengers.size(), 0, "transport heli unloaded its squad")
	check(sim.get_entity(squad.id) == squad, "squad is back on the map")
	check(squad.center_cell().x >= 34, "squad landed on the far side of the ridge")


func test_repair_depot_heals_damaged_tank_and_charges_credits() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	sim.players[0].credits = 60000
	SimHelpers.deploy_mcv(sim, 0)
	for id: String in ["power_plant", "power_plant", "refinery", "war_factory", "repair_depot"]:
		SimHelpers.build(sim, 0, id)
	var depot := SimHelpers.first_building(sim, 0, "repair_depot")
	check(depot != null, "repair depot placed")
	check(sim.pathing.is_walkable(depot.center_cell()), "vehicles can drive onto the repair depot")
	_clear_units(sim)
	var tank := sim.spawn_unit("abrams", 0, _open_cell(sim, depot.cell + Vector2i(0, 4)))
	tank.hp = 120
	var credits_before := sim.players[0].credits
	SimHelpers.issue(sim, Command.make(Command.Type.MOVE, 0, [tank.id], depot.center_cell()))
	SimHelpers.run(sim, 220)
	check_eq(tank.hp, tank.def.max_hp, "repair depot healed the tank to full HP")
	check(
		sim.players[0].credits < credits_before,
		"repair depot charged credits (%d -> %d)" % [credits_before, sim.players[0].credits]
	)
	tank.hp = 120
	sim.players[0].credits = 0
	SimHelpers.run(sim, 40)
	check_eq(tank.hp, 120, "repair depot pauses when credits are empty")


func test_selling_building_refunds_half_and_removes_it() -> void:
	var sim := SimHelpers.new_match(7, [false, false])
	sim.players[0].credits = 60000
	SimHelpers.deploy_mcv(sim, 0)
	for id: String in ["power_plant", "barracks", "refinery", "war_factory", "repair_depot"]:
		SimHelpers.build(sim, 0, id)
	var barracks := SimHelpers.first_building(sim, 0, "barracks")
	var depot := SimHelpers.first_building(sim, 0, "repair_depot")
	check(barracks != null and depot != null, "buildings exist before selling")
	var barracks_cell := barracks.cell
	check(not sim.pathing.is_walkable(barracks_cell), "barracks blocks pathing before sale")
	var before := sim.players[0].credits
	SimHelpers.issue(sim, Command.make(Command.Type.SELL, 0, [barracks.id]))
	check(sim.get_entity(barracks.id) == null, "sold barracks is removed")
	check_eq(sim.players[0].owned.get("barracks", 0), 0, "owned count dropped")
	check(sim.pathing.is_walkable(barracks_cell), "sold building cells are walkable again")
	check_eq(
		sim.players[0].credits,
		before + Fx.div(barracks.def.cost, 2),
		"selling barracks refunded half its cost"
	)
	_clear_units(sim)
	depot.hp = 300
	var repair_before := sim.players[0].credits
	SimHelpers.issue(sim, Command.make(Command.Type.REPAIR, 0, [depot.id]))
	SimHelpers.run(sim, 240)
	check_eq(depot.hp, depot.def.max_hp, "REPAIR command healed damaged building over time")
	check(sim.players[0].credits < repair_before, "building repair charged credits")
	var before_depot := sim.players[0].credits
	SimHelpers.issue(sim, Command.make(Command.Type.SELL, 0, [depot.id]))
	check(sim.get_entity(depot.id) == null, "sold repair depot is removed")
	check_eq(
		sim.players[0].credits,
		before_depot + Fx.div(depot.def.cost, 2),
		"selling repair depot refunded half its cost"
	)
